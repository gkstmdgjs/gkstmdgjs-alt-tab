import CoreGraphics

/// 미리보기 테두리를 어디에 놓을지 계산한다.
///
/// 화면 정보를 인자로 받아 순수하게 계산한다. 이 계산이 어긋나면 테두리가 창 안쪽에 그려지거나
/// 화면 밖으로 나가 보이지 않는데, 둘 다 조용히 잘못되어 눈으로 확인하기 전엔 모른다.
enum PreviewGeometry {
    /// 번호가 있는 창의 현재 자리를 모르면 옛 그림을 옛 자리에 남기지 않는다.
    /// 번호가 없는 AX 항목만 기록된 자리와 캐시로 물러날 수 있다.
    static func place(
        windowID: CGWindowID?,
        liveFrame: CGRect?,
        recordedFrame: CGRect,
        cachedFrame: CGRect?
    ) -> CGRect? {
        if windowID != nil { return liveFrame }
        if recordedFrame.width > 0 && recordedFrame.height > 0 { return recordedFrame }
        return cachedFrame
    }

    /// 화면 경계의 반올림 오차는 허용하되 실측된 4pt 조각은 전체 캡처로 보낸다.
    static let screenContainmentSlack: CGFloat = 1

    static func isFullyContained(
        _ windowFrame: CGRect,
        in screenFrame: CGRect,
        slack: CGFloat = screenContainmentSlack
    ) -> Bool {
        guard isValid(windowFrame), isValid(screenFrame), slack.isFinite, slack >= 0 else { return false }
        return screenFrame.insetBy(dx: -slack, dy: -slack).contains(windowFrame)
    }

    static func needsFullCapture(
        windowFrame: CGRect,
        screenFrames: [CGRect],
        slack: CGFloat = screenContainmentSlack
    ) -> Bool {
        guard isValid(windowFrame), !screenFrames.isEmpty else { return false }
        return !screenFrames.contains { isFullyContained(windowFrame, in: $0, slack: slack) }
    }

    private static func isValid(_ frame: CGRect) -> Bool {
        frame.origin.x.isFinite && frame.origin.y.isFinite
            && frame.size.width.isFinite && frame.size.height.isFinite
            && frame.size.width > 0 && frame.size.height > 0
    }

    /// 39% 왜곡은 막되 픽셀 반올림의 작은 차이는 허용한다. 작은 창·혼합 배율은 실측이 필요하다.
    static let aspectTolerance: CGFloat = 0.02

    static func matchesAspect(
        imagePixelSize: CGSize,
        windowFrame: CGRect,
        tolerance: CGFloat = aspectTolerance
    ) -> Bool {
        matchesAspect(skew: aspectSkew(imagePixelSize: imagePixelSize, windowFrame: windowFrame),
                      tolerance: tolerance)
    }

    // 표시 판정과 로그가 같은 측정값을 쓰도록 계산과 문턱 적용을 분리한다.
    static func matchesAspect(skew: CGFloat, tolerance: CGFloat = aspectTolerance) -> Bool {
        skew.isFinite && tolerance.isFinite && skew >= 0 && skew < tolerance
    }

    static func aspectSkew(imagePixelSize: CGSize, windowFrame: CGRect) -> CGFloat {
        let dimensions = [imagePixelSize.width, imagePixelSize.height, windowFrame.width, windowFrame.height]
        guard dimensions.allSatisfy({ $0.isFinite && $0 > 0 }) else { return .infinity }
        let imageAspect = imagePixelSize.width / imagePixelSize.height
        let frameAspect = windowFrame.width / windowFrame.height
        return abs(imageAspect - frameAspect) / frameAspect
    }

    /// 테두리까지 포함한 자리.
    ///
    /// 창 바깥으로 두께만큼 넓히는 것이 기본이다. 그래야 그림이 창과 정확히 겹치고 테두리는
    /// 그 바깥에 놓인다.
    ///
    /// 온전히 포함된 창만 화면 안으로 들인다. 걸친 창까지 자르면 온전한 그림도 눌리지만,
    /// 전체 화면 창은 여전히 안으로 들여야 화면 밖으로 테두리가 사라지지 않는다.
    ///
    /// - Parameter screenFrame: 그 창이 놓인 화면. nil이면 다듬지 않는다.
    static func borderFrame(
        around windowFrame: CGRect,
        borderWidth: CGFloat,
        within screenFrame: CGRect?
    ) -> CGRect {
        let outer = windowFrame.insetBy(dx: -borderWidth, dy: -borderWidth)
        guard let screenFrame, isFullyContained(windowFrame, in: screenFrame) else { return outer }

        let fitted = outer.intersection(screenFrame)
        return fitted.isNull ? outer : fitted
    }

    /// 두 사각형이 겹치는 넓이. 창이 어느 화면에 놓였는지 고르는 데 쓴다.
    static func overlap(_ frame: CGRect, _ other: CGRect) -> CGFloat {
        let shared = frame.intersection(other)
        return shared.isNull ? 0 : shared.width * shared.height
    }
}
