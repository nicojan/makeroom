import Foundation

public struct ItemQuery: Codable, Hashable, Sendable {
    public var library = LibraryFilter.all
    public var show = ShowFilter.everything
    public var date = DateFilter.anyTime
    public var minBytes: Int64 = 0
    public var minDuration: TimeInterval = 0
    public var addedBy = AddedBy.anyone
    public var favourites = FavouriteFilter.include
    public var stored = StoredFilter.anywhere
    public var status = StatusFilter.hideKept
    public var sort = SortOrder.sizeDesc
    public var grouping = Grouping.none
    /// Keep only the N biggest matching items (the "100 largest" list), then order them as `sort` says. nil means no limit.
    public var limit: Int?

    public init() {}

    /// Tolerant: a missing field, or a value this version no longer understands, falls back to its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        library = value(.library, library)
        show = value(.show, show)
        date = value(.date, date)
        minBytes = value(.minBytes, minBytes)
        minDuration = value(.minDuration, minDuration)
        addedBy = value(.addedBy, addedBy)
        favourites = value(.favourites, favourites)
        stored = value(.stored, stored)
        status = value(.status, status)
        sort = value(.sort, sort)
        grouping = value(.grouping, grouping)
        limit = (try? c.decodeIfPresent(Int.self, forKey: .limit)).flatMap { $0 }.flatMap { $0 > 0 ? $0 : nil }
    }

    /// Filters that differ from their default; library, sort and grouping are not counted.
    public var activeFilterCount: Int {
        [
            show != .everything, date != .anyTime, minBytes > 0, minDuration > 0,
            addedBy != .anyone, favourites != .include, stored != .anywhere, status != .hideKept,
        ].filter { $0 }.count
    }

    private var sortsBySize: Bool { sort == .sizeDesc || sort == .sizeAsc }

    public func matches(_ item: LibraryItem, decision: Decision?, now: Date, calendar: Calendar) -> Bool {
        guard !item.isHidden else { return false }
        // A limit ranks by size, so an item whose size is unknown cannot be one of the N biggest.
        if (sortsBySize || minBytes > 0 || limit != nil) && !item.sizeKnown { return false }
        return matchesLibrary(item) && matchesShow(item) && matchesDate(item, now: now, calendar: calendar)
            && item.primaryBytes >= minBytes && item.duration >= minDuration
            && matchesAddedBy(item) && matchesFavourite(item) && matchesStored(item)
            && matchesStatus(decision)
    }

    /// With a limit, the result is the N biggest matching items, shown in the chosen order (so "Biggest 100"
    /// stays the same 100 items whether they are listed by size, date or length).
    public func apply(_ items: [LibraryItem], decisions: DecisionStore, now: Date, calendar: Calendar) -> QueryResult {
        let matched = items.filter { matches($0, decision: decisions.decision(for: $0.id), now: now, calendar: calendar) }
        let kept = limit.map { Array(matched.sorted(by: Self.biggestFirst).prefix(max($0, 0))) } ?? matched
        return QueryResult(sections: sections(from: kept.sorted(by: ordering), calendar: calendar))
    }

    private static func biggestFirst(_ a: LibraryItem, _ b: LibraryItem) -> Bool {
        a.primaryBytes != b.primaryBytes ? a.primaryBytes > b.primaryBytes : a.id < b.id
    }

    // MARK: Filters

    private func matchesLibrary(_ item: LibraryItem) -> Bool {
        switch library {
        case .all: true
        // Unknown scope can never be shown as shared, so it stays in the personal list.
        case .personal: item.scope == .personal || item.scope == .unknown
        case .shared: item.scope == .sharedMine || item.scope == .sharedOthers
        }
    }

    private func matchesShow(_ item: LibraryItem) -> Bool {
        switch show {
        case .everything: true
        case .videos: item.kind == .video
        case .photos: item.kind == .photo
        case .livePhotos: item.kind == .photo && item.traits.contains(.livePhoto)
        case .screenRecordings: item.traits.contains(.screenRecording)
        case .screenshots: item.traits.contains(.screenshot)
        }
    }

    private func matchesDate(_ item: LibraryItem, now: Date, calendar: Calendar) -> Bool {
        if date == .anyTime { return true }
        guard let created = item.created else { return false }
        switch date {
        case .anyTime: return true
        case .lastDays(let days):
            return calendar.date(byAdding: .day, value: -days, to: now).map { created >= $0 } ?? false
        case .lastYear:
            return calendar.date(byAdding: .year, value: -1, to: now).map { created >= $0 } ?? false
        case .olderThanYears(let years):
            return calendar.date(byAdding: .year, value: -years, to: now).map { created < $0 } ?? false
        case .years(let from, let to):
            return (min(from, to)...max(from, to)).contains(calendar.component(.year, from: created))
        }
    }

    private func matchesAddedBy(_ item: LibraryItem) -> Bool {
        switch addedBy {
        case .anyone: true
        case .me: item.scope == .personal || item.scope == .sharedMine
        case .others: item.scope == .sharedOthers
        }
    }

    private func matchesFavourite(_ item: LibraryItem) -> Bool {
        switch favourites {
        case .include: true
        case .exclude: !item.isFavorite
        case .only: item.isFavorite
        }
    }

    private func matchesStored(_ item: LibraryItem) -> Bool {
        guard let isLocal = item.isLocal else { return stored == .anywhere }
        switch stored {
        case .anywhere: return true
        case .cloudOnly: return !isLocal
        case .onDevice: return isLocal
        }
    }

    private func matchesStatus(_ decision: Decision?) -> Bool {
        switch (status, decision) {
        case (.showKept, _): true
        case (.hideKept, .kept?): false
        case (.hideKept, _): true
        case (.keptOnly, .kept?): true
        case (.onListOnly, .onList?): true
        case (.keptOnly, _), (.onListOnly, _): false
        }
    }

    // MARK: Ordering and grouping

    private func ordering(_ a: LibraryItem, _ b: LibraryItem) -> Bool {
        switch sort {
        case .sizeDesc where a.primaryBytes != b.primaryBytes: return a.primaryBytes > b.primaryBytes
        case .sizeAsc where a.primaryBytes != b.primaryBytes: return a.primaryBytes < b.primaryBytes
        case .lengthDesc where a.duration != b.duration: return a.duration > b.duration
        case .dateNewest where a.created != b.created: return Self.dateFirst(a.created, b.created, newest: true)
        case .dateOldest where a.created != b.created: return Self.dateFirst(a.created, b.created, newest: false)
        default: return a.id < b.id
        }
    }

    /// Undated items always sort last.
    private static func dateFirst(_ a: Date?, _ b: Date?, newest: Bool) -> Bool {
        guard let a else { return false }
        guard let b else { return true }
        return newest ? a > b : a < b
    }

    private func sections(from sorted: [LibraryItem], calendar: Calendar) -> [ItemSection] {
        let heaviestFirst: Bool
        let monthly: Bool
        switch grouping {
        case .none: return [ItemSection(period: nil, items: sorted)]
        case .year(let heaviest): (heaviestFirst, monthly) = (heaviest, false)
        case .month(let heaviest): (heaviestFirst, monthly) = (heaviest, true)
        }
        let groups = Dictionary(grouping: sorted) { item -> PeriodKey? in
            guard let created = item.created else { return nil }
            let parts = calendar.dateComponents([.year, .month], from: created)
            return PeriodKey(year: parts.year ?? 0, month: monthly ? parts.month : nil)
        }
        let built = groups.map { ItemSection(period: $0.key, items: $0.value) }
        return built.sorted { a, b in
            if heaviestFirst, a.tally.bytes != b.tally.bytes { return a.tally.bytes > b.tally.bytes }
            guard let pa = a.period else { return false }
            guard let pb = b.period else { return true }
            return pa > pb
        }
    }
}
