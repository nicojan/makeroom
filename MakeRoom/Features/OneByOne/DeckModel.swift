import Foundation
import MakeRoomCore
import Observation
import UIKit
import struct MakeRoomCore.LibraryItem

/// What a deck is launched with. Identifiable, so SwiftUI can present a cover for it.
struct DeckLaunch: Identifiable, Equatable {
    let id = UUID()
    let kind: DeckKind
    let options: DeckOptions
}

extension DeckLaunch {
    /// A deck opened from a Home row covers what that row counted: Videos only off, the row's own library (every
    /// library the person's storage counts), and Skip favourites as the setting says. The One by one tab's toggles
    /// apply only to decks started from that tab.
    static func fromHomeRow(_ kind: DeckKind, settings: AppSettings) -> DeckLaunch {
        var options = DeckOptions()
        options.skipFavourites = settings.skipFavouritesInDecks
        return DeckLaunch(kind: kind, options: options)
    }
}

/// What the person chose on the Shared Library warning.
enum WarningAnswer { case delete, keep, dontAskAgain }

/// Why a deck has nothing to show, in terms of what the person can do about it.
enum DeckEmptyReason: Equatable {
    /// Nothing of this kind exists (or it is all kept).
    case nothingHere
    /// Everything left is on the delete list already.
    case allListed
    /// Everything left is a favourite, and favourites are being skipped.
    case onlyFavourites(Int)

    init(_ overview: DeckOverview) {
        if overview.total.count == 0 {
            self = .nothingHere
        } else if overview.favouritesSkipped > 0 {
            self = .onlyFavourites(overview.favouritesSkipped)
        } else {
            self = .allListed
        }
    }
}

/// The line under a deck's first card when the deck is smaller than the list that opened it.
enum DeckNote: Equatable {
    case favourites, listed, both

    init?(_ overview: DeckOverview) {
        guard overview.total.count > overview.left else { return nil }
        switch (overview.favouritesSkipped > 0, overview.alreadyListed > 0) {
        case (true, true): self = .both
        case (true, false): self = .favourites
        case (false, true): self = .listed
        case (false, false): return nil
        }
    }
}

/// One pass through a deck: the cards, the position, what was decided, and what the card on screen needs.
/// The pure rules live in `DeckSession`; this connects them to the person's decisions and the screen.
@Observable @MainActor
final class DeckModel {
    enum Stage { case preparing, playing, summary }

    /// Why the summary is up: the deck ended or was closed, or it reminds the person to delete what is on the list.
    enum SummaryKind { case ending, reminder }

    /// What happened to a decision the person asked for.
    enum Outcome { case done, refused, needsWarning }

    let launch: DeckLaunch
    private(set) var stage = Stage.preparing
    private(set) var session: DeckSession?
    private(set) var overview: DeckOverview?
    private(set) var phase = MediaPhase.loading
    private(set) var warning: LibraryItem?
    /// Bumps on every move, so the screen can give a haptic and the card can be replaced.
    private(set) var moves = 0
    /// What the summary is for while `stage` is `.summary`.
    private(set) var summaryKind = SummaryKind.ending
    /// The highest reminder milestone already shown in this deck, so undoing and deleting again stays quiet.
    @ObservationIgnored private var lastReminder = 0

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var cards: [LibraryItem] = []
    /// The card that is flying off after a swipe. Nothing else can be decided meanwhile.
    private(set) var leaving: String?
    /// The swipe hint has played in this deck (it plays once per deck at most).
    private(set) var hintPlayedHere = false
    /// The person touched the card or asked for a decision: a hint that has not played never will, and one that is
    /// playing stops.
    private(set) var hintStopped = false

    init(launch: DeckLaunch, app: AppModel) {
        self.launch = launch
        self.app = app
    }

    // MARK: Reading

