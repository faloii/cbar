import Foundation

/// Raw token counts for a single Claude request (one assistant turn).
struct TokenCounts: Equatable {
    var input = 0
    var output = 0
    var cacheWrite = 0   // cache_creation_input_tokens
    var cacheRead = 0    // cache_read_input_tokens

    /// Tokens that count toward the headline "billable" number we show in the bar.
    var total: Int { input + output + cacheWrite + cacheRead }

    /// "New work" tokens — everything except cache reads (which re-read prior context).
    var fresh: Int { input + output + cacheWrite }

    static func + (lhs: TokenCounts, rhs: TokenCounts) -> TokenCounts {
        TokenCounts(input: lhs.input + rhs.input,
                    output: lhs.output + rhs.output,
                    cacheWrite: lhs.cacheWrite + rhs.cacheWrite,
                    cacheRead: lhs.cacheRead + rhs.cacheRead)
    }

    static func += (lhs: inout TokenCounts, rhs: TokenCounts) { lhs = lhs + rhs }
}

/// Tokens grouped by model, with an estimated cost.
struct ModelUsage: Identifiable {
    var id: String { model }
    let model: String
    var tokens: TokenCounts
    var cost: Double
}

/// Per-model usage within the 5-hour window, including request count (for burn math).
struct ModelWindowUsage: Identifiable {
    var id: String { model }
    let model: String
    var tokens: TokenCounts
    var cost: Double
    var requests: Int
    /// How much of `tokens.cacheWrite` used the 1-hour TTL (billed at 2× input) —
    /// needed to price the same tokens on another model.
    var hourCacheWrite = 0
}

/// One project's share of the last 7 days of usage — "which project is eating the
/// weekly limit?" so a user juggling several projects can see where to defer work.
struct ProjectWeeklyUsage: Identifiable {
    var id: String { project }
    let project: String
    let tokens: Int
    let cost: Double                    // trailing 7 days
    /// Cost inside the plan's live weekly window (reset − 7d → now) — what the
    /// weekly % actually measures. nil when that window isn't known.
    var limitWindowCost: Double? = nil
}

/// One recent conversation's usage, for the per-session model breakdown.
struct SessionStat: Identifiable {
    var id: String { sessionId }
    let sessionId: String
    let project: String           // working-dir basename, or "기타"
    let cost: Double
    let requests: Int
    let models: [String]          // distinct models used, by cost desc (first = dominant)
    let lastActivity: Date
    /// This session's own re-read share across all its turns (see `CacheEfficiency`)
    /// and the context size of its most recent turn — lets you spot WHICH
    /// conversation is worth /compact-ing, not just the account-wide 5h aggregate.
    let cacheReadShare: Double     // 0...1
    let lastContextTokens: Int
}

/// Everything the UI needs for one refresh.
struct UsageSnapshot {
    var generatedAt = Date()
    /// When the session logs (window/today/per-conversation figures) were last
    /// actually scanned — `generatedAt` advances on every cheap refresh too, but
    /// the session-log fields may have been carried over from an older scan.
    var sessionLogsScannedAt: Date?
    /// Model ids seen in the last 7 days that the price table doesn't know —
    /// their cost (and every per-model share) is a fallback guess.
    var unpricedModels: [String] = []

    // Rolling 5-hour window (Claude's session-limit window).
    var windowTokens = TokenCounts()
    var windowCost = 0.0
    var windowByModel: [ModelWindowUsage] = []
    /// When the oldest request in the current window ages past 5h — i.e. when
    /// the window first starts to free up. `nil` when the window is empty.
    var windowResetAt: Date?

    /// Recent conversations (by cost), for the per-session model breakdown.
    var recentSessions: [SessionStat] = []

    /// Per-project usage over the last 7 days, sorted by cost desc — "which project
    /// is eating the weekly limit?"
    var weeklyProjectUsage: [ProjectWeeklyUsage] = []

    /// Token totals across the full 7-day scan — feeds `CacheEfficiency` for the
    /// weekly recap notification ("how much of the week was re-reading vs new work").
    var weeklyTokens = TokenCounts()

