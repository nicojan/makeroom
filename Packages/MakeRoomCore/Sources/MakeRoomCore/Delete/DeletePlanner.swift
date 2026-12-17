import Foundation

public struct DeleteSummary: Equatable, Sendable {
    public let total: Tally
    public let videos: Int
    public let photos: Int
    public let favourites: Int
    public let fromOthers: Int
    public let inAlbums: Int
    public let addedBeforeToday: Int
    public let requestCount: Int

    public init(total: Tally, videos: Int, photos: Int, favourites: Int, fromOthers: Int,
                inAlbums: Int, addedBeforeToday: Int, requestCount: Int) {
        self.total = total
        self.videos = videos
        self.photos = photos
        self.favourites = favourites
        self.fromOthers = fromOthers
        self.inAlbums = inAlbums
        self.addedBeforeToday = addedBeforeToday
        self.requestCount = requestCount
    }
}

public enum DeleteError: Error, Equatable, Sendable {
    case cancelled
    case failed(String)
}

public protocol AssetDeleting: Sendable {
    /// A throw means none of these IDs were moved. Callers re-check existence after a run rather than trusting it.
    func delete(ids: [String]) async throws(DeleteError)
}

public struct DeleteOutcome: Equatable, Sendable {
    public let moved: [LibraryItem]
    public let remaining: [LibraryItem]
    public let cancelled: Bool
    public let failure: String?
    /// Number of delete calls actually made.
    public let requestsMade: Int
    /// How many ids the last failed request carried; 0 when none failed.
    public let failedIDCount: Int
    /// The failed request held more than one item, so smaller groups can still help.
    public let canShrink: Bool

    public init(moved: [LibraryItem], remaining: [LibraryItem], cancelled: Bool, failure: String?, requestsMade: Int,
                failedIDCount: Int = 0, canShrink: Bool = false) {
        self.requestsMade = requestsMade
        self.failedIDCount = failedIDCount
        self.canShrink = canShrink
        self.moved = moved
        self.remaining = remaining
        self.cancelled = cancelled
        self.failure = failure
    }

    /// The same run, with what the library says about each item in place of what the requests reported.
    public func verified(moved: [LibraryItem], remaining: [LibraryItem]) -> DeleteOutcome {
        DeleteOutcome(moved: moved, remaining: remaining, cancelled: cancelled, failure: failure,
                      requestsMade: requestsMade, failedIDCount: failedIDCount, canShrink: canShrink)
    }
}

public enum DeletePlanner {
    /// One request of 10,000 items succeeded in the Simulator (Task 1). A tested floor, not a proven maximum.
    public static let maxPerRequest: Int = 10_000

    /// Items on the delete list that still exist in the library, largest first (ties by id).
    public static func listedItems(items: [LibraryItem], decisions: DecisionStore) -> [LibraryItem] {
        let onList = decisions.onListIDs
        return items
            .filter { onList.contains($0.id) }
            .sorted { $0.primaryBytes != $1.primaryBytes ? $0.primaryBytes > $1.primaryBytes : $0.id < $1.id }
    }

    /// The same list as `listedItems(items:decisions:)`, found by looking up each listed id instead of scanning the
    /// whole library, so a decision costs in proportion to the list and not to 30,000 items.
    public static func listedItems(decisions: DecisionStore, lookup: (String) -> LibraryItem?) -> [LibraryItem] {
        decisions.onListIDs
            .compactMap(lookup)
            .sorted { $0.primaryBytes != $1.primaryBytes ? $0.primaryBytes > $1.primaryBytes : $0.id < $1.id }
    }

