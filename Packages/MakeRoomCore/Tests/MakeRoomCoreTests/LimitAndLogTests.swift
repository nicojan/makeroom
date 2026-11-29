import Testing
import Foundation
@testable import MakeRoomCore

private func ten() -> [LibraryItem] { (0..<10).map { item("i\($0)", bytes: Int64($0 + 1) * 100) } }

@Test func test_limitKeepsOnlyTheFirstNAfterSorting() {
    var query = ItemQuery()
    query.limit = 3
    let result = query.apply(ten(), decisions: .empty, now: queryNow, calendar: edmonton)
    #expect(result.items.map(\.id) == ["i9", "i8", "i7"])
    #expect(result.total == Tally(count: 3, bytes: 1000 + 900 + 800))
}

@Test func test_limitAppliesBeforeGrouping() {
    var query = ItemQuery()
    query.limit = 2
    query.grouping = .year(heaviestFirst: false)
    let result = query.apply(ten(), decisions: .empty, now: queryNow, calendar: edmonton)
    #expect(result.sections.flatMap(\.items).count == 2)
    #expect(result.total.count == 2)
}

@Test func test_limitLargerThanMatchesAndNilChangeNothing() {
    var query = ItemQuery()
    query.limit = 50
    #expect(query.apply(ten(), decisions: .empty, now: queryNow, calendar: edmonton).total.count == 10)
    query.limit = nil
    #expect(query.apply(ten(), decisions: .empty, now: queryNow, calendar: edmonton).total.count == 10)
}

@Test func test_limitDecodesTolerantlyAndRoundTrips() throws {
    #expect(try JSONDecoder().decode(ItemQuery.self, from: Data("{}".utf8)).limit == nil)
    #expect(try JSONDecoder().decode(ItemQuery.self, from: Data(#"{"limit":"x"}"#.utf8)).limit == nil)
    #expect(try JSONDecoder().decode(ItemQuery.self, from: Data(#"{"limit":-4}"#.utf8)).limit == nil)
    var query = ItemQuery()
    query.limit = 25
    let back = try JSONDecoder().decode(ItemQuery.self, from: JSONEncoder().encode(query))
    #expect(back == query)
    #expect(query.activeFilterCount == 0)
}

@Test func test_largestRowOpensAListWithTheSameTotal() {
    let items = (0..<150).map { item("p\($0)", bytes: Int64($0 + 1) * 1000) }
    let rows = BiggestWins.rows(items: items, decisions: .empty, role: nil, shortcuts: [], now: queryNow, calendar: edmonton)
    guard let row = rows.first(where: { if case .largest = $0.kind { true } else { false } }),
          case .show(let query) = row.action else { Issue.record("no largest row"); return }
    #expect(query.limit == 100)
    #expect(query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton).total == row.tally)
    #expect(row.tally.count == 100)
}

@Test func test_unexpiredIsTimeOnly() {
    let log = DeletionLog.empty
        .recording([item("old", bytes: 1)], at: queryNow.addingTimeInterval(-30 * 86_400))
        .recording([item("fresh", bytes: 2)], at: queryNow.addingTimeInterval(-86_400))
    #expect(log.unexpired(now: queryNow).entries.map(\.id) == ["fresh"])
    #expect(log.entries.count == 2)
}

@Test func test_biggestWinsStaysFastOn30000Items() {
    var items: [LibraryItem] = []
    items.reserveCapacity(30_000)
    for i in 0..<30_000 {
        let isVideo = i % 3 == 0
        let bytes: Int64 = Int64((i * 7919) % 900_000 + 1) * 1000
        let created: Date = queryNow.addingTimeInterval(-Double(i % 900) * 86_400)
        let duration: TimeInterval = isVideo ? Double(i % 1200) : 0
        let traits: MediaTraits = i % 50 == 0 ? .screenRecording : []
        items.append(item("x\(i)", kind: isVideo ? .video : .photo, bytes: bytes, created: created, duration: duration, traits: traits))
    }
    let clock = ContinuousClock()
    var rows: [WinRow] = []
    let elapsed = clock.measure {
        rows = BiggestWins.rows(items: items, decisions: .empty, role: nil, shortcuts: [], now: queryNow, calendar: edmonton)
    }
    print("BiggestWins.rows on 30000 items: \(elapsed)")
    #expect(!rows.isEmpty)
    #expect(elapsed < .milliseconds(500))
}

