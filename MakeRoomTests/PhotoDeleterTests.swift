import XCTest
import MakeRoomCore
import Photos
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

    func test_cocoaUserCancelledIsCancel() {
        XCTAssertTrue(PhotoDeleter.isCancel(NSError(domain: NSCocoaErrorDomain, code: 3072)))
    }

    func test_photosUserCancelledIsCancel() {
        XCTAssertTrue(PhotoDeleter.isCancel(NSError(domain: PHPhotosErrorDomain, code: 3072)))
    }

    func test_otherErrorsAreNotCancel() {
        XCTAssertFalse(PhotoDeleter.isCancel(NSError(domain: NSCocoaErrorDomain, code: 4)))
        XCTAssertFalse(PhotoDeleter.isCancel(NSError(domain: "Other", code: 3072)))
    }
}
