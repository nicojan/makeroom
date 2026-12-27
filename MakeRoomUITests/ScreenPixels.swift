import XCTest

/// The colours of a screenshot, read by a point on the screen: for what only the pixels can tell (a shade, a gap).
struct ScreenPixels {
    typealias Colour = (red: Int, green: Int, blue: Int)

    private let pixels: [UInt8]
    private let width: Int
    private let height: Int
    private let scale: CGFloat

    init?(_ screenshot: XCUIScreenshot) {
        let image = screenshot.image
        guard let cg = image.cgImage else { return nil }
        let width = cg.width, height = cg.height
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = raw.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        pixels = raw
        self.width = width
        self.height = height
        scale = image.scale
    }

    /// The colour at `point` (points, from the top left of the screen); nil off the screen.
    func colour(at point: CGPoint) -> Colour? {
        let x = Int(point.x * scale), y = Int(point.y * scale)
        guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
        let i = (y * width + x) * 4
        return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
    }

    /// The largest difference between two colours in any of red, green and blue (0 to 255).
    static func difference(_ a: Colour, _ b: Colour) -> Int {
        max(abs(a.red - b.red), abs(a.green - b.green), abs(a.blue - b.blue))
    }
}
