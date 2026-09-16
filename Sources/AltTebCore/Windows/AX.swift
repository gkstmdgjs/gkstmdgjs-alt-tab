import ApplicationServices
import CoreGraphics

/// AXUIElement 속성 접근을 Swift 타입으로 감싸는 얇은 유틸.
///
/// 손접근성 API는 실패를 모두 `AXError`로 돌려준다. 대부분의 호출부는 그 구분이 필요 없어
/// `attribute`가 Optional로 축약한다. 구분이 필요한 곳만 `attributeResult`를 쓴다 —
/// **`.cannotComplete`(앱이 바빠 답하지 못함)를 "그런 속성이 없다"로 읽으면 멀쩡한 창이
/// 목록에서 빠진다.** `perform`·`liveness`가 같은 이유로 `AXError`를 그대로 돌려준다.
enum AX {
    static func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
        let result: (value: T?, error: AXError) = attributeResult(element, key)
        return result.error == .success ? result.value : nil
    }

    /// 값과 실패 이유를 함께 돌려준다.
    ///
    /// 답이 없는 것과 답을 못 받은 것을 갈라야 하는 호출부만 쓴다. 한 번의 조회로 둘을 얻으므로
    /// 다시 물어 상태가 달라지는 일이 없다.
    static func attributeResult<T>(
        _ element: AXUIElement,
        _ key: String
    ) -> (value: T?, error: AXError) {
        var raw: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, key as CFString, &raw)
        return (raw as? T, error)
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
