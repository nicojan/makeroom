import MakeRoomCore
import SwiftUI

/// Choose what to look at, from the deck's name in the deck's header: the decks as big tiles, then a year or month,
/// then Skip favourites and the things kept. Picking a deck closes the sheet, and the deck changes in place.
struct DeckChooserSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// Nil until the year list is first built (off the main actor). Until then nothing shows under the tiles: Skip
    /// favourites and Things you kept come with the years, so the years arriving never push them down under a finger
    /// (Rulings 61, 62).
    @State private var years: [YearPeriod]?
    /// Each build of the year list takes a number; a finished build shows unless a later one already has. During the
    /// first scan the library changes faster than a build finishes, and every change restarts the task, so a build
    /// thrown away on cancel left `years` nil, and Skip favourites and Things you kept missing, for the whole scan.
    @State private var nextBuild = 0
    @State private var shownBuild = -1

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    DeckTiles(current: app.currentSavedDeck, onPick: pick)
                    if let years {
                        periods(years)
                        toggles
                        keptLink
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Choose what to look at")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: KeptRoute.self) { _ in KeptListView() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text("Close").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityIdentifier(AXID.chooserClose)
                }
            }
            .background(ScreenMarker(id: AXID.chooserSheet))
        }
        // Taking something off the kept list offers Undo, on the list itself as on this page.
        .undoToastInset()
        .task(id: PeriodsKey(items: app.itemsVersion, decisions: app.decisionsVersion, options: app.deckOptions())) {
            await loadPeriods()
        }
    }

    /// The deck in use, picked again, only closes the sheet: starting it over would drop its place and its Undo
    /// (`AppModel.isDeckInUse`).
    private func pick(_ saved: SavedDeck) {
        if !app.isDeckInUse(saved) { app.chooseDeck(saved) }
        dismiss()
    }

    // MARK: Pieces

    @ViewBuilder private func periods(_ years: [YearPeriod]) -> some View {
        if !years.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label {
                    Text("By year").font(.title3.bold())
                } icon: {
                    Image(systemName: DeckStyle.periodSymbol)
                        .foregroundStyle(DeckStyle.periodHue)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                PeriodList(years: years) { key in pick(.period(key)) }
            }
        }
    }

    private var toggles: some View {
        Toggle("Skip favourites", isOn: Binding(
            get: { app.settings.skipFavouritesInDecks },
            set: { app.setSkipFavourites($0) }))
            // On the switch itself, inside the padding, so its frame is the row a person taps.
            .accessibilityIdentifier(AXID.chooserSkipFavourites)
            .font(.body)
            .frame(minHeight: 44)
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var keptLink: some View {
        NavigationLink(value: KeptRoute()) {
            HStack {
                Text("Things you kept").font(.body)
                Spacer()
                Text(app.decisions.keptIDsNewestFirst.count.formatted()).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .cancelsWhenScrolled()
        .accessibilityIdentifier(AXID.chooserKept)
    }

    // MARK: Periods

    private struct PeriodsKey: Hashable {
        let items: Int
        let decisions: Int
        let options: DeckOptions
    }

    /// Off the main actor: grouping 30,000 items by month is not work for the screen's own thread.
    private func loadPeriods() async {
        let build = nextBuild
        nextBuild += 1
        let items = app.items
        let decisions = app.decisions
        let role = app.settings.role
        let options = app.deckOptions()
        #if DEBUG && targetEnvironment(simulator)
        if let delay = app.debugPeriodsDelay { try? await Task.sleep(for: .seconds(delay)) }
        #endif
        let built = await Task.detached(priority: .userInitiated) {
            DeckBuilder.periods(items: items, decisions: decisions, options: options, calendar: .current, role: role)
        }.value
        guard build > shownBuild else { return }
        shownBuild = build
        years = built
    }
}

/// The decks as big labelled tiles, each one button with its colour's icon disc, its name and one plain line. Used by
/// Choose what to look at and at the end of a deck. `current` gets a checkmark, so the deck in use is plain to see.
/// Both lines of words stay the primary label colour on the soft tint (`DeckStyleTests` checks their contrast).
struct DeckTiles: View {
    var current: SavedDeck?
    /// A deck left out, as at the end of that deck.
    var hiding: SavedDeck?
    let onPick: (SavedDeck) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var disc: CGFloat = 40

    private struct Tile: Identifiable {
        let deck: SavedDeck
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
        let id: String
    }

    private static let tiles = [
        Tile(deck: .biggestFirst, title: "Biggest first", detail: "The things that take up the most space.",
             id: AXID.chooserBiggestFirst),
        Tile(deck: .biggestVideos, title: "Biggest videos", detail: "Videos only, biggest first.",
             id: AXID.chooserBiggestVideos),
        Tile(deck: .surprise, title: "Surprise me", detail: "A random mix, for a change.",
             id: AXID.chooserSurprise),
    ]

    private var shown: [Tile] { hiding == nil ? Self.tiles : Self.tiles.filter { $0.deck != hiding } }

    var body: some View {
        VStack(spacing: 12) {
            ForEach(shown) { tile in
                Button { onPick(tile.deck) } label: { label(tile) }
                    .buttonStyle(.plain)
                    .cancelsWhenScrolled()
                    .accessibilityAddTraits(tile.deck == current ? .isSelected : [])
                    .accessibilityIdentifier(tile.id)
            }
        }
    }

    private func label(_ tile: Tile) -> some View {
        let hue = DeckStyle.hue(tile.deck)
        return Group {
            // At the accessibility sizes the icon and the mark sit above the words, which then have the tile's whole
            // width: beside them, an iPhone SE at the largest size broke the title as "Big- / gest / first".
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { disc(tile); Spacer(); mark(tile) }
                    words(tile)
                }
            } else {
                HStack(spacing: 14) { disc(tile); words(tile); mark(tile) }
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 16)
        .frame(minHeight: 72)
        .background(hue.opacity(DeckStyle.tintOpacity(scheme)), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    private func disc(_ tile: Tile) -> some View {
        DeckIconDisc(deck: tile.deck, size: DeckIconDisc.cappedSize(disc))
    }

    private func words(_ tile: Tile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tile.title).font(.title3.bold()).foregroundStyle(.primary)
            // `.primary` too: the secondary grey on the light tint measured 3.0 to 3.2 to 1, under 4.5.
            Text(tile.detail).font(.subheadline).foregroundStyle(.primary)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A checkmark on the deck in use, a chevron on the others.
    private func mark(_ tile: Tile) -> some View {
        let isCurrent = tile.deck == current
        return Image(systemName: isCurrent ? "checkmark" : "chevron.right")
            .font(.body.weight(.semibold))
            .foregroundStyle(isCurrent ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .accessibilityHidden(true)
    }
}

/// A deck's symbol, white on a disc of its colour. Decorative: the tile's words say which deck it is.
struct DeckIconDisc: View {
    let deck: SavedDeck
    let size: CGFloat

    /// The disc grows with the text size, but never past this, so at the largest sizes the title keeps its room on
    /// a small iPhone.
    static let largestSize: CGFloat = 56
    static func cappedSize(_ scaled: CGFloat) -> CGFloat { min(scaled, largestSize) }

    var body: some View {
        Image(systemName: DeckStyle.symbol(deck))
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(DeckStyle.hue(deck), in: Circle())
            .accessibilityHidden(true)
    }
}
