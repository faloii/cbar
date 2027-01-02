import Foundation

/// How loudly one alert should be delivered — the quiet-coach rule: coaching
/// whispers, only limit danger speaks.
///  • fyi    — notification list only, no banner, no sound (recaps)
///  • nudge  — banner, no sound (pace/efficiency coaching)
///  • danger — banner + sound (about to be, or actually, blocked)
enum AlertUrgency: Int, Comparable {
    case fyi, nudge, danger
    static func < (l: Self, r: Self) -> Bool { l.rawValue < r.rawValue }
}

/// One notification the app should post.
struct LimitAlert: Equatable {
    let id: String
    let title: String
    let body: String
    var urgency: AlertUrgency = .danger
}

/// Rising-edge state so each alert fires once per episode (not every refresh).
/// `UsageStore` owns one of these and threads it through `LimitAlerts.evaluate`.
struct LimitAlertState: Equatable, Codable {
    var session = false       // session threshold notified
    var sessionRisk = false   // session projected-to-exhaust notified
    var weeklyRisk = false    // weekly projected-to-exhaust notified
    var blocked = false       // currently-blocked notified
    var wasBlocked = false    // hit the wall since the last reset (→ stronger "freed" alert)
    var resetSoon = false     // session "resets soon" notified
    var blockImminent = false // session block within the lead time notified
    var weeklyTier = 0        // highest weekly severity tier notified (0 = none)
    var prevSessionUtil: Double?
    /// Per-model cap tier notified (model → 0…3) and projected-to-exhaust flags.
    /// Optional so a state saved before caps existed still decodes.
    var scopedTier: [String: Int]?
    var scopedRisk: [String]?
    /// When each cooled-down alert id last fired (see `LimitAlerts.cooldowns`).
    var lastFired: [String: Date] = [:]

    /// The copy restored at launch (`UsageStore` persists the state so a restart
    /// doesn't replay alerts already delivered). `wasBlocked` is deliberately NOT
    /// carried over: it arms the auto-resume command, and a block remembered from a
    /// previous run could fire it hours or days later. If still blocked at launch,
    /// section 3 re-arms it on the first tick.
    var restoredForLaunch: LimitAlertState {
        var s = self
        s.wasBlocked = false
        return s
    }
}

/// Pure decision logic for the proactive limit notifications — "warn before you're
/// blocked". Side-effect-free (returns the alerts to post + mutates rising-edge
/// state) so it can be unit-tested; `UsageStore` performs the actual posting.
///
/// Layers, earliest-warning first:
///  1. trajectory — at this rate you'll hit 100% *before* the window resets
///  2. static threshold — crossed the warn % (e.g. 80%)
///  3. blocked — `rejected` status or a window at 100%
///  4. reset timing — "곧 리셋" (high + <15m) and "리셋됨" (sharp drop from high)
enum LimitAlerts {
    static let resetSoonWindow: TimeInterval = 15 * 60
    static let resetWasHigh = 50.0    // "리셋됨" only matters if you'd been using it
    static let resetNowLow = 20.0     // window resets drop utilization to ~0
    /// Margin (percentage points) the projected-at-reset utilization must clear
    /// below 100% before a firing "atRisk" flag re-arms — see `evaluate`'s
    /// `clearlySafe` for why a raw verdict flip isn't enough.
    static let riskClearMargin = 10.0
    /// The weekly trajectory alert only fires once exhaustion is this close. A
    /// paced projection can say "full before reset" while that's still 5 days off —
    /// "곧 소진" then is noise, and the weekly tier alerts already cover the level.
    static let weeklyRiskHorizon: TimeInterval = 48 * 3600
    /// Filling up this close to the reset barely blocks you, so the early session
    /// heads-up stays quiet (seen: "3h 27m 뒤 소진" with the reset 5 min after that).
    /// The imminent warning still fires.
    static let minBlockedForHeadsUp: TimeInterval = 15 * 60
    /// The early session heads-up waits for a pace worth trusting: the first minutes
    /// stretched over five hours said "곧 소진" at 2% (20 of 36 alerts in a replayed month
    /// came within 30 min of the start, 4 of them right), and hours ahead isn't "곧".
    static let minSessionElapsedForHeadsUp: TimeInterval = 30 * 60
    static let sessionRiskHorizon: TimeInterval = 2 * 3600
    /// The weekly counterpart: an average pace that fills up within hours of the reset
    /// sits right on the line, so the warning comes and goes (seen: "1d 13h 뒤 소진",
    /// 2h 34m before the reset, safe again by morning). The 90% tier and the blocked
    /// alert still fire.
    static let minWeeklyBlockForHeadsUp: TimeInterval = 6 * 3600
    /// Minimum gap before the same alert id may fire again. The re-arm margin
    /// absorbs most burn-rate noise, but a projection flipping between the burst and
    /// paced estimate can still re-arm within minutes (seen: risk-weekly 3× in 1h).
    static let cooldowns: [String: TimeInterval] = [
        "risk-weekly": 6 * 3600,
        "risk-session": 3600,
    ]
    static func cooldown(for id: String) -> TimeInterval? {
        cooldowns[id] ?? (id.hasPrefix("risk-cap-") ? 6 * 3600 : nil)
    }
    /// Per-model cap tiers, on the cap's own %.
    static let capTiers: [Double] = [75, 90, 100]

