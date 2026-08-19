import AppKit
import SwiftUI

@MainActor
struct PreferencesView: View {
    /// Form은 스크롤 뷰라 스스로 높이를 주장하지 않는다. 창이 크기를 정해 줘야 한다.
    static let windowSize = CGSize(width: 520, height: 400)

    @Bindable var preferences: Preferences

    /// 권한은 시스템 설정에서 바뀌므로 앱이 알 방법이 없다. 창이 열려 있는 동안 다시 읽는다.
    @State private var hasAccessibility = PermissionGate.hasAccessibility
    @State private var hasScreenRecording = PermissionGate.hasScreenRecording

    private let updates = UpdateChecker.shared

    private let permissionRefresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView {
            appearanceTab
                .tabItem { Label("외형", systemImage: "paintbrush") }
            windowListTab
                .tabItem { Label("창 목록", systemImage: "macwindow.on.rectangle") }
            controlsTab
                .tabItem { Label("조작", systemImage: "keyboard") }
            generalTab
                .tabItem { Label("일반", systemImage: "gearshape") }
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .padding(.top, 10)
        .onReceive(permissionRefresh) { _ in
            hasAccessibility = PermissionGate.hasAccessibility
            hasScreenRecording = PermissionGate.hasScreenRecording
        }
        // 주기 확인과 별개로, 창을 여는 순간에도 한 번 본다. 마지막 확인이 오래됐으면
        // 사용자가 결과를 보는 바로 그때 갱신된다.
        .onAppear { updates.checkIfDue() }
    }

    // MARK: - 외형: 스위처가 어떻게 보이는가

