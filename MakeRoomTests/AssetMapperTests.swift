import XCTest
import Photos
import MakeRoomCore
@testable import MakeRoom

final class AssetMapperTests: XCTestCase {
    func test_scopeUnknownWhenFlagUnavailable() {
        XCTAssertEqual(AssetMapper.scope(inShared: nil, id: "A", contributors: ["A"]), .unknown)
    }

    func test_scopePersonalWhenNotShared() {
        XCTAssertEqual(AssetMapper.scope(inShared: false, id: "A", contributors: nil), .personal)
    }

    func test_scopeSharedMineOrOthers() {
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "A", contributors: ["A"]), .sharedMine)
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "B", contributors: ["A"]), .sharedOthers)
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "B", contributors: []), .sharedOthers)
    }

    func test_scopeSharedStaysSharedWithoutContributorSet() {
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "A", contributors: nil), .sharedOthers)
    }

    func test_scopeSharedStaysSharedWhenContributorSetIsImplausible() {
        let trusted = AssetMapper.trustedContributors(["A", "P"], knownPersonalIDs: ["P"])
        XCTAssertNil(trusted)
        XCTAssertEqual(AssetMapper.scope(inShared: true, id: "A", contributors: trusted), .sharedOthers)
        XCTAssertEqual(AssetMapper.scope(inShared: false, id: "P", contributors: trusted), .personal)
        XCTAssertEqual(AssetMapper.scope(inShared: nil, id: "A", contributors: trusted), .unknown)
    }

    func test_contributorsImplausibleWhenTheySpanPersonalItems() {
        XCTAssertNil(AssetMapper.plausibleContributors(["A", "P"], personalIDs: ["P"]))
    }

    func test_contributorsPlausibleWhenDisjointFromPersonal() {
        XCTAssertEqual(AssetMapper.plausibleContributors(["A"], personalIDs: ["P"]), ["A"])
    }

    func test_emptyContributorsAreValid() {
        XCTAssertEqual(AssetMapper.plausibleContributors([], personalIDs: ["P"]), [])
    }

    func test_nilContributorsStayNil() {
        XCTAssertNil(AssetMapper.plausibleContributors(nil, personalIDs: []))
    }

    func test_trustedContributorsNeedAKnownPersonalAsset() {
        XCTAssertNil(AssetMapper.trustedContributors(["A"], knownPersonalIDs: []))
        XCTAssertNil(AssetMapper.trustedContributors([], knownPersonalIDs: []))
        XCTAssertEqual(AssetMapper.trustedContributors(["A"], knownPersonalIDs: ["P"]), ["A"])
        XCTAssertNil(AssetMapper.trustedContributors(["A", "P"], knownPersonalIDs: ["P"]))
        XCTAssertEqual(AssetMapper.trustedContributors([], knownPersonalIDs: ["P"]), [])
    }

    func test_burstFrameOptionsIncludeEveryFrameAndHiddenItems() {
        let options = AssetMapper.burstFrameOptions()
        XCTAssertTrue(options.includeAllBurstAssets)
        XCTAssertTrue(options.includeHiddenAssets)
    }

    func test_listingOptionsFoldBurstsButKeepHidden() {
        let options = AssetMapper.fetchOptions()
        XCTAssertFalse(options.includeAllBurstAssets)
        XCTAssertTrue(options.includeHiddenAssets)
    }

    func test_onlyFullAccessMayScan() {
        XCTAssertTrue(AssetMapper.hasFullAccess(.authorized))
        for status in [PHAuthorizationStatus.limited, .denied, .restricted, .notDetermined] {
            XCTAssertFalse(AssetMapper.hasFullAccess(status))
        }
    }

    func test_mergedContributorsKnownKeepsPreviousWhenNotObserved() {
        XCTAssertTrue(LibraryScanner.mergedContributorsKnown(previous: true, observed: nil))
        XCTAssertFalse(LibraryScanner.mergedContributorsKnown(previous: false, observed: nil))
    }

    func test_mergedContributorsKnownFollowsAnObservation() {
        XCTAssertTrue(LibraryScanner.mergedContributorsKnown(previous: false, observed: true))
        XCTAssertFalse(LibraryScanner.mergedContributorsKnown(previous: true, observed: false))
    }
    // Ruling 52: an item's size includes its Live Photo video, as Apple's iCloud Photos figure does.
    func test_primarySizeAddsThePairedVideo() {
        XCTAssertEqual(AssetMapper.primarySize([(.photo, 3_000_000), (.pairedVideo, 2_000_000)]), 5_000_000)
    }

    func test_primarySizeIgnoresEditsAndOtherResources() {
        let resources: [(PHAssetResourceType, Int64?)] = [
            (.photo, 3_000_000), (.pairedVideo, 2_000_000), (.fullSizePhoto, 4_000_000),
            (.fullSizePairedVideo, 2_500_000), (.adjustmentBasePairedVideo, 2_000_000), (.adjustmentData, 1_000),
        ]
        XCTAssertEqual(AssetMapper.primarySize(resources), 5_000_000)
    }

    func test_primarySizeWithoutAPairedVideoIsTheOriginal() {
        XCTAssertEqual(AssetMapper.primarySize([(.video, 7_000_000), (.fullSizeVideo, 6_000_000)]), 7_000_000)
    }

    func test_primarySizeUnknownWhenTheOriginalSizeIsUnknown() {
        XCTAssertNil(AssetMapper.primarySize([(.photo, nil), (.pairedVideo, 2_000_000)]))
        XCTAssertNil(AssetMapper.primarySize([(.adjustmentData, 1_000)]))
    }

    func test_primarySizeKeepsThePhotoWhenThePairedVideoSizeIsUnknown() {
        XCTAssertEqual(AssetMapper.primarySize([(.photo, 3_000_000), (.pairedVideo, nil)]), 3_000_000)
    }

    func test_cacheVersionChangesWhenSizesMeanSomethingNew() {
        XCTAssertEqual(CacheFile.currentVersion, 2)
    }
}
