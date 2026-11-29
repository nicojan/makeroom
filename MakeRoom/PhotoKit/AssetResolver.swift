import Photos

/// A `PHAsset` that may cross actors. Assets are immutable snapshots, and PhotoKit allows using them from any thread.
struct AssetBox: @unchecked Sendable {
    let asset: PHAsset
}

/// Looks assets up by identifier off the main actor, and gathers lookups made close together into one fetch,
/// so a screenful of rows costs one `fetchAssets` call instead of one per row on the main thread.
actor AssetResolver {
    static let shared = AssetResolver()

    private static let gatherDelay: Duration = .milliseconds(8)
    private static let cacheLimit = 1_000

    private var cache: [String: AssetBox] = [:]
    private var waiting: [String: [CheckedContinuation<AssetBox?, Never>]] = [:]
    private var flushScheduled = false

    /// `fresh` skips the cache, for work that must see the asset as it is now (full-size loads, album counts).
    func asset(for id: String, fresh: Bool = false) async -> AssetBox? {
        if !fresh, let hit = cache[id] { return hit }
        return await withCheckedContinuation { continuation in
            waiting[id, default: []].append(continuation)
            scheduleFlush()
        }
    }

    /// Several at once; identifiers the library no longer has are left out.
    func assets(for ids: [String]) async -> [String: AssetBox] {
        var found: [String: AssetBox] = [:]
        await withTaskGroup(of: (String, AssetBox?).self) { group in
            for id in Set(ids) { group.addTask { (id, await self.asset(for: id)) } }
            for await (id, box) in group { if let box { found[id] = box } }
        }
        return found
    }

    /// How many albums hold the asset, or nil when the asset is gone.
    func albumCount(for id: String) async -> Int? {
        guard let box = await asset(for: id, fresh: true) else { return nil }
        return PHAssetCollection.fetchAssetCollectionsContaining(box.asset, with: .album, options: nil).count
    }

    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        Task {
            try? await Task.sleep(for: Self.gatherDelay)
            flush()
        }
    }

    private func flush() {
        flushScheduled = false
        let batch = waiting
        waiting = [:]
        guard !batch.isEmpty else { return }
        var found: [String: AssetBox] = [:]
        let result = PHAsset.fetchAssets(withLocalIdentifiers: Array(batch.keys), options: nil)
        result.enumerateObjects { asset, _, _ in found[asset.localIdentifier] = AssetBox(asset: asset) }
        if cache.count + found.count > Self.cacheLimit { cache.removeAll(keepingCapacity: true) }
        for (id, box) in found { cache[id] = box }
        for (id, continuations) in batch {
            for continuation in continuations { continuation.resume(returning: found[id]) }
        }
    }
}

extension DeleteFlow {
    /// 1 for each of these ids that is in at least one album, 0 for the rest. Goes through the albums once instead of
    /// asking about every item, so a long delete list costs the number of albums.
    nonisolated static func photoKitAlbumCounts(_ ids: [String]) async -> [String: Int] {
        await Task.detached(priority: .userInitiated) {
            let wanted = Set(ids)
            var inAlbums = Set<String>()
            PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
                .enumerateObjects { album, _, _ in
                    PHAsset.fetchAssets(in: album, options: AssetMapper.burstFrameOptions())
                        .enumerateObjects { asset, _, _ in
                            if wanted.contains(asset.localIdentifier) { inAlbums.insert(asset.localIdentifier) }
                        }
                }
            return Dictionary(ids.map { ($0, inAlbums.contains($0) ? 1 : 0) }, uniquingKeysWith: { first, _ in first })
        }.value
    }
}
