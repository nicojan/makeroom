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
///
/// Someone else's shared photo needs the shared-photo warning every time it is about to be deleted. The UI calls
/// `markingSharedWarningShown()` only when the person chooses "Don't ask again this deck"; from then on
/// `needsSharedWarning` is false for the rest of the deck, and undo does not switch the warning back on.
public struct DeckSession: Sendable {
    private struct Entry: Sendable {
        let step: DeckStep
        let position: Int
        let bytes: Int64
    }

    private let cards: [LibraryItem]
    private let cursor: Int
    private let history: [Entry]
    private let hasWarnedShared: Bool

    public init(cards: [LibraryItem], decisions: DecisionStore) {
        self.init(
            cards: cards.filter { decisions.decision(for: $0.id) == nil }, cursor: 0, history: [], hasWarnedShared: false
        )
    }

    private init(cards: [LibraryItem], cursor: Int, history: [Entry], hasWarnedShared: Bool) {
        self.cards = cards
        self.cursor = cursor
        self.history = history
        self.hasWarnedShared = hasWarnedShared
    }

    private func moved(to cursor: Int, history: [Entry]) -> DeckSession {
        DeckSession(cards: cards, cursor: cursor, history: history, hasWarnedShared: hasWarnedShared)
    }

    public var current: LibraryItem? { cards.indices.contains(cursor) ? cards[cursor] : nil }
    public var position: Int { cursor }
    public var count: Int { cards.count }
    public var seen: Int { cursor }
    public var steps: [DeckStep] { history.map(\.step) }

    /// What this deck has put on the delete list so far (net of undo), whatever became of it since.
    public var addedThisDeck: Tally {
        Self.tally(history.filter { $0.step.action == .delete })
    }

    /// The part of `addedThisDeck` that is still on the delete list: not deleted for real, not taken off.
    public func listedThisDeck(decisions: DecisionStore, existing: Set<String>) -> Tally {
        Self.tally(history.filter { entry in
            guard entry.step.action == .delete, existing.contains(entry.step.itemID),
                  case .onList? = decisions.decision(for: entry.step.itemID) else { return false }
            return true
        })
    }

    private static func tally(_ entries: [Entry]) -> Tally {
        entries.reduce(Tally.zero) { Tally(count: $0.count + 1, bytes: $0.bytes + $1.bytes) }
    }

    /// The step undo would take back: the latest one whose item is still in the library.
    public func lastUndoable(existing: Set<String>) -> DeckStep? {
        history.last { existing.contains($0.step.itemID) }?.step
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
            position: cursor, bytes: card.primaryBytes
        )
        return (moved(to: cursor + 1, history: history + [entry]), updated)
    }

    /// Nil when there is nothing to take back. Steps after the latest one whose item is in `existing` are dropped:
    /// their items left the library, so there is no card to go back to. Nil `existing` counts every item as there.
    public func undoing(decisions: DecisionStore, existing: Set<String>? = nil) -> (DeckSession, DecisionStore)? {
        guard let index = history.lastIndex(where: { existing?.contains($0.step.itemID) ?? true }) else { return nil }
        let last = history[index]
        let restored = last.step.action == .skip
            ? decisions
            : decisions.restoring(last.step.itemID, to: last.step.previous)
        return (moved(to: last.position, history: Array(history.prefix(index))), restored)
    }

    /// Moves past cards whose photo has been deleted elsewhere since the deck was built.
    public func skippingVanished(existing: Set<String>) -> DeckSession {
        var next = cursor
        while next < cards.count, !existing.contains(cards[next].id) { next += 1 }
        return next == cursor ? self : moved(to: next, history: history)
    }

    /// The next `limit` cards after the one on screen.
    public func upcoming(_ limit: Int) -> [LibraryItem] {
        Array(cards.dropFirst(cursor + 1).prefix(limit))
    }

    /// The deck grew (Ruling 58.3): a Biggest first deck opened during the first scan is rebuilt as bigger items
    /// arrive. Everything up to and including the card on screen stays as it is, so the person's card never changes
    /// and undo still works; what comes after it becomes `newCards`, minus the cards already passed or on screen and
    /// anything decided since.
    public func replacingUpcoming(with newCards: [LibraryItem], decisions: DecisionStore) -> DeckSession {
        let kept = Array(cards.prefix(min(cursor + 1, cards.count)))
        let keptIDs = Set(kept.map(\.id))
        let ahead = newCards.filter { !keptIDs.contains($0.id) && decisions.decision(for: $0.id) == nil }
        return DeckSession(cards: kept + ahead, cursor: cursor, history: history, hasWarnedShared: hasWarnedShared)
    }

    /// True for someone else's shared photo, until the warning has been switched off for this deck.
    public func needsSharedWarning(for item: LibraryItem) -> Bool {
        item.scope == .sharedOthers && !hasWarnedShared
    }

    /// Switch the shared-photo warning off for the rest of this deck ("Don't ask again this deck"). Undo does not
    /// clear it.
    public func markingSharedWarningShown() -> DeckSession {
        DeckSession(cards: cards, cursor: cursor, history: history, hasWarnedShared: true)
    }
}
