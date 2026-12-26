import XCTest

/// Launches the app on the seeded Simulator library (12 photos, 3 videos; the first photo is a favourite) and
/// waits for the scan to settle. Confirms the one system prompt a seeded run causes and nothing else.
enum SeededLaunch {
    struct Result {
        let app: XCUIApplication
        /// How many items the library holds once the scan settled.
        let total: Int
    }

    @MainActor
    /// `swipeHint` lets decks play the swipe hint; off by default so a test's first touch never meets a moving card.
    /// `language` and `locale` are English unless a test asks for another (the screen tour runs in zh-Hant too).
    /// `allowPhotos` also answers the Photos prompt on iOS 26 and later, for a test that took access away itself.
    static func launch(extraArguments: [String] = [], swipeHint: Bool = false, language: String = "en",
                       locale: String = "en_US", allowPhotos: Bool = false, testCase: XCTestCase) -> Result {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale,
                               "-uitest-reset", "-uitest-seed", "12:3"] + (swipeHint ? [] : ["-uitest-no-swipe-hint"])
            + extraArguments
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // The deck is the first screen (swipe first): it shows once the seeding is done.
        let deck = any(app, AXID.deckScreen)
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline, !deck.exists {
            answerSetupPrompts(springboard, allowPhotos: allowPhotos)
            Thread.sleep(forTimeInterval: 0.5)
        }
        return Result(app: app, total: settledCount(app, testCase: testCase))
    }

    /// Starts a deck from Choose what to look at (the deck's name in the header), Biggest first unless `tile` says
    /// otherwise. Started after the scan settled, the deck is built from the whole library, as a deck a person picks.
    @MainActor
    static func openDeck(_ app: XCUIApplication, tile: String = AXID.chooserBiggestFirst) {
        let chooser = button(app, AXID.deckChooser)
        XCTAssertTrue(chooser.waitForExistence(timeout: 15), "the deck's name opens Choose what to look at")
        chooser.tap()
        let pick = any(app, tile)
        XCTAssertTrue(pick.waitForExistence(timeout: 10), "\(tile) in Choose what to look at")
        pick.tap()
        XCTAssertTrue(any(app, AXID.chooserSheet).waitForNonExistence(timeout: 10), "picking a deck closes the sheet")
        XCTAssertTrue(any(app, AXID.deckScreen).waitForExistence(timeout: 15))
    }

    /// Opens Your space from Menu on the deck.
    @MainActor
    static func openYourSpace(_ app: XCUIApplication) {
        let menu = button(app, AXID.deckMenu)
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "Menu on the deck")
        menu.tap()
        XCTAssertTrue(any(app, AXID.yourSpaceSheet).waitForExistence(timeout: 10), "Menu opens Your space")
    }

    /// Answers the system prompts a seeded launch can raise: the confirmation to delete earlier seeded items, and on
    /// iOS 18 to 25 the Photos prompt, which those Simulators show on every run even after `simctl privacy grant`
    /// (iOS 18.6: TCC holds the grant, the prompt comes anyway after each reinstall). From iOS 26 the grant holds, so a
    /// Photos prompt there is left alone and still fails the run.
    @MainActor
    static func answerSetupPrompts(_ springboard: XCUIApplication, allowPhotos: Bool = false) {
        var names = ["Delete", "刪除"]
        if allowPhotos || ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26 { names += ["Allow Full Access", "允許完整取用"] }
        // The first match: iOS 27.2 lists the Photos prompt's buttons twice.
        for name in names {
            let button = springboard.alerts.buttons.matching(identifier: name).firstMatch
            if button.exists { button.tap() }
        }
    }

    /// Waits for the library to reach the seeded 15 items with the first scan done, and then stop changing for a few
    /// seconds (the deck screen's debug marker, "15 done").
    @MainActor
    private static func settledCount(_ app: XCUIApplication, testCase: XCTestCase) -> Int {
        var last = -1
        var stableSince = Date()
        let deadline = Date().addingTimeInterval(120)
        let marker = any(app, AXID.debugLibrary)
        while Date() < deadline {
            let label = marker.exists ? marker.label : ""
            let done = label.hasSuffix(" done")
            let now = done ? label.range(of: #"^\d+"#, options: .regularExpression).flatMap { Int(label[$0]) } ?? -1 : -1
            if now != last { last = now; stableSince = Date() }
            if last >= 15, Date().timeIntervalSince(stableSince) > 3 { return last }
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTFail("the library never settled at 15 or more items (last \(last))")
        return max(last, 0)
    }

    /// How many items the library holds now, from the deck screen's debug marker; nil while it cannot be read.
    @MainActor
    static func libraryCount(_ app: XCUIApplication) -> Int? {
        let marker = any(app, AXID.debugLibrary)
        guard marker.exists else { return nil }
        return marker.label.range(of: #"^\d+"#, options: .regularExpression).flatMap { Int(marker.label[$0]) }
    }

    /// The first element with this identifier. A screen under a sheet or cover can stay in the accessibility tree
    /// with its own copy of the delete list bar, so a single match is never assumed.
    static func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// The button with this identifier that can be tapped now (the one on top, not a copy under a cover).
    static func button(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let all = app.buttons.matching(identifier: id).allElementsBoundByIndex
        return all.first(where: { $0.exists && $0.isHittable }) ?? app.buttons.matching(identifier: id).firstMatch
    }

    static func listSummary(_ app: XCUIApplication) -> XCUIElement { app.staticTexts.matching(identifier: "deleteBar.summary").firstMatch }

    /// How many items are on the delete list, from the deck's "Check and delete · 3 items · 9.1 MB" control; nil for
    /// none, or when no deck is open. A deck with Delete and Keep pinned at the bottom shows no delete bar (Ruling 62):
    /// a `listSummary` found then belongs to the screen under the deck.
    static func deckAdded(_ app: XCUIApplication) -> Int? {
        let control = any(app, AXID.deckScreen).descendants(matching: .any).matching(identifier: AXID.deckCheckAndDelete).firstMatch
        guard control.exists,
              let range = control.label.range(of: #"(?<=Check and delete · )\d+"#, options: .regularExpression),
              let count = Int(control.label[range]), count > 0 else { return nil }
        return count
    }

    /// Delete in a deck: taps its Delete button (or swipes the card left, or runs `act`), then waits for the card's
    /// sweep into the trash can. The decision lands when the sweep ends (about 0.4 s) and XCUITest does not wait for
    /// that by itself, so a test reading the deck straight away would read it before the Delete. Returns once the
    /// position moves (the next card, the reminder, the summary) or after 2 s (a Delete that asks first or is refused).
    @MainActor
    static func deckDelete(_ app: XCUIApplication, swipe: Bool = false, _ act: (() -> Void)? = nil) {
        // The card's own label ("Biggest first · 3 of 14. …"), not the header's: during the first scan the header says
        // "Still finding your biggest items…" and never changes.
        // Read through `snapshot()`, which throws when the card has gone: `exists` then `label` raced the reminder taking
        // the card's place after a Delete, and a `label` read on a card already gone fails the test.
        let position = any(app, AXID.deckCard)
        let before = (try? position.snapshot())?.label
        if let act {
            act()
        } else if swipe {
            any(app, AXID.deckCard).swipeLeft()
        } else {
            button(app, AXID.deckDelete).tap()
        }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            guard let now = try? position.snapshot(), now.label == before else { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    /// A press of most of a second before a drag still fires a button in a sheet's scroll view on lift, on the iOS 18.6
    /// and 27.2 Simulators alike: a known residual (`cancelsWhenScrolled()`). The tests of it skip while this is
    /// true, so they show in the skip count; set it false to see whether a later iOS has stopped it.
    static let longPressThenDragFires = true

    /// The skip reason for the tests of that residual.
    static let longPressResidual = "known residual: a press of most of a second, then a drag, still fires a sheet button (see cancelsWhenScrolled())"

    /// A drag of `dy` points (negative: up) from the middle of `element`, at a finger's pace, resting a moment before
    /// the finger lifts. `press` is how long the finger rests before it moves: 0.05 s for a plain drag, about a second
    /// for someone who presses, thinks, then drags. XCUITest's default press-and-drag jumps to its end in a few
    /// events, which no scroll view takes for a scroll, and a fast flick lifts off the button it started on: either
    /// hides the iOS 18 sheet bug these drags look for (`cancelsWhenScrolled()`).
    @MainActor
    static func fingerDrag(from element: XCUIElement, dy: CGFloat = -200, press: TimeInterval = 0.05) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: press, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow,
                    thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1)
    }

    /// A frame's height on the screen's pixel grid, for the 44 pt minimum: iOS 18 reports a 44 pt frame as
    /// 43.99999999999997, the same 132 pixels at 3x.
    @MainActor
    static func drawnHeight(_ element: XCUIElement) -> CGFloat {
        let scale = XCUIScreen.main.screenshot().image.scale
        return (element.frame.height * scale).rounded() / scale
    }

    /// "3 of 14" -> (3, 14), from any label containing it.
    static func position(_ label: String) -> (index: Int, count: Int)? {
        guard let match = label.range(of: #"(\d+) of (\d+)"#, options: .regularExpression) else { return nil }
        let numbers = label[match].components(separatedBy: " of ").compactMap { Int($0) }
        return numbers.count == 2 ? (numbers[0], numbers[1]) : nil
    }

    /// A real touch on the middle of the element, whatever `isHittable` says. On iOS 27.2 at the largest text size a button
    /// at rest in plain view in Your space can read as not hittable for seconds with nothing of the app's over it, while a
    /// touch there presses it (probed 2026-12-27; it never happened in a full run on 18.6).
    @MainActor
    static func tapMiddle(of element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    @MainActor
    static func waitEnabled(_ element: XCUIElement, timeout: TimeInterval = 30) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists, element.isEnabled { return true }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return false
    }
}
