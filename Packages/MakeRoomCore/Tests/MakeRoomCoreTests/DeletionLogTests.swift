import Testing
import Foundation
@testable import MakeRoomCore

private let thirtyDays: TimeInterval = 30 * 86_400

@Test func test_logExpiresAfterThirtyDays() {
    let log = DeletionLog.empty
        .recording([item("old", bytes: 1)], at: queryNow.addingTimeInterval(-thirtyDays))
        .recording([item("fresh", bytes: 2)], at: queryNow.addingTimeInterval(-29 * 86_400))
    let current = log.current(now: queryNow, existingIDs: [])
    #expect(current.entries.map(\.id) == ["fresh"])
}

@Test func test_logDropsRecoveredItems() {
    let log = DeletionLog.empty.recording([item("a", bytes: 1), item("b", bytes: 2)], at: queryNow)
    #expect(log.current(now: queryNow, existingIDs: ["a"]).entries.map(\.id) == ["b"])
}

@Test func test_recordingDoesNotChangeOriginalAndKeepsBytesAndScope() {
    let original = DeletionLog.empty
    let log = original.recording([item("a", bytes: 7, scope: .sharedMine)], at: queryNow)
    #expect(original.entries.isEmpty)
    #expect(log.entries == [MovedEntry(id: "a", bytes: 7, scope: .sharedMine, movedAt: queryNow)])
}

@Test func test_logTallyRespectsParticipantRole() {
    let log = DeletionLog.empty.recording([
        item("p", bytes: 10, scope: .personal), item("s", bytes: 20, scope: .sharedOthers),
    ], at: queryNow)
    #expect(log.tally(role: .organizer) == Tally(count: 2, bytes: 30))
    #expect(log.tally(role: nil) == Tally(count: 2, bytes: 30))
    #expect(log.tally(role: .participant) == Tally(count: 1, bytes: 10))
}

@Test func test_emptiedDropsEverythingMovedUpToThatMomentAndKeepsLaterMoves() {
    let log = DeletionLog.empty
        .recording([item("before", bytes: 1)], at: queryNow.addingTimeInterval(-60))
        .recording([item("same", bytes: 2)], at: queryNow)
        .recording([item("after", bytes: 3)], at: queryNow.addingTimeInterval(1))
    let emptied = log.emptied(through: queryNow)
    #expect(emptied.entries.map(\.id) == ["after"])
    #expect(log.entries.count == 3, "the original log is unchanged")
}

@Test func test_emptiedKeepsItemsThatWaitInSomeoneElsesRecentlyDeleted() {
    let log = DeletionLog.empty.recording([
        item("mine", bytes: 1, scope: .personal), item("sharedMine", bytes: 2, scope: .sharedMine),
        item("others", bytes: 4, scope: .sharedOthers), item("unknown", bytes: 8, scope: .unknown),
    ], at: queryNow)
    #expect(log.emptied(through: queryNow).entries.map(\.id) == ["others"])
    #expect(log.waiting(now: queryNow, excludingPresent: [], role: .organizer) == (own: 3, others: 1))
    #expect(log.emptied(through: queryNow).waiting(now: queryNow, excludingPresent: [], role: .organizer) == (own: 0, others: 1))
}

@Test func test_waitingCountsOnlyWhatCountsForTheRoleAndIsNotBackInTheLibrary() {
    let log = DeletionLog.empty.recording([
        item("mine", bytes: 1, scope: .personal), item("sharedMine", bytes: 2, scope: .sharedMine),
        item("others", bytes: 4, scope: .sharedOthers), item("back", bytes: 8, scope: .personal),
    ], at: queryNow)
    #expect(log.waiting(now: queryNow, excludingPresent: ["back"], role: .participant) == (own: 1, others: 0))
    #expect(log.waiting(now: queryNow, excludingPresent: ["back"], role: .organizer) == (own: 2, others: 1))
}

@Test func test_restoringPutsBackOnlyEntriesThatAreMissing() {
    let log = DeletionLog.empty.recording([item("a", bytes: 1), item("b", bytes: 2)], at: queryNow)
    let emptied = log.emptied(through: queryNow)
    let back = emptied.restoring(log.entries)
    #expect(back.entries.map(\.id).sorted() == ["a", "b"])
    #expect(back.restoring(log.entries).entries.count == 2, "restoring twice adds nothing")
}
