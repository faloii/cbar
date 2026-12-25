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
    /// this after the drop, it's read as a reset.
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

    /// Weekly % handed back by mid-window rescales in the window ending at `resetsAt`.
    /// The $ per 1% held steady across one (measured: $11.2 before 96% → 46%, $14.1
    /// after), so it's use credited back, not a bigger limit: the window's whole cost
    /// was spent on the live % PLUS this.
    static func creditedPct(samples: [UsageSample], resetsAt: Date) -> Double {
        let start = resetsAt.addingTimeInterval(-7 * 86400)
        let vals = samples.filter { $0.at >= start && $0.at < resetsAt }
            .sorted { $0.at < $1.at }.compactMap(\.weekly)
        // A drop to near 0 is the real reset showing up late, not a credit.
        return zip(vals, vals.dropFirst())
            .filter { $0 - $1 >= rescaleDrop && $1 >= resetFloor }
            .reduce(0) { $0 + $1.0 - $1.1 }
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
