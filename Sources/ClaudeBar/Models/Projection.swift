import Foundation

/// Pacing math for "land near 100% right at reset, spread evenly".
enum Pace {
    /// %/h you'd need to burn from now to reach 100% exactly at reset — the steady
    /// rate that fully uses the window without blocking early. nil when the reset is
    /// past/imminent or you're already full.
    static func sustainableRate(util: Double, secondsToReset: TimeInterval?) -> Double? {
        guard let s = secondsToReset, s > 60, util < 100 else { return nil }
        return (100 - util) / (s / 3600)
    }

    /// Fraction of the window elapsed (0…1) — where the even-usage line sits *now*,
    /// i.e. the % you'd be at if pacing linearly to 100% at reset. nil if unknown.
    static func elapsedFraction(windowSeconds: TimeInterval, secondsToReset: TimeInterval?) -> Double? {
        guard let s = secondsToReset, windowSeconds > 0 else { return nil }
        return min(1, max(0, (windowSeconds - s) / windowSeconds))
    }
}

/// One point in the recorded usage time-series.
struct UsageSample: Codable, Equatable {
    let at: Date
    let session: Double?
    let weekly: Double?
}

enum PaceVerdict: Equatable {
    case measuring   // not enough data yet
    case idle        // not meaningfully burning
    case safe        // burning, but the window resets before you'd hit 100%
    case atRisk      // at this rate you hit 100% *before* the window resets
}

/// Blends raw utilization (the green/amber/60/85%-tier split `MeterBar` already
/// used) with the pace projection, taking whichever is more severe. A ring at
/// 49% raw is "green" by percentage alone, but if the pace projection says
/// you're on track to blow through the cap before reset, showing green next
/// to an orange/red pace warning elsewhere on the same card is misleading —
/// so an at-risk pace can escalate the color even when the raw % is still low.
enum RiskTier: Int, Comparable, Equatable {
    case safe, caution, danger
    static func < (l: RiskTier, r: RiskTier) -> Bool { l.rawValue < r.rawValue }

    static func forFraction(_ fraction: Double) -> RiskTier {
        switch fraction {
        case ..<0.6:  return .safe
        case ..<0.85: return .caution
        default:      return .danger
        }
    }

    /// So close to the limit that nothing may push more use: what the badge calls
    /// "한도에 가까워요", or the user's own warn threshold if that's lower.
    static func isNearLimit(_ utilization: Double, warnThreshold: Double) -> Bool {
        utilization >= warnThreshold || forFraction(utilization / 100) == .danger
    }

    /// `imminentWindow`: how soon "on track to exhaust" counts as `.danger`
    /// rather than merely `.caution` — pass a short window for a short limit
    /// window (the 5h session ring) and a longer one for a long one (a day,
    /// for the 7-day weekly ring), so "imminent" scales with the window itself.
    static func forPace(_ projection: Projection?, imminentWindow: TimeInterval) -> RiskTier {
        guard let p = projection, p.verdict == .atRisk, let ttf = p.timeToFull else { return .safe }
        return ttf <= imminentWindow ? .danger : .caution
    }

    static func combined(fraction: Double, projection: Projection?, imminentWindow: TimeInterval) -> RiskTier {
        max(forFraction(fraction), forPace(projection, imminentWindow: imminentWindow))
    }
}

/// One live window's risk, plus WHY it's at that tier — the ring color, the status
/// badge and the menu-bar tint all read this, so they can't disagree.
struct WindowRisk: Equatable {
    let tier: RiskTier
    /// The pace verdict alone reaches `tier` (vs. raw usage alone) — decides whether
    /// the headline says "이 속도면…" or just states how much is used.
    let paceDriven: Bool
    /// Whether the pace can be judged yet — a week's can't for its first 6h, and until
    /// then nothing may say it lasts.
    let paceKnown: Bool
    let utilization: Double
    /// Already used up: there's no pace left to warn about.
    var isFull: Bool { utilization >= 100 }

