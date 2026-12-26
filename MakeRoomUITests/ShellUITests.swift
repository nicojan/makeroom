import XCTest

/// The deck is the app (swipe first, design revision 4): every launch after Photos access opens on a card, with Menu
/// and the deck's name in the header and no tab bar. Needs the Simulator with Photos access already granted
/// (scripts/test.sh does that). A reset asks the system to delete earlier seeded assets, so the helper confirms that
/// one prompt and nothing else.
final class ShellUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() {
        continueAfterFailure = false
    }

    private static let seedArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                        "-uitest-seed", "6:2", "-uitest-no-swipe-hint"]

    /// Launches and waits for the deck screen. `reset` starts from a clean app and library.
    @MainActor
    private func launch(reset: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = Self.seedArguments + (reset ? ["-uitest-reset"] : []) + extra
        app.launch()
        let deck = SeededLaunch.any(app, AXID.deckScreen)
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline, !deck.exists {
            SeededLaunch.answerSetupPrompts(springboard)
            Thread.sleep(forTimeInterval: 0.5)
        }
        return app
    }

    /// Waits until the scan has finished and the deck shows a card position ("1 of 8") that has stopped changing (the
    /// deck the app opens on grows while the first scan runs), so it can be compared later.
    @MainActor
    private func waitForCard(_ app: XCUIApplication, timeout: TimeInterval = 90) -> String? {
        let position = SeededLaunch.any(app, AXID.deckPosition)
        let marker = SeededLaunch.any(app, AXID.debugLibrary)
        var last: String?
        var stableSince = Date()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let now = position.exists && SeededLaunch.position(position.label) != nil ? position.label : nil
            if now != last { last = now; stableSince = Date() }
            let done = marker.exists && marker.label.hasSuffix(" done")
            if done, last != nil, Date().timeIntervalSince(stableSince) > 3 { return last }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return nil
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, containing text: String, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists, element.label.contains(text) { return true }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return false
    }

    @MainActor
    func testLaunchOpensOnACard() {
        let app = launch()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 30), "the deck is the first screen")
        XCTAssertEqual(app.tabBars.count, 0, "no tab bar")
        let menu = app.buttons[AXID.deckMenu]
        let chooser = app.buttons[AXID.deckChooser]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCTAssertTrue(menu.isHittable)
        XCTAssertTrue(chooser.isHittable)
        XCTAssertTrue(chooser.label.contains("Biggest first"), chooser.label)
        XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(menu), 44)
        XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(chooser), 44)
        XCTAssertFalse(app.buttons["deck.close"].exists, "the deck is the app: nothing to close")
    }

    @MainActor
    func testMenuOpensYourSpaceWithKeptAndSettings() {
        let app = launch()
        XCTAssertNotNil(waitForCard(app), "a card shows")
        // One card on, so a deck that restarted while Your space was open (back on "1 of N") cannot pass.
        let keep = app.buttons[AXID.deckKeep]
        XCTAssertTrue(SeededLaunch.waitEnabled(keep))
        keep.tap()
        let position = SeededLaunch.any(app, AXID.deckPosition)
        XCTAssertTrue(waitForLabel(position, containing: "2 of "), position.label)
        let before = position.label
        app.buttons[AXID.deckMenu].tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.yourSpaceSheet).waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Your space"].exists)
        let kept = SeededLaunch.any(app, AXID.yourSpaceKept)
        let settings = SeededLaunch.any(app, AXID.yourSpaceSettings)
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        XCTAssertTrue(settings.exists)
        settings.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.settingsScreen).waitForExistence(timeout: 10), "Settings opens")
        app.buttons[AXID.settingsClose].tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.settingsScreen).waitForNonExistence(timeout: 10), "Settings closed")
        let close = app.buttons[AXID.yourSpaceClose]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.yourSpaceSheet).waitForNonExistence(timeout: 10), "the sheet closed")
        // The card's place only: the deck's total may still change while Your space is open.
        let after = SeededLaunch.any(app, AXID.deckPosition).label
        XCTAssertNotNil(SeededLaunch.position(after), after)
        XCTAssertEqual(SeededLaunch.position(after)?.index, SeededLaunch.position(before)?.index,
                       "back on the same card (before \(before), after \(after))")
    }

    @MainActor
    func testChoosingADeckChangesItInPlaceAndIsRemembered() {
        let app = launch()
        XCTAssertNotNil(waitForCard(app))
        app.buttons[AXID.deckChooser].tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Choose what to look at"].exists)
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserBiggestFirst).exists)
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserBiggestVideos).exists)
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSkipFavourites).waitForExistence(timeout: 10))
        SeededLaunch.any(app, AXID.chooserSurprise).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10), "picking a deck closes the sheet")
        let chooser = app.buttons[AXID.deckChooser]
        XCTAssertTrue(waitForLabel(chooser, containing: "Surprise me"), chooser.label)
        XCTAssertEqual(app.tabBars.count, 0)

        app.terminate()
        let again = launch(reset: false)
        let remembered = again.buttons[AXID.deckChooser]
        XCTAssertTrue(remembered.waitForExistence(timeout: 30))
        XCTAssertTrue(waitForLabel(remembered, containing: "Surprise me", timeout: 30), remembered.label)
    }

    /// Picking the deck already in use (the one with the checkmark) only closes the sheet: the deck stays on the same
    /// card and keeps its Undo. Surprise me, picked once the scan is over, so the deck is built from the whole library
    /// (a deck started during the first scan does start over).
    @MainActor
    func testPickingTheDeckInUseAgainKeepsItsPlaceAndUndo() {
        let app = launch()
        XCTAssertNotNil(waitForCard(app))
        app.buttons[AXID.deckChooser].tap()
        SeededLaunch.any(app, AXID.chooserSurprise).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10))
        XCTAssertTrue(waitForLabel(app.buttons[AXID.deckChooser], containing: "Surprise me"))
        let keep = app.buttons[AXID.deckKeep]
        XCTAssertTrue(SeededLaunch.waitEnabled(keep))
        keep.tap()
        let position = SeededLaunch.any(app, AXID.deckPosition)
        XCTAssertTrue(waitForLabel(position, containing: "2 of "), position.label)
        let undo = app.buttons[AXID.deckUndo]
        XCTAssertTrue(undo.isEnabled, "Undo is ready after the Keep")
        app.buttons[AXID.deckChooser].tap()
        let current = SeededLaunch.any(app, AXID.chooserSurprise)
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        XCTAssertTrue(current.isSelected, "Surprise me is the deck in use")
        current.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10), "the sheet closes")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(SeededLaunch.position(position.label)?.index, 2, "still on the second card (\(position.label))")
        XCTAssertTrue(undo.isEnabled, "Undo is still there")
    }

    /// Skip favourites and Things you kept never move once shown: the year list, built a moment after the sheet
    /// opens (`-uitest-slow-periods` makes the moment 3 s), arrives with them instead of pushing them down.
    @MainActor
    func testTheChoosersRowsHoldStillWhileTheYearsLoad() {
        let app = launch(extra: ["-uitest-slow-periods", "3"])
        XCTAssertNotNil(waitForCard(app))
        app.buttons[AXID.deckChooser].tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForExistence(timeout: 10))
        let toggle = SeededLaunch.any(app, AXID.chooserSkipFavourites)
        let kept = SeededLaunch.any(app, AXID.chooserKept)
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        let first = (toggle.frame, kept.frame)
        Thread.sleep(forTimeInterval: 5)
        let years = app.buttons.matching(NSPredicate(format: "value == %@", "Months hidden"))
        XCTAssertGreaterThan(years.count, 0, "the years have loaded")
        XCTAssertEqual(toggle.frame, first.0, "Skip favourites held still")
        XCTAssertEqual(kept.frame, first.1, "Things you kept held still")
    }

    /// During the first scan the library keeps changing, and the year list is built again at every change. On a real
    /// library a build can take longer than the gap between changes (here a 2 s build against an item every 1.5 s):
    /// Skip favourites and Things you kept still show while the scan runs, not only after it.
    @MainActor
    func testTheChoosersRowsShowDuringTheFirstScan() {
        let app = launch(extra: ["-uitest-paced-scan", "1.5", "-uitest-slow-periods", "2"])
        let caption = SeededLaunch.any(app, AXID.deckPosition)
        let marker = SeededLaunch.any(app, AXID.debugLibrary)
        XCTAssertTrue(caption.waitForExistence(timeout: 15))
        XCTAssertTrue(marker.label.hasSuffix("scanning"), "the scan is still running")
        app.buttons[AXID.deckChooser].tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForExistence(timeout: 10))
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSkipFavourites).waitForExistence(timeout: 5), "Skip favourites shows")
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserKept).exists, "Things you kept shows")
        XCTAssertTrue(marker.label.hasSuffix("scanning"), "while the scan still runs (\(marker.label))")
    }

    /// A drag that starts on a tile scrolls Choose what to look at and picks nothing: at the largest text sizes the
    /// tiles fill the sheet, so almost every scroll starts on one. On iOS 18 a scroll inside a sheet does not cancel the
    /// touch on the button it started on, and the button fired when the finger lifted (Apple FB18927179); the buttons
    /// in the sheet now cancel on a scroll (`cancelsWhenScrolled()`). The drag moves at a finger's pace and rests before
    /// it lifts: XCUITest's default press-and-drag jumps to its end in a few events, which no scroll view takes for a
    /// scroll.
    @MainActor
    func testADragOnATileScrollsAndPicksNothing() {
        let app = openChooserAtLargestText()
        let tile = SeededLaunch.any(app, AXID.chooserBiggestVideos)
        XCTAssertTrue(tile.waitForExistence(timeout: 5) && tile.isHittable, "Biggest videos is on screen")
        let before = tile.frame.minY
        fingerDrag(from: tile)
        assertScrolledAndPickedNothing(app)
        let after = tile.frame.minY
        XCTAssertLessThan(after, before - 50, "the drag scrolled the sheet (tile top \(before) to \(after))")
    }

    /// The same for a year's row under By year: a drag that starts on one scrolls, and neither opens the year nor
    /// starts it (the screen tour's drag opened 2012 on iOS 18).
    @MainActor
    func testADragOnAYearRowScrollsAndOpensNothing() {
        let app = openChooserAtLargestText()
        let year = scrollToAYearRow(app)
        assertScrolledAndPickedNothing(app)  // the quick flicks that brought the row up picked nothing either
        XCTAssertNotNil(year, "a year's row is on screen with room to drag it up")
        guard let year else { return }
        let name = year.label
        let before = year.frame.minY
        fingerDrag(from: year)
        assertScrolledAndPickedNothing(app)
        let row = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertEqual(row.value as? String, "Months hidden", "the year stayed closed (\(name))")
        let after = row.frame.minY
        XCTAssertLessThan(after, before - 50, "the drag scrolled the sheet (row top \(before) to \(after))")
        // A tap still opens the year, and its Start still starts it.
        row.tap()
        XCTAssertTrue(waitForValue(row, "Months shown"), "a tap opens the year")
        let yearName = String(name.prefix(4))
        app.buttons["Start \(yearName)"].tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10), "Start closes the sheet")
        XCTAssertTrue(waitForLabel(app.buttons[AXID.deckChooser], containing: yearName), "and starts \(yearName)")
    }

    /// A press of most of a second, then a drag: how someone who stops to think scrolls. Started on a tile at the
    /// largest text size, it should scroll and pick nothing. It still picks the tile on the iOS 18.6 and 27.2
    /// Simulators (a known residual, see `cancelsWhenScrolled()`), so this skips while that holds.
    @MainActor
    func testALongPressThenDragOnATileScrollsAndPicksNothing() throws {
        try XCTSkipIf(SeededLaunch.longPressThenDragFires, SeededLaunch.longPressResidual)
        let app = openChooserAtLargestText()
        let tile = SeededLaunch.any(app, AXID.chooserBiggestVideos)
        XCTAssertTrue(tile.waitForExistence(timeout: 5) && tile.isHittable, "Biggest videos is on screen")
        let before = tile.frame.minY
        SeededLaunch.fingerDrag(from: tile, press: 0.8)
        assertScrolledAndPickedNothing(app)
        let after = tile.frame.minY
        XCTAssertLessThan(after, before - 50, "the drag scrolled the sheet (tile top \(before) to \(after))")
    }

    /// At the default size the usual gesture on this sheet is a pull down to close it, and it often starts on a tile.
    /// Whether the sheet springs back or closes, no deck is picked (the finger rests 0.05 s first).
    @MainActor
    func testPullingTheChooserDownFromATilePicksNothing() {
        pullTheChooserDown([(150, 0.05), (450, 0.05)])
    }

    /// The same pulls after a 0.8 s rest: the known residual, so this skips while it holds.
    @MainActor
    func testALongPressThenPullFromATilePicksNothing() throws {
        try XCTSkipIf(SeededLaunch.longPressThenDragFires, SeededLaunch.longPressResidual)
        pullTheChooserDown([(150, 0.8), (450, 0.8)])
    }

    @MainActor
    private func pullTheChooserDown(_ pulls: [(dy: CGFloat, press: TimeInterval)]) {
        let app = launch()
        XCTAssertNotNil(waitForCard(app))
        for pull in pulls {
            let chooser = app.buttons[AXID.deckChooser]
            if !SeededLaunch.any(app, AXID.chooserSheet).exists {
                chooser.tap()
                XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForExistence(timeout: 10))
            }
            let tile = SeededLaunch.any(app, AXID.chooserBiggestVideos)
            XCTAssertTrue(tile.waitForExistence(timeout: 5) && tile.isHittable, "Biggest videos is on screen")
            SeededLaunch.fingerDrag(from: tile, dy: pull.dy, press: pull.press)
            _ = SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 2)
            let deck = chooser.label
            XCTAssertTrue(deck.contains("Biggest first"), "a pull \(pull) from the tile picked a deck (now \(deck))")
        }
    }

    /// This audience presses slowly and a finger drifts: a press held 1.5 s without moving, and a tap that drifts a few
    /// points before it lifts, still pick the tile. A button that acted only from a tap gesture failed the slow press
    /// on iOS 18.6 (final review follow-up B1/B4), so the scroll workaround must leave both alone.
    @MainActor
    func testASlowPressAndADriftingTapStillPickATile() {
        let app = launch()
        XCTAssertNotNil(waitForCard(app))
        let chooser = app.buttons[AXID.deckChooser]
        chooser.tap()
        let surprise = SeededLaunch.any(app, AXID.chooserSurprise)
        XCTAssertTrue(surprise.waitForExistence(timeout: 10))
        surprise.press(forDuration: 1.5)
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10), "a 1.5 s press picks the tile")
        XCTAssertTrue(waitForLabel(chooser, containing: "Surprise me"), chooser.label)

        chooser.tap()
        let videos = SeededLaunch.any(app, AXID.chooserBiggestVideos)
        XCTAssertTrue(videos.waitForExistence(timeout: 10))
        let start = videos.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 4, dy: 3)), withVelocity: .slow,
                    thenHoldForDuration: 0.05)
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10), "a tap that drifts 5 pt picks the tile")
        XCTAssertTrue(waitForLabel(chooser, containing: "Biggest videos"), chooser.label)
    }

    @MainActor
    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists, element.value as? String == value { return true }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return false
    }

    /// Scrolls the chooser in short flicks until a closed year's row sits where a 200 pt drag up keeps it on screen.
    /// Flicks, not `swipeUp()`: at the largest text size one swipe can carry every row past that band.
    @MainActor
    private func scrollToAYearRow(_ app: XCUIApplication) -> XCUIElement? {
        let screen = app.windows.firstMatch.frame
        let band = (screen.minY + 300)...(screen.maxY - 80)
        let rows = app.buttons.matching(NSPredicate(format: "value == %@", "Months hidden"))
        for _ in 0..<20 {
            if let row = rows.allElementsBoundByIndex.first(where: { band.contains($0.frame.midY) }) { return row }
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)), withVelocity: .fast,
                        thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1)
        }
        return nil
    }

    /// Opens Choose what to look at from the Biggest first deck at the largest text size, where the sheet scrolls.
    @MainActor
    private func openChooserAtLargestText() -> XCUIApplication {
        let app = launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertNotNil(waitForCard(app))
        let chooser = app.buttons[AXID.deckChooser]
        XCTAssertTrue(chooser.label.contains("Biggest first"), chooser.label)
        chooser.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForExistence(timeout: 10))
        return app
    }

    /// 200 pt up from the middle of `element`, at a finger's pace, resting a moment before the finger lifts.
    @MainActor
    private func fingerDrag(from element: XCUIElement) { SeededLaunch.fingerDrag(from: element) }

    /// After a drag in the chooser: the sheet is still open and the deck is still Biggest first. Checked in that order,
    /// before anything in the sheet is read, and each message says which deck is in use now.
    @MainActor
    private func assertScrolledAndPickedNothing(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let open = SeededLaunch.any(app, AXID.chooserSheet).exists
        let deck = app.buttons[AXID.deckChooser].label
        XCTAssertTrue(open, "the sheet stays open (it closed; the deck is now \(deck))", file: file, line: line)
        XCTAssertTrue(deck.contains("Biggest first"), "and no deck was picked (the deck is now \(deck))", file: file, line: line)
    }

    /// Even in a scrolling deck (the largest text sizes) the delete list is reached from the deck's own control, not
    /// from a bar, and the control is in reach wherever Delete is: straight under Delete and Keep, above Skip. Under
    /// Skip and See it bigger it sat at the foot of a page that jumps back to the picture at every card.
    @MainActor
    func testCheckAndDeleteShowsInAScrollingDeckAndNoBarDoes() {
        let app = launch(extra: ["-uitest-add-largest", "1", "-UIPreferredContentSizeCategoryName",
                                 "UICTContentSizeCategoryAccessibilityXL"])
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 30), "on the deck")
        let control = app.buttons[AXID.deckCheckAndDelete]
        XCTAssertTrue(control.waitForExistence(timeout: 60))
        XCTAssertTrue(control.label.hasPrefix("Check and delete · 1 item · "), control.label)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: AXID.deleteBar).firstMatch.exists,
                       "the deck shows no delete bar")
        // Scroll, in short drags in the margin beside the card, until Delete sits in the upper two thirds of the
        // screen, where a person looking at it is.
        let delete = app.buttons[AXID.deckDelete]
        let keep = app.buttons[AXID.deckKeep]
        let screen = app.windows.firstMatch.frame
        for _ in 0..<12 where !(delete.isHittable && delete.frame.maxY <= screen.minY + screen.height * 2 / 3) {
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.7))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -150)), withVelocity: .slow,
                        thenHoldForDuration: 0.1)
            Thread.sleep(forTimeInterval: 0.8)
        }
        XCTAssertTrue(delete.isHittable && delete.frame.maxY <= screen.minY + screen.height * 2 / 3,
                      "Delete is in view (\(delete.frame))")
        XCTAssertTrue(control.isHittable, "Check and delete is in reach with Delete (\(control.frame), Delete \(delete.frame))")
        XCTAssertLessThanOrEqual(control.frame.maxY, screen.maxY, "and wholly on screen")
        let skip = app.buttons[AXID.deckSkip]
        XCTAssertGreaterThan(control.frame.minY, max(delete.frame.maxY, keep.frame.maxY), "under Delete and Keep")
        XCTAssertLessThan(control.frame.maxY, skip.frame.minY, "above Skip")
    }

    /// At the largest text sizes the card sits in a scrolling page: a drag up that starts on the photo scrolls it and
    /// decides nothing.
    @MainActor
    func testADragUpOnTheCardScrollsTheLargeTextDeck() {
        let app = launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        XCTAssertNotNil(waitForCard(app), "the first card, once the scan has settled its count")
        let card = SeededLaunch.any(app, AXID.deckCard)
        let delete = app.buttons[AXID.deckDelete]
        let (label, before) = (card.label, delete.frame.minY)
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -150)), withVelocity: .slow,
                    thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertLessThan(delete.frame.minY, before - 60, "the page scrolled")
        XCTAssertEqual(card.label, label, "the same photo is still up")
    }

    /// While the first scan runs the caption says so, and when it ends the count takes its place without moving the
    /// header (Ruling 61). `-uitest-paced-scan` slows the seeded scan down.
    @MainActor
    func testScanCaption() {
        let app = launch(extra: ["-uitest-paced-scan", "1.5"])
        let caption = SeededLaunch.any(app, AXID.deckPosition)
        let marker = SeededLaunch.any(app, AXID.debugLibrary)
        XCTAssertTrue(caption.waitForExistence(timeout: 15))
        XCTAssertTrue(marker.label.hasSuffix("scanning"), "the scan is still running")
        XCTAssertEqual(caption.label, "Still finding your biggest items…")
        let menu = app.buttons[AXID.deckMenu]
        let chooser = app.buttons[AXID.deckChooser]
        let undo = app.buttons[AXID.deckUndo]
        let before = [menu.frame, chooser.frame, undo.frame]
        let captionBefore = caption.frame
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline, SeededLaunch.position(caption.label) == nil { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertNotNil(SeededLaunch.position(caption.label), "the count replaces the caption: \(caption.label)")
        XCTAssertTrue(marker.label.hasSuffix("done"), "and only once the scan is over: \(marker.label)")
        XCTAssertEqual([menu.frame, chooser.frame, undo.frame], before, "the header did not move")
        // The words differ in length, so the caption's own frame does; it stays centred on the same line.
        XCTAssertEqual(caption.frame.midX, captionBefore.midX, accuracy: 1)
        XCTAssertEqual(caption.frame.minY, captionBefore.minY, accuracy: 0.5)
    }
}
