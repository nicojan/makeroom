import Testing
import Foundation
@testable import MakeRoomCore

@Test func test_decisionStoreIsValueSemantics() {
    let original = DecisionStore.empty
    let updated = original.settingOnList(["a"], at: queryNow)
    #expect(original.decision(for: "a") == nil)
    #expect(updated.decision(for: "a") == .onList(since: queryNow))
    #expect(updated.onListIDs == ["a"])
}

@Test func test_settingKeptReplacesOnListAndClearingRemoves() {
    let store = DecisionStore.empty.settingOnList(["a", "b"], at: queryNow).settingKept(["a"], at: queryNow)
    #expect(store.decision(for: "a") == .kept(since: queryNow))
    #expect(store.onListIDs == ["b"])
    #expect(store.clearing(["a", "b"]) == .empty)
}

@Test func test_restoringPutsBackPreviousDecision() {
    let store = DecisionStore.empty.settingOnList(["a"], at: queryNow)
    let previous = store.decision(for: "a")
    let changed = store.settingKept(["a"], at: queryNow)
    #expect(changed.restoring("a", to: previous) == store)
    #expect(changed.restoring("a", to: nil).decision(for: "a") == nil)
}

@Test func test_prunedDropsMissingIDs() {
    let store = DecisionStore.empty.settingOnList(["a", "b"], at: queryNow).settingKept(["c"], at: queryNow)
    let pruned = store.pruned(existing: ["a", "c"])
    #expect(pruned.decision(for: "b") == nil)
    #expect(pruned.decision(for: "a") != nil)
    #expect(pruned.decision(for: "c") != nil)
}

@Test func test_keptNewestFirst() {
    let store = DecisionStore.empty
        .settingKept(["old"], at: day(2026, 1, 1))
        .settingKept(["new"], at: day(2026, 6, 1))
        .settingKept(["mid"], at: day(2026, 3, 1))
        .settingOnList(["listed"], at: day(2026, 9, 1))
    #expect(store.keptIDsNewestFirst == ["new", "mid", "old"])
}
