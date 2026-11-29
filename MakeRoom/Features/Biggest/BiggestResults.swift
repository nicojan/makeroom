import Foundation
import MakeRoomCore
import Observation
import struct MakeRoomCore.LibraryItem

/// What the list shows: the query's result, each item's position, and how many sizes are unknown.
/// A class, so SwiftUI tells "same snapshot" from "new snapshot" by identity instead of comparing 30,000 items.
final class BiggestSnapshot: Sendable {
    let result: QueryResult
    let indexByID: [String: Int]
    let unknownSizeCount: Int

    init(result: QueryResult, indexByID: [String: Int], unknownSizeCount: Int) {
        self.result = result
        self.indexByID = indexByID
        self.unknownSizeCount = unknownSizeCount
    }

    var isEmpty: Bool { result.items.isEmpty }

    static func compute(
        query: ItemQuery, items: [LibraryItem], decisions: DecisionStore, now: Date, calendar: Calendar
    ) -> BiggestSnapshot {
        let result = query.apply(items, decisions: decisions, now: now, calendar: calendar)
        var index: [String: Int] = [:]
        index.reserveCapacity(result.items.count)
        for (position, item) in result.items.enumerated() { index[item.id] = position }
        return BiggestSnapshot(
            result: result, indexByID: index, unknownSizeCount: result.items.lazy.filter { !$0.sizeKnown }.count)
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

/// Computes the snapshot off the main thread and keeps the latest. Newer requests cancel older ones.
@Observable @MainActor
final class BiggestResults {
    private(set) var snapshot: BiggestSnapshot?
    @ObservationIgnored private var key: ResultKey?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private(set) var computeCount = 0

    func refresh(query: ItemQuery, model: AppModel) {
        let next = ResultKey(query: query, itemsVersion: model.itemsVersion, decisionsVersion: model.decisionsVersion)
        guard next != key else { return }
        key = next
        task?.cancel()
        let items = model.items
        let decisions = model.decisions
        let scanning = model.scan.running
        computeCount += 1
        task = Task { [weak self] in
            // While a scan streams in batches, wait a moment so a burst of changes is computed once.
            if scanning { try? await Task.sleep(for: .milliseconds(250)) }
            guard !Task.isCancelled else { return }
            let computed = await Task.detached(priority: .userInitiated) {
                BiggestSnapshot.compute(
                    query: query, items: items, decisions: decisions, now: .now, calendar: .current)
            }.value
            guard !Task.isCancelled else { return }
            self?.snapshot = computed
        }
    }
}

/// Which list positions are on screen, so the running total can follow the top one. Its own object, so that
/// scrolling redraws only the total line and never the 30,000 row list.
@Observable @MainActor
final class ScrollTracker {
    private(set) var top: Int?
    @ObservationIgnored private var visible: Set<Int> = []

    func appeared(_ index: Int) {
        visible.insert(index)
        publish()
    }

    func disappeared(_ index: Int) {
        visible.remove(index)
        publish()
    }

    func reset() {
        visible = []
        top = nil
    }

    private func publish() {
        let next = visible.min()
        if next != top { top = next }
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
