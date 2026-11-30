import XCTest

/// Needs the Simulator with Photos access already granted (scripts/test.sh does that). The seeded library
/// has no Shared Library, so the Shared row and the role question must not show.
final class HomeUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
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
        // 12 photos and 3 videos. The saved shortcut "Test videos" matches the 3 videos only, so an
        // unfiltered Biggest (15 items) would not match the row's count.
        let app = launch(seed: "12:3", extra: ["-uitest-video-shortcut"])
        let show = app.buttons["Show Test videos"]
        XCTAssertTrue(show.waitForExistence(timeout: 60))
        XCTAssertGreaterThanOrEqual(show.frame.height, 44)
        let rowText = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Test videos'")).firstMatch
        XCTAssertTrue(rowText.waitForExistence(timeout: 5))
        let rowCount = leadingNumber(rowText.label)
        XCTAssertEqual(rowCount, 3, rowText.label)
        show.tap()
        let biggest = app.tabBars.buttons["Biggest"]
        let selected = NSPredicate(format: "isSelected == true")
        expectation(for: selected, evaluatedWith: biggest)
        waitForExpectations(timeout: 10)
        let line = app.descendants(matching: .any)["biggest.matchLine"]
        XCTAssertTrue(line.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(line.label.contains(" · "), line.label)  // "3 items · 12.0 MB"
        XCTAssertEqual(leadingNumber(line.label), rowCount, line.label)
    }

    private func leadingNumber(_ text: String) -> Int? {
        text.range(of: #"\d+(?= items?)"#, options: .regularExpression).flatMap { Int(text[$0]) }
    }

    @MainActor
    func testBiggestItemsRowOpensTheSameCount() {
        let app = launch(seed: "12:3")
        let text = app.descendants(matching: .any)["home.win.0.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 60))
        let rowCount = leadingNumber(text.label)
        XCTAssertNotNil(rowCount)
        app.buttons["home.win.0.show"].tap()
        let line = app.descendants(matching: .any)["biggest.matchLine"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertEqual(leadingNumber(line.label), rowCount, line.label)
    }

    @MainActor
    func testPlanSizeShowsLeftOrOver() {
        let app = launch(extra: ["-uitest-cloud-photos", "on"])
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
    func testNoPlanWhenPhotosStayOnThePhone() {
        let app = launch(extra: ["-uitest-cloud-photos", "off"])
        let headline = app.descendants(matching: .any)["home.headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 30))
        XCTAssertTrue(headline.label.hasPrefix("On this iPhone"), headline.label)
        XCTAssertFalse(app.buttons["home.plan"].exists)
        XCTAssertFalse(app.staticTexts["home.planStatus"].exists)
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
