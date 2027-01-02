import XCTest
@testable import ClaudeBar

/// Exercises the real data path end-to-end against a throwaway CLAUDE_CONFIG_DIR
/// containing a crafted stats-cache + session log.
final class ClaudeDataReaderTests: XCTestCase {
    private var configDir: URL!
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    private func ts(_ offset: TimeInterval) -> String { iso.string(from: now.addingTimeInterval(offset)) }

    override func setUpWithError() throws {
        configDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("claudebartest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)

        let stats: [String: Any] = [
            "version": 4,
            "totalSessions": 42,
            "totalMessages": 1000,
            "firstSessionDate": "2026-02-07T00:00:00.000Z",
            "modelUsage": ["claude-opus-4-8": ["inputTokens": 0, "outputTokens": 1_000_000,
                                               "cacheCreationInputTokens": 0, "cacheReadInputTokens": 0]],
            "dailyModelTokens": [["date": "2026-06-10", "tokensByModel": ["claude-opus-4-8": 1_000_000]]],
        ]
        try JSONSerialization.data(withJSONObject: stats)
            .write(to: configDir.appendingPathComponent("stats-cache.json"))

        let proj = configDir.appendingPathComponent("projects/proj", isDirectory: true)
        try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)

        func assistant(_ offset: TimeInterval, _ model: String, in input: Int, out output: Int, cacheRead: Int) -> Data {
            let obj: [String: Any] = [
                "type": "assistant", "timestamp": ts(offset), "sessionId": "s1",
                "message": ["model": model, "usage": [
                    "input_tokens": input, "output_tokens": output,
                    "cache_creation_input_tokens": 0, "cache_read_input_tokens": cacheRead]],
            ]
            return try! JSONSerialization.data(withJSONObject: obj)
        }
        var lines: [Data] = [
            assistant(-3600, "claude-opus-4-8", in: 100, out: 200, cacheRead: 1000),   // 1h ago, in window
            assistant(-7200, "claude-sonnet-4-6", in: 50, out: 50, cacheRead: 500),    // 2h ago, in window
            assistant(-20 * 3600, "claude-opus-4-8", in: 9_000_000, out: 0, cacheRead: 0), // 20h ago, OUT of window
            assistant(-3 * 86400, "claude-gizmo-9", in: 10, out: 10, cacheRead: 0),        // 3d ago, unknown price
        ]
        let userObj: [String: Any] = ["type": "user", "timestamp": ts(-3600), "sessionId": "s1"]
        lines.append(try! JSONSerialization.data(withJSONObject: userObj))

        let blob = lines.map { String(data: $0, encoding: .utf8)! }.joined(separator: "\n")
        try blob.write(to: proj.appendingPathComponent("sess.jsonl"), atomically: true, encoding: .utf8)

        setenv("CLAUDE_CONFIG_DIR", configDir.path, 1)
    }

    override func tearDownWithError() throws {
        unsetenv("CLAUDE_CONFIG_DIR")
        try? FileManager.default.removeItem(at: configDir)
    }

    func testWindowAggregationFromLogs() {
        let snap = ClaudeDataReader().load(now: now)
        // Only the two in-window assistant turns count: (100+200+1000) + (50+50+500) = 1900.
        XCTAssertEqual(snap.windowTokens.total, 1900)
        XCTAssertEqual(snap.windowByModel.count, 2)
        XCTAssertEqual(snap.windowByModel.first?.model, "Opus 4.8")   // sorted by tokens desc
        XCTAssertEqual(snap.windowByModel.first?.tokens.total, 1300)
        XCTAssertGreaterThan(snap.windowCost, 0)
    }

    func testLiveSessionResetBoundsTheWindow() {
        // Live window reset in 3.5h → started 1.5h ago: the 1h-ago Opus turn is in,
        // the 2h-ago Sonnet turn belongs to the PREVIOUS window and must drop out
        // (the rolling now−5h window would have kept it).
        let reset = now.addingTimeInterval(3.5 * 3600)
        let snap = ClaudeDataReader().load(now: now, sessionResetsAt: reset)
        XCTAssertEqual(snap.windowTokens.total, 1300)
        XCTAssertEqual(snap.windowByModel.map(\.model), ["Opus 4.8"])
        XCTAssertEqual(snap.windowResetAt, reset)

        // An already-passed reset is stale → fall back to the rolling window.
        let stale = ClaudeDataReader().load(now: now, sessionResetsAt: now.addingTimeInterval(-60))
        XCTAssertEqual(stale.windowTokens.total, 1900)
    }

    func testWeeklyWindowByModelFollowsLiveWeeklyReset() {
        // Weekly reset in 6.5d → window started 12h ago: the 1h/2h-ago turns are in,
        // the 20h-ago and 3d-ago ones belong to the previous week.
        let reset = now.addingTimeInterval(6.5 * 86400)
        let snap = ClaudeDataReader().load(now: now, weeklyResetsAt: reset)
        XCTAssertEqual(Set(snap.weeklyWindowByModel.map(\.model)), ["Opus 4.8", "Sonnet 4.6"])
        XCTAssertEqual(snap.weeklyWindowResetAt, reset)
        XCTAssertEqual(snap.weeklyWindowCost,
                       snap.weeklyProjectUsage.compactMap(\.limitWindowCost).reduce(0, +), accuracy: 1e-9)

        // Unknown weekly reset → no weekly window to read the % against.
        let none = ClaudeDataReader().load(now: now)
        XCTAssertTrue(none.weeklyWindowByModel.isEmpty)
        XCTAssertNil(none.weeklyWindowResetAt)
    }

