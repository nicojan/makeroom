import Foundation
import MakeRoomCore
import Observation
import struct MakeRoomCore.LibraryItem

/// The one path that deletes anything: check the list, ask in the app, move, then say what really happened.
/// iOS's own alert is the second confirmation; it shows while `moveToRecentlyDeleted` runs.
///
/// Nothing here trusts a request's own report. After every run the listed ids are checked against what the library
/// holds, and only items that really left it count as moved.
@Observable @MainActor
final class DeleteFlow {
    struct Plan: Equatable {
        let listed: [LibraryItem]
        let summary: DeleteSummary
        let maxPerRequest: Int
        /// This plan came from "Try again in smaller groups".
        let isRetry: Bool
        /// Listed items whose size the library could not tell. Their bytes are in no total.
        let unknownSizes: Int

        /// How many items iOS will name in its own alert: every id sent, burst frames and videos included. Nil when
        /// no listed item is a burst, because then it equals the item count the sheet already shows.
        var iosItemCount: Int? {
            listed.contains { $0.memberIDs.count > 1 } ? listed.reduce(0) { $0 + $1.memberIDs.count } : nil
        }
    }

    struct Done: Equatable {
        let count: Int
        let bytes: Int64
        let fromOthers: Int
    }

    struct SmallerGroups: Equatable {
        let requestCount: Int
        let maxPerRequest: Int
    }

    struct Failure: Equatable {
        let message: String
        /// Still in the library, still on the delete list.
        let remaining: [LibraryItem]
        /// How many ids the request that failed carried. The retry halves this, not the configured limit.
        let previousMax: Int
        /// Items that did move before it failed.
        let movedBefore: Int
        /// Nil when the failed request was already as small as it gets.
        let smallerGroups: SmallerGroups?
    }

    enum Phase: Equatable {
        case list
        case checking
        case confirming(Plan)
        case moving
        /// iOS has not answered for a long time. The move may still finish; if it does, the phase moves on.
        case stalled
        case failed(Failure)
        case done(Done)
    }

    private(set) var phase = Phase.list
    /// Albums are looked up in the background; an item with no entry yet counts as in none.
    private(set) var albumCounts: [String: Int] = [:]

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private let maxPerRequest: Int
    @ObservationIgnored private let albumLookup: ([String]) async -> [String: Int]
    /// Which of these ids the library can still fetch. An instant lookup by id; it never waits for a scan.
    @ObservationIgnored private let existence: ([String]) async -> Set<String>
    @ObservationIgnored private let stallAfter: Duration
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    /// What has really left the library since the person last tapped Delete on the list.
    @ObservationIgnored private var movedThisRound: [LibraryItem] = []

    init(
        app: AppModel,
        maxPerRequest: Int = DeletePlanner.maxPerRequest,
        stallAfter: Duration = .seconds(60),
        albumCounts: @escaping ([String]) async -> [String: Int] = DeleteFlow.photoKitAlbumCounts,
        existence: @escaping ([String]) async -> Set<String> = DeleteFlow.photoKitExistence
    ) {
        self.app = app
        self.maxPerRequest = maxPerRequest
        self.stallAfter = stallAfter
        albumLookup = albumCounts
        self.existence = existence
    }

    /// The lookup by id runs off the main actor, so a long list never holds up the screen.
    nonisolated static func photoKitExistence(_ ids: [String]) async -> Set<String> {
        await Task.detached { PhotoDeleter.existing(among: ids) }.value
    }

    // MARK: List

    /// Looks up albums for listed items that have not been looked up yet.
    func loadAlbumCounts(for ids: [String]) async {
        let missing = ids.filter { albumCounts[$0] == nil }
        guard !missing.isEmpty else { return }
        let found = await albumLookup(missing)
        var merged = albumCounts
        for id in missing { merged[id] = found[id] ?? 0 }
        albumCounts = merged
    }

    // MARK: Confirmation 1

    /// Delete was tapped. Recomputes everything from the library as it is now, then asks in the app.
    func begin() async {
        guard phase == .list else { return }
        // An earlier request is still waiting on iOS: do not send a second one for the same items.
        guard !app.moveInFlight else {
            phase = .stalled
            returnToListWhenTheMoveEnds()
            return
        }
        movedThisRound = []
        await prepare(only: nil, maxPerRequest: maxPerRequest, isRetry: false)
    }

    func cancelConfirmation() {
        guard case .confirming = phase else { return }
        phase = .list
    }

    func backToList() { phase = .list }

    /// "Try again in smaller groups": a fresh check, then a new confirmation that states the new request count.
    func retrySmaller() async {
        guard case .failed(let failure) = phase, let smaller = failure.smallerGroups else { return }
        await prepare(only: Set(failure.remaining.map(\.id)), maxPerRequest: smaller.maxPerRequest, isRetry: true)
    }

