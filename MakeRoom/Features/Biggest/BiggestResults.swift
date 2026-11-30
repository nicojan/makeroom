import Foundation
import MakeRoomCore
import Observation
import struct MakeRoomCore.LibraryItem

/// What the list shows: the query's result, each item's position, and how many sizes are unknown.
/// A class, so SwiftUI tells "same snapshot" from "new snapshot" by identity instead of comparing 30,000 items.
final class BiggestSnapshot: Sendable {
    /// The query this was computed for. The screen's query may have moved on since.
    let query: ItemQuery
    let result: QueryResult
    let indexByID: [String: Int]
    let unknownSizeCount: Int

    init(query: ItemQuery, result: QueryResult, indexByID: [String: Int], unknownSizeCount: Int) {
        self.query = query
        self.result = result
        self.indexByID = indexByID
        self.unknownSizeCount = unknownSizeCount
    }

    var isEmpty: Bool { result.items.isEmpty }

    /// Whether this is the answer to the query now on screen.
    func isCurrent(for query: ItemQuery) -> Bool { self.query == query }

    /// What Add all shown may add: exactly the items listed, and only when the list is the answer to `query`.
    func idsToAdd(for query: ItemQuery) -> [String]? {
        isCurrent(for: query) ? result.items.map(\.id) : nil
    }

    static func compute(
        query: ItemQuery, items: [LibraryItem], decisions: DecisionStore, now: Date, calendar: Calendar
    ) -> BiggestSnapshot {
        let result = query.apply(items, decisions: decisions, now: now, calendar: calendar)
        var index: [String: Int] = [:]
        index.reserveCapacity(result.items.count)
        for (position, item) in result.items.enumerated() { index[item.id] = position }
        return BiggestSnapshot(
            query: query, result: result, indexByID: index,
            unknownSizeCount: result.items.lazy.filter { !$0.sizeKnown }.count)
    }
}

/// What a result depends on. Decisions only matter when the query's status filter reads them, so adding an
/// item to the delete list does not recompute a 30,000 item list.
struct ResultKey: Equatable {
    let query: ItemQuery
    let itemsVersion: Int
    let decisionsVersion: Int?

    init(query: ItemQuery, itemsVersion: Int, decisionsVersion: Int) {
        self.query = query
        self.itemsVersion = itemsVersion
        self.decisionsVersion = query.status == .showKept ? nil : decisionsVersion
    }
}

/// Computes the snapshot off the main thread and keeps the latest. While a scan streams in, recomputing is
/// throttled to a fixed interval and always uses the newest state when it fires, so a steady stream of batches
/// can never starve the list.
@Observable @MainActor
final class BiggestResults {
    static let scanInterval: Duration = .milliseconds(250)

    private(set) var snapshot: BiggestSnapshot?
    @ObservationIgnored private var key: ResultKey?
    @ObservationIgnored private var wanted: ItemQuery?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var computeTask: Task<Void, Never>?
    @ObservationIgnored private var fireTask: Task<Void, Never>?
    @ObservationIgnored private var lastStart: ContinuousClock.Instant?
    @ObservationIgnored private(set) var computeCount = 0

    /// How long to hold off before recomputing: nothing when idle or when the interval has passed.
    static func delay(scanning: Bool, sinceLastStart: Duration?) -> Duration? {
        guard scanning, let sinceLastStart else { return nil }
        let wait = scanInterval - sinceLastStart
        return wait > .zero ? wait : nil
    }

    func refresh(query: ItemQuery, model: AppModel) {
        wanted = query
        self.model = model
        if let wait = Self.delay(scanning: model.scan.running, sinceLastStart: lastStart.map { ContinuousClock.now - $0 }) {
            guard fireTask == nil else { return }  // one is already waiting; it will read the newest state
            fireTask = Task { [weak self] in
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
                self?.fireTask = nil
                self?.computeNow()
            }
            return
        }
        computeNow()
    }

    private func computeNow() {
        fireTask?.cancel()
        fireTask = nil
        guard let model, let query = wanted else { return }
        let next = ResultKey(query: query, itemsVersion: model.itemsVersion, decisionsVersion: model.decisionsVersion)
        guard next != key else { return }
        key = next
        lastStart = ContinuousClock.now
        computeCount += 1
        computeTask?.cancel()
        let items = model.items
        let decisions = model.decisions
        computeTask = Task { [weak self] in
            let computed = await Task.detached(priority: .userInitiated) {
                BiggestSnapshot.compute(
                    query: query, items: items, decisions: decisions, now: .now, calendar: .current)
            }.value
            guard !Task.isCancelled else { return }
            self?.snapshot = computed
        }
    }
}

/// Which items are on screen, so the running total can follow the top one. It holds ids, not positions: a new
/// scan batch can insert items above the visible rows without any row appearing or disappearing, and the top
/// position is read from the current snapshot each time. Its own object, so that scrolling redraws only the
/// total line and never the 30,000 row list.
@Observable @MainActor
final class ScrollTracker {
    private(set) var visible: Set<String> = []

    func appeared(_ id: String) { visible.insert(id) }
    func disappeared(_ id: String) { visible.remove(id) }

    /// Position of the topmost visible item in the list as it is now.
    func top(in indexByID: [String: Int]) -> Int? {
        visible.compactMap { indexByID[$0] }.min()
    }
}

enum ItemsAbove {
    /// Items scrolled past, not counting the top visible one. Nil while the top of the list is showing.
    static func tally(_ result: QueryResult, topIndex: Int?) -> Tally? {
        guard let topIndex, topIndex > 0 else { return nil }
        return result.runningTotal(through: topIndex - 1)
    }
}

/// The choices on screen. The library is kept apart because until the person picks one it follows their role,
/// and the role may only be known a moment after the screen appears.
struct BiggestQueryState: Equatable {
    private(set) var edits = ItemQuery()
    private(set) var libraryChoice: LibraryFilter?

    /// A query sent from Home (limit included) replaces everything.
    mutating func adopt(_ query: ItemQuery) {
        edits = query
        libraryChoice = query.library
    }

    mutating func set(_ query: ItemQuery) {
        edits = query
        libraryChoice = query.library
    }

    func effective(defaultLibrary: LibraryFilter) -> ItemQuery {
        var query = edits
        query.library = libraryChoice ?? defaultLibrary
        return query
    }
}

/// What the Biggest screen shows for a result. Until the app holds a whole library (a saved cache or a finished
/// scan), an empty result only means the matching items have not arrived yet (the first batch is one screenful and
/// may hold none of them), so it never says "Nothing matches" or offers Clear filters then (Ruling 55).
enum BiggestContent: Equatable {
    case list, stillLooking, nothingMatches

    static func kind(snapshotEmpty: Bool, hasFullItemSet: Bool) -> BiggestContent {
        guard snapshotEmpty else { return .list }
        return hasFullItemSet ? .nothingMatches : .stillLooking
    }
}
