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
}
