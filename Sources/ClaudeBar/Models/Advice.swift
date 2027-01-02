import Foundation

/// One piece of dynamic, situational guidance shown in the popover.
struct AdviceTip: Identifiable, Equatable {
    enum Kind { case sessionPacing, resetImminent, headroom, contextHeavy, sessionImbalance, weeklyDefer, costModel, watch, healthy, burnAnomaly, cacheEfficiencyTrend, adviceWorked, modelCap, blocked }
    enum Level { case good, info, warn, critical }

    let kind: Kind
    let level: Level
    let icon: String
    let text: String
    var id: String { "\(kind)" }   // at most one tip per kind
}

/// Turns the live projections + per-model burn into actionable advice.
///
/// Tone: the limit data is real (token-based, from the usage API), so the advice
/// is deliberately direct and quantified — concrete minutes, *turns*, a target
/// rate, dollars — rather than vague ("천천히 쓰세요"). The only soft number is
/// cost, which is an estimate. Both sides of "limit awareness" are covered:
/// over-pace (you'll be blocked) and under-use (you'll waste the allowance).
enum Advice {
    static func compute(session: Projection?, weekly: Projection?,
                        sessionUtil: Double?, weeklyUtil: Double?,
                        models: [ModelWindowUsage], contextTokens: Int = 0,
                        warnThreshold: Int, now: Date,
                        typicalHourRate: Double? = nil,
                        topWeeklyProject: (name: String, sharePct: Double)? = nil,
                        recentSessionRecaps: [SessionCoach.Recap] = [],
                        scopedCaps: [ScopedCapStatus] = []) -> [AdviceTip] {
        var tips: [AdviceTip] = []
        let t = Double(warnThreshold)
        func dur(_ s: TimeInterval?) -> String {
            s.map { Fmt.countdown(to: now.addingTimeInterval($0), from: now) } ?? "?"
        }
        // Multi-day spans read as "3d 23h", not a raw "95h 21m".
        func longDur(_ s: TimeInterval?) -> String {
            s.map { Fmt.mediumCountdown(to: now.addingTimeInterval($0), from: now) } ?? "?"
        }
        func untilReset(_ reset: Date?) -> String {
            reset.map { "리셋(\(longDur($0.timeIntervalSince(now))) 뒤)까지" } ?? "리셋까지"
        }
        func rate(_ r: Double) -> String { r >= 10 ? "\(Int(r.rounded()))%/h" : String(format: "%.1f%%/h", r) }
        // Rough turn estimate from this window's realized burn (requests per util%).
        let totalRequests = models.reduce(0) { $0 + $1.requests }
        func turns(_ pct: Double) -> Int? {
            guard let u = sessionUtil, u > 1, totalRequests > 0, pct > 0 else { return nil }
            let n = Int((pct * Double(totalRequests) / u).rounded())
            return n > 0 ? n : nil
        }

        // Model lever: utilization tracks list-price cost, so moving light turns off
        // a top-tier model cuts the limit drawn per turn (session AND weekly), not
        // just the bill. Shared by the at-risk session and weekly tips below.
        var modelLever = ""
        if let v = ModelRecap.verdict(window: models), let to = v.downshiftTo,
           let saving = v.downshiftSaving, saving >= 0.2 {
            modelLever = " 가벼운 작업이면 \(v.model) 대신 \(to)로 바꿔도 돼요(그 몫의 한도 소모 약 \(Int((saving * 100).rounded()))%↓)."
        }

        // 0) A limit that's already full: no pace left to warn about, only when it comes
        //    back. Same pick as the "blocked" alert (both full → the later reset).
        func window(_ util: Double?, _ p: Projection?) -> LimitWindow? {
            util.map { LimitWindow(utilization: $0, resetsAt: p?.secondsToReset.map { now.addingTimeInterval($0) }) }
        }
        let weeklyFull = (weeklyUtil ?? 0) >= 100
        let blocked = weeklyFull || (sessionUtil ?? 0) >= 100
        if blocked {
            let (name, reset) = LimitAlerts.blockingReset(session: window(sessionUtil, session),
                                                          weekly: window(weeklyUtil, weekly))
            tips.append(AdviceTip(kind: .blocked, level: .critical, icon: "nosign",
                text: "\(name) 한도를 다 썼어요. \(untilReset(reset)) 막혀요."))
        }
        // While blocked, the session rules below ("이 속도면…", "조금만 버티면…",
        // "편하게 쓰세요") would all be wrong, so they get nothing to go on.
        let session = blocked ? nil : session

        // 1) Session over-pace — quantified: when you hit the wall, roughly how many
        //    turns that is, and the exact rate you'd need to drop to to survive.
        if let s = session, s.verdict == .atRisk, let u = sessionUtil {
            let turnPart = turns(100 - u).map { " (≈\($0)턴)" } ?? ""
            var lever = ""
            if let toReset = s.secondsToReset, toReset > 0 {
                let target = max(0, (100 - u) / (toReset / 3600))
                lever = target < 1
                    ? " 리셋까지 버티려면 지금은 멈추는 게 좋아요."
                    : " 리셋까지 버티려면 시간당 \(rate(target))까지 낮추세요(지금 \(rate(s.ratePerHour)))."
            }
            // Personal time-of-day baseline: the same rate reads differently at
            // 2pm (your normal work rhythm) vs 11pm (unusually fast for you) — say
            // so instead of treating every hour of the day the same.
            var hourNote = ""
            if let typical = typicalHourRate, typical > 0 {
                if s.ratePerHour >= typical * 1.5 {
                    hourNote = " 평소 이 시간대보다 빠른 편이에요."
                } else if s.ratePerHour <= typical * 1.2 {
                    hourNote = " 이 시간대엔 원래 이 정도 속도예요."
                }
            }
            if (s.blockedBy ?? 0) < 600 {   // barely blocked → don't over-alarm
                tips.append(AdviceTip(kind: .sessionPacing, level: .warn, icon: "speedometer",
                    text: "이 속도면 약 \(dur(s.timeToFull))\(turnPart) 뒤 한도가 차요. "
                        + "리셋이 가까워 \(dur(s.blockedBy)) 정도만 막히니 크게 걱정은 마세요.\(hourNote)"))
            } else {
                tips.append(AdviceTip(kind: .sessionPacing, level: .critical, icon: "exclamationmark.triangle.fill",
                    text: "이 속도면 약 \(dur(s.timeToFull))\(turnPart) 뒤 한도가 차고 \(dur(s.blockedBy)) 동안 막혀요.\(lever)\(modelLever)\(hourNote)"))
            }
        }

        let weeklyBinding = SessionCoach.isWeeklyBinding(utilization: weeklyUtil, projection: weekly,
                                                         warnThreshold: t)   // see 3)

        // 2) Almost there — high, but coasting to a near reset (not at risk). Encourage.
        if let s = session, s.verdict != .atRisk, let u = sessionUtil, u >= t,
           let toReset = s.secondsToReset, toReset > 0, toReset <= 20 * 60 {
            tips.append(AdviceTip(kind: .resetImminent, level: .good, icon: "hourglass.bottomhalf.filled",
                text: weeklyBinding
                    ? "세션 리셋 \(dur(toReset)) 전 — 조금만 버티면 세션 한도는 새로 채워져요."
                    : "리셋 \(dur(toReset)) 전 — 조금만 버티면 한도가 새로 채워져요. 큰 작업은 그때 돌리세요."))
        }

        // 3) Under-use — you'll leave the (session) allowance on the table (it doesn't
        //    roll over). BUT only encourage "run heavy work now" when the WEEKLY limit
        //    isn't the binding constraint: a fresh session inside a heavy week is common,
        //    and "지금 돌리세요" next to tip #4's "리셋 후로 미루세요" is contradictory —
        //    and actively wrong, since the weekly cap is what you'd actually hit. Defer
        //    whenever weekly is near its limit, at risk or on pace to end nearly spent.
        if let s = session, s.verdict == .safe, let left = s.headroomAtReset, left >= 25,
           let toReset = s.secondsToReset, toReset >= 3600, !weeklyBinding {
            let turnPart = turns(left).map { "남은 한도로 약 \($0)턴 더 쓸 수 있어요. " } ?? ""
            tips.append(AdviceTip(kind: .headroom, level: .info, icon: "gauge.medium",
                text: "이 속도면 리셋 때 한도의 약 \(Int(left.rounded()))%가 그냥 날아가요. "
                    + "\(turnPart)미뤘던 무거운 작업을 지금 돌리세요."))
        }

        // 3.5) Heavy context — a concrete way to cut per-turn burn (with a cheaper
        //      model, the main limit lever besides slowing down). Shown
        //      whenever the conversation is large and the window is actively in use,
        //      so it pairs with the over-pace tip as the "here's how to fix it" lever.
        if contextTokens >= SessionCoach.heavyContextTokens, (sessionUtil ?? 0) >= 1 {
            let k = contextTokens / 1000
            let very = contextTokens >= SessionCoach.veryHeavyContextTokens
            tips.append(AdviceTip(kind: .contextHeavy, level: very ? .warn : .info, icon: "rectangle.compress.vertical",
                text: (very ? "이번 대화가 매우 큼(~\(k)k토큰) — 주고받을 때마다 이만큼을 다시 읽어요. "
                            : "이번 대화 컨텍스트가 큼(~\(k)k토큰) — 턴마다 한도를 많이 먹어요. ")
                    + "/compact 하거나 새 대화로 시작하면 같은 한도로 더 오래 갈 수 있어요."))
        }

        // 3.7) A per-model cap that runs out before the weekly limit (Fable on
        //      Max/Ultra): that model stops first while the others keep going, so
        //      the lever is switching model, not waiting. Ahead of the weekly tip
        //      so it keeps its seat under the `prefix(3)` cap.
        if let c = scopedCaps.first(where: { c in
            c.bindsFirst && (c.cap.window.utilization >= 75 || c.fillsFirst(weekly: weekly))
        }) {
            let m = c.cap.model
            let u = c.cap.window.utilization
            if u >= 100 {
                tips.append(AdviceTip(kind: .modelCap, level: .critical, icon: "nosign",
                    text: "\(m) 전용 한도를 다 썼어요. \(untilReset(c.cap.window.resetsAt)) \(m) 모델은 못 써요. "
                        + "다른 모델은 주간 한도 안에서 계속 쓸 수 있어요."))
            } else {
                let first = c.fillsFirst(weekly: weekly)
                var text = "\(m) 전용 한도 \(Int(u.rounded()))% — "
                text += first
                    ? "주간 한도보다 먼저 차요. 이 페이스면 약 \(longDur(c.projection.timeToFull)) 뒤 \(m) 모델만 막혀요."
                    : "다 쓰면 \(m) 모델만 막혀요."
                text += " \(m) 모델이 꼭 필요하지 않은 작업은 다른 모델로 돌리세요."
                tips.append(AdviceTip(kind: .modelCap, level: u >= 90 || first ? .warn : .info,
                    icon: "square.stack.3d.up.slash", text: text))
            }
        }

        // 4) Weekly — defer big work; sharper when the pace will blow the week.
        //    Name the driving project when one dominates — "왜 이렇게 빠듯하지?" is
        //    a lot more actionable as "OO 프로젝트가 대부분이에요" than a bare %.
        //    Computed BEFORE the session-imbalance tip below so it keeps priority
        //    for the `prefix(3)` cap — the weekly warning matters more than a
        //    same-day pacing observation and shouldn't lose its seat to one.
        var projectNote = ""
        if let p = topWeeklyProject, p.sharePct >= 50 {
            projectNote = " 이번 주는 주로 \(p.name) 프로젝트가 원인이에요(\(Int(p.sharePct.rounded()))%)."
        }
        // Not just `wu >= t`: an at-risk weekly pace below the
        // threshold used to produce NO weekly tip at all, leaving the card empty
        // enough to fall through to the "더 써도 됩니다" healthy line — while the
        // ring, menu bar and notification all said the week would run out.
        if let wu = weeklyUtil, wu >= t || weekly?.verdict == .atRisk, !weeklyFull {
            if weekly?.verdict == .atRisk {
                tips.append(AdviceTip(kind: .weeklyDefer, level: .warn, icon: "calendar.badge.exclamationmark",
                    text: "주간 한도 \(Int(wu.rounded()))% — 지금 추세면 리셋(\(longDur(weekly?.secondsToReset)) 뒤) 전에 바닥나요. "
                        + "큰 작업은 리셋 후로 미루세요.\(modelLever)\(projectNote)"))
            } else {
                tips.append(AdviceTip(kind: .weeklyDefer, level: .warn, icon: "calendar",
                    text: "주간 한도 \(Int(wu.rounded()))% — \(longDur(weekly?.secondsToReset)) 후 리셋. 큰 작업은 리셋 후가 안전해요.\(projectNote)"))
            }
        }

        // 4.5) Session-to-session imbalance — the "몰아쓰고 나서 못 씀" (or reverse)
        //      pattern: compare the two most recently COMPLETED sessions (recent
        //      rhythm — within the ~12h `UsageHistory` retains, not strictly "오늘"
        //      since that can span into the previous calendar day late at night),
        //      named "두 세션 전" / "지난 세션" so neither is mistaken for the LIVE
        //      session. Silent when they're roughly even — most days ARE — so this
        //      only speaks up when the two neighbors genuinely swing against each
        //      other. A 3+-session alternating streak gets called out as a
        //      repeating habit rather than a one-off.
        if recentSessionRecaps.count >= 2 {
            let prev = recentSessionRecaps[recentSessionRecaps.count - 2]
            let last = recentSessionRecaps[recentSessionRecaps.count - 1]
            let prevShape = SessionCoach.shape(prev)
            let lastShape = SessionCoach.shape(last)
            let streakNote = SessionCoach.isAlternatingStreak(recentSessionRecaps)
                ? " 최근 계속 이런 식으로 왔다갔다 하고 있어요 — 습관이 된 것 같아요."
                : ""
            if prevShape == .aggressive, lastShape == .idle {
                var text = "두 세션 전엔 한도를 거의 다 썼는데(최고 \(Int(prev.peak.rounded()))%) 지난 세션은 \(Int(last.leftover.rounded()))%P 남기고 끝났어요. "
                    + "몰아쓴 뒤 움츠러드는 패턴이니, 다음엔 좀 더 고르게 나눠 써도 됩니다."
                // Ground the reassurance in the LIVE session, not just generic
                // advice — a fresh, calm window is the actual reason not to worry.
                // Only when the live session is CONFIRMED calm (.safe/.idle), not
                // merely "not yet known to be atRisk" (.measuring has no signal yet),
                // and neither limit is past what the headline calls safe, or on pace to
                // end nearly spent: "아직 85%밖에" isn't room, nor is 20% heading for 95%,
                // nor a fresh session in a week that's nearly gone.
                func hasRoom(_ util: Double?, _ p: Projection?) -> Bool {
                    util.map { WindowRisk(utilization: $0, projection: p, imminentWindow: 0).tier == .safe } ?? true
                }
                if let u = sessionUtil, let s = session, s.verdict == .safe || s.verdict == .idle,
                   !s.endsNearlySpent, !weeklyBinding, hasRoom(u, s), hasRoom(weeklyUtil, weekly) {
                    text += " 지금 세션은 아직 \(Int(u.rounded()))%밖에 안 썼으니 편하게 쓰세요."
                }
                tips.append(AdviceTip(kind: .sessionImbalance, level: .info, icon: "arrow.up.arrow.down",
                    text: text + streakNote))
            } else if prevShape == .idle, lastShape == .aggressive {
                let text = "두 세션 전엔 최고 \(Int(prev.peak.rounded()))%만 쓰고 끝났는데 지난 세션은 한도에 바짝 붙었어요. "
                    + "아낀 만큼 몰아 쓴 거면 괜찮지만, 아니라면 페이스를 확인해보세요."
                tips.append(AdviceTip(kind: .sessionImbalance, level: .warn, icon: "arrow.up.arrow.down",
                    text: text + streakNote))
            }
        }

        // 5) Cost-heavy model — concrete dollars + the exact multiplier.
        let active = models.filter { $0.requests > 0 && $0.cost > 0 }
        let totalCost = active.reduce(0.0) { $0 + $1.cost }
        if active.count >= 2, totalCost > 0.01 {
            func costPerTurn(_ m: ModelWindowUsage) -> Double { m.cost / Double(m.requests) }
            if let top = active.max(by: { $0.cost < $1.cost }),
               let light = active.min(by: { costPerTurn($0) < costPerTurn($1) }),
               top.model != light.model, costPerTurn(light) > 0 {
                let share = top.cost / totalCost
                let mult = costPerTurn(top) / costPerTurn(light)
                if share >= 0.55, mult >= 1.8 {
                    let multText = mult >= 100 ? "100배 넘게" : "약 \(Int(mult.rounded()))배"
                    tips.append(AdviceTip(kind: .costModel, level: .info, icon: "arrow.left.arrow.right",
                        text: "비용의 \(Int((share * 100).rounded()))%가 \(top.model)(\(Fmt.usd(top.cost)))에서 나와요. "
                            + "가벼운 작업만 \(light.model)로 옮기면 턴당 \(multText) 아낍니다."))
                }
            }
        }

        // 6) Nothing urgent → a watch note or reassurance.
        if tips.isEmpty {
            if let su = sessionUtil, RiskTier.isNearLimit(su, warnThreshold: t) {
                var trend = ""
                if let s = session, s.verdict == .safe, s.ratePerHour > 0 {
                    trend = " (\(rate(s.ratePerHour))로 오르는 중)"
                }
                tips.append(AdviceTip(kind: .watch, level: .info, icon: "eye",
                    text: "세션 \(Int(su.rounded()))% 사용 중\(trend) — 추세를 잠시 지켜보세요."))
            } else if let wu = weeklyUtil, weeklyBinding {
                // Below the warn threshold, so not worth a warning — but no "더 써도 됩니다" either.
                // Well short of the limit, "20%" alone doesn't say why: name where the pace ends.
                let end = RiskTier.isNearLimit(wu, warnThreshold: t) ? nil : weekly?.projectedAtReset
                tips.append(AdviceTip(kind: .watch, level: .info, icon: "eye",
                    text: "주간 \(Int(wu.rounded()))% 사용 중 — "
                        + (end.map { "이 속도면 리셋까지 거의 다 써요(~\(Int($0.rounded()))%)." }
                            ?? "추세를 잠시 지켜보세요.")))
            } else if let s = session, s.verdict == .safe || s.verdict == .idle {
                let text = (s.projectedAtReset ?? 0) >= 90
                    ? "거의 다 쓰는 페이스 — 리셋까지 한도를 알뜰하게 쓰고 있어요."
                    : "지금 페이스 여유 있어요 — 리셋 전에 더 써도 됩니다."
                tips.append(AdviceTip(kind: .healthy, level: .good, icon: "checkmark.circle.fill", text: text))
            }
        }

        return Array(tips.prefix(3))
    }
}
