import Foundation

enum AppSupport {
    /// Make Room's own folder inside the app sandbox's Application Support directory.
    /// Holds what the person decided (lists, log, settings), which is backed up with the device.
    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "MakeRoom", directoryHint: .isDirectory)
    }

    /// Where the scan cache lives. It can be rebuilt from the library, so it goes in Caches, which is never backed up.
    static var cachesDirectory: URL {
        URL.cachesDirectory.appending(path: "MakeRoom", directoryHint: .isDirectory)
    }

    static var scanCacheURL: URL { cachesDirectory.appending(path: "scan-cache.json") }

    /// Earlier builds kept the scan cache in Application Support, which is backed up. Deleting it is safe:
    /// a missing cache just means one full scan. Best effort; a failure leaves the old file in place.
    static var legacyScanCacheURL: URL { directory.appending(path: "scan-cache.json") }

    static func removeLegacyScanCache(at url: URL = legacyScanCacheURL) {
        try? FileManager.default.removeItem(at: url)
    }
}
