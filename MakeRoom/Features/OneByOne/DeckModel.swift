import Foundation
import MakeRoomCore
import Observation
import UIKit
import struct MakeRoomCore.LibraryItem

/// What a deck is launched with. Each launch has its own `id`: the deck screen starts a new deck when it changes.
struct DeckLaunch: Identifiable, Equatable {
    let id = UUID()
    let kind: DeckKind
    let options: DeckOptions
}

extension DeckLaunch {
    /// A deck over every library, Videos off, and Skip favourites as the setting says.
    static func fromHomeRow(_ kind: DeckKind, settings: AppSettings) -> DeckLaunch {
        var options = DeckOptions()
        options.skipFavourites = settings.skipFavouritesInDecks
        return DeckLaunch(kind: kind, options: options)
    }

    /// The first run's Biggest first deck, by the same rule as every deck (`BiggestDefaults`): until the person has
    /// said whether they run the Shared Library, it holds only their own library. Whether there is a Shared Library is
    /// not known yet, so it counts as one.
    static func firstRun(_ kind: DeckKind, settings: AppSettings) -> DeckLaunch {
        var options = DeckOptions()
        options.skipFavourites = settings.skipFavouritesInDecks
        options.library = BiggestDefaults.library(
            role: settings.role, hasSharedLibrary: true, preference: settings.defaultLibrary)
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
    /// The first scan has not found anything yet; the deck fills as it does (Ruling 58.3).
    case stillLooking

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

/// The note with a deck's first card (over its picture, or above it in a scrolling deck) when the deck is smaller than the list that opened it.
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

    /// Why the summary is up: the deck ended, or it reminds the person to delete what is on the list.
    enum SummaryKind { case ending, reminder }

    /// What happened to a decision the person asked for.
    enum Outcome { case done, refused, needsWarning }

    /// A milestone passed, with a fresh id each time so the screen hears every one.
    struct Milestone: Equatable {
        let id: Int
        let bytes: Int64
    }

    let launch: DeckLaunch
    private(set) var stage = Stage.preparing
    private(set) var session: DeckSession?
    private(set) var overview: DeckOverview?
    private(set) var phase = MediaPhase.loading
    /// The card on screen, once its picture loaded in "See it bigger".
    @ObservationIgnored private var seenBigger: String?
    private(set) var warning: LibraryItem?
    /// Bumps on every move, so the screen can give a haptic and the card can be replaced.
    private(set) var moves = 0
    /// The last delete-list milestone this deck passed for the first time in the launch (`AppModel.celebrateMilestone`):
    /// the screen answers each new one with a success haptic and a VoiceOver announcement.
    private(set) var milestone: Milestone?
    /// What the summary is for while `stage` is `.summary`.
    private(set) var summaryKind = SummaryKind.ending
    /// The highest reminder milestone already shown in this deck, so undoing and deleting again stays quiet. Starts over
    /// once nothing this deck added is left on the list.
    @ObservationIgnored private var lastReminder = 0

    @ObservationIgnored private let app: AppModel
    /// A Biggest first deck opened before the library is fully known (the first run) grows as the scan finds more.
    private(set) var isGrowing = false
    /// The deck started growing, and keeps the layout it had while growing for the rest of its life: nothing above
    /// the card may appear or change size under the person's finger when the scan ends.
    private(set) var grew = false
    @ObservationIgnored private let growthInterval: Duration
    @ObservationIgnored private var growthTask: Task<Void, Never>?
    @ObservationIgnored private var lastGrowth: ContinuousClock.Instant?
    @ObservationIgnored private var refillTask: Task<Void, Never>?
    @ObservationIgnored private var lastRefill: ContinuousClock.Instant?
    /// The card that is flying off after a swipe. Nothing else can be decided meanwhile.
    private(set) var leaving: String?
    /// The swipe hint has played in this deck (it plays once per deck at most).
    private(set) var hintPlayedHere = false
    /// The person touched the card or asked for a decision: a hint that has not played never will, and one that is
    /// playing stops.
    private(set) var hintStopped = false
    /// The card Undo just brought back and the decision it undid, so the card can come back the way it left.
    /// Cleared by the next move.
    private(set) var returning: Returning?

    struct Returning: Equatable {
        let cardID: String
        let action: CardAction
    }

    /// `growthInterval`: a growing deck rebuilds at most this often while the scan sends batches.
    init(launch: DeckLaunch, app: AppModel, growthInterval: Duration = .seconds(1)) {
        self.launch = launch
        self.app = app
        self.growthInterval = growthInterval
    }

    // MARK: Reading

    var current: LibraryItem? { session?.current }
    var position: Int { session?.position ?? 0 }
    var count: Int { session?.count ?? 0 }
    var canUndo: Bool {
        _ = app.itemsVersion  // `presentIDs` is not observed
        return session?.lastUndoable(existing: app.presentIDs) != nil
    }
    var emptyReason: DeckEmptyReason? {
        guard count == 0 else { return nil }
        if isGrowing { return .stillLooking }
        return overview.map(DeckEmptyReason.init)
    }
    /// Never in a deck that grew: a note appearing above the card would move the card and its buttons under the
    /// person's finger.
    var note: DeckNote? {
        position == 0 && stage == .playing && !grew ? overview.flatMap(DeckNote.init) : nil
    }
    var looked: Int { session?.seen ?? 0 }
    var addedThisDeck: Tally { session?.addedThisDeck ?? .zero }
    /// What this deck put on the delete list that is still there, for the reminder.
    var listedThisDeck: Tally {
        _ = app.itemsVersion  // `presentIDs` is not observed
        return session?.listedThisDeck(decisions: app.decisions, existing: app.presentIDs) ?? .zero
    }
    var isFinished: Bool { session != nil && current == nil }

    // MARK: Starting

    /// Builds the cards off the main actor, so a large library never freezes the screen.
    func prepare() async {
        isGrowing = launch.kind == .biggestFirst && !app.hasFullItemSet
        grew = isGrowing
        let (items, decisions) = (app.itemsVersion, app.decisionsVersion)
        let (cards, built) = await build()
        overview = built
        session = DeckSession(cards: cards, decisions: app.decisions).skippingVanished(existing: app.presentIDs)
        stage = .playing
        cardChanged()
        // What changed while this ran found no deck to tell.
        if app.itemsVersion != items || app.decisionsVersion != decisions { refillIfEmpty() }
    }

    /// A deck with no cards has no place or Undo to keep, so it is built again when the items or decisions change: the
    /// delete list was emptied, or what was on it is gone. At most once per `growthInterval`, because a full scan sends
    /// many batches. A growing deck does this through `scheduleGrowth`.
    private func refillIfEmpty() {
        guard session != nil, count == 0, !isGrowing, refillTask == nil else { return }
        let wait = lastRefill.map { max(.zero, growthInterval - (ContinuousClock.now - $0)) } ?? .zero
        refillTask = Task { [weak self] in
            if wait > .zero { try? await Task.sleep(for: wait) }
            guard !Task.isCancelled else { return }
            await self?.refill()
        }
    }

    private func refill() async {
        lastRefill = .now
        let (items, decisions) = (app.itemsVersion, app.decisionsVersion)
        let (cards, built) = await build()
        guard !Task.isCancelled else { return }
        refillTask = nil
        overview = built
        // An item that left meanwhile must not count as seen: the deck would show its end instead of why it is empty.
        let present = app.presentIDs
        session = DeckSession(cards: cards.filter { present.contains($0.id) }, decisions: app.decisions)
        if count > 0 { cardChanged(byPerson: false) }
        // What changed while this ran gets one more.
        if app.itemsVersion != items || app.decisionsVersion != decisions { refillIfEmpty() }
    }

    private func build() async -> ([LibraryItem], DeckOverview) {
        let items = app.items
        let decisions = app.decisions
        let role = app.settings.role
        let launch = launch
        return await Task.detached(priority: .userInitiated) {
            let cards = DeckBuilder.cards(
                launch.kind, options: launch.options, items: items, decisions: decisions, calendar: .current,
                role: role, now: .now)
            let overview = DeckBuilder.overview(
                launch.kind, options: launch.options, items: items, decisions: decisions, calendar: .current,
                role: role, now: .now)
            return (cards, overview)
        }.value
    }

    // MARK: Growing (Ruling 58.3)

    /// At most one rebuild per `growthInterval`, and the first one at once (the deck may be waiting on "Still
    /// looking"); a rebuild reads the items as they are when it runs.
    private func scheduleGrowth() {
        guard isGrowing, growthTask == nil else { return }
        let wait = lastGrowth.map { max(.zero, growthInterval - (ContinuousClock.now - $0)) } ?? .zero
        growthTask = Task { [weak self] in
            if wait > .zero { try? await Task.sleep(for: wait) }
            guard !Task.isCancelled else { return }
            await self?.grow()
        }
    }

    /// Rebuilds what comes after the card on screen. The card on screen, what was decided and undo stay as they are.
    private func grow() async {
        let complete = app.hasFullItemSet
        let version = app.itemsVersion
        lastGrowth = .now
        let (cards, built) = await build()
        growthTask = nil
        guard isGrowing, let session else { return }
        let before = session.current?.id
        self.session = session.replacingUpcoming(with: cards, decisions: app.decisions)
            .skippingVanished(existing: app.presentIDs)
        overview = built
        if complete { isGrowing = false }
        if current?.id != before {
            cardChanged(byPerson: false)
        } else {
            preloadNext()
        }
        // Items that arrived, or the scan that finished, while this rebuild ran get one more.
        if !complete, app.hasFullItemSet || app.itemsVersion != version { scheduleGrowth() }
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
        let listedBefore = app.deleteListTally.bytes
        app.restore(decisions)
        if action == .delete {
            app.noteFirstAddIfNeeded()
            celebrateIfDue(from: listedBefore)
        }
        cardChanged()
        if action == .delete { remindIfDue() }
    }

    /// After a Delete: shows the reminder at each milestone (`DeckReminder`, every `AppModel.reminderEvery` of
    /// this deck's items on the list). The end-of-deck summary, when this decision also finished the deck, has already taken the
    /// screen and wins.
    private func remindIfDue() {
        guard stage == .playing, current != nil,
              let milestone = DeckReminder.milestone(
                  added: listedThisDeck.count, lastShown: lastReminder, every: app.reminderEvery)
        else { return }
        lastReminder = milestone
        summaryKind = .reminder
        stage = .summary
    }

    private func celebrateIfDue(from listedBefore: Int64) {
        guard let bytes = app.celebrateMilestone(from: listedBefore, to: app.deleteListTally.bytes) else { return }
        milestone = Milestone(id: (milestone?.id ?? 0) + 1, bytes: bytes)
    }

    func undo() {
        guard leaving == nil, warning == nil, let session,
              let undone = session.lastUndoable(existing: app.presentIDs),
              let (previous, decisions) = session.undoing(decisions: app.decisions, existing: app.presentIDs) else { return }
        self.session = previous
        app.restore(decisions)
        stage = .playing
        cardChanged()
        returning = Returning(cardID: undone.itemID, action: undone.action)
    }

    /// An item left the library while the deck was open: move past it.
    func itemsChanged() {
        scheduleGrowth()
        refillIfEmpty()
        startRemindersOverIfListEmptied()
        guard let session else { return }
        let moved = session.skippingVanished(existing: app.presentIDs)
        guard moved.position != session.position else { return }
        if moved.current == nil, moved.steps.isEmpty, !isGrowing {
            // Every card left before the person decided on one: an empty deck says why, not "You've seen everything".
            self.session = DeckSession(cards: [], decisions: app.decisions)
            refillIfEmpty()
            return
        }
        self.session = moved
        cardChanged()
    }

    /// A decision changed, here or elsewhere (the delete list was emptied, a kept item let go).
    func decisionsChanged() {
        if count == 0 { scheduleGrowth() }
        refillIfEmpty()
        startRemindersOverIfListEmptied()
    }

    /// Nothing this deck added is on the list any more (deleted for real, or taken off): the next reminder counts from
    /// zero, and one on screen has nothing left to say.
    private func startRemindersOverIfListEmptied() {
        guard addedThisDeck.count > 0, listedThisDeck.count == 0 else { return }
        lastReminder = 0
        if stage == .summary, summaryKind == .reminder { keepGoing() }
    }

    // MARK: Screens

    func showSummary() {
        summaryKind = .ending
        stage = .summary
    }
    /// Whether a card is left to go back to.
    var canKeepGoing: Bool { current != nil }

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
        guard current?.id == id, seenBigger != id else { return }
        phase = new
    }

