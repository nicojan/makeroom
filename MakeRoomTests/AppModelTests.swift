import MakeRoomCore
import Photos
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

/// A library held in memory: the scanner reads it and the deleter changes it.
private actor FakeLibrary: LibraryScanning {
    private(set) var library: [LibraryItem]
    private var completed = false
    private(set) var fullScanCalls = 0
    private let cache: [LibraryItem]
    var deniesAccess = false
    /// A reconcile that has no usable change token and scans everything instead, as the real one does.
    var reconcileFallsBack = false

    /// What the real scanner's saved cache holds, and what `existingIDs()` reports. A full scan that finds nothing
    /// leaves it alone, sets a marker and adds one to the empty-scan count; any other completed run clears the
    /// marker and resets the count; `commitEmptyLibrary()` only empties the cache while the marker is set and the
    /// count is at least two. Exactly as `LibraryScanner` does (Ruling 29: the scanner owns the count).
    private var cacheIDs: Set<String>
    private var marker = false
    private var emptyScans = 0
    private(set) var commitCalls = 0
    private(set) var successfulCommits = 0
    /// A completed run that lands between an empty scan and the commit: the library is back with these items.
    private var fillBeforeCommit: [LibraryItem]?
    private var reconcileBatch: [LibraryItem] = []

    init(_ items: [LibraryItem], cache: [LibraryItem] = []) {
        library = items
        self.cache = cache
        cacheIDs = Set(cache.map(\.id))
    }

    /// Items the next non-fallback reconcile delivers as a batch (a change Photos reported).
    func setReconcileBatch(_ items: [LibraryItem]) { reconcileBatch = items }
    func setFillBeforeCommit(_ items: [LibraryItem]?) { fillBeforeCommit = items }
    /// A scanner that refuses the commit but reports no ids, to pin that a refusal is never read as "empty".
    private var refusesWithEmptyCache = false
    func setRefusesWithEmptyCache(_ value: Bool) { refusesWithEmptyCache = value }
    func commitEmptyLibrary() async -> Bool {
        commitCalls += 1
        if let refill = fillBeforeCommit {
            library = refill
            cacheIDs = Set(refill.map(\.id))
            marker = false
            emptyScans = 0
        }
        if refusesWithEmptyCache { cacheIDs = []; return false }
        guard marker, emptyScans >= LibraryScanner.emptyScansToConfirm else { return false }
        marker = false
        emptyScans = 0
        cacheIDs = []
        successfulCommits += 1
        return true
    }

    func setDeniesAccess(_ value: Bool) { deniesAccess = value }
    func setLibrary(_ items: [LibraryItem]) { library = items }
    func setReconcileFallsBack(_ value: Bool) { reconcileFallsBack = value }
    private var known = false
    private var knownAfterRun: Bool?
    func setContributorsKnown(_ value: Bool) { known = value }
    /// What `contributorsKnown()` reports once the next scan or reconcile has run.
    func setContributorsKnownAfterRun(_ value: Bool?) { knownAfterRun = value }
    func contributorsKnown() async -> Bool { known }
    private func ran() { if let knownAfterRun { known = knownAfterRun } }
    func removeExternally(_ ids: Set<String>) { library.removeAll { ids.contains($0.id) } }

    func cached() async -> [LibraryItem] { cache }

    func fullScan() -> AsyncStream<ScanEvent> {
        if deniesAccess { return AsyncStream { $0.yield(.accessDenied); $0.finish() } }
        fullScanCalls += 1
        completed = true
        ran()
        let snapshot = library
        if snapshot.isEmpty && !cacheIDs.isEmpty {
            // Held back: the cache keeps its items and nothing is reported as removed.
            marker = true
            emptyScans += 1
            return AsyncStream { c in
                c.yield(.fullScanBegan)
                c.yield(.started(total: 0))
                c.yield(.finished)
                c.finish()
            }
        }
        marker = false
        emptyScans = 0
        let live = Set(snapshot.map(\.id))
        let gone = cacheIDs.filter { !live.contains($0) }.sorted()
        cacheIDs = live
        return AsyncStream { c in
            c.yield(.fullScanBegan)
            c.yield(.started(total: snapshot.count))
            if !snapshot.isEmpty { c.yield(.batch(snapshot)) }
            if !gone.isEmpty { c.yield(.removed(gone)) }
            c.yield(.finished)
            c.finish()
        }
    }

    /// A reconcile that completes inside the scanner but whose stream never sends `.finished`: it stays open until
    /// the app stops listening, as when the task consuming it is cancelled.
    private var reconcileHangs = false
    private var hungContinuation: AsyncStream<ScanEvent>.Continuation?
    private(set) var reconcileCalls = 0
    func setReconcileHangs(_ value: Bool) { reconcileHangs = value }
    /// Ends a hung reconcile the way a slow one would: its batch and `.finished` arrive only now.
    func releaseHungReconcile(batch: [LibraryItem]) {
        if !batch.isEmpty { hungContinuation?.yield(.batch(batch)) }
        hungContinuation?.yield(.finished)
        hungContinuation?.finish()
        hungContinuation = nil
    }

    func reconcile() -> AsyncStream<ScanEvent> {
        if deniesAccess { return AsyncStream { $0.yield(.accessDenied); $0.finish() } }
        reconcileCalls += 1
        if reconcileFallsBack { return fullScan() }
        let live = Set(library.map(\.id))
        let gone = cacheIDs.filter { !live.contains($0) }.sorted()
        let batch = reconcileBatch
        cacheIDs.subtract(gone)
        cacheIDs.formUnion(batch.map(\.id))
        marker = false
        emptyScans = 0
        completed = true
        ran()
        if reconcileHangs {
            let (stream, continuation) = AsyncStream.makeStream(of: ScanEvent.self)
            continuation.yield(.started(total: gone.count + batch.count))
            hungContinuation = continuation
            return stream
        }
        return AsyncStream { c in
            // Like the real reconcile, `started` carries a count of changes, not of library items.
            c.yield(.started(total: gone.count + batch.count))
            if !batch.isEmpty { c.yield(.batch(batch)) }
            if !gone.isEmpty { c.yield(.removed(gone)) }
            c.yield(.finished)
            c.finish()
        }
    }

    func existingIDs() async -> Set<String>? { completed ? cacheIDs : nil }
}

private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int { lock.withLock { count += 1; return count } }
}

private struct FakeDeleter: AssetDeleting {
    enum Mode: Sendable { case succeed, cancel, cancelAfter(Int) }
    let library: FakeLibrary
    let mode: Mode
    private let calls = CallCounter()

    func delete(ids: [String]) async throws(DeleteError) {
        let made = calls.next()
        switch mode {
        case .cancel: throw .cancelled
        case .cancelAfter(let allowed) where made > allowed: throw .cancelled
        default: break
        }
        await library.removeExternally(Set(ids))
    }
}

