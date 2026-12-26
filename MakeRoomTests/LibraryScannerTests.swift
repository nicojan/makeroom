#if DEBUG && targetEnvironment(simulator)
import XCTest
import Photos
import MakeRoomCore
import struct MakeRoomCore.LibraryItem
@testable import MakeRoom


/// Seeds the Simulator library once per test run so each test does not pay for it again.
private actor SeedOnce {
    static let shared = SeedOnce()
    private var ids: [String]?
    private let wanted = 8

    /// Reuses seeds from earlier runs while they exist, so the Simulator library does not grow on every run.
    func ids() async throws -> [String] {
        if let ids { return ids }
        // Seeding without access waits forever on the Photos prompt, which a unit test cannot answer. Before iOS 26
        // the prompt comes back after each reinstall despite `simctl privacy grant` (Ruling 65): skip there, fail later.
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            if #available(iOS 26, *) { throw SeederError.noPhotosAccess }
            throw XCTSkip("No full Photos access: this iOS asks again after a reinstall")
        }
        let existing = PhotoDeleter.existing(among: await TestLibrarySeeder.trackedIDs())
        let result: [String]
        if existing.count >= wanted {
            result = existing.sorted()
        } else {
            result = try await MainActor.run { Task { try await TestLibrarySeeder.seed(photos: 6, videos: 2) } }.value
        }
        ids = result
        return result
    }
}

private func collect(_ stream: AsyncStream<ScanEvent>) async -> [ScanEvent] {
    var events: [ScanEvent] = []
    for await event in stream { events.append(event) }
    return events
}

final class LibraryScannerTests: XCTestCase {
    private var cacheURL: URL!

    override func setUp() {
        cacheURL = FileManager.default.temporaryDirectory
            .appending(path: "scanner-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "cache.json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent())
    }

    // MARK: Reading the change history

    private struct Unreadable: Error {}

    func test_theChangeHistoryIsReadWhole() {
        let all = LibraryScanner.collect(["A", "B", "C"], inTime: { true }) { id in
            id == "B" ? .init(deleted: [id]) : .init(touched: [id])
        }
        XCTAssertEqual(all, .init(touched: ["A", "C"], deleted: ["B"]))
        XCTAssertEqual(LibraryScanner.collect([String](), inTime: { false }) { _ in .init() }, .init(), "nothing changed")
    }

    /// Nil means a full scan. A part of the history would be worse than none: its token would skip the rest for good.
    func test_aHistoryThatTakesTooLongOrCannotBeReadIsNotUsedAtAll() {
        var read = 0
        let slow = LibraryScanner.collect(1...1_000_000, inTime: { read < 5 }) { _ in
            read += 1
            return .init(touched: ["\(read)"])
        }
        XCTAssertNil(slow)
        XCTAssertEqual(read, 5, "and it stops reading at once")
        XCTAssertNil(LibraryScanner.collect([1, 2], inTime: { true }) { n -> LibraryScanner.Changes in
            if n == 2 { throw Unreadable() }
            return .init(touched: ["A"])
        })
    }

    private static func sampleItem() -> LibraryItem {
        LibraryItem(id: "A", memberIDs: ["A"], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                    isHidden: false, created: Date(timeIntervalSince1970: 1000), duration: 0, pixelWidth: 4,
                    pixelHeight: 3, primaryBytes: 10, allResourcesBytes: 10, sizeKnown: true,
                    scope: .personal, isLocal: true)
    }

    private func started(_ events: [ScanEvent]) -> Int? {
        for event in events { if case .started(let total) = event { return total } }
        return nil
    }

    private func batches(_ events: [ScanEvent]) -> [[LibraryItem]] {
        events.compactMap { if case .batch(let items) = $0 { items } else { nil } }
    }

