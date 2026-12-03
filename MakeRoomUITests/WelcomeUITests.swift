import XCTest

/// Each test resets the Photos permission so the real system prompt appears, and gives access back in
/// tearDown so the other UI test classes (which need it) do not depend on the order the classes run in.
@MainActor
final class WelcomeUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    /// Set when our own code tapped the intended prompt button, so a pass cannot come from XCTest's
    /// default interruption handler (which denies by itself).
    private final class TapRecord { var tapped = false }

    override func setUp() {
        continueAfterFailure = false
    }

    /// Registers the clean-up that gives Photos access back; call it first in every test.
    private func restoreAccessWhenDone() {
        addTeardownBlock { [self] in
            let app = launchFresh()
            XCTAssertTrue(continueAndAnswer(app, with: "Allow Full Access"), "teardown must give Photos access back")
            app.terminate()
        }
    }

    private func launchFresh() -> XCUIApplication {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    /// Taps Continue and answers the system prompt with `label`. The monitor covers the case where XCTest
    /// meets the alert while the tap is still in flight; the fallback taps it directly. Returns whether
    /// one of the two really tapped `label`.
    private func continueAndAnswer(_ app: XCUIApplication, with label: String) -> Bool {
        let record = TapRecord()
        let monitor = addUIInterruptionMonitor(withDescription: "Photos prompt") { alert in
            let choice = alert.buttons[label].firstMatch
            guard choice.exists else { return false }
            choice.tap()
            record.tapped = true
            return true
        }
        defer { removeUIInterruptionMonitor(monitor) }
        let button = app.buttons["welcome.continue"]
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        if !record.tapped {
            let choice = springboard.alerts.buttons[label].firstMatch
            // iOS takes about 2 s to show its prompt after Continue, longer when the Mac is busy (3 s once failed
            // in a full run). Waiting longer loosens nothing: our own code must still tap the button.
            if choice.waitForExistence(timeout: 10) {
                choice.tap()
                record.tapped = true
            }
        }
        return record.tapped
    }

    /// Ruling 58.4: the title, one line saying to tap Allow Full Access, the picture of the prompt, and Continue.
    func testFirstRunShowsAShortWelcome() {
        restoreAccessWhenDone()
        let app = launchFresh()
        XCTAssertTrue(app.otherElements["screen.welcome"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Welcome to Make Room"].exists)
        XCTAssertTrue(app.staticTexts["Next, your iPhone will ask about access to your photos. Tap Allow Full Access so the app can see your whole library."].exists)
        let picture = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Picture of the question your iPhone will ask")).firstMatch
        XCTAssertTrue(picture.exists, "the picture of the prompt stays")
        XCTAssertFalse(app.staticTexts["Your photos stay on your iPhone. Nothing is sent anywhere."].exists, "the privacy line lives in Settings")
        XCTAssertFalse(app.staticTexts["See which photos and videos take up the most iCloud space, and choose what to delete."].exists)
        let button = app.buttons["welcome.continue"]
        XCTAssertEqual(button.label, "Continue")
        XCTAssertGreaterThanOrEqual(button.frame.height, 56)
        XCTAssertFalse(app.tabBars.buttons["Home"].exists)
    }

    /// Ruling 58.3: the first run ends in a Biggest first deck, and closing it lands on Home.
    func testAllowFullAccessOpensBiggestFirstDeckThenHome() {
        restoreAccessWhenDone()
        let app = launchFresh()
        XCTAssertTrue(continueAndAnswer(app, with: "Allow Full Access"), "the test must tap Allow Full Access itself")
        let deck = app.descendants(matching: .any).matching(identifier: "deck.screen").firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 30), "the first run opens a deck")
        let title = app.descendants(matching: .any).matching(identifier: "deck.position").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(title.label.hasPrefix("Biggest first"), "it is Biggest first: \(title.label)")
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        app.buttons["deck.close"].firstMatch.tap()
        let home = app.tabBars.buttons["Home"]
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        let selected = NSPredicate(format: "isSelected == true")
        expectation(for: selected, evaluatedWith: home)
        waitForExpectations(timeout: 10)
    }

    func testDontAllowShowsOpenSettings() {
        restoreAccessWhenDone()
        let app = launchFresh()
        XCTAssertTrue(continueAndAnswer(app, with: "Don’t Allow"), "the test must tap Don’t Allow itself")
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.tabBars.buttons["Home"].exists)
    }
}
