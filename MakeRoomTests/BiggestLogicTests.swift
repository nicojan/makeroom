import MakeRoomCore
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

private func make(
    _ id: String, bytes: Int64 = 1_000_000, kind: MediaKind = .photo, traits: MediaTraits = [],
    duration: TimeInterval = 0, scope: LibraryScope = .personal, known: Bool = true,
    favourite: Bool = false, edited: Bool = false, local: Bool? = true, members: [String]? = nil,
    created: Date = Date(timeIntervalSince1970: 1_700_000_000)
) -> LibraryItem {
    LibraryItem(id: id, memberIDs: members ?? [id], kind: kind, traits: traits, isFavorite: favourite, hasEdits: edited,
                isHidden: false, created: created, duration: duration,
                pixelWidth: 4, pixelHeight: 3, primaryBytes: known ? bytes : 0, allResourcesBytes: bytes,
                sizeKnown: known, scope: scope, isLocal: local)
}

final class BiggestLogicTests: XCTestCase {
    // MARK: Empty list during the first scan (Ruling 55)

    func test_anEmptyListBeforeTheFirstScanFinishesIsStillLooking() {
        XCTAssertEqual(BiggestContent.kind(snapshotEmpty: true, hasFullItemSet: false), .stillLooking,
                       "a first batch of only someone else's items must not say nothing matches")
        XCTAssertEqual(BiggestContent.kind(snapshotEmpty: true, hasFullItemSet: true), .nothingMatches)
        XCTAssertEqual(BiggestContent.kind(snapshotEmpty: false, hasFullItemSet: false), .list)
        XCTAssertEqual(BiggestContent.kind(snapshotEmpty: false, hasFullItemSet: true), .list)
    }

    // MARK: Defaults and match line

    func test_libraryDefaultFollowsRole() {
        XCTAssertEqual(BiggestDefaults.library(role: .participant, hasSharedLibrary: true, preference: nil), .personal)
        XCTAssertEqual(BiggestDefaults.library(role: .organizer, hasSharedLibrary: true, preference: nil), .all)
        XCTAssertEqual(BiggestDefaults.library(role: nil, hasSharedLibrary: true, preference: nil), .all)
        XCTAssertEqual(BiggestDefaults.library(role: .participant, hasSharedLibrary: false, preference: nil), .all)
        XCTAssertEqual(BiggestDefaults.library(role: .organizer, hasSharedLibrary: true, preference: .shared), .shared)
    }

    func test_matchLineShowsCountSizeAndUnknowns() {
        XCTAssertEqual(MatchLine.text(count: 38, bytes: 74_000_000_000, unknownSize: 0), "38 items · 74.0\u{00A0}GB")
        XCTAssertEqual(MatchLine.text(count: 1, bytes: 5_000_000, unknownSize: 0), "1 item · 5.0\u{00A0}MB")
        XCTAssertEqual(MatchLine.text(count: 38, bytes: 74_000_000_000, unknownSize: 4), "38 items · 74.0\u{00A0}GB (4 sizes unknown)")
    }

    func test_matchLineDropsTheSizeWhenEveryOneIsUnknown() {
        XCTAssertEqual(MatchLine.text(count: 61, bytes: 0, unknownSize: 61), "61 items · size unknown")
        XCTAssertEqual(MatchLine.text(count: 1, bytes: 0, unknownSize: 1), "1 item · size unknown")
    }

    func test_deleteBarNeverShowsAZeroSizeWhenNoSizeIsKnown() {
        XCTAssertEqual(MatchLine.deleteBar(count: 2, bytes: 0, unknownSize: 2), "Delete list: 2 items · size unknown")
        XCTAssertEqual(MatchLine.deleteBar(count: 3, bytes: 4_000_000, unknownSize: 1), "Delete list: 3 items · 4.0\u{00A0}MB")
    }

    func test_deleteListHeaderGetsTheRealUnknownCount() {
        let listed = [make("a", bytes: 300), make("b", known: false), make("c", known: false)]
        XCTAssertEqual(DeleteListHeader.unknownSizes(in: listed), 2)
        let tally = Tally(count: 3, bytes: 300)
        XCTAssertEqual(DeleteListHeader.text(listed: listed, tally: tally),
                       MatchLine.text(count: 3, bytes: 300, unknownSize: 2))
        let allUnknown = [make("x", known: false), make("y", known: false)]
        XCTAssertEqual(DeleteListHeader.text(listed: allUnknown, tally: Tally(count: 2, bytes: 0)), "2 items · size unknown")
    }

