import Foundation

/// "Can I keep working?" math for the session window — translates the burn-rate
/// projection into concrete working-time and a wall-clock block time, so the answer
/// is "you've got ~1h50m, you'll block around 14:25" instead of an abstract %/h.
enum SessionCoach {
    struct WorkBudget: Equatable {
        let workableSeconds: TimeInterval   // how long you can keep working from now
        let willBlock: Bool                 // you'll hit 100% before the window resets
        let blockAt: Date?                  // wall-clock block time (willBlock only)
        let resetAt: Date?
        /// You're already at the cap right now.
        var blockedNow: Bool { willBlock && workableSeconds <= 0 }
    }

    /// How much working-time the current session has left.
    /// - `.atRisk`  → until you hit 100% (you'll block before reset).
    /// - `.safe`/`.idle` → until reset (you won't block; the allowance refreshes).
    /// - `.measuring` or no data → nil (not enough signal yet).
    static func workBudget(session: Projection?, util: Double?, resetsAt: Date?, now: Date) -> WorkBudget? {
        guard let util else { return nil }
        if util >= 100 {
            return WorkBudget(workableSeconds: 0, willBlock: true, blockAt: now, resetAt: resetsAt)
        }
        guard let s = session else { return nil }
        let toReset = resetsAt.map { $0.timeIntervalSince(now) }
        switch s.verdict {
        case .atRisk:
            guard let ttf = s.timeToFull, ttf > 0 else { return nil }
            return WorkBudget(workableSeconds: ttf, willBlock: true,
                              blockAt: now.addingTimeInterval(ttf), resetAt: resetsAt)
        case .safe, .idle:
            guard let tr = toReset, tr > 0 else { return nil }
            return WorkBudget(workableSeconds: tr, willBlock: false, blockAt: nil, resetAt: resetsAt)
        case .measuring:
            return nil
        }
    }

    /// Whether the week could run out within `span`, i.e. before the session does. Judged
    /// at the weekly pace, but at no less than the fastest rise `combinedWeekly` still
    /// ignores: what it falls back to is an average with the nights in it, and actual
    /// work goes faster (98% read as "3h left" with a 2h session about to finish it).
    static func weekMayEndFirst(weekly: LimitWindow, projection: Projection?, within span: TimeInterval,
                                now: Date) -> Bool {
        let hours = min(span, weekly.resetsAt?.timeIntervalSince(now) ?? span) / 3600
        let rate = max(projection?.ratePerHour ?? 0, Projection.burstMinRate)
        return 100 - weekly.utilization < rate * hours
    }

    /// Whether a nearly used-up session could still run out before its reset. Its pace
    /// covers only the last 45 min, so after a rest it says nothing about the work ahead.
    /// Then go by the session as a whole: used faster than the even line (20%/h, about
    /// what real work measured), what's left won't last to the reset either.
    static func sessionMayEndFirst(utilization: Double, projection: Projection?) -> Bool {
        guard RiskTier.forFraction(utilization / 100) == .danger, let p = projection,
              p.verdict == .idle || p.verdict == .safe, p.ratePerHour < Projection.burstMinRate,
              let even = Pace.elapsedFraction(windowSeconds: 5 * 3600, secondsToReset: p.secondsToReset)
        else { return false }
        return utilization / 100 > even
    }

    /// The week is what you'd hit first: near its limit, on pace to run out, or on pace to
    /// end nearly spent, when the extra work itself would use it up. One rule for the
    /// lines, the advice and the alerts, so none of them pushes more use next to a badge
    /// saying "주간 88% 사용 — 한도에 가까워요" or a weekly line saying "리셋까지 거의 다 씀".
    static func isWeeklyBinding(utilization: Double?, projection: Projection?, warnThreshold: Double) -> Bool {
        projection?.verdict == .atRisk || projection?.endsNearlySpent == true
            || (utilization.map { RiskTier.isNearLimit($0, warnThreshold: warnThreshold) } ?? false)
    }

    /// Context size above which each turn eats a notable chunk of the limit, so
    /// `/compact` or a fresh session is worth suggesting. Was 120k (60% of a 200k
    /// window), but with 1M-context models 95% of real turns sat above it (median
    /// ~290k) — a warning that's always on gets ignored. 36% of main-thread re-reads
    /// came from context beyond 300k, 16% from beyond 500k.
    static let heavyContextTokens = 300_000
    /// The stronger tier: past this, /compact or a fresh conversation clearly pays.
    static let veryHeavyContextTokens = 500_000

    // MARK: - Efficiency (spend less per unit of work)

    /// Estimated share of the session limit that ONE more exchange costs, from the
    /// current conversation size. The window's measured tokens map to its utilization%
    /// (impliedLimit = windowTokens / util), and the next turn reads ~contextTokens, so
    /// perExchange% = contextTokens · util / windowTokens. An estimate (token accounting
    /// is approximate), but it makes the context→burn lever tangible.
    static func perExchangeLimitPct(contextTokens: Int, windowTokens: Int, sessionUtil: Double) -> Double? {
        guard contextTokens > 0, windowTokens > 0, sessionUtil > 0 else { return nil }
        return Double(contextTokens) * sessionUtil / Double(windowTokens)
    }

