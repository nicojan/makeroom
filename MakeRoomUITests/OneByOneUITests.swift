import XCTest

final class OneByOneUITests: XCTestCase {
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

    private func positionIndex(_ app: XCUIApplication) -> Int? {
        SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.index
    }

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
    func testSeeItBiggerReturnsToSameCard() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.button(app, AXID.deckBigger).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 10))
        SeededLaunch.button(app, AXID.previewClose).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 5))
        XCTAssertEqual(positionIndex(app), 1)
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
