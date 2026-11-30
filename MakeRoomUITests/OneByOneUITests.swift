import XCTest

final class OneByOneUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func openDeck(extraArguments: [String] = []) -> (app: XCUIApplication, total: Int) {
        let launched = SeededLaunch.launch(extraArguments: extraArguments, testCase: self)
        let app = launched.app
        app.tabBars.buttons["One by one"].tap()
        let biggest = SeededLaunch.button(app, AXID.oneByOneBiggestFirst)
        XCTAssertTrue(biggest.waitForExistence(timeout: 10))
        biggest.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 15))
        return (app, launched.total)
    }

    @MainActor
    private func positionIndex(_ app: XCUIApplication) -> Int? {
        SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.index
    }

    @MainActor
    private func listCount(_ app: XCUIApplication) -> Int? {
        let summary = SeededLaunch.listSummary(app)
        guard summary.exists else { return nil }
        return summary.label.range(of: #"\d+(?= items?)"#, options: .regularExpression).flatMap { Int(summary.label[$0]) }
    }

    @MainActor
    func testBiggestFirstDeckDeleteKeepSkipUndo() {
        let (app, _) = openDeck()
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        XCTAssertTrue(SeededLaunch.waitEnabled(delete), "Delete waits for the picture to load")
        XCTAssertGreaterThanOrEqual(delete.frame.height, 56)
        XCTAssertEqual(positionIndex(app), 1)
        delete.tap()
        XCTAssertTrue(SeededLaunch.listSummary(app).waitForExistence(timeout: 5))
        XCTAssertEqual(listCount(app), 1)
        XCTAssertEqual(positionIndex(app), 2)
        let tally = SeededLaunch.any(app, AXID.deckTally)
        XCTAssertTrue(tally.label.hasPrefix("This deck: 1 on your delete list · "), tally.label)
        SeededLaunch.button(app, AXID.deckKeep).tap()
        XCTAssertEqual(positionIndex(app), 3)
        SeededLaunch.button(app, AXID.deckSkip).tap()
        XCTAssertEqual(positionIndex(app), 4)
        for _ in 0..<3 { SeededLaunch.button(app, AXID.deckUndo).tap() }
        XCTAssertEqual(positionIndex(app), 1)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: SeededLaunch.listSummary(app))
        waitForExpectations(timeout: 10)
        XCTAssertFalse(SeededLaunch.button(app, AXID.deckUndo).isEnabled, "nothing left to undo")
    }

    @MainActor
    func testSwipeLeftAddsToList() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.any(app, AXID.deckCard).swipeLeft()
        let summary = SeededLaunch.listSummary(app)
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(listCount(app), 1)
        XCTAssertEqual(positionIndex(app), 2)
    }

    @MainActor
    func testSwipeRightKeeps() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.any(app, AXID.deckCard).swipeRight()
        XCTAssertEqual(positionIndex(app), 2)
        XCTAssertFalse(SeededLaunch.listSummary(app).exists)
    }

    @MainActor
    func testDeckOfflineCardOffersSkipOnly() {
        let (app, _) = openDeck(extraArguments: ["-uitest-fail-loads"])
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckLoadFailed).waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Couldn't load"].firstMatch.exists)
        XCTAssertFalse(SeededLaunch.button(app, AXID.deckDelete).isEnabled)
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckSkip).isEnabled)
        SeededLaunch.button(app, AXID.deckSkip).tap()
        XCTAssertEqual(positionIndex(app), 2)
    }

    @MainActor
    func testCloseShowsSummary() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.button(app, AXID.deckDelete).tap()
        SeededLaunch.button(app, AXID.deckKeep).tap()
        SeededLaunch.button(app, AXID.deckClose).tap()
        let summary = SeededLaunch.any(app, AXID.deckSummary)
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Looked at 2 items"].exists)
        XCTAssertTrue(app.staticTexts["1 on your delete list"].exists)
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckSummaryCheck).waitForExistence(timeout: 5))
        SeededLaunch.button(app, AXID.deckSummaryKeepGoing).tap()
        XCTAssertEqual(positionIndex(app), 3, "Keep going returns to the next card")
    }

    @MainActor
    func testSeeItBiggerReturnsToSameCardWithUndoKept() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertEqual(positionIndex(app), 2)
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.button(app, AXID.deckBigger).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 10))
        SeededLaunch.button(app, AXID.previewClose).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(positionIndex(app), 2, "still on the same card, not back at the start")
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckUndo).isEnabled, "the deck kept its history")
    }

    @MainActor
    func testKeepInsideSeeItBiggerDecidesForTheDeckAndMovesOn() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.button(app, AXID.deckBigger).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 10))
        SeededLaunch.button(app, AXID.previewKeep).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 5))
        XCTAssertFalse(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 2))
        XCTAssertEqual(positionIndex(app), 2, "the deck moved to the next card")
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckUndo).isEnabled)
    }

    @MainActor
    func testDeleteInsideSeeItBiggerAddsToTheDeckTally() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.button(app, AXID.deckBigger).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 10))
        SeededLaunch.button(app, AXID.previewDelete).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 5))
        XCTAssertEqual(positionIndex(app), 2)
        XCTAssertEqual(listCount(app), 1)
        let tally = SeededLaunch.any(app, AXID.deckTally)
        XCTAssertTrue(tally.label.hasPrefix("This deck: 1 on your delete list · "), tally.label)
    }

    @MainActor
    func testADeckFromAHomeRowIgnoresTheTabsVideosOnlyToggle() {
        let launched = SeededLaunch.launch(testCase: self)
        let app = launched.app
        app.tabBars.buttons["One by one"].tap()
        let videos = app.switches.matching(identifier: AXID.oneByOneVideosOnly).firstMatch
        XCTAssertTrue(videos.waitForExistence(timeout: 10))
        videos.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertEqual(videos.value as? String, "1")
        app.tabBars.buttons["Home"].tap()
        var rowCount: Int?
        var index = -1
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, rowCount == nil {
            for candidate in 0..<8 {
                let text = SeededLaunch.any(app, AXID.homeWin(candidate, "text"))
                guard text.exists, text.label.contains("biggest month") else { continue }
                rowCount = text.label.range(of: #"\d+(?= items?)"#, options: .regularExpression).flatMap { Int(text.label[$0]) }
                index = candidate
            }
            if rowCount == nil { Thread.sleep(forTimeInterval: 0.5) }
        }
        XCTAssertNotNil(rowCount, "Home shows a biggest month row")
        SeededLaunch.button(app, AXID.homeWin(index, "oneByOne")).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 15))
        let note = SeededLaunch.any(app, AXID.deckNote)
        XCTAssertTrue(note.waitForExistence(timeout: 10), "the favourite is skipped, so the deck says why it is smaller")
        let total = note.label.range(of: #"\d+(?= items? here)"#, options: .regularExpression).flatMap { Int(note.label[$0]) }
        XCTAssertEqual(total, rowCount, "the deck covers what the row counted: \(note.label)")
        let cards = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count ?? 0
        XCTAssertGreaterThan(cards, 3, "Videos only did not carry over from the tab")
    }

    @MainActor
    func testSkipFavouritesToggleChangesDeckSize() {
        let launched = SeededLaunch.launch(testCase: self)
        let app = launched.app
        app.tabBars.buttons["One by one"].tap()
        let toggle = app.switches.matching(identifier: AXID.oneByOneSkipFavourites).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1", "on by default")
        SeededLaunch.button(app, AXID.oneByOneBiggestFirst).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 15))
        let skipped = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count
        SeededLaunch.button(app, AXID.deckClose).tap()  // nothing was decided, so it leaves at once
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "0")
        SeededLaunch.button(app, AXID.oneByOneBiggestFirst).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 15))
        let included = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count
        XCTAssertNotNil(skipped)
        XCTAssertGreaterThan(included ?? 0, skipped ?? 0, "the favourite photo joins the deck")
    }

    @MainActor
    func testKeptListUnkeep() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.button(app, AXID.deckKeep).tap()
        SeededLaunch.button(app, AXID.deckClose).tap()
        SeededLaunch.button(app, AXID.deckClose).tap()
        let kept = SeededLaunch.button(app, AXID.oneByOneKept)
        XCTAssertTrue(kept.waitForExistence(timeout: 5))
        kept.tap()
        let row = SeededLaunch.button(app, AXID.keptRow)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.staticTexts["Took 1 item off your kept list"].waitForExistence(timeout: 5))
        XCTAssertTrue(SeededLaunch.button(app, "undo.button").waitForExistence(timeout: 5))
        XCTAssertTrue(SeededLaunch.any(app, AXID.keptEmpty).waitForExistence(timeout: 5))
        SeededLaunch.button(app, "undo.button").tap()
        XCTAssertTrue(SeededLaunch.button(app, AXID.keptRow).waitForExistence(timeout: 5))
    }
}
