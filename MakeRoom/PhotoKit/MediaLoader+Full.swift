import AVFoundation
import Photos
import UIKit

/// Full-size loads for Preview and the deck. All of them may use the network (the item may only be in iCloud),
/// report progress where PhotoKit does, and stop when the calling task is cancelled.
extension MediaLoader {
    typealias Progress = @MainActor @Sendable (Double) -> Void

    /// Largest side of a full picture, in pixels. Big enough to zoom a little, small enough for a 48 MP original.
    static let fullPixels: CGFloat = 2048

    func fullImage(for id: String, onProgress: @escaping Progress) async -> Result<UIImage, MediaLoadError> {
        if forcedFailure { return .failure(.failed) }
        guard let box = await resolver.asset(for: id, fresh: true) else { return .failure(.notFound) }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.progressHandler = { progress, _, _, _ in
            Task { @MainActor in onProgress(progress) }
        }
        let size = CGSize(width: Self.fullPixels, height: Self.fullPixels)
        let outcome: Result<Handoff<UIImage>, MediaLoadError> = await run { [manager] finish in
            manager.requestImage(for: box.asset, targetSize: size, contentMode: .aspectFit, options: options) { image, info in
                Self.deliver(image, info, to: finish)
            }
        }
        return outcome.map(\.value)
    }

    func livePhoto(for id: String, onProgress: @escaping Progress) async -> Result<PHLivePhoto, MediaLoadError> {
        if forcedFailure { return .failure(.failed) }
        guard let box = await resolver.asset(for: id, fresh: true) else { return .failure(.notFound) }
        let options = PHLivePhotoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.progressHandler = { progress, _, _, _ in
            Task { @MainActor in onProgress(progress) }
        }
        let size = CGSize(width: Self.fullPixels, height: Self.fullPixels)
        let outcome: Result<Handoff<PHLivePhoto>, MediaLoadError> = await run { [manager] finish in
            manager.requestLivePhoto(for: box.asset, targetSize: size, contentMode: .aspectFit, options: options) { live, info in
                if let live {
                    if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                    finish(.success(Handoff(value: live)))
                } else if (info?[PHImageCancelledKey] as? Bool) == true {
                    finish(.failure(.cancelled))
                } else {
                    finish(.failure(.failed))
                }
            }
        }
        return outcome.map(\.value)
    }

    /// A streaming player item. The network is allowed, so a video that is only in iCloud starts from there
    /// instead of downloading whole first.
    func playerItem(for id: String, onProgress: @escaping Progress) async -> Result<AVPlayerItem, MediaLoadError> {
        if forcedFailure { return .failure(.failed) }
        guard let box = await resolver.asset(for: id, fresh: true) else { return .failure(.notFound) }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        options.progressHandler = { progress, _, _, _ in
            Task { @MainActor in onProgress(progress) }
        }
        let outcome: Result<Handoff<AVPlayerItem>, MediaLoadError> = await run { [manager] finish in
            manager.requestPlayerItem(forVideo: box.asset, options: options) { item, info in
                if let item {
                    finish(.success(Handoff(value: item)))
                } else if (info?[PHImageCancelledKey] as? Bool) == true {
                    finish(.failure(.cancelled))
                } else {
                    finish(.failure(.failed))
                }
            }
        }
        return outcome.map(\.value)
    }
}
