import SwiftUI

extension Color {
    /// Brand coral, matching the app icon.
    static let brand = Color(red: 0.85, green: 0.45, blue: 0.30)
    static let brandTop = Color(red: 0.93, green: 0.59, blue: 0.45)
}

/// A fully custom-drawn switch, independent of AppKit's native `NSSwitch`
/// rendering — which ties its ON-state color to whether the containing window
/// is currently key. The Settings panel is deliberately never key (so opening
/// it doesn't dismiss the menu-bar popover — see `NonKeyPanel`), which made
/// every native toggle render in the muted "inactive window" gray regardless of
/// on/off state. An earlier fix faked `isKeyWindow` to work around that, but it
/// destabilized AppKit's focus bookkeeping and caused Settings to close
/// unexpectedly when a toggle was clicked. Drawing the switch ourselves sidesteps
/// the whole problem: it has no notion of window key state to get wrong.
struct BrandToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            Capsule()
                .fill(configuration.isOn ? Color.brand : Color.secondary.opacity(0.35))
                .frame(width: 34, height: 20)
                .overlay(
                    Circle()
                        .fill(.white)
                        .padding(2)
                        .offset(x: configuration.isOn ? 7 : -7)
                )
                .animation(.easeInOut(duration: 0.15), value: configuration.isOn)
        }
        // Tap anywhere on the row — the label (often multi-line Korean) and the gap
        // between it and the switch, not just the 34pt capsule — toggles it. The
        // gesture lives on the whole HStack so those dead zones aren't dead.
        .contentShape(Rectangle())
        .onTapGesture { configuration.isOn.toggle() }
        // Expose it to VoiceOver as a single labeled switch (the label + the
        // on/off state together), rather than an unlabeled button on the capsule.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(configuration.isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { configuration.isOn.toggle() }
    }
}

/// Tiny ring gauge for the menu-bar label — replaces the idle "sparkle" glyph with
/// an at-a-glance progress read (the worse of session/weekly %) so you don't need
/// to open the popover just to see roughly how much room is left. Reserved for the
/// safe/nominal state; blocked/warning keep their own unambiguous SF Symbols.
struct MenuBarMiniGauge: View {
    let fraction: Double   // 0...1

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 2)
            Circle()
                .trim(from: 0, to: max(0.03, min(1, fraction)))
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 12, height: 12)
    }
}

/// A rounded, subtly-filled panel that groups one section's content.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                // An opaque system surface (white in light mode, dark gray in dark) —
                // not a translucent gray tint: a gray layer over the popover's own
                // translucent gray material read as muddy, gray-on-gray.
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
    }
}

/// Section header: a tinted SF Symbol + uppercase title, plus an optional trailing
/// slot (a timestamp, a basis label, a pill). One shared layout so every card's
/// header lines up the same way — spacing, and trailing text in caption2/tertiary
/// unless the trailing view sets its own color (e.g. a status pill).
struct CardHeader<Trailing: View>: View {
    let icon: String
    let title: String
    @ViewBuilder var trailing: Trailing

    init(icon: String, title: String, @ViewBuilder trailing: () -> Trailing) {
        self.icon = icon
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.caption2.weight(.semibold)).foregroundStyle(Color.brand)
                .accessibilityHidden(true)
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary)
                .kerning(0.4)
            Spacer(minLength: 6)
            trailing
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(icon: String, title: String) {
        self.init(icon: icon, title: title) { EmptyView() }
    }
}

/// Horizontal usage meter with a gradient fill that shifts toward red as it fills.
extension RiskTier {
    var color: Color {
        switch self {
        case .safe:    return .green
        // System orange, not a hand-picked pale gold — that custom tone read
        // as low-contrast "노란색" (as text especially, on a light background)
        // and it duplicated the plain .orange already used elsewhere in this
        // file (ProjectionLine/PaceLine's atRisk case) — one consistent,
        // system-adaptive color for "caution" everywhere now.
        case .caution: return .orange
        case .danger:  return .red
        }
    }
}

struct MeterBar: View {
    let fraction: Double   // 0...1
    /// Fixed fill instead of the risk tiers — for bars that show a SHARE, not a
    /// limit (a model at 100% of usage isn't "danger", it just did all the work).
    var tint: Color? = nil

    /// Green → amber → red by fill level. Shared so the headline % can match the bar.
    static func color(for fraction: Double) -> Color { RiskTier.forFraction(fraction).color }
    private var color: Color { tint ?? Self.color(for: fraction) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.09))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.75), color],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, geo.size.width * fraction))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)   // decorative; the % is shown as text alongside
    }
}

/// One "label … value" row.
struct StatRow: View {
    let label: String
    let value: String
    var secondary: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if let secondary {
                Text(secondary).foregroundStyle(.secondary).font(.callout)
            }
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }
}

