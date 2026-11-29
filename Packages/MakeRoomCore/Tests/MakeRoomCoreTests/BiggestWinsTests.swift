import Testing
import Foundation
@testable import MakeRoomCore

private let mb: Int64 = 1_000_000

private func wins(_ items: [LibraryItem], _ decisions: DecisionStore = .empty, role: SharedRole? = nil,
                  shortcuts: [SavedShortcut] = []) -> [WinRow] {
    BiggestWins.rows(items: items, decisions: decisions, role: role, shortcuts: shortcuts, now: queryNow, calendar: edmonton)
}

/// The query a row carries must reproduce its tally (`largest` is the first `count` items of its list).
private func expectRowsMatchLists(_ rows: [WinRow], _ items: [LibraryItem], _ decisions: DecisionStore = .empty) {
    for row in rows {
        guard case .show(let query) = row.action else { continue }
        let result = run(query, items, decisions)
        if case .largest(let count) = row.kind {
            #expect(result.runningTotal(through: count - 1) == row.tally)
        } else {
            #expect(result.total == row.tally)
        }
    }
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
    #expect(kinds == [.largest(count: 10), .heaviestMonth(PeriodKey(year: 2026, month: 1))])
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
    expectRowsMatchLists(rows, items)
}

@Test func test_videosOverCountsScreenRecordingsLikeTheList() {
    let items = videos(4, bytes: 300 * mb)
        + [item("r", kind: .video, bytes: 300 * mb, duration: 20, traits: .screenRecording)]
    let row = wins(items).first { $0.kind == .videosOver(bytes: 200 * mb) }
    #expect(row?.tally.count == 5)
}

@Test func test_winsIgnoreKeptHiddenUnknownAndParticipantShared() {
    let items = (0..<12).map { item("p\($0)", bytes: 10 * mb) }
        + [item("shared", bytes: 900 * mb, scope: .sharedOthers), item("hid", bytes: 900 * mb, hidden: true),
           item("unk", bytes: 900 * mb, sizeKnown: false)]
    let decisions = DecisionStore.empty.settingKept(["p0"], at: queryNow).settingOnList(["p1"], at: queryNow)
    let largest = wins(items, decisions, role: .participant).first { if case .largest = $0.kind { true } else { false } }
    #expect(largest?.kind == .largest(count: 11))
    #expect(largest?.tally == Tally(count: 11, bytes: 110 * mb))
}

@Test func test_rowsMatchTheirListsIncludingOnListItemsAndParticipants() {
    let photos = (0..<12).map { item("p\($0)", bytes: 10 * mb) }
    let extras = [
        item("rec", kind: .video, bytes: 40 * mb, duration: 90, traits: .screenRecording),
        item("sh", kind: .video, bytes: 400 * mb, scope: .sharedOthers, duration: 700),
        item("unk", kind: .video, bytes: 350 * mb, scope: .unknown, duration: 700),
        item("unkPhoto", bytes: 70 * mb, scope: .unknown),
    ]
    let items: [LibraryItem] = videos(6, bytes: 300 * mb, duration: 700) + photos + extras
    let decisions = DecisionStore.empty.settingOnList(["v0", "p1"], at: queryNow).settingKept(["v1", "p2"], at: queryNow)
    var shortcutQuery = ItemQuery()
    shortcutQuery.status = .onListOnly
    let shortcut = SavedShortcut(name: "On list", query: shortcutQuery)
    let roles: [SharedRole?] = [nil, .organizer, .participant]
    for role in roles {
        let rows = wins(items, decisions, role: role, shortcuts: [shortcut])
        #expect(rows.contains { $0.kind == WinKind.videosOver(bytes: 200 * mb) })
        expectRowsMatchLists(rows, items, decisions)
    }
    let organizer = wins(items, decisions, role: .organizer, shortcuts: [shortcut])
    let over: WinKind = .videosOver(bytes: 200 * mb)
    #expect(organizer.first { $0.kind == over }?.tally.count == 7)
    #expect(organizer.last?.tally.count == 2)
}

@Test func test_participantRowsAreLimitedToPersonalLibrary() {
    let items = (0..<10).map { item("p\($0)", bytes: mb) } + [item("sm", bytes: 99 * mb, scope: .sharedMine)]
    var sharedOnly = ItemQuery()
    sharedOnly.library = .shared
    var anywhere = ItemQuery()
    anywhere.minBytes = 1
    let shared = SavedShortcut(name: "Shared", query: sharedOnly)
    let all = SavedShortcut(name: "All", query: anywhere)
    let rows = wins(items, role: .participant, shortcuts: [shared, all])
    #expect(!rows.contains { $0.kind == .shortcut(shared) })
    for row in rows {
        guard case .show(let query) = row.action else { continue }
        #expect(query.library == .personal)
    }
    #expect(rows.first { $0.kind == .shortcut(all) }?.tally == Tally(count: 10, bytes: 10 * mb))
    expectRowsMatchLists(rows, items)
    let organizer = wins(items, role: .organizer, shortcuts: [shared])
    #expect(organizer.last?.tally == Tally(count: 1, bytes: 99 * mb))
}

@Test func test_largestRowCapsAtOneHundred() {
    let items = (0..<120).map { item("p\($0)", bytes: Int64($0 + 1) * mb) }
    let row = wins(items).first { if case .largest = $0.kind { true } else { false } }
    #expect(row?.kind == .largest(count: 100))
    // Items 20...119 are the biggest hundred: sum of 21...120 MB.
    #expect(row?.tally == Tally(count: 100, bytes: (21...120).reduce(Int64(0)) { $0 + $1 } * mb))
    expectRowsMatchLists(wins(items), items)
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

@Test func test_rowsMatchListsWhenEveryItemHasUnknownScope() {
    let photos = (0..<12).map { item("p\($0)", bytes: Int64($0 + 1) * mb, scope: .unknown) }
    let vids = (0..<6).map { item("v\($0)", kind: .video, bytes: 300 * mb, scope: .unknown, duration: 700) }
    let items = photos + vids
    for role in [SharedRole.participant, .organizer] {
        let rows = wins(items, role: role)
        #expect(rows.contains { if case .largest = $0.kind { true } else { false } })
        #expect(rows.contains { $0.kind == WinKind.videosOver(bytes: 200 * mb) })
        #expect(rows.contains { $0.kind == WinKind.longVideos(minutes: 10) })
        expectRowsMatchLists(rows, items)
    }
}
