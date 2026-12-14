import SwiftUI

/// Where the goose's head and broom are at one moment. Angles in degrees; the hop in the art's own units (the goose is
/// 200 units tall). The art is the v8 mockup's (`docs/superpowers/specs/2026-12-12-goose-design.md`).
struct GoosePose: Equatable {
    /// The head and neck, turned about the base of the neck. Negative bends it down towards the ground.
    var head: Double
    /// The broom's angle in the beak, measured in the head's own frame, so the broom moves with the head.
    var broom: Double
    var hop: Double = 0

    static let stand = GoosePose(head: 0, broom: 37)
    /// Head down, broom swung to the ground in front.
    static let sweep = GoosePose(head: -45, broom: 155)

    /// The base of the neck, which the head turns about.
    static let neckBase = CGPoint(x: 80, y: 114)
    /// Where the beak holds the broom when the head is up: the broom's middle, so it is held at half its length.
    static let grip = CGPoint(x: 50, y: 43)

    /// Where the beak, and so the broom's grip, is in this pose.
    var gripPoint: CGPoint {
        let angle = head * .pi / 180
        let dx = Self.grip.x - Self.neckBase.x
        let dy = Self.grip.y - Self.neckBase.y
        return CGPoint(
            x: Self.neckBase.x + dx * cos(angle) - dy * sin(angle),
            y: Self.neckBase.y + dx * sin(angle) + dy * cos(angle))
    }
}

/// The goose's colours: the mockup's in light mode; in dark mode a lighter head and softer browns, so the black head
/// does not vanish into a black page.
struct GoosePalette {
    let dark: Color
    let leg: Color
    let body: Color
    let under: Color
    let chest: Color
    let wing: Color
    let beak: Color
    let cheek = Color.white
    let eye = Color.white

    static let light = GoosePalette(
        dark: Color(hex: 0x1F2326), leg: Color(hex: 0x545A61), body: Color(hex: 0xBDB2A9), under: Color(hex: 0xE4E7EA),
        chest: Color(hex: 0xE9ECEF), wing: Color(hex: 0x8A6549), beak: Color(hex: 0x4B5157))
    static let dark = GoosePalette(
        dark: Color(hex: 0x3B4149), leg: Color(hex: 0x6D737B), body: Color(hex: 0xA3978E), under: Color(hex: 0xC6CACF),
        chest: Color(hex: 0xD3D7DB), wing: Color(hex: 0x7D5B43), beak: Color(hex: 0x60666E))

    static func forScheme(_ scheme: ColorScheme) -> GoosePalette { scheme == .dark ? dark : light }
}

/// The shapes, in the mockup's units, parsed once.
enum GooseArt {
    static let legLeft = "M104 166 v34"
    static let legRight = "M130 166 v34"
    static let footLeft = "M110 198 q-16 0 -24 8 q2 4 8 4 h18 q4 -2 4 -6 q0 -6 -6 -6z"
    static let footRight = "M136 198 q-14 0 -22 8 q2 4 8 4 h16 q4 -2 4 -6 q0 -6 -6 -6z"
    static let tail = "M176 126 C192 120 206 122 216 130 C206 140 190 144 176 142 Z"
    static let body = "M70 132 C70 102 96 88 132 92 C168 96 190 116 188 142 C186 168 152 182 118 178 C88 174 70 160 70 132 Z"
    static let under = "M150 168 C166 166 182 156 186 142 C184 160 168 174 146 176 Z"
    static let wing = "M102 112 C124 98 160 100 180 120 C186 132 178 146 160 150 C134 154 110 144 100 130 C96 122 97 116 102 112 Z"
    static let neck = "M72 116 C66 94 62 70 66 50 C68 40 80 34 90 40 C94 58 92 86 98 108 C92 114 80 118 72 116 Z"
    static let cheek = "M76 47 C78 53 85 54 88 48 C90 42 88 35 84 33 C79 37 76 41 76 47 Z"
    static let beak = "M60 37 C52 37 44 41 40 46 C46 50 54 50 61 47 Z"
    static let bristles = "M80 -11 L114 -18 L116 18 L80 11 Z"
    static let bristleLines = "M86 -6 L112 -9 M86 0 L114 0 M86 6 L112 9"

    static let allPathSources = [
        legLeft, legRight, footLeft, footRight, tail, body, under, wing, neck, cheek, beak, bristles, bristleLines,
    ]

    struct Shapes {
        let legs: Path
        let feet: Path
        let tail: Path
        let body: Path
        let under: Path
        let wing: Path
        let neck: Path
        let cheek: Path
        let beak: Path
        let bristles: Path
        let bristleLines: Path
    }

    static let shapes: Shapes = {
        var legs = SVGPath.parse(legLeft)
        legs.addPath(SVGPath.parse(legRight))
        var feet = SVGPath.parse(footLeft)
        feet.addPath(SVGPath.parse(footRight))
        return Shapes(
            legs: legs, feet: feet, tail: SVGPath.parse(tail), body: SVGPath.parse(body), under: SVGPath.parse(under),
            wing: SVGPath.parse(wing), neck: SVGPath.parse(neck), cheek: SVGPath.parse(cheek), beak: SVGPath.parse(beak),
            bristles: SVGPath.parse(bristles), bristleLines: SVGPath.parse(bristleLines))
    }()

