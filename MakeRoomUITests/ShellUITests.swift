import XCTest

/// Needs the Simulator with Photos access already granted (scripts/test.sh does that). A reset asks the
/// system to delete earlier seeded assets, so the helper confirms that one prompt and nothing else.
final class ShellUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-uitest-reset", "-uitest-seed", "6:2", "-uitest-no-swipe-hint"] + extra
        app.launch()
        let home = app.tabBars.buttons["Home"]
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline, !home.exists {
            let confirm = springboard.alerts.buttons["Delete"]
            if confirm.exists { confirm.tap() }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return app
    }

    @MainActor
    func testTabsAndDeleteBarAppearAfterAdding() {
        let plain = launch()
        XCTAssertTrue(plain.tabBars.buttons["Home"].exists)
        XCTAssertTrue(plain.tabBars.buttons["Biggest"].exists)
        XCTAssertTrue(plain.tabBars.buttons["One by one"].exists)
        XCTAssertFalse(plain.buttons["deleteBar.open"].waitForExistence(timeout: 3), "bar must be hidden when the list is empty")
        plain.terminate()

        let app = launch(extra: ["-uitest-add-largest", "1"])
        let summary = app.staticTexts["deleteBar.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 60))
        XCTAssertTrue(summary.label.hasPrefix("Delete list: 1 item "), summary.label)
        XCTAssertEqual(app.buttons["deleteBar.open"].label, "Check and delete")
        XCTAssertGreaterThanOrEqual(app.buttons["deleteBar.open"].frame.height, 44)
        // Full width (Ruling 63: as a bottom bar it once shrank to its content). On a phone-width screen the line and
        // the button do not fit on one row, so the button sits under the line and spans the bar.
        let bar = SeededLaunch.any(app, AXID.deleteBar)
        let open = app.buttons["deleteBar.open"]
        XCTAssertGreaterThan(bar.frame.width, app.frame.width * 0.85, "bar \(bar.frame)")
        if open.frame.midY > summary.frame.maxY {
            XCTAssertGreaterThan(open.frame.width, bar.frame.width * 0.8, "a stacked button spans the bar: \(open.frame)")
        }
    }
}
