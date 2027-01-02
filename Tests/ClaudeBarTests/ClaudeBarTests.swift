import XCTest
@testable import ClaudeBar

final class FormatterTests: XCTestCase {
    func testTokenCompaction() {
        XCTAssertEqual(Fmt.tokens(999), "999")
        XCTAssertEqual(Fmt.tokens(1_000), "1.0K")
        XCTAssertEqual(Fmt.tokens(1_234), "1.2K")
        XCTAssertEqual(Fmt.tokens(120_000), "120K")
        XCTAssertEqual(Fmt.tokens(8_700_000), "8.7M")
        XCTAssertEqual(Fmt.tokens(1_500_000_000), "1.5B")
    }

    func testUSD() {
        XCTAssertEqual(Fmt.usd(12.5), "$12.50")
        XCTAssertEqual(Fmt.usd(0), "$0.00")
        XCTAssertEqual(Fmt.usd(150), "$150")
    }

    func testShortCountdown() {
        let t = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(Fmt.shortCountdown(to: t.addingTimeInterval(6 * 86400 + 100), from: t), "6d")
        XCTAssertEqual(Fmt.shortCountdown(to: t.addingTimeInterval(2 * 3600 + 100), from: t), "2h")
        XCTAssertEqual(Fmt.shortCountdown(to: t.addingTimeInterval(13 * 60), from: t), "13m")
        XCTAssertEqual(Fmt.shortCountdown(to: t.addingTimeInterval(30), from: t), "<1m")
    }

    func testCountdown() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(Fmt.countdown(to: now.addingTimeInterval(2 * 3600 + 13 * 60), from: now), "2h 13m")
        XCTAssertEqual(Fmt.countdown(to: now.addingTimeInterval(45 * 60), from: now), "45m")
        XCTAssertEqual(Fmt.countdown(to: now.addingTimeInterval(10), from: now), "<1m")
        XCTAssertEqual(Fmt.countdown(to: now.addingTimeInterval(-100), from: now), "<1m") // past
    }

    func testAge() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(Fmt.age(now.addingTimeInterval(-10), from: now), "방금")
        XCTAssertEqual(Fmt.age(now.addingTimeInterval(-5 * 60), from: now), "5분 전")
        XCTAssertEqual(Fmt.age(now.addingTimeInterval(-(14 * 3600 + 55 * 60)), from: now), "14시간 55분 전")
        XCTAssertEqual(Fmt.age(now.addingTimeInterval(-2 * 3600), from: now), "2시간 전")   // exact hour, no dangling "0분"
        XCTAssertEqual(Fmt.age(now.addingTimeInterval(-30 * 3600), from: now), "1일 전")
    }

    func testAgeKeepsMinutesDistinctWithinTheSameHourBucket() {
        // Two events ~8 minutes apart, both ~14h ago — coarse hour-only rounding
        // made these read identically ("14시간 전" for both), which looked like a
        // stuck/duplicate timestamp even though the underlying data was correct.
        let now = Date(timeIntervalSince1970: 1_000_000)
        let a = Fmt.age(now.addingTimeInterval(-(14 * 3600 + 55 * 60)), from: now)
        let b = Fmt.age(now.addingTimeInterval(-(15 * 3600 + 3 * 60)), from: now)
        XCTAssertNotEqual(a, b)
    }

    func testClockFormat() {
        // Timezone-independent shape check: "HH:mm".
        let s = Fmt.clock(Date(timeIntervalSince1970: 1_000_000))
        XCTAssertEqual(s.count, 5)
        XCTAssertEqual(Array(s)[2], ":")
    }

    func testMediumCountdown() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(Fmt.mediumCountdown(to: now.addingTimeInterval(2 * 3600 + 13 * 60), from: now), "2h 13m")
        XCTAssertEqual(Fmt.mediumCountdown(to: now.addingTimeInterval(3600), from: now), "1h 0m")
        XCTAssertEqual(Fmt.mediumCountdown(to: now.addingTimeInterval(13 * 60), from: now), "13m")
        XCTAssertEqual(Fmt.mediumCountdown(to: now.addingTimeInterval(30), from: now), "<1m")
        XCTAssertEqual(Fmt.mediumCountdown(to: now.addingTimeInterval(86400 + 4 * 3600), from: now), "1d 4h")
    }
}

final class ModelNameTests: XCTestCase {
    func testDisplayNames() {
        XCTAssertEqual(ModelName.display("claude-opus-4-8"), "Opus 4.8")
        XCTAssertEqual(ModelName.display("claude-sonnet-4-6"), "Sonnet 4.6")
        XCTAssertEqual(ModelName.display("claude-haiku-4-5-20251001"), "Haiku 4.5")
        XCTAssertEqual(ModelName.display("claude-fable-5"), "Fable 5")
        XCTAssertEqual(ModelName.display("some-unknown-model"), "some-unknown-model")
    }
}

final class PricingTests: XCTestCase {
    func testFamilyMatching() {
        XCTAssertEqual(Pricing.price(for: "claude-opus-4-8").input, 5)
        XCTAssertEqual(Pricing.price(for: "claude-sonnet-4-6").output, 15)
        XCTAssertEqual(Pricing.price(for: "claude-haiku-4-5").input, 1)
    }

    func testVersionSpecificPricesBeatFamilyCatchAll() {
        // Real ids from the logs: each version must hit its own row, not the
        // family default that sorts after it.
        XCTAssertEqual(Pricing.price(for: "claude-opus-5-5").input, 4)
        XCTAssertEqual(Pricing.price(for: "claude-fable-5-2").input, 8)
        XCTAssertEqual(Pricing.price(for: "claude-fable-5-1").cacheRead, 0.25)
        XCTAssertEqual(Pricing.price(for: "claude-fable-5").cacheRead, 1.00)
        XCTAssertEqual(Pricing.price(for: "claude-sonnet-5-5").cacheRead, 0.10)
        XCTAssertEqual(Pricing.price(for: "claude-sonnet-5").cacheRead, 0.20)
        XCTAssertEqual(Pricing.price(for: "claude-haiku-5-5").input, 0.10)
    }

    func testUnknownModelIsFlagged() {
        XCTAssertTrue(Pricing.isKnown("claude-fable-5-2"))
        XCTAssertTrue(Pricing.isKnown("claude-haiku-4-5-20251001"))
        XCTAssertFalse(Pricing.isKnown("claude-gizmo-9"))
        // The 5.6 models cost what the 5.5 ones do, not the family catch-all.
        for (new, old) in [("claude-opus-5-6", "claude-opus-5-5"), ("claude-sonnet-5-6", "claude-sonnet-5-5")] {
            let n = Pricing.price(for: new), o = Pricing.price(for: old)
            XCTAssertEqual([n.input, n.output, n.cacheWrite, n.cacheRead], [o.input, o.output, o.cacheWrite, o.cacheRead])
        }
        XCTAssertTrue(Pricing.isKnown("claude-opus-5-6[1m]"))
        XCTAssertTrue(Pricing.isKnown("claude-opus-5"))
        // A version newer than the table is priced by family, but flagged as a guess.
        XCTAssertFalse(Pricing.isKnown("claude-opus-5-7"))
        XCTAssertFalse(Pricing.isKnown("claude-sonnet-6"))
        // Every version called verified has a matching row, and every versioned row is verified.
        for v in Pricing.verifiedVersions {
            XCTAssertTrue(Pricing.defaults.contains { v.contains($0.match) }, v)
        }
        for d in Pricing.defaults where d.match.contains("-") {
            XCTAssertTrue(Pricing.isKnown("claude-" + d.match), d.match)
        }
    }

    func testHaikuLongPromptTierAppliesPerRequest() {
        // Haiku 5.5: a prompt over 100K tokens (cache reads count) pays $0.50/$2.50.
        let short = TokenCounts(input: 1_000, output: 1_000_000, cacheWrite: 0, cacheRead: 90_000)
        let long  = TokenCounts(input: 1_000, output: 1_000_000, cacheWrite: 0, cacheRead: 100_000)
        XCTAssertEqual(Pricing.turnCost(for: short, model: "claude-haiku-5-5"),
                       (1_000 * 0.10 + 1_000_000 * 0.50 + 90_000 * 0.01) / 1e6, accuracy: 1e-9)
        XCTAssertEqual(Pricing.turnCost(for: long, model: "claude-haiku-5-5"),
                       (1_000 * 0.50 + 1_000_000 * 2.50 + 100_000 * 0.05) / 1e6, accuracy: 1e-9)
        // Summed tokens can't be tiered: plain `cost` stays on the base rates.
        XCTAssertEqual(Pricing.cost(for: long, model: "claude-haiku-5-5"),
                       (1_000 * 0.10 + 1_000_000 * 0.50 + 100_000 * 0.01) / 1e6, accuracy: 1e-9)
    }

    func testHourCacheWriteBillsDoubleInput() {
        // Fable 5.2: 5-minute write $10/M (1.25×), 1-hour write $16/M (2×).
        let w = TokenCounts(input: 0, output: 0, cacheWrite: 1_000_000, cacheRead: 0)
        XCTAssertEqual(Pricing.cost(for: w, model: "claude-fable-5-2"), 10, accuracy: 0.0001)
        XCTAssertEqual(Pricing.cost(for: w, model: "claude-fable-5-2", hourCache: true), 16, accuracy: 0.0001)
        // Summed turns that mix both: 600K at $10/M + 400K at $16/M.
        XCTAssertEqual(Pricing.price(for: "claude-fable-5-2").cost(for: w, hourCacheWrite: 400_000), 12.4, accuracy: 0.0001)
    }

    func testCostComputation() {
        // 1M input tokens of Opus 4.8 = $5 exactly.
        let opus = TokenCounts(input: 1_000_000, output: 0, cacheWrite: 0, cacheRead: 0)
        XCTAssertEqual(Pricing.cost(for: opus, model: "claude-opus-4-8"), 5, accuracy: 0.0001)

        // 1M output of Opus 4.8 = $25.
        let out = TokenCounts(input: 0, output: 1_000_000, cacheWrite: 0, cacheRead: 0)
        XCTAssertEqual(Pricing.cost(for: out, model: "claude-opus-4-8"), 25, accuracy: 0.0001)

        // Unknown model uses the fallback (input $5/M).
        let unknown = TokenCounts(input: 1_000_000, output: 0, cacheWrite: 0, cacheRead: 0)
        XCTAssertEqual(Pricing.cost(for: unknown, model: "mystery"), 5, accuracy: 0.0001)
    }
}

final class TokenCountsTests: XCTestCase {
    func testTotalAndAddition() {
        let a = TokenCounts(input: 1, output: 2, cacheWrite: 3, cacheRead: 4)
        XCTAssertEqual(a.total, 10)
        let b = a + a
        XCTAssertEqual(b.input, 2)
        XCTAssertEqual(b.total, 20)
    }
}

final class CacheEfficiencyTests: XCTestCase {
    func testFreshAndCacheReadSharesSumToOne() {
        let t = TokenCounts(input: 10, output: 10, cacheWrite: 10, cacheRead: 70)
        let v = CacheEfficiency.verdict(t)
        XCTAssertEqual(v?.freshShare ?? 0, 0.3, accuracy: 0.001)
        XCTAssertEqual(v?.cacheReadShare ?? 0, 0.7, accuracy: 0.001)
    }

    func testAllFreshWhenNoCacheRead() {
        let t = TokenCounts(input: 50, output: 50, cacheWrite: 0, cacheRead: 0)
        let v = CacheEfficiency.verdict(t)
        XCTAssertEqual(v?.freshShare ?? 0, 1.0, accuracy: 0.001)
    }

    func testNilWhenEmpty() {
        XCTAssertNil(CacheEfficiency.verdict(TokenCounts()))
    }
}

final class NotificationBundlerTests: XCTestCase {
    func alert(_ id: String) -> LimitAlert { LimitAlert(id: id, title: "제목-\(id)", body: "본문-\(id)") }

    func testPassesThroughZeroOrOne() {
        XCTAssertEqual(NotificationBundler.bundle([]), [])
        XCTAssertEqual(NotificationBundler.bundle([alert("a")]), [alert("a")])
    }

    func testBundlesMultipleIntoOne() {
        let out = NotificationBundler.bundle([alert("a"), alert("b")])
        XCTAssertEqual(out.count, 1)
        XCTAssertTrue(out[0].title.contains("2"))
        XCTAssertTrue(out[0].body.contains("제목-a"))
        XCTAssertTrue(out[0].body.contains("제목-b"))
    }

    func testBundledIdIsDeterministic() {
        let out1 = NotificationBundler.bundle([alert("b"), alert("a")])
        let out2 = NotificationBundler.bundle([alert("a"), alert("b")])
        XCTAssertEqual(out1[0].id, out2[0].id)
    }

    func testBundleDeliversAsLoudAsItsMostUrgentMember() {
        let nudge = LimitAlert(id: "a", title: "t", body: "b", urgency: .nudge)
        let danger = LimitAlert(id: "b", title: "t", body: "b", urgency: .danger)
        XCTAssertEqual(NotificationBundler.bundle([nudge, danger]).first?.urgency, .danger)
        XCTAssertEqual(NotificationBundler.bundle([nudge, nudge]).first?.urgency, .nudge)
    }
}

final class UpcomingResetsTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)

    func testWalksForwardEvery5Hours() {
        let next = t.addingTimeInterval(1800)
        let out = UpcomingResets.compute(nextReset: next, now: t, count: 3)
        XCTAssertEqual(out.count, 3)
        XCTAssertEqual(out[1].timeIntervalSince(out[0]), 5 * 3600, accuracy: 0.01)
        XCTAssertEqual(out[2].timeIntervalSince(out[1]), 5 * 3600, accuracy: 0.01)
    }

    func testEmptyWhenResetIsPastOrCountZero() {
        XCTAssertEqual(UpcomingResets.compute(nextReset: t.addingTimeInterval(-10), now: t), [])
        XCTAssertEqual(UpcomingResets.compute(nextReset: t.addingTimeInterval(100), now: t, count: 0), [])
    }
}

final class CompactSuggestionTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)

    private func session(_ id: String, ctx: Int, reuse: Double) -> SessionStat {
        SessionStat(sessionId: id, project: "P", cost: 1, requests: 5, models: ["Sonnet"],
                   lastActivity: t, cacheReadShare: reuse, lastContextTokens: ctx)
    }

    func testHeavyRequiresBothContextAndReuse() {
        XCTAssertTrue(CompactSuggestion.isHeavy(session("a", ctx: 350_000, reuse: 0.8)))
        XCTAssertFalse(CompactSuggestion.isHeavy(session("a", ctx: 350_000, reuse: 0.5)))   // low reuse
        XCTAssertFalse(CompactSuggestion.isHeavy(session("a", ctx: 50_000, reuse: 0.9)))    // small context
    }

    func testEarlyCatchFiresAtHalfSizeWithVeryHighReuse() {
        // 200k is below the 300k full threshold but above the 150k early floor;
        // 0.9 clears the stricter 0.85 early bar.
        XCTAssertTrue(CompactSuggestion.isHeavy(contextTokens: 200_000, cacheReadShare: 0.9))
    }

    func testEarlyCatchStaysQuietBelowItsOwnStricterBar() {
        // Same size, but only the (lower) full-size bar's reuse level — not
        // enough to trip the stricter early-catch threshold yet.
        XCTAssertFalse(CompactSuggestion.isHeavy(contextTokens: 200_000, cacheReadShare: 0.8))
    }

    func testEarlyCatchStaysQuietBelowItsContextFloor() {
        // High reuse alone isn't enough below the early floor — too small a
        // sample to mean much (e.g. one big system prompt read twice).
        XCTAssertFalse(CompactSuggestion.isHeavy(contextTokens: 40_000, cacheReadShare: 0.95))
    }
}

final class PlanStatusTests: XCTestCase {
    private let atRiskSoon = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
    private let calm = Projection(ratePerHour: 2, timeToFull: nil, secondsToReset: 7200, verdict: .safe)

    func testSafeHeadline() {
        let h = PlanStatus.headline(session: WindowRisk(utilization: 20, projection: calm, imminentWindow: 3600), weekly: nil)
        XCTAssertEqual(h.tier, .safe)
        XCTAssertEqual(h.text, "지금 페이스면 오늘은 안 막혀요")   // no weekly reading, nothing to say about the week
    }

    /// "이번 주 안 막혀요" stood right above "주간 · 측정 중…" for the first 6h of a week.
    func testSafeHeadlineNamesTheWeekOnlyOnceItsPaceIsKnown() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func headline(_ util: Double, after hours: Double, rise: Double = 0) -> (tier: RiskTier, text: String) {
            let p = Projection.combinedWeekly(points: [(now.addingTimeInterval(-2400), util - rise), (now, util)], util: util,
                                              resetsAt: now.addingTimeInterval((7 * 24 - hours) * 3600),
                                              windowSeconds: 7 * 86400, now: now)
            return PlanStatus.headline(session: WindowRisk(utilization: 20, projection: calm, imminentWindow: 3600),
                                       weekly: WindowRisk(utilization: util, projection: p, imminentWindow: 86400))
        }
        for util in [0.0, 3, 40] {
            for hours in [0.0, 1, 5.9] {
                XCTAssertEqual(headline(util, after: hours).tier, .safe)
                XCTAssertEqual(headline(util, after: hours).text, "지금 페이스면 오늘은 안 막혀요")
            }
        }
        for util in [0.0, 3] { XCTAssertEqual(headline(util, after: 6).text, "지금 페이스면 오늘·이번 주 안 막혀요") }
        // A warning needs no whole-week pace.
        XCTAssertEqual(headline(88, after: 3).text, "주간 88% 사용 — 한도에 가까워요")
        XCTAssertTrue(headline(20, after: 3, rise: 10).text.hasPrefix("주간이 이 속도면"))
    }

    func testHighUsageAtCalmPaceStatesUsageNotPace() {
        // 72% used at a fine rate: caution by usage — must NOT say "페이스 주의"
        // (the pace line right below would say "딱 좋은 속도").
        let s = WindowRisk(utilization: 72, projection: calm, imminentWindow: 3600)
        XCTAssertFalse(s.paceDriven)
        let h = PlanStatus.headline(session: s, weekly: nil)
        XCTAssertEqual(h.tier, .caution)
        XCTAssertTrue(h.text.contains("세션 72%"))
        XCTAssertFalse(h.text.contains("페이스"))
    }

    func testPaceDrivenDangerNamesTheWindow() {
        let w = WindowRisk(utilization: 40, projection: atRiskSoon, imminentWindow: 24 * 3600)
        XCTAssertTrue(w.paceDriven)
        let h = PlanStatus.headline(session: WindowRisk(utilization: 10, projection: calm, imminentWindow: 3600), weekly: w)
        XCTAssertEqual(h.tier, .danger)
        XCTAssertTrue(h.text.hasPrefix("주간이 이 속도면"))
    }

    func testFullLimitIsNotOneThatWillRunOut() {
        func risk(_ util: Double, _ p: Projection?) -> WindowRisk {
            WindowRisk(utilization: util, projection: p, imminentWindow: 24 * 3600)
        }
        // At 100% the pace math still says "at risk, full in 0s".
        let fullNow = Projection(ratePerHour: 1, timeToFull: 0, secondsToReset: 32 * 3600, verdict: .atRisk)
        let fable = [("Fable 전용", risk(100, fullNow))]

        // 12-28: session 24%, weekly 62%, Fable 100%.
        let cap = PlanStatus.headline(session: risk(24, calm), weekly: risk(62, calm), caps: fable)
        XCTAssertEqual(cap.text, "Fable 전용 한도를 다 썼어요. 다른 모델은 쓸 수 있어요")
        XCTAssertEqual(cap.tier, .danger)
        // The other models are about to stop too → that warning isn't hidden.
        XCTAssertEqual(PlanStatus.headline(session: risk(60, atRiskSoon), weekly: risk(62, calm), caps: fable).text,
                       "Fable 전용 한도는 다 썼고, 세션이 이 속도면 리셋 전에 소진돼요")
        XCTAssertEqual(PlanStatus.headline(session: risk(24, calm), weekly: risk(90, calm), caps: fable).text,
                       "Fable 전용 한도는 다 썼고, 주간 90% 사용 — 한도에 가까워요")

        // A full session/weekly blocks every model, whatever the pace says.
        for p in [fullNow, calm] {
            let s = PlanStatus.headline(session: risk(100, p), weekly: risk(62, calm), caps: fable)
            XCTAssertEqual(s.text, "세션 한도를 다 썼어요. 리셋까지 막혀요")
            XCTAssertEqual(s.tier, .danger)
        }
        XCTAssertEqual(PlanStatus.headline(session: risk(100, calm), weekly: risk(100, fullNow)).text,
                       "세션·주간 한도를 다 썼어요. 리셋까지 막혀요")
    }
}

final class RiskTierTests: XCTestCase {
    func testForFractionMatchesMeterBarTiers() {
        XCTAssertEqual(RiskTier.forFraction(0.3), .safe)
        XCTAssertEqual(RiskTier.forFraction(0.7), .caution)
        XCTAssertEqual(RiskTier.forFraction(0.9), .danger)
    }

    func testForPaceSafeWhenNotAtRisk() {
        let safe = Projection(ratePerHour: 5, timeToFull: nil, secondsToReset: 3600, verdict: .safe)
        XCTAssertEqual(RiskTier.forPace(safe, imminentWindow: 3600), .safe)
        XCTAssertEqual(RiskTier.forPace(nil, imminentWindow: 3600), .safe)
    }

    func testForPaceDangerWhenExhaustionIsImminent() {
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        XCTAssertEqual(RiskTier.forPace(p, imminentWindow: 3600), .danger)
    }

    func testForPaceCautionWhenAtRiskButFarOff() {
        let p = Projection(ratePerHour: 2, timeToFull: 90_000, secondsToReset: 200_000, verdict: .atRisk)
        XCTAssertEqual(RiskTier.forPace(p, imminentWindow: 3600), .caution)
    }

    func testCombinedTakesTheMoreSevere() {
        // Low raw % but an imminent at-risk pace should escalate past "safe".
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        XCTAssertEqual(RiskTier.combined(fraction: 0.49, projection: p, imminentWindow: 3600), .danger)
        // High raw % should stay danger even with a calm pace.
        let calm = Projection(ratePerHour: 1, timeToFull: nil, secondsToReset: 3600, verdict: .idle)
        XCTAssertEqual(RiskTier.combined(fraction: 0.9, projection: calm, imminentWindow: 3600), .danger)
    }
}