    func test_snapshotCountsUnknownSizesOnlyWhenTheyAreListed() {
        let items = [make("a", bytes: 300), make("b", known: false), make("c", bytes: 100)]
        var bySize = ItemQuery()
        bySize.sort = .sizeDesc
        let sized = BiggestSnapshot.compute(query: bySize, items: items, decisions: .empty, now: .now, calendar: .current)
        XCTAssertEqual(sized.unknownSizeCount, 0, "sorting by size leaves unknown sizes out")
        var byDate = ItemQuery()
        byDate.sort = .dateNewest
        let dated = BiggestSnapshot.compute(query: byDate, items: items, decisions: .empty, now: .now, calendar: .current)
        XCTAssertEqual(dated.unknownSizeCount, 1)
        XCTAssertEqual(dated.result.items.count, 3)
        XCTAssertEqual(dated.indexByID.count, 3)
    }

    // MARK: Row words

    func test_rowDescriptions() {
        XCTAssertEqual(RowText.description(make("v", kind: .video, duration: 724)), "Video · 12 min")
        XCTAssertEqual(RowText.description(make("v", kind: .video, duration: 42)), "Video · 42 sec")
        XCTAssertEqual(RowText.description(make("r", kind: .video, traits: .screenRecording, duration: 1300)), "Screen recording · 22 min")
        XCTAssertEqual(RowText.description(make("l", traits: .livePhoto)), "Live Photo")
        XCTAssertEqual(RowText.description(make("h", traits: .highQuality)), "Photo (high quality)")
        XCTAssertEqual(RowText.description(make("s", traits: .screenshot)), "Screenshot")
        XCTAssertEqual(RowText.description(make("p")), "Photo")
        XCTAssertEqual(RowText.description(make("b", members: ["b", "b2", "b3"])), "Burst of 3 photos")
    }

    func test_unknownSizeSaysSoInWords() {
        XCTAssertEqual(RowText.size(make("u", known: false)), "Size unknown")
        XCTAssertEqual(RowText.size(make("k", bytes: 4_210_000_000)), "4.2\u{00A0}GB")
    }

    func test_dateLineNamesTheLibraryOnlyWhenItIsNotTheirOwn() {
        XCTAssertFalse(RowText.dateLine(make("p"), contributorsKnown: true).contains("Shared"))
        XCTAssertTrue(RowText.dateLine(make("m", scope: .sharedMine), contributorsKnown: true).hasSuffix("Shared Library"))
        XCTAssertTrue(RowText.dateLine(make("o", scope: .sharedOthers), contributorsKnown: true).hasSuffix("added by someone else"))
        XCTAssertTrue(RowText.dateLine(make("o", scope: .sharedOthers), contributorsKnown: false).hasSuffix("Shared Library"),
                      "never claim who added it when that is not known")
    }

    func test_badgesAllCarryWords() {
        let all = RowText.badges(make("x", favourite: true, edited: true, local: false))
        XCTAssertEqual(all.map(\.label), ["Not on this iPhone", "Favourite", "Edited"])
        XCTAssertTrue(RowText.badges(make("y")).isEmpty)
        let spoken = RowText.spoken(make("z", kind: .video, duration: 600, favourite: true), contributorsKnown: true)
        XCTAssertTrue(spoken.hasPrefix("1.0\u{00A0}MB. Video · 10 min."), spoken)
        XCTAssertTrue(spoken.hasSuffix("Favourite"), spoken)
    }

    // MARK: Chips

    func test_chipsListOnlyWhatDiffersFromDefault() {
        XCTAssertTrue(FilterChips.make(ItemQuery()).isEmpty)
        var query = ItemQuery()
        query.show = .videos
        query.minBytes = 100_000_000
        query.limit = 100
        XCTAssertEqual(FilterChips.make(query).map(\.label), ["Biggest 100", "Videos", "Over 100 MB"])
    }

