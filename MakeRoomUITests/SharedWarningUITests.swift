import XCTest

/// The Shared Library warning, with the three largest items made to look like someone else's
/// (`-uitest-shared-others 3`). Biggest first puts them on the first three cards.
final class SharedWarningUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func openDeck(extra: [String] = []) -> XCUIApplication {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-shared-others", "3"] + extra, testCase: self).app
        app.tabBars.buttons["One by one"].tap()
        let biggest = app.buttons[AXID.oneByOneBiggestFirst]
        XCTAssertTrue(biggest.waitForExistence(timeout: 10))
        biggest.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 15))
        waitForCard(app)
        return app
    }

    @MainActor
    private func waitForCard(_ app: XCUIApplication) {
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)), "the card loaded")
    }

    @MainActor
    private func position(_ app: XCUIApplication) -> Int? {
        SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.index
    }

    @MainActor
    private func listCount(_ app: XCUIApplication) -> Int? {
        let summary = SeededLaunch.listSummary(app)
        guard summary.exists else { return nil }
        return summary.label.range(of: #"\d+(?= items?)"#, options: .regularExpression).flatMap { Int(summary.label[$0]) }
    }

    @MainActor
    private func warning(_ app: XCUIApplication) -> XCUIElement { SeededLaunch.any(app, AXID.deckSharedWarning) }

    @MainActor
    private func assertNoWarning(_ app: XCUIApplication, _ message: String = "") {
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: warning(app))
        waitForExpectations(timeout: 8)
    }

    // MARK: Wording

    @MainActor
    func testWarningNamesWhoAddedItWhenTheAppKnows() {
        let app = openDeck()
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Someone else added this one"].exists)
    }

    @MainActor
    func testWarningSaysOnlyWhatIsTrueWhenTheAppCannotTellWhoAddedIt() {
        let app = openDeck(extra: ["-uitest-contributors-unknown"])
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["This one is in the Shared Library"].exists)
        XCTAssertFalse(app.staticTexts["Someone else added this one"].exists, "the app cannot tell, so it must not claim it")
    }

    // MARK: Buttons and swipes

    @MainActor
    func testDeleteAsksForEverySharedCardAndDontAskSilencesTheRest() {
        let app = openDeck()
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        XCTAssertNil(listCount(app), "nothing is on the list until the sheet is answered")
        SeededLaunch.button(app, AXID.deckWarningDelete).tap()
        assertNoWarning(app)
        XCTAssertEqual(listCount(app), 1)
        XCTAssertEqual(position(app), 2)
        waitForCard(app)
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5), "the second shared card asks again")
        SeededLaunch.button(app, AXID.deckWarningDontAsk).tap()
        assertNoWarning(app)
        XCTAssertEqual(listCount(app), 2, "Don't ask again still adds it")
        XCTAssertEqual(position(app), 3)
        waitForCard(app)
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertEqual(listCount(app), 3)
        XCTAssertFalse(warning(app).waitForExistence(timeout: 2), "the rest of this deck is silent")
    }

    @MainActor
    func testKeepAnswerKeepsTheSharedCard() {
        let app = openDeck()
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        SeededLaunch.button(app, AXID.deckWarningKeep).tap()
        assertNoWarning(app)
        XCTAssertEqual(position(app), 2)
        XCTAssertNil(listCount(app))
    }

    @MainActor
    func testSwipeLeftOnASharedCardAsksAndSwipeDownLeavesTheDeckUsable() {
        let app = openDeck()
        SeededLaunch.any(app, AXID.deckCard).swipeLeft()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        XCTAssertEqual(position(app), 1, "the card stays until the sheet is answered")
        warning(app).swipeDown()
        assertNoWarning(app)
        XCTAssertNil(listCount(app), "closing the sheet decides nothing")
        // Every control works again, and the next Delete asks again.
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        SeededLaunch.button(app, AXID.deckWarningKeep).tap()
        assertNoWarning(app)
        XCTAssertEqual(position(app), 2)
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckUndo).isEnabled)
    }

    // MARK: Inside See it bigger

    @MainActor
    private func openPreview(_ app: XCUIApplication) {
        SeededLaunch.button(app, AXID.deckBigger).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 10))
    }

    @MainActor
    func testDeleteInsideSeeItBiggerAsksInsideThePreviewThenDecidesForTheDeck() {
        let app = openDeck()
        openPreview(app)
        SeededLaunch.button(app, AXID.previewDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5), "the warning shows over the Preview")
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).exists)
        SeededLaunch.button(app, AXID.deckWarningDelete).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 5))
        XCTAssertFalse(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 2))
        XCTAssertEqual(position(app), 2)
        XCTAssertEqual(listCount(app), 1)
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckUndo).isEnabled)
    }

    @MainActor
    func testKeepAnswerInsideSeeItBigger() {
        let app = openDeck()
        openPreview(app)
        SeededLaunch.button(app, AXID.previewDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        SeededLaunch.button(app, AXID.deckWarningKeep).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 5))
        XCTAssertEqual(position(app), 2)
        XCTAssertNil(listCount(app))
    }

    @MainActor
    func testDontAskAgainInsideSeeItBiggerSilencesTheDeck() {
        let app = openDeck()
        openPreview(app)
        SeededLaunch.button(app, AXID.previewDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        SeededLaunch.button(app, AXID.deckWarningDontAsk).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 5))
        XCTAssertEqual(listCount(app), 1)
        waitForCard(app)
        SeededLaunch.button(app, AXID.deckDelete).tap()
        XCTAssertEqual(listCount(app), 2)
        XCTAssertFalse(warning(app).waitForExistence(timeout: 2))
    }

    @MainActor
    func testSwipeDownOnTheWarningInsideSeeItBiggerLeavesBothScreensUsable() {
        let app = openDeck()
        openPreview(app)
        SeededLaunch.button(app, AXID.previewDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        warning(app).swipeDown()
        assertNoWarning(app)
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).exists)
        XCTAssertNil(listCount(app))
        SeededLaunch.button(app, AXID.previewDelete).tap()
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5), "Delete still works and asks again")
        SeededLaunch.button(app, AXID.deckWarningKeep).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 5))
        XCTAssertEqual(position(app), 2)
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckKeep).isEnabled)
    }
}
