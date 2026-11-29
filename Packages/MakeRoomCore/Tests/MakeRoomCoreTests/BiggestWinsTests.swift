import Testing
import Foundation
@testable import MakeRoomCore

private let mb: Int64 = 1_000_000

private func wins(_ items: [LibraryItem], _ decisions: DecisionStore = .empty, role: SharedRole? = nil,
                  shortcuts: [SavedShortcut] = []) -> [WinRow] {
    BiggestWins.rows(items: items, decisions: decisions, role: role, shortcuts: shortcuts, now: queryNow, calendar: edmonton)
}

private func videos(_ count: Int, bytes: Int64, duration: TimeInterval = 30, prefix: String = "v") -> [LibraryItem] {
    (0..<count).map { item("\(prefix)\($0)", kind: .video, bytes: bytes, duration: duration) }
}

@Test func test_videosOverThresholdScalesDown() {
    let items = videos(6, bytes: 300 * mb)
    let row = wins(items).first { $0.kind == .videosOver(bytes: 200 * mb) }
    #expect(row?.tally == Tally(count: 6, bytes: 1_800 * mb))
    guard case .show(let query)? = row?.action else {
        Issue.record("expected a show action")
        return
    }
    #expect(run(query, items).total == row?.tally)
    #expect(!wins(items).contains { $0.kind == .videosOver(bytes: 500 * mb) })
}

@Test func test_rowsWithNoItemsAreOmitted() {
    #expect(wins([]).isEmpty)
    let photos = (0..<10).map { item("p\($0)", bytes: 5 * mb) }
    let kinds = wins(photos).map(\.kind)
    #expect(kinds == [.largest(count: 100), .heaviestMonth(PeriodKey(year: 2026, month: 1))])
    #expect(wins(Array(photos.prefix(9))).map(\.kind) == [.heaviestMonth(PeriodKey(year: 2026, month: 1))])
}

@Test func test_longVideosAndScreenRecordings() {
    let long = videos(3, bytes: mb, duration: 400, prefix: "l")
    let recs = [item("r", kind: .video, bytes: 9 * mb, duration: 400, traits: .screenRecording)]
    let items = long + recs
    let rows = wins(items)
    let longRow = rows.first { $0.kind == .longVideos(minutes: 5) }
    #expect(longRow?.tally == Tally(count: 4, bytes: 12 * mb))
    #expect(!rows.contains { $0.kind == .longVideos(minutes: 10) })
    #expect(rows.contains { $0.kind == .screenRecordings && $0.tally == Tally(count: 1, bytes: 9 * mb) })
    for row in rows {
        guard case .show(let query) = row.action, row.kind != .largest(count: 100) else { continue }
        #expect(run(query, items).total == row.tally)
    }
}

@Test func test_videosOverCountsScreenRecordingsLikeTheList() {
    let items = videos(4, bytes: 300 * mb)
        + [item("r", kind: .video, bytes: 300 * mb, duration: 20, traits: .screenRecording)]
    let row = wins(items).first { $0.kind == .videosOver(bytes: 200 * mb) }
    #expect(row?.tally.count == 5)
}

@Test func test_winsIgnoreDecidedAndParticipantShared() {
    let items = (0..<12).map { item("p\($0)", bytes: 10 * mb) }
        + [item("shared", bytes: 900 * mb, scope: .sharedOthers), item("hid", bytes: 900 * mb, hidden: true),
           item("unk", bytes: 900 * mb, sizeKnown: false)]
    let decisions = DecisionStore.empty.settingKept(["p0"], at: queryNow).settingOnList(["p1"], at: queryNow)
    let largest = wins(items, decisions, role: .participant).first { $0.kind == .largest(count: 100) }
    #expect(largest?.tally == Tally(count: 10, bytes: 100 * mb))
}

@Test func test_heaviestMonthActsAsOneByOne() {
    let items = (0..<10).map { item("a\($0)", bytes: mb, created: day(2025, 3, 5)) }
        + [item("b", bytes: 50 * mb, created: day(2025, 7, 1))]
    let row = wins(items).first { if case .heaviestMonth = $0.kind { true } else { false } }
    let key = PeriodKey(year: 2025, month: 7)
    #expect(row?.kind == .heaviestMonth(key))
    #expect(row?.action == .oneByOne(.period(key)))
}

@Test func test_shortcutRowsComeLastWithLiveTally() {
    var query = ItemQuery()
    query.show = .photos
    query.minBytes = 5 * mb
    let shortcut = SavedShortcut(name: "Big photos", query: query)
    let empty = SavedShortcut(name: "None", query: { var q = ItemQuery(); q.minBytes = 10_000 * mb; return q }())
    let items = (0..<3).map { item("p\($0)", bytes: 6 * mb) }
    let rows = wins(items, shortcuts: [shortcut, empty])
    #expect(rows.last?.kind == .shortcut(shortcut))
    #expect(rows.last?.tally == Tally(count: 3, bytes: 18 * mb))
    #expect(!rows.contains { $0.kind == .shortcut(empty) })
}