final class ProjectionTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)
    func mins(_ m: Double) -> Date { t.addingTimeInterval(m * 60) }

    func testMeasuringWithOnePoint() {
        let p = Projection.compute(points: [(t, 50)], resetsAt: t.addingTimeInterval(4 * 3600), now: t)
        XCTAssertEqual(p.verdict, .measuring)
    }

    func testIdleWhenFlat() {
        let p = Projection.compute(points: [(mins(-30), 50), (t, 50)], resetsAt: t.addingTimeInterval(4 * 3600), now: t)
        XCTAssertEqual(p.verdict, .idle)
        XCTAssertNil(p.timeToFull)
    }

    func testSafeWhenResetBeatsExhaustion() {
        // 52→56 over 30m = 8%/h; 44 remaining → ~5.5h to full > 4h reset → safe.
        let p = Projection.compute(points: [(mins(-30), 52), (t, 56)], resetsAt: t.addingTimeInterval(4 * 3600), now: t)
        XCTAssertEqual(p.verdict, .safe)
        XCTAssertEqual(p.ratePerHour, 8, accuracy: 0.01)
        XCTAssertNil(p.blockedBy)
    }

    func testAtRiskWhenBurningFast() {
        // 60→78 over 30m = 36%/h; 22 remaining → ~37m to full ≪ 4h reset → at risk.
        let p = Projection.compute(points: [(mins(-30), 60), (t, 78)], resetsAt: t.addingTimeInterval(4 * 3600), now: t)
        XCTAssertEqual(p.verdict, .atRisk)
        XCTAssertEqual(p.ratePerHour, 36, accuracy: 0.01)
        XCTAssertNotNil(p.timeToFull)
        XCTAssertGreaterThan(p.blockedBy ?? 0, 0)
    }

    func testPacedSafeWhenUnderPace() {
        // 10% used, 2 days into a 7-day week → ~432h to full ≫ 5d reset → safe.
        let week: TimeInterval = 7 * 24 * 3600
        let p = Projection.paced(util: 10, resetsAt: t.addingTimeInterval(5 * 24 * 3600),
                                 windowSeconds: week, now: t)
        XCTAssertEqual(p.verdict, .safe)
        XCTAssertLessThan(p.ratePerHour, 1)   // realized pace is small, not a burst
    }

    func testPacedAtRiskWhenAheadOfPace() {
        // 60% used only 2 days in → on track to blow the week → at risk.
        let week: TimeInterval = 7 * 24 * 3600
        let p = Projection.paced(util: 60, resetsAt: t.addingTimeInterval(5 * 24 * 3600),
                                 windowSeconds: week, now: t)
        XCTAssertEqual(p.verdict, .atRisk)
    }

    func testPacedTooEarlyIsMeasuring() {
        // Only 3h into the week — too early to project a pace, or to call it safe.
        let week: TimeInterval = 7 * 24 * 3600
        for util in [0.0, 40] {
            let p = Projection.paced(util: util, resetsAt: t.addingTimeInterval(week - 3 * 3600),
                                     windowSeconds: week, now: t)
            XCTAssertEqual(p.verdict, .measuring)
            XCTAssertNil(p.projectedAtReset)
        }
    }

    func testProjectedAtResetShowsHeadroom() {
        // 50→56 over 30m = 12%/h; reset in 2h → projected 56 + 12*2 = 80% (20% headroom).
        let p = Projection.compute(points: [(mins(-30), 50), (t, 56)], resetsAt: t.addingTimeInterval(2 * 3600), now: t)
        XCTAssertEqual(p.verdict, .safe)
        XCTAssertEqual(p.projectedAtReset ?? 0, 80, accuracy: 0.5)
        XCTAssertEqual(p.headroomAtReset ?? 0, 20, accuracy: 0.5)
    }

    func testPacedProjectedAtReset() {
        // 10% used 1 day into a 7-day week → pace ~0.417%/h; 6 days to reset → ~70%.
        let week: TimeInterval = 7 * 24 * 3600
        let p = Projection.paced(util: 10, resetsAt: t.addingTimeInterval(6 * 24 * 3600),
                                 windowSeconds: week, now: t)
        XCTAssertEqual(p.projectedAtReset ?? 0, 70, accuracy: 1.0)
    }

    func testPacedMeasuringWithoutReset() {
        XCTAssertEqual(Projection.paced(util: 40, resetsAt: nil, windowSeconds: 7 * 24 * 3600, now: t).verdict,
                       .measuring)
    }

    func testPacedIdleWhenZeroUsage() {
        let week: TimeInterval = 7 * 24 * 3600
        let p = Projection.paced(util: 0, resetsAt: t.addingTimeInterval(6 * 24 * 3600),
                                 windowSeconds: week, now: t)
        XCTAssertEqual(p.verdict, .idle)
        XCTAssertNil(p.timeToFull)
    }

    func testResetBoundaryIgnoresPreDropSamples() {
        // A reset (95→10) means the slope must come from the post-reset rise (10→20),
        // not the overall negative trend — i.e. a positive burn, not idle.
        let pts: [(Date, Double)] = [(mins(-40), 90), (mins(-20), 95), (mins(-15), 10), (mins(-5), 20)]
        let p = Projection.compute(points: pts, resetsAt: t.addingTimeInterval(5 * 3600), now: t)
        XCTAssertEqual(p.verdict, .atRisk)
        XCTAssertGreaterThan(p.ratePerHour, 30)
    }

    // MARK: - combinedWeekly (closes the "burned the week in the first 6h" blind spot)

    func testCombinedWeeklyCatchesEarlyBurstPacedWouldMiss() {
        // 3h into the week (< 6h paced cutoff), already at 70% from a burst in the
        // last 30m. `paced` alone stays .measuring (too early to judge); the burst
        // trajectory must catch this immediately.
        let week: TimeInterval = 7 * 24 * 3600
        let resetsAt = t.addingTimeInterval(week - 3 * 3600)
        let pts: [(Date, Double)] = [(mins(-30), 40), (t, 70)]
        let paced = Projection.paced(util: 70, resetsAt: resetsAt, windowSeconds: week, now: t)
        XCTAssertEqual(paced.verdict, .measuring)   // confirms the blind spot exists without the fix
        let combined = Projection.combinedWeekly(points: pts, util: 70, resetsAt: resetsAt,
                                                  windowSeconds: week, now: t)
        XCTAssertEqual(combined.verdict, .atRisk)
    }

    func testCombinedWeeklyPrefersMoreUrgentSignal() {
        // Both signals at-risk; the sooner time-to-full should win.
        let week: TimeInterval = 7 * 24 * 3600
        let resetsAt = t.addingTimeInterval(5 * 24 * 3600)
        // Paced: 60% two days in → atRisk with a multi-day timeToFull.
        // Burst: a sharp recent spike → atRisk with a much sooner timeToFull.
        let pts: [(Date, Double)] = [(mins(-30), 55), (t, 60)]
        let combined = Projection.combinedWeekly(points: pts, util: 60, resetsAt: resetsAt,
                                                  windowSeconds: week, now: t)
        let paced = Projection.paced(util: 60, resetsAt: resetsAt, windowSeconds: week, now: t)
        XCTAssertEqual(combined.verdict, .atRisk)
        XCTAssertLessThanOrEqual(combined.timeToFull ?? .infinity, paced.timeToFull ?? .infinity)
    }

    func testCombinedWeeklyIgnoresMidWeekSprintThatIsNotImminent() {
        // Day 3, 40% used — paced is calm. A 30-min sprint at ~3%/h would "exhaust"
        // in ~20h, still days before reset: not an emergency, so paced must win
        // (this used to fire "주간 한도 곧 소진" on every focused stretch).
        let week: TimeInterval = 7 * 24 * 3600
        let resetsAt = t.addingTimeInterval(4 * 24 * 3600)
        let pts: [(Date, Double)] = [(mins(-30), 38.5), (t, 40)]
        let combined = Projection.combinedWeekly(points: pts, util: 40, resetsAt: resetsAt,
                                                  windowSeconds: week, now: t)
        let paced = Projection.paced(util: 40, resetsAt: resetsAt, windowSeconds: week, now: t)
        XCTAssertEqual(paced.verdict, .safe)
        XCTAssertEqual(combined, paced)
    }

    func testCombinedWeeklyFallsBackToPacedWhenNoBurst() {
        // No burst signal (flat/insufficient data) → behaves exactly like `paced`.
        let week: TimeInterval = 7 * 24 * 3600
        let resetsAt = t.addingTimeInterval(5 * 24 * 3600)
        let combined = Projection.combinedWeekly(points: [], util: 10, resetsAt: resetsAt,
                                                  windowSeconds: week, now: t)
        let paced = Projection.paced(util: 10, resetsAt: resetsAt, windowSeconds: week, now: t)
        XCTAssertEqual(combined, paced)
    }
}

final class DailyAllowanceTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)

    func testRecommendedPctPerDaySpreadsRemainingEvenly() {
        // 40% used, 4 days left → 60% remaining / 4 days = 15%/day.
        let v = DailyAllowance.verdict(util: 40, resetsAt: t.addingTimeInterval(4 * 86400),
                                       now: t, todayStartUtil: nil)
        XCTAssertEqual(v?.daysRemaining ?? 0, 4, accuracy: 0.01)
        XCTAssertEqual(v?.recommendedPctPerDay ?? 0, 15, accuracy: 0.01)
        XCTAssertNil(v?.usedTodayPct)
    }

    func testUsedTodayIsDeltaFromMidnight() {
        let v = DailyAllowance.verdict(util: 55, resetsAt: t.addingTimeInterval(3 * 86400),
                                       now: t, todayStartUtil: 40)
        XCTAssertEqual(v?.usedTodayPct ?? 0, 15, accuracy: 0.01)
    }

    func testNilWhenNoResetOrAlreadyFull() {
        XCTAssertNil(DailyAllowance.verdict(util: 50, resetsAt: nil, now: t, todayStartUtil: nil))
        XCTAssertNil(DailyAllowance.verdict(util: 100, resetsAt: t.addingTimeInterval(86400),
                                            now: t, todayStartUtil: nil))
    }

    func testDaysRemainingFloorsNearReset() {
        // 5 minutes to reset shouldn't blow up the recommended rate to something absurd.
        let v = DailyAllowance.verdict(util: 90, resetsAt: t.addingTimeInterval(300),
                                       now: t, todayStartUtil: nil)
        XCTAssertNotNil(v)
        XCTAssertGreaterThanOrEqual(v?.daysRemaining ?? 0, 1.0 / 24)
        XCTAssertEqual(v?.recommendedPctPerDay ?? 0, 10, accuracy: 0.01)
    }

    /// 17% left with 8h to go read "하루 권장 ~49% · 오늘 9% — 여유 있어요".
    @MainActor func testAllowanceLineText() {
        func line(_ util: Double, resetIn hours: Double, usedToday: Double?, binding: Bool = false) -> String {
            let v = DailyAllowance.verdict(util: util, resetsAt: t.addingTimeInterval(hours * 3600), now: t,
                                           todayStartUtil: usedToday.map { util - $0 }, calendar: utcCalendar)!
            XCTAssertLessThanOrEqual(max(v.recommendedPctPerDay, v.recommendedPctPerWorkday ?? 0), 100 - util)
            return WeeklyAllowanceLine(budget: v, weeklyBinding: binding).state.text
        }
        XCTAssertEqual(line(83, resetIn: 8.3, usedToday: 9), "주간 리셋까지 8시간 · 한도 17% 남음 · 오늘 9% 사용")
        XCTAssertEqual(line(40, resetIn: 23.9, usedToday: nil), "주간 리셋까지 24시간 · 한도 60% 남음")
        XCTAssertEqual(line(90, resetIn: 0.1, usedToday: 30), "주간 리셋까지 1시간 이내 · 한도 10% 남음 · 오늘 30% 사용")
        // With a day or more to go: the daily share, as before.
        XCTAssertEqual(line(40, resetIn: 48, usedToday: 5), "남은 2일 · 하루 권장 ~30% · 오늘 5% — 여유 있어요")
        XCTAssertEqual(line(40, resetIn: 48, usedToday: 40), "남은 2일 · 하루 권장 ~30% · 오늘 이미 40% — 빠른 편")
        XCTAssertEqual(line(40, resetIn: 48, usedToday: 25), "남은 2일 · 하루 권장 ~30% · 오늘 25% — 적정 페이스")
        // Near the limit, or on pace to hit it: no all-clear for a light day, only the warning.
        XCTAssertEqual(line(88, resetIn: 48, usedToday: 1, binding: true), "남은 2일 · 하루 권장 ~6% · 오늘 1% 사용")
        XCTAssertEqual(line(88, resetIn: 48, usedToday: 5, binding: true), "남은 2일 · 하루 권장 ~6% · 오늘 5% 사용")
        XCTAssertEqual(line(88, resetIn: 48, usedToday: 9, binding: true), "남은 2일 · 하루 권장 ~6% · 오늘 이미 9% — 빠른 편")
    }

    func testTodayBaselinePicksLastPreMidnightSample() {
        let pts = [(at: t.addingTimeInterval(-3 * 3600), util: 30.0),
                   (at: t.addingTimeInterval(-600), util: 42.0),
                   (at: t.addingTimeInterval(600), util: 50.0)]   // post-midnight, ignored
        XCTAssertEqual(DailyAllowance.todayBaseline(points: pts, midnight: t) ?? 0, 42, accuracy: 0.001)
    }

    func testTodayBaselineNilWhenSampleTooOldOrMissing() {
        // Mac was off all evening — a 7h-old sample doesn't describe midnight.
        let stale = [(at: t.addingTimeInterval(-7 * 3600), util: 30.0)]
        XCTAssertNil(DailyAllowance.todayBaseline(points: stale, midnight: t))
        XCTAssertNil(DailyAllowance.todayBaseline(points: [], midnight: t))
    }

    func testOvernightResetCountsCurrentUtilAsToday() {
        // Baseline 80 but the meter reads 12 → the week reset overnight; today's
        // usage is ~12%P, not a clamped 0.
        let v = DailyAllowance.verdict(util: 12, resetsAt: t.addingTimeInterval(5 * 86400),
                                       now: t, todayStartUtil: 80)
        XCTAssertEqual(v?.usedTodayPct ?? -1, 12, accuracy: 0.001)
    }

    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    // 2024-01-05 is a Friday, 2024-01-06/07 the weekend, 2024-01-08 a Monday.
    func testRemainingWorkdaysExcludesWeekend() {
        let fridaySixPM = utcCalendar.date(from: DateComponents(year: 2024, month: 1, day: 5, hour: 18))!
        let mondayNineAM = utcCalendar.date(from: DateComponents(year: 2024, month: 1, day: 8, hour: 9))!
        let workdays = DailyAllowance.remainingWorkdays(now: fridaySixPM, resetsAt: mondayNineAM, calendar: utcCalendar)
        // 6h left of Friday + 9h into Monday = 15h = 0.625 days; the whole weekend is skipped.
        XCTAssertEqual(workdays, 0.625, accuracy: 0.001)
    }

    // 2024-01-02/04 is Tue/Thu — no weekend in between.
    func testRemainingWorkdaysMatchesCalendarDaysWithoutAWeekend() {
        let tuesday = utcCalendar.date(from: DateComponents(year: 2024, month: 1, day: 2, hour: 9))!
        let thursday = utcCalendar.date(from: DateComponents(year: 2024, month: 1, day: 4, hour: 9))!
        let workdays = DailyAllowance.remainingWorkdays(now: tuesday, resetsAt: thursday, calendar: utcCalendar)
        XCTAssertEqual(workdays, 2.0, accuracy: 0.001)
    }

    func testVerdictSurfacesWorkdayPaceWhenWeekendIntervenes() {
        let fridaySixPM = utcCalendar.date(from: DateComponents(year: 2024, month: 1, day: 5, hour: 18))!
        let mondayNineAM = utcCalendar.date(from: DateComponents(year: 2024, month: 1, day: 8, hour: 9))!
        let v = DailyAllowance.verdict(util: 50, resetsAt: mondayNineAM, now: fridaySixPM,
                                       todayStartUtil: nil, calendar: utcCalendar)
        // Calendar-day pace (~19%/day over 2.625 days) looks much safer than the
        // workday-only pace — the whole point. Under a workday left: all 50%, not the
        // 80%/workday that dividing by 0.625 gives.
        XCTAssertEqual(v?.recommendedPctPerWorkday ?? 0, 50, accuracy: 0.5)
    }

    func testVerdictOmitsWorkdayPaceWithoutAWeekend() {
        let tuesday = utcCalendar.date(from: DateComponents(year: 2024, month: 1, day: 2, hour: 9))!
        let thursday = utcCalendar.date(from: DateComponents(year: 2024, month: 1, day: 4, hour: 9))!
        let v = DailyAllowance.verdict(util: 50, resetsAt: thursday, now: tuesday,
                                       todayStartUtil: nil, calendar: utcCalendar)
        XCTAssertNil(v?.recommendedPctPerWorkday)
    }
}

final class ModelBurnTests: XCTestCase {
    private func model(_ name: String, total: Int, requests: Int, cost: Double = 0) -> ModelWindowUsage {
        ModelWindowUsage(model: name, tokens: TokenCounts(cacheRead: total), cost: cost, requests: requests)
    }

    func testTotalTokenBasis() {
        // Opus 800k/8 = 100k/turn; Fable 200k/4 = 50k/turn → Opus is 2× the lightest.
        // Costs scale with tokens here so the (cost-weighted) limit share lines up.
        let window = [model("Opus", total: 800_000, requests: 8, cost: 8),
                      model("Fable", total: 200_000, requests: 4, cost: 2)]
        let rows = ModelBurn.rows(window: window, sessionUtil: 50, basis: .totalTokens)

        let opus = rows.first { $0.model == "Opus" }!
        let fable = rows.first { $0.model == "Fable" }!

        XCTAssertEqual(rows.first?.model, "Opus") // sorted by weight desc
        XCTAssertEqual(opus.shareFraction, 0.8, accuracy: 0.001)
        XCTAssertEqual(opus.perTurnWeight, 100_000, accuracy: 1)
        XCTAssertEqual(opus.burnMultiplier, 2.0, accuracy: 0.001)
        XCTAssertEqual(fable.burnMultiplier, 1.0, accuracy: 0.001)

        // util 50% maps to the $10 total → Opus $1/turn = 5% of limit/turn; Fable 2.5%.
        XCTAssertEqual(opus.limitSharePerTurn ?? 0, 5.0, accuracy: 0.05)
        XCTAssertEqual(fable.limitSharePerTurn ?? 0, 2.5, accuracy: 0.05)
    }

    func testMultiplierBaselineIgnoresBarelyUsedModels() {
        // One stray Haiku turn ($0.01) must not become ×1 and make Opus ×500;
        // the baseline is the lightest model with enough turns (Sonnet, $2/turn).
        let window = [model("Opus", total: 1, requests: 10, cost: 50),
                      model("Sonnet", total: 1, requests: 5, cost: 10),
                      model("Haiku", total: 1, requests: 1, cost: 0.01)]
        let rows = ModelBurn.rows(window: window, sessionUtil: nil, basis: .cost)
        XCTAssertEqual(rows.first { $0.model == "Opus" }!.burnMultiplier, 2.5, accuracy: 0.001)
        XCTAssertEqual(rows.first { $0.model == "Sonnet" }!.burnMultiplier, 1.0, accuracy: 0.001)

        // Nobody has enough turns → fall back to the lightest of all.
        let sparse = ModelBurn.rows(window: [model("Opus", total: 1, requests: 2, cost: 10),
                                             model("Haiku", total: 1, requests: 1, cost: 1)],
                                    sessionUtil: nil, basis: .cost)
        XCTAssertEqual(sparse.first { $0.model == "Opus" }!.burnMultiplier, 5.0, accuracy: 0.001)
    }

    func testWeeklyTurnsPriceTheCappedModelFromItsOwnReportedUse() {
        // Weekly 40%; Fable cost $360 but the plan says Fable used only 6% of weekly
        // → Fable $60/%, everything else $462/34% ≈ $13.59/%.
        let fable = ScopedWeeklyLimit(model: "Fable", window: LimitWindow(utilization: 12, resetsAt: nil),
                                      allowancePctOfWeekly: 50, usedPctOfWeekly: 6)
        let window = [model("Opus 5.5", total: 1, requests: 462, cost: 462),    // $1/turn
                      model("Fable 5.2", total: 1, requests: 180, cost: 360)]   // $2/turn
        let rows = WeeklyModelTurns.compute(window: window, weeklyUtil: 40, scoped: [fable])
        let byModel = Dictionary(uniqueKeysWithValues: rows.map { ($0.model, $0) })
        // Fable: its cap has 44% of weekly left × $60/% ÷ $2/turn = 1320 turns.
        XCTAssertEqual(byModel["Fable 5.2"]?.turns, 1320)
        XCTAssertEqual(byModel["Fable 5.2"]?.capped, true)
        // Opus: 60% left × $13.59/% ÷ $1/turn ≈ 815 turns.
        XCTAssertEqual(byModel["Opus 5.5"]?.turns, 815)
        XCTAssertEqual(byModel["Opus 5.5"]?.capped, false)

        // No cap reported → one blended rate ($822/40% ≈ $20.55/%) for everyone.
        let plain = WeeklyModelTurns.compute(window: window, weeklyUtil: 40, scoped: [])
        XCTAssertEqual(plain.first { $0.model == "Fable 5.2" }?.turns, 616)   // 60 × 20.55 / 2
        XCTAssertEqual(plain.first { $0.model == "Fable 5.2" }?.capped, false)

        // A rescale handed 20% back: the $822 bought 60%, not 40% → $13.70/% for
        // everyone (the cap's own use isn't split), and Fable's cap still limits it.
        let after = WeeklyModelTurns.compute(window: window, weeklyUtil: 40, scoped: [fable], credited: 20)
        XCTAssertEqual(Double(after.first { $0.model == "Opus 5.5" }?.turns ?? 0), 822, accuracy: 1)    // 60 × 13.70 / 1
        XCTAssertEqual(after.first { $0.model == "Fable 5.2" }?.turns, 301)   // 44 × 13.70 / 2
        XCTAssertEqual(after.first { $0.model == "Fable 5.2" }?.capped, true)
    }

    func testWeeklyPaceCountsUseHandedBackByARescale() {
        // 4 days in at 40%, after a rescale handed 50% back: 90% burned in 96h, so the
        // remaining 60% lasts 64h, not the 72h to the reset. Without the credit it reads safe.
        let now = Date(timeIntervalSince1970: 1_800_000_000), week = 7.0 * 86400
        let reset = now.addingTimeInterval(3 * 86400)
        XCTAssertEqual(Projection.paced(util: 40, resetsAt: reset, windowSeconds: week, now: now).verdict, .safe)
        let p = Projection.combinedWeekly(points: [], util: 40, resetsAt: reset, windowSeconds: week,
                                          now: now, credited: 50)
        XCTAssertEqual(p.verdict, .atRisk)
        XCTAssertEqual((p.timeToFull ?? 0) / 3600, 64, accuracy: 0.01)
        XCTAssertEqual(p.projectedAtReset ?? 0, 107.5, accuracy: 0.01)
    }

    func testCreditedPctCountsOnlyMidWindowRescales() {
        let reset = Date(timeIntervalSince1970: 1_800_000_000)
        func s(_ h: Double, _ v: Double?) -> UsageSample {   // h hours into the window
            UsageSample(at: reset.addingTimeInterval(-7 * 86400 + h * 3600), session: nil, weekly: v)
        }
        // Last week's 97% and the reset after it don't count; 96 → 46 does; a small dip doesn't.
        let week = [s(-1, 97), s(1, 0), s(50, 96), s(51, nil), s(52, 46), s(60, 60), s(61, 58)]
        XCTAssertEqual(PlanFitSignal.creditedPct(samples: week, resetsAt: reset), 50)
        // The old reading lingering just past the boundary is the reset, not a credit.
        XCTAssertEqual(PlanFitSignal.creditedPct(samples: [s(0.01, 97), s(1, 0), s(9, 12)], resetsAt: reset), 0)
        XCTAssertEqual(PlanFitSignal.creditedPct(samples: [], resetsAt: reset), 0)
        XCTAssertNil(PlanFitSignal.restartedAt(samples: week, resetsAt: reset))   // scaled, not restarted

        // Restarted from ~0 two days in, `resetsAt` unchanged (seen: 91% → 4%).
        let restarted = [s(1, 0), s(43, 91), s(45, 4), s(80, 38)]
        XCTAssertEqual(PlanFitSignal.creditedPct(samples: restarted, resetsAt: reset), 87)
        XCTAssertEqual(PlanFitSignal.restartedAt(samples: restarted, resetsAt: reset), s(43, 0).at)
        // Only drops seen since the given time.
        XCTAssertEqual(PlanFitSignal.creditedPct(samples: restarted, resetsAt: reset, since: s(44, 0).at), 87)
        XCTAssertEqual(PlanFitSignal.creditedPct(samples: restarted, resetsAt: reset, since: s(46, 0).at), 0)
    }

    func testUsedTodayCountsUseHandedBackToday() {
        // Midnight 72%, up to 91%, restarted to 4%, now 5%: 19 + 1 = 20% used today.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let v = DailyAllowance.verdict(util: 5, resetsAt: now.addingTimeInterval(4 * 86400), now: now,
                                       todayStartUtil: 72, creditedToday: 87)
        XCTAssertEqual(v?.usedTodayPct ?? 0, 20, accuracy: 0.01)
    }

    func testCostBasisChangesShareAndMultiplier() {
        // Equal tokens, but Opus costs far more → cost basis reorders & re-weights.
        let window = [model("Opus", total: 500_000, requests: 5, cost: 300),
                      model("Fable", total: 500_000, requests: 5, cost: 60)]
        let rows = ModelBurn.rows(window: window, sessionUtil: nil, basis: .cost)

        let opus = rows.first { $0.model == "Opus" }!
        let fable = rows.first { $0.model == "Fable" }!
        XCTAssertEqual(rows.first?.model, "Opus")                 // higher cost share first
        XCTAssertEqual(opus.shareFraction, 300.0 / 360.0, accuracy: 0.001)
        XCTAssertEqual(opus.perTurnWeight, 60, accuracy: 0.001)   // $300 / 5 turns
        XCTAssertEqual(opus.burnMultiplier, 5.0, accuracy: 0.001) // $60/turn vs $12/turn
    }

    func testLimitShareIsCostWeightedNotTokenWeighted() {
        // Same tokens per turn, but Fable turns cost 4× → 4× the limit share, whatever
        // the display basis. Raw tokens would claim the two draw the limit equally.
        let window = [model("Fable", total: 400_000, requests: 4, cost: 40),
                      model("Haiku", total: 400_000, requests: 4, cost: 10)]
        let rows = ModelBurn.rows(window: window, sessionUtil: 50, basis: .totalTokens)
        let fable = rows.first { $0.model == "Fable" }!
        let haiku = rows.first { $0.model == "Haiku" }!
        XCTAssertEqual(fable.limitSharePerTurn ?? 0, 10.0, accuracy: 0.01)  // $10/turn of $50 = 50%
        XCTAssertEqual(haiku.limitSharePerTurn ?? 0, 2.5, accuracy: 0.01)
    }

    func testTurnsLeftScalesRemainingLimitByPerTurnShare() {
        // util 50 over a $10 window → $0.2/%. Opus $1/turn = 5%/turn → 50% left = 10 turns;
        // Fable $0.5/turn = 2.5%/turn → 20 turns. Ordered by cost; 2-turn model skipped.
        let window = [model("Opus", total: 800_000, requests: 8, cost: 8),
                      model("Fable", total: 200_000, requests: 4, cost: 2),
                      model("Haiku", total: 10, requests: 2, cost: 0.001)]
        let rows = ModelBurn.rows(window: window, sessionUtil: 50, basis: .cost)
        let left = ModelBurn.turnsLeft(rows: rows, sessionUtil: 50)
        XCTAssertEqual(left.map(\.model), ["Opus", "Fable"])
        XCTAssertEqual(left.map(\.turns), [10, 20])
        XCTAssertTrue(ModelBurn.turnsLeft(rows: rows, sessionUtil: 100).isEmpty)
    }

    func testTurnsLeftNoMoreThanTheWeekAllows() {
        let window = [model("Fable 5.2", total: 800_000, requests: 8, cost: 8),
                      model("Opus 5.6", total: 200_000, requests: 4, cost: 2),
                      model("Haiku 5.5", total: 100_000, requests: 10, cost: 0.1)]
        let rows = ModelBurn.rows(window: window, sessionUtil: 50, basis: .cost)
        func left(_ weeklyUtil: Double?, _ week: [(String, Int)]) -> [String] {
            ModelBurn.turnsLeft(rows: rows, sessionUtil: 50, weeklyUtil: weeklyUtil,
                                weekly: week.map { WeeklyModelTurns.Row(model: $0.0, turns: $0.1, capped: false) })
                .map { "\($0.model) \($0.turns)" }
        }
        let alone = left(nil, [])
        XCTAssertEqual(alone.count, 2)
        XCTAssertEqual(left(66, [("Fable 5.2", 900), ("Opus 5.6", 900)]), alone)   // plenty of week left
        // The week runs out first → its count, not the session's.
        XCTAssertEqual(left(99, [("Fable 5.2", 3), ("Opus 5.6", 5)]), ["Fable 5.2 3", "Opus 5.6 5"])
        // Fable's own cap is used up → only what can still run is listed.
        let capped = left(66, [("Fable 5.2", 0), ("Opus 5.6", 900), ("Haiku 5.5", 9000)])
        XCTAssertEqual(capped.map { $0.prefix(4) }, ["Opus", "Haik"])
        XCTAssertTrue(left(100, []).isEmpty)   // a full week leaves nothing to run
    }

    func testFreshTokenBasisExcludesCacheReads() {
        let m = ModelWindowUsage(model: "Opus",
                                 tokens: TokenCounts(input: 10, output: 20, cacheWrite: 30, cacheRead: 940),
                                 cost: 0, requests: 1)
        let rows = ModelBurn.rows(window: [m], sessionUtil: nil, basis: .freshTokens)
        XCTAssertEqual(rows.first!.perTurnWeight, 60, accuracy: 0.001) // 10+20+30, cacheRead excluded
    }

    func testNoLimitShareWithoutUtilization() {
        let rows = ModelBurn.rows(window: [model("Opus", total: 100, requests: 1)],
                                  sessionUtil: nil, basis: .totalTokens)
        XCTAssertNil(rows.first?.limitSharePerTurn)
    }

    func testEmptyWindow() {
        XCTAssertTrue(ModelBurn.rows(window: [], sessionUtil: 50, basis: .totalTokens).isEmpty)
    }
}