    public static func summary(
        _ listed: [LibraryItem],
        decisions: DecisionStore,
        albumCounts: [String: Int],
        now: Date,
        calendar: Calendar,
        maxPerRequest: Int = maxPerRequest
    ) -> DeleteSummary {
        let startOfToday = calendar.startOfDay(for: now)
        let addedBeforeToday = listed.filter { item in
            if case .onList(let since)? = decisions.decision(for: item.id) { return since < startOfToday }
            return false
        }.count
        return DeleteSummary(
            total: listed.reduce(Tally.zero) { $0.adding($1) },
            videos: listed.filter { $0.kind == .video }.count,
            photos: listed.filter { $0.kind != .video }.count,
            favourites: listed.filter(\.isFavorite).count,
            fromOthers: listed.filter { $0.scope == .sharedOthers }.count,
            inAlbums: listed.filter { (albumCounts[$0.id] ?? 0) > 0 }.count,
            addedBeforeToday: addedBeforeToday,
            requestCount: batches(listed, maxPerRequest: maxPerRequest).count
        )
    }

    /// Groups items in order so no request carries more than `maxPerRequest` ids. A burst is never split;
    /// one larger than the limit gets a batch of its own.
    public static func batches(_ listed: [LibraryItem], maxPerRequest: Int = maxPerRequest) -> [[LibraryItem]] {
        let limit = max(1, maxPerRequest)
        var result: [[LibraryItem]] = []
        var current: [LibraryItem] = []
        var currentIDCount = 0
        for item in listed {
            let size = item.memberIDs.count
            if !current.isEmpty && currentIDCount + size > limit {
                result.append(current)
                current = []
                currentIDCount = 0
            }
            current.append(item)
            currentIDCount += size
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// Runs the batches in order and never retries. A cancel (including a cancelled surrounding task, checked before
    /// each request) stops the run. So does a failure, unless the failed request held one item: that cannot be sent
    /// any smaller, so the run goes on and one refused item never blocks the rest. Everything that did not move is
    /// `remaining`, in the original order. An empty list makes no requests; the UI must not offer Delete then.
    ///
    /// `stillWanted` is asked right before each request which of the batch's ids may still go. It can only take items
    /// out: an id it names that is not in the batch is ignored. Items it leaves out are in neither `moved` nor
    /// `remaining`, and a batch it empties makes no request.
    public static func run(
        _ batches: [[LibraryItem]],
        using deleter: some AssetDeleting,
        stillWanted: (@Sendable ([LibraryItem]) async -> Set<String>)? = nil
    ) async -> DeleteOutcome {
        let queue = batches.filter { !$0.isEmpty }
        var moved: [LibraryItem] = []
        var failed: [LibraryItem] = []
        var failure: (message: String, idCount: Int)?
        var requestsMade = 0

        for (index, planned) in queue.enumerated() {
            let later = queue[(index + 1)...].joined()
            if Task.isCancelled {
                return DeleteOutcome(moved: moved, remaining: failed + planned + later, cancelled: true, failure: nil,
                                     requestsMade: requestsMade)
            }
            var batch = planned
            if let stillWanted {
                let wanted = await stillWanted(planned)
                batch = planned.filter { wanted.contains($0.id) }
            }
            guard !batch.isEmpty else { continue }
            requestsMade += 1
            let ids = batch.flatMap(\.memberIDs)
            do {
                try await deleter.delete(ids: ids)
                moved += batch
            } catch {
                switch error {
                case .cancelled:
                    return DeleteOutcome(moved: moved, remaining: failed + batch + later, cancelled: true, failure: nil,
                                         requestsMade: requestsMade)
                case .failed(let message):
                    failed += batch
                    failure = (message, ids.count)
                    guard batch.count == 1 else {
                        return DeleteOutcome(moved: moved, remaining: failed + later, cancelled: false, failure: message,
                                             requestsMade: requestsMade, failedIDCount: ids.count, canShrink: true)
                    }
                }
            }
        }
        return DeleteOutcome(moved: moved, remaining: failed, cancelled: false, failure: failure?.message,
                             requestsMade: requestsMade, failedIDCount: failure?.idCount ?? 0)
    }

    /// Re-batches what is left with half the previous limit, for "Try again in smaller groups" behind a fresh
    /// confirmation that states the new request count. Bursts are never split.
    public static func retryPlan(_ remaining: [LibraryItem], previousMax: Int) -> (batches: [[LibraryItem]], maxPerRequest: Int) {
        let newMax = max(1, previousMax / 2)
        return (batches(remaining, maxPerRequest: newMax), newMax)
    }
}
