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
    func delete(ids: [String]) async throws(DeleteError)
}

public struct DeleteOutcome: Equatable, Sendable {
    public let moved: [LibraryItem]
    public let remaining: [LibraryItem]
    public let cancelled: Bool
    public let failure: String?

    public init(moved: [LibraryItem], remaining: [LibraryItem], cancelled: Bool, failure: String?) {
        self.moved = moved
        self.remaining = remaining
        self.cancelled = cancelled
        self.failure = failure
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
            photos: listed.filter { $0.kind == .photo }.count,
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

    /// Runs the batches in order. A failed batch of several items is split in half and retried down to single
    /// items; a failing single item stops the run. A cancel stops everything at once and is never retried.
    public static func run(_ batches: [[LibraryItem]], using deleter: some AssetDeleting) async -> DeleteOutcome {
        var queue = batches.filter { !$0.isEmpty }
        var moved: [LibraryItem] = []

        while let batch = queue.first {
            queue = Array(queue.dropFirst())
            do {
                try await deleter.delete(ids: batch.flatMap(\.memberIDs))
                moved += batch
            } catch {
                switch error {
                case .cancelled:
                    return outcome(moved: moved, pending: [batch] + queue, cancelled: true, failure: nil)
                case .failed(let message):
                    guard batch.count > 1 else {
                        return outcome(moved: moved, pending: [batch] + queue, cancelled: false, failure: message)
                    }
                    let mid = batch.count / 2
                    queue = [Array(batch[..<mid]), Array(batch[mid...])] + queue
                }
            }
        }
        return DeleteOutcome(moved: moved, remaining: [], cancelled: false, failure: nil)
    }

    private static func outcome(moved: [LibraryItem], pending: [[LibraryItem]],
                                cancelled: Bool, failure: String?) -> DeleteOutcome {
        DeleteOutcome(moved: moved, remaining: pending.flatMap { $0 }, cancelled: cancelled, failure: failure)
    }
}