    /// Per-model usage inside the plan's live weekly window (reset − 7d → now), and
    /// that window's reset time — empty/nil when the weekly reset wasn't known at
    /// scan time. Lets the weekly % be read in dollars and turns like the session's.
    var weeklyWindowByModel: [ModelWindowUsage] = []
    var weeklyWindowResetAt: Date?
    var weeklyWindowCost: Double { weeklyWindowByModel.reduce(0) { $0 + $1.cost } }

    /// Context size (prompt tokens) of the most-recent assistant turn — how big the
    /// active conversation is. Large = each turn eats more of the limit, so /compact
    /// or a fresh session stretches the window.
    var currentContextTokens = 0
    /// The session ID that most-recent turn belongs to — "which conversation am I
    /// actually in right now" (best-effort: whichever session log was touched most
    /// recently). Looks up into `recentSessions` for that session's own stats.
    var currentSessionId = ""
    /// When the current conversation's last main-thread turn happened, and the
    /// prompt-cache TTL it runs on (3600 or 300s) — together: when its cache expires.
    var currentTurnAt: Date?
    var currentCacheTTL: TimeInterval = 300

    // Today (local calendar day), computed from the session logs.
    var todayTokens = TokenCounts()
    var todayCost = 0.0
    var todayByModel: [ModelUsage] = []

    // Today's live activity, derived from the session logs.
    var todayRequests = 0   // assistant API turns
    var todaySessions = 0
    var todayToolCalls = 0

    // All-time counts from Claude's own aggregated stats cache — which Claude Code
    // stopped updating, so they're only as fresh as `statsCacheAsOf`.
    var totalSessions = 0
    var totalMessages = 0
    var firstSessionDate: Date?
    var statsCacheAsOf: String?             // its "lastComputedDate", yyyy-MM-dd

    /// Per-day tokens + estimated cost (oldest → newest), up to ~30 days.
    var dailyCostHistory: [DailyCost] = []

    /// This-week vs last-week habit comparison.
    var weeklyReview: WeeklyReview?

    /// Fable/Opus cost share for the last few weeks (index 0 = current week) — habit goal.
    var weeklyTopTierShares: [WeekShare] = []

    /// Per-day usage from this scan (days on or after `dailyFreshFrom` are complete)
    /// and the stored history merged with it — the caller persists `dailyFresh`.
    var dailyFresh: [DailyUsage] = []
    var dailyFreshFrom: String?
    var dailyUsage: [DailyUsage] = []

    static let empty = UsageSnapshot()

    /// Returns a copy keeping this snapshot's stats fields but taking the
    /// session-derived fields from `other` (used when a background refresh skipped
    /// the session-log scan, to preserve the last-known session data).
    func mergingSession(from o: UsageSnapshot) -> UsageSnapshot {
        var s = self
        s.windowTokens = o.windowTokens; s.windowCost = o.windowCost; s.windowResetAt = o.windowResetAt
        s.windowByModel = o.windowByModel; s.recentSessions = o.recentSessions
        s.weeklyProjectUsage = o.weeklyProjectUsage
        s.weeklyTokens = o.weeklyTokens
        s.weeklyWindowByModel = o.weeklyWindowByModel; s.weeklyWindowResetAt = o.weeklyWindowResetAt
        s.currentContextTokens = o.currentContextTokens
        s.currentSessionId = o.currentSessionId
        s.currentTurnAt = o.currentTurnAt; s.currentCacheTTL = o.currentCacheTTL
        s.todayTokens = o.todayTokens; s.todayCost = o.todayCost; s.todayByModel = o.todayByModel
        s.todayRequests = o.todayRequests; s.todaySessions = o.todaySessions; s.todayToolCalls = o.todayToolCalls
        s.sessionLogsScannedAt = o.sessionLogsScannedAt
        s.unpricedModels = o.unpricedModels
        return s
    }
}

/// One day's token total and estimated cost.
struct DailyCost: Identifiable {
    var id: String { date }
    let date: String     // "yyyy-MM-dd"
    let day: Date?       // `date`, parsed — too slow to redo on every popover redraw
    let tokens: Int
    let cost: Double

    init(date: String, tokens: Int, cost: Double) {
        self.date = date; self.day = DateParse.day(date); self.tokens = tokens; self.cost = cost
    }
}
