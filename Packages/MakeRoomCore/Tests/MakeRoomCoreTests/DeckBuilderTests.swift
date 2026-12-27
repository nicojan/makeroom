import Testing
import Foundation
@testable import MakeRoomCore

private let mb: Int64 = 1_000_000
private let options = DeckOptions()

private func cardIDs(_ kind: DeckKind, _ items: [LibraryItem], _ decisions: DecisionStore = .empty,
                     options: DeckOptions = DeckOptions(), role: SharedRole? = nil) -> [String] {
    DeckBuilder.cards(kind, options: options, items: items, decisions: decisions, calendar: edmonton, role: role, now: queryNow)
        .map(\.id)
}

@Test func test_periodsNewestFirstWithTheHeaviestMarked() {
    let items = [
        item("a", bytes: 10 * mb, created: day(2021, 2, 1)),
        item("b", bytes: 40 * mb, created: day(2022, 5, 1)),
        item("c", bytes: 5 * mb, created: day(2022, 6, 1)),
        item("d", bytes: 30 * mb, created: day(2023, 1, 1)),
        item("e", bytes: 20 * mb, created: day(2024, 9, 1)),
        item("f", bytes: 99 * mb, created: nil),
    ]
    let years = DeckBuilder.periods(items: items, decisions: .empty, options: options, calendar: edmonton, role: nil)
    #expect(years.map(\.key.year) == [2024, 2023, 2022, 2021])
    #expect(years.map(\.isHeaviest) == [false, false, true, false], "only the biggest year: a mark on most years says nothing")
    #expect(years[2].tally == Tally(count: 2, bytes: 45 * mb))
    #expect(years[2].months.map(\.key.month) == [6, 5])
    let one = DeckBuilder.periods(items: [items[1], items[2]], decisions: .empty, options: options, calendar: edmonton, role: nil)
    #expect(one.map(\.isHeaviest) == [false], "the only year has nothing to be compared with")
}

@Test func test_biggestFirstSkipsDecidedAndFavourites() {
    let items = [
        item("a", bytes: 5), item("b", bytes: 50), item("c", bytes: 40, favorite: true),
        item("d", bytes: 30), item("h", bytes: 90, hidden: true), item("u", bytes: 80, sizeKnown: false),
        item("s", bytes: 70, scope: .sharedOthers),
    ]
    let decisions = DecisionStore.empty.settingKept(["d"], at: queryNow)
    #expect(cardIDs(.biggestFirst, items, decisions) == ["s", "b", "a"])
    var keep = DeckOptions()
    keep.skipFavourites = false
    #expect(cardIDs(.biggestFirst, items, decisions, options: keep) == ["s", "b", "c", "a"])
}

@Test func test_optionsFilterLibraryAndVideos() {
    let items = [
        item("p", bytes: 5), item("v", kind: .video, bytes: 4, duration: 3),
        item("s", kind: .video, bytes: 3, scope: .sharedMine),
    ]
    var opts = DeckOptions()
    opts.videosOnly = true
    #expect(cardIDs(.biggestFirst, items, options: opts) == ["v", "s"])
    opts.library = .personal
    #expect(cardIDs(.biggestFirst, items, options: opts) == ["v"])
}

@Test func test_periodDeckCoversYearOrMonth() {
    let items = [
        item("a", bytes: 1, created: day(2022, 5, 1)), item("b", bytes: 2, created: day(2022, 6, 1)),
        item("c", bytes: 3, created: day(2023, 5, 1)),
    ]
    #expect(cardIDs(.period(PeriodKey(year: 2022, month: nil)), items) == ["b", "a"])
    #expect(cardIDs(.period(PeriodKey(year: 2022, month: 5)), items) == ["a"])
}

@Test func test_surpriseIsDeterministicPerSeed() {
    let items = (0..<30).map { item("i\($0)", bytes: Int64($0 + 1)) }
    let first = cardIDs(.surprise(seed: 7), items)
    #expect(first == cardIDs(.surprise(seed: 7), items))
    #expect(first != cardIDs(.surprise(seed: 8), items))
    #expect(Set(first) == Set(items.map(\.id)))
    #expect(first != cardIDs(.biggestFirst, items))
}

