import SwiftUI

/// Turns the path data of the goose's SVG mockup into a SwiftUI `Path`, so the art in the app is the art Nico chose,
/// point for point. Only the commands the goose uses: M, L, H, V, C, Q and Z, absolute and relative.
enum SVGPath {
    /// The path, or an empty one when the data is malformed: the art is fixed in code, so a mistake shows as a
    /// missing shape in the tests, never as a crash.
    static func parse(_ data: String) -> Path {
        var tokens = Tokens(data)
        var path = Path()
        var current = CGPoint.zero
        var start = CGPoint.zero
        var command: Character?

        while let next = tokens.peek() {
            if case .command(let letter) = next {
                tokens.advance()
                command = letter
                if letter == "Z" || letter == "z" {
                    path.closeSubpath()
                    current = start
                    continue
                }
            } else if command == nil {
                return Path()
            }
            guard let letter = command else { return Path() }
            let relative = letter.isLowercase
            func point() -> CGPoint? {
                guard let x = tokens.number(), let y = tokens.number() else { return nil }
                return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
            }
            switch letter.uppercased().first {
            case "M":
                guard let p = point() else { return Path() }
                path.move(to: p)
                current = p
                start = p
                // Further pairs after a move are lines (SVG's rule).
                command = relative ? "l" : "L"
            case "L":
                guard let p = point() else { return Path() }
                path.addLine(to: p)
                current = p
            case "H":
                guard let x = tokens.number() else { return Path() }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
            case "V":
                guard let y = tokens.number() else { return Path() }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
            case "C":
                guard let c1 = point(), let c2 = point(), let p = point() else { return Path() }
                path.addCurve(to: p, control1: c1, control2: c2)
                current = p
            case "Q":
                guard let c = point(), let p = point() else { return Path() }
                path.addQuadCurve(to: p, control: c)
                current = p
            default:
                return Path()
            }
        }
        return path
    }
}

private enum Token: Equatable {
    case command(Character)
    case number(CGFloat)
}

private struct Tokens {
    private let items: [Token]
    private var index = 0

    init(_ data: String) {
        var items: [Token] = []
        var number = ""
        func flush() {
            guard !number.isEmpty else { return }
            // A number that does not read ("-", "1e") makes the path invalid, rather than shifting every pair after it.
            if let value = Double(number) { items.append(.number(CGFloat(value))) } else { items.append(.command("?")) }
            number = ""
        }
        for char in data {
            switch char {
            case "0"..."9":
                number.append(char)
            case ".":
                // A second point starts a new number (".5.5" is two numbers).
                if number.contains(".") && !number.contains("e") { flush() }
                number.append(char)
            case "-", "+":
                // A sign starts a new number, unless it belongs to an exponent.
                if let last = number.last, last == "e" || last == "E" { number.append(char) } else {
                    flush()
                    number.append(char)
                }
            case "e", "E":
                number.append(char)
            case "M", "m", "L", "l", "H", "h", "V", "v", "C", "c", "Q", "q", "Z", "z":
                flush()
                items.append(.command(char))
            case " ", ",", "\n", "\t":
                flush()
            default:
                // Anything else (a command the goose does not use, or a typo) makes the whole path invalid.
                flush()
                items.append(.command("?"))
            }
        }
        flush()
        self.items = items
    }

    func peek() -> Token? { index < items.count ? items[index] : nil }
    mutating func advance() { index += 1 }

    mutating func number() -> CGFloat? {
        guard case .number(let value) = peek() else { return nil }
        index += 1
        return value
    }
}
