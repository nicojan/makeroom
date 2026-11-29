import MakeRoomCore
import Photos
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

/// A library held in memory: the scanner reads it and the deleter changes it.
private actor FakeLibrary: LibraryScanning {
    private(set) var library: [LibraryItem]
    private var completed = false
    private let cache: [LibraryItem]
    var deniesAccess = false

    init(_ items: [LibraryItem], cache: [LibraryItem] = []) {
        library = items
        self.cache = cache
    }

    func setDeniesAccess(_ value: Bool) { deniesAccess = value }
    func removeExternally(_ ids: Set<String>) { library.removeAll { ids.contains($0.id) } }

    func cached() async -> [LibraryItem] { cache }

    func fullScan() -> AsyncStream<ScanEvent> {
        if deniesAccess { return AsyncStream { $0.yield(.accessDenied); $0.finish() } }
        completed = true
        let snapshot = library
        return AsyncStream { c in
            c.yield(.started(total: snapshot.count))
            if !snapshot.isEmpty { c.yield(.batch(snapshot)) }
            c.yield(.finished)
            c.finish()
        }
    }

    func reconcile() -> AsyncStream<ScanEvent> {
        if deniesAccess { return AsyncStream { $0.yield(.accessDenied); $0.finish() } }
        let live = Set(library.map(\.id))
        let gone = cache.map(\.id).filter { !live.contains($0) }
        completed = true
        return AsyncStream { c in
            if !gone.isEmpty { c.yield(.removed(gone)) }
            c.yield(.finished)
            c.finish()
        }
    }

    func existingIDs() async -> Set<String>? { completed ? Set(library.flatMap(\.memberIDs)) : nil }
}

private struct FakeDeleter: AssetDeleting {
    enum Mode: Sendable { case succeed, cancel }
    let library: FakeLibrary
    let mode: Mode

    func delete(ids: [String]) async throws(DeleteError) {
        if mode == .cancel { throw .cancelled }
        await library.removeExternally(Set(ids))
    }
}

private func item(_ id: String, bytes: Int64) -> LibraryItem {
    LibraryItem(id: id, memberIDs: [id], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                isHidden: false, created: Date(timeIntervalSince1970: 1000), duration: 0, pixelWidth: 4,
                pixelHeight: 3, primaryBytes: bytes, allResourcesBytes: bytes, sizeKnown: true,
                scope: .personal, isLocal: true)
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
        status: PHAuthorizationStatus = .authorized
    ) -> AppModel {
        AppModel(scanner: library, deleter: FakeDeleter(library: library, mode: mode), storeDirectory: directory,
                 now: { Date(timeIntervalSince1970: 5000) }, authorization: { status },
                 requestAuthorization: { status }, watchesLibrary: false)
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

    func test_moveRecordsLogAndClearsMoved() async {
        let library = FakeLibrary(items)
        let model = makeModel(library)
        await model.start()
        model.addToList(["A", "B"])
        let outcome = await model.moveToRecentlyDeleted(model.deleteList)
        XCTAssertEqual(outcome.moved.map(\.id), ["A", "B"])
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

        await library.setDeniesAccess(true)
        let second = makeModel(library, status: .limited)
        await second.start()
        XCTAssertEqual(second.access, .limited)
        XCTAssertNotNil(second.decisions.decision(for: "A"))
        XCTAssertFalse(second.scan.running)
    }

    func test_emptyLibraryThatReportedZeroPrunesButNeverOnUnreportedEmpty() async {
        let library = FakeLibrary([])
        let model = makeModel(library)
        await model.start()
        XCTAssertEqual(model.access, .full)
        model.addToList(["Z"])
        await model.reconcileNow()
        // A reconcile that reported no total must not wipe decisions on an empty set.
        XCTAssertNotNil(model.decisions.decision(for: "Z"))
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

    func test_bulkActionOffersUndoAndUndoRestores() async {
        let model = makeModel(FakeLibrary(items))
        await model.start()
        model.addToList(["A", "B"])
        XCTAssertNotNil(model.undo)
        model.keep(["A", "B"])
        XCTAssertTrue(model.deleteList.isEmpty)
        model.performUndo()
        XCTAssertEqual(model.deleteList.map(\.id), ["A", "B"])
        XCTAssertNil(model.undo)
    }

    func test_undoDisappearsAfterItsDuration() async throws {
        let library = FakeLibrary(items)
        let model = AppModel(scanner: library, deleter: FakeDeleter(library: library, mode: .succeed),
                             storeDirectory: directory, authorization: { .authorized },
                             requestAuthorization: { .authorized }, watchesLibrary: false,
                             undoDuration: .milliseconds(50))
        await model.start()
        model.addToList(["A", "B"])
        XCTAssertNotNil(model.undo)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(model.undo)
    }
}
