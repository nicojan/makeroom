import Testing
import Foundation
@testable import MakeRoomCore

let edmonton: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Edmonton")!
    return calendar
}()

func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    edmonton.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

/// 2026-11-28 12:00 Edmonton.
let queryNow = day(2026, 11, 28)

func run(_ query: ItemQuery, _ items: [LibraryItem], _ decisions: DecisionStore = .empty) -> QueryResult {
    query.apply(items, decisions: decisions, now: queryNow, calendar: edmonton)
}

func ids(_ result: QueryResult) -> [String] { result.items.map(\.id) }

@Test func test_sizeDescDefaultHidesKeptAndHidden() {
    let items = [
        item("a", bytes: 300), item("b", bytes: 100),
        item("c", bytes: 250, hidden: true), item("d", bytes: 200),
    ]
    let decisions = DecisionStore.empty.settingKept(["b"], at: queryNow)
    #expect(ids(run(ItemQuery(), items, decisions)) == ["a", "d"])
}

@Test func test_olderThanTwoYearsExcludesUndated() {
    let items = [
        item("old", bytes: 3, created: day(2024, 11, 27)),
        item("new", bytes: 2, created: day(2024, 11, 29)),
        item("none", bytes: 1, created: nil),
    ]
    var query = ItemQuery()
    query.date = .olderThanYears(2)
    #expect(ids(run(query, items)) == ["old"])
}

@Test func test_lastThirtyDays() {
    let items = [
        item("in", bytes: 4, created: day(2026, 11, 1)),
        item("edge", bytes: 3, created: day(2026, 10, 29)),
        item("out", bytes: 2, created: day(2026, 10, 28)),
        item("none", bytes: 1, created: nil),
    ]
    var query = ItemQuery()
    query.date = .lastDays(30)
    #expect(ids(run(query, items)) == ["in", "edge"])
}

@Test func test_lastYearAndYearsRange() {
    let items = [
        item("a", bytes: 4, created: day(2026, 1, 5)),
        item("b", bytes: 3, created: day(2025, 12, 1)),
        item("c", bytes: 2, created: day(2025, 11, 1)),
        item("d", bytes: 1, created: day(2023, 6, 1)),
    ]
    var query = ItemQuery()
    query.date = .lastYear
    #expect(ids(run(query, items)) == ["a", "b"])
    query.date = .years(from: 2023, to: 2025)
    #expect(ids(run(query, items)) == ["b", "c", "d"])
    query.date = .years(from: 2025, to: 2023)
    #expect(ids(run(query, items)) == ["b", "c", "d"])
}

@Test func test_addedByMeIsPersonalPlusSharedMine() {
    let items = [
        item("p", bytes: 4, scope: .personal), item("m", bytes: 3, scope: .sharedMine),
        item("o", bytes: 2, scope: .sharedOthers), item("u", bytes: 1, scope: .unknown),
    ]
    var query = ItemQuery()
    query.addedBy = .me
    #expect(ids(run(query, items)) == ["p", "m"])
    query.addedBy = .others
    #expect(ids(run(query, items)) == ["o"])
}

@Test func test_libraryFilter() {
    let items = [
        item("p", bytes: 4, scope: .personal), item("m", bytes: 3, scope: .sharedMine),
        item("o", bytes: 2, scope: .sharedOthers),
    ]
    var query = ItemQuery()
    query.library = .shared
    #expect(ids(run(query, items)) == ["m", "o"])
    query.library = .personal
    #expect(ids(run(query, items)) == ["p"])
}

@Test func test_personalLibraryKeepsUnknownScopeAndSharedExcludesIt() {
    let items = [
        item("p", bytes: 4, scope: .personal), item("u", bytes: 3, scope: .unknown),
        item("o", bytes: 2, scope: .sharedOthers),
    ]
    var query = ItemQuery()
    query.library = .personal
    #expect(ids(run(query, items)) == ["p", "u"])
    query.library = .shared
    #expect(ids(run(query, items)) == ["o"])
}

@Test func test_showFilters() {
    let items = [
        item("photo", bytes: 10), item("raw", bytes: 9, traits: .highQuality),
        item("live", bytes: 8, traits: .livePhoto), item("shot", bytes: 7, traits: .screenshot),
        item("video", kind: .video, bytes: 6),
        item("rec", kind: .video, bytes: 5, traits: .screenRecording),
        item("audio", kind: .audio, bytes: 4),
    ]
    var query = ItemQuery()
    func shown(_ show: ShowFilter) -> [String] { query.show = show; return ids(run(query, items)) }
    #expect(shown(.everything).count == 7)
    #expect(shown(.photos) == ["photo", "raw", "live", "shot"])
    #expect(shown(.livePhotos) == ["live"])
    #expect(shown(.screenshots) == ["shot"])
    #expect(shown(.videos) == ["video", "rec"])
    #expect(shown(.screenRecordings) == ["rec"])
}

@Test func test_favouritesAndStoredFilters() {
    let items = [
        item("fav", bytes: 4, favorite: true, local: false),
        item("plain", bytes: 3, local: true),
        item("unknownLocal", bytes: 2, local: nil),
    ]
    var query = ItemQuery()
    query.favourites = .only
    #expect(ids(run(query, items)) == ["fav"])
    query.favourites = .exclude
    #expect(ids(run(query, items)) == ["plain", "unknownLocal"])
    query.favourites = .include
    query.stored = .cloudOnly
    #expect(ids(run(query, items)) == ["fav"])
    query.stored = .onDevice
    #expect(ids(run(query, items)) == ["plain"])
}

