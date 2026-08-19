import CoreGraphics

/// "사용자가 전환 대상으로 인식하는 창"을 가리는 단일 기준.
///
/// 창을 찾는 소스가 셋이다 — 손접근성, WindowServer, ScreenCaptureKit. 각자 자기 방식으로
/// 후보를 걸러내다 보니 기준이 어긋나, **목록에는 없는 창이 미리보기에 뜨는** 일이 생겼다
/// (카카오톡 미리보기가 30pt 높이의 상단 바를 가리키던 문제). 판단은 여기서만 한다.
enum WindowSelection {
    /// 이보다 작으면 툴바·팝오버·배지 같은 부속물로 본다.
    ///
    /// 앱들은 레이어 0에 화면 폭만 한 30~33pt 높이의 창을 여러 개 두는데, 이 문턱이 그것들을
    /// 걸러낸다. 한 변만 검사하면 가로로 긴 그런 창이 그대로 통과하므로 양변을 모두 본다.
    static let minimumSide: CGFloat = 120

    static func isPresentable(frame: CGRect) -> Bool {
        frame.width >= minimumSide && frame.height >= minimumSide
    }

    /// 한 앱의 창 후보 중 사용자에게 보여줄 것만 남긴다.
    ///
    /// 소스마다 담는 타입이 달라 값 대신 접근자를 받는다.
    /// 세 단계로 좁힌다: 제목이 있는 것 → 화면에 떠 있는 것 → 가장 큰 것.
    static func preferred<Candidate>(
        from candidates: [Candidate],
        title: (Candidate) -> String,
        isOnScreen: (Candidate) -> Bool,
        area: (Candidate) -> CGFloat
    ) -> [Candidate] {
        // 1. 사용자에게 보이는 창은 제목을 갖는다는 점이 꽤 잘 맞는다.
        let titled = candidates.filter { !title($0).isEmpty }
        let narrowed = titled.isEmpty ? candidates : titled

        // 2. 제목이 붙은 보조 창을 쓰는 앱이 있다(메모의 빠른 메모 등). 화면에 실제로 떠 있는
        //    창이 하나라도 있으면 그것만 남긴다. 하나도 없으면 다른 Space나 최소화 상태다.
        let visible = narrowed.filter(isOnScreen)
        if !visible.isEmpty {
            return visible
        }

        // 3. 그래도 여러 개면 가장 큰 창 하나를 대표로 삼는다.
        guard narrowed.count > 1 else { return narrowed }
        return narrowed.max { area($0) < area($1) }.map { [$0] } ?? []
    }
}
