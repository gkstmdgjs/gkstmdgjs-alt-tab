import CoreGraphics
import Testing

@testable import AltTebCore

/// 테두리가 창 안쪽에 그려지거나 화면 밖으로 나가는 것은 눈으로 보기 전엔 알 수 없다.
/// 실제로 두 경우 다 겪었으므로 경계를 못 박아 둔다.
@Suite("미리보기 테두리 자리")
struct PreviewGeometryTests {
    private struct PlaceInput: Equatable {
        let windowID: CGWindowID?
        let liveFrame: CGRect?
        let recordedFrame: CGRect
        let cachedFrame: CGRect?
    }

    @Test("자리 계약 여섯 경우는 입력이 중복되지 않고 번호 있는 창의 옛 자리를 쓰지 않는다")
    func placeFollowsWindowIdentity() {
        let recorded = CGRect(x: 100, y: 100, width: 800, height: 650)
        let live = CGRect(x: 200, y: 150, width: 900, height: 700)
        let cached = CGRect(x: 3004, y: 482, width: 1900, height: 1029)
        let placeCases: [(input: PlaceInput, expected: CGRect?)] = [
            (.init(windowID: 1, liveFrame: live, recordedFrame: recorded, cachedFrame: cached), live),
            (.init(windowID: 1, liveFrame: nil, recordedFrame: recorded, cachedFrame: recorded), nil),
            (.init(windowID: nil, liveFrame: nil, recordedFrame: recorded, cachedFrame: cached), recorded),
            (.init(windowID: nil, liveFrame: nil, recordedFrame: .zero, cachedFrame: cached), cached),
            (.init(windowID: nil, liveFrame: nil, recordedFrame: .zero, cachedFrame: nil), nil),
            (.init(windowID: nil, liveFrame: nil,
                   recordedFrame: CGRect(x: 100, y: 100, width: 0, height: 650), cachedFrame: nil), nil)
        ]
        let duplicateInputs = placeCases.enumerated().filter { index, entry in
            placeCases[..<index].contains { $0.input == entry.input }
        }
        #expect(placeCases.count == 6)
        #expect(duplicateInputs.isEmpty)
        for entry in placeCases {
            #expect(PreviewGeometry.place(
                windowID: entry.input.windowID,
                liveFrame: entry.input.liveFrame,
                recordedFrame: entry.input.recordedFrame,
                cachedFrame: entry.input.cachedFrame) == entry.expected)
        }
    }

    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let borderWidth: CGFloat = 3

    private func borderFrame(around window: CGRect, within screenFrame: CGRect? = nil) -> CGRect {
        PreviewGeometry.borderFrame(
            around: window,
            borderWidth: borderWidth,
            within: screenFrame ?? screen
        )
    }

    @Test("화면 안쪽 창은 테두리 두께만큼 바깥으로 넓힌다")
    func windowInsideScreenGetsOuterBorder() {
        let window = CGRect(x: 200, y: 150, width: 800, height: 600)
        let result = borderFrame(around: window)

        #expect(result == CGRect(x: 197, y: 147, width: 806, height: 606))
    }

    @Test("전체 화면 창은 화면을 넘지 않는다 — 넘으면 테두리가 안 보인다")
    func fullScreenWindowStaysWithinScreen() {
        let result = borderFrame(around: screen)

        #expect(result == screen)
    }

    @Test("한 변만 화면 끝에 닿으면 그 변만 들이고 나머지는 넓힌다")
    func onlyTouchingEdgeIsPulledIn() {
        // 왼쪽 끝에 붙은 창.
        let window = CGRect(x: 0, y: 150, width: 800, height: 600)
        let result = borderFrame(around: window)

        #expect(result.minX == 0)
        #expect(result.minY == 147)
        #expect(result.maxX == 803)
        #expect(result.maxY == 753)
    }

    @Test("원점이 음수인 화면에서도 그 화면 기준으로 다듬는다")
    func negativeOriginScreenIsRespected() {
        let left = CGRect(x: -1470, y: 311, width: 1470, height: 956)
        let result = borderFrame(around: left, within: left)

        #expect(result == left)
    }

    @Test("화면을 모르면 다듬지 않고 그대로 넓힌다")
    func withoutScreenTheFrameIsOnlyExpanded() {
        let window = CGRect(x: 0, y: 0, width: 100, height: 100)
        let result = PreviewGeometry.borderFrame(
            around: window,
            borderWidth: borderWidth,
            within: nil
        )

        #expect(result == CGRect(x: -3, y: -3, width: 106, height: 106))
    }

    @Test("겹치는 넓이로 창이 놓인 화면을 고를 수 있다")
    func overlapMeasuresSharedArea() {
        let window = CGRect(x: -100, y: 0, width: 200, height: 100)
        let other = CGRect(x: -1000, y: 0, width: 1000, height: 1000)

        // 창의 왼쪽 절반(100×100)만 겹친다.
        #expect(PreviewGeometry.overlap(window, other) == 10000)
        #expect(PreviewGeometry.overlap(window, CGRect(x: 500, y: 0, width: 10, height: 10)) == 0)
    }
    @Test("같은 창의 1배와 2배 캡처는 위치에 관계없이 비율이 맞는다")
    func matchingAspectsIgnoreScaleAndPosition() {
        for scale: CGFloat in [1, 2] {
            #expect(PreviewGeometry.matchesAspect(
                imagePixelSize: CGSize(width: 1470 * scale, height: 922 * scale),
                windowFrame: CGRect(x: -1470, y: 311, width: 1470, height: 922)))
        }
    }

    @Test("실측된 39퍼센트 시점 불일치는 표시하지 않는다")
    func rejectsRecordedResizeSkew() {
        let image = CGSize(width: 2940, height: 1844)
        let frame = CGRect(x: 0, y: 0, width: 1470, height: 560)
        #expect(!PreviewGeometry.matchesAspect(imagePixelSize: image, windowFrame: frame))
        let skew = PreviewGeometry.aspectSkew(imagePixelSize: image, windowFrame: frame)
        #expect(skew > 0.39 && skew < 0.40)
    }

    @Test("2퍼센트 문턱 바로 아래는 허용하고 바로 위는 막는다")
    func checksToleranceBoundary() {
        let frame = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        #expect(PreviewGeometry.matchesAspect(imagePixelSize: CGSize(width: 1019, height: 1000),
                                             windowFrame: frame))
        #expect(!PreviewGeometry.matchesAspect(imagePixelSize: CGSize(width: 1021, height: 1000),
                                              windowFrame: frame))
        #expect(!PreviewGeometry.matchesAspect(skew: PreviewGeometry.aspectTolerance))
    }

    @Test("120포인트 창의 축별 1픽셀 반올림은 두 배율에서 허용한다")
    func acceptsPixelRoundingAtBothScales() {
        let frame = CGRect(x: 0, y: 0, width: 120, height: 120)
        for scale: CGFloat in [1, 2] {
            for error: CGFloat in [-1, 1] {
                #expect(PreviewGeometry.matchesAspect(
                    imagePixelSize: CGSize(width: 120 * scale + error, height: 120 * scale - error),
                    windowFrame: frame))
            }
        }
    }

    @Test("화면 끝 창도 원래 창 자리로 비교하고 테두리 계산은 유지한다")
    func comparesWindowFrameAtScreenEdge() {
        let frame = CGRect(x: 0, y: 0, width: 1470, height: 922)
        let outer = PreviewGeometry.borderFrame(around: frame, borderWidth: borderWidth, within: frame)
        #expect(outer == frame)
        #expect(PreviewGeometry.matchesAspect(imagePixelSize: CGSize(width: 2940, height: 1844),
                                             windowFrame: frame))
    }

    @Test("0 이하와 유한하지 않은 크기는 비율 일치로 판단하지 않는다")
    func rejectsInvalidDimensions() {
        let valid = CGSize(width: 800, height: 600)
        for invalid: CGFloat in [0, -1, .infinity, .nan] {
            for size in [CGSize(width: invalid, height: 600), CGSize(width: 800, height: invalid)] {
                #expect(!PreviewGeometry.matchesAspect(imagePixelSize: size,
                    windowFrame: CGRect(origin: .zero, size: valid)))
                #expect(!PreviewGeometry.matchesAspect(imagePixelSize: valid,
                    windowFrame: CGRect(origin: .zero, size: size)))
            }
        }
    }

    private var measuredScreens: [CGRect] {
        [CGRect(x: 0, y: 0, width: 3008, height: 1692),
         CGRect(x: -1470, y: 425, width: 1470, height: 956),
         CGRect(x: 3008, y: 393, width: 1920, height: 1080)]
    }

    @Test("한 화면 안은 직접 캡처하고 실측 걸침과 화면 밖 자리는 전체 캡처한다")
    func fullCaptureFollowsContainment() {
        for (origin, expected) in [(CGPoint(x: 100, y: 100), false),
                                   (CGPoint(x: 3004, y: 482), true),
                                   (CGPoint(x: 3549, y: 678), true)] {
            let frame = CGRect(origin: origin, size: CGSize(width: 1900, height: 1029))
            #expect(PreviewGeometry.needsFullCapture(windowFrame: frame,
                                                      screenFrames: measuredScreens) == expected)
        }
    }

    @Test("화면 경계 1포인트까지 허용하되 그보다 큰 돌출은 전체 캡처한다")
    func containmentHonorsSlackOnEveryEdge() {
        for excess: CGFloat in [0.5, 1, 1.01, 4] {
            for frame in [CGRect(x: -excess, y: 10, width: 100, height: 100),
                          CGRect(x: 10, y: -excess, width: 100, height: 100),
                          CGRect(x: 1820 + excess, y: 10, width: 100, height: 100),
                          CGRect(x: 10, y: 980 + excess, width: 100, height: 100)] {
                #expect(PreviewGeometry.isFullyContained(frame, in: screen) == (excess <= 1))
                #expect(PreviewGeometry.needsFullCapture(windowFrame: frame,
                                                          screenFrames: [screen]) == (excess > 1))
            }
        }
    }

    @Test("화면 목록이 비거나 창 크기가 없으면 기존 캡처로 물러난다")
    func unknownGeometryKeepsDirectCapture() {
        #expect(!PreviewGeometry.needsFullCapture(windowFrame: screen, screenFrames: []))
        for dimension: CGFloat in [0, -1, .nan, .infinity] {
            for size in [CGSize(width: dimension, height: 100),
                         CGSize(width: 100, height: dimension)] {
                #expect(!PreviewGeometry.needsFullCapture(
                    windowFrame: CGRect(origin: .zero, size: size), screenFrames: [screen]))
            }
        }
    }

    @Test("음수 원점의 화면도 같은 포함 판정을 쓴다")
    func containmentWorksWithNegativeOrigin() {
        let left = measuredScreens[1]
        #expect(PreviewGeometry.isFullyContained(left, in: left))
        #expect(!PreviewGeometry.needsFullCapture(windowFrame: left, screenFrames: measuredScreens))
        #expect(PreviewGeometry.needsFullCapture(windowFrame: left.offsetBy(dx: -4, dy: 0),
                                                 screenFrames: measuredScreens))
    }

    @Test("반씩 걸친 창과 화면 밖 창은 네 변과 그림 비율을 보존한다")
    func uncontainedBorderPreservesImage() {
        let right = CGRect(x: 3008, y: 219, width: 1920, height: 1080)
        for origin in [CGPoint(x: 2058, y: 181), CGPoint(x: 3549, y: -15)] {
            let frame = CGRect(origin: origin, size: CGSize(width: 1900, height: 1029))
            let panel = borderFrame(around: frame, within: right)
            #expect(panel == frame.insetBy(dx: -borderWidth, dy: -borderWidth))
            #expect(panel.insetBy(dx: borderWidth, dy: borderWidth) == frame)
            #expect(PreviewGeometry.matchesAspect(imagePixelSize: frame.size,
                windowFrame: panel.insetBy(dx: borderWidth, dy: borderWidth)))
        }
    }

    @Test("실측 전체 화면과 한 화면 안의 그림 영역은 기존 크기를 유지한다")
    func containedBorderKeepsRecordedDimensions() {
        let primary = measuredScreens[0]
        let full = borderFrame(around: primary, within: primary)
        #expect(full.insetBy(dx: borderWidth, dy: borderWidth).size == CGSize(width: 3002, height: 1686))
        let inside = CGRect(x: 100, y: 563, width: 1900, height: 1029)
        let panel = borderFrame(around: inside, within: primary)
        #expect(panel.insetBy(dx: borderWidth, dy: borderWidth) == inside)
    }

}
