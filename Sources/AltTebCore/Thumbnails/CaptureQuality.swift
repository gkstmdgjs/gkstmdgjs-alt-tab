import CoreGraphics

/// 찍은 그림에 내용이 있는가.
///
/// 창을 닫아도 창 객체를 남기는 앱이 있다(텔레그램). 그 창을 찍으면 호출도 성공하고 크기도
/// 맞지만 **내용이 지워진 단색 이미지**가 나온다. 성공 여부와 크기만으로는 멀쩡한 캡처와
/// 구분할 수 없어, 픽셀을 들여다보는 수밖에 없다.
///
/// 이걸 걸러 내지 않으면 미리보기에 회색 사각형이 뜨고, 사용자는 그것을 현재 상태로 읽는다.
enum CaptureQuality {
    /// 표본을 뜰 격자. 8×8이면 64점이라 단색 판별에 넉넉하고 한 번 축소로 끝난다.
    static let sampleSide = 8
    /// 채널별 최대·최소 차이가 이보다 작으면 단색으로 본다.
    /// 너무 낮게 잡으면 압축 잡음까지 내용으로 세고, 너무 높이면 옅은 화면을 빈 것으로 본다.
    static let contentThreshold = 8

    static func hasContent(_ image: CGImage) -> Bool {
        guard let samples = samples(of: image) else {
            // 판정할 수 없으면 있는 것으로 친다. 멀쩡한 그림을 버리는 쪽이 더 나쁘다.
            return true
        }
        return spread(of: samples) >= contentThreshold
    }

    /// 그림을 작은 격자로 축소해 픽셀을 읽어 온다. 축소 자체가 평균을 내주므로 표본이 고르다.
    private static func samples(of image: CGImage) -> [UInt8]? {
        let side = sampleSide
        let bytesPerPixel = 4
        var pixels = [UInt8](repeating: 0, count: side * side * bytesPerPixel)

        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = pixels.withUnsafeMutableBytes({ buffer -> CGContext? in
            CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * bytesPerPixel,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: bitmapInfo
            )
        }) else { return nil }

        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return pixels
    }

    /// 채널별로 가장 밝은 값과 어두운 값의 차이 중 가장 큰 것.
    ///
    /// 알파는 보지 않는다. 투명도만 다른 그림은 내용이 있다고 보기 어렵다.
    private static func spread(of pixels: [UInt8]) -> Int {
        var widest = 0
        for channel in 0..<3 {
            var lowest = UInt8.max
            var highest = UInt8.min
            for index in stride(from: channel, to: pixels.count, by: 4) {
                lowest = min(lowest, pixels[index])
                highest = max(highest, pixels[index])
            }
            widest = max(widest, Int(highest) - Int(lowest))
        }
        return widest
    }
}
