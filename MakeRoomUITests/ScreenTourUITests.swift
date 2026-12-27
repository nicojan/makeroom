import XCTest

/// Not a check: walks every main screen on the seeded library and keeps a screenshot of each, in light and dark,
/// so a person (or Claude) can audit the look. Run alone:
/// `scripts/test.sh ui MakeRoomUITests/ScreenTourUITests`, then export the result bundle's attachments.
/// The main tour puts two items on the delete list with Delete, keeps a few, and opens the confirmation sheet, but always
/// cancels; the moments tour deletes two seeded photos. Simulator only (it acts on the seeded library).
final class ScreenTourUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = true }

    @MainActor func testTourLight() { tour(prefix: "light", extra: []) }
    @MainActor func testTourDark() { tour(prefix: "dark", extra: ["-uitest-dark"]) }

    /// The moments the main tour never meets: the wait for the first item, the scan banner in Your space, the first
    /// Delete's notice, the reminder, and Done (it really deletes two seeded photos; Simulator only).
    @MainActor func testMomentsLight() { moments(prefix: "light", extra: []) }
    @MainActor func testMomentsDark() { moments(prefix: "dark", extra: ["-uitest-dark"]) }

    @MainActor
    private func moments(prefix: String, extra: [String]) {
        let size = Self.textSize.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []
        let locale = Self.language.hasPrefix("zh") ? "zh_TW" : "en_US"
        func shot(_ app: XCUIApplication, _ name: String) {
            Thread.sleep(forTimeInterval: 0.8)
            let a = XCTAttachment(screenshot: app.screenshot())
            a.name = "\(Self.language)-\(prefix)-\(name)"
            a.lifetime = .keepAlways
            add(a)
        }
        // Scrolls a deck or a sheet at the largest sizes until the button is clear to tap.
        func press(_ app: XCUIApplication, _ id: String) {
            let b = SeededLaunch.button(app, id)
            XCTAssertTrue(b.waitForExistence(timeout: 15), id)
            for _ in 0..<8 where !(b.isHittable && b.frame.midY < app.frame.height - 40) {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38)),
                           withVelocity: .slow, thenHoldForDuration: 0.1)
                Thread.sleep(forTimeInterval: 0.5)
            }
            XCTAssertTrue(SeededLaunch.waitEnabled(b), "\(id) can be tapped")
            b.tap()
        }

        let app = SeededLaunch.launch(
            extraArguments: extra + size + ["-uitest-reminder-every", "2"], language: Self.language, locale: locale, testCase: self).app
        press(app, AXID.deckDelete)
        shot(app, "70-first-notice")
        press(app, AXID.deckDelete)
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckReminder).waitForExistence(timeout: 10), "the reminder after two Deletes")
        shot(app, "71-reminder")
        press(app, AXID.deckSummaryCheck)
        press(app, AXID.deleteListDelete)
        press(app, AXID.confirmMove)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let done = SeededLaunch.any(app, AXID.doneScreen)
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline, !done.exists {
            SeededLaunch.answerSetupPrompts(springboard)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(done.exists, "Done")
        shot(app, "72-done")
        app.terminate()

        app.launchArguments = ["-AppleLanguages", "(\(Self.language))", "-AppleLocale", locale, "-uitest-reset", "-uitest-seed", "12:3",
                               "-uitest-no-swipe-hint", "-uitest-paced-scan", "10"] + extra + size
        app.launch()
        let deck = SeededLaunch.any(app, AXID.deckScreen)
        let seeded = Date().addingTimeInterval(120)
        while Date() < seeded, !deck.exists {
            SeededLaunch.answerSetupPrompts(springboard)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(app.activityIndicators.firstMatch.waitForExistence(timeout: 5), "the wait for the first item")
        shot(app, "73-first-scan")
        SeededLaunch.openYourSpace(app)
        XCTAssertTrue(SeededLaunch.any(app, AXID.scanBanner).waitForExistence(timeout: 5), "the scan banner")
        shot(app, "74-scan-banner")
    }

    /// Set from the command line through xcodebuild's `TEST_RUNNER_` prefix, for example
    /// `TEST_RUNNER_MAKEROOM_TOUR_LANGUAGE=zh-Hant TEST_RUNNER_MAKEROOM_TOUR_TEXT_SIZE=UICTContentSizeCategoryAccessibilityL
    /// scripts/test.sh ui MakeRoomUITests/ScreenTourUITests`. Unset, the tour runs in English at the default size.
    private static let environment = ProcessInfo.processInfo.environment
    private static let language = environment["MAKEROOM_TOUR_LANGUAGE"].flatMap { $0.isEmpty ? nil : $0 } ?? "en"
    private static let textSize = environment["MAKEROOM_TOUR_TEXT_SIZE"].flatMap { $0.isEmpty ? nil : $0 }

    /// Every screenshot a full tour takes, in order. A `reveal` or `tap` that finds nothing skips its shot without
    /// failing, so the tour checks it took all of them: a tour that quietly captured fewer screens is no audit.
    private static let expectedShots = [
        "10-deck", "10b-deck-scrolled", "12-deck-with-list", "12b-deck-check-and-delete", "20-preview",
        "21-preview-info", "11-deck-after-keep", "40-choose", "41-choose-scrolled", "41b-choose-years", "13-deck-note",
        "30-your-space", "31-your-space-scrolled", "32-your-space-bottom", "35-kept", "33-settings",
        "34-settings-scrolled", "50-delete-list", "51-confirm", "60-end-of-deck", "61-end-of-deck-scrolled",
    ]

    @MainActor
    private func tour(prefix: String, extra: [String]) {
        let language = Self.language
        let locale = language.hasPrefix("zh") ? "zh_TW" : "en_US"
        let size = Self.textSize.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []
        let app = SeededLaunch.launch(extraArguments: extra + size, language: language, locale: locale, testCase: self).app
        let tag = [language, Self.textSize?.replacingOccurrences(of: "UICTContentSizeCategory", with: "")]
            .compactMap { $0 }.joined(separator: "-")
        var taken: [String] = []
        defer { XCTAssertEqual(taken, Self.expectedShots, "the tour took every screenshot (missing: \(Self.expectedShots.filter { !taken.contains($0) }))") }
        func shot(_ name: String) {
            taken.append(name)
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
        // A press and a short drag moves the page about a quarter of the screen and lets go without gliding on. At a
        // finger's pace: the default drag jumps to its end, and the button under it (a deck's tile, a year) took it
        // for a tap.
        func swipeUp() { drag(from: 0.62, to: 0.38) }
        func swipeDown() { drag(from: 0.38, to: 0.62) }
        func drag(from: CGFloat, to: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)),
                        withVelocity: .slow, thenHoldForDuration: 0.1)
            Thread.sleep(forTimeInterval: 0.8)
        }
        // At the largest text sizes a button can sit below the screen (a scrolling deck) or under the delete bar, where
        // it still counts as hittable. With `inShell` its middle, where a tap lands, must sit in the room between the bars.
        func room(for b: XCUIElement) -> ClosedRange<CGFloat> {
            // Only bars on top count: a screen under a sheet or cover keeps its own bars in the tree.
            let nav = app.navigationBars.firstMatch
            let bar = SeededLaunch.button(app, AXID.deleteBarOpen)
            // The deck has no navigation bar: its Menu, Undo and chooser sit over the top of its scrolling page.
            let page = app.scrollViews.containing(.button, identifier: b.identifier).firstMatch
            let top = max(nav.exists && nav.isHittable ? nav.frame.maxY : 0, page.exists ? page.frame.minY : 0)
            let bottom = bar.exists && bar.isHittable ? bar.frame.minY - 60 : app.frame.height
            // A tap lands on the middle, and a button at the largest sizes can be taller than the room between the bars.
            return (top + 22)...max(top + 22, bottom - 22)
        }
        func clear(_ b: XCUIElement, inShell: Bool) -> Bool {
            guard b.exists, b.isHittable else { return false }
            return !inShell || room(for: b).contains(b.frame.midY)
        }
        // Moves the page toward the button: down for one above the room (Keep, once See it bigger at the foot of a
        // scrolling deck has closed; Things you kept, once Your space is scrolled to its end), up otherwise. Only until
        // it is clear: a sheet pulled down at its top would close.
        func reveal(_ id: String, inShell: Bool = false, tries: Int = 6) -> Bool {
            let b = SeededLaunch.button(app, id)
            guard b.waitForExistence(timeout: 10) else { return false }
            for _ in 0..<tries where !clear(b, inShell: inShell) {
                if b.frame.midY < room(for: b).lowerBound { swipeDown() } else { swipeUp() }
            }
            return clear(b, inShell: inShell)
        }

        // The deck, the app's main screen, with the delete list still empty (the note on the first card).
        shot("10-deck")
        app.swipeUp(); shot("10b-deck-scrolled"); app.swipeDown(); Thread.sleep(forTimeInterval: 1.2)
        // Two Deletes: the deck with Check and delete under the card. Simulator only, on the seeded library.
        for _ in 0..<2 where reveal(AXID.deckDelete, inShell: true) { SeededLaunch.deckDelete(app) }
        Thread.sleep(forTimeInterval: 1.5)
        shot("12-deck-with-list")
        // A scrolling deck (the largest sizes) has Check and delete under its buttons.
        if reveal(AXID.deckCheckAndDelete, inShell: true) { shot("12b-deck-check-and-delete") }
        app.swipeDown(); app.swipeDown(); Thread.sleep(forTimeInterval: 1.2)

        // See it bigger and its details.
        if reveal(AXID.deckBigger, inShell: true), tap(AXID.deckBigger) {
            shot("20-preview")
            if tap(AXID.previewInfoButton, wait: 5) { shot("21-preview-info"); app.swipeDown(velocity: .fast) }
            _ = tap(AXID.previewClose, wait: 5)
        }
        // In a scrolling deck (the largest sizes) Keep sits above the screen once See it bigger at its foot has closed.
        if reveal(AXID.deckKeep, inShell: true), tap(AXID.deckKeep) { shot("11-deck-after-keep") }
        app.swipeDown(); app.swipeDown(); Thread.sleep(forTimeInterval: 1.2)

        // Choose what to look at, top and scrolled.
        if tap(AXID.deckChooser) {
            shot("40-choose")
            swipeUp(); shot("41-choose-scrolled")
            swipeUp(); shot("41b-choose-years")
            _ = tap(AXID.chooserClose, wait: 5)
            _ = SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 5)
        }
        // A deck picked once the scan settled: its first card carries the note (favourites and listed items skipped).
        if tap(AXID.deckChooser), tap(AXID.chooserBiggestFirst) {
            _ = SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 5)
            Thread.sleep(forTimeInterval: 1.0)
            shot("13-deck-note")
        }

        // Your space, top and scrolled, Things you kept, and Settings.
        if tap(AXID.deckMenu) {
            shot("30-your-space")
            app.swipeUp(); shot("31-your-space-scrolled"); app.swipeUp(); shot("32-your-space-bottom")
            // At the largest sizes the rows are above the screen now: reveal backs up the page to Things you kept.
            if reveal(AXID.yourSpaceKept, inShell: true), tap(AXID.yourSpaceKept) {
                shot("35-kept")
                app.navigationBars.buttons.firstMatch.tap()
                Thread.sleep(forTimeInterval: 0.8)
            }
            if reveal(AXID.yourSpaceSettings, inShell: true), tap(AXID.yourSpaceSettings) {
                shot("33-settings"); app.swipeUp(); shot("34-settings-scrolled"); _ = tap(AXID.settingsClose, wait: 5)
            }
            // Delete list and the first confirmation (cancelled), from the bar in Your space.
            if tap(AXID.deleteBarOpen) {
                shot("50-delete-list")
                if tap(AXID.deleteListDelete, wait: 5) { shot("51-confirm"); _ = tap(AXID.confirmCancel, wait: 5) }
                _ = tap(AXID.deleteCheckClose, wait: 5)
            }
            _ = tap(AXID.yourSpaceClose, wait: 5)
            _ = SeededLaunch.any(app, AXID.yourSpaceSheet).waitForNonExistence(timeout: 5)
        }

        // The end of a deck: Biggest videos (three videos, some already decided), kept to the end.
        if tap(AXID.deckChooser), reveal(AXID.chooserBiggestVideos), tap(AXID.chooserBiggestVideos) {
            _ = SeededLaunch.any(app, AXID.chooserSheet).waitForNonExistence(timeout: 5)
            let end = SeededLaunch.any(app, AXID.deckEnd)
            for _ in 0..<6 where !end.exists {
                if reveal(AXID.deckKeep, inShell: true) { _ = tap(AXID.deckKeep) }
                Thread.sleep(forTimeInterval: 1.0)
            }
            if end.waitForExistence(timeout: 5) {
                Thread.sleep(forTimeInterval: 1.0)
                shot("60-end-of-deck"); swipeUp(); shot("61-end-of-deck-scrolled")
            } else {
                XCTFail("the tour never reached the end of Biggest videos")
            }
        }
    }
}
