import XCTest

/// Runs against the Simulator only. The harness screen deletes seeded assets and the system asks for
/// confirmation through Springboard. Each step taps only the button it expects.
final class ScannerDeleteUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    private static let confirm = "Delete"
    private static let refuse = "Don’t Allow"

    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() {
        continueAfterFailure = false
    }

    /// Clears what an earlier run seeded. The reset asks the system to delete those assets: confirm that one prompt.
    @MainActor
    private func resetLibrary() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-uitest-reset"]
        app.launch()
        waitForUI(timeout: 120, tapping: Self.confirm) { SeededLaunch.any(app, AXID.deckScreen).exists }
        app.terminate()
    }

    /// Polls until `done`; taps `button` on any system alert that shows it, and nothing else.
    @MainActor
    @discardableResult
    private func waitForUI(timeout: TimeInterval, tapping button: String, until done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let candidate = springboard.alerts.buttons[button]
            if candidate.exists { candidate.tap() }
            if done() { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    @MainActor
    private func run(_ scenario: String, tapping button: String) -> String {
        resetLibrary()
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-seed", "6:2", "-uitest-scanner-harness", scenario]
        app.launch()
        let label = app.staticTexts["harness.result"]
        let finished = waitForUI(timeout: 240, tapping: button) { label.exists && label.label != "RUNNING" }
        return finished ? label.label : "TIMEOUT"
    }

    @MainActor
    func testReconcileEmitsRemovedAfterExternalDelete() {
        XCTAssertEqual(run("reconcile", tapping: Self.confirm), "PASS removed=1")
    }

    @MainActor
    func testDeleterMovesOnlyTheChosenItems() {
        XCTAssertEqual(run("delete", tapping: Self.confirm), "PASS deleted=2 kept=6")
    }

    @MainActor
    func testRefusingTheSystemPromptCancelsAndKeepsEverything() {
        XCTAssertEqual(run("cancel", tapping: Self.refuse), "PASS cancelled kept=8")
    }
}
