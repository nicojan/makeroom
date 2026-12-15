import MakeRoomCore
import Photos
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

/// Ruling 58.3: the first run ends in a Biggest first deck, and a deck opened during the first scan grows as the
/// scan finds bigger items.

/// Opens or closes once; anyone waiting goes on when it opens.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var open = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        await withCheckedContinuation { c in
            let resumeNow = lock.withLock { () -> Bool in
                if open { return true }
                waiting.append(c)
                return false
            }
            if resumeNow { c.resume() }
        }
    }

    func release() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            open = true
            defer { waiting = [] }
            return waiting
        }
        all.forEach { $0.resume() }
    }
}

/// A first scan in batches; each batch waits for its gate (nil: no wait).
private actor BatchScanner: LibraryScanning {
    let steps: [(gate: Gate?, items: [LibraryItem])]
    init(_ steps: [(gate: Gate?, items: [LibraryItem])]) { self.steps = steps }

    func cached() async -> [LibraryItem] { [] }
    func fullScan() async -> AsyncStream<ScanEvent> {
        let steps = steps
        return AsyncStream { continuation in
            Task {
                continuation.yield(.started(total: steps.reduce(0) { $0 + $1.items.count }))
                for step in steps {
                    if let gate = step.gate { await gate.wait() }
                    continuation.yield(.batch(step.items))
                }
                continuation.yield(.finished)
                continuation.finish()
            }
        }
    }
    func reconcile() async -> AsyncStream<ScanEvent> { AsyncStream { $0.yield(.finished); $0.finish() } }
    func existingIDs() async -> Set<String>? { Set(steps.flatMap { $0.items.map(\.id) }) }
    func contributorsKnown() async -> Bool { true }
    func commitEmptyLibrary() async -> Bool { false }
}

private struct NoDeleter: AssetDeleting {
    func delete(ids: [String]) async throws(DeleteError) {}
}

