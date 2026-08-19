import AppKit
import CoreGraphics
import Foundation
import Observation

public enum AppearanceStyle: String, CaseIterable, Sendable {
    /// 창 미리보기 이미지를 그리드로 배치한다.
    case thumbnails
    /// 큰 앱 아이콘을 한 줄로 배치한다. Dock이나 기본 Cmd+Tab에 가까운 모습이다.
    case appIcons
    /// 아이콘과 제목만 세로 목록으로 배치한다.
    case titles

    public var localizedName: String {
        switch self {
        case .thumbnails: "썸네일"
        case .appIcons: "앱 아이콘"
        case .titles: "제목 목록"
        }
    }

    /// 화면 기록 권한이 필요한 모드인지.
    var needsScreenRecording: Bool {
        self == .thumbnails
    }
}

public enum AppearanceSize: String, CaseIterable, Sendable {
    case small
    case medium
    case large

    public var localizedName: String {
        switch self {
        case .small: "작게"
        case .medium: "보통"
        case .large: "크게"
        }
    }
}

/// 스위처 패널의 밝기 테마.
///
/// 패널 배경과 글자색이 이 값을 따른다. 선택 강조는 테마와 무관하게 시스템 강조색을 쓴다.
public enum AppearanceTheme: String, CaseIterable, Sendable {
    case system
    case light
    case dark

    public var localizedName: String {
        switch self {
        case .system: "시스템"
        case .light: "밝게"
        case .dark: "어둡게"
        }
    }

    /// nil이면 시스템 설정을 그대로 따른다.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

public enum WindowOrder: String, CaseIterable, Sendable {
    /// 최근에 쓴 창이 앞. Option+Tab 한 번으로 직전 창에 가는 기본 동작이다.
    case recentlyFocused
    /// 최근에 연 창이 앞.
    case recentlyCreated
    /// 앱 이름, 같으면 창 제목 순.
    case alphabetical

    public var localizedName: String {
        switch self {
        case .recentlyFocused: "최근 사용순"
        case .recentlyCreated: "최근 생성순"
        case .alphabetical: "이름순"
        }
    }
}

public enum ShowOnScreen: String, CaseIterable, Sendable {
    case cursor
    case activeWindow

    public var localizedName: String {
        switch self {
        case .cursor: "마우스가 있는 화면"
        case .activeWindow: "활성 창이 있는 화면"
        }
    }
}

public enum HoldModifier: String, CaseIterable, Sendable {
    case option
    case command
    case control

    public var localizedName: String {
        switch self {
        case .option: "Option (⌥)"
        case .command: "Command (⌘)"
        case .control: "Control (⌃)"
        }
    }

    var symbol: String {
        switch self {
        case .option: "⌥"
        case .command: "⌘"
        case .control: "⌃"
        }
    }

    var eventFlags: CGEventFlags {
        switch self {
        case .option: .maskAlternate
        case .command: .maskCommand
        case .control: .maskControl
        }
    }
}

/// 사용자 설정. 변경은 즉시 저장되고 `onChange`로 전파되어 재시작 없이 반영된다.
@MainActor
@Observable
public final class Preferences {
    public static let shared = Preferences()

    /// 설정이 바뀔 때마다 호출된다. SwiftUI 밖(이벤트 탭·스위처)에서 반응하기 위한 통로다.
    @ObservationIgnored
    public var onChange: (() -> Void)?

    public var appearanceStyle: AppearanceStyle {
        didSet { persist(appearanceStyle.rawValue, .appearanceStyle) }
    }

    public var appearanceSize: AppearanceSize {
        didSet { persist(appearanceSize.rawValue, .appearanceSize) }
    }

    public var showOnScreen: ShowOnScreen {
        didSet { persist(showOnScreen.rawValue, .showOnScreen) }
    }

    public var appearanceTheme: AppearanceTheme {
        didSet { persist(appearanceTheme.rawValue, .appearanceTheme) }
    }

    public var windowOrder: WindowOrder {
        didSet { persist(windowOrder.rawValue, .windowOrder) }
    }

    public var holdModifier: HoldModifier {
        didSet { persist(holdModifier.rawValue, .holdModifier) }
    }

    public var showMinimizedWindows: Bool {
        didSet { persist(showMinimizedWindows, .showMinimizedWindows) }
    }

    /// 손접근성에 창을 노출하지 않는 앱을 앱 단위 항목으로 목록에 넣을지.
    /// 끄면 그런 앱은 목록에서 아예 사라진다.
    public var showWindowlessApps: Bool {
        didSet { persist(showWindowlessApps, .showWindowlessApps) }
    }

