import Foundation
import MakeRoomCore
import Photos

struct PhotoDeleter: AssetDeleting {
    init() {}

    func delete(ids: [String]) async throws(DeleteError) {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: Self.options())
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch let error as PHPhotosError where error.code == .userCancelled {
            throw .cancelled
        } catch {
            throw .failed(error.localizedDescription)
        }
    }

    /// Which of these IDs can still be fetched (hidden items included).
    nonisolated static func existing(among ids: [String]) -> Set<String> {
        var found = Set<String>()
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: options())
            .enumerateObjects { asset, _, _ in found.insert(asset.localIdentifier) }
        return found
    }

    private nonisolated static func options() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        return options
    }
}
