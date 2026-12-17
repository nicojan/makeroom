import Foundation
import Photos
import Testing
import UIKit
@testable import MakeRoom

/// Where VoiceOver goes after each move in the deck.
@Suite struct DeckFocusTests {
    private static let deck = UUID()

    private func moment(
        _ stage: DeckModel.Stage = .playing, moves: Int = 1, card: String? = "A", deck: UUID = Self.deck
    ) -> DeckFocus.Moment {
        DeckFocus.Moment(deck: deck, stage: stage, moves: moves, cardID: card)
    }

    @Test func aMoveGoesToTheCardNowShowing() {
        #expect(DeckFocus.target(from: moment(), to: moment(moves: 2, card: "B")) == .card("B"))
    }

    @Test func aMoveThatEndsTheDeckOrRemindsGoesToTheHeading() {
        #expect(DeckFocus.target(from: moment(), to: moment(.summary, moves: 2, card: nil)) == .summary)
        #expect(DeckFocus.target(from: moment(), to: moment(.summary, moves: 2, card: "B")) == .summary)
    }

    @Test func undoAndKeepGoingLeaveTheSummaryForTheCard() {
        #expect(DeckFocus.target(from: moment(.summary, card: "B"), to: moment(moves: 2, card: "A")) == .card("A"))
        #expect(DeckFocus.target(from: moment(.summary, card: "B"), to: moment(card: "B")) == .card("B"))
    }

    @Test func cardsTheScanBringsInLeaveVoiceOverAlone() {
        #expect(DeckFocus.target(from: moment(card: nil), to: moment(card: "B")) == nil)
        #expect(DeckFocus.target(from: moment(card: "A"), to: moment(card: "B")) == nil)
    }

    @Test func aNewDeckLeavesVoiceOverAlone() {
        #expect(DeckFocus.target(from: moment(.preparing, moves: 0, card: nil), to: moment()) == nil)
        #expect(DeckFocus.target(from: moment(moves: 5), to: moment(moves: 6, card: "B", deck: UUID())) == nil)
    }
}

@Suite struct DeckSpeechTests {
    @Test func theReassuranceOutranksTheMilestone() {
        #expect(DeckSpeech.toast(isNotice: true) == .high)
        #expect(DeckSpeech.milestone(noticeIsUp: true) == .low)
    }

    @Test func aMilestoneAloneIsNotCutOff() {
        #expect(DeckSpeech.milestone(noticeIsUp: false) == .high)
    }

    @Test func anUndoOfferKeepsTheUsualPriority() {
        #expect(DeckSpeech.toast(isNotice: false) == .default)
    }

    @Test func aRefusedDeleteSaysWhy() {
        #expect(DeckSpeech.deleteRefusal(.loading) == String(localized: "Waiting for the picture to load"))
        #expect(DeckSpeech.deleteRefusal(.failed) == String(localized: "Couldn't load"))
        #expect(DeckSpeech.deleteRefusal(.loaded) == nil)
    }

    @MainActor @Test func aLivePhotoIsDescribed() {
        let view = LivePhotoView.makeView(description: "Live Photo")
        #expect(view.isAccessibilityElement)
        #expect(view.accessibilityLabel == "Live Photo")
        #expect(view.accessibilityTraits.contains(.image))
    }
}
