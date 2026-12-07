import XCTest

/// Read-only checks on a physical iPhone that holds a real photo library (release checklist §2 to §4).
///
/// Run only with the MakeRoom-DeviceCheck scheme: its app build has the PhotoKit delete call compiled out
/// (MAKEROOM_NO_DELETE), and this class skips in any other configuration. Every tap goes through `DeviceGuard`.
/// Readings are printed as `MRCHECK key=value` lines and attached to the result, with screenshots. Screenshots can
/// show the person's photos: export them only to a git-ignored folder or a scratch directory, never commit them.
///
/// The methods run in name order. test01 expects a fresh install (it goes through Welcome and the photo alert);
/// the later ones expect access already granted.
@MainActor
final class DeviceReadOnlyUITests: XCTestCase {
    private static let english = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    private static let chinese = ["-AppleLanguages", "(zh-Hant-TW)", "-AppleLocale", "zh_TW"]
    private static let mainlandTerms = ["視頻", "屏幕", "設置", "相冊", "存儲", "設備", "撤銷"]

    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUpWithError() throws {
        #if !MAKEROOM_NO_DELETE
        throw XCTSkip("Run only with the MakeRoom-DeviceCheck scheme (app built with deleting compiled out).")
        #endif
    }

    /// Runs after setUpWithError, so only when the class is not skipped.
    override func setUp() {
        continueAfterFailure = false
        _ = addUIInterruptionMonitor(withDescription: "DeviceGuard: only Allow Full Access") { alert in
            DeviceGuard.handleInterruption(alert)
        }
    }

    // MARK: Safety

    func test00_allowlistsAreSafe() {
        XCTAssertTrue(DeviceGuard.tappableIDs.isDisjoint(with: DeviceGuard.forbiddenIDs))
        XCTAssertTrue(DeviceGuard.tappableLabels.isDisjoint(with: DeviceGuard.forbiddenLabels))
        XCTAssertTrue(DeviceGuard.alertButtons.isDisjoint(with: DeviceGuard.forbiddenLabels))
        XCTAssertTrue(DeviceGuard.settingsCells.isDisjoint(with: DeviceGuard.forbiddenLabels))
        for id in DeviceGuard.tappableIDs {
            XCTAssertFalse(id.lowercased().contains("delete"), "\(id) looks like a delete control")
            XCTAssertFalse(id.lowercased().contains("keep"), "\(id) looks like a keep control")
        }
    }

    // MARK: §3 performance and §4 Welcome, first launch

