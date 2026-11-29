import Foundation
import Testing
@testable import MakeRoomCore

@Suite struct LibraryItemTests {
    @Test func codableRoundTrip() throws {
        let original = item("a", bytes: 42, traits: [.livePhoto, .hdr], members: ["a", "b"])
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(LibraryItem.self, from: data)
        #expect(decoded == original)
        #expect(decoded.isBurst)
        #expect(!item("x", bytes: 1).isBurst)
    }

    @Test func traitRawValuesAreStable() {
        #expect(MediaTraits.livePhoto.rawValue == 1 << 0)
        #expect(MediaTraits.screenshot.rawValue == 1 << 1)
        #expect(MediaTraits.screenRecording.rawValue == 1 << 2)
        #expect(MediaTraits.highQuality.rawValue == 1 << 3)
        #expect(MediaTraits.hdr.rawValue == 1 << 4)
        #expect(MediaTraits.panorama.rawValue == 1 << 5)
    }

    @Test func tallyAddsItems() {
        let t = Tally.zero.adding(item("a", bytes: 10)).adding(item("b", bytes: 5))
        #expect(t == Tally(count: 2, bytes: 15))
        #expect(t + Tally(count: 1, bytes: 1) == Tally(count: 3, bytes: 16))
    }
}
