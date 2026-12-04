import XCTest

/// Not a check: walks every main screen on the seeded library and keeps a screenshot of each, in light and dark,
/// so a person (or Claude) can audit the look. Run alone:
/// `scripts/test.sh ui MakeRoomUITests/ScreenTourUITests`, then export the result bundle's attachments.
/// It starts with two items on the delete list and opens the confirmation sheet, but always cancels; Simulator only.
final class ScreenTourUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = true }

    @MainActor func testTourLight() { tour(prefix: "light", extra: ["-uitest-add-largest", "2"]) }
    @MainActor func testTourDark() { tour(prefix: "dark", extra: ["-uitest-add-largest", "2", "-uitest-dark"]) }

    @MainActor
    private func tour(prefix: String, extra: [String]) {
        let app = SeededLaunch.launch(extraArguments: extra, testCase: self).app
        func shot(_ name: String) {
            Thread.sleep(forTimeInterval: 0.8)
            let a = XCTAttachment(screenshot: app.screenshot())
            a.name = "\(prefix)-\(name)"
            a.lifetime = .keepAlways
            add(a)
        }
        func tap(_ id: String, wait: TimeInterval = 10) -> Bool {
            let b = SeededLaunch.button(app, id)
            guard b.waitForExistence(timeout: wait) else { return false }
            b.tap()
            return true
        }

        // Biggest, with the two largest items on the list so the delete bar shows everywhere.
        shot("11-biggest-with-list")
        app.swipeUp(); app.swipeUp()
        shot("12-biggest-scrolled")
        if tap(AXID.biggestMore) { shot("13-more-options"); app.swipeUp(); shot("14-more-options-scrolled")
            if !tap(AXID.biggestShowResults, wait: 3) { app.swipeDown(velocity: .fast) } }
        Thread.sleep(forTimeInterval: 1)

        // Preview and its details.
        let info = SeededLaunch.any(app, AXID.rowInfo)
        if info.waitForExistence(timeout: 10) { info.tap()
            shot("20-preview")
            if tap(AXID.previewInfoButton, wait: 5) { shot("21-preview-info"); app.swipeDown(velocity: .fast) }
            _ = tap(AXID.previewClose, wait: 5)
        }

        // Home, top and scrolled.
        app.tabBars.buttons["Home"].tap()
        shot("30-home")
        app.swipeUp(); shot("31-home-scrolled"); app.swipeUp(); shot("32-home-bottom")
        if tap(AXID.homeSettings) { shot("33-settings"); app.swipeUp(); shot("34-settings-scrolled"); _ = tap(AXID.settingsClose, wait: 5) }

        // One by one, top and scrolled; a deck; its summary.
        app.tabBars.buttons["One by one"].tap()
        shot("40-onebyone")
        app.swipeUp(); shot("41-onebyone-scrolled"); app.swipeDown(); app.swipeDown()
        if tap(AXID.oneByOneBiggestFirst) {
            _ = SeededLaunch.any(app, AXID.deckCard).waitForExistence(timeout: 15)
            shot("42-deck")
            if tap(AXID.deckKeep) { shot("43-deck-after-keep") }
            if tap(AXID.deckClose) { shot("44-deck-summary") }
            // The summary's own Close leaves the deck; try a few times, since each Close may land on the summary.
            for _ in 0..<3 where SeededLaunch.any(app, AXID.deckScreen).exists {
                _ = tap(AXID.deckClose, wait: 3)
                Thread.sleep(forTimeInterval: 1)
            }
        }

        // Delete list and the first confirmation (cancelled).
        if tap(AXID.deleteBarOpen) {
            shot("50-delete-list")
            if tap(AXID.deleteListDelete, wait: 5) { shot("51-confirm"); _ = tap(AXID.confirmCancel, wait: 5) }
            _ = tap(AXID.deleteCheckClose, wait: 5)
        }
    }
}
