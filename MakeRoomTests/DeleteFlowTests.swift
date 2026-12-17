import MakeRoomCore
import Photos
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

/// What the fake deleter does on each call, in order. Calls past the script's end succeed.
private enum Step: Equatable {
    case ok, cancel, fail(String)
    /// Says it worked and removes nothing.
    case lie
    /// Removes only the first id, and says it all worked.
    case halfLie
    /// Waits (as iOS's alert does) until `release()`, then removes the ids.
    case hold
    /// Waits like `hold`, then fails and removes nothing.
    case holdThenFail
    /// Removes the ids, and still says it failed.
    case failButMove
}

/// A library in memory that is both the scanner and the deleter, so what is deleted is what the scanner then reports.
private actor FlowLibrary: LibraryScanning, AssetDeleting {
    private var items: [String: LibraryItem]
    private var gone: [String] = []
    private var script: [Step]
    private(set) var calls: [[String]] = []
    private(set) var fullScans = 0
    private var held: CheckedContinuation<Void, Never>?
    private var reconcileHeld: CheckedContinuation<Void, Never>?
    private var blocksReconcile = false
    private var holdsFullScan = false
    private var heldScan: AsyncStream<ScanEvent>.Continuation?
    /// What the last held full scan fetched when it started: its batch, and the ids it reports until a reconcile.
    private var scanned: [LibraryItem]?

    init(_ items: [LibraryItem], script: [Step] = []) {
        self.items = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        self.script = script
    }

    /// Someone deleted these in Photos; the next reconcile says so.
    func removeBehindTheAppsBack(_ ids: [String]) {
        for id in ids { items[id] = nil }
        gone += ids
    }

    /// Lets a `.hold` step finish.
    func release() { held?.resume(); held = nil }

    /// From now on a reconcile waits, like one queued behind a first full scan, until `unblockReconcile()`.
    func blockReconciles() { blocksReconcile = true }
    func unblockReconcile() { blocksReconcile = false; reconcileHeld?.resume(); reconcileHeld = nil }

    /// From now on a full scan fetches at its start, as the real one does, and reports it in `finishFullScan()`.
    func holdFullScans() { holdsFullScan = true }
    func finishFullScan() {
        heldScan?.yield(.batch(scanned ?? []))
        heldScan?.yield(.finished)
        heldScan?.finish()
        heldScan = nil
    }

    /// The person put this back from Recently Deleted; the next reconcile reports it.
    func recover(_ item: LibraryItem) { items[item.id] = item; gone.removeAll { $0 == item.id }; recovered.append(item) }
    private var recovered: [LibraryItem] = []

    /// What PhotoKit finds by id right now, whatever a scan has reported.
    func holds(_ ids: [String]) -> Set<String> { Set(ids).intersection(items.values.flatMap(\.memberIDs)) }

    func setScript(_ script: [Step]) { self.script = script }

    func cached() async -> [LibraryItem] { Array(items.values) }
    func fullScan() async -> AsyncStream<ScanEvent> {
        fullScans += 1
        guard holdsFullScan else { return AsyncStream { $0.finish() } }
        let fetched = Array(items.values)
        scanned = fetched
        let (stream, continuation) = AsyncStream.makeStream(of: ScanEvent.self)
        continuation.yield(.fullScanBegan)
        continuation.yield(.started(total: fetched.count))
        heldScan = continuation
        return stream
    }
    func reconcile() async -> AsyncStream<ScanEvent> {
        if blocksReconcile { await withCheckedContinuation { reconcileHeld = $0 } }
        let removed = gone
        gone = []
        let back = recovered
        recovered = []
        scanned = nil
        return AsyncStream { continuation in
            if !back.isEmpty { continuation.yield(.batch(back)) }
            if !removed.isEmpty { continuation.yield(.removed(removed)) }
            continuation.yield(.finished)
            continuation.finish()
        }
    }
    func existingIDs() async -> Set<String>? { Set((scanned ?? Array(items.values)).flatMap(\.memberIDs)) }
    func contributorsKnown() async -> Bool { true }
    func commitEmptyLibrary() async -> Bool { false }

    func delete(ids: [String]) async throws(DeleteError) {
        calls.append(ids)
        let step = script.isEmpty ? Step.ok : script.removeFirst()
        switch step {
        case .ok: remove(ids)
        case .cancel: throw .cancelled
        case .fail(let message): throw .failed(message)
        case .lie: break
        case .halfLie: remove(Array(ids.prefix(1)))
        case .hold:
            await withCheckedContinuation { held = $0 }
            remove(ids)
        case .holdThenFail:
            await withCheckedContinuation { held = $0 }
            throw .failed("no")
        case .failButMove:
            remove(ids)
            throw .failed("no")
        }
    }

    private func remove(_ ids: [String]) {
        let wanted = Set(ids)
        for item in items.values where !wanted.isDisjoint(with: item.memberIDs) { items[item.id] = nil }
        gone += ids
    }
}

