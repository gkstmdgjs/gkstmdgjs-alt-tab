import ApplicationServices
import CoreGraphics

/// 창 하나를 가리키는 손접근성 핸들.
///
/// `AXUIElement`는 CFType이라 Sendable이 아니지만, 실제로는 다른 프로세스의 UI 요소를 가리키는
/// 불변 참조다. 값처럼 다루기 위해 감싸고 CFEqual/CFHash로 동일성을 정의한다.
public struct WindowHandle: Hashable, @unchecked Sendable {
    let element: AXUIElement

    init(_ element: AXUIElement) {
        self.element = element
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(element))
    }
}

public struct WindowInfo: Identifiable, Sendable {
    /// 목록에서 같은 창을 가리키는 기준.
    ///
    /// **손잡이를 신원으로 쓰지 않는다.** 앱은 창을 그대로 둔 채 손접근성 노드만 조용히 다시
    /// 만들 수 있는데, 그때 손잡이가 바뀌면 같은 창이 **다른 창으로 보여** 최근 사용순도 발견
    /// 순번도 끊긴다. 창 번호는 그 창이 살아 있는 동안 바뀌지 않는다.
    ///
    /// 어느 소스로 찾았는지도 신원에 넣지 않는다. 그러면 손접근성이 창을 내주기 시작한 순간
    /// (카카오톡처럼 `AX 0 → 1`로 오가는 앱) 같은 창이 새 창이 된다. 소스는 `handle`이 있는지로
    /// 알 수 있고, 그건 신원과 별개다.
    public enum Identity: Hashable, Sendable {
        /// 창 번호로 가리키는 실제 창. 손접근성이든 WindowServer든 같은 창이면 같은 항목이다.
        case window(CGWindowID)
        /// 창 번호를 얻지 못한 손접근성 창. 비공개 심볼(`_AXUIElementGetWindow`)이 없을 때만
        /// 생긴다 — 그 경우 캡처도 창 지목도 못 하므로 손잡이가 유일한 단서다.
        case handle(WindowHandle)
        /// 창을 하나도 찾지 못한 앱. 선택하면 앱만 활성화한다.
        case application(pid_t)
    }

    public let id: Identity
    /// WindowServer가 창에 매기는 번호. 썸네일 캡처와 창 지목이 모두 이 값을 쓴다.
    /// 손접근성으로 찾은 창은 비공개 심볼로 변환해 얻으므로, 그 심볼이 없으면 nil이 된다.
    public let windowID: CGWindowID?
    /// 손접근성 손잡이. WindowServer로만 찾은 창과 앱 항목은 nil이다.
    ///
    /// **신원과 따로 둔다.** 죽으면 창 번호로 다시 찾아 갈아 끼우는데(`WindowRegistry`),
    /// 신원에 묶여 있으면 그때마다 항목이 새것이 된다.
    public let handle: WindowHandle?
    public let ownerPID: pid_t
    public let ownerName: String
    public let ownerBundleIdentifier: String?
    public let title: String
    public let isMinimized: Bool
    public let frame: CGRect

    /// 열린 창을 하나도 찾지 못한 앱 항목인지.
    ///
    /// 창을 닫으면 창 객체까지 없애 버리는 앱이 있다(카카오톡·Finder). 그런 앱은 시스템 어디에도
    /// 찍을 대상이 없어 썸네일이 나올 수 없다. 캡처가 늦어 비어 있는 것과는 다른 상태이므로
    /// 화면에서도 구분해 보여준다.
    public var isWindowlessApp: Bool {
        if case .application = id { return true }
        return false
    }

    /// 목록에 표시할 이름. 제목 없는 창(빈 문서 창 등)은 앱 이름으로 대체한다.
    public var displayTitle: String {
        title.isEmpty ? ownerName : title
    }

    /// 손잡이만 갈아 끼운 사본. **신원은 그대로 두므로 목록에서 같은 항목으로 남는다.**
    func replacingHandle(_ handle: WindowHandle) -> WindowInfo {
        WindowInfo(
            id: id,
            windowID: windowID,
            handle: handle,
            ownerPID: ownerPID,
            ownerName: ownerName,
            ownerBundleIdentifier: ownerBundleIdentifier,
            title: title,
            isMinimized: isMinimized,
            frame: frame
        )
    }
}
