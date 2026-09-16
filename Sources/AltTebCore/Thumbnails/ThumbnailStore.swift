import AppKit
import CoreGraphics

/// 창 썸네일을 캡처하고 보관한다.
///
/// 한 화면 안의 창은 목록 조회 없이 WindowServer로 직접 뜬다. 온전히 들어가지 않으면
/// 직접 캡처가 조각만 내주므로 그 창에만 ScreenCaptureKit의 목록 조회 비용을 치른다.
@MainActor
final class ThumbnailStore {
    /// 캡처 결과.
    struct Capture {
        let image: CGImage
        /// 캡처한 창의 위치(좌상단 원점). 미리보기가 이 자리에 그림을 놓는다.
        let frame: CGRect
    }

    /// 창별 캐시에 담아 둘 항목 수.
    private static let maximumCachedThumbnails = 40

    /// 한 번에 동시에 찍을 장 수. alt-tab이 쓰는 폭이고, 자가 진단도 이 폭으로 순차와 대조한다.
    private static let concurrentCaptures = 8

    /// 창별 캡처. 창은 열리고 닫히기를 반복해 항목이 무한히 쌓이므로, 메모리 압박 시 시스템이
    /// 비울 수 있는 캐시를 쓴다. 비워져도 다음에 다시 캡처하면 그만이다.
    private let cache: NSCache<NSNumber, CacheEntry> = {
        let cache = NSCache<NSNumber, CacheEntry>()
        cache.countLimit = maximumCachedThumbnails
        return cache
    }()

    private var loadTask: Task<Void, Never>?

    /// 지금 그 창의 모습. 창이 없으면 nil이고, 호출부는 앱 아이콘으로 자리를 채운다.
    ///
    /// **닫힌 창의 마지막 모습을 대신 내주지 않는다.** 옛 그림은 현재 상태로 읽히는데, 선택하는
    /// 순간 실제 창으로 바뀌면서 어긋남이 드러난다. 창이 없다는 사실은 아이콘과 표시로 알린다.
    func cached(for window: WindowInfo) -> Capture? {
        guard let windowID = window.windowID else { return nil }
        return cache.object(forKey: Self.windowKey(windowID))?.capture
    }

    /// 그 창을 지금 찍는다. 못 찍거나 내용이 지워진 껍데기면 nil이다.
    ///
    /// **쓸 만한 그림을 얻는 유일한 통로다.** 찍기와 내용 검사가 여러 곳에 흩어지면 한쪽만
    /// 고쳐져 서로 어긋난다.
    ///
    /// 한 장에 10~30ms가 든다. 메인 스레드에서 하면 스위처가 멈춘 것처럼 보이므로 배경에서 뜬다.
    func capture(_ windowID: CGWindowID, named owner: String, frame: CGRect) async -> CGImage? {
        let useFullCapture = PreviewGeometry.needsFullCapture(
            windowFrame: frame,
            screenFrames: NSScreen.screens.map { AccessibilityGeometry.frame(from: $0.frame) })
        let started = ProcessInfo.processInfo.systemUptime
        var path = "기존 경로"
        var image: CGImage?
        if useFullCapture {
            if let full = await WindowServerCapture.fullImage(of: windowID), CaptureQuality.hasContent(full) {
                image = full
                path = "한 화면에 안 들어감 — 대체 경로"
            } else {
                path = "대체 경로 실패 — 기존 경로로 물러남"
            }
        }
        guard !Task.isCancelled else { return nil }
        if image == nil {
            image = await Task.detached(priority: .userInitiated) {
                WindowServerCapture.image(of: windowID)
            }.value
        }
        guard !Task.isCancelled else { return nil }
        let elapsed = String(format: "%.1f", (ProcessInfo.processInfo.systemUptime - started) * 1000)
        // 두 경로 모두 내용이 지워진 껍데기는 내주지 않는다.
        guard let image, CaptureQuality.hasContent(image) else {
            Log.thumbnails.debug("[캡처] \(owner, privacy: .public): \(path, privacy: .public) 실패·빈 화면 (\(elapsed, privacy: .public)ms, 창 \(windowID))")
            return nil
        }
        Log.thumbnails.debug("[캡처] \(owner, privacy: .public): \(path, privacy: .public) \(image.width)x\(image.height) (\(elapsed, privacy: .public)ms, 창 \(windowID))")
        return image
    }

    /// 썸네일을 채운다. 한 장 완료될 때마다 `onUpdate`가 호출된다.
    ///
    /// 선택된 항목부터 캡처하도록 호출부가 순서를 정해 넘긴다. 사용자가 먼저 보는 셀이
    /// 먼저 채워져야 체감 지연이 짧다.
    func load(windows: [WindowInfo], onUpdate: @escaping (WindowInfo) -> Void) {
        loadTask?.cancel()
        guard PermissionGate.hasScreenRecording, !windows.isEmpty else { return }

        loadTask = Task { @MainActor [weak self] in
            await self?.captureAll(windows, onUpdate: onUpdate)
        }
    }

    /// 한 묶음씩 동시에 찍는다.
    ///
    /// 한 장에 10~30ms가 드는데 순차로 찍으면 창 10개에 100~300ms가 그대로 쌓인다. 동시에 찍어도
    /// **결과가 같다는 것을 재서 확인했다** — 창 8개 기준 순차 188ms / 동시 74ms, 성공 수·크기·
    /// 내용이 모두 일치했다(`docs/verified-system-behaviors.md`). 비공개 API라 자가 진단이 매번
    /// 그 대조를 다시 한다.
    ///
    /// 한 번에 도는 수를 묶어 두는 이유는 목록이 길 때 수십 장을 한꺼번에 띄우지 않기 위해서다.
    /// 앞 묶음이 먼저 시작하므로 선택 항목이 가장 먼저 채워지는 것은 그대로다.
    private func captureAll(_ windows: [WindowInfo], onUpdate: @escaping (WindowInfo) -> Void) async {
        for start in stride(from: 0, to: windows.count, by: Self.concurrentCaptures) {
            guard !Task.isCancelled else { return }
            let chunk = windows[start..<min(start + Self.concurrentCaptures, windows.count)]

            await withTaskGroup(of: (window: WindowInfo, image: CGImage?).self) { group in
                for window in chunk {
                    guard let windowID = window.windowID else { continue }
                    group.addTask { [self] in
                        (window, await capture(windowID, named: window.ownerName, frame: window.frame))
                    }
                }

                // 찍히는 대로 반영한다. 묶음이 다 끝나기를 기다리면 셀이 뭉텅이로 채워진다.
                for await result in group {
                    guard !Task.isCancelled else { return }
                    guard let image = result.image, let windowID = result.window.windowID else { continue }

                    let capture = Capture(image: image, frame: result.window.frame)
                    cache.setObject(CacheEntry(capture: capture), forKey: Self.windowKey(windowID))
                    onUpdate(result.window)
                }
            }
        }
    }

    func cancelLoading() {
        loadTask?.cancel()
        loadTask = nil
    }

    private static func windowKey(_ windowID: CGWindowID) -> NSNumber {
        NSNumber(value: Int(windowID))
    }

}

/// NSCache는 클래스 타입만 담을 수 있어 값 타입인 Capture를 감싼다.
private final class CacheEntry {
    let capture: ThumbnailStore.Capture

    init(capture: ThumbnailStore.Capture) {
        self.capture = capture
    }
}
