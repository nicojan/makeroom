import Foundation
import Testing
@testable import MakeRoomCore

/// Records every request; `behavior` gets the zero-based call index and the ids, and returns an error to throw.
actor FakeDeleter: AssetDeleting {
    private(set) var calls: [[String]] = []
    private let behavior: @Sendable (Int, [String]) -> DeleteError?

    init(behavior: @escaping @Sendable (Int, [String]) -> DeleteError? = { _, _ in nil }) {
        self.behavior = behavior
    }

    func delete(ids: [String]) async throws(DeleteError) {
        let index = calls.count
        calls.append(ids)
        if let error = behavior(index, ids) { throw error }
    }
}

private func store(_ ids: [String], at date: Date = defaultCreated) -> DecisionStore {
    DecisionStore.empty.settingOnList(ids, at: date)
}

@Suite struct DeletePlannerTests {
    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    @Test func test_summaryCountsKindsFavouritesOthersAlbums() {
        let now = defaultCreated.addingTimeInterval(3 * 86_400)
        let items = [
            item("v", kind: .video, bytes: 500, favorite: true),
            item("p1", bytes: 300, scope: .sharedOthers),
            item("p2", bytes: 200),
        ]
        let decisions = store(["v", "p1"], at: defaultCreated)
            .settingOnList(["p2"], at: now.addingTimeInterval(60))
        let listed = DeletePlanner.listedItems(items: items, decisions: decisions)
        let summary = DeletePlanner.summary(listed, decisions: decisions, albumCounts: ["p1": 2, "p2": 0],
                                            now: now, calendar: utc, maxPerRequest: 10)
        #expect(summary == DeleteSummary(total: Tally(count: 3, bytes: 1000), videos: 1, photos: 2, favourites: 1,
                                         fromOthers: 1, inAlbums: 1, addedBeforeToday: 2, requestCount: 1))
    }

    @Test func test_summaryIgnoresIDsMissingFromLibrary() {
        let items = [item("a", bytes: 10)]
        let decisions = store(["a", "ghost"])
        let listed = DeletePlanner.listedItems(items: items, decisions: decisions)
        let summary = DeletePlanner.summary(listed, decisions: decisions, albumCounts: [:],
                                            now: defaultCreated, calendar: utc)
        #expect(listed.map(\.id) == ["a"])
        #expect(summary.total == Tally(count: 1, bytes: 10))
    }

    @Test func test_listedItemsLargestFirstTiesById() {
        let items = [item("b", bytes: 5), item("a", bytes: 5), item("c", bytes: 9), item("kept", bytes: 99)]
        let decisions = store(["a", "b", "c"])
        #expect(DeletePlanner.listedItems(items: items, decisions: decisions).map(\.id) == ["c", "a", "b"])
    }

    @Test func test_batchesRespectMaxAndKeepBurstsTogether() async {
        let burst = item("c1", bytes: 1, members: ["c1", "c2"])
        let batches = DeletePlanner.batches([item("a", bytes: 3), item("b", bytes: 2), burst], maxPerRequest: 3)
        #expect(batches.map { $0.map(\.id) } == [["a", "b"], ["c1"]])
        let fake = FakeDeleter()
        _ = await DeletePlanner.run(batches, using: fake)
        #expect(await fake.calls == [["a", "b"], ["c1", "c2"]])
    }

    @Test func test_oversizedBurstGetsOwnBatch() {
        let burst = item("c1", bytes: 1, members: ["c1", "c2", "c3"])
        let batches = DeletePlanner.batches([item("a", bytes: 3), burst, item("b", bytes: 2)], maxPerRequest: 2)
        #expect(batches.map { $0.map(\.id) } == [["a"], ["c1"], ["b"]])
    }

    @Test func test_singleRequestWhenUnderMax() {
        let listed = [item("a", bytes: 3), item("b", bytes: 2)]
        #expect(DeletePlanner.batches(listed, maxPerRequest: 10).count == 1)
        #expect(DeletePlanner.batches([], maxPerRequest: 10).isEmpty)
        #expect(DeletePlanner.maxPerRequest == 10_000)
    }

    @Test func test_cancelStopsRemainingBatches() async {
        let a = item("a", bytes: 3), b = item("b", bytes: 2), c = item("c", bytes: 1)
        let fake = FakeDeleter { index, _ in index == 1 ? .cancelled : nil }
        let outcome = await DeletePlanner.run([[a], [b], [c]], using: fake)
        #expect(outcome == DeleteOutcome(moved: [a], remaining: [b, c], cancelled: true, failure: nil))
        #expect(await fake.calls.count == 2)
    }

    @Test func test_failureReportsMessageAndKeepsRest() async {
        let a = item("a", bytes: 3), b = item("b", bytes: 2), c = item("c", bytes: 1)
        let fake = FakeDeleter { index, _ in index == 1 ? .failed("boom") : nil }
        let outcome = await DeletePlanner.run([[a], [b], [c]], using: fake)
        #expect(outcome == DeleteOutcome(moved: [a], remaining: [b, c], cancelled: false, failure: "boom"))
    }

    @Test func test_failedBatchIsSplitAndRetried() async {
        let items = ["a", "b", "c", "d", "e"].map { item($0, bytes: 1) }
        let fake = FakeDeleter { _, ids in ids.count > 2 ? .failed("too big") : nil }
        let outcome = await DeletePlanner.run([items], using: fake)
        #expect(outcome == DeleteOutcome(moved: items, remaining: [], cancelled: false, failure: nil))
        #expect(await fake.calls == [["a", "b", "c", "d", "e"], ["a", "b"], ["c", "d", "e"], ["c"], ["d", "e"]])
    }

    @Test func test_burstIsNeverSplitOnRetry() async {
        let burst = item("b1", bytes: 1, members: ["b1", "b2", "b3"])
        let fake = FakeDeleter { _, _ in .failed("nope") }
        let outcome = await DeletePlanner.run([[burst]], using: fake)
        #expect(await fake.calls == [["b1", "b2", "b3"]])
        #expect(outcome == DeleteOutcome(moved: [], remaining: [burst], cancelled: false, failure: "nope"))
    }

    @Test func test_singleItemFailureStopsAndReportsRest() async {
        let items = ["a", "b", "c", "d"].map { item($0, bytes: 1) }
        let fake = FakeDeleter { _, ids in ids.contains("c") ? .failed("bad c") : nil }
        let outcome = await DeletePlanner.run([items], using: fake)
        #expect(outcome.moved.map(\.id) == ["a", "b"])
        #expect(outcome.remaining.map(\.id) == ["c", "d"])
        #expect(outcome.failure == "bad c")
        #expect(!outcome.cancelled)
    }

    @Test func test_cancelDuringSplitIsNotRetried() async {
        let items = ["a", "b", "c", "d"].map { item($0, bytes: 1) }
        let fake = FakeDeleter { index, _ in index == 0 ? .failed("x") : (index == 2 ? .cancelled : nil) }
        let outcome = await DeletePlanner.run([items], using: fake)
        #expect(outcome == DeleteOutcome(moved: Array(items[0..<2]), remaining: Array(items[2...]), cancelled: true, failure: nil))
        #expect(await fake.calls.count == 3)
    }
}
