import AppKit
import ApplicationServices

/// AXObserver의 run loop source를 메인 런루프에 붙이므로 이 콜백은 항상 메인 스레드에서 온다.
///
/// C 콜백 경계라 컴파일러는 이 사실을 알 수 없어 격리 위반으로 본다. element와 context는
/// 이 호출 동안만 유효한 불변 참조이며 다른 스레드로 새어 나가지 않으므로 안전하다.
private let axNotificationCallback: AXObserverCallback = { _, element, notification, context in
    guard let context else { return }
    nonisolated(unsafe) let window = element
    nonisolated(unsafe) let bridgeContext = context
    let name = notification as String

    MainActor.assumeIsolated {
        let bridge = Unmanaged<AXNotificationBridge>.fromOpaque(bridgeContext).takeUnretainedValue()
        bridge.handle(notification: name, element: window)
    }
}

/// 손접근성 알림을 구독해 창 목록의 변화를 알린다.
///
/// 스위처를 열 때마다 전체 창을 스캔하면 지연이 눈에 띄므로, 목록은 상시 최신 상태로 유지하고
/// 변화가 생길 때만 증분 갱신한다.
@MainActor
final class AXNotificationBridge {
    enum Event {
        /// 창이 생기거나 사라졌다. 해당 앱을 다시 스캔해야 한다.
        case windowListChanged(pid_t)
        /// 이 창으로 포커스가 옮겨갔다. MRU 맨 앞으로 올린다.
        case windowFocused(WindowHandle)
        /// 제목·최소화 상태 등이 바뀌었다.
        case windowUpdated(WindowHandle)
    }

    var onEvent: ((Event) -> Void)?

    /// 앱 element에 등록하는 알림.
    private static let applicationNotifications = [
        kAXWindowCreatedNotification,
        kAXFocusedWindowChangedNotification,
    ]

    /// 창 element에 개별 등록해야 하는 알림. 앱 element에 걸어도 전달되지 않는다.
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification,
        kAXTitleChangedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
    ]

    private var observers: [pid_t: AXObserver] = [:]
    private var observedWindows: [pid_t: Set<WindowHandle>] = [:]

    // MARK: - 등록

    func startObserving(pid: pid_t) {
        guard observers[pid] == nil else { return }

        var created: AXObserver?
        guard AXObserverCreate(pid, axNotificationCallback, &created) == .success,
              let observer = created
        else {
            Log.windows.debug("AXObserver 생성 실패 (pid \(pid))")
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        for notification in Self.applicationNotifications {
            AXObserverAddNotification(observer, appElement, notification as CFString, context)
        }

        // .defaultMode만 쓰면 메뉴가 열려 있는 동안 알림이 끊긴다.
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }

    func stopObserving(pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observedWindows[pid] = nil
    }

    /// 창 단위 알림을 등록한다. 창이 목록에 새로 들어올 때마다 호출해야 한다.
    func observeWindow(_ handle: WindowHandle, pid: pid_t) {
        guard let observer = observers[pid] else { return }
        guard observedWindows[pid]?.contains(handle) != true else { return }

        for notification in Self.windowNotifications {
            AXObserverAddNotification(observer, handle.element, notification as CFString, context)
        }
        observedWindows[pid, default: []].insert(handle)
    }

    // MARK: - 수신

    fileprivate func handle(notification: String, element: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let handle = WindowHandle(element)

        switch notification {
        case kAXWindowCreatedNotification:
            observeWindow(handle, pid: pid)
            onEvent?(.windowListChanged(pid))
        case kAXUIElementDestroyedNotification:
            observedWindows[pid]?.remove(handle)
            onEvent?(.windowListChanged(pid))
        case kAXFocusedWindowChangedNotification:
            onEvent?(.windowFocused(handle))
        default:
            onEvent?(.windowUpdated(handle))
        }
    }

    private var context: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }
}
