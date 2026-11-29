import Foundation

public enum DeckKind: Codable, Hashable, Sendable {
    case period(PeriodKey), biggestFirst, surprise(seed: UInt64), query(ItemQuery)
}

public struct DeckOptions: Codable, Hashable, Sendable {
    public var library = LibraryFilter.all
    public var videosOnly = false
    public var skipFavourites = true

    public init() {}
}

public struct MonthPeriod: Hashable, Sendable {
    public let key: PeriodKey
    public let tally: Tally
    public let isHeaviest: Bool
}

public struct YearPeriod: Hashable, Sendable {
    public let key: PeriodKey
    public let tally: Tally
    public let months: [MonthPeriod]
    public let isHeavy: Bool
}

/// Why a deck can hold fewer cards than the list or win that opened it.
public struct DeckOverview: Hashable, Sendable {
    /// Everything this deck covers that is not kept: favourites and items already on the delete list included.
    /// This is the number a Home row or a list shows.
    public let total: Tally
    /// Cards the deck will actually show with the options in force.
    public let left: Int
    /// Items left out only because favourites are skipped.
    public let favouritesSkipped: Int
    /// Items left out only because they are already on the delete list.
    public let alreadyListed: Int
}

public enum DeckBuilder {
    private static let heavyYearCount = 3

