import MakeRoomCore
import SwiftUI
import Testing
import UIKit
@testable import MakeRoom

/// One colour and one symbol per deck, and words on a tinted tile that stay easy to read in every appearance.
@Suite struct DeckStyleTests {
    private static let decks: [SavedDeck] = [
        .biggestFirst, .biggestVideos, .surprise, .period(PeriodKey(year: 2021, month: nil)),
    ]

    @Test func everyDeckHasItsOwnHue() {
        let hues = Self.decks.map(DeckStyle.hue)
        #expect(Set(hues).count == Self.decks.count)
        #expect(hues == [.orange, .purple, .pink, .green])
    }

    @Test func aMonthIsTheSameColourAsAYear() {
        #expect(DeckStyle.hue(.period(PeriodKey(year: 2021, month: 7))) == DeckStyle.hue(.period(PeriodKey(year: 2021, month: nil))))
        #expect(DeckStyle.symbol(.period(PeriodKey(year: 2021, month: 7))) == "calendar")
    }

    @Test func everyDeckHasASymbolThatExists() {
        let symbols = Self.decks.map(DeckStyle.symbol)
        #expect(symbols == ["arrow.up.circle.fill", "video.fill", "sparkles", "calendar"])
        for symbol in symbols { #expect(UIImage(systemName: symbol) != nil, "\(symbol)") }
    }

    @Test func theTintIsSofterInLightModeThanInDark() {
        #expect(DeckStyle.tintOpacity(.light) == 0.14)
        #expect(DeckStyle.tintOpacity(.dark) == 0.22)
    }

    /// A tile's words (`.primary`, both lines) on the hue's tint over the grouped background, in light and dark, with
    /// and without Increase Contrast: at least 4.5 to 1 everywhere (WCAG AA for body text). The secondary grey is
    /// measured too, to show why the tile does not use it (about 3 to 1 on the light tints).
    @Test func wordsOnATileStayReadable() {
        var report: [String] = []
        for deck in Self.decks {
            for style in [UIUserInterfaceStyle.light, .dark] {
                for contrast in [UIAccessibilityContrast.normal, .high] {
                    let traits = UITraitCollection { $0.userInterfaceStyle = style; $0.accessibilityContrast = contrast }
                    let scheme: ColorScheme = style == .dark ? .dark : .light
                    let hue = RGBA(UIColor(DeckStyle.hue(deck)).resolvedColor(with: traits))
                    let ground = RGBA(UIColor.systemGroupedBackground.resolvedColor(with: traits))
                    let tile = hue.withAlpha(DeckStyle.tintOpacity(scheme)).over(ground)
                    let title = RGBA(UIColor.label.resolvedColor(with: traits)).over(tile).contrast(with: tile)
                    let grey = RGBA(UIColor.secondaryLabel.resolvedColor(with: traits)).over(tile).contrast(with: tile)
                    report.append(String(format: "%@ %@%@ tile %@ label %.2f (secondary grey %.2f)", "\(deck)",
                                         style == .dark ? "dark" : "light", contrast == .high ? "+IC" : "", tile.hex, title, grey))
                    #expect(title >= 4.5, "\(deck) \(style.rawValue) \(contrast.rawValue): \(title)")
                }
            }
        }
        print("DECKSTYLE-CONTRAST\n" + report.joined(separator: "\n"))
    }

    /// "Not sure, skip" and "See it bigger" on the deck's ground. How strongly a bordered button paints its tint is the
    /// system's choice, so a range around it is checked.
    @Test func wordsOnAQuietButtonStayReadable() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            for contrast in [UIAccessibilityContrast.normal, .high] {
                let traits = UITraitCollection { $0.userInterfaceStyle = style; $0.accessibilityContrast = contrast }
                let ground = RGBA(UIColor.systemGroupedBackground.resolvedColor(with: traits))
                let tint = RGBA(UIColor(DeckStyle.quietTint).resolvedColor(with: traits))
                let words = RGBA(UIColor(DeckStyle.quietWords).resolvedColor(with: traits))
                for strength in [0.1, 0.15, 0.2, 0.3] {
                    let button = tint.withAlpha(strength).over(ground)
                    let ratio = words.over(button).contrast(with: button)
                    #expect(ratio >= 4.5, "\(style.rawValue) \(contrast.rawValue) \(strength): \(ratio)")
                }
            }
        }
    }

    @Test func theHuesFollowLightAndDarkMode() {
        // A hue that did not adapt would be measured above with one colour for both appearances.
        let light = UITraitCollection(userInterfaceStyle: .light)
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        for deck in Self.decks {
            let color = UIColor(DeckStyle.hue(deck))
            #expect(RGBA(color.resolvedColor(with: light)) != RGBA(color.resolvedColor(with: dark)), "\(deck)")
        }
    }
}

/// An sRGB colour, for compositing and the WCAG contrast ratio.
private struct RGBA: Equatable {
    let r: Double, g: Double, b: Double, a: Double

    init(r: Double, g: Double, b: Double, a: Double) { (self.r, self.g, self.b, self.a) = (r, g, b, a) }

    init(_ color: UIColor) {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(r: Double(r), g: Double(g), b: Double(b), a: Double(a))
    }

    func withAlpha(_ alpha: Double) -> RGBA { RGBA(r: r, g: g, b: b, a: a * alpha) }

    /// This colour painted over an opaque `ground`.
    func over(_ ground: RGBA) -> RGBA {
        RGBA(r: r * a + ground.r * (1 - a), g: g * a + ground.g * (1 - a), b: b * a + ground.b * (1 - a), a: 1)
    }

    var luminance: Double {
        func channel(_ c: Double) -> Double {
            let clamped = min(max(c, 0), 1)
            return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    func contrast(with other: RGBA) -> Double {
        let (high, low) = (max(luminance, other.luminance), min(luminance, other.luminance))
        return (high + 0.05) / (low + 0.05)
    }

    var hex: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}
