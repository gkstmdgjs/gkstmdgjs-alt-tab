import CoreGraphics
import Darwin
import ScreenCaptureKit

/// 창 번호 하나로 WindowServer에 곧바로 그림을 요청한다.
///
/// ScreenCaptureKit은 `SCShareableContent` 목록에 그 창이 올라와 있어야 캡처할 수 있는데,
/// 목록에 나타나지 않는 앱이 있다(카카오톡·Finder). CGWindowList는 같은 창을 멀쩡히 알고 있으므로
/// 목록을 거치지 않는 이 경로면 캡처가 된다.
///
/// 한 화면에 온전히 들어가지 않는 창은 조각만 반환하므로 `fullImage`로 전체를 요청한다.
/// 비공개 심볼은 dlsym으로 찾으며 없으면 직접 캡처가 nil로 물러난다.
enum WindowServerCapture {
    /// 화면 배율을 그대로 반영해 뜬다. 이걸 빼면 Retina에서 절반 해상도가 나와 흐릿해진다.
    private static let bestResolution: UInt32 = 1 << 10
    /// 다른 창에 가려진 부분까지 담는다. 가려진 창을 보여주는 것이 미리보기의 존재 이유다.
    private static let ignoreGlobalClipShape: UInt32 = 1 << 11

    static var isAvailable: Bool {
        mainConnectionID != nil && captureWindowList != nil
    }

    static func image(of windowID: CGWindowID) -> CGImage? {
        images(of: windowID).first
    }

    /// 첫 조각만으로 전체 창이 왔다고 오판하지 않도록 진단에서 배열 전체를 확인한다.
    static func images(of windowID: CGWindowID) -> [CGImage] {
        guard let mainConnectionID, let captureWindowList else { return [] }

        var target = windowID
        let options = bestResolution | ignoreGlobalClipShape
        guard let unmanaged = captureWindowList(mainConnectionID(), &target, 1, options) else {
            return []
        }

        // 이름에 Create/Copy가 없지만 소유권을 넘겨 주는 함수다. 넘겨받지 않으면 샌다.
        return unmanaged.takeRetainedValue() as? [CGImage] ?? []
    }

    /// 화면 경계·화면 밖에서도 네 가장자리를 보존한 설정이다. 실패하면 호출부가 직접 뜬다.
    static func fullImage(of windowID: CGWindowID) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false),
              !Task.isCancelled,
              let target = content.windows.first(where: { $0.windowID == windowID }),
              target.frame.width > 0, target.frame.height > 0
        else { return nil }

        let configuration = SCStreamConfiguration()
        // 미지정 기본값은 1920×1080 여백을 만든다. 내용 보존을 확인한 창의 논리 치수를 쓴다.
        configuration.width = Int(target.frame.width)
        configuration.height = Int(target.frame.height)
        configuration.ignoreGlobalClipSingleWindow = true
        configuration.ignoreShadowsSingleWindow = true
        configuration.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return Task.isCancelled ? nil : image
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