    /// The part of the art the goose's own layout covers (its body, legs and head, not the broom's far ends).
    static let footprint = CGRect(x: 40, y: 15, width: 176, height: 200)
    /// The part drawn: wide enough for the broom in every pose and the hop, which reach past the footprint on the left
    /// and top (a Canvas cuts off whatever falls outside it). `GooseTests` checks every frame of every move against it.
    static let canvas = CGRect(x: -95, y: -52, width: 320, height: 275)

    /// The broom's outermost points (both ends of the pole, the bristles' corners) in the art's units for `pose`.
    static func broomOutline(_ pose: GoosePose) -> [CGPoint] {
        let local: [CGPoint] = [
            CGPoint(x: -78, y: -3), CGPoint(x: -78, y: 3), CGPoint(x: 116, y: 18), CGPoint(x: 116, y: -18),
            CGPoint(x: 114, y: -18), CGPoint(x: 80, y: -11), CGPoint(x: 80, y: 11),
        ]
        let transform = CGAffineTransform(translationX: 0, y: -pose.hop)
            .translatedBy(x: GoosePose.neckBase.x, y: GoosePose.neckBase.y)
            .rotated(by: pose.head * .pi / 180)
            .translatedBy(x: -GoosePose.neckBase.x, y: -GoosePose.neckBase.y)
            .translatedBy(x: GoosePose.grip.x, y: GoosePose.grip.y)
            .rotated(by: pose.broom * .pi / 180)
        return local.map { $0.applying(transform) }
    }

    /// How far the broom of a goose `height` points tall reaches above the top of its frame in `pose`, the pole's
    /// round end included (zero when it stays inside).
    static func broomRise(_ pose: GoosePose, height: CGFloat) -> CGFloat {
        let poleRadius: CGFloat = 3
        let top = (broomOutline(pose).map(\.y).min() ?? footprint.minY) - poleRadius
        return max(0, (footprint.minY - top) * height / footprint.height)
    }

    /// Draws the goose in `pose` into a context already scaled to the art's units, with (0, 0) at the art's origin.
    static func draw(_ pose: GoosePose, eyeOpen: Bool, palette: GoosePalette, in context: GraphicsContext) {
        let s = shapes
        // The shadow stays on the ground and shrinks as the goose leaves it.
        let lift = min(pose.hop / 20, 1)
        let shadowWidth = 112 * (1 - 0.3 * lift)
        context.fill(
            Path(ellipseIn: CGRect(x: 122 - shadowWidth / 2, y: 205, width: shadowWidth, height: 10)),
            with: .color(.black.opacity(0.08)))

        var goose = context
        goose.translateBy(x: 0, y: -pose.hop)
        goose.stroke(s.legs, with: .color(palette.leg), style: StrokeStyle(lineWidth: 10, lineCap: .round))
        goose.fill(s.feet, with: .color(palette.leg))
        goose.fill(s.tail, with: .color(palette.dark))
        goose.fill(s.body, with: .color(palette.body))
        goose.fill(s.under, with: .color(palette.under))
        goose.fill(Path(ellipseIn: CGRect(x: 63, y: 97, width: 50, height: 62)), with: .color(palette.chest))
        goose.fill(s.wing, with: .color(palette.wing))

        var head = goose
        head.translateBy(x: GoosePose.neckBase.x, y: GoosePose.neckBase.y)
        head.rotate(by: .degrees(pose.head))
        head.translateBy(x: -GoosePose.neckBase.x, y: -GoosePose.neckBase.y)
        head.fill(s.neck, with: .color(palette.dark))
        head.fill(Path(ellipseIn: CGRect(x: 56, y: 25, width: 36, height: 30)), with: .color(palette.dark))
        head.fill(s.cheek, with: .color(palette.cheek))
        let eyeHeight = eyeOpen ? 5.2 : 0.9
        head.fill(Path(ellipseIn: CGRect(x: 60.4, y: 34 - eyeHeight / 2, width: 5.2, height: eyeHeight)), with: .color(palette.eye))

        var broom = head
        broom.translateBy(x: GoosePose.grip.x, y: GoosePose.grip.y)
        broom.rotate(by: .degrees(pose.broom))
        var pole = Path()
        pole.move(to: CGPoint(x: -78, y: 0))
        pole.addLine(to: CGPoint(x: 76, y: 0))
        broom.stroke(pole, with: .color(Color(hex: 0xA8743F)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        broom.fill(Path(roundedRect: CGRect(x: 72, y: -8, width: 9, height: 16), cornerRadius: 2), with: .color(Color(hex: 0x8A5A2B)))
        broom.fill(s.bristles, with: .color(Color(hex: 0xE3B85C)))
        broom.stroke(s.bristleLines, with: .color(Color(hex: 0xC99A3E)), lineWidth: 2)

        // The beak goes over the pole, so the goose holds it in its beak rather than in front of its face.
        head.fill(s.beak, with: .color(palette.beak))
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