final class LimitCalibrationTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func sample(_ h: Double, _ d: Double) -> LimitCalibration.Sample {
        LimitCalibration.Sample(resetsAt: t0.addingTimeInterval(h * 3600), dollarsPerPercent: d)
    }

    func testRatioNeedsEnoughUtilization() {
        XCTAssertEqual(LimitCalibration.dollarsPerPercent(windowCost: 30, util: 60) ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertNil(LimitCalibration.dollarsPerPercent(windowCost: 3, util: 6))   // rounding-dominated
        XCTAssertNil(LimitCalibration.dollarsPerPercent(windowCost: 0, util: 60))
    }

    func testTypicalIsMedianOfOtherWindows() {
        let hist = [sample(0, 0.4), sample(5, 0.5), sample(10, 0.6), sample(15, 0.5), sample(20, 0.45),
                    sample(25, 5.0)]   // the current window — excluded even with a 60s jitter
        let current = t0.addingTimeInterval(25 * 3600 + 60)
        XCTAssertEqual(LimitCalibration.typical(hist, excluding: current) ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertNil(LimitCalibration.typical(Array(hist.prefix(4)), excluding: current))  // too little history
    }

    func testDriftIsSymmetric() {
        XCTAssertTrue(LimitCalibration.isDrifted(current: 1.0, typical: 0.5))
        XCTAssertTrue(LimitCalibration.isDrifted(current: 0.25, typical: 0.5))
        XCTAssertFalse(LimitCalibration.isDrifted(current: 0.7, typical: 0.5))
    }
}

final class WeeklyReviewTests: XCTestCase {
    private func review(this: Double, last: Double, topThis: Double, topLast: Double) -> WeeklyReview {
        WeeklyReview(thisCost: this, lastCost: last, topTierShareThis: topThis,
                     topTierShareLast: topLast, avgPast4WeeksCost: nil)
    }

    func testCoachingBranches() {
        // Top-tier share high AND rising ≥5pt → the step-down coaching.
        XCTAssertEqual(review(this: 100, last: 100, topThis: 0.7, topLast: 0.6).coaching,
                       "상위 모델(Fable·Opus) 비중이 늘었어요 — 루틴 작업은 한 단계 낮은 모델로 옮겨보세요.")
        // Cost up ≥25% (and the share not the trigger) → the pace-check coaching.
        XCTAssertEqual(review(this: 130, last: 100, topThis: 0.2, topLast: 0.2).coaching,
                       "지난주보다 비용이 늘었어요. 페이스를 점검해 보세요.")
        // Cost down ≥20% → the saved-money coaching.
        XCTAssertEqual(review(this: 70, last: 100, topThis: 0.2, topLast: 0.2).coaching,
                       "지난주보다 절약했어요 👍")
        // Nothing notable → nil.
        XCTAssertNil(review(this: 105, last: 100, topThis: 0.2, topLast: 0.2).coaching)
    }

    func testThisVsLastWeek() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let entries: [WeeklyReview.Entry] = [
            (now.addingTimeInterval(-1 * 86400), ["Opus 4.8": 100]),     // this week
            (now.addingTimeInterval(-8 * 86400), ["Sonnet 4.6": 10]),    // last week
        ]
        let r = WeeklyReview.compute(entries: entries, now: now)!
        XCTAssertEqual(r.thisCost, 100, accuracy: 0.001)
        XCTAssertEqual(r.lastCost, 10, accuracy: 0.001)
        XCTAssertEqual(r.topTierShareThis, 1.0, accuracy: 0.001)   // this week was all Opus
        XCTAssertEqual(r.topTierShareLast, 0.0, accuracy: 0.001)
        XCTAssertEqual(r.costDeltaPct ?? 0, 900, accuracy: 0.1)
    }

    func testTopTierCountsFableAndOpus() {
        // Fable is the priciest tier now — it counts toward the share alongside Opus.
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let entries: [WeeklyReview.Entry] = [
            (now.addingTimeInterval(-1 * 86400), ["Fable 5.2": 50, "Opus 5.5": 30, "Sonnet 5.5": 20]),
        ]
        XCTAssertEqual(WeeklyReview.compute(entries: entries, now: now)?.topTierShareThis ?? 0, 0.8, accuracy: 0.001)
    }

    func testTopTierSharesPerWeek() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let entries: [WeeklyReview.Entry] = [
            // this week (w0): 80% top tier
            (now.addingTimeInterval(-1 * 86400), ["Opus 4.8": 80, "Sonnet 4.6": 20]),
            // last week (w1): 20% top tier
            (now.addingTimeInterval(-8 * 86400), ["Fable 5.2": 20, "Sonnet 4.6": 80]),
        ]
        let shares = WeeklyReview.topTierShares(entries: entries, now: now, weeks: 4)
        XCTAssertEqual(shares.count, 4)
        XCTAssertEqual(shares[0].topTierShare, 0.8, accuracy: 0.001)
        XCTAssertTrue(shares[0].hasUsage)
        XCTAssertEqual(shares[1].topTierShare, 0.2, accuracy: 0.001)
        XCTAssertFalse(shares[2].hasUsage)   // no data 2-3 weeks ago
        XCTAssertFalse(shares[3].hasUsage)
    }

    func testNilWhenNoRecentData() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let entries: [WeeklyReview.Entry] = [
            (now.addingTimeInterval(-40 * 86400), ["Opus 4.8": 100]),   // too old
        ]
        XCTAssertNil(WeeklyReview.compute(entries: entries, now: now))
    }

    func testAvgPast4WeeksExcludesCurrentAndZeroWeeks() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let entries: [WeeklyReview.Entry] = [
            (now.addingTimeInterval(-1 * 86400), ["m": 100]),    // this week: $100 — excluded from the avg
            (now.addingTimeInterval(-8 * 86400), ["m": 50]),     // last week (bucket 0): $50
            (now.addingTimeInterval(-22 * 86400), ["m": 30]),    // 3 weeks ago (bucket 2): $30
            // bucket 1 (2 weeks ago) and bucket 3 (4 weeks ago): no usage, excluded from the average
        ]
        let r = WeeklyReview.compute(entries: entries, now: now)!
        XCTAssertEqual(r.avgPast4WeeksCost ?? 0, 40, accuracy: 0.001)   // (50 + 30) / 2
        XCTAssertEqual(r.costDeltaVsAvgPct ?? 0, 150, accuracy: 0.1)    // 100 vs 40 avg
    }

    func testNilAvgWhenNoPastWeekHasUsage() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let entries: [WeeklyReview.Entry] = [
            (now.addingTimeInterval(-1 * 86400), ["m": 100]),   // only this week
        ]
        let r = WeeklyReview.compute(entries: entries, now: now)!
        XCTAssertNil(r.avgPast4WeeksCost)
        XCTAssertNil(r.costDeltaVsAvgPct)
    }

    func testEntriesFromDailyUsageUseCost() {
        let day = DailyUsage(date: "2023-11-13", byModel: ["Opus 4.8": .init(tokens: 9, cost: 2.5)], sessions: 1, turns: 3)
        let e = WeeklyReview.entries(from: [day])
        XCTAssertEqual(e.count, 1)
        XCTAssertEqual(e.first?.costByModel["Opus 4.8"] ?? 0, 2.5, accuracy: 1e-9)
    }
}

final class DailyUsageTests: XCTestCase {
    private func day(_ date: String, cost: Double) -> DailyUsage {
        DailyUsage(date: date, byModel: ["Opus 5.5": .init(tokens: 1, cost: cost)], sessions: 1, turns: 1)
    }

    func testFreshCompleteDaysReplaceStoredOnesAndPartialDaysDoNot() {
        let stored = [day("2026-11-10", cost: 1), day("2026-11-15", cost: 2), day("2026-11-20", cost: 3)]
        let fresh  = [day("2026-11-15", cost: 9),    // partial first day of the scan → ignored
                      day("2026-11-20", cost: 7),    // complete → replaces stored
                      day("2026-11-21", cost: 5)]    // new
        let merged = DailyUsage.merge(stored: stored, fresh: fresh, fullFrom: "2026-11-16")
        XCTAssertEqual(merged.map(\.date), ["2026-11-10", "2026-11-15", "2026-11-20", "2026-11-21"])
        XCTAssertEqual(merged.map(\.cost), [1, 2, 7, 5])
    }

    func testTotalsSumAcrossModels() {
        let d = DailyUsage(date: "2026-11-20", byModel: ["Fable 5.2": .init(tokens: 10, cost: 3),
                                                         "Opus 5.5": .init(tokens: 5, cost: 1)])
        XCTAssertEqual(d.cost, 4, accuracy: 1e-9)
        XCTAssertEqual(d.tokens, 15)
    }
}

final class PlanFitSignalTests: XCTestCase {
    func testConsistentlyHighAcrossAllWeeks() {
        let v = PlanFitSignal.evaluate(weeklyPeaks: [95, 92, 98])
        XCTAssertEqual(v?.verdict, .consistentlyHigh)
        XCTAssertEqual(v?.weeksObserved, 3)
    }

    func testConsistentlyLowAcrossAllWeeks() {
        let v = PlanFitSignal.evaluate(weeklyPeaks: [10, 25, 5, 15])
        XCTAssertEqual(v?.verdict, .consistentlyLow)
    }

    func testMixedPatternStaysSilent() {
        XCTAssertNil(PlanFitSignal.evaluate(weeklyPeaks: [95, 20, 92]))
    }

    func testTooFewWeeksStaysSilent() {
        XCTAssertNil(PlanFitSignal.evaluate(weeklyPeaks: [95, 98]))
    }

    func testWeeklyPeaksBucketsByWeekAndExcludesCurrentWeek() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = [
            UsageSample(at: now.addingTimeInterval(-1 * 86400), session: nil, weekly: 99),   // this week — excluded
            UsageSample(at: now.addingTimeInterval(-8 * 86400), session: nil, weekly: 40),
            UsageSample(at: now.addingTimeInterval(-9 * 86400), session: nil, weekly: 55),    // same bucket, higher peak
            UsageSample(at: now.addingTimeInterval(-22 * 86400), session: nil, weekly: 20),
        ]
        let peaks = PlanFitSignal.weeklyPeaks(samples: samples, now: now, weeks: 5)
        XCTAssertEqual(peaks, [55, 20])   // bucket "2 weeks ago" had no samples, skipped entirely
    }

    func testWeeklyPeaksEmptyWithNoHistory() {
        XCTAssertEqual(PlanFitSignal.weeklyPeaks(samples: [], now: Date(), weeks: 5), [])
    }
}

final class AdviceTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)
    private func model(_ name: String, total: Int, requests: Int, cost: Double) -> ModelWindowUsage {
        ModelWindowUsage(model: name, tokens: TokenCounts(cacheRead: total), cost: cost, requests: requests)
    }

    func testAtRiskGivesCriticalPacingTip() {
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let tips = Advice.compute(session: p, weekly: nil, sessionUtil: 70, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now)
        XCTAssertEqual(tips.first?.kind, .sessionPacing)
        XCTAssertEqual(tips.first?.level, .critical)
    }

    func testPacingTipIsConcreteWithTurnsAndLever() {
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let models = [model("Opus 4.8", total: 100, requests: 40, cost: 10)]   // 40 turns at 80% util
        let tips = Advice.compute(session: p, weekly: nil, sessionUtil: 80, weeklyUtil: nil,
                                  models: models, warnThreshold: 80, now: now)
        let pacing = tips.first { $0.kind == .sessionPacing }
        XCTAssertEqual(pacing?.level, .critical)
        XCTAssertTrue(pacing?.text.contains("턴") ?? false)        // turn estimate present
        XCTAssertTrue(pacing?.text.contains("시간당") ?? false)    // concrete target-rate lever
    }

    func testPacingTipOffersModelLeverForLightTopTierTurns() {
        // Light Fable 5.2 turns (80 output/turn) → the at-risk tip names the step
        // down, since a cheaper model draws less limit per turn.
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let tokens = TokenCounts(input: 0, output: 400, cacheWrite: 0, cacheRead: 10_000)
        let fable = ModelWindowUsage(model: "Fable 5.2", tokens: tokens,
                                     cost: Pricing.cost(for: tokens, model: "claude-fable-5-2"), requests: 5)
        let tips = Advice.compute(session: p, weekly: nil, sessionUtil: 80, weeklyUtil: nil,
                                  models: [fable], warnThreshold: 80, now: now)
        let text = tips.first { $0.kind == .sessionPacing }?.text ?? ""
        XCTAssertTrue(text.contains("Fable 5.2 대신 Opus 5.6로"), text)

        // Heavy turns justify the tier → no model lever.
        let heavy = ModelWindowUsage(model: "Fable 5.2", tokens: TokenCounts(output: 10_000),
                                     cost: 1, requests: 5)
        let heavyText = Advice.compute(session: p, weekly: nil, sessionUtil: 80, weeklyUtil: nil,
                                       models: [heavy], warnThreshold: 80, now: now)
            .first { $0.kind == .sessionPacing }?.text ?? ""
        XCTAssertFalse(heavyText.contains("대신"))
    }

    func testNearMissPacingIsCalmer() {
        // Hits full ~5m before reset → barely blocked → warn, not critical.
        let p = Projection(ratePerHour: 30, timeToFull: 6900, secondsToReset: 7200, verdict: .atRisk)
        let tips = Advice.compute(session: p, weekly: nil, sessionUtil: 70, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now)
        XCTAssertEqual(tips.first { $0.kind == .sessionPacing }?.level, .warn)
    }

    func testPacingTipNotesFasterThanUsualHour() {
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let tips = Advice.compute(session: p, weekly: nil, sessionUtil: 70, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, typicalHourRate: 10)
        XCTAssertTrue(tips.first { $0.kind == .sessionPacing }?.text.contains("빠른 편") ?? false)
    }

    func testPacingTipNotesNormalForThisHour() {
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let tips = Advice.compute(session: p, weekly: nil, sessionUtil: 70, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, typicalHourRate: 38)
        XCTAssertTrue(tips.first { $0.kind == .sessionPacing }?.text.contains("원래 이 정도") ?? false)
    }

    func testPacingTipSilentOnHourWithoutBaseline() {
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let tips = Advice.compute(session: p, weekly: nil, sessionUtil: 70, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now)
        let text = tips.first { $0.kind == .sessionPacing }?.text ?? ""
        XCTAssertFalse(text.contains("빠른 편"))
        XCTAssertFalse(text.contains("원래 이 정도"))
    }

    func testResetImminentTip() {
        let p = Projection(ratePerHour: 3, timeToFull: 99999, secondsToReset: 600,
                           verdict: .safe, projectedAtReset: 92)
        let tips = Advice.compute(session: p, weekly: nil, sessionUtil: 90, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now)
        XCTAssertTrue(tips.contains { $0.kind == .resetImminent })
    }

    func testWeeklyAtRiskWordingIsDirect() {
        let wk = Projection(ratePerHour: 2, timeToFull: 1000, secondsToReset: 3 * 24 * 3600, verdict: .atRisk)
        let tips = Advice.compute(session: nil, weekly: wk, sessionUtil: nil, weeklyUtil: 85,
                                  models: [], warnThreshold: 80, now: now)
        let weekly = tips.first { $0.kind == .weeklyDefer }
        XCTAssertTrue(weekly?.text.contains("바닥") ?? false)
    }

    func testWeeklyAtRiskTipOffersModelLever() {
        // Weekly is the binding limit: the at-risk weekly tip names the step down too.
        let wk = Projection(ratePerHour: 2, timeToFull: 1000, secondsToReset: 3 * 24 * 3600, verdict: .atRisk)
        let tokens = TokenCounts(input: 0, output: 400, cacheWrite: 0, cacheRead: 10_000)
        let fable = ModelWindowUsage(model: "Fable 5.2", tokens: tokens,
                                     cost: Pricing.cost(for: tokens, model: "claude-fable-5-2"), requests: 5)
        let tips = Advice.compute(session: nil, weekly: wk, sessionUtil: nil, weeklyUtil: 85,
                                  models: [fable], warnThreshold: 80, now: now)
        let text = tips.first { $0.kind == .weeklyDefer }?.text ?? ""
        XCTAssertTrue(text.contains("Fable 5.2 대신 Opus 5.6로"), text)
    }

    func testWeeklyDeferNamesDominantProject() {
        let wk = Projection(ratePerHour: 2, timeToFull: 1000, secondsToReset: 3 * 24 * 3600, verdict: .atRisk)
        let tips = Advice.compute(session: nil, weekly: wk, sessionUtil: nil, weeklyUtil: 85,
                                  models: [], warnThreshold: 80, now: now,
                                  topWeeklyProject: (name: "acme-web", sharePct: 72))
        let weekly = tips.first { $0.kind == .weeklyDefer }
        XCTAssertTrue(weekly?.text.contains("acme-web") ?? false)
    }

    func testWeeklyDeferOmitsProjectWhenSpreadOut() {
        let wk = Projection(ratePerHour: 2, timeToFull: 1000, secondsToReset: 3 * 24 * 3600, verdict: .atRisk)
        let tips = Advice.compute(session: nil, weekly: wk, sessionUtil: nil, weeklyUtil: 85,
                                  models: [], warnThreshold: 80, now: now,
                                  topWeeklyProject: (name: "acme-web", sharePct: 30))
        let weekly = tips.first { $0.kind == .weeklyDefer }
        XCTAssertFalse(weekly?.text.contains("acme-web") ?? true)
    }

    func testHeadroomTipWhenUnderUsing() {
        // Burning steadily but only on track to reach ~50% by reset → 50% headroom.
        let safe = Projection(ratePerHour: 5, timeToFull: 36000, secondsToReset: 7200,
                              verdict: .safe, projectedAtReset: 50)
        let tips = Advice.compute(session: safe, weekly: nil, sessionUtil: 40, weeklyUtil: 20,
                                  models: [], warnThreshold: 80, now: now)
        XCTAssertTrue(tips.contains { $0.kind == .headroom })
    }

    func testNoHeadroomTipWhenOnTrackToFill() {
        let safe = Projection(ratePerHour: 12, timeToFull: 4000, secondsToReset: 3600,
                              verdict: .safe, projectedAtReset: 95)
        let tips = Advice.compute(session: safe, weekly: nil, sessionUtil: 80, weeklyUtil: 20,
                                  models: [], warnThreshold: 80, now: now)
        XCTAssertFalse(tips.contains { $0.kind == .headroom })
    }

    func testCostHeavyModelTip() {
        let models = [model("Opus 4.8", total: 500_000, requests: 5, cost: 300),
                      model("Sonnet 4.6", total: 500_000, requests: 5, cost: 30)]
        let tips = Advice.compute(session: nil, weekly: nil, sessionUtil: 20, weeklyUtil: 20,
                                  models: models, warnThreshold: 80, now: now)
        XCTAssertTrue(tips.contains { $0.kind == .costModel })
    }

    func testWeeklyAtRiskBelowThresholdStillWarnsAndSuppressesHealthy() {
        // Weekly at 60% (< warn 80) but projected to run out: used to yield NO weekly
        // tip and fall through to "더 써도 됩니다" despite every other surface warning.
        let session = Projection(ratePerHour: 5, timeToFull: 36000, secondsToReset: 3600, verdict: .safe)
        let wk = Projection(ratePerHour: 2, timeToFull: 50_000, secondsToReset: 3 * 86400, verdict: .atRisk)
        let tips = Advice.compute(session: session, weekly: wk, sessionUtil: 20, weeklyUtil: 60,
                                  models: [], warnThreshold: 80, now: now)
        XCTAssertTrue(tips.contains { $0.kind == .weeklyDefer })
        XCTAssertFalse(tips.contains { $0.kind == .healthy })
    }

    func testNearALimitGetsAWatchNoteNotHealthy() {
        // Warn threshold 90: at 88% the badge says "한도에 가까워요", so no "더 써도 됩니다" —
        // but no warning below the user's own threshold either.
        let safe = Projection(ratePerHour: 2, timeToFull: 36000, secondsToReset: 3600, verdict: .safe, projectedAtReset: 40)
        func tips(session: Double, weekly: Double) -> [AdviceTip] {
            Advice.compute(session: safe, weekly: safe, sessionUtil: session, weeklyUtil: weekly,
                           models: [], warnThreshold: 90, now: now)
        }
        XCTAssertEqual(tips(session: 20, weekly: 88).map(\.text), ["주간 88% 사용 중 — 추세를 잠시 지켜보세요."])
        XCTAssertEqual(tips(session: 20, weekly: 88).map(\.kind), [.watch])
        XCTAssertFalse(tips(session: 88, weekly: 40).contains { $0.kind == .healthy })
        XCTAssertEqual(tips(session: 20, weekly: 92).map(\.kind), [.weeklyDefer])   // past it, as before
        XCTAssertEqual(tips(session: 20, weekly: 60).map(\.kind), [.headroom])
    }

    func testWeekOnPaceToEndNearlySpentSaysSoInsteadOfHealthy() {
        // "주간 20% 사용 중 — 지켜보세요" alone wouldn't say why.
        let safe = Projection(ratePerHour: 2, timeToFull: 36000, secondsToReset: 3600, verdict: .safe, projectedAtReset: 40)
        func tips(weekly: Double, endsAt end: Double) -> [AdviceTip] {
            let wp = Projection(ratePerHour: 0.6, timeToFull: 999_999, secondsToReset: 86400, verdict: .safe, projectedAtReset: end)
            return Advice.compute(session: safe, weekly: wp, sessionUtil: 20, weeklyUtil: weekly,
                                  models: [], warnThreshold: 90, now: now)
        }
        XCTAssertEqual(tips(weekly: 20, endsAt: 93.4).map(\.text), ["주간 20% 사용 중 — 이 속도면 리셋까지 거의 다 써요(~93%)."])
        XCTAssertEqual(tips(weekly: 20, endsAt: 93.4).map(\.kind), [.watch])
        XCTAssertEqual(tips(weekly: 88, endsAt: 93.4).map(\.text), ["주간 88% 사용 중 — 추세를 잠시 지켜보세요."])
        XCTAssertEqual(tips(weekly: 20, endsAt: 89.9).map(\.kind), [.headroom])
    }

    func testHealthyWhenAllCalm() {
        let safe = Projection(ratePerHour: 5, timeToFull: 36000, secondsToReset: 3600, verdict: .safe)
        let tips = Advice.compute(session: safe, weekly: nil, sessionUtil: 20, weeklyUtil: 20,
                                  models: [], warnThreshold: 80, now: now)
        XCTAssertEqual(tips.map(\.kind), [.healthy])
    }

    func testContextHeavyTipFiresWhenLargeAndActive() {
        let safe = Projection(ratePerHour: 8, timeToFull: 20000, secondsToReset: 7200, verdict: .safe)
        let tips = Advice.compute(session: safe, weekly: nil, sessionUtil: 40, weeklyUtil: 20,
                                  models: [], contextTokens: 350_000, warnThreshold: 80, now: now)
        let ctx = tips.first { $0.kind == .contextHeavy }
        XCTAssertNotNil(ctx)
        XCTAssertTrue(ctx?.text.contains("compact") ?? false)
        XCTAssertTrue(ctx?.text.contains("새 대화") ?? false)
    }

    func testNoContextTipWhenSmallOrIdle() {
        let safe = Projection(ratePerHour: 8, timeToFull: 20000, secondsToReset: 7200, verdict: .safe)
        // Small context → no tip.
        XCTAssertFalse(Advice.compute(session: safe, weekly: nil, sessionUtil: 40, weeklyUtil: 20,
                                      models: [], contextTokens: 40_000, warnThreshold: 80, now: now)
            .contains { $0.kind == .contextHeavy })
        // Large context but no session usage → not relevant.
        XCTAssertFalse(Advice.compute(session: safe, weekly: nil, sessionUtil: 0, weeklyUtil: 20,
                                      models: [], contextTokens: 150_000, warnThreshold: 80, now: now)
            .contains { $0.kind == .contextHeavy })
    }

    func testSessionImbalanceTipWhenAggressiveThenWasted() {
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 20, endedAt: 15)]
        let tips = Advice.compute(session: nil, weekly: nil, sessionUtil: nil, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
        let tip = tips.first { $0.kind == .sessionImbalance }
        XCTAssertEqual(tip?.level, .info)
        XCTAssertTrue(tip?.text.contains("99%") ?? false)
    }

    func testSessionImbalanceTipWhenIdleThenAggressive() {
        let recaps = [SessionCoach.Recap(peak: 30, endedAt: 25), SessionCoach.Recap(peak: 95, endedAt: 95)]
        let tips = Advice.compute(session: nil, weekly: nil, sessionUtil: nil, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
        let tip = tips.first { $0.kind == .sessionImbalance }
        XCTAssertEqual(tip?.level, .warn)
    }

    func testSessionImbalanceGroundsReassuranceInLiveSession() {
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 20, endedAt: 15)]
        let live = Projection(ratePerHour: 2, timeToFull: nil, secondsToReset: 7200, verdict: .idle)
        let tips = Advice.compute(session: live, weekly: nil, sessionUtil: 8, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
        let tip = tips.first { $0.kind == .sessionImbalance }
        XCTAssertTrue(tip?.text.contains("지금 세션은 아직 8%") ?? false)
    }

    func testSessionImbalanceOmitsLiveNoteUnlessBothLimitsHaveRoom() throws {
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 20, endedAt: 15)]
        let calm = Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: 7200, verdict: .idle)
        func saysRelax(session: Double, weekly: Double, _ wp: Projection? = nil, pace: Projection? = nil) throws -> Bool {
            let tips = Advice.compute(session: pace ?? calm, weekly: wp, sessionUtil: session, weeklyUtil: weekly,
                                      models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
            return try XCTUnwrap(tips.first { $0.kind == .sessionImbalance }).text.contains("편하게 쓰세요")
        }
        XCTAssertTrue(try saysRelax(session: 8, weekly: 40))
        XCTAssertFalse(try saysRelax(session: 85, weekly: 40))   // was "아직 85%밖에 안 썼으니 편하게 쓰세요"
        XCTAssertFalse(try saysRelax(session: 8, weekly: 92))    // the week is nearly gone
        let fast = Projection(ratePerHour: 2, timeToFull: 25 * 3600, secondsToReset: 3 * 86400, verdict: .atRisk)
        XCTAssertFalse(try saysRelax(session: 8, weekly: 50, fast))
        // Only 20% so far, but on pace to use the rest by the reset: nothing to relax into.
        func pace(endsAt end: Double) -> Projection {
            Projection(ratePerHour: 16, timeToFull: 5 * 3600, secondsToReset: 4.5 * 3600, verdict: .safe, projectedAtReset: end)
        }
        XCTAssertFalse(try saysRelax(session: 20, weekly: 40, pace: pace(endsAt: 90)))
        XCTAssertTrue(try saysRelax(session: 20, weekly: 40, pace: pace(endsAt: 89.9)))
    }

    func testSessionImbalanceOmitsLiveNoteWhenLiveSessionAtRisk() {
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 20, endedAt: 15)]
        let live = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let tips = Advice.compute(session: live, weekly: nil, sessionUtil: 70, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
        let tip = tips.first { $0.kind == .sessionImbalance }
        XCTAssertFalse(tip?.text.contains("지금 세션은") ?? true)
    }

    func testSessionImbalanceNotesRepeatingStreak() {
        let recaps = [SessionCoach.Recap(peak: 20, endedAt: 15), SessionCoach.Recap(peak: 99, endedAt: 99),
                      SessionCoach.Recap(peak: 20, endedAt: 15)]
        let tips = Advice.compute(session: nil, weekly: nil, sessionUtil: nil, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
        let tip = tips.first { $0.kind == .sessionImbalance }
        XCTAssertTrue(tip?.text.contains("습관이 된 것 같아요") ?? false)
    }

    func testSessionImbalanceUsesShapeNotRawLeftoverThreshold() {
        // last peaked/ended at 58% — .even by SessionCoach.shape() (not < 55), so
        // the imbalance tip should NOT fire even though leftover (42) used to clear
        // the old ad hoc >= 40 threshold on its own.
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 58, endedAt: 58)]
        let tips = Advice.compute(session: nil, weekly: nil, sessionUtil: nil, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
        XCTAssertFalse(tips.contains { $0.kind == .sessionImbalance })
    }

    func testSessionImbalanceOmitsLiveNoteWhileMeasuring() {
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 20, endedAt: 15)]
        let tips = Advice.compute(session: .measuring, weekly: nil, sessionUtil: 3, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
        let tip = tips.first { $0.kind == .sessionImbalance }
        XCTAssertFalse(tip?.text.contains("지금 세션은") ?? true)
    }

    func testWeeklyDeferSurvivesCapWithSessionImbalancePresent() {
        // Before the fix, sessionPacing + contextHeavy + sessionImbalance alone
        // filled the 3-slot cap, silently dropping weeklyDefer. Weekly is now
        // computed first so it keeps its seat.
        let atRisk = Projection(ratePerHour: 40, timeToFull: 600, secondsToReset: 7200, verdict: .atRisk)
        let wk = Projection(ratePerHour: 2, timeToFull: 1000, secondsToReset: 3 * 24 * 3600, verdict: .atRisk)
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 20, endedAt: 15)]
        let tips = Advice.compute(session: atRisk, weekly: wk, sessionUtil: 90, weeklyUtil: 92,
                                  models: [], contextTokens: 150_000, warnThreshold: 80, now: now,
                                  recentSessionRecaps: recaps)
        XCTAssertTrue(tips.contains { $0.kind == .weeklyDefer })
    }

    func testNoSessionImbalanceTipWhenEven() {
        let recaps = [SessionCoach.Recap(peak: 70, endedAt: 65), SessionCoach.Recap(peak: 75, endedAt: 70)]
        let tips = Advice.compute(session: nil, weekly: nil, sessionUtil: nil, weeklyUtil: nil,
                                  models: [], warnThreshold: 80, now: now, recentSessionRecaps: recaps)
        XCTAssertFalse(tips.contains { $0.kind == .sessionImbalance })
    }

    func testFullSessionSaysBlockedWhateverThePace() {
        func pace(_ v: PaceVerdict, _ rate: Double, _ ttf: TimeInterval?, resetIn: TimeInterval = 9720) -> Projection {
            Projection(ratePerHour: rate, timeToFull: ttf, secondsToReset: resetIn, verdict: v)
        }
        // A light last session normally adds "지금 세션은 아직 N%밖에 안 썼으니 편하게 쓰세요".
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 20, endedAt: 15)]
        func texts(_ p: Projection, recaps: [SessionCoach.Recap] = []) -> [String] {
            Advice.compute(session: p, weekly: nil, sessionUtil: 100, weeklyUtil: 40, models: [],
                           warnThreshold: 80, now: now, recentSessionRecaps: recaps).map(\.text)
        }
        // Just filled up the last 45 min still read as a burn; after that nothing moves.
        for p in [pace(.atRisk, 30, 0), pace(.idle, 0, nil), pace(.measuring, 0, nil)] {
            XCTAssertEqual(texts(p), ["세션 한도를 다 썼어요. 리셋(2h 42m 뒤)까지 막혀요."])
            XCTAssertFalse(texts(p, recaps: recaps).joined().contains("편하게 쓰세요"))
        }
        // Close to the reset: said once, not again as "리셋 10m 전".
        XCTAssertEqual(texts(pace(.idle, 0, nil, resetIn: 600)), ["세션 한도를 다 썼어요. 리셋(10m 뒤)까지 막혀요."])
    }

    func testFullWeeklySaysBlockedAndSilencesTheSession() {
        let wk = Projection(ratePerHour: 0.7, timeToFull: 0, secondsToReset: 32 * 3600, verdict: .atRisk)
        let fast = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let nearReset = Projection(ratePerHour: 3, timeToFull: 99999, secondsToReset: 600, verdict: .safe, projectedAtReset: 92)
        func texts(_ s: Projection, _ util: Double, _ w: Projection) -> [String] {
            Advice.compute(session: s, weekly: w, sessionUtil: util, weeklyUtil: 100, models: [],
                           warnThreshold: 80, now: now).map(\.text)
        }
        // A session about to fill, about to reset, or full too: the week is what blocks.
        for (s, util) in [(fast, 70.0), (nearReset, 90), (fast, 100)] {
            XCTAssertEqual(texts(s, util, wk), ["주간 한도를 다 썼어요. 리셋(1d 8h 뒤)까지 막혀요."])
        }
        // Both full, but the week resets first: the session is the longer wait.
        let ending = Projection(ratePerHour: 0.7, timeToFull: 0, secondsToReset: 3600, verdict: .atRisk)
        XCTAssertEqual(texts(fast, 100, ending), ["세션 한도를 다 썼어요. 리셋(2h 0m 뒤)까지 막혀요."])
    }

    func testCapsAtThreeTips() {
        let atRisk = Projection(ratePerHour: 40, timeToFull: 600, secondsToReset: 7200, verdict: .atRisk)
        let models = [model("Opus 4.8", total: 500_000, requests: 5, cost: 300),
                      model("Sonnet 4.6", total: 500_000, requests: 5, cost: 30)]
        let tips = Advice.compute(session: atRisk, weekly: nil, sessionUtil: 95, weeklyUtil: 92,
                                  models: models, warnThreshold: 80, now: now)
        XCTAssertLessThanOrEqual(tips.count, 3)
        XCTAssertEqual(tips.first?.kind, .sessionPacing)   // critical first
    }
}

