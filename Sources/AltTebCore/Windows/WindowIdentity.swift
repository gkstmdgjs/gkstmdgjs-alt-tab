import ApplicationServices
import CoreGraphics
import Darwin

/// AXUIElement가 가리키는 창의 CGWindowID를 얻는다.
///
/// 손접근성은 AXUIElement로, WindowServer는 CGWindowID로 창을 가리키는데 공개 API에는
/// 둘을 잇는 변환이 없다. 썸네일을 올바른 창에 붙이려면 이 변환이 반드시 필요하다.
///
/// HIServices의 비공개 심볼을 **dlsym으로 찾아** 쓴다. 링크 시점에 묶지 않으므로 향후 macOS에서
/// 심볼이 사라져도 앱이 죽지 않고 nil을 돌려주며, 호출부는 썸네일 없이 동작을 이어간다.
enum WindowIdentity {
    private typealias GetWindowFunction =
        @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static let getWindow: GetWindowFunction? = {
        // RTLD_DEFAULT: 이미 로드된 이미지 전체에서 심볼을 찾는다.
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(rtldDefault, "_AXUIElementGetWindow") else {
            Log.windows.error("_AXUIElementGetWindow 심볼 없음 — 썸네일을 사용할 수 없습니다")
            return nil
        }
        return unsafeBitCast(symbol, to: GetWindowFunction.self)
    }()

    static var isAvailable: Bool {
        getWindow != nil
    }

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var identifier: CGWindowID = 0
        guard getWindow(element, &identifier) == .success, identifier != 0 else { return nil }
        return identifier
    }

    /// 창 번호로 손접근성 노드를 다시 찾는다.
    ///
    /// 앱이 창은 그대로 둔 채 **그 창의 손접근성 노드만 조용히 다시 만드는 경우가 있다.** 그러면
    /// 들고 있던 `AXUIElement`는 죽고 동작 요청이 `.invalidUIElement`로 튕긴다. 창 번호는
    /// 그대로이므로 그것으로 다시 찾아 쥐면 된다.
    static func element(for windowID: CGWindowID, ofPID pid: pid_t) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)
        guard let windows: [AXUIElement] = AX.attribute(appElement, kAXWindowsAttribute) else {
            return nil
        }
        return windows.first { Self.windowID(of: $0) == windowID }
    }
}
