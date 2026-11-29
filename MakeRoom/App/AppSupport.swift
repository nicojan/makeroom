import Foundation

enum AppSupport {
    /// Make Room's own folder inside the app sandbox's Application Support directory.
    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "MakeRoom", directoryHint: .isDirectory)
    }

    static var scanCacheURL: URL { directory.appending(path: "scan-cache.json") }
}