/// One-line COMBINED verdict for both windows — "can I stop looking now?" —
/// meant to sit above the rings so the worst-case status reads before anything
/// else on the card. Deliberately coarser than `WorkTimeLine` (which gives the
/// session's exact time budget further down): this only answers green/amber/red
/// for the whole card, built from the SAME `RiskTier` the rings use so the
/// headline can never disagree with what they show.
struct PlanStatusBadge: View {
    let session: WindowRisk?
    let weekly: WindowRisk?
    var caps: [(String, WindowRisk)] = []

    var body: some View {
        let h = PlanStatus.headline(session: session, weekly: weekly, caps: caps)
        let icon: String
        switch h.tier {
        case .safe:    icon = "checkmark.circle.fill"
        case .caution: icon = "exclamationmark.triangle.fill"
        case .danger:  icon = "exclamationmark.octagon.fill"
        }
        return HStack(spacing: 6) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(h.text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(h.tier.color)
    }
}

/// The headline plan-limit visual: a circular gauge with the % in the center, the
/// ring filling green→amber→red, the window name + a compact reset time below.
struct RingGauge: View {
    let title: String        // "세션" / "주간" / "Opus"
    let window: LimitWindow
    let now: Date
    var paceFraction: Double? = nil   // even-usage marker ("on this much by now")
    var size: CGFloat = 66
    var preciseReset: Bool = false    // always show hours+minutes+clock (session); weekly/Opus
                                       // still switch to this automatically once under a day out
    /// The burn-rate projection for this SAME window — lets the ring color
    /// escalate past the raw-% tier when the pace itself is already a warning
    /// (e.g. 49% raw is "green" alone, but not next to an atRisk pace verdict).
    var projection: Projection? = nil
    /// How soon "on track to exhaust" counts as `.danger` rather than
    /// `.caution` — pass a window sized to this ring's own limit window.
    var imminentWindow: TimeInterval = 24 * 3600

    /// Below this much time-to-reset, the countdown alone ("리셋 18h") stops being
    /// enough to tell whether that's tonight or tomorrow afternoon — pair it with
    /// the actual clock time instead, same as `preciseReset` always does.
    static let preciseResetWindow: TimeInterval = 24 * 3600

    /// Grows the ring and its % with the popover's text size ("글씨 크게"), so the
    /// centre number doesn't stay a fixed 17pt while everything around it scales.
    @ScaledMetric(relativeTo: .title3) private var scale: CGFloat = 1
    private var diameter: CGFloat { size * scale }

    private var color: Color {
        RiskTier.combined(fraction: window.fraction, projection: projection, imminentWindow: imminentWindow).color
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.10), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: max(0.012, min(1, window.fraction)))
                    .stroke(LinearGradient(colors: [color.opacity(0.7), color],
                                           startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.5), value: window.fraction)
                // Even-usage marker: where you'd be if pacing linearly to 100% at reset.
                if let pf = paceFraction {
                    Capsule().fill(Color.primary.opacity(0.55))
                        .frame(width: 2.5, height: 10)
                        .frame(width: diameter, height: diameter, alignment: .top)
                        .rotationEffect(.degrees(360 * min(1, max(0, pf))))
                }
                Text("\(Int(window.utilization.rounded()))%")
                    .font(.system(size: 17 * scale, weight: .bold)).monospacedDigit()
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.5), value: window.utilization)
            }
            .frame(width: diameter, height: diameter)
            VStack(spacing: 1) {
                Text(title).font(.caption.weight(.semibold))
                if let reset = window.resetsAt {
                    // Session (preciseReset) always shows the countdown *and* the actual
                    // reset date+time, e.g. "리셋 1h 18m (9/15 15:30)" — the date is
                    // included even here (not just the clock time) so a session that
                    // crosses midnight doesn't read as ambiguous either. Weekly/Opus
                    // stay single-unit ("리셋 4d") until the reset is under a day out,
                    // at which point the same precise date+time becomes worth showing
                    // there too — "리셋 18h" doesn't say whether that's tonight or
                    // tomorrow afternoon. Beyond a day, pair the countdown with just
                    // the calendar date ("리셋 4d (9/15)") — "4일 뒤가 정확히 며칠인지"
                    // shouldn't need mental math either.
                    let showPrecise = preciseReset || reset.timeIntervalSince(now) < Self.preciseResetWindow
                    Text(showPrecise
                         ? "리셋 \(Fmt.mediumCountdown(to: reset, from: now)) (\(Fmt.monthDay(reset)) \(Fmt.clock(reset)))"
                         : "리셋 \(Fmt.shortCountdown(to: reset, from: now)) (\(Fmt.monthDay(reset)))")
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title) 한도 \(Int(window.utilization.rounded()))퍼센트")
    }
}

/// A tagged burn-rate projection caption shown under the gauges ("세션 · 측정 중…" /
/// "주간 · ▲ 0.1%/h · 리셋 때 ~15% · 85% 여유"). Renders nothing when there's no signal.
struct ProjectionLine: View {
    let tag: String
    let window: LimitWindow
    let projection: Projection?
    let now: Date

