import Foundation
import Testing
@testable import MakeRoomCore

@Suite struct CountingTests {
    let three = [
        item("a", bytes: 10, scope: .personal),
        item("b", bytes: 20, scope: .sharedMine),
        item("c", bytes: 30, scope: .sharedOthers),
    ]

    @Test func organizerCountsEverything() {
        let s = Counting.summarize(three, role: .organizer)
        #expect(s.counted == Tally(count: 3, bytes: 60))
        #expect(s.sharedOthers.bytes == 30)
        #expect(s.hasSharedLibrary)
    }

    @Test func participantCountsPersonalOnly() {
        let s = Counting.summarize(three, role: .participant)
        #expect(s.counted == Tally(count: 1, bytes: 10))
        #expect(s.shared == Tally(count: 2, bytes: 50))
        #expect(s.sharedMine == Tally(count: 1, bytes: 20))
        #expect(s.sharedOthers == Tally(count: 1, bytes: 30))
        #expect(s.personal == Tally(count: 1, bytes: 10))
    }

    @Test func unaskedRoleBehavesAsOrganizer() {
        #expect(Counting.summarize(three, role: nil) == Counting.summarize(three, role: .organizer))
    }

    @Test func unknownScopeAlwaysCounts() {
        let items = [item("u", bytes: 7, scope: .unknown), item("p", bytes: 3)]
        let s = Counting.summarize(items, role: .participant)
        #expect(s.counted == Tally(count: 2, bytes: 10))
        #expect(Counting.counts(.unknown, role: .participant))
        #expect(!Counting.counts(.sharedMine, role: .participant))
        #expect(!Counting.counts(.sharedOthers, role: .participant))
        #expect(Counting.counts(.sharedOthers, role: .organizer))
    }

    @Test func unknownSizesAreExcludedAndCounted() {
        let s = Counting.summarize([item("a", bytes: 10), item("b", bytes: 0, sizeKnown: false)], role: .organizer)
        #expect(s.counted == Tally(count: 1, bytes: 10))
        #expect(s.unknownSizeCount == 1)
    }

    @Test func videoPhotoSplitAndHidden() {
        let s = Counting.summarize([
            item("v", kind: .video, bytes: 100),
            item("p", bytes: 5),
            item("h", bytes: 7, hidden: true),
            item("au", kind: .audio, bytes: 9),
        ], role: .organizer)
        #expect(s.videos.bytes == 100)
        #expect(s.photos.bytes == 12)
        #expect(s.hidden == Tally(count: 1, bytes: 7))
        #expect(s.counted == Tally(count: 4, bytes: 121))
    }

    @Test func noSharedLibraryRole() {
        let s = Counting.summarize(three, role: .noSharedLibrary)
        #expect(s.counted.count == 3)
        #expect(!s.hasSharedLibrary)
    }
}