final class OAuthUsageParseTests: XCTestCase {
    func testParsesISOWindows() {
        let json = """
        {"status":"allowed",
         "five_hour":{"utilization":42,"resets_at":"2026-06-12T05:09:59Z"},
         "seven_day":{"utilization":86.5,"resets_at":"2026-06-16T10:59:59Z"}}
        """.data(using: .utf8)!
        let snap = OAuthUsageClient.parse(json)
        XCTAssertNil(snap.error)
        XCTAssertTrue(snap.hasData)
        XCTAssertEqual(snap.status, "allowed")
        XCTAssertEqual(snap.session5h?.utilization, 42)
        XCTAssertEqual(snap.session5h?.fraction ?? 0, 0.42, accuracy: 0.0001)
        XCTAssertNotNil(snap.session5h?.resetsAt)
        XCTAssertEqual(snap.weekly7d?.utilization ?? 0, 86.5, accuracy: 0.0001)
        XCTAssertTrue(snap.scopedWeekly.isEmpty)
    }

    func testParsesModelScopedWeeklyCap() {
        // Current shape: the Fable cap is a `weekly_scoped` entry in `limits`, sized
        // by `weekly_scoped_shares` (limit_index = its index in `limits`). The
        // surface-scoped entry is a different quota, not a model cap.
        let json = """
        {"five_hour":{"utilization":44,"resets_at":"2026-11-23T07:10:00.300231+00:00"},
         "seven_day":{"utilization":40,"resets_at":"2026-11-24T11:00:00.300249+00:00"},
         "seven_day_opus":null,
         "limits":[
          {"kind":"session","percent":44,"resets_at":"2026-11-23T07:10:00Z","scope":null},
          {"kind":"weekly_all","percent":40,"resets_at":"2026-11-24T11:00:00Z","scope":null},
          {"kind":"weekly_scoped","percent":12,"resets_at":"2026-11-24T11:00:00.300399+00:00",
           "scope":{"model":{"id":null,"display_name":"Fable"},"surface":null}},
          {"kind":"weekly_scoped","percent":70,"resets_at":"2026-11-24T11:00:00Z",
           "scope":{"model":null,"surface":"cowork"}}],
         "weekly_scoped_shares":[{"limit_index":2,"used_percent_of_weekly":6,"allowance_percent_of_weekly":50}]}
        """.data(using: .utf8)!
        let snap = OAuthUsageClient.parse(json)
        XCTAssertEqual(snap.scopedWeekly.count, 1)
        let f = snap.scopedWeekly.first
        XCTAssertEqual(f?.model, "Fable")
        XCTAssertEqual(f?.window.utilization, 12)
        XCTAssertNotNil(f?.window.resetsAt)
        XCTAssertEqual(f?.allowancePctOfWeekly, 50)
        XCTAssertEqual(f?.usedPctOfWeekly, 6)
    }

    func testParsesOpusAndEpochReset() {
        let json = """
        {"five_hour":{"utilization":10,"resets_at":1781157378},
         "seven_day":{"utilization":20,"resets_at":"2026-06-16T10:59:59Z"},
         "seven_day_opus":{"utilization":33,"resets_at":"2026-06-16T10:59:59Z"}}
        """.data(using: .utf8)!
        let snap = OAuthUsageClient.parse(json)
        XCTAssertEqual(snap.scopedWeekly.map(\.model), ["Opus"])   // older shape still read
        XCTAssertEqual(snap.scopedWeekly.first?.window.utilization, 33)
        XCTAssertNil(snap.scopedWeekly.first?.allowancePctOfWeekly)
        XCTAssertNotNil(snap.session5h?.resetsAt) // epoch number parsed
    }

    func testScopedCapCoversItsFamilyAndBoundsWhatsLeft() {
        let fable = ScopedWeeklyLimit(model: "Fable", window: LimitWindow(utilization: 12, resetsAt: nil),
                                      allowancePctOfWeekly: 50, usedPctOfWeekly: 6)
        XCTAssertTrue(fable.covers("Fable 5.2"))
        XCTAssertTrue(fable.covers("Claude Fable 5"))
        XCTAssertFalse(fable.covers("Opus 5.5"))
        // Weekly 40% used: 60% left overall, but Fable's own cap has 50 − 6 = 44% left.
        XCTAssertEqual(fable.remainingPctOfWeekly(weeklyUtil: 40), 44)
        // Weekly nearly gone: the weekly limit binds before the cap does.
        XCTAssertEqual(fable.remainingPctOfWeekly(weeklyUtil: 90), 10)
        // No `used` reported: derive it from the cap's own % (12% of 50 = 6).
        let noUsed = ScopedWeeklyLimit(model: "Fable", window: LimitWindow(utilization: 12, resetsAt: nil),
                                       allowancePctOfWeekly: 50, usedPctOfWeekly: nil)
        XCTAssertEqual(noUsed.remainingPctOfWeekly(weeklyUtil: 40) ?? 0, 44, accuracy: 0.001)
    }

    private func fableCap(util: Double, used: Double, resetsAt: Date?) -> ScopedWeeklyLimit {
        ScopedWeeklyLimit(model: "Fable", window: LimitWindow(utilization: util, resetsAt: resetsAt),
                          allowancePctOfWeekly: 50, usedPctOfWeekly: used)
    }

    func testCapPaceRunsFromAMidWeekRestart() {
        // 4 days in, restarted 2 days ago: 60% in 48h fills the other 40% in 32h, not 64h.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reset = now.addingTimeInterval(3 * 86400)
        func hoursToFull(_ restart: Date?) -> Double {
            let c = ScopedCapStatus.evaluate(scoped: [fableCap(util: 60, used: 30, resetsAt: reset)],
                                             weekly: LimitWindow(utilization: 35, resetsAt: reset),
                                             now: now, restartedAt: restart)
            return (c.first?.projection.timeToFull ?? 0) / 3600
        }
        XCTAssertEqual(hoursToFull(nil), 64, accuracy: 0.01)
        XCTAssertEqual(hoursToFull(now.addingTimeInterval(-2 * 86400)), 32, accuracy: 0.01)
        // Too soon after the restart to judge → the whole-week average, not silence.
        XCTAssertEqual(hoursToFull(now.addingTimeInterval(-3600)), 64, accuracy: 0.01)
    }

    func testScopedCapBindsFirstOnlyWhenItsShareIsTighter() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reset = now.addingTimeInterval(2 * 86400)
        // Weekly 40% (60 left) vs Fable 45 of its 50 (5 left) → Fable stops first.
        let tight = ScopedCapStatus.evaluate(scoped: [fableCap(util: 90, used: 45, resetsAt: reset)],
                                             weekly: LimitWindow(utilization: 40, resetsAt: reset), now: now)
        XCTAssertEqual(tight.first?.bindsFirst, true)
        // Weekly 95% (5 left) vs Fable 6 of 50 → the weekly limit is the tighter one.
        let loose = ScopedCapStatus.evaluate(scoped: [fableCap(util: 12, used: 6, resetsAt: reset)],
                                             weekly: LimitWindow(utilization: 95, resetsAt: reset), now: now)
        XCTAssertEqual(loose.first?.bindsFirst, false)
        // An expired cap describes last week — dropped.
        XCTAssertTrue(ScopedCapStatus.evaluate(scoped: [fableCap(util: 90, used: 45, resetsAt: now.addingTimeInterval(-1))],
                                               weekly: nil, now: now).isEmpty)
    }

    func testCapAlertsFireOnceAndOnlyWhenTheCapBindsFirst() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reset = now.addingTimeInterval(2 * 86400)
        let weekly = LimitWindow(utilization: 40, resetsAt: reset)
        let caps = ScopedCapStatus.evaluate(scoped: [fableCap(util: 92, used: 46, resetsAt: reset)],
                                            weekly: weekly, now: now)
        var state = LimitAlertState()
        func run(_ c: [ScopedCapStatus]) -> [String] {
            LimitAlerts.evaluate(session: nil, weekly: weekly, sessionProjection: nil, weeklyProjection: nil,
                                 status: nil, warnThreshold: 80, scopedCaps: c, state: &state, now: now).map(\.id)
        }
        // Crossed 75 and 90 at once → only the higher tier, plus the pace warning.
        XCTAssertEqual(Set(run(caps)), ["cap-Fable-90", "risk-cap-Fable"])
        XCTAssertEqual(run(caps), [])   // once per episode
        // One reading without cap data doesn't re-arm — the next normal one stays quiet.
        _ = run([])
        XCTAssertEqual(run(caps), [])
        // A new week (weekly window expired) re-arms.
        _ = LimitAlerts.evaluate(session: nil, weekly: LimitWindow(utilization: 40, resetsAt: now.addingTimeInterval(-1)),
                                 sessionProjection: nil, weeklyProjection: nil, status: nil, warnThreshold: 80,
                                 scopedCaps: [], state: &state, now: now)
        XCTAssertNil(state.scopedTier)
        // Weekly is the tighter limit → silent, but the tier still advances.
        let loose = ScopedCapStatus.evaluate(scoped: [fableCap(util: 92, used: 46, resetsAt: reset)],
                                             weekly: LimitWindow(utilization: 97, resetsAt: reset), now: now)
        XCTAssertEqual(run(loose).filter { $0.contains("cap") }, [])
        XCTAssertEqual(state.scopedTier?["Fable"], 2)
    }

    func testBindingCapGetsATipAndTheHeadline() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reset = now.addingTimeInterval(2 * 86400)
        let weekly = LimitWindow(utilization: 40, resetsAt: reset)
        let caps = ScopedCapStatus.evaluate(scoped: [fableCap(util: 92, used: 46, resetsAt: reset)],
                                            weekly: weekly, now: now)
        let tips = Advice.compute(session: nil, weekly: nil, sessionUtil: nil, weeklyUtil: 40, models: [],
                                  warnThreshold: 80, now: now, scopedCaps: caps)
        let tip = tips.first { $0.kind == .modelCap }
        XCTAssertEqual(tip?.level, .warn)
        XCTAssertTrue(tip?.text.contains("Fable 모델만 막혀요") ?? false)
        // Weekly alone reads safe; the cap makes the badge say otherwise.
        let h = PlanStatus.headline(session: nil, weekly: WindowRisk(utilization: 40, projection: nil, imminentWindow: 86400),
                                    caps: caps.map { ("Fable 전용", $0.risk) })
        XCTAssertNotEqual(h.tier, .safe)
        XCTAssertTrue(h.text.contains("Fable 전용"))
    }

    func testWeeklyPeaksFollowResetsAndIgnoreAMidWeekRescale() {
        let reset = Date(timeIntervalSince1970: 1_800_000_000)
        let now = reset.addingTimeInterval(-86400)          // a day before this week's reset
        let day: TimeInterval = 86400
        func at(_ daysBeforeReset: Double, _ u: Double) -> UsageSample {
            UsageSample(at: reset.addingTimeInterval(-daysBeforeReset * day), session: nil, weekly: u)
        }
        let samples = [
            // Last week (8–14 days before this reset): rose to 82, rescaled to 36, ended at 55.
            at(13, 30), at(11, 82), at(10.9, 36), at(8.5, 55),
            // The week before: peak 70, right up to its reset edge.
            at(14.5, 70),
        ]
        // Reset-aligned: the 14.5-day reading is the week before, not last week.
        XCTAssertEqual(PlanFitSignal.weeklyPeaks(samples: samples, now: now, weeks: 3, resetsAt: reset), [55, 70])
    }

    func testWeeklyPeaksSurviveAResetInsideAMisalignedBucket() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86400
        func ago(_ d: Double, _ u: Double) -> UsageSample {
            UsageSample(at: now.addingTimeInterval(-d * day), session: nil, weekly: u)
        }
        // No live reset → buckets from now. Bucket 1 (7–14d ago) holds a week that
        // peaked at 90, its real reset late in the bucket, then the next week's start.
        let late = [ago(12, 40), ago(9, 90), ago(8.5, 2), ago(8, 10), ago(3, 20)]
        XCTAssertEqual(PlanFitSignal.weeklyPeaks(samples: late, now: now, weeks: 2), [90])
        // Reset early in the bucket: before it is the previous week's tail.
        let early = [ago(13.5, 95), ago(13, 3), ago(10, 60), ago(3, 20)]
        XCTAssertEqual(PlanFitSignal.weeklyPeaks(samples: early, now: now, weeks: 2), [60])
    }

    func testLastRescaleFindsTheMidWeekDrop() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let pts: [(t: Date, v: Double)] = [(t0, 70), (t0.addingTimeInterval(3600), 82),
                                           (t0.addingTimeInterval(7200), 36), (t0.addingTimeInterval(9000), 41)]
        let r = PlanFitSignal.lastRescale(pts)
        XCTAssertEqual(r?.at, t0.addingTimeInterval(7200))
        XCTAssertEqual(r?.from, 82)
        XCTAssertEqual(r?.to, 36)
        // Ordinary noise (a point or two down) isn't a rescale.
        XCTAssertNil(PlanFitSignal.lastRescale([(t0, 40), (t0.addingTimeInterval(60), 39)]))
    }

    func testFractionClampsAtFull() {
        let w = LimitWindow(utilization: 130, resetsAt: nil)
        XCTAssertEqual(w.fraction, 1.0, accuracy: 0.0001)
    }

    /// Only failures that never reached the server skip the backoff.
    func testOfflineErrorsAreNotEndpointFailures() {
        XCTAssertTrue(OAuthUsageClient.isOffline(URLError(.notConnectedToInternet)))
        XCTAssertTrue(OAuthUsageClient.isOffline(URLError(.networkConnectionLost)))
        XCTAssertFalse(OAuthUsageClient.isOffline(URLError(.timedOut)))
        XCTAssertFalse(OAuthUsageClient.isOffline(OAuthUsageClient.FetchError.rateLimited))
        XCTAssertFalse(OAuthUsageClient.isOffline(OAuthUsageClient.FetchError.unauthorized))
    }

    func testEmptyResponseIsError() {
        let snap = OAuthUsageClient.parse("{}".data(using: .utf8)!)
        XCTAssertFalse(snap.hasData)
        XCTAssertNotNil(snap.error)
    }

    /// Parses the access token out of Claude Code's credential JSON (what
    /// `security find-generic-password -w` prints); rejects other shapes.
    func testCredentialParseReadsAccessTokenOnly() {
        let json = #"{"claudeAiOauth":{"accessToken":"sk-ant-access","refreshToken":"sk-ant-refresh","expiresAt":1781157378000}}"#
        XCTAssertEqual(ClaudeCredentials.parse(Data(json.utf8))?.accessToken, "sk-ant-access")
        XCTAssertNil(ClaudeCredentials.parse(Data(#"{"claudeAiOauth":{"accessToken":""}}"#.utf8)))
        XCTAssertNil(ClaudeCredentials.parse(Data("not json".utf8)))
    }
}

final class PaceTests: XCTestCase {
    func testSustainableRate() {
        // 40% used, 2h to reset → need 60%/2h = 30%/h to land at 100%.
        XCTAssertEqual(Pace.sustainableRate(util: 40, secondsToReset: 2 * 3600) ?? 0, 30, accuracy: 0.01)
        // Full or no reset → nil.
        XCTAssertNil(Pace.sustainableRate(util: 100, secondsToReset: 3600))
        XCTAssertNil(Pace.sustainableRate(util: 50, secondsToReset: nil))
        XCTAssertNil(Pace.sustainableRate(util: 50, secondsToReset: 30))   // reset imminent
    }

    func testElapsedFraction() {
        let week: TimeInterval = 7 * 24 * 3600
        // 2 days into a 7-day window → ~0.286 elapsed.
        XCTAssertEqual(Pace.elapsedFraction(windowSeconds: week, secondsToReset: 5 * 24 * 3600) ?? -1, 2.0 / 7.0, accuracy: 0.001)
        XCTAssertNil(Pace.elapsedFraction(windowSeconds: week, secondsToReset: nil))
    }
}

final class SessionCoachTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func testAtRiskWorkBudgetIsTimeToFull() {
        let p = Projection(ratePerHour: 40, timeToFull: 1800, secondsToReset: 7200, verdict: .atRisk)
        let b = SessionCoach.workBudget(session: p, util: 70,
                                        resetsAt: now.addingTimeInterval(7200), now: now)
        XCTAssertEqual(b?.workableSeconds, 1800)
        XCTAssertTrue(b?.willBlock ?? false)
        XCTAssertEqual(b?.blockAt, now.addingTimeInterval(1800))
    }

    func testSafeWorkBudgetIsUntilReset() {
        let p = Projection(ratePerHour: 5, timeToFull: 36000, secondsToReset: 7200, verdict: .safe)
        let b = SessionCoach.workBudget(session: p, util: 40,
                                        resetsAt: now.addingTimeInterval(7200), now: now)
        XCTAssertEqual(b?.workableSeconds, 7200)
        XCTAssertFalse(b?.willBlock ?? true)
        XCTAssertNil(b?.blockAt)
    }

    func testBlockedNowWhenFull() {
        let b = SessionCoach.workBudget(session: nil, util: 100,
                                        resetsAt: now.addingTimeInterval(3600), now: now)
        XCTAssertTrue(b?.blockedNow ?? false)
    }

    func testMeasuringHasNoBudget() {
        XCTAssertNil(SessionCoach.workBudget(session: .measuring, util: 30,
                                             resetsAt: now.addingTimeInterval(3600), now: now))
    }

    func testPerExchangeLimitPct() {
        // 62% used over a 3.1M-token window; a 150k-token next turn ≈ 150k/3.1M of the
        // implied limit → ~3%.
        let p = SessionCoach.perExchangeLimitPct(contextTokens: 150_000, windowTokens: 3_100_000, sessionUtil: 62)
        XCTAssertEqual(p ?? 0, 3.0, accuracy: 0.05)
        XCTAssertNil(SessionCoach.perExchangeLimitPct(contextTokens: 0, windowTokens: 100, sessionUtil: 50))
        XCTAssertNil(SessionCoach.perExchangeLimitPct(contextTokens: 100, windowTokens: 100, sessionUtil: 0))
    }

    func testLastSessionRecapFindsSegmentBeforeReset() {
        let s: [UsageSample] = [
            UsageSample(at: now.addingTimeInterval(-3 * 3600), session: 30, weekly: nil),
            UsageSample(at: now.addingTimeInterval(-2.5 * 3600), session: 70, weekly: nil), // peak, ended here
            UsageSample(at: now.addingTimeInterval(-2 * 3600), session: 5, weekly: nil),    // reset (drop)
            UsageSample(at: now.addingTimeInterval(-1 * 3600), session: 20, weekly: nil),
        ]
        let r = SessionCoach.lastSessionRecap(samples: s, now: now)
        XCTAssertEqual(r?.peak, 70)
        XCTAssertEqual(r?.endedAt, 70)
        XCTAssertFalse(r?.blocked ?? true)
        XCTAssertEqual(r?.leftover ?? 0, 30, accuracy: 0.001)
    }

    func testNoRecapWithoutAReset() {
        let s: [UsageSample] = [
            UsageSample(at: now.addingTimeInterval(-2 * 3600), session: 10, weekly: nil),
            UsageSample(at: now.addingTimeInterval(-1 * 3600), session: 40, weekly: nil),
        ]
        XCTAssertNil(SessionCoach.lastSessionRecap(samples: s, now: now))
    }

    func testRecentSessionRecapsListsEachCompletedSegment() {
        let s: [UsageSample] = [
            UsageSample(at: now.addingTimeInterval(-10 * 3600), session: 20, weekly: nil),
            UsageSample(at: now.addingTimeInterval(-9 * 3600), session: 99, weekly: nil),   // session 1 peak
            UsageSample(at: now.addingTimeInterval(-8 * 3600), session: 6, weekly: nil),    // reset
            UsageSample(at: now.addingTimeInterval(-7 * 3600), session: 15, weekly: nil),   // session 2 ended low
            UsageSample(at: now.addingTimeInterval(-2 * 3600), session: 3, weekly: nil),    // reset
            UsageSample(at: now.addingTimeInterval(-1 * 3600), session: 40, weekly: nil),   // in progress, excluded
        ]
        let recaps = SessionCoach.recentSessionRecaps(samples: s, now: now)
        XCTAssertEqual(recaps.count, 2)
        XCTAssertEqual(recaps[0].peak, 99)
        XCTAssertTrue(recaps[0].blocked)
        XCTAssertEqual(recaps[1].peak, 15)
        XCTAssertEqual(recaps[1].endedAt, 15)
        XCTAssertEqual(recaps.last, SessionCoach.lastSessionRecap(samples: s, now: now))
    }

    func testIsAlternatingStreakDetectsRepeatingSwing() {
        let recaps = [SessionCoach.Recap(peak: 30, endedAt: 25), SessionCoach.Recap(peak: 95, endedAt: 95),
                      SessionCoach.Recap(peak: 20, endedAt: 15), SessionCoach.Recap(peak: 99, endedAt: 99)]
        XCTAssertTrue(SessionCoach.isAlternatingStreak(recaps))
    }

    func testIsAlternatingStreakFalseWhenEvenSessionBreaksIt() {
        let recaps = [SessionCoach.Recap(peak: 30, endedAt: 25), SessionCoach.Recap(peak: 70, endedAt: 65),
                      SessionCoach.Recap(peak: 95, endedAt: 95)]
        XCTAssertFalse(SessionCoach.isAlternatingStreak(recaps))
    }

    func testIsAlternatingStreakFalseWithTooFewSessions() {
        let recaps = [SessionCoach.Recap(peak: 30, endedAt: 25), SessionCoach.Recap(peak: 95, endedAt: 95)]
        XCTAssertFalse(SessionCoach.isAlternatingStreak(recaps))
    }

    func testRecentSessionRecapsEmptyWithoutACompletedSession() {
        let s: [UsageSample] = [
            UsageSample(at: now.addingTimeInterval(-2 * 3600), session: 10, weekly: nil),
            UsageSample(at: now.addingTimeInterval(-1 * 3600), session: 40, weekly: nil),
        ]
        XCTAssertEqual(SessionCoach.recentSessionRecaps(samples: s, now: now), [])
    }

    func testEfficiencyVerdict() {
        let atRisk = Projection(ratePerHour: 40, timeToFull: 600, secondsToReset: 7200, verdict: .atRisk)
        XCTAssertEqual(SessionCoach.efficiency(util: 70, projection: atRisk), .overpacing)
        let full = Projection(ratePerHour: 10, timeToFull: 9000, secondsToReset: 7200, verdict: .safe, projectedAtReset: 95)
        XCTAssertEqual(SessionCoach.efficiency(util: 60, projection: full), .optimal)
        let waste = Projection(ratePerHour: 2, timeToFull: 99999, secondsToReset: 7200, verdict: .safe, projectedAtReset: 40)
        XCTAssertEqual(SessionCoach.efficiency(util: 30, projection: waste), .underusing)
        XCTAssertEqual(SessionCoach.efficiency(util: nil, projection: nil), .measuring)
        // The middle band (55–80 projected) → .fair, and the two non-safe verdicts.
        let fair = Projection(ratePerHour: 6, timeToFull: 12000, secondsToReset: 7200, verdict: .safe, projectedAtReset: 65)
        XCTAssertEqual(SessionCoach.efficiency(util: 40, projection: fair), .fair)
        let idle = Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: 7200, verdict: .idle)
        XCTAssertEqual(SessionCoach.efficiency(util: 20, projection: idle), .idle)
        let measuring = Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: 7200, verdict: .measuring)
        XCTAssertEqual(SessionCoach.efficiency(util: 20, projection: measuring), .measuring)
        // .safe with no projectedAtReset falls back to util for the band decision.
        let noProj = Projection(ratePerHour: 5, timeToFull: 99999, secondsToReset: 7200, verdict: .safe)
        XCTAssertEqual(SessionCoach.efficiency(util: 90, projection: noProj), .optimal)
        // In a tight week, session room left over isn't wasted and filling it isn't the goal…
        for p in [waste, fair, full] {
            XCTAssertEqual(SessionCoach.efficiency(util: 30, projection: p, weeklyBinding: true), .fair)
            // …and if the week may end within the session, there's nothing to praise.
            XCTAssertFalse(SessionCoach.efficiency(util: 30, projection: p, weeklyBinding: true, weekMayEndFirst: true).showsPill)
        }
        XCTAssertEqual(SessionCoach.efficiency(util: 70, projection: atRisk, weeklyBinding: true, weekMayEndFirst: true), .overpacing)
        XCTAssertEqual(SessionCoach.efficiency(util: 20, projection: idle, weeklyBinding: true, weekMayEndFirst: true), .idle)
    }

    func testRecapSaysNothingAboutUsingMoreInATightWeek() {
        let light = SessionCoach.Recap(peak: 30, endedAt: 30)
        XCTAssertEqual(SessionCoach.recapText(light), "지난 세션: 최고 30% — 70%P 남기고 리셋, 더 써도 됐어요")
        XCTAssertEqual(SessionCoach.recapText(light, weeklyBinding: true), "지난 세션: 최고 30% — 70%P 남기고 리셋")
    }
}

