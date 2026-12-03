import MakeRoomCore
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

final class HomeLogicTests: XCTestCase {
    func testHeadlineWordingFollowsCloudPhotos() {
        XCTAssertEqual(HeadlineWording(cloudPhotos: true), .iCloud)
        XCTAssertEqual(HeadlineWording(cloudPhotos: false), .thisPhone)
        XCTAssertEqual(HeadlineWording(cloudPhotos: nil), .library)
        XCTAssertEqual(Set([HeadlineWording.iCloud, .thisPhone, .library].map(\.text)).count, 3)
    }

    func testRecentlyDeletedStillCountsInTotalAndPlan() {
        let total = HomeTotals.total(counted: Tally(count: 5, bytes: 40_000_000_000), recentlyDeleted: Tally(count: 2, bytes: 15_000_000_000))
        XCTAssertEqual(total, Tally(count: 7, bytes: 55_000_000_000))
        XCTAssertEqual(PlanStatus.make(planBytes: 50_000_000_000, countedBytes: total.bytes), .over(5_000_000_000))
        XCTAssertEqual(PlanStatus.make(planBytes: 50_000_000_000, countedBytes: 40_000_000_000), .left(10_000_000_000))
    }

    func testPlanOnlyForICloudOrUnknown() {
        XCTAssertTrue(HeadlineWording.iCloud.showsPlan)
        XCTAssertTrue(HeadlineWording.library.showsPlan)
        XCTAssertFalse(HeadlineWording.thisPhone.showsPlan)
    }

    func testOwnRowEqualsHeadlineWhenAllScopesUnknown() {
        func unknown(_ id: String, _ bytes: Int64) -> LibraryItem {
            LibraryItem(id: id, memberIDs: [id], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                        isHidden: false, created: nil, duration: 0, pixelWidth: 1, pixelHeight: 1,
                        primaryBytes: bytes, allResourcesBytes: bytes, sizeKnown: true, scope: .unknown, isLocal: nil)
        }
        let summary = Counting.summarize([unknown("a", 10), unknown("b", 20)], role: nil)
        XCTAssertFalse(summary.hasSharedLibrary)
        XCTAssertEqual(summary.own, summary.counted)
        XCTAssertEqual(summary.own.bytes, 30)
    }

    func testPlanStatusLeftOverAndEdges() {
        XCTAssertNil(PlanStatus.make(planBytes: nil, countedBytes: 5))
        XCTAssertNil(PlanStatus.make(planBytes: 0, countedBytes: 5))
        XCTAssertEqual(PlanStatus.make(planBytes: 50_000_000_000, countedBytes: 20_000_000_000), .left(30_000_000_000))
        XCTAssertEqual(PlanStatus.make(planBytes: 50_000_000_000, countedBytes: 60_000_000_000), .over(10_000_000_000))
        XCTAssertEqual(PlanStatus.make(planBytes: 100, countedBytes: 100), .left(0))
        XCTAssertEqual(PlanStatus.make(planBytes: 100, countedBytes: -5), .left(100))
    }

    func testPlanLabelAndParse() {
        XCTAssertEqual(PlanSize.label(50_000_000_000), "50 GB")
        XCTAssertEqual(PlanSize.label(2_000_000_000_000), "2 TB")
        XCTAssertEqual(PlanSize.label(12_000_000_000_000), "12 TB")
        XCTAssertEqual(PlanSize.label(1_500_000_000_000), "1.5 TB")
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(PlanSize.parseGB("75", locale: us), 75_000_000_000)
        XCTAssertEqual(PlanSize.parseGB(" 2.5 ", locale: us), 2_500_000_000)
        XCTAssertEqual(PlanSize.parseGB("1", locale: us), 1_000_000_000)
        XCTAssertEqual(PlanSize.parseGB("2,5", locale: Locale(identifier: "de_DE")), 2_500_000_000)
        XCTAssertEqual(PlanSize.label(1_500_000_000_000, locale: Locale(identifier: "de_DE")), "1,5 TB")
        for bad in ["", "  ", "0", "0.5", "-3", "abc", "1e99", "nan", "inf", "2000000"] {
            XCTAssertNil(PlanSize.parseGB(bad, locale: us), bad)
        }
    }

    func testTopWinIsBiggestAndFirstOnTie() {
        func row(_ kind: WinKind, _ bytes: Int64) -> WinRow {
            WinRow(kind: kind, tally: Tally(count: 1, bytes: bytes), action: .show(ItemQuery()))
        }
        XCTAssertNil(StartHere.topWin([]))
        let rows = [row(.screenRecordings, 5), row(.largest(count: 10), 9), row(.longVideos(minutes: 5), 9)]
        XCTAssertEqual(StartHere.topWin(rows)?.kind, .largest(count: 10))
    }