    init(utilization: Double, projection: Projection?, imminentWindow: TimeInterval) {
        let pace = RiskTier.forPace(projection, imminentWindow: imminentWindow)
        let tier = max(RiskTier.forFraction(min(1, max(0, utilization / 100))), pace)
        self.tier = tier
        self.paceDriven = tier != .safe && pace >= tier
        self.paceKnown = projection.map { $0.verdict != .measuring } ?? false
        self.utilization = utilization
    }
}

/// The 플랜 한도 card's one-line headline, built from the session/weekly risks.
enum PlanStatus {
    /// `caps`: per-model caps that run out before the weekly limit ("Fable 전용") —
    /// without them the badge said "이번 주 안 막혀요" while Fable was about to stop.
    /// A limit that's already full is named as such, not as one that "will" run out: a
    /// full session/weekly blocks everything, a full cap only its own model — so then a
    /// session or weekly at the same tier still gets its warning in the same line.
    static func headline(session: WindowRisk?, weekly: WindowRisk?,
                         caps: [(String, WindowRisk)] = []) -> (tier: RiskTier, text: String) {
        func names(_ l: [(String, WindowRisk)]) -> String { l.map(\.0).joined(separator: "·") }
        let shared = [("세션", session), ("주간", weekly)].compactMap { n, r in r.map { (n, $0) } }
        let full = shared.filter(\.1.isFull)
        guard full.isEmpty else { return (.danger, "\(names(full)) 한도를 다 썼어요. 리셋까지 막혀요") }
        let fullCaps = caps.filter(\.1.isFull)
        let named = shared + caps.filter { !$0.1.isFull }
        let tier = named.map(\.1.tier).max() ?? .safe
        if !fullCaps.isEmpty, tier != .danger {
            return (.danger, "\(names(fullCaps)) 한도를 다 썼어요. 다른 모델은 쓸 수 있어요")
        }
        let lead = fullCaps.isEmpty ? "" : "\(names(fullCaps)) 한도는 다 썼고, "
        guard tier != .safe else {
            return (.safe, weekly?.paceKnown == true ? "지금 페이스면 오늘·이번 주 안 막혀요" : "지금 페이스면 오늘은 안 막혀요")
        }
        let worst = named.filter { $0.1.tier == tier }
        // Blame the pace only when the pace is what put it here — a 72% window used at
        // a perfectly fine rate is "used a lot", not "going too fast" (the line under
        // the rings would otherwise say "딱 좋은 속도" right below a pace warning).
        let paced = worst.filter { $0.1.paceDriven }
        if !paced.isEmpty {
            let subject = names(paced)
            return (tier, tier == .danger ? "\(lead)\(subject)이 이 속도면 리셋 전에 소진돼요"
                                          : "\(subject) 페이스 주의 — 리셋 전에 빠듯할 수 있어요")
        }
        let used = worst.map { "\($0.0) \(Int($0.1.utilization.rounded()))%" }.joined(separator: " · ")
        return (tier, tier == .danger ? "\(lead)\(used) 사용 — 한도에 가까워요" : "\(used) 사용 — 여유가 줄었어요")
    }
}

/// Burn-rate projection for a single limit window, derived from recent samples.
struct Projection: Equatable {
    let ratePerHour: Double          // percentage points per hour (>= 0)
    let timeToFull: TimeInterval?    // seconds until 100% at current rate, nil if not projecting
    let secondsToReset: TimeInterval?
    let verdict: PaceVerdict
    /// Projected utilization (%) at reset time at the current rate — answers the
    /// other half of "limit awareness": will I actually use my full allowance
    /// before it resets, or leave headroom on the table? May exceed 100 when
    /// `.atRisk` (you'd be blocked before reset). nil when there's no rate yet.
    var projectedAtReset: Double? = nil

    /// `timeToFull` shortfall before reset, i.e. how long you'd be blocked. nil unless `.atRisk`.
    var blockedBy: TimeInterval? {
        guard verdict == .atRisk, let f = timeToFull, let r = secondsToReset else { return nil }
        return max(0, r - f)
    }

    /// Unused headroom (%) you're on track to leave at reset; nil if unknown.
    /// Meaningful only when not `.atRisk` (otherwise you hit the cap early).
    var headroomAtReset: Double? {
        guard let p = projectedAtReset else { return nil }
        return max(0, 100 - p)
    }

