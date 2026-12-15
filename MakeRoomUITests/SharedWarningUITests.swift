import XCTest

/// The Shared Library warning, with the three largest items made to look like someone else's
/// (`-uitest-shared-others 3`). Once the person says they set up the Shared Library, Biggest first puts them on the
/// first three cards; until they answer, decks hold only their own library.
final class SharedWarningUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func openDeck(extra: [String] = []) -> XCUIApplication {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-shared-others", "3"] + extra, testCase: self).app
        answerTheRoleQuestionYes(app)
        SeededLaunch.openDeck(app)
        waitForCard(app)
        return app
    }

    /// Yes to "Did you set up this Shared Library?" in Your space, so decks cover the Shared Library too.
    @MainActor
    private func answerTheRoleQuestionYes(_ app: XCUIApplication) {
        SeededLaunch.openYourSpace(app)
        let question = SeededLaunch.any(app, AXID.homeRoleQuestion)
        XCTAssertTrue(question.waitForExistence(timeout: 30), "the role question shows")
        question.buttons["Yes"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 10), "the role is answered")
        app.buttons[AXID.yourSpaceClose].tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.yourSpaceSheet).waitForNonExistence(timeout: 10))
    }

    /// Until the role question is answered, a deck leads with the person's own items, not other people's shared ones
    /// (final review Important 6), and Delete raises no warning.
    @MainActor
    func testUnansweredDecksLeaveOtherPeoplesSharedItemsOut() {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-shared-others", "3"], testCase: self).app
        SeededLaunch.openDeck(app)
        waitForCard(app)
        let total = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count
        SeededLaunch.deckDelete(app)
        XCTAssertFalse(warning(app).waitForExistence(timeout: 3), "no shared card, so no warning")
        answerTheRoleQuestionYes(app)
        waitForCard(app)
        let after = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count
        // Three shared items join the deck; the one own item now on the list leaves it.
        XCTAssertGreaterThan(after ?? 0, total ?? .max, "answering Yes restarts the deck with the shared items in it")
        SeededLaunch.deckDelete(app)
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5), "now the first card is someone else's")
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
    /// What this deck has put on the delete list (see `SeededLaunch.deckAdded`); nil for none.
    private func listCount(_ app: XCUIApplication) -> Int? { SeededLaunch.deckAdded(app) }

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
        SeededLaunch.deckDelete(app)
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Someone else added this one"].exists)
    }

    @MainActor
    func testWarningSaysOnlyWhatIsTrueWhenTheAppCannotTellWhoAddedIt() {
        let app = openDeck(extra: ["-uitest-contributors-unknown"])
        SeededLaunch.deckDelete(app)
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["This one is in the Shared Library"].exists)
        XCTAssertFalse(app.staticTexts["Someone else added this one"].exists, "the app cannot tell, so it must not claim it")
    }

    // MARK: Buttons and swipes

    @MainActor
    func testDeleteAsksForEverySharedCardAndDontAskSilencesTheRest() {
        let app = openDeck()
        SeededLaunch.deckDelete(app)
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        XCTAssertNil(listCount(app), "nothing is on the list until the sheet is answered")
        SeededLaunch.button(app, AXID.deckWarningDelete).tap()
        assertNoWarning(app)
        XCTAssertEqual(listCount(app), 1)
        XCTAssertEqual(position(app), 2)
        waitForCard(app)
        SeededLaunch.deckDelete(app)
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5), "the second shared card asks again")
        SeededLaunch.button(app, AXID.deckWarningDontAsk).tap()
        assertNoWarning(app)
        XCTAssertEqual(listCount(app), 2, "Don't ask again still adds it")
        XCTAssertEqual(position(app), 3)
        waitForCard(app)
        SeededLaunch.deckDelete(app)
        XCTAssertEqual(listCount(app), 3)
        XCTAssertFalse(warning(app).waitForExistence(timeout: 2), "the rest of this deck is silent")
    }

    /// The warning is a sheet: a press of most of a second on Don't ask again, then a drag up or a pull down,
    /// answers nothing (nothing is added and the next shared card still asks).
    @MainActor
    func testALongPressThenDragOnDontAskAgainAnswersNothing() {
        let app = openDeck()
        for dy: CGFloat in [-200, 150] {
            if !warning(app).exists { SeededLaunch.deckDelete(app) }
            XCTAssertTrue(warning(app).waitForExistence(timeout: 5), "the warning shows (before the drag \(dy))")
            let dontAsk = SeededLaunch.button(app, AXID.deckWarningDontAsk)
            XCTAssertTrue(dontAsk.waitForExistence(timeout: 5))
            SeededLaunch.fingerDrag(from: dontAsk, dy: dy, press: 0.8)
            XCTAssertNil(listCount(app), "a drag \(dy) from Don't ask again added the card")
            XCTAssertEqual(position(app), 1, "and moved on")
        }
        if !warning(app).exists { SeededLaunch.deckDelete(app) }
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5), "the same shared card still asks")
    }

    @MainActor
    func testKeepAnswerKeepsTheSharedCard() {
        let app = openDeck()
        SeededLaunch.deckDelete(app)
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        SeededLaunch.button(app, AXID.deckWarningKeep).tap()
        assertNoWarning(app)
        XCTAssertEqual(position(app), 2)
        XCTAssertNil(listCount(app))
    }

    @MainActor
    func testSwipeLeftOnASharedCardAsksAndSwipeDownLeavesTheDeckUsable() {
        let app = openDeck()
        SeededLaunch.deckDelete(app, swipe: true)
        XCTAssertTrue(warning(app).waitForExistence(timeout: 5))
        XCTAssertEqual(position(app), 1, "the card stays until the sheet is answered")
        warning(app).swipeDown()
        assertNoWarning(app)
        XCTAssertNil(listCount(app), "closing the sheet decides nothing")
        // Every control works again, and the next Delete asks again.
        SeededLaunch.deckDelete(app)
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
        SeededLaunch.deckDelete(app)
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