    /// "See it bigger" showed this card's picture. The person has seen it, so the card counts as loaded from then on,
    /// whatever its own smaller picture does.
    func loadedBigger(_ id: String) {
        guard current?.id == id else { return }
        seenBigger = id
        phase = .loaded
    }

    /// `byPerson` false: the deck grew or filled under an empty screen or an end summary. No haptic, since nobody touched it.
    private func cardChanged(byPerson: Bool = true) {
        if byPerson { moves += 1 }
        leaving = nil
        returning = nil
        seenBigger = nil
        phase = .loading
        preloadNext()
        if current == nil, session != nil, stage == .playing, count > 0 {
            summaryKind = .ending
            stage = .summary
        }
    }

    func upcomingIDs(_ limit: Int) -> [String] { (session?.upcoming(limit) ?? []).map(\.id) }

    /// The next three cards' pictures, and no more.
    private func preloadNext() {
        let upcoming = (session?.upcoming(3) ?? []).map(\.id)
        Task { await MediaLoader.shared.setCachedWindow(.deck, ids: Array(upcoming), pixels: MediaLoader.cardPixels, mode: .aspectFit) }
    }

    func finish() {
        growthTask?.cancel()
        growthTask = nil
        refillTask?.cancel()
        refillTask = nil
        isGrowing = false
        Task { await MediaLoader.shared.clearCachedWindow(.deck) }
    }
}
