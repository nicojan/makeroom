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

    @MainActor
    func testDeleteBarAppearsAfterAddingInAScrollingDeck() {
        // The delete bar keeps its old rules on the deck screen until it gives way to the deck's own control: hidden
        // in a pinned deck (Ruling 62), shown in a scrolling one (the largest text sizes).
        let app = launch(extra: ["-uitest-add-largest", "1", "-UIPreferredContentSizeCategoryName",
                                 "UICTContentSizeCategoryAccessibilityXL"])
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 30), "on the deck")
        let summary = app.staticTexts[AXID.deleteBarSummary]
        XCTAssertTrue(summary.waitForExistence(timeout: 60))
        XCTAssertTrue(summary.label.hasPrefix("Delete list: 1 item "), summary.label)
        XCTAssertEqual(app.buttons[AXID.deleteBarOpen].label, "Check and delete")
    }
}
