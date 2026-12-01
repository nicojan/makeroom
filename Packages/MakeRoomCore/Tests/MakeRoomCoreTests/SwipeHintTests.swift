import Foundation
import Testing
@testable import MakeRoomCore

@Test func test_swipeHintPlaysOnTheFirstCardOfTheFirstThreeDecks() {
    #expect(SwipeHint.decks == 3)
    #expect(SwipeHint.shouldPlay(shown: 0, position: 0, reduceMotion: false, voiceOver: false))
    #expect(SwipeHint.shouldPlay(shown: 2, position: 0, reduceMotion: false, voiceOver: false))
    #expect(!SwipeHint.shouldPlay(shown: 3, position: 0, reduceMotion: false, voiceOver: false))
    #expect(!SwipeHint.shouldPlay(shown: 0, position: 1, reduceMotion: false, voiceOver: false), "only the first card")
}

@Test func test_swipeHintNeverPlaysWithReduceMotionOrVoiceOver() {
    #expect(!SwipeHint.shouldPlay(shown: 0, position: 0, reduceMotion: true, voiceOver: false))
    #expect(!SwipeHint.shouldPlay(shown: 0, position: 0, reduceMotion: false, voiceOver: true))
}

@Test func test_swipeHintTravelsLessThanASwipeNeeds() {
    #expect(SwipeHint.distance < 90, "the card's commit distance is 90 pt; a hint must never look like a decision")
}

@Test func test_settingsWithoutSwipeHintCountStartAtZero() throws {
    let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"hasSeenFirstAddMessage":true}"#.utf8))
    #expect(decoded.swipeHintsShown == 0)
    var settings = AppSettings()
    settings.swipeHintsShown = 2
    let round = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    #expect(round.swipeHintsShown == 2)
}
