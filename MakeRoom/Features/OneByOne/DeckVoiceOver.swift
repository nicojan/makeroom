import SwiftUI

/// Where VoiceOver goes in the deck after a move, so the next double-tap is never on a photo it has not described.
enum DeckFocus: Hashable {
    /// Named by its photo: the next card is a new view, and "the card" again would be no change to act on.
    case card(String)
    /// The heading of the summary or the reminder.
    case summary

    /// What the deck shows at one moment.
    struct Moment: Equatable {
        let deck: UUID
        let stage: DeckModel.Stage
        let moves: Int
        let cardID: String?
    }

    /// The target after a change, or nil to leave VoiceOver where it is: another deck, one still being built, and
    /// cards the scan brings in (they add no move).
    static func target(from old: Moment, to new: Moment) -> DeckFocus? {
        guard old.deck == new.deck, old.stage != .preparing,
              old.moves != new.moves || old.stage != new.stage else { return nil }
        switch new.stage {
        case .preparing: return nil
        case .playing: return new.cardID.map(DeckFocus.card)
        case .summary: return .summary
        }
    }
}

/// How firmly VoiceOver says the deck's messages when several come from one Delete. A high message is never cut off; a
/// low one waits for what is being said.
enum DeckSpeech {
    typealias Priority = AttributeScopes.AccessibilityAttributes.AnnouncementPriorityAttribute.AnnouncementPriority

    /// A plain notice ("Nothing is deleted yet.") comes once, so nothing may cut it off.
    static func toast(isNotice: Bool) -> Priority { isNotice ? .high : .default }

    /// A milestone gives way to a notice that is up at the same time.
    static func milestone(noticeIsUp: Bool) -> Priority { noticeIsUp ? .low : .high }

    /// Why VoiceOver's Delete did nothing; nil when the picture is not the reason.
    static func deleteRefusal(_ phase: MediaPhase) -> String? {
        switch phase {
        case .loading: String(localized: "Waiting for the picture to load")
        case .failed: String(localized: "Couldn't load")
        case .loaded: nil
        }
    }

    static func announce(_ message: String, _ priority: Priority) {
        var words = AttributedString(message)
        words.accessibilitySpeechAnnouncementPriority = priority
        AccessibilityNotification.Announcement(words).post()
    }
}
