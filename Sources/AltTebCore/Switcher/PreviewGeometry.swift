import CoreGraphics

/// 미리보기 테두리를 어디에 놓을지 계산한다.
///
/// 화면 정보를 인자로 받아 순수하게 계산한다. 이 계산이 어긋나면 테두리가 창 안쪽에 그려지거나
/// 화면 밖으로 나가 보이지 않는데, 둘 다 조용히 잘못되어 눈으로 확인하기 전엔 모른다.
enum PreviewGeometry {
    /// 테두리까지 포함한 자리.
    ///
    /// 창 바깥으로 두께만큼 넓히는 것이 기본이다. 그래야 그림이 창과 정확히 겹치고 테두리는
    /// 그 바깥에 놓인다.
    ///
    /// 다만 **전체 화면 창은 사방이 화면 끝에 닿아 있어 넓힐 자리가 없다.** 그대로 두면 테두리가
    /// 화면 밖에 그려져 보이지 않는다. 그런 변은 화면 안으로 들여 창 가장자리에 걸치게 한다.
    ///
    /// - Parameter screenFrame: 그 창이 놓인 화면. nil이면 다듬지 않는다.
    static func borderFrame(
        around windowFrame: CGRect,
        borderWidth: CGFloat,
        within screenFrame: CGRect?
    ) -> CGRect {
        let outer = windowFrame.insetBy(dx: -borderWidth, dy: -borderWidth)
        guard let screenFrame else { return outer }

        let fitted = outer.intersection(screenFrame)
        return fitted.isNull ? outer : fitted
    }

    /// 두 사각형이 겹치는 넓이. 창이 어느 화면에 놓였는지 고르는 데 쓴다.
    static func overlap(_ frame: CGRect, _ other: CGRect) -> CGFloat {
        let shared = frame.intersection(other)
        return shared.isNull ? 0 : shared.width * shared.height
    }
}
