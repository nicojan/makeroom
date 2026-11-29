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

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var cards: [LibraryItem] = []
    @ObservationIgnored private var dontAskThisDeck = false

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

    // MARK: Deciding

    /// What `decide` would do, without doing it, so a swipe knows whether to fly off or snap back.
    func outcome(for action: CardAction) -> Outcome {
        guard let session, let card = session.current, stage == .playing else { return .refused }
        if action == .delete {
            guard phase == .loaded else { return .refused }
            if session.needsSharedWarning(for: card, dontAskThisDeck: dontAskThisDeck) { return .needsWarning }
        }
        return .done
    }

    /// Applies the action, or raises the shared-photo warning first. Returns what happened.
    @discardableResult
    func decide(_ action: CardAction) -> Outcome {
        let result = outcome(for: action)
        switch result {
        case .done: apply(action)
        case .needsWarning:
            guard let session, let card = session.current else { break }
            // Shown once per deck: record it now, and the sheet must be answered.
            self.session = session.markingSharedWarningShown()
            warning = card
        case .refused: break
        }
        return result
    }

    /// The warning sheet's answers.
    func answerWarning(delete: Bool, dontAskAgain: Bool = false) {
        warning = nil
        if dontAskAgain { dontAskThisDeck = true }
        apply(delete ? .delete : .keep)
    }

    private func apply(_ action: CardAction) {
        guard let session,
              let (next, decisions) = session.deciding(action, loaded: phase == .loaded, at: .now, decisions: app.decisions)
        else { return }
        self.session = next.skippingVanished(existing: app.presentIDs)
        app.restore(decisions)
        if action == .delete { app.noteFirstAddIfNeeded() }
        cardChanged()
    }

    func undo() {
        guard let session, let (previous, decisions) = session.undoing(decisions: app.decisions) else { return }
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

    func showSummary() { stage = .summary }
    func keepGoing() { stage = .playing }

    /// Only the card on screen counts: a late report from a card already gone is ignored.
    func mediaPhase(_ new: MediaPhase, for id: String) {
        guard current?.id == id else { return }
        phase = new
    }

    private func cardChanged() {
        moves += 1
        phase = .loading
        preloadNext()
        if current == nil, session != nil, stage == .playing, count > 0 { stage = .summary }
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