@Test func test_onListOnlyStatus() {
    let items = [item("a", bytes: 3), item("b", bytes: 2), item("c", bytes: 1)]
    let decisions = DecisionStore.empty.settingOnList(["a"], at: queryNow).settingKept(["b"], at: queryNow)
    var query = ItemQuery()
    query.status = .onListOnly
    #expect(ids(run(query, items, decisions)) == ["a"])
    query.status = .keptOnly
    #expect(ids(run(query, items, decisions)) == ["b"])
    query.status = .showKept
    #expect(ids(run(query, items, decisions)) == ["a", "b", "c"])
    query.status = .hideKept
    #expect(ids(run(query, items, decisions)) == ["a", "c"])
}

@Test func test_minBytesAndMinDuration() {
    let items = [
        item("big", kind: .video, bytes: 500, duration: 700),
        item("mid", kind: .video, bytes: 100, duration: 120),
    ]
    var query = ItemQuery()
    query.minBytes = 200
    #expect(ids(run(query, items)) == ["big"])
    query.minBytes = 0
    query.minDuration = 600
    #expect(ids(run(query, items)) == ["big"])
}

@Test func test_unknownSizeExcludedFromSizeSortsAndMinBytes() {
    let items = [item("known", bytes: 100), item("unknown", bytes: 0, sizeKnown: false)]
    var query = ItemQuery()
    query.sort = .sizeDesc
    #expect(ids(run(query, items)) == ["known"])
    query.sort = .sizeAsc
    #expect(ids(run(query, items)) == ["known"])
    query.sort = .dateNewest
    query.minBytes = 1
    #expect(ids(run(query, items)) == ["known"])
}

@Test func test_unknownSizeIncludedInDateAndLengthSorts() {
    let items = [
        item("known", bytes: 100, created: day(2026, 1, 1), duration: 5),
        item("unknown", bytes: 0, created: day(2026, 2, 1), duration: 9, sizeKnown: false),
    ]
    var query = ItemQuery()
    query.sort = .dateNewest
    #expect(ids(run(query, items)) == ["unknown", "known"])
    query.sort = .dateOldest
    #expect(ids(run(query, items)) == ["known", "unknown"])
    query.sort = .lengthDesc
    #expect(ids(run(query, items)) == ["unknown", "known"])
}

@Test func test_sortOrdersAndTiesBreakByID() {
    let items = [
        item("b", bytes: 10, created: day(2026, 1, 1)), item("a", bytes: 10, created: day(2026, 1, 1)),
        item("c", bytes: 5, created: day(2026, 3, 1)), item("u", bytes: 20, created: nil),
    ]
    var query = ItemQuery()
    #expect(ids(run(query, items)) == ["u", "a", "b", "c"])
    query.sort = .sizeAsc
    #expect(ids(run(query, items)) == ["c", "a", "b", "u"])
    query.sort = .dateNewest
    #expect(ids(run(query, items)) == ["c", "a", "b", "u"])
    query.sort = .dateOldest
    #expect(ids(run(query, items)) == ["a", "b", "c", "u"])
}

@Test func test_groupByYearHeaviestFirstKeepsSizeOrderInside() {
    let items = [
        item("a2", bytes: 90, created: day(2024, 6, 1)), item("a1", bytes: 100, created: day(2024, 3, 1)),
        item("b1", bytes: 500, created: day(2025, 5, 1)),
        item("c2", bytes: 40, created: day(2026, 2, 1)), item("c1", bytes: 50, created: day(2026, 4, 1)),
    ]
    var query = ItemQuery()
    query.grouping = .year(heaviestFirst: true)
    let result = run(query, items)
    #expect(result.sections.map(\.period) == [PeriodKey(year: 2025, month: nil), PeriodKey(year: 2024, month: nil), PeriodKey(year: 2026, month: nil)])
    #expect(result.sections[1].items.map(\.id) == ["a1", "a2"])
    #expect(result.sections[1].tally == Tally(count: 2, bytes: 190))
    #expect(result.total == Tally(count: 5, bytes: 780))
}

@Test func test_groupByMonthNewestFirstPutsUndatedLast() {
    let items = [
        item("x", bytes: 1, created: day(2026, 1, 10)), item("y", bytes: 2, created: day(2026, 3, 10)),
        item("z", bytes: 3, created: nil), item("w", bytes: 4, created: day(2025, 12, 10)),
    ]
    var query = ItemQuery()
    query.grouping = .month(heaviestFirst: false)
    let result = run(query, items)
    #expect(result.sections.map(\.period) == [
        PeriodKey(year: 2026, month: 3), PeriodKey(year: 2026, month: 1), PeriodKey(year: 2025, month: 12), nil,
    ])
}

@Test func test_runningTotalMatchesPrefix() {
    let items = (1...5).map { item("i\($0)", bytes: Int64(600 - $0 * 100)) }
    let result = run(ItemQuery(), items)
    #expect(ids(result) == ["i1", "i2", "i3", "i4", "i5"])
    #expect(result.runningTotal(through: 2) == Tally(count: 3, bytes: 500 + 400 + 300))
    #expect(result.runningTotal(through: 99) == result.total)
    #expect(result.runningTotal(through: -1) == .zero)
}

@Test func test_activeFilterCount() {
    var query = ItemQuery()
    #expect(query.activeFilterCount == 0)
    query.library = .shared; query.sort = .dateOldest; query.grouping = .year(heaviestFirst: false)
    #expect(query.activeFilterCount == 0)
    query.minBytes = 1_000_000
    query.favourites = .exclude
    #expect(query.activeFilterCount == 2)
}
