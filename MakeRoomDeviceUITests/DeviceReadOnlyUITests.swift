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

    /// Fresh install, Traditional Chinese: Welcome, the photo alert, then the deck the app opens on (time to its first
    /// card) and the app's launch timeline.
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
        // Ruling 58.3 and swipe first: the app opens on a Biggest first deck that fills as the scan runs.
        let deck = app.descendants(matching: .any).matching(identifier: AXID.deckScreen).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 30), "the deck never showed")
        let card = app.descendants(matching: .any).matching(identifier: AXID.deckCard).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 120), "no card on the deck after 120 s")
        record("timing.firstCardSeconds", String(format: "%.1f", Date().timeIntervalSince(granted)))
        record("deck.firstCardLabel", (try? card.snapshot())?.label ?? "(unread: the app did not answer)")
        let name = app.descendants(matching: .any).matching(identifier: AXID.deckChooser).firstMatch
        record("deck.name", (try? name.snapshot())?.label ?? "(unread)")
        let caption = app.descendants(matching: .any).matching(identifier: AXID.deckPosition).firstMatch
        record("deck.caption", (try? caption.snapshot())?.label ?? "(unread)")
        snap("03a-first-run-deck")
        // The scanner's own phase marks, in ms from the start of the scan (Ruling 55), then the app's timeline in
        // ms from iOS's grant: scan start, first batch applied, deck shown and first card drawn (DeviceCheck marker).
        let marker = app.descendants(matching: .any).matching(identifier: AXID.debugScanTimings)
        let phases = marker.matching(NSPredicate(format: "label CONTAINS %@", "cardShown=")).firstMatch
        if !phases.waitForExistence(timeout: 15) {
            XCTAssertTrue(marker.firstMatch.exists, "the DeviceCheck build shows the scan timings marker")
        }
        record("timing.scanPhases", (try? marker.firstMatch.snapshot())?.label ?? "(absent)")
        // About ten seconds later: how far the scan has got while the first card shows.
        Thread.sleep(forTimeInterval: 10)
        record("scan.tenSecondsAfterFirstCard", deckScan(app))
    }

    // MARK: §2 totals

    /// English: waits for the full scan to finish, then reads the totals in Your space (Menu on the deck).
    func test02_yourSpaceTotalsAfterFullScan() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.english)
        waitForDeck(app)
        let scanSeconds = waitForScanToSettle(app)
        record("scan.settleSeconds", String(format: "%.0f", scanSeconds))
        openYourSpace(app)
        for id in [AXID.homeHeadline, AXID.homeRowOwn, AXID.homeRowShared, AXID.homeHidden, AXID.homeRecentlyDeleted] {
            let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
            record("home.\(id)", element.exists ? element.label : "(absent)")
        }
        let addedBy = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Added by you")).firstMatch
        record("home.addedBy", addedBy.exists ? addedBy.label : "(absent)")
        let unknown = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Size unknown for")).firstMatch
        record("home.unknownSize", unknown.exists ? unknown.label : "(absent)")
        snap("04-your-space-en")
        DeviceGuard.scrollUp(app)
        snap("05-your-space-en-lower")
        DeviceGuard.tap(app.buttons[AXID.yourSpaceClose].firstMatch)
    }

    // The Biggest list's checks (test03 burst rows, test04 scrolling hitches, test05 Preview of shared, iCloud-only
    // and Live Photo rows) went with the list (swipe first, design revision 4). A deck cannot be moved past its first
    // card without Keep, Delete or Skip, which these tests never tap, so they have no read-only replacement here.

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

    /// zh-Hant-TW: every screen reachable without the delete flow or a card decision, with screenshots and a
    /// Mainland-term check: the deck, Your space, Settings, and Choose what to look at.
    func test08_chineseWalkthrough() throws {
        try DeviceGuard.requireNoCall()
        let app = launch(Self.chinese)
        waitForDeck(app)
        var all: [String] = []
        func screen(_ name: String) {
            let found = labels(app)
            all += found
            record("zh.\(name)", found.joined(separator: " | "))
            snap("zh-\(name)")
        }
        _ = waitForScanToSettle(app)
        Thread.sleep(forTimeInterval: 2)
        screen("deck")
        openYourSpace(app)
        screen("your-space-top")
        DeviceGuard.scrollUp(app)
        screen("your-space-middle")
        DeviceGuard.scrollUp(app)
        screen("your-space-bottom")
        let gear = app.buttons[AXID.yourSpaceSettings].firstMatch
        if gear.waitForExistence(timeout: 5) {
            DeviceGuard.tap(gear)
            _ = app.descendants(matching: .any).matching(identifier: AXID.settingsScreen).firstMatch.waitForExistence(timeout: 10)
            Thread.sleep(forTimeInterval: 1)
            screen("settings-top")
            app.swipeUp()
            screen("settings-bottom")
            DeviceGuard.tap(app.buttons[AXID.settingsClose].firstMatch)
        }
        DeviceGuard.tap(app.buttons[AXID.yourSpaceClose].firstMatch)
        _ = app.descendants(matching: .any).matching(identifier: AXID.yourSpaceSheet).firstMatch.waitForNonExistence(timeout: 10)
        DeviceGuard.tap(app.buttons[AXID.deckChooser].firstMatch)
        _ = app.descendants(matching: .any).matching(identifier: AXID.chooserSheet).firstMatch.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        screen("choose-top")
        DeviceGuard.scrollUp(app)
        screen("choose-bottom")
        DeviceGuard.tap(app.buttons[AXID.chooserClose].firstMatch)
        let joined = all.joined(separator: "\n")
        let hits = Self.mainlandTerms.filter { joined.contains($0) }
        record("zh.mainlandTerms", hits.isEmpty ? "(none)" : hits.joined(separator: ","))
        XCTAssertTrue(hits.isEmpty, "Mainland terms on screen: \(hits)")
    }

    // MARK: §3 first run during the scan (Ruling 59)

    /// Fresh install, English: screenshots and frames of the deck the app opens on and of Your space while the first
    /// scan runs, then the deck held across the scan's end, then Your space after it. Only taps DeviceGuard allows
    /// (Allow Full Access, Menu, Your space's Close); never a card control. The frames answer "is the banner on the
    /// deck", "are Menu, the deck's name and Undo clear of it", "does the card move at the scan's end" and "how far
    /// does Your space move"; the screenshots are for a person to judge the look.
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

        // 1. The deck while the scan runs.
        let deck = app.descendants(matching: .any).matching(identifier: AXID.deckScreen).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 30), "the deck never showed")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: AXID.deckCard).firstMatch.waitForExistence(timeout: 120))
        snap("r59-01-deck-during")
        record("r59.deckDuring", "\(at()) \(describe(frames(app, Self.deckIDs), Self.deckIDs))")

        // 2. Your space while the scan runs.
        let spaceIDs = [AXID.scanBanner, AXID.yourSpaceClose, AXID.homeHeadline, AXID.yourSpaceKept]
        openYourSpace(app)
        snap("r59-02-your-space-during")
        record("r59.yourSpaceDuring", "\(at()) \(describe(frames(app, spaceIDs), spaceIDs))")
        DeviceGuard.tap(app.buttons[AXID.yourSpaceClose].firstMatch)
        _ = app.descendants(matching: .any).matching(identifier: AXID.yourSpaceSheet).firstMatch.waitForNonExistence(timeout: 15)

        // 3. The deck held across the scan's end. Screenshots every 2 s while it runs; the card's frame is read each
        //    second and every change is recorded.
        let opened = frames(app, Self.deckIDs)
        record("r59.deckOpened", "\(at()) \(describe(opened, Self.deckIDs))")
        snap("r59-04-deck-during")
        holdDeckAcrossScanEnd(app, opened: opened, ids: Self.deckIDs, prefix: "r59.deck", shots: "r59-05-deck", at: at)

        // 4. Your space after the scan's end.
        _ = waitForScanToSettle(app)
        openYourSpace(app)
        Thread.sleep(forTimeInterval: 1)
        snap("r59-07-your-space-after")
        record("r59.yourSpaceAfter", "\(at()) \(describe(frames(app, spaceIDs), spaceIDs))")
        DeviceGuard.tap(app.buttons[AXID.yourSpaceClose].firstMatch)
    }

    /// Fresh install, English: stays on the deck from its first card until the scan ends, with a screenshot every 2 s
    /// and the card's frame read throughout (Ruling 59: the card holds still at the scan's end).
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
        let deck = app.descendants(matching: .any).matching(identifier: AXID.deckScreen).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 30), "the deck never showed")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: AXID.deckCard).firstMatch.waitForExistence(timeout: 120))
        // Past the swipe hint (Ruling 58.2), which moves the card on purpose in the first decks after an install.
        Thread.sleep(forTimeInterval: 4)
        let opened = frames(app, Self.deckIDs)
        record("r59.deck1Opened", "\(at()) \(describe(opened, Self.deckIDs))")
        snap("r59-10-deck1-during")
        holdDeckAcrossScanEnd(app, opened: opened, ids: Self.deckIDs, prefix: "r59.deck1", shots: "r59-11-deck1", at: at)
    }

    // MARK: Helpers

    /// The deck's header, card and scan state, read for the layout checks.
    private static let deckIDs = [AXID.deckMenu, AXID.deckChooser, AXID.deckUndo, AXID.deckPosition, AXID.deckCard,
                                  AXID.scanBanner, AXID.debugDeckScan]

    private func launch(_ language: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = language
        app.launch()
        DeviceGuard.requireNoDeleteBuild(app)
        return app
    }

    private func waitForDeck(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons[AXID.deckMenu].firstMatch.waitForExistence(timeout: 60),
                      "the deck never showed (is photo access granted? run test01 on a fresh install first)")
    }

    /// Menu on the deck, then waits for Your space.
    private func openYourSpace(_ app: XCUIApplication) {
        DeviceGuard.tap(app.buttons[AXID.deckMenu].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: AXID.yourSpaceSheet).firstMatch.waitForExistence(timeout: 15),
                      "Menu did not open Your space")
    }

    /// Seconds until the deck's scan marker has read "done" for 10 s in a row (20 min at most). Each poll is one
    /// snapshot; a poll the app is too busy to answer counts as still scanning, never as done.
    private func waitForScanToSettle(_ app: XCUIApplication) -> TimeInterval {
        let start = Date()
        var doneSince: Date?
        while Date().timeIntervalSince(start) < 1200 {
            let root = try? app.snapshot()
            let done = root.map { snapshots(AXID.debugDeckScan, in: $0).first?.label == "done" } ?? false
            if !done {
                doneSince = nil
            } else if doneSince == nil {
                doneSince = Date()
            }
            if let doneSince, Date().timeIntervalSince(doneSince) >= 10 { return Date().timeIntervalSince(start) - 10 }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTFail("the scan was still running after 20 minutes (\(deckScan(app)))")
        return Date().timeIntervalSince(start)
    }

    /// The deck's scan marker ("running 812 of 30108" or "done"), from one snapshot. A snapshot throws instead of
    /// failing the test when the app is too busy to answer (seen on the iPhone during the first scan), and that case is
    /// reported as unread.
    private func deckScan(_ app: XCUIApplication) -> String {
        guard let root = try? app.snapshot() else { return "(unread: the app did not answer)" }
        return snapshots(AXID.debugDeckScan, in: root).first?.label ?? "(no marker)"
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

    /// "deck.menu y=59 h=44 | scanBanner (absent) | …", one entry per identifier asked for, in a fixed order.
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