    func test_removingOneChipTouchesOnlyThatChoice() {
        var query = ItemQuery()
        query.show = .videos
        query.date = .lastYear
        query.library = .personal
        query.sort = .dateNewest
        let without = FilterChips.removing(.show, from: query)
        XCTAssertEqual(without.show, .everything)
        XCTAssertEqual(without.date, .lastYear)
        XCTAssertEqual(without.library, .personal)
        XCTAssertEqual(without.sort, .dateNewest)
    }

    func test_clearAllKeepsLibraryOrderAndGroupingButResetDoesNotKeepOrder() {
        var query = ItemQuery()
        query.show = .photos
        query.limit = 5
        query.status = .showKept
        query.library = .shared
        query.sort = .sizeAsc
        query.grouping = .year(heaviestFirst: true)
        let cleared = FilterChips.clearingAll(query)
        XCTAssertTrue(FilterChips.make(cleared).isEmpty)
        XCTAssertEqual(cleared.activeFilterCount, 0)
        XCTAssertEqual([cleared.library, query.library], [.shared, .shared])
        XCTAssertEqual(cleared.sort, .sizeAsc)
        XCTAssertEqual(cleared.grouping, .year(heaviestFirst: true))
        let reset = FilterChips.resettingChoices(query)
        XCTAssertEqual(reset.sort, .sizeDesc)
        XCTAssertEqual(reset.grouping, .none)
        XCTAssertEqual(reset.library, .shared)
    }

    func test_everyActiveFilterHasAChip() {
        var query = ItemQuery()
        query.show = .livePhotos
        query.date = .olderThanYears(2)
        query.minBytes = 10_000_000
        query.minDuration = 300
        query.addedBy = .others
        query.favourites = .only
        query.stored = .cloudOnly
        query.status = .onListOnly
        XCTAssertEqual(FilterChips.make(query).count, query.activeFilterCount)
        XCTAssertEqual(Set(FilterChips.make(query).map(\.kind)).count, 8)
    }

    // MARK: Saving

    func test_saveNeedsSomethingToSaveAndSuggestsAName() {
        XCTAssertFalse(ShortcutNaming.canSave(ItemQuery()))
        var library = ItemQuery()
        library.library = .personal
        XCTAssertFalse(ShortcutNaming.canSave(library), "a library choice alone is not a list worth saving")
        var query = ItemQuery()
        query.show = .videos
        query.minBytes = 1_000_000_000
        XCTAssertTrue(ShortcutNaming.canSave(query))
        XCTAssertEqual(ShortcutNaming.suggestedName(for: query), "Videos and Over 1 GB")
        XCTAssertEqual(ShortcutNaming.suggestedName(for: ItemQuery()), "My biggest items")
    }

    // MARK: Memoizing and the running total

    func test_decisionsOnlyMatterToTheKeyWhenTheQueryReadsThem() {
        var shows = ItemQuery()
        shows.status = .showKept
        XCTAssertEqual(ResultKey(query: shows, itemsVersion: 1, decisionsVersion: 1),
                       ResultKey(query: shows, itemsVersion: 1, decisionsVersion: 2))
        let hides = ItemQuery()
        XCTAssertNotEqual(ResultKey(query: hides, itemsVersion: 1, decisionsVersion: 1),
                          ResultKey(query: hides, itemsVersion: 1, decisionsVersion: 2))
        XCTAssertNotEqual(ResultKey(query: hides, itemsVersion: 1, decisionsVersion: 1),
                          ResultKey(query: hides, itemsVersion: 2, decisionsVersion: 1))
    }

    func test_itemsAboveFollowsTheTopRow() {
        let items = (0..<5).map { make("i\($0)", bytes: Int64(5 - $0) * 1000) }
        let result = ItemQuery().apply(items, decisions: .empty, now: .now, calendar: .current)
        XCTAssertNil(ItemsAbove.tally(result, topIndex: nil))
        XCTAssertNil(ItemsAbove.tally(result, topIndex: 0), "at the very top nothing is above")
        XCTAssertEqual(ItemsAbove.tally(result, topIndex: 3), Tally(count: 3, bytes: 12_000))
    }

