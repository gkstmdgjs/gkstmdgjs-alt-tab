import AppKit
import ApplicationServices

/// 손접근성(Accessibility) 권한 상태를 확인하고 사용자를 시스템 설정으로 안내한다.
///
/// 이 권한 없이는 다른 앱의 창을 열거하거나 활성화할 수 없어 앱 전체가 무의미해진다.
@MainActor
public enum PermissionGate {
    private static let accessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )

    /// `kAXTrustedCheckOptionPrompt`는 전역 var로 선언되어 있어 Swift 6 동시성 검사를 통과하지
    /// 못한다. 값 자체는 바뀌지 않는 공개 상수이므로 문자열을 직접 쓴다.
    private static let trustedCheckOptionPrompt = "AXTrustedCheckOptionPrompt"

    public static var hasAccessibility: Bool {
        AXIsProcessTrusted()
    }

    /// 권한이 없으면 시스템 표준 다이얼로그를 띄운다. 반환값은 호출 시점의 권한 상태로,
    /// 사용자가 다이얼로그에서 허용해도 즉시 true가 되지는 않는다.
    @discardableResult
    public static func requestAccessibility() -> Bool {
        let options = [trustedCheckOptionPrompt: true]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    public static func openAccessibilitySettings() {
        guard let accessibilitySettingsURL else { return }
        NSWorkspace.shared.open(accessibilitySettingsURL)
    }

    // MARK: - 화면 기록

    /// 썸네일 캡처에만 필요하다. 없어도 아이콘·제목 목록은 정상 동작한다.
    public static var hasScreenRecording: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public static func openScreenRecordingSettings() {
        guard let screenRecordingSettingsURL else { return }
        NSWorkspace.shared.open(screenRecordingSettingsURL)
    }

    private static let screenRecordingSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    )
}