private final class Status: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: PHAuthorizationStatus
    init(_ status: PHAuthorizationStatus) { stored = status }
    var value: PHAuthorizationStatus {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

private func entry(_ id: String, bytes: Int64, scope: LibraryScope = .personal, favourite: Bool = false) -> LibraryItem {
    LibraryItem(id: id, memberIDs: [id], kind: .photo, traits: [], isFavorite: favourite, hasEdits: false,
                isHidden: false, created: Date(timeIntervalSince1970: 1_700_000_000), duration: 0, pixelWidth: 4,
                pixelHeight: 3, primaryBytes: bytes, allResourcesBytes: bytes, sizeKnown: true, scope: scope,
                isLocal: true)
}

@MainActor
final class DeckGrowthTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "deckgrowth-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: directory) }

    private func makeApp(_ scanner: BatchScanner, status: Status) -> AppModel {
        AppModel(scanner: scanner, deleter: NoDeleter(), storeDirectory: directory,
                 authorization: { status.value }, requestAuthorization: { status.value }, watchesLibrary: false)
    }

    private func until(_ timeout: Duration = .seconds(5), _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }

    private func biggestFirst(_ app: AppModel) -> DeckModel {
        DeckModel(launch: DeckLaunch.fromHomeRow(.biggestFirst, settings: app.settings), app: app,
                  growthInterval: .milliseconds(20))
    }

    // MARK: First run

    func test_firstGrantStartsABiggestFirstDeck() async {
        let status = Status(.notDetermined)
        let app = makeApp(BatchScanner([(nil, [entry("A", bytes: 300)])]), status: status)
        await app.start()
        let before = app.currentDeck.id
        status.value = .authorized
        await app.requestAccess()
        XCTAssertTrue(app.deckReady)
        XCTAssertNotEqual(app.currentDeck.id, before, "the first-run deck replaces the one chosen at start")
        XCTAssertEqual(app.currentDeck.kind, .biggestFirst)
        XCTAssertEqual(app.currentDeck.options.library, .personal, "own library until the role is known")
        XCTAssertNil(app.settings.lastDeck)
    }

    func test_launchWithAccessAlreadyGivenOpensBiggestFirst() async {
        let app = makeApp(BatchScanner([(nil, [entry("A", bytes: 300)])]), status: Status(.authorized))
        await app.start()
        XCTAssertTrue(app.deckReady)
        XCTAssertEqual(app.currentDeck.kind, .biggestFirst)
    }

    func test_aDeniedGrantStartsNoDeck() async {
        let status = Status(.notDetermined)
        let app = makeApp(BatchScanner([]), status: status)
        await app.start()
        let before = app.currentDeck.id
        status.value = .denied
        await app.requestAccess()
        XCTAssertEqual(app.currentDeck.id, before)
    }

    /// During the first scan the Shared Library may not have been found yet: until the scan is over, a deck from the
    /// chooser, from a settings change or from picking again treats it as there, so an unanswered role keeps to the
    /// person's own library (final review follow-up B3).
    func test_duringTheFirstScanAnUnansweredRoleStillKeepsDecksToTheOwnLibrary() async throws {
        let later = Gate()
        let app = makeApp(BatchScanner([
            (nil, [entry("P", bytes: 300)]),
            (later, [entry("S", bytes: 900, scope: .sharedOthers)]),
        ]), status: Status(.authorized))
        let scan = Task { await app.start() }
        try await until { app.items.count == 1 }
        XCTAssertFalse(app.hasFullItemSet, "still scanning")
        XCTAssertFalse(app.summary.hasSharedLibrary, "no shared item found yet")
        XCTAssertEqual(app.deckOptions().library, .personal)
        app.chooseDeck(.biggestVideos)
        XCTAssertEqual(app.currentDeck.options.library, .personal, "a deck picked mid-scan")
        app.setSkipFavourites(false)
        XCTAssertEqual(app.currentDeck.options.library, .personal, "after Skip favourites mid-scan")
        later.release()
        await scan.value
        XCTAssertTrue(app.summary.hasSharedLibrary)
        XCTAssertEqual(app.deckOptions().library, .personal, "and once the scan is over")
    }

    func test_withoutASharedLibraryAFinishedScanCoversEverything() async {
        let app = makeApp(BatchScanner([(nil, [entry("P", bytes: 300)])]), status: Status(.authorized))
        await app.start()
        XCTAssertTrue(app.hasFullItemSet)
        XCTAssertEqual(app.deckOptions().library, .all, "nothing to choose between")
    }

    // MARK: Growing

    func test_deckGrowsDuringTheScanWithoutChangingTheCardOnScreen() async throws {
        let second = Gate()
        let app = makeApp(BatchScanner([
            (nil, [entry("B", bytes: 200), entry("D", bytes: 50)]),
            (second, [entry("A", bytes: 300), entry("C", bytes: 100)]),
        ]), status: Status(.authorized))
        let scan = Task { await app.start() }
        try await until { app.items.count == 2 }
        let deck = biggestFirst(app)
        await deck.prepare()
        XCTAssertEqual(deck.current?.id, "B")
        XCTAssertEqual(deck.count, 2)
        deck.mediaPhase(.loaded, for: "B")
        second.release()
        await scan.value
        deck.itemsChanged()  // MainDeckScreen does this on every change of app.itemsVersion
        try await until { deck.count == 4 }
        XCTAssertEqual(deck.count, 4, "the bigger items found later join the deck")
        XCTAssertEqual(deck.current?.id, "B", "the card on screen never changes")
        XCTAssertEqual(deck.phase, .loaded, "and its picture is not reloaded")
        deck.decide(.keep, for: "B")
        XCTAssertEqual(deck.current?.id, "A", "the biggest item found later comes next")
        deck.decide(.keep, for: "A")
        XCTAssertEqual(deck.current?.id, "C")
        deck.undo()
        deck.undo()
        XCTAssertEqual(deck.current?.id, "B", "undo still goes back through the grown deck")
        XCTAssertNil(app.decisions.decision(for: "B"))
    }

    func test_aDeckOpenedBeforeAnyItemSaysStillLookingThenFills() async throws {
        let first = Gate()
        let app = makeApp(BatchScanner([(first, [entry("A", bytes: 300), entry("B", bytes: 200)])]),
                          status: Status(.authorized))
        let scan = Task { await app.start() }
        let deck = biggestFirst(app)
        await deck.prepare()
        XCTAssertEqual(deck.count, 0)
        XCTAssertEqual(deck.emptyReason, .stillLooking, "not 'nothing here' while the scan is still running")
        XCTAssertEqual(deck.stage, .playing, "and not the end summary")
        first.release()
        await scan.value
        deck.itemsChanged()
        try await until { deck.current != nil }
        XCTAssertEqual(deck.current?.id, "A")
        XCTAssertNil(deck.emptyReason)
        XCTAssertEqual(deck.stage, .playing)
        XCTAssertFalse(deck.isGrowing, "the scan is over, so the deck stops growing")
    }

    /// A rebuild while the scan is still running: the deck grows from what has arrived and keeps growing.
    func test_aRebuildDuringTheScanKeepsGrowingUntilTheScanEnds() async throws {
        let second = Gate()
        let third = Gate()
        let app = makeApp(BatchScanner([
            (nil, [entry("C", bytes: 100)]),
            (second, [entry("B", bytes: 200)]),
            (third, [entry("A", bytes: 300)]),
        ]), status: Status(.authorized))
        let scan = Task { await app.start() }
        try await until { app.items.count == 1 }
        let deck = biggestFirst(app)
        await deck.prepare()
        XCTAssertEqual(deck.current?.id, "C")
        second.release()
        try await until { app.items.count == 2 }
        deck.itemsChanged()
        try await until { deck.count == 2 }
        XCTAssertEqual(deck.count, 2, "batch 2 joined while the scan still runs")
        XCTAssertTrue(deck.isGrowing, "the scan is not over, so the deck keeps growing")
        XCTAssertFalse(app.hasFullItemSet)
        third.release()
        await scan.value
        deck.itemsChanged()
        try await until { !deck.isGrowing }
        XCTAssertEqual(deck.count, 3, "the last batch joined")
        XCTAssertFalse(deck.isGrowing)
        XCTAssertEqual(deck.current?.id, "C")
        deck.decide(.keep, for: "C")
        XCTAssertEqual(deck.current?.id, "A")
    }

    /// Ruling 58.3, with the role not yet asked: the first-run deck holds only the person's own library.
    func test_firstRunDeckHoldsOnlyTheOwnLibraryUntilTheRoleIsKnown() async throws {
        let app = makeApp(BatchScanner([(nil, [
            entry("S", bytes: 900, scope: .sharedOthers), entry("M", bytes: 800, scope: .sharedMine),
            entry("P", bytes: 100), entry("U", bytes: 50, scope: .unknown),
        ])]), status: Status(.authorized))
        await app.start()
        let first = DeckModel(launch: DeckLaunch.firstRun(.biggestFirst, settings: app.settings), app: app)
        await first.prepare()
        XCTAssertEqual(first.current?.id, "P")
        XCTAssertEqual(first.count, 2, "own and unknown-scope items only")
        app.update { var copy = $0; copy.role = .organizer; return copy }
        let organizer = DeckModel(launch: DeckLaunch.firstRun(.biggestFirst, settings: app.settings), app: app)
        await organizer.prepare()
        XCTAssertEqual(organizer.current?.id, "S", "an organizer's Shared Library uses their iCloud")
    }

    /// The note above the first card would push the card and its buttons down if it appeared mid-scan.
    func test_noNoteAboveTheCardWhileTheDeckGrows() async throws {
        let gate = Gate()
        let last = Gate()
        let app = makeApp(BatchScanner([
            (nil, [entry("A", bytes: 300)]),
            (gate, [entry("F", bytes: 50, favourite: true)]),
            (last, [entry("Z", bytes: 10)]),
        ]), status: Status(.authorized))
        let scan = Task { await app.start() }
        try await until { app.items.count == 1 }
        let deck = biggestFirst(app)
        await deck.prepare()
        gate.release()
        try await until { app.items.count == 2 }
        deck.itemsChanged()
        try await until { (deck.overview?.favouritesSkipped ?? 0) > 0 }
        XCTAssertEqual(deck.overview?.favouritesSkipped, 1)
        XCTAssertTrue(deck.isGrowing, "the last batch is still held back")
        XCTAssertNil(deck.note, "no note while growing")
        last.release()
        await scan.value
        deck.itemsChanged()
        try await until { !deck.isGrowing }
        XCTAssertNil(deck.note, "nor when the scan ends: the card must not move then either")
        XCTAssertTrue(deck.grew)
    }

    func test_aDeckOpenedAfterTheScanDoesNotGrow() async throws {
        let app = makeApp(BatchScanner([(nil, [entry("A", bytes: 300)])]), status: Status(.authorized))
        await app.start()
        XCTAssertTrue(app.hasFullItemSet)
        let deck = biggestFirst(app)
        await deck.prepare()
        XCTAssertFalse(deck.isGrowing)
        XCTAssertFalse(deck.grew)
    }

    func test_onlyBiggestFirstGrows() async throws {
        let gate = Gate()
        let app = makeApp(BatchScanner([(nil, [entry("A", bytes: 300)]), (gate, [entry("B", bytes: 400)])]),
                          status: Status(.authorized))
        let scan = Task { await app.start() }
        try await until { app.items.count == 1 }
        let deck = DeckModel(launch: DeckLaunch(kind: .surprise(seed: 1), options: DeckOptions()), app: app,
                             growthInterval: .milliseconds(20))
        await deck.prepare()
        XCTAssertFalse(deck.isGrowing)
        gate.release()
        await scan.value
        deck.itemsChanged()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(deck.count, 1)
    }
}