    var body: some View {
        let s = state
        if !s.text.isEmpty {
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: s.icon).frame(width: 12).accessibilityHidden(true)
                Text("\(tag) · \(s.text)").fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)   // one tier up from the reference lines below it (allowance/resets) —
            .foregroundStyle(s.color)   // this is the pace VERDICT, not just a number to look up
        }
    }

    private func rateText(_ rate: Double) -> String {
        rate >= 10 ? "▲ \(Int(rate.rounded()))%/h" : String(format: "▲ %.1f%%/h", rate)
    }

    var state: (text: String, color: Color, icon: String) {
        if window.utilization >= 100 { return ("지금 막힘", .red, "nosign") }
        guard let p = projection else { return ("", .secondary, "circle") }
        switch p.verdict {
        case .measuring: return ("측정 중…", .secondary, "hourglass")
        case .idle:      return ("사용 없음", .secondary, "pause")
        case .safe:
            if let proj = p.projectedAtReset {
                let pct = Int(proj.rounded())
                if p.endsNearlySpent {
                    return ("\(rateText(p.ratePerHour)) · 리셋까지 거의 다 씀(~\(pct)%)", .green, "checkmark.circle")
                }
                return ("\(rateText(p.ratePerHour)) · 리셋 때 ~\(pct)% · \(max(0, 100 - pct))% 여유", .primary, "gauge.medium")
            }
            return ("측정 중…", .secondary, "hourglass")   // no projection, nothing to promise
        case .atRisk:
            // mediumCountdown (not countdown) so a weekly gap rolls into "3d 23h"
            // instead of a raw, un-rolled-over "95h 21m" — countdown's flat h+m
            // reads fine for the session ring (≤5h) but not at weekly scale.
            let full = p.timeToFull.map { Fmt.mediumCountdown(to: now.addingTimeInterval($0), from: now) } ?? "?"
            let gap = p.blockedBy.map { Fmt.mediumCountdown(to: now.addingTimeInterval($0), from: now) } ?? "?"
            return ("\(rateText(p.ratePerHour)) · \(full) 후 소진 — 리셋보다 \(gap) 빠름", .orange, "exclamationmark.triangle.fill")
        }
    }
}

/// Converts the weekly % into a concrete daily allowance — "how much can I use today?"
/// — shown persistently (not just as a one-shot alert), so a fast start to the week is
/// visible before it burns through days of headroom.
struct WeeklyAllowanceLine: View {
    let budget: DailyAllowance.Verdict
    /// See `WorkTimeLine`.
    var weeklyBinding = false

    /// Less than a day to go: no daily share left to keep to, just what's on the meter.
    private var isLastDay: Bool { budget.daysRemaining < 1 }

    var body: some View {
        let s = state
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: s.icon).frame(width: 12).accessibilityHidden(true)
                Text(s.text).fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption2)
            .foregroundStyle(s.color)
            // "오늘 5%" vs "권장 ~11%" as a bar — how much of today's allowance
            // is left, at a glance, without doing the division in your head.
            if !isLastDay, let used = budget.usedTodayPct, budget.recommendedPctPerDay > 0 {
                todayProgressBar(used: used, recommended: budget.recommendedPctPerDay)
            }
        }
    }

    private func todayProgressBar(used: Double, recommended: Double) -> some View {
        let fraction = used / recommended
        // Same 3 colors as everywhere else (RiskTier), own thresholds (100%/70%
        // of TODAY's recommended pace — a different question from the 60/85%
        // raw-fraction tiers RiskTier.forFraction answers).
        let tier: RiskTier = fraction >= 1 ? .danger : (fraction >= 0.7 ? .caution : .safe)
        let color = tier.color
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.09))
                Capsule().fill(color).frame(width: max(3, geo.size.width * min(1, fraction)))
            }
        }
        .frame(height: 5)
        .padding(.leading, 17)   // align under the text, past the icon column
        .accessibilityHidden(true)   // the same "오늘 X% / 권장 ~Y%" is already in the text above
    }

    /// e.g. " (평일만 따지면 ~56%)" — only present when a weekend in the
    /// remaining window makes the calendar-day number look falsely safe.
    private var workdayNote: String {
        guard let w = budget.recommendedPctPerWorkday else { return "" }
        return " (평일만 따지면 ~\(Int(w.rounded()))%)"
    }

    var state: (text: String, color: Color, icon: String) {
        if isLastDay {
            let hours = budget.daysRemaining * 24
            return ("주간 리셋까지 \(hours > 1 ? "\(Int(hours.rounded()))시간" : "1시간 이내")"
                        + " · 한도 \(Int(budget.recommendedPctPerDay.rounded(.up)))% 남음"
                        + (budget.usedTodayPct.map { " · 오늘 \(Int($0.rounded()))% 사용" } ?? ""),
                    .primary, "calendar.badge.clock")
        }
        let daysText = "\(Int(budget.daysRemaining.rounded()))일"
        let rec = "~\(Int(budget.recommendedPctPerDay.rounded()))%\(workdayNote)"
        guard let used = budget.usedTodayPct else {
            return ("남은 \(daysText) · 하루 권장 \(rec)", .primary, "calendar.badge.clock")
        }
        let usedPct = Int(used.rounded())
        if used >= 3, used >= budget.recommendedPctPerDay * 1.15 {
            return ("남은 \(daysText) · 하루 권장 \(rec) · 오늘 이미 \(usedPct)% — 빠른 편",
                    .orange, "hare.fill")
        }
        // Just the numbers: "여유 있어요" or a green "적정 페이스" would read as an all-clear
        // under a badge saying "한도에 가까워요", or as room in a week that has none to spare.
        if weeklyBinding {
            return ("남은 \(daysText) · 하루 권장 \(rec) · 오늘 \(usedPct)% 사용", .primary, "calendar.badge.clock")
        }
        if budget.recommendedPctPerDay >= 1, used <= budget.recommendedPctPerDay * 0.5 {
            return ("남은 \(daysText) · 하루 권장 \(rec) · 오늘 \(usedPct)% — 여유 있어요",
                    .primary, "tortoise.fill")
        }
        return ("남은 \(daysText) · 하루 권장 \(rec) · 오늘 \(usedPct)% — 적정 페이스",
                .green, "checkmark.circle")
    }
}

