import Foundation
import Observation

/// Debug builds only: how long the phases of a full scan took, measured inside the scanner, so the first-row time
/// can be split into survey, contributor lookup, ordering and the first batch (Ruling 55). Printed as `MRSCAN`
/// lines; the DeviceCheck build also shows the last summary on a one-point marker the device tests read.
@MainActor @Observable
final class ScanTimings {
    static let shared = ScanTimings()
    private(set) var summary = ""

    func record(_ text: String) {
        summary = text
        print("MRSCAN \(text)")
    }
}

/// Phase marks for one full scan, in milliseconds since the scan began.
struct ScanClock: Sendable {
    private let start = ContinuousClock.now
    private(set) var marks: [(String, Int)] = []

    mutating func mark(_ phase: String) {
        let elapsed = ContinuousClock.now - start
        let ms = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
        marks.append((phase, ms))
    }

    /// A count to report beside the times, such as how many items the first batch held.
    mutating func note(_ key: String, _ value: Int) {
        marks.append((key, value))
    }

    var text: String { marks.map { "\($0.0)=\($0.1)" }.joined(separator: " ") }

    /// Hands the marks to `ScanTimings` in Debug builds; does nothing in Release.
    func report() {
        #if DEBUG
        let text = text
        Task { @MainActor in ScanTimings.shared.record(text) }
        #endif
    }
}
