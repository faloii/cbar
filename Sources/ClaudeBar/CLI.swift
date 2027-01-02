import Foundation

enum CLI {
    static func printHelp() {
        print("""
        CBar — lightweight Claude usage in your menu bar.

        Usage:
          CBar              Launch the menu-bar app
          CBar --print      Print the current usage snapshot and exit
          CBar --print --json   Same, as JSON
          CBar --print --no-limits   Skip the live session/weekly limit fetch
          CBar --help       Show this help

        Reads Claude Code's local data only (no network):
          stats-cache.json + projects/**/*.jsonl under $CLAUDE_CONFIG_DIR (~/.claude).
        """)
    }

    static func printSnapshot(json: Bool) {
        let limits = CommandLine.arguments.contains("--no-limits") ? nil : fetchLimitsBlocking()
        // Read-only: the stored daily history is used but only the app persists it.
        let snap = ClaudeDataReader().load(sessionResetsAt: limits?.session5h?.resetsAt,
                                           weeklyResetsAt: limits?.weekly7d?.resetsAt,
                                           storedDaily: DailyUsageHistory.load().days)
        if json {
            printJSON(snap, limits)
        } else {
            printText(snap, limits)
        }
    }

    /// Run the async limits fetch to completion from the synchronous CLI path.
    private static func fetchLimitsBlocking() -> LimitsSnapshot {
        let sem = DispatchSemaphore(value: 0)
        let box = LimitsBox()
        Task {
            box.value = await OAuthUsageClient().loadLimits()
            sem.signal()
        }
        sem.wait()
        return box.value ?? LimitsSnapshot(fetchedAt: Date(), error: "fetch failed")
    }

    private final class LimitsBox: @unchecked Sendable { var value: LimitsSnapshot? }

    /// The per-model burn basis saved by the GUI (defaults to total tokens).
    private static func savedBurnBasis() -> BurnBasis {
        BurnBasis(rawValue: UserDefaults.standard.string(forKey: "burnBasis") ?? "") ?? .cost
    }

    private static func weekRestartedAt(_ l: LimitsSnapshot) -> Date? {
        l.weekly7d?.resetsAt.flatMap { PlanFitSignal.restartedAt(samples: WeeklyHistory.load(), resetsAt: $0) }
    }

    /// The pace note under one limit, or nil to print nothing. A full window has no
    /// pace left to report ("full in <1m") — same rule as the popover's `ProjectionLine`.
    /// Nor has the session while the week (`weekly`) is full: nothing can run.
    /// `caution`: from `cautions`.
    static func limitNote(_ w: LimitWindow, _ p: Projection?, weekly: LimitWindow? = nil, caution: String? = nil,
                          now: Date) -> String? {
        guard let p else { return nil }
        if w.isFull(asOf: now) { return "full — blocked until reset ⚠" }
        if weekly?.isFull(asOf: now) == true { return nil }
        return projectionNote(p, caution: caution, now: now)
    }

    /// What a per-model cap means next to the weekly limit, or nil to print nothing.
    /// "Runs out before the weekly limit" only when that's where its pace is heading:
    /// it used to follow "lasts past reset" at 9% used.
    static func capNote(_ c: ScopedCapStatus, weekly: Projection?) -> String? {
        guard c.bindsFirst else { return nil }
        if c.cap.window.utilization >= 100 { return "\(c.cap.model) only — other models can still use the weekly limit" }
        guard c.projection.verdict == .atRisk, let full = c.projection.timeToFull else { return nil }
        if let w = weekly, w.verdict == .atRisk, let weekFull = w.timeToFull, weekFull <= full { return nil }
        return "runs out before the weekly limit — \(c.cap.model) stops first"
    }

