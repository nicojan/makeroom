import XCTest

final class PreviewUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func openFirstRow(_ app: XCUIApplication) {
        let row = app.descendants(matching: .any).matching(identifier: "row.info").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 10))
    }

    @MainActor
    func testPreviewPagesAndDeleteAddsToList() {
        let launched = SeededLaunch.launch(testCase: self)
        let app = launched.app
        openFirstRow(app)
        let position = SeededLaunch.any(app, AXID.previewPosition)
        XCTAssertEqual(SeededLaunch.position(position.label)?.index, 1)
        XCTAssertEqual(SeededLaunch.position(position.label)?.count, launched.total)
        SeededLaunch.any(app, AXID.previewPager).swipeLeft()
        XCTAssertEqual(SeededLaunch.position(position.label)?.index, 2, "paged to the next item in list order")
        XCTAssertFalse(SeededLaunch.listSummary(app).exists)
        let delete = SeededLaunch.button(app, AXID.previewDelete)
        XCTAssertGreaterThanOrEqual(delete.frame.height, 44)
        delete.tap()
        let summary = SeededLaunch.listSummary(app)
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.hasPrefix("Delete list: 1 item"), summary.label)
        XCTAssertEqual(SeededLaunch.button(app, AXID.previewDelete).label, "On list")
        XCTAssertTrue(SeededLaunch.button(app, "undo.button").waitForExistence(timeout: 5), "adding from Preview can be undone")
        SeededLaunch.button(app, "undo.button").tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: SeededLaunch.listSummary(app))
        waitForExpectations(timeout: 10)
    }

    @MainActor
    func testPreviewOpensOnTheRowThatWasTapped() {
        let app = SeededLaunch.launch(testCase: self).app
        let rows = app.descendants(matching: .any).matching(identifier: "row.info")
        XCTAssertTrue(rows.element(boundBy: 3).waitForExistence(timeout: 10))
        rows.element(boundBy: 3).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 10))
        XCTAssertEqual(SeededLaunch.position(SeededLaunch.any(app, AXID.previewPosition).label)?.index, 4)
    }

    @MainActor
    func testPreviewKeepThenCloseKeepsPlace() {
        let launched = SeededLaunch.launch(testCase: self)
        let app = launched.app
        openFirstRow(app)
        SeededLaunch.button(app, AXID.previewKeep).tap()
        XCTAssertTrue(app.staticTexts["Kept 1 item"].waitForExistence(timeout: 5))
        SeededLaunch.button(app, AXID.previewClose).tap()
        XCTAssertFalse(SeededLaunch.any(app, AXID.previewScreen).waitForExistence(timeout: 2))
    }

    @MainActor
    func testPreviewInfoShowsSizeAndNoLocation() {
        let app = SeededLaunch.launch(testCase: self).app
        openFirstRow(app)
        SeededLaunch.button(app, AXID.previewInfoButton).tap()
        let info = SeededLaunch.any(app, AXID.previewInfo)
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Size"].exists)
        XCTAssertTrue(app.staticTexts["Date"].exists)
        XCTAssertFalse(app.staticTexts["Place"].exists)
        XCTAssertFalse(app.staticTexts["Location"].exists)
    }

    @MainActor
    func testPreviewFailedLoadOffersTryAgain() {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-fail-loads"], testCase: self).app
        openFirstRow(app)
        XCTAssertTrue(app.staticTexts.matching(identifier: AXID.previewLoadFailed).firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts.matching(identifier: AXID.previewLoadFailed).firstMatch.label, "Couldn't load")
        let retry = SeededLaunch.button(app, AXID.previewRetry)
        XCTAssertTrue(retry.exists)
        XCTAssertEqual(retry.label, "Try again")
        retry.tap()
        XCTAssertTrue(app.staticTexts.matching(identifier: AXID.previewLoadFailed).firstMatch.waitForExistence(timeout: 10), "still offline, still offered")
    }
}
