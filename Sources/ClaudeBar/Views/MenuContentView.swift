import SwiftUI
import AppKit

/// Resizes the hosting MenuBarExtra panel to `height`, keeping its TOP edge pinned
/// under the menu bar (AppKit frames grow from the bottom-left, so a plain resize
/// would slide the whole popover up/down).
private struct PanelHeightSync: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let target = height
        DispatchQueue.main.async {   // after this layout pass — `window` may not be attached yet
            guard target > 0, let w = view.window, let content = w.contentView else { return }
            let chrome = w.frame.height - content.frame.height
            let newHeight = target + chrome
            guard abs(w.frame.height - newHeight) > 1 else { return }   // also stops any resize ping-pong
            var f = w.frame
            f.origin.y += f.height - newHeight
            f.size.height = newHeight
            w.setFrame(f, display: true)
        }
    }
}

/// Follows the popover's window to tell when it opens and closes. SwiftUI doesn't: on
/// macOS 27 closing only hides the panel, so `onDisappear` never came (nor `onAppear`
/// on the next opening), and the app kept working as if the popover were open.
private struct PopoverWatcher: NSViewRepresentable {
    let changed: (_ open: Bool) -> Void

    func makeNSView(context: Context) -> WatcherView { WatcherView() }
    func updateNSView(_ view: WatcherView, context: Context) { view.changed = changed }

    final class WatcherView: NSView {
        var changed: ((Bool) -> Void)?
        private var visibility: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            visibility = window?.observe(\.isVisible) { [weak self] _, _ in
                Task { @MainActor in self?.check() }
            }
            // A second cue, only ever to look again: on its own it can come late or not at all.
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(check),
                                                       name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            check()
        }

        /// Looks a moment later: the panel blinks (shown, hidden, shown) as it opens.
        @objc private func check() {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100))
                changed?(window?.isVisible == true)
            }
        }
    }
}

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The popover shown when the menu-bar icon is clicked.
struct MenuContentView: View {
    @ObservedObject var store: UsageStore
    @State private var contentHeight: CGFloat = 0
    @State private var dropTarget: PanelSection?

    private var snap: UsageSnapshot { store.snapshot }