final class ModelRecapTests: XCTestCase {
    private func win(_ model: String, output: Int, cacheRead: Int, requests: Int, cost: Double) -> ModelWindowUsage {
        ModelWindowUsage(model: model, tokens: TokenCounts(input: 0, output: output, cacheWrite: 0, cacheRead: cacheRead),
                         cost: cost, requests: requests)
    }

    func testIntensityBands() {
        XCTAssertEqual(ModelRecap.intensity(outputPerTurn: 599), .light)
        XCTAssertEqual(ModelRecap.intensity(outputPerTurn: 600), .moderate)
        XCTAssertEqual(ModelRecap.intensity(outputPerTurn: 1499), .moderate)
        XCTAssertEqual(ModelRecap.intensity(outputPerTurn: 1500), .heavy)
    }

    func testLightOpusSuggestsSonnetDownshift() {
        // 400 output / 5 turns = 80/turn → light. Price the tokens at Opus 5.5 so the
        // saving is the real Opus 5.5→Sonnet 5.5 delta (output and cache read are both
        // exactly 1/2).
        let tokens = TokenCounts(input: 0, output: 400, cacheWrite: 0, cacheRead: 100_000)
        let opusCost = Pricing.cost(for: tokens, model: "claude-opus-5-5")
        let v = ModelRecap.verdict(window: [
            ModelWindowUsage(model: "claude-opus-5-5", tokens: tokens, cost: opusCost, requests: 5)
        ])
        XCTAssertEqual(v?.intensity, .light)
        XCTAssertEqual(v?.downshiftTo, "Sonnet 5.6")
        XCTAssertEqual(v?.downshiftSaving ?? 0, 0.5, accuracy: 0.001)  // Sonnet 5.5 = 1/2 of Opus 5.5
        XCTAssertEqual(v?.outputPerTurn, 80)
    }

    func testLightFableSuggestsOpusDownshift() {
        // Fable 5.2 is the priciest tier now — its step down is Opus 5.5, not "none".
        // Same light turns: Fable $0.016 out + $0.020 read = $0.036; Opus 5.5 $0.008 + $0.020.
        let tokens = TokenCounts(input: 0, output: 400, cacheWrite: 0, cacheRead: 100_000)
        let fableCost = Pricing.cost(for: tokens, model: "claude-fable-5-2")
        let v = ModelRecap.verdict(window: [
            ModelWindowUsage(model: "Fable 5.2", tokens: tokens, cost: fableCost, requests: 5)
        ])
        XCTAssertEqual(v?.isTopTier, true)
        XCTAssertEqual(v?.downshiftTo, "Opus 5.6")
        XCTAssertEqual(v?.downshiftSaving ?? 0, 0.008 / 0.036, accuracy: 0.001)
    }

    func testSavingPricesCacheWritesAtTheSameTTLOnBothModels() {
        // 1-hour writes cost 2× input on either model. Pricing the cheaper one at the
        // 5-minute rate turned this 50% saving into "약 68%".
        let tokens = TokenCounts(input: 10, output: 800, cacheWrite: 300_000, cacheRead: 100_000)
        let v = ModelRecap.verdict(window: [
            ModelWindowUsage(model: "Opus 5.6", tokens: tokens,
                             cost: Pricing.cost(for: tokens, model: "claude-opus-5-6", hourCache: true),
                             requests: 2, hourCacheWrite: tokens.cacheWrite)
        ])
        XCTAssertEqual(v?.downshiftSaving ?? 0, 0.5, accuracy: 0.001)
    }

    func testHeavyOpusIsJustifiedNoDownshift() {
        // 8000 output / 5 turns = 1600/turn → heavy → no downshift even though Opus.
        let v = ModelRecap.verdict(window: [win("claude-opus-4-8", output: 8000, cacheRead: 100_000, requests: 5, cost: 9)])
        XCTAssertEqual(v?.intensity, .heavy)
        XCTAssertTrue(v?.isTopTier == true)
        XCTAssertNil(v?.downshiftTo)
    }

    func testSonnetDominantHasNoDownshift() {
        let v = ModelRecap.verdict(window: [win("claude-sonnet-4-6", output: 300, cacheRead: 50_000, requests: 5, cost: 2)])
        XCTAssertEqual(v?.isTopTier, false)
        XCTAssertNil(v?.downshiftTo)
    }

    func testModerateOpusStillSuggestsDownshift() {
        // 5000 output / 5 turns = 1000/turn → moderate band [600,1500): the advice still
        // offers the switch ("가벼운 작업이면 …"); only the notification wants light turns.
        let tokens = TokenCounts(input: 0, output: 5000, cacheWrite: 0, cacheRead: 100_000)
        let v = ModelRecap.verdict(window: [
            ModelWindowUsage(model: "claude-opus-4-8", tokens: tokens, cost: Pricing.cost(for: tokens, model: "opus"), requests: 5)
        ])
        XCTAssertEqual(v?.intensity, .moderate)
        XCTAssertEqual(v?.downshiftTo, "Sonnet 5.6")
    }

    func testPicksDominantModelByCost() {
        let v = ModelRecap.verdict(window: [
            win("claude-opus-4-8", output: 400, cacheRead: 10_000, requests: 5, cost: 3),
            win("claude-sonnet-4-6", output: 9000, cacheRead: 500_000, requests: 5, cost: 40),
        ])
        XCTAssertEqual(v?.model, "claude-sonnet-4-6")  // highest cost wins
    }

    func testNilWhenNoCompletedTurns() {
        XCTAssertNil(ModelRecap.verdict(window: []))
        XCTAssertNil(ModelRecap.verdict(window: [win("claude-opus-4-8", output: 0, cacheRead: 0, requests: 0, cost: 0)]))
    }
}

final class ResumeCommandTests: XCTestCase {
    func testShellQuoteWrapsAndEscapes() {
        XCTAssertEqual(ResumeCommand.shellQuote("plain"), "'plain'")
        XCTAssertEqual(ResumeCommand.shellQuote("a b"), "'a b'")
        XCTAssertEqual(ResumeCommand.shellQuote("a'b"), "'a'\\''b'")   // ' → '\''
    }

    func testPreviewNeutralizesDangerousPath() {
        // A project dir crafted to break out of double quotes must stay fully quoted.
        let cmd = ResumeCommand.buildPreview(dir: "/x\"; rm -rf ~ #", bin: "claude")
        XCTAssertTrue(cmd.hasPrefix("cd '"))
        XCTAssertTrue(cmd.contains("'/x\"; rm -rf ~ #'"))   // single-quoted as one word
        XCTAssertTrue(cmd.contains("--continue -p '계속 진행해줘' --model haiku"))
    }

    func testPreviewEscapesEmbeddedSingleQuote() {
        let cmd = ResumeCommand.buildPreview(dir: "/a'b", bin: "claude")
        XCTAssertTrue(cmd.contains("'/a'\\''b'"))
    }
}

