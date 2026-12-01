import Foundation
import Testing
@testable import MakeRoomCore

// Ruling 58.3: a Biggest first deck opened during the first scan grows as bigger items arrive, without ever changing
// the card on screen or the cards already decided.

private func cards(_ ids: [String]) -> [LibraryItem] { ids.map { item($0, bytes: 10) } }

@Test func test_growthKeepsHistoryAndCurrentAndReplacesWhatIsAhead() throws {
    let start = DeckSession(cards: cards(["a", "b", "c"]), decisions: .empty)
    let (moved, decisions) = try #require(start.deciding(.keep, loaded: true, at: queryNow, decisions: .empty))
    #expect(moved.current?.id == "b")
    let grown = moved.replacingUpcoming(with: cards(["z", "a", "y", "b", "c"]), decisions: decisions)
    #expect(grown.current?.id == "b", "the card on screen never changes")
    #expect(grown.position == 1)
    #expect(grown.count == 5)
    #expect(grown.upcoming(5).map(\.id) == ["z", "y", "c"], "decided and on-screen cards are not repeated")
    let (back, restored) = try #require(grown.undoing(decisions: decisions))
    #expect(back.current?.id == "a", "undo still goes back")
    #expect(restored.decision(for: "a") == nil)
}

@Test func test_growthDropsCardsThatAreNoLongerAheadInTheNewList() {
    let start = DeckSession(cards: cards(["a", "b", "c"]), decisions: .empty)
    let grown = start.replacingUpcoming(with: cards(["a", "x"]), decisions: .empty)
    #expect(grown.current?.id == "a")
    #expect(grown.upcoming(5).map(\.id) == ["x"])
}

@Test func test_growthLeavesOutItemsDecidedElsewhere() {
    let start = DeckSession(cards: cards(["a"]), decisions: .empty)
    let decided = DecisionStore.empty.settingKept(["x"], at: queryNow)
    let grown = start.replacingUpcoming(with: cards(["a", "x", "y"]), decisions: decided)
    #expect(grown.upcoming(5).map(\.id) == ["y"])
}

@Test func test_anEmptyDeckFillsFromTheFirstCard() {
    let empty = DeckSession(cards: [], decisions: .empty)
    #expect(empty.current == nil)
    let grown = empty.replacingUpcoming(with: cards(["a", "b"]), decisions: .empty)
    #expect(grown.current?.id == "a")
    #expect(grown.position == 0)
    #expect(grown.count == 2)
}

@Test func test_aFinishedDeckContinuesWithNewCards() throws {
    let start = DeckSession(cards: cards(["a"]), decisions: .empty)
    let (done, decisions) = try #require(start.deciding(.skip, loaded: true, at: queryNow, decisions: .empty))
    #expect(done.current == nil)
    let grown = done.replacingUpcoming(with: cards(["b", "a"]), decisions: decisions)
    #expect(grown.current?.id == "b")
    #expect(grown.position == 1)
}

@Test func test_growthKeepsTheSharedWarningSwitchedOff() {
    let shared = LibraryItem(id: "s", memberIDs: ["s"], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                             isHidden: false, created: queryNow, duration: 0, pixelWidth: 1, pixelHeight: 1,
                             primaryBytes: 1, allResourcesBytes: 1, sizeKnown: true, scope: .sharedOthers, isLocal: true)
    let start = DeckSession(cards: cards(["a"]), decisions: .empty).markingSharedWarningShown()
    let grown = start.replacingUpcoming(with: [shared], decisions: .empty)
    #expect(!grown.needsSharedWarning(for: shared))
}