    /// Which window is doing the blocking, and when it frees up. A full window's
    /// reset is the real wait — the session resetting first doesn't help while the
    /// weekly is at 100% (seen: "4h 13m 후 리셋" for a block that lasted 6h). With
    /// both full, the later reset wins. A `rejected` status with neither at 100%
    /// can't say which, so it falls back to the session (the usual case).
    static func blockingReset(session: LimitWindow?, weekly: LimitWindow?) -> (name: String, reset: Date?) {
        let full = [("주간", weekly), ("세션", session)].compactMap { n, w in
            w.flatMap { $0.utilization >= 100 ? (n, $0.resetsAt) : nil }
        }
        if let latest = full.max(by: { ($0.1 ?? .distantFuture) < ($1.1 ?? .distantFuture) }) {
            return latest
        }
        return session != nil ? ("세션", session?.resetsAt) : ("주간", weekly?.resetsAt)
    }

    static func evaluate(session: LimitWindow?, weekly: LimitWindow?,
                         sessionProjection: Projection?, weeklyProjection: Projection?,
                         status: String?, warnThreshold: Int,
                         blockWarnLeadMinutes: Int = 30,
                         scopedCaps: [ScopedCapStatus] = [],
                         state: inout LimitAlertState, now: Date) -> [LimitAlert] {
        var out: [LimitAlert] = []
        let t = Double(warnThreshold)
        func countdown(_ secs: TimeInterval) -> String {
            Fmt.countdown(to: now.addingTimeInterval(secs), from: now)
        }
        // A window whose reset boundary has passed describes the PREVIOUS window —
        // its stale utilization must not drive thresholds/tiers/blocked. (The
        // expired-while-blocked case is handled explicitly in section 4: freed by
        // the clock, without waiting for the next successful fetch.)
        let liveSession = session.flatMap { $0.expired(asOf: now) ? nil : $0 }
        let liveWeekly = weekly.flatMap { $0.expired(asOf: now) ? nil : $0 }
        // The week outranks the session: once it's full a session reset frees nothing, and
        // when it's nearly gone (same rule as the advice card) it's no cue for big work.
        let weeklyFull = (liveWeekly?.utilization ?? 0) >= 100
        let weeklyBinding = SessionCoach.isWeeklyBinding(utilization: liveWeekly?.utilization,
                                                         projection: weeklyProjection, warnThreshold: t)

        // A raw verdict flip (.atRisk → anything else) re-arms a "fires once per
        // episode" flag on ANY momentary dip — and the short-window burn rate
        // (a two-point secant over `Projection.lookback`) is noisy enough that a
        // brief pause mid-episode flips it, then resuming a minute later flips it
        // back, refiring the same notification 2-3 times a few minutes apart. Only
        // re-arm once the projected-at-reset utilization clears a real margin below
        // 100% — nil (idle/measuring, no active burn) also counts as clearly safe.
        func clearlySafe(_ p: Projection?) -> Bool {
            (p?.projectedAtReset).map { $0 <= 100 - riskClearMargin } ?? true
        }

        // 1) Trajectory — fires earlier than a static %: you can be at 60% but
        //    burning so fast you'll hit 100% before the reset.
        func risk(_ p: Projection?, name: String, key: String, horizon: TimeInterval,
                  minBlocked: TimeInterval, flag: inout Bool) {
            guard let p = p else { return }
            // ttf 0 = already full: that's the "blocked" alert's news, not "곧 소진".
            if p.verdict == .atRisk, !flag, let ttf = p.timeToFull, ttf > 0, ttf <= horizon,
               (p.blockedBy ?? .infinity) >= minBlocked {
                flag = true
                out.append(LimitAlert(id: "risk-\(key)", title: "\(name) 한도 곧 소진",
                    body: "이 속도면 약 \(countdown(ttf)) 뒤 \(name) 한도가 찹니다. 잠깐 쉬거나 천천히 쓰세요."))
            } else if clearlySafe(p) { flag = false }
        }
        risk(weeklyProjection, name: "주간", key: "weekly", horizon: weeklyRiskHorizon,
             minBlocked: minWeeklyBlockForHeadsUp, flag: &state.weeklyRisk)

        // 1b) Session trajectory, split by urgency around the user's lead time:
        //     • beyond the lead time → an early heads-up ("곧 소진")
        //     • within the lead time → the sharp "act now" warning ("곧 막힘 · ~N분 후")
        //     Mutually exclusive by time-to-full, so you get the early note then the
        //     imminent one — never both at once. Both clear when the risk passes.
        if let p = sessionProjection, p.verdict == .atRisk, let ttf = p.timeToFull, ttf > 0 {
            let lead = TimeInterval(max(1, blockWarnLeadMinutes) * 60)
            if ttf <= lead {
                if !state.blockImminent {
                    state.blockImminent = true
                    out.append(LimitAlert(id: "block-imminent", title: "세션 한도 곧 막힘",
                        body: "이 속도면 약 \(countdown(ttf)) 뒤 막혀요. 지금 마무리하거나 속도를 늦추세요(/compact도 도움)."))
                }
            } else if !state.sessionRisk, (p.blockedBy ?? .infinity) >= minBlockedForHeadsUp,
                      ttf <= sessionRiskHorizon,
                      p.secondsToReset.map({ ClaudeDataReader.windowDuration - $0 >= minSessionElapsedForHeadsUp }) ?? true {
                state.sessionRisk = true
                out.append(LimitAlert(id: "risk-session", title: "세션 한도 곧 소진",
                    body: "이 속도면 약 \(countdown(ttf)) 뒤 세션 한도가 찹니다. 잠깐 쉬거나 천천히 쓰세요.",
                    urgency: .nudge))   // early heads-up; the imminent one is the loud one
            }
        } else if clearlySafe(sessionProjection) {
            state.sessionRisk = false
            state.blockImminent = false
        }

        // 2) Static threshold crossing.
        func threshold(_ w: LimitWindow?, name: String, key: String, flag: inout Bool) {
            guard let u = w?.utilization else { return }
            if u >= t, !flag {
                flag = true
                out.append(LimitAlert(id: "limit-\(key)", title: "\(name) 한도 \(Int(u.rounded()))%",
                    body: "\(name) 한도의 \(warnThreshold)%를 넘었습니다."))
            } else if u < t { flag = false }
        }
        threshold(liveSession, name: "세션", key: "session", flag: &state.session)

        // 2b) Weekly severity tiers — a weekly block costs days (not hours, like the
        //     session), so escalate earlier and more granularly than the shared
        //     warnThreshold: 50/75/90%, each firing once as it's crossed upward.
        //     Resetting to 0% (a new week) naturally re-arms every tier.
        let weeklyTiers: [(pct: Double, label: String)] = [(50, "절반"), (75, "3/4"), (90, "거의 다")]
        if let u = liveWeekly?.utilization {
            let crossed = weeklyTiers.lastIndex(where: { u >= $0.pct }).map { $0 + 1 } ?? 0
            // Emit every tier skipped since the last check (a big single jump shouldn't
            // silently swallow the lower tiers), not just the highest one now crossed.
            if crossed > state.weeklyTier {
                for i in (state.weeklyTier + 1)...crossed {
                    let tier = weeklyTiers[i - 1]
                    out.append(LimitAlert(id: "weekly-tier-\(Int(tier.pct))",
                        title: "주간 한도 \(Int(tier.pct))% — \(tier.label) 사용",
                        body: "주간 한도의 \(Int(tier.pct))%를 썼어요. 남은 기간에 맞춰 페이스를 조절하세요.",
                        urgency: tier.pct >= 90 ? .danger : .nudge))   // 50/75 = pace info, 90 = danger
                }
            }
            state.weeklyTier = crossed
        } else if weekly?.expired(asOf: now) == true {
            // Boundary passed → a new week began. Zero the tier now so last week's
            // high-water mark can't swallow the new week's early crossings when the
            // first fresh reading arrives already past 50% (e.g. after days offline).
            state.weeklyTier = 0
        }

        // 2c) Per-model weekly caps (Fable on Max/Ultra). Hitting one stops only
        //     that model, so name it and point at the others. Silent while the
        //     weekly limit is the tighter one — its own alerts already cover it —
        //     but the tier still advances so a cap that later binds first doesn't
        //     replay a level crossed earlier. Only the highest newly crossed tier
        //     fires: lower ones add nothing once you're past them.
        var capTier = state.scopedTier ?? [:]
        var capRisk = Set(state.scopedRisk ?? [])
        for c in scopedCaps {
            let m = c.cap.model
            let u = c.cap.window.utilization
            let crossed = capTiers.lastIndex(where: { u >= $0 }).map { $0 + 1 } ?? 0
            let first = c.fillsFirst(weekly: weeklyProjection)
            if crossed > (capTier[m] ?? 0), c.bindsFirst {
                switch crossed {
                case 1:
                    out.append(LimitAlert(id: "cap-\(m)-75", title: "\(m) 전용 한도 75%",
                        body: "\(m) 몫의 3/4을 썼어요. \(first ? "주간 한도보다 \(m) 한도가 먼저 차요." : "다 쓰면 \(m) 모델만 막혀요.") 가벼운 작업은 다른 모델로 옮기세요.",
                        urgency: .nudge))
                case 2:
                    out.append(LimitAlert(id: "cap-\(m)-90", title: "\(m) 전용 한도 90%" + (first ? " — 곧 \(m)만 막혀요" : ""),
                        body: first ? "주간 한도가 남아도 \(m) 모델은 곧 못 써요. 남은 작업은 다른 모델로 돌리세요."
                            : "다 쓰면 \(m) 모델만 막혀요. 꼭 필요하지 않은 작업은 다른 모델로 돌리세요."))
                default:
                    let when = c.cap.window.resetsAt.map { "\(Fmt.mediumCountdown(to: $0, from: now)) 뒤 리셋까지" } ?? "리셋까지"
                    out.append(LimitAlert(id: "cap-\(m)-100", title: "\(m) 전용 한도 도달",
                        body: "\(when) \(m) 모델은 못 써요. 다른 모델은 주간 한도 안에서 계속 쓸 수 있어요."))
                }
            }
            capTier[m] = crossed
            // Trajectory, like the weekly one: only once exhaustion is near and would block
            // for a while, and not while the week fills sooner (its own alert covers that).
            let p = c.projection
            if first, crossed < capTiers.count,
               let ttf = p.timeToFull, ttf <= weeklyRiskHorizon,
               (p.blockedBy ?? .infinity) >= minWeeklyBlockForHeadsUp, !capRisk.contains(m) {
                capRisk.insert(m)
                out.append(LimitAlert(id: "risk-cap-\(m)", title: "\(m) 전용 한도 곧 소진",
                    body: "이 페이스면 약 \(countdown(ttf)) 뒤 \(m) 모델만 막혀요. 주간 한도는 남으니 남은 작업은 다른 모델로 나눠 쓰세요.",
                    urgency: .nudge))
            } else if clearlySafe(p) {
                capRisk.remove(m)
            }
        }
        // Re-arm on a new week (the caps share the weekly clock), like 2b. A cap
        // merely missing from one reading keeps its state — clearing it then
        // replayed the same tier on the next normal fetch. A fresh low reading
        // lowers the tier above on its own.
        if weekly?.expired(asOf: now) == true {
            capTier = [:]
            capRisk = []
        }
        state.scopedTier = capTier.isEmpty ? nil : capTier
        state.scopedRisk = capRisk.isEmpty ? nil : capRisk.sorted()

        // 3) Actually blocked right now. A cached `rejected` came from the SAME fetch
        //    as the windows — once ANY of them has passed its reset, that status is
        //    stale. (Requiring ALL to expire let a still-live weekly window keep a
        //    stale "blocked" alive after the session reset: the freed alert never
        //    fired, `wasBlocked` stuck around, and auto-resume later ran on some
        //    unrelated reset hours afterwards.) A live window genuinely at 100%
        //    still counts via `maxUtil`.
        let anyExpired = liveSession == nil && session != nil || liveWeekly == nil && weekly != nil
        let maxUtil = max(liveSession?.utilization ?? 0, liveWeekly?.utilization ?? 0)
        let blocked = (status == "rejected" && !anyExpired) || maxUtil >= 100
        if blocked {
            state.wasBlocked = true   // remembered until the next reset, for a punchier "freed" alert
            if !state.blocked {
                state.blocked = true
                let (name, reset) = blockingReset(session: liveSession, weekly: liveWeekly)
                let when = reset.map { "\(Fmt.countdown(to: $0, from: now)) 후 풀려요" } ?? "곧 풀려요"
                out.append(LimitAlert(id: "blocked", title: "\(name) 한도 도달 — 지금 막힘",
                    body: "지금은 \(name) 한도에 막혔습니다. \(when)."))
            }
        } else {
            state.blocked = false
        }

        // (The under-pace "한도 여유 많아요" nudge lived here, but was never opted
        // into by real users and has been removed. The in-app advice card's headroom
        // tip still surfaces the same signal for anyone who opens the popover.)

        // 4) Session reset timing — the 5h cycle is what active work bumps into.
        if let s = session {
            if s.expired(asOf: now) {
                // Boundary passed but no fresh fetch yet (offline / just woke from
                // sleep): freed by the clock. Fire the reset alerts NOW instead of
                // waiting for a successful refetch to reveal the drop — but only if
                // nothing ELSE still blocks: with the weekly window at 100%, "다시
                // 시작하세요" (and its auto-resume command) would be wrong, and would
                // refire every tick as section 3 re-arms wasBlocked.
                if !blocked, state.wasBlocked {
                    // Distinct id: also the trigger for optional auto-resume (see UsageStore).
                    out.append(LimitAlert(id: "reset-after-block", title: "한도 풀렸어요 — 다시 시작하세요",
                        body: "막혔던 세션 한도가 초기화됐어요. 지금 바로 이어서 작업하세요."))
                    state.wasBlocked = false
                } else if !blocked, let prev = state.prevSessionUtil, prev >= resetWasHigh {
                    out.append(LimitAlert(id: "reset-done", title: "세션 한도 리셋됨",
                        body: "세션 한도가 초기화됐어요 — 다시 쓸 수 있습니다.", urgency: .nudge))
                }
            } else {
                if let reset = s.resetsAt {
                    let secs = reset.timeIntervalSince(now)
                    if s.utilization >= t, secs > 0, secs <= resetSoonWindow, !state.resetSoon, !weeklyFull {
                        state.resetSoon = true
                        out.append(LimitAlert(id: "reset-soon", title: "세션 한도 곧 리셋",
                            body: "\(Fmt.countdown(to: reset, from: now)) 뒤 풀립니다."
                                + (weeklyBinding ? "" : " 큰 작업은 잠깐 기다리면 돼요."),
                            urgency: .nudge))
                    } else if secs > resetSoonWindow {
                        state.resetSoon = false
                    }
                }
                // Sharp drop from a high level → the window just reset. Naturally
                // one-shot: next tick `prevSessionUtil` is already low. If we'd hit the
                // wall, make it an action prompt to resume right away (the dead time is over).
                // As above, only if nothing ELSE still blocks.
                if !blocked, let prev = state.prevSessionUtil, prev >= resetWasHigh, s.utilization < resetNowLow {
                    if state.wasBlocked {
                        // Distinct id: also the trigger for optional auto-resume (see UsageStore).
                        out.append(LimitAlert(id: "reset-after-block", title: "한도 풀렸어요 — 다시 시작하세요",
                            body: "막혔던 세션 한도가 초기화됐어요. 지금 바로 이어서 작업하세요."))
                    } else {
                        out.append(LimitAlert(id: "reset-done", title: "세션 한도 리셋됨",
                            body: "세션 한도가 초기화됐어요 — 다시 쓸 수 있습니다.", urgency: .nudge))
                    }
                    state.wasBlocked = false
                }
            }
        }
        // 5) Freed by anything other than the session reset above — e.g. a weekly
        //    block whose week rolled over while the session sat mid-window, or a
        //    `rejected` status lifting below 100%. Without this, `wasBlocked` lingered
        //    and the next ordinary session reset days later fired "한도 풀렸어요"
        //    (and the auto-resume command) out of nowhere.
        if !blocked, state.wasBlocked {
            out.append(LimitAlert(id: "reset-after-block", title: "한도 풀렸어요 — 다시 시작하세요",
                body: "막혔던 한도가 풀렸어요. 지금 바로 이어서 작업하세요."))
            state.wasBlocked = false
        }

        // Cooldowns: drop a repeat of the same id inside its minimum gap.
        out.removeAll { a in
            guard let gap = cooldown(for: a.id), let last = state.lastFired[a.id] else { return false }
            return now.timeIntervalSince(last) < gap
        }
        for a in out where cooldown(for: a.id) != nil { state.lastFired[a.id] = now }

        // nil while expired, so the eventual fresh low reading doesn't look like a
        // "sharp drop" and re-fire the reset alerts a second time.
        state.prevSessionUtil = liveSession?.utilization

        return out
    }
}