    /// On pace to end the window nearly spent, so there's nothing left over to fill.
    var endsNearlySpent: Bool { (projectedAtReset ?? 0) >= 90 }

    static let measuring = Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: nil, verdict: .measuring)

    /// Lookback for the slope; only samples this recent are used.
    static let lookback: TimeInterval = 45 * 60
    /// Below this %/h we treat the window as not actively burning.
    static let idleEpsilon = 0.5
    /// A drop larger than this between consecutive samples marks a window reset.
    static let resetDrop = 3.0

    /// Pace projection for a FIXED-bucket window (e.g. weekly): uses the realized
    /// average rate since the window started — not a short burst — so a momentary
    /// spike doesn't extrapolate to an absurd "runs out in 12h" for a barely-used week.
    /// `windowSeconds` is the bucket length (7d for weekly); reset marks the bucket end.
    /// `credited`: % a mid-window rescale handed back (`PlanFitSignal.creditedPct`).
    /// It was burned in the elapsed time too, so it counts toward the rate — but not
    /// toward what's used now.
    /// `startedAt`: when this meter was restarted from ~0 mid-window; the average runs
    /// from there once enough time has passed to judge it.
    static func paced(util: Double, resetsAt: Date?, windowSeconds: TimeInterval, now: Date,
                      credited: Double = 0, startedAt: Date? = nil) -> Projection {
        guard let reset = resetsAt else { return .measuring }
        let secondsToReset = reset.timeIntervalSince(now)
        var elapsed = windowSeconds - secondsToReset
        if let sinceRestart = startedAt.map({ now.timeIntervalSince($0) }), sinceRestart >= pacedMinElapsed {
            elapsed = min(elapsed, sinceRestart)
        }
        guard elapsed >= pacedMinElapsed else {   // too early in the bucket to judge a pace
            return Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: secondsToReset, verdict: .measuring)
        }
        guard util > 0 else {
            return Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: secondsToReset, verdict: .idle)
        }
        let ratePerHour = (util + credited) / (elapsed / 3600)
        let timeToFull = ratePerHour > 0 ? (max(0, 100 - util) / ratePerHour) * 3600 : nil
        var verdict: PaceVerdict = .safe
        if let f = timeToFull, secondsToReset > 0, f < secondsToReset { verdict = .atRisk }
        let projected = util + ratePerHour * (max(0, secondsToReset) / 3600)
        return Projection(ratePerHour: ratePerHour, timeToFull: timeToFull, secondsToReset: secondsToReset,
                          verdict: verdict, projectedAtReset: projected)
    }

    /// `points` are (time, utilization%) for ONE window, any order.
    static func compute(points: [(Date, Double)], resetsAt: Date?, now: Date) -> Projection {
        let secondsToReset = resetsAt.map { $0.timeIntervalSince(now) }

        // Recent, sorted oldest→newest.
        let recent = points
            .filter { now.timeIntervalSince($0.0) <= lookback && $0.0 <= now }
            .sorted { $0.0 < $1.0 }

        // Use only the segment after the most recent reset (a downward jump).
        var usable = recent
        if recent.count >= 2 {
            for i in stride(from: recent.count - 1, to: 0, by: -1) where recent[i].1 + resetDrop < recent[i - 1].1 {
                usable = Array(recent[i...])
                break
            }
        }
        guard usable.count >= 2, let first = usable.first, let last = usable.last else {
            return Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: secondsToReset, verdict: .measuring)
        }

        let hours = last.0.timeIntervalSince(first.0) / 3600
        guard hours > 0 else {
            return Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: secondsToReset, verdict: .measuring)
        }

        let rate = (last.1 - first.1) / hours
        guard rate > idleEpsilon else {
            return Projection(ratePerHour: max(0, rate), timeToFull: nil, secondsToReset: secondsToReset, verdict: .idle)
        }

        let remaining = max(0, 100 - last.1)
        let timeToFull = (remaining / rate) * 3600
        var verdict: PaceVerdict = .safe
        if let r = secondsToReset, timeToFull < r { verdict = .atRisk }
        let projected = secondsToReset.map { last.1 + rate * (max(0, $0) / 3600) }

        return Projection(ratePerHour: rate, timeToFull: timeToFull, secondsToReset: secondsToReset,
                          verdict: verdict, projectedAtReset: projected)
    }

    /// The live session's pace. None (`.measuring`) while the week is full: nothing can
    /// run, yet the last 45 min would go on reading as "곧 막힘" and, once flat, as
    /// "여유 있어요".
    static func session(points: [(Date, Double)], resetsAt: Date?, weekly: LimitWindow?, now: Date) -> Projection {
        compute(points: weekly?.isFull(asOf: now) == true ? [] : points, resetsAt: resetsAt, now: now)
    }

    /// Weekly projection that combines the realized whole-week average pace (`paced`,
    /// stable, ignores short bursts) with a short recent-burst trajectory (`compute`,
    /// the same ~45min-lookback math the session uses). `paced` alone has a blind spot
    /// early in the week — it refuses to judge a pace before 6h have elapsed (to avoid
    /// over-reacting to noise), so burning fast in the first few hours produces *no*
    /// signal until hour 6, often too late to react. `compute` catches that immediately.
    /// Whichever view is more urgent (`.atRisk` with the sooner time-to-full) wins;
    /// otherwise `paced` is the stable default.
    ///
    /// The burst override is limited to (a) that early blind spot, or (b) a burst
    /// that would actually exhaust the week within `burstImminentHorizon`. Mid-week,
    /// extrapolating a 30-minute sprint across the remaining DAYS is exactly the
    /// noise `paced` exists to ignore — doing so fired "주간 한도 곧 소진" on every
    /// focused stretch, then re-armed the moment it ended.
    static func combinedWeekly(points: [(Date, Double)], util: Double, resetsAt: Date?,
                               windowSeconds: TimeInterval, now: Date, credited: Double = 0) -> Projection {
        let paced = Projection.paced(util: util, resetsAt: resetsAt, windowSeconds: windowSeconds, now: now,
                                     credited: credited)
        let burst = Projection.compute(points: points, resetsAt: resetsAt, now: now)
        guard burst.verdict == .atRisk, let bf = burst.timeToFull,
              recentRise(points: points, now: now) >= burstMinRise else { return paced }
        let elapsed = resetsAt.map { windowSeconds - $0.timeIntervalSince(now) } ?? 0
        guard elapsed < pacedMinElapsed || bf <= burstImminentHorizon else { return paced }
        guard paced.verdict == .atRisk, let pf = paced.timeToFull else { return burst }
        return bf <= pf ? burst : paced
    }

    /// Utilization arrives as whole percents, so right after a weekly reset a single
    /// 0→1 step inside the 45-min lookback reads as several %/h — "주간 한도 곧 소진"
    /// fired at 1% and the week then sat at 1% for hours. A burst must show at least
    /// this many points of real rise before it may override `paced`.
    static let burstMinRise = 2.0
    /// The same floor as a pace (%/h): anything slower may be a rest plus rounding.
    static let burstMinRate = burstMinRise / (lookback / 3600)

    /// Rise across the lookback, counted only since the most recent reset drop.
    static func recentRise(points: [(Date, Double)], now: Date) -> Double {
        let recent = points.filter { now.timeIntervalSince($0.0) <= lookback && $0.0 <= now }
            .sorted { $0.0 < $1.0 }
        var start = 0
        for i in stride(from: recent.count - 1, to: 0, by: -1) where recent[i].1 + resetDrop < recent[i - 1].1 {
            start = i; break
        }
        guard recent.count - start >= 2 else { return 0 }
        return recent[recent.count - 1].1 - recent[start].1
    }

    /// Below this much elapsed time in a fixed bucket, `paced` won't judge a pace.
    static let pacedMinElapsed: TimeInterval = 6 * 3600
    /// A burst this close to exhausting the window is an emergency regardless of
    /// the longer-run average, so it may override `paced` at any point in the week.
    static let burstImminentHorizon: TimeInterval = 6 * 3600
}
