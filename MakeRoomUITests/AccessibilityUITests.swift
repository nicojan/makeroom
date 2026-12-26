import XCTest

/// Largest accessibility text size, English then Traditional Chinese: every button with an identifier can be tapped
/// after scrolling to it, on Choose what to look at, the deck, Your space and the delete list. Dark mode renders the
/// same screens.
final class AccessibilityUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = true }

    private static let xxxl = "UICTContentSizeCategoryAccessibilityXXXL"
    private enum Lang: String, CaseIterable {
        case en, zhHant = "zh-Hant"
        var arguments: [String] {
            switch self {
            case .en: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            case .zhHant: ["-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW"]
            }
        }
    }

    @MainActor
    private func launch(_ lang: Lang, size: String? = AccessibilityUITests.xxxl, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        var args = lang.arguments + ["-uitest-reset", "-uitest-seed", "12:3", "-uitest-add-largest", "2", "-uitest-no-swipe-hint"] + extra
        if let size { args += ["-UIPreferredContentSizeCategoryName", size] }
        app.launchArguments = args
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // The scan has finished and put the two largest on the list ("15 done" on the deck's debug marker).
        let marker = app.descendants(matching: .any)[AXID.debugLibrary]
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline, !(marker.exists && marker.label.hasSuffix(" done")) {
            SeededLaunch.answerSetupPrompts(springboard)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(marker.exists && marker.label.hasSuffix(" done"), "the scan never finished within 180 s of launch (\(lang.rawValue))")
        return app
    }

    /// Scrolls each identified button of this screen into view, then checks it is tappable and, apart from the
    /// system's own navigation-bar buttons, at least 44 pt tall. Only identifiers that belong to the screen are
    /// checked: a screen under a full-screen cover stays in the accessibility tree, and is not the one being used.
    @MainActor
    private func assertButtonsHittable(_ app: XCUIApplication, screen: String, prefixes: [String], minimum: Int,
                                       file: StaticString = #filePath, line: UInt = #line) {
        let all = app.buttons.allElementsBoundByIndex.filter { button in
            button.exists && prefixes.contains { button.identifier.hasPrefix($0) }
        }
        // Rows repeat one layout, so the first three of each identifier stand for all of them.
        var seen: [String: Int] = [:]
        let buttons = all.filter { button in
            seen[button.identifier, default: 0] += 1
            return seen[button.identifier, default: 0] <= 3
        }
        let ids = Set(buttons.map(\.identifier))
        XCTAssertGreaterThanOrEqual(ids.count, minimum, "\(screen): expected buttons, found \(ids.sorted())", file: file, line: line)
        attach(app, screen)
        for button in buttons {
            reveal(button, in: app)
            if !button.isHittable { attach(app, "\(screen) NOT TAPPABLE \(button.identifier)") }
            XCTAssertTrue(button.isHittable, "\(screen): \(button.identifier) is not tappable", file: file, line: line)
            if !Self.navigationBarButtons.contains(button.identifier) {
                XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(button), 44, "\(screen): \(button.identifier) under 44 pt", file: file, line: line)
            }
        }
    }

    /// Drags the lower middle of the screen, where the list scrolls on every screen (above the delete list bar) until the
    /// element can be tapped: down first, then back up to the top.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        func drag(from: CGFloat, to: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
        }
        // Two grips, the upper and the lower part of the screen, as a list under a fixed header scrolls only below it.
        var tries = 0
        while !element.isHittable, tries < 25 {
            drag(from: 0.4, to: 0.2)
            if !element.isHittable { drag(from: 0.68, to: 0.54) }
            tries += 1
        }
        tries = 0
        while !element.isHittable, tries < 40 {
            drag(from: 0.2, to: 0.4)
            if !element.isHittable { drag(from: 0.54, to: 0.68) }
            tries += 1
        }
    }

    /// Taps the middle of the part of a tall button that is on screen above the delete list bar. At the largest sizes
    /// a card can be taller than the room above the bars, and its centre may be under them.
    @MainActor
    private func tapVisiblePart(of element: XCUIElement, in app: XCUIApplication) {
        let screen = app.windows.firstMatch.frame
        // A tall card can count as tappable while only its top edge shows. Bring its top into the upper half.
        var pulls = 0
        while element.frame.minY > screen.height * 0.5, pulls < 15 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            pulls += 1
        }
        // The other way round: a tall card whose top has scrolled up under the navigation bar, so that only its foot
        // shows. Bring its top back into view.
        pulls = 0
        while element.frame.minY < screen.height * 0.1, element.frame.height > screen.height * 0.15, pulls < 15 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
            pulls += 1
        }
        let frame = element.frame
        let top = max(frame.minY, screen.height * 0.25)
        let bottom = min(frame.maxY, screen.height * 0.7)
        guard bottom > top else { element.tap(); return }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: (top + bottom) / 2)).tap()
    }

    /// Buttons in the system navigation bar: iOS sizes them, and the Simulator reports their frame at 36 pt.
    private static let navigationBarButtons: Set<String> = ["yourSpace.close", "chooser.close", "deleteCheck.close"]

    @MainActor
    private func visitScreens(_ lang: Lang, app: XCUIApplication, checkButtons: Bool) {
        // Choose what to look at, from the deck's name; then a fresh Biggest first deck, built from the whole library.
        let chooser = app.buttons[AXID.deckChooser].firstMatch
        XCTAssertTrue(chooser.waitForExistence(timeout: 30))
        chooser.tap()
        XCTAssertTrue(app.descendants(matching: .any)[AXID.chooserSheet].waitForExistence(timeout: 10))
        if checkButtons { assertButtonsHittable(app, screen: "Choose (\(lang.rawValue))", prefixes: ["chooser."], minimum: 4) }
        let biggestFirst = app.buttons[AXID.chooserBiggestFirst].firstMatch
        reveal(biggestFirst, in: app)
        attach(app, "before opening the deck (\(lang.rawValue))")
        tapVisiblePart(of: biggestFirst, in: app)
        let closed = app.descendants(matching: .any)[AXID.chooserSheet].waitForNonExistence(timeout: 15)
        if !closed { attach(app, "deck did not open (\(lang.rawValue)) frame \(biggestFirst.frame)") }
        XCTAssertTrue(closed)
        if checkButtons {
            assertButtonsHittable(app, screen: "Deck (\(lang.rawValue))", prefixes: ["deck."], minimum: 3)
            checkSharedWarning(lang, app: app)
        }

        // Your space, from Menu.
        let menu = app.buttons[AXID.deckMenu].firstMatch
        reveal(menu, in: app)
        menu.tap()
        XCTAssertTrue(app.descendants(matching: .any)[AXID.yourSpaceSheet].waitForExistence(timeout: 10))
        if checkButtons {
            assertButtonsHittable(app, screen: "Your space (\(lang.rawValue))", prefixes: ["home.", "yourSpace."], minimum: 3)
        }

        let open = app.buttons["deleteBar.open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.tap()
        XCTAssertTrue(app.descendants(matching: .any)["deleteCheck"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["deleteList.header"].waitForExistence(timeout: 10))
        if checkButtons {
            assertButtonsHittable(app, screen: "Delete list (\(lang.rawValue))", prefixes: ["deleteList.", "deleteCheck."], minimum: 2)
            checkConfirmation(lang, app: app)
        }
    }

    /// Yes to the role question in Your space, so decks cover the Shared Library: until it is answered they hold only
    /// the person's own library (final review Important 6), and the shared warning would never come. Its three answers
    /// are checked for reach at this size first.
    @MainActor
    private func answerTheRoleQuestionYes(_ lang: Lang, app: XCUIApplication) {
        let menu = app.buttons[AXID.deckMenu].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        XCTAssertTrue(app.descendants(matching: .any)[AXID.yourSpaceSheet].waitForExistence(timeout: 10))
        let question = app.descendants(matching: .any)[AXID.homeRoleQuestion]
        XCTAssertTrue(question.waitForExistence(timeout: 20), "the role question (\(lang.rawValue))")
        let answers = question.buttons.allElementsBoundByIndex
        XCTAssertEqual(answers.count, 3, "Yes, No and Not sure (\(lang.rawValue))")
        // The delete list bar floats over the foot of Your space (two items are on the list), and a button under it
        // still counts as hittable: each answer is brought up clear of the bar and checked against the bar's top, not
        // only for hittable. A missing bar fails here rather than skipping the check.
        let bar = app.buttons["deleteBar.open"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "the delete list bar shows over Your space (\(lang.rawValue))")
        for answer in answers {
            reveal(answer, in: app)
            bringClear(of: bar, answer, app: app)
            XCTAssertTrue(answer.isHittable, "role question (\(lang.rawValue)): \(answer.label) is not tappable")
            XCTAssertLessThanOrEqual(answer.frame.maxY, bar.frame.minY,
                                     "role question (\(lang.rawValue)): \(answer.label) sits under the delete list bar")
            XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(answer), 44, "role question (\(lang.rawValue)): \(answer.label) under 44 pt")
        }
        let yes = question.buttons.element(boundBy: 0)
        reveal(yes, in: app)
        bringClear(of: bar, yes, app: app)
        Thread.sleep(forTimeInterval: 1)  // a tap on a page still gliding only stops it
        yes.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 10), "Yes answered the role question (\(lang.rawValue))")
        app.buttons[AXID.yourSpaceClose].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)[AXID.yourSpaceSheet].waitForNonExistence(timeout: 10))
    }

    /// Slow drags from the left margin until `element` sits at least 80 pt above the delete list bar.
    @MainActor
    private func bringClear(of bar: XCUIElement, _ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<8 where element.frame.maxY > bar.frame.minY - 80 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.35)),
                       withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        // On a busy Mac the page can glide on after the drag, and nothing on a gliding page counts as tappable.
        var last = element.frame
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.3)
            let now = element.frame
            if now == last, element.isHittable { return }
            last = now
        }
    }

    /// The Shared Library warning (the three largest items look like someone else's: the two on the list, and the deck's first card): its three buttons stay
    /// reachable at the largest text size. Answering Keep closes it and changes nothing.
    @MainActor
    private func checkSharedWarning(_ lang: Lang, app: XCUIApplication) {
        let delete = app.buttons["deck.delete"].firstMatch
        // Delete is refused until the card's picture has loaded.
        XCTAssertTrue(SeededLaunch.waitEnabled(delete), "the card (\(lang.rawValue)) never finished loading")
        reveal(delete, in: app)
        delete.tap()
        let sheet = app.descendants(matching: .any)["deck.sharedWarning"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "Shared warning (\(lang.rawValue)) did not open on the deck's first card")
        assertButtonsHittable(app, screen: "Shared warning (\(lang.rawValue))", prefixes: ["deck.warning."], minimum: 3)
        let keep = app.buttons["deck.warning.keep"].firstMatch
        if keep.isHittable { keep.tap() }
    }

    /// The first confirmation: both buttons reachable at the largest text size. Cancel closes it with nothing moved.
    @MainActor
    private func checkConfirmation(_ lang: Lang, app: XCUIApplication) {
        let delete = app.buttons["deleteList.delete"].firstMatch
        reveal(delete, in: app)
        delete.tap()
        let sheet = app.descendants(matching: .any)["confirm.sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 15), "Confirmation (\(lang.rawValue)) did not open")
        assertButtonsHittable(app, screen: "Confirmation (\(lang.rawValue))", prefixes: ["confirm."], minimum: 2)
        let cancel = app.buttons["confirm.cancel"].firstMatch
        if cancel.isHittable { cancel.tap() }
    }

    @MainActor
    func testAccessibilityXXXLButtonsHittable() {
        for lang in Lang.allCases {
            let app = launch(lang, extra: ["-uitest-shared-others", "3"])
            answerTheRoleQuestionYes(lang, app: app)
            visitScreens(lang, app: app, checkButtons: true)
            app.terminate()
        }
    }

    @MainActor
    func testDarkModeLaunches() {
        // The Simulator's own appearance switch does not reach the app on this runtime, so the debug flag
        // draws the app in dark mode, and every screenshot is checked to really be dark.
        let app = launch(.en, size: nil, extra: ["-uitest-dark"])
        XCTAssertTrue(app.descendants(matching: .any)["deck.screen"].waitForExistence(timeout: 30))
        attach(app, "dark-deck")
        app.buttons[AXID.deckChooser].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)[AXID.chooserSheet].waitForExistence(timeout: 10))
        attach(app, "dark-choose")
        app.buttons[AXID.chooserClose].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)[AXID.chooserSheet].waitForNonExistence(timeout: 10))
        app.buttons[AXID.deckMenu].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home.headline"].waitForExistence(timeout: 10))
        attach(app, "dark-your-space")
        let open = app.buttons["deleteBar.open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.tap()
        XCTAssertTrue(app.descendants(matching: .any)["deleteList.header"].waitForExistence(timeout: 10))
        attach(app, "dark-delete-list")
    }

    /// Average brightness of a screenshot, 0 (black) to 1 (white), by drawing it down to one pixel.
    private func brightness(of image: UIImage) -> CGFloat? {
        guard let cgImage = image.cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let drawn = pixel.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        return (0.299 * CGFloat(pixel[0]) + 0.587 * CGFloat(pixel[1]) + 0.114 * CGFloat(pixel[2])) / 255
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        if name.hasPrefix("dark-") {
            let value = brightness(of: screenshot.image)
            XCTAssertNotNil(value, "\(name): could not measure the screenshot")
            XCTAssertLessThan(value ?? 1, 0.45, "\(name) is not dark (brightness \(value ?? -1))")
        }
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
