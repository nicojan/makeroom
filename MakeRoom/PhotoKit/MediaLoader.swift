import Photos
import UIKit

/// Which screen a set of preloaded pictures belongs to, so one screen's window never evicts another's.
enum CacheChannel: Hashable { case biggest, deck }

/// Loads pictures through one shared `PHCachingImageManager`. Asset lookups happen off the main actor
/// (`AssetResolver`), requests can be cancelled at any moment, and the network is allowed because an item that is
/// only in iCloud still needs a picture.
@MainActor
final class MediaLoader {
    static let shared = MediaLoader()

    /// Side of the square a deck card's picture is loaded into, and what the deck preloads.
    static let cardPixels: CGFloat = 1024

    let manager = PHCachingImageManager()
    let resolver = AssetResolver.shared
    /// One set of options for everything the caching manager preloads, so a preloaded picture is a hit.
    private let options: PHImageRequestOptions = {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        // One callback, not a blurry one followed by a sharp one.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        return options
    }()
    private var windows: [CacheChannel: CacheWindow] = [:]
    private var generations: [CacheChannel: Int] = [:]

    private init() {}

    private struct CacheWindow {
        let assets: [String: AssetBox]
        let size: CGSize
        let mode: PHImageContentMode
    }

    // MARK: Pictures

    /// A square-ish thumbnail, `pixels` on a side, or nil when the picture cannot be loaded.
    /// Cancelling the calling task cancels the request.
    func thumbnail(for id: String, pixels: CGFloat) async -> UIImage? {
        guard case .success(let image) = await picture(for: id, side: pixels, mode: .aspectFill) else { return nil }
        return image
    }

    /// A decoded copy of `image`, made off the main thread, so the first frame that shows it does not decode it
    /// while the list scrolls (Ruling 55). The original when the system cannot prepare it.
    nonisolated static func preparedForDisplay(_ image: UIImage) async -> UIImage {
        await image.byPreparingForDisplay() ?? image
    }

    /// The picture a deck card shows: the whole item, fitted into `cardPixels`. A test flag can make it fail.
    func cardImage(for id: String) async -> Result<UIImage, MediaLoadError> {
        if forcedFailure { return .failure(.failed) }
        return await picture(for: id, side: Self.cardPixels, mode: .aspectFit)
    }

    private func picture(for id: String, side: CGFloat, mode: PHImageContentMode) async -> Result<UIImage, MediaLoadError> {
        guard let box = await resolver.asset(for: id) else { return .failure(.notFound) }
        let size = CGSize(width: side, height: side)
        let outcome: Result<Handoff<UIImage>, MediaLoadError> = await run { [manager, options] finish in
            manager.requestImage(for: box.asset, targetSize: size, contentMode: mode, options: options) { image, info in
                Self.deliver(image, info, to: finish)
            }
        }
        return outcome.map(\.value)
    }

    // MARK: Preloading

    /// Makes `ids` the set preloaded for `channel` (nothing else), at the size and fit the screen will ask for.
    func setCachedWindow(_ channel: CacheChannel, ids: [String], pixels: CGFloat, mode: PHImageContentMode) async {
        let generation = (generations[channel] ?? 0) + 1
        generations[channel] = generation
        let found = await resolver.assets(for: ids)
        // A newer call arrived while the lookup ran; it owns the window now.
        guard generations[channel] == generation else { return }
        let size = CGSize(width: pixels, height: pixels)
        let old = windows[channel]
        let sameKind = old.map { $0.size == size && $0.mode == mode } ?? false
        if let old {
            let dropped = sameKind ? old.assets.filter { found[$0.key] == nil } : old.assets
            if !dropped.isEmpty {
                manager.stopCachingImages(for: dropped.values.map(\.asset), targetSize: old.size,
                                          contentMode: old.mode, options: options)
            }
        }
        let added = sameKind ? found.filter { old?.assets[$0.key] == nil } : found
        if !added.isEmpty {
            manager.startCachingImages(for: added.values.map(\.asset), targetSize: size, contentMode: mode, options: options)
        }
        windows[channel] = CacheWindow(assets: found, size: size, mode: mode)
    }

    func clearCachedWindow(_ channel: CacheChannel) async {
        await setCachedWindow(channel, ids: [], pixels: 1, mode: .aspectFit)
    }

    // MARK: Requests

    /// Starts one PhotoKit request and waits for it. `begin` gets the function that delivers the outcome, and
    /// returns the request id. Cancelling the calling task resumes the wait at once and cancels the request,
    /// including a cancel that arrives before the request exists.
    func run<Value: Sendable>(
        _ begin: (@escaping @Sendable (Result<Value, MediaLoadError>) -> Void) -> PHImageRequestID
    ) async -> Result<Value, MediaLoadError> {
        let box = RequestBox<Value>()
        let manager = manager
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Result<Value, MediaLoadError>, Never>) in
                guard box.install(continuation) else { return }
                let id = begin { box.finish($0) }
                if box.attach(id) { manager.cancelImageRequest(id) }
            }
        } onCancel: {
            box.cancel { id in Task { @MainActor in manager.cancelImageRequest(id) } }
        }
    }

    /// Reads PhotoKit's callback: a degraded picture is skipped (the final one follows), a missing one is a failure.
    nonisolated static func deliver(
        _ image: UIImage?, _ info: [AnyHashable: Any]?, to finish: @Sendable (Result<Handoff<UIImage>, MediaLoadError>) -> Void
    ) {
        if let image {
            if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
            finish(.success(Handoff(value: image)))
        } else if (info?[PHImageCancelledKey] as? Bool) == true {
            finish(.failure(.cancelled))
        } else {
            finish(.failure(.failed))
        }
    }

    /// Set by `-uitest-fail-loads` in Debug Simulator builds, so tests can reach the "Couldn't load" screens.
    var forcedFailure: Bool {
        #if DEBUG && targetEnvironment(simulator)
        UITestOptions.parse(ProcessInfo.processInfo.arguments).failLoads
        #else
        false
        #endif
    }
}