    /// What the session and weekly notes say instead of "lasts past reset" when that may
    /// not hold. By the rules of the popover's session line (`WorkTimeLine`), the week
    /// first, so the two agree. A week that could run out before the session does can't be
    /// said to last either.
    static func cautions(session: LimitWindow?, _ sp: Projection?, weekly: LimitWindow?, _ wp: Projection?,
                         now: Date) -> (session: String?, weekly: String?) {
        guard let s = session else { return (nil, nil) }
        if let w = weekly,
           let b = SessionCoach.workBudget(session: sp, util: s.utilization, resetsAt: s.resetsAt, now: now),
           SessionCoach.weekMayEndFirst(weekly: w, projection: wp, within: b.workableSeconds, now: now) {
            // An at-risk week already says when it runs out.
            return ("weekly limit may run out first", wp?.verdict == .atRisk ? nil : "may run out before reset")
        }
        return (SessionCoach.sessionMayEndFirst(utilization: s.utilization, projection: sp)
                    ? "may run out before reset" : nil, nil)
    }

    /// Short human-readable burn-rate note for the CLI, or nil to print nothing.
    private static func projectionNote(_ p: Projection, caution: String?, now: Date) -> String? {
        func rate() -> String { p.ratePerHour >= 10 ? "\(Int(p.ratePerHour.rounded()))%/h" : String(format: "%.1f%%/h", p.ratePerHour) }
        switch p.verdict {
        case .measuring: return "↗ measuring rate…" + (caution.map { " · \($0)" } ?? "")
        case .idle:      return "↗ not burning" + (caution.map { " · \($0)" } ?? "")
        case .safe:      return "↗ \(rate()) · \(caution ?? "lasts past reset")"
        case .atRisk:
            let full = p.timeToFull.map { Fmt.countdown(to: now.addingTimeInterval($0), from: now) } ?? "?"
            let gap = p.blockedBy.map { Fmt.countdown(to: now.addingTimeInterval($0), from: now) } ?? "?"
            return "↗ \(rate()) · full in \(full) — \(caution ?? "\(gap) before reset") ⚠"
        }
    }

