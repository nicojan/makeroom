import XCTest

/// The only things the read-only device checks may touch. The phone holds a real photo library, so every tap in
/// MakeRoomDeviceUITests goes through `DeviceGuard`, which refuses anything not listed here and fails the test.
///
/// Never on these lists, by design: the delete-list bar and its button, Check and delete, any Delete or Keep
/// control (row, swipe, Preview, deck), Clear list, Reset kept, Rescan, the role question, the plan menu, Save to
/// Home, Add all, and every system alert button except Allow Full Access.
enum DeviceGuard {
    /// Make Room controls, by accessibility identifier.
    static let tappableIDs: Set<String> = [
        AXID.welcomeContinue,
        AXID.tabHome, AXID.tabBiggest, AXID.tabOneByOne,
        AXID.homeSettings, AXID.settingsClose,
        AXID.rowInfo,  // the picture and words of a row: opens Preview (the row's Delete button is AXID.rowDelete)
        AXID.previewClose, AXID.previewInfoButton,
        AXID.biggestMore, AXID.biggestShowResults, AXID.biggestClearAll,
        AXID.oneByOneBiggestFirst, AXID.deckClose,
    ]

    /// Make Room controls with no identifier, by exact label, English and Traditional Chinese.
    /// "Done" closes Preview's Details sheet. "Type" and "Live Photos" pick a view filter in More options,
    /// which changes only what the list shows.
    static let tappableLabels: Set<String> = ["Done", "完成", "Type", "類型", "Live Photos", "原況照片"]

    /// System alert buttons. Only the photo-access grant.
    static let alertButtons: Set<String> = ["Allow Full Access", "允許完整取用"]

    /// Navigation cells in the Settings app, by exact label. Never a switch, never an access option.
    static let settingsCells: Set<String> = [
        "Privacy & Security", "隱私權與安全性", "Photos", "照片", "Make Room", "照片空間",
        "iCloud", "Manage Account Storage", "管理帳號儲存空間", "Manage Storage", "管理儲存空間",
        // The Apple Account cell, by its subtitle (its title is the person's name).
        "Apple Account, iCloud+, and more", "Apple帳號、iCloud+和其他內容",
    ]

    /// Identifiers that must never be tapped. Checked against the allowlists by testAllowlistsAreSafe.
    static let forbiddenIDs: Set<String> = [
        AXID.deleteBar, AXID.deleteBarOpen, AXID.deleteListDelete, AXID.deleteListTakeAll, AXID.deleteListKeepIt,
        AXID.confirmMove, AXID.confirmCancel, AXID.deleteSmallerGroups, AXID.deleteBackToList, AXID.doneClose,
        AXID.openPhotos, AXID.rowDelete, AXID.previewDelete, AXID.previewKeep, AXID.previewRetry,
        AXID.deckDelete, AXID.deckKeep, AXID.deckSkip, AXID.deckUndo, AXID.deckWarningDelete, AXID.deckWarningKeep,
        AXID.deckWarningDontAsk, AXID.deckSummaryCheck, AXID.deckSummaryKeepGoing, AXID.deckIncludeFavourites,
        AXID.settingsClearList, AXID.settingsResetKept, AXID.settingsRescan, AXID.settingsRole,
        AXID.homeRoleQuestion, AXID.homePlan, AXID.biggestAddAll, AXID.biggestSave, AXID.undoButton,
        AXID.oneByOneVideosOnly, AXID.oneByOneSkipFavourites,
    ]

    static let forbiddenLabels: Set<String> = [
        "Delete", "刪除", "Keep", "保留", "Delete All", "全部刪除", "Don’t Allow", "不允許", "Select Photos", "選取照片",
        "Check and delete", "Turn Off and Delete from iCloud",
    ]

    enum Tab: Int { case home = 0, biggest = 1, oneByOne = 2 }

    /// Taps one of the three tabs. The tab bar holds only Home, Biggest and One by one.
    @MainActor
    static func tapTab(_ app: XCUIApplication, _ tab: Tab, file: StaticString = #filePath, line: UInt = #line) {
        if callBlocks(file, line) { return }
        let buttons = app.tabBars.firstMatch.buttons
        guard buttons.count == 3 else {
            XCTFail("expected 3 tabs, found \(buttons.count)", file: file, line: line)
            return
        }
        // Preview, a deck or a sheet would sit where the tab bar is; a tap there could reach Keep or Delete.
        let covers = [AXID.previewScreen, AXID.deckScreen, AXID.settingsScreen, AXID.biggestMoreSheet, AXID.previewInfo]
        if let cover = covers.first(where: { app.descendants(matching: .any).matching(identifier: $0).firstMatch.exists }) {
            XCTFail("DeviceGuard refused a tab tap while '\(cover)' is showing", file: file, line: line)
            return
        }
        let button = buttons.element(boundBy: tab.rawValue)
        guard button.isHittable else {
            XCTFail("DeviceGuard refused a tab tap: tab \(tab) is not hittable", file: file, line: line)
            return
        }
        button.tap()
    }

