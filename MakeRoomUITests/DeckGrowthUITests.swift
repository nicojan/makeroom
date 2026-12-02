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
            let confirm = springboard.alerts.buttons["Delete"]
            if confirm.exists { confirm.tap() }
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
        // A deck shows no scan banner: it would push the card down, then let it jump up when the scan ends (checked
        // below). Whether a banner is drawn over Close cannot be read here: the screen under the deck keeps its own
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
        delete.tap()
        XCTAssertEqual(SeededLaunch.position(SeededLaunch.any(app, AXID.deckPosition).label)?.index, 2)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Each tab while the scan runs: the scan banner sits above the navigation bar, never over it.
    @MainActor
    func testTabsDuringTheScanKeepTheirBarsBelowTheBanner() {
        let app = launchDuringScan()
        let banner = SeededLaunch.any(app, AXID.scanBanner)
        for tab in ["Home", "Biggest", "One by one"] {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(banner.waitForExistence(timeout: 5), "\(tab): the scan is still running")
            let bar = app.navigationBars.firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 5), tab)
            attach(app, "\(tab) while scanning")
            XCTAssertGreaterThanOrEqual(bar.frame.minY, banner.frame.maxY - 0.5, "\(tab): the bar is below the scan banner")
        }
    }

    /// A preview opened from Biggest while the scan runs: the scan banner stays above its Close and Info.
    @MainActor
    func testPreviewDuringTheScanKeepsCloseBelowTheBanner() {
        let app = launchDuringScan()
        app.tabBars.buttons["Biggest"].tap()
        let row = app.descendants(matching: .any).matching(identifier: "row.info").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let close = SeededLaunch.button(app, AXID.previewClose)
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        let banner = SeededLaunch.any(app, AXID.scanBanner)
        XCTAssertTrue(banner.exists, "the scan is still running")
        attach(app, "See it bigger while scanning")
        XCTAssertGreaterThanOrEqual(close.frame.minY, banner.frame.maxY - 0.5, "Close is below the scan banner")
        XCTAssertGreaterThanOrEqual(SeededLaunch.button(app, AXID.previewInfoButton).frame.minY, banner.frame.maxY - 0.5)
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "back on Biggest")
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