    func test_fullScanFindsSeededItemsWithSizes() async throws {
        let seeded = try await SeedOnce.shared.ids()
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let events = await collect(await scanner.fullScan())
        guard case .finished? = events.last else { return XCTFail("scan did not finish") }
        let items = batches(events).flatMap { $0 }
        XCTAssertGreaterThanOrEqual(items.count, 8)
        for id in seeded {
            let item = items.first { $0.id == id }
            XCTAssertNotNil(item, "missing seeded \(id)")
            XCTAssertEqual(item?.sizeKnown, true)
            XCTAssertGreaterThan(item?.primaryBytes ?? 0, 0)
        }
        let existing = await scanner.existingIDs()
        XCTAssertTrue(Set(seeded).isSubset(of: existing ?? []))
    }

    func test_videosArriveBeforePhotos() async throws {
        _ = try await SeedOnce.shared.ids()
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let events = await collect(await scanner.fullScan())
        let first: MediaKind? = batches(events).first?.first?.kind
        XCTAssertEqual(first, MediaKind.video)
    }

    func test_cacheReloadsWithoutRescan() async throws {
        _ = try await SeedOnce.shared.ids()
        let first = LibraryScanner(cacheURL: cacheURL)
        let scanned = batches(await collect(await first.fullScan())).flatMap { $0 }
        let second = LibraryScanner(cacheURL: cacheURL)
        let cached = await second.cached()
        XCTAssertFalse(cached.isEmpty)
        XCTAssertEqual(Set(cached), Set(scanned))
        let existing = await second.existingIDs()
        XCTAssertNil(existing, "a loaded cache is not a finished scan")
    }

    func test_existingIDsNilBeforeAnyScan() async {
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let existing = await scanner.existingIDs()
        XCTAssertNil(existing)
    }

    func test_reconcileWithNoTokenFallsBackToFullScan() async throws {
        _ = try await SeedOnce.shared.ids()
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let events = await collect(await scanner.reconcile())
        XCTAssertGreaterThanOrEqual(started(events) ?? 0, 8, "a full scan announces the whole library")
        XCTAssertFalse(batches(events).flatMap { $0 }.isEmpty)
        let existing = await scanner.existingIDs()
        XCTAssertNotNil(existing)
    }

    /// With nothing changed the persistent-change path announces zero items; a full-scan fallback
    /// would announce the whole library, so this tells the two paths apart.
    func test_reconcileAfterScanUsesChangePathAndEmitsNothing() async throws {
        _ = try await SeedOnce.shared.ids()
        let scanner = LibraryScanner(cacheURL: cacheURL)
        _ = await collect(await scanner.fullScan())
        let events = await collect(await scanner.reconcile())
        XCTAssertEqual(started(events), 0)
        XCTAssertTrue(batches(events).isEmpty)
        let removed = events.contains { if case .removed = $0 { true } else { false } }
        XCTAssertFalse(removed)
        guard case .finished? = events.last else { return XCTFail("reconcile did not finish") }
    }

    func test_reconcileUsesTokenSavedInCache() async throws {
        _ = try await SeedOnce.shared.ids()
        _ = await collect(await LibraryScanner(cacheURL: cacheURL).fullScan())
        let second = LibraryScanner(cacheURL: cacheURL)
        let events = await collect(await second.reconcile())
        XCTAssertEqual(started(events), 0)
    }

    func test_accessShortOfFullDoesNotScanSaveOrComplete() async throws {
        for status in [PHAuthorizationStatus.limited, .denied, .notDetermined, .restricted] {
            let scanner = LibraryScanner(cacheURL: cacheURL, authorization: { status })
            let scan = await collect(await scanner.fullScan())
            let reconcile = await collect(await scanner.reconcile())
            for events in [scan, reconcile] {
                XCTAssertEqual(events.count, 1, "\(status.rawValue)")
                guard case .accessDenied? = events.first else { return XCTFail("expected accessDenied") }
            }
            let existing = await scanner.existingIDs()
            XCTAssertNil(existing)
            XCTAssertFalse(FileManager.default.fileExists(atPath: cacheURL.path))
        }
    }

