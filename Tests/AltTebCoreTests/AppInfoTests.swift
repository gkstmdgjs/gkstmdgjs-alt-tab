import Testing

@testable import AltTebCore

@Suite("AppInfo")
struct AppInfoTests {
    /// 번들 ID는 TCC 권한 부여의 식별 키다. 바뀌면 사용자가 권한을 다시 켜야 하므로 고정을 강제한다.
    @Test("번들 식별자는 Info.plist와 일치해야 한다")
    func bundleIdentifierIsPinned() {
        #expect(AppInfo.bundleIdentifier == "com.local.altteb")
    }
}