final class LimitAlertsTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)
    func win(_ util: Double, resetIn: TimeInterval? = nil) -> LimitWindow {
        LimitWindow(utilization: util, resetsAt: resetIn.map { now.addingTimeInterval($0) })
    }
    func eval(session: LimitWindow? = nil, weekly: LimitWindow? = nil,
              sp: Projection? = nil, wp: Projection? = nil, status: String? = nil,
              warn: Int = 80, state: inout LimitAlertState) -> [LimitAlert] {
        LimitAlerts.evaluate(session: session, weekly: weekly,
                             sessionProjection: sp, weeklyProjection: wp,
                             status: status, warnThreshold: warn, state: &state, now: now)
    }

    func testThresholdFiresOnceThenResetsAfterDrop() {
        var s = LimitAlertState()
        XCTAssertTrue(eval(session: win(85), state: &s).contains { $0.id == "limit-session" })
        XCTAssertFalse(eval(session: win(88), state: &s).contains { $0.id == "limit-session" }) // still high → silent
        _ = eval(session: win(40), state: &s)                                                   // dropped → re-arm
        XCTAssertTrue(eval(session: win(85), state: &s).contains { $0.id == "limit-session" })  // fires again
    }

    func testTrajectoryWarnsBelowThreshold() {
        var s = LimitAlertState()
        // Beyond the 30m lead time (1h to full) → the early "곧 소진" heads-up, not imminent.
        let atRisk = Projection(ratePerHour: 40, timeToFull: 3600, secondsToReset: 7200, verdict: .atRisk)
        let out = eval(session: win(60), sp: atRisk, state: &s)
        XCTAssertTrue(out.contains { $0.id == "risk-session" })
        XCTAssertFalse(out.contains { $0.id == "block-imminent" })
        XCTAssertFalse(out.contains { $0.id == "limit-session" })
        // Fires once per episode.
        XCTAssertFalse(eval(session: win(62), sp: atRisk, state: &s).contains { $0.id == "risk-session" })
    }

    func testSessionHeadsUpSkipsABlockOfAFewMinutes() {
        var s = LimitAlertState()
        // Full 5 min before the reset → quiet; 20 min before → heads-up.
        let brief = Projection(ratePerHour: 20, timeToFull: 7200, secondsToReset: 7500, verdict: .atRisk)
        XCTAssertFalse(eval(session: win(60), sp: brief, state: &s).contains { $0.id == "risk-session" })
        let longer = Projection(ratePerHour: 22, timeToFull: 6300, secondsToReset: 7500, verdict: .atRisk)
        XCTAssertTrue(eval(session: win(60), sp: longer, state: &s).contains { $0.id == "risk-session" })
        // The imminent warning isn't held back.
        var s2 = LimitAlertState()
        let now = Projection(ratePerHour: 40, timeToFull: 600, secondsToReset: 900, verdict: .atRisk)
        XCTAssertTrue(eval(session: win(90), sp: now, state: &s2).contains { $0.id == "block-imminent" })
    }

    /// 12-29: "약 2h 53m 뒤 세션 한도가 찹니다" three minutes into a session that ended at 59%.
    func testSessionHeadsUpWaitsForAPaceWorthTrusting() {
        func ids(elapsedMin: Double, fullInMin: Double) -> [String] {
            var s = LimitAlertState()
            let left = 5 * 3600 - elapsedMin * 60
            let p = Projection(ratePerHour: 30, timeToFull: fullInMin * 60, secondsToReset: left, verdict: .atRisk)
            return eval(session: win(20, resetIn: left), sp: p, state: &s).map(\.id)
        }
        XCTAssertEqual(ids(elapsedMin: 3, fullInMin: 173), [])
        XCTAssertEqual(ids(elapsedMin: 29, fullInMin: 90), [])
        XCTAssertEqual(ids(elapsedMin: 30, fullInMin: 90), ["risk-session"])
        XCTAssertEqual(ids(elapsedMin: 60, fullInMin: 121), [])
        XCTAssertEqual(ids(elapsedMin: 60, fullInMin: 120), ["risk-session"])
        XCTAssertEqual(ids(elapsedMin: 10, fullInMin: 20), ["block-imminent"])   // never held back
        // Quiet for now doesn't use it up: it fires once the rule is met.
        var s = LimitAlertState()
        func tick(_ fullIn: TimeInterval) -> [String] {
            eval(session: win(40, resetIn: 4 * 3600),
                 sp: Projection(ratePerHour: 30, timeToFull: fullIn, secondsToReset: 4 * 3600, verdict: .atRisk), state: &s).map(\.id)
        }
        XCTAssertEqual(tick(3 * 3600), [])
        XCTAssertEqual(tick(3600), ["risk-session"])
    }

    /// Like the weekly alert: a cap that fills within hours of the reset barely blocks.
    func testCapHeadsUpSkipsABlockOfAFewHours() {
        func fires(_ util: Double) -> Bool {
            let reset = now.addingTimeInterval(86400)   // six days in
            let weekly = LimitWindow(utilization: 50, resetsAt: reset)
            let caps = ScopedCapStatus.evaluate(
                scoped: [ScopedWeeklyLimit(model: "Fable", window: LimitWindow(utilization: util, resetsAt: reset),
                                           allowancePctOfWeekly: 50, usedPctOfWeekly: util / 2)],
                weekly: weekly, now: now)
            XCTAssertEqual(caps[0].projection.verdict, .atRisk)
            var s = LimitAlertState()
            return LimitAlerts.evaluate(session: nil, weekly: weekly, sessionProjection: nil, weeklyProjection: nil,
                                        status: nil, warnThreshold: 90, scopedCaps: caps, state: &s, now: now)
                .contains { $0.id == "risk-cap-Fable" }
        }
        XCTAssertFalse(fires(87))   // full 2.5h before the reset
        XCTAssertTrue(fires(92))    // 11.5h before
    }

    func testImminentBlockWithinLeadTime() {
        var s = LimitAlertState()
        // 10m to full ≤ 30m lead → the sharp "곧 막힘" warning, not the early heads-up.
        let atRisk = Projection(ratePerHour: 40, timeToFull: 600, secondsToReset: 7200, verdict: .atRisk)
        let out = eval(session: win(70), sp: atRisk, state: &s)
        XCTAssertTrue(out.contains { $0.id == "block-imminent" })
        XCTAssertFalse(out.contains { $0.id == "risk-session" })
        // Once per episode.
        XCTAssertFalse(eval(session: win(72), sp: atRisk, state: &s).contains { $0.id == "block-imminent" })
    }

    func testLeadTimeIsConfigurable() {
        var s = LimitAlertState()
        // 40m to full with a 60m lead → imminent (within lead).
        let atRisk = Projection(ratePerHour: 40, timeToFull: 2400, secondsToReset: 7200, verdict: .atRisk)
        let out = LimitAlerts.evaluate(session: win(70), weekly: nil, sessionProjection: atRisk,
                                       weeklyProjection: nil, status: nil, warnThreshold: 80,
                                       blockWarnLeadMinutes: 60, state: &s, now: now)
        XCTAssertTrue(out.contains { $0.id == "block-imminent" })
    }

    func testBlockedFiresOnRejectedAndOnFull() {
        var s = LimitAlertState()
        XCTAssertTrue(eval(session: win(70), status: "rejected", state: &s).contains { $0.id == "blocked" })
        var s2 = LimitAlertState()
        XCTAssertTrue(eval(session: win(100, resetIn: 3600), state: &s2).contains { $0.id == "blocked" })
        XCTAssertFalse(eval(session: win(100, resetIn: 3500), state: &s2).contains { $0.id == "blocked" }) // once
    }

    func testWeeklyTiersEscalateAndFireOncePerCrossing() {
        var s = LimitAlertState()
        // Crossing 50% fires the 50 tier only.
        let out1 = eval(weekly: win(55), state: &s)
        XCTAssertTrue(out1.contains { $0.id == "weekly-tier-50" })
        XCTAssertFalse(out1.contains { $0.id == "weekly-tier-75" })
        // Staying within the same tier stays silent.
        XCTAssertTrue(eval(weekly: win(60), state: &s).isEmpty)
        // Jumping straight to 92% fires 75 AND 90 in the same pass (skipped tiers matter too).
        let out2 = eval(weekly: win(92), state: &s)
        XCTAssertTrue(out2.contains { $0.id == "weekly-tier-90" })
    }

    func testWeeklyTierResetsAfterReset() {
        var s = LimitAlertState()
        _ = eval(weekly: win(92), state: &s)
        XCTAssertEqual(s.weeklyTier, 3)
        _ = eval(weekly: win(1), state: &s)   // weekly window reset
        XCTAssertEqual(s.weeklyTier, 0)
        // Re-arms: 50% fires again after the reset.
        XCTAssertTrue(eval(weekly: win(55), state: &s).contains { $0.id == "weekly-tier-50" })
    }

    func testResetDoneOnSharpDrop() {
        var s = LimitAlertState(); s.prevSessionUtil = 80
        let out = eval(session: win(2), state: &s)
        let done = out.first { $0.id == "reset-done" }
        XCTAssertNotNil(done)
        XCTAssertTrue(done!.title.contains("리셋됨"))        // plain reset (wasn't blocked)
        XCTAssertEqual(s.prevSessionUtil, 2)
    }

    func testResetAfterBlockedIsAnActionPrompt() {
        var s = LimitAlertState()
        _ = eval(session: win(100, resetIn: 300), state: &s)   // blocked → remembers wasBlocked
        XCTAssertTrue(s.wasBlocked)
        let out = eval(session: win(1, resetIn: 5 * 3600), state: &s) // window reset
        let done = out.first { $0.id == "reset-after-block" }
        XCTAssertNotNil(done)                                 // distinct id triggers auto-resume
        XCTAssertTrue(done!.title.contains("다시 시작"))     // stronger CTA after a block
        XCTAssertFalse(s.wasBlocked)                          // consumed
    }

    /// The session resets on its own while the week is still full: nothing is freed, and
    /// "한도 풀렸어요" would also run auto-resume into the wall.
    func testSessionResetInAFullWeekIsNotFreed() {
        var s = LimitAlertState()
        let full = win(100, resetIn: 2 * 86400)
        XCTAssertTrue(eval(session: win(95, resetIn: 3600), weekly: full, state: &s).contains { $0.id == "blocked" })
        XCTAssertFalse(eval(session: win(95, resetIn: 600), weekly: full, state: &s).contains { $0.id == "reset-soon" })
        // A fresh reading straight after the reset, with no expired tick in between.
        let reset = eval(session: win(1, resetIn: 5 * 3600), weekly: full, state: &s)
        XCTAssertFalse(reset.contains { $0.id == "reset-after-block" || $0.id == "reset-done" })
        XCTAssertTrue(s.wasBlocked)   // still armed for the real thing
        let freed = eval(session: win(1, resetIn: 5 * 3600), weekly: win(0, resetIn: 7 * 86400), state: &s)
        XCTAssertEqual(freed.filter { $0.id == "reset-after-block" }.count, 1)
        XCTAssertFalse(s.wasBlocked)
    }

    func testNoSessionPaceWhileTheWeekIsFull() {
        let points = [(now.addingTimeInterval(-1800), 65.0), (now.addingTimeInterval(-60), 85.0)]   // ~41%/h
        func pace(_ weekly: LimitWindow?) -> Projection {
            Projection.session(points: points, resetsAt: now.addingTimeInterval(5400), weekly: weekly, now: now)
        }
        XCTAssertEqual(pace(nil).verdict, .atRisk)
        XCTAssertEqual(pace(win(99, resetIn: 86400)).verdict, .atRisk)
        XCTAssertEqual(pace(win(100, resetIn: -60)).verdict, .atRisk)   // that week is over
        let blocked = pace(win(100, resetIn: 86400))
        XCTAssertEqual(blocked.verdict, .measuring)
        XCTAssertEqual(blocked.secondsToReset, 5400)
        // The tick that fills the week: blocked now, not also "세션 한도 곧 막힘".
        var s = LimitAlertState()
        let ids = eval(session: win(85, resetIn: 5400), weekly: win(100, resetIn: 86400), sp: blocked, state: &s).map(\.id)
        XCTAssertTrue(ids.contains("blocked"))
        XCTAssertFalse(ids.contains("block-imminent"))
    }

    /// Whatever the session is doing, nothing may push more use in a week that's full or
    /// nearly so: the badge says "한도에 가까워요", or the weekly tip says to wait.
    @MainActor func testNothingPushesMoreUseInATightWeek() {
        let recaps = [SessionCoach.Recap(peak: 99, endedAt: 99), SessionCoach.Recap(peak: 20, endedAt: 15)]
        /// Every session text shown for this state, with the session's last 45 min rising by `rise`.
        func lines(session su: Double, rise: Double, resetIn: TimeInterval, weekly wu: Double,
                   weeklyResetIn: TimeInterval = 32 * 3600, warn: Int = 80) -> [String] {
            let session = win(su, resetIn: resetIn), weekly = win(wu, resetIn: weeklyResetIn)
            let sp = Projection.session(points: [(now.addingTimeInterval(-2400), su - rise), (now, su)],
                                        resetsAt: session.resetsAt, weekly: weekly, now: now)
            let wp = Projection.paced(util: wu, resetsAt: weekly.resetsAt, windowSeconds: 7 * 86400, now: now)
            let binding = SessionCoach.isWeeklyBinding(utilization: wu, projection: wp, warnThreshold: Double(warn))
            let budget = SessionCoach.workBudget(session: sp, util: su, resetsAt: session.resetsAt, now: now)
            let endsFirst = binding && budget.map {
                SessionCoach.weekMayEndFirst(weekly: weekly, projection: wp, within: $0.workableSeconds, now: now)
            } ?? false
            var s = LimitAlertState()
            let pill = SessionCoach.efficiency(util: su, projection: sp, weeklyBinding: binding, weekMayEndFirst: endsFirst)
            let line = WorkTimeLine(window: session, projection: sp, now: now, weeklyBinding: binding,
                                    weekly: weekly, weekMayEndFirst: endsFirst).state.text
            let allowance = DailyAllowance.verdict(util: wu, resetsAt: weekly.resetsAt, now: now, todayStartUtil: wu)
                .map { [WeeklyAllowanceLine(budget: $0, weeklyBinding: binding).state.text] } ?? []
            // The CLI names the week exactly when the popover does.
            let caution = CLI.cautions(session: session, sp, weekly: weekly, wp, now: now)
            let cli = [CLI.limitNote(session, sp, weekly: weekly, caution: caution.session, now: now),
                       CLI.limitNote(weekly, wp, caution: caution.weekly, now: now)].map { $0 ?? "" }
            XCTAssertEqual(cli[0].contains("weekly limit may run out first"), line.hasPrefix("주간 한도 \(Int((100 - wu).rounded(.up)))% 남음"),
                           "session \(su) (+\(rise), reset in \(resetIn / 60)m), week \(wu): \(line) / \(cli[0])")
            return [line,
                    PaceLine(window: session, projection: sp, now: now, weeklyBinding: binding,
                             weekMayEndFirst: endsFirst).state.text]
                + Advice.compute(session: sp, weekly: wp, sessionUtil: su, weeklyUtil: wu, models: [], warnThreshold: warn,
                                 now: now, recentSessionRecaps: recaps).map(\.text)
                + Advice.compute(session: sp, weekly: wp, sessionUtil: su, weeklyUtil: wu, models: [], warnThreshold: warn,
                                 now: now).map(\.text)
                + eval(session: session, weekly: weekly, sp: sp, wp: wp, warn: warn, state: &s).map(\.body)
                + [pill.showsPill ? pill.label : "", SessionCoach.recapText(recaps[1], weeklyBinding: binding)] + cli + allowance
        }
        let push = ["돌리세요", "더 써도", "편하게 쓰세요", "잠깐 기다리면", "여유 낭비", "— 여유 있어요",
                    "리셋까지 여유 있어요", "딱 좋은"]
        // Blocked by the week: nor is anything about to block, free up, or have room.
        let moot = ["이 속도면", "뒤 풀립니다", "여유 있어요", "안 막혀요", "안 막힘", "lasts past reset"]
        // The line under the rings says the week may go first: nothing beside it says you're fine.
        let weekFirst = "세션 리셋 전에 막힐 수 있어요"
        let promise = ["여유 있어요", " 안 막혀요", "안 막힘", "딱 좋은", "이대로도 괜찮", "최적", "양호",   // not "동안 막혀요"
                       "적정 페이스", "lasts past reset"]
        /// How long before its reset a week at `wu`% is on pace to end at `end`%.
        func resetIn(_ wu: Double, endsAt end: Double) -> TimeInterval { 7 * 86400 * (1 - wu / end) }
        func expectNoPush(weekly wu: Double, weeklyResetIn: TimeInterval) {
            for su in [0.0, 8, 40, 72, 95] {
                for rise in [0.0, 1, 6] where rise <= su {
                    for resetIn in [600.0, 7200] {
                        for text in lines(session: su, rise: rise, resetIn: resetIn, weekly: wu, weeklyResetIn: weeklyResetIn, warn: 90) {
                            for bad in push where text.contains(bad) {
                                XCTFail("session \(su) (+\(rise), reset in \(resetIn / 60)m), week \(wu): \(text)")
                            }
                        }
                    }
                }
            }
        }
        // Below a 90% warn threshold, on a pace that lasts — but the badge already warns.
        for wu in [85.0, 88, 89.4] {
            let wp = Projection.paced(util: wu, resetsAt: now.addingTimeInterval(12 * 3600), windowSeconds: 7 * 86400, now: now)
            XCTAssertEqual(wp.verdict, .safe)
            for su in [0.0, 8, 40, 72, 95] {
                let badge = PlanStatus.headline(session: WindowRisk(utilization: su, projection: nil, imminentWindow: 3600),
                                                weekly: WindowRisk(utilization: wu, projection: wp, imminentWindow: 86400))
                XCTAssertTrue(badge.text.contains("한도에 가까워요"), badge.text)
            }
            expectNoPush(weekly: wu, weeklyResetIn: 12 * 3600)
        }
        // Well short of the limit, but on pace to end the week nearly spent (the weekly line
        // says so): the extra work would use it up.
        for (wu, end) in [(14.0, 91.0), (40, 99), (58, 90.2), (74, 97), (84, 92)] {
            let weekly = win(wu, resetIn: resetIn(wu, endsAt: end))
            let wp = Projection.paced(util: wu, resetsAt: weekly.resetsAt, windowSeconds: 7 * 86400, now: now)
            XCTAssertEqual(wp.verdict, .safe)
            let line = ProjectionLine(tag: "주간", window: weekly, projection: wp, now: now).state.text
            XCTAssertTrue(line.hasSuffix("리셋까지 거의 다 씀(~\(Int(end.rounded()))%)"), line)
            expectNoPush(weekly: wu, weeklyResetIn: resetIn(wu, endsAt: end))
        }
        for wu in [92.0, 98, 99, 100] {
            for su in [8.0, 40, 72, 85, 95] {
                for rise in [0.0, 1, 6] {
                    for resetIn in [600.0, 7200] {
                        let all = lines(session: su, rise: rise, resetIn: resetIn, weekly: wu)
                        // 1–2% of the week won't last 2h, unless the session itself is nearly gone.
                        if wu == 98 || wu == 99, resetIn > 600, su <= 85 {
                            XCTAssertTrue(all[0].contains(weekFirst), "session \(su) (+\(rise)), week \(wu): \(all[0])")
                        }
                        for text in all {
                            let more = wu >= 100 ? moot : all[0].contains(weekFirst) ? promise : []
                            for bad in push + more where text.contains(bad) {
                                XCTFail("session \(su) (+\(rise), reset in \(resetIn / 60)m), week \(wu): \(text)")
                            }
                        }
                    }
                }
            }
        }
        // A calm week still gets all of them.
        let calm = lines(session: 85, rise: 0, resetIn: 600, weekly: 30) + lines(session: 40, rise: 1, resetIn: 7200, weekly: 30)
            + lines(session: 8, rise: 0, resetIn: 7200, weekly: 30) + lines(session: 72, rise: 6, resetIn: 7200, weekly: 30)
        for good in push { XCTAssertTrue(calm.contains { $0.contains(good) }, good) }
        // So does one that will leave more than a tenth over.
        XCTAssertTrue(lines(session: 40, rise: 1, resetIn: 7200, weekly: 58, weeklyResetIn: resetIn(58, endsAt: 89))
            .contains { $0.contains("미룬 큰 작업 지금 돌리세요") })
        // Still enough of the week for this session: no reason to worry about it.
        XCTAssertTrue(lines(session: 40, rise: 1, resetIn: 7200, weekly: 92).contains { $0.contains("안 막힘") })
        XCTAssertTrue(lines(session: 40, rise: 1, resetIn: 7200, weekly: 99)
            .contains("주간 한도 1% 남음 · 세션 리셋 전에 막힐 수 있어요"))
    }

    /// The pace line is about the session, so in a tight week it drops what would read as
    /// an all-clear and keeps the rest.
    @MainActor func testPaceLineInATightWeek() {
        func line(rise: Double, tight: Bool) -> String {
            let w = win(40, resetIn: 7200)
            let p = Projection.session(points: [(now.addingTimeInterval(-2400), 40 - rise), (now, 40)],
                                       resetsAt: w.resetsAt, weekly: nil, now: now)
            return PaceLine(window: w, projection: p, now: now, weeklyBinding: tight).state.text
        }
        XCTAssertEqual(line(rise: 0, tight: false), "지금은 거의 안 쓰는 중 — 리셋까지 여유 있어요")
        XCTAssertEqual(line(rise: 0, tight: true), "지금은 거의 안 쓰는 중")
        XCTAssertEqual(line(rise: 2, tight: false), "여유롭게 쓰는 중 — 더 써도 리셋 전엔 안 막혀요")
        XCTAssertEqual(line(rise: 2, tight: true), "여유롭게 쓰는 중 — 세션은 이대로면 리셋 전엔 안 막혀요")
        XCTAssertEqual(line(rise: 14, tight: false), "딱 좋은 속도로 쓰고 있어요")
        XCTAssertEqual(line(rise: 14, tight: true), "세션은 이대로면 리셋 전엔 안 막혀요")
        for tight in [false, true] {
            XCTAssertEqual(line(rise: 24, tight: tight), "좀 빠르게 쓰는 중 — 살짝 늦추면 리셋까지 안 막혀요")
        }
    }

    /// Too early in a week to judge its pace: 40% used in under 6h, then a rest, read
    /// "▲ 0.0%/h · 리셋까지 충분".
    @MainActor func testWeeklyLineMeasuresForTheFirstSixHours() {
        func notes(_ util: Double, after hours: Double, rise: Double = 0) -> (app: String, cli: String?) {
            let w = win(util, resetIn: (7 * 24 - hours) * 3600)
            let p = Projection.combinedWeekly(points: [(now.addingTimeInterval(-2400), util - rise), (now, util)], util: util,
                                              resetsAt: w.resetsAt, windowSeconds: 7 * 86400, now: now)
            let session = win(40, resetIn: 7200)
            let sp = Projection.compute(points: [(now.addingTimeInterval(-2400), 40), (now, 40)],
                                        resetsAt: session.resetsAt, now: now)
            return (ProjectionLine(tag: "주간", window: w, projection: p, now: now).state.text,
                    CLI.limitNote(w, p, caution: CLI.cautions(session: session, sp, weekly: w, p, now: now).weekly, now: now))
        }
        for util in [0.0, 3, 12, 40] {
            for hours in [1.0, 5.9] {
                XCTAssertEqual(notes(util, after: hours).app, "측정 중…")
                XCTAssertEqual(notes(util, after: hours).cli, "↗ measuring rate…")
            }
        }
        // Nearly gone already: the CLI keeps its warning.
        XCTAssertEqual(notes(98, after: 5).cli, "↗ measuring rate… · may run out before reset")
        // Going fast right now is news at any hour.
        XCTAssertTrue(notes(40, after: 3, rise: 10).app.contains("후 소진"))
        // From 6h on the pace is judged, and nothing used is no pace to measure.
        XCTAssertEqual(notes(3, after: 6).app, "▲ 0.5%/h · 리셋 때 ~84% · 16% 여유")
        XCTAssertEqual(notes(3, after: 6).cli, "↗ 0.5%/h · lasts past reset")
        XCTAssertTrue(notes(40, after: 6).app.contains("후 소진"))
        XCTAssertEqual(notes(0, after: 6).app, "사용 없음")
    }

    /// 95% used and resting: the badge says "한도에 가까워요", so no "안 막힘" from a pace
    /// that only covers the rest.
    @MainActor func testNearlyFullSessionAfterARestMayEndFirst() {
        func state(_ util: Double, rise: Double, resetIn: TimeInterval) -> (line: String, pace: String, cli: String?, pill: Bool) {
            let w = win(util, resetIn: resetIn)
            let p = Projection.session(points: [(now.addingTimeInterval(-2400), util - rise), (now, util)],
                                       resetsAt: w.resetsAt, weekly: nil, now: now)
            return (WorkTimeLine(window: w, projection: p, now: now).state.text,
                    PaceLine(window: w, projection: p, now: now).state.text,
                    CLI.limitNote(w, p, caution: CLI.cautions(session: w, p, weekly: nil, nil, now: now).session, now: now),
                    SessionCoach.efficiency(util: util, projection: p).showsPill)
        }
        for (util, rise) in [(95.0, 0.0), (95, 1), (90, 0), (86, 1)] {
            let s = state(util, rise: rise, resetIn: 2 * 3600)
            XCTAssertEqual(s.line, "세션 한도 \(Int(100 - util))% 남음 · 리셋 전에 막힐 수 있어요")
            XCTAssertEqual(s.pace, "")
            XCTAssertEqual(s.cli, "↗ \(rise > 0 ? "1.5%/h" : "not burning") · may run out before reset")
            XCTAssertEqual(s.pill, rise == 0)   // "쉬는 중", but no "최적" next to that line
        }
        // What's left lasts even at the pace of the whole session so far.
        XCTAssertEqual(state(88, rise: 0, resetIn: 1800).line, "리셋까지 ~30m 더 작업 가능 (안 막힘)")
        XCTAssertEqual(state(95, rise: 0, resetIn: 600).line, "리셋 10m 전 — 큰 작업은 리셋 직후 돌리세요")
        // Real work measured: its own pace decides, either way.
        XCTAssertEqual(state(90, rise: 2, resetIn: 2 * 3600).line, "리셋까지 ~2h 0m 더 작업 가능 (안 막힘)")
        XCTAssertEqual(state(90, rise: 2, resetIn: 2 * 3600).cli, "↗ 3.0%/h · lasts past reset")
        XCTAssertTrue(state(90, rise: 2, resetIn: 2 * 3600).pill)
        XCTAssertTrue(state(95, rise: 6, resetIn: 2 * 3600).line.hasPrefix("앞으로 ~33m 더 작업 가능"))
        // Below what the badge calls near, nothing changes.
        XCTAssertEqual(state(80, rise: 0, resetIn: 2 * 3600).line, "리셋까지 ~2h 0m 더 작업 가능 (안 막힘)")
        // "더 써도" isn't for a nearly full session either, even on a light measured pace.
        XCTAssertEqual(state(88, rise: 2, resetIn: 3600).pace, "여유롭게 쓰는 중 — 세션은 이대로면 리셋 전엔 안 막혀요")
        XCTAssertEqual(state(60, rise: 2, resetIn: 3600).pace, "여유롭게 쓰는 중 — 더 써도 리셋 전엔 안 막혀요")
        // Nor does resting near the limit mean room to spare.
        XCTAssertEqual(state(88, rise: 0, resetIn: 1800).pace, "지금은 거의 안 쓰는 중")
        XCTAssertEqual(state(84, rise: 0, resetIn: 1800).pace, "지금은 거의 안 쓰는 중 — 리셋까지 여유 있어요")
    }

    func testWeekMayEndFirst() {
        func ends(_ util: Double, within hours: Double, weeklyResetIn: Double = 32, rate: Double = 0.7) -> Bool {
            SessionCoach.weekMayEndFirst(
                weekly: win(util, resetIn: weeklyResetIn * 3600),
                projection: Projection(ratePerHour: rate, timeToFull: nil, secondsToReset: nil, verdict: .atRisk),
                within: hours * 3600, now: now)
        }
        // The average pace (0.7%/h, nights included) puts 98% almost 3h out; actual work gets there sooner.
        XCTAssertTrue(ends(99, within: 2))
        XCTAssertTrue(ends(98, within: 2))
        XCTAssertFalse(ends(92, within: 2))
        XCTAssertTrue(ends(92, within: 5))
        XCTAssertFalse(ends(99, within: 0.25))
        // A burst already measured as faster counts at its own rate.
        XCTAssertFalse(ends(88, within: 3))
        XCTAssertTrue(ends(88, within: 3, rate: 6))
        // The week resets first: only what's left until then matters.
        XCTAssertFalse(ends(92, within: 5, weeklyResetIn: 1))
    }

    /// Both full: the line under the rings waits for the later reset, like the alert and the tip.
    @MainActor func testWorkTimeLineWithBothFullNamesTheLaterReset() {
        func line(_ session: LimitWindow, _ weekly: LimitWindow?) -> String {
            WorkTimeLine(window: session, projection: nil, now: now, weekly: weekly).state.text
        }
        let h = 3600.0
        XCTAssertEqual(line(win(100, resetIn: 4 * h), win(100, resetIn: h)), "지금 막힘 · 4h 0m 후 새로 채워져요")
        XCTAssertEqual(line(win(100, resetIn: h), win(100, resetIn: 4 * h)), "주간 한도에 막힘 · 4h 0m 후 풀려요")
        XCTAssertEqual(line(win(40, resetIn: 4 * h), win(100, resetIn: h)), "주간 한도에 막힘 · 1h 0m 후 풀려요")
        XCTAssertEqual(line(win(100, resetIn: h), win(60, resetIn: 4 * h)), "지금 막힘 · 1h 0m 후 새로 채워져요")
    }

    func testResetSoonWhenHighAndClose() {
        var s = LimitAlertState()
        let out = eval(session: win(90, resetIn: 10 * 60), state: &s)
        XCTAssertTrue(out.contains { $0.id == "reset-soon" })
        XCTAssertFalse(eval(session: win(90, resetIn: 9 * 60), state: &s).contains { $0.id == "reset-soon" }) // once
    }

    func testNoAlertsWhenSafe() {
        var s = LimitAlertState()
        let safe = Projection(ratePerHour: 5, timeToFull: 36000, secondsToReset: 3600, verdict: .safe)
        XCTAssertTrue(eval(session: win(30, resetIn: 3600), sp: safe, state: &s).isEmpty)
    }

    // MARK: weekly trajectory alert (the more consequential limit — a weekly block costs days)

    func testWeeklyTrajectoryFiresOnceThenReArms() {
        var s = LimitAlertState()
        let atRisk = Projection(ratePerHour: 5, timeToFull: 12 * 3600, secondsToReset: 24 * 3600, verdict: .atRisk, projectedAtReset: 110)
        let out = eval(weekly: win(60), wp: atRisk, state: &s)
        XCTAssertTrue(out.contains { $0.id == "risk-weekly" })
        // Silent on the next tick while still at risk (rising-edge).
        XCTAssertFalse(eval(weekly: win(62), wp: atRisk, state: &s).contains { $0.id == "risk-weekly" })
        // Verdict leaves .atRisk with a clear margin (well under 100% at reset) → re-arms.
        let safe = Projection(ratePerHour: 1, timeToFull: 99999, secondsToReset: 7200, verdict: .safe, projectedAtReset: 40)
        _ = eval(weekly: win(62), wp: safe, state: &s)
        s.lastFired = [:]   // per-id cooldown elapsed (covered in AuditFixTests)
        XCTAssertTrue(eval(weekly: win(64), wp: atRisk, state: &s).contains { $0.id == "risk-weekly" })
    }

    // Regression: production notification logs showed "한도 곧 소진" refiring 2-3
    // times a few minutes apart within what was clearly a single episode. Root
    // cause was the re-arm using a raw verdict flip — the short-window burn rate
    // (a two-point secant) is noisy enough that a momentary pause flips .atRisk to
    // .safe for one tick without the projected outcome actually improving, then
    // resuming flips it back and refires. Re-arming should require the
    // projected-at-reset utilization to clear a real margin below 100%.
    func testWeeklyTrajectoryDoesNotRefireOnMomentaryDip() {
        var s = LimitAlertState()
        let atRisk = Projection(ratePerHour: 5, timeToFull: 12 * 3600, secondsToReset: 24 * 3600, verdict: .atRisk, projectedAtReset: 108)
        XCTAssertTrue(eval(weekly: win(60), wp: atRisk, state: &s).contains { $0.id == "risk-weekly" })
        // Momentary dip: verdict flips to .safe but the projected outcome barely
        // moved (95%, still within the margin) — must not re-arm.
        let dip = Projection(ratePerHour: 4, timeToFull: 99999, secondsToReset: 7200, verdict: .safe, projectedAtReset: 95)
        XCTAssertFalse(eval(weekly: win(60), wp: dip, state: &s).contains { $0.id == "risk-weekly" })
        // Pace resumes → must not refire since the flag never re-armed.
        XCTAssertFalse(eval(weekly: win(61), wp: atRisk, state: &s).contains { $0.id == "risk-weekly" })
    }

    /// 12-27: "1d 13h 뒤 소진" when that was only 2h 34m before the reset.
    func testWeeklyRiskStaysQuietWhenTheBlockWouldBeShort() {
        func risk(fullIn: Double, resetIn: Double) -> Projection {
            Projection(ratePerHour: 1.1, timeToFull: fullIn * 3600, secondsToReset: resetIn * 3600,
                       verdict: .atRisk, projectedAtReset: 103)
        }
        var s = LimitAlertState()
        XCTAssertFalse(eval(weekly: win(58), wp: risk(fullIn: 37, resetIn: 39.5), state: &s).contains { $0.id == "risk-weekly" })
        // Burning faster, the block grows: it wasn't used up by the quiet tick.
        XCTAssertTrue(eval(weekly: win(62), wp: risk(fullIn: 24, resetIn: 30), state: &s).contains { $0.id == "risk-weekly" })
        // Short block or not, the 90% tier still warns.
        var s2 = LimitAlertState()
        let late = eval(weekly: win(91), wp: risk(fullIn: 3, resetIn: 5), state: &s2)
        XCTAssertFalse(late.contains { $0.id == "risk-weekly" })
        XCTAssertTrue(late.contains { $0.id == "weekly-tier-90" })
    }

    func testWeeklyRiskStaysQuietOnceFull() {
        var s = LimitAlertState()
        let resetIn: TimeInterval = 32 * 3600
        func paced(_ util: Double) -> Projection {
            Projection.paced(util: util, resetsAt: now.addingTimeInterval(resetIn), windowSeconds: 7 * 86400, now: now)
        }
        XCTAssertEqual(paced(100).verdict, .atRisk)   // "full in 0s", which read as "약 <1m 뒤"
        let full = eval(weekly: win(100, resetIn: resetIn), wp: paced(100), state: &s)
        XCTAssertFalse(full.contains { $0.id == "risk-weekly" })
        XCTAssertTrue(full.contains { $0.id == "blocked" })
        // The full tick didn't use the warning up: rescaled to 90% at the same pace, it fires.
        XCTAssertTrue(eval(weekly: win(90, resetIn: resetIn), wp: paced(90), state: &s).contains { $0.id == "risk-weekly" })
    }

    func testCLINoteForAFullWindowSaysBlocked() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), reset = now.addingTimeInterval(32 * 3600)
        func note(_ util: Double) -> String? {
            CLI.limitNote(LimitWindow(utilization: util, resetsAt: reset),
                          Projection.paced(util: util, resetsAt: reset, windowSeconds: 7 * 86400, now: now), now: now)
        }
        XCTAssertEqual(note(100), "full — blocked until reset ⚠")
        XCTAssertTrue(note(97)?.contains("full in") ?? false, note(97) ?? "nil")
        // A cap that isn't the binding limit gets no pace, so no note either.
        XCTAssertNil(CLI.limitNote(LimitWindow(utilization: 100, resetsAt: reset), nil, now: now))
    }

    /// At 9% used, "lasts past reset" was followed by "runs out before the weekly limit".
    func testCLICapNoteFollowsTheCapsPace() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func note(cap: Double, weekly: Double, daysIn: Double = 3) -> String? {
            let reset = now.addingTimeInterval((7 - daysIn) * 86400)
            let status = ScopedCapStatus.evaluate(
                scoped: [ScopedWeeklyLimit(model: "Fable", window: LimitWindow(utilization: cap, resetsAt: reset),
                                           allowancePctOfWeekly: 50, usedPctOfWeekly: cap / 2)],
                weekly: LimitWindow(utilization: weekly, resetsAt: reset), now: now)[0]
            return CLI.capNote(status, weekly: Projection.paced(util: weekly, resetsAt: reset,
                                                                windowSeconds: 7 * 86400, now: now))
        }
        XCTAssertNil(note(cap: 9, weekly: 38))
        XCTAssertEqual(note(cap: 80, weekly: 50), "runs out before the weekly limit — Fable stops first")
        XCTAssertEqual(note(cap: 80, weekly: 30), "runs out before the weekly limit — Fable stops first")
        XCTAssertNil(note(cap: 50, weekly: 70))               // less is left of the cap, but the week fills first
        XCTAssertNil(note(cap: 12, weekly: 95))               // the weekly limit is the tighter one
        XCTAssertNil(note(cap: 5, weekly: 3, daysIn: 0.05))   // too early to know the pace
        XCTAssertEqual(note(cap: 100, weekly: 60), "Fable only — other models can still use the weekly limit")
    }

    /// Weekly 80% / Fable 75%: the week fills in 18h and Fable in 24h, yet the tip and the
    /// alerts said Fable runs out first and the week has room.
    func testOnlyACapFillingBeforeTheWeekIsSaidToRunOutFirst() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func texts(cap: Double, weekly: Double, daysIn: Double = 3) -> (tip: String?, alerts: [String: String]) {
            let reset = now.addingTimeInterval((7 - daysIn) * 86400)
            let week = LimitWindow(utilization: weekly, resetsAt: reset)
            let wp = Projection.paced(util: weekly, resetsAt: reset, windowSeconds: 7 * 86400, now: now)
            let caps = ScopedCapStatus.evaluate(
                scoped: [ScopedWeeklyLimit(model: "Fable", window: LimitWindow(utilization: cap, resetsAt: reset),
                                           allowancePctOfWeekly: 50, usedPctOfWeekly: cap / 2)],
                weekly: week, now: now)
            var state = LimitAlertState()
            let alerts = LimitAlerts.evaluate(session: nil, weekly: week, sessionProjection: nil, weeklyProjection: wp,
                                              status: nil, warnThreshold: 90, scopedCaps: caps, state: &state, now: now)
            let tips = Advice.compute(session: nil, weekly: wp, sessionUtil: nil, weeklyUtil: weekly, models: [],
                                      warnThreshold: 90, now: now, scopedCaps: caps)
            return (tips.first { $0.kind == .modelCap }?.text,
                    Dictionary(uniqueKeysWithValues: alerts.filter { $0.id.contains("cap-") }.map { ($0.id, $0.title + " " + $0.body) }))
        }
        let claims = ["먼저 차요", "곧", "주간 한도는 남으니", "주간 한도가 남아도", "이 페이스면"]
        // The week fills first; or nothing fills before the reset.
        for (cap, weekly, daysIn) in [(75.0, 80.0, 3.0), (92, 94, 3), (78, 60, 6.5), (92, 60, 6.8)] {
            let t = texts(cap: cap, weekly: weekly, daysIn: daysIn)
            XCTAssertEqual(t.alerts.count, 1, "\(t.alerts)")   // the level crossed is still news
            for s in [t.tip ?? "nil"] + t.alerts.values {
                XCTAssertTrue(s.contains("다 쓰면 Fable 모델만 막혀요"), s)
                for c in claims { XCTAssertFalse(s.contains(c), s) }
            }
        }
        // Below 75% only the pace was worth a tip, and the week gets there first.
        XCTAssertNil(texts(cap: 50, weekly: 70).tip)
        // Really first: said as before, even when the week is on pace to fill later.
        for weekly in [40.0, 70] {
            let t = texts(cap: 76, weekly: weekly)
            XCTAssertTrue(t.tip?.contains("주간 한도보다 먼저 차요. 이 페이스면") ?? false, t.tip ?? "nil")
            XCTAssertTrue(t.alerts["cap-Fable-75"]?.contains("먼저 차요") ?? false)
            XCTAssertTrue(t.alerts["risk-cap-Fable"]?.contains("주간 한도는 남으니") ?? false)
        }
        XCTAssertTrue(texts(cap: 92, weekly: 40).alerts["cap-Fable-90"]?.contains("곧 Fable만 막혀요") ?? false)
    }

    /// Nothing can run in a full week, so "lasts past reset" under the session is moot.
    func testCLISessionNoteInAFullWeek() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), reset = now.addingTimeInterval(7200)
        func note(_ util: Double, weekly: Double, weeklyResetIn: TimeInterval = 86400) -> String? {
            CLI.limitNote(LimitWindow(utilization: util, resetsAt: reset),
                          Projection(ratePerHour: 15, timeToFull: nil, secondsToReset: 7200, verdict: .safe),
                          weekly: LimitWindow(utilization: weekly, resetsAt: now.addingTimeInterval(weeklyResetIn)), now: now)
        }
        XCTAssertEqual(note(40, weekly: 99), "↗ 15%/h · lasts past reset")
        XCTAssertNil(note(40, weekly: 100))
        XCTAssertEqual(note(100, weekly: 100), "full — blocked until reset ⚠")
        XCTAssertEqual(note(40, weekly: 100, weeklyResetIn: -60), "↗ 15%/h · lasts past reset")   // that week is over
    }

    /// The popover's session line says "주간 한도 5% 남음 · 세션 리셋 전에 막힐 수 있어요";
    /// the CLI said "lasts past reset" under the session, and under the week itself.
    func testCLISaysTheWeekMayRunOutFirst() {
        /// Both notes: a session at 40% that rose by `rise` in 40 min, 3h before its reset.
        func notes(weekly wu: Double, rise: Double = 4, weeklyResetIn: TimeInterval = 8 * 3600,
                   weeklyRise: Double = 0) -> [String?] {
            let session = win(40, resetIn: 3 * 3600), weekly = win(wu, resetIn: weeklyResetIn)
            func points(_ util: Double, _ rise: Double) -> [(Date, Double)] { [(now.addingTimeInterval(-2400), util - rise), (now, util)] }
            let sp = Projection.session(points: points(40, rise), resetsAt: session.resetsAt, weekly: weekly, now: now)
            let wp = Projection.combinedWeekly(points: points(wu, weeklyRise), util: wu, resetsAt: weekly.resetsAt,
                                               windowSeconds: 7 * 86400, now: now)
            let caution = CLI.cautions(session: session, sp, weekly: weekly, wp, now: now)
            return [CLI.limitNote(session, sp, weekly: weekly, caution: caution.session, now: now),
                    CLI.limitNote(weekly, wp, caution: caution.weekly, now: now)]
        }
        XCTAssertEqual(notes(weekly: 95), ["↗ 6.0%/h · weekly limit may run out first", "↗ 0.6%/h · may run out before reset"])
        XCTAssertEqual(notes(weekly: 95, rise: 0)[0], "↗ not burning · weekly limit may run out first")
        // On pace to fill the session too, but the week could stop it sooner.
        XCTAssertEqual(notes(weekly: 95, rise: 20)[0], "↗ 30%/h · full in 2h 0m — weekly limit may run out first ⚠")
        // A week burning fast right now, as the popover sees it; it already says when.
        XCTAssertEqual(notes(weekly: 85, weeklyRise: 4), ["↗ 6.0%/h · weekly limit may run out first",
                                                         "↗ 6.0%/h · full in 2h 30m — 5h 30m before reset ⚠"])
        // Enough of the week for this session, or a week that resets first: as before.
        XCTAssertEqual(notes(weekly: 85), ["↗ 6.0%/h · lasts past reset", "↗ 0.5%/h · lasts past reset"])
        XCTAssertEqual(notes(weekly: 95, weeklyResetIn: 3600)[0], "↗ 6.0%/h · lasts past reset")
        XCTAssertEqual(notes(weekly: 85, rise: 20)[0], "↗ 30%/h · full in 2h 0m — 1h 0m before reset ⚠")
        // A full week blocks: nothing to say about the session, nor about "may".
        XCTAssertEqual(notes(weekly: 100), [nil, "full — blocked until reset ⚠"])
    }

    func testSessionRiskDoesNotRefireOnMomentaryDip() {
        var s = LimitAlertState()
        let atRisk = Projection(ratePerHour: 27, timeToFull: 5400, secondsToReset: 3 * 3600, verdict: .atRisk, projectedAtReset: 141)
        XCTAssertTrue(eval(session: win(60, resetIn: 3 * 3600), sp: atRisk, state: &s).contains { $0.id == "risk-session" })
        let dip = Projection(ratePerHour: 4, timeToFull: 99999, secondsToReset: 3 * 3600, verdict: .safe, projectedAtReset: 95)
        XCTAssertFalse(eval(session: win(60, resetIn: 3 * 3600), sp: dip, state: &s).contains { $0.id == "risk-session" })
        XCTAssertFalse(eval(session: win(60, resetIn: 3 * 3600), sp: atRisk, state: &s).contains { $0.id == "risk-session" })
        // Once genuinely safe (clear margin), re-arms.
        let safe = Projection(ratePerHour: 1, timeToFull: 99999, secondsToReset: 3 * 3600, verdict: .safe, projectedAtReset: 30)
        _ = eval(session: win(60, resetIn: 3 * 3600), sp: safe, state: &s)
        s.lastFired = [:]   // per-id cooldown elapsed
        XCTAssertTrue(eval(session: win(60, resetIn: 3 * 3600), sp: atRisk, state: &s).contains { $0.id == "risk-session" })
    }

    // MARK: expired windows (reset boundary passed, no fresh fetch yet)

    func testExpiredBlockedWindowFiresFreedAlertByTheClock() {
        var s = LimitAlertState()
        // Blocked at 100% with a future reset…
        XCTAssertTrue(eval(session: win(100, resetIn: 600), status: "rejected", state: &s)
            .contains { $0.id == "blocked" })
        // …then evaluated after the boundary passed but before a fresh fetch:
        // freed by the clock — the auto-resume trigger fires without waiting.
        let out = eval(session: win(100, resetIn: -60), state: &s)
        XCTAssertTrue(out.contains { $0.id == "reset-after-block" })
        XCTAssertFalse(s.wasBlocked)
        // The eventual fresh low reading must not fire the reset alerts again.
        let after = eval(session: win(2, resetIn: 5 * 3600), state: &s)
        XCTAssertFalse(after.contains { $0.id == "reset-after-block" || $0.id == "reset-done" })
    }

    /// The realistic shape of the bug: the expiry tick still carries the cached
    /// `rejected` from the last (pre-reset) fetch, and the weekly window is live
    /// but well under 100%. The stale status must not keep it "blocked" — that
    /// swallowed the freed alert and left `wasBlocked` set for a later, unrelated
    /// reset to trip auto-resume on.
    func testStaleRejectedWithLiveWeeklyStillFreesByTheClock() {
        var s = LimitAlertState()
        _ = eval(session: win(100, resetIn: 600), weekly: win(60, resetIn: 3 * 86400),
                 status: "rejected", state: &s)
        XCTAssertTrue(s.wasBlocked)
        let out = eval(session: win(100, resetIn: -60), weekly: win(60, resetIn: 3 * 86400),
                       status: "rejected", state: &s)
        XCTAssertTrue(out.contains { $0.id == "reset-after-block" })
        XCTAssertFalse(s.wasBlocked)
    }

    func testExpiredWindowDoesNotCountAsBlockedOrThreshold() {
        var s = LimitAlertState()
        let out = eval(session: win(100, resetIn: -60), weekly: win(95, resetIn: -60),
                       status: "rejected", state: &s)
        XCTAssertFalse(out.contains { $0.id == "blocked" })
        XCTAssertFalse(out.contains { $0.id == "limit-session" })
        XCTAssertFalse(out.contains { $0.id.hasPrefix("weekly-tier") })
    }

    func testExpiredSessionWhileWeeklyStillBlocksIsNotFreed() {
        var s = LimitAlertState()
        // Blocked with BOTH maxed…
        _ = eval(session: win(100, resetIn: 600), weekly: win(100, resetIn: 3 * 86400),
                 status: "rejected", state: &s)
        XCTAssertTrue(s.wasBlocked)
        // …session boundary passes but the weekly window still rejects: NOT freed —
        // no "다시 시작하세요" (which would also spawn auto-resume), and no refire loop.
        for _ in 0..<3 {
            let out = eval(session: win(100, resetIn: -60), weekly: win(100, resetIn: 3 * 86400),
                           status: "rejected", state: &s)
            XCTAssertFalse(out.contains { $0.id == "reset-after-block" || $0.id == "reset-done" })
        }
        XCTAssertTrue(s.wasBlocked)   // still armed for when the real unblock comes
        // Weekly finally resets → freed fires exactly once.
        let freed = eval(session: win(100, resetIn: -60), weekly: win(2, resetIn: 7 * 86400), state: &s)
        XCTAssertTrue(freed.contains { $0.id == "reset-after-block" })
        XCTAssertFalse(s.wasBlocked)
        let again = eval(session: win(100, resetIn: -60), weekly: win(2, resetIn: 7 * 86400), state: &s)
        XCTAssertFalse(again.contains { $0.id == "reset-after-block" })
    }

    func testExpiredWeeklyZeroesTierForTheNewWeek() {
        var s = LimitAlertState()
        // Last week ended at the top tier…
        _ = eval(weekly: win(92, resetIn: 600), state: &s)
        XCTAssertEqual(s.weeklyTier, 3)
        // …boundary passes (offline, no fresh fetch): tier zeroes for the new week.
        _ = eval(weekly: win(92, resetIn: -60), state: &s)
        XCTAssertEqual(s.weeklyTier, 0)
        // First fresh reading of the new week is already 55% → tier-50 must fire.
        let out = eval(weekly: win(55, resetIn: 6 * 86400), state: &s)
        XCTAssertTrue(out.contains { $0.id == "weekly-tier-50" })
    }

    func testUrgencyMapping() {
        var s = LimitAlertState()
        let blocked = eval(session: win(100, resetIn: 600), status: "rejected", state: &s)
            .first { $0.id == "blocked" }
        XCTAssertEqual(blocked?.urgency, .danger)

        var s2 = LimitAlertState()
        let tiers = eval(weekly: win(78), state: &s2).filter { $0.id.hasPrefix("weekly-tier") }
        XCTAssertEqual(tiers.count, 2)                                    // 50 + 75 crossed at once
        XCTAssertTrue(tiers.allSatisfy { $0.urgency == .nudge })          // pace info, not danger
        let t90 = eval(weekly: win(92), state: &s2).first { $0.id == "weekly-tier-90" }
        XCTAssertEqual(t90?.urgency, .danger)
    }
}

