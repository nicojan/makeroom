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
    /// 2: sizes include the Live Photo video (Ruling 52), so a version-1 cache is rescanned.
    static let currentVersion = 2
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
    /// After a full scan that reported nothing over a cache with items, the app asks the scanner to drop its saved
    /// cache. Returns whether it did: true only when the scanner's own last completed runs were at least two
    /// consecutive held-back empty full scans and no fetch has found items since. False otherwise, and then the app must not treat the library as empty.
    func commitEmptyLibrary() async -> Bool
}

extension LibraryScanner: LibraryScanning {}

actor LibraryScanner {
    private static let batchSize = 250
    private static let batchInterval: TimeInterval = 0.5
    /// About one screen of Biggest rows: the first batch goes out as soon as this many are mapped (Ruling 55).
    static let firstBatchSize = 12

    /// Whether to send what has been mapped so far: the first screenful at once, then every `batchSize` items or
    /// `batchInterval`, whichever comes first.
    nonisolated static func shouldEmit(pending: Int, sentAny: Bool, sinceLast: TimeInterval) -> Bool {
        if sinceLast >= batchInterval { return pending > 0 }
        return pending >= (sentAny ? batchSize : firstBatchSize)
    }

    /// When a full scan sends what it has mapped. Owns the "sent anything yet" state, so the first-screenful rule
    /// cannot be switched off by a change elsewhere in the loop.
    struct BatchPacer {
        private(set) var sentAny = false
        private var lastSend: Date

        init(now: Date) { lastSend = now }

        /// True when `pending` items should go out now; records the send.
        mutating func shouldSend(pending: Int, now: Date) -> Bool {
            guard LibraryScanner.shouldEmit(pending: pending, sentAny: sentAny, sinceLast: now.timeIntervalSince(lastSend))
            else { return false }
            sentAny = true
            lastSend = now
            return true
        }
    }

    private let store: JSONFileStore<CacheFile>
    private var items: [String: LibraryItem] = [:]
    private var tokenData: Data?
    private let authorization: @Sendable () -> PHAuthorizationStatus
    private var loadTask: Task<CacheFile?, Never>?
    private var running: Task<Void, Never>?
    private var loaded = false
    private var completed = false
    private var contributorsTrusted = false
    /// Set when a full scan found nothing over a cache with items and left the cache alone. Any later completed
    /// run clears it, and so does a fetch that found items even if its run never completes, so a commit can only
    /// ever follow the scan it was asked about.
    private var heldBack: HeldBack?
    /// Held-back empty full scans in a row. The scanner owns this count (Ruling 29) because it sees every completed
    /// run, even one whose event stream the app stopped reading. Any other completed run resets it, and so does a
    /// non-empty fetch in a run that is cancelled before it completes.
    private var consecutiveEmptyFullScans = 0
    /// One empty scan is never enough to wipe a cache.
    static let emptyScansToConfirm = 2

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

    /// The scan-start token of a held-back scan: what a later commit saves, so changes made after that scan began
    /// are still replayed by the next reconcile.
    struct HeldBack: Equatable {
        let token: Data?
    }

    /// Everything a finished full scan does with the saved cache, decided in one place.
    struct FullScanOutcome: Equatable {
        /// The cache after the scan.
        let items: [String: LibraryItem]
        /// Ids to report as removed (never for a held-back scan).
        let removed: [String]
        /// Whether to write the cache file.
        let saves: Bool
        /// The token to write with it: the one taken when the scan started.
        let tokenToSave: Data?
        /// The empty fetch was not believed; the app decides later whether to commit it.
        let heldBack: HeldBack?
    }

    nonisolated static func fullScanOutcome(
        fresh: [String: LibraryItem], cached: [String: LibraryItem], startToken: Data?
    ) -> FullScanOutcome {
        if fresh.isEmpty && !cached.isEmpty {
            return FullScanOutcome(items: cached, removed: [], saves: false, tokenToSave: nil,
                                   heldBack: HeldBack(token: startToken))
        }
        return FullScanOutcome(items: fresh, removed: cached.keys.filter { fresh[$0] == nil }.sorted(),
                               saves: true, tokenToSave: startToken, heldBack: nil)
    }

    /// What committing an empty library saves, or nil when it must not commit: nothing is held back (a later run
    /// has cleared it) or fewer than two empty full scans have run in a row.
    nonisolated static func emptyCommit(heldBack: HeldBack?, consecutiveEmptyScans: Int) -> Data?? {
        guard consecutiveEmptyScans >= emptyScansToConfirm else { return nil }
        return heldBack.map(\.token)
    }

    /// Goes through the same one-run-at-a-time chain as scans, so it can never overlap one.
    func commitEmptyLibrary() async -> Bool {
        let previous = running
        let commit = Task<Bool, Never> { [self] in
            await previous?.value
            return await applyEmptyCommit()
        }
        running = Task { _ = await commit.value }
        return await commit.value
    }

    private func applyEmptyCommit() async -> Bool {
        guard let token = Self.emptyCommit(heldBack: heldBack, consecutiveEmptyScans: consecutiveEmptyFullScans)
        else { return false }
        heldBack = nil
        consecutiveEmptyFullScans = 0
        items = [:]
        contributorsTrusted = false
        completed = true
        await persist(token: token)
        return true
    }

    /// Photos just answered with real items, so any run of empty answers is over, even if this scan is cancelled
    /// before it is applied. Only call this inside a scanner run (it must stay in the one-run-at-a-time chain).
    func noteFetchFoundItems() {
        heldBack = nil
        consecutiveEmptyFullScans = 0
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
        // Before the fetch: from here on the app must remember what leaves the library, as the fetch may still hold it.
        out.yield(.fullScanBegan)
        loaded = true
        var clock = ScanClock()
        let token = Self.encode(PHPhotoLibrary.shared().currentChangeToken)
        let options = AssetMapper.fetchOptions()
        let fetch = PHAsset.fetchAssets(with: options)
        let survey = Self.survey(fetch)
        clock.mark("survey")
        let contributors = survey.sawShared
            ? AssetMapper.trustedContributors(
                HiddenPhotoKit.contributedByMeIDs(base: options), knownPersonalIDs: survey.personalIDs)
            : nil
        let trusted = contributors != nil
        clock.mark("contributors")
        let ordered = ScanOrder.ordered(survey.stubs)
        clock.mark("order")
        // A real answer from Photos ends any run of empty ones now, even if this scan is cancelled before it applies.
        if !ordered.isEmpty { noteFetchFoundItems() }
        out.yield(.started(total: ordered.count))

        var fresh: [String: LibraryItem] = [:]
        var pending: [LibraryItem] = []
        var pacer = BatchPacer(now: Date())
        var reported = false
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
            if pacer.shouldSend(pending: pending.count, now: Date()) {
                out.yield(.batch(pending))
                if !reported {
                    clock.mark("firstBatch")
                    clock.note("firstItems", pending.count)
                    clock.note("total", ordered.count)
                    clock.report()
                    reported = true
                }
                pending = []
            }
        }
        if !pending.isEmpty { out.yield(.batch(pending)) }
        if !reported {
            if !pending.isEmpty { clock.mark("firstBatch") }
            clock.note("firstItems", pending.count)
            clock.note("total", ordered.count)
            clock.report()
        }
        let removed = await applyFullScan(fresh: fresh, startToken: token, contributorsTrusted: trusted)
        if !removed.isEmpty { out.yield(.removed(removed)) }
        out.yield(.finished)
    }

    /// Applies a finished full scan to the cache and returns the ids to report as removed. An empty fetch over a
    /// saved cache is never believed here: it is held back with its start token and counted by this scanner; the
    /// app then asks for a commit, which only succeeds after two in a row with nothing in between. No PhotoKit.
    /// Only call this inside a scanner run (it must stay in the one-run-at-a-time chain).
    func applyFullScan(fresh: [String: LibraryItem], startToken: Data?, contributorsTrusted trusted: Bool) async -> [String] {
        let outcome = Self.fullScanOutcome(fresh: fresh, cached: items, startToken: startToken)
        items = outcome.items
        heldBack = outcome.heldBack
        consecutiveEmptyFullScans = outcome.heldBack == nil ? 0 : consecutiveEmptyFullScans + 1
        if outcome.heldBack == nil { contributorsTrusted = trusted }
        completed = true
        if outcome.saves { await persist(token: outcome.tokenToSave) }
        return outcome.removed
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

    struct Changes: Equatable {
        var touched = Set<String>()
        var deleted = Set<String>()
    }

    /// The cached items a set of changes is about, and the ids to fetch again for them. Deleted ids are fetched too:
    /// one that was recovered since is reported as both, and only the fetch can tell whether it is there now.
    nonisolated static func reconcileSeeds(
        touched: Set<String>, deleted: Set<String>, cached: [LibraryItem]
    ) -> (affected: [LibraryItem], seeds: [String]) {
        let changed = touched.union(deleted)
        let affected = cached.filter { !changed.isDisjoint(with: $0.memberIDs) }
        return (affected, Array(changed.union(affected.flatMap(\.memberIDs))))
    }

    /// The affected items the fetch did not find again: really gone.
    nonisolated static func removedIDs(affected: [LibraryItem], built: [LibraryItem]) -> [String] {
        let builtIDs = Set(built.map(\.id))
        return affected.map(\.id).filter { !builtIDs.contains($0) }.sorted()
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
        let (affected, seeds) = Self.reconcileSeeds(
            touched: changes.touched, deleted: changes.deleted, cached: Array(items.values))
        out.yield(.started(total: seeds.count))

        let knownPersonal = Set(items.values.filter { $0.scope == .personal }.map(\.id))
        let (built, trusted) = rebuild(seeds: seeds, knownPersonal: knownPersonal)
        let removed = Self.removedIDs(affected: affected, built: built)
        await applyReconcile(built: built, removed: removed, newToken: newToken, observedContributorsTrusted: trusted)
        for start in stride(from: 0, to: built.count, by: Self.batchSize) {
            out.yield(.batch(Array(built[start..<min(start + Self.batchSize, built.count)])))
        }
        if !removed.isEmpty { out.yield(.removed(removed)) }
        out.yield(.finished)
    }

    /// Applies a finished reconcile to the cache. Any completed reconcile, even one with no changes, clears a
    /// held-back empty scan and starts the empty-scan count over. No PhotoKit.
    /// Only call this inside a scanner run (it must stay in the one-run-at-a-time chain).
    func applyReconcile(built: [LibraryItem], removed: [String], newToken: Data?, observedContributorsTrusted: Bool?) async {
        // A rebuild that consulted the set and found it untrusted flips this to false even if an earlier
        // scan trusted it: cautious on purpose. A rebuild that never consulted it keeps the old value.
        contributorsTrusted = Self.mergedContributorsKnown(previous: contributorsTrusted, observed: observedContributorsTrusted)
        for id in removed { items[id] = nil }
        for item in built { items[item.id] = item }
        completed = true
        heldBack = nil
        consecutiveEmptyFullScans = 0
        await persist(token: newToken)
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

    /// How long the change history may take to read. After days away from the app, with iCloud syncing, it took more than
    /// 90 s on nPhone (2026-12-26) where a full scan takes about 60 s, and leaving the app threw all of it away: the
    /// saved scan stayed twelve days old through every launch.
    static let changeHistoryLimit: TimeInterval = 10

    /// Nil when the token is expired, any change cannot be read, or there are too many to read in time: then only a
    /// full scan can be trusted.
    private static func changes(since token: PHPersistentChangeToken) -> Changes? {
        guard let result = try? PHPhotoLibrary.shared().fetchPersistentChanges(since: token) else { return nil }
        let deadline = Date().addingTimeInterval(changeHistoryLimit)
        return collect(result, inTime: { Date() < deadline }) { change in
            let details = try change.changeDetails(for: .asset)
            return Changes(touched: details.insertedLocalIdentifiers.union(details.updatedLocalIdentifiers),
                           deleted: details.deletedLocalIdentifiers)
        }
    }

    /// Everything a change history says, or nil when part of it cannot be read or `inTime` says it takes too long. Never
    /// a part of it: the token saved afterwards would skip the rest for good.
    nonisolated static func collect<History: Sequence>(
        _ history: History, inTime: () -> Bool, details: (History.Element) throws -> Changes
    ) -> Changes? {
        var all = Changes()
        for change in history {
            guard inTime(), let one = try? details(change) else { return nil }
            all.touched.formUnion(one.touched)
            all.deleted.formUnion(one.deleted)
        }
        return all
    }

    // MARK: Token coding

    private static func encode(_ token: PHPersistentChangeToken) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }

    private static func decode(_ data: Data) -> PHPersistentChangeToken? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: data)
    }
}