private func burst(_ id: String, frames: Int, bytes: Int64) -> LibraryItem {
    LibraryItem(id: id, memberIDs: [id] + (1..<frames).map { "\(id)-\($0)" }, kind: .photo, traits: [], isFavorite: false,
                hasEdits: false, isHidden: false, created: Date(timeIntervalSince1970: 1_700_000_000), duration: 0,
                pixelWidth: 4, pixelHeight: 3, primaryBytes: bytes, allResourcesBytes: bytes, sizeKnown: true,
                scope: .personal, isLocal: true)
}

private func unknownSize(_ id: String) -> LibraryItem {
    LibraryItem(id: id, memberIDs: [id], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                isHidden: false, created: Date(timeIntervalSince1970: 1_700_000_000), duration: 0, pixelWidth: 4,
                pixelHeight: 3, primaryBytes: 0, allResourcesBytes: 0, sizeKnown: false, scope: .personal, isLocal: true)
}

private func entry(
    _ id: String, bytes: Int64, scope: LibraryScope = .personal, favourite: Bool = false, kind: MediaKind = .photo
) -> LibraryItem {
    LibraryItem(id: id, memberIDs: [id], kind: kind, traits: [], isFavorite: favourite, hasEdits: false,
                isHidden: false, created: Date(timeIntervalSince1970: 1_700_000_000), duration: 0, pixelWidth: 4,
                pixelHeight: 3, primaryBytes: bytes, allResourcesBytes: bytes, sizeKnown: true, scope: scope, isLocal: true)
}

@MainActor
final class DeleteFlowTests: XCTestCase {
    private var directory: URL!
    private var library: FlowLibrary!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "deleteflow-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: directory) }

    private let four = [entry("A", bytes: 400), entry("B", bytes: 300, favourite: true),
                        entry("C", bytes: 200, scope: .sharedOthers), entry("D", bytes: 100, kind: .video)]

    private func makeApp(_ items: [LibraryItem], script: [Step] = [], sharedOthers: Int = 0) async -> AppModel {
        library = FlowLibrary(items, script: script)
        let app = AppModel(
            scanner: library, deleter: library, storeDirectory: directory,
            authorization: { .authorized }, requestAuthorization: { .authorized }, watchesLibrary: false)
        #if DEBUG && targetEnvironment(simulator)
        app.debugSharedOthers = sharedOthers
        #endif
        await app.start()
        return app
    }