/// Plain-language "am I using too fast / just right / relaxed" verdict for a window.
/// Deliberately number-free — "30%/h" doesn't land — using hare/tortoise framing and
/// an action. The block/working-time facts are owned by `WorkTimeLine`; the exact
/// rates live in the hover tooltip for anyone who wants them.
struct PaceLine: View {
    let window: LimitWindow
    let projection: Projection?
    let now: Date
    /// See `WorkTimeLine`.
    var weeklyBinding = false
    var weekMayEndFirst = false

    var body: some View {
        let s = state
        if !s.text.isEmpty {
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: s.icon).frame(width: 12).accessibilityHidden(true)
                Text(s.text).fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)   // one tier up — this is the pace VERDICT, not a reference number
            .foregroundStyle(s.color)
            .help(detail)
        }
    }

    private func rate(_ r: Double) -> String { r >= 10 ? "\(Int(r.rounded()))%/h" : String(format: "%.1f%%/h", r) }

    /// Exact numbers, tucked into the tooltip so the headline can stay number-free.
    private var detail: String {
        guard let rec = Pace.sustainableRate(util: window.utilization,
                                             secondsToReset: window.resetsAt?.timeIntervalSince(now)) else { return "" }
        let measured = projection?.ratePerHour ?? 0
        return "현재 \(rate(measured)) · 권장 ~\(rate(rec))"
    }

    var state: (text: String, color: Color, icon: String) {
        // util ≥ 100, the "you'll block" message and a session or week that may end
        // first belong to WorkTimeLine.
        if window.utilization >= 100 || weekMayEndFirst
            || SessionCoach.sessionMayEndFirst(utilization: window.utilization, projection: projection) {
            return ("", .secondary, "")
        }
        guard let rec = Pace.sustainableRate(util: window.utilization,
                                             secondsToReset: window.resetsAt?.timeIntervalSince(now)) else {
            return ("", .secondary, "")
        }
        let measured = projection?.ratePerHour ?? 0
        // Under a badge saying "한도에 가까워요", room to spare reads as an all-clear. And as
        // all of this is about the session, so does its good pace in a tight week.
        let near = weeklyBinding || RiskTier.forFraction(window.utilization / 100) == .danger
        switch projection?.verdict {
        case .idle:
            return ("지금은 거의 안 쓰는 중" + (near ? "" : " — 리셋까지 여유 있어요"), .primary, "pause")
        case .measuring, .none:
            // Can't judge the pace yet; WorkTimeLine + 추이 차트가 대신 보여줍니다.
            return ("", .secondary, "")
        case .atRisk:
            return ("좀 빠르게 쓰는 중 — 살짝 늦추면 리셋까지 안 막혀요", .orange, "hare.fill")
        case .safe:
            if measured > rec * 1.25 { return ("살짝 빠른 편 — 이대로도 괜찮지만 늦추면 더 여유로워요", .orange, "hare") }
            if measured < rec * 0.6 {
                return ("여유롭게 쓰는 중 — " + (near ? "세션은 이대로면" : "더 써도") + " 리셋 전엔 안 막혀요",
                        .primary, "tortoise")
            }
            if weeklyBinding { return ("세션은 이대로면 리셋 전엔 안 막혀요", .primary, "gauge.medium") }
            return ("딱 좋은 속도로 쓰고 있어요", .green, "checkmark.circle")
        }
    }
}