    private static func printText(_ s: UsageSnapshot, _ limits: LimitsSnapshot?) {
        func line(_ l: String, _ v: String) { print("  \(l.padding(toLength: 16, withPad: " ", startingAt: 0)) \(v)") }

        print("CBar — \(Fmt.time(s.generatedAt))\n")

        if let l = limits {
            print("Plan limits\(l.stale ? " (cached)" : ""):")
            let now = s.generatedAt
            func limit(_ name: String, _ w: LimitWindow?, _ proj: Projection?, weekly: LimitWindow? = nil,
                       caution: String? = nil) {
                guard let w else { return }
                var v = String(format: "%.0f%%", w.utilization)
                if let r = w.resetsAt { v += "  (resets in \(Fmt.countdown(to: r, from: now)))" }
                line(name, v)
                if let note = limitNote(w, proj, weekly: weekly, caution: caution, now: now) { line("", note) }
            }
            if l.hasData {
                let sp = Projection.compute(points: UsageHistory.sessionPoints(), resetsAt: l.session5h?.resetsAt, now: now)
                let credited = l.weekly7d?.resetsAt.map {
                    PlanFitSignal.creditedPct(samples: WeeklyHistory.load(), resetsAt: $0)
                } ?? 0
                let wp = l.weekly7d.map {
                    Projection.combinedWeekly(points: UsageHistory.weeklyPoints(), util: $0.utilization,
                                              resetsAt: $0.resetsAt, windowSeconds: 7 * 24 * 3600, now: now,
                                              credited: credited)
                }
                let caution = cautions(session: l.session5h, sp, weekly: l.weekly7d, wp, now: now)
                limit("Session 5h", l.session5h, sp, weekly: l.weekly7d, caution: caution.session)
                limit("Weekly 7d", l.weekly7d, wp, caution: caution.weekly)
                for c in ScopedCapStatus.evaluate(scoped: l.scopedWeekly, weekly: l.weekly7d, now: now,
                                                  restartedAt: weekRestartedAt(l)) {
                    let sc = c.cap
                    // Its pace only matters when it stops before the weekly limit does.
                    limit("Weekly \(sc.model)", sc.window, c.bindsFirst ? c.projection : nil)
                    if let note = capNote(c, weekly: wp) { line("", note) }
                    if let a = sc.allowancePctOfWeekly {
                        line("", "cap: \(Int(a.rounded()))% of weekly"
                             + (sc.usedPctOfWeekly.map { ", used \(Int($0.rounded()))% of weekly" } ?? ""))
                    }
                }
            } else {
                line("(unavailable)", l.error ?? "no data")
            }
            print("")
        }

        print("5-hour window:")
        line("Tokens", Fmt.tokens(s.windowTokens.total) + "  (\(Fmt.int(s.windowTokens.total)))")
        line("Est. cost", "~" + Fmt.usd(s.windowCost))
        if let reset = s.windowResetAt {
            line("Frees up in", Fmt.countdown(to: reset, from: s.generatedAt))
        }

        let basis = savedBurnBasis()
        let burn = ModelBurn.rows(window: s.windowByModel,
                                  sessionUtil: limits?.session5h?.utilization,
                                  basis: basis)
        if !burn.isEmpty {
            print("\nPer-model burn (last 5h, by \(basis.shortLabel)):")
            for r in burn {
                var v = String(format: "%3d%%  %@  %.1f×",
                               Int((r.shareFraction * 100).rounded()),
                               basis.formatPerTurn(r.perTurnWeight),
                               r.burnMultiplier)
                if basis != .cost { v += "  ~\(Fmt.usd(r.cost))" }
                if let s = r.limitSharePerTurn { v += String(format: "  %.2f%%/turn of limit", s) }
                line(r.model, v)
            }
        }

        print("\nToday:")
        line("Tokens", Fmt.tokens(s.todayTokens.total))
        line("Est. cost", "~" + Fmt.usd(s.todayCost))
        line("Requests", Fmt.int(s.todayRequests))
        line("Sessions", Fmt.int(s.todaySessions))
        line("Tool calls", Fmt.int(s.todayToolCalls))
        for m in s.todayByModel {
            line("  " + m.model, Fmt.tokens(m.tokens.total) + "  ~" + Fmt.usd(m.cost))
        }

        let recent = s.dailyCostHistory.suffix(7)
        if !recent.isEmpty {
            let total = recent.reduce(0) { $0 + $1.cost }
            print("\nDaily cost (est., last \(recent.count)):")
            for d in recent {
                line(d.date, "~\(Fmt.usd(d.cost))  \(Fmt.tokens(d.tokens))")
            }
            line("total", "~" + Fmt.usd(total))
        }

        print("\nAll time" + (s.statsCacheAsOf.map { " (Claude stats cache, as of \($0))" } ?? "") + ":")
        line("Sessions", Fmt.int(s.totalSessions))
        line("Messages", Fmt.int(s.totalMessages))
        if let first = s.firstSessionDate { line("Since", Fmt.shortDate(first)) }
    }