    private func makeFlow(_ app: AppModel, maxPerRequest: Int = DeletePlanner.maxPerRequest,
                          albums: [String: Int] = [:], stallAfter: Duration = .seconds(60)) -> DeleteFlow {
        let library = library!
        return DeleteFlow(
            app: app, maxPerRequest: maxPerRequest, stallAfter: stallAfter,
            albumCounts: { ids in Dictionary(uniqueKeysWithValues: ids.map { ($0, albums[$0] ?? 0) }) },
            existence: { ids in await library.holds(ids) })
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func plan(_ flow: DeleteFlow, file: StaticString = #filePath, line: UInt = #line) -> DeleteFlow.Plan? {
        guard case .confirming(let plan) = flow.phase else {
            XCTFail("expected the confirmation, got \(flow.phase)", file: file, line: line)
            return nil
        }
        return plan
    }

    // MARK: Carry 5: the shared-others override reaches the list

    func test_theSharedOthersOverrideReachesTheDeleteList() async {
        let app = await makeApp(four, sharedOthers: 1)
        app.addToList(["A"])
        XCTAssertEqual(app.item(id: "A")?.scope, .sharedOthers)
        XCTAssertEqual(app.deleteList.map(\.scope), [.sharedOthers], "the list reads the same items the screens do")
    }

    // MARK: Confirmation 1

    func test_beginRecomputesFromTheLibraryAndShowsTheSummary() async {
        let app = await makeApp(four)
        app.addToList(["A", "B", "C", "D"])
        let flow = makeFlow(app, albums: ["A": 2, "D": 1])
        await flow.begin()
        guard let plan = plan(flow) else { return }
        XCTAssertEqual(plan.listed.map(\.id), ["A", "B", "C", "D"], "largest first")
        XCTAssertEqual(plan.summary.total.count, 4)
        XCTAssertEqual(plan.summary.favourites, 1)
        XCTAssertEqual(plan.summary.fromOthers, 1)
        XCTAssertEqual(plan.summary.inAlbums, 2)
        XCTAssertEqual(plan.summary.videos, 1)
        XCTAssertEqual(plan.summary.requestCount, 1)
    }

    func test_beginDropsItemsDeletedInPhotosSinceTheListWasMade() async {
        let app = await makeApp(four)
        app.addToList(["A", "B"])
        await library.removeBehindTheAppsBack(["A"])
        let flow = makeFlow(app)
        await flow.begin()
        guard let plan = plan(flow) else { return }
        XCTAssertEqual(plan.listed.map(\.id), ["B"])
        XCTAssertEqual(plan.summary.total.bytes, 300, "totals are recomputed at the moment Delete is tapped")
    }

    func test_beginWithNothingLeftStaysOnTheList() async {
        let app = await makeApp(four)
        app.addToList(["A"])
        await library.removeBehindTheAppsBack(["A"])
        let flow = makeFlow(app)
        await flow.begin()
        XCTAssertEqual(flow.phase, .list)
    }

    func test_cancellingTheSheetDeletesNothing() async {
        let app = await makeApp(four)
        app.addToList(["A", "B"])
        let flow = makeFlow(app)
        await flow.begin()
        flow.cancelConfirmation()
        XCTAssertEqual(flow.phase, .list)
        let calls = await library.calls
        XCTAssertTrue(calls.isEmpty)
        XCTAssertEqual(app.deleteList.count, 2)
    }

    func test_theSplitCountComesFromTheRequestLimit() async {
        let app = await makeApp(four)
        app.addToList(["A", "B", "C", "D"])
        let flow = makeFlow(app, maxPerRequest: 2)
        await flow.begin()
        XCTAssertEqual(plan(flow)?.summary.requestCount, 2)
    }

    // MARK: Moving

    func test_aCompleteRunEndsOnDoneWithWhatReallyLeft() async {
        let app = await makeApp(four)
        app.addToList(["A", "B"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 2, bytes: 700, fromOthers: 0)))
        XCTAssertTrue(app.deleteList.isEmpty)
        XCTAssertEqual(app.recentlyDeleted.count, 2)
    }

    /// Ruling 41: what PhotoKit says has left the library drops out of every count at once, without waiting for a
    /// reconcile (one may be stuck behind a scan). Only `AppModel.libraryNoLongerHolds` does that.
    func test_movedItemsLeaveTheCountsBeforeAnyReconcile() async {
        let app = await makeApp(four)
        let before = app.summary.counted
        app.addToList(["A", "B"])
        await library.blockReconciles()
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertNil(app.item(id: "A"), "gone from what the screens read")
        XCTAssertNil(app.item(id: "B"))
        XCTAssertEqual(app.summary.counted, Tally(count: before.count - 2, bytes: before.bytes - 700))
        XCTAssertEqual(app.recentlyDeleted, Tally(count: 2, bytes: 700), "counted once, as waiting")
        await library.unblockReconcile()
    }

