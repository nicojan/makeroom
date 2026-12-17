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
            item("au", kind: .audio, bytes: 100),
        ]
        let decisions = store(["v", "p1", "au"], at: defaultCreated)
            .settingOnList(["p2"], at: now.addingTimeInterval(60))
        let listed = DeletePlanner.listedItems(items: items, decisions: decisions)
        let summary = DeletePlanner.summary(listed, decisions: decisions, albumCounts: ["p1": 2, "p2": 0],
                                            now: now, calendar: utc, maxPerRequest: 10)
        #expect(summary == DeleteSummary(total: Tally(count: 4, bytes: 1100), videos: 1, photos: 3, favourites: 1,
                                         fromOthers: 1, inAlbums: 1, addedBeforeToday: 3, requestCount: 1))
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
        #expect(outcome == DeleteOutcome(moved: [a], remaining: [b, c], cancelled: true, failure: nil, requestsMade: 2))
        #expect(await fake.calls.count == 2)
    }

    @Test func test_failedSingleItemDoesNotStopTheRest() async {
        let a = item("a", bytes: 3), b = item("b", bytes: 2), c = item("c", bytes: 1)
        let fake = FakeDeleter { index, _ in index == 1 ? .failed("boom") : nil }
        let outcome = await DeletePlanner.run([[a], [b], [c]], using: fake)
        #expect(outcome.moved == [a, c])
        #expect(outcome.remaining == [b])
        #expect(outcome.failure == "boom")
        #expect(await fake.calls == [["a"], ["b"], ["c"]])
    }

    @Test func test_cancelAfterAFailedSingleItemStops() async {
        let a = item("a", bytes: 3), b = item("b", bytes: 2), c = item("c", bytes: 1)
        let fake = FakeDeleter { index, _ in index == 0 ? .failed("boom") : .cancelled }
        let outcome = await DeletePlanner.run([[a], [b], [c]], using: fake)
        #expect(outcome == DeleteOutcome(moved: [], remaining: [a, b, c], cancelled: true, failure: nil, requestsMade: 2))
        #expect(await fake.calls == [["a"], ["b"]])
    }

    @Test func test_stillWantedOnlyTakesItemsOutAndSkipsEmptyRequests() async {
        let a = item("a", bytes: 4), b = item("b", bytes: 3), c = item("c", bytes: 2), d = item("d", bytes: 1)
        let fake = FakeDeleter()
        let outcome = await DeletePlanner.run([[a, b], [c], [d]], using: fake, stillWanted: { _ in ["a", "d", "never-listed"] })
        #expect(await fake.calls == [["a"], ["d"]])
        #expect(outcome == DeleteOutcome(moved: [a, d], remaining: [], cancelled: false, failure: nil, requestsMade: 2))
    }

    @Test func test_photosPlusVideosEqualsTotalCount() {
        let listed = [item("v", kind: .video, bytes: 3), item("au", kind: .audio, bytes: 2), item("u", kind: .unknown, bytes: 1)]
        let summary = DeletePlanner.summary(listed, decisions: store(["v", "au", "u"]), albumCounts: [:],
                                            now: defaultCreated, calendar: utc)
        #expect(summary.photos + summary.videos == summary.total.count)
        #expect(summary.videos == 1 && summary.photos == 2)
    }

    @Test func test_addedExactlyAtStartOfTodayIsNotBeforeToday() {
        let startOfToday = utc.startOfDay(for: defaultCreated)
        let decisions = store(["a"], at: startOfToday).settingOnList(["b"], at: startOfToday.addingTimeInterval(-1))
        let listed = [item("a", bytes: 2), item("b", bytes: 1)]
        let summary = DeletePlanner.summary(listed, decisions: decisions, albumCounts: [:],
                                            now: defaultCreated, calendar: utc)
        #expect(summary.addedBeforeToday == 1)
    }

    @Test func test_failureStopsWithoutRetry() async {
        let items = ["a", "b", "c", "d"].map { item($0, bytes: 1) }
        let fake = FakeDeleter { _, ids in ids.contains("c") ? .failed("bad") : nil }
        let outcome = await DeletePlanner.run([Array(items[0..<2]), [items[2], items[3]]], using: fake)
        #expect(await fake.calls == [["a", "b"], ["c", "d"]])
        #expect(outcome == DeleteOutcome(moved: Array(items[0..<2]), remaining: Array(items[2...]),
                                         cancelled: false, failure: "bad", requestsMade: 2,
                                         failedIDCount: 2, canShrink: true))
    }

    @Test func test_multiBatchOrderingStopsBeforeLaterBatches() async {
        let a = item("a", bytes: 4), b = item("b", bytes: 3), c = item("c", bytes: 2), d = item("d", bytes: 1)
        let e = item("e", bytes: 1)
        let fake = FakeDeleter { index, _ in index == 1 ? .failed("x") : nil }
        let outcome = await DeletePlanner.run([[a, b], [c, d], [e]], using: fake)
        #expect(outcome == DeleteOutcome(moved: [a, b], remaining: [c, d, e], cancelled: false, failure: "x", requestsMade: 2,
                                         failedIDCount: 2, canShrink: true))
        #expect(await fake.calls == [["a", "b"], ["c", "d"]])
    }

    @Test func test_burstInMixedBatchSentWhole() async {
        let a = item("a", bytes: 5), burst = item("b1", bytes: 4, members: ["b1", "b2", "b3"]), c = item("c", bytes: 1)
        let batches = DeletePlanner.batches([a, burst, c], maxPerRequest: 4)
        #expect(batches.map { $0.map(\.id) } == [["a", "b1"], ["c"]])
        let fake = FakeDeleter()
        _ = await DeletePlanner.run(batches, using: fake)
        #expect(await fake.calls == [["a", "b1", "b2", "b3"], ["c"]])
    }

    @Test func test_emptyRunMakesNoRequests() async {
        let fake = FakeDeleter()
        let outcome = await DeletePlanner.run([], using: fake)
        #expect(outcome == DeleteOutcome(moved: [], remaining: [], cancelled: false, failure: nil, requestsMade: 0))
        #expect(await fake.calls.isEmpty)
    }

    @Test func test_successRecordsRequestCount() async {
        let items = ["a", "b", "c"].map { item($0, bytes: 1) }
        let outcome = await DeletePlanner.run([[items[0]], [items[1], items[2]]], using: FakeDeleter())
        #expect(outcome == DeleteOutcome(moved: items, remaining: [], cancelled: false, failure: nil, requestsMade: 2))
    }

    @Test func test_retryPlanHalvesMaxAndNeverSplitsBursts() {
        let burst = item("b1", bytes: 5, members: ["b1", "b2", "b3"])
        let remaining = [item("a", bytes: 9), burst, item("c", bytes: 1), item("d", bytes: 1)]
        let plan = DeletePlanner.retryPlan(remaining, previousMax: 6)
        #expect(plan.maxPerRequest == 3)
        #expect(plan.batches.map { $0.map(\.id) } == [["a"], ["b1"], ["c", "d"]])
        #expect(plan.batches.flatMap { $0 } == remaining)
        #expect(DeletePlanner.retryPlan(remaining, previousMax: 1).maxPerRequest == 1)
        #expect(DeletePlanner.retryPlan([], previousMax: 10).batches.isEmpty)
    }

    @Test func test_cancelledSurroundingTaskStopsBeforeNextRequest() async {
        let a = item("a", bytes: 3), b = item("b", bytes: 2)
        let deleter = TaskCancellingDeleter()
        let outcome = await Task { await DeletePlanner.run([[a], [b]], using: deleter) }.value
        #expect(outcome == DeleteOutcome(moved: [a], remaining: [b], cancelled: true, failure: nil, requestsMade: 1))
        #expect(await deleter.calls == [["a"]])
    }
}

/// Cancels the calling task during its first request, then reports success.
actor TaskCancellingDeleter: AssetDeleting {
    private(set) var calls: [[String]] = []
    func delete(ids: [String]) async throws(DeleteError) {
        calls.append(ids)
        withUnsafeCurrentTask { $0?.cancel() }
    }
}

@Test func test_listedItemsByLookupMatchesTheScanAndSkipsMissingIDs() {
    let items = [item("a", bytes: 5), item("b", bytes: 50), item("c", bytes: 50), item("d", bytes: 1)]
    let decisions = DecisionStore.empty.settingOnList(["a", "b", "c", "gone"], at: queryNow).settingKept(["d"], at: queryNow)
    let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    let viaLookup = DeletePlanner.listedItems(decisions: decisions, lookup: { byID[$0] })
    #expect(viaLookup == DeletePlanner.listedItems(items: items, decisions: decisions))
    #expect(viaLookup.map(\.id) == ["b", "c", "a"])
}
