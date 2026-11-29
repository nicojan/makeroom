import Foundation
import MakeRoomCore
import Photos

enum ScanEvent: Sendable {
    /// A scan of the whole library is starting (also when a reconcile had to fall back to one).
    case fullScanBegan
    case started(total: Int)
    case batch([LibraryItem])
    case removed([String])
    case finished
    /// Photos access is not full: nothing was scanned, saved or removed.
    case accessDenied
}

struct CacheFile: Codable, Sendable {
    static let currentVersion = 1
    var version = CacheFile.currentVersion
    var items: [LibraryItem]
    var changeToken: Data?
    /// True only when a trusted contributor set was used in the last completed scan or reconcile.
    var contributorsKnown = false
}

extension CacheFile {
    /// Tolerant: a cache written before `contributorsKnown` existed decodes with false.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        items = try values.decode([LibraryItem].self, forKey: .items)
        changeToken = try values.decodeIfPresent(Data.self, forKey: .changeToken)
        contributorsKnown = try values.decodeIfPresent(Bool.self, forKey: .contributorsKnown) ?? false
    }
}

/// What `AppModel` needs from a scanner, so tests can stand in a fake.
protocol LibraryScanning: Sendable {
    func cached() async -> [LibraryItem]
    func fullScan() async -> AsyncStream<ScanEvent>
    func reconcile() async -> AsyncStream<ScanEvent>
    func existingIDs() async -> Set<String>?
    /// Whether the last completed scan or reconcile could tell the user's own shared items from others'.
    func contributorsKnown() async -> Bool
    /// The app has confirmed the library really is empty (two full scans agreed): drop the saved cache.
    /// Until then a full scan that finds nothing never touches a cache that holds items.
    func commitEmptyLibrary() async
}

extension LibraryScanner: LibraryScanning {}

