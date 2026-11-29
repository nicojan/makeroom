import XCTest

final class LaunchUITests: XCTestCase {
    @MainActor
    func testLaunchShowsAppName() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Make Room"].waitForExistence(timeout: 10))
    }
}
