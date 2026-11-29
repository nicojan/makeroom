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

    func test_contributedByMeOptionsReturnsACopy() {
        let base = PHFetchOptions()
        base.fetchLimit = 7
        let copy = HiddenPhotoKit.contributedByMeOptions(base: base)
        if let copy {
            XCTAssertFalse(copy === base)
            XCTAssertEqual(copy.fetchLimit, 7)
        }
    }

    func test_capabilitiesOnSimulatorReportFileSize() {
        let caps = HiddenPhotoKit.capabilities()
        print("HPK capabilities: \(caps)")
        XCTAssertTrue(caps.fileSize)
    }
}