actor LibraryScanner {
    private static let batchSize = 250
    private static let batchInterval: TimeInterval = 0.5

    private let store: JSONFileStore<CacheFile>
    private var items: [String: LibraryItem] = [:]
    private var tokenData: Data?
    private let authorization: @Sendable () -> PHAuthorizationStatus
    private var loadTask: Task<CacheFile?, Never>?
    private var running: Task<Void, Never>?
    private var loaded = false
    private var completed = false
    private var contributorsTrusted = false

    init(
        cacheURL: URL,
        authorization: @escaping @Sendable () -> PHAuthorizationStatus = {
            PHPhotoLibrary.authorizationStatus(for: .readWrite)
        }
    ) {
        store = JSONFileStore<CacheFile>(url: cacheURL)
        self.authorization = authorization
    }

    /// Items from the last run; empty when there is no cache or it cannot be read (then a full scan is needed).
    func cached() async -> [LibraryItem] {
        await loadIfNeeded()
        return Array(items.values)
    }

    func fullScan() -> AsyncStream<ScanEvent> {
        stream { scanner, continuation in await scanner.runFullScan(continuation) }
    }

    func reconcile() -> AsyncStream<ScanEvent> {
        stream { scanner, continuation in await scanner.runReconcile(continuation) }
    }

    /// Every ID the library had at the last finished scan or reconcile, hidden items and all burst frames
    /// included. Nil until one has finished.
    func existingIDs() async -> Set<String>? {
        completed ? Set(items.values.flatMap(\.memberIDs)) : nil
    }

    /// True only when a trusted contributor set was used in the last completed scan or reconcile
    /// (cached value until one completes).
    func contributorsKnown() async -> Bool {
        await loadIfNeeded()
        return contributorsTrusted
    }

    // MARK: Streams

    private func stream(
        _ work: @escaping @Sendable (LibraryScanner, AsyncStream<ScanEvent>.Continuation) async -> Void
    ) -> AsyncStream<ScanEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ScanEvent.self)
        // One run at a time: a later call waits for the earlier one to end.
        let previous = running
        let task = Task { [self] in
            await previous?.value
            if !Task.isCancelled { await work(self, continuation) }
            continuation.finish()
        }
        running = task
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private func loadIfNeeded() async {
        guard !loaded else { return }
        // Everyone awaits the same read; the result is applied once, and never over a finished scan.
        let task = loadTask ?? Task { [store] in try? await store.load() }
        loadTask = task
        let file = await task.value
        guard !loaded else { return }
        loaded = true
        // A missing, corrupt or old-format cache all mean "no cache": the next step is a full scan.
        guard let file, file.version == CacheFile.currentVersion else { return }
        items = Dictionary(file.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        tokenData = file.changeToken
        contributorsTrusted = file.contributorsKnown
    }

    /// What a finished full scan does with the saved cache.
    struct FullScanPlan: Equatable {
        /// Keep the cache exactly as it was: emit nothing about removals and save nothing.
        let holdsBack: Bool
        let emitsRemoved: Bool
        let savesCache: Bool
    }

    nonisolated static func fullScanPlan(fresh: Int, cached: Int) -> FullScanPlan {
        if fresh == 0 && cached > 0 { return FullScanPlan(holdsBack: true, emitsRemoved: false, savesCache: false) }
        return FullScanPlan(holdsBack: false, emitsRemoved: true, savesCache: true)
    }

    func commitEmptyLibrary() async {
        items = [:]
        contributorsTrusted = false
        completed = true
        await persist(token: Self.encode(PHPhotoLibrary.shared().currentChangeToken))
    }

    private func persist(token: Data?) async {
        tokenData = token
        // A failed cache write costs one full scan next launch; it must not fail the scan itself.
        try? await store.save(CacheFile(
            items: Array(items.values), changeToken: token, contributorsKnown: contributorsTrusted))
    }

    // MARK: Full scan

    private func runFullScan(_ out: AsyncStream<ScanEvent>.Continuation) async {
        guard AssetMapper.hasFullAccess(authorization()) else {
            out.yield(.accessDenied)
            return
        }
        loaded = true
        let token = Self.encode(PHPhotoLibrary.shared().currentChangeToken)
        let options = AssetMapper.fetchOptions()
        let fetch = PHAsset.fetchAssets(with: options)
        let survey = Self.survey(fetch)
        let contributors = survey.sawShared
            ? AssetMapper.trustedContributors(
                HiddenPhotoKit.contributedByMeIDs(base: options), knownPersonalIDs: survey.personalIDs)
            : nil
        let trusted = contributors != nil
        let ordered = ScanOrder.ordered(survey.stubs)
        out.yield(.fullScanBegan)
        out.yield(.started(total: ordered.count))

        var fresh: [String: LibraryItem] = [:]
        var pending: [LibraryItem] = []
        var lastEmit = Date()
        for stub in ordered {
            if Task.isCancelled { return }
            guard let index = survey.indexByID[stub.id] else { continue }
            let item: LibraryItem? = autoreleasepool {
                AssetMapper.mergedItem(for: fetch.object(at: index), contributors: contributors)
            }
            // A burst can be reached through more than one asset; keep the first item only.
            guard let item, fresh[item.id] == nil else { continue }
            fresh[item.id] = item
            pending.append(item)
            if pending.count >= Self.batchSize || Date().timeIntervalSince(lastEmit) >= Self.batchInterval {
                out.yield(.batch(pending))
                pending = []
                lastEmit = Date()
            }
        }
        if !pending.isEmpty { out.yield(.batch(pending)) }
        // An empty fetch over a saved cache is never believed here. The app counts consecutive empty scans and
        // calls `commitEmptyLibrary()` when it is sure, so there is one owner of that rule.
        let plan = Self.fullScanPlan(fresh: fresh.count, cached: items.count)
        if plan.holdsBack {
            completed = true
            out.yield(.finished)
            return
        }
        let gone = items.keys.filter { fresh[$0] == nil }.sorted()
        if plan.emitsRemoved, !gone.isEmpty { out.yield(.removed(gone)) }
        items = fresh
        contributorsTrusted = trusted
        completed = true
        if plan.savesCache { await persist(token: token) }
        out.yield(.finished)
    }

    private struct Survey {
        var stubs: [AssetStub] = []
        var indexByID: [String: Int] = [:]
        var personalIDs = Set<String>()
        var sawShared = false
    }

    private static func survey(_ fetch: PHFetchResult<PHAsset>) -> Survey {
        var result = Survey()
        fetch.enumerateObjects { asset, index, _ in
            autoreleasepool {
                result.stubs.append(AssetMapper.stub(for: asset))
                result.indexByID[asset.localIdentifier] = index
                switch HiddenPhotoKit.isInSharedLibrary(asset) {
                case .some(true): result.sawShared = true
                case .some(false): result.personalIDs.insert(asset.localIdentifier)
                case .none: break
                }
            }
        }
        return result
    }

    // MARK: Reconcile

    private struct Changes {
        var touched = Set<String>()
        var deleted = Set<String>()
    }

    private func runReconcile(_ out: AsyncStream<ScanEvent>.Continuation) async {
        guard AssetMapper.hasFullAccess(authorization()) else {
            out.yield(.accessDenied)
            return
        }
        await loadIfNeeded()
        // Taken before reading the changes: a change landing meanwhile is replayed next time, never skipped.
        let newToken = Self.encode(PHPhotoLibrary.shared().currentChangeToken)
        guard let stored = tokenData, let token = Self.decode(stored),
              let changes = Self.changes(since: token) else {
            // No token (first run, bad cache) or an expired one: only a full scan can be trusted.
            await runFullScan(out)
            return
        }
        let changed = changes.touched.union(changes.deleted)
        let affected = items.values.filter { !changed.isDisjoint(with: $0.memberIDs) }
        let survivors = affected.flatMap(\.memberIDs).filter { !changes.deleted.contains($0) }
        let seeds = Array(changes.touched.subtracting(changes.deleted).union(survivors))
        out.yield(.started(total: seeds.count))

        let knownPersonal = Set(items.values.filter { $0.scope == .personal }.map(\.id))
        let (built, trusted) = rebuild(seeds: seeds, knownPersonal: knownPersonal)
        // A rebuild that consulted the set and found it untrusted flips this to false even if an earlier
        // scan trusted it: cautious on purpose. A rebuild that never consulted it keeps the old value.
        contributorsTrusted = Self.mergedContributorsKnown(previous: contributorsTrusted, observed: trusted)
        let builtIDs = Set(built.map(\.id))
        let removed = affected.map(\.id).filter { !builtIDs.contains($0) }.sorted()
        for id in removed { items[id] = nil }
        for item in built { items[item.id] = item }
        for start in stride(from: 0, to: built.count, by: Self.batchSize) {
            out.yield(.batch(Array(built[start..<min(start + Self.batchSize, built.count)])))
        }
        if !removed.isEmpty { out.yield(.removed(removed)) }
        completed = true
        await persist(token: newToken)
        out.yield(.finished)
    }

    /// `observed` is nil when the run never consulted the contributor set; then the previous value stands.
    nonisolated static func mergedContributorsKnown(previous: Bool, observed: Bool?) -> Bool {
        observed ?? previous
    }

    private func rebuild(seeds: [String], knownPersonal: Set<String>) -> (items: [LibraryItem], contributorsTrusted: Bool?) {
        guard !seeds.isEmpty else { return ([], nil) }
        let options = AssetMapper.burstFrameOptions()
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: seeds, options: options)
        var assets: [PHAsset] = []
        var personal = Set<String>()
        var sawShared = false
        fetch.enumerateObjects { asset, _, _ in
            assets.append(asset)
            switch HiddenPhotoKit.isInSharedLibrary(asset) {
            case .some(true): sawShared = true
            case .some(false): personal.insert(asset.localIdentifier)
            case .none: break
            }
        }
        let contributors = sawShared
            ? AssetMapper.trustedContributors(
                HiddenPhotoKit.contributedByMeIDs(base: AssetMapper.fetchOptions()),
                knownPersonalIDs: knownPersonal.union(personal))
            : nil
        var built: [String: LibraryItem] = [:]
        for asset in assets {
            autoreleasepool {
                let item = AssetMapper.mergedItem(for: asset, contributors: contributors)
                built[item.id] = item
            }
        }
        return (built.values.sorted { $0.id < $1.id }, sawShared ? contributors != nil : nil)
    }

    /// Nil when the token is expired or any change cannot be read.
    private static func changes(since token: PHPersistentChangeToken) -> Changes? {
        guard let result = try? PHPhotoLibrary.shared().fetchPersistentChanges(since: token) else { return nil }
        var changes = Changes()
        var failed = false
        for change in result {
            guard let details = try? change.changeDetails(for: .asset) else {
                failed = true
                break
            }
            changes.touched.formUnion(details.insertedLocalIdentifiers)
            changes.touched.formUnion(details.updatedLocalIdentifiers)
            changes.deleted.formUnion(details.deletedLocalIdentifiers)
        }
        return failed ? nil : changes
    }

    // MARK: Token coding

    private static func encode(_ token: PHPersistentChangeToken) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }

    private static func decode(_ data: Data) -> PHPersistentChangeToken? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: data)
    }
}
