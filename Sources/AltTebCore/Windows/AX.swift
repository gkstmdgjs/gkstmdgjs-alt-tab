import ApplicationServices
import CoreGraphics

/// AXUIElement 속성 접근을 Swift 타입으로 감싸는 얇은 유틸.
///
/// 손접근성 API는 실패를 모두 `AXError`로 돌려주지만 호출부에서 구분할 실익이 거의 없다.
/// (권한 없음 / 앱이 응답하지 않음 / 속성 미지원 모두 "값을 못 읽었다"로 동일하게 처리한다.)
/// 그래서 Optional로 축약한다.
enum AX {
    static func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &raw) == .success else {
            return nil
        }
        return raw as? T
    }

    static func point(_ element: AXUIElement, _ key: String) -> CGPoint? {
        guard let value: AXValue = attribute(element, key) else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    static func size(_ element: AXUIElement, _ key: String) -> CGSize? {
        guard let value: AXValue = attribute(element, key) else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(value, .cgSize, &size) else { return nil }
        return size
    }

    @discardableResult
    static func setAttribute(_ element: AXUIElement, _ key: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, key as CFString, value) == .success
    }

    /// 동작을 수행하고 **AXError를 그대로 돌려준다.**
    ///
    /// 여기만 Optional로 줄이지 않는 이유가 있다. `.invalidUIElement`는 다른 실패와 성격이
    /// 다르다 — "안 됐다"가 아니라 **"들고 있는 손잡이가 죽었다"** 는 뜻이고, 그때는 창 번호로
    /// 다시 찾아 쥐면 된다. 성공/실패로 뭉뚱그리면 그 구분이 사라진다.
    ///
    /// 이것이 규칙 1과 어긋나지는 않는다. 반환값은 여전히 성공 판정에 쓰지 않는다.
    @discardableResult
    static func perform(_ element: AXUIElement, _ action: String) -> AXError {
        AXUIElementPerformAction(element, action as CFString)
    }

    /// 그 손잡이가 아직 살아 있는가. `perform`과 같은 이유로 `AXError`를 그대로 돌려준다.
    ///
    /// - `.success` — 살아 있다
    /// - `.invalidUIElement` — 죽었다(창이 사라졌거나 앱이 노드를 다시 만들었다)
    /// - `.cannotComplete` — 앱이 바빠 답하지 못한다. **죽은 것으로 보면 안 된다**
    ///
    /// 가장 값싸고 언제나 있는 속성(`kAXRole`)을 읽어 본다. 값은 쓰지 않는다.
    static func liveness(_ element: AXUIElement) -> AXError {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
    }
}
