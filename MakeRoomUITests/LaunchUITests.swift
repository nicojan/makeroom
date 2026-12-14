import XCTest

final class LaunchUITests: XCTestCase {
    override func setUpWithError() throws { try SimulatorOnly.require() }
    @MainActor
    func testLaunchShowsTheDeck() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["deck.screen"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.tabBars.count, 0)
    }
}