/// The headline "can I keep working?" line: working-time left + a wall-clock block
/// time when you're on track to hit the cap, plus a one-line directive. The visceral
/// answer to "how much longer can I go before I'm blocked".
struct WorkTimeLine: View {
    let window: LimitWindow
    let projection: Projection?
    let now: Date
    /// Weekly is the binding constraint (`UsageStore.isWeeklyBinding`) — then neither
    /// session headroom nor a session reset is a reason to run heavy work.
    var weeklyBinding = false
    /// The live weekly window — at 100% nothing the session ring says matters.
    var weekly: LimitWindow? = nil
    /// The week could run out before the session does (`UsageStore.weekMayEndFirst`).
    var weekMayEndFirst = false

    var body: some View {
        let s = state
        if !s.text.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: s.icon).font(.footnote).accessibilityHidden(true)
                Text(s.text).fixedSize(horizontal: false, vertical: true)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(s.color)
        }
    }

    private func dur(_ s: TimeInterval) -> String { Fmt.countdown(to: now.addingTimeInterval(s), from: now) }

    var state: (text: String, color: Color, icon: String) {
        let toReset = window.resetsAt?.timeIntervalSince(now)
        if window.utilization >= 100 || (weekly?.utilization ?? 0) >= 100 {
            // Both full → the later reset is the real wait, as in the "blocked" alert and tip.
            let (name, reset) = LimitAlerts.blockingReset(session: window, weekly: weekly)
            let r = reset.map { Fmt.countdown(to: $0, from: now) } ?? "?"
            return (name == "주간" ? "주간 한도에 막힘 · \(r) 후 풀려요" : "지금 막힘 · \(r) 후 새로 채워져요",
                    .red, "nosign")
        }
        // About to refresh anyway — tell them to park big work for the reset.
        if let tr = toReset, tr > 0, tr <= 15 * 60, !weeklyBinding {
            return ("리셋 \(dur(tr)) 전 — 큰 작업은 리셋 직후 돌리세요", .green, "hourglass.bottomhalf.filled")
        }
        guard let b = SessionCoach.workBudget(session: projection, util: window.utilization,
                                              resetsAt: window.resetsAt, now: now) else {
            return ("", .secondary, "")
        }
        if weekMayEndFirst, let w = weekly {
            return ("주간 한도 \(Int((100 - w.utilization).rounded(.up)))% 남음 · 세션 리셋 전에 막힐 수 있어요",
                    .orange, "hourglass.tophalf.filled")
        }
        if b.willBlock {
            let clock = b.blockAt.map { " · \(Fmt.time($0))경 막힘" } ?? ""
            return ("앞으로 ~\(dur(b.workableSeconds)) 더 작업 가능\(clock)", .orange, "hourglass.tophalf.filled")
        }
        if SessionCoach.sessionMayEndFirst(utilization: window.utilization, projection: projection) {
            return ("세션 한도 \(Int((100 - window.utilization).rounded(.up)))% 남음 · 리셋 전에 막힐 수 있어요",
                    .orange, "hourglass.tophalf.filled")
        }
        // Won't block before reset. Flag big leftover headroom as "go faster" room.
        if let left = projection?.headroomAtReset, left >= 25, !weeklyBinding {
            return ("리셋까지 안 막힘 · ~\(dur(b.workableSeconds)) 여유 — 미룬 큰 작업 지금 돌리세요",
                    .green, "checkmark.circle")
        }
        return ("리셋까지 ~\(dur(b.workableSeconds)) 더 작업 가능 (안 막힘)", .primary, "clock")
    }
}

/// The next few session-window reset times (assuming continuous use), so you can plan around the
/// day's rhythm ("리셋 직후에 큰 작업을 걸어두자") instead of only reacting once
/// the current window is nearly up. Quiet by design — a plain info line, not
/// an alert.
struct UpcomingResetsLine: View {
    let resets: [Date]

