import Foundation
import Observation

/// Debug builds only: how long the phases of a full scan took, measured inside the scanner, so the first-row time
/// can be split into survey, contributor lookup, ordering and the first batch (Ruling 55). Printed as `MRSCAN`
/// lines; the DeviceCheck build also shows the first scan's summary on a one-point marker the device tests read.
///
/// It also keeps the first launch's timeline, in ms from the moment iOS returns the photo-access grant: when the
/// full scan began, when its first batch reached the model, when the tabs appeared, when Biggest appeared and when
/// its first row was drawn. Biggest appears only when someone taps its tab, so on a device run the gap between
/// tabsShown and biggestShown is the test's own tap, not the app. The DeviceCheck build uses Debug settings, so the
/// scanner's CPU-bound phases run unoptimised: compare runs with each other, not with a Release build.
/// The scanner's own marks say how long the scan took to hand over rows; the timeline says where the rest of the
/// time from Allow Full Access to a visible row goes.
/// Compiled into Debug builds only, so a Release binary holds neither the class nor its `MRSCAN` strings.
#if DEBUG
@MainActor @Observable
final class ScanTimings {
    static let shared = ScanTimings()
    private(set) var scanText = ""
    private(set) var timeline: [(name: String, ms: Int)] = []
    @ObservationIgnored private var grantedAt: ContinuousClock.Instant?

    /// The first scan's marks and, once a grant was seen, the app's timeline in time order (marks arrive out of
    /// order: scanStart is known only when the scanner reports, after its first batch).
    var summary: String {
        let app = timeline.sorted { $0.ms < $1.ms }.map { "\($0.name)=\($0.ms)" }.joined(separator: " ")
        return [scanText, app.isEmpty ? "" : "app: \(app)"].filter { !$0.isEmpty }.joined(separator: " | ")
    }

    /// Keeps the first scan's marks, like the timeline keeps the first of each step, so the two describe one scan.
    func record(_ text: String, scanStartedAt: ContinuousClock.Instant) {
        if scanText.isEmpty { scanText = text }
        mark("scanStart", at: scanStartedAt)
        print("MRSCAN \(text)")
    }

    /// The origin of the timeline: iOS has just answered the photo-access request with full access.
    func markGranted() {
        let now = ContinuousClock.now
        grantedAt = now
        timeline = [("granted", 0)]
    }

    /// Records the first time `name` happens after a grant. Later ones, and any without a grant (a launch with
    /// access already given), are ignored.
    func mark(_ name: String, at instant: ContinuousClock.Instant = .now) {
        guard let grantedAt, !timeline.contains(where: { $0.name == name }) else { return }
        timeline = timeline + [(name, ScanClock.milliseconds(instant - grantedAt))]
        print("MRSCAN app \(name)=\(timeline.last?.ms ?? 0)")
    }
}
#endif

/// Phase marks for one full scan, in milliseconds since the scan began.
struct ScanClock: Sendable {
    private let start = ContinuousClock.now
    private(set) var marks: [(String, Int)] = []

    static func milliseconds(_ duration: Duration) -> Int {
        Int(duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000)
    }

    mutating func mark(_ phase: String) {
        marks.append((phase, Self.milliseconds(ContinuousClock.now - start)))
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
        let start = start
        Task { @MainActor in ScanTimings.shared.record(text, scanStartedAt: start) }
        #endif
    }
}

/// Debug builds only: marks a step of the first launch on the timeline. Does nothing in Release.
@MainActor
func markLaunchStep(_ name: String) {
    #if DEBUG
    ScanTimings.shared.mark(name)
    #endif
}