    @MainActor
    func test_trackerFollowsItemsNotPositionsWhenRowsAreInsertedAbove() {
        let tracker = ScrollTracker()
        tracker.appeared("b"); tracker.appeared("c")
        XCTAssertEqual(tracker.top(in: ["a": 0, "b": 1, "c": 2]), 1)
        // Two items arrive above the visible rows; no row appears or disappears.
        XCTAssertEqual(tracker.top(in: ["x": 0, "y": 1, "a": 2, "b": 3, "c": 4]), 3)
        tracker.disappeared("b")
        XCTAssertEqual(tracker.top(in: ["x": 0, "y": 1, "a": 2, "b": 3, "c": 4]), 4)
        XCTAssertNil(tracker.top(in: [:]), "items no longer listed are ignored")
    }

    @MainActor
    func test_scanThrottleWaitsOnlyWhileScanningAndOnlyUntilTheIntervalPasses() {
        XCTAssertNil(BiggestResults.delay(scanning: false, sinceLastStart: .milliseconds(10)))
        XCTAssertNil(BiggestResults.delay(scanning: true, sinceLastStart: nil))
        XCTAssertEqual(BiggestResults.delay(scanning: true, sinceLastStart: .milliseconds(100)), .milliseconds(150))
        XCTAssertNil(BiggestResults.delay(scanning: true, sinceLastStart: .milliseconds(250)))
        XCTAssertNil(BiggestResults.delay(scanning: true, sinceLastStart: .seconds(3)))
    }

    func test_addAllNeverActsOnAListFromAnotherQuery() {
        let items = (0..<5).map { make("i\($0)", bytes: Int64($0 + 1) * 100) }
        var shown = ItemQuery()
        shown.limit = 3
        let snapshot = BiggestSnapshot.compute(query: shown, items: items, decisions: .empty, now: .now, calendar: .current)
        XCTAssertEqual(snapshot.idsToAdd(for: shown), ["i4", "i3", "i2"], "exactly the items shown")
        var moved = shown
        moved.show = .videos  // the person just changed a filter; the list has not caught up
        XCTAssertFalse(snapshot.isCurrent(for: moved))
        XCTAssertNil(snapshot.idsToAdd(for: moved))
    }

    // MARK: Home's limit survives into Biggest

    @MainActor
    func test_theHundredBiggestLimitReachesBiggestAndAddAllUsesExactlyThoseItems() {
        let items = (0..<150).map { make("p\($0)", bytes: Int64($0 + 1) * 1000, created: Date(timeIntervalSince1970: 1_700_000_000 + Double(($0 * 37) % 150) * 86_400)) }
        var sent = ItemQuery()
        sent.limit = 100
        var state = BiggestQueryState()
        state.adopt(sent)
        let query = state.effective(defaultLibrary: .all)
        XCTAssertEqual(query.limit, 100)
        let snapshot = BiggestSnapshot.compute(query: query, items: items, decisions: .empty, now: .now, calendar: .current)
        XCTAssertEqual(snapshot.result.items.count, 100)
        XCTAssertEqual(snapshot.result.items.first?.id, "p149")
        // Changing the order keeps the limit, the chip shows it, and it is still the same 100 biggest items.
        var changed = query
        changed.sort = .dateOldest
        state.set(changed)
        let reordered = state.effective(defaultLibrary: .all)
        XCTAssertEqual(reordered.limit, 100)
        XCTAssertEqual(FilterChips.make(reordered).first?.label, "Biggest 100")
        let byDate = BiggestSnapshot.compute(query: reordered, items: items, decisions: .empty, now: .now, calendar: .current)
        XCTAssertEqual(Set(byDate.result.items.map(\.id)), Set(snapshot.result.items.map(\.id)))
        XCTAssertEqual(byDate.result.total, snapshot.result.total)
        // Removing the chip is the only way the limit goes away.
        state.set(FilterChips.removing(.limit, from: changed))
        XCTAssertNil(state.effective(defaultLibrary: .all).limit)
    }

    func test_libraryFollowsTheRoleUntilThePersonChooses() {
        var state = BiggestQueryState()
        XCTAssertEqual(state.effective(defaultLibrary: .personal).library, .personal)
        XCTAssertEqual(state.effective(defaultLibrary: .all).library, .all, "role arrived later")
        var chosen = ItemQuery()
        chosen.library = .shared
        state.set(chosen)
        XCTAssertEqual(state.effective(defaultLibrary: .personal).library, .shared)
    }
}
