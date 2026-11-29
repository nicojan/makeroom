import Testing
import Foundation
@testable import MakeRoomCore

private let mb: Int64 = 1_000_000
private let options = DeckOptions()

private func cardIDs(_ kind: DeckKind, _ items: [LibraryItem], _ decisions: DecisionStore = .empty,
                     options: DeckOptions = DeckOptions()) -> [String] {
    DeckBuilder.cards(kind, options: options, items: items, decisions: decisions, calendar: edmonton).map(\.id)
}

@Test func test_periodsNewestFirstWithHeavyFlags() {
    let items = [
        item("a", bytes: 10 * mb, created: day(2021, 2, 1)),
        item("b", bytes: 40 * mb, created: day(2022, 5, 1)),
        item("c", bytes: 5 * mb, created: day(2022, 6, 1)),
        item("d", bytes: 30 * mb, created: day(2023, 1, 1)),
        item("e", bytes: 20 * mb, created: day(2024, 9, 1)),
        item("f", bytes: 99 * mb, created: nil),
    ]
    let years = DeckBuilder.periods(items: items, decisions: .empty, options: options, calendar: edmonton)
    #expect(years.map(\.key.year) == [2024, 2023, 2022, 2021])
    #expect(years.map(\.isHeavy) == [true, true, true, false])
    #expect(years[2].tally == Tally(count: 2, bytes: 45 * mb))
    #expect(years[2].months.map(\.key.month) == [6, 5])
    #expect(years[2].months.map(\.isHeaviest) == [false, true])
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
