import ServiceManagement

/// 로그인 시 자동 실행. `.app` 번들로 실행 중일 때만 동작한다.
enum LoginItem {
    static var isRegistered: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// - Returns: 실제로 반영됐는지. 등록은 번들과 코드 서명을 요구하므로 실패할 수 있다.
    @discardableResult
    static func setRegistered(_ registered: Bool) -> Bool {
        do {
            if registered {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            Log.app.error("로그인 항목 변경 실패: \(error.localizedDescription)")
            return false
        }
    }
}
