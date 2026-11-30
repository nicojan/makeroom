import Foundation
import MakeRoomCore
import Photos
import UniformTypeIdentifiers

enum AssetMapper {
    // MARK: Pure decisions (no PhotoKit objects)

    /// Shared items stay shared when the contributor set is missing or untrusted: they count as
    /// `.sharedOthers`, which keeps totals right and makes the "from others" warning err toward caution.
    nonisolated static func scope(inShared: Bool?, id: String, contributors: Set<String>?) -> LibraryScope {
        guard let inShared else { return .unknown }
        guard inShared else { return .personal }
        guard let contributors else { return .sharedOthers }
        return contributors.contains(id) ? .sharedMine : .sharedOthers
    }

    /// A contributor set that contains an asset known to be personal means the filter was ignored; discard it.
    /// An empty set is valid (a participant who added nothing).
    nonisolated static func plausibleContributors(_ ids: Set<String>?, personalIDs: Set<String>) -> Set<String>? {
        guard let ids else { return nil }
        return ids.isDisjoint(with: personalIDs) ? ids : nil
    }

    /// Stricter than `plausibleContributors`: with no known personal asset there is nothing to check the
    /// set against, so it is not trusted and shared items stay unknown.
    nonisolated static func trustedContributors(_ ids: Set<String>?, knownPersonalIDs: Set<String>) -> Set<String>? {
        guard !knownPersonalIDs.isEmpty else { return nil }
        return plausibleContributors(ids, personalIDs: knownPersonalIDs)
    }

    /// Whether a scan may run: anything short of full access would make a partial library look complete.
    nonisolated static func hasFullAccess(_ status: PHAuthorizationStatus) -> Bool {
        status == .authorized
    }

    /// An item's size: its original file plus, for a Live Photo, the original paired video, which is what
    /// Apple's iCloud Photos figure counts (Ruling 52). Edited versions are left out. Nil when the original's
    /// size is unknown; an unknown paired-video size adds nothing.
    nonisolated static func primarySize(_ resources: [(PHAssetResourceType, Int64?)]) -> Int64? {
        guard let original = resources.first(where: { primaryTypes.contains($0.0) }), let bytes = original.1
        else { return nil }
        let video = resources.first { $0.0 == .pairedVideo }?.1 ?? 0
        return bytes + video
    }

    // MARK: Mapping

    nonisolated static func item(for asset: PHAsset, contributors: Set<String>?) -> LibraryItem {
        let resources = PHAssetResource.assetResources(for: asset)
        let sizes = resources.map { HiddenPhotoKit.fileSize($0) }
        let primaryIndex = resources.firstIndex { primaryTypes.contains($0.type) }
        let primarySize = primarySize(Array(zip(resources.map(\.type), sizes)))
        let isLocal = primaryIndex.flatMap { HiddenPhotoKit.isLocallyAvailable(resources[$0]) }
        return LibraryItem(
            id: asset.localIdentifier,
            memberIDs: [asset.localIdentifier],
            kind: kind(of: asset.mediaType),
            traits: traits(of: asset, resources: resources),
            isFavorite: asset.isFavorite,
            hasEdits: resources.contains { $0.type == .adjustmentData },
            isHidden: asset.isHidden,
            created: asset.creationDate,
            duration: asset.duration,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            primaryBytes: primarySize ?? 0,
            allResourcesBytes: sizes.reduce(0) { $0 + ($1 ?? 0) },
            sizeKnown: primarySize != nil,
            scope: scope(inShared: HiddenPhotoKit.isInSharedLibrary(asset), id: asset.localIdentifier,
                         contributors: contributors),
            isLocal: isLocal)
    }

    nonisolated static func stub(for asset: PHAsset) -> AssetStub {
        AssetStub(id: asset.localIdentifier, kind: kind(of: asset.mediaType), duration: asset.duration,
                  pixels: asset.pixelWidth * asset.pixelHeight, created: asset.creationDate)
    }

    // MARK: Private

    private nonisolated static let primaryTypes: Set<PHAssetResourceType> = [.photo, .video, .audio]

    private nonisolated static func kind(of type: PHAssetMediaType) -> MediaKind {
        switch type {
        case .image: .photo
        case .video: .video
        case .audio: .audio
        default: .unknown
        }
    }

    private nonisolated static func traits(of asset: PHAsset, resources: [PHAssetResource]) -> MediaTraits {
        var result: MediaTraits = []
        let subtypes = asset.mediaSubtypes
        if subtypes.contains(.photoLive) { result.insert(.livePhoto) }
        if subtypes.contains(.photoScreenshot) { result.insert(.screenshot) }
        if subtypes.contains(.photoHDR) { result.insert(.hdr) }
        if subtypes.contains(.photoPanorama) { result.insert(.panorama) }
        if subtypes.contains(.videoScreenRecording) { result.insert(.screenRecording) }
        if resources.contains(where: isHighQuality) { result.insert(.highQuality) }
        return result
    }

    private nonisolated static func isHighQuality(_ resource: PHAssetResource) -> Bool {
        if resource.type == .alternatePhoto { return true }
        guard let type = UTType(resource.uniformTypeIdentifier) else { return false }
        return type.conforms(to: .rawImage)
    }
}

extension AssetMapper {
    /// The library item for an asset; a burst frame becomes one item for the whole burst, represented by
    /// the user's pick (ties by id) so a scan and a reconcile agree on the id.
    nonisolated static func mergedItem(
        for asset: PHAsset, contributors: Set<String>?
    ) -> LibraryItem {
        let single = item(for: asset, contributors: contributors)
        guard let burstID = asset.burstIdentifier else { return single }
        var frames: [PHAsset] = []
        PHAsset.fetchAssets(withBurstIdentifier: burstID, options: burstFrameOptions())
            .enumerateObjects { frame, _, _ in frames.append(frame) }
        let ordered = frames.sorted {
            if $0.representsBurst != $1.representsBurst { return $0.representsBurst }
            return $0.localIdentifier < $1.localIdentifier
        }
        let items = ordered.map { item(for: $0, contributors: contributors) }
        return ScanOrder.mergingBurst(items) ?? single
    }

    /// For fetching burst frames and for fetching by ID: every frame (not just the representative and the
    /// user's picks) and hidden items, so sizes, member IDs, deletes and existence checks see all of them.
    nonisolated static func burstFrameOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        return options
    }

    /// For listing the library: hidden assets included; burst frames are folded into their representative.
    nonisolated static func fetchOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = false
        return options
    }
}