    func test_concurrentScansAreSerialized() async throws {
        _ = try await SeedOnce.shared.ids()
        let scanner = LibraryScanner(cacheURL: cacheURL)
        async let first = collect(await scanner.fullScan())
        async let second = collect(await scanner.fullScan())
        let (a, b) = await (first, second)
        for events in [a, b] {
            guard case .finished? = events.last else { return XCTFail("scan did not finish") }
        }
    }

    func test_legacyCacheWithoutContributorsKnownDecodesAsFalse() async throws {
        // A cache with no contributorsKnown key decodes it as false.
        try FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let item = Self.sampleItem()
        let itemJSON = try String(decoding: JSONEncoder().encode(item), as: UTF8.self)
        let version = CacheFile.currentVersion
        try Data(#"{"version":\#(version),"items":[\#(itemJSON)]}"#.utf8).write(to: cacheURL)
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let cached = await scanner.cached()
        XCTAssertEqual(cached, [item], "a cache without the key still loads")
        let known = await scanner.contributorsKnown()
        XCTAssertFalse(known)
    }

    func test_contributorsKnownRoundTripsThroughTheCache() async throws {
        try await JSONFileStore<CacheFile>(url: cacheURL).save(
            CacheFile(items: [Self.sampleItem()], changeToken: nil, contributorsKnown: true))
        let known = await LibraryScanner(cacheURL: cacheURL).contributorsKnown()
        XCTAssertTrue(known)
    }

    func test_contributorsKnownIsFalseAfterScanWithNoSharedItems() async throws {
        _ = try await SeedOnce.shared.ids()
        let scanner = LibraryScanner(cacheURL: cacheURL)
        _ = await collect(await scanner.fullScan())
        let known = await scanner.contributorsKnown()
        XCTAssertFalse(known, "no shared items means no contributor set was consulted")
    }

    func test_corruptCacheIsTreatedAsNoCache() async throws {
        try FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: cacheURL)
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let cached = await scanner.cached()
        XCTAssertTrue(cached.isEmpty)
    }

    func test_oldVersionCacheIsDiscarded() async throws {
        let item = Self.sampleItem()
        try await JSONFileStore<CacheFile>(url: cacheURL).save(
            CacheFile(version: CacheFile.currentVersion + 1, items: [item], changeToken: Data([1])))
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let cached = await scanner.cached()
        XCTAssertTrue(cached.isEmpty)
    }

    /// Version-1 sizes leave out the Live Photo video (Ruling 52), so such a cache means a full rescan.
    func test_versionOneCacheIsDiscarded() async throws {
        let item = Self.sampleItem()
        try await JSONFileStore<CacheFile>(url: cacheURL).save(CacheFile(version: 1, items: [item], changeToken: Data([1])))
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let cached = await scanner.cached()
        XCTAssertTrue(cached.isEmpty)
    }

    /// Ruling 55: the first screenful goes out as soon as it is mapped, not after the batch interval.
    func test_firstBatchGoesOutAsSoonAsAScreenfulIsReady() {
        let first = LibraryScanner.firstBatchSize
        XCTAssertFalse(LibraryScanner.shouldEmit(pending: first - 1, sentAny: false, sinceLast: 0.01))
        XCTAssertTrue(LibraryScanner.shouldEmit(pending: first, sentAny: false, sinceLast: 0.01))
        XCTAssertLessThanOrEqual(first, 20, "about one screen of rows")
    }

    func test_pacerSendsAScreenfulFirstThenFullBatches() {
        let start = Date(timeIntervalSince1970: 0)
        var pacer = LibraryScanner.BatchPacer(now: start)
        var pending = 0
        var sizes: [Int] = []
        for index in 0..<1_000 {
            pending += 1
            // Mapping takes 3 ms an item, so later batches go out on the 0.5 s interval (about 167 items), not
            // the 250-item size.
            if pacer.shouldSend(pending: pending, now: start.addingTimeInterval(Double(index) * 0.003)) {
                sizes.append(pending)
                pending = 0
            }
        }
        XCTAssertEqual(sizes.first, LibraryScanner.firstBatchSize, "the first screenful goes out at once")
        XCTAssertTrue(sizes.dropFirst().allSatisfy { $0 > LibraryScanner.firstBatchSize },
                      "later batches are never screen-sized: \(sizes)")
        XCTAssertLessThan(sizes.count, 12, "a few batches, not one per screenful: \(sizes)")
        XCTAssertTrue(sizes.dropFirst().dropLast().allSatisfy { $0 < 250 }, "the interval sends them: \(sizes)")
    }