@Test func test_ownLibraryIsPersonalPlusUnknown() {
    let items = [item("a", bytes: 10), item("b", bytes: 20, scope: .unknown), item("c", bytes: 40, scope: .sharedMine)]
    let summary = Counting.summarize(items, role: nil)
    #expect(summary.own == Tally(count: 2, bytes: 30))
    #expect(summary.shared == Tally(count: 1, bytes: 40))
    let only = Counting.summarize([item("u", bytes: 5, scope: .unknown)], role: .participant)
    #expect(only.own == only.counted)
}

@Test func test_unexpiredExcludingPresentDropsItemsStillInTheLibrary() {
    let items = [item("a", bytes: 100), item("b", bytes: 200), item("c", bytes: 300)]
    let moved = queryNow.addingTimeInterval(-86_400)
    let log = DeletionLog.empty.recording(items, at: moved)
    let shown = log.unexpired(now: queryNow, excludingPresent: ["b"])
    #expect(shown.entries.map(\.id) == ["a", "c"])
    #expect(shown.tally(role: nil) == Tally(count: 2, bytes: 400))
    // Expired entries stay gone whatever is present.
    let late = queryNow.addingTimeInterval(31 * 86_400)
    #expect(log.unexpired(now: late, excludingPresent: []).entries.isEmpty)
}

@Test func test_applyIsFastOn30000Items() {
    var items: [LibraryItem] = []
    items.reserveCapacity(30_000)
    for index in 0..<30_000 {
        let bytes = Int64((index * 7_919) % 1_000_000) * 1_000
        let age = TimeInterval(index % 3_000) * 86_400
        let kind: MediaKind = index % 3 == 0 ? .video : .photo
        items.append(item("n\(index)", kind: kind, bytes: bytes, created: queryNow.addingTimeInterval(-age)))
    }
    var query = ItemQuery()
    query.grouping = .year(heaviestFirst: true)
    let clock = ContinuousClock()
    let elapsed = clock.measure {
        _ = query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton)
    }
    print("ItemQuery.apply on 30000 items (all items, grouped by year): \(elapsed)")
    #expect(elapsed < .seconds(2))
}

@Test func test_limitKeepsTheBiggestNWhateverTheOrderIs() {
    // Bigger items are older: i9 is the biggest and the oldest.
    let items = (0..<10).map { index in
        item("i\(index)", bytes: Int64(index + 1) * 100, created: queryNow.addingTimeInterval(-Double(index) * 86_400))
    }
    var query = ItemQuery()
    query.limit = 3
    let bySize = query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton)
    query.sort = .dateNewest
    let byDate = query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton)
    #expect(Set(byDate.items.map(\.id)) == Set(bySize.items.map(\.id)))
    #expect(Set(byDate.items.map(\.id)) == ["i9", "i8", "i7"])
    #expect(byDate.items.map(\.id) == ["i7", "i8", "i9"], "listed newest first")
    query.sort = .dateOldest
    #expect(query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton).items.map(\.id) == ["i9", "i8", "i7"])
    #expect(byDate.total == bySize.total)
}

@Test func test_limitAppliesAfterFilters() {
    var items = (0..<6).map { item("p\($0)", bytes: Int64($0 + 1) * 100) }
    items.append(item("v1", kind: .video, bytes: 50))
    items.append(item("v2", kind: .video, bytes: 40))
    var query = ItemQuery()
    query.show = .videos
    query.limit = 1
    query.sort = .sizeAsc
    #expect(query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton).items.map(\.id) == ["v1"])
}

@Test func test_limitNeverIncludesItemsWhoseSizeIsUnknown() {
    var items = (0..<5).map { item("k\($0)", bytes: Int64($0 + 1) * 100) }
    items.append(item("u1", bytes: 0, sizeKnown: false))
    items.append(item("u2", bytes: 0, sizeKnown: false))
    var query = ItemQuery()
    query.limit = 6
    let bySize = Set(query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton).items.map(\.id))
    query.sort = .dateNewest
    let byDate = Set(query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton).items.map(\.id))
    query.sort = .lengthDesc
    let byLength = Set(query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton).items.map(\.id))
    #expect(bySize == ["k0", "k1", "k2", "k3", "k4"])
    #expect(byDate == bySize)
    #expect(byLength == bySize)
    // Without a limit, a date order still lists unknown sizes.
    query.limit = nil
    query.sort = .dateNewest
    #expect(query.apply(items, decisions: .empty, now: queryNow, calendar: edmonton).items.count == 7)
}
