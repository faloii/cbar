import Foundation

/// Refresh lifecycle: the timer, the reset-boundary watcher, the actual network/disk
/// fetch, and the resume/diagnostics actions that hang off a completed cycle.
extension UsageStore {
    /// Live-limit windows filtered through their reset boundary: once `resetsAt`
    /// passes, the cached reading describes the PREVIOUS window (possibly "blocked
    /// at 100%" held all night through sleep) — treat it as unknown until the next
    /// fetch instead of displaying it as current truth.
    var liveSession: LimitWindow? {
        limits?.session5h.flatMap { $0.expired(asOf: Date()) ? nil : $0 }
    }
    var liveWeekly: LimitWindow? {
        limits?.weekly7d.flatMap { $0.expired(asOf: Date()) ? nil : $0 }
    }

    func scheduleResetBoundaryRefresh() {
        resetBoundaryTimer?.invalidate()
        resetBoundaryTimer = nil
        let now = Date()

        let sessionStillStale = limits?.session5h.map { $0.expired(asOf: now) } ?? false
        let weeklyStillStale = limits?.weekly7d.map { $0.expired(asOf: now) } ?? false
        if sessionStillStale || weeklyStillStale {
            // Quick retries until a fetch shows the new window. The counter resets
            // only once the window actually rolls over — resetting it after the last
            // retry restarted the burst on every ordinary tick while offline or
            // rate-limited, hammering the endpoint indefinitely.
            if resetConfirmAttempts < Self.maxResetConfirmAttempts {
                resetConfirmAttempts += 1
                let timer = Timer(fire: now.addingTimeInterval(Self.resetConfirmRetryInterval), interval: 0, repeats: false) { [weak self] _ in
                    Task { @MainActor in self?.refresh(cacheTTL: 0) }
                }
                RunLoop.main.add(timer, forMode: .common)
                resetBoundaryTimer = timer
                return
            }
        } else {
            resetConfirmAttempts = 0
        }

        guard let next = [limits?.session5h?.resetsAt, limits?.weekly7d?.resetsAt]
            .compactMap({ $0 }).filter({ $0 > now }).min() else { return }
        // ttl 0 (not `force`): skip the cache but still honor the failure backoff.
        let timer = Timer(fire: next.addingTimeInterval(5), interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh(cacheTTL: 0) }
        }
        RunLoop.main.add(timer, forMode: .common)
        resetBoundaryTimer = timer
    }

    /// Refresh local usage and (if enabled) the live limits. `force` bypasses the
    /// limits cache TTL and the failure backoff — used when the user explicitly hits
    /// Refresh. `cacheTTL` overrides only the TTL (automatic retries use 0: fresh
    /// data, but still backing off from a failing/rate-limited endpoint).
    func refresh(force: Bool = false, cacheTTL: TimeInterval? = nil, forceSessionScan: Bool = false) {
        guard !isRefreshing else {
            pendingRefresh = true
            pendingSessionScan = pendingSessionScan || forceSessionScan
            return
        }
        let forceScan = forceSessionScan || pendingSessionScan
        pendingRefresh = false
        pendingSessionScan = false
        isRefreshing = true
        lastRefreshAttemptAt = Date()
        let reader = self.reader
        let client = self.limitsClient
        let live = enableLiveLimits
        // Always parse the cheap stats cache (for the menu-bar/weekly summary); skip
        // the session-log scan when the popover is closed and the bar metric is a
        // limit % (driven by `limits` alone) — but not for long: rescan at least every
        // `maxSessionScanAge` and after midnight, so "today", the window and the
        // current-conversation id don't sit on yesterday's scan. (Rescans are cheap:
        // the parse cache reads only what was appended since.)
        let previous = snapshot
        let now = Date()
        let sessionResetsAt = liveSession?.resetsAt
        let weeklyResetsAt = liveWeekly?.resetsAt
        let lastScan = previous.sessionLogsScannedAt
        let scanStale = lastScan.map {
            now.timeIntervalSince($0) >= Self.maxSessionScanAge
                || !Calendar.current.isDate($0, inSameDayAs: now)
        } ?? true
        let full = popoverVisible || !barMetric.needsLiveLimits || scanStale || forceScan
        // Near a limit, fetch fresher data (shorter cache TTL) so the warning is
        // timely; when safe, stay gentle on the rate-limited endpoint.
        let ttl: TimeInterval = cacheTTL ?? (isAtLimitRisk ? 60 : OAuthUsageClient.cacheTTL)
        Task {
            // Timeout-wrapped too (not just the live-limits fetch below): this is
            // plain file I/O and shouldn't hang, but "shouldn't" is exactly what we
            // assumed about the Keychain call before finding out otherwise — nothing
            // in this Task may block `isRefreshing` from resetting indefinitely.
            if let loaded = await withTimeout(seconds: 20, operation: {
                await Task.detached(priority: .utility) {
                    reader.load(includeSessionLogs: full, sessionResetsAt: sessionResetsAt,
                                weeklyResetsAt: weeklyResetsAt,
                                storedDaily: DailyUsageHistory.load().days)
                }.value
            }) {
                var snap = loaded
                if !full { snap = snap.mergingSession(from: previous) }
                self.snapshot = snap
                if full, let from = snap.dailyFreshFrom {
                    DailyUsageHistory.update { $0.days = DailyUsage.merge(stored: $0.days, fresh: snap.dailyFresh, fullFrom: from) }
                }
                // Feeds CacheEfficiencyTrend's multi-week "재읽기 비율이 늘고 있어요"
                // read — a single 5h-window snapshot in isolation can't show a trend.
                // Fresh scans only: a carried-over window re-logged under a new
                // timestamp would skew the trend toward stale readings.
                if full, let ce = CacheEfficiency.verdict(snap.windowTokens) {
                    CacheEfficiencyHistory.append(freshShare: ce.freshShare, at: snap.generatedAt)
                }
            }
            if live {
                // 20s: comfortably past the network layer's own 15s timeout, so this
                // only ever kicks in for the un-timeoutable case (a blocked Keychain
                // prompt). On timeout, deliberately leave `self.limits` untouched
                // (not nil'd) — this cycle produced nothing new, not "no data."
                if let fresh = await withTimeout(seconds: 20, operation: { await client.loadLimits(force: force, ttl: ttl) }) {
                    self.limits = fresh
                    self.lastRefreshTimedOut = false
                } else {
                    self.lastRefreshTimedOut = true
                }
            } else {
                self.limits = nil
                self.lastRefreshTimedOut = false
            }
            self.scheduleResetBoundaryRefresh()
            self.recomputeProjections()
            self.processLimitAlerts()
            self.processModelDownshiftSuggestion()
            self.processAdviceFollowThrough()
            self.processCacheExpiry()
            self.maybeWeeklySummary()
            if full { self.recordLimitCalibration() }
            // The scan above ran before these windows were known (first refresh after
            // launch, or right after a reset), so its window figures used the rolling
            // fallback. Rescan once against the live windows; the rerun passes them in,
            // so this can't repeat.
            if full, (sessionResetsAt == nil && self.liveSession?.resetsAt != nil)
                || (weeklyResetsAt == nil && self.liveWeekly?.resetsAt != nil) {
                self.pendingSessionScan = true
                self.pendingRefresh = true
            }
            self.reloadDiskReadings()   // after the alert passes above may have logged a notification
            // If the risk level changed, re-arm the timer at the matching cadence.
            if self.isAtLimitRisk != self.lastUrgent {
                self.lastUrgent = self.isAtLimitRisk
                self.restartTimer()
            }
            self.isRefreshing = false
            if self.pendingRefresh { self.refresh() }
        }
    }

    func recomputeProjections() {
        guard enableLiveLimits else {
            sessionProjection = nil; weeklyProjection = nil; sessionTrend = []; weeklyTrend = []
            sessionRecapsToday = []; weeklyAllowance = nil; return
        }
        let now = Date()
        let samples = UsageHistory.load()
        // Session-window trend: samples with a session reading from the last 5h, oldest→newest.
        let cutoff = now.addingTimeInterval(-5 * 3600)
        sessionTrend = samples.filter { $0.session != nil && $0.at >= cutoff }.sorted { $0.at < $1.at }
        // Weekly trend: from the coarser, longer-retention store (8 days), not the
        // short-lived `UsageHistory` ring buffer.
        weeklyTrend = WeeklyHistory.load().filter { $0.weekly != nil }.sorted { $0.at < $1.at }
        sessionRecapsToday = SessionCoach.recentSessionRecaps(samples: samples, now: now)
        // Session = rolling 5h window → recent burst rate.
        sessionProjection = Projection.session(points: samples.compactMap { s in s.session.map { (s.at, $0) } },
                                               resetsAt: liveSession?.resetsAt, weekly: liveWeekly, now: now)
        // Feeds the personal "usual speed at this hour" baseline (see `HourlyBurnHistory`).
        // Idle/near-zero rates are skipped inside `append` so they don't drag every
        // hour's median toward zero.
        if let rate = sessionProjection?.ratePerHour { HourlyBurnHistory.append(rate: rate, at: now) }
        if let w = liveWeekly {
            // Weekly = fixed 7-day bucket → realized average pace since the week started,
            // blended with a short-burst trajectory so a fast start doesn't go unnoticed
            // for the first 6h (see `Projection.combinedWeekly`).
            let weeklyPoints = samples.compactMap { s in s.weekly.map { (s.at, $0) } }
            weeklyProjection = Projection.combinedWeekly(points: weeklyPoints, util: w.utilization,
                                                          resetsAt: w.resetsAt,
                                                          windowSeconds: 7 * 24 * 3600, now: now,
                                                          credited: weeklyCreditedPct)
            let midnight = Calendar.current.startOfDay(for: now)
            // Baseline from the 8-day WeeklyHistory, not the ~12h UsageHistory ring
            // buffer — by afternoon that buffer has evicted every pre-midnight sample
            // and "오늘 사용" silently vanished exactly when it mattered most.
            let todayStartUtil = DailyAllowance.todayBaseline(
                points: weeklyTrend.compactMap { s in s.weekly.map { (at: s.at, util: $0) } },
                midnight: midnight)
            weeklyAllowance = DailyAllowance.verdict(util: w.utilization, resetsAt: w.resetsAt, now: now,
                                                     todayStartUtil: todayStartUtil,
                                                     creditedToday: w.resetsAt.map {
                                                         PlanFitSignal.creditedPct(samples: weeklyTrend, resetsAt: $0,
                                                                                   since: midnight)
                                                     } ?? 0)
        } else {
            weeklyProjection = nil
            weeklyAllowance = nil
        }
    }

    /// Runs the configured resume command (or the built-in "continue last
    /// conversation" default) right now — the auto-resume toggle's action, also
    /// triggered manually via the "지금 이어가기" notification button. Off the main
    /// actor since resolving the binary/dir spawns a short-lived process.
    func resumeNow() {
        let now = Date()
        guard now.timeIntervalSince(lastAutoResumeAt ?? .distantPast) >= Self.autoResumeCooldown else { return }
        lastAutoResumeAt = now
        let custom = resumeCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        Task.detached(priority: .utility) {
            // Empty → safe built-in (argv, no shell injection). Filled → the user's
            // own shell command (their responsibility), run via the login shell.
            if custom.isEmpty { ResumeCommand.runContinueLast() }
            else { CommandRunner.run(custom) }
        }
    }

    /// Driven by the popover's window: refresh on open and use the user's interval
    /// while visible; back off to the idle cadence when closed.
    func setPopoverVisible(_ visible: Bool) {
        guard visible != popoverVisible else { return }
        popoverVisible = visible
        if visible { refresh() }
        restartTimer()
    }

    /// One-time seed of `DailyUsageHistory` from every session log still on disk, so
    /// the weekly review and burn baseline have weeks of history on day one instead
    /// of filling in a week at a time. Detached and low priority: it reads every log.
    func backfillDailyHistoryIfNeeded() {
        guard !DailyUsageHistory.load().backfilled else { return }
        let reader = self.reader
        Task {
            let days = await Task.detached(priority: .background) { reader.allDailyUsage() }.value
            DailyUsageHistory.update { file in
                // Days a regular scan already saved are at least as current — keep them.
                file.days = DailyUsage.merge(stored: days, fresh: file.days, fullFrom: "")
                file.backfilled = true
            }
            self.refresh()
        }
    }

    func restartTimer() {
        timer?.invalidate()
        guard refreshInterval > 0 else { return }
        let idle = isAtLimitRisk ? Self.urgentIdleInterval : Self.idleInterval
        let interval = popoverVisible ? refreshInterval : max(refreshInterval, idle)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Diagnostics panel's manual fix: clears the cached access token (forcing a
    /// fresh Keychain read next time) and any exponential backoff, then retries
    /// immediately — for when the automatic recovery (timeout + next tick) isn't
    /// enough and the user just wants to force a clean attempt right now.
    func resetCredentialsAndRetry() {
        ClaudeCredentials.invalidate()
        OAuthUsageClient.resetBackoff()
        // Force-clear a possibly-stuck in-flight cycle: this button exists
        // specifically for when the automatic recovery hasn't kicked in, so it
        // must not be silently swallowed by refresh()'s own `!isRefreshing` guard
        // the way every other caller correctly is. Safe — the abandoned old Task,
        // if one is still running, simply has its result discarded when it
        // eventually (if ever) finishes, same as any other timed-out cycle.
        isRefreshing = false
        refresh(force: true)
    }

    /// Whether the live-limits endpoint is currently being backed off from after
    /// consecutive failures, and when the next attempt is allowed — see
    /// `OAuthUsageClient.backoffStatus()`.
    var liveLimitsBackoff: (isBackingOff: Bool, retryAt: Date?) { OAuthUsageClient.backoffStatus() }
}
