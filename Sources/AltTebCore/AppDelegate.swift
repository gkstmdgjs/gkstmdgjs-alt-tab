import AppKit

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 사용자가 시스템 설정에서 권한을 켜는 시점을 알려주는 API가 없어 폴링으로 감지한다.
    private static let accessibilityPollInterval: TimeInterval = 1.0

    private let registry = WindowRegistry()
    private lazy var switcher = SwitcherController(registry: registry)
    private lazy var statusItemController = StatusItemController(registry: registry)
    private var accessibilityPollTimer: Timer?

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.info("AltTeb \(AppInfo.versionDescription) 시작")

        // 캡처 경로를 실제로 돌려 보는 진단 모드. 평소 실행에는 걸리지 않는다.
        if let path = SelfCheck.outputPath(from: CommandLine.arguments) {
            // 이 Task만 저장하지 않는다 — 끝나면 앱이 종료되므로 취소할 상대가 없다.
            Task { @MainActor in
                await SelfCheck.run(writingTo: path)
                NSApp.terminate(nil)
            }
            return
        }

        statusItemController.install()
        UpdateChecker.shared.startPeriodicChecks()

        Preferences.shared.onChange = { [weak self] in
            self?.statusItemController.applyVisibility()
        }

        guard PermissionGate.requestAccessibility() else {
            Log.permissions.notice("손접근성 권한 없음 — 부여를 기다립니다")
            startPollingForAccessibility()
            return
        }
        startEngines()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        accessibilityPollTimer?.invalidate()
        UpdateChecker.shared.cancel()
        switcher.stop()
        registry.stop()
    }

    public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// 이미 실행 중인 앱을 다시 열었을 때 설정 창을 띄운다.
    ///
    /// 메뉴바 아이콘을 숨기면 앱으로 들어올 문이 모두 닫힌다(Dock 아이콘도 없다).
    /// 앱을 다시 실행하는 것이 남은 유일한 통로라 여기서 받아 준다.
    public func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows: Bool
    ) -> Bool {
        Log.app.info("재실행 요청 — 설정 창을 엽니다")
        statusItemController.openPreferencesWindow()
        return true
    }

    private func startPollingForAccessibility() {
        accessibilityPollTimer = Timer.scheduledTimer(
            withTimeInterval: Self.accessibilityPollInterval,
            repeats: true
        ) { [weak self] _ in
            // 메인 런루프에 스케줄된 타이머라 항상 메인 스레드에서 호출된다.
            MainActor.assumeIsolated {
                guard let self, PermissionGate.hasAccessibility else { return }
                self.accessibilityPollTimer?.invalidate()
                self.accessibilityPollTimer = nil
                Log.permissions.info("손접근성 권한 획득")
                self.startEngines()
            }
        }
    }

    /// 창 목록 유지와 키 입력 가로채기 둘 다 손접근성 권한을 전제로 한다.
    private func startEngines() {
        // 활성화가 죽은 손잡이를 다시 찾으면 목록이 그것으로 갈아 끼운다. 활성화는 목록을
        // 모르고 목록은 활성화를 모르므로, 잇는 일은 여기서 한다.
        WindowActivator.onHandleRefreshed = { [weak registry] windowID, element in
            registry?.replaceHandle(ofWindow: windowID, with: element)
        }
        registry.start()
        switcher.start()
        requestScreenRecordingIfNeeded()
    }

    /// 썸네일 없이도 앱은 동작하므로 화면 기록 권한은 실제로 필요할 때만 요청한다.
    private func requestScreenRecordingIfNeeded() {
        guard Preferences.shared.appearanceStyle == .thumbnails,
              !PermissionGate.hasScreenRecording
        else { return }

        Log.permissions.notice("썸네일 표시를 위해 화면 기록 권한을 요청합니다")
        PermissionGate.requestScreenRecording()
    }
}
