import XCTest

/// Seeded library: 12 photos and 3 videos, no Shared Library. The first photo is a favourite and the first
/// video is three years old. A seeded run asks the system to delete earlier seeded assets, so the helper
/// confirms that one prompt and nothing else.
final class BiggestUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() {
        continueAfterFailure = false
    }

    /// The Simulator may hold a few photos of its own besides the seeded 15, so tests compare against the count
    /// the list settles on rather than a fixed number.
    private struct Launched {
        let app: XCUIApplication
        let total: Int
    }

    @MainActor
    private func launchBiggest(seed: String = "12:3", atLeast: Int = 15) -> Launched {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-uitest-reset", "-uitest-seed", seed]
        app.launch()
        let tab = app.tabBars.buttons["Biggest"]
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline, !tab.exists {
            SeededLaunch.answerSetupPrompts(springboard)
            Thread.sleep(forTimeInterval: 0.5)
        }
        tab.tap()
        return Launched(app: app, total: settledCount(app, atLeast: atLeast))
    }

    /// Waits for the match count to reach at least the seeded count and then stop changing for a few seconds.
    @MainActor
    private func settledCount(_ app: XCUIApplication, atLeast: Int = 15) -> Int {
        var last = -1
        var stableSince = Date()
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            let now = matchCount(app) ?? -1
            if now != last { last = now; stableSince = Date() }
            if last >= atLeast, Date().timeIntervalSince(stableSince) > 3 { return last }
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTFail("the list never settled at \(atLeast) or more items (last \(last))")
        return max(last, 0)
    }

    private func matchLine(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["biggest.matchLine"] }

    private func matchCount(_ app: XCUIApplication) -> Int? {
        let line = matchLine(app)
        guard line.exists else { return nil }
        return line.label.range(of: #"^\d+"#, options: .regularExpression).flatMap { Int(line.label[$0]) }
    }

    @MainActor
    private func waitForMatchCount(_ app: XCUIApplication, _ count: Int, timeout: TimeInterval = 30) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, matchCount(app) != count { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertEqual(matchCount(app), count, matchLine(app).exists ? matchLine(app).label : "no match line")
    }

    /// The sheet is a lazy list, so a control far down does not exist until it has been scrolled near.
    @MainActor
    private func scrollSheet(to element: XCUIElement, in app: XCUIApplication) {
        let sheet = app.descendants(matching: .any)["biggest.moreSheet"]
        var tries = 0
        while !(element.exists && element.isHittable), tries < 8 {
            sheet.swipeUp()
            tries += 1
        }
    }

    private func rowInfos(_ app: XCUIApplication) -> [XCUIElement] {
        app.descendants(matching: .any).matching(identifier: "row.info").allElementsBoundByIndex
    }

    /// "4.2 GB", "812 KB" at the start of a row label, in bytes.
    private func bytes(fromRowLabel label: String) -> Double? {
        guard let match = label.range(of: #"^[\d.]+[ \x{00A0}](KB|MB|GB|TB)"#, options: .regularExpression) else { return nil }
        let pieces = label[match].split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" })
        guard let value = Double(pieces[0]) else { return nil }
        let scale: [String: Double] = ["KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
        return value * (scale[String(pieces[1])] ?? 0)
    }

    private func onListCount(_ app: XCUIApplication) -> Int? {
        let summary = app.staticTexts["deleteBar.summary"]
        guard summary.exists else { return nil }
        return summary.label.range(of: #"\d+(?= items?)"#, options: .regularExpression).flatMap { Int(summary.label[$0]) }
    }

    /// The Show and Date dropdowns are one line each, side by side or stacked; never "Show: / Everything" on two
    /// lines next to a one-line Date (Ruling 63).
    @MainActor
    func testShowAndDateDropdownsAreOneLineEach() {
        let app = SeededLaunch.launch(testCase: self).app
        let show = SeededLaunch.any(app, AXID.biggestShow)
        let date = SeededLaunch.any(app, AXID.biggestDate)
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        XCTAssertEqual(show.frame.height, date.frame.height, accuracy: 1, "show \(show.frame) date \(date.frame)")
        // The button is 44 pt either way, so the words themselves are measured: one line of body text is about 22 pt.
        for menu in [show, date] {
            let words = menu.descendants(matching: .staticText).firstMatch
            XCTAssertTrue(words.exists, menu.debugDescription)
            XCTAssertLessThan(words.frame.height, 30, "\(words.label) wraps: \(words.frame)")
        }
    }

    @MainActor
    func testRowsSortedBySizeDescending() {
        let launched = launchBiggest()
        let app = launched.app
        let infos = rowInfos(app)
        XCTAssertGreaterThanOrEqual(infos.count, 3)
        let sizes = infos.prefix(3).compactMap { bytes(fromRowLabel: $0.label) }
        XCTAssertEqual(sizes.count, 3, infos.prefix(3).map(\.label).joined(separator: " | "))
        XCTAssertGreaterThanOrEqual(sizes[0], sizes[1])
        XCTAssertGreaterThanOrEqual(sizes[1], sizes[2])
    }

    /// Biggest builds only the rows on screen, on opening and after a Delete (Ruling 75). Before, a ForEach of sections
    /// and an `if` at the top of each row made List build every row in the result both times: about 30,000 rows on a
    /// real library, seconds of a frozen screen after each Keep or Delete, even from a deck with Biggest behind it.
    @MainActor
    func testOnlyTheRowsOnScreenAreBuilt() {
        let launched = launchBiggest(seed: "30:3", atLeast: 33)
        let app = launched.app
        let built = app.descendants(matching: .any)["debug.rowsBuilt"]
        XCTAssertTrue(built.waitForExistence(timeout: 5))
        let onScreen = app.buttons.matching(identifier: "row.delete").allElementsBoundByIndex.filter(\.isHittable).count
        // The list must run well past the screen, or building every row would look the same as building a screenful.
        XCTAssertGreaterThan(launched.total, onScreen * 2, "list of \(launched.total), \(onScreen) on screen")
        let opened = Int(built.value as? String ?? "") ?? -1
        XCTAssertGreaterThan(opened, 0)
        XCTAssertLessThan(opened, launched.total, "built \(opened) of \(launched.total) rows on opening, \(onScreen) on screen")
        app.buttons.matching(identifier: "row.delete").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["deleteBar.summary"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 2)  // the list's new snapshot lands after the bar
        let afterDelete = Int(built.value as? String ?? "") ?? -1
        XCTAssertLessThan(afterDelete, launched.total, "built \(afterDelete) of \(launched.total) rows after a Delete")
    }

    @MainActor
    func testDeleteButtonTogglesToOnListAndBarAppears() {
        let launched = launchBiggest()
        let app = launched.app
        XCTAssertFalse(app.buttons["deleteBar.open"].exists)
        let button = app.buttons.matching(identifier: "row.delete").firstMatch
        XCTAssertEqual(button.label, "Delete")
        XCTAssertGreaterThanOrEqual(SeededLaunch.drawnHeight(button), 44)
        button.tap()
        XCTAssertTrue(app.staticTexts["deleteBar.summary"].waitForExistence(timeout: 5))
        XCTAssertEqual(onListCount(app), 1)
        let after = app.buttons.matching(identifier: "row.delete").firstMatch
        XCTAssertEqual(after.label, "On list")
        after.tap()  // tapping again takes it off, with Undo
        XCTAssertTrue(app.buttons["undo.button"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["deleteBar.summary"].waitForExistence(timeout: 2))
        XCTAssertEqual(app.buttons.matching(identifier: "row.delete").firstMatch.label, "Delete")
    }

    @MainActor
    func testFirstAddShowsReassurance() {
        let launched = launchBiggest()
        let app = launched.app
        app.buttons.matching(identifier: "row.delete").firstMatch.tap()
        let toast = app.descendants(matching: .any)["undo.toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Added to your delete list. Nothing is deleted yet."].exists)
        XCTAssertFalse(app.buttons["undo.button"].exists, "a notice has nothing to undo")
        // The toast sits in the shell's bottom stack, above the delete bar and clear of the tab bar, on both the iOS 26
        // bar and the iOS 18-25 inset (Ruling 65).
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "biggest-toast"
        shot.lifetime = .keepAlways
        add(shot)
        let bar = SeededLaunch.any(app, AXID.deleteBar)
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(toast.frame.minX, 0, "toast \(toast.frame)")
        XCTAssertLessThanOrEqual(toast.frame.maxX, app.frame.width, "toast \(toast.frame)")
        XCTAssertLessThanOrEqual(toast.frame.maxY, bar.frame.minY + 1, "toast \(toast.frame) above the bar \(bar.frame)")
        XCTAssertLessThanOrEqual(bar.frame.maxY, tabBar.frame.minY + 1, "bar \(bar.frame) above the tab bar \(tabBar.frame)")
    }

    /// At the largest text size on a small screen (run it on the SE), the pinned header and the delete bar still leave
    /// room for the list: before Ruling 65 the title, the count and "Items above" left no row in view at all.
    @MainActor
    func testTheListKeepsRoomAtTheLargestTextSize() {
        let app = SeededLaunch.launch(extraArguments: ["-uitest-add-largest", "2", "-UIPreferredContentSizeCategoryName",
                                                       "UICTContentSizeCategoryAccessibilityXXXL"], testCase: self).app
        let bar = SeededLaunch.any(app, AXID.deleteBar)
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        // Scrolled a little, so "Items above" shows too, as it does once a person starts looking.
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 1.5)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "biggest AccessibilityXXXL"
        shot.lifetime = .keepAlways
        add(shot)
        let line = SeededLaunch.any(app, AXID.biggestMatchLine).frame
        let above = SeededLaunch.any(app, AXID.biggestItemsAbove)
        let top = max(line.maxY, above.exists ? above.frame.maxY : 0)
        let room = bar.frame.minY - top
        XCTAssertGreaterThanOrEqual(room, 150, "room for rows between the header (\(top)) and the delete bar (\(bar.frame.minY))")
    }

    @MainActor
    func testShowVideosFilterLimitsRows() {
        let launched = launchBiggest()
        let app = launched.app
        app.buttons["biggest.show"].tap()
        app.buttons["Videos"].firstMatch.tap()
        waitForMatchCount(app, 3)
        let infos = rowInfos(app)
        XCTAssertEqual(infos.count, 3)
        XCTAssertTrue(infos.allSatisfy { $0.label.contains("Video") }, infos.map(\.label).joined(separator: " | "))
        XCTAssertTrue(app.buttons["Remove Videos"].exists, "the choice shows as a removable chip")
        app.buttons["Remove Videos"].tap()
        waitForMatchCount(app, launched.total)
    }

    @MainActor
    func testAddAllShownThenUndo() {
        let launched = launchBiggest()
        let app = launched.app
        app.buttons["biggest.more"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["biggest.moreSheet"].waitForExistence(timeout: 10))
        let addAll = app.buttons["biggest.addAll"]
        scrollSheet(to: addAll, in: app)
        XCTAssertTrue(addAll.exists)
        XCTAssertTrue(addAll.label.contains("\(launched.total)"), addAll.label)
        addAll.tap()
        XCTAssertTrue(app.staticTexts["deleteBar.summary"].waitForExistence(timeout: 10))
        XCTAssertEqual(onListCount(app), matchCount(app))
        XCTAssertEqual(onListCount(app), launched.total)
        XCTAssertTrue(app.staticTexts["Added \(launched.total) items to the delete list"].exists)
        app.buttons["undo.button"].tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.staticTexts["deleteBar.summary"])
        waitForExpectations(timeout: 10)
    }

    @MainActor
    func testKeepSwipeHidesRowWithUndo() {
        let launched = launchBiggest()
        let app = launched.app
        let first = app.cells.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.swipeRight()
        let keep = app.buttons["Keep"].firstMatch
        if keep.waitForExistence(timeout: 2) { keep.tap() }
        waitForMatchCount(app, launched.total - 1)
        XCTAssertTrue(app.staticTexts["Kept 1 item"].exists)
        app.buttons["undo.button"].tap()
        waitForMatchCount(app, launched.total)
    }

    /// At the largest text size a menu cut "Biggest first" to "Bigg…t first" on the SE, so More options' choices open
    /// as a list on their own page there (Ruling 65): Order opens a page titled Order, every choice on it in full width.
    @MainActor
    func testMoreOptionsOrderOpensAPageAtTheLargestTextSize() {
        let app = SeededLaunch.launch(extraArguments: ["-UIPreferredContentSizeCategoryName",
                                                       "UICTContentSizeCategoryAccessibilityXXXL"], testCase: self).app
        SeededLaunch.button(app, AXID.biggestMore).tap()
        let sheet = SeededLaunch.any(app, AXID.biggestMoreSheet)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let order = sheet.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Order")).firstMatch
        XCTAssertTrue(order.waitForExistence(timeout: 5), "an Order row that opens its choices")
        order.tap()
        XCTAssertTrue(app.navigationBars["Order"].waitForExistence(timeout: 5), "Order opens a page of its choices")
        for choice in ["Biggest first", "Smallest first", "Newest first"] {
            let row = app.buttons[choice]
            XCTAssertTrue(row.waitForExistence(timeout: 3), "\(choice) is on the page")
            XCTAssertTrue(row.isHittable, "\(choice) can be tapped")
            XCTAssertGreaterThanOrEqual(row.frame.minX, 0, "\(choice) starts on the screen")
            XCTAssertLessThanOrEqual(row.frame.maxX, app.frame.width, "\(choice) ends on the screen")
        }
    }

    @MainActor
    func testMoreOptionsOpensWithLiveCountAndSaveNeedsAChoice() {
        let launched = launchBiggest()
        let app = launched.app
        app.buttons["biggest.more"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["biggest.moreSheet"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["biggest.showResults"].exists)
        // Nothing to save yet: the row is not there at all (greyed out it read as faint and broken, Ruling 64), and
        // the footer says how to get it.
        let footer = app.staticTexts["Pick a filter or an order first, then you can save these choices to Home."]
        scrollSheet(to: footer, in: app)
        XCTAssertTrue(footer.exists, "the footer explains how to save")
        XCTAssertFalse(app.buttons["biggest.save"].exists, "no save row while there is nothing to save")
        XCTAssertEqual(app.buttons["biggest.showResults"].label, "Show \(launched.total) items")
        app.buttons["biggest.showResults"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["biggest.moreSheet"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testSaveToHomeAfterAFilterOffersUndo() {
        let launched = launchBiggest()
        let app = launched.app
        app.buttons["biggest.show"].tap()
        app.buttons["Videos"].firstMatch.tap()
        waitForMatchCount(app, 3)
        app.buttons["biggest.more"].tap()
        let save = app.buttons["biggest.save"]
        scrollSheet(to: save, in: app)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let alert = app.alerts["Name this list"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Saved to Home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["undo.button"].exists)
    }
}
