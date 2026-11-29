import Photos
import UIKit

/// Loads small thumbnails through one shared `PHCachingImageManager`. The network is allowed because a
/// thumbnail is tiny, and an item that is only in iCloud still needs a picture.
@MainActor
final class MediaLoader {
    static let shared = MediaLoader()

    private let manager = PHCachingImageManager()
    private let options: PHImageRequestOptions = {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        // One callback, not a blurry one followed by a sharp one.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        return options
    }()

    private init() {}

    /// A square-ish thumbnail, `pixels` on a side, or nil when the picture cannot be loaded.
    /// Cancelling the calling task cancels the request.
    func thumbnail(for id: String, pixels: CGFloat) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let state = RequestState()
        let size = CGSize(width: pixels, height: pixels)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
                let request = manager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) {
                    image, _ in
                    guard state.finish() else { return }
                    continuation.resume(returning: image)
                }
                state.set(request)
            }
        } onCancel: {
            state.cancel { [manager] request in Task { @MainActor in manager.cancelImageRequest(request) } }
        }
    }
}

/// Makes sure the continuation resumes once, and lets a cancel find the request id.
private final class RequestState: @unchecked Sendable {
    private let lock = NSLock()
    private var request: PHImageRequestID?
    private var finished = false
    private var cancelled = false

    func set(_ id: PHImageRequestID) {
        lock.withLock { request = id }
    }

    /// True the first time only.
    func finish() -> Bool {
        lock.withLock {
            defer { finished = true }
            return !finished
        }
    }

    func cancel(_ action: (PHImageRequestID) -> Void) {
        let id = lock.withLock { () -> PHImageRequestID? in
            cancelled = true
            return request
        }
        if let id { action(id) }
    }
}
