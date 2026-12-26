import XCTest

/// On iOS 18 a scroll, or a pull on the sheet, that starts on a button inside a sheet does not cancel the button's
/// touch, and the button fires when the finger lifts (Apple FB18927179; see `cancelsWhenScrolled()`). These drags
/// start on the buttons of the sheets other than Choose what to look at (`ShellUITests` covers that one) and check
/// that nothing acted. They move at a finger's pace (`SeededLaunch.fingerDrag`). Simulator only, seeded library.
final class SheetDragUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    private static let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    // MARK: Your space

    /// Your space scrolls at the largest text size: a drag that starts on Settings scrolls it and opens nothing.
    /// The finger rests 0.05 s first; a rest of most of a second is the known residual below.
    @MainActor
    func testADragOnSettingsInYourSpaceOpensNothing() {
        dragOnSettings(presses: [0.05])
    }

    /// The role question's Yes and No save an answer that changes what counts and which library decks cover, with no
    /// confirmation. A scroll that starts on either (after a 0.05 s rest) answers nothing; a tap still answers.
    @MainActor
    func testADragOnTheRoleQuestionAnswersNothing() {
        dragOnTheRoleQuestion([("Yes", 0.05), ("No", 0.05)])
    }

    /// At the default size the person pulls Your space down to close it. A pull that starts on Yes or No (after a
    /// 0.05 s rest), whether the sheet springs back or closes, answers nothing.
    @MainActor
    func testPullingYourSpaceDownFromTheRoleQuestionAnswersNothing() {
        pullFromTheRoleQuestion([("Yes", 150, 0.05), ("No", 150, 0.05), ("No", 400, 0.05)])
    }

    // MARK: Known residual: a press of most of a second, then a drag

    /// The same drags and pull after a 0.8 s rest. They still fire the button on lift, on the iOS 18.6 and 27.2
    /// Simulators alike (see `cancelsWhenScrolled()`), so these skip while `SeededLaunch.longPressThenDragFires`;
    /// they show in the skip count, and run as soon as the flag is turned off.
    @MainActor
    func testALongPressThenDragOnSettingsOpensNothing() throws {
        try XCTSkipIf(SeededLaunch.longPressThenDragFires, SeededLaunch.longPressResidual)
        dragOnSettings(presses: [0.8])
    }

    @MainActor
    func testALongPressThenDragOnTheRoleQuestionAnswersNothing() throws {
        try XCTSkipIf(SeededLaunch.longPressThenDragFires, SeededLaunch.longPressResidual)
        dragOnTheRoleQuestion([("Yes", 0.8)])
    }

    @MainActor
    func testALongPressThenPullFromTheRoleQuestionAnswersNothing() throws {
        try XCTSkipIf(SeededLaunch.longPressThenDragFires, SeededLaunch.longPressResidual)
        pullFromTheRoleQuestion([("Yes", 150, 0.8)])
    }

    // MARK: Your space helpers

    @MainActor
    private func dragOnSettings(presses: [TimeInterval]) {
        let app = SeededLaunch.launch(extraArguments: Self.largest, testCase: self).app
        SeededLaunch.openYourSpace(app)
        let settings = SeededLaunch.any(app, AXID.yourSpaceSettings)
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        for press in presses {
            XCTAssertTrue(bringIntoDragBand(app, settings), "Settings sits where a drag up keeps it on screen")
            let before = settings.frame.minY
            SeededLaunch.fingerDrag(from: settings, press: press)
            XCTAssertFalse(SeededLaunch.any(app, AXID.settingsScreen).exists, "the drag (press \(press) s) opened Settings")
            XCTAssertTrue(SeededLaunch.any(app, AXID.yourSpaceSheet).exists, "Your space stays open")
            let after = settings.frame.minY
            XCTAssertLessThan(after, before - 50, "the drag scrolled Your space (Settings top \(before) to \(after))")
        }
        XCTAssertTrue(bringIntoDragBand(app, settings))
        SeededLaunch.tapMiddle(of: settings)
        XCTAssertTrue(SeededLaunch.any(app, AXID.settingsScreen).waitForExistence(timeout: 10), "a tap still opens Settings")
    }

    @MainActor
    private func dragOnTheRoleQuestion(_ drags: [(answer: String, press: TimeInterval)]) {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-shared-others", "3"] + Self.largest, testCase: self).app
        SeededLaunch.openYourSpace(app)
        let question = SeededLaunch.any(app, AXID.homeRoleQuestion)
        XCTAssertTrue(question.waitForExistence(timeout: 30), "the role question shows")
        for (answer, press) in drags {
            let button = question.buttons[answer]
            XCTAssertTrue(bringIntoDragBand(app, button), "\(answer) sits where a drag up keeps it on screen")
            let before = button.frame.minY
            SeededLaunch.fingerDrag(from: button, press: press)
            XCTAssertTrue(SeededLaunch.any(app, AXID.yourSpaceSheet).exists, "Your space stays open")
            XCTAssertTrue(question.exists, "a drag on \(answer) (press \(press) s) answered the role question")
            let after = button.frame.minY
            XCTAssertLessThan(after, before - 50, "the drag scrolled Your space (\(answer) top \(before) to \(after))")
        }
        let no = question.buttons["No"]
        XCTAssertTrue(bringIntoDragBand(app, no))
        SeededLaunch.tapMiddle(of: no)
        XCTAssertTrue(question.waitForNonExistence(timeout: 10), "a tap still answers")
    }

    @MainActor
    private func pullFromTheRoleQuestion(_ pulls: [(answer: String, dy: CGFloat, press: TimeInterval)]) {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-shared-others", "3"], testCase: self).app
        let question = SeededLaunch.any(app, AXID.homeRoleQuestion)
        for pull in pulls {
            if !SeededLaunch.any(app, AXID.yourSpaceSheet).exists { SeededLaunch.openYourSpace(app) }
            XCTAssertTrue(question.waitForExistence(timeout: 30), "the role question shows (before \(pull))")
            let button = question.buttons[pull.answer]
            XCTAssertTrue(button.isHittable, "\(pull.answer) is on screen at the default size")
            SeededLaunch.fingerDrag(from: button, dy: pull.dy, press: pull.press)
            if !SeededLaunch.any(app, AXID.yourSpaceSheet).exists { SeededLaunch.openYourSpace(app) }
            XCTAssertTrue(question.waitForExistence(timeout: 10), "a pull from \(pull) answered the role question")
        }
    }

    /// A press held 1.5 s on Yes, without moving, still answers (a tap-gesture-only button missed it on iOS 18.6).
    @MainActor
    func testASlowPressOnYesStillAnswers() {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-shared-others", "3"], testCase: self).app
        SeededLaunch.openYourSpace(app)
        let question = SeededLaunch.any(app, AXID.homeRoleQuestion)
        XCTAssertTrue(question.waitForExistence(timeout: 30), "the role question shows")
        let yes = question.buttons["Yes"]
        XCTAssertTrue(yes.isHittable)
        yes.press(forDuration: 1.5)
        XCTAssertTrue(question.waitForNonExistence(timeout: 10), "a 1.5 s press on Yes answers")
    }

    // MARK: Things you kept

    /// Each row of Things you kept is one button that takes the item off the list (with Undo). A scroll that starts
    /// on a row takes nothing off; a tap still does.
    @MainActor
    func testADragOnAKeptRowTakesNothingOff() {
        let launched = SeededLaunch.launch(testCase: self).app
        let keep = SeededLaunch.button(launched, AXID.deckKeep)
        for _ in 0..<5 {
            XCTAssertTrue(SeededLaunch.waitEnabled(keep))
            keep.tap()
            Thread.sleep(forTimeInterval: 0.8)
        }
        // The rows are tall enough to scroll at the largest size: the same library, the five kept, relaunched there.
        launched.terminate()
        let app = XCUIApplication()
        app.launchArguments = launched.launchArguments.filter { $0 != "-uitest-reset" } + Self.largest
        app.launch()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 60))
        SeededLaunch.openYourSpace(app)
        let link = SeededLaunch.any(app, AXID.yourSpaceKept)
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        XCTAssertTrue(bringIntoDragBand(app, link))
        link.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.keptList).waitForExistence(timeout: 10))
        let rows = app.buttons.matching(identifier: AXID.keptRow)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        let first = rows.firstMatch
        let name = first.label
        let before = first.frame.minY
        SeededLaunch.fingerDrag(from: first)
        XCTAssertFalse(SeededLaunch.any(app, AXID.undoButton).exists, "the drag took \(name) off the kept list")
        let still = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(still.exists, "\(name) is still kept")
        XCTAssertLessThan(still.frame.minY, before - 50, "the drag scrolled the list")
        let row = rows.allElementsBoundByIndex.first(where: { $0.isHittable })
        XCTAssertNotNil(row)
        row?.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.undoButton).waitForExistence(timeout: 5), "a tap still takes it off, with Undo")
    }

    // MARK: Confirmation 1

    /// The confirmation's buttons sit under its words, outside the scroll, on a sheet that grows and shrinks with a
    /// pull. A pull that starts on Move to Recently Deleted or Cancel acts on neither: Move would bring iOS's own
    /// delete alert (answered Don't Allow here if it ever shows), Cancel would close the sheet.
    @MainActor
    func testPullsOnTheConfirmationButtonsDoNothing() {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-add-largest", "2"], testCase: self).app
        openConfirmation(app)
        let sheet = SeededLaunch.any(app, AXID.confirmSheet)
        let pulls: [(id: String, dy: CGFloat, press: TimeInterval)] = [
            (AXID.confirmMove, -200, 0.05), (AXID.confirmMove, 120, 0.05), (AXID.confirmMove, -200, 0.8),
            (AXID.confirmCancel, -200, 0.05), (AXID.confirmCancel, -200, 0.8),
        ]
        for pull in pulls {
            if !sheet.exists { openConfirmation(app) }
            let button = SeededLaunch.button(app, pull.id)
            XCTAssertTrue(button.waitForExistence(timeout: 10) && button.isHittable, "\(pull.id) on screen")
            SeededLaunch.fingerDrag(from: button, dy: pull.dy, press: pull.press)
            let alert = springboard.alerts.firstMatch
            if alert.waitForExistence(timeout: 2) {
                let refuse = alert.buttons["Don’t Allow"]
                if refuse.exists { refuse.tap() }
                XCTFail("a pull \(pull) on the confirmation brought iOS's delete alert")
                return
            }
            if pull.dy < 0 { XCTAssertTrue(sheet.exists, "a pull up \(pull) closed the confirmation") }
        }
    }

    // MARK: Helpers

    @MainActor
    private func openConfirmation(_ app: XCUIApplication) {
        if !SeededLaunch.any(app, AXID.deleteCheck).exists {
            if !SeededLaunch.any(app, AXID.yourSpaceSheet).exists { SeededLaunch.openYourSpace(app) }
            let open = SeededLaunch.button(app, AXID.deleteBarOpen)
            XCTAssertTrue(open.waitForExistence(timeout: 30), "the delete list bar shows")
            open.tap()
        }
        let delete = SeededLaunch.button(app, AXID.deleteListDelete)
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.confirmSheet).waitForExistence(timeout: 15), "confirmation 1 shows")
        Thread.sleep(forTimeInterval: 1)
    }

    /// Scrolls in short flicks until `element`'s middle sits where a 200 pt drag up keeps it on screen. The flicks
    /// start in the left margin, on no button, and are quick, so they never pick anything themselves.
    @MainActor
    private func bringIntoDragBand(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        let screen = app.windows.firstMatch.frame
        let band = (screen.minY + 300)...(screen.maxY - 80)
        for _ in 0..<20 {
            guard element.exists else { return false }
            let middle = element.frame.midY
            // Not `isHittable`: see `SeededLaunch.tapMiddle`. The drags and taps that follow prove the button is in reach.
            if band.contains(middle) { return true }
            let up = middle > band.upperBound
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.8 : 0.45))
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: up ? -120 : 120)),
                        withVelocity: .fast, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }
}
