import Testing
import Foundation
@testable import MakeRoomCore

private func stub(_ id: String, _ kind: MediaKind, duration: TimeInterval = 0, pixels: Int = 1, created: Date? = nil) -> AssetStub {
    AssetStub(id: id, kind: kind, duration: duration, pixels: pixels, created: created)
}

@Test func test_scanOrderVideosFirstByDurationTimesPixels() {
    let old = Date(timeIntervalSince1970: 100), recent = Date(timeIntervalSince1970: 900)
    let stubs = [
        stub("photoOld", .photo, created: old), stub("audio", .audio, duration: 5),
        stub("vSmall", .video, duration: 10, pixels: 10), stub("photoNew", .photo, created: recent),
        stub("vBig", .video, duration: 60, pixels: 100), stub("photoNone", .photo),
        stub("vTieB", .video, duration: 1, pixels: 5), stub("vTieA", .video, duration: 5, pixels: 1),
    ]
    #expect(ScanOrder.ordered(stubs).map(\.id)
        == ["vBig", "vSmall", "vTieA", "vTieB", "audio", "photoNew", "photoOld", "photoNone"])
}

@Test func test_burstMergeSumsBytesAndKeepsAllIDs() throws {
    let frames = [
        item("f1", bytes: 10, created: day(2025, 1, 1)), item("f2", bytes: 20, favorite: true),
        item("f3", bytes: 30),
    ]
    let merged = try #require(ScanOrder.mergingBurst(frames))
    #expect(merged.id == "f1")
    #expect(merged.memberIDs == ["f1", "f2", "f3"])
    #expect(merged.primaryBytes == 60)
    #expect(merged.allResourcesBytes == 60)
    #expect(merged.isFavorite)
    #expect(merged.created == frames[0].created)
    #expect(merged.isBurst)
}

@Test func test_burstMergeOfNoFramesIsNil() {
    #expect(ScanOrder.mergingBurst([]) == nil)
}

@Test func test_burstMergeHiddenAndLocalRules() throws {
    let hiddenLater = try #require(ScanOrder.mergingBurst([item("a", bytes: 1), item("b", bytes: 1, hidden: true)]))
    #expect(hiddenLater.isHidden)
    let allLocal = try #require(ScanOrder.mergingBurst([item("a", bytes: 1, local: true), item("b", bytes: 1, local: true)]))
    #expect(allLocal.isLocal == true)
    let oneCloud = try #require(ScanOrder.mergingBurst([item("a", bytes: 1, local: true), item("b", bytes: 1, local: false)]))
    #expect(oneCloud.isLocal == false)
    let oneUnknown = try #require(ScanOrder.mergingBurst([item("a", bytes: 1, local: true), item("b", bytes: 1, local: nil)]))
    #expect(oneUnknown.isLocal == nil)
}