final class WeeklyResetRecapTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)

    func testDetectsForwardJump() {
        let old = t
        let new = t.addingTimeInterval(7 * 24 * 3600)
        XCTAssertTrue(WeeklyResetRecap.justReset(old: old, new: new))
    }

    func testUnchangedResetIsNotAReset() {
        XCTAssertFalse(WeeklyResetRecap.justReset(old: t, new: t))
    }

    func testSubSecondJitterIsNotAReset() {
        // The API's resetsAt carries a fraction that drifts between fetches
        // ("…00.523", "…00.611"); each upward drift used to re-fire the recap.
        XCTAssertFalse(WeeklyResetRecap.justReset(old: t, new: t.addingTimeInterval(0.088)))
        XCTAssertFalse(WeeklyResetRecap.justReset(old: t, new: t.addingTimeInterval(90)))
    }

    func testStaleOldValueIsNotAReset() {
        // A value left from months ago (rollovers unrecorded) isn't "just reset".
        XCTAssertFalse(WeeklyResetRecap.justReset(old: t, new: t.addingTimeInterval(150 * 86400)))
    }

    func testFirstObservationIsNeverAReset() {
        XCTAssertFalse(WeeklyResetRecap.justReset(old: nil, new: t))
        XCTAssertFalse(WeeklyResetRecap.justReset(old: t, new: nil))
        XCTAssertFalse(WeeklyResetRecap.justReset(old: nil, new: nil))
    }
}

final class ModelDownshiftSuggestionTests: XCTestCase {
    private func verdict(model: String = "Opus", downshiftTo: String? = "Sonnet", turns: Int = 30,
                         intensity: ModelRecap.Intensity = .light) -> ModelRecap.Verdict {
        ModelRecap.Verdict(model: model, isTopTier: true, outputPerTurn: 300, requests: turns,
                           intensity: intensity, downshiftTo: downshiftTo,
                           downshiftSaving: 0.8, downshiftSavingUSD: 4.0)
    }

    /// It had fired on 2 turns, and called 1,400 tokens a turn "가벼운 편".
    func testOnlyEnoughTurnsThatWereReallyLightNotify() {
        func fires(turns: Int, _ intensity: ModelRecap.Intensity) -> Bool {
            var state = ModelDownshiftSuggestion.State()
            return ModelDownshiftSuggestion.shouldNotify(verdict(turns: turns, intensity: intensity), state: &state)
        }
        XCTAssertFalse(fires(turns: 2, .light))
        XCTAssertFalse(fires(turns: 19, .light))
        XCTAssertTrue(fires(turns: 20, .light))
        XCTAssertFalse(fires(turns: 500, .moderate))
    }

    func testFiresOnceWhenDownshiftAvailable() {
        var state = ModelDownshiftSuggestion.State()
        let v = verdict()
        XCTAssertTrue(ModelDownshiftSuggestion.shouldNotify(v, state: &state))
        XCTAssertFalse(ModelDownshiftSuggestion.shouldNotify(v, state: &state))
    }

    func testNoDownshiftDoesNotNotify() {
        var state = ModelDownshiftSuggestion.State()
        XCTAssertFalse(ModelDownshiftSuggestion.shouldNotify(verdict(downshiftTo: nil), state: &state))
    }

    func testRearmsWhenNoLongerDownshiftWorthy() {
        var state = ModelDownshiftSuggestion.State()
        XCTAssertTrue(ModelDownshiftSuggestion.shouldNotify(verdict(), state: &state))
        // Turns got heavier — same model, no more downshift suggestion.
        XCTAssertFalse(ModelDownshiftSuggestion.shouldNotify(verdict(downshiftTo: nil), state: &state))
        XCTAssertTrue(ModelDownshiftSuggestion.shouldNotify(verdict(), state: &state))
    }

    func testSwitchingModelsResetsState() {
        var state = ModelDownshiftSuggestion.State()
        XCTAssertTrue(ModelDownshiftSuggestion.shouldNotify(verdict(model: "Opus"), state: &state))
        XCTAssertTrue(ModelDownshiftSuggestion.shouldNotify(verdict(model: "Opus-4"), state: &state))
    }

    func testNilVerdictDoesNotCrash() {
        var state = ModelDownshiftSuggestion.State()
        XCTAssertFalse(ModelDownshiftSuggestion.shouldNotify(nil, state: &state))
    }
}

final class LimitWindowExpiryTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)

    func testExpiredOnceResetBoundaryPasses() {
        XCTAssertTrue(LimitWindow(utilization: 100, resetsAt: t.addingTimeInterval(-1)).expired(asOf: t))
        XCTAssertTrue(LimitWindow(utilization: 100, resetsAt: t).expired(asOf: t))
        XCTAssertFalse(LimitWindow(utilization: 100, resetsAt: t.addingTimeInterval(60)).expired(asOf: t))
    }

    func testNoResetDateNeverExpires() {
        XCTAssertFalse(LimitWindow(utilization: 50, resetsAt: nil).expired(asOf: t))
    }
}

final class LogDedupeTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)

    private func rec(_ key: String?, at: Date, session: String = "s", output: Int = 1) -> ClaudeDataReader.LogRecord {
        ClaudeDataReader.LogRecord(timestamp: at, type: "assistant", sessionId: session, cwd: "",
                                   model: "m", tokens: TokenCounts(input: 1, output: output, cacheWrite: 0, cacheRead: 0),
                                   toolUseIds: [], dedupKey: key)
    }

    func testIdenticalForkCopiesKeepEarliestAttribution() {
        let out = ClaudeDataReader.dedupe([rec("a", at: t.addingTimeInterval(60), session: "fork"),
                                           rec("a", at: t, session: "orig"),
                                           rec("b", at: t.addingTimeInterval(30))])
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out.first?.sessionId, "orig")   // tie on tokens → earliest copy wins
    }

    func testStreamingInterimCopyLosesToCompletedOne() {
        // Streaming logs interim copies whose output is still growing — the earlier,
        // SMALLER copy must lose or output tokens are undercounted.
        let out = ClaudeDataReader.dedupe([rec("a", at: t, output: 5),
                                           rec("a", at: t.addingTimeInterval(2), output: 900)])
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out.first?.tokens?.output, 900)
    }

    func testKeylessRecordsAllPassThrough() {
        let out = ClaudeDataReader.dedupe([rec(nil, at: t), rec(nil, at: t.addingTimeInterval(1))])
        XCTAssertEqual(out.count, 2)
    }

    func testResultSortedByTimestamp() {
        let out = ClaudeDataReader.dedupe([rec("x", at: t.addingTimeInterval(10)), rec("y", at: t)])
        XCTAssertEqual(out.map(\.dedupKey), ["y", "x"])
    }
}

final class BurnAnomalyTests: XCTestCase {
    func testFlagsPaceWellAboveTypicalDay() {
        // Sorted [1.8, 1.9, 2.0, 2.2] → even-count median = (1.9+2.0)/2 = 1.95/day
        // typical; 8h in and already at $16 → projected ~$48/day, well above 2x.
        let v = BurnAnomaly.verdict(todayCost: 16, hoursElapsedToday: 8, pastDailyCosts: [2, 1.8, 2.2, 1.9])
        XCTAssertNotNil(v)
        XCTAssertEqual(v?.typicalDailyCost ?? 0, 1.95, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(v?.multiplier ?? 0, BurnAnomaly.minMultiplier)
    }

    func testMedianIsTrueAverageForEvenCount() {
        // Odd count → the middle element (unambiguous).
        let odd = BurnAnomaly.verdict(todayCost: 16, hoursElapsedToday: 8, pastDailyCosts: [1, 2, 3])
        XCTAssertEqual(odd?.typicalDailyCost ?? 0, 2, accuracy: 0.01)
        // Even count → average of the two middle elements, not just the upper one.
        let even = BurnAnomaly.verdict(todayCost: 16, hoursElapsedToday: 8, pastDailyCosts: [1, 2, 3, 4])
        XCTAssertEqual(even?.typicalDailyCost ?? 0, 2.5, accuracy: 0.01)
    }

    func testSilentWhenPaceIsNormal() {
        // 3h in at $0.3 → projected $2.4/day, typical $2/day → 1.2x, below threshold.
        XCTAssertNil(BurnAnomaly.verdict(todayCost: 0.3, hoursElapsedToday: 3, pastDailyCosts: [2, 1.8, 2.2, 1.9]))
    }

    func testSilentWithTooLittleHistory() {
        XCTAssertNil(BurnAnomaly.verdict(todayCost: 20, hoursElapsedToday: 3, pastDailyCosts: [1, 1]))
    }

    func testSilentWithNegligibleBaseline() {
        // Typical days near-zero — any real usage would look like "∞x", not useful.
        XCTAssertNil(BurnAnomaly.verdict(todayCost: 5, hoursElapsedToday: 3, pastDailyCosts: [0.01, 0.02, 0]))
    }

    func testWeekdaySpecificVerdictCarriesTheFlag() {
        let v = BurnAnomaly.verdict(todayCost: 16, hoursElapsedToday: 8, pastDailyCosts: [2, 1.8, 2.2, 1.9],
                                    isWeekdaySpecific: true)
        XCTAssertEqual(v?.isWeekdaySpecific, true)
    }

    func testSilentShortlyAfterMidnight() {
        // 2h into the day (a late-night session) — too little of the day to project
        // to 24h; this used to fire "평소 대비 10배" every night.
        XCTAssertNil(BurnAnomaly.verdict(todayCost: 8, hoursElapsedToday: 2, pastDailyCosts: [2, 1.8, 2.2, 1.9]))
    }

    func testWeekdayBaselineIgnoresNearZeroDays() {
        // Only two REAL same-weekday days — not enough, so it must fall back to all
        // days rather than pick a weekday baseline verdict() would then reject.
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let today = cal.date(from: DateComponents(year: 2026, month: 10, day: 20))!   // a Tuesday
        func ago(_ d: Int) -> Date { cal.date(byAdding: .day, value: -d, to: today)! }
        let costs = [(date: ago(7), cost: 0.005), (date: ago(14), cost: 20.0), (date: ago(21), cost: 25.0),
                     (date: ago(1), cost: 10.0), (date: ago(2), cost: 12.0)]
        let (_, isWeekdaySpecific) = BurnAnomaly.personalBaseline(dailyCosts: costs, today: today, calendar: cal)
        XCTAssertFalse(isWeekdaySpecific)
    }

    func testSilentWhenTypicalCostJustBelowMinimum() {
        // Distinct from testSilentWithNegligibleBaseline: enough real history (passes
        // minHistoryDays), but the median itself ($0.20) is still under minTypicalCost.
        XCTAssertNil(BurnAnomaly.verdict(todayCost: 5, hoursElapsedToday: 3, pastDailyCosts: [0.15, 0.2, 0.25]))
    }

    func testSilentTooEarlyInTheDay() {
        XCTAssertNil(BurnAnomaly.verdict(todayCost: 10, hoursElapsedToday: 0.2, pastDailyCosts: [2, 2, 2]))
    }

    func testSilentWithNoUsageToday() {
        XCTAssertNil(BurnAnomaly.verdict(todayCost: 0, hoursElapsedToday: 5, pastDailyCosts: [2, 2, 2]))
    }
}

final class BurnAnomalyPersonalBaselineTests: XCTestCase {
    let cal = Calendar(identifier: .gregorian)
    let today = Date(timeIntervalSince1970: 1_700_000_000)

