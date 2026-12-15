import XCTest

/// The only things the read-only device checks may touch. The phone holds a real photo library, so every tap in
/// MakeRoomDeviceUITests goes through `DeviceGuard`, which refuses anything not listed here and fails the test.
///
/// Never on these lists, by design: the delete-list bar and its button, Check and delete, any Delete or Keep
/// control (swipe, Preview, deck), the decks in Choose what to look at and its Skip favourites switch (each starts
/// another deck and saves the choice), Clear list, Reset kept, Rescan, the role question, the plan menu, and every
/// system alert button except Allow Full Access.
enum DeviceGuard {
    /// Make Room controls, by accessibility identifier.
    static let tappableIDs: Set<String> = [
        AXID.welcomeContinue,
        // Menu opens Your space and the deck's name opens Choose what to look at; each sheet's Close closes it.
        AXID.deckMenu, AXID.yourSpaceClose, AXID.deckChooser, AXID.chooserClose,
        AXID.yourSpaceSettings, AXID.settingsClose,
        AXID.previewClose, AXID.previewInfoButton,
    ]

    /// Make Room controls with no identifier, by exact label, English and Traditional Chinese.
    /// "Done" closes Preview's Details sheet.
    static let tappableLabels: Set<String> = ["Done", "完成"]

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
        AXID.openPhotos, AXID.previewDelete, AXID.previewKeep, AXID.previewRetry,
        AXID.deckDelete, AXID.deckKeep, AXID.deckSkip, AXID.deckUndo, AXID.deckWarningDelete, AXID.deckWarningKeep,
        AXID.deckWarningDontAsk, AXID.deckSummaryCheck, AXID.deckCheckAndDelete, AXID.deckSummaryKeepGoing, AXID.deckIncludeFavourites,
        AXID.settingsClearList, AXID.settingsResetKept, AXID.settingsRescan, AXID.settingsRole,
        AXID.homeRoleQuestion, AXID.homePlan, AXID.undoButton,
        AXID.chooserBiggestFirst, AXID.chooserBiggestVideos, AXID.chooserSurprise, AXID.chooserSkipFavourites,
        AXID.chooserKept, AXID.yourSpaceKept,
    ]

    static let forbiddenLabels: Set<String> = [
        "Delete", "刪除", "Keep", "保留", "Delete All", "全部刪除", "Don’t Allow", "不允許", "Select Photos", "選取照片",
        "Check and delete", "Turn Off and Delete from iCloud",
    ]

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

    /// Where `scrollUp` starts, in points from the window's left edge: inside the 16 pt margin Make Room's sheets keep
    /// beside their content, where no control is drawn.
    static let inertMarginX: CGFloat = 6

    /// The kinds of element a scroll must never start on.
    private static let controlTypes: Set<XCUIElement.ElementType> = [
        .button, .switch, .toggle, .link, .cell, .menuButton, .popUpButton, .slider, .stepper, .textField, .segmentedControl,
    ]

    /// Scrolls the sheet on top up by about a third of the screen. Instead of `swipeUp()`, which starts in the middle of
    /// the screen on whatever is drawn there: on iOS 18 a scroll that starts on a button inside a sheet can press it
    /// when the finger lifts (Apple FB18927179), and in Your space that button can be the role question. This drag
    /// starts in the left margin, and is refused (the test fails, nothing is touched) if any control's frame takes in
    /// that point. Not for the Settings form, whose rows run edge to edge.
    @MainActor
    static func scrollUp(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        if callBlocks(file, line) { return }
        let window = app.windows.firstMatch.frame
        let point = CGPoint(x: window.minX + inertMarginX, y: window.minY + window.height * 0.7)
        guard let root = try? app.snapshot() else {
            XCTFail("DeviceGuard refused to scroll: no snapshot of the screen", file: file, line: line)
            return
        }
        var hits: [String] = []
        func walk(_ node: XCUIElementSnapshot) {
            if controlTypes.contains(node.elementType), node.frame.contains(point) {
                hits.append("'\(node.identifier)' '\(node.label)'")
            }
            node.children.forEach(walk)
        }
        walk(root)
        guard hits.isEmpty else {
            XCTFail("DeviceGuard refused to scroll from \(point): it is on \(hits)", file: file, line: line)
            return
        }
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -window.height * 0.35)),
                    withVelocity: .fast, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 1)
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
