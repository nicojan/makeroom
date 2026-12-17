import Testing
import Foundation
@testable import MakeRoomCore

private func session(_ count: Int = 5) -> DeckSession {
    DeckSession(cards: (0..<count).map { item("c\($0)", bytes: Int64(($0 + 1) * 10)) }, decisions: .empty)
}

@Test func test_deckSkipsVanishedItems() {
    let skipped = session().skippingVanished(existing: ["c1", "c2", "c3", "c4"])
    #expect(skipped.current?.id == "c1")
    #expect(skipped.position == 1)
    #expect(session().skippingVanished(existing: []).current == nil)
}

@Test func test_cannotDecideBeforeLoaded() {
    let deck = session()
    #expect(deck.deciding(.delete, loaded: false, at: queryNow, decisions: .empty) == nil)
    #expect(deck.deciding(.skip, loaded: false, at: queryNow, decisions: .empty) != nil)
    #expect(deck.deciding(.keep, loaded: false, at: queryNow, decisions: .empty) != nil)
}

@Test func test_deleteAddsToListAndTally() throws {
    let (next, decisions) = try #require(session().deciding(.delete, loaded: true, at: queryNow, decisions: .empty))
    #expect(decisions.decision(for: "c0") == .onList(since: queryNow))
    #expect(next.addedThisDeck == Tally(count: 1, bytes: 10))
    #expect(next.position == 1)
    #expect(next.seen == 1)
    #expect(next.count == 5)
}

@Test func test_undoRestoresPreviousDecisionAndPosition() throws {
    let (next, decisions) = try #require(session().deciding(.keep, loaded: true, at: queryNow, decisions: .empty))
    #expect(decisions.decision(for: "c0") == .kept(since: queryNow))
    let (back, restored) = try #require(next.undoing(decisions: decisions))
    #expect(restored.decision(for: "c0") == nil)
    #expect(back.position == 0)
    #expect(back.current?.id == "c0")
    #expect(session().undoing(decisions: .empty) == nil)
}

@Test func test_undoRestoresExactEarlierDecision() throws {
    let earlier = Date(timeIntervalSince1970: 5)
    let start = DecisionStore.empty.settingKept(["c0"], at: earlier)
    let (next, decisions) = try #require(session().deciding(.delete, loaded: true, at: queryNow, decisions: start))
    let (back, restored) = try #require(next.undoing(decisions: decisions))
    #expect(restored.decision(for: "c0") == .kept(since: earlier))
    #expect(back.addedThisDeck == .zero)
}

@Test func test_unlimitedUndo() throws {
    var deck = session()
    var decisions = DecisionStore.empty
    let actions: [CardAction] = [.delete, .keep, .skip, .delete, .keep]
    for action in actions {
        let result = try #require(deck.deciding(action, loaded: true, at: queryNow, decisions: decisions))
        (deck, decisions) = result
    }
    #expect(deck.current == nil)
    for _ in actions {
        let result = try #require(deck.undoing(decisions: decisions))
        (deck, decisions) = result
    }
    #expect(deck.position == 0)
    #expect(decisions == .empty)
    #expect(deck.addedThisDeck == .zero)
    #expect(deck.undoing(decisions: decisions) == nil)
}

@Test func test_undoAfterVanishedSkipReturnsToDecidedCard() throws {
    var deck = session()
    var decisions = DecisionStore.empty
    (deck, decisions) = try #require(deck.deciding(.keep, loaded: true, at: queryNow, decisions: decisions))
    deck = deck.skippingVanished(existing: ["c0", "c2", "c3", "c4"])
    #expect(deck.current?.id == "c2")
    (deck, decisions) = try #require(deck.undoing(decisions: decisions))
    #expect(deck.current?.id == "c0")
    #expect(decisions == .empty)
}

@Test func test_sharedWarningOncePerDeck() throws {
    let shared = item("sh", bytes: 5, scope: .sharedOthers)
    let mine = item("me", bytes: 5)
    let deck = DeckSession(cards: [shared, item("x", bytes: 1, scope: .sharedOthers), mine], decisions: .empty)
    #expect(deck.needsSharedWarning(for: shared))
    #expect(!deck.needsSharedWarning(for: mine))
    let warned = deck.markingSharedWarningShown()
    #expect(!warned.needsSharedWarning(for: shared))
}

@Test func test_sharedWarningSurvivesUndo() throws {
    let other = item("x", bytes: 1, scope: .sharedOthers)
    let deck = DeckSession(cards: [item("sh", bytes: 5, scope: .sharedOthers), other], decisions: .empty)
    let warned = deck.markingSharedWarningShown()
    let (deleted, decisions) = try #require(warned.deciding(.delete, loaded: true, at: queryNow, decisions: .empty))
    let (undone, restored) = try #require(deleted.undoing(decisions: decisions))
    #expect(restored == .empty)
    #expect(!undone.needsSharedWarning(for: other))
    let (again, _) = try #require(undone.deciding(.delete, loaded: true, at: queryNow, decisions: restored))
    #expect(!again.needsSharedWarning(for: other))
}

@Test func test_undoingSkipLeavesDecisionStoreUntouched() throws {
    let earlier = Date(timeIntervalSince1970: 5)
    let store = DecisionStore.empty.settingKept(["other"], at: earlier)
    let (next, afterSkip) = try #require(session().deciding(.skip, loaded: true, at: queryNow, decisions: store))
    #expect(afterSkip == store)
    // The person keeps the skipped card elsewhere before undoing the skip; undo must not erase that.
    let keptElsewhere = afterSkip.settingKept(["c0"], at: earlier)
    let (back, restored) = try #require(next.undoing(decisions: keptElsewhere))
    #expect(restored == keptElsewhere)
    #expect(restored.decision(for: "c0") == .kept(since: earlier))
    #expect(back.position == 0)
}

@Test func test_undoDropsStepsWhoseItemIsGone() throws {
    var deck = session()
    var decisions = DecisionStore.empty
    for action in [CardAction.keep, .delete, .delete] {
        (deck, decisions) = try #require(deck.deciding(action, loaded: true, at: queryNow, decisions: decisions))
    }
    let (back, restored) = try #require(deck.undoing(decisions: decisions, existing: ["c0", "c3", "c4"]))
    #expect(back.current?.id == "c0")
    #expect(back.steps.isEmpty)
    #expect(restored.decision(for: "c0") == nil)
    #expect(deck.undoing(decisions: decisions, existing: ["c3", "c4"]) == nil)
}
