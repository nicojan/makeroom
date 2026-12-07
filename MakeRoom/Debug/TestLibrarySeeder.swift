#if DEBUG && targetEnvironment(simulator)
import AVFoundation
import MakeRoomCore
import Photos
import UIKit

private final class IDBox: @unchecked Sendable {
    var id: String?
}

enum SeederError: Error { case imageEncoding, videoWriter(String), noPlaceholder, resetIncomplete, noPhotosAccess }

/// Fills the Simulator's library with synthetic noise photos and videos for UI tests, and removes only
/// what it created earlier (IDs tracked in a file inside Make Room's own Application Support folder).
@MainActor
enum TestLibrarySeeder {
    static var trackingURL: URL { AppSupport.directory.appending(path: "seeded-ids.json") }

    /// Creates `photos` and `videos` and returns their local identifiers (photos first).
    /// The first photo is a favourite; the first video is dated three years back.
    @discardableResult
    /// The photos are an hour apart, back from now. Just after a month starts that would split them across two months
    /// (and the favourite, the newest, out of the "biggest month"); then they end just before the month began instead.
    static func photoBase(photos: Int, now: Date = .now, calendar: Calendar = .current) -> Date {
        let oldest = now.addingTimeInterval(-Double(max(photos - 1, 0)) * 3600)
        guard !calendar.isDate(oldest, equalTo: now, toGranularity: .month),
              let monthStart = calendar.dateInterval(of: .month, for: now)?.start else { return now }
        return monthStart.addingTimeInterval(-60)
    }

    static func seed(photos: Int, videos: Int) async throws -> [String] {
        var created: [String] = []
        let base = photoBase(photos: photos)
        for index in 0..<photos {
            let data = try noisePhoto(width: 400 + 160 * index)
            let date = base.addingTimeInterval(-Double(index) * 3600)
            let id = try await add(.photo, data: data, url: nil, date: date, favourite: index == 0)
            created.append(id)
            try await track([id])
        }
        for index in 0..<videos {
            let seconds = 2 + (index * 7) % 19
            let url = try await noiseVideo(seconds: seconds)
            let age = index == 0 ? Calendar.current.date(byAdding: .year, value: -3, to: .now) ?? .now : .now
            let id = try await add(.video, data: nil, url: url, date: age, favourite: false)
            created.append(id)
            try await track([id])
        }
        return created
    }

    static func trackedIDs() async -> [String] {
        (try? await JSONFileStore<[String]>(url: trackingURL).load()) ?? []
    }

    /// Deletes the assets this seeder created earlier (the system asks for confirmation), then Make Room's
    /// own Application Support folder. Nothing else in the library is touched.
    /// Without full access the tracked items cannot be seen, so they would read as gone and the list of them would be
    /// dropped, leaving them in the library for good. That happened on iOS 18, which asks for access again after every
    /// reinstall: the reset ran before the answer. So access is asked for first, and a reset without it fails.
    static func reset() async throws {
        guard await PHPhotoLibrary.requestAuthorization(for: .readWrite) == .authorized else {
            throw SeederError.noPhotosAccess
        }
        let tracked = await trackedIDs()
        let live = PhotoDeleter.existing(among: tracked)
        if !live.isEmpty {
            try await PhotoDeleter().delete(ids: Array(live))
        }
        // Keep the tracking file unless every tracked asset is confirmed gone.
        let leftover = PhotoDeleter.existing(among: tracked)
        guard leftover.isEmpty else {
            try await JSONFileStore<[String]>(url: trackingURL).save(Array(leftover))
            throw SeederError.resetIncomplete
        }
        try? FileManager.default.removeItem(at: AppSupport.directory)
    }

    // MARK: Creation

    private static func track(_ ids: [String]) async throws {
        let store = JSONFileStore<[String]>(url: trackingURL)
        try await store.save(((try? await store.load()) ?? []) + ids)
    }

    private nonisolated static func add(
        _ type: PHAssetResourceType, data: Data?, url: URL?, date: Date, favourite: Bool
    ) async throws -> String {
        let box = IDBox()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = url != nil
            if let data {
                request.addResource(with: type, data: data, options: options)
            } else if let url {
                request.addResource(with: type, fileURL: url, options: options)
            }
            request.creationDate = date
            request.isFavorite = favourite
            box.id = request.placeholderForCreatedAsset?.localIdentifier
        }
        guard let id = box.id else { throw SeederError.noPlaceholder }
        return id
    }

    // MARK: Noise

    private static func fillNoise(_ buffer: UnsafeMutableRawBufferPointer, seed: UInt64) {
        var state = seed | 1
        let words = buffer.count / 8
        let base = buffer.bindMemory(to: UInt64.self)
        for index in 0..<words {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            base[index] = state
        }
    }

    private static func noisePhoto(width: Int) throws -> Data {
        let height = width * 3 / 4
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { fillNoise($0, seed: UInt64(width) &* 0x9E37_79B9_7F4A_7C15) }
        let image: CGImage? = bytes.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
        guard let image, let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.8) else {
            throw SeederError.imageEncoding
        }
        return data
    }

    private static func noiseVideo(seconds: Int) async throws -> URL {
        let (width, height, fps) = (320, 240, 8)
        let url = FileManager.default.temporaryDirectory.appending(path: "seed-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        writer.add(input)
        guard writer.startWriting() else { throw SeederError.videoWriter(writer.error?.localizedDescription ?? "start") }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<(seconds * fps) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard let pool = adaptor.pixelBufferPool else { throw SeederError.videoWriter("no pool") }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw SeederError.videoWriter("no buffer") }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                fillNoise(UnsafeMutableRawBufferPointer(
                    start: base, count: CVPixelBufferGetBytesPerRow(buffer) * height), seed: UInt64(frame + 1))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))) else {
                throw SeederError.videoWriter(writer.error?.localizedDescription ?? "append")
            }
        }
        input.markAsFinished()
        await withCheckedContinuation { continuation in writer.finishWriting { continuation.resume() } }
        guard writer.status == .completed else { throw SeederError.videoWriter(writer.error?.localizedDescription ?? "finish") }
        return url
    }
}
#endif