    private var appearanceTab: some View {
        Form {
            Section {
                Picker("표시 방식", selection: $preferences.appearanceStyle) {
                    ForEach(AppearanceStyle.allCases, id: \.self) { style in
                        Text(style.localizedName).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Text(styleDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                Picker("크기", selection: $preferences.appearanceSize) {
                    ForEach(AppearanceSize.allCases, id: \.self) { size in
                        Text(size.localizedName).tag(size)
                    }
                }
                .pickerStyle(.segmented)

                Picker("표시할 화면", selection: $preferences.showOnScreen) {
                    ForEach(ShowOnScreen.allCases, id: \.self) { target in
                        Text(target.localizedName).tag(target)
                    }
                }
            } footer: {
                Text("모니터가 여러 대일 때 스위처를 띄울 화면을 고릅니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("테마", selection: $preferences.appearanceTheme) {
                    ForEach(AppearanceTheme.allCases, id: \.self) { theme in
                        Text(theme.localizedName).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("스위처의 배경과 글자 밝기를 정합니다. "
                    + "선택 강조는 시스템 강조 색상을 따릅니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var styleDescription: String {
        switch preferences.appearanceStyle {
        case .thumbnails: "창 미리보기를 격자로 보여줍니다. 화면 기록 권한이 필요합니다."
        case .appIcons: "큰 앱 아이콘을 한 줄로 보여줍니다. 기본 Command+Tab에 가깝습니다."
        case .titles: "아이콘과 제목만 세로 목록으로 보여줍니다. 가장 가볍습니다."
        }
    }

    // MARK: - 창 목록: 무엇을 어떤 순서로 보여주는가

    private var windowListTab: some View {
        Form {
            Section {
                Picker("정렬", selection: $preferences.windowOrder) {
                    ForEach(WindowOrder.allCases, id: \.self) { order in
                        Text(order.localizedName).tag(order)
                    }
                }
                Text(orderDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("최소화된 창 포함", isOn: $preferences.showMinimizedWindows)
                Toggle("창이 없는 앱 포함", isOn: $preferences.showWindowlessApps)
            } footer: {
                Text("창을 모두 닫았지만 실행 중인 앱과, 창 정보를 시스템에 알려주지 않는 앱을 "
                    + "앱 단위로 한 항목씩 표시합니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var orderDescription: String {
        switch preferences.windowOrder {
        case .recentlyFocused: "마지막에 쓴 창이 앞에 옵니다."
        case .recentlyCreated: "가장 최근에 연 창이 앞에 옵니다."
        case .alphabetical: "앱 이름 순으로 정렬하고, 같은 앱은 창 제목 순입니다."
        }
    }

    // MARK: - 조작: 어떻게 다루는가

    private var controlsTab: some View {
        Form {
            Section {
                Picker("전환 키", selection: $preferences.holdModifier) {
                    ForEach(HoldModifier.allCases, id: \.self) { modifier in
                        Text(modifier.localizedName).tag(modifier)
                    }
                }
                ShortcutHint(modifier: preferences.holdModifier)
            } footer: {
                Text("이 키를 누른 채 Tab으로 창을 넘기고, 키를 떼면 선택한 창으로 전환됩니다. "
                    + "Esc를 누르면 전환하지 않고 닫습니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("선택한 창 미리 보기", isOn: $preferences.previewSelectedWindow)
                Toggle("서서히 나타내기", isOn: $preferences.previewFadeInAnimation)
                    .disabled(!preferences.previewSelectedWindow)
            } footer: {
                Text("선택을 옮길 때마다 그 창의 모습을 원래 자리에 겹쳐 보여줍니다. "
                    + "실제 창은 건드리지 않습니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        }
        .formStyle(.grouped)
    }

    // MARK: - 일반: 앱 자체

    private var generalTab: some View {
        Form {
            Section {
                Toggle("로그인 시 자동 실행", isOn: $preferences.startAtLogin)
                Toggle("메뉴바 아이콘 표시", isOn: $preferences.showMenuBarIcon)
            } footer: {
                if !preferences.showMenuBarIcon {
                    Label(
                        "아이콘을 숨기면 이 창으로 들어올 입구가 사라집니다. "
                            + "다시 열려면 Finder에서 AltTeb.app을 실행하세요. "
                            + "Option+Tab 전환은 그대로 동작합니다.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }

            Section {
                PermissionToggle(
                    title: "손쉬운 사용",
                    detail: "창 목록을 읽고 키 입력을 감지합니다",
                    isGranted: hasAccessibility,
                    grant: { PermissionGate.requestAccessibility() },
                    revoke: PermissionGate.openAccessibilitySettings
                )
                PermissionToggle(
                    title: "화면 기록",
                    detail: "썸네일 미리보기를 캡처합니다",
                    isGranted: hasScreenRecording,
                    grant: { PermissionGate.requestScreenRecording() },
                    revoke: PermissionGate.openScreenRecordingSettings
                )
            } header: {
                Text("권한")
            } footer: {
                Text("권한은 시스템이 관리하므로 스위치를 누르면 시스템 설정으로 안내됩니다. "
                    + "허용한 뒤에는 앱을 다시 실행해야 완전히 반영됩니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                AppIdentityRow()
                Toggle("새 버전 알림", isOn: $preferences.automaticUpdateCheck)
                    .disabled(!AppInfo.hasRepository)
                UpdateStatusRow(
                    state: updates.state,
                    lastCheckedAt: updates.lastCheckedAt,
                    checkNow: updates.checkNow
                )
            } footer: {
                if !AppInfo.hasRepository {
                    Text("배포처가 아직 정해지지 않아 확인할 곳이 없습니다. "
                        + "정해지면 자동으로 동작합니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("켜면 한 시간마다 확인하고, 새 버전이 있으면 메뉴바 아이콘을 "
                        + "우클릭했을 때 알려 줍니다. 꺼도 \"지금 확인\"은 언제든 쓸 수 있습니다. "
                        + "알려 주기만 하며 내려받거나 설치하지 않습니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// 앱 아이콘·이름·버전. 메뉴바 우클릭의 "버전 정보"를 걷어낸 뒤 **버전을 답하는 유일한 자리**다.
@MainActor
private struct AppIdentityRow: View {
    /// 설정 항목 한 줄을 넘지 않으면서 아이콘을 알아볼 수 있는 크기.
    private static let iconSide: CGFloat = 44

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: AppInfo.icon)
                .resizable()
                .frame(width: Self.iconSide, height: Self.iconSide)

            VStack(alignment: .leading, spacing: 2) {
                Text(AppInfo.displayName)
                    .font(.headline)
                Text("버전 \(AppInfo.versionDescription)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 2)
    }
}

/// 업데이트 확인 결과를 문장으로 비춘다.
///
/// **"모르겠다"를 "최신이다"로 바꿔 적지 않는다.** 읽지 못한 응답을 최신으로 보고하면 다음에
/// 진짜 실패를 구분할 수 없다(규칙 1번).
@MainActor
private struct UpdateStatusRow: View {
    let state: UpdateChecker.State
    let lastCheckedAt: Date?
    let checkNow: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                if let lastCheckedAt {
                    Text("마지막 확인 \(lastCheckedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if case .available(_, let page) = state {
                Button("릴리스 열기") { NSWorkspace.shared.open(page) }
            }
            Button("지금 확인") { checkNow() }
                .disabled(!AppInfo.hasRepository || state == .checking)
        }
    }

    private var message: String {
        guard AppInfo.hasRepository else { return "확인할 배포처가 없습니다" }

        switch state {
        case .never: return "아직 확인하지 않았습니다"
        case .checking: return "확인 중…"
        case .upToDate: return "최신 버전입니다"
        case .available(let version, _): return "새 버전 \(version)이 나왔습니다"
        case .undetermined(let obstacle): return Self.describe(obstacle)
        case .failed(let reason): return reason
        }
    }

    private static func describe(_ obstacle: UpdateAvailability.Obstacle) -> String {
        switch obstacle {
        case .currentVersionUnreadable: "번들 밖에서 실행 중이라 버전을 비교할 수 없습니다"
        case .notAFinalRelease: "아직 정식 릴리스가 없습니다"
        case .tagUnreadable: "릴리스 태그를 읽지 못했습니다"
        case .pageUnreachable: "릴리스 페이지 주소를 읽지 못했습니다"
        }
    }
}

/// 현재 설정으로 어떤 키를 눌러야 하는지 그대로 보여 준다.
@MainActor
private struct ShortcutHint: View {
    let modifier: HoldModifier

    var body: some View {
        HStack(spacing: 6) {
            KeyCap(modifier.symbol)
            Text("+")
                .foregroundStyle(.secondary)
            KeyCap("⇥")
            Text("다음 창")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            KeyCap("⇧")
            Text("이전 창")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

@MainActor
private struct KeyCap: View {
    let label: String

    init(_ label: String) {
        self.label = label
    }

    var body: some View {
        Text(label)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .frame(minWidth: 24, minHeight: 22)
            .padding(.horizontal, 4)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
    }
}

/// 권한 스위치.
///
/// TCC 권한은 앱이 직접 켜거나 끌 수 없다. 스위치는 **현재 상태를 비추는 거울**이고,
/// 조작하면 시스템 다이얼로그나 설정 화면으로 넘긴다. 실제로 값이 바뀌는 시점은
/// 사용자가 시스템 설정에서 허용한 뒤이며, 그때 폴링이 스위치를 따라 움직인다.
@MainActor
private struct PermissionToggle: View {
    let title: String
    let detail: String
    let isGranted: Bool
    let grant: () -> Void
    let revoke: () -> Void

    var body: some View {
        Toggle(isOn: binding) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var binding: Binding<Bool> {
        Binding(
            get: { isGranted },
            set: { requested in requested ? grant() : revoke() }
        )
    }
}
