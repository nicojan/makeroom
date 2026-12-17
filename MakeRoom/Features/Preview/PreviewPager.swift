import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// What Preview was opened on: the items in the order the list showed them, and which one was tapped.
/// Compared by identity, so SwiftUI never walks a 30,000 item array to tell two requests apart.
struct PreviewRequest: Identifiable, Equatable {
    let id = UUID()
    let items: [LibraryItem]
    let indexByID: [String: Int]
    let startID: String

    /// A single item, for "See it bigger" in a deck.
    static func single(_ item: LibraryItem) -> PreviewRequest {
        PreviewRequest(items: [item], indexByID: [item.id: 0], startID: item.id)
    }

    static func == (lhs: PreviewRequest, rhs: PreviewRequest) -> Bool { lhs.id == rhs.id }
}

/// How "See it bigger" in a deck decides: through the deck, so the shared warning, the card order, the tally and
/// Undo all stay the deck's.
struct DeckRoute {
    let canDelete: () -> Bool
    /// The picture has loaded here, so it counts as loaded for the card too.
    let pictureLoaded: () -> Void
    let decide: (CardAction) -> DeckModel.Outcome
    /// Whether Delete must ask about the Shared Library first. The Preview asks itself, in its own sheet.
    let needsWarning: () -> Bool
    let answer: (WarningAnswer) -> Void
}

/// Look closer: one item full screen, paging sideways through the list. Keep and Delete are buttons here, never
/// swipes, and Delete only puts the item on the delete list.
struct PreviewPager: View {
    let request: PreviewRequest
    let onClose: () -> Void
    /// Set when this is one card seen bigger from a deck.
    var deck: DeckRoute?

    @Environment(AppModel.self) private var model
    @State private var currentID: String?
    @State private var showingInfo = false
    @State private var showingWarning = false

    private var items: [LibraryItem] { request.items }
    private var current: LibraryItem? {
        let id = currentID ?? request.startID
        return request.indexByID[id].map { items[$0] }
    }

    var body: some View {
        NavigationStack {
            pager
                .overlay(alignment: .top) { TopToast() }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        }
        .shellChrome()
        // Delete and Keep sit at the bottom; the scan banner's leaving would move them (Ruling 61). For the same
        // reason the delete bar and the toast stay out of the bottom here: after the first Delete they lifted Delete
        // and Keep under the person's finger (Ruling 63, as Ruling 62 did for the deck). The toast floats over the
        // top of the picture instead, and the list is one Close away, on the screen underneath.
        .environment(\.showsScanBanner, false)
        .environment(\.showsDeleteBar, false)
        .environment(\.showsToast, false)
        .accessibilityIdentifier(AXID.previewScreen)
        .sheet(isPresented: $showingInfo) {
            if let current {
                // Opaque: a glass sheet let the red Delete and blue Keep underneath glow through the rows (Ruling 63).
                ItemInfo(item: current, contributorsKnown: model.contributorsKnown)
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Color(.systemGroupedBackground))
            }
        }
        .sheet(isPresented: $showingWarning) {
            // Closing it some other way decides nothing; Delete asks again.
            SharedWarningSheet(
                contributorsKnown: model.contributorsKnown,
                onDelete: { answer(.delete) }, onKeep: { answer(.keep) }, onDontAsk: { answer(.dontAskAgain) })
        }
        .onAppear { if currentID == nil { currentID = request.startID } }
    }

    // MARK: Pieces

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(items) { item in
                    PreviewPage(item: item, onLoaded: { deck?.pictureLoaded() })
                        .containerRelativeFrame(.horizontal)
                        .id(item.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentID)
        .scrollIndicators(.hidden)
        .accessibilityIdentifier(AXID.previewPager)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: onClose) {
                Label("Close", systemImage: "xmark").labelStyle(.titleAndIcon).frame(minHeight: 44)
            }
            .accessibilityIdentifier(AXID.previewClose)
        }
        ToolbarItem(placement: .principal) {
            Text(positionText)
                .font(.headline)
                .accessibilityIdentifier(AXID.previewPosition)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { showingInfo = true } label: {
                Label("Details", systemImage: "info.circle").labelStyle(.titleAndIcon).frame(minHeight: 44)
            }
            .accessibilityIdentifier(AXID.previewInfoButton)
        }
    }

    private var positionText: String {
        let index = (current.flatMap { request.indexByID[$0.id] } ?? 0) + 1
        return String(localized: "\(index) of \(items.count)")
    }

    private var buttons: some View {
        let item = current
        let gone = item.map { model.item(id: $0.id) == nil } ?? true
        let onList: Bool = deck != nil ? false : item.map { if case .onList? = model.decisions.decision(for: $0.id) { true } else { false } } ?? false
        return ViewThatFits(in: .horizontal) {
            // Delete on the left and Keep on the right, as in a deck (Ruling 63): someone who learnt the deck reaches
            // for the same side here.
            HStack(spacing: 12) { deleteButton(item, onList: onList, gone: gone); keepButton(item, gone: gone) }
            VStack(spacing: 12) { deleteButton(item, onList: onList, gone: gone); keepButton(item, gone: gone) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func keepButton(_ item: LibraryItem?, gone: Bool) -> some View {
        Button {
            guard let item else { return }
            if let deck {
                _ = deck.decide(.keep)
                onClose()
                return
            }
            model.keep([item.id], undoable: true)
            advance(from: item)
        } label: {
            Label("Keep", systemImage: "checkmark.circle").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.blue)
        .disabled(gone)
        .accessibilityIdentifier(AXID.previewKeep)
    }

    private func deleteButton(_ item: LibraryItem?, onList: Bool, gone: Bool) -> some View {
        Button {
            if let deck {
                // Through the deck: it may ask about the Shared Library first, and it moves to the next card.
                if deck.needsWarning() {
                    showingWarning = true
                } else if deck.decide(.delete) == .done {
                    // Only a finished decision closes the Preview. A warning that was not asked for beforehand
                    // must never close it, or the deck is left frozen under a sheet nobody can see.
                    onClose()
                }
            } else if let item {
                model.toggleOnListFromViewer(item.id)
            }
        } label: {
            Group {
                if onList {
                    Label("On list", systemImage: "checkmark")
                } else {
                    Label("Delete", systemImage: "trash")
                }
            }
            .font(.title3.bold())
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        .tint(onList ? Color(red: 0.84, green: 0, blue: 0.08) : .red)
        .disabled(gone || !(deck?.canDelete() ?? true))
        .accessibilityHint(onList ? Text("Takes it off your delete list") : Text("Adds it to your delete list. Nothing is deleted yet."))
        .accessibilityAddTraits(onList ? .isSelected : [])
        .accessibilityIdentifier(AXID.previewDelete)
    }

    /// The Preview's own warning sheet was answered: the deck decides, and the Preview closes on the next card.
    private func answer(_ answer: WarningAnswer) {
        showingWarning = false
        deck?.answer(answer)
        onClose()
    }

    /// After Keep the viewer moves on to the next item, or closes when that was the last one.
    private func advance(from item: LibraryItem) {
        guard let index = request.indexByID[item.id], index + 1 < items.count else {
            onClose()
            return
        }
        withAnimation { currentID = items[index + 1].id }
    }
}

/// One page: the item's media, or a plain note when it has left the library since the list was made.
private struct PreviewPage: View {
    let item: LibraryItem
    let onLoaded: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.item(id: item.id) == nil {
            Text("This one is no longer in your photos.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier(AXID.previewGone)
        } else {
            MediaView(item: item, mode: .preview, onPhase: { if $0 == .loaded { onLoaded() } })
        }
    }
}
