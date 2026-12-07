import XCTest

/// Reads the real iOS photo-access alert in the Simulator and checks its buttons, in the order the alert shows
/// them, against what the Welcome screen's drawn picture must say. The alert follows the Simulator's language, so
/// the test checks whichever of English or Traditional Chinese (Taiwan) the Simulator runs in and skips otherwise.
/// Observed on the iOS 27.2 Simulator, 2026-11-29, and the iOS 18.6 Simulator, 2026-12-07. The grant is given back for the other UI test classes.
@MainActor
final class PermissionAlertLabelsUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    /// From iOS 26. Up to iOS 25 the first button is "Limit Access…" / 「限制取用⋯」 (iOS 18.6, Ruling 66), and the
    /// Welcome picture follows.
    static let english = [firstButton(en: true), "Allow Full Access", "Don’t Allow"]
    static let chinese = [firstButton(en: false), "允許完整取用", "不允許"]

    private static func firstButton(en: Bool) -> String {
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26 { return en ? "Limit Access…" : "限制取用⋯" }
        return en ? "Select Photos" : "選取照片"
    }

    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() { continueAfterFailure = false }

    func testAlertButtonsMatchThePictureInOrder() throws {
        let language = Locale.preferredLanguages.first ?? ""
        let expected: [String]
        let allowIndex = 1
        if language.hasPrefix("en") {
            expected = Self.english
        } else if language.hasPrefix("zh-Hant") {
            expected = Self.chinese
        } else {
            throw XCTSkip("the Simulator runs in \(language); only English and zh-Hant are pinned")
        }
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.launch()
        defer { app.terminate() }
        let button = app.buttons["welcome.continue"]
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        let alert = springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 15), "the photo alert never showed")
        let buttons = alert.buttons.allElementsBoundByIndex.filter { $0.exists }
        var labels: [String] = []
        for label in buttons.sorted(by: { $0.frame.minY < $1.frame.minY }).map(\.label) where !labels.contains(label) {
            labels.append(label)  // each button is reported twice by the system
        }
        XCTAssertEqual(labels, expected)
        // Give access back for the other UI test classes.
        alert.buttons[expected[allowIndex]].firstMatch.tap()
    }
}
