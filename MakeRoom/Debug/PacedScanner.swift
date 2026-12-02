#if DEBUG && targetEnvironment(simulator)
import Foundation
import MakeRoomCore
import struct MakeRoomCore.LibraryItem

/// `-uitest-paced-scan S`: the real scanner, with its items handed on one at a time, S seconds apart, and the end of
/// each run held back by S more. A seeded library of a few items then takes long enough to scan that a UI test can
/// open a deck before the scan ends (Ruling 58.3 deck growth). Debug Simulator builds only.
///
/// Runs stay one at a time, as the real scanner's are: a run asked for while another is still being handed on waits
/// for it, so a reconcile can never finish (and end the first scan, for the app) while the paced scan is still going.
actor PacedScanner: LibraryScanning {
    private let base: LibraryScanner
    private let pause: Duration
    private var previous: Task<Void, Never>?

    init(base: LibraryScanner, secondsPerItem: Double) {
        self.base = base
        self.pause = .milliseconds(Int(secondsPerItem * 1000))
    }

    func cached() async -> [LibraryItem] { await base.cached() }
    func fullScan() async -> AsyncStream<ScanEvent> { paced { await $0.fullScan() } }
    func reconcile() async -> AsyncStream<ScanEvent> { paced { await $0.reconcile() } }
    func existingIDs() async -> Set<String>? { await base.existingIDs() }
    func contributorsKnown() async -> Bool { await base.contributorsKnown() }
    func commitEmptyLibrary() async -> Bool { await base.commitEmptyLibrary() }

    /// Starts the base run only once the previous paced run has been handed on in full.
    private func paced(_ start: @escaping @Sendable (LibraryScanner) async -> AsyncStream<ScanEvent>) -> AsyncStream<ScanEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ScanEvent.self)
        let before = previous
        let base = base
        let pause = pause
        let task = Task {
            await before?.value
            // Waiting on the previous run does not end early on cancel; a run nobody reads any more never starts.
            guard !Task.isCancelled else { return continuation.finish() }
            for await event in await start(base) {
                switch event {
                case .batch(let items):
                    for item in items {
                        try? await Task.sleep(for: pause)
                        continuation.yield(.batch([item]))
                    }
                case .finished:
                    try? await Task.sleep(for: pause)
                    continuation.yield(.finished)
                default:
                    continuation.yield(event)
                }
            }
            continuation.finish()
        }
        previous = task
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }
}
#endif
