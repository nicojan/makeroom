import MakeRoomCore
import SwiftUI

/// Each deck's colour and symbol, so the deck in use is recognisable at a glance (swipe-first design, Colour). System
/// hues only, so light and dark mode and Increase Contrast come for free. The hue marks the icon disc, the tile's soft
/// tint and the deck button's dot; words on a tint stay the primary label colour, never coloured text.
enum DeckStyle {
    /// By year, and each year or month in it.
    static let periodHue = Color.green
    static let periodSymbol = "calendar"

    static func hue(_ saved: SavedDeck) -> Color {
        switch saved {
        case .biggestFirst: .orange
        case .biggestVideos: .purple
        case .surprise: .pink
        case .period: periodHue
        }
    }

    static func symbol(_ saved: SavedDeck) -> String {
        switch saved {
        case .biggestFirst: "arrow.up.circle.fill"
        case .biggestVideos: "video.fill"
        case .surprise: "sparkles"
        case .period: periodSymbol
        }
    }

    /// How strongly a tile is tinted: a little more in dark mode, where a faint tint over black barely shows.
    /// `DeckStyleTests` checks that the words on it keep at least 4.5:1 contrast at these values.
    static func tintOpacity(_ scheme: ColorScheme) -> Double {
        scheme == .dark ? 0.22 : 0.14
    }

    /// "Not sure, skip" and "See it bigger": a grey button with words in the label colour, because the button's own
    /// grey on grey is hard to read (`DeckStyleTests`).
    static let quietTint = Color.secondary
    static let quietWords = Color.primary
}
