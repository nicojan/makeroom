import XCTest

/// The delete list, the two confirmations and the Done screen, on the seeded Simulator library only.
/// The second confirmation is iOS's own alert, answered through Springboard.
final class DeleteFlowUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    private static let allow = "Delete"
    private static let refuse = "Don’t Allow"

    override func setUp() { continueAfterFailure = false }

    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    @MainActor
    private func launch(_ extra: [String]) -> (app: XCUIApplication, total: Int) {
        let result = SeededLaunch.launch(extraArguments: extra, testCase: self)
        return (result.app, result.total)
    }

    /// The deck's pinned buttons leave the delete bar out (Ruling 62), so the list opens from the bar in Your space.
    @MainActor
    private func openList(_ app: XCUIApplication, expecting count: Int) {
        SeededLaunch.openYourSpace(app)
        let open = SeededLaunch.button(app, AXID.deleteBarOpen)
        XCTAssertTrue(open.waitForExistence(timeout: 30), "the delete list bar shows")
        open.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deleteCheck).waitForExistence(timeout: 10))
        let header = SeededLaunch.any(app, AXID.deleteListHeader)
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertTrue(header.label.hasPrefix("\(count) item"), header.label)
    }

    @MainActor
    private func tapDelete(_ app: XCUIApplication) {
        let delete = SeededLaunch.button(app, AXID.deleteListDelete)
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.confirmSheet).waitForExistence(timeout: 15), "confirmation 1 shows")
    }

    /// Polls until `done`, answering the system alert with `button` when it shows.
    @MainActor
    private func waitAnswering(_ button: String, timeout: TimeInterval = 90, until done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let candidate = springboard.alerts.buttons[button]
            if candidate.exists { candidate.tap() }
            if done() { return true }
            Thread.sleep(forTimeInterval: 0.4)
        }
        return done()
    }

    /// How many items the library holds, read on the deck once Your space is closed.
    @MainActor
    private func matchCount(_ app: XCUIApplication) -> Int? {
        let close = SeededLaunch.button(app, AXID.yourSpaceClose)
        if close.exists && close.isHittable {
            close.tap()
            _ = SeededLaunch.any(app, AXID.yourSpaceSheet).waitForNonExistence(timeout: 10)
        }
        return SeededLaunch.libraryCount(app)
    }

    /// Ruling 64: the Recently Deleted sentence is never cut off behind the buttons. On an iPhone SE the half-height
    /// sheet hid its end; the sheet now grows to full height when its words do not fit. Means most on a small screen.
    @MainActor
    func testTheConfirmationShowsAllItsWordsAboveTheButtons() {
        let (app, _) = launch(["-uitest-add-largest", "2"])
        openList(app, expecting: 2)
        tapDelete(app)
        let body = SeededLaunch.any(app, AXID.confirmBody)
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)  // the sheet settles, and grows if it has to
        let move = SeededLaunch.button(app, AXID.confirmMove)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "confirmation"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertLessThanOrEqual(body.frame.maxY, move.frame.minY + 0.5, "the sentence ends above the buttons (\(body.frame) vs \(move.frame))")
        SeededLaunch.button(app, AXID.confirmCancel).tap()
    }

    @MainActor
    func testDeleteFlowMovesItemsAfterTwoConfirmations() {
        let (app, total) = launch(["-uitest-add-largest", "2"])
        openList(app, expecting: 2)
        tapDelete(app)
        let title = SeededLaunch.any(app, AXID.confirmTitle)
        XCTAssertTrue(title.label.contains("Move 2 items"), title.label)
        XCTAssertTrue(title.label.contains("Recently Deleted"), title.label)
        SeededLaunch.button(app, AXID.confirmMove).tap()
        let done = SeededLaunch.any(app, AXID.doneTitle)
        XCTAssertTrue(waitAnswering(Self.allow) { done.exists }, "the Done screen shows after iOS's alert")
        XCTAssertTrue(done.label.contains("2 items moved to Recently Deleted"), done.label)
        XCTAssertTrue(SeededLaunch.button(app, AXID.openPhotos).exists, "the Open Photos button is on Done")
        SeededLaunch.button(app, AXID.doneClose).tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.yourSpaceSheet).waitForExistence(timeout: 10), "back in Your space")
        let barGone = NSPredicate(format: "exists == false")
        expectation(for: barGone, evaluatedWith: SeededLaunch.any(app, AXID.deleteBar))
        waitForExpectations(timeout: 30)
        let dropped = NSPredicate { _, _ in self.matchCount(app) == total - 2 }
        expectation(for: dropped, evaluatedWith: nil)
        waitForExpectations(timeout: 60)
    }

    /// The person says they emptied Recently Deleted: Make Room stops counting what it moved there.
    @MainActor
    func testEmptiedItInYourSpaceStopsCountingRecentlyDeleted() {
        let (app, _) = launch(["-uitest-add-largest", "1"])
        openList(app, expecting: 1)
        tapDelete(app)
        SeededLaunch.button(app, AXID.confirmMove).tap()
        let done = SeededLaunch.any(app, AXID.doneTitle)
        XCTAssertTrue(waitAnswering(Self.allow) { done.exists }, "the Done screen shows after iOS's alert")
        SeededLaunch.button(app, AXID.doneClose).tap()
        let row = SeededLaunch.any(app, AXID.homeRecentlyDeleted)
        XCTAssertTrue(row.waitForExistence(timeout: 30), "Your space shows what was moved")
        let before = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Includes up to'"))
        XCTAssertGreaterThan(before.count, 0, "the headline adds what waits in Recently Deleted")
        let emptied = SeededLaunch.button(app, AXID.homeEmptiedIt)
        emptied.tap()
        let notYet = app.alerts.buttons["Not yet"].firstMatch
        XCTAssertTrue(notYet.waitForExistence(timeout: 10), "Make Room asks before it stops counting")
        notYet.tap()
        XCTAssertTrue(row.exists, "Not yet changes nothing")
        emptied.tap()
        let yes = app.alerts.buttons["Yes, they're gone"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 10))
        yes.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: row)
        waitForExpectations(timeout: 15)
        let subLine = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Includes up to'"))
        XCTAssertEqual(subLine.count, 0, "the headline stops adding it")
        XCTAssertTrue(app.buttons["Undo"].firstMatch.exists, "a mistaken Yes can be taken back")
    }

    @MainActor
    func testCancelInSheetDeletesNothing() {
        let (app, total) = launch(["-uitest-add-largest", "2"])
        openList(app, expecting: 2)
        tapDelete(app)
        SeededLaunch.button(app, AXID.confirmCancel).tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: SeededLaunch.any(app, AXID.confirmSheet))
        waitForExpectations(timeout: 10)
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "iOS was never asked")
        XCTAssertTrue(SeededLaunch.button(app, AXID.deleteListDelete).exists, "still on the list")
        XCTAssertTrue(SeededLaunch.any(app, AXID.deleteListHeader).label.hasPrefix("2 item"))
        SeededLaunch.button(app, AXID.deleteCheckClose).tap()
        XCTAssertEqual(matchCount(app), total)
    }

    @MainActor
    func testCancelIOSAlertKeepsItemsOnList() {
        let (app, total) = launch(["-uitest-add-largest", "2"])
        openList(app, expecting: 2)
        tapDelete(app)
        SeededLaunch.button(app, AXID.confirmMove).tap()
        let backOnList = SeededLaunch.button(app, AXID.deleteListDelete)
        XCTAssertTrue(waitAnswering(Self.refuse) { backOnList.exists && backOnList.isHittable }, "back on the list")
        XCTAssertTrue(SeededLaunch.any(app, AXID.deleteListHeader).label.hasPrefix("2 item"))
        XCTAssertFalse(SeededLaunch.any(app, AXID.deleteFailed).exists)
        let errorWords = NSPredicate(
            format: "label CONTAINS[c] 'wrong' OR label CONTAINS[c] 'error' OR label CONTAINS[c] 'failed' OR label CONTAINS[c] 'couldn'")
        XCTAssertEqual(app.staticTexts.matching(errorWords).count, 0, "cancelling is not an error")
        SeededLaunch.button(app, AXID.deleteCheckClose).tap()
        XCTAssertEqual(matchCount(app), total, "nothing was deleted")
    }

    @MainActor
    func testFavouriteCalloutShown() {
        let (app, _) = launch(["-uitest-add-favourites"])
        openList(app, expecting: 1)
        let callout = SeededLaunch.any(app, AXID.calloutFavourites)
        XCTAssertTrue(callout.waitForExistence(timeout: 10))
        XCTAssertTrue(callout.label.contains("1 favourite"), callout.label)
        XCTAssertFalse(SeededLaunch.any(app, AXID.calloutOthers).exists, "no shared items in this library")
    }

    /// The Shared Library override has to reach the delete list, or this and the confirmation would pass for nothing.
    @MainActor
    func testAddedByOthersCalloutAndConfirmationNameSharedItems() {
        let (app, _) = launch(["-uitest-shared-others", "1", "-uitest-add-largest", "1"])
        openList(app, expecting: 1)
        let callout = SeededLaunch.any(app, AXID.calloutOthers)
        XCTAssertTrue(callout.waitForExistence(timeout: 10))
        XCTAssertTrue(callout.label.contains("added by"), callout.label)
        XCTAssertTrue(callout.label.contains("in their Recently Deleted"), callout.label)
        tapDelete(app)
        let breakdown = SeededLaunch.any(app, AXID.confirmBreakdown)
        XCTAssertTrue(breakdown.label.contains("from others in the Shared Library"), breakdown.label)
        SeededLaunch.button(app, AXID.confirmCancel).tap()
    }

    /// Keep it on a row only takes the item off the delete list, and the toast says exactly that.
    @MainActor
    func testKeepItOnARowTakesItOffTheListWithMatchingToast() {
        let (app, _) = launch(["-uitest-add-largest", "2"])
        openList(app, expecting: 2)
        let keep = SeededLaunch.button(app, AXID.deleteListKeepIt)
        XCTAssertTrue(keep.waitForExistence(timeout: 10))
        keep.tap()
        let header = SeededLaunch.any(app, AXID.deleteListHeader)
        let shrunk = NSPredicate(format: "label BEGINSWITH '1 item'")
        expectation(for: shrunk, evaluatedWith: header)
        waitForExpectations(timeout: 10)
        let toast = app.staticTexts["Took 1 item off the delete list"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "the toast describes what happened")
        XCTAssertFalse(app.staticTexts["Kept 1 item"].exists)
    }
}
