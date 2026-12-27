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

    func testMonthName() {
        let key = PeriodKey(year: 2021, month: 7)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(DeckTitle.monthName(key, calendar: cal, locale: Locale(identifier: "en_US")), "July 2021")
        XCTAssertEqual(DeckTitle.monthName(PeriodKey(year: 2021, month: nil), calendar: cal, locale: Locale(identifier: "en_US")), "2021")
    }

    /// Biggest first with Videos only is its own deck in the chooser, so the header names it that way.
    func testDeckTitleNamesBiggestVideos() {
        var videos = DeckOptions()
        videos.videosOnly = true
        XCTAssertEqual(DeckTitle.text(DeckLaunch(kind: .biggestFirst, options: videos)), "Biggest videos")
        XCTAssertEqual(DeckTitle.text(DeckLaunch(kind: .biggestFirst, options: DeckOptions())), "Biggest first")
        XCTAssertEqual(DeckTitle.text(DeckLaunch(kind: .surprise(seed: 1), options: videos)), "Surprise me")
    }

    /// Your space's library card says only what the total above it does not.
    @MainActor
    func test_theLibraryCardShowsOnlyWhenItAddsSomething() {
        func item(_ id: String, scope: LibraryScope = .personal, hidden: Bool = false, sizeKnown: Bool = true) -> LibraryItem {
            LibraryItem(id: id, memberIDs: [id], kind: .photo, traits: [], isFavorite: false, hasEdits: false,
                        isHidden: hidden, created: nil, duration: 0, pixelWidth: 4, pixelHeight: 3, primaryBytes: 10,
                        allResourcesBytes: 10, sizeKnown: sizeKnown, scope: scope, isLocal: true)
        }
        XCTAssertFalse(LibraryRows.hasSomethingToSay(Counting.summarize([item("a")], role: nil)))
        XCTAssertTrue(LibraryRows.hasSomethingToSay(Counting.summarize([item("a", scope: .sharedMine)], role: nil)))
        XCTAssertTrue(LibraryRows.hasSomethingToSay(Counting.summarize([item("a", hidden: true)], role: nil)))
        XCTAssertTrue(LibraryRows.hasSomethingToSay(Counting.summarize([item("a", sizeKnown: false)], role: nil)))
    }
}
