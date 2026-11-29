import XCTest
import MakeRoomCore
import struct MakeRoomCore.LibraryItem
@testable import MakeRoom


/// Seeds the Simulator library once per test run so each test does not pay for it again.
private actor SeedOnce {
    static let shared = SeedOnce()
    private var ids: [String]?

    func ids() async throws -> [String] {
        if let ids { return ids }
        let created = try await MainActor.run { Task { try await TestLibrarySeeder.seed(photos: 6, videos: 2) } }.value
        ids = created
        return created
    }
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

    private func collect(_ stream: AsyncStream<ScanEvent>) async -> [ScanEvent] {
        var events: [ScanEvent] = []
        for await event in stream { events.append(event) }
        return events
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
        XCTAssertFalse(batches(events).flatMap { $0 }.isEmpty)
        let existing = await scanner.existingIDs()
        XCTAssertNotNil(existing)
    }

    func test_reconcileAfterScanWithNoChangesEmitsNothingRemoved() async throws {
        _ = try await SeedOnce.shared.ids()
        let scanner = LibraryScanner(cacheURL: cacheURL)
        _ = await collect(await scanner.fullScan())
        let events = await collect(await scanner.reconcile())
        let removed = events.contains { if case .removed = $0 { true } else { false } }
        XCTAssertFalse(removed)
        guard case .finished? = events.last else { return XCTFail("reconcile did not finish") }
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
        let item = AssetMapperTests.sampleItem()
        try await JSONFileStore<CacheFile>(url: cacheURL).save(
            CacheFile(version: CacheFile.currentVersion + 1, items: [item], changeToken: Data([1])))
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let cached = await scanner.cached()
        XCTAssertTrue(cached.isEmpty)
    }

    func test_currentVersionCacheIsLoaded() async throws {
        let item = AssetMapperTests.sampleItem()
        try await JSONFileStore<CacheFile>(url: cacheURL).save(CacheFile(items: [item], changeToken: nil))
        let scanner = LibraryScanner(cacheURL: cacheURL)
        let cached = await scanner.cached()
        XCTAssertEqual(cached, [item])
    }
}

final class AssetMapperTests: XCTestCase {
    fileprivate static func sampleItem() -> LibraryItem {
        LibraryItem(id: "A", memberIDs: ["A"], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                    isHidden: false, created: Date(timeIntervalSince1970: 1000), duration: 0, pixelWidth: 4,
                    pixelHeight: 3, primaryBytes: 10, allResourcesBytes: 10, sizeKnown: true,
                    scope: .personal, isLocal: true)
    }

    func test_scopeUnknownWhenFlagUnavailable() {
        XCTAssertEqual(AssetMapper.scope(inShared: nil, id: "A", contributors: ["A"]), .unknown)
    }

    func test_scopePersonalWhenNotShared() {
        XCTAssertEqual(AssetMapper.scope(inShared: false, id: "A", contributors: nil), .personal)
    }

    func test_scopeSharedMineOrOthers() {
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "A", contributors: ["A"]), .sharedMine)
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "B", contributors: ["A"]), .sharedOthers)
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "B", contributors: []), .sharedOthers)
    }

    func test_scopeSharedIsUnknownWithoutContributorSet() {
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "A", contributors: nil), .unknown)
    }

    func test_contributorsImplausibleWhenTheySpanPersonalItems() {
        XCTAssertNil(AssetMapper.plausibleContributors(["A", "P"], personalIDs: ["P"]))
    }

    func test_contributorsPlausibleWhenDisjointFromPersonal() {
        XCTAssertEqual(AssetMapper.plausibleContributors(["A"], personalIDs: ["P"]), ["A"])
    }

    func test_emptyContributorsAreValid() {
        XCTAssertEqual(AssetMapper.plausibleContributors([], personalIDs: ["P"]), [])
    }

    func test_nilContributorsStayNil() {
        XCTAssertNil(AssetMapper.plausibleContributors(nil, personalIDs: []))
    }
}