    /// A recap of the most-recently-completed session window (the segment just before
    /// the latest reset), for the "how did I spend it?" learning loop.
    struct Recap: Equatable {
        let peak: Double      // highest utilization reached
        let endedAt: Double   // utilization right before the reset
        var blocked: Bool { peak >= 99 }              // hit the cap (≈ got blocked)
        var leftover: Double { max(0, 100 - endedAt) } // allowance left unused at reset
    }

    /// Every COMPLETED session segment within `maxAge` (each demarcated by a
    /// downward jump = reset), oldest → newest — the raw material for spotting a
    /// feast/famine pattern across today's sessions (see `Advice`'s
    /// `.sessionImbalance` tip). The still-in-progress segment (no reset since) is
    /// excluded, same as `lastSessionRecap`. Empty until at least one session has
    /// completed within `maxAge`. Default matches `UsageHistory`'s own retention
    /// (~12h) — asking for more than that would just find nothing older anyway.
    static func recentSessionRecaps(samples: [UsageSample], now: Date, maxAge: TimeInterval = 12 * 3600) -> [Recap] {
        let pts = samples.compactMap { s in s.session.map { (s.at, $0) } }
            .filter { now.timeIntervalSince($0.0) <= maxAge && $0.0 <= now }
            .sorted { $0.0 < $1.0 }
        guard pts.count >= 2 else { return [] }
        var segments: [[Double]] = [[pts[0].1]]
        for i in 1..<pts.count {
            if pts[i].1 + Projection.resetDrop < pts[i - 1].1 { segments.append([]) }
            segments[segments.count - 1].append(pts[i].1)
        }
        guard segments.count >= 2 else { return [] }   // no completed session yet — only the in-progress one
        return segments.dropLast().map { seg in Recap(peak: seg.max() ?? 0, endedAt: seg.last ?? 0) }
    }

    /// Coarse shape of one completed session, by peak — the same split `Advice`
    /// uses for its imbalance check, pulled out so streak detection can reuse it.
    enum RecapShape { case aggressive, idle, even }
    static func shape(_ r: Recap) -> RecapShape {
        if r.blocked || r.peak >= 90 { return .aggressive }
        if r.peak < 55 { return .idle }
        return .even
    }

    /// True when the most recent `minRun` sessions strictly alternate between
    /// aggressive and idle (either direction) — a repeating habit, not a single
    /// swing. `.even` sessions anywhere in the run break the streak.
    static func isAlternatingStreak(_ recaps: [Recap], minRun: Int = 3) -> Bool {
        guard recaps.count >= minRun else { return false }
        let tail = recaps.suffix(minRun).map(shape)
        guard tail.allSatisfy({ $0 != .even }) else { return false }
        return zip(tail, tail.dropFirst()).allSatisfy { $0 != $1 }
    }

    /// The most recently completed session window (the segment just before the
    /// latest reset), for the "how did I spend it?" learning loop. nil until at
    /// least one session has completed within `maxAge`.
    static func lastSessionRecap(samples: [UsageSample], now: Date, maxAge: TimeInterval = 12 * 3600) -> Recap? {
        recentSessionRecaps(samples: samples, now: now, maxAge: maxAge).last
    }

    /// `weeklyBinding`: more use then would only have come out of a week that's short.
    static func recapText(_ r: Recap, weeklyBinding: Bool = false) -> String {
        if r.blocked { return "지난 세션: 한도를 끝까지 썼어요 (막혔을 수 있음)" }
        if r.peak >= 85 { return "지난 세션: 한도 \(Int(r.peak.rounded()))%까지 — 알뜰하게 썼어요" }
        if r.peak < 55 {
            return "지난 세션: 최고 \(Int(r.peak.rounded()))% — \(Int(r.leftover.rounded()))%P 남기고 리셋"
                + (weeklyBinding ? "" : ", 더 써도 됐어요")
        }
        return "지난 세션: 최고 \(Int(r.peak.rounded()))% 사용"
    }

    /// One-glance efficiency verdict for the CURRENT session: are you on track to use
    /// the allowance fully (no waste) AND without blocking (no over-pacing)?
    enum EfficiencyVerdict: Equatable {
        case optimal, fair, underusing, overpacing, idle, measuring
        var label: String {
            switch self {
            case .optimal:    return "최적"
            case .fair:       return "양호"
            case .underusing: return "여유 낭비"
            case .overpacing: return "과속"
            case .idle:       return "쉬는 중"
            case .measuring:  return "측정 중"
            }
        }
        var showsPill: Bool { self != .measuring }
    }

    /// `weeklyBinding`: how full the session gets no longer matters — room left over isn't
    /// wasted, and filling it isn't the goal. No praise at all if the week
    /// (`weekMayEndFirst`) or the session itself may run out before the reset.
    static func efficiency(util: Double?, projection: Projection?, weeklyBinding: Bool = false,
                           weekMayEndFirst: Bool = false) -> EfficiencyVerdict {
        guard let p = projection else { return .measuring }
        switch p.verdict {
        case .atRisk:    return .overpacing
        case .idle:      return .idle
        case .measuring: return .measuring
        case .safe:
            if weekMayEndFirst || sessionMayEndFirst(utilization: util ?? 0, projection: p) { return .measuring }   // no pill
            if weeklyBinding { return .fair }
            let proj = p.projectedAtReset ?? util ?? 0
            if proj >= 80 { return .optimal }
            if proj >= 55 { return .fair }
            return .underusing
        }
    }
}