    /// Taps a Make Room element after checking its identifier against the allowlist.
    @MainActor
    static func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 10)  // sheets take a moment on a real iPhone
        if callBlocks(file, line) { return }  // after the wait, so it is checked just before the tap
        let id = element.identifier
        guard tappableIDs.contains(id), !forbiddenIDs.contains(id), element.isHittable else {
            XCTFail("DeviceGuard refused to tap identifier '\(id)' (label '\(element.label)')", file: file, line: line)
            return
        }
        element.tap()
    }

    /// Taps a Make Room button by exact label after checking the label allowlist.
    @MainActor
    static func tapLabel(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 10)
        if callBlocks(file, line) { return }  // after the wait, so it is checked just before the tap
        // A picker row reads "Type, Everything": its name, then its current value.
        let label = element.label
        let name = label.components(separatedBy: ", ").first ?? label
        guard tappableLabels.contains(name), !forbiddenLabels.contains(name), !forbiddenLabels.contains(label), element.isHittable,
              element.identifier.isEmpty || tappableIDs.contains(element.identifier) else {
            XCTFail("DeviceGuard refused to tap label '\(label)' (id '\(element.identifier)')", file: file, line: line)
            return
        }
        element.tap()
    }

    /// Taps the photo-access alert's Allow Full Access button. Any other alert fails the test untouched.
    @MainActor
    static func allowPhotoAccess(_ alert: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        // Resolve the button by its exact label, never by position, so nothing else can take the tap.
        for label in alertButtons.sorted() {
            let allow = alert.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            if allow.waitForExistence(timeout: 2), allow.isHittable {
                allow.tap()
                return true
            }
        }
        XCTFail("the alert has no Allow Full Access button; left untouched", file: file, line: line)
        return false
    }

    /// Taps a navigation cell in the Settings app after checking its label and that it holds no switch.
    @MainActor
    static func tapSettingsCell(_ cell: XCUIElement, label: String, file: StaticString = #filePath, line: UInt = #line) {
        if callBlocks(file, line) { return }
        let isPlainCell = cell.elementType == .cell && cell.switches.count == 0
        let exact = NSPredicate(format: "label == %@", label)
        let showsLabel = cell.label == label || cell.staticTexts.matching(exact).count > 0 || cell.buttons.matching(exact).count > 0
        guard settingsCells.contains(label), !forbiddenLabels.contains(label), isPlainCell, showsLabel, cell.isHittable else {
            XCTFail("DeviceGuard refused Settings element '\(label)' (type \(cell.elementType.rawValue), switches \(cell.switches.count), showsLabel \(showsLabel))", file: file, line: line)
            return
        }
        cell.tap()
    }

    /// The handler for the test class's interruption monitor, which replaces XCTest's own alert handling (that
    /// taps a cancel-like button on any system alert blocking a tap). Taps only Allow Full Access; any other alert
    /// is recorded, left untouched, and fails the test. Always returns true so XCTest's handler never runs.
    @MainActor
    static func handleInterruption(_ alert: XCUIElement) -> Bool {
        for label in alertButtons.sorted() {
            let allow = alert.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            if allow.exists, allow.isHittable {
                allow.tap()
                return true
            }
        }
        let snapshot = try? alert.snapshot()
        let texts = snapshot.map { root -> [String] in
            var found: [String] = []
            func walk(_ node: XCUIElementSnapshot) { if !node.label.isEmpty { found.append(node.label) }; node.children.forEach(walk) }
            walk(root)
            return found
        } ?? []
        XCTFail("an unexpected system alert appeared and was left untouched: \(texts)")
        return true
    }

    /// True while a phone or FaceTime call is on.
    @MainActor
    static func inCall() -> Bool {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").descendants(matching: .any)
            .matching(NSPredicate(format: "identifier CONTAINS %@", "systemApertureElementIdentifierCall")).firstMatch.exists
    }

    /// True while a notification banner is on screen. A banner slides over the top of the app, where Close and
    /// Undo sit, and a tap that lands on it opens another app: on 2026-12-02 a time-sensitive Calendar alert (which
    /// Do Not Disturb lets through) took the deck's Close tap and opened Calendar.
    @MainActor
    static func bannerShowing() -> Bool {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").descendants(matching: .any)
            .matching(identifier: "NotificationShortLookView").firstMatch.exists
    }

    /// Refuses a tap while a call is on (the person is using the iPhone), or while a notification banner is still
    /// showing after 10 s (it could take the tap). Checked just before every tap, so the window for a banner to
    /// arrive between the check and the tap is a fraction of a second.
    @MainActor
    private static func callBlocks(_ file: StaticString, _ line: UInt) -> Bool {
        if inCall() {
            XCTFail("DeviceGuard refused a tap: the iPhone is in a call", file: file, line: line)
            return true
        }
        let until = Date().addingTimeInterval(10)
        while bannerShowing() {
            guard Date() < until else {
                XCTFail("DeviceGuard refused a tap: a notification banner stayed on screen for 10 s", file: file, line: line)
                return true
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    /// Skips when the iPhone is in a phone or FaceTime call: the person is using it, and the call's floating
    /// window can sit over the app where a tap would land.
    @MainActor
    static func requireNoCall() throws {
        if inCall() { throw XCTSkip("the iPhone is in a call; not driving it now") }
    }

    /// Fails unless the app under test is the DeviceCheck build (deleting compiled out). Call before any tap.
    @MainActor
    static func requireNoDeleteBuild(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let marker = app.descendants(matching: .any).matching(identifier: AXID.buildNoDelete).firstMatch
        if !marker.waitForExistence(timeout: 20) {
            XCTFail("the app under test is not the DeviceCheck build: no '\(AXID.buildNoDelete)' marker", file: file, line: line)
            app.terminate()
        }
    }
}
