import Foundation
import MakeRoomCore
import Photos

struct PhotoDeleter: AssetDeleting {
    init() {}

    func delete(ids: [String]) async throws(DeleteError) {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: AssetMapper.burstFrameOptions())
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch {
            if Self.isCancel(error) { throw .cancelled }
            throw .failed(error.localizedDescription)
        }
    }

    /// The person tapped Don't Allow. PhotoKit reports it as PHPhotosError.userCancelled (3072) or as the
    /// matching Cocoa user-cancelled error, depending on the path.
    nonisolated static func isCancel(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == PHPhotosErrorDomain && ns.code == PHPhotosError.userCancelled.rawValue { return true }
        return ns.domain == NSCocoaErrorDomain && ns.code == 3072
    }

    /// Which of these IDs can still be fetched (hidden items included).
    nonisolated static func existing(among ids: [String]) -> Set<String> {
        var found = Set<String>()
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: AssetMapper.burstFrameOptions())
            .enumerateObjects { asset, _, _ in found.insert(asset.localIdentifier) }
        return found
    }
}