    func testWindowKeepsHowMuchWasWrittenWithTheHourTTL() throws {
        // Sonnet 5.6 costs exactly half of Opus 5.6 on every rate, so the saving has to be
        // 50% whatever the TTLs — which needs the 1-hour part of the writes.
        func turn(_ n: Int, hour: Int, fiveMin: Int) throws -> String {
            String(data: try JSONSerialization.data(withJSONObject: [
                "type": "assistant", "timestamp": ts(-600 - Double(n)), "sessionId": "s3", "requestId": "r\(n)",
                "message": ["id": "m\(n)", "model": "claude-opus-5-6", "usage": [
                    "input_tokens": 10, "output_tokens": 300,
                    "cache_creation_input_tokens": hour + fiveMin, "cache_read_input_tokens": 50_000,
                    "cache_creation": ["ephemeral_1h_input_tokens": hour, "ephemeral_5m_input_tokens": fiveMin]]],
            ] as [String: Any]), encoding: .utf8)!
        }
        try [turn(1, hour: 300_000, fiveMin: 0), turn(2, hour: 0, fiveMin: 100_000)].joined(separator: "\n")
            .write(to: configDir.appendingPathComponent("projects/proj/opus.jsonl"), atomically: true, encoding: .utf8)
        let snap = ClaudeDataReader().load(now: now, weeklyResetsAt: now.addingTimeInterval(86400))
        for window in [snap.windowByModel, snap.weeklyWindowByModel] {
            let opus = try XCTUnwrap(window.first { $0.model == "Opus 5.6" })
            XCTAssertEqual(opus.tokens.cacheWrite, 400_000)
            XCTAssertEqual(opus.hourCacheWrite, 300_000)
            XCTAssertEqual(ModelRecap.verdict(window: [opus])?.downshiftSaving ?? 0, 0.5, accuracy: 0.001)
        }
    }

    func testSyntheticTurnsAreNotCounted() throws {
        let before = ClaudeDataReader().load(now: now)
        // Claude Code's zero-usage placeholder ("Login expired"), the latest turn.
        let obj: [String: Any] = [
            "type": "assistant", "timestamp": ts(-60), "sessionId": "s2",
            "message": ["model": "<synthetic>", "usage": [
                "input_tokens": 0, "output_tokens": 0,
                "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0]],
        ]
        try JSONSerialization.data(withJSONObject: obj)
            .write(to: configDir.appendingPathComponent("projects/proj/synthetic.jsonl"))
        let after = ClaudeDataReader().load(now: now)
        XCTAssertEqual(after.todayRequests, before.todayRequests)
        XCTAssertEqual(after.currentSessionId, "s1")
        XCTAssertEqual(after.currentContextTokens, 100 + 1000)   // the 1h-ago Opus turn, not 0
    }

    func testUnpricedModelsAreReported() {
        let snap = ClaudeDataReader().load(now: now)
        XCTAssertEqual(snap.unpricedModels, ["claude-gizmo-9"])
    }

    func testStatsCacheParsed() {
        let snap = ClaudeDataReader().load(now: now)
        XCTAssertEqual(snap.totalSessions, 42)
        XCTAssertEqual(snap.totalMessages, 1000)
        XCTAssertNotNil(snap.firstSessionDate)
    }

    func testDailyHistoryComesFromLogsNotStatsCache() {
        // The fixture's stats cache has one 2026-06-10 day (Claude Code stopped
        // updating it); the daily history must come from the logs instead.
        let snap = ClaudeDataReader().load(now: now)
        XCTAssertFalse(snap.dailyCostHistory.contains { $0.date == "2026-06-10" })
        XCTAssertEqual(snap.dailyUsage.reduce(0) { $0 + $1.turns }, 4)
        XCTAssertEqual(snap.dailyCostHistory.reduce(0) { $0 + $1.tokens },
                       (100 + 200 + 1000) + (50 + 50 + 500) + 9_000_000 + (10 + 10))
        XCTAssertFalse(snap.dailyCostHistory.contains { $0.day == nil })   // the burn baseline reads these
        XCTAssertNotNil(snap.weeklyReview)
    }

    func testStoredDaysOutsideTheScanSurvive() {
        let old = DailyUsage(date: "2023-10-01", byModel: ["Opus 4.8": .init(tokens: 5, cost: 1)],
                             sessions: 1, turns: 1)
        let snap = ClaudeDataReader().load(now: now, storedDaily: [old])
        XCTAssertEqual(snap.dailyUsage.first, old)
    }

    func testStatsCacheDateIsExposed() {
        let snap = ClaudeDataReader().load(now: now)
        XCTAssertNil(snap.statsCacheAsOf)   // fixture has no lastComputedDate
    }
}