    private func prepare(only candidates: Set<String>?, maxPerRequest: Int, isRetry: Bool) async {
        phase = .checking
        let candidatesListed = DeletePlanner.listedItems(decisions: app.decisions) { app.item(id: $0) }
            .filter { candidates?.contains($0.id) ?? true }
        let existing = await existence(candidatesListed.flatMap(\.memberIDs))
        let listed = candidatesListed.filter { Self.isPresent($0, in: existing) }
        guard !listed.isEmpty else {
            phase = movedThisRound.isEmpty ? .list : .done(doneSummary())
            return
        }
        await loadAlbumCounts(for: listed.map(\.id))
        let summary = DeletePlanner.summary(
            listed, decisions: app.decisions, albumCounts: albumCounts, now: Date(), calendar: .current,
            maxPerRequest: maxPerRequest)
        phase = .confirming(Plan(listed: listed, summary: summary, maxPerRequest: maxPerRequest, isRetry: isRetry,
                         unknownSizes: listed.filter { !$0.sizeKnown }.count))
    }

    // MARK: Moving

    /// "Move to Recently Deleted" was tapped. iOS asks once per request; a cancel on any of them stops the rest.
    func confirmMove() async {
        guard case .confirming(let plan) = phase else { return }
        phase = .moving
        startWatchdog()
        let outcome = await app.moveToRecentlyDeleted(plan.listed, maxPerRequest: plan.maxPerRequest)
        watchdog?.cancel()
        // Ask the library what is really gone instead of believing the outcome.
        let existing = await existence(plan.listed.flatMap(\.memberIDs))
        let stayed = plan.listed.filter { Self.isPresent($0, in: existing) }
        let gone = plan.listed.filter { !Self.isPresent($0, in: existing) }
        // Reported as moved but still in the library: never lose them from the list.
        let reported = Set(outcome.moved.map(\.id))
        let notMoved = stayed.filter { reported.contains($0.id) }.map(\.id)
        if !notMoved.isEmpty { app.addToList(notMoved) }
        app.libraryNoLongerHolds(gone.map(\.id))
        let known = Set(movedThisRound.map(\.id))
        movedThisRound += gone.filter { !known.contains($0.id) }
        conclude(outcome, plan: plan, stayed: stayed, goneThisRun: gone.count)
    }

    /// A flow that found an earlier request still waiting goes back to the list once that request has ended.
    private func returnToListWhenTheMoveEnds() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while let self, app.moveInFlight, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard !Task.isCancelled, let self, phase == .stalled else { return }
            phase = .list
        }
    }

    /// If iOS has not answered after `stallAfter`, say so and let the person leave. The move itself is not cancelled.
    private func startWatchdog() {
        watchdog?.cancel()
        let wait = stallAfter
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self, phase == .moving else { return }
            phase = .stalled
        }
    }

    private func conclude(_ outcome: DeleteOutcome, plan: Plan, stayed: [LibraryItem], goneThisRun: Int) {
        if stayed.isEmpty {
            phase = movedThisRound.isEmpty ? .list : .done(doneSummary())
        } else if let message = outcome.failure {
            phase = .failed(failure(message, outcome: outcome, plan: plan, stayed: stayed))
        } else {
            // A cancel (or a run that did less than it said) is not an error: back to the list as it is now.
            if goneThisRun > 0 {
                app.offerNotice(message: String(localized: "Moved \(goneThisRun) items to Recently Deleted. The rest are still on your list."))
            }
            phase = .list
        }
    }

    private func failure(_ message: String, outcome: DeleteOutcome, plan: Plan, stayed: [LibraryItem]) -> Failure {
        let batches = DeletePlanner.batches(plan.listed, maxPerRequest: plan.maxPerRequest)
        let index = min(max(outcome.requestsMade - 1, 0), max(batches.count - 1, 0))
        let failedIDs = batches.isEmpty ? 1 : max(1, batches[index].reduce(0) { $0 + $1.memberIDs.count })
        let retry = DeletePlanner.retryPlan(stayed, previousMax: failedIDs)
        // Judge by the biggest request the retry would really send. A burst is never split, so a nominal limit that
        // is lower than the burst's own id count changes nothing and must not be offered.
        let largestRetry = retry.batches.map { $0.reduce(0) { $0 + $1.memberIDs.count } }.max() ?? failedIDs
        let smaller = largestRetry < failedIDs
            ? SmallerGroups(requestCount: retry.batches.count, maxPerRequest: retry.maxPerRequest) : nil
        return Failure(message: message, remaining: stayed, previousMax: failedIDs,
                       movedBefore: movedThisRound.count, smallerGroups: smaller)
    }

    private func doneSummary() -> Done {
        Done(count: movedThisRound.count, bytes: movedThisRound.reduce(0) { $0 + $1.primaryBytes },
             fromOthers: movedThisRound.filter { $0.scope == .sharedOthers }.count)
    }

    private static func isPresent(_ item: LibraryItem, in existing: Set<String>) -> Bool {
        item.memberIDs.contains { existing.contains($0) }
    }
}