    /// Fresh install, Traditional Chinese: Welcome, the photo alert, the first-run deck (time to its first card), then
    /// Close and how long the Biggest list takes to show.
    func test01_firstLaunchWelcomeAlertAndTiming() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.chinese)
        let start = app.buttons[AXID.welcomeContinue]
        guard start.waitForExistence(timeout: 20) else {
            throw XCTSkip("not a fresh install: Welcome did not show (uninstall the app first)")
        }
        snap("01-welcome-zh")
        record("welcome.labels", labels(app).joined(separator: " | "))
        DeviceGuard.tap(start)
        let alert = springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 20), "the photo alert never showed")
        Thread.sleep(forTimeInterval: 2)  // let it finish animating in
        let alertLabels = orderedButtonLabels(alert)
        record("alert.buttons", alertLabels.joined(separator: " | "))
        record("alert.title", (try? alert.snapshot())?.label ?? "(snapshot failed)")
        snap("02-alert")
        XCTAssertTrue(DeviceGuard.allowPhotoAccess(alert))
        let granted = Date()
        // Ruling 58.3: the first run lands in a Biggest first deck that fills as the scan runs.
        let deck = app.descendants(matching: .any).matching(identifier: AXID.deckScreen).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 30), "the first-run deck never showed")
        let card = app.descendants(matching: .any).matching(identifier: AXID.deckCard).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 120), "no card in the first-run deck after 120 s")
        record("timing.firstCardSeconds", String(format: "%.1f", Date().timeIntervalSince(granted)))
        record("deck.firstCardLabel", (try? card.snapshot())?.label ?? "(unread: the app did not answer)")
        let title = app.descendants(matching: .any).matching(identifier: AXID.deckPosition).firstMatch
        record("deck.title", (try? title.snapshot())?.label ?? "(unread)")
        snap("03a-first-run-deck")
        DeviceGuard.tap(app.buttons[AXID.deckClose].firstMatch)
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30), "the tabs never showed")
        let closed = Date().addingTimeInterval(10)
        while deck.exists, Date() < closed { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertFalse(deck.exists, "Close left the deck")
        DeviceGuard.tapTab(app, .biggest)
        let firstRow = app.descendants(matching: .any).matching(identifier: AXID.rowInfo).firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 120), "no row in Biggest after 120 s")
        let seconds = Date().timeIntervalSince(granted)
        record("timing.firstRowSeconds", String(format: "%.1f", seconds))
        record("timing.firstRowLabel", (try? firstRow.snapshot())?.label ?? "(unread: the app did not answer)")
        // The scanner's own phase marks, in ms from the start of the scan (Ruling 55), then the app's timeline in
        // ms from iOS's grant: scan start, first batch applied, tabs shown, Biggest shown (after the test's tap) and
        // first row drawn (DeviceCheck marker).
        let marker = app.descendants(matching: .any).matching(identifier: AXID.debugScanTimings)
        let phases = marker.matching(NSPredicate(format: "label CONTAINS %@", "rowShown=")).firstMatch
        if !phases.waitForExistence(timeout: 15) {
            XCTAssertTrue(marker.firstMatch.exists, "the DeviceCheck build shows the scan timings marker")
        }
        record("timing.scanPhases", (try? marker.firstMatch.snapshot())?.label ?? "(absent)")
        snap("03-biggest-first-rows")
        // About ten seconds later: are the biggest items already there? The reading's own time is recorded, because
        // reading the screen can take long while the scan runs.
        Thread.sleep(forTimeInterval: 10)
        let readStart = Date().timeIntervalSince(granted)
        let rows = visibleRowLabels(app).map { $0.prefix(5).joined(separator: " || ") } ?? "(unread: the app did not answer)"
        let readEnd = Date().timeIntervalSince(granted)
        record("timing.rowsRead", String(format: "read from %.1f to %.1f s after the grant: %@", readStart, readEnd, rows))
        record("scan.bannerAtRowsRead", banner(app))
    }

    // MARK: §2 totals

    /// English: waits for the full scan to finish, then reads Home's totals.
    func test02_homeTotalsAfterFullScan() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.english)
        waitForTabs(app)
        DeviceGuard.tapTab(app, .home)
        let scanSeconds = waitForScanToSettle(app)
        record("scan.settleSeconds", String(format: "%.0f", scanSeconds))
        for id in [AXID.homeHeadline, AXID.homeRowOwn, AXID.homeRowShared, AXID.homeHidden, AXID.homeRecentlyDeleted] {
            let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
            record("home.\(id)", element.exists ? element.label : "(absent)")
        }
        let addedBy = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Added by you")).firstMatch
        record("home.addedBy", addedBy.exists ? addedBy.label : "(absent)")
        let unknown = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Size unknown for")).firstMatch
        record("home.unknownSize", unknown.exists ? unknown.label : "(absent)")
        snap("04-home-en")
        app.swipeUp()
        snap("05-home-en-lower")
    }

    // MARK: §2 burst

    /// English: scrolls Biggest (largest first) and reports every burst row it passes, down to 100 MB.
    func test03_burstShowsAsOneItem() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.english)
        openBiggest(app)
        var seen = Set<String>()
        var bursts: [String] = []
        var smallest = Double.greatestFiniteMagnitude
        var unread = 0
        for _ in 0..<400 {
            // An unread screen is read again before swiping, so no rows are skipped unseen.
            guard let rows = visibleRowLabels(app) else {
                unread += 1
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            for label in rows where !seen.contains(label) {
                seen.insert(label)
                if label.contains("Burst of") { bursts.append(label) }
                if let mb = Self.megabytes(label) { smallest = min(smallest, mb) }
            }
            if bursts.contains(where: { $0.contains("Burst of 95 photos") }) || smallest < 100 { break }
            list(app).swipeUp()
        }
        record("burst.rowsPassed", "\(seen.count)")
        record("burst.unreadReads", "\(unread)")
        record("burst.smallestMBPassed", String(format: "%.1f", smallest))
        record("burst.found", bursts.isEmpty ? "(none)" : bursts.joined(separator: " || "))
        snap("06-burst-row")
        XCTAssertTrue(bursts.contains(where: { $0.contains("Burst of 95 photos") }), "the 95-frame burst was not found above 100 MB")
    }

    // MARK: §3 scrolling

    /// English: hitch time while flinging the full Biggest list.
    func test04_scrollingHitches() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.english)
        openBiggest(app)
        let target = list(app)
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStop]
        options.iterationCount = 5
        measure(metrics: [XCTOSSignpostMetric.scrollDecelerationMetric], options: options) {
            target.swipeUp(velocity: .fast)
            stopMeasuring()
            target.swipeDown(velocity: .fast)
        }
    }

    // MARK: §3 Preview of shared, iCloud-only and Live Photo items

    /// English: opens Preview on an item someone else added that is not on this iPhone, then on Live Photos.
    func test05_previewSharedCloudAndLive() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.english)
        openBiggest(app)
        previewFirst(app, named: "shared-cloud", matching: ["added by someone else", "Not on this iPhone"], swipes: 60)
        previewFirst(app, named: "cloud", matching: ["Not on this iPhone"], swipes: 20)
        // Show only Live Photos (a view filter; More options › Type).
        DeviceGuard.tap(app.buttons[AXID.biggestMore].firstMatch)
        let type = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Type", "Type, ")).firstMatch
        if !type.waitForExistence(timeout: 10) {
            let attachment = XCTAttachment(string: app.debugDescription)
            attachment.name = "more options tree"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTFail("More options has no Type picker")
            return
        }
        DeviceGuard.tapLabel(type)
        let live = app.buttons["Live Photos"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 10), "the Type picker has no Live Photos")
        DeviceGuard.tapLabel(live)
        DeviceGuard.tap(app.buttons[AXID.biggestShowResults].firstMatch)
        previewFirst(app, named: "live-shared-cloud", matching: ["Live Photo", "added by someone else", "Not on this iPhone"], swipes: 40)
        previewFirst(app, named: "live-shared", matching: ["Live Photo", "added by someone else"], swipes: 20)
        previewFirst(app, named: "live-cloud", matching: ["Live Photo", "Not on this iPhone"], swipes: 20)
        // No cleanup: Biggest's filters are view state, not saved, so the next launch starts without them.
    }

    // MARK: Settings app, read-only

    /// Settings › Privacy & Security › Photos › Make Room: reads the access options without touching them.
    func test06_settingsPhotoAccessWording() throws {
        try DeviceGuard.requireNoCall()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launchArguments = Self.chinese
        settings.launch()
        defer { XCUIDevice.shared.press(.home) }
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 15))
        Thread.sleep(forTimeInterval: 2)
        record("settings.rootLanguageSample", String(settingsTexts(settings).prefix(400)))
        guard openSettingsCell(settings, ["隱私權與安全性", "Privacy & Security"]),
              openSettingsCell(settings, ["照片", "Photos"]) else {
            snap("07-settings-not-found")
            throw XCTSkip("could not reach Privacy & Security › Photos; left for Nico")
        }
        record("settings.photosList", settingsTexts(settings))
        snap("08-settings-photos-list")
        guard openSettingsCell(settings, ["照片空間", "Make Room"]) else {
            throw XCTSkip("Make Room is not in the Photos list; left for Nico")
        }
        Thread.sleep(forTimeInterval: 1)
        record("settings.makeRoomOptions", settings.cells.allElementsBoundByIndex.filter { $0.exists }
            .map { "\($0.label)|selected=\($0.isSelected)" }.joined(separator: " ; "))
        record("settings.makeRoomTexts", settingsTexts(settings))
        snap("09-settings-make-room")
    }

    /// Settings › [name] › iCloud: reads the Photos storage figure without touching any switch.
    func test07_settingsICloudPhotosSize() throws {
        try DeviceGuard.requireNoCall()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launchArguments = Self.english
        settings.launch()
        defer { XCUIDevice.shared.press(.home) }
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 15))
        Thread.sleep(forTimeInterval: 2)
        guard openSettingsCell(settings, ["Apple Account, iCloud+, and more", "Apple帳號、iCloud+和其他內容"]) else {
            throw XCTSkip("no Apple Account cell found; left for Nico")
        }
        guard openSettingsCell(settings, ["iCloud"]) else { throw XCTSkip("no iCloud cell; left for Nico") }
        Thread.sleep(forTimeInterval: 3)
        record("icloud.texts", settingsTexts(settings))
        snap("10-icloud")
        if openSettingsCell(settings, ["Manage Account Storage", "Manage Storage", "管理帳號儲存空間", "管理儲存空間"]) {
            Thread.sleep(forTimeInterval: 5)
            record("icloud.storageTexts", settingsTexts(settings))
            snap("11-icloud-storage")
        }
    }

    // MARK: §4 Traditional Chinese walk-through

    /// zh-Hant-TW: every screen reachable without the delete flow, with screenshots and a Mainland-term check.
    func test08_chineseWalkthrough() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.chinese)
        waitForTabs(app)
        var all: [String] = []
        func screen(_ name: String) {
            let found = labels(app)
            all += found
            record("zh.\(name)", found.joined(separator: " | "))
            snap("zh-\(name)")
        }
        DeviceGuard.tapTab(app, .home)
        _ = waitForScanToSettle(app)
        screen("home-top")
        app.swipeUp()
        screen("home-middle")
        app.swipeUp()
        screen("home-bottom")
        app.swipeDown(); app.swipeDown()
        let gear = app.buttons[AXID.homeSettings].firstMatch
        if gear.waitForExistence(timeout: 5) {
            DeviceGuard.tap(gear)
            _ = app.descendants(matching: .any).matching(identifier: AXID.settingsScreen).firstMatch.waitForExistence(timeout: 10)
            Thread.sleep(forTimeInterval: 1)
            screen("settings-top")
            app.swipeUp()
            screen("settings-bottom")
            DeviceGuard.tap(app.buttons[AXID.settingsClose].firstMatch)
        }
        DeviceGuard.tapTab(app, .biggest)
        Thread.sleep(forTimeInterval: 2)
        screen("biggest")
        DeviceGuard.tap(app.buttons[AXID.biggestMore].firstMatch)
        Thread.sleep(forTimeInterval: 1)
        screen("more-options-top")
        app.swipeUp()
        screen("more-options-bottom")
        DeviceGuard.tap(app.buttons[AXID.biggestShowResults].firstMatch)
        let row = app.descendants(matching: .any).matching(identifier: AXID.rowInfo).firstMatch
        if row.waitForExistence(timeout: 10) {
            DeviceGuard.tap(row)
            Thread.sleep(forTimeInterval: 3)
            screen("preview")
            let info = app.buttons[AXID.previewInfoButton].firstMatch
            if info.waitForExistence(timeout: 5) {
                DeviceGuard.tap(info)
                Thread.sleep(forTimeInterval: 2)
                screen("preview-details")
                DeviceGuard.tapLabel(app.buttons["完成"].firstMatch)
            }
            DeviceGuard.tap(app.buttons[AXID.previewClose].firstMatch)
        }
        DeviceGuard.tapTab(app, .oneByOne)
        Thread.sleep(forTimeInterval: 2)
        screen("one-by-one")
        let deck = app.buttons[AXID.oneByOneBiggestFirst].firstMatch
        if deck.waitForExistence(timeout: 5) {
            DeviceGuard.tap(deck)
            Thread.sleep(forTimeInterval: 4)
            screen("deck")
            DeviceGuard.tap(app.buttons[AXID.deckClose].firstMatch)
        }
        let joined = all.joined(separator: "\n")
        let hits = Self.mainlandTerms.filter { joined.contains($0) }
        record("zh.mainlandTerms", hits.isEmpty ? "(none)" : hits.joined(separator: ","))
        XCTAssertTrue(hits.isEmpty, "Mainland terms on screen: \(hits)")
    }

    // MARK: §3 first run during the scan (Ruling 59)

    /// Fresh install, English: screenshots and frames of the first-run deck, Home and Biggest while the first scan
    /// runs, then a second deck held open across the scan's end, then Home and Biggest after it. Only taps
    /// DeviceGuard allows (Allow Full Access, Close, tabs, Biggest first); never a card control. The frames answer
    /// "is the banner in the deck", "are Close and Undo clear of it", "does the card move at the scan's end" and
    /// "how far do Home and Biggest move"; the screenshots are for a person to judge the look.
    func test09_firstRunLayoutDuringScan() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.english)
        let start = app.buttons[AXID.welcomeContinue]
        guard start.waitForExistence(timeout: 20) else {
            throw XCTSkip("not a fresh install: Welcome did not show (uninstall the app first)")
        }
        DeviceGuard.tap(start)
        let alert = springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 20), "the photo alert never showed")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(DeviceGuard.allowPhotoAccess(alert))
        let granted = Date()
        func at() -> String { String(format: "%.1fs", Date().timeIntervalSince(granted)) }
        let deckIDs = [AXID.deckClose, AXID.deckUndo, AXID.deckPosition, AXID.deckCard, AXID.scanBanner, AXID.debugDeckScan]

        // 1. The first-run deck while the scan runs.
        let deck = app.descendants(matching: .any).matching(identifier: AXID.deckScreen).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 30), "the first-run deck never showed")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: AXID.deckCard).firstMatch.waitForExistence(timeout: 120))
        snap("r59-01-deck-during")
        record("r59.deckDuring", "\(at()) \(describe(frames(app, deckIDs), deckIDs))")
        DeviceGuard.tap(app.buttons[AXID.deckClose].firstMatch)
        _ = deck.waitForNonExistence(timeout: 15)

        // 2. Home and Biggest while the scan runs (the first-run deck closes to Home).
        let homeIDs = [AXID.scanBanner, AXID.homeSettings, AXID.homeHeadline]
        _ = app.buttons[AXID.homeSettings].firstMatch.waitForExistence(timeout: 15)
        snap("r59-02-home-during")
        record("r59.homeDuring", "\(at()) \(describe(frames(app, homeIDs), homeIDs))")
        DeviceGuard.tapTab(app, .biggest)
        let biggestIDs = [AXID.scanBanner, AXID.biggestMore, AXID.rowInfo]
        _ = app.buttons[AXID.biggestMore].firstMatch.waitForExistence(timeout: 15)
        snap("r59-03-biggest-during")
        record("r59.biggestDuring", "\(at()) \(describe(frames(app, biggestIDs), biggestIDs))")

        // 3. A Biggest first deck held open across the scan's end. Screenshots every 2 s while it runs; the card's
        //    frame is read each second and every change is recorded.
        DeviceGuard.tapTab(app, .oneByOne)
        DeviceGuard.tap(app.buttons[AXID.oneByOneBiggestFirst].firstMatch)
        XCTAssertTrue(deck.waitForExistence(timeout: 15), "Biggest first did not open a deck")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: AXID.deckCard).firstMatch.waitForExistence(timeout: 30))
        let opened = frames(app, deckIDs)
        record("r59.deck2Opened", "\(at()) \(describe(opened, deckIDs))")
        snap("r59-04-deck2-during")
        holdDeckAcrossScanEnd(app, opened: opened, ids: deckIDs, prefix: "r59.deck2", shots: "r59-05-deck2", at: at)
        DeviceGuard.tap(app.buttons[AXID.deckClose].firstMatch)
        _ = deck.waitForNonExistence(timeout: 15)

        // 4. Home and Biggest after the scan's end.
        DeviceGuard.tapTab(app, .home)
        _ = waitForScanToSettle(app)
        snap("r59-07-home-after")
        record("r59.homeAfter", "\(at()) \(describe(frames(app, homeIDs), homeIDs))")
        DeviceGuard.tapTab(app, .biggest)
        Thread.sleep(forTimeInterval: 1)
        snap("r59-08-biggest-after")
        record("r59.biggestAfter", "\(at()) \(describe(frames(app, biggestIDs), biggestIDs))")
    }

    /// Fresh install, English: stays in the first-run deck from its first card until the scan ends, with a
    /// screenshot every 2 s and the card's frame read throughout (Ruling 59: the card holds still at the scan's end).
    func test10_firstRunDeckAcrossScanEnd() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.english)
        let start = app.buttons[AXID.welcomeContinue]
        guard start.waitForExistence(timeout: 20) else {
            throw XCTSkip("not a fresh install: Welcome did not show (uninstall the app first)")
        }
        DeviceGuard.tap(start)
        let alert = springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 20), "the photo alert never showed")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(DeviceGuard.allowPhotoAccess(alert))
        let granted = Date()
        func at() -> String { String(format: "%.1fs", Date().timeIntervalSince(granted)) }
        let deckIDs = [AXID.deckClose, AXID.deckUndo, AXID.deckPosition, AXID.deckCard, AXID.scanBanner, AXID.debugDeckScan]
        let deck = app.descendants(matching: .any).matching(identifier: AXID.deckScreen).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 30), "the first-run deck never showed")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: AXID.deckCard).firstMatch.waitForExistence(timeout: 120))
        // Past the swipe hint (Ruling 58.2), which moves the card on purpose in the first decks after an install.
        Thread.sleep(forTimeInterval: 4)
        let opened = frames(app, deckIDs)
        record("r59.deck1Opened", "\(at()) \(describe(opened, deckIDs))")
        snap("r59-10-deck1-during")
        holdDeckAcrossScanEnd(app, opened: opened, ids: deckIDs, prefix: "r59.deck1", shots: "r59-11-deck1", at: at)
        DeviceGuard.tap(app.buttons[AXID.deckClose].firstMatch)
    }

    // MARK: Helpers

    private func launch(_ language: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = language
        app.launch()
        DeviceGuard.requireNoDeleteBuild(app)
        return app
    }

    private func waitForTabs(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60),
                      "the tabs never showed (is photo access granted? run test01 on a fresh install first)")
    }

    private func openBiggest(_ app: XCUIApplication) {
        waitForTabs(app)
        DeviceGuard.tapTab(app, .biggest)
        _ = waitForScanToSettle(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: AXID.rowInfo).firstMatch.waitForExistence(timeout: 30))
        // Control for the snapshot reads below: a query just found a row, so one snapshot must find rows too.
        let rows = visibleRowLabels(app)
        XCTAssertFalse(rows?.isEmpty ?? true, "a snapshot read found \(rows == nil ? "nothing (the app did not answer)" : "no rows") where a query found one")
    }

    private func list(_ app: XCUIApplication) -> XCUIElement { app.collectionViews.firstMatch }

    /// Seconds until the "Still scanning" banner has been gone for 10 s in a row (20 min at most). Each poll is one
    /// snapshot; a poll the app is too busy to answer counts as still scanning, never as the banner gone.
    private func waitForScanToSettle(_ app: XCUIApplication) -> TimeInterval {
        let start = Date()
        var goneSince: Date?
        while Date().timeIntervalSince(start) < 1200 {
            let root = try? app.snapshot()
            if root.map({ !snapshots(AXID.scanBanner, in: $0).isEmpty }) ?? true {
                goneSince = nil
            } else if goneSince == nil {
                goneSince = Date()
            }
            if let goneSince, Date().timeIntervalSince(goneSince) >= 10 { return Date().timeIntervalSince(start) - 10 }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTFail("the scan was still running after 20 minutes (\(banner(app)))")
        return Date().timeIntervalSince(start)
    }

    /// The scan banner's label, from one snapshot. A snapshot throws instead of failing the test when the app is too
    /// busy to answer (seen on the iPhone during the first scan), and that case is reported as unread, not as gone.
    private func banner(_ app: XCUIApplication) -> String {
        guard let root = try? app.snapshot() else { return "(unread: the app did not answer)" }
        return snapshots(AXID.scanBanner, in: root).first?.label ?? "(no banner)"
    }

    /// The row labels the app holds, from one snapshot (rows just off screen included), or nil when the app did not
    /// answer. Reading them one query per row took about a minute during the first scan on the iPhone.
    private func visibleRowLabels(_ app: XCUIApplication) -> [String]? {
        guard let root = try? app.snapshot() else { return nil }
        return snapshots(AXID.rowInfo, in: root).map(\.label)
    }

    /// Stays in an open deck until its scan marker reads "done" (10 min at most), with a screenshot every 2 s and
    /// every change of the card's frame recorded; then screenshots just after the end and compares the card's frame
    /// with `opened`. Taps nothing.
    private func holdDeckAcrossScanEnd(_ app: XCUIApplication, opened: [String: (frame: CGRect, label: String)]?,
                                       ids: [String], prefix: String, shots name: String, at: () -> String) {
        if opened?[AXID.debugDeckScan]?.label == "done" {
            record(prefix, "the scan had already ended when the deck was read; card-at-scan-end not observed")
            return
        }
        var lastCard = opened?[AXID.deckCard]?.frame
        var shots = 0
        var lastShot = Date.distantPast
        let deadline = Date().addingTimeInterval(600)
        var ended = false
        while Date() < deadline {
            if Date().timeIntervalSince(lastShot) >= 2 {
                shots += 1
                snap(String(format: "%@-%02d", name, shots))
                lastShot = Date()
            }
            guard let now = frames(app, ids) else { Thread.sleep(forTimeInterval: 1); continue }
            if let card = now[AXID.deckCard]?.frame, card != lastCard {
                record("\(prefix)CardMoved", "\(at()) \(String(describing: lastCard)) -> \(card) (\(now[AXID.debugDeckScan]?.label ?? "?"))")
                lastCard = card
            }
            if now[AXID.debugDeckScan]?.label == "done" { ended = true; break }
            Thread.sleep(forTimeInterval: 1)
        }
        record("\(prefix)ScanEnded", "\(ended) at \(at()) after \(shots) screenshots")
        for i in 1...3 {
            Thread.sleep(forTimeInterval: 0.5)
            snap("\(name)-after-\(i)")
        }
        let after = frames(app, ids)
        record("\(prefix)After", "\(at()) \(describe(after, ids))")
        record("\(prefix)CardSameAsOpened", "\(opened?[AXID.deckCard]?.frame == after?[AXID.deckCard]?.frame)")
    }

    /// The first element with each identifier, from one snapshot: its frame and label. Nil when the app did not answer.
    private func frames(_ app: XCUIApplication, _ ids: [String]) -> [String: (frame: CGRect, label: String)]? {
        guard let root = try? app.snapshot() else { return nil }
        var found: [String: (frame: CGRect, label: String)] = [:]
        for id in ids {
            if let first = snapshots(id, in: root).first { found[id] = (first.frame, first.label) }
        }
        return found
    }

    /// "deck.close y=59 h=44 | scanBanner (absent) | …", one entry per identifier asked for, in a fixed order.
    private func describe(_ found: [String: (frame: CGRect, label: String)]?, _ ids: [String]) -> String {
        guard let found else { return "(unread: the app did not answer)" }
        return ids.map { id in
            guard let entry = found[id] else { return "\(id) (absent)" }
            let f = entry.frame
            return String(format: "%@ x=%.0f y=%.0f w=%.0f h=%.0f [%@]", id, f.minX, f.minY, f.width, f.height, String(entry.label.prefix(60)))
        }.joined(separator: " | ")
    }

    private func snapshots(_ identifier: String, in snapshot: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
        (snapshot.identifier == identifier ? [snapshot] : []) + snapshot.children.flatMap { snapshots(identifier, in: $0) }
    }


    /// Scrolls Biggest until a row's label contains every part, opens it in Preview, waits for it to load, reads
    /// Details, and closes. Records "(not found)" when no such row turns up.
    private func previewFirst(_ app: XCUIApplication, named name: String, matching parts: [String], swipes: Int) {
        let predicate = NSPredicate(format: parts.map { _ in "label CONTAINS %@" }.joined(separator: " AND "), argumentArray: parts)
        let rows = app.descendants(matching: .any).matching(identifier: AXID.rowInfo)
        var target: XCUIElement?
        for _ in 0...swipes {
            let match = rows.matching(predicate).allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable })
            if let match { target = match; break }
            guard list(app).exists else { break }  // an empty list has nothing to scroll
            list(app).swipeUp()
        }
        guard let target else {
            record("preview.\(name)", "(not found)")
            scrollToTop(app)
            return
        }
        let label = target.label
        DeviceGuard.tap(target)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: AXID.previewScreen).firstMatch.waitForExistence(timeout: 10))
        let failed = app.descendants(matching: .any).matching(identifier: AXID.previewLoadFailed).firstMatch
        let opened = Date()
        Thread.sleep(forTimeInterval: 30)
        record("preview.\(name)", "row=\(label) || failedAfter30s=\(failed.exists) || seconds=\(Int(Date().timeIntervalSince(opened)))")
        snap("preview-\(name)")
        let info = app.buttons[AXID.previewInfoButton].firstMatch
        if info.waitForExistence(timeout: 5) {
            DeviceGuard.tap(info)
            _ = app.descendants(matching: .any).matching(identifier: AXID.previewInfo).firstMatch.waitForExistence(timeout: 10)
            Thread.sleep(forTimeInterval: 2)
            let details = app.descendants(matching: .any).matching(identifier: AXID.previewInfo).firstMatch
            record("preview.\(name).details", details.staticTexts.allElementsBoundByIndex.filter { $0.exists }.map(\.label).joined(separator: " | "))
            let done = app.buttons["Done"].firstMatch
            if done.waitForExistence(timeout: 10) {
                DeviceGuard.tapLabel(done)
            } else if details.exists {
                details.swipeDown(velocity: .fast)  // close the sheet by dragging it down
            }
            _ = app.descendants(matching: .any).matching(identifier: AXID.previewInfo).firstMatch.waitForNonExistence(timeout: 10)
        }
        DeviceGuard.tap(app.buttons[AXID.previewClose].firstMatch)
        scrollToTop(app)
    }

    /// Flings the list back up until its first row stops changing.
    private func scrollToTop(_ app: XCUIApplication) {
        // Stops only when two answered reads agree; an unanswered read is not "the same first row".
        var last: String?
        for _ in 0..<60 {
            guard list(app).exists else { return }
            list(app).swipeDown(velocity: .fast)
            guard let first = visibleRowLabels(app)?.first else { continue }
            if first == last { return }
            last = first
        }
        record("scrollToTop", "the first row was still changing after 60 swipes")
    }

    /// Opens the first Settings cell showing one of these labels, scrolling down for it. False when none is found.
    private func openSettingsCell(_ settings: XCUIApplication, _ labels: [String]) -> Bool {
        for _ in 0..<12 {
            for label in labels {
                let cell = settingsCell(settings, label)
                if cell.exists, cell.isHittable {
                    DeviceGuard.tapSettingsCell(cell, label: label)
                    Thread.sleep(forTimeInterval: 1.5)
                    return true
                }
            }
            settings.swipeUp()
        }
        let attachment = XCTAttachment(string: settings.debugDescription)
        attachment.name = "settings tree (not found: \(labels))"
        attachment.lifetime = .keepAlways
        add(attachment)
        return false
    }

    /// A Settings cell whose own label, or one of its texts, is exactly this label.
    private func settingsCell(_ settings: XCUIApplication, _ label: String) -> XCUIElement {
        let own = settings.cells.matching(NSPredicate(format: "label == %@", label)).firstMatch
        if own.exists { return own }
        return settings.cells.containing(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Every text in the Settings window, with each cell's value where it has one.
    private func settingsTexts(_ settings: XCUIApplication) -> String {
        let texts = settings.staticTexts.allElementsBoundByIndex.filter { $0.exists }.map(\.label)
        let values = settings.cells.allElementsBoundByIndex.filter { $0.exists }
            .compactMap { cell -> String? in (cell.value as? String).flatMap { $0.isEmpty ? nil : "[\(cell.label)]=\($0)" } }
        return (texts + values).joined(separator: " | ")
    }

    private func labels(_ app: XCUIApplication) -> [String] {
        let texts = app.staticTexts.allElementsBoundByIndex.map(\.label)
        let buttons = app.buttons.allElementsBoundByIndex.map(\.label)
        return (texts + buttons).filter { !$0.isEmpty }
    }

    /// The alert's button labels top to bottom, read from one snapshot (the alert is still animating in, and
    /// element-by-element reads can find it gone between two queries).
    private func orderedButtonLabels(_ alert: XCUIElement) -> [String] {
        guard let root = try? alert.snapshot() else { return ["(snapshot failed)"] }
        var buttons: [XCUIElementSnapshot] = []
        func walk(_ node: XCUIElementSnapshot) {
            if node.elementType == .button { buttons.append(node) }
            node.children.forEach(walk)
        }
        walk(root)
        var result: [String] = []
        for label in buttons.sorted(by: { $0.frame.minY < $1.frame.minY }).map(\.label) where !result.contains(label) {
            result.append(label)
        }
        return result
    }

    /// "180.2 MB. Burst of 95 photos. …" -> 180.2
    static func megabytes(_ label: String) -> Double? {
        guard let range = label.range(of: #"^[\d.,]+[ \x{00A0}](KB|MB|GB)"#, options: .regularExpression) else { return nil }
        let parts = label[range].split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" })
        guard parts.count == 2, let number = Double(parts[0].replacingOccurrences(of: ",", with: "")) else { return nil }
        switch parts[1] {
        case "GB": return number * 1000
        case "MB": return number
        default: return number / 1000
        }
    }

    private func record(_ key: String, _ value: String) {
        print("MRCHECK \(key)=\(value)")
        let attachment = XCTAttachment(string: value)
        attachment.name = "MRCHECK \(key)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