    func test_cancellingTheIOSAlertGoesBackToTheListWithWhatIsLeft() async {
        let app = await makeApp(four, script: [.ok, .cancel])
        app.addToList(["A", "B", "C"])
        let flow = makeFlow(app, maxPerRequest: 1)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .list, "a cancel is not an error")
        XCTAssertEqual(app.deleteList.map(\.id), ["B", "C"], "the first batch moved, the rest stay on the list")
        XCTAssertEqual(app.recentlyDeleted.count, 1)
    }

    func test_cancellingTheFirstAlertLeavesEverythingOnTheList() async {
        let app = await makeApp(four, script: [.cancel])
        app.addToList(["A", "B"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .list)
        XCTAssertEqual(app.deleteList.count, 2)
        XCTAssertEqual(app.recentlyDeleted.count, 0)
    }

    func test_aRunThatSaysItWorkedButDeletedNothingIsNotDone() async {
        let app = await makeApp(four, script: [.lie])
        app.addToList(["A", "B"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .list, "the library still holds them, so nothing is claimed moved")
        XCTAssertEqual(app.deleteList.map(\.id), ["A", "B"], "they are back on the list, not lost from it")
        XCTAssertEqual(app.recentlyDeleted.count, 0)
    }

    func test_aPartialRunCountsOnlyWhatLeftTheLibrary() async {
        let app = await makeApp(four, script: [.halfLie])
        app.addToList(["A", "B"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .list)
        XCTAssertEqual(app.deleteList.map(\.id), ["B"])
        XCTAssertEqual(app.recentlyDeleted.count, 1)
    }

    func test_doneNamesItemsAddedByOthers() async {
        let app = await makeApp(four)
        app.addToList(["C", "D"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 2, bytes: 300, fromOthers: 1)))
    }

    // MARK: Failure and smaller groups

    func test_aFailureOffersSmallerGroupsOnlyWhileTheyAreSmaller() async {
        let app = await makeApp(four, script: [.fail("no")])
        app.addToList(["A", "B", "C", "D"])
        let flow = makeFlow(app, maxPerRequest: 4)
        await flow.begin()
        await flow.confirmMove()
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.remaining.count, 4)
        XCTAssertEqual(failure.previousMax, 4, "the size of the request that failed, not the configured limit")
        XCTAssertEqual(failure.smallerGroups?.requestCount, 2)
        let calls = await library.calls
        XCTAssertEqual(calls.count, 1, "never retried by itself")
    }

    func test_aFailureOfOneItemOffersNoSmallerGroups() async {
        let app = await makeApp(four, script: [.fail("no")])
        app.addToList(["A"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.previousMax, 1)
        XCTAssertNil(failure.smallerGroups, "one item cannot be split; retryPlan at 1 is a fixed point")
    }

    func test_smallerGroupsAsksAgainAndThenMovesInTheNewGroups() async {
        let app = await makeApp(four, script: [.fail("no"), .ok, .ok])
        app.addToList(["A", "B", "C", "D"])
        let flow = makeFlow(app, maxPerRequest: 4)
        await flow.begin()
        await flow.confirmMove()
        await flow.retrySmaller()
        guard let again = plan(flow) else { return }
        XCTAssertTrue(again.isRetry)
        XCTAssertEqual(again.summary.requestCount, 2)
        XCTAssertEqual(again.maxPerRequest, 2)
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 4, bytes: 1000, fromOthers: 1)))
        let calls = await library.calls
        XCTAssertEqual(calls.map(\.count), [4, 2, 2])
    }

    func test_aSecondFailureShrinksAgainFromTheSizeThatFailed() async {
        let app = await makeApp(four, script: [.fail("no"), .fail("no")])
        app.addToList(["A", "B", "C", "D"])
        let flow = makeFlow(app, maxPerRequest: 4)
        await flow.begin()
        await flow.confirmMove()
        await flow.retrySmaller()
        await flow.confirmMove()
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.previousMax, 2)
        XCTAssertEqual(failure.smallerGroups?.requestCount, 4)
    }

    func test_backToTheListAfterAFailureKeepsEverything() async {
        let app = await makeApp(four, script: [.fail("no")])
        app.addToList(["A", "B"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        flow.backToList()
        XCTAssertEqual(flow.phase, .list)
        XCTAssertEqual(app.deleteList.count, 2)
    }

    // MARK: Settings actions

    func test_clearingTheDeleteListTakesEverythingOffAndUndoPutsItBack() async {
        let app = await makeApp(four)
        app.addToList(["A", "B", "C"])
        app.clearDeleteList()
        XCTAssertTrue(app.deleteList.isEmpty)
        XCTAssertEqual(app.item(id: "A")?.id, "A", "the items themselves are untouched")
        app.performUndo()
        XCTAssertEqual(app.deleteList.map(\.id), ["A", "B", "C"])
    }

    func test_resettingKeptItemsForgetsThemAndUndoBringsThemBack() async {
        let app = await makeApp(four)
        app.keep(["A", "B"])
        app.addToList(["C"])
        XCTAssertEqual(app.keptCount, 2)
        app.resetKept()
        XCTAssertEqual(app.keptCount, 0)
        XCTAssertEqual(app.deleteList.map(\.id), ["C"], "the delete list is not touched")
        app.performUndo()
        XCTAssertEqual(app.keptCount, 2)
    }

    func test_scanningAgainRunsAFullScan() async {
        let app = await makeApp(four)
        let before = await library.fullScans
        await app.rescanLibrary()
        let after = await library.fullScans
        XCTAssertEqual(after, before + 1)
        XCTAssertEqual(app.items.count, 4, "what was on screen stays")
    }

    // MARK: Fix round 1

    func test_aBurstThatFailsCannotBeSplitSoNoSmallerGroupsAreOffered() async {
        let app = await makeApp([burst("X", frames: 30, bytes: 900)], script: [.fail("no")])
        app.addToList(["X"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.previousMax, 30)
        XCTAssertNil(failure.smallerGroups, "a burst is never split, so the same 30 ids would go again")
    }

    func test_smallerGroupsAreOfferedWhenTheLargestRetryRequestReallyShrinks() async {
        let app = await makeApp([burst("X", frames: 4, bytes: 900), entry("S1", bytes: 20), entry("S2", bytes: 10)],
                                script: [.fail("no")])
        app.addToList(["X", "S1", "S2"])
        let flow = makeFlow(app, maxPerRequest: 6)
        await flow.begin()
        await flow.confirmMove()
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.previousMax, 6)
        XCTAssertEqual(failure.smallerGroups?.requestCount, 2, "the burst alone (4 ids), then the two singles")
    }

    func test_aBurstPlusSinglesThatFailsAtTheBurstSizeStopsOffering() async {
        let app = await makeApp([burst("X", frames: 4, bytes: 900), entry("S1", bytes: 20)],
                                script: [.fail("no"), .fail("no")])
        app.addToList(["X", "S1"])
        let flow = makeFlow(app, maxPerRequest: 5)
        await flow.begin()
        await flow.confirmMove()
        await flow.retrySmaller()
        await flow.confirmMove()
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.previousMax, 4)
        XCTAssertNil(failure.smallerGroups)
    }

    // MARK: Unknown sizes

    func test_thePlanCountsItemsWithUnknownSizes() async {
        let app = await makeApp([entry("A", bytes: 400), unknownSize("U1"), unknownSize("U2")])
        app.addToList(["A", "U1", "U2"])
        let flow = makeFlow(app)
        await flow.begin()
        XCTAssertEqual(plan(flow)?.unknownSizes, 2)
    }

    func test_takingARowOffTheListDoesNotKeepIt() async {
        let app = await makeApp(four)
        app.addToList(["A", "B"])
        app.takeOff(["A"], undoable: true)
        XCTAssertEqual(app.deleteList.map(\.id), ["B"])
        XCTAssertEqual(app.keptCount, 0, "Keep it on the list only takes the item off")
        XCTAssertNil(app.decisions.decision(for: "A"))
    }

    // MARK: Final fix F5: bursts

    func test_planCountsEveryBurstFrameForTheIOSAlert() async {
        let app = await makeApp([burst("X", frames: 30, bytes: 900), entry("S", bytes: 20)])
        app.addToList(["X", "S"])
        let flow = makeFlow(app)
        await flow.begin()
        XCTAssertEqual(plan(flow)?.iosItemCount, 31, "30 frames plus the single, as iOS will count them")
    }

    func test_planHasNoBurstLineWithoutBursts() async {
        let app = await makeApp(four)
        app.addToList(["A", "B"])
        let flow = makeFlow(app)
        await flow.begin()
        XCTAssertNil(plan(flow)?.iosItemCount)
    }

    // MARK: Final fix F1: never trapped on a spinner

    func test_theCheckDoesNotWaitForAScanThatIsStillRunning() async {
        let app = await makeApp(four)
        app.addToList(["A", "B"])
        await library.blockReconciles()
        let flow = makeFlow(app)
        await flow.begin()
        XCTAssertNotNil(plan(flow), "the check is an instant lookup by id, not a wait for the scan")
        await library.unblockReconcile()
    }

    func test_aMoveThatIOSNeverAnswersShowsTheMessageAndStillLandsLate() async {
        let app = await makeApp(four, script: [.hold])
        app.addToList(["A", "B"])
        let flow = makeFlow(app, stallAfter: .milliseconds(50))
        await flow.begin()
        let move = Task { await flow.confirmMove() }
        await waitUntil { flow.phase == .stalled }
        XCTAssertEqual(flow.phase, .stalled, "after the watchdog the person is told and may close")
        await library.release()
        await move.value
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 2, bytes: 700, fromOthers: 0)))
        XCTAssertEqual(app.recentlyDeleted.count, 2, "logged once, not twice")
        XCTAssertTrue(app.deleteList.isEmpty)
    }

    func test_aSecondFlowDoesNotSendAnotherRequestWhileOneIsWaiting() async {
        let app = await makeApp(four, script: [.hold])
        app.addToList(["A", "B"])
        let first = makeFlow(app)
        await first.begin()
        let move = Task { await first.confirmMove() }
        await waitUntil { app.moveInFlight }
        let second = makeFlow(app)
        await second.begin()
        XCTAssertEqual(second.phase, .stalled)
        await library.release()
        await move.value
        let calls = await library.calls
        XCTAssertEqual(calls.count, 1)
    }

    // MARK: Follow-up N1: iOS has answered, so the flow must not say it has not

    func test_aMoveThatIOSAnsweredFinishesEvenWhileAScanKeepsReconcilesWaiting() async {
        let app = await makeApp(four)
        app.addToList(["A", "B"])
        await library.blockReconciles()
        let flow = makeFlow(app, stallAfter: .milliseconds(50))
        await flow.begin()
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 2, bytes: 700, fromOthers: 0)))
        XCTAssertFalse(app.moveInFlight, "the move is over as soon as iOS answered and the result was saved")
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertNotEqual(flow.phase, .stalled)
        await library.unblockReconcile()
    }

    func test_aSecondDeleteAfterTheFirstEndedIsNotStuck() async {
        let app = await makeApp(four, script: [.ok, .ok])
        app.addToList(["A"])
        await library.blockReconciles()
        let first = makeFlow(app)
        await first.begin()
        await first.confirmMove()
        app.addToList(["B"])
        let second = makeFlow(app)
        await second.begin()
        XCTAssertNotNil(plan(second), "nothing is still waiting, so the second delete asks normally")
        await library.unblockReconcile()
    }

    func test_aFlowThatFoundAWaitingRequestGoesBackToTheListWhenItEnds() async {
        let app = await makeApp(four, script: [.hold])
        app.addToList(["A", "B"])
        let first = makeFlow(app)
        await first.begin()
        let move = Task { await first.confirmMove() }
        await waitUntil { app.moveInFlight }
        let second = makeFlow(app)
        await second.begin()
        XCTAssertEqual(second.phase, .stalled)
        await library.release()
        await move.value
        await waitUntil { second.phase == .list }
        XCTAssertEqual(second.phase, .list)
    }

    // MARK: Only what is still on the list is sent

    func test_anItemTakenOffWhileIOSWaitsIsNeverSent() async {
        let app = await makeApp(four, script: [.hold, .ok])
        app.addToList(["A", "B"])
        let flow = makeFlow(app, maxPerRequest: 1, stallAfter: .milliseconds(50))
        await flow.begin()
        let move = Task { await flow.confirmMove() }
        await waitUntil { flow.phase == .stalled }
        app.takeOff(["B"])
        await library.release()
        await move.value
        let calls = await library.calls
        XCTAssertEqual(calls, [["A"]])
        let held = await library.holds(["A", "B"])
        XCTAssertEqual(held, ["B"])
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 1, bytes: 400, fromOthers: 0)), "B is not a failure")
        XCTAssertTrue(app.deleteList.isEmpty, "B is not put back on the list")
    }

    func test_anItemTakenOffIsNotCountedWhenAnotherFails() async {
        let app = await makeApp(four, script: [.holdThenFail])
        app.addToList(["A", "B"])
        let flow = makeFlow(app, maxPerRequest: 1, stallAfter: .milliseconds(50))
        await flow.begin()
        let move = Task { await flow.confirmMove() }
        await waitUntil { flow.phase == .stalled }
        app.takeOff(["B"])
        await library.release()
        await move.value
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.remaining.map(\.id), ["A"])
        let calls = await library.calls
        XCTAssertEqual(calls, [["A"]])
    }

    func test_theStalledMessageGoesAwayWhenIOSAsksAboutTheNextRequest() async {
        let app = await makeApp(four, script: [.hold, .hold])
        app.addToList(["A", "B"])
        let flow = makeFlow(app, maxPerRequest: 1, stallAfter: .milliseconds(400))
        await flow.begin()
        let move = Task { await flow.confirmMove() }
        await waitUntil { flow.phase == .stalled }
        await library.release()
        await waitUntil { flow.phase == .moving }
        XCTAssertEqual(flow.phase, .moving, "iOS answered the first; the second has only just been asked")
        await waitUntil { flow.phase == .stalled }
        XCTAssertEqual(flow.phase, .stalled, "each request has its own wait")
        await library.release()
        await move.value
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 2, bytes: 700, fromOthers: 0)))
    }

    // MARK: One refused item does not block the rest

    func test_oneItemIOSRefusesDoesNotBlockTheOthers() async {
        let app = await makeApp(four, script: [.fail("no")])
        app.addToList(["A", "B", "C", "D"])
        let flow = makeFlow(app, maxPerRequest: 1)
        await flow.begin()
        await flow.confirmMove()
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.remaining.map(\.id), ["A"], "only what really failed")
        XCTAssertEqual(failure.movedBefore, 3)
        XCTAssertNil(failure.smallerGroups)
        XCTAssertEqual(app.deleteList.map(\.id), ["A"])
        let calls = await library.calls
        XCTAssertEqual(calls, [["A"], ["B"], ["C"], ["D"]], "as many requests as the sheet said, each sent once")
    }

    func test_aRefusedBurstDoesNotBlockTheOthersAndTheirGroupCanStillShrink() async {
        let app = await makeApp([burst("X", frames: 4, bytes: 900), entry("S1", bytes: 20), entry("S2", bytes: 10)],
                                script: [.fail("no"), .fail("no")])
        app.addToList(["X", "S1", "S2"])
        let flow = makeFlow(app, maxPerRequest: 4)
        await flow.begin()
        await flow.confirmMove()
        guard case .failed(let failure) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(failure.previousMax, 2, "the group of two is what can be made smaller")
        XCTAssertEqual(failure.smallerGroups?.requestCount, 3)
    }

    func test_cancellingAfterARefusedItemStopsTheRun() async {
        let app = await makeApp(four, script: [.fail("no"), .cancel])
        app.addToList(["A", "B", "C"])
        let flow = makeFlow(app, maxPerRequest: 1)
        await flow.begin()
        await flow.confirmMove()
        let calls = await library.calls
        XCTAssertEqual(calls, [["A"], ["B"]], "nothing is asked after a cancel")
        XCTAssertEqual(flow.phase, .list)
        XCTAssertEqual(app.deleteList.map(\.id), ["A", "B", "C"])
    }

    // MARK: Moved although the request failed

    func test_itemsThatLeftAlthoughTheRequestFailedAreLogged() async {
        let app = await makeApp(four, script: [.failButMove])
        app.addToList(["A", "B"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 2, bytes: 700, fromOthers: 0)))
        XCTAssertEqual(app.log.entries.map(\.id).sorted(), ["A", "B"])
        XCTAssertEqual(app.recentlyDeleted, Tally(count: 2, bytes: 700))
        XCTAssertNil(app.decisions.decision(for: "A"))
    }

    func test_itemsThatStayedAreNotLogged() async {
        let app = await makeApp(four, script: [.lie])
        app.addToList(["A"])
        await library.blockReconciles()
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        XCTAssertTrue(app.log.entries.isEmpty)
        await library.unblockReconcile()
    }

    // MARK: Deleting during a full scan

    func test_deletingDuringAFullScanDoesNotPutTheItemBack() async {
        let app = await makeApp(four)
        await library.holdFullScans()
        let scan = Task { await app.rescanLibrary() }
        await waitUntil { app.scan.total == 4 }
        await library.blockReconciles()
        app.addToList(["A"])
        let flow = makeFlow(app)
        await flow.begin()
        await flow.confirmMove()
        await library.finishFullScan()
        await scan.value
        XCTAssertEqual(app.items.map(\.id).sorted(), ["B", "C", "D"], "the scan fetched A before it was moved")
        XCTAssertEqual(app.log.entries.map(\.id), ["A"], "the scan's old ids do not drop A from the log")
        XCTAssertEqual(app.recentlyDeleted.count, 1)

        await library.recover(four[0])
        await library.unblockReconcile()
        await waitUntil { app.item(id: "A") != nil }
        XCTAssertNotNil(app.item(id: "A"), "recovered in Photos, so the next reconcile brings it back")
    }

    // MARK: Each request is recorded before the next is sent

    private func stalledOnTheSecondRequest(_ app: AppModel) async -> (flow: DeleteFlow, move: Task<Void, Never>) {
        app.addToList(["A", "B"])
        let flow = makeFlow(app, maxPerRequest: 1, stallAfter: .milliseconds(50))
        await flow.begin()
        let move = Task { await flow.confirmMove() }
        await waitForCalls(2)
        await waitUntil { flow.phase == .stalled }
        return (flow, move)
    }

    private func waitForCalls(_ count: Int) async {
        for _ in 0..<200 {
            if await library.calls.count >= count { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("request \(count) was never sent")
    }

    /// The stalled screen says to close Make Room, so what request 1 moved must already be on disk.
    func test_whatTheFirstRequestMovedIsSavedWhileTheSecondWaits() async throws {
        let app = await makeApp(four, script: [.ok, .hold])
        let (flow, move) = await stalledOnTheSecondRequest(app)
        let saved = try await JSONFileStore<DeletionLog>(url: directory.appending(path: "deletions.json")).load()
        XCTAssertEqual(saved?.entries.map(\.id), ["A"])
        XCTAssertNil(app.decisions.decision(for: "A"))
        XCTAssertEqual(app.deleteList.map(\.id), ["B"])
        let firstLogged = app.log.entries.first
        await library.release()
        await move.value
        XCTAssertEqual(flow.phase, .done(DeleteFlow.Done(count: 2, bytes: 700, fromOthers: 0)))
        XCTAssertEqual(app.log.entries.map(\.id), ["A", "B"], "each logged once")
        XCTAssertEqual(app.log.entries.first, firstLogged, "the final check does not log A again")
        let calls = await library.calls
        XCTAssertEqual(calls, [["A"], ["B"]])
    }

    func test_whatThePersonSaidIsEmptiedWhileTheSecondWaitsIsNotLoggedAgain() async {
        let app = await makeApp(four, script: [.ok, .hold])
        let (_, move) = await stalledOnTheSecondRequest(app)
        await app.recentlyDeletedWasEmptied()
        await library.release()
        await move.value
        XCTAssertEqual(app.log.entries.map(\.id), ["B"])
    }

    func test_theSecondRequestGetsItsOwnFullWait() async {
        let app = await makeApp(four, script: [.hold, .hold])
        app.addToList(["A", "B"])
        let flow = makeFlow(app, maxPerRequest: 1, stallAfter: .seconds(2))
        await flow.begin()
        let move = Task { await flow.confirmMove() }
        await waitForCalls(1)
        let asked = ContinuousClock.now
        try? await Task.sleep(until: asked + .seconds(1))
        await library.release()
        await waitForCalls(2)
        try? await Task.sleep(until: asked + .milliseconds(2200))
        XCTAssertEqual(flow.phase, .moving, "past the first request's deadline, not the second's")
        await library.release()
        await move.value
    }
}
