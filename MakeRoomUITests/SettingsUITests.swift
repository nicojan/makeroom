import XCTest

final class SettingsUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func openSettings(_ extra: [String]) -> XCUIApplication {
        let app = SeededLaunch.launch(extraArguments: extra, testCase: self).app
        SeededLaunch.openYourSpace(app)
        let gear = SeededLaunch.button(app, AXID.yourSpaceSettings)
        XCTAssertTrue(gear.waitForExistence(timeout: 20))
        gear.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.settingsScreen).waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    func testSettingsClearDeleteList() {
        let app = openSettings(["-uitest-add-largest", "2"])
        let clear = app.buttons[AXID.settingsClearList]
        XCTAssertTrue(clear.waitForExistence(timeout: 10))
        clear.tap()
        // Asks first: nothing changes until the person says yes.
        let sure = app.alerts.buttons["Clear delete list"]
        XCTAssertTrue(sure.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.alerts.staticTexts["Clear your delete list?"].exists)
        sure.tap()
        app.buttons[AXID.settingsClose].tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: SeededLaunch.any(app, AXID.deleteBar))
        waitForExpectations(timeout: 15)
    }

    @MainActor
    func testSettingsKeepsListWhenClearingIsCancelled() {
        let app = openSettings(["-uitest-add-largest", "2"])
        app.buttons[AXID.settingsClearList].tap()
        let cancel = app.alerts.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        app.buttons[AXID.settingsClose].tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deleteBar).waitForExistence(timeout: 10))
    }

    /// With nothing on either list, Clear and Reset are not shown at all: greyed out they read as empty rows (Ruling 63).
    @MainActor
    func testSettingsHidesClearingWhenThereIsNothingToClear() {
        let app = openSettings([])
        XCTAssertTrue(app.buttons[AXID.settingsRescan].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons[AXID.settingsClearList].exists)
        XCTAssertFalse(app.buttons[AXID.settingsResetKept].exists)
    }

    /// Settings is a long list that only draws the rows on screen, so scroll until the row exists.
    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists
    }

    @MainActor
    func testSettingsStatesPrivacyInPlainWordsAndNoListOfTicks() {
        let app = openSettings([])
        XCTAssertTrue(scrollTo(app.staticTexts["No data leaves your iPhone"], in: app), "the privacy line shows")
        XCTAssertTrue(scrollTo(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version'")).firstMatch, in: app))
        // At the end of the page, where the list was: everything works here, so there is nothing to list.
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'What Make Room can'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Can '")).firstMatch.exists)
        let bad = NSPredicate(format: "label CONTAINS[c] 'organizer' OR label CONTAINS[c] 'scope'")
        XCTAssertEqual(app.staticTexts.matching(bad).count, 0)
    }
}
