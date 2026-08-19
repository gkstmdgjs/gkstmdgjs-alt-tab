import ApplicationServices
import CoreGraphics
import Testing

@testable import AltTebCore

/// 어떤 수단을 시도할지는 항목만 보면 정해진다. 화면 상태와 무관한 이 판단만 따로 검증한다.
///
/// 실제 전환 성공 여부는 시스템 상태에 달려 있어 단위 테스트로 다룰 수 없다. 그쪽은
/// `--selftest` 자가 진단과 수동 확인이 맡는다.
@MainActor
@Suite("활성화 수단 선택")
struct WindowActivatorTests {
    /// 신원은 창 번호가 있으면 그것으로, 없으면 손잡이로, 둘 다 없으면 앱 항목으로 정해진다.
    /// 실제 소스들이 항목을 만드는 방식과 같게 둔다.
    private func makeWindow(windowID: CGWindowID?, handle: WindowHandle? = nil) -> WindowInfo {
        let identity: WindowInfo.Identity =
            if let windowID { .window(windowID) } else if let handle { .handle(handle) } else { .application(1234) }

        return WindowInfo(
            id: identity,
            windowID: windowID,
            handle: handle,
            ownerPID: 1234,
            ownerName: "테스트",
            ownerBundleIdentifier: "com.example.test",
            title: "창",
            isMinimized: false,
            frame: CGRect(x: 0, y: 0, width: 800, height: 600)
        )
    }

    private func accessibilityHandle() -> WindowHandle {
        WindowHandle(AXUIElementCreateApplication(1234))
    }

    @Test("손접근성으로 잡은 창은 창 하나 지목부터, 그다음 앱 활성화, 마지막에 앱 열기")
    func accessibilityWindowTriesEveryStep() {
        let window = makeWindow(windowID: 42, handle: accessibilityHandle())

        #expect(WindowActivator.ladder(for: window) == [.targetWindow, .accessibility, .reopen])
    }

    @Test("WindowServer로만 잡은 창도 창 번호가 있으니 지목부터 시도한다")
    func windowServerWindowStillTargetsTheWindow() {
        let window = makeWindow(windowID: 42)

        // 손접근성 핸들이 없어 앱 활성화 단계는 빠진다.
        #expect(WindowActivator.ladder(for: window) == [.targetWindow, .reopen])
    }

    @Test("창 번호를 못 얻은 손접근성 창은 앱 활성화부터 시도한다")
    func handleOnlyWindowSkipsTargeting() {
        let window = makeWindow(windowID: nil, handle: accessibilityHandle())

        // 지목할 창 번호가 없으니 0단은 빠지고, 손잡이가 있으니 1단은 남는다.
        #expect(WindowActivator.ladder(for: window) == [.accessibility, .reopen])
    }

    @Test("창 하나만 올리는 단계가 언제나 앱 단위 수단보다 앞선다")
    func targetingComesBeforeApplicationWideSteps() {
        let steps = WindowActivator.ladder(for: makeWindow(windowID: 42, handle: accessibilityHandle()))

        let targeting = steps.firstIndex(of: .targetWindow)
        let applicationWide = steps.firstIndex(of: .accessibility)
        #expect(targeting != nil)
        #expect(targeting! < applicationWide!)
    }

    @Test("창을 못 찾은 앱 항목도 앱 열기뿐이다")
    func windowlessApplicationOnlyReopens() {
        let window = makeWindow(windowID: nil)

        #expect(WindowActivator.ladder(for: window) == [.reopen])
    }

    @Test("어떤 항목이든 앱 열기가 마지막 수단으로 남는다")
    func reopenIsAlwaysTheLastResort() {
        let candidates = [
            makeWindow(windowID: 42, handle: accessibilityHandle()),
            makeWindow(windowID: 42),
            makeWindow(windowID: nil, handle: accessibilityHandle()),
            makeWindow(windowID: nil),
        ]

        for window in candidates {
            #expect(WindowActivator.ladder(for: window).last == .reopen)
        }
    }
}