private func item(
    _ id: String, bytes: Int64, scope: LibraryScope = .personal, created: Date = Date(timeIntervalSince1970: 1000)
) -> LibraryItem {
    LibraryItem(id: id, memberIDs: [id], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                isHidden: false, created: created, duration: 0, pixelWidth: 4,
                pixelHeight: 3, primaryBytes: bytes, allResourcesBytes: bytes, sizeKnown: true,
                scope: scope, isLocal: true)
}

@MainActor
final class AppModelTests: XCTestCase {
    private var directory: URL!
    private let items = [item("A", bytes: 300), item("B", bytes: 200), item("C", bytes: 100)]

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "appmodel-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel(
        _ library: FakeLibrary, mode: FakeDeleter.Mode = .succeed,
        status: PHAuthorizationStatus = .authorized, at date: Date = Date(timeIntervalSince1970: 5000),
        existence: @escaping @Sendable ([String]) async -> Set<String> = { Set($0) }
    ) -> AppModel {
        AppModel(scanner: library, deleter: FakeDeleter(library: library, mode: mode), storeDirectory: directory,
                 now: { date }, authorization: { status },
                 requestAuthorization: { status }, existence: existence, watchesLibrary: false)
    }

    func test_addToListPersistsAcrossRelaunch() async {
        let library = FakeLibrary(items)
        let first = makeModel(library)
        await first.start()
        first.addToList(["A", "B"])
        await first.flush()

        let second = makeModel(library)
        await second.start()
        XCTAssertEqual(second.deleteList.map(\.id), ["A", "B"])
        XCTAssertEqual(second.deleteListTally, Tally(count: 2, bytes: 500))
    }

    func test_keepsExpireAfterAYearOnLaunchButListStays() async {
        let library = FakeLibrary(items)
        let first = makeModel(library)
        await first.start()
        first.keep(["A"])
        first.addToList(["B"])
        await first.flush()

        let later = Date(timeIntervalSince1970: 5000 + 366 * 86_400)
        let second = makeModel(library, at: later)
        await second.start()
        XCTAssertNil(second.decisions.decision(for: "A"))
        XCTAssertNotNil(second.decisions.decision(for: "B"))
    }

    func test_moveRecordsLogAndClearsMoved() async {
        let library = FakeLibrary(items)
        let model = makeModel(library)
        await model.start()
        model.addToList(["A", "B"])
        let outcome = await model.moveToRecentlyDeleted(model.deleteList)
        XCTAssertEqual(outcome.moved.map(\.id), ["A", "B"])
        await model.reconcileNow()  // the follow-up reconcile is queued, not awaited, by the move
        XCTAssertEqual(model.log.entries.map(\.id).sorted(), ["A", "B"])
        XCTAssertTrue(model.deleteList.isEmpty)
        XCTAssertNil(model.decisions.decision(for: "A"))
        XCTAssertEqual(model.items.map(\.id), ["C"])
    }

    func test_cancelledMoveKeepsRemainingOnList() async {
        let library = FakeLibrary(items)
        let model = makeModel(library, mode: .cancel)
        await model.start()
        model.addToList(["A", "B"])
        let outcome = await model.moveToRecentlyDeleted(model.deleteList)
        XCTAssertTrue(outcome.cancelled)
        XCTAssertEqual(model.deleteList.map(\.id), ["A", "B"])
        XCTAssertTrue(model.log.entries.isEmpty)
    }

    func test_externalDeletionPrunesList() async {
        let library = FakeLibrary(items)
        let model = makeModel(library)
        await model.start()
        model.addToList(["A", "B"])
        await library.removeExternally(["B"])
        await model.reconcileNow()
        XCTAssertEqual(model.deleteList.map(\.id), ["A"])
        XCTAssertNil(model.decisions.decision(for: "B"))
    }

    func test_accessDeniedNeverPrunes() async {
        let library = FakeLibrary(items)
        let first = makeModel(library)
        await first.start()
        first.addToList(["A"])
        await first.flush()

        // A is gone and the library was scanned before, so a wrongful prune would drop its decision.
        await library.removeExternally(["A"])
        await library.setDeniesAccess(true)
        let second = makeModel(library, status: .limited)
        await second.start()
        XCTAssertEqual(second.access, .limited)
        XCTAssertNotNil(second.decisions.decision(for: "A"))
        XCTAssertFalse(second.scan.running)
    }

    func test_partialMoveLogsOnlyMovedAndKeepsRestOnList() async {
        let library = FakeLibrary(items)
        let model = makeModel(library, mode: .cancelAfter(1))
        await model.start()
        model.addToList(["A", "B"])
        let outcome = await model.moveToRecentlyDeleted(model.deleteList, maxPerRequest: 1)
        XCTAssertEqual(outcome.requestsMade, 2)
        XCTAssertTrue(outcome.cancelled)
        XCTAssertEqual(outcome.moved.map(\.id), ["A"])
        XCTAssertEqual(model.log.entries.map(\.id), ["A"])
        XCTAssertEqual(model.deleteList.map(\.id), ["B"])
        XCTAssertNil(model.decisions.decision(for: "A"))
        XCTAssertNotNil(model.decisions.decision(for: "B"))
    }

    func test_flushBeforeStoresLoadedWritesNothing() async throws {
        let library = FakeLibrary(items)
        let first = makeModel(library)
        await first.start()
        first.addToList(["A"])
        await first.flush()

        let early = makeModel(library)
        early.addToList(["B"])
        await early.flush()  // stores not loaded yet: must not overwrite what is saved

        let second = makeModel(library)
        await second.start()
        XCTAssertEqual(second.deleteList.map(\.id), ["A"])
    }

    func test_reconcileReportingZeroChangesNeverWipesDecisions() async {
        let library = FakeLibrary([])
        let model = makeModel(library)
        await model.start()
        model.addToList(["Z"])
        await model.reconcileNow()  // started(total: 0) here means zero changes, not an empty library
        XCTAssertNotNil(model.decisions.decision(for: "Z"))
    }

    func test_fullScanReportingZeroPrunesDecisions() async {
        let first = makeModel(FakeLibrary(items))
        await first.start()
        first.addToList(["A"])
        await first.flush()

        let second = makeModel(FakeLibrary([]))
        await second.start()
        XCTAssertNil(second.decisions.decision(for: "A"))
    }

    func test_reconcileFallingBackToFullScanCountsAsAScan() async {
        let library = FakeLibrary(items, cache: [items[0]])
        await library.setReconcileFallsBack(true)
        let model = makeModel(library)
        await model.start()  // cache present, so it reconciles; the fake falls back to a full scan
        XCTAssertEqual(model.scan.total, 3)
        XCTAssertEqual(model.scan.done, 3)
        XCTAssertFalse(model.scan.running)
    }

    func test_becomingActiveRereadsPhotosAccess() async {
        let status = StatusBox(.authorized)
        let library = FakeLibrary(items)
        let model = AppModel(scanner: library, deleter: FakeDeleter(library: library, mode: .succeed),
                             storeDirectory: directory, authorization: { status.value },
                             requestAuthorization: { status.value }, watchesLibrary: false)
        await model.start()
        XCTAssertEqual(model.access, .full)
        status.value = .denied
        model.appDidBecomeActive()
        XCTAssertEqual(model.access, .denied)
    }

    func test_grantingFullAccessInSettingsStartsTheScan() async throws {
        let status = StatusBox(.denied)
        let library = FakeLibrary(items)
        await library.setDeniesAccess(true)
        let model = AppModel(scanner: library, deleter: FakeDeleter(library: library, mode: .succeed),
                             storeDirectory: directory, authorization: { status.value },
                             requestAuthorization: { status.value }, watchesLibrary: false)
        await model.start()
        XCTAssertEqual(model.access, .denied)
        XCTAssertTrue(model.items.isEmpty)
        await library.setDeniesAccess(false)
        status.value = .authorized
        model.appDidBecomeActive()
        XCTAssertEqual(model.access, .full)
        let deadline = Date().addingTimeInterval(5)
        while model.items.isEmpty, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.items.count, items.count, "returning from Settings with Full access must scan")
    }

    func test_dismissingThePromptDoesNotStartASecondScan() async throws {
        let status = StatusBox(.notDetermined)
        let gate = PromptGate()
        let library = FakeLibrary(items)
        let model = AppModel(scanner: library, deleter: FakeDeleter(library: library, mode: .succeed),
                             storeDirectory: directory, authorization: { status.value },
                             requestAuthorization: { await gate.wait(); return status.value }, watchesLibrary: false)
        await model.start()
        let request = Task { await model.requestAccess() }
        while !gate.isWaiting { try await Task.sleep(for: .milliseconds(5)) }
        // The system prompt is answered: iOS reports the app active again before the request call returns.
        status.value = .authorized
        model.appDidBecomeActive()
        // No pause here: both paths must be able to start before either has finished.
        gate.release()
        await request.value
        let calls = await library.fullScanCalls
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(model.items.count, items.count)
    }

    func test_twoRequestsAtOnceShareOneScan() async {
        let library = FakeLibrary(items)
        let model = makeModel(library)
        async let first: Void = model.requestAccess()
        async let second: Void = model.requestAccess()
        _ = await (first, second)
        let calls = await library.fullScanCalls
        XCTAssertEqual(calls, 1)
    }

    func test_restrictedAccessIsItsOwnState() async {
        let library = FakeLibrary(items)
        let model = makeModel(library, status: .restricted)
        XCTAssertEqual(model.access, .restricted)
    }

    func test_unreadableStoreIsMovedAsideNotWiped() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let bad = directory.appending(path: "decisions.json")
        try Data("not json".utf8).write(to: bad)
        let model = makeModel(FakeLibrary(items))
        await model.start()
        XCTAssertTrue(model.deleteList.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("decisions.json.corrupt-") }, "\(names)")
        XCTAssertFalse(names.contains("decisions.json"))
    }

    func test_undoOnlyOffersWhenCallerAsks() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.addToList(["A", "B"])
        XCTAssertNil(model.undo)
        model.keep(["A"], undoable: true)
        XCTAssertNotNil(model.undo)
    }

    func test_undoRevertsOnlyItsOwnItems() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.addToList(["C"])
        model.keep(["A", "B"], undoable: true)
        model.addToList(["C"])  // a later change to another item
        model.keep(["C"])
        model.performUndo()
        XCTAssertNil(model.decisions.decision(for: "A"))
        XCTAssertNil(model.decisions.decision(for: "B"))
        guard case .kept? = model.decisions.decision(for: "C") else { return XCTFail("later change was lost") }
        XCTAssertNil(model.undo)
    }

    func test_undoRestoresPreviousDecisionNotJustClears() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.addToList(["A", "B"])
        model.keep(["A", "B"], undoable: true)
        model.performUndo()
        XCTAssertEqual(model.deleteList.map(\.id), ["A", "B"])
    }

    func test_undoDoesNotResurrectPrunedItems() async {
        let library = FakeLibrary(items)
        let model = makeModel(library)
        await model.start()
        model.addToList(["A", "B"])
        model.takeOff(["A", "B"], undoable: true)
        await library.removeExternally(["B"])
        await model.reconcileNow()
        model.performUndo()
        XCTAssertEqual(model.deleteList.map(\.id), ["A"])
        XCTAssertNil(model.decisions.decision(for: "B"))
    }

    func test_contributorsKnownFollowsTheScannerAfterAScanAndAfterAReconcile() async {
        let library = FakeLibrary(items)
        await library.setContributorsKnownAfterRun(true)
        let model = makeModel(library)
        await model.start()
        XCTAssertTrue(model.contributorsKnown, "after the first scan")

        await library.setContributorsKnownAfterRun(false)
        await model.reconcileNow()
        XCTAssertFalse(model.contributorsKnown, "after a reconcile")
    }

    func test_contributorsKnownIsSeededFromTheCachedScannerState() async {
        let library = FakeLibrary(items, cache: items)
        await library.setContributorsKnown(true)
        await library.setDeniesAccess(true)  // no scan finishes, so only the seed can set it
        let model = makeModel(library)
        await model.start()
        XCTAssertTrue(model.contributorsKnown)
    }

    func test_voiceOverKeepsUndoLonger() async throws {
        let library = FakeLibrary(items)
        let model = AppModel(scanner: library, deleter: FakeDeleter(library: library, mode: .succeed),
                             storeDirectory: directory, authorization: { .authorized },
                             requestAuthorization: { .authorized }, watchesLibrary: false,
                             undoDuration: .milliseconds(50), voiceOverDuration: .seconds(5),
                             voiceOverRunning: { true })
        await model.start()
        model.keep(["A", "B"], undoable: true)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(model.undo)
    }

    func test_undoDisappearsAfterItsDuration() async throws {
        let library = FakeLibrary(items)
        let model = AppModel(scanner: library, deleter: FakeDeleter(library: library, mode: .succeed),
                             storeDirectory: directory, authorization: { .authorized },
                             requestAuthorization: { .authorized }, watchesLibrary: false,
                             undoDuration: .milliseconds(50))
        await model.start()
        model.addToList(["A", "B"], undoable: true)
        XCTAssertNotNil(model.undo)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(model.undo)
    }

    // MARK: First paint and Recently Deleted counting

    func test_libraryIsNotEmptyUntilAScanHasFinished() async {
        let library = FakeLibrary([], cache: [])
        let model = makeModel(library)
        XCTAssertFalse(model.libraryIsEmpty, "before start")
        await library.setDeniesAccess(true)
        await model.start()
        XCTAssertFalse(model.libraryIsEmpty, "a scan that never finished says nothing")
        let done = makeModel(FakeLibrary([]))
        await done.start()
        XCTAssertTrue(done.libraryIsEmpty, "a finished full scan of 0 items")
        let full = makeModel(FakeLibrary(items))
        await full.start()
        XCTAssertFalse(full.libraryIsEmpty)
    }

    func test_recentlyDeletedSkipsEntriesWhoseItemIsStillInTheLibrary() async throws {
        let store = JSONFileStore<DeletionLog>(url: directory.appending(path: "deletions.json"))
        let log = DeletionLog.empty.recording([items[0], items[1]], at: Date(timeIntervalSince1970: 4000))
        try await store.save(log)
        let library = FakeLibrary(items, cache: [items[0]])  // A is cached and present; B is not
        await library.setDeniesAccess(true)  // no scan finishes, so nothing prunes the log
        let model = makeModel(library)
        await model.start()
        XCTAssertEqual(model.recentlyDeleted, Tally(count: 1, bytes: 200), "only B is really waiting")
    }

    func test_justMovedItemsAreCountedOnceAfterTheMove() async {
        let library = FakeLibrary(items)
        let model = makeModel(library)
        await model.start()
        model.addToList(["A", "B"])
        _ = await model.moveToRecentlyDeleted(model.deleteList)
        await model.reconcileNow()  // the follow-up reconcile is queued, not awaited, by the move
        XCTAssertEqual(model.recentlyDeleted, Tally(count: 2, bytes: 500))
        XCTAssertEqual(model.summary.counted, Tally(count: 1, bytes: 100))
    }


    func test_emptiedRecentlyDeletedStopsCountingAndIsSaved() async {
        let library = FakeLibrary(items)
        let model = makeModel(library)
        await model.start()
        model.addToList(["A", "B"])
        _ = await model.moveToRecentlyDeleted(model.deleteList)
        await model.reconcileNow()
        XCTAssertEqual(model.recentlyDeleted.count, 2)
        await model.recentlyDeletedWasEmptied()
        XCTAssertEqual(model.recentlyDeleted, .zero)
        let relaunched = makeModel(library)
        await relaunched.start()
        XCTAssertEqual(relaunched.recentlyDeleted, .zero, "the emptied state survives a relaunch")
        XCTAssertTrue(relaunched.log.entries.isEmpty)
    }

    func test_emptiedRecentlyDeletedCanBeUndone() async {
        let library = FakeLibrary(items)
        let model = makeModel(library)
        await model.start()
        model.addToList(["A", "B"])
        _ = await model.moveToRecentlyDeleted(model.deleteList)
        await model.reconcileNow()
        let before = model.recentlyDeleted
        await model.recentlyDeletedWasEmptied()
        XCTAssertNotNil(model.undo, "a mistaken Yes can be taken back")
        XCTAssertEqual(model.recentlyDeletedWaiting.own, 0)
        model.undo?.undoAction?()
        XCTAssertEqual(model.recentlyDeleted, before)
        XCTAssertEqual(model.recentlyDeletedWaiting.own, 2)
        await model.flush()
        let relaunched = makeModel(library)
        await relaunched.start()
        XCTAssertEqual(relaunched.recentlyDeleted, before, "the undone state survives a relaunch")
    }

    /// Ruling 55: a saved cache is a whole library, so Biggest may say "Nothing matches" before the reconcile ends;
    /// with no cache, only a finished scan makes the set whole.
    func test_aCacheCountsAsAFullItemSetBeforeAnyScanFinishes() async {
        let cachedLibrary = FakeLibrary(items, cache: items)
        await cachedLibrary.setDeniesAccess(true)  // no scan or reconcile finishes
        let cachedModel = makeModel(cachedLibrary)
        await cachedModel.start()
        XCTAssertFalse(cachedModel.hasCompletedScan)
        XCTAssertTrue(cachedModel.hasFullItemSet)
        let fresh = FakeLibrary(items)
        await fresh.setDeniesAccess(true)
        let freshModel = makeModel(fresh)
        await freshModel.start()
        XCTAssertFalse(freshModel.hasFullItemSet, "nothing arrived and no scan finished")
    }

    // MARK: Undo is compare-and-swap

    func test_undoLeavesAnItemAloneWhenItsDecisionChangedSince() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.keep(["A", "B"], undoable: true)
        model.takeOff(["A"])
        model.addToList(["A"])  // A was changed by someone else since the Keep
        model.performUndo()
        guard case .onList? = model.decisions.decision(for: "A") else { return XCTFail("A was overwritten") }
        XCTAssertNil(model.decisions.decision(for: "B"), "B was untouched, so it goes back")
    }

    func test_everyOfferedToastIsANewToast() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.keep(["A"], undoable: true)
        let first = model.undo?.id
        model.keep(["B"], undoable: true)
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first, model.undo?.id)
    }

    func test_bulkAndHidingActionsAllOfferUndo() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.addToList(["A", "B"], undoable: true)
        XCTAssertNotNil(model.undo, "add all")
        model.performUndo()
        XCTAssertTrue(model.deleteList.isEmpty)
        model.addToList(["A"])
        model.takeOff(["A"], undoable: true)
        XCTAssertNotNil(model.undo, "take off")
        model.performUndo()
        XCTAssertEqual(model.deleteList.map(\.id), ["A"])
        model.keep(["C"], undoable: true)
        XCTAssertNotNil(model.undo, "keep")
        model.performUndo()
        XCTAssertNil(model.decisions.decision(for: "C"))
    }

    // MARK: The row button and saving

    func test_firstAddExplainsOnceWithNoUndoButton() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.toggleOnList("A")
        XCTAssertEqual(model.deleteList.map(\.id), ["A"])
        XCTAssertEqual(model.undo?.message, "Added to your delete list. Nothing is deleted yet.")
        XCTAssertNil(model.undo?.undoAction)
        XCTAssertTrue(model.settings.hasSeenFirstAddMessage)
        model.performUndo()  // dismisses the notice; there is nothing to take back
        XCTAssertEqual(model.deleteList.count, 1)
        model.toggleOnList("B")
        XCTAssertNil(model.undo, "the explanation is shown once, ever")
    }

    func test_tappingAnOnListRowTakesItOffWithUndo() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.toggleOnList("A")
        model.performUndo()
        model.toggleOnList("A")
        XCTAssertTrue(model.deleteList.isEmpty)
        XCTAssertNotNil(model.undo?.undoAction)
        model.performUndo()
        XCTAssertEqual(model.deleteList.map(\.id), ["A"])
    }

    // MARK: The deck on screen (swipe first)

    func test_theVeryFirstLaunchOpensBiggestFirst() async {
        let model = makeModel(FakeLibrary(items))
        XCTAssertFalse(model.deckReady, "the deck screen waits until the app has chosen the deck")
        await model.start()
        XCTAssertTrue(model.deckReady)
        XCTAssertEqual(model.currentDeck.kind, .biggestFirst)
        XCTAssertFalse(model.currentDeck.options.videosOnly)
        XCTAssertEqual(model.currentSavedDeck, .biggestFirst)
        XCTAssertNil(model.settings.lastDeck, "nothing was chosen yet")
    }

    func test_choosingADeckReplacesItAndIsRememberedAtTheNextLaunch() async {
        let model = makeModel(FakeLibrary(items, cache: items))
        await model.start()
        let before = model.currentDeck.id
        model.chooseDeck(.surprise)
        XCTAssertNotEqual(model.currentDeck.id, before, "a new launch, so the deck screen starts a new deck")
        guard case .surprise = model.currentDeck.kind else { return XCTFail("\(model.currentDeck.kind)") }
        XCTAssertEqual(model.settings.lastDeck, .surprise)
        await model.flush()

        let again = makeModel(FakeLibrary(items, cache: items))
        await again.start()
        XCTAssertEqual(again.currentSavedDeck, .surprise)
        guard case .surprise = again.currentDeck.kind else { return XCTFail("\(again.currentDeck.kind)") }
    }

    func test_biggestVideosIsBiggestFirstWithVideosOnlyAndTheSkipFavouritesSetting() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.update { var copy = $0; copy.skipFavouritesInDecks = false; return copy }
        model.chooseDeck(.biggestVideos)
        XCTAssertEqual(model.currentDeck.kind, .biggestFirst)
        XCTAssertTrue(model.currentDeck.options.videosOnly)
        XCTAssertFalse(model.currentDeck.options.skipFavourites)
        XCTAssertEqual(model.currentDeck.options.library, .all, "no Shared Library: every library")
        model.chooseDeck(.biggestFirst)
        XCTAssertFalse(model.currentDeck.options.videosOnly)
    }

    func test_aSavedPeriodOpensWhenItHasItemsAndFallsBackWhenNot() async {
        let year = Calendar.current.component(.year, from: Date(timeIntervalSince1970: 1000))
        let withItems = SavedDeck.period(PeriodKey(year: year, month: nil))
        let model = makeModel(FakeLibrary(items, cache: items))
        await model.start()
        model.chooseDeck(withItems)
        await model.flush()
        let reopened = makeModel(FakeLibrary(items, cache: items))
        await reopened.start()
        XCTAssertEqual(reopened.currentSavedDeck, withItems)
        XCTAssertEqual(reopened.currentDeck.kind, .period(PeriodKey(year: year, month: nil)))

        reopened.chooseDeck(.period(PeriodKey(year: year + 30, month: nil)))
        await reopened.flush()
        let empty = makeModel(FakeLibrary(items, cache: items))
        await empty.start()
        XCTAssertEqual(empty.currentSavedDeck, .biggestFirst, "a period with nothing left falls back to Biggest first")
        XCTAssertEqual(empty.currentDeck.kind, .biggestFirst)
        XCTAssertEqual(empty.settings.lastDeck, .period(PeriodKey(year: year + 30, month: nil)), "the choice itself stays")
    }

    /// nPhone, 2026-12-26: a twelve-day-old saved scan opened Biggest first on photos deleted since, each "Couldn't load".
    func test_cardsDeletedSinceTheSavedScanAreGoneBeforeTheDeckOpens() async {
        let biggest = items.max { $0.primaryBytes < $1.primaryBytes }!.id
        let library = FakeLibrary(items, cache: items)
        var opened: Set<String>?
        let model = makeModel(library, existence: { Set($0).subtracting([biggest]) })
        withObservationTracking { _ = model.deckReady } onChange: {
            MainActor.assumeIsolated { opened = model.presentIDs }
        }
        await model.start()
        XCTAssertEqual(opened?.contains(biggest), false, "gone before the deck opened")
        XCTAssertEqual(opened?.count, items.count - 1, "and nothing else")
    }

    /// Photos not ready answers "nothing exists" to everything; without full access it can answer for a part.
    func test_whenTheAppCannotTellNothingIsDropped() async {
        let answers: [(PHAuthorizationStatus, @Sendable ([String]) async -> Set<String>)] = [
            (.authorized, { _ in [] }), (.limited, { Set($0.filter { $0 == "B" }) }),
        ]
        for (status, existence) in answers {
            let model = makeModel(FakeLibrary(items, cache: items), status: status, existence: existence)
            await model.start()
            let left = await model.cardVanished("A", next: ["B", "C"])
            XCTAssertFalse(left, "\(status.rawValue)")
            XCTAssertEqual(model.items.count, items.count, "\(status.rawValue)")
        }
    }

    /// All of a saved deck was deleted in Photos: it falls back like any deck with nothing left.
    func test_aSavedDeckWhoseCardsAllVanishedFallsBackToBiggestFirst() async {
        let old = item("OLD", bytes: 50, created: Date(timeIntervalSince1970: 400_000_000))
        let all = items + [old]
        let year = SavedDeck.period(PeriodKey(year: Calendar.current.component(.year, from: old.created!), month: nil))
        let model = makeModel(FakeLibrary(all, cache: all))
        await model.start()
        model.chooseDeck(year)
        await model.flush()
        let reopened = makeModel(FakeLibrary(all, cache: all), existence: { Set($0).subtracting(["OLD"]) })
        await reopened.start()
        XCTAssertEqual(reopened.currentSavedDeck, .biggestFirst)
    }

    func test_aCardThatVanishedIsTakenOutWithTheNextOnesThatWentToo() async {
        let ids = items.map(\.id)
        let gone: Set<String> = [ids[0], ids[1]]
        let model = makeModel(FakeLibrary(items), existence: { Set($0).subtracting(gone) })
        await model.start()
        let there = await model.cardVanished(ids[2], next: [])
        XCTAssertFalse(there, "still in the library: it only failed to load")
        XCTAssertNotNil(model.item(id: ids[2]))
        let left = await model.cardVanished(ids[0], next: Array(ids.dropFirst()))
        XCTAssertTrue(left)
        XCTAssertEqual(Set(ids.filter { model.item(id: $0) == nil }), gone)
    }

    /// Re-picking the deck in use only closes the sheet once the deck was built from the whole library; a deck started
    /// during the first scan starts over from everything found.
    func test_theDeckInUseIsTheSameChoiceBuiltFromTheWholeLibrary() async {
        let fresh = makeModel(FakeLibrary(items))
        XCTAssertFalse(fresh.isDeckInUse(.biggestFirst), "no deck yet")
        let model = makeModel(FakeLibrary(items, cache: items))
        await model.start()
        model.chooseDeck(.surprise)
        XCTAssertTrue(model.isDeckInUse(.surprise))
        XCTAssertFalse(model.isDeckInUse(.biggestFirst))
        XCTAssertFalse(model.isDeckInUse(.biggestVideos))
    }

    /// Final review Important 4: every saved deck with nothing left falls back, not only a period. The library holds
    /// photos only, so Biggest videos has nothing to show.
    func test_aSavedBiggestVideosWithNoVideosFallsBackToBiggestFirst() async {
        let model = makeModel(FakeLibrary(items, cache: items))
        await model.start()
        model.chooseDeck(.biggestVideos)
        await model.flush()
        let reopened = makeModel(FakeLibrary(items, cache: items))
        await reopened.start()
        XCTAssertEqual(reopened.currentSavedDeck, .biggestFirst, "no videos left: Biggest first")
        XCTAssertEqual(reopened.currentDeck.kind, .biggestFirst)
        XCTAssertFalse(reopened.currentDeck.options.videosOnly)
        XCTAssertEqual(reopened.settings.lastDeck, .biggestVideos, "the choice itself stays")
    }

    /// The same for Surprise me once everything is decided.
    func test_aSavedSurpriseWithEverythingDecidedFallsBackToBiggestFirst() async {
        let model = makeModel(FakeLibrary(items, cache: items))
        await model.start()
        model.chooseDeck(.surprise)
        model.keep(items.map(\.id))
        await model.flush()
        let reopened = makeModel(FakeLibrary(items, cache: items))
        await reopened.start()
        XCTAssertEqual(reopened.currentSavedDeck, .biggestFirst)
        XCTAssertEqual(reopened.settings.lastDeck, .surprise)
    }

    /// Final review Important 5: Skip favourites, the role answer and Show first restart the deck on screen through
    /// one path, wherever they are changed (Settings writes through `update`, as the role question does).
    func test_deckDefiningSettingsRestartTheDeckFromAnywhere() async {
        let shared = items + [item("S", bytes: 900, scope: .sharedOthers)]
        let model = makeModel(FakeLibrary(shared, cache: shared))
        await model.start()
        model.chooseDeck(.biggestVideos)
        var id = model.currentDeck.id

        model.update { var copy = $0; copy.skipFavouritesInDecks = false; return copy }
        XCTAssertNotEqual(model.currentDeck.id, id, "Skip favourites restarts the deck")
        XCTAssertFalse(model.currentDeck.options.skipFavourites)
        XCTAssertTrue(model.currentDeck.options.videosOnly, "the same deck")
        XCTAssertEqual(model.currentSavedDeck, .biggestVideos)
        id = model.currentDeck.id

        model.update { var copy = $0; copy.role = .organizer; return copy }
        XCTAssertNotEqual(model.currentDeck.id, id, "the role answer restarts it")
        XCTAssertEqual(model.currentDeck.options.library, .all)
        id = model.currentDeck.id

        model.update { var copy = $0; copy.defaultLibrary = .shared; return copy }
        XCTAssertNotEqual(model.currentDeck.id, id, "Show first restarts it")
        XCTAssertEqual(model.currentDeck.options.library, .shared)
        id = model.currentDeck.id

        model.update { var copy = $0; copy.planBytes = 50_000_000_000; return copy }
        model.update { var copy = $0; copy.autoplayOnCellular.toggle(); return copy }
        XCTAssertEqual(model.currentDeck.id, id, "other settings leave the deck alone")
        model.update { var copy = $0; copy.role = .participant; return copy }
        XCTAssertNotEqual(model.currentDeck.id, id, "a participant's deck holds nothing shared, though its options are the same")
        id = model.currentDeck.id
        model.update { var copy = $0; copy.role = .participant; return copy }
        XCTAssertEqual(model.currentDeck.id, id, "the same answer again restarts nothing")
    }

    func test_theFirstRoleAnswerRestartsADeckItTakesSharedItemsFrom() async {
        let shared = items + [item("S", bytes: 900, scope: .sharedOthers)]
        let model = makeModel(FakeLibrary(shared, cache: shared))
        await model.start()
        model.update { var copy = $0; copy.defaultLibrary = .all; return copy }
        XCTAssertNil(model.settings.role)
        XCTAssertEqual(model.currentDeck.options.library, .all)
        let id = model.currentDeck.id
        model.update { var copy = $0; copy.role = .participant; return copy }
        XCTAssertNotEqual(model.currentDeck.id, id)
    }

    func test_aRoleChangeThatTakesNothingFromTheDeckLeavesItAlone() async {
        let shared = items + [item("S", bytes: 900, scope: .sharedOthers)]
        let model = makeModel(FakeLibrary(shared, cache: shared))
        await model.start()
        var id = model.currentDeck.id
        model.update { var copy = $0; copy.role = .participant; return copy }
        XCTAssertEqual(model.currentDeck.id, id, "the deck held only the person's own library already")
        model.update { var copy = $0; copy.defaultLibrary = .all; copy.role = .organizer; return copy }
        id = model.currentDeck.id
        model.update { var copy = $0; copy.role = .noSharedLibrary; return copy }
        XCTAssertEqual(model.currentDeck.id, id, "both count everything")

        let alone = makeModel(FakeLibrary(items, cache: items))
        await alone.start()
        id = alone.currentDeck.id
        alone.update { var copy = $0; copy.role = .participant; return copy }
        XCTAssertEqual(alone.currentDeck.id, id, "nothing shared to leave out")
    }

    /// Biggest first stood in for a saved deck with nothing left. Picking it makes it the choice, without starting it over.
    func test_pickingTheDeckTheAppFellBackToIsSavedAndKeepsItsPlace() async {
        let model = makeModel(FakeLibrary(items, cache: items))
        await model.start()
        model.chooseDeck(.biggestVideos)
        await model.flush()
        let reopened = makeModel(FakeLibrary(items, cache: items))
        await reopened.start()
        XCTAssertEqual(reopened.currentSavedDeck, .biggestFirst)
        let id = reopened.currentDeck.id
        reopened.pickDeck(.biggestFirst)
        XCTAssertEqual(reopened.settings.lastDeck, .biggestFirst)
        XCTAssertEqual(reopened.currentDeck.id, id, "the deck in use is not started over")
        reopened.pickDeck(.surprise)
        XCTAssertEqual(reopened.settings.lastDeck, .surprise)
        XCTAssertNotEqual(reopened.currentDeck.id, id)
    }

    /// Final review Important 6: until the role question is answered every deck holds only the person's own library,
    /// not just the first run's; Your space still counts the Shared Library.
    func test_anUnansweredRoleKeepsEveryDeckToTheOwnLibrary() async {
        let shared = items + [item("S", bytes: 900, scope: .sharedOthers)]
        let model = makeModel(FakeLibrary(shared, cache: shared))
        await model.start()
        XCTAssertNil(model.settings.role)
        XCTAssertTrue(model.summary.hasSharedLibrary)
        XCTAssertEqual(model.currentDeck.options.library, .personal, "at launch")
        for saved in [SavedDeck.biggestFirst, .biggestVideos, .surprise] {
            model.chooseDeck(saved)
            XCTAssertEqual(model.currentDeck.options.library, .personal, "\(saved)")
        }
        model.setSkipFavourites(false)
        XCTAssertEqual(model.currentDeck.options.library, .personal, "after the chooser's Skip favourites")
        XCTAssertEqual(model.summary.sharedOthers.bytes, 900, "Your space still counts other people's shared items")
        model.update { var copy = $0; copy.role = .organizer; return copy }
        XCTAssertEqual(model.currentDeck.options.library, .all, "once answered Yes, everything")
    }

    /// With no saved scan the library is not known yet: Biggest first, the one deck that fills as the scan runs.
    func test_withoutASavedScanTheDeckIsBiggestFirst() async {
        let model = makeModel(FakeLibrary(items, cache: items))
        await model.start()
        model.chooseDeck(.surprise)
        await model.flush()
        let fresh = makeModel(FakeLibrary(items))
        await fresh.start()
        XCTAssertEqual(fresh.currentDeck.kind, .biggestFirst)
    }

    func test_skipFavouritesFromTheChooserIsSavedAndRestartsTheDeck() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        XCTAssertTrue(model.currentDeck.options.skipFavourites)
        let before = model.currentDeck.id
        model.setSkipFavourites(false)
        XCTAssertFalse(model.settings.skipFavouritesInDecks)
        XCTAssertFalse(model.currentDeck.options.skipFavourites)
        XCTAssertNotEqual(model.currentDeck.id, before)
        let same = model.currentDeck.id
        model.setSkipFavourites(false)
        XCTAssertEqual(model.currentDeck.id, same, "no change, no restart")
    }

    func test_includeFavouritesRestartsTheSameDeckWithoutChangingTheSetting() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.chooseDeck(.biggestVideos)
        let before = model.currentDeck.id
        model.includeFavouritesInCurrentDeck()
        XCTAssertNotEqual(model.currentDeck.id, before)
        XCTAssertFalse(model.currentDeck.options.skipFavourites)
        XCTAssertTrue(model.currentDeck.options.videosOnly)
        XCTAssertTrue(model.settings.skipFavouritesInDecks)
    }

    // MARK: Emptiness needs two scans

    func test_oneEmptyFullScanNeverWipesACacheButTwoDo() async {
        let first = makeModel(FakeLibrary(items))
        await first.start()
        first.addToList(["A"])
        await first.flush()

        let library = FakeLibrary([], cache: items)
        await library.setReconcileFallsBack(true)
        let model = makeModel(library)
        await model.start()  // cached items, so this reconciles, falls back to a full scan and finds nothing
        XCTAssertEqual(model.items.count, 3, "one empty scan changes nothing")
        XCTAssertNotNil(model.decisions.decision(for: "A"))
        await model.reconcileNow()  // the second completed full scan also finds nothing
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNil(model.decisions.decision(for: "A"))
    }

    func test_aScanThatFindsItemsResetsTheEmptyScanCount() async {
        let library = FakeLibrary([], cache: items)
        await library.setReconcileFallsBack(true)
        let model = makeModel(library)
        await model.start()
        await library.setLibrary(items)
        await model.reconcileNow()  // finds items: the count starts over
        await library.setLibrary([])
        await model.reconcileNow()  // one empty scan again
        XCTAssertEqual(model.items.count, 3)
    }


    /// The review's four steps: a glitchy empty scan, a reconcile that delivers something, another glitchy
    /// empty scan, then an ordinary later reconcile. Nothing may be lost, and the scanner never drops its cache.
    func test_glitchyEmptyScansInterleavedWithReconcilesNeverWipeAnything() async {
        let first = makeModel(FakeLibrary(items))
        await first.start()
        first.addToList(["A"])
        first.keep(["B"])
        await first.flush()

        let library = FakeLibrary([], cache: items)
        await library.setReconcileFallsBack(true)
        let model = makeModel(library)
        await model.start()  // 1. full scan reports 0 over a cache that had items
        XCTAssertEqual(model.items.count, 3)

        await library.setLibrary(items)  // Photos answers normally again
        await library.setReconcileFallsBack(false)
        await library.setReconcileBatch([items[2]])
        await model.reconcileNow()  // 2. a reconcile delivers a batch
        XCTAssertEqual(model.items.count, 3)

        await library.setLibrary([])
        await library.setReconcileFallsBack(true)
        await model.reconcileNow()  // 3. a reconcile falls back to a full scan that glitches to 0 again
        XCTAssertEqual(model.items.count, 3, "one empty scan since the reconcile found something")
        let commits = await library.successfulCommits
        XCTAssertEqual(commits, 0, "the scanner never dropped its cache")

        await library.setLibrary(items)
        await library.setReconcileFallsBack(false)
        await library.setReconcileBatch([items[0]])
        await model.reconcileNow()  // 4. an ordinary later change touches one item
        XCTAssertEqual(model.items.count, 3)
        guard case .onList? = model.decisions.decision(for: "A") else { return XCTFail("A left the list") }
        guard case .kept? = model.decisions.decision(for: "B") else { return XCTFail("B was forgotten") }
    }

    /// The same four steps when step 2 is a reconcile that brings no batch: the scanner clears its marker on any
    /// completed run, so the scanner's count must start over on it too, or the next glitch alone wipes everything.
    private func assertAConfirmingRunWithoutABatchResetsTheCount(
        step2: (FakeLibrary) async -> Void, survivors: Set<String>, line: UInt = #line
    ) async {
        let first = makeModel(FakeLibrary(items))
        await first.start()
        first.addToList(["A"])
        first.keep(["B"])
        await first.flush()

        let library = FakeLibrary([], cache: items)
        await library.setReconcileFallsBack(true)
        let model = makeModel(library)
        await model.start()  // 1. full scan reports 0 over a cache that had items
        XCTAssertEqual(model.items.count, 3, line: line)

        await step2(library)
        await library.setReconcileFallsBack(false)
        await model.reconcileNow()  // 2. a reconcile with a valid token and no batch
        XCTAssertEqual(Set(model.items.map(\.id)), survivors, line: line)

        await library.setLibrary([])
        await library.setReconcileFallsBack(true)
        await model.reconcileNow()  // 3. a fallback full scan glitches to 0 again
        let commits = await library.successfulCommits
        XCTAssertEqual(commits, 0, "only one empty scan since the reconcile", line: line)
        XCTAssertEqual(Set(model.items.map(\.id)), survivors, "one empty scan changes nothing", line: line)
        guard case .onList? = model.decisions.decision(for: "A") else { return XCTFail("A left the list", line: line) }
        guard case .kept? = model.decisions.decision(for: "B") else { return XCTFail("B was forgotten", line: line) }

        await library.setLibrary(items.filter { survivors.contains($0.id) })
        await library.setReconcileFallsBack(false)
        await model.reconcileNow()  // 4. Photos answers normally again
        XCTAssertEqual(Set(model.items.map(\.id)), survivors, line: line)
        guard case .onList? = model.decisions.decision(for: "A") else { return XCTFail("A left the list", line: line) }
    }

    func test_aReconcileWithNoChangesResetsTheEmptyScanCount() async {
        let all = Set(items.map(\.id))
        await assertAConfirmingRunWithoutABatchResetsTheCount(
            step2: { [items] in await $0.setLibrary(items) }, survivors: all)
    }

    func test_aReconcileWithOnlyDeletionsResetsTheEmptyScanCount() async {
        await assertAConfirmingRunWithoutABatchResetsTheCount(
            step2: { [items] in await $0.setLibrary(Array(items.prefix(2))) }, survivors: ["A", "B"])
    }

    /// Ruling 29: a run the scanner completed counts even if the app stopped listening before `.finished`.
    func test_aRunTheAppStoppedListeningToStillStartsTheEmptyCountOver() async {
        let first = makeModel(FakeLibrary(items))
        await first.start()
        first.addToList(["A"])
        first.keep(["B"])
        await first.flush()

        let library = FakeLibrary([], cache: items)
        await library.setReconcileFallsBack(true)
        let model = makeModel(library)
        await model.start()  // 1. full scan reports 0 over a cache that had items

        await library.setLibrary(items)
        await library.setReconcileFallsBack(false)
        await library.setReconcileHangs(true)
        let calls = await library.reconcileCalls
        let run = Task { await model.reconcileNow() }
        while await library.reconcileCalls == calls { await Task.yield() }
        run.cancel()  // 2. the reconcile completes in the scanner; the app never sees `.finished`
        await run.value
        await library.setReconcileHangs(false)

        await library.setLibrary([])
        await library.setReconcileFallsBack(true)
        await model.reconcileNow()  // 3. one empty scan since the scanner's last completed run
        XCTAssertEqual(model.items.count, 3, "one empty scan changes nothing")
        guard case .onList? = model.decisions.decision(for: "A") else { return XCTFail("A left the list") }
        guard case .kept? = model.decisions.decision(for: "B") else { return XCTFail("B was forgotten") }
    }

    /// Waits (up to 15 s) for the fake scanner to have started `count` more reconciles than `baseline`.
    private func waitForReconciles(_ library: FakeLibrary, baseline: Int, count: Int) async throws {
        let deadline = Date().addingTimeInterval(15)
        while await library.reconcileCalls < baseline + count, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        let reached = await library.reconcileCalls
        if reached < baseline + count {
            XCTFail("timed out waiting for \(count) reconcile(s) after \(baseline); saw \(reached - baseline)")
        }
    }

    /// The scanner applied this reconcile and saved its token the moment it ran; the app must still get its items
    /// even though another request arrives while the events are on their way.
    func test_aSecondReconcileRequestDoesNotCutOffOneThatIsDelivering() async throws {
        let library = FakeLibrary(items, cache: items)
        let model = makeModel(library)
        await model.start()
        let fresh = item("D", bytes: 400)
        await library.setReconcileBatch([fresh])  // the scanner's cache has it from the moment the run applies
        await library.setReconcileHangs(true)
        let calls = await library.reconcileCalls
        model.appDidBecomeActive()  // schedules a reconcile after the debounce
        try await waitForReconciles(library, baseline: calls, count: 1)
        await library.setReconcileHangs(false)
        await library.setReconcileBatch([])  // a later reconcile must not hand D over again
        await library.setLibrary(items + [fresh])  // Photos really has D, so the queued reconcile keeps it
        model.appDidBecomeActive()  // another request while the first is mid-delivery
        await library.releaseHungReconcile(batch: [fresh])
        try await waitForReconciles(library, baseline: calls, count: 2)
        try await Task.sleep(for: .seconds(1))  // let the queued run finish and be consumed
        XCTAssertTrue(model.items.contains { $0.id == "D" }, "the in-flight reconcile's new item is in the end state")
    }

    /// A sync storm sends a notification every second or two. One reconcile that starts after the latest of them
    /// covers all the earlier ones, so at most one may wait behind the one running.
    func test_manyRequestsWhileOneRunsQueueOnlyOneMoreReconcile() async throws {
        let library = FakeLibrary(items, cache: items)
        let model = makeModel(library)
        await model.start()
        await library.setReconcileHangs(true)
        let calls = await library.reconcileCalls
        model.appDidBecomeActive()
        try await waitForReconciles(library, baseline: calls, count: 1)
        await library.setReconcileHangs(false)
        for _ in 0..<3 {  // three requests, each outliving its debounce while the first reconcile is still open
            model.appDidBecomeActive()
            try await Task.sleep(for: .milliseconds(1300))
        }
        await library.releaseHungReconcile(batch: [])
        try await waitForReconciles(library, baseline: calls, count: 2)
        try await Task.sleep(for: .seconds(1))
        let total = await library.reconcileCalls
        XCTAssertEqual(total, calls + 2, "one running plus one waiting, however many requests came in")
    }

    func test_twoConsecutiveEmptyScansTellTheScannerToDropItsCache() async {
        let library = FakeLibrary([], cache: items)
        await library.setReconcileFallsBack(true)
        let model = makeModel(library)
        await model.start()
        var commits = await library.successfulCommits
        XCTAssertEqual(commits, 0, "the first one is not believed")
        XCTAssertEqual(model.items.count, 3)
        await model.reconcileNow()
        commits = await library.successfulCommits
        XCTAssertEqual(commits, 1, "the second one is")
        XCTAssertTrue(model.items.isEmpty)
    }


    /// The race: the second empty scan is on its way to being committed when a full run lands. The commit is
    /// refused, so nothing is pruned and the library the later run found is kept.
    func test_aFilledRunBetweenTheSecondEmptyScanAndTheCommitStopsTheCommit() async {
        let first = makeModel(FakeLibrary(items))
        await first.start()
        first.addToList(["A"])
        first.keep(["B"])
        await first.flush()

        let library = FakeLibrary([], cache: items)
        await library.setReconcileFallsBack(true)
        let model = makeModel(library)
        await model.start()  // first empty scan: held back
        await library.setFillBeforeCommit(items)
        await model.reconcileNow()  // second empty scan; before its commit, Photos recovers and a run fills the cache
        let asked = await library.commitCalls
        XCTAssertEqual(asked, 2, "the app asked after each empty scan")
        let commits = await library.successfulCommits
        XCTAssertEqual(commits, 0)
        XCTAssertEqual(model.items.count, 3, "but the refused commit left the library alone")
        guard case .onList? = model.decisions.decision(for: "A") else { return XCTFail("A left the list") }
        guard case .kept? = model.decisions.decision(for: "B") else { return XCTFail("B was forgotten") }
        let existing = await library.existingIDs()
        XCTAssertEqual(existing, Set(items.map(\.id)))
    }


    func test_aRefusedCommitIsNeverTreatedAsAnEmptyLibrary() async {
        let first = makeModel(FakeLibrary(items))
        await first.start()
        first.addToList(["A"])
        await first.flush()

        let library = FakeLibrary([], cache: items)
        await library.setReconcileFallsBack(true)
        await library.setRefusesWithEmptyCache(true)
        let model = makeModel(library)
        await model.start()
        await model.reconcileNow()  // second empty scan; the scanner refuses the commit
        XCTAssertEqual(model.items.count, 3)
        guard case .onList? = model.decisions.decision(for: "A") else { return XCTFail("A left the list") }
    }

}

/// Holds a fake permission prompt open until the test lets it return.
private final class PromptGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    var isWaiting: Bool { lock.withLock { continuation != nil } }
    func wait() async {
        await withCheckedContinuation { c in lock.withLock { continuation = c } }
    }
    func release() { lock.withLock { let c = continuation; continuation = nil; return c }?.resume() }
}

private final class StatusBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: PHAuthorizationStatus
    init(_ status: PHAuthorizationStatus) { stored = status }
    var value: PHAuthorizationStatus {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}