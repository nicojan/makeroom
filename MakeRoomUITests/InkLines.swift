import XCTest

/// Reads the lines of text drawn in part of a screenshot: where each line's ink starts on the left. A wrapped `Text`
/// has the same frame whichever way its lines are aligned, so only the pixels tell left from right alignment.
enum InkLines {
    struct Line {
        /// In points, from the top of the screen.
        let top: CGFloat
        let bottom: CGFloat
        /// In points, from the left of the screen: the first ink in the line.
        let left: CGFloat
    }

    /// The lines of ink inside `rect` (points), against the colour found at `background` (points). Lines thinner than
    /// `minHeight` points (separators, specks) are left out.
    static func lines(in screenshot: XCUIScreenshot, rect: CGRect, background: CGPoint, minHeight: CGFloat = 6) -> [Line] {
        let image = screenshot.image
        guard let cg = image.cgImage else { return [] }
        let scale = image.scale
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return [] }
        func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let i = (y * width + x) * 4
            return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
        }
        let bg = pixel(min(width - 1, Int(background.x * scale)), min(height - 1, Int(background.y * scale)))
        func ink(_ x: Int, _ y: Int) -> Bool {
            let p = pixel(x, y)
            return abs(p.0 - bg.0) + abs(p.1 - bg.1) + abs(p.2 - bg.2) > 90
        }
        let x0 = max(0, Int(rect.minX * scale)), x1 = min(width, Int(rect.maxX * scale))
        let y0 = max(0, Int(rect.minY * scale)), y1 = min(height, Int(rect.maxY * scale))
        guard x1 > x0, y1 > y0 else { return [] }

        var result: [Line] = []
        var start: Int?
        var left = Int.max
        for y in y0...y1 {
            let first = y < y1 ? (x0..<x1).first { ink($0, y) } : nil
            if let first {
                if start == nil { start = y }
                left = min(left, first)
            } else if let top = start {
                if CGFloat(y - top) / scale >= minHeight {
                    result.append(Line(top: CGFloat(top) / scale, bottom: CGFloat(y) / scale, left: CGFloat(left) / scale))
                }
                start = nil
                left = Int.max
            }
        }
        return result
    }
}
