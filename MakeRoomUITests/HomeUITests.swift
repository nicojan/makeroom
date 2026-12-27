import XCTest

/// Your space (Menu on the deck), which holds what Home used to: the totals, the library rows and Recently Deleted.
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
        let menu = app.buttons[AXID.deckMenu]
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline, !menu.exists {
            SeededLaunch.answerSetupPrompts(springboard)
            Thread.sleep(forTimeInterval: 0.5)
        }
        SeededLaunch.openYourSpace(app)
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

    /// Your space holds no "biggest items" rows and no Start here card: the deck is where the biggest things are.
    @MainActor
    func testYourSpaceHasNoBiggestItemsRows() {
        let app = launch()
        XCTAssertTrue(app.descendants(matching: .any)["home.headline"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.navigationBars["Your space"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home.startHere"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home.win.0.text"].exists)
        // Over 128 characters, too long for a plain identifier query.
        let reassurance = NSPredicate(format: "label BEGINSWITH %@", "Nothing gets deleted until you check your delete list")
        XCTAssertTrue(app.staticTexts.matching(reassurance).firstMatch.exists)
        XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(SeededLaunch.button(app, AXID.yourSpaceKept)), 44)
        XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(SeededLaunch.button(app, AXID.yourSpaceSettings)), 44)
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

    /// Without a Shared Library the big number says it all: a second card would only repeat it.
    @MainActor
    func testTheTotalIsSaidOnceWithoutASharedLibrary() {
        let app = launch()
        XCTAssertTrue(app.descendants(matching: .any)["home.headline"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.descendants(matching: .any)["home.row.own"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home.row.shared"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home.roleQuestion"].exists)
    }

    @MainActor
    func testBothLibrariesShowWithASharedLibrary() {
        let app = launch(extra: ["-uitest-shared-others", "3"])
        XCTAssertTrue(app.descendants(matching: .any)["home.headline"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.descendants(matching: .any)["home.row.own"].waitForExistence(timeout: 10))
        let shared = app.descendants(matching: .any)["home.row.shared"]
        XCTAssertTrue(shared.exists)
        // Over the rows once the scan is done: under them, the delete bar covered the role question's answers.
        XCTAssertLessThan(shared.frame.maxY, app.buttons["yourSpace.kept"].firstMatch.frame.minY)
    }
}
