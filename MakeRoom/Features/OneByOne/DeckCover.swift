import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// The deck, full screen: Close and Undo on top, one card, big labelled Delete and Keep buttons, and plain text
/// buttons for "Not sure, skip" and "See it bigger".
struct DeckCover: View {
    let launch: DeckLaunch
    /// `true` when the person asked to check the delete list on the way out.
    let onLeave: (_ checkList: Bool) -> Void
    /// Starts another deck in place of this one (Include favourites).
    let onRelaunch: (DeckLaunch) -> Void

    @Environment(AppModel.self) private var app
    @State private var deck: DeckModel?
    @State private var bigger: PreviewRequest?
    @State private var network = NetworkCost.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverRunning

    var body: some View {
        NavigationStack {
            Group {
                if let deck { content(deck) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .shellChrome()
        // The scan banner sits under the screen; leaving at the scan's end it would move Delete and Keep (Ruling 61).
        .environment(\.showsScanBanner, false)
        .accessibilityIdentifier(AXID.deckScreen)
        #if MAKEROOM_NO_DELETE && DEBUG
        .overlay(alignment: .topTrailing) {
            Color.clear.frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: app.scan.running ? "running \(app.scan.done) of \(app.scan.total)" : "done"))
                .accessibilityIdentifier(AXID.debugDeckScan)
        }
        #endif
        #if DEBUG && targetEnvironment(simulator)
        .overlay(alignment: .bottomLeading) {
            Color.clear.frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: "\(app.settings.swipeHintsShown)"))
                .accessibilityIdentifier(AXID.debugSwipeHints)
        }
        #endif
        .task {
            // Only the first time: showing this screen again (after a cover closes) must not restart the deck.
            guard deck == nil else { return }
            let made = DeckModel(launch: launch, app: app)
            deck = made
            await made.prepare()
        }
        .onChange(of: app.itemsVersion) { _, _ in deck?.itemsChanged() }
        // The scan's end may come without another change to the items; a growing deck must still hear of it.
        .onChange(of: app.hasFullItemSet) { _, _ in deck?.itemsChanged() }
        .fullScreenCover(item: $bigger) { request in
            PreviewPager(request: request, onClose: { bigger = nil }, deck: route(for: request))
        }
    }

    /// Leaving for real (not a cover opening over the deck): the preloaded pictures go.
    private func leave(_ checkList: Bool) {
        deck?.finish()
        onLeave(checkList)
    }

    /// "See it bigger" decides through this deck.
    private func route(for request: PreviewRequest) -> DeckRoute? {
        guard let deck else { return nil }
        let id = request.startID
        return DeckRoute(
            canDelete: { deck.outcome(for: .delete, cardID: id) != .refused },
            decide: { deck.decide($0, for: id) },
            needsWarning: { deck.needsWarning(for: id) },
            answer: { deck.answer($0, for: id) })
    }

    // MARK: Content

    @ViewBuilder private func content(_ deck: DeckModel) -> some View {
        VStack(spacing: 0) {
            header(deck)
            switch deck.stage {
            case .preparing:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .summary:
                DeckSummary(
                    looked: deck.looked, added: deck.addedThisDeck, isReminder: deck.summaryKind == .reminder,
                    canKeepGoing: deck.canKeepGoing,
                    onCheck: { leave(true) }, onKeepGoing: deck.keepGoing)
            case .playing:
                if let reason = deck.emptyReason { empty(reason) } else { playing(deck) }
            }
        }
        .sheet(item: Binding(get: { deck.warning }, set: { if $0 == nil { deck.dismissWarning() } })) { _ in
            SharedWarningSheet(
                contributorsKnown: app.contributorsKnown,
                onDelete: { deck.answerWarning(.delete) },
                onKeep: { deck.answerWarning(.keep) },
                onDontAsk: { deck.answerWarning(.dontAskAgain) })
        }
        .sensoryFeedback(.impact, trigger: deck.moves)
    }

    private func header(_ deck: DeckModel) -> some View {
        // The labels never wrap (they broke as "Und / o" at the largest text size), so each layout either fits whole
        // or gives way to the next: one row, then the buttons over the title, then without their icons (the words
        // stay), then each button on its own row (Ruling 61).
        ViewThatFits(in: .horizontal) {
            HStack { closeButton(deck); Spacer(); title(deck); Spacer(); undoButton(deck) }
            VStack(spacing: 4) {
                HStack { closeButton(deck); Spacer(); undoButton(deck) }
                title(deck)
            }
            VStack(spacing: 4) {
                HStack { closeButton(deck, icon: false); Spacer(); undoButton(deck, icon: false) }
                title(deck)
            }
            VStack(spacing: 4) {
                HStack { closeButton(deck, icon: false); Spacer() }
                HStack { Spacer(); undoButton(deck, icon: false) }
                title(deck)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func closeButton(_ deck: DeckModel, icon: Bool = true) -> some View {
        Button {
            if deck.closeLeaves { leave(false) } else { deck.showSummary() }
        } label: {
            headerLabel("Close", systemImage: "xmark", icon: icon)
        }
        .accessibilityIdentifier(AXID.deckClose)
    }

    private func undoButton(_ deck: DeckModel, icon: Bool = true) -> some View {
        Button(action: deck.undo) {
            headerLabel("Undo", systemImage: "arrow.uturn.backward", icon: icon)
        }
        .disabled(!deck.canUndo)
        .accessibilityIdentifier(AXID.deckUndo)
    }

    @ViewBuilder
    private func headerLabel(_ title: LocalizedStringKey, systemImage: String, icon: Bool) -> some View {
        Group {
            if icon {
                Label(title, systemImage: systemImage).labelStyle(.titleAndIcon)
            } else {
                Text(title)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minHeight: 44)
    }

    private func title(_ deck: DeckModel) -> some View {
        ZStack {
            // A deck that grew changes its count every second. Taking the room of a long count keeps the header
            // from switching between its one-line and two-line layouts under the person's finger, then or later.
            if deck.grew {
                Text(String(localized: "\(DeckTitle.text(deck.launch.kind)) · \(99_999) of \(99_999)"))
                    .hidden()
                    .accessibilityHidden(true)
            }
            Text(positionText(deck))
                .accessibilityIdentifier(AXID.deckPosition)
        }
        .font(.headline)
        .multilineTextAlignment(.center)
    }

    private func positionText(_ deck: DeckModel) -> String {
        // Nothing to count yet (the first-run deck before the scan's first batch): just the deck's name.
        guard deck.count > 0 else { return DeckTitle.text(deck.launch.kind) }
        let place = min(deck.position + 1, max(deck.count, 1))
        return String(localized: "\(DeckTitle.text(deck.launch.kind)) · \(place) of \(deck.count)")
    }

    // MARK: Playing

    private func playing(_ deck: DeckModel) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if let note = deck.note, let overview = deck.overview { noteView(note, overview) }
                if let card = deck.current {
                    CardView(
                        item: card, autoplay: autoplay, contributorsKnown: app.contributorsKnown,
                        positionLabel: positionText(deck),
                        outcome: { deck.outcome(for: $0, cardID: card.id) },
                        beginLeaving: { deck.beginLeaving(card.id) },
                        decide: { deck.decide($0, for: card.id, viaSwipe: $1) },
                        onPhase: { deck.mediaPhase($0, for: card.id) },
                        hint: deck.hintAllowed(reduceMotion: reduceMotion, voiceOver: voiceOverRunning),
                        hintStopped: deck.hintStopped,
                        onHintPlayed: deck.hintPlayed,
                        onTouch: deck.stopHint,
                        returnFrom: deck.returning?.cardID == card.id ? deck.returning?.action : nil)
                        .id(card.id)
                    if deck.phase == .failed { failedNote }
                    buttons(deck, card)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }

    private var autoplay: Bool {
        network.allowsAutoplay(systemAllows: UIAccessibility.isVideoAutoplayEnabled, onCellular: app.settings.autoplayOnCellular)
    }

    private var failedNote: some View {
        Text("Couldn't load")
            .font(.title3.bold())
            .foregroundStyle(.red)
            .accessibilityIdentifier(AXID.deckLoadFailed)
    }

    private func buttons(_ deck: DeckModel, _ card: LibraryItem) -> some View {
        let loaded = deck.phase == .loaded
        return VStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { deleteButton(deck, card, loaded); keepButton(deck, card) }
                VStack(spacing: 12) { deleteButton(deck, card, loaded); keepButton(deck, card) }
            }
            Button { deck.decide(.skip, for: card.id) } label: {
                Text("Not sure, skip").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier(AXID.deckSkip)
            Button { deck.stopHint(); bigger = .single(card) } label: {
                Text("See it bigger").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier(AXID.deckBigger)
            Text("This deck: \(deck.addedThisDeck.count) on your delete list · \(ByteFormat.string(deck.addedThisDeck.bytes))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier(AXID.deckTally)
        }
    }

    private func deleteButton(_ deck: DeckModel, _ card: LibraryItem, _ loaded: Bool) -> some View {
        Button { deck.decide(.delete, for: card.id) } label: {
            Label("Delete", systemImage: "trash").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent).tint(.red)
        .disabled(!loaded)
        .accessibilityHint(loaded ? Text("Adds it to your delete list. Nothing is deleted yet.") : Text("Waiting for the picture to load"))
        .accessibilityIdentifier(AXID.deckDelete)
    }

    private func keepButton(_ deck: DeckModel, _ card: LibraryItem) -> some View {
        Button { deck.decide(.keep, for: card.id) } label: {
            Label("Keep", systemImage: "checkmark.circle").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent).tint(.blue)
        .accessibilityIdentifier(AXID.deckKeep)
    }

    // MARK: Notes

    /// Said once, above the first card, when the deck holds fewer items than the list or Home row it came from.
    private func noteView(_ note: DeckNote, _ overview: DeckOverview) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(overview.total.count) items here").font(.subheadline.weight(.semibold))
            Text("\(overview.left) left to look at").font(.subheadline)
            Text(noteReason(note)).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AXID.deckNote)
    }

    private func noteReason(_ note: DeckNote) -> String {
        switch note {
        case .favourites: String(localized: "Favourites are skipped.")
        case .listed: String(localized: "Items already on your delete list are skipped.")
        case .both: String(localized: "Favourites and items already on your delete list are skipped.")
        }
    }

    private func empty(_ reason: DeckEmptyReason) -> some View {
        VStack(spacing: 16) {
            if reason == .stillLooking { ProgressView() }
            Text(emptyText(reason)).font(.title3).multilineTextAlignment(.center)
            if case .onlyFavourites = reason {
                Button {
                    var options = launch.options
                    options.skipFavourites = false
                    deck?.finish()
                    onRelaunch(DeckLaunch(kind: launch.kind, options: options, firstRun: launch.firstRun))
                } label: {
                    Text("Include favourites").font(.title3.bold()).frame(minHeight: 56).padding(.horizontal, 24)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(AXID.deckIncludeFavourites)
            }
            Button { leave(false) } label: {
                Text("Close").font(.body.weight(.semibold)).frame(minHeight: 44)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(AXID.deckEmpty)
    }

    private func emptyText(_ reason: DeckEmptyReason) -> String {
        switch reason {
        case .nothingHere: String(localized: "There is nothing to look at here.")
        case .allListed: String(localized: "Everything here is already on your delete list.")
        case .onlyFavourites(let count): String(localized: "The \(count) left here are favourites, and Skip favourites is on.")
        case .stillLooking: String(localized: "Still looking through your photos…")
        }
    }
}

enum DeckTitle {
    static func text(_ kind: DeckKind, calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch kind {
        case .biggestFirst: String(localized: "Biggest first")
        case .surprise: String(localized: "Surprise me")
        case .query: String(localized: "Your list")
        case .period(let key): WinCopy.monthName(key, calendar: calendar, locale: locale)
        }
    }
}
