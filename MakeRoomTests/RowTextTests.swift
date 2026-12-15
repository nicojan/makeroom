import MakeRoomCore
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

private func make(
    _ id: String, bytes: Int64 = 1_000_000, kind: MediaKind = .photo, traits: MediaTraits = [],
    duration: TimeInterval = 0, scope: LibraryScope = .personal, known: Bool = true,
    favourite: Bool = false, edited: Bool = false, local: Bool? = true, members: [String]? = nil,
    created: Date = Date(timeIntervalSince1970: 1_700_000_000)
) -> LibraryItem {
    LibraryItem(id: id, memberIDs: members ?? [id], kind: kind, traits: traits, isFavorite: favourite, hasEdits: edited,
                isHidden: false, created: created, duration: duration,
                pixelWidth: 4, pixelHeight: 3, primaryBytes: known ? bytes : 0, allResourcesBytes: bytes,
                sizeKnown: known, scope: scope, isLocal: local)
}

/// The words shared by the delete list, the kept list, Preview and the deck, and the library a deck starts on.
final class RowTextTests: XCTestCase {
    func test_libraryDefaultFollowsRole() {
        XCTAssertEqual(BiggestDefaults.library(role: .participant, hasSharedLibrary: true, preference: nil), .personal)
        XCTAssertEqual(BiggestDefaults.library(role: .organizer, hasSharedLibrary: true, preference: nil), .all)
        XCTAssertEqual(BiggestDefaults.library(role: nil, hasSharedLibrary: true, preference: nil), .personal,
                       "unanswered: only the person's own, as on the first run")
        XCTAssertEqual(BiggestDefaults.library(role: nil, hasSharedLibrary: true, preference: .all), .all, "Show first wins")
        XCTAssertEqual(BiggestDefaults.library(role: nil, hasSharedLibrary: false, preference: nil), .all)
        XCTAssertEqual(BiggestDefaults.library(role: .participant, hasSharedLibrary: false, preference: nil), .all)
        XCTAssertEqual(BiggestDefaults.library(role: .organizer, hasSharedLibrary: true, preference: .shared), .shared)
    }

    func test_matchLineShowsCountSizeAndUnknowns() {
        XCTAssertEqual(MatchLine.text(count: 38, bytes: 74_000_000_000, unknownSize: 0), "38 items · 74.0\u{00A0}GB")
        XCTAssertEqual(MatchLine.text(count: 1, bytes: 5_000_000, unknownSize: 0), "1 item · 5.0\u{00A0}MB")
        XCTAssertEqual(MatchLine.text(count: 38, bytes: 74_000_000_000, unknownSize: 4), "38 items · 74.0\u{00A0}GB (4 sizes unknown)")
    }

    func test_matchLineDropsTheSizeWhenEveryOneIsUnknown() {
        XCTAssertEqual(MatchLine.text(count: 61, bytes: 0, unknownSize: 61), "61 items · size unknown")
        XCTAssertEqual(MatchLine.text(count: 1, bytes: 0, unknownSize: 1), "1 item · size unknown")
    }

    func test_deleteBarNeverShowsAZeroSizeWhenNoSizeIsKnown() {
        XCTAssertEqual(MatchLine.deleteBar(count: 2, bytes: 0, unknownSize: 2), "Delete list: 2 items · size unknown")
        XCTAssertEqual(MatchLine.deleteBar(count: 3, bytes: 4_000_000, unknownSize: 1), "Delete list: 3 items · 4.0\u{00A0}MB")
    }

    func test_deleteListHeaderGetsTheRealUnknownCount() {
        let listed = [make("a", bytes: 300), make("b", known: false), make("c", known: false)]
        XCTAssertEqual(DeleteListHeader.unknownSizes(in: listed), 2)
        let tally = Tally(count: 3, bytes: 300)
        XCTAssertEqual(DeleteListHeader.text(listed: listed, tally: tally),
                       MatchLine.text(count: 3, bytes: 300, unknownSize: 2))
        let allUnknown = [make("x", known: false), make("y", known: false)]
        XCTAssertEqual(DeleteListHeader.text(listed: allUnknown, tally: Tally(count: 2, bytes: 0)), "2 items · size unknown")
    }

    func test_rowDescriptions() {
        XCTAssertEqual(RowText.description(make("v", kind: .video, duration: 724)), "Video · 12 min")
        XCTAssertEqual(RowText.description(make("v", kind: .video, duration: 42)), "Video · 42 sec")
        XCTAssertEqual(RowText.description(make("r", kind: .video, traits: .screenRecording, duration: 1300)), "Screen recording · 22 min")
        XCTAssertEqual(RowText.description(make("l", traits: .livePhoto)), "Live Photo")
        XCTAssertEqual(RowText.description(make("h", traits: .highQuality)), "Photo (high quality)")
        XCTAssertEqual(RowText.description(make("s", traits: .screenshot)), "Screenshot")
        XCTAssertEqual(RowText.description(make("p")), "Photo")
        XCTAssertEqual(RowText.description(make("b", members: ["b", "b2", "b3"])), "Burst of 3 photos")
    }

    func test_unknownSizeSaysSoInWords() {
        XCTAssertEqual(RowText.size(make("u", known: false)), "Size unknown")
        XCTAssertEqual(RowText.size(make("k", bytes: 4_210_000_000)), "4.2\u{00A0}GB")
    }

    func test_dateLineNamesTheLibraryOnlyWhenItIsNotTheirOwn() {
        XCTAssertFalse(RowText.dateLine(make("p"), contributorsKnown: true).contains("Shared"))
        XCTAssertTrue(RowText.dateLine(make("m", scope: .sharedMine), contributorsKnown: true).hasSuffix("Shared Library"))
        XCTAssertTrue(RowText.dateLine(make("o", scope: .sharedOthers), contributorsKnown: true).hasSuffix("added by someone else"))
        XCTAssertTrue(RowText.dateLine(make("o", scope: .sharedOthers), contributorsKnown: false).hasSuffix("Shared Library"),
                      "never claim who added it when that is not known")
    }

    func test_badgesAllCarryWords() {
        let all = RowText.badges(make("x", favourite: true, edited: true, local: false))
        XCTAssertEqual(all.map(\.label), ["Not on this iPhone", "Favourite", "Edited"])
        XCTAssertTrue(RowText.badges(make("y")).isEmpty)
        let spoken = RowText.spoken(make("z", kind: .video, duration: 600, favourite: true), contributorsKnown: true)
        XCTAssertTrue(spoken.hasPrefix("1.0\u{00A0}MB. Video · 10 min."), spoken)
        XCTAssertTrue(spoken.hasSuffix("Favourite"), spoken)
    }
}
