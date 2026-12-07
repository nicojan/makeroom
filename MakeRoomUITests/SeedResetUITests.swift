import XCTest

/// `-uitest-reset` must remove the items an earlier run seeded even when the app starts without Photos access, as it
/// does on iOS 18 after every reinstall: there the reset ran before access was given, found none of its tracked
/// items, dropped its list of them, and each run left another batch behind (52 items seen against 21).
final class SeedResetUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testResetRemovesEarlierSeededItemsWhenAccessIsAskedAgain() {
        let first = SeededLaunch.launch(testCase: self)
        first.app.terminate()
        // Whatever happens below, the tests after this one need Photos access back: on iOS 26 and later they leave the
        // prompt alone and would all fail at setup.
        addTeardownBlock { @MainActor in
            let app = XCUIApplication()
            app.launchArguments = ["-uitest-reset", "-uitest-seed", "12:3", "-uitest-no-swipe-hint"]
            app.launch()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let deadline = Date().addingTimeInterval(30)
            while Date() < deadline, !app.tabBars.buttons.element(boundBy: 1).exists {
                SeededLaunch.answerSetupPrompts(springboard, allowPhotos: true)
                Thread.sleep(forTimeInterval: 0.5)
            }
            app.terminate()
        }

        // Takes Photos access away, so the next launch starts like the first launch after a reinstall on iOS 18.
        first.app.resetAuthorizationStatus(for: .photos)
        let second = SeededLaunch.launch(allowPhotos: true, testCase: self)
        XCTAssertEqual(second.total, first.total,
                       "the second seeded launch must show the same number of items as the first, not another batch on top")
    }
}