    func test_laterBatchesKeepTheirSizeAndInterval() {
        XCTAssertFalse(LibraryScanner.shouldEmit(pending: LibraryScanner.firstBatchSize, sentAny: true, sinceLast: 0.01))
        XCTAssertTrue(LibraryScanner.shouldEmit(pending: 250, sentAny: true, sinceLast: 0.01))
        XCTAssertTrue(LibraryScanner.shouldEmit(pending: 1, sentAny: true, sinceLast: 0.5))
        XCTAssertTrue(LibraryScanner.shouldEmit(pending: 1, sentAny: false, sinceLast: 0.5), "a slow first item still goes out")
    }

    func test_currentVersionCacheIsLoaded() async throws {
        let item = Self.sampleItem()
        try await JSONFileStore<CacheFile>(url: cacheURL).save(CacheFile(items: [item], changeToken: nil))
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let cached = await scanner.cached()
        XCTAssertEqual(cached, [item])
    }

    func test_anEmptyFetchOverACacheIsHeldBackWithItsStartToken() {
        let a = Self.sampleItem()
        let start = Data("start".utf8)
        let outcome = LibraryScanner.fullScanOutcome(fresh: [:], cached: [a.id: a], startToken: start)
        XCTAssertEqual(outcome.items, [a.id: a], "the cache is untouched")
        XCTAssertTrue(outcome.removed.isEmpty)
        XCTAssertFalse(outcome.saves)
        XCTAssertNil(outcome.tokenToSave)
        XCTAssertEqual(outcome.heldBack, LibraryScanner.HeldBack(token: start), "the scan-start token is what a commit saves")
    }

    func test_aNormalFullScanReplacesTheCacheAndSavesItsStartToken() {
        let a = Self.sampleItem()
        let start = Data("start".utf8)
        let b = LibraryItem(id: "other", memberIDs: ["other"], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                            isHidden: false, created: nil, duration: 0, pixelWidth: 1, pixelHeight: 1, primaryBytes: 1,
                            allResourcesBytes: 1, sizeKnown: true, scope: .personal, isLocal: true)
        let outcome = LibraryScanner.fullScanOutcome(fresh: [b.id: b], cached: [a.id: a], startToken: start)
        XCTAssertEqual(outcome.items, [b.id: b])
        XCTAssertEqual(outcome.removed, [a.id])
        XCTAssertTrue(outcome.saves)
        XCTAssertEqual(outcome.tokenToSave, start)
        XCTAssertNil(outcome.heldBack)
        let empty = LibraryScanner.fullScanOutcome(fresh: [:], cached: [:], startToken: start)
        XCTAssertTrue(empty.saves, "nothing cached, so nothing to protect")
        XCTAssertNil(empty.heldBack)
    }

    func test_aCommitSavesTheHeldScansStartTokenAndNeedsAMarker() {
        let start = Data("start".utf8)
        XCTAssertEqual(LibraryScanner.emptyCommit(heldBack: .init(token: start), consecutiveEmptyScans: 2), .some(start),
                       "not the token at commit time")
        XCTAssertEqual(LibraryScanner.emptyCommit(heldBack: .init(token: nil), consecutiveEmptyScans: 2), .some(nil),
                       "a marker without a token still commits")
        XCTAssertEqual(LibraryScanner.emptyCommit(heldBack: nil, consecutiveEmptyScans: 2), Data??.none,
                       "a later run cleared the marker")
        XCTAssertEqual(LibraryScanner.emptyCommit(heldBack: .init(token: start), consecutiveEmptyScans: 1), Data??.none,
                       "one empty scan is never enough")
    }

