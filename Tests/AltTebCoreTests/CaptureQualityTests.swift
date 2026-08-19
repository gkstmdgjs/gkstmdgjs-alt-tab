import CoreGraphics
import Testing

@testable import AltTebCore

/// 내용 없는 캡처를 놓치면 미리보기에 회색 사각형이 뜨고, 반대로 멀쩡한 캡처를 버리면
/// 미리보기가 통째로 사라진다. 양쪽 다 조용히 잘못되므로 경계를 못 박아 둔다.
@Suite("캡처 내용 판정")
struct CaptureQualityTests {
    /// 각 픽셀 색을 직접 정해 그림을 만든다. `color`는 (x, y)를 받아 RGB를 돌려준다.
    private func makeImage(
        width: Int = 32,
        height: Int = 32,
        color: (Int, Int) -> (UInt8, UInt8, UInt8)
    ) -> CGImage {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (red, green, blue) = color(x, y)
                let offset = (y * width + x) * 4
                pixels[offset] = red
                pixels[offset + 1] = green
                pixels[offset + 2] = blue
            }
        }

        let context = pixels.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
        return context!.makeImage()!
    }

    @Test("단색 그림은 내용이 없다 — 내용이 지워진 창이 이렇게 나온다")
    func solidColourHasNoContent() {
        let grey = makeImage { _, _ in (128, 128, 128) }
        let white = makeImage { _, _ in (255, 255, 255) }
        let black = makeImage { _, _ in (0, 0, 0) }

        #expect(!CaptureQuality.hasContent(grey))
        #expect(!CaptureQuality.hasContent(white))
        #expect(!CaptureQuality.hasContent(black))
    }

    @Test("절반씩 색이 다르면 내용이 있다")
    func twoTonedImageHasContent() {
        let split = makeImage { x, _ in x < 16 ? (20, 20, 20) : (230, 230, 230) }

        #expect(CaptureQuality.hasContent(split))
    }

    @Test("한 채널만 달라도 내용으로 본다")
    func singleChannelDifferenceCounts() {
        let redOnly = makeImage { x, _ in (x < 16 ? 0 : 255, 100, 100) }

        #expect(CaptureQuality.hasContent(redOnly))
    }

    @Test("눈에 띄는 그라데이션은 내용이다")
    func gradientHasContent() {
        let gradient = makeImage { x, _ in
            let value = UInt8(x * 8)
            return (value, value, value)
        }

        #expect(CaptureQuality.hasContent(gradient))
    }

    @Test("임계보다 작은 차이는 내용으로 보지 않는다")
    func differenceBelowThresholdIsBlank() {
        // 임계(8)보다 작은 폭이라 압축 잡음 수준으로 본다.
        let almostFlat = makeImage { x, _ in
            let value = UInt8(128 + (x < 16 ? 0 : 3))
            return (value, value, value)
        }

        #expect(!CaptureQuality.hasContent(almostFlat))
    }

    @Test("표본 격자보다 작은 그림도 죽지 않고 판정한다")
    func tinyImagesAreHandled() {
        let onePixel = makeImage(width: 1, height: 1) { _, _ in (10, 10, 10) }
        let thinStrip = makeImage(width: 64, height: 1) { x, _ in (x < 32 ? 0 : 255, 0, 0) }

        #expect(!CaptureQuality.hasContent(onePixel))
        #expect(CaptureQuality.hasContent(thinStrip))
    }
}
