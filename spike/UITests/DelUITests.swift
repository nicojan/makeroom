import XCTest
final class DelUITests: XCTestCase {
  func testDeleteLimit() {
    let n = ProcessInfo.processInfo.environment["DELTEST_N"] ?? "2000"
    let app = XCUIApplication(); app.launchArguments = ["-deltest", n]; app.launch()
    let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let del = sb.buttons["Delete"]
    XCTAssertTrue(del.waitForExistence(timeout: 600), "no delete alert")
    sb.buttons.allElementsBoundByIndex.forEach { print("ALERT BUTTON:", $0.label) }
    del.tap()
    let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'DELTEST'")).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 300))
    print("RESULT:", result.label)
  }
}
