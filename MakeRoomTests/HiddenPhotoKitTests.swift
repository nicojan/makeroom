import XCTest
import Photos
@testable import MakeRoom

private final class LocallyAvailableStub: NSObject {
    @objc var isLocallyAvailable: Bool { true }
}

private final class ThrowingStub: NSObject {
    @objc var fileSize: NSNumber {
        MRTestRaiser.raise()
        return 0
    }
}

final class HiddenPhotoKitTests: XCTestCase {
    func test_tryCatchesObjectiveCException() {
        let caught = MRTry { MRTestRaiser.raise() }
        XCTAssertNotNil(caught)
        XCTAssertEqual(caught?.name.rawValue, "MRTest")
    }

    func test_tryReturnsNilWhenBlockFinishes() {
        XCTAssertNil(MRTry { })
    }

    func test_supportsChecksIsPrefixedGetter() {
        XCTAssertTrue(HiddenPhotoKit.supports(LocallyAvailableStub(), key: "locallyAvailable"))
    }

    func test_missingKeyReturnsNilNotCrash() {
        XCTAssertNil(HiddenPhotoKit.value(of: NSObject(), key: "fileSize"))
    }

    func test_valueThatThrowsReturnsNil() {
        XCTAssertNil(HiddenPhotoKit.value(of: ThrowingStub(), key: "fileSize"))
    }

    func test_valueReadsIsOnlyGetter() {
        XCTAssertEqual(HiddenPhotoKit.value(of: LocallyAvailableStub(), key: "locallyAvailable") as? Bool, true)
    }

    func test_negativeFileSizeIsUnknown() {
        XCTAssertNil(HiddenPhotoKit.fileSize(from: NSNumber(value: UInt64.max)))
        XCTAssertEqual(HiddenPhotoKit.fileSize(from: NSNumber(value: 42)), 42)
        XCTAssertNil(HiddenPhotoKit.fileSize(from: nil))
    }

    func test_contributedByMeIDs() throws {
        let ids = HiddenPhotoKit.contributedByMeIDs(base: PHFetchOptions())
        #if MAKEROOM_SIZES_ONLY
        XCTAssertNil(ids)
        #else
        if HiddenPhotoKit.capabilities().contributedByMe {
            _ = try XCTUnwrap(ids)
        } else {
            XCTAssertNil(ids)
        }
        #endif
    }

    func test_capabilitiesOnSimulatorReportFileSize() {
        let caps = HiddenPhotoKit.capabilities()
        print("HPK capabilities: \(caps)")
        XCTAssertTrue(caps.fileSize)
    }
}