    private func daysAgo(_ n: Int) -> Date { cal.date(byAdding: .day, value: -n, to: today)! }

    func testUsesSameWeekdayWhenEnoughSamples() {
        // 3 prior same-weekday days (multiples of 7 — guaranteed same weekday),
        // heavy ($10), plus several lighter recent days that are NOT the same
        // weekday ($2) — an all-days average would look nothing like a typical
        // "this weekday", so the personal baseline should isolate the $10 days.
        var costs: [(date: Date, cost: Double)] = []
        for w in [7, 14, 21] { costs.append((daysAgo(w), 10)) }
        for d in [1, 2, 3, 4, 5] { costs.append((daysAgo(d), 2)) }
        let (baseline, isWeekdaySpecific) = BurnAnomaly.personalBaseline(dailyCosts: costs, today: today, calendar: cal)
        XCTAssertTrue(isWeekdaySpecific)
        XCTAssertEqual(baseline.sorted(), [10, 10, 10])
    }

    func testFallsBackToAllDaysWithTooFewSameWeekday() {
        // Only 1 prior same-weekday day — below minWeekdaySamples (3) — so the
        // fallback is ALL recent days, not a misleadingly small weekday sample.
        var costs: [(date: Date, cost: Double)] = [(daysAgo(7), 10)]
        for d in [1, 2, 3] { costs.append((daysAgo(d), 2)) }
        let (baseline, isWeekdaySpecific) = BurnAnomaly.personalBaseline(dailyCosts: costs, today: today, calendar: cal)
        XCTAssertFalse(isWeekdaySpecific)
        XCTAssertEqual(baseline.count, costs.count)
    }
}

final class HourlyBurnHistoryTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)

    private func sample(hour: Int, rate: Double) -> HourlyRateSample {
        HourlyRateSample(hour: hour, ratePerHour: rate, at: t)
    }

    func testNilBelowMinimumSamples() {
        let samples = (0..<4).map { _ in sample(hour: 14, rate: 20) }
        XCTAssertNil(HourlyBurnHistory.typicalRate(forHour: 14, in: samples))
    }

    func testMedianOnceEnoughSamples() {
        let samples = [10.0, 20, 30, 40, 50].map { sample(hour: 14, rate: $0) }
        XCTAssertEqual(HourlyBurnHistory.typicalRate(forHour: 14, in: samples), 30)
    }

    func testOnlyMatchesRequestedHour() {
        let samples = [sample(hour: 9, rate: 5), sample(hour: 9, rate: 5), sample(hour: 9, rate: 5),
                       sample(hour: 9, rate: 5), sample(hour: 9, rate: 5)]
        XCTAssertNil(HourlyBurnHistory.typicalRate(forHour: 14, in: samples))
    }
}

final class ProjectWeeklyForecastTests: XCTestCase {
    func testUsedAndProjectedShareByCost() {
        // $10 total = 20% weekly util → $0.5/percent.
        // Project A: $6 used (12%P), $6/7=$0.857/day × 3.5 days remaining = $3 = 6%P.
        // Tokens are deliberately inverted (B has more) — they must not matter.
        let projects = [ProjectWeeklyUsage(project: "A", tokens: 40, cost: 6),
                        ProjectWeeklyUsage(project: "B", tokens: 60, cost: 4)]
        let out = ProjectWeeklyForecast.forecast(projects: projects, weeklyUtilPct: 20, daysRemaining: 3.5)
        let a = out.first { $0.project == "A" }
        XCTAssertEqual(a?.usedPct ?? 0, 12, accuracy: 0.01)
        XCTAssertEqual(a?.projectedAdditionalPct ?? 0, 6, accuracy: 0.05)
    }

    func testUsedShareComesFromTheLiveWeeklyWindow() {
        // Trailing-7d cost $10 each, but only A's $8 / B's $2 fall inside the live
        // weekly window that the 20% measures → A used 16%P, not 10%P.
        let projects = [ProjectWeeklyUsage(project: "A", tokens: 1, cost: 10, limitWindowCost: 8),
                        ProjectWeeklyUsage(project: "B", tokens: 1, cost: 10, limitWindowCost: 2)]
        let out = ProjectWeeklyForecast.forecast(projects: projects, weeklyUtilPct: 20, daysRemaining: 1)
        XCTAssertEqual(out.first { $0.project == "A" }?.usedPct ?? 0, 16, accuracy: 0.01)
        // Pace stays the trailing-7d rate: $10/7 per day ÷ $0.5/% = 2.86%P/day.
        XCTAssertEqual(out.first { $0.project == "A" }?.projectedAdditionalPct ?? 0, 10.0 / 7 / 0.5, accuracy: 0.01)
    }

    func testSortedByTotalProjectedDescending() {
        let projects = [ProjectWeeklyUsage(project: "small", tokens: 10, cost: 1),
                        ProjectWeeklyUsage(project: "big", tokens: 90, cost: 9)]
        let out = ProjectWeeklyForecast.forecast(projects: projects, weeklyUtilPct: 50, daysRemaining: 2)
        XCTAssertEqual(out.first?.project, "big")
    }

    func testEmptyWhenNoLiveWeeklyData() {
        let projects = [ProjectWeeklyUsage(project: "A", tokens: 60, cost: 6)]
        XCTAssertEqual(ProjectWeeklyForecast.forecast(projects: projects, weeklyUtilPct: 0, daysRemaining: 3), [])
        XCTAssertEqual(ProjectWeeklyForecast.forecast(projects: projects, weeklyUtilPct: 20, daysRemaining: 0), [])
        XCTAssertEqual(ProjectWeeklyForecast.forecast(projects: [], weeklyUtilPct: 20, daysRemaining: 3), [])
    }
}

final class AsyncTimeoutTests: XCTestCase {
    func testReturnsResultWhenOperationFinishesInTime() async {
        let result = await withTimeout(seconds: 1) { 42 }
        XCTAssertEqual(result, 42)
    }

    /// Regression guard: an earlier implementation slept the FULL timeout before
    /// reading the result, so every refresh cycle waited 20s even for instant work.
    func testFastOperationReturnsWithoutWaitingOutTheTimeout() async {
        let start = Date()
        let result = await withTimeout(seconds: 3) { 7 }
        XCTAssertEqual(result, 7)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }

    /// Regression guard: an earlier implementation used `withTaskGroup`, which is
    /// structured concurrency and MUST await every child task before returning —
    /// so it silently waited for the full 3s "hung" operation below instead of
    /// giving up at the 0.2s timeout. This asserts the timeout is actually honored.
    func testReturnsNilWithoutWaitingForSlowOperation() async {
        let start = Date()
        let result: Int? = await withTimeout(seconds: 0.2) {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            return 99
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertNil(result)
        XCTAssertLessThan(elapsed, 1.0)
    }
}

final class CacheEfficiencyTrendTests: XCTestCase {
    func testFlagsMeaningfulDrift() {
        // Baseline ~70% fresh, recent ~40% fresh → 30pt worse, well past the 15pt bar.
        let baseline = [0.72, 0.68, 0.70, 0.69, 0.71]
        let recent = [0.42, 0.38, 0.40, 0.41, 0.39]
        let v = CacheEfficiencyTrend.verdict(recentShares: recent, baselineShares: baseline)
        XCTAssertNotNil(v)
        XCTAssertEqual(v?.deltaPts ?? 0, 30, accuracy: 1)
    }

    func testSilentOnSmallDrift() {
        let baseline = [0.70, 0.69, 0.71, 0.70, 0.69]
        let recent = [0.65, 0.64, 0.66, 0.65, 0.63]   // ~5pt worse — below the 15pt bar
        XCTAssertNil(CacheEfficiencyTrend.verdict(recentShares: recent, baselineShares: baseline))
    }

    func testSilentWhenRecentIsBetter() {
        let baseline = [0.40, 0.42, 0.38, 0.41, 0.39]
        let recent = [0.70, 0.72, 0.68, 0.71, 0.69]   // improved, not worsened
        XCTAssertNil(CacheEfficiencyTrend.verdict(recentShares: recent, baselineShares: baseline))
    }

    func testSilentWithTooFewSamples() {
        XCTAssertNil(CacheEfficiencyTrend.verdict(recentShares: [0.3, 0.3], baselineShares: [0.7, 0.7, 0.7, 0.7, 0.7]))
        XCTAssertNil(CacheEfficiencyTrend.verdict(recentShares: [0.3, 0.3, 0.3, 0.3, 0.3], baselineShares: [0.7, 0.7]))
    }
}

final class NotificationLogDedupTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)
    private func entry(_ title: String, _ body: String, at: Date) -> NotificationLogEntry {
        NotificationLogEntry(id: "x", title: title, body: body, at: at)
    }

    func testCatchesAlternatingDuplicates() {
        // The exact reported pattern: 주간→세션→주간, interleaved. A last-only
        // check would miss the third (its predecessor is 세션, not 주간).
        let entries = [
            entry("주간 한도 곧 소진", "약 25h 뒤", at: t),
            entry("세션 한도 곧 소진", "약 3h 뒤", at: t.addingTimeInterval(60)),
        ]
        XCTAssertTrue(NotificationLog.isDuplicate(of: entries, title: "주간 한도 곧 소진",
                                                  body: "약 25h 뒤", at: t.addingTimeInterval(120)))
    }

    func testDistinctBodyIsNotDuplicate() {
        let entries = [entry("주간 한도 곧 소진", "약 25h 뒤", at: t)]
        // Same title, different countdown text → a genuinely new alert, keep it.
        XCTAssertFalse(NotificationLog.isDuplicate(of: entries, title: "주간 한도 곧 소진",
                                                   body: "약 20h 뒤", at: t.addingTimeInterval(60)))
    }

    func testReoccurrencePastWindowIsNotDuplicate() {
        let entries = [entry("주간 한도 곧 소진", "약 25h 뒤", at: t)]
        let later = t.addingTimeInterval(NotificationLog.dedupWindow + 1)
        XCTAssertFalse(NotificationLog.isDuplicate(of: entries, title: "주간 한도 곧 소진",
                                                   body: "약 25h 뒤", at: later))
    }

    func testEmptyLogIsNeverDuplicate() {
        XCTAssertFalse(NotificationLog.isDuplicate(of: [], title: "x", body: "y", at: t))
    }

    func testCompactedCollapsesWithinWindowKeepsOutsideWindow() {
        let entries = [
            entry("주간 곧 소진", "약 25h", at: t),
            entry("세션 곧 소진", "약 3h", at: t.addingTimeInterval(60)),
            entry("주간 곧 소진", "약 25h", at: t.addingTimeInterval(120)),   // within window → dropped
            entry("세션 곧 소진", "약 3h", at: t.addingTimeInterval(180)),    // within window → dropped
            entry("주간 곧 소진", "약 25h", at: t.addingTimeInterval(NotificationLog.dedupWindow + 200)),  // far later → kept
        ]
        let out = NotificationLog.compacted(entries)
        XCTAssertEqual(out.count, 3)
        XCTAssertEqual(out.filter { $0.title == "주간 곧 소진" }.count, 2)   // first + the far-later one
        XCTAssertEqual(out.filter { $0.title == "세션 곧 소진" }.count, 1)
    }
}

final class AuditFixTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    private func rec(_ key: String, at: Date, output: Int, tools: [String]) -> ClaudeDataReader.LogRecord {
        ClaudeDataReader.LogRecord(timestamp: at, type: "assistant", sessionId: "s", cwd: "",
                                   model: "m", tokens: TokenCounts(input: 1, output: output, cacheWrite: 0, cacheRead: 0),
                                   toolUseIds: tools, dedupKey: key)
    }

    func testDedupeKeepsToolUsesFromDroppedContentBlockLines() {
        // One response written as three lines (thinking, tool_use, tool_use) — same
        // key, same usage. Dedup keeps one record but must still count both tools.
        let out = ClaudeDataReader.dedupe([rec("a", at: now, output: 10, tools: []),
                                           rec("a", at: now.addingTimeInterval(1), output: 10, tools: ["t1"]),
                                           rec("a", at: now.addingTimeInterval(2), output: 10, tools: ["t2"]),
                                           // a resumed-session copy of the same tool line: no double count
                                           rec("a", at: now.addingTimeInterval(9), output: 10, tools: ["t1"])])
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out.first?.toolUseCount, 2)
    }

    func testIncrementalParseReadsOnlyAppendedCompleteLines() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cbar-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        func line(_ id: String) -> String {
            #"{"type":"assistant","timestamp":"2026-10-20T01:00:00Z","sessionId":"s","requestId":"r\#(id)","message":{"id":"m\#(id)","model":"x","usage":{"input_tokens":1,"output_tokens":2},"content":[{"type":"tool_use","id":"tu\#(id)"}]}}"#
        }
        let user = #"{"type":"user","timestamp":"2026-10-20T01:00:00Z","sessionId":"s"}"#
        try (line("1") + "\n" + user + "\n" + String(line("2").prefix(40))).write(to: url, atomically: true, encoding: .utf8)
        let reader = ClaudeDataReader()
        let first = reader.parse(fileAt: url)
        XCTAssertEqual(first.records.count, 1)                 // user line skipped, partial line left
        XCTAssertEqual(first.records.first?.toolUseIds, ["tu1"])

        try (line("1") + "\n" + user + "\n" + line("2") + "\n").write(to: url, atomically: true, encoding: .utf8)
        let next = reader.parse(fileAt: url, from: first.offset)
        XCTAssertEqual(next.records.map(\.dedupKey), ["m2:r2"])  // only the completed tail
    }

    /// The file is read in 64 KB chunks: no line may be lost or cut where two chunks meet.
    func testParseKeepsLinesThatMeetOrSpanAChunkEdge() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cbar-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        func line(_ id: Int) -> String {
            #"{"type":"assistant","timestamp":"2026-10-20T01:00:00Z","sessionId":"s","requestId":"r\#(id)","message":{"id":"m\#(id)","model":"x","usage":{"input_tokens":1,"output_tokens":2}}}"#
        }
        let chunk = 1 << 16
        // The first newline lands just before, on, and just after the edge; then a tool
        // result three chunks long, and an empty line.
        for length in (chunk - 2)...(chunk + 1) {
            let filler = String(repeating: "x", count: length)
            let text = [filler, line(1), String(repeating: "y", count: 3 * chunk), "", line(2), line(3)].joined(separator: "\n") + "\n"
            try text.write(to: url, atomically: true, encoding: .utf8)
            let parsed = ClaudeDataReader().parse(fileAt: url)
            XCTAssertEqual(parsed.records.map(\.dedupKey), ["m1:r1", "m2:r2", "m3:r3"], "\(length)")
            XCTAssertEqual(parsed.offset, UInt64(text.utf8.count))
        }
    }

    func testWeeklyBlockClearingFiresFreedOnceAndDisarmsAutoResume() {
        var s = LimitAlertState()
        let session = LimitWindow(utilization: 60, resetsAt: now.addingTimeInterval(3600))
        _ = LimitAlerts.evaluate(session: session, weekly: LimitWindow(utilization: 100, resetsAt: now.addingTimeInterval(600)),
                                 sessionProjection: nil, weeklyProjection: nil, status: "rejected",
                                 warnThreshold: 80, state: &s, now: now)
        XCTAssertTrue(s.wasBlocked)
        // The week rolls over while the session sits mid-window (no sharp session drop).
        let freed = LimitAlerts.evaluate(session: session, weekly: LimitWindow(utilization: 2, resetsAt: now.addingTimeInterval(7 * 86400)),
                                         sessionProjection: nil, weeklyProjection: nil, status: "allowed",
                                         warnThreshold: 80, state: &s, now: now)
        XCTAssertTrue(freed.contains { $0.id == "reset-after-block" })
        XCTAssertFalse(s.wasBlocked)
        // A later ordinary session reset must not fire it (and auto-resume) again.
        var later = s
        later.prevSessionUtil = 70
        let reset = LimitAlerts.evaluate(session: LimitWindow(utilization: 3, resetsAt: now.addingTimeInterval(5 * 3600)),
                                         weekly: LimitWindow(utilization: 5, resetsAt: now.addingTimeInterval(7 * 86400)),
                                         sessionProjection: nil, weeklyProjection: nil, status: "allowed",
                                         warnThreshold: 80, state: &later, now: now)
        XCTAssertFalse(reset.contains { $0.id == "reset-after-block" })
    }

    func testWeeklyRiskWaitsUntilExhaustionIsNear() {
        var s = LimitAlertState()
        let weekly = LimitWindow(utilization: 40, resetsAt: now.addingTimeInterval(6 * 86400))
        let far = Projection(ratePerHour: 0.5, timeToFull: 120 * 3600, secondsToReset: 6 * 86400, verdict: .atRisk)
        let out = LimitAlerts.evaluate(session: nil, weekly: weekly, sessionProjection: nil, weeklyProjection: far,
                                       status: nil, warnThreshold: 80, state: &s, now: now)
        XCTAssertFalse(out.contains { $0.id == "risk-weekly" })
        let near = Projection(ratePerHour: 2, timeToFull: 30 * 3600, secondsToReset: 6 * 86400, verdict: .atRisk)
        let out2 = LimitAlerts.evaluate(session: nil, weekly: weekly, sessionProjection: nil, weeklyProjection: near,
                                        status: nil, warnThreshold: 80, state: &s, now: now)
        XCTAssertTrue(out2.contains { $0.id == "risk-weekly" })
    }

    func testWeeklyRiskCooldownSuppressesQuickRefire() {
        var s = LimitAlertState()
        let weekly = LimitWindow(utilization: 60, resetsAt: now.addingTimeInterval(2 * 86400))
        let risk = Projection(ratePerHour: 2, timeToFull: 20 * 3600, secondsToReset: 2 * 86400, verdict: .atRisk)
        let safe = Projection(ratePerHour: 0, timeToFull: nil, secondsToReset: 2 * 86400, verdict: .safe, projectedAtReset: 60)
        func run(_ p: Projection, at: Date) -> [LimitAlert] {
            LimitAlerts.evaluate(session: nil, weekly: weekly, sessionProjection: nil, weeklyProjection: p,
                                 status: nil, warnThreshold: 80, state: &s, now: at)
        }
        XCTAssertTrue(run(risk, at: now).contains { $0.id == "risk-weekly" })
        _ = run(safe, at: now.addingTimeInterval(600))   // re-arms
        XCTAssertFalse(run(risk, at: now.addingTimeInterval(1200)).contains { $0.id == "risk-weekly" })
        _ = run(safe, at: now.addingTimeInterval(7 * 3600))
        XCTAssertTrue(run(risk, at: now.addingTimeInterval(7 * 3600 + 60)).contains { $0.id == "risk-weekly" })
    }

    func testRestoredStateDropsWasBlocked() throws {
        var s = LimitAlertState()
        s.wasBlocked = true; s.weeklyTier = 2
        let decoded = try JSONDecoder().decode(LimitAlertState.self, from: JSONEncoder().encode(s)).restoredForLaunch
        XCTAssertFalse(decoded.wasBlocked)
        XCTAssertEqual(decoded.weeklyTier, 2)
    }

    func testUsedTodayCountsEverythingWhenWeekStartedAfterMidnight() {
        // Week began 2h ago (after local midnight): last week's 40% midnight
        // baseline is meaningless — all 45% accrued today.
        let v = DailyAllowance.verdict(util: 45, resetsAt: now.addingTimeInterval(7 * 86400 - 2 * 3600),
                                       now: now, todayStartUtil: 40)
        XCTAssertEqual(v?.usedTodayPct ?? 0, 45, accuracy: 0.01)
    }

    func testCountdownUsesDaysPastADay() {
        XCTAssertEqual(Fmt.countdown(to: now.addingTimeInterval(140 * 3600 + 32 * 60), from: now), "5d 20h")
        XCTAssertEqual(Fmt.countdown(to: now.addingTimeInterval(3 * 3600 + 5 * 60), from: now), "3h 5m")
    }
}

final class RealLogRegressionTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func testWeeklyBlockReportsWeeklyResetNotSession() {
        // 10-27: weekly hit 100% with the session at 60% resetting in ~4h; the
        // real wait was the weekly reset ~6h out.
        var s = LimitAlertState()
        let out = LimitAlerts.evaluate(session: LimitWindow(utilization: 60, resetsAt: now.addingTimeInterval(4 * 3600 + 13 * 60)),
                                       weekly: LimitWindow(utilization: 100, resetsAt: now.addingTimeInterval(6 * 3600)),
                                       sessionProjection: nil, weeklyProjection: nil, status: "rejected",
                                       warnThreshold: 80, state: &s, now: now)
        let blocked = out.first { $0.id == "blocked" }
        XCTAssertEqual(blocked?.title, "주간 한도 도달 — 지금 막힘")
        XCTAssertTrue(blocked?.body.contains("6h 0m 후") ?? false, blocked?.body ?? "")
    }

    func testBothFullUsesLaterReset() {
        let r = LimitAlerts.blockingReset(session: LimitWindow(utilization: 100, resetsAt: now.addingTimeInterval(3600)),
                                          weekly: LimitWindow(utilization: 100, resetsAt: now.addingTimeInterval(9000)))
        XCTAssertEqual(r.name, "주간")
        XCTAssertEqual(r.reset, now.addingTimeInterval(9000))
    }

    func testSingleStepAfterWeeklyResetIsNotABurst() {
        // 2h into a new week, 0→1% within the lookback: compute() alone says atRisk.
        let reset = now.addingTimeInterval(7 * 86400 - 2 * 3600)
        let pts: [(Date, Double)] = [(now.addingTimeInterval(-1500), 0), (now.addingTimeInterval(-60), 1)]
        XCTAssertEqual(Projection.compute(points: pts, resetsAt: reset, now: now).verdict, .atRisk)
        let p = Projection.combinedWeekly(points: pts, util: 1, resetsAt: reset, windowSeconds: 7 * 86400, now: now)
        XCTAssertNotEqual(p.verdict, .atRisk)
    }

    func testRealEarlyWeekBurstStillCaught() {
        let reset = now.addingTimeInterval(7 * 86400 - 2 * 3600)
        let pts: [(Date, Double)] = [(now.addingTimeInterval(-1800), 2), (now.addingTimeInterval(-60), 9)]
        let p = Projection.combinedWeekly(points: pts, util: 9, resetsAt: reset, windowSeconds: 7 * 86400, now: now)
        XCTAssertEqual(p.verdict, .atRisk)
    }
}

final class CacheExpiryTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func testSmallConversationsHaveNoStatus() {
        XCTAssertNil(CacheExpiry.status(lastTurnAt: now, ttl: 3600, contextTokens: 50_000))
        XCTAssertNil(CacheExpiry.status(lastTurnAt: nil, ttl: 3600, contextTokens: 400_000))
    }

    func testWarnsOnlyInsideLeadWindowForBigContexts() {
        let s = CacheExpiry.status(lastTurnAt: now.addingTimeInterval(-55 * 60), ttl: 3600, contextTokens: 300_000)!
        XCTAssertTrue(CacheExpiry.shouldWarn(s, now: now))                                // 5 min left
        XCTAssertFalse(CacheExpiry.shouldWarn(s, now: now.addingTimeInterval(-10 * 60)))  // 15 min left
        XCTAssertFalse(CacheExpiry.shouldWarn(s, now: now.addingTimeInterval(6 * 60)))    // already expired
        let mid = CacheExpiry.status(lastTurnAt: now.addingTimeInterval(-55 * 60), ttl: 3600, contextTokens: 150_000)!
        XCTAssertFalse(CacheExpiry.shouldWarn(mid, now: now))                              // below notify size
        // Blocked past the expiry: "그 전에 한 마디 보내 두세요" can't be done. Freed in time: it can.
        XCTAssertFalse(CacheExpiry.shouldWarn(s, now: now, blockedUntil: now.addingTimeInterval(3600)))
        XCTAssertFalse(CacheExpiry.shouldWarn(s, now: now, blockedUntil: .distantFuture))
        XCTAssertTrue(CacheExpiry.shouldWarn(s, now: now, blockedUntil: now.addingTimeInterval(60)))
    }

    func testReaderCapturesSidechainAndCacheTTL() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cbar-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let main = #"{"type":"assistant","timestamp":"2026-10-20T01:00:00Z","sessionId":"s","requestId":"r1","message":{"id":"m1","model":"x","usage":{"input_tokens":1,"output_tokens":2,"cache_creation":{"ephemeral_1h_input_tokens":500,"ephemeral_5m_input_tokens":0}}}}"#
        let side = #"{"type":"assistant","isSidechain":true,"timestamp":"2026-10-20T01:01:00Z","sessionId":"s","requestId":"r2","message":{"id":"m2","model":"x","usage":{"input_tokens":1,"output_tokens":2,"cache_creation":{"ephemeral_1h_input_tokens":0,"ephemeral_5m_input_tokens":300}}}}"#
        try (main + "\n" + side + "\n").write(to: url, atomically: true, encoding: .utf8)
        let recs = ClaudeDataReader().parse(fileAt: url).records
        XCTAssertEqual(recs.map(\.isSidechain), [false, true])
        XCTAssertEqual(recs.map(\.hourCache), [true, false])
    }
}
