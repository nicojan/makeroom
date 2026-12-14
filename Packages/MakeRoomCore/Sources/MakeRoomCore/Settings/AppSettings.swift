import Foundation

public struct SavedShortcut: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let query: ItemQuery

    public init(id: UUID = UUID(), name: String, query: ItemQuery) {
        self.id = id
        self.name = name
        self.query = query
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var planBytes: Int64? = nil
    public var role: SharedRole? = nil
    public var defaultLibrary: LibraryFilter? = nil
    public var skipFavouritesInDecks = true
    public var autoplayOnCellular = false
    public var savedShortcuts: [SavedShortcut] = []
    public var hasSeenFirstAddMessage = false
    /// How many decks have shown the swipe hint (`SwipeHint`).
    public var swipeHintsShown = 0
    /// The deck to open next time; nil on first launch.
    public var lastDeck: SavedDeck? = nil

    public static let planTiers: [Int64] = [
        50_000_000_000, 200_000_000_000, 2_000_000_000_000, 6_000_000_000_000, 12_000_000_000_000,
    ]

    public init() {}

    /// Tolerates missing keys so settings saved by an older version still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        planBytes = try c.decodeIfPresent(Int64.self, forKey: .planBytes)
        role = try c.decodeIfPresent(SharedRole.self, forKey: .role)
        defaultLibrary = try c.decodeIfPresent(LibraryFilter.self, forKey: .defaultLibrary)
        skipFavouritesInDecks = try c.decodeIfPresent(Bool.self, forKey: .skipFavouritesInDecks) ?? true
        autoplayOnCellular = try c.decodeIfPresent(Bool.self, forKey: .autoplayOnCellular) ?? false
        savedShortcuts = (try c.decodeIfPresent([Lossy<SavedShortcut>].self, forKey: .savedShortcuts) ?? [])
            .compactMap(\.value)
        hasSeenFirstAddMessage = try c.decodeIfPresent(Bool.self, forKey: .hasSeenFirstAddMessage) ?? false
        swipeHintsShown = try c.decodeIfPresent(Int.self, forKey: .swipeHintsShown) ?? 0
        lastDeck = (try? c.decodeIfPresent(SavedDeck.self, forKey: .lastDeck)) ?? nil
    }
}

/// Decodes to nil instead of throwing, so one bad element does not fail the whole array.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
