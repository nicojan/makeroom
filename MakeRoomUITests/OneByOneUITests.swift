import XCTest

final class OneByOneUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func openDeck(extraArguments: [String] = [], swipeHint: Bool = false) -> (app: XCUIApplication, total: Int) {
        let launched = SeededLaunch.launch(extraArguments: extraArguments, swipeHint: swipeHint, testCase: self)
        let app = launched.app
        // The deck the app opens on may have played the hint already; the counts below are on top of that.
        hintsBefore = hintCount(app)
        SeededLaunch.openDeck(app)
        return (app, launched.total)
    }

    /// How many decks had played the swipe hint before the test's own deck opened.
    private var hintsBefore = 0

    @MainActor
    private func hintCount(_ app: XCUIApplication) -> Int {
        let marker = SeededLaunch.any(app, AXID.debugSwipeHints)
        return marker.exists ? Int(marker.label) ?? 0 : 0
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
        let control = SeededLaunch.any(app, AXID.deckCheckAndDelete)
        XCTAssertTrue(control.label.hasPrefix("Check and delete · 1 item · "), control.label)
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

    /// The first Delete's notice floats at the top of the picture, right under the header: away from Delete and Keep, and
    /// clear of the size line under the picture.
    @MainActor
    private func assertNoticeAtTheTopOfThePicture(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let notice = SeededLaunch.any(app, AXID.deckScreen).descendants(matching: .any).matching(identifier: AXID.undoToast).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "the deck shows the notice", file: file, line: line)
        // Let the toast's slide-in finish before its place is read.
        Thread.sleep(forTimeInterval: 1)
        let card = SeededLaunch.any(app, AXID.deckCard).frame
        let top = notice.frame.minY
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "deck after the first Delete"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertGreaterThanOrEqual(top, card.minY, "on the picture, not over the header (card \(card), notice \(notice.frame))",
                                    file: file, line: line)
        XCTAssertLessThanOrEqual(top, card.minY + Self.noticeBand, "at its top (card \(card), notice \(notice.frame))",
                                 file: file, line: line)
        XCTAssertGreaterThanOrEqual(notice.frame.minX, card.minX + 8, "inside the card's left edge (card \(card), notice \(notice.frame))",
                                    file: file, line: line)
        XCTAssertLessThanOrEqual(notice.frame.maxX, card.maxX - 8, "and its right edge", file: file, line: line)
        XCTAssertLessThan(notice.frame.maxY, card.midY, "in the card's top half (card \(card), notice \(notice.frame))",
                          file: file, line: line)
    }

    /// How far under the picture's top edge the notice may start: the toast's own top inset (12 pt) and a little slack.
    private static let noticeBand: CGFloat = 20

    /// The notice holds its place at a larger standard text size too, where the pinned card is shorter and the toast
    /// taller.
    @MainActor
    func testFirstDeleteNoticeSitsAtTheTopOfThePictureAtXXXLarge() {
        let (app, _) = openDeck(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        XCTAssertTrue(SeededLaunch.waitEnabled(delete))
        XCTAssertTrue(delete.isHittable, "a pinned deck: Delete on screen without scrolling")
        SeededLaunch.deckDelete(app) { delete.tap() }
        XCTAssertEqual(positionIndex(app), 2)
        assertNoticeAtTheTopOfThePicture(app)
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
        assertNoticeAtTheTopOfThePicture(app)
        let cardFrame = SeededLaunch.any(app, AXID.deckCard).frame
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

    /// Ruling 62: at the largest standard text size the whole card, with the first card's note (over its picture when
    /// pinned, above it when the deck scrolls), sits above the buttons. A tall screen pins them; an iPhone SE's is too short, so its deck scrolls as before. Run on an SE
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
    /// screen. "Not sure, skip" never wrapped, so the whole deck grew wider and cut off the header and the note.
    @MainActor
    func testTheDeckFitsTheScreenAtTheLargestAccessibilityTextSize() {
        let (app, _) = openDeck(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let screen = app.windows.firstMatch.frame
        let menu = SeededLaunch.button(app, AXID.deckMenu)
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        let note = SeededLaunch.any(app, AXID.deckNote)
        XCTAssertTrue(note.waitForExistence(timeout: 10), "the first card has its note")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "deck AccessibilityXXXL"
        shot.lifetime = .keepAlways
        add(shot)
        for (name, element) in [("Menu", menu), ("the deck's name", SeededLaunch.button(app, AXID.deckChooser)),
                                ("Undo", SeededLaunch.button(app, AXID.deckUndo)), ("the note", note)] {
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
        let header = SeededLaunch.button(app, AXID.deckMenu).frame.maxY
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
        let menu = SeededLaunch.button(app, AXID.deckMenu).frame
        XCTAssertGreaterThanOrEqual(card.minY, menu.maxY - 0.5, "the next card's top is in view under the header (\(card))")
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
        // size (Ruling 64) and the top of the picture, where the faces are, stays in view.
        if note.maxY > card.minY + 0.5 {
            XCTAssertLessThanOrEqual(note.maxY, card.maxY + 0.5, "\(name): the note is over the card (\(note) vs \(card))")
            XCTAssertGreaterThanOrEqual(note.minY, card.minY + card.height * 0.25,
                                        "\(name): the note leaves the top of the picture in view (\(note) vs \(card))")
        }
        // Nothing pushed off the top: a pinned layout that does not fit shoves the header out of the screen.
        let menu = SeededLaunch.button(app, AXID.deckMenu)
        XCTAssertTrue(menu.isHittable, "\(name): Menu can be tapped")
        XCTAssertGreaterThanOrEqual(menu.frame.minY, app.windows.firstMatch.frame.minY, "\(name): Menu is on screen")
        let caption = SeededLaunch.any(app, AXID.deckPosition).frame
        XCTAssertGreaterThanOrEqual(note.minY, caption.maxY - 0.5, "\(name): the note is below the header")
    }

    /// The card has all the room under the count beneath the deck's name: no gap is kept for anything above the photo.
    @MainActor
    func testTheCardStartsRightUnderTheCount() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        let caption = SeededLaunch.any(app, AXID.deckPosition).frame
        let card = SeededLaunch.any(app, AXID.deckCard).frame
        XCTAssertGreaterThanOrEqual(card.minY - caption.maxY, 4, "clear of the count (\(caption) vs \(card))")
        XCTAssertLessThanOrEqual(card.minY - caption.maxY, 12, "no room kept above the photo (\(caption) vs \(card))")
    }

    @MainActor func testTheWholeCardIsOneShadeInLightMode() { checkOneShade(extraArguments: []) }
    @MainActor func testTheWholeCardIsOneShadeInDarkMode() { checkOneShade(extraArguments: ["-uitest-dark"]) }
    /// A card whose picture never comes shows the same placeholder as one still loading, and holds still for the check.
    @MainActor func testACardWithoutItsPictureIsOneShadeToo() { checkOneShade(extraArguments: ["-uitest-fail-loads"]) }

    /// The seeded photos are wider than the card's picture area, so the card shows above and below them. That and the
    /// card around the words must be one shade (Nico: two greys around the picture are distracting).
    @MainActor
    private func checkOneShade(extraArguments: [String], file: StaticString = #filePath, line: UInt = #line) {
        let (app, _) = openDeck(extraArguments: extraArguments)
        let loads = !extraArguments.contains("-uitest-fail-loads")
        func settle() {
            XCTAssertTrue(loads ? SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete))
                : SeededLaunch.any(app, AXID.deckLoadFailed).waitForExistence(timeout: 15), file: file, line: line)
        }
        settle()
        // The first card's note lies over the foot of its picture; the second card has none.
        SeededLaunch.button(app, AXID.deckSkip).tap()
        XCTAssertEqual(positionIndex(app), 2)
        settle()
        Thread.sleep(forTimeInterval: 1)
        let card = SeededLaunch.any(app, AXID.deckCard).frame
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = "one shade \(extraArguments.first ?? "light")"
        shot.lifetime = .keepAlways
        add(shot)
        guard let pixels = ScreenPixels(screenshot),
              let words = pixels.colour(at: CGPoint(x: card.maxX - 6, y: card.maxY - 40)),
              let above = pixels.colour(at: CGPoint(x: card.midX, y: card.minY + 6)),
              let page = pixels.colour(at: CGPoint(x: card.minX - 13, y: card.midY))
        else { return XCTFail("the screenshot could not be read", file: file, line: line) }
        // A control: the reading does tell the card from the page around it.
        XCTAssertGreaterThan(ScreenPixels.difference(words, page), 5, "card \(words), page \(page)", file: file, line: line)
        XCTAssertLessThanOrEqual(ScreenPixels.difference(words, above), 1, "around the words \(words), above the picture \(above)",
                                 file: file, line: line)
        // Down the picture area's left edge: the card's one shade above and below the photo itself.
        let edge = stride(from: card.minY + 26, to: card.maxY - 26, by: 2)
            .compactMap { pixels.colour(at: CGPoint(x: card.minX + 3, y: $0)) }
        let cardShade = edge.filter { ScreenPixels.difference($0, words) <= 1 }.count
        XCTAssertGreaterThan(cardShade, edge.count / 4, "the card shows around the photo (\(cardShade) of \(edge.count))",
                             file: file, line: line)
    }

    /// The first card's note and the first Delete's notice lie over the photo, where a thumb lands: a swipe that starts on
    /// either is a swipe of the card.
    @MainActor
    func testASwipeThatStartsOnTheNoteOrTheNoticeMovesTheCard() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        let note = SeededLaunch.any(app, AXID.deckNote)
        XCTAssertTrue(note.exists, "the first card has its note")
        drag(from: note, dx: -260)
        XCTAssertEqual(positionIndex(app), 2, "a swipe on the note decides")
        XCTAssertEqual(listCount(app), 1)
        let notice = SeededLaunch.any(app, AXID.deckScreen).descendants(matching: .any).matching(identifier: AXID.undoToast).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "the first Delete's notice")
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        drag(from: notice, dx: 260)
        XCTAssertEqual(positionIndex(app), 3, "a swipe on the notice decides")
        XCTAssertEqual(listCount(app), 1, "to the right: kept")
    }

    @MainActor
    private func drag(from element: XCUIElement, dx: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: 0)))
        Thread.sleep(forTimeInterval: 1.5)
    }

    @MainActor
    func testSwipeLeftAddsToList() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.deckDelete(app, swipe: true)
        XCTAssertEqual(listCount(app), 1)
        XCTAssertEqual(positionIndex(app), 2)
    }

    /// Waits until the Debug-only marker says this many decks since the test's own deck opened (that one included)
    /// have played the swipe hint.
    @MainActor
    private func waitForHints(_ app: XCUIApplication, _ count: Int) -> Bool {
        let marker = SeededLaunch.any(app, AXID.debugSwipeHints)
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if marker.exists, marker.label == "\(hintsBefore + count)" { return true }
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
        SeededLaunch.openDeck(app, tile: AXID.chooserSurprise)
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

    /// Pinching back out decides nothing, and the very next touch swipes as usual.
    @MainActor
    func testPinchingBackOutDecidesNothingAndTheNextSwipeDecides() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        let card = SeededLaunch.any(app, AXID.deckCard)
        card.pinch(withScale: 3, velocity: 3)
        // Waits as long as a decision would take to show, so a wrong one is seen.
        SeededLaunch.deckDelete(app) { card.pinch(withScale: 0.1, velocity: -4) }
        XCTAssertEqual(positionIndex(app), 1, "zooming out is not a swipe")
        XCTAssertNil(listCount(app))
        SeededLaunch.deckDelete(app) { card.swipeLeft() }
        XCTAssertEqual(listCount(app), 1, "back at normal size, a new touch swipes again")
        XCTAssertEqual(positionIndex(app), 2)
    }

    @MainActor
    func testSwipeRightKeeps() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        // Waits for the next card: the count changes when this one has flown off, and XCUITest can read it before that.
        SeededLaunch.deckDelete(app) { SeededLaunch.any(app, AXID.deckCard).swipeRight() }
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

    /// No Close: the end comes after the last card, names the deck, offers the other decks, and its Check and delete
    /// opens the delete list over the deck.
    @MainActor
    func testTheDecksEndOffersOtherDecks() {
        let (app, _) = openDeck()
        let total = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count ?? 0
        XCTAssertGreaterThan(total, 1)
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.deckDelete(app)
        let end = SeededLaunch.any(app, AXID.deckEnd)
        for _ in 1..<total where !end.exists {
            SeededLaunch.button(app, AXID.deckKeep).tap()
        }
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["You've seen everything in Biggest first"].exists)
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSurprise).exists, "the other decks start from here")
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserBiggestVideos).exists)
        XCTAssertFalse(SeededLaunch.button(app, AXID.deckSummaryKeepGoing).exists, "nothing left to go back to")
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckMenu).isHittable, "the header stays, with its way to other decks")
        let check = SeededLaunch.button(app, AXID.deckCheckAndDelete)
        XCTAssertTrue(check.exists, "something is on the list, so Check and delete is here too")
        XCTAssertTrue(check.label.hasPrefix("Check and delete · 1 item · "), check.label)
        XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(check), 44)
        check.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deleteCheck).waitForExistence(timeout: 10), "the delete list opens")
    }

    /// Picking another deck from the end starts it in place.
    @MainActor
    func testPickingADeckAtTheEndStartsIt() {
        let (app, _) = openDeck()
        let total = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count ?? 0
        let end = SeededLaunch.any(app, AXID.deckEnd)
        for _ in 0..<total where !end.exists {
            XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckKeep)))
            SeededLaunch.button(app, AXID.deckKeep).tap()
        }
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertFalse(SeededLaunch.any(app, AXID.deckCheckAndDelete).exists, "nothing on the list, nothing to check")
        SeededLaunch.any(app, AXID.chooserSurprise).tap()
        // Everything was kept, and a kept item is out of every deck, so the new deck may have no cards: it is the deck
        // that changed, in place, and the end is gone.
        XCTAssertTrue(end.waitForNonExistence(timeout: 15), "the end gives way to the deck picked")
        let chooser = SeededLaunch.button(app, AXID.deckChooser)
        XCTAssertTrue(chooser.label.contains("Surprise me"), chooser.label)
    }

    /// The delete control takes the old tally's place and keeps its room while the list is empty, so Delete and Keep
    /// never move (Ruling 62).
    @MainActor
    func testCheckAndDeleteAppearsInPlaceOfTheTallyAndMovesNothing() {
        let (app, _) = openDeck()
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        let keep = SeededLaunch.button(app, AXID.deckKeep)
        XCTAssertTrue(SeededLaunch.waitEnabled(delete))
        let deleteFrame = delete.frame
        let keepFrame = keep.frame
        // In the pinned layout the control is the bottom bar's first row, so without its reserved room Delete and Keep
        // stay put and the card above shrinks: the card is what moves under the finger.
        let card = SeededLaunch.any(app, AXID.deckCard)
        let cardFrame = card.frame
        let control = SeededLaunch.any(app, AXID.deckCheckAndDelete)
        XCTAssertFalse(control.exists, "nothing on the list, no control")
        SeededLaunch.deckDelete(app) { delete.tap() }
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        XCTAssertTrue(control.label.contains("1 item"), control.label)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(SeededLaunch.button(app, AXID.deckDelete).frame, deleteFrame, "Delete moved")
        XCTAssertEqual(SeededLaunch.button(app, AXID.deckKeep).frame, keepFrame, "Keep moved")
        XCTAssertEqual(card.frame, cardFrame, "the next card is not where the card was: it grew or shrank when the control came")
        XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(SeededLaunch.button(app, AXID.deckCheckAndDelete)), 44)
        XCTAssertLessThan(control.frame.maxY, deleteFrame.minY, "above the buttons")
        SeededLaunch.button(app, AXID.deckCheckAndDelete).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deleteCheck).waitForExistence(timeout: 10), "the delete list opens")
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
        XCTAssertFalse(SeededLaunch.any(app, AXID.deckEnd).exists, "the reminder, not the end of the deck")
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
        let control = SeededLaunch.any(app, AXID.deckCheckAndDelete)
        XCTAssertTrue(control.label.hasPrefix("Check and delete · 1 item · "), control.label)
    }

    /// Biggest videos is Biggest first with Videos only: the seeded library's 3 videos, and the header says so.
    @MainActor
    func testBiggestVideosShowsOnlyTheVideos() {
        let app = SeededLaunch.launch(testCase: self).app
        SeededLaunch.openDeck(app, tile: AXID.chooserBiggestVideos)
        let chooser = SeededLaunch.button(app, AXID.deckChooser)
        XCTAssertTrue(chooser.label.contains("Biggest videos"), chooser.label)
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        XCTAssertEqual(SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count, 3)
    }

    /// A year from Choose what to look at starts that year's deck, named after it.
    @MainActor
    func testAYearStartsThatYearsDeck() {
        let app = SeededLaunch.launch(testCase: self).app
        SeededLaunch.button(app, AXID.deckChooser).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForExistence(timeout: 10))
        let year = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chooser.year.")).firstMatch
        XCTAssertTrue(year.waitForExistence(timeout: 10), "the seeded library has dated items")
        let name = String(year.identifier.dropFirst("chooser.year.".count))
        year.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10))
        let chooser = SeededLaunch.button(app, AXID.deckChooser)
        XCTAssertEqual(chooser.label, name)
        XCTAssertNotNil(SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label))
    }

    @MainActor
    func testSkipFavouritesSwitchChangesDeckSize() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        let skipped = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count
        SeededLaunch.button(app, AXID.deckChooser).tap()
        let toggle = app.switches.matching(identifier: AXID.chooserSkipFavourites).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1", "on by default")
        // The switch sits under the decks and the years, below the fold on a small screen.
        for _ in 0..<6 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.isHittable, "the switch scrolled into view")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.switches.matching(NSPredicate(format: "identifier == %@ AND value == '0'",
                                                        AXID.chooserSkipFavourites)).firstMatch.waitForExistence(timeout: 5),
                      "the switch turned off")
        SeededLaunch.button(app, AXID.chooserClose).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10))
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        let included = SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.count
        XCTAssertNotNil(skipped)
        XCTAssertGreaterThan(included ?? 0, skipped ?? 0, "the favourite photo joins the deck")
    }

    @MainActor
    func testKeptListUnkeep() {
        let (app, _) = openDeck()
        XCTAssertTrue(SeededLaunch.waitEnabled(SeededLaunch.button(app, AXID.deckDelete)))
        SeededLaunch.button(app, AXID.deckKeep).tap()
        SeededLaunch.openYourSpace(app)
        let kept = SeededLaunch.button(app, AXID.yourSpaceKept)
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
