import Foundation
import Testing

@testable import AltTebCore

/// 설정 저장은 **조용히 망가지는 종류다.** 프로퍼티를 추가하고 `init`에서 읽기를 빠뜨려도
/// 컴파일되고 UI도 움직이는데, 앱을 껐다 켜면 값이 되돌아간다. 그것을 여기서 잡는다.
///
/// - Important: **새 설정을 추가하면 `roundTripsEverySetting`에도 넣는다.** 넣지 않으면 그
///   설정만 검사에서 빠진다. `everyKeyIsActuallyWritten`이 키 누락은 자동으로 잡지만,
///   "키는 있는데 `init`에서 안 읽는" 경우는 왕복 검사에만 걸린다.
@MainActor
@Suite("Preferences 저장")
struct PreferencesTests {
    /// 테스트마다 새 저장소를 써서 실제 설정과 서로 영향을 주지 않게 한다.
    private func makeDefaults(_ name: String = #function) -> UserDefaults {
        let suite = "com.local.altteb.tests.\(name)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        return UserDefaults(suiteName: suite)!
    }

    @Test("바꾼 설정은 다시 읽어도 남아 있다 — init에서 읽기를 빠뜨리면 여기서 걸린다")
    func roundTripsEverySetting() {
        let defaults = makeDefaults()
        let written = Preferences(defaults: defaults)

        // 전부 기본값과 다른 값으로 바꾼다. 같은 값을 쓰면 저장이 안 돼도 통과해 버린다.
        written.appearanceStyle = .appIcons
        written.appearanceSize = .large
        written.showOnScreen = .activeWindow
        written.appearanceTheme = .dark
        written.windowOrder = .alphabetical
        written.holdModifier = .control
        written.showMinimizedWindows = false
        written.showWindowlessApps = false
        written.previewSelectedWindow = false
        written.previewFadeInAnimation = false
        written.showMenuBarIcon = false
        written.automaticUpdateCheck = false

        let reloaded = Preferences(defaults: defaults)

        #expect(reloaded.appearanceStyle == .appIcons)
        #expect(reloaded.appearanceSize == .large)
        #expect(reloaded.showOnScreen == .activeWindow)
        #expect(reloaded.appearanceTheme == .dark)
        #expect(reloaded.windowOrder == .alphabetical)
        #expect(reloaded.holdModifier == .control)
        #expect(reloaded.showMinimizedWindows == false)
        #expect(reloaded.showWindowlessApps == false)
        #expect(reloaded.previewSelectedWindow == false)
        #expect(reloaded.previewFadeInAnimation == false)
        #expect(reloaded.showMenuBarIcon == false)
        #expect(reloaded.automaticUpdateCheck == false)
    }

    /// 키만 늘리고 `persist`를 빠뜨리면 **아무도 쓰지 않는 키**가 남는다. 실제로 그렇게 남은
    /// `startAtLogin` 키가 "저장되는 값"으로 오해를 샀다.
    @Test("PreferenceKey는 모두 실제로 저장된다 — 쓰이지 않는 키를 남기지 않는다")
    func everyKeyIsActuallyWritten() {
        let defaults = makeDefaults()
        let preferences = Preferences(defaults: defaults)

        preferences.appearanceStyle = .titles
        preferences.appearanceSize = .small
        preferences.showOnScreen = .activeWindow
        preferences.appearanceTheme = .light
        preferences.windowOrder = .recentlyCreated
        preferences.holdModifier = .command
        preferences.showMinimizedWindows = false
        preferences.showWindowlessApps = false
        preferences.previewSelectedWindow = false
        preferences.previewFadeInAnimation = false
        preferences.showMenuBarIcon = false
        preferences.automaticUpdateCheck = false

        let unwritten = PreferenceKey.allCases.filter { defaults.object(forKey: $0.rawValue) == nil }

        #expect(unwritten.isEmpty, "저장되지 않은 키: \(unwritten.map(\.rawValue))")
    }

    /// UserDefaults는 값이 없는 키에 `false`를 돌려준다. 기본값이 `true`인 설정을 그대로
    /// 읽으면 처음 켠 사용자에게 전부 꺼진 것처럼 보인다.
    @Test("설정한 적 없는 값은 기본값으로 읽는다 — false로 떨어지지 않는다")
    func fallsBackToDefaultsWhenNothingIsStored() {
        let preferences = Preferences(defaults: makeDefaults())

        #expect(preferences.appearanceStyle == .thumbnails)
        #expect(preferences.showMinimizedWindows)
        #expect(preferences.showWindowlessApps)
        #expect(preferences.previewSelectedWindow)
        #expect(preferences.previewFadeInAnimation)
        #expect(preferences.showMenuBarIcon)
        #expect(preferences.automaticUpdateCheck)
    }

    @Test("설정을 바꾸면 onChange가 불린다 — 재시작 없이 반영되는 통로다")
    func notifiesOnChange() {
        let preferences = Preferences(defaults: makeDefaults())
        var changes = 0
        preferences.onChange = { changes += 1 }

        preferences.windowOrder = .alphabetical
        preferences.showMenuBarIcon = false

        #expect(changes == 2)
    }
}