    /// Ruling 61: during the first scan Start here stays on the biggest items, so its title and button do not change
    /// under the person's finger as other wins grow past it; after the scan the biggest win takes over.
    func testTopWinStaysOnBiggestItemsWhileCounting() {
        func row(_ kind: WinKind, _ bytes: Int64) -> WinRow {
            WinRow(kind: kind, tally: Tally(count: 1, bytes: bytes), action: .show(ItemQuery()))
        }
        let month = PeriodKey(year: 2026, month: 12)
        let rows = [row(.heaviestMonth(month), 50), row(.largest(count: 21), 30)]
        XCTAssertEqual(StartHere.topWin(rows, counting: true)?.kind, .largest(count: 21))
        XCTAssertEqual(StartHere.topWin(rows, counting: false)?.kind, .heaviestMonth(month))
        XCTAssertEqual(StartHere.topWin([row(.screenRecordings, 5)], counting: true)?.kind, .screenRecordings,
                       "with no biggest-items row, the biggest win shows")
        XCTAssertNil(StartHere.topWin([], counting: true))
    }

    func testRoleQuestionPolicy() {
        XCTAssertTrue(RoleQuestionPolicy.shouldAsk(hasSharedLibrary: true, role: nil, putOffThisLaunch: false))
        XCTAssertFalse(RoleQuestionPolicy.shouldAsk(hasSharedLibrary: false, role: nil, putOffThisLaunch: false))
        XCTAssertFalse(RoleQuestionPolicy.shouldAsk(hasSharedLibrary: true, role: .organizer, putOffThisLaunch: false))
        XCTAssertFalse(RoleQuestionPolicy.shouldAsk(hasSharedLibrary: true, role: .participant, putOffThisLaunch: false))
        XCTAssertFalse(RoleQuestionPolicy.shouldAsk(hasSharedLibrary: true, role: nil, putOffThisLaunch: true))
    }

    func testSharedNoteAndWordingRules() {
        XCTAssertEqual(SharedNote(role: .organizer), .youSetItUp)
        XCTAssertEqual(SharedNote(role: .participant), .someoneElseSetItUp)
        XCTAssertEqual(SharedNote(role: nil), .none)
        XCTAssertNil(SharedNote(role: nil).text)
        XCTAssertFalse(SharedNote.someoneElseSetItUp.text?.localizedCaseInsensitiveContains("organizer") ?? true)
    }

    func testWinDeckAndMonthName() {
        var q = ItemQuery()
        q.show = .videos
        XCTAssertEqual(WinCopy.deck(for: .show(q)), .query(q))
        let key = PeriodKey(year: 2021, month: 7)
        XCTAssertEqual(WinCopy.deck(for: .oneByOne(.period(key))), .period(key))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(WinCopy.monthName(key, calendar: cal, locale: Locale(identifier: "en_US")), "July 2021")
        XCTAssertEqual(WinCopy.monthName(PeriodKey(year: 2021, month: nil), calendar: cal, locale: Locale(identifier: "en_US")), "2021")
    }

    @MainActor
    func testNavigationHooksAreTakenOnce() {
        let model = AppModel(scanner: NoScanner(), deleter: NoDeleter(), storeDirectory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), watchesLibrary: false)
        var q = ItemQuery()
        q.show = .screenRecordings
        model.showBiggest(q)
        XCTAssertEqual(model.selectedTab, .biggest)
        XCTAssertEqual(model.takePendingBiggestQuery(), q)
        XCTAssertNil(model.takePendingBiggestQuery())
        model.startDeck(.biggestFirst)
        XCTAssertEqual(model.selectedTab, .oneByOne)
        XCTAssertEqual(model.takePendingDeck()?.kind, .biggestFirst)
        XCTAssertNil(model.takePendingDeck())
    }
}

private struct NoScanner: LibraryScanning {
    func cached() async -> [LibraryItem] { [] }
    func fullScan() async -> AsyncStream<ScanEvent> { AsyncStream { $0.finish() } }
    func reconcile() async -> AsyncStream<ScanEvent> { AsyncStream { $0.finish() } }
    func existingIDs() async -> Set<String>? { nil }
    func contributorsKnown() async -> Bool { false }
    func commitEmptyLibrary() async -> Bool { false }
}

private struct NoDeleter: AssetDeleting {
    func delete(ids: [String]) async throws(DeleteError) {}
}
