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
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSkipFavourites).exists)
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

    /// A drag that starts on a tile scrolls Choose what to look at and picks nothing: at the largest text sizes the
    /// tiles fill the sheet, so almost every scroll starts on one. The drag moves at a finger's pace: XCUITest's default
    /// press-and-drag jumps to its end in a few events, which the scroll view never takes for a scroll, and the tile
    /// takes it for a tap (the screen tour's scroll on an iPhone SE picked a deck that way; `swipeUp()` does not).
    @MainActor
    func testADragOnATileScrollsAndPicksNothing() {
        let app = launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertNotNil(waitForCard(app))
        let chooser = app.buttons[AXID.deckChooser]
        XCTAssertTrue(chooser.label.contains("Biggest first"), chooser.label)
        chooser.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).waitForExistence(timeout: 10))
        let tile = SeededLaunch.any(app, AXID.chooserBiggestVideos)
        XCTAssertTrue(tile.waitForExistence(timeout: 5) && tile.isHittable, "Biggest videos is on screen")
        let before = tile.frame.minY
        let start = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -200)), withVelocity: .slow,
                    thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(SeededLaunch.any(app, AXID.chooserSheet).exists, "the sheet stays open")
        XCTAssertLessThan(tile.frame.minY, before - 50, "the drag scrolled the sheet")
        XCTAssertTrue(app.buttons[AXID.deckChooser].label.contains("Biggest first"), "and picked no deck")
    }

    /// Even in a scrolling deck (the largest text sizes) the delete list is reached from the deck's own control, not
    /// from a bar.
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
