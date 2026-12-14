import XCTest

final class OneByOneUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func openDeck(extraArguments: [String] = [], swipeHint: Bool = false) -> (app: XCUIApplication, total: Int) {
        let launched = SeededLaunch.launch(extraArguments: extraArguments, swipeHint: swipeHint, testCase: self)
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
    /// What this deck has put on the delete list (see `SeededLaunch.deckAdded`); nil for none.
    private func listCount(_ app: XCUIApplication) -> Int? { SeededLaunch.deckAdded(app) }

    @MainActor
    func testBiggestFirstDeckDeleteKeepSkipUndo() {
        let (app, _) = openDeck()
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        XCTAssertTrue(SeededLaunch.waitEnabled(delete), "Delete waits for the picture to load")
        XCTAssertGreaterThanOrEqual(delete.frame.height, 56)
        XCTAssertEqual(positionIndex(app), 1)
        SeededLaunch.deckDelete(app) { delete.tap() }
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
        XCTAssertNil(listCount(app), "undo took it back off the list")
        XCTAssertFalse(SeededLaunch.button(app, AXID.deckUndo).isEnabled, "nothing left to undo")
    }

    /// Ruling 60: Undo after Keep brings the card back to its place (from the right; XCUITest waits for animations to
    /// end, so the way it comes is checked on a screen recording of this test, see the rulings notes). The pauses
    /// keep Keep and Undo apart on that recording.
    @MainActor
    func testKeepThenUndoPutsTheCardBack() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        let card = SeededLaunch.any(app, AXID.deckCard)
        let home = card.frame
        Thread.sleep(forTimeInterval: 1)
        SeededLaunch.button(app, AXID.deckKeep).tap()
        XCTAssertEqual(positionIndex(app), 2)
        Thread.sleep(forTimeInterval: 1.5)
        SeededLaunch.button(app, AXID.deckUndo).tap()
        XCTAssertEqual(positionIndex(app), 1)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(card.frame.minX, home.minX, accuracy: 1, "the card is back in its place")
        XCTAssertEqual(card.frame.minY, home.minY, accuracy: 1)
    }

    /// Ruling 62: Delete and Keep sit side by side at the bottom of the screen, where a thumb rests, with "Not sure,
    /// skip" and "See it bigger" just above them, and they hold still from card to card. They used to sit under the
    /// card and move up when the first card's "N items here" note went away.
    @MainActor
    func testDeleteAndKeepSitAtTheBottomAndHoldStill() {
        let (app, _) = openDeck()
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        let keep = SeededLaunch.button(app, AXID.deckKeep)
        XCTAssertTrue(SeededLaunch.waitEnabled(delete))
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckNote).exists, "the first card has its note")
        let screen = app.windows.firstMatch.frame
        let deleteFrame = delete.frame
        let keepFrame = keep.frame
        XCTAssertGreaterThan(deleteFrame.minY, screen.maxY - 160, "Delete is at the bottom of the screen")
        XCTAssertEqual(deleteFrame.minY, keepFrame.minY, accuracy: 0.5, "Delete and Keep are on one row")
        XCTAssertLessThan(deleteFrame.maxX, keepFrame.minX, "Delete on the left, Keep on the right")
        XCTAssertGreaterThanOrEqual(deleteFrame.height, 56)
        let skip = SeededLaunch.button(app, AXID.deckSkip)
        XCTAssertLessThanOrEqual(skip.frame.maxY, deleteFrame.minY, "Not sure, skip is above Delete")
        XCTAssertLessThanOrEqual(SeededLaunch.any(app, AXID.deckCard).frame.maxY, skip.frame.minY, "the card is above the buttons")
        // The note floats over the first card instead of taking room above it, so every card is the same size (Ruling 64).
        let firstCard = SeededLaunch.any(app, AXID.deckCard).frame
        let firstNote = SeededLaunch.any(app, AXID.deckNote).frame
        XCTAssertGreaterThanOrEqual(firstNote.minY, firstCard.minY - 0.5, "the note is over the card, not above it")

        // The first Delete ever puts up the "Nothing is deleted yet" notice and starts the delete list: neither may
        // lift the buttons, or the next quick tap would land on something else.
        SeededLaunch.deckDelete(app) { delete.tap() }
        XCTAssertEqual(positionIndex(app), 2)
        // The deck's own copy, not the one the screen under the deck keeps in the accessibility tree.
        let notice = SeededLaunch.any(app, AXID.deckScreen).descendants(matching: .any).matching(identifier: AXID.undoToast).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "the deck shows the notice")
        let cardFrame = SeededLaunch.any(app, AXID.deckCard).frame
        XCTAssertGreaterThanOrEqual(notice.frame.minY, SeededLaunch.button(app, AXID.deckClose).frame.maxY, "under the header")
        XCTAssertLessThan(notice.frame.maxY, cardFrame.midY, "over the top of the card, clear of its size line")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "deck after the first Delete"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertFalse(SeededLaunch.any(app, AXID.deckNote).exists, "the note has gone")
        XCTAssertEqual(cardFrame.height, firstCard.height, accuracy: 1, "the second card is as tall as the first")
        XCTAssertEqual(cardFrame.minY, firstCard.minY, accuracy: 1, "and starts where the first did")
        XCTAssertEqual(delete.frame, deleteFrame, "Delete held still")
        XCTAssertEqual(keep.frame, keepFrame, "Keep held still")
        keep.tap()
        XCTAssertEqual(positionIndex(app), 3, "Keep took the tap")
        skip.tap()
        SeededLaunch.button(app, AXID.deckUndo).tap()
        XCTAssertEqual(positionIndex(app), 3)
        XCTAssertEqual(delete.frame, deleteFrame, "Delete held still after Undo")
        XCTAssertEqual(keep.frame, keepFrame, "Keep held still after Undo")
    }

    /// Ruling 62: at the largest standard text size the whole card, with the first card's note above it, sits above
    /// the buttons. A tall screen pins them; an iPhone SE's is too short, so its deck scrolls as before. Run on an SE
    /// Simulator as well as the default one (MAKEROOM_SIM_UDID).
    @MainActor
    func testTheCardSitsAboveTheButtonsAtTheLargestStandardTextSize() {
        let (app, _) = openDeck(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        checkCardAboveButtons(app, "XXXL")
    }

    /// The same with the iPhone on its side: too short for pinned buttons, so the deck scrolls.
    @MainActor
    func testTheCardSitsAboveTheButtonsInLandscape() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let (app, _) = openDeck()
        XCUIDevice.shared.orientation = .landscapeLeft
        checkCardAboveButtons(app, "landscape")
    }

    /// Ruling 64: at the largest accessibility text size the deck scrolls, and nothing in it may be wider than the
    /// screen. "Not sure, skip" never wrapped, so the whole deck grew wider and cut off Close, Undo and the note.
    @MainActor
    func testTheDeckFitsTheScreenAtTheLargestAccessibilityTextSize() {
        let (app, _) = openDeck(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let screen = app.windows.firstMatch.frame
        let close = SeededLaunch.button(app, AXID.deckClose)
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        let note = SeededLaunch.any(app, AXID.deckNote)
        XCTAssertTrue(note.waitForExistence(timeout: 10), "the first card has its note")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "deck AccessibilityXXXL"
        shot.lifetime = .keepAlways
        add(shot)
        for (name, element) in [("Close", close), ("Undo", SeededLaunch.button(app, AXID.deckUndo)), ("the note", note)] {
            XCTAssertGreaterThanOrEqual(element.frame.minX, screen.minX - 0.5, "\(name) starts on screen (\(element.frame))")
            XCTAssertLessThanOrEqual(element.frame.maxX, screen.maxX + 0.5, "\(name) ends on screen (\(element.frame))")
        }
    }

    /// A scrolling deck (the accessibility text sizes) starts each new card at its top. Kept where Keep was, the next
    /// card showed only its buttons, and a second tap would decide on a picture nobody had seen (Ruling 65).
    @MainActor
    func testAfterADecisionTheNextCardStartsAtItsTop() {
        let (app, _) = openDeck(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let keep = SeededLaunch.button(app, AXID.deckKeep)
        XCTAssertTrue(keep.waitForExistence(timeout: 10))
        let screen = app.windows.firstMatch.frame
        for _ in 0..<8 where !(keep.isHittable && keep.frame.maxY <= screen.maxY) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
            start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38)))
            Thread.sleep(forTimeInterval: 0.8)
        }
        XCTAssertTrue(keep.isHittable, "Keep can be reached by scrolling (\(keep.frame))")
        let header = SeededLaunch.button(app, AXID.deckClose).frame.maxY
        XCTAssertLessThan(SeededLaunch.any(app, AXID.deckCard).frame.minY, header, "the deck scrolled the card's top under the header")
        keep.tap()
        let moved = NSPredicate { _, _ in self.positionIndex(app) == 2 }
        wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "deck AccessibilityXXXL after Keep"
        shot.lifetime = .keepAlways
        add(shot)
        let card = SeededLaunch.any(app, AXID.deckCard).frame
        let close = SeededLaunch.button(app, AXID.deckClose).frame
        XCTAssertGreaterThanOrEqual(card.minY, close.maxY - 0.5, "the next card's top is in view under the header (\(card))")
        XCTAssertLessThan(card.minY, screen.midY, "the next card starts in the top half (\(card))")
    }

    @MainActor
    private func checkCardAboveButtons(_ app: XCUIApplication, _ name: String) {
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckNote).exists, "the first card has its note")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "deck \(name)"
        shot.lifetime = .keepAlways
        add(shot)
        let card = SeededLaunch.any(app, AXID.deckCard).frame
        let skip = SeededLaunch.button(app, AXID.deckSkip).frame
        XCTAssertLessThanOrEqual(card.maxY, skip.minY + 0.5, "\(name): the card ends above Not sure, skip (\(card) vs \(skip))")
        let note = SeededLaunch.any(app, AXID.deckNote).frame
        // Above the card when the deck scrolls; over the foot of the picture when it is pinned, so the card keeps its
        // size (Ruling 64) and the goose standing on the picture's top-right corner stays in view (Ruling 78).
        if note.maxY > card.minY + 0.5 {
            XCTAssertLessThanOrEqual(note.maxY, card.maxY + 0.5, "\(name): the note is over the card (\(note) vs \(card))")
            XCTAssertGreaterThanOrEqual(note.minY, card.minY + card.height * 0.25,
                                        "\(name): the note leaves the top of the picture to the goose (\(note) vs \(card))")
        }
        // Nothing pushed off the top: a pinned layout that does not fit shoves the header out of the screen.
        let close = SeededLaunch.button(app, AXID.deckClose)
        XCTAssertTrue(close.isHittable, "\(name): Close can be tapped")
        XCTAssertGreaterThanOrEqual(close.frame.minY, app.windows.firstMatch.frame.minY, "\(name): Close is on screen")
        XCTAssertGreaterThanOrEqual(note.minY, close.frame.maxY - 0.5, "\(name): the note is below the header")
    }

    @MainActor
    func testSwipeLeftAddsToList() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.deckDelete(app, swipe: true)
        XCTAssertEqual(listCount(app), 1)
        XCTAssertEqual(positionIndex(app), 2)
    }

    /// Waits until the Debug-only marker says this many decks have played the swipe hint.
    @MainActor
    private func waitForHints(_ app: XCUIApplication, _ count: Int) -> Bool {
        let marker = SeededLaunch.any(app, AXID.debugSwipeHints)
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if marker.exists, marker.label == "\(count)" { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }

    /// Ruling 58.2: the hint plays on the first card and decides nothing. (XCUITest waits for animations to end
    /// before it reads the screen, so the slide itself is not sampled; the count says it played.)
    @MainActor
    func testSwipeHintPlaysAndDecidesNothing() {
        let (app, _) = openDeck(swipeHint: true)
        XCTAssertTrue(waitForHints(app, 1), "the hint played once")
        Thread.sleep(forTimeInterval: 2)
        let card = SeededLaunch.any(app, AXID.deckCard)
        XCTAssertLessThan(abs(card.frame.midX - app.windows.firstMatch.frame.midX), 2, "the card is back in place")
        XCTAssertEqual(positionIndex(app), 1, "the hint never moves past the card")
        XCTAssertNil(listCount(app), "the hint never adds to the list")
        XCTAssertFalse(SeededLaunch.button(app, AXID.deckUndo).isEnabled, "nothing was decided")
    }

    /// After the hint, a swipe still decides as usual. (A swipe *during* the hint cannot be timed from XCUITest,
    /// which waits for the animation to finish before swiping.)
    @MainActor
    func testSwipeAfterHintStillWorks() {
        let (app, _) = openDeck(swipeHint: true)
        XCTAssertTrue(waitForHints(app, 1))
        SeededLaunch.deckDelete(app, swipe: true)
        XCTAssertEqual(listCount(app), 1)
        XCTAssertEqual(positionIndex(app), 2)
    }

    /// A second deck plays the hint again (it plays in the first three decks).
    @MainActor
    func testSecondDeckPlaysTheHintAgain() {
        let (app, _) = openDeck(swipeHint: true)
        XCTAssertTrue(waitForHints(app, 1))
        SeededLaunch.button(app, AXID.deckClose).tap()
        let biggest = SeededLaunch.button(app, AXID.oneByOneBiggestFirst)
        XCTAssertTrue(biggest.waitForExistence(timeout: 10))
        biggest.tap()
        XCTAssertTrue(waitForHints(app, 2), "the second deck played it too")
    }

    /// Pinch to zoom stays zoomed: a swipe then moves the photo and decides nothing, Delete still works, the next card
    /// starts at normal size, and a double tap zooms back out so a swipe decides again.
    @MainActor
    func testAPinchZoomsAndSwipingWaitsUntilZoomedOut() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        let card = SeededLaunch.any(app, AXID.deckCard)
        card.pinch(withScale: 3, velocity: 1)
        SeededLaunch.deckDelete(app) { card.swipeLeft() }
        XCTAssertEqual(positionIndex(app), 1, "zoomed in, a swipe moves the photo, not the card")
        XCTAssertNil(listCount(app))
        SeededLaunch.deckDelete(app)
        XCTAssertEqual(listCount(app), 1, "Delete still works while zoomed")
        XCTAssertEqual(positionIndex(app), 2)
        // The next card starts at normal size: a swipe decides.
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        card.pinch(withScale: 3, velocity: 1)
        card.doubleTap()
        SeededLaunch.deckDelete(app) { card.swipeLeft() }
        XCTAssertEqual(listCount(app), 2, "zoomed back out, a swipe decides again")
        XCTAssertEqual(positionIndex(app), 3)
    }

    @MainActor
    func testSwipeRightKeeps() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.any(app, AXID.deckCard).swipeRight()
        XCTAssertEqual(positionIndex(app), 2)
        XCTAssertNil(listCount(app))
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
        SeededLaunch.deckDelete(app)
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

    /// Taps Delete `count` times, each once its card has loaded.
    @MainActor
    private func deleteCards(_ app: XCUIApplication, _ count: Int, file: StaticString = #filePath, line: UInt = #line) {
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        for _ in 0..<count {
            XCTAssertTrue(SeededLaunch.waitEnabled(delete), "the card loaded", file: file, line: line)
            SeededLaunch.deckDelete(app) { delete.tap() }
        }
    }

    /// `-uitest-reminder-every 3` stands in for the real 20, so the reminder comes after three Deletes.
    @MainActor
    func testReminderEveryFewDeletesKeepGoingAndUndo() {
        let (app, _) = openDeck(extraArguments: ["-uitest-reminder-every", "3"])
        let reminder = SeededLaunch.any(app, AXID.deckReminder)
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        deleteCards(app, 2)
        XCTAssertEqual(positionIndex(app), 3)
        XCTAssertFalse(reminder.waitForExistence(timeout: 2), "no reminder before the third Delete")
        deleteCards(app, 1)
        XCTAssertTrue(reminder.waitForExistence(timeout: 5), "the reminder follows the third Delete")
        XCTAssertTrue(app.staticTexts["3 on your delete list"].exists)
        XCTAssertTrue(app.staticTexts["Nothing is deleted yet. When you're ready, delete them from your delete list."].exists)
        XCTAssertFalse(app.staticTexts["Looked at 3 items"].exists, "the reminder, not the end summary")
        XCTAssertFalse(delete.exists, "the reminder takes the card's place")
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckSummaryCheck).exists)
        SeededLaunch.button(app, AXID.deckSummaryKeepGoing).tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "Keep going brings the card back")
        XCTAssertEqual(positionIndex(app), 4, "on the next card")
        XCTAssertFalse(reminder.exists)

        // Undo back below the milestone and delete again: the same milestone stays quiet.
        SeededLaunch.button(app, AXID.deckUndo).tap()
        XCTAssertEqual(positionIndex(app), 3)
        deleteCards(app, 1)
        XCTAssertEqual(positionIndex(app), 4)
        XCTAssertFalse(reminder.waitForExistence(timeout: 2), "a milestone already shown is not shown again")

        // The next milestone reminds again.
        deleteCards(app, 3)
        XCTAssertTrue(reminder.waitForExistence(timeout: 5), "the reminder comes back at 6")
        XCTAssertTrue(app.staticTexts["6 on your delete list"].exists)
    }

    /// Close on the reminder shows the end summary rather than leaving the deck.
    @MainActor
    func testCloseOnTheReminderShowsTheEndSummary() {
        let (app, _) = openDeck(extraArguments: ["-uitest-reminder-every", "1"])
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        XCTAssertTrue(SeededLaunch.waitEnabled(delete))
        SeededLaunch.deckDelete(app) { delete.tap() }
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckReminder).waitForExistence(timeout: 5))
        SeededLaunch.button(app, AXID.deckClose).tap()
        XCTAssertTrue(app.staticTexts["Looked at 1 item"].waitForExistence(timeout: 5))
        XCTAssertFalse(SeededLaunch.any(app, AXID.deckReminder).exists)
    }

    @MainActor
    func testSeeItBiggerReturnsToSameCardWithUndoKept() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.deckDelete(app)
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
