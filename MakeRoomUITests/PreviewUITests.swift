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
        let keep = SeededLaunch.button(app, AXID.previewKeep)
        XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(delete), 44)
        // Delete on the left, Keep on the right, on one row, as in a deck (Ruling 63).
        XCTAssertLessThan(delete.frame.midX, keep.frame.midX, "Delete sits left of Keep, as in a deck")
        XCTAssertEqual(delete.frame.midY, keep.frame.midY, accuracy: 2)
        let before = (delete.frame, keep.frame)
        delete.tap()
        XCTAssertTrue(SeededLaunch.button(app, "undo.button").waitForExistence(timeout: 5), "adding from Preview can be undone")
        XCTAssertEqual(SeededLaunch.button(app, AXID.previewDelete).label, "On list")
        // The toast and the delete list must not lift Delete and Keep under the finger (Ruling 63).
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(SeededLaunch.button(app, AXID.previewDelete).frame, before.0, "Delete moved after the first Delete")
        XCTAssertEqual(SeededLaunch.button(app, AXID.previewKeep).frame, before.1, "Keep moved after the first Delete")
        let preview = SeededLaunch.any(app, AXID.previewScreen)
        XCTAssertFalse(preview.descendants(matching: .any).matching(identifier: AXID.deleteBar).firstMatch.exists,
                       "no delete bar inside Preview")
        let toast = SeededLaunch.button(app, "undo.button")
        XCTAssertLessThan(toast.frame.midY, app.frame.midY, "the toast floats at the top, over the picture")
        toast.tap()
        let back = NSPredicate(format: "label == %@", "Delete")
        expectation(for: back, evaluatedWith: SeededLaunch.button(app, AXID.previewDelete))
        waitForExpectations(timeout: 10)
        SeededLaunch.button(app, AXID.previewClose).tap()
        XCTAssertFalse(SeededLaunch.listSummary(app).waitForExistence(timeout: 2), "Undo took it back off the list")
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

    /// At the largest text size each detail's value goes under its name, and a value that wraps (the date) lines up on
    /// the left under it, not on the right (Ruling 65). Read from the pixels: the wrapped value's frame is the same
    /// either way.
    @MainActor
    func testDetailsLineUpOnTheLeftAtTheLargestTextSize() {
        let app = SeededLaunch.launch(extraArguments: ["-UIPreferredContentSizeCategoryName",
                                                       "UICTContentSizeCategoryAccessibilityXXXL"], testCase: self).app
        openFirstRow(app)
        SeededLaunch.button(app, AXID.previewInfoButton).tap()
        let info = SeededLaunch.any(app, AXID.previewInfo)
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        let name = app.staticTexts["Date"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)  // the sheet has finished rising
        // The value is the text just under its name.
        let value = app.staticTexts.allElementsBoundByIndex
            .filter { $0.exists && $0.frame.minY > name.frame.midY && $0.frame.height > 0 }
            .min { $0.frame.minY < $1.frame.minY }
        guard let value else { return XCTFail("no value under Date") }
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = "details AccessibilityXXXL"
        shot.lifetime = .keepAlways
        add(shot)
        // Inside the row's card only: from iOS 26 the sheet floats with margins and rounded bottom corners, and the
        // picture shows beside and under them; the home indicator sits at the very bottom.
        let margin = name.frame.minX - 8
        let bottom = min(value.frame.maxY + 2, app.frame.height - 40)
        let rect = CGRect(x: margin, y: name.frame.minY - 2, width: app.frame.width - 2 * margin,
                          height: bottom - name.frame.minY + 2)
        let lines = InkLines.lines(in: screenshot, rect: rect,
                                   background: CGPoint(x: name.frame.minX - 6, y: name.frame.midY))
        let lefts = lines.map(\.left)
        let measured = XCTAttachment(string: "line left edges (pt): \(lefts)")
        measured.lifetime = .keepAlways
        add(measured)
        XCTAssertGreaterThanOrEqual(lines.count, 3, "the name and a value that wraps to two lines or more (\(value.label)): \(lines)")
        let spread = (lefts.max() ?? 0) - (lefts.min() ?? 0)
        XCTAssertLessThanOrEqual(spread, 8, "every line starts at the same left edge: \(lefts)")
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
