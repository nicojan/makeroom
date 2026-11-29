import XCTest
import MakeRoomCore
@testable import MakeRoom

/// Deleting triggers the system confirmation alert, so the real delete tests live in
/// MakeRoomUITests/ScannerDeleteUITests. Here: only the paths that never reach the alert.
final class PhotoDeleterTests: XCTestCase {
    func test_existingReportsNothingForUnknownIDs() {
        XCTAssertTrue(PhotoDeleter.existing(among: ["no-such-asset/L0/001"]).isEmpty)
    }

    func test_existingIsEmptyForNoIDs() {
        XCTAssertTrue(PhotoDeleter.existing(among: []).isEmpty)
    }
}
