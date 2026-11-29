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
        for bad in ["", "  ", "0", "-3", "abc", "1e99", "nan", "inf", "2000000"] {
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
        XCTAssertEqual(model.takePendingDeck(), .biggestFirst)
        XCTAssertNil(model.takePendingDeck())
    }
}

private struct NoScanner: LibraryScanning {
    func cached() async -> [LibraryItem] { [] }
    func fullScan() async -> AsyncStream<ScanEvent> { AsyncStream { $0.finish() } }
    func reconcile() async -> AsyncStream<ScanEvent> { AsyncStream { $0.finish() } }
    func existingIDs() async -> Set<String>? { nil }
    func contributorsKnown() async -> Bool { false }
}

private struct NoDeleter: AssetDeleting {
    func delete(ids: [String]) async throws(DeleteError) {}
}