    var current: LibraryItem? { session?.current }
    var position: Int { session?.position ?? 0 }
    var count: Int { session?.count ?? 0 }
    var canUndo: Bool { !(session?.steps.isEmpty ?? true) }
    var emptyReason: DeckEmptyReason? { overview.flatMap { count == 0 ? DeckEmptyReason($0) : nil } }
    var note: DeckNote? { position == 0 && stage == .playing ? overview.flatMap(DeckNote.init) : nil }
    var looked: Int { session?.seen ?? 0 }
    var addedThisDeck: Tally { session?.addedThisDeck ?? .zero }
    var isFinished: Bool { session != nil && current == nil }

    // MARK: Starting

    /// Builds the cards off the main actor, so a large library never freezes the screen.
    func prepare() async {
        let items = app.items
        let decisions = app.decisions
        let role = app.settings.role
        let launch = launch
        let built = await Task.detached(priority: .userInitiated) {
            let cards = DeckBuilder.cards(
                launch.kind, options: launch.options, items: items, decisions: decisions, calendar: .current,
                role: role, now: .now)
            let overview = DeckBuilder.overview(
                launch.kind, options: launch.options, items: items, decisions: decisions, calendar: .current,
                role: role, now: .now)
            return (cards, overview)
        }.value
        cards = built.0
        overview = built.1
        session = DeckSession(cards: cards, decisions: app.decisions).skippingVanished(existing: app.presentIDs)
        stage = .playing
        cardChanged()
    }

    // MARK: Swipe hint

    /// Whether the card on screen should slide a little on its own to show it can be swiped (Ruling 58.2): the first
    /// card of the first few decks, once its picture is on screen, and never with Reduce Motion or VoiceOver.
    func hintAllowed(reduceMotion: Bool, voiceOver: Bool) -> Bool {
        guard !hintPlayedHere, !hintStopped, !app.swipeHintOff, stage == .playing, phase == .loaded,
              warning == nil, leaving == nil else { return false }
        return SwipeHint.shouldPlay(
            shown: app.settings.swipeHintsShown, position: position, reduceMotion: reduceMotion, voiceOver: voiceOver)
    }

    /// The hint started moving the card. Counts once per deck, and never after it was stopped.
    func hintPlayed() {
        guard !hintPlayedHere, !hintStopped else { return }
        hintPlayedHere = true
        app.noteSwipeHintPlayed()
    }

    /// A touch, a decision or "See it bigger": the hint is over for this deck.
    func stopHint() {
        hintStopped = true
    }

    // MARK: Deciding

    /// What `decide` would do, without doing it, so a swipe knows whether to fly off or snap back. A decision is
    /// always for one card: it is refused when that card is no longer on screen, while the shared warning is up,
    /// and while a different input is mid-swipe.
    func outcome(for action: CardAction, cardID: String, viaSwipe: Bool = false) -> Outcome {
        guard let session, let card = session.current, stage == .playing, card.id == cardID, warning == nil
        else { return .refused }
        if let leaving, !(viaSwipe && leaving == cardID) { return .refused }
        if leaving == nil && viaSwipe { return .refused }
        if action == .delete {
            guard phase == .loaded else { return .refused }
            if session.needsSharedWarning(for: card) { return .needsWarning }
        }
        return .done
    }

    /// Starts a swipe's exit. False when something else is already happening to the card.
    func beginLeaving(_ cardID: String) -> Bool {
        guard leaving == nil, warning == nil, current?.id == cardID, stage == .playing else { return false }
        leaving = cardID
        return true
    }

    /// Applies the action to `cardID`, or raises the shared-photo warning first. Returns what happened.
    @discardableResult
    func decide(_ action: CardAction, for cardID: String, viaSwipe: Bool = false) -> Outcome {
        stopHint()
        let result = outcome(for: action, cardID: cardID, viaSwipe: viaSwipe)
        // A refused swipe end releases only its own claim, never another card's.
        if viaSwipe, result != .done, leaving == cardID { leaving = nil }
        switch result {
        case .done: apply(action)
        case .needsWarning:
            leaving = nil
            warning = session?.current
        case .refused: break
        }
        return result
    }

