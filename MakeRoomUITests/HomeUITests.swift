import XCTest

/// Needs the Simulator with Photos access already granted (scripts/test.sh does that). The seeded library
/// has no Shared Library, so the Shared row and the role question must not show.
final class HomeUITests: XCTestCase {
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(seed: String = "6:2", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-uitest-reset", "-uitest-seed", seed] + extra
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
    func testHeadlineShowsSeededTotal() {
        let app = launch()
        let headline = app.descendants(matching: .any)["home.headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 30))
        let predicate = NSPredicate(format: "label CONTAINS 'MB' OR label CONTAINS 'GB'")
        expectation(for: predicate, evaluatedWith: headline)
        waitForExpectations(timeout: 60)
    }

    @MainActor
    func testWinRowOpensBiggestFiltered() {
        // 12 photos and 3 videos is enough for the "biggest items" row, which opens a filtered Biggest.
        let app = launch(seed: "12:3")
        let show = app.buttons["home.win.0.show"]
        XCTAssertTrue(show.waitForExistence(timeout: 60))
        XCTAssertGreaterThanOrEqual(show.frame.height, 44)
        show.tap()
        XCTAssertTrue(app.tabBars.buttons["Biggest"].isSelected)
        let line = app.descendants(matching: .any)["biggest.matchLine"]
        XCTAssertTrue(line.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(line.label.contains("match"), line.label)
    }

    @MainActor
    func testPlanSizeShowsLeftOrOver() {
        let app = launch()
        let plan = app.buttons["home.plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 30))
        plan.tap()
        app.buttons["50 GB"].tap()
        let status = app.staticTexts["home.planStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("left"), status.label)
        XCTAssertTrue(app.staticTexts["Photos only. Other iCloud data also counts."].exists)
    }

    @MainActor
    func testNoSharedRowWithoutSharedLibrary() {
        let app = launch()
        XCTAssertTrue(app.descendants(matching: .any)["home.headline"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.descendants(matching: .any)["home.row.own"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home.row.shared"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home.roleQuestion"].exists)
    }
}
