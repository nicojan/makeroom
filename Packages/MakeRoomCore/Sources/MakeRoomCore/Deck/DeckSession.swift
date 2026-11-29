import Foundation

public enum CardAction: Hashable, Sendable { case delete, keep, skip }

public struct DeckStep: Hashable, Sendable {
    public let itemID: String
    public let action: CardAction
    /// The decision the item had before this step; undo puts it back exactly.
    public let previous: Decision?

    public init(itemID: String, action: CardAction, previous: Decision?) {
        self.itemID = itemID
        self.action = action
        self.previous = previous
    }
}

/// A one-by-one pass over a fixed list of cards. Every method returns a new session.
public struct DeckSession: Sendable {
    private struct Entry: Sendable {
        let step: DeckStep
        let position: Int
        let bytes: Int64
        let sharedOthers: Bool
    }

    private let cards: [LibraryItem]
    private let cursor: Int
    private let history: [Entry]

    public init(cards: [LibraryItem], decisions: DecisionStore) {
        self.init(cards: cards.filter { decisions.decision(for: $0.id) == nil }, cursor: 0, history: [])
    }

    private init(cards: [LibraryItem], cursor: Int, history: [Entry]) {
        self.cards = cards
        self.cursor = cursor
        self.history = history
    }

    public var current: LibraryItem? { cards.indices.contains(cursor) ? cards[cursor] : nil }
    public var position: Int { cursor }
    public var count: Int { cards.count }
    public var seen: Int { cursor }
    public var steps: [DeckStep] { history.map(\.step) }

    /// What this deck has put on the delete list so far (net of undo).
    public var addedThisDeck: Tally {
        history.filter { $0.step.action == .delete }
            .reduce(Tally.zero) { Tally(count: $0.count + 1, bytes: $0.bytes + $1.bytes) }
    }

    /// Nil when there is no card, or when deleting before the card has loaded.
    public func deciding(_ action: CardAction, loaded: Bool, at date: Date, decisions: DecisionStore) -> (DeckSession, DecisionStore)? {
        guard let card = current, loaded || action != .delete else { return nil }
        let updated: DecisionStore
        switch action {
        case .delete: updated = decisions.settingOnList([card.id], at: date)
        case .keep: updated = decisions.settingKept([card.id], at: date)
        case .skip: updated = decisions
        }
        let entry = Entry(
            step: DeckStep(itemID: card.id, action: action, previous: decisions.decision(for: card.id)),
            position: cursor, bytes: card.primaryBytes, sharedOthers: card.scope == .sharedOthers
        )
        return (DeckSession(cards: cards, cursor: cursor + 1, history: history + [entry]), updated)
    }

    /// Nil when nothing has been decided yet.
    public func undoing(decisions: DecisionStore) -> (DeckSession, DecisionStore)? {
        guard let last = history.last else { return nil }
        let restored = decisions.restoring(last.step.itemID, to: last.step.previous)
        return (DeckSession(cards: cards, cursor: last.position, history: Array(history.dropLast())), restored)
    }

    /// Moves past cards whose photo has been deleted elsewhere since the deck was built.
    public func skippingVanished(existing: Set<String>) -> DeckSession {
        var next = cursor
        while next < cards.count, !existing.contains(cards[next].id) { next += 1 }
        return next == cursor ? self : DeckSession(cards: cards, cursor: next, history: history)
    }

    /// True for the first delete of someone else's shared photo in this deck, unless the person opted out.
    public func needsSharedWarning(for item: LibraryItem, dontAskThisDeck: Bool) -> Bool {
        guard item.scope == .sharedOthers, !dontAskThisDeck else { return false }
        return !history.contains { $0.step.action == .delete && $0.sharedOthers }
    }
}
