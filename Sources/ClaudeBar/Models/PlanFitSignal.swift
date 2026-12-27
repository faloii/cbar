import Foundation

/// Reads several weeks of weekly-limit peaks to suggest whether the current plan
/// tier looks like a good fit — consistently pegged near the ceiling suggests
/// upgrading, consistently low suggests a smaller (cheaper) plan would do.
/// Deliberately silent unless the pattern is unambiguous across every observed
/// week — a single unusual week (vacation, a crunch) shouldn't trigger a plan
/// suggestion, and this has no way to know your plan's price/tier, so it only
/// ever describes the PATTERN, never recommends a specific plan by name.
enum PlanFitSignal {
    enum Verdict: Equatable { case consistentlyHigh, consistentlyLow }
    struct Result: Equatable {
        let verdict: Verdict
        let weeksObserved: Int
        let avgPeakPct: Double
    }

    static let highThreshold = 90.0
    static let lowThreshold = 30.0
    static let minWeeks = 3

    /// `weeklyPeaks`: each COMPLETED week's peak weekly-utilization (0...100).
    /// The current, still-in-progress week must be excluded by the caller — its
    /// peak is necessarily an undercount and would bias toward "consistently low."
    static func evaluate(weeklyPeaks: [Double]) -> Result? {
        guard weeklyPeaks.count >= minWeeks else { return nil }
        let avg = weeklyPeaks.reduce(0, +) / Double(weeklyPeaks.count)
        if weeklyPeaks.allSatisfy({ $0 >= highThreshold }) {
            return Result(verdict: .consistentlyHigh, weeksObserved: weeklyPeaks.count, avgPeakPct: avg)
        }
        if weeklyPeaks.allSatisfy({ $0 <= lowThreshold }) {
            return Result(verdict: .consistentlyLow, weeksObserved: weeklyPeaks.count, avgPeakPct: avg)
        }
        return nil
    }

    /// A drop this large between two neighboring readings isn't usage going down —
    /// utilization only falls at a reset or when the plan rescales the week
    /// mid-window (seen: 82% → 36% with `resetsAt` unchanged).
    static let rescaleDrop = 20.0
    /// A real reset lands near 0; a rescale keeps real usage (36% above). Below
    /// this after the drop, it's read as a reset (which can also come mid-window,
    /// see `credits`).
    static let resetFloor = 15.0

    /// The latest mid-window rescale in one window's readings (oldest→newest): a
    /// drop of at least `rescaleDrop` between neighbors. Pass only the current
    /// window — a real reset at its start would otherwise count.
    static func lastRescale(_ pts: [(t: Date, v: Double)]) -> (at: Date, from: Double, to: Double)? {
        guard pts.count >= 2 else { return nil }
        for i in stride(from: pts.count - 1, to: 0, by: -1) where pts[i - 1].v - pts[i].v >= rescaleDrop {
            return (pts[i].t, pts[i - 1].v, pts[i].v)
        }
        return nil
    }

    /// The old week's reading can linger this long past the boundary, so a drop to
    /// near 0 only counts as mid-window when the reading before it came later.
    static let lateResetSlack: TimeInterval = 6 * 3600

    /// One mid-window drop: `before`/`after` are the times of the readings around it.
    private struct Credit {
        let before: Date, after: Date
        let pct: Double
        let toZero: Bool   // the week was restarted from ~0, not scaled down
    }

    /// Mid-window drops in the window ending at `resetsAt`, oldest first: a rescale
    /// (seen: 96% → 46%), or the week restarted from ~0 with `resetsAt` unchanged
    /// (seen: 91% → 4%, two days in).
    private static func credits(samples: [UsageSample], resetsAt: Date) -> [Credit] {
        let start = resetsAt.addingTimeInterval(-7 * 86400)
        let pts = samples.filter { $0.at >= start && $0.at < resetsAt }
            .sorted { $0.at < $1.at }.compactMap { s in s.weekly.map { (at: s.at, v: $0) } }
        return zip(pts, pts.dropFirst()).compactMap { a, b in
            let toZero = b.v < resetFloor
            guard a.v - b.v >= rescaleDrop,
                  !toZero || a.at.timeIntervalSince(start) >= lateResetSlack else { return nil }
            return Credit(before: a.at, after: b.at, pct: a.v - b.v, toZero: toZero)
        }
    }

    /// Weekly % handed back mid-window in the window ending at `resetsAt`, optionally
    /// only by drops seen at or after `since`. The $ per 1% held steady across one
    /// (measured: $11.2 before 96% → 46%, $14.1 after), so it's use credited back, not
    /// a bigger limit: the window's whole cost was spent on the live % PLUS this.
    static func creditedPct(samples: [UsageSample], resetsAt: Date, since: Date = .distantPast) -> Double {
        credits(samples: samples, resetsAt: resetsAt).filter { $0.after >= since }.reduce(0) { $0 + $1.pct }
    }

    /// When the window ending at `resetsAt` was last restarted from ~0 mid-week; nil
    /// if it wasn't. It's the last reading before the drop, so everything on the meter
    /// now accrued after it.
    static func restartedAt(samples: [UsageSample], resetsAt: Date) -> Date? {
        credits(samples: samples, resetsAt: resetsAt).last(where: \.toZero)?.before
    }

    /// Buckets weekly-utilization samples into 7-day weeks and takes each week's
    /// peak. With the live `resetsAt`, the buckets end on the real reset boundaries
    /// (the weekly window is a fixed 7-day bucket, so past boundaries are that
    /// minus whole weeks); without it they fall back to "weeks ago from now".
    /// Excludes week 0 (the current, in-progress week).
    ///
    /// A big drop inside a bucket splits it:
    ///  • a rescale (lands at/above `resetFloor`) — readings before it are on
    ///    another scale, so the peak restarts there;
    ///  • a real reset (lands near 0) — the bucket edge is off from the real week
    ///    (fallback anchor, or a reset hour that moved). Early in the bucket, what
    ///    came before is last week's tail → restart; late in it, what comes after
    ///    is next week's start → stop counting.
    static func weeklyPeaks(samples: [UsageSample], now: Date, weeks: Int, resetsAt: Date? = nil) -> [Double] {
        let week: TimeInterval = 7 * 86400
        let anchor = resetsAt.flatMap { $0 > now ? $0 : nil } ?? now
        var peaks = [Double?](repeating: nil, count: weeks)
        var last = [Double?](repeating: nil, count: weeks)
        var closed = [Bool](repeating: false, count: weeks)
        for s in samples.sorted(by: { $0.at < $1.at }) {
            guard let u = s.weekly, s.at <= now else { continue }
            let age = anchor.timeIntervalSince(s.at)
            let w = Int(age / week)
            guard w >= 0, w < weeks, !closed[w] else { continue }
            defer { last[w] = u }
            if let prev = last[w], prev - u >= rescaleDrop {
                let lateInBucket = age - Double(w) * week < week / 2
                if u < resetFloor, lateInBucket {
                    closed[w] = true
                    continue
                }
                peaks[w] = u
            } else {
                peaks[w] = max(peaks[w] ?? 0, u)
            }
        }
        return (1..<weeks).compactMap { peaks[$0] }
    }
}
