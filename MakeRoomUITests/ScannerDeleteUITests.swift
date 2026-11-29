import XCTest

/// Runs against the Simulator only. The harness screen deletes seeded assets; the system shows its
/// confirmation alert, which these tests confirm through Springboard.
final class ScannerDeleteUITests: XCTestCase {
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func run(_ scenario: String) -> String {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-uitest-seed", "6:2", "-uitest-scanner-harness", scenario]
        app.launch()
        let label = app.staticTexts["harness.result"]
        let deadline = Date().addingTimeInterval(240)
        while Date() < deadline {
            // Reset and the scenario each ask the system to confirm a delete; accept every prompt.
            let delete = springboard.alerts.buttons["Delete"]
            if delete.exists { delete.tap() }
            if label.exists, label.label != "RUNNING" { return label.label }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return "TIMEOUT"
    }

    @MainActor
    func testReconcileEmitsRemovedAfterExternalDelete() {
        XCTAssertEqual(run("reconcile"), "PASS removed=1")
    }

    @MainActor
    func testDeleterMovesItems() {
        XCTAssertEqual(run("delete"), "PASS deleted=2")
    }
}
