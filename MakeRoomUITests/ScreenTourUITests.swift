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

    /// Set from the command line through xcodebuild's `TEST_RUNNER_` prefix, for example
    /// `TEST_RUNNER_MAKEROOM_TOUR_LANGUAGE=zh-Hant TEST_RUNNER_MAKEROOM_TOUR_TEXT_SIZE=UICTContentSizeCategoryAccessibilityL
    /// scripts/test.sh ui MakeRoomUITests/ScreenTourUITests`. Unset, the tour runs in English at the default size.
    private static let environment = ProcessInfo.processInfo.environment
    private static let language = environment["MAKEROOM_TOUR_LANGUAGE"].flatMap { $0.isEmpty ? nil : $0 } ?? "en"
    private static let textSize = environment["MAKEROOM_TOUR_TEXT_SIZE"].flatMap { $0.isEmpty ? nil : $0 }

    @MainActor
    private func tour(prefix: String, extra: [String]) {
        let language = Self.language
        let locale = language.hasPrefix("zh") ? "zh_TW" : "en_US"
        let size = Self.textSize.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []
        let app = SeededLaunch.launch(extraArguments: extra + size, language: language, locale: locale, testCase: self).app
        let tag = [language, Self.textSize?.replacingOccurrences(of: "UICTContentSizeCategory", with: "")]
            .compactMap { $0 }.joined(separator: "-")
        let tabs = app.tabBars.buttons
        func shot(_ name: String) {
            Thread.sleep(forTimeInterval: 0.8)
            let a = XCTAttachment(screenshot: app.screenshot())
            a.name = "\(tag)-\(prefix)-\(name)"
            a.lifetime = .keepAlways
            add(a)
        }
        func tap(_ id: String, wait: TimeInterval = 10) -> Bool {
            let b = SeededLaunch.button(app, id)
            guard b.waitForExistence(timeout: wait), b.isHittable else { return false }
            b.tap()
            return true
        }
        // A tap while the page still glides after a swipe only stops it, so let it come to rest first.
        // A press and a short drag moves the page about a quarter of the screen and lets go without gliding on.
        func swipeUp() {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
            start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38)))
            Thread.sleep(forTimeInterval: 0.8)
        }
        // At the largest text sizes a button can sit below the screen (a scrolling deck) or under the delete bar, where
        // it still counts as hittable. With `inShell` its middle, where a tap lands, must sit clear of the bars.
        func clear(_ b: XCUIElement, inShell: Bool) -> Bool {
            guard b.exists, b.isHittable else { return false }
            guard inShell else { return true }
            // Only bars on top count: a screen under a full-screen cover keeps its own bars in the tree.
            let nav = app.navigationBars.firstMatch
            let bar = SeededLaunch.button(app, AXID.deleteBarOpen)
            let tabBar = app.tabBars.firstMatch
            let top = nav.exists && nav.isHittable ? nav.frame.maxY : 0
            let bottom = [bar.exists && bar.isHittable ? bar.frame.minY - 60 : nil,
                          tabBar.exists && tabBar.isHittable ? tabBar.frame.minY : nil]
                .compactMap { $0 }.min() ?? app.frame.height
            // A tap lands on the middle, and a button at the largest sizes can be taller than the room between the bars.
            return b.frame.midY >= top + 22 && b.frame.midY <= bottom - 22
        }
        func reveal(_ id: String, inShell: Bool = false, tries: Int = 6) -> Bool {
            let b = SeededLaunch.button(app, id)
            guard b.waitForExistence(timeout: 10) else { return false }
            for _ in 0..<tries where !clear(b, inShell: inShell) { swipeUp() }
            return clear(b, inShell: inShell)
        }

        // Biggest, with the two largest items on the list so the delete bar shows everywhere.
        shot("11-biggest-with-list")
        app.swipeUp(); app.swipeUp()
        shot("12-biggest-scrolled")
        // The undo toast over the scrolled list, above the delete bar: on iOS 18 to 25 rows showed in the gaps between
        // them (Ruling 68). Taken off again at once, so the rest of the tour sees the same list.
        if let add = app.buttons.matching(identifier: AXID.rowDelete).allElementsBoundByIndex
            .first(where: { ["Delete", "刪除"].contains($0.label) && clear($0, inShell: true) }) {
            add.tap()
            if SeededLaunch.any(app, AXID.undoToast).waitForExistence(timeout: 5) {
                Thread.sleep(forTimeInterval: 0.6)  // the toast has finished sliding in
                shot("12b-biggest-toast")
            }
            // At the largest sizes the toast can cover the row's button, so Undo on the toast takes it off instead.
            if add.exists, add.isHittable { add.tap() } else { _ = tap(AXID.undoButton, wait: 2) }
        }
        if tap(AXID.biggestMore) { shot("13-more-options"); app.swipeUp(); shot("14-more-options-scrolled")
            if !tap(AXID.biggestShowResults, wait: 3) { app.swipeDown(velocity: .fast) } }
        // A row tapped while the sheet is still closing does nothing.
        let sheet = SeededLaunch.any(app, AXID.biggestMoreSheet)
        for _ in 0..<10 where sheet.exists { Thread.sleep(forTimeInterval: 0.5) }
        Thread.sleep(forTimeInterval: 1)

        // Preview and its details.
        // The first row that can be tapped now: at the largest text sizes the top rows can sit under a sheet that is
        // still closing or under the delete bar.
        _ = SeededLaunch.any(app, AXID.rowInfo).waitForExistence(timeout: 10)
        // The "items above" line over the top of the list takes a tap too, so a row must sit clear of it as well. At the
        // largest sizes on a small screen a row is taller than the room left, so move the list until one fits.
        func clearRow() -> XCUIElement? {
            let above = SeededLaunch.any(app, AXID.biggestItemsAbove)
            let rowTop = above.exists ? above.frame.maxY : 0
            return app.descendants(matching: .any).matching(identifier: AXID.rowInfo).allElementsBoundByIndex
                .first { clear($0, inShell: true) && $0.frame.midY >= rowTop + 22 }
        }
        var row = clearRow()
        for _ in 0..<6 where row == nil { swipeUp(); row = clearRow() }
        if let info = row { info.tap()
            shot("20-preview")
            if tap(AXID.previewInfoButton, wait: 5) { shot("21-preview-info"); app.swipeDown(velocity: .fast) }
            _ = tap(AXID.previewClose, wait: 5)
        }

        // Home, top and scrolled.
        tabs.element(boundBy: 0).tap()
        shot("30-home")
        app.swipeUp(); shot("31-home-scrolled"); app.swipeUp(); shot("32-home-bottom")
        if tap(AXID.homeSettings) { shot("33-settings"); app.swipeUp(); shot("34-settings-scrolled"); _ = tap(AXID.settingsClose, wait: 5) }

        // One by one, top and scrolled; a deck; its summary.
        tabs.element(boundBy: 2).tap()
        shot("40-onebyone")
        app.swipeUp(); shot("41-onebyone-scrolled")
        app.swipeUp(); shot("41b-onebyone-years")
        app.swipeUp(); shot("41c-onebyone-years-more")
        app.swipeDown(); app.swipeDown(); app.swipeDown(); app.swipeDown()
        Thread.sleep(forTimeInterval: 1.2)
        // Two tries: the first tap can still meet a page coming to rest.
        var deckOpen = false
        for _ in 0..<2 where !deckOpen && reveal(AXID.oneByOneBiggestFirst, inShell: true) {
            _ = tap(AXID.oneByOneBiggestFirst)
            deckOpen = SeededLaunch.any(app, AXID.deckCard).waitForExistence(timeout: 15)
        }
        if deckOpen {
            shot("42-deck")
            app.swipeUp(); shot("42b-deck-scrolled"); app.swipeDown(); Thread.sleep(forTimeInterval: 1.2)
            // A scrolling deck (the largest sizes) keeps the delete bar, and Keep can sit under it.
            if reveal(AXID.deckKeep, inShell: true), tap(AXID.deckKeep) { shot("43-deck-after-keep") }
            app.swipeDown(); app.swipeDown(); Thread.sleep(forTimeInterval: 1.2)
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