    /// Whether Delete on this card must ask first, without raising the deck's own sheet. "See it bigger" asks inside
    /// the Preview, because a sheet cannot open under a cover that is closing.
    func needsWarning(for cardID: String) -> Bool {
        outcome(for: .delete, cardID: cardID) == .needsWarning
    }

    /// The deck's own sheet was closed some other way than answering it (swiping it down, a system dismissal).
    /// Nothing is decided and nothing is switched off: the next Delete asks again.
    func dismissWarning() { warning = nil }

    /// The deck's own warning sheet's answers.
    func answerWarning(_ answer: WarningAnswer) {
        guard let asked = warning else { return }
        warning = nil
        self.answer(answer, for: asked.id)
    }

    /// An answer for one card. An answer for a card that is no longer on screen decides nothing.
    func answer(_ answer: WarningAnswer, for cardID: String) {
        guard current?.id == cardID, stage == .playing, let session else { return }
        switch answer {
        case .delete: apply(.delete)
        case .keep: apply(.keep)
        case .dontAskAgain:
            // Switches the warning off for the rest of this deck, and still adds the item to the list.
            self.session = session.markingSharedWarningShown()
            apply(.delete)
        }
    }

    private func apply(_ action: CardAction) {
        guard let session,
              let (next, decisions) = session.deciding(action, loaded: phase == .loaded, at: .now, decisions: app.decisions)
        else { return }
        self.session = next.skippingVanished(existing: app.presentIDs)
        app.restore(decisions)
        if action == .delete { app.noteFirstAddIfNeeded() }
        cardChanged()
        if action == .delete { remindIfDue() }
    }

    /// After a Delete: shows the reminder at every 20th item put on the list. The end-of-deck summary, when this
    /// decision also finished the deck, has already taken the screen and wins.
    private func remindIfDue() {
        guard stage == .playing, current != nil,
              let milestone = DeckReminder.milestone(added: addedThisDeck.count, lastShown: lastReminder) else { return }
        lastReminder = milestone
        summaryKind = .reminder
        stage = .summary
    }

    func undo() {
        guard leaving == nil, warning == nil, let session,
              let (previous, decisions) = session.undoing(decisions: app.decisions) else { return }
        self.session = previous
        app.restore(decisions)
        stage = .playing
        cardChanged()
    }

    /// An item left the library while the deck was open: move past it.
    func itemsChanged() {
        guard let session else { return }
        let moved = session.skippingVanished(existing: app.presentIDs)
        guard moved.position != session.position else { return }
        self.session = moved
        cardChanged()
    }

    // MARK: Screens

    func showSummary() {
        summaryKind = .ending
        stage = .summary
    }
    /// Whether a card is left to go back to.
    var canKeepGoing: Bool { current != nil }

    /// Whether Close leaves the deck now. On the reminder it shows the end summary instead, like Close while playing.
    var closeLeaves: Bool { (stage == .summary && summaryKind == .ending) || count == 0 || looked == 0 }

    /// Back to the cards; when none is left (the last one vanished meanwhile), the end summary instead.
    func keepGoing() {
        if canKeepGoing {
            stage = .playing
        } else {
            showSummary()
        }
    }

    /// Only the card on screen counts: a late report from a card already gone is ignored.
    func mediaPhase(_ new: MediaPhase, for id: String) {
        guard current?.id == id else { return }
        phase = new
    }

    private func cardChanged() {
        moves += 1
        leaving = nil
        phase = .loading
        preloadNext()
        if current == nil, session != nil, stage == .playing, count > 0 {
            summaryKind = .ending
            stage = .summary
        }
    }

    /// The next three cards' pictures, and no more.
    private func preloadNext() {
        let upcoming = cards.dropFirst(position + 1).prefix(3).map(\.id)
        Task { await MediaLoader.shared.setCachedWindow(.deck, ids: Array(upcoming), pixels: MediaLoader.cardPixels, mode: .aspectFit) }
    }

    func finish() {
        Task { await MediaLoader.shared.clearCachedWindow(.deck) }
    }
}
