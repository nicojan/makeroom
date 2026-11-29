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

    var body: some View {
        NavigationStack {
            Group {
                if let deck { content(deck) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .shellChrome()
        .accessibilityIdentifier(AXID.deckScreen)
        .task {
            let made = DeckModel(launch: launch, app: app)
            deck = made
            await made.prepare()
        }
        .onChange(of: app.itemsVersion) { _, _ in deck?.itemsChanged() }
        .fullScreenCover(item: $bigger) { request in
            PreviewPager(request: request) { bigger = nil }
        }
        .onDisappear { deck?.finish() }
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
                    looked: deck.looked, added: deck.addedThisDeck, canKeepGoing: deck.current != nil,
                    onCheck: { onLeave(true) }, onKeepGoing: deck.keepGoing)
            case .playing:
                if let reason = deck.emptyReason { empty(reason) } else { playing(deck) }
            }
        }
        .sheet(item: Binding(get: { deck.warning }, set: { _ in })) { _ in
            SharedWarningSheet(
                onDelete: { deck.answerWarning(delete: true) },
                onKeep: { deck.answerWarning(delete: false) },
                onDontAsk: { deck.answerWarning(delete: true, dontAskAgain: true) })
        }
        .sensoryFeedback(.impact, trigger: deck.moves)
    }

    private func header(_ deck: DeckModel) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { closeButton(deck); Spacer(); title(deck); Spacer(); undoButton(deck) }
            VStack(spacing: 4) {
                HStack { closeButton(deck); Spacer(); undoButton(deck) }
                title(deck)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func closeButton(_ deck: DeckModel) -> some View {
        Button {
            if deck.stage == .summary || deck.count == 0 || deck.looked == 0 { onLeave(false) } else { deck.showSummary() }
        } label: {
            Label("Close", systemImage: "xmark").labelStyle(.titleAndIcon).frame(minHeight: 44)
        }
        .accessibilityIdentifier(AXID.deckClose)
    }

    private func undoButton(_ deck: DeckModel) -> some View {
        Button(action: deck.undo) {
            Label("Undo", systemImage: "arrow.uturn.backward").labelStyle(.titleAndIcon).frame(minHeight: 44)
        }
        .disabled(!deck.canUndo)
        .accessibilityIdentifier(AXID.deckUndo)
    }

    private func title(_ deck: DeckModel) -> some View {
        Text(positionText(deck))
            .font(.headline)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier(AXID.deckPosition)
    }

    private func positionText(_ deck: DeckModel) -> String {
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
                        positionLabel: positionText(deck), outcome: deck.outcome(for:), decide: { _ = deck.decide($0) },
                        onPhase: { deck.mediaPhase($0, for: card.id) })
                        .id(card.id)
                    if deck.phase == .failed { failedNote }
                    buttons(deck)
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

    private func buttons(_ deck: DeckModel) -> some View {
        let loaded = deck.phase == .loaded
        return VStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { deleteButton(deck, loaded); keepButton(deck) }
                VStack(spacing: 12) { deleteButton(deck, loaded); keepButton(deck) }
            }
            Button { deck.decide(.skip) } label: {
                Text("Not sure, skip").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier(AXID.deckSkip)
            Button {
                if let card = deck.current { bigger = .single(card) }
            } label: {
                Text("See it bigger").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier(AXID.deckBigger)
        }
    }

    private func deleteButton(_ deck: DeckModel, _ loaded: Bool) -> some View {
        Button { deck.decide(.delete) } label: {
            Label("Delete", systemImage: "trash").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent).tint(.red)
        .disabled(!loaded)
        .accessibilityHint(loaded ? Text("Adds it to your delete list. Nothing is deleted yet.") : Text("Waiting for the picture to load"))
        .accessibilityIdentifier(AXID.deckDelete)
    }

    private func keepButton(_ deck: DeckModel) -> some View {
        Button { deck.decide(.keep) } label: {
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
            Text(emptyText(reason)).font(.title3).multilineTextAlignment(.center)
            if case .onlyFavourites = reason {
                Button {
                    var options = launch.options
                    options.skipFavourites = false
                    onRelaunch(DeckLaunch(kind: launch.kind, options: options))
                } label: {
                    Text("Include favourites").font(.title3.bold()).frame(minHeight: 56).padding(.horizontal, 24)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(AXID.deckIncludeFavourites)
            }
            Button { onLeave(false) } label: {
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
