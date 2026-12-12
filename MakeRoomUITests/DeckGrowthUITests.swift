import XCTest

/// Ruling 58.3: a Biggest first deck opened while the first scan is still running grows as the scan finds more,
/// without moving the card on screen or the layout around it. `-uitest-paced-scan 1.5` makes the seeded library
/// (15 items or more; SeededLaunch allows for leftovers the reset could not remove) arrive one item every 1.5 s, so
/// the deck opens part-full.
final class DeckGrowthUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    private static let xxxl = "UICTContentSizeCategoryAccessibilityXXXL"
    /// The fewest cards the whole seeded library gives: 15 items less the favourite, which the deck skips.
    private static let cards = 14

    /// Launches on a fresh seeded library with the scan slowed down, and waits for the tabs.
    @MainActor
    private func launchDuringScan(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-uitest-reset", "-uitest-seed", "12:3",
                               "-uitest-no-swipe-hint", "-uitest-paced-scan", "1.5"] + extra
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let tab = app.tabBars.buttons["One by one"]
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline, !tab.exists {
            SeededLaunch.answerSetupPrompts(springboard)
            Thread.sleep(forTimeInterval: 0.5)
        }
        return app
    }

    /// The same, then opens Biggest first as soon as it can.
    @MainActor
    private func openDeckDuringScan(extra: [String] = []) -> XCUIApplication {
        let app = launchDuringScan(extra: extra)
        app.tabBars.buttons["One by one"].tap()
        let biggest = SeededLaunch.button(app, AXID.oneByOneBiggestFirst)
        XCTAssertTrue(biggest.waitForExistence(timeout: 10))
        XCTAssertTrue(SeededLaunch.any(app, AXID.scanBanner).exists, "the scan is still running")
        biggest.tap()
        XCTAssertTrue(SeededLaunch.any(app, AXID.deckScreen).waitForExistence(timeout: 15))
        return app
    }

    /// The first "N of M" the deck shows, once a card is on screen.
    @MainActor
    private func firstPosition(_ app: XCUIApplication) -> (index: Int, count: Int)? {
        let label = SeededLaunch.any(app, AXID.deckPosition)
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
        let label = SeededLaunch.any(app, AXID.deckPosition)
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
        let close = SeededLaunch.button(app, AXID.deckClose)
        let closeFrame = close.frame
        attach(app, "\(name) while growing")
        // A deck shows no scan banner: its leaving at the scan's end would move Delete and Keep (checked below for the
        // card). Whether a banner is drawn over Close cannot be read here: the screen under the deck keeps its own
        // banner in the accessibility tree at that very spot, so the screenshots are the check.
        XCTAssertTrue(close.isHittable)

        let whole = wholePosition(app, cardTop: cardTop)
        XCTAssertGreaterThanOrEqual(whole?.count ?? 0, Self.cards, "the deck grew to the whole library")
        XCTAssertGreaterThan(whole?.count ?? 0, early.count, "the deck grew")
        XCTAssertEqual(whole?.index, 1, "growing never moves the card on screen")
        // The count has been still for 8 s, so the scan has ended: that must not have moved anything either.
        XCTAssertEqual(card.frame.minY, cardTop, accuracy: 0.5, "the scan's end did not move the card")
        XCTAssertEqual(SeededLaunch.button(app, AXID.deckClose).frame, closeFrame, "Close stayed put")
        attach(app, "\(name) grown")
        // Ruling 61: Undo's label never wraps ("Und / o" at the largest size), so it is no taller than Close.
        XCTAssertEqual(SeededLaunch.button(app, AXID.deckUndo).frame.height, closeFrame.height, accuracy: 0.5,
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
        XCTAssertEqual(SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.index, 2)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Each tab while the scan runs: the scan banner sits at the bottom, above the tab bar, clear of the navigation
    /// bar (Ruling 61).
    @MainActor
    func testTabsDuringTheScanShowTheBannerAboveTheTabBar() {
        let app = launchDuringScan()
        let banner = SeededLaunch.any(app, AXID.scanBanner)
        let tabBar = app.tabBars.firstMatch
        for tab in ["Home", "Biggest", "One by one"] {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(banner.waitForExistence(timeout: 5), "\(tab): the scan is still running")
            let bar = app.navigationBars.firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 5), tab)
            attach(app, "\(tab) while scanning")
            XCTAssertGreaterThanOrEqual(banner.frame.minY, bar.frame.maxY, "\(tab): the banner is below the navigation bar")
            XCTAssertLessThanOrEqual(banner.frame.maxY, tabBar.frame.minY + 0.5, "\(tab): the banner is above the tab bar")
        }
    }

    /// Ruling 61: when the first scan ends, nothing on Home or Biggest moves (the banner used to sit above the screen
    /// and let it jump up 40 to 44 pt, so a tap at that moment could open the wrong item). Home says it is still
    /// counting while the scan runs, in place of a videos/photos split that would read "Photos 0 KB".
    @MainActor
    func testScanEndMovesNothingOnHomeOrBiggest() {
        let app = launchDuringScan()
        let banner = SeededLaunch.any(app, AXID.scanBanner)
        app.tabBars.buttons["Biggest"].tap()
        let row = app.descendants(matching: .any).matching(identifier: AXID.rowInfo).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let more = SeededLaunch.button(app, AXID.biggestMore)
        let rowTop = row.frame.minY
        let moreFrame = more.frame
        app.tabBars.buttons["Home"].tap()
        let headline = SeededLaunch.any(app, AXID.homeHeadline)
        XCTAssertTrue(headline.waitForExistence(timeout: 10))
        // Read "before" once 12 items are in, the size of the scanner's first batch on a real library: Start here's
        // biggest-items row needs 10 items, so before that the paced test library shows another suggestion.
        let enough = Date().addingTimeInterval(60)
        while Date() < enough, (Self.scanned(banner.label) ?? 0) < 12 { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertGreaterThanOrEqual(Self.scanned(banner.label) ?? 0, 12, "12 items scanned while the scan still runs")
        XCTAssertTrue(banner.exists, "the scan is still running")
        XCTAssertTrue(SeededLaunch.any(app, AXID.homeCounting).exists, "Home says it is still counting")
        XCTAssertFalse(app.staticTexts["Photos 0\u{00A0}KB"].exists)
        let headlineFrame = headline.frame
        let settingsFrame = SeededLaunch.button(app, AXID.homeSettings).frame
        attach(app, "Home while scanning")

        XCTAssertTrue(banner.waitForNonExistence(timeout: 120), "the scan ended")
        Thread.sleep(forTimeInterval: 1)
        attach(app, "Home after the scan")
        // Its width follows the number, which grows; its place must not change.
        XCTAssertEqual(headline.frame.minY, headlineFrame.minY, accuracy: 0.5, "the headline stayed put")
        XCTAssertEqual(SeededLaunch.button(app, AXID.homeSettings).frame, settingsFrame, "Settings stayed put")
        XCTAssertFalse(SeededLaunch.any(app, AXID.homeCounting).exists, "the counting line goes when the scan ends")
        app.tabBars.buttons["Biggest"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertEqual(row.frame.minY, rowTop, accuracy: 0.5, "the first row stayed put")
        XCTAssertEqual(more.frame, moreFrame, "More options stayed put")
    }

    /// "Still scanning: 12 of 21 · order may change" -> 12
    private static func scanned(_ label: String) -> Int? {
        guard let range = label.range(of: #"\d[\d,]*"#, options: .regularExpression) else { return nil }
        return Int(label[range].replacingOccurrences(of: ",", with: ""))
    }

    /// A preview opened from Biggest while the scan runs shows no banner: Delete and Keep sit at the bottom, and the
    /// banner's leaving would move them (Ruling 61). Close works.
    @MainActor
    func testPreviewDuringTheScanShowsNoBanner() {
        let app = launchDuringScan()
        app.tabBars.buttons["Biggest"].tap()
        let row = app.descendants(matching: .any).matching(identifier: "row.info").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let close = SeededLaunch.button(app, AXID.previewClose)
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        attach(app, "See it bigger while scanning")
        let preview = SeededLaunch.any(app, AXID.previewScreen)
        XCTAssertFalse(preview.descendants(matching: .any).matching(identifier: AXID.scanBanner).firstMatch.exists,
                       "Preview shows no scan banner")
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "back on Biggest")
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
            let label = SeededLaunch.any(app, AXID.deckPosition).label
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
    /// can be reached. Whether a banner is drawn over Close cannot be read (see `checkGrowth`); the screenshots are the
    /// check. The seeded count only goes from one digit to two, which crosses no line break, so this does not prove the
    /// hidden long-count reserve is needed (it passes without it); it checks the layout around it.
    @MainActor
    func testGrowingDeckHeaderHoldsStillAtTheLargestTextSize() {
        checkGrowth(openDeckDuringScan(extra: ["-UIPreferredContentSizeCategoryName", Self.xxxl]), screenshot: "AX5")
    }
}