    var body: some View {
        if resets.count >= 2 {
            // No icon — it's plain info, not a status — but indented to line up with
            // the status-iconed pace lines around it (12pt icon + 5pt gap).
            // A 5h window restarts at the first message AFTER a reset, so the later
            // times hold only if you keep working straight through — say so, and
            // mark times that fall past midnight instead of calling them "오늘".
            Text("계속 쓰면 리셋 · " + resets.map { d in
                (Calendar.current.isDateInToday(d) ? "" : "내일 ") + Fmt.clock(d)
            }.joined(separator: " · "))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 17)
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Trims a raw (session or weekly) utilization series to the CURRENT window only:
/// drops everything up to and including the most recent reset (a downward jump), so
/// a prior window's curve isn't shown alongside the current one.
private func trimToCurrentWindow(_ all: [(t: Date, v: Double)]) -> [(t: Date, v: Double)] {
    guard all.count >= 2 else { return all }
    for i in stride(from: all.count - 1, to: 0, by: -1)
    where all[i].1 + Projection.resetDrop < all[i - 1].1 {
        return Array(all[i...])
    }
    return all
}

/// Usage trend visualization shared by the session and weekly views: actual usage
/// line + gradient fill + a dashed "even-pace" guide (where you'd sit pacing linearly
/// to 100% at the reset) + a head dot at the latest reading. Lets you eyeball how fast
/// you're burning vs. the steady rate, at any window size.
struct UsageTrendChart: View {
    let pts: [(t: Date, v: Double)]     // already trimmed to the current window, oldest→newest
    let now: Date
    let secondsToReset: TimeInterval?
    let windowSeconds: TimeInterval
    var height: CGFloat = 46
    /// "세션" / "주간" — the two charts are stacked, so each footer names its window
    /// instead of leaving you to infer it from the time span.
    var label: String = ""
    /// Only one of the stacked charts needs the guide-line legend.
    var showsLegend = true

    /// Pointer x inside the plot while hovering — drives the "M/d HH:mm · N%" readout.
    @State private var hoverX: CGFloat?

    /// %-value of the even-pace guide at a given time: linear from window-start (0%)
    /// to reset (100%). nil when the reset time is unknown.
    private func paceValue(at t: Date) -> Double? {
        guard let s = secondsToReset else { return nil }
        let reset = now.addingTimeInterval(s)
        return min(100, max(0, (windowSeconds - reset.timeIntervalSince(t)) / windowSeconds * 100))
    }

    private func niceTop(_ v: Double) -> Double {
        for c in [25.0, 50, 75, 100] where v <= c { return c }
        return 100
    }

    var body: some View {
        if pts.count >= 2, let first = pts.first {
            let last = pts[pts.count - 1]
            let tMin = first.t
            let tMax = max(now, last.t)
            let span = max(1, tMax.timeIntervalSince(tMin))
            let paceNow = paceValue(at: tMax)
            let top = niceTop(max(pts.map(\.v).max() ?? 0, paceNow ?? 0, 8) * 1.1)
            let color = MeterBar.color(for: last.v / 100)

            VStack(alignment: .leading, spacing: 3) {
                Canvas { ctx, size in
                    let w = size.width, h = size.height
                    func px(_ t: Date) -> CGFloat { CGFloat(t.timeIntervalSince(tMin) / span) * w }
                    func py(_ v: Double) -> CGFloat { h - CGFloat(min(v, top) / top) * h }

                    // Even-pace guide (dashed): the steady line that lands at 100% on reset.
                    if let pNow = paceNow, let pMin = paceValue(at: tMin) {
                        var guide = Path()
                        guide.move(to: CGPoint(x: px(tMin), y: py(pMin)))
                        guide.addLine(to: CGPoint(x: px(tMax), y: py(pNow)))
                        ctx.stroke(guide, with: .color(.primary.opacity(0.35)),
                                   style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    // Area under the actual usage curve.
                    var area = Path()
                    area.move(to: CGPoint(x: px(pts[0].t), y: h))
                    for pt in pts { area.addLine(to: CGPoint(x: px(pt.t), y: py(pt.v))) }
                    area.addLine(to: CGPoint(x: px(last.t), y: h))
                    area.closeSubpath()
                    ctx.fill(area, with: .linearGradient(
                        Gradient(colors: [color.opacity(0.28), color.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
                    // Actual usage line.
                    var line = Path()
                    line.move(to: CGPoint(x: px(pts[0].t), y: py(pts[0].v)))
                    for pt in pts.dropFirst() { line.addLine(to: CGPoint(x: px(pt.t), y: py(pt.v))) }
                    ctx.stroke(line, with: .color(color),
                               style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    // Head dot at the latest reading.
                    let dot = CGRect(x: px(last.t) - 2.5, y: py(last.v) - 2.5, width: 5, height: 5)
                    ctx.fill(Path(ellipseIn: dot), with: .color(color))
                }
                .frame(height: height)
                .overlay {
                    // Hover readout: snap to the nearest recorded sample, mark it, and
                    // label its time + utilization.
                    GeometryReader { geo in
                        if let hx = hoverX {
                            let w = geo.size.width, h = geo.size.height
                            let target = tMin.addingTimeInterval(Double(min(max(hx, 0), w) / w) * span)
                            if let p = pts.min(by: { abs($0.t.timeIntervalSince(target)) < abs($1.t.timeIntervalSince(target)) }) {
                                let x = CGFloat(p.t.timeIntervalSince(tMin) / span) * w
                                let y = h - CGFloat(min(p.v, top) / top) * h
                                Rectangle().fill(Color.primary.opacity(0.25))
                                    .frame(width: 1, height: h)
                                    .position(x: x, y: h / 2)
                                Circle().fill(color).frame(width: 6, height: 6)
                                    .overlay(Circle().strokeBorder(Color(nsColor: .controlBackgroundColor), lineWidth: 1))
                                    .position(x: x, y: y)
                                Text("\(Fmt.monthDay(p.t)) \(Fmt.clock(p.t)) · \(Int(p.v.rounded()))%")
                                    .font(.caption2.weight(.semibold)).monospacedDigit()
                                    .padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .fixedSize()
                                    // keep the label inside the plot horizontally, above the point
                                    .position(x: min(max(x, 56), w - 56), y: max(7, y - 13))
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc): hoverX = loc.x
                    case .ended: hoverX = nil
                    }
                }
                .accessibilityHidden(true)

                HStack(spacing: 5) {
                    if !label.isEmpty {
                        Text(label).fontWeight(.semibold).foregroundStyle(.primary)
                        Text("·")
                    }
                    Text("최근 \(Fmt.mediumCountdown(to: tMax, from: tMin))")
                    Text("·")
                    Text("\(Int(first.v.rounded()))% → \(Int(last.v.rounded()))%").monospacedDigit()
                    if paceNow != nil, showsLegend {
                        Spacer(minLength: 4)
                        HStack(spacing: 3) {
                            Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 8, height: 1)
                            Text("균등 소진 기준선")
                        }
                    }
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// In-session usage trend: session utilization (%) over the last few hours. Needs
/// ≥2 samples; shows a "measuring" hint otherwise.
struct SessionTrendChart: View {
    let samples: [UsageSample]          // session != nil; sorted oldest→newest
    let now: Date
    let secondsToReset: TimeInterval?
    var windowSeconds: TimeInterval = 5 * 3600
    var height: CGFloat = 46

    private var pts: [(t: Date, v: Double)] {
        trimToCurrentWindow(samples.compactMap { s in s.session.map { (t: s.at, v: $0) } })
    }

    var body: some View {
        let pts = self.pts
        if pts.count >= 2 {
            UsageTrendChart(pts: pts, now: now, secondsToReset: secondsToReset,
                            windowSeconds: windowSeconds, height: height, label: "세션")
        } else {
            Text("세션 추이 측정 중… (몇 분 더 쌓이면 표시)")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Within-week usage trend: weekly utilization (%) since the last reset, sourced from
/// the coarser, longer-retention `WeeklyHistory` (session's `UsageHistory` only keeps
/// a few hours). Needs ≥2 samples; shows a "measuring" hint otherwise.
struct WeeklyTrendChart: View {
    let samples: [UsageSample]          // weekly != nil; sorted oldest→newest
    let now: Date
    let secondsToReset: TimeInterval?
    var windowSeconds: TimeInterval = 7 * 24 * 3600
    var height: CGFloat = 46
    /// A mid-week rescale, found on the untrimmed history by the caller.
    var rescale: (at: Date, from: Double, to: Double)? = nil

    private var pts: [(t: Date, v: Double)] {
        trimToCurrentWindow(samples.compactMap { s in s.weekly.map { (t: s.at, v: $0) } })
    }

    var body: some View {
        let pts = self.pts
        if pts.count >= 2 {
            UsageTrendChart(pts: pts, now: now, secondsToReset: secondsToReset,
                            windowSeconds: windowSeconds, height: height, label: "주간", showsLegend: false)
            // The trim starts the line at the rescale, so without this the week
            // looks like it began there.
            if let r = rescale {
                Text("\(Fmt.shortDate(r.at)) \(Fmt.time(r.at))에 플랜이 이번 주 사용률을 다시 계산했어요(\(Int(r.from.rounded()))% → \(Int(r.to.rounded()))%). 그래프는 그 뒤부터예요.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text("주간 추이 측정 중… (데이터가 더 쌓이면 표시)")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Today's sessions at a glance — one bar per COMPLETED session (peak
/// utilization, same green/amber/red coloring as everywhere else), plus a
/// hollow dashed bar for the still-in-progress one. Makes a feast/famine
/// rhythm ("막힐 뻔한 세션 다음에 거의 안 쓴 세션") visible in one glance instead
/// of only readable from the advice text. Silent when there's nothing to
/// compare yet (fewer than 2 bars total).
struct TodaySessionsBar: View {
    let recaps: [SessionCoach.Recap]        // oldest → newest, completed sessions only
    let liveUtilization: Double?            // the in-progress session's %, if any
    var height: CGFloat = 28

    /// Single source of truth for both the rendered bars and the accessibility
    /// summary below — one shared traversal so the two can't drift apart (a bar
    /// changed here without updating a second, separate label-building pass).
    private var items: [(pct: Double, hollow: Bool)] {
        recaps.map { ($0.peak, false) } + (liveUtilization.map { [($0, true)] } ?? [])
    }

    var body: some View {
        let items = self.items
        if items.count >= 2 {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        bar(pct: item.pct, hollow: item.hollow)
                    }
                }
                .frame(height: height, alignment: .bottom)
                // "최근" not "오늘" — this covers UsageHistory's ~12h retention,
                // which can span into the previous calendar day late at night.
                Text("최근 세션 \(items.count)개 · 진행 중인 세션은 점선")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            // NOT purely decorative — unlike the advice text (which only ever
            // compares the last two sessions), this is the only place the
            // FULL session-by-session peak history is exposed, so hiding it
            // entirely would leave VoiceOver users with strictly less
            // information than sighted ones. Collapse it into one label instead.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary(items))
        }
    }

    private func accessibilitySummary(_ items: [(pct: Double, hollow: Bool)]) -> String {
        let parts = items.map { $0.hollow ? "진행 중 \(Int($0.pct.rounded()))%" : "\(Int($0.pct.rounded()))%" }
        return "최근 세션 \(items.count)개, 시간순으로 최고 사용률 \(parts.joined(separator: ", "))"
    }

    @ViewBuilder
    private func bar(pct: Double, hollow: Bool) -> some View {
        let clamped = min(100, max(0, pct))
        let color = MeterBar.color(for: clamped / 100)
        RoundedRectangle(cornerRadius: 2)
            .fill(color.opacity(hollow ? 0.12 : 0.85))
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(color, style: StrokeStyle(lineWidth: 1, dash: hollow ? [2, 2] : []))
            )
            .overlay(alignment: .top) {
                // The dashed outline alone reads as "different", not "still
                // moving right now" — a pulse makes the live bar legible even
                // without matching it back to the legend text below.
                if hollow { PulsingLiveDot(color: color).frame(width: 5, height: 5).offset(y: -4) }
            }
            .frame(width: 10, height: max(2, height * clamped / 100))
    }
}

/// A small dot that pulses outward and fades — marks the live/in-progress bar
/// in `TodaySessionsBar` as "actively climbing right now", not just "styled
/// differently". A Core Animation layer, so the window server runs it: as a SwiftUI
/// `repeatForever` it re-rendered the popover every frame (~25% CPU), even closed.
private struct PulsingLiveDot: NSViewRepresentable {
    let color: Color

    func makeNSView(context: Context) -> DotView { DotView(frame: .zero) }
    func updateNSView(_ view: DotView, context: Context) { view.color = NSColor(color) }

    final class DotView: NSView {
        var color = NSColor.clear { didSet { needsDisplay = true } }
        private let dot = CALayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            dot.frame = CGRect(x: 0, y: 0, width: 5, height: 5)
            dot.cornerRadius = 2.5
            wantsLayer = true
            layer?.addSublayer(dot)
        }
        required init?(coder: NSCoder) { fatalError("not used") }

        override var wantsUpdateLayer: Bool { true }
        /// Also called when light/dark changes, with that appearance current.
        override func updateLayer() { dot.backgroundColor = color.cgColor }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, dot.animation(forKey: "pulse") == nil else { return }
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 1
            grow.toValue = 1.8
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.9
            fade.toValue = 0
            let pulse = CAAnimationGroup()
            pulse.animations = [grow, fade]
            pulse.duration = 1.1
            pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
            pulse.repeatCount = .infinity
            pulse.isRemovedOnCompletion = false
            dot.add(pulse, forKey: "pulse")
        }
    }
}

/// One row of the per-model burn comparison: share bar + tokens/turn + cost +
/// burn multiplier, with optional "turns left if only this model".
struct ModelBurnRowView: View {
    let row: ModelBurnRow
    let basis: BurnBasis

    /// Compact percent: "5%", "0.4%", "0.07%" — keeps small per-turn shares legible.
    static func pct(_ v: Double) -> String {
        let s = v >= 1 ? String(format: "%.0f", v)
              : v >= 0.1 ? String(format: "%.1f", v)
              : String(format: "%.2f", v)
        return s + "%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(row.model).font(.callout.weight(.medium))
                if let tier = ModelTier.of(row.model) {
                    Text(tier.short).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(format: "%.1f×", row.burnMultiplier))
                    .font(.caption).monospacedDigit()
                    .foregroundStyle(row.burnMultiplier >= 2 ? .orange : .secondary)
                    .help("사용한 모델 중 최저 대비 턴당 \(basis.shortLabel)")
                Text("\(Int((row.shareFraction * 100).rounded()))%")
                    .font(.callout.weight(.semibold)).monospacedDigit()
                    .frame(width: 38, alignment: .trailing)
            }
            MeterBar(fraction: row.shareFraction, tint: Color.brand)   // a share, not a risk — brand, not a status color
            HStack(spacing: 5) {
                Text(basis.formatPerTurn(row.perTurnWeight))
                if basis != .cost {
                    Text("·")
                    Text("~\(Fmt.usd(row.cost))")
                }
                if let share = row.limitSharePerTurn {
                    Text("·")
                    Text("한도 \(Self.pct(share))/턴")
                        .foregroundStyle(row.burnMultiplier >= 2 ? .orange : .secondary)
                }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .help(ModelTier.of(row.model)?.blurb ?? "")
        .accessibilityElement(children: .combine)
    }
}