@Test func test_queryDeckKeepsQueryOrderAndExclusions() {
    var query = ItemQuery()
    query.sort = .dateNewest
    let items = [
        item("a", bytes: 1, created: day(2020, 1, 1)), item("b", bytes: 1, created: day(2024, 1, 1)),
        item("c", bytes: 1, created: day(2022, 1, 1)),
    ]
    let decisions = DecisionStore.empty.settingOnList(["c"], at: queryNow)
    #expect(cardIDs(.query(query), items, decisions) == ["b", "a"])
}

@Test func test_participantDecksAndPeriodsExcludeSharedItems() {
    let items = [
        item("mine", bytes: 5, created: day(2022, 5, 1)),
        item("theirs", bytes: 50, scope: .sharedOthers, created: day(2022, 5, 1)),
        item("mineShared", bytes: 40, scope: .sharedMine, created: day(2021, 5, 1)),
    ]
    for kind in [DeckKind.biggestFirst, .surprise(seed: 1), .period(PeriodKey(year: 2022, month: nil)), .query(ItemQuery())] {
        #expect(!cardIDs(kind, items, role: .participant).isEmpty)
        #expect(!cardIDs(kind, items, role: .participant).contains("theirs"))
        #expect(!cardIDs(kind, items, role: .participant).contains("mineShared"))
    }
    let years = DeckBuilder.periods(items: items, decisions: .empty, options: options, calendar: edmonton, role: .participant)
    #expect(years.map(\.key.year) == [2022])
    #expect(years.first?.tally == Tally(count: 1, bytes: 5))
    #expect(cardIDs(.biggestFirst, items, role: .organizer).count == 3)
}

@Test func test_splitMix64MatchesPublishedReference() {
    var generator = SplitMix64(seed: 0)
    #expect(generator.next() == 0xE220_A839_7B1D_CDAF)
    #expect(generator.next() == 0x6E78_9E6A_A1B9_65F4)
    #expect(generator.next() == 0x06C4_5D18_8009_454F)
}

@Test func test_surpriseShuffleIsPinned() {
    let items = (0..<5).map { item("i\($0)", bytes: Int64($0 + 1)) }
    #expect(cardIDs(.surprise(seed: 42), items) == ["i1", "i2", "i0", "i4", "i3"])
}

// MARK: Overview: why a deck can be smaller than the list that opened it

private func overview(_ kind: DeckKind, _ items: [LibraryItem], _ decisions: DecisionStore = .empty,
                      options: DeckOptions = DeckOptions()) -> DeckOverview {
    DeckBuilder.overview(kind, options: options, items: items, decisions: decisions, calendar: edmonton, role: nil, now: queryNow)
}

@Test func test_overviewCountsFavouritesAndListedItemsAsHereButNotLeft() {
    let key = PeriodKey(year: 2026, month: 1)
    let items = [
        item("a", bytes: 10 * mb), item("b", bytes: 20 * mb, favorite: true), item("c", bytes: 30 * mb),
        item("k", bytes: 40 * mb), item("other", bytes: 50 * mb, created: day(2021, 3, 1)),
    ]
    let decisions = DecisionStore.empty.settingOnList(["c"], at: queryNow).settingKept(["k"], at: queryNow)
    let result = overview(.period(key), items, decisions)
    #expect(result.total == Tally(count: 3, bytes: 60 * mb), "kept items are out, favourites and listed items are in")
    #expect(result.left == 1)
    #expect(result.favouritesSkipped == 1)
    #expect(result.alreadyListed == 1)
}

@Test func test_overviewWithFavouritesIncludedHasNothingSkipped() {
    var opts = DeckOptions()
    opts.skipFavourites = false
    let result = overview(.biggestFirst, [item("a", bytes: 1), item("b", bytes: 2, favorite: true)], options: opts)
    #expect(result.left == 2)
    #expect(result.favouritesSkipped == 0)
}

@Test func test_favouritesOnlyQueryDeckIsEmptyWhileSkippingFavouritesAndOverviewSaysWhy() {
    var query = ItemQuery()
    query.favourites = .only
    let items = [item("a", bytes: 5, favorite: true), item("b", bytes: 6, favorite: true), item("c", bytes: 7)]
    #expect(cardIDs(.query(query), items).isEmpty)
    let result = overview(.query(query), items)
    #expect(result.left == 0)
    #expect(result.total.count == 2)
    #expect(result.favouritesSkipped == 2)
}