    /// Years newest first, each with its months newest first. Undated items have no period.
    public static func periods(
        items: [LibraryItem], decisions: DecisionStore, options: DeckOptions, calendar: Calendar, role: SharedRole?
    ) -> [YearPeriod] {
        let eligible = eligibleItems(items, decisions: decisions, options: options, role: role)
        let byYear = Dictionary(grouping: eligible.compactMap { entry(for: $0, calendar: calendar) }, by: \.year)
        let yearBytes: [(year: Int, bytes: Int64)] = byYear.map { year, entries in
            (year, entries.reduce(Int64(0)) { $0 + $1.item.primaryBytes })
        }
        let ranked = yearBytes.sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.year > $1.year }
        let heavy = Set(ranked.prefix(heavyYearCount).map(\.year))
        return byYear.keys.sorted(by: >).map { year in
            let entries = byYear[year] ?? []
            return YearPeriod(
                key: PeriodKey(year: year, month: nil), tally: tally(entries.map(\.item)),
                months: months(of: entries, year: year), isHeavy: heavy.contains(year)
            )
        }
    }

    /// `role` removes participant-shared items; `now` anchors date filters of `.query` decks.
    public static func cards(
        _ kind: DeckKind, options: DeckOptions, items: [LibraryItem], decisions: DecisionStore, calendar: Calendar,
        role: SharedRole?, now: Date
    ) -> [LibraryItem] {
        cards(kind, options: options, items: items, decisions: decisions, calendar: calendar, role: role, now: now,
              includeListed: false)
    }

    /// How many items the deck covers against how many it will show, and what accounts for the difference.
    public static func overview(
        _ kind: DeckKind, options: DeckOptions, items: [LibraryItem], decisions: DecisionStore, calendar: Calendar,
        role: SharedRole?, now: Date
    ) -> DeckOverview {
        func run(skipFavourites: Bool, includeListed: Bool) -> [LibraryItem] {
            var adjusted = options
            adjusted.skipFavourites = skipFavourites
            return cards(kind, options: adjusted, items: items, decisions: decisions, calendar: calendar, role: role,
                         now: now, includeListed: includeListed)
        }
        let left = run(skipFavourites: options.skipFavourites, includeListed: false).count
        let withFavourites = run(skipFavourites: false, includeListed: false).count
        let everything = run(skipFavourites: false, includeListed: true)
        return DeckOverview(
            total: tally(everything), left: left, favouritesSkipped: withFavourites - left,
            alreadyListed: everything.count - withFavourites)
    }

    private static func cards(
        _ kind: DeckKind, options: DeckOptions, items: [LibraryItem], decisions: DecisionStore, calendar: Calendar,
        role: SharedRole?, now: Date, includeListed: Bool
    ) -> [LibraryItem] {
        let eligible = eligibleItems(
            items, decisions: decisions, options: options, role: role, includeListed: includeListed)
        switch kind {
        case .biggestFirst:
            return eligible.sorted(by: biggestFirst)
        case .period(let key):
            return eligible.filter { contains(key, $0, calendar: calendar) }.sorted(by: biggestFirst)
        case .surprise(let seed):
            return shuffled(eligible.sorted { $0.id < $1.id }, seed: seed)
        case .query(let query):
            return query.apply(eligible, decisions: decisions, now: now, calendar: calendar).items
        }
    }

    // MARK: Eligibility

    private static func eligibleItems(
        _ items: [LibraryItem], decisions: DecisionStore, options: DeckOptions, role: SharedRole?,
        includeListed: Bool = false
    ) -> [LibraryItem] {
        items.filter { item in
            !item.isHidden && item.sizeKnown && isOpen(decisions.decision(for: item.id), includeListed: includeListed)
                && Counting.counts(item.scope, role: role)
                && !(options.skipFavourites && item.isFavorite)
                && !(options.videosOnly && item.kind != .video)
                && inLibrary(item, options.library)
        }
    }

    private static func isOpen(_ decision: Decision?, includeListed: Bool) -> Bool {
        switch decision {
        case nil: true
        case .onList?: includeListed
        case .kept?: false
        }
    }

    private static func inLibrary(_ item: LibraryItem, _ filter: LibraryFilter) -> Bool {
        switch filter {
        case .all: true
        case .personal: item.scope == .personal || item.scope == .unknown
        case .shared: item.scope == .sharedMine || item.scope == .sharedOthers
        }
    }

    // MARK: Periods

    private struct Dated { let item: LibraryItem; let year: Int; let month: Int }

    private static func entry(for item: LibraryItem, calendar: Calendar) -> Dated? {
        guard let created = item.created else { return nil }
        let parts = calendar.dateComponents([.year, .month], from: created)
        guard let year = parts.year, let month = parts.month else { return nil }
        return Dated(item: item, year: year, month: month)
    }

    private static func months(of entries: [Dated], year: Int) -> [MonthPeriod] {
        let byMonth = Dictionary(grouping: entries, by: \.month).mapValues { tally($0.map(\.item)) }
        let heaviest = byMonth.max { $0.value.bytes != $1.value.bytes ? $0.value.bytes < $1.value.bytes : $0.key < $1.key }?.key
        return byMonth.keys.sorted(by: >).map { month in
            MonthPeriod(
                key: PeriodKey(year: year, month: month), tally: byMonth[month] ?? .zero, isHeaviest: month == heaviest
            )
        }
    }

    private static func contains(_ key: PeriodKey, _ item: LibraryItem, calendar: Calendar) -> Bool {
        guard let dated = entry(for: item, calendar: calendar), dated.year == key.year else { return false }
        return key.month.map { $0 == dated.month } ?? true
    }

    private static func tally(_ items: [LibraryItem]) -> Tally {
        items.reduce(Tally.zero) { $0.adding($1) }
    }

    // MARK: Ordering

    private static func biggestFirst(_ a: LibraryItem, _ b: LibraryItem) -> Bool {
        a.primaryBytes != b.primaryBytes ? a.primaryBytes > b.primaryBytes : a.id < b.id
    }

    private static func shuffled(_ items: [LibraryItem], seed: UInt64) -> [LibraryItem] {
        var generator = SplitMix64(seed: seed)
        var result = items
        for index in result.indices.reversed().dropLast() {
            result.swapAt(index, Int(generator.next() % UInt64(index + 1)))
        }
        return result
    }
}

/// Small fixed algorithm so a seed gives the same order on every run and OS version.
struct SplitMix64: Sendable {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
