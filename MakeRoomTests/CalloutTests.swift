import MakeRoomCore
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

final class CalloutTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func item(_ id: String, favourite: Bool = false, scope: LibraryScope = .personal) -> LibraryItem {
        LibraryItem(id: id, memberIDs: [id], kind: .photo, traits: [], isFavorite: favourite, hasEdits: false,
                    isHidden: false, created: nil, duration: 0, pixelWidth: 1, pixelHeight: 1, primaryBytes: 10,
                    allResourcesBytes: 10, sizeKnown: true, scope: scope, isLocal: true)
    }

    private var listed: [LibraryItem] {
        [item("a", favourite: true), item("b", scope: .sharedOthers), item("c"), item("d", favourite: true)]
    }

    private var decisions: DecisionStore {
        DecisionStore.empty.settingOnList(["a", "b"], at: now.addingTimeInterval(-3 * 86_400))
            .settingOnList(["c", "d"], at: now)
    }

    private var filter: CalloutFilter {
        CalloutFilter(albumCounts: ["a": 2, "c": 1], decisions: decisions, now: now, calendar: calendar)
    }

    func test_countsMatchThePlannersSummary() {
        let summary = DeletePlanner.summary(
            listed, decisions: decisions, albumCounts: ["a": 2, "c": 1], now: now, calendar: calendar)
        let counts = Dictionary(uniqueKeysWithValues: filter.callouts(for: listed).map { ($0.kind, $0.count) })
        XCTAssertEqual(counts[.favourites], summary.favourites)
        XCTAssertEqual(counts[.inAlbums], summary.inAlbums)
        XCTAssertEqual(counts[.addedByOthers], summary.fromOthers)
        XCTAssertEqual(counts[.addedBeforeToday], summary.addedBeforeToday)
    }

    func test_onlyCalloutsWithSomethingToSayAppearInAFixedOrder() {
        let plain = [item("x")]
        XCTAssertTrue(filter.callouts(for: plain).isEmpty)
        XCTAssertEqual(filter.callouts(for: listed).map(\.kind), [.favourites, .inAlbums, .addedByOthers, .addedBeforeToday])
    }

    func test_tappingACalloutShowsJustThoseItems() {
        XCTAssertEqual(filter.items(listed, matching: .favourites).map(\.id), ["a", "d"])
        XCTAssertEqual(filter.items(listed, matching: .inAlbums).map(\.id), ["a", "c"])
        XCTAssertEqual(filter.items(listed, matching: .addedByOthers).map(\.id), ["b"])
        XCTAssertEqual(filter.items(listed, matching: .addedBeforeToday).map(\.id), ["a", "b"])
        XCTAssertEqual(filter.items(listed, matching: nil).count, 4, "no filter shows everything")
    }

    // MARK: Confirmation 1 wording

    private func summary(videos: Int = 0, photos: Int = 0, requests: Int = 1) -> DeleteSummary {
        DeleteSummary(total: Tally(count: videos + photos, bytes: 0), videos: videos, photos: photos, favourites: 0,
                      fromOthers: 0, inAlbums: 0, addedBeforeToday: 0, requestCount: requests)
    }

    func test_titleStatesTheSizeWhenEverySizeIsKnown() {
        XCTAssertEqual(ConfirmText.title(count: 61, bytes: 14_600_000_000, unknown: 0),
                       "Move 61 items (14.6\u{00A0}GB) to Recently Deleted?")
        XCTAssertEqual(ConfirmText.title(count: 1, bytes: 2_000_000, unknown: 0), "Move 1 item (2.0\u{00A0}MB) to Recently Deleted?")
        XCTAssertNil(ConfirmText.unknownLine(count: 61, unknown: 0))
    }

    func test_titleNeverStatesZeroWhenEverySizeIsUnknown() {
        let title = ConfirmText.title(count: 61, bytes: 0, unknown: 61)
        XCTAssertEqual(title, "Move 61 items to Recently Deleted?")
        XCTAssertFalse(title.contains("KB") || title.contains("zero") || title.contains("Zero"))
        XCTAssertEqual(ConfirmText.unknownLine(count: 61, unknown: 61), "Size unknown for 61 items.")
        XCTAssertEqual(ConfirmText.title(count: 1, bytes: 0, unknown: 1), "Move 1 item to Recently Deleted?")
        XCTAssertEqual(ConfirmText.unknownLine(count: 1, unknown: 1), "Size unknown for 1 item.")
    }

    func test_aPartlyUnknownTotalSaysWhichPartIsLeftOut() {
        XCTAssertEqual(ConfirmText.title(count: 61, bytes: 14_600_000_000, unknown: 5),
                       "Move 61 items (14.6\u{00A0}GB) to Recently Deleted?")
        XCTAssertEqual(ConfirmText.unknownLine(count: 61, unknown: 5),
                       "Size unknown for 5 items. They are not counted in the size above.")
    }

    func test_bodyIsTwoWholeSentencesAndOthersGetTheirOwn() {
        XCTAssertEqual(ConfirmText.body, "You can get them back in Photos for 30 days. Your iCloud space comes back when Recently Deleted is emptied.")
        XCTAssertFalse(ConfirmText.body.contains("("), "no parenthesis")
        XCTAssertEqual(ConfirmText.othersLine(known: true),
                       "Items other people added stay in their Recently Deleted until they empty it, or for 30 days.")
    }

    // MARK: Shared wording when the app cannot tell who added an item (Ruling 22)

    func test_unknownContributorsNeverClaimOthersAddedIt() {
        XCTAssertEqual(SharedWarningText.title(contributorsKnown: true), "Someone else added this one")
        XCTAssertEqual(SharedWarningText.title(contributorsKnown: false), "This one is in the Shared Library")
        let unknown = SharedWarningText.body(contributorsKnown: false)
        XCTAssertTrue(unknown.contains("Deleting it removes it for everyone there."), "removal is not conditional")
        XCTAssertTrue(unknown.contains("If someone else added it, only that person can get it back"))
        XCTAssertFalse(unknown.contains("If someone else added it, deleting"))
        XCTAssertFalse(SharedWarningText.body(contributorsKnown: true).contains("If someone else"))
        XCTAssertTrue(ConfirmText.othersLine(known: false).hasPrefix("If someone else added any"))
    }

    func test_calloutAndBreakdownWordingFollowsContributorsKnown() {
        var known = summary(photos: 3)
        known = DeleteSummary(total: known.total, videos: 0, photos: 3, favourites: 0, fromOthers: 2, inAlbums: 0,
                              addedBeforeToday: 0, requestCount: 1)
        XCTAssertEqual(ConfirmText.breakdown(known), "3 photos · 2 from others in the Shared Library")
        XCTAssertEqual(ConfirmText.breakdown(known, contributorsKnown: false), "3 photos · 2 in the Shared Library")
        XCTAssertEqual(CalloutKind.addedByOthers.text(2), "2 were added by others. They stay in their Recently Deleted.")
        XCTAssertEqual(CalloutKind.addedByOthers.text(2, contributorsKnown: false),
                       "2 are in the Shared Library. If someone else added them, they stay in their Recently Deleted.")
        XCTAssertEqual(CalloutKind.addedByOthers.text(1, contributorsKnown: false),
                       "1 is in the Shared Library. If someone else added it, it stays in their Recently Deleted.")
        XCTAssertEqual(CalloutKind.favourites.text(3, contributorsKnown: false), "3 favourites are on this list.",
                       "the other callouts do not depend on who added what")
    }

    func test_burstLineNamesTheExactCountOnlyForBursts() {
        XCTAssertNil(ConfirmText.burstLine(iosItemCount: nil))
        XCTAssertEqual(ConfirmText.burstLine(iosItemCount: 95), "This includes bursts, so iOS will ask about 95 items.")
        XCTAssertEqual(ConfirmText.burstLine(iosItemCount: 1), "This includes bursts, so iOS will ask about 1 item.")
    }
}
