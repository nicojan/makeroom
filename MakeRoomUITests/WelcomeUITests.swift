import XCTest

/// Each test resets the Photos permission so the real system prompt appears.
final class WelcomeUITests: XCTestCase {
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launchFresh() -> XCUIApplication {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    /// Taps Continue and answers the system prompt with `label`. The monitor covers the case where XCTest
    /// meets the alert while the tap is still in flight (its default handler would answer "Don’t Allow").
    @MainActor
    private func continueAndAnswer(_ app: XCUIApplication, with label: String) {
        let monitor = addUIInterruptionMonitor(withDescription: "Photos prompt") { alert in
            let choice = alert.buttons[label]
            guard choice.exists else { return false }
            choice.tap()
            return true
        }
        defer { removeUIInterruptionMonitor(monitor) }
        let button = app.buttons["welcome.continue"]
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        // Usually the monitor answers during the tap. If not, answer the alert directly.
        let choice = springboard.alerts.buttons[label].firstMatch
        if choice.waitForExistence(timeout: 3) { choice.tap() }
    }

    @MainActor
    private func systemButton(_ label: String) -> XCUIElement {
        let candidates = [springboard.alerts.buttons[label].firstMatch, springboard.buttons[label].firstMatch]
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if let hit = candidates.first(where: { $0.exists }) { return hit }
            Thread.sleep(forTimeInterval: 0.3)
        }
        let seen = springboard.buttons.allElementsBoundByIndex.map(\.label)
        XCTFail("No system button \(label). Seen: \(seen)\n\(springboard.debugDescription)")
        return candidates[0]
    }

    @MainActor
    func testFirstRunShowsWelcomeAndPrivacyLine() {
        let app = launchFresh()
        XCTAssertTrue(app.otherElements["screen.welcome"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Your photos stay on your iPhone. Nothing is sent anywhere."].exists)
        let button = app.buttons["welcome.continue"]
        XCTAssertEqual(button.label, "Continue")
        XCTAssertGreaterThanOrEqual(button.frame.height, 56)
        XCTAssertFalse(app.tabBars.buttons["Home"].exists)
    }

    @MainActor
    func testAllowFullAccessLeadsToHome() {
        let app = launchFresh()
        continueAndAnswer(app, with: "Allow Full Access")
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 30))
    }

    @MainActor
    func testDontAllowShowsOpenSettings() {
        let app = launchFresh()
        continueAndAnswer(app, with: "Don’t Allow")
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.tabBars.buttons["Home"].exists)
    }
}
