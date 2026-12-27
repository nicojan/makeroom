import XCTest

/// Ruling 58.3: a Biggest first deck opened while the first scan is still running (the deck the app opens on, with
/// no saved scan yet) grows as the scan finds more, without moving the card on screen or the layout around it. `-uitest-paced-scan 1.5` makes the seeded library
/// (15 items or more; SeededLaunch allows for leftovers the reset could not remove) arrive one item every 1.5 s, so
/// the deck opens part-full.
final class DeckGrowthUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    private static let xxxl = "UICTContentSizeCategoryAccessibilityXXXL"
    /// The fewest cards the whole seeded library gives: 15 items less the favourite, which the deck skips.
    private static let cards = 14

    /// Launches on a fresh seeded library with the scan slowed down, and waits for the deck.
    @MainActor
    private func launchDuringScan(pace: String = "1.5", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-uitest-reset", "-uitest-seed", "12:3",
                               "-uitest-no-swipe-hint", "-uitest-paced-scan", pace] + extra
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deck = SeededLaunch.any(app, AXID.deckScreen)
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline, !deck.exists {
            SeededLaunch.answerSetupPrompts(springboard)
            Thread.sleep(forTimeInterval: 0.5)
        }
        return app
    }

    /// The same: the deck it opens on is Biggest first, opened while the scan runs.
    @MainActor
    private func openDeckDuringScan(extra: [String] = []) -> XCUIApplication {
        let app = launchDuringScan(extra: extra)
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 15))
        XCTAssertTrue(SeededLaunch.any(app, AXID.debugLibrary).label.hasSuffix("scanning"), "the scan is still running")
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckChooser).label.hasPrefix("Biggest first"))
        return app
    }

    /// The first "N of M" the deck shows, once a card is on screen. Read from the card's spoken label ("Biggest first · 1 of
    /// 3. …"): while the first scan runs the header's caption says "Still finding your biggest items…" instead of a count.
    @MainActor
    private func firstPosition(_ app: XCUIApplication) -> (index: Int, count: Int)? {
        let label = SeededLaunch.any(app, AXID.deckCard)
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if label.exists, let position = SeededLaunch.position(label.label) { return position }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return nil
    }

    /// Waits until the deck has stopped growing (the scan has ended: the paced scan sends an item every 1.5 s and
    /// its end 1.5 s after the last, and the deck rebuilds at most once a second), and returns its last position.
    /// `cardTop`: where the card must stay on every poll while the deck grows.
    @MainActor
    private func wholePosition(_ app: XCUIApplication, cardTop: CGFloat) -> (index: Int, count: Int)? {
        let label = SeededLaunch.any(app, AXID.deckCard)
        let card = SeededLaunch.any(app, AXID.deckCard)
        var last: (index: Int, count: Int)?
        var stableSince = Date()
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            let now = SeededLaunch.position(label.label) ?? last
            if now?.count != last?.count { stableSince = Date() }
            last = now
            XCTAssertEqual(card.frame.minY, cardTop, accuracy: 0.5, "the card moved while the deck grew (\(now?.count ?? 0) cards)")
            if let count = last?.count, count >= Self.cards, Date().timeIntervalSince(stableSince) > 8 { return last }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return last
    }

    @MainActor
    private func checkGrowth(_ app: XCUIApplication, screenshot name: String) {
        guard let early = firstPosition(app) else { return XCTFail("no card while the scan ran") }
        XCTAssertLessThan(early.count, Self.cards, "the deck opened before the scan found everything")
        XCTAssertEqual(early.index, 1)
        let card = SeededLaunch.any(app, AXID.deckCard)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let cardTop = card.frame.minY
        let menu = SeededLaunch.button(app, AXID.deckMenu)
        let menuFrame = menu.frame
        let chooserFrame = SeededLaunch.button(app, AXID.deckChooser).frame
        attach(app, "\(name) while growing")
        // The deck shows no scan banner: its leaving at the scan's end would move Delete and Keep (checked below for
        // the card).
        XCTAssertFalse(SeededLaunch.any(app, AXID.scanBanner).exists, "no scan banner on the deck")
        XCTAssertTrue(menu.isHittable)

        let whole = wholePosition(app, cardTop: cardTop)
        XCTAssertGreaterThanOrEqual(whole?.count ?? 0, Self.cards, "the deck grew to the whole library")
        XCTAssertGreaterThan(whole?.count ?? 0, early.count, "the deck grew")
        XCTAssertEqual(whole?.index, 1, "growing never moves the card on screen")
        // The count has been still for 8 s, so the scan has ended: that must not have moved anything either.
        XCTAssertEqual(card.frame.minY, cardTop, accuracy: 0.5, "the scan's end did not move the card")
        XCTAssertEqual(SeededLaunch.button(app, AXID.deckMenu).frame, menuFrame, "Menu stayed put")
        XCTAssertEqual(SeededLaunch.button(app, AXID.deckChooser).frame, chooserFrame, "the deck's name stayed put")
        attach(app, "\(name) grown")
        // Ruling 61: Undo's label never wraps ("Und / o" at the largest size), so it is no taller than Menu.
        XCTAssertEqual(SeededLaunch.button(app, AXID.deckUndo).frame.height, menuFrame.height, accuracy: 0.5,
                       "Undo's label is on one line")

        // Still a working deck afterwards.
        let delete = SeededLaunch.button(app, AXID.deckDelete)
        XCTAssertTrue(SeededLaunch.waitEnabled(delete))
        // At the largest text sizes the deck scrolls (as everywhere else in the app) and Delete starts below the fold.
        var drags = 0
        while !delete.isHittable, drags < 6 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
            drags += 1
        }
        XCTAssertTrue(delete.isHittable)
        SeededLaunch.deckDelete(app) { delete.tap() }
        XCTAssertEqual(SeededLaunch.position(SeededLaunch.any(app, AXID.deckCard).label)?.index, 2)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Before the first scan has found anything, a plain spinner says the app is busy, with the words under it.
    @MainActor
    func testTheWaitForTheFirstItemShowsASpinner() {
        // The first item comes 10 s after the scan starts.
        let app = launchDuringScan(pace: "10")
        XCTAssertTrue(app.staticTexts["Still looking through your photos…"].waitForExistence(timeout: 5), "nothing found yet")
        XCTAssertTrue(app.activityIndicators.firstMatch.exists, "a spinner while the app looks")
        attach(app, "waiting for the first item")
    }

    /// Your space while the scan runs: the scan banner sits at the bottom, clear of the navigation bar (Ruling 61).
    @MainActor
    func testYourSpaceDuringTheScanShowsTheBannerAtTheBottom() {
        let app = launchDuringScan()
        SeededLaunch.openYourSpace(app)
        let banner = SeededLaunch.any(app, AXID.scanBanner)
        XCTAssertTrue(banner.waitForExistence(timeout: 5), "the scan is still running")
        let bar = app.navigationBars["Your space"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        attach(app, "Your space while scanning")
        XCTAssertGreaterThanOrEqual(banner.frame.minY, bar.frame.maxY, "the banner is below the navigation bar")
        XCTAssertGreaterThan(banner.frame.minY, app.frame.midY, "the banner is at the bottom")
        XCTAssertLessThanOrEqual(banner.frame.maxY, app.frame.maxY, "the banner is on screen")
    }

    /// Ruling 61: when the first scan ends, nothing in Your space moves (the banner used to sit above the screen and
    /// let it jump up 40 to 44 pt, so a tap at that moment could land on the wrong row). It says it is still counting
    /// while the scan runs, in place of a videos/photos split that would read "Photos 0 KB".
    @MainActor
    func testScanEndMovesNothingInYourSpace() {
        let app = launchDuringScan()
        SeededLaunch.openYourSpace(app)
        let banner = SeededLaunch.any(app, AXID.scanBanner)
        let headline = SeededLaunch.any(app, AXID.homeHeadline)
        XCTAssertTrue(headline.waitForExistence(timeout: 10))
        let enough = Date().addingTimeInterval(60)
        while Date() < enough, (Self.scanned(banner.label) ?? 0) < 12 { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertGreaterThanOrEqual(Self.scanned(banner.label) ?? 0, 12, "12 items scanned while the scan still runs")
        XCTAssertTrue(banner.exists, "the scan is still running")
        XCTAssertTrue(SeededLaunch.any(app, AXID.homeCounting).exists, "Your space says it is still counting")
        XCTAssertFalse(app.staticTexts["Photos 0\u{00A0}KB"].exists)
        let headlineFrame = headline.frame
        let keptFrame = SeededLaunch.button(app, AXID.yourSpaceKept).frame
        let closeFrame = SeededLaunch.button(app, AXID.yourSpaceClose).frame
        attach(app, "Your space while scanning")

        XCTAssertTrue(banner.waitForNonExistence(timeout: 120), "the scan ended")
        Thread.sleep(forTimeInterval: 1)
        attach(app, "Your space after the scan")
        // Its width follows the number, which grows; its place must not change.
        XCTAssertEqual(headline.frame.minY, headlineFrame.minY, accuracy: 0.5, "the headline stayed put")
        XCTAssertEqual(SeededLaunch.button(app, AXID.yourSpaceClose).frame, closeFrame, "Close stayed put")
        XCTAssertEqual(SeededLaunch.button(app, AXID.yourSpaceKept).frame.minY, keptFrame.minY, accuracy: 0.5,
                       "Things you kept stayed put")
        XCTAssertFalse(SeededLaunch.any(app, AXID.homeCounting).exists, "the counting line goes when the scan ends")
    }

    /// "Still scanning: 12 of 21 · order may change" -> 12
    private static func scanned(_ label: String) -> Int? {
        guard let range = label.range(of: #"\d[\d,]*"#, options: .regularExpression) else { return nil }
        return Int(label[range].replacingOccurrences(of: ",", with: ""))
    }

    /// "See it bigger" while the scan runs shows no banner: Delete and Keep sit at the bottom, and the banner's leaving
    /// would move them (Ruling 61). Close works.
    @MainActor
    func testPreviewDuringTheScanShowsNoBanner() {
        let app = launchDuringScan()
        let bigger = SeededLaunch.button(app, AXID.deckBigger)
        XCTAssertTrue(bigger.waitForExistence(timeout: 30))
        bigger.tap()
        let close = SeededLaunch.button(app, AXID.previewClose)
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        attach(app, "See it bigger while scanning")
        let preview = SeededLaunch.any(app, AXID.previewScreen)
        XCTAssertFalse(preview.descendants(matching: .any).matching(identifier: AXID.scanBanner).firstMatch.exists,
                       "Preview shows no scan banner")
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(SeededLaunch.button(app, AXID.deckBigger).waitForExistence(timeout: 5), "back on the deck")
    }

    /// Ruling 58.3: the card on screen is fixed when the deck opens, so an item bigger than it, found later in the scan,
    /// cannot take its place. It must still be in the deck: behind the first card, biggest first. A card after the
    /// first that is bigger than the first can only have been found after the deck opened, since the deck was biggest
    /// first when it was built.
    @MainActor
    func testBiggerItemsFoundLaterComeAfterTheFirstCard() {
        let app = openDeckDuringScan()
        guard let early = firstPosition(app) else { return XCTFail("no card while the scan ran") }
        XCTAssertLessThan(early.count, Self.cards, "the deck opened before the scan found everything")
        let card = SeededLaunch.any(app, AXID.deckCard)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        guard let first = Self.bytes(card.label) else { return XCTFail("no size in \(card.label)") }
        guard let whole = wholePosition(app, cardTop: card.frame.minY) else { return XCTFail("the deck never settled") }
        XCTAssertEqual(whole.index, 1, "the first card stayed on screen")
        XCTAssertEqual(Self.bytes(card.label), first, "the first card is the same item")

        var later: [Double] = []
        let skip = SeededLaunch.button(app, AXID.deckSkip)
        for place in 2...whole.count {
            skip.tap()
            let label = SeededLaunch.any(app, AXID.deckCard).label
            XCTAssertEqual(SeededLaunch.position(label)?.index, place, label)
            guard let size = Self.bytes(card.label) else { return XCTFail("no size in \(card.label)") }
            later.append(size)
        }
        XCTAssertEqual(later, later.sorted(by: >), "the cards after the first are biggest first")
        XCTAssertTrue(later.contains { $0 > first },
                      "an item bigger than the first card (\(first) bytes), found later, is in the deck: \(later)")
    }

    /// "Biggest first · 1 of 9. 3.6 MB. Photo. …" -> 3.6e6 (the first size in the label).
    private static func bytes(_ label: String) -> Double? {
        guard let range = label.range(of: #"[\d.,]+[ \x{00A0}](KB|MB|GB)"#, options: .regularExpression) else { return nil }
        let parts = label[range].split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" })
        guard let value = Double(parts[0].replacingOccurrences(of: ",", with: "")) else { return nil }
        let scale: Double = switch parts[1] { case "KB": 1e3; case "MB": 1e6; default: 1e9 }
        return value * scale
    }

    @MainActor
    func testABiggestFirstDeckOpenedDuringTheScanGrows() {
        checkGrowth(openDeckDuringScan(), screenshot: "default size")
    }

    /// At the largest text size the header and card hold still while the deck grows and when the scan ends, and Delete
    /// can be reached. The seeded count only goes from one digit to two, which crosses no line break, so this does not prove the
    /// hidden long-count reserve is needed (it passes without it); it checks the layout around it.
    @MainActor
    func testGrowingDeckHeaderHoldsStillAtTheLargestTextSize() {
        checkGrowth(openDeckDuringScan(extra: ["-UIPreferredContentSizeCategoryName", Self.xxxl]), screenshot: "AX5")
    }
}
