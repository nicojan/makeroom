import Testing
import Foundation
@testable import MakeRoomCore

@Test func test_savedDeckRoundTripsAndOldSettingsLoad() throws {
    var s = AppSettings()
    s.lastDeck = .period(PeriodKey(year: 2022, month: 5))
    let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
    #expect(back.lastDeck == s.lastDeck)
    #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).lastDeck == nil)
}

@Test func test_unreadableSavedDeckLoadsAsNil() throws {
    let data = Data(#"{"lastDeck":{"nonsense":{}}}"#.utf8)
    #expect(try JSONDecoder().decode(AppSettings.self, from: data).lastDeck == nil)
}

@Test func test_biggestVideosIsBiggestFirstWithVideosOnly() {
    #expect(SavedDeck.biggestVideos.kind(seed: 1) == .biggestFirst)
    #expect(SavedDeck.biggestVideos.videosOnly && !SavedDeck.biggestFirst.videosOnly)
    #expect(SavedDeck.surprise.kind(seed: 7) == .surprise(seed: 7))
    #expect(SavedDeck.surprise.orFallback(hasItems: false) == .biggestFirst)
    #expect(SavedDeck.surprise.orFallback(hasItems: true) == .surprise)
    #expect(SavedDeck.firstLaunch == .biggestFirst)
}