    /// 선택 중인 창을 원래 위치에 미리 띄워 보여준다.
    public var previewSelectedWindow: Bool {
        didSet { persist(previewSelectedWindow, .previewSelectedWindow) }
    }

    /// 미리보기를 서서히 나타낼지. 끄면 즉시 표시된다.
    public var previewFadeInAnimation: Bool {
        didSet { persist(previewFadeInAnimation, .previewFadeInAnimation) }
    }

    /// 메뉴바 아이콘을 보일지. 꺼도 Option+Tab 전환은 그대로 동작한다.
    public var showMenuBarIcon: Bool {
        didSet { persist(showMenuBarIcon, .showMenuBarIcon) }
    }

    /// 새 버전이 나왔는지 **스스로 확인할지**. 꺼도 "지금 확인"은 그대로 동작한다.
    ///
    /// 확인만 하고 내려받거나 설치하지 않는다 — 자체 서명 배포본은 내려받는 순간 Gatekeeper가
    /// 막으므로 자동 설치는 앱을 망가뜨리는 기능이 된다(`docs/alt-tab-macos-gaps.md`).
    /// `AppInfo.repository`가 비어 있으면 켜져 있어도 아무것도 하지 않는다.
    public var automaticUpdateCheck: Bool {
        didSet { persist(automaticUpdateCheck, .automaticUpdateCheck) }
    }

    /// **여기만 `UserDefaults`에 저장하지 않는다.** 실제 상태는 시스템(`LoginItem`)이 들고 있고,
    /// 우리가 따로 적어 두면 시스템 설정에서 해제했을 때 두 값이 어긋난다. 그래서
    /// `PreferenceKey`에도 이 키가 없다.
    public var startAtLogin: Bool {
        didSet {
            // 되돌려진 경우(번들 밖 실행 등) UI가 거짓말하지 않도록 실제 상태로 되돌린다.
            guard LoginItem.setRegistered(startAtLogin) else {
                startAtLogin = LoginItem.isRegistered
                return
            }
        }
    }

    private let defaults: UserDefaults

    /// 앱에서는 `shared` 하나만 쓴다. 저장소를 받는 것은 **테스트가 실제 설정을 건드리지 않고
    /// 왕복을 확인하기 위해서다** — 새 설정을 넣고 여기서 읽기를 빠뜨리면 조용히 초기화된다.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        appearanceStyle = defaults.enumValue(.appearanceStyle) ?? .thumbnails
        appearanceSize = defaults.enumValue(.appearanceSize) ?? .medium
        showOnScreen = defaults.enumValue(.showOnScreen) ?? .cursor
        appearanceTheme = defaults.enumValue(.appearanceTheme) ?? .system
        windowOrder = defaults.enumValue(.windowOrder) ?? .recentlyFocused
        holdModifier = defaults.enumValue(.holdModifier) ?? .option
        showMinimizedWindows = defaults.boolValue(.showMinimizedWindows, default: true)
        showWindowlessApps = defaults.boolValue(.showWindowlessApps, default: true)
        previewSelectedWindow = defaults.boolValue(.previewSelectedWindow, default: true)
        previewFadeInAnimation = defaults.boolValue(.previewFadeInAnimation, default: true)
        showMenuBarIcon = defaults.boolValue(.showMenuBarIcon, default: true)
        automaticUpdateCheck = defaults.boolValue(.automaticUpdateCheck, default: true)
        // 자동 실행은 시스템이 실제 상태를 갖고 있으므로 UserDefaults에 따로 저장하지 않는다.
        startAtLogin = LoginItem.isRegistered
    }

    public var shortcut: ShortcutSpec {
        ShortcutSpec(holdModifiers: holdModifier.eventFlags, triggerKey: KeyCode.tab)
    }

    private func persist(_ value: Any, _ key: PreferenceKey) {
        defaults.set(value, forKey: key.rawValue)
        onChange?()
    }
}

enum PreferenceKey: String, CaseIterable {
    case appearanceStyle
    case appearanceSize
    case showOnScreen
    case appearanceTheme
    case windowOrder
    case holdModifier
    case showMinimizedWindows
    case showWindowlessApps
    case previewSelectedWindow
    case previewFadeInAnimation
    case showMenuBarIcon
    case automaticUpdateCheck
}

private extension UserDefaults {
    func enumValue<T: RawRepresentable>(_ key: PreferenceKey) -> T? where T.RawValue == String {
        guard let raw = string(forKey: key.rawValue) else { return nil }
        return T(rawValue: raw)
    }

    /// UserDefaults는 미설정 키에 false를 돌려주므로 기본값이 true인 설정과 구분해야 한다.
    func boolValue(_ key: PreferenceKey, default fallback: Bool) -> Bool {
        object(forKey: key.rawValue) as? Bool ?? fallback
    }
}
