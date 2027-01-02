import Foundation

/// One per-model weekly cap (Fable on Max/Ultra: up to 50% of the weekly limit),
/// with its own pace and whether it runs out BEFORE the all-model weekly limit.
/// Only a cap that binds first needs its own warnings: while the weekly limit is
/// the tighter one, the weekly alerts and tips already cover that model too.
struct ScopedCapStatus: Equatable, Identifiable {
    var id: String { cap.model }
    let cap: ScopedWeeklyLimit
    /// Average-pace projection of the cap's own % since the week started (or was
    /// restarted from ~0 mid-week, assumed to clear the caps too). The plan
    /// reports the cap's % only as a point reading (no history), so it's paced, not
    /// burst-blended like the weekly ring.
    let projection: Projection
    /// What's left of the cap is less than what's left of the weekly limit — this
    /// model stops first while the other models keep working.
    let bindsFirst: Bool

    static let windowSeconds: TimeInterval = 7 * 24 * 3600

    /// On pace to fill before its reset, and sooner than the week does. `bindsFirst` only
    /// compares what's left: at weekly 80% / Fable 75% less is left of the cap, yet the
    /// week fills in 18h and the cap in 24h. Anything saying the cap runs out first, or
    /// that only its model will stop, needs this.
    func fillsFirst(weekly: Projection?) -> Bool {
        guard bindsFirst, projection.verdict == .atRisk, let full = projection.timeToFull else { return false }
        if let w = weekly, w.verdict == .atRisk, let weekFull = w.timeToFull, weekFull <= full { return false }
        return true
    }

    var risk: WindowRisk {
        WindowRisk(utilization: cap.window.utilization, projection: projection, imminentWindow: 24 * 3600)
    }

    static func evaluate(scoped: [ScopedWeeklyLimit], weekly: LimitWindow?, now: Date,
                         restartedAt: Date? = nil) -> [ScopedCapStatus] {
        // Unknown weekly limit → nothing to compare against, so no cap "binds first".
        let weeklyUtil = weekly.flatMap { $0.expired(asOf: now) ? nil : $0.utilization }
        return scoped.filter { !$0.window.expired(asOf: now) }.map { s in
            // Without the cap's size, compare fill levels: a cap fuller than the
            // weekly limit runs out first at any shared pace.
            let binds = weeklyUtil.map { u in
                s.remainingPctOfWeekly(weeklyUtil: u).map { $0 < 100 - u } ?? (s.window.utilization > u)
            } ?? false
            let p = Projection.paced(util: s.window.utilization, resetsAt: s.window.resetsAt,
                                     windowSeconds: windowSeconds, now: now, startedAt: restartedAt)
            return ScopedCapStatus(cap: s, projection: p, bindsFirst: binds)
        }
    }
}
