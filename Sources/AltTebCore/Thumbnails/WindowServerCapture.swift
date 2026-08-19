import CoreGraphics
import Darwin

/// 창 번호 하나로 WindowServer에 곧바로 그림을 요청한다.
///
/// ScreenCaptureKit은 `SCShareableContent` 목록에 그 창이 올라와 있어야 캡처할 수 있는데,
/// 목록에 나타나지 않는 앱이 있다(카카오톡·Finder). CGWindowList는 같은 창을 멀쩡히 알고 있으므로
/// 목록을 거치지 않는 이 경로면 캡처가 된다.
///
/// 비공개 심볼이라 **dlsym으로 찾아** 쓴다. 사라지면 nil을 돌려주고 호출부는 ScreenCaptureKit으로
/// 되돌아간다.
enum WindowServerCapture {
    /// 화면 배율을 그대로 반영해 뜬다. 이걸 빼면 Retina에서 절반 해상도가 나와 흐릿해진다.
    private static let bestResolution: UInt32 = 1 << 10
    /// 다른 창에 가려진 부분까지 담는다. 가려진 창을 보여주는 것이 미리보기의 존재 이유다.
    private static let ignoreGlobalClipShape: UInt32 = 1 << 11

    static var isAvailable: Bool {
        mainConnectionID != nil && captureWindowList != nil
    }

    static func image(of windowID: CGWindowID) -> CGImage? {
        guard let mainConnectionID, let captureWindowList else { return nil }

        var target = windowID
        let options = bestResolution | ignoreGlobalClipShape
        guard let unmanaged = captureWindowList(mainConnectionID(), &target, 1, options) else {
            return nil
        }

        // 이름에 Create/Copy가 없지만 소유권을 넘겨 주는 함수다. 넘겨받지 않으면 샌다.
        let images = unmanaged.takeRetainedValue() as? [CGImage]
        return images?.first
    }

    // MARK: - 비공개 심볼

    private typealias MainConnectionIDFunction = @convention(c) () -> UInt32
    private typealias CaptureWindowListFunction = @convention(c) (
        UInt32,
        UnsafeMutablePointer<CGWindowID>,
        UInt32,
        UInt32
    ) -> Unmanaged<CFArray>?

    private static let mainConnectionID: MainConnectionIDFunction? = symbol("CGSMainConnectionID")
    private static let captureWindowList: CaptureWindowListFunction? = symbol("CGSHWCaptureWindowList")

    private static func symbol<Function>(_ name: String) -> Function? {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let address = dlsym(rtldDefault, name) else {
            Log.thumbnails.error("\(name, privacy: .public) 심볼 없음 — 창 번호로 캡처할 수 없습니다")
            return nil
        }
        return unsafeBitCast(address, to: Function.self)
    }
}
