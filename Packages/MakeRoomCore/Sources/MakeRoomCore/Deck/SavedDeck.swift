import Foundation

/// The deck the app opens to next time; saved in settings.
public enum SavedDeck: Codable, Hashable, Sendable {
    case biggestFirst, biggestVideos, surprise, period(PeriodKey)

    public static let firstLaunch: SavedDeck = .biggestFirst

    /// `.biggestVideos` is Biggest first with `videosOnly` set, so it maps to `.biggestFirst`.
    public func kind(seed: UInt64) -> DeckKind {
        switch self {
        case .biggestFirst, .biggestVideos: .biggestFirst
        case .surprise: .surprise(seed: seed)
        case .period(let key): .period(key)
        }
    }

    public var videosOnly: Bool {
        if case .biggestVideos = self { true } else { false }
    }

    /// Falls back to Biggest first when the saved deck would be empty.
    public func orFallback(hasItems: Bool) -> SavedDeck {
        hasItems ? self : .biggestFirst
    }
}