    func test_theRealCommitDoesNothingWithoutAHeldBackScan() async throws {
        let item = Self.sampleItem()
        try await JSONFileStore<CacheFile>(url: cacheURL).save(CacheFile(items: [item], changeToken: nil))
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let committed = await scanner.commitEmptyLibrary()
        XCTAssertFalse(committed)
        let cached = await scanner.cached()
        XCTAssertEqual(cached, [item], "the saved cache survives a refused commit")
    }

    // MARK: Applying a finished run (real scanner, seeded cache, no PhotoKit)

    private static let oldToken = Data("old".utf8)
    private static let startToken = Data("start".utf8)

    /// A real scanner whose saved cache holds `items` with `oldToken`, loaded and ready.
    private func seededScanner(_ items: [LibraryItem]) async throws -> LibraryScanner {
        try await JSONFileStore<CacheFile>(url: cacheURL)
            .save(CacheFile(items: items, changeToken: Self.oldToken, contributorsKnown: true))
        let scanner = LibraryScanner(cacheURL: cacheURL)
        _ = await scanner.cached()
        return scanner
    }

    private func savedCache() async throws -> CacheFile? {
        try await JSONFileStore<CacheFile>(url: cacheURL).load()
    }

    func test_applyingAnEmptyFullScanHoldsItBackAndLetsTheCommitDropIt() async throws {
        let item = Self.sampleItem()
        let scanner = try await seededScanner([item])
        let removed = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: false)
        XCTAssertTrue(removed.isEmpty, "nothing reported as removed")
        let existing = await scanner.existingIDs()
        XCTAssertEqual(existing, [item.id], "the cache keeps its items")
        let known = await scanner.contributorsKnown()
        XCTAssertTrue(known, "a held-back scan leaves the trusted flag alone")
        var saved = try await savedCache()
        XCTAssertEqual(saved?.items, [item], "the saved file is not overwritten")
        XCTAssertEqual(saved?.changeToken, Self.oldToken)
        var committed = await scanner.commitEmptyLibrary()
        XCTAssertFalse(committed, "one held-back scan is not enough")
        let stillThere = await scanner.existingIDs()
        XCTAssertEqual(stillThere, [item.id])

        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: false)
        committed = await scanner.commitEmptyLibrary()
        XCTAssertTrue(committed, "two held-back scans in a row can be committed")
        let after = await scanner.existingIDs()
        XCTAssertEqual(after, [])
        saved = try await savedCache()
        XCTAssertEqual(saved?.items, [])
        XCTAssertEqual(saved?.changeToken, Self.startToken, "the held scan's start token, so later changes replay")
    }

    func test_applyingAFullScanWithItemsReplacesAndSavesTheCache() async throws {
        let old = Self.sampleItem()
        let fresh = LibraryItem(id: "B", memberIDs: ["B"], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                                isHidden: false, created: nil, duration: 0, pixelWidth: 1, pixelHeight: 1, primaryBytes: 1,
                                allResourcesBytes: 1, sizeKnown: true, scope: .personal, isLocal: true)
        let scanner = try await seededScanner([old])
        let removed = await scanner.applyFullScan(
            fresh: [fresh.id: fresh], startToken: Self.startToken, contributorsTrusted: false)
        XCTAssertEqual(removed, [old.id])
        let existing = await scanner.existingIDs()
        XCTAssertEqual(existing, [fresh.id])
        let known = await scanner.contributorsKnown()
        XCTAssertFalse(known, "a believed scan sets the trusted flag")
        let saved = try await savedCache()
        XCTAssertEqual(saved?.items, [fresh])
        XCTAssertEqual(saved?.changeToken, Self.startToken)
        let committed = await scanner.commitEmptyLibrary()
        XCTAssertFalse(committed, "nothing was held back")
    }

    /// Ruling 29: the scanner counts consecutive empty full scans; a completed run in between starts over.
    func test_aReconcileBetweenTwoEmptyScansMeansTheSecondIsNotEnough() async throws {
        let item = Self.sampleItem()
        let scanner = try await seededScanner([item])
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        await scanner.applyReconcile(built: [], removed: [], newToken: Self.oldToken, observedContributorsTrusted: nil)
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        let committed = await scanner.commitEmptyLibrary()
        XCTAssertFalse(committed, "only one empty scan since the reconcile")
        let existing = await scanner.existingIDs()
        XCTAssertEqual(existing, [item.id])
    }

    func test_aFullScanWithItemsBetweenTwoEmptyScansMeansTheSecondIsNotEnough() async throws {
        let item = Self.sampleItem()
        let scanner = try await seededScanner([item])
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        _ = await scanner.applyFullScan(fresh: [item.id: item], startToken: Self.startToken, contributorsTrusted: true)
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        let committed = await scanner.commitEmptyLibrary()
        XCTAssertFalse(committed, "only one empty scan since the scan that found items")
        let existing = await scanner.existingIDs()
        XCTAssertEqual(existing, [item.id])
    }

    func test_aFetchThatFoundItemsBreaksTheEmptyStreakEvenIfThatScanIsNeverApplied() async throws {
        let item = Self.sampleItem()
        let scanner = try await seededScanner([item])
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        await scanner.noteFetchFoundItems()  // a full scan saw real items, then was cancelled before applying
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        let committed = await scanner.commitEmptyLibrary()
        XCTAssertFalse(committed, "only one empty scan since Photos answered with items")
        let existing = await scanner.existingIDs()
        XCTAssertEqual(existing, [item.id])
    }

    func test_twoEmptyScansInARowLetTheCommitThrough() async throws {
        let item = Self.sampleItem()
        let scanner = try await seededScanner([item])
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.oldToken, contributorsTrusted: true)
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        let committed = await scanner.commitEmptyLibrary()
        XCTAssertTrue(committed)
        let saved = try await savedCache()
        XCTAssertEqual(saved?.items, [])
        XCTAssertEqual(saved?.changeToken, Self.startToken, "the latest held scan's start token")
    }

    /// Deleted and recovered since the last reconcile: Photos reports the id as both, and only a fetch can tell.
    func test_anItemDeletedAndRecoveredIsFetchedAgain() {
        let item = Self.sampleItem()
        let known = LibraryScanner.reconcileSeeds(touched: ["A"], deleted: ["A"], cached: [item])
        XCTAssertEqual(known.seeds, ["A"])
        XCTAssertEqual(LibraryScanner.removedIDs(affected: known.affected, built: [item]), [], "found again, so it stays")
        let forgotten = LibraryScanner.reconcileSeeds(touched: ["A"], deleted: ["A"], cached: [])
        XCTAssertEqual(forgotten.seeds, ["A"], "also when an earlier reconcile already dropped it")
    }

    func test_anItemReallyGoneIsReportedRemoved() {
        let item = Self.sampleItem()
        let change = LibraryScanner.reconcileSeeds(touched: [], deleted: ["A"], cached: [item])
        XCTAssertEqual(LibraryScanner.removedIDs(affected: change.affected, built: []), ["A"])
    }

    func test_aCompletedReconcileWithNoChangesClearsAHeldBackScan() async throws {
        let item = Self.sampleItem()
        let scanner = try await seededScanner([item])
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        _ = await scanner.applyFullScan(fresh: [:], startToken: Self.startToken, contributorsTrusted: true)
        await scanner.applyReconcile(built: [], removed: [], newToken: Self.oldToken, observedContributorsTrusted: nil)
        let committed = await scanner.commitEmptyLibrary()
        XCTAssertFalse(committed, "a later completed run means the empty scans are no longer the last word")
        let existing = await scanner.existingIDs()
        XCTAssertEqual(existing, [item.id])
        let saved = try await savedCache()
        XCTAssertEqual(saved?.items, [item])
    }
}
#endif