    private static func printJSON(_ s: UsageSnapshot, _ limits: LimitsSnapshot?) {
        func windowObj(_ w: LimitWindow?) -> Any {
            guard let w else { return NSNull() }
            return [
                "utilization": w.utilization,
                "resetsAt": w.resetsAt.map { ISO8601DateFormatter().string(from: $0) } as Any,
            ]
        }
        var obj: [String: Any] = [
            "generatedAt": ISO8601DateFormatter().string(from: s.generatedAt),
            "window": [
                "tokens": s.windowTokens.total,
                "input": s.windowTokens.input,
                "output": s.windowTokens.output,
                "cacheWrite": s.windowTokens.cacheWrite,
                "cacheRead": s.windowTokens.cacheRead,
                "costEstimate": s.windowCost,
                "resetAt": s.windowResetAt.map { ISO8601DateFormatter().string(from: $0) } as Any,
            ],
            "today": [
                "tokens": s.todayTokens.total,
                "costEstimate": s.todayCost,
                "requests": s.todayRequests,
                "sessions": s.todaySessions,
                "toolCalls": s.todayToolCalls,
                "byModel": s.todayByModel.map { ["model": $0.model, "tokens": $0.tokens.total, "costEstimate": $0.cost] },
            ],
            "allTime": [
                "sessions": s.totalSessions,
                "messages": s.totalMessages,
                "asOf": s.statsCacheAsOf as Any,
            ],
            "dailyCost": s.dailyCostHistory.map { ["date": $0.date, "tokens": $0.tokens, "costEstimate": $0.cost] },
            "perModelBurn": ModelBurn.rows(window: s.windowByModel,
                                           sessionUtil: limits?.session5h?.utilization,
                                           basis: savedBurnBasis()).map { r in
                [
                    "model": r.model,
                    "tokens": r.tokens,
                    "share": r.shareFraction,
                    "perTurnWeight": r.perTurnWeight,
                    "burnMultiplier": r.burnMultiplier,
                    "costEstimate": r.cost,
                    "limitSharePerTurn": r.limitSharePerTurn as Any,
                ]
            },
            "burnBasis": savedBurnBasis().rawValue,
            "unpricedModels": s.unpricedModels,
        ]
        if let u = limits?.session5h?.utilization,
           let d = LimitCalibration.dollarsPerPercent(windowCost: s.windowCost, util: u) {
            obj["sessionDollarsPerPercent"] = d
        }
        if let w = limits?.weekly7d, let reset = w.resetsAt, let snapReset = s.weeklyWindowResetAt,
           LimitCalibration.sameWindow(reset, snapReset),
           case let credited = PlanFitSignal.creditedPct(samples: WeeklyHistory.load(), resetsAt: reset),
           let d = LimitCalibration.dollarsPerPercent(windowCost: s.weeklyWindowCost, util: w.utilization + credited) {
            obj["weeklyDollarsPerPercent"] = d
            let scoped = (limits?.scopedWeekly ?? []).filter { !$0.window.expired(asOf: s.generatedAt) }
            obj["weeklyTurnsLeft"] = WeeklyModelTurns.compute(window: s.weeklyWindowByModel,
                                                              weeklyUtil: w.utilization, scoped: scoped,
                                                              credited: credited)
                .map { ["model": $0.model, "turns": $0.turns, "capped": $0.capped] as [String: Any] }
        }
        if let l = limits {
            let liveCaps = ScopedCapStatus.evaluate(scoped: l.scopedWeekly, weekly: l.weekly7d, now: s.generatedAt,
                                                    restartedAt: weekRestartedAt(l))
            obj["planLimits"] = [
                "fetchedAt": ISO8601DateFormatter().string(from: l.fetchedAt),
                "stale": l.stale,
                "error": l.error as Any,
                "session5h": windowObj(l.session5h),
                "weekly7d": windowObj(l.weekly7d),
                "weeklyScoped": l.scopedWeekly.map { sc -> [String: Any] in
                    var o: [String: Any] = ["model": sc.model, "window": windowObj(sc.window),
                                            "allowancePctOfWeekly": sc.allowancePctOfWeekly as Any,
                                            "usedPctOfWeekly": sc.usedPctOfWeekly as Any]
                    // Pace and "stops first" only for a cap still live.
                    if let c = liveCaps.first(where: { $0.cap.model == sc.model }) {
                        o["bindsFirst"] = c.bindsFirst
                        o["pace"] = "\(c.projection.verdict)"
                        o["projectedAtReset"] = c.projection.projectedAtReset as Any
                        o["timeToFullSeconds"] = c.projection.timeToFull as Any
                    }
                    return o
                },
            ]
        }
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    }
}
