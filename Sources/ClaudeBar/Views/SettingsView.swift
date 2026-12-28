import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: UsageStore
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var dropTarget: PanelSection?

    var body: some View {
        Form {
            Section("플랜 한도 (라이브)") {
                Toggle("실제 세션·주간 한도 표시", isOn: $store.enableLiveLimits)
                Text("Claude Code 로그인으로 Claude 사용량 엔드포인트에서 실제 세션(5시간)·주간(7일) 사용률을 가져옵니다. 네트워크가 필요하며, 첫 조회 시 키체인 자격증명 접근 권한을 한 번 묻습니다(‘항상 허용’ 권장). 이후 토큰이 만료되면 키체인을 다시 묻지 않고 자동 갱신합니다. 요청 제한을 피하려 3분간 캐시합니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("일반") {
                Picker("테마", selection: Binding(
                    get: { store.appearance },
                    set: { store.appearance = $0 })) {
                    ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                }
                Toggle("로그인 시 자동 실행", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        // 등록 실패(예: 번들 아닌 실행) 시 토글을 되돌립니다.
                        if !LoginItem.setEnabled(on) { launchAtLogin = LoginItem.isEnabled }
                    }
                Toggle("글씨 크게", isOn: $store.largeText)
                Text("팝오버 글자를 한 단계 더 키웁니다. 카드가 많이 켜져 있으면 팝오버가 세로로 길어질 수 있어요.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("메뉴바") {
                Picker("표시", selection: Binding(
                    get: { store.barMetric },
                    set: { store.barMetric = $0 })) {
                    ForEach(BarMetric.allCases) { Text($0.label).tag($0) }
                }
            }

            Section("섹션 (표시 · 순서)") {
                ForEach(store.orderedSections) { section in
                    let sections = store.orderedSections
                    let index = sections.firstIndex(of: section) ?? 0
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.tertiary).font(.caption)
                            .accessibilityHidden(true)
                        Toggle(section.label, isOn: Binding(
                            get: { store.isVisible(section) },
                            set: { store.setVisible(section, $0) }))
                        Spacer()
                        Button { store.moveSection(section, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless).disabled(index == 0)
                        Button { store.moveSection(section, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless).disabled(index == sections.count - 1)
                    }
                    .contentShape(Rectangle())
                    // Drop indicator: a line above the row currently targeted.
                    .overlay(alignment: .top) {
                        if dropTarget == section {
                            Rectangle().fill(Color.brand).frame(height: 2)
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
                Text("행을 드래그해 순서 변경(또는 ↑↓) · 토글로 표시/숨김.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("모델별 소진") {
                Picker("비교 기준", selection: Binding(
                    get: { store.burnBasis },
                    set: { store.burnBasis = $0 })) {
                    ForEach(BurnBasis.allCases) { Text($0.label).tag($0) }
                }
                Text("비용(기본)이 한도 소모에 가장 가까워요 — 실측상 사용률은 정가 기준 비용에 비례했어요. 총 토큰은 캐시 읽기까지 포함한 양, 신규 토큰은 새 작업량만.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("습관 목표") {
                HStack {
                    Text("상위 모델 비중 ≤")
                    Slider(value: Binding(
                        get: { Double(store.topTierShareTarget) },
                        set: { store.topTierShareTarget = Int($0) }), in: 0...100, step: 5)
                    Text(store.topTierShareTarget <= 0 ? "끔" : "\(store.topTierShareTarget)%")
                        .monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                Text("이번 주 비용 중 상위 모델(Fable·Opus) 비중을 목표와 비교하고, 최근 몇 주 준수율을 보여줍니다. 0이면 끕니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("알림") {
                HStack {
                    Text("경고 임계값")
                    Slider(value: Binding(
                        get: { Double(store.warnThreshold) },
                        set: { store.warnThreshold = Int($0) }), in: 50...100, step: 5)
                    Text("\(store.warnThreshold)%")
                        .monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                Toggle("한도가 임계값을 넘으면 알림", isOn: $store.notifyOnWarning)
                    .disabled(!store.enableLiveLimits)
                Text("세션 또는 주간 한도가 이 임계값을 넘으면 메뉴바 아이콘이 주황 ⚠︎로 바뀝니다.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("막힘 임박 경고")
                    Slider(value: Binding(
                        get: { Double(store.blockWarnLeadMinutes) },
                        set: { store.blockWarnLeadMinutes = Int($0) }), in: 5...60, step: 5)
                    Text("\(store.blockWarnLeadMinutes)분 전")
                        .monospacedDigit().frame(width: 56, alignment: .trailing)
                }
                .disabled(!store.enableLiveLimits)
                Text("지금 속도면 한도에 막힐 시점이 이 시간 안으로 들어오면 ‘곧 막힘 · ~N분 후’ 알림을 한 번 보냅니다. 메뉴바 라벨도 ‘막힘 50m’처럼 남은 시간으로 바뀝니다.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("주간 사용 요약 알림", isOn: $store.weeklySummaryEnabled)
                Text("주간 한도가 실제로 리셋되는 시점에 맞춰(라이브 한도가 꺼져 있으면 대략 7일마다) 지난 7일 비용·상위 모델 비중·재읽기 비율·가장 많이 쓴 프로젝트와 코칭을 한 번에 요약해 보냅니다.")
                    .font(.caption).foregroundStyle(.secondary)

                Toggle("큰 대화의 캐시가 곧 만료되면 알림", isOn: $store.notifyCacheExpiry)
                Text("20만 토큰 넘는 대화를 1시간(일부는 5분) 넘게 쉬면 캐시가 만료돼, 이어갈 때 대화 전체를 다시 캐시에 씁니다. 만료 10분 전에 한 번 알려줘요 — 곧 돌아올 거면 한 마디 보내 두면 유지되고, 오래 비울 거면 새 대화가 낫습니다. 기본은 꺼져 있고, 꺼 두면 배너 없이 ‘최근 알림’ 카드에만 남아요.")
                    .font(.caption).foregroundStyle(.secondary)

                Toggle("가벼운 대화인데 상위 모델이면 모델 전환 제안", isOn: $store.notifyModelDownshift)
                    .disabled(!store.enableLiveLimits)
                Text("5시간 창의 주력 모델이 Fable이나 Opus인데 최근 턴들의 출력이 가벼워 보이면, 한 단계 낮은 모델(Fable → Opus 5.6 → Sonnet 5.6)로 바꿔도 될 것 같다고 한 번 알려줍니다. 사용률은 정가 비용에 비례하므로 비용과 한도 소모가 함께 줄어요. 기본은 꺼져 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)

                Text("한도 위험 알림만 소리가 나요. 코칭성 알림(모델 제안)은 소리 없는 배너로, 주간 리캡은 알림 센터에만 조용히 쌓여요. 한도 관련 알림은 배너에서 바로 '2시간 조용히'를, '한도 풀렸어요' 알림은 '지금 이어가기'를 눌러 팝오버를 안 열어도 대응할 수 있어요.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("막힘 해제 시 자동 재개") {
                Toggle("한도가 풀리면 이전 대화 자동 이어가기", isOn: $store.autoResumeEnabled)
                    .disabled(!store.enableLiveLimits)
                Text("이것만 켜면 됩니다 — 세션 한도에 막혔다가 풀리는 순간, `claude` 경로와 마지막 작업 폴더를 찾아 ‘이전 대화 이어가기’를 싼 모델로 한 번 자동 실행합니다(버튼 안 눌러도 됨).")
                    .font(.caption).foregroundStyle(.secondary)

                DisclosureGroup("명령 직접 지정 (선택)") {
                    // Opens the editor PRE-FILLED instead of saving straight away: a saved
                    // command pins today's folder, silently replacing the dynamic
                    // "find the last project" default — only save if the user means to.
                    // Built off the main thread (walks every log + spawns a login shell).
                    Button("기본 명령으로 시작해서 편집…") {
                        Task {
                            let preview = await Task.detached(priority: .userInitiated) {
                                ResumeCommand.continueLastPreview()
                            }.value
                            editResumeCommand(initial: preview,
                                              note: "저장하면 이 폴더로 고정돼요 — 비워두면 매번 마지막 작업 폴더를 찾아요.")
                        }
                    }
                    .disabled(!store.enableLiveLimits)
                    // Not an inline TextField: this panel deliberately can't become key
                    // (so it never steals focus and dismisses the popover), which also
                    // means a TextField here never receives keystrokes. Edit in a
                    // small modal prompt that CAN take keyboard focus instead.
                    Text(store.resumeCommand.isEmpty ? "(비어 있음 — 자동 ‘이전 대화 이어가기’)" : store.resumeCommand)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(store.resumeCommand.isEmpty ? .secondary : .primary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                    HStack {
                        Button("명령 편집…") { editResumeCommand() }
                        if !store.resumeCommand.isEmpty {
                            Button("비우기") { store.resumeCommand = "" }
                        }
                    }
                    .disabled(!store.enableLiveLimits)
                    Text("명령칸을 채우면 그 명령이 대신 실행됩니다(모델·프롬프트·폴더 자유). 비워두면 위 자동 동작을 씁니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("새로고침") {
                Picker("주기", selection: $store.refreshInterval) {
                    Text("30초").tag(30.0)
                    Text("1분").tag(60.0)
                    Text("5분").tag(300.0)
                    Text("15분").tag(900.0)
                }
            }

            Section("진단 (플랜 한도)") {
                if store.enableLiveLimits {
                    diagnosticsRow("마지막 시도",
                        store.lastRefreshAttemptAt.map { Fmt.age($0) } ?? "아직 없음")
                    diagnosticsRow("마지막 성공",
                        (store.limits?.hasData == true) ? Fmt.age(store.limits!.fetchedAt) : "없음")
                    if store.isRefreshing {
                        diagnosticsNote("지금 새로고침 진행 중…", icon: "arrow.triangle.2.circlepath", color: .secondary)
                    }
                    if store.lastRefreshTimedOut {
                        diagnosticsNote("마지막 시도가 20초 안에 응답이 없어 건너뜀 — 키체인 응답 대기 등으로 멈췄을 수 있어요. 다음 시도 때 정상화됩니다.",
                                       icon: "hourglass", color: .orange)
                    }
                    if store.liveLimitsBackoff.isBackingOff, let retry = store.liveLimitsBackoff.retryAt {
                        diagnosticsNote("반복 실패로 재시도를 미루는 중 — \(Fmt.countdown(to: retry)) 후 다시 시도해요.",
                                       icon: "clock.arrow.circlepath", color: .orange)
                    }
                    if let err = store.limits?.error {
                        diagnosticsNote(err, icon: "exclamationmark.triangle", color: .red)
                    } else if store.limits?.stale != true, store.limits?.hasData == true {
                        diagnosticsNote("정상", icon: "checkmark.circle", color: .green)
                    }
                    Button("자격증명 캐시 초기화 후 재시도") { store.resetCredentialsAndRetry() }
                        .controlSize(.small)
                    Text("멈춘 것처럼 계속 안 풀리면 눌러보세요 — 캐시된 토큰을 지우고 Claude Code에서 새로 읽어옵니다. 문제가 반복되면 이 화면을 캡처해서 알려주세요.")
                        .font(.caption2).foregroundStyle(.tertiary)
                } else {
                    Text("라이브 한도가 꺼져 있어요 — 진단할 대상이 없습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Text("비용은 공개 정가 기준 추정치입니다. 모델별 단가는 ~/.claudebar/pricing.json 에서 덮어쓸 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("정보") {
                HStack {
                    Text("CBar")
                    Spacer()
                    Text("버전 \(Self.appVersion)").foregroundStyle(.secondary)
                }
                Text("비공식 도구 · Anthropic과 무관하며 승인받지 않았습니다. 실제 한도는 비공개 엔드포인트에서 가져오므로 예고 없이 중단될 수 있어요. 자기 책임 하에 사용하세요. “Claude”는 Anthropic의 상표입니다.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("세션·주간 한도 %는 계정 전체 기준(서버 조회)이라 정확하지만, 컨텍스트 크기·모델별 소진·프로젝트별 통계는 이 Mac의 Claude Code 로그만 봅니다 — 다른 기기에서도 쓰신다면 그 사용량은 빠져 있어요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 380, height: 700)
        .tint(Color.brand)
        // Custom-drawn switch — see BrandToggleStyle's doc comment for why the
        // native NSSwitch-backed style doesn't work correctly in this
        // never-key-window panel.
        .toggleStyle(BrandToggleStyle())
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        guard let build = info?["CFBundleVersion"] as? String, build != short else { return short }
        return "\(short) (build \(build))"
    }

    /// Modal prompt for the resume command — an app-modal alert can take keyboard
    /// focus, unlike this non-key Settings panel. (Opening it dismisses the popover,
    /// and Settings with it; the saved value is there next time.)
    private func editResumeCommand(initial: String? = nil, note: String? = nil) {
        let alert = NSAlert()
        alert.messageText = "자동 재개 명령"
        alert.informativeText = note ?? "비우면 자동 ‘이전 대화 이어가기’를 씁니다.\n예: cd ~/proj && claude --continue -p \"계속\" --model haiku"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
        field.stringValue = initial ?? store.resumeCommand
        field.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        field.placeholderString = "claude --continue …"
        alert.accessoryView = field
        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            store.resumeCommand = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    @ViewBuilder private func diagnosticsRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func diagnosticsNote(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.caption).foregroundStyle(color)
    }
}
