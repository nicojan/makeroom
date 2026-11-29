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