    /// Cap the scroll area to the screen (minus header/footer/menu-bar/margins) so
    /// the pinned footer always fits, adapting to small displays.
    private var maxScroll: CGFloat {
        let usable = NSScreen.main?.visibleFrame.height ?? 800
        return max(280, usable - 180)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            // Cards scroll; the footer stays pinned so Settings/Quit are always
            // reachable no matter how tall the content gets.
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !store.hasSeenOnboarding { Card { onboardingSection } }
                    if hasAnyData {
                        ForEach(store.orderedSections) { section in
                            if store.isVisible(section) { reorderableCard(section) }
                        }
                    } else {
                        Card { emptyStateSection }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
                .background(GeometryReader { g in
                    Color.clear.preference(key: ContentHeightKey.self, value: g.size.height)
                })
            }
            .frame(height: contentHeight == 0 ? maxScroll : min(contentHeight, maxScroll))
            .scrollBounceBehavior(.basedOnSize)
            .onPreferenceChange(ContentHeightKey.self) { contentHeight = $0 }

            Divider()
            footer
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
        }
        // Already-rendered text doesn't re-resolve its font when `dynamicTypeSize`
        // changes at runtime here — "글씨 크게" only took effect after closing and
        // reopening the popover. A new identity on toggle rebuilds the tree with
        // the new size, exactly like a reopen, while Settings stays open beside it.
        .id(store.largeText)
        .frame(width: 350)
        // MenuBarExtra(.window) sizes its panel to the FIRST layout pass and never
        // shrinks it afterwards — that first pass uses `maxScroll` (contentHeight is
        // still 0), so the panel stayed nearly screen-tall with the real content
        // centered in it: big empty bands above the header and below the footer.
        // Same after collapsing "간단히 보기". Track the content's real height and
        // resize the panel to it.
        .background(GeometryReader { g in PanelHeightSync(height: g.size.height) })
        .tint(Color.brand)
        // Bump all text-style fonts up for readability — one step by default, two
        // (an accessibility size) when "글씨 크게" is on in Settings. Crisp at 100%
        // regardless, but a narrow 350pt popover packed with cards gets very tall,
        // and the smallest body text can read as tiny once screenshotted/shrunk.
        .dynamicTypeSize(store.largeText ? .accessibility1 : .xLarge)
        .preferredColorScheme(store.appearance.colorScheme)   // System / Light / Dark
        .background(PopoverWatcher { open in
            store.setPopoverVisible(open)
            if !open { SettingsOpener.close() }   // dismiss Settings together with the popover
        })
    }

    // MARK: Header / footer

    private var header: some View {
        HStack(spacing: 9) {
            // The real app icon (not a redrawn stand-in) — stays in sync automatically
            // whenever AppIcon.icns changes.
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityHidden(true)
            Text("CBar").font(.headline)
            Spacer()
            Button { store.toggleSnooze() } label: {
                Image(systemName: store.isSnoozed ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .background(store.isSnoozed ? Color.brand.opacity(0.18) : Color.primary.opacity(0.06), in: Circle())
                    .foregroundStyle(store.isSnoozed ? Color.brand : Color.primary)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(snoozeHelp)
            .accessibilityLabel(store.isSnoozed ? "조용히 모드 해제" : "2시간 조용히")
            Button { store.refresh(force: true) } label: {
                // A native spinner while refreshing, not a repeatForever rotationEffect:
                // that animation doesn't reliably stop when isRefreshing flips back,
                // and could leave the glyph stuck invisible in an empty circle.
                Group {
                    if store.isRefreshing {
                        ProgressView().controlSize(.small).scaleEffect(0.7)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .frame(width: 24, height: 24)
                .background(Color.primary.opacity(0.06), in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("새로고침")
            .accessibilityLabel("새로고침")
        }
    }

    private var snoozeHelp: String {
        guard store.isSnoozed, let until = store.snoozeUntil else { return "지금부터 2시간 조용히 — 알림만 끄고, 상태 표시는 그대로예요" }
        return "조용히 중 · \(Fmt.countdown(to: until, from: Date())) 남음 · 탭하면 해제"
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("업데이트 \(Fmt.time(snap.generatedAt))")
                .font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Button { SettingsOpener.open() } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
            .help("설정")
            .accessibilityLabel("설정")
            Button { NSApplication.shared.terminate(nil) } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
            .help("종료")
            .accessibilityLabel("종료")
        }
        .padding(.horizontal, 2)
    }

    private var hasAnyData: Bool {
        snap.windowTokens.total > 0 || snap.todayRequests > 0
            || !snap.dailyCostHistory.isEmpty || (store.limits?.hasData ?? false)
    }

    // MARK: Sections (Card supplies the surrounding VStack + spacing)

    /// A card wrapped for inline drag-and-drop reordering, right on the popover —
    /// drag a card onto another to drop it above (a coral line marks the spot). The
    /// same `moveSection(_:before:)` powers Settings; cards have no inner buttons so
    /// the whole card is a safe drag handle.
    @ViewBuilder private func reorderableCard(_ section: PanelSection) -> some View {
        card(for: section)
            .overlay(alignment: .top) {
                if dropTarget == section {
                    Capsule().fill(Color.brand).frame(height: 3)
                        .padding(.horizontal, 10).offset(y: -6)
                }
            }
            .draggable(section.rawValue) {
                Label(section.label, systemImage: "line.3.horizontal").padding(6)
            }
            .dropDestination(for: String.self) { items, _ in
                dropTarget = nil
                guard let raw = items.first, let moved = PanelSection(rawValue: raw) else { return false }
                store.moveSection(moved, before: section)
                return true
            } isTargeted: { hovering in
                dropTarget = hovering ? section : (dropTarget == section ? nil : dropTarget)
            }
    }

    @ViewBuilder private func card(for section: PanelSection) -> some View {
        switch section {
        case .advice:
            let tips = store.enableLiveLimits ? store.adviceTips : []
            if !tips.isEmpty { Card { adviceSection(tips) } }
        case .limits:
            if store.enableLiveLimits {
                Card { limitsSection }
            } else {
                // Turning live limits off used to make this card (and 조언/효율)
                // vanish with no explanation — easy to mistake for a bug weeks later.
                Card {
                    CardHeader(icon: "gauge.with.dots.needle.67percent", title: "플랜 한도")
                    Text("실시간 한도가 꺼져 있어요 — 세션·주간 사용률, 조언, 효율 카드는 켜야 보여요.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("설정에서 켜기") { SettingsOpener.open() }
                        .controlSize(.small)
                }
            }
        case .efficiency:
            if store.hasEfficiencyData { Card { efficiencySection } }
        case .recent:
            // Gate on real local data: with only live-limit data (this Mac has no
            // Claude Code logs), an unconditional card just shows "~$0.00 / 0 토큰".
            if snap.windowTokens.total > 0 { Card { windowSection } }
        case .perModel:
            if !store.modelBurnRows.isEmpty { Card { perModelSection } }
        case .modelGuide:
            if !snap.windowByModel.isEmpty { Card { modelGuideSection } }
        case .sessions:
            if !snap.recentSessions.isEmpty { Card { sessionsSection } }
        case .today:
            // Same as .recent — don't show an all-zero card when there's no local
            // activity today (e.g. live limits on, but nothing run on this Mac yet).
            if snap.todayRequests > 0 { Card { todaySection } }
        case .weeklyReview:
            if let r = snap.weeklyReview { Card { weeklyReviewSection(r) } }
        case .goals:
            if store.topTierShareTarget > 0, !snap.weeklyTopTierShares.isEmpty { Card { goalsSection } }
        case .notificationLog:
            if !store.recentNotifications.isEmpty { Card { notificationLogSection } }
        }
    }

    @ViewBuilder private var notificationLogSection: some View {
        CardHeader(icon: "bell", title: "최근 알림")
        VStack(alignment: .leading, spacing: 6) {
            // Key by array position, NOT by NotificationLogEntry.id: that id is the
            // notification identifier ("risk-session" etc.), reused on every firing,
            // so it's not unique across log rows. A ForEach keyed on it collides and
            // renders entries duplicated / out of order. The list is already deduped
            // and sorted, so positional identity is stable and unique here.
            ForEach(Array(store.recentNotifications.prefix(5).enumerated()), id: \.offset) { _, n in
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(n.title).font(.caption.weight(.medium))
                        Spacer()
                        Text(Fmt.age(n.at, from: snap.generatedAt))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(n.body).font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var onboardingSection: some View {
        CardHeader(icon: "hand.wave", title: "CBar 사용법")
        VStack(alignment: .leading, spacing: 6) {
            Text("메뉴바 아이콘 색이 초록 → 주황 → 빨강 순으로 한도 여유를 알려줘요. 클릭하면 이 화면이 열려요.")
            Text("‘플랜 한도’는 계정 전체 기준 실제 세션(5시간)·주간(7일) 사용률이에요 — 다른 기기에서 쓴 것도 포함돼요.")
            Text("그 외 카드(효율·최근 5시간·오늘 등)는 이 Mac에 저장된 Claude Code 로그만 봐요 — 다른 기기 사용량은 안 잡혀요.")
            Text("표시할 카드·순서·알림은 설정(⚙︎)에서 조절할 수 있고, 뭔가 안 맞으면 설정 → 진단에서 원인을 볼 수 있어요.")
        }
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        Button("확인했어요") { store.hasSeenOnboarding = true }
            .buttonStyle(.borderedProminent).tint(Color.brand)
            .controlSize(.small)
    }

    @ViewBuilder private var emptyStateSection: some View {
        CardHeader(icon: "tray", title: "데이터 없음")
        Text("아직 표시할 사용 데이터가 없어요.\nClaude Code로 작업하면 여기에 사용량·비용·한도가 나타납니다.")
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if store.enableLiveLimits, store.limits == nil {
            Text("실시간 한도 불러오는 중…").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func adviceSection(_ tips: [AdviceTip]) -> some View {
        CardHeader(icon: "lightbulb", title: "조언")
        VStack(alignment: .leading, spacing: 7) {
            ForEach(tips) { tip in
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: tip.icon)
                        .font(.caption).foregroundStyle(adviceColor(tip.level))
                        .frame(width: 14)
                        .accessibilityHidden(true)
                    Text(tip.text)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func adviceColor(_ level: AdviceTip.Level) -> Color {
        switch level {
        case .good:     return .green
        case .info:     return .secondary   // informational, not a status — coral read as a warning
        case .warn:     return .orange
        case .critical: return .red
        }
    }

    @ViewBuilder private var limitsSection: some View {
        CardHeader(icon: "gauge.with.dots.needle.67percent", title: "플랜 한도") {
            if let l = store.limits, l.hasData {
                Text("\(Fmt.age(l.fetchedAt, from: snap.generatedAt)) 갱신")
                    .help("이 수치가 마지막으로 갱신된 시점")
                if l.stale {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                        .help("캐시된 값 표시 중 — 마지막 새로고침 실패\n\(l.error ?? "원인 미상")")
                        .accessibilityLabel("캐시된 값 — 마지막 새로고침 실패")
                }
            }
        }
        if let l = store.limits, l.hasData {
            // Live windows only (reset boundary not yet passed) — the menu bar
            // already hides expired readings; rendering them here as "지금 막힘"
            // would contradict the bar's "—" with the same stale data.
            let session = store.liveSession
            let weekly = store.liveWeekly
            let caps = store.scopedCapStatus
            PlanStatusBadge(session: store.sessionRisk, weekly: store.weeklyRisk,
                            caps: caps.filter(\.bindsFirst).map { ("\($0.cap.model) 전용", $0.risk) })
                .padding(.top, 2)
            HStack(alignment: .top, spacing: 10) {
                if let w = session {
                    RingGauge(title: "세션", window: w, now: snap.generatedAt,
                              paceFraction: Pace.elapsedFraction(windowSeconds: 5 * 3600,
                                                                 secondsToReset: w.resetsAt?.timeIntervalSince(snap.generatedAt)),
                              preciseReset: true,
                              projection: store.sessionProjection, imminentWindow: 3600)
                }
                if let w = weekly {
                    RingGauge(title: "주간", window: w, now: snap.generatedAt,
                              paceFraction: Pace.elapsedFraction(windowSeconds: 7 * 24 * 3600,
                                                                 secondsToReset: w.resetsAt?.timeIntervalSince(snap.generatedAt)),
                              projection: store.weeklyProjection, imminentWindow: 24 * 3600)
                }
                // Per-model weekly caps (Fable on Max/Ultra): % of that model's own
                // allowance, on the same weekly clock as the all-model ring.
                ForEach(caps) { c in
                    RingGauge(title: c.cap.model, window: c.cap.window, now: snap.generatedAt,
                              paceFraction: Pace.elapsedFraction(windowSeconds: 7 * 24 * 3600,
                                                                 secondsToReset: c.cap.window.resetsAt?.timeIntervalSince(snap.generatedAt)),
                              projection: c.bindsFirst ? c.projection : nil, imminentWindow: 24 * 3600)
                }
            }
            .padding(.top, 2)
            if session == nil, weekly == nil {
                Text("한도 리셋 직후 — 새 수치 불러오는 중…")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // Hero: the one-glance "can I keep working?" answer. Collapsed view
            // stops here — badge + rings + this line is enough to answer "am I
            // fine?" without reading the pace/reset/chart detail below.
            if let w = session {
                WorkTimeLine(window: w, projection: store.sessionProjection, now: snap.generatedAt,
                             weeklyBinding: store.isWeeklyBinding,
                             weekly: weekly, weekMayEndFirst: store.weekMayEndFirst)
                    .padding(.top, 4)
            }

            Button {
                withAnimation(.easeInOut(duration: 0.18)) { store.showLimitDetails.toggle() }
            } label: {
                HStack(spacing: 3) {
                    Text(store.showLimitDetails ? "간단히 보기" : "자세히 보기")
                    Image(systemName: store.showLimitDetails ? "chevron.up" : "chevron.down")
                }
            }
            .buttonStyle(.plain)
            .font(.caption2).foregroundStyle(.secondary)
            .padding(.top, 4)

            if store.showLimitDetails {
                // Session group — pace + full reset schedule. Grouped together
                // (instead of interleaved with the weekly lines below) so this
                // reads as one "about the 세션 ring" block, not a wall of text.
                VStack(alignment: .leading, spacing: 3) {
                    if let w = session {
                        PaceLine(window: w, projection: store.sessionProjection, now: snap.generatedAt,
                                 weeklyBinding: store.isWeeklyBinding, weekMayEndFirst: store.weekMayEndFirst)
                    }
                    UpcomingResetsLine(resets: store.upcomingResets)
                }
                .padding(.top, 3)

                // Weekly group — pace + today's allowance.
                if let w = weekly {
                    VStack(alignment: .leading, spacing: 3) {
                        ProjectionLine(tag: "주간", window: w, projection: store.weeklyProjection, now: snap.generatedAt)
                        if let budget = store.weeklyAllowance {
                            WeeklyAllowanceLine(budget: budget, weeklyBinding: store.isWeeklyBinding)
                        }
                        // A cap that runs out first gets its own pace verdict.
                        ForEach(caps.filter(\.bindsFirst)) { c in
                            ProjectionLine(tag: "\(c.cap.model) 전용", window: c.cap.window,
                                           projection: c.projection, now: snap.generatedAt)
                        }
                        ForEach(store.liveScopedWeekly) { s in
                            if let a = s.allowancePctOfWeekly {
                                let used = s.usedPctOfWeekly.map { "(주간의 \(Int($0.rounded()))%)" } ?? ""
                                Text("\(s.model) 전용 한도: 주간 한도의 \(Int(a.rounded()))%까지 · 그중 \(Int(s.window.utilization.rounded()))% 사용\(used)")
                                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                                    .fixedSize(horizontal: false, vertical: true)
                                    .help("\(s.model) 사용량은 이 전용 한도와 주간 전체 한도에서 함께 빠져요. 둘 중 하나가 차면 \(s.model) 모델은 멈추고, 다른 모델은 주간 전체 한도 안에서 계속 쓸 수 있어요.")
                            }
                        }
                    }
                    .padding(.top, 6)
                }

                // Both charts shown at once, not tab-switched — tried the tab
                // and it just added a click for no real benefit; they're short
                // enough to both fit.
                if let w = session {
                    SessionTrendChart(samples: store.sessionTrend, now: snap.generatedAt,
                                      secondsToReset: w.resetsAt?.timeIntervalSince(snap.generatedAt))
                        .padding(.top, 6)
                }
                if let w = weekly {
                    WeeklyTrendChart(samples: store.weeklyTrend, now: snap.generatedAt,
                                     secondsToReset: w.resetsAt?.timeIntervalSince(snap.generatedAt),
                                     rescale: store.weeklyRescale)
                        .padding(.top, 4)
                }

                TodaySessionsBar(recaps: store.sessionRecapsToday, liveUtilization: session?.utilization)
                    .padding(.top, 4)
            }
        } else {
            Text(store.limits?.error ?? "한도 불러오는 중…")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // Folds the re-read share into the SAME sentence as the /compact action (when
    // it's the dominant driver), so the number always comes with a "so what" —
    // a bare "재읽기 95%" stat doesn't tell you what to do about it.
    private func heavyContextActionText(_ ce: CacheEfficiency.Verdict?) -> String {
        let base = "/compact 하거나 새 대화로 시작하면 같은 한도로 더 오래 가요."
        guard let ce, ce.cacheReadShare >= CacheEfficiency.heavyReuseThreshold else { return base }
        return "한도 소모의 \(Int((ce.cacheReadShare * 100).rounded()))%가 과거 대화 재읽기예요 — " + base
    }

    private func efficiencyColor(_ v: SessionCoach.EfficiencyVerdict) -> Color {
        switch v {
        case .optimal:    return .green
        case .underusing: return .secondary
        case .overpacing: return .orange
        case .fair, .idle, .measuring: return .secondary
        }
    }

    /// Prompt-cache countdown for the current conversation — resuming before it
    /// lapses only re-reads the context; after, the whole thing is written again.
    @ViewBuilder private var cacheExpiryLine: some View {
        if let c = store.cacheExpiry {
            let now = snap.generatedAt
            if !c.expired(at: now) {
                Text("캐시 유지 \(Fmt.countdown(to: c.expiresAt, from: now)) 남음 — 그 안에 이어가면 다시 읽기만 해요")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if -c.remaining(at: now) < CacheExpiry.showExpiredFor {
                Text("캐시 만료됨 — 이어가면 ~\(Fmt.tokens(c.contextTokens))를 처음부터 다시 써요. 새 대화가 나을 수 있어요")
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.caption2).foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder private var efficiencySection: some View {
        let ctx = snap.currentContextTokens
        let verdict = store.efficiencyVerdict
        CardHeader(icon: "leaf", title: "효율") {
            if verdict.showsPill {
                Text(verdict.label)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(efficiencyColor(verdict).opacity(0.16)))
                    .foregroundStyle(efficiencyColor(verdict))
            }
        }
        // Per-exchange consumption — the tangible efficiency dial (context size → burn).
        if ctx > 0 {
            Group {
                if let p = store.perExchangePct {
                    Text("대화 ~\(Fmt.tokens(ctx)) · 주고받을 때마다 한도 ~\(ModelBurnRowView.pct(p))")
                } else {
                    Text("대화 ~\(Fmt.tokens(ctx))")
                }
            }
            .font(.caption2).foregroundStyle(.primary)
            cacheExpiryLine
            // CompactSuggestion.isHeavy also catches a conversation that's
            // already re-read-dominated before it's fully ballooned to the
            // absolute size threshold — earlier than a bare `ctx >=
            // heavyContextTokens` check would.
            if CompactSuggestion.isHeavy(contextTokens: ctx, cacheReadShare: store.cacheEfficiency?.cacheReadShare ?? 0) {
                Text(heavyContextActionText(store.cacheEfficiency))
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.caption2).foregroundStyle(.orange)   // same /compact nudge color as the sessions card
            }
        }
        // Cache mix — purely informational context for the number above. The action
        // (if any) is already spelled out in the heavy-context line, so this never
        // repeats it or implies a verdict on its own: a big cached system prompt
        // makes a high re-read share normal even in a small conversation, so the
        // raw % alone doesn't tell you what to do about it.
        if let ce = store.cacheEfficiency {
            Text("최근 5시간 새 작업 \(Int((ce.freshShare * 100).rounded()))% · 재읽기 \(Int((ce.cacheReadShare * 100).rounded()))%")
                .font(.caption2).foregroundStyle(.primary)
        }
        // Learning loop: how the last completed session was spent.
        if let r = store.lastSessionRecap {
            Text(SessionCoach.recapText(r, weeklyBinding: store.isWeeklyBinding)).fixedSize(horizontal: false, vertical: true)
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var goalsSection: some View {
        let shares = snap.weeklyTopTierShares
        let current = shares.first?.topTierShare ?? 0
        let used = shares.filter { $0.hasUsage }
        let compliant = used.filter { $0.topTierShare * 100 <= Double(store.topTierShareTarget) }.count
        let hasUsageThisWeek = shares.first?.hasUsage ?? false
        let over = hasUsageThisWeek && current * 100 > Double(store.topTierShareTarget)
        CardHeader(icon: "target", title: "습관 목표")
        HStack(alignment: .firstTextBaseline) {
            Text("상위 모델(Fable·Opus) 비중 ≤ \(store.topTierShareTarget)%").font(.callout.weight(.medium))
            Spacer()
            Text("이번 주 \(Int((current * 100).rounded()))%").font(.callout).monospacedDigit()
            // Don't claim "준수" (compliant) before any usage this week — there's
            // nothing to be compliant about yet. Only judge once there's real usage.
            if hasUsageThisWeek {
                Text(over ? "초과" : "준수")
                    .font(.caption2.weight(.medium)).foregroundStyle(over ? .red : .green)
            }
        }
        MeterBar(fraction: current)
        if !used.isEmpty {
            Text("최근 \(used.count)주 중 \(compliant)주 준수")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func weeklyReviewSection(_ r: WeeklyReview) -> some View {
        CardHeader(icon: "calendar.badge.clock", title: "주간 리뷰")
        VStack(spacing: 5) {
            StatRow(label: "비용", value: "~\(Fmt.usd(r.thisCost))", secondary: deltaText(r.costDeltaPct))
            StatRow(label: "상위 모델 비중", value: "\(Int((r.topTierShareThis * 100).rounded()))%",
                    secondary: shareDeltaText(r.topTierShareDeltaPts))
        }
        // Last week alone can be misleadingly quiet or heavy — the 4-week average
        // is a steadier read on whether THIS week is actually unusual.
        if let avg = r.avgPast4WeeksCost, let vsAvgText = vsAvgText(r.costDeltaVsAvgPct) {
            Text("최근 4주 평균 ~\(Fmt.usd(avg)) 대비 \(vsAvgText)")
                .font(.caption2).foregroundStyle(.secondary)
        }
        if let fit = store.planFitSignal {
            Text(planFitText(fit)).font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        if let coaching = r.coaching {
            Text(coaching).font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        Text("이번 주 vs 지난주").font(.caption2).foregroundStyle(.secondary)
        // Which project is eating the weekly limit — useful when juggling several.
        let projects = snap.weeklyProjectUsage
        if projects.count >= 2 {
            let total = max(1, projects.reduce(0) { $0 + $1.tokens })
            let forecast = Dictionary(uniqueKeysWithValues: store.projectWeeklyForecast.map { ($0.project, $0) })
            Divider().padding(.vertical, 2)
            Text("프로젝트별 · 최근 7일").font(.caption2).foregroundStyle(.secondary)
                .help("이 Mac의 Claude Code 로그 기준이에요 — 다른 기기에서 쓴 프로젝트는 빠져 있어요.")
            VStack(alignment: .leading, spacing: 5) {
                ForEach(projects.prefix(3)) { p in
                    let share = Double(p.tokens) / Double(total)
                    HStack(spacing: 6) {
                        Text(p.project).font(.caption).lineLimit(1)
                        Spacer(minLength: 6)
                        Text("\(Int((share * 100).rounded()))%")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    MeterBar(fraction: share)
                    if let f = forecast[p.project], f.projectedAdditionalPct >= 0.5 {
                        Text("이 페이스면 리셋까지 주간 한도 \(String(format: "%.1f", f.usedPct))%P + 추가 \(String(format: "%.1f", f.projectedAdditionalPct))%P")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func deltaText(_ pct: Double?) -> String? {
        guard let p = pct else { return nil }
        if abs(p) < 1 { return "지난주와 비슷" }
        return p > 0 ? "지난주 ▲\(Int(p.rounded()))%" : "지난주 ▼\(Int(abs(p).rounded()))%"
    }
    private func vsAvgText(_ pct: Double?) -> String? {
        guard let p = pct else { return nil }
        if abs(p) < 1 { return "비슷해요" }
        return p > 0 ? "▲\(Int(p.rounded()))%" : "▼\(Int(abs(p).rounded()))%"
    }
    private func planFitText(_ fit: PlanFitSignal.Result) -> String {
        let avg = Int(fit.avgPeakPct.rounded())
        switch fit.verdict {
        case .consistentlyHigh:
            return "최근 \(fit.weeksObserved)주 연속 주간 한도를 거의 다 썼어요(평균 최고 \(avg)%) — 상위 플랜이면 더 여유로울 수 있어요."
        case .consistentlyLow:
            return "최근 \(fit.weeksObserved)주 연속 주간 한도를 여유 있게 썼어요(평균 최고 \(avg)%) — 지금보다 낮은 플랜도 충분할 수 있어요."
        }
    }
    private func shareDeltaText(_ pts: Double) -> String? {
        if abs(pts) < 1 { return nil }
        return pts > 0 ? "▲\(Int(pts.rounded()))%p" : "▼\(Int(abs(pts).rounded()))%p"
    }

    @ViewBuilder private var windowSection: some View {
        CardHeader(icon: "clock", title: "최근 5시간")
            .help("이 Mac의 Claude Code 로그 기준이에요 — 다른 기기에서 쓴 건 이 수치에 반영되지 않아요. 세션/주간 한도 %는 계정 전체 기준입니다.")
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("~\(Fmt.usd(snap.windowCost))")
                .font(.system(.title, design: .rounded, weight: .semibold))   // a text style, so it follows "글씨 크게"
                .monospacedDigit()
            Spacer()
            Text("\(Fmt.tokens(snap.windowTokens.total)) 토큰")
                .font(.callout).foregroundStyle(.secondary).monospacedDigit()
        }
        Text("정가 기준 추정 · 구독이면 실제 청구는 없음")
            .font(.caption2).foregroundStyle(.secondary)
    }

    @ViewBuilder private var perModelSection: some View {
        CardHeader(icon: "chart.bar.fill", title: "모델별 소진 · 5시간") {
            Text(store.burnBasis.shortLabel)
        }
        .help(ModelTier.effortNote + " 이 Mac의 로그 기준이라, 다른 기기 사용은 빠져 있어요.")
        VStack(alignment: .leading, spacing: 9) {
            ForEach(store.modelBurnRows) { ModelBurnRowView(row: $0, basis: store.burnBasis) }
        }
        Text("× = 턴당 \(store.burnBasis.shortLabel) (\(ModelBurn.baselineMinRequests)턴 이상 쓴 모델 중 최저 대비) · 한도 %/턴 = 한 번 쓸 때 세션 한도를 먹는 비중")
            .font(.caption2).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if let c = store.limitCalibration {
            let turns = store.modelTurnsLeft.map { "\($0.model) 약 \($0.turns)턴" }.joined(separator: " · ")
            Text("세션 1% ≈ \(Fmt.usd(c.current))" + (turns.isEmpty ? "" : " · 남은 한도 ≈ \(turns)"))
                .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .help("이 Mac 로그의 정가 기준 비용 ÷ 세션 사용률. 턴 수는 남은 한도를 전부 그 모델로 쓴다고 가정한 비교용 값이에요.")
            if store.limitCalibrationDrifted, let t = c.typical {
                Label("평소엔 1%당 \(Fmt.usd(t))였어요 — 단가표가 실제와 어긋났거나, 플랜이 바뀌었거나, 다른 기기 사용이 섞였을 수 있어요.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption2).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if let d = store.weeklyDollarsPerPercent {
            let turns = store.weeklyModelTurnsLeft
                .map { "\($0.model) 약 \($0.turns)턴" + ($0.capped ? "(전용 한도 기준)" : "") }
                .joined(separator: " · ")
            Text("주간 1% ≈ \(Fmt.usd(d))" + (turns.isEmpty ? "" : " · 남은 주간 한도 ≈ \(turns)"))
                .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .help("이번 주간 창(리셋 7일 전부터)에서 이 Mac 로그의 정가 기준 비용 ÷ 주간 사용률. 주중에 사용률이 재조정됐으면 깎인 만큼 더해서 계산해요. 턴 수는 남은 주간 한도를 전부 그 모델로 쓴다고 가정한 비교용 값이에요.")
        }
        if !snap.unpricedModels.isEmpty {
            Label("단가를 확인하지 못한 모델: \(snap.unpricedModels.joined(separator: ", ")). 추정 단가로 계산해서 비용·한도 값이 부정확할 수 있어요. ~/.claudebar/pricing.json에 단가를 넣을 수 있어요.",
                  systemImage: "exclamationmark.triangle")
                .font(.caption2).foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // Recommended model per kind of work + your real per-turn cost for each model
    // you've used. ClaudeBar can't judge task difficulty, so this is guidance, not a
    // per-task verdict — the choice stays with you.
    @ViewBuilder private var modelGuideSection: some View {
        CardHeader(icon: "slider.horizontal.3", title: "모델 가이드")
        VStack(alignment: .leading, spacing: 7) {
            ForEach(snap.windowByModel.sorted { $0.cost > $1.cost }) { m in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(m.model).font(.callout.weight(.medium))
                    if let tier = ModelTier.of(m.model) {
                        Text(tier.useFor).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if m.requests > 0 {
                        Text("~\(Fmt.usd(m.cost / Double(m.requests)))/턴")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        }
        Text("작업 난이도는 CBar가 알 수 없어요 — 권장 용도는 참고용입니다. 가벼운 작업을 더 싼 모델로 옮기면 비용과 한도 소모가 함께 줄어요.")
            .font(.caption2).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // Recent conversations by cost — spot which sessions ran on which model so you
    // can right-size the model next time, and which ones are worth /compact-ing.
    @ViewBuilder private var sessionsSection: some View {
        CardHeader(icon: "rectangle.stack.fill", title: "대화별 · 최근")
        VStack(alignment: .leading, spacing: 9) {
            ForEach(snap.recentSessions.prefix(5)) { s in
                let compact = CompactSuggestion.isHeavy(s)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(s.project).font(.callout.weight(.medium)).lineLimit(1)
                        if compact {
                            Text("compact 권장")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange.opacity(0.16)))
                                .foregroundStyle(Color.orange)
                        }
                        Spacer(minLength: 6)
                        Text("~\(Fmt.usd(s.cost))").font(.callout.weight(.semibold)).monospacedDigit()
                    }
                    HStack(spacing: 5) {
                        ForEach(Array(s.models.prefix(2)), id: \.self) { model in
                            Text(model)
                                .foregroundStyle(.secondary)
                        }
                        if s.models.count > 2 { Text("외 \(s.models.count - 2)") }
                        Text("·")
                        Text("\(Fmt.int(s.requests))턴")
                        Spacer(minLength: 6)
                        Text(Fmt.time(s.lastActivity))
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                    if compact {
                        Text("컨텍스트 ~\(Fmt.tokens(s.lastContextTokens)) · 재읽기 \(Int((s.cacheReadShare * 100).rounded()))% — 다음에 열면 /compact 하세요")
                            .font(.caption2).foregroundStyle(Color.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        Text("비용이 큰 대화 순. 한 모델로만 비쌌다면 다음엔 작업에 맞춰 모델을 바꿔보세요. 주황 배지가 뜨면 그 대화를 다시 열 때 /compact부터 하세요.")
            .font(.caption2).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var todaySection: some View {
        CardHeader(icon: "calendar", title: "오늘")
        VStack(spacing: 5) {
            StatRow(label: "비용", value: "~\(Fmt.usd(snap.todayCost))")
            StatRow(label: "토큰", value: Fmt.tokens(snap.todayTokens.total))
            StatRow(label: "요청", value: Fmt.int(snap.todayRequests))
            StatRow(label: "대화", value: Fmt.int(snap.todaySessions))
            StatRow(label: "도구 호출", value: Fmt.int(snap.todayToolCalls))
        }
    }

}
