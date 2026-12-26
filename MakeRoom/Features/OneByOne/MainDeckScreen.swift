import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// The app's main screen once it can see the photos (swipe first, design revision 4): Menu, the deck's name and Undo
/// on top, one card, and at the bottom big labelled Delete and Keep buttons with "Not sure, skip" and "See it bigger"
/// just above them. Menu opens Your space; the deck's name opens Choose what to look at. The deck shown is
/// `AppModel.currentDeck`; picking another one replaces it here, in place.
struct MainDeckScreen: View {
    @Environment(AppModel.self) private var app
    @State private var deck: DeckModel?
    @State private var showingYourSpace = false
    @State private var showingChooser = false
    /// "Check your delete list" on the summary or the empty screen.
    @State private var showingList = false
    @State private var bigger: PreviewRequest?
    @State private var network = NetworkCost.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverRunning
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// The deck's whole height inside the safe area, measured outside the shell's bottom inset (whose delete bar comes
    /// and goes with the layout chosen from it).
    @State private var height: CGFloat?
    @State private var gooseCue: GooseCue?
    /// Each tap on Delete, handed to the card so it is swept into the trash can like a swipe to the left.
    @State private var deleteTaps = 0
    /// The card fades in when another deck takes the screen (not with Reduce Motion).
    @State private var cardOpacity = 1.0
    /// A pinned card's size, for how far the goose standing on it reaches down (the toast floats under it).
    @State private var pinnedCardSize: CGSize?
    @AccessibilityFocusState private var focus: DeckFocus?
    /// "See it bigger", the shared warning or a sheet is over the deck: VoiceOver's move to the next card waits until it closes.
    @State private var covered = false
    @State private var owedFocus: DeckFocus?
    /// A milestone that gives way to the first Delete's reassurance, said once VoiceOver is on the next card.
    @State private var owedMilestone: String?

    var body: some View {
        NavigationStack {
            Group {
                if let deck { content(deck) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear { markLaunchStep("deckShown") }
        .shellChrome()
        // The scan banner sits under the screen; leaving at the scan's end it would move Delete and Keep (Ruling 61).
        .environment(\.showsScanBanner, false)
        // No tab bar under the deck, so the stack's backing runs on to the screen's bottom edge (Ruling 70).
        .environment(\.shellAboveTabBar, false)
        // The deck has no delete bar: "Check and delete" sits under the card in the old tally line's place, with its
        // room kept while the list is empty, so nothing moves under the person's finger (Ruling 62). A pinned deck
        // shows the toast itself, over the card.
        .environment(\.showsDeleteBar, false)
        .environment(\.showsToast, !pinnedLayout)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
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
        .overlay(alignment: .bottomTrailing) {
            Color.clear.frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: "\(app.items.count) \(app.hasCompletedScan ? "done" : "scanning")"))
                .accessibilityIdentifier(AXID.debugLibrary)
        }
        #endif
        // A new deck each time the person picks one (a new launch id), and only then: showing this screen again
        // after a cover or sheet closes must not restart the deck.
        .task(id: DeckKey(ready: app.deckReady, launch: app.currentDeck.id)) { await startDeckIfNeeded() }
        .onChange(of: app.itemsVersion) { _, _ in deck?.itemsChanged() }
        .onChange(of: app.decisionsVersion) { _, _ in deck?.decisionsChanged() }
        // The scan's end may come without another change to the items; a growing deck must still hear of it.
        .onChange(of: app.hasFullItemSet) { _, _ in deck?.itemsChanged() }
        .fullScreenCover(item: $bigger, onDismiss: uncovered) { request in
            PreviewPager(request: request, onClose: { bigger = nil }, deck: route(for: request))
                .onAppear { covered = true }
        }
        .sheet(isPresented: $showingList, onDismiss: uncovered) { DeleteListView().onAppear { covered = true } }
        .sheet(isPresented: $showingYourSpace, onDismiss: uncovered) { YourSpaceSheet().onAppear { covered = true } }
        .sheet(isPresented: $showingChooser, onDismiss: uncovered) { DeckChooserSheet().onAppear { covered = true } }
    }

    private struct DeckKey: Equatable {
        let ready: Bool
        let launch: UUID
    }

    /// Builds the deck for `app.currentDeck` once the app has chosen it. The deck it replaces lets its preloaded
    /// pictures go first.
    private func startDeckIfNeeded() async {
        guard app.deckReady else { return }
        let launch = app.currentDeck
        guard deck?.launch.id != launch.id else { return }
        let switching = deck != nil
        deck?.finish()
        let made = DeckModel(launch: launch, app: app)
        if switching && !reduceMotion { cardOpacity = 0 }
        deck = made
        await made.prepare()
        withAnimation(.easeOut(duration: 0.3)) { cardOpacity = 1 }
    }

    /// "See it bigger" decides through this deck.
    private func route(for request: PreviewRequest) -> DeckRoute? {
        guard let deck else { return nil }
        let id = request.startID
        return DeckRoute(
            canDelete: { deck.outcome(for: .delete, cardID: id) != .refused },
            pictureLoaded: { deck.loadedBigger(id) },
            decide: { deck.decide($0, for: id) },
            needsWarning: { deck.needsWarning(for: id) },
            answer: { deck.answer($0, for: id) })
    }

    // MARK: Content

    @ViewBuilder private func content(_ deck: DeckModel) -> some View {
        VStack(spacing: 0) {
            // Drawn over the card, so the broom of the goose standing on the photo's top corner passes behind the
            // header, never across the count under the deck's name.
            header(deck).zIndex(1)
            Group {
                switch deck.stage {
                case .preparing:
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .summary:
                    DeckSummary(
                        deckName: DeckTitle.text(deck.launch), listed: app.deleteListTally,
                        unknownSizes: DeleteListHeader.unknownSizes(in: app.deleteList),
                        added: deck.listedThisDeck, isReminder: deck.summaryKind == .reminder,
                        canKeepGoing: deck.canKeepGoing, current: app.currentSavedDeck,
                        onCheck: { showingList = true }, onKeepGoing: deck.keepGoing, onPick: app.chooseDeck, focus: $focus)
                case .playing:
                    if let reason = deck.emptyReason { empty(reason) } else { playing(deck) }
                }
            }
            .opacity(DeckFade.opacity(stage: deck.stage, fade: cardOpacity))
            .overlay(alignment: .top) {
                if pinnedLayout, let drop = Self.toastDrop(overCard: deck.stage == .playing && deck.current != nil,
                                                          cardSize: pinnedCardSize) {
                    deckToast.padding(.top, drop)
                }
            }
        }
        // The goose on the photo sweeps on every Delete, small or big. A swiped or tapped Delete cues it as the card
        // starts into the trash can (`onSweep`); a Delete from elsewhere ("See it bigger", the shared warning) cues
        // it when the count grows. One Delete never cues it twice: the count grows while the first sweep still plays.
        .onChange(of: deck.addedThisDeck) { old, new in
            guard GooseReaction.forChange(from: old, to: new, alwaysSweeps: true) != nil else { return }
            if let cue = gooseCue, cue.reaction == .sweep, Date().timeIntervalSince(cue.at) < GooseMove.sweep.duration { return }
            cueSweep()
        }
        // Each delete-list milestone, once per launch (`DeckModel.milestone`): a success haptic, the words for
        // VoiceOver, and the goose's pleased hop.
        .onChange(of: deck.milestone) { _, new in if let new { celebrate(new) } }
        .sensoryFeedback(.success, trigger: deck.milestone) { _, new in new != nil }
        // A grey ground lets the white card stand out in light mode (dark mode has its own grouped pair).
        .background(Color(.systemGroupedBackground))
        .onChange(of: moment(deck)) { old, new in
            guard voiceOverRunning, let target = DeckFocus.target(from: old, to: new) else { return }
            if covered { owedFocus = target } else { moveFocus(to: target) }
        }
        .sheet(
            item: Binding(get: { deck.warning }, set: { if $0 == nil { deck.dismissWarning() } }), onDismiss: uncovered
        ) { _ in
            SharedWarningSheet(
                contributorsKnown: app.contributorsKnown,
                onDelete: { deck.answerWarning(.delete) },
                onKeep: { deck.answerWarning(.keep) },
                onDontAsk: { deck.answerWarning(.dontAskAgain) })
                .onAppear { covered = true }
        }
        .sensoryFeedback(.impact, trigger: deck.moves)
    }

    // MARK: VoiceOver

    private func moment(_ deck: DeckModel) -> DeckFocus.Moment {
        DeckFocus.Moment(deck: deck.launch.id, stage: deck.stage, moves: deck.moves, cardID: deck.current?.id)
    }

    private func uncovered() {
        covered = false
        guard let target = owedFocus else { return }
        owedFocus = nil
        moveFocus(to: target)
    }

    /// Takes VoiceOver to the card now showing (it reads the card out), or to the summary's heading.
    private func moveFocus(to target: DeckFocus) {
        Task { @MainActor in
            await Task.yield()  // the new card or heading must exist first
            focus = target
            guard let words = owedMilestone else { return }
            owedMilestone = nil
            // Posted before VoiceOver starts on the card, the move would cut it off.
            try? await Task.sleep(for: .milliseconds(500))
            DeckSpeech.announce(words, DeckSpeech.milestone(noticeIsUp: true))
        }
    }

    /// The card's decisions. VoiceOver's Delete, unlike the button, is there before the picture is, so a refusal says why.
    private func decide(_ action: CardAction, _ deck: DeckModel, _ card: LibraryItem, viaSwipe: Bool) {
        let result = deck.decide(action, for: card.id, viaSwipe: viaSwipe)
        guard result == .refused, action == .delete, !viaSwipe, deck.current?.id == card.id,
              let reason = DeckSpeech.deleteRefusal(deck.phase) else { return }
        DeckSpeech.announce(reason, .high)
    }

    private func header(_ deck: DeckModel) -> some View {
        // The labels never wrap (they broke as "Und / o" at the largest text size), so each layout either fits whole
        // or gives way to the next: one row, then Menu and Undo over the deck's name, then without their icons (the
        // words stay), then each button on its own row (Ruling 61).
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top) { menuButton(); Spacer(); title(deck); Spacer(); undoButton(deck) }
            VStack(spacing: 4) {
                HStack { menuButton(); Spacer(); undoButton(deck) }
                title(deck)
            }
            VStack(spacing: 4) {
                HStack { menuButton(icon: false); Spacer(); undoButton(deck, icon: false) }
                title(deck)
            }
            VStack(spacing: 4) {
                HStack { menuButton(icon: false); Spacer() }
                HStack { Spacer(); undoButton(deck, icon: false) }
                title(deck)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        // Opaque down to the caption's foot, and clear below it: the broom of the goose at rest stays in view in the
        // gap, and only its tip at the top of a sweep or hop slips behind the header.
        .background(Color(.systemGroupedBackground))
        .padding(.bottom, Self.headerGap)
        // It stays put above the card, so like the shell's pinned bars it stops at the first accessibility size: at the
        // largest it took a third of an iPhone SE's screen away from the picture (Ruling 65).
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// Room under the caption, above the card's own top padding: enough for the broom of the goose at rest, which
    /// reaches above the photo it stands on (`GooseTests` checks it against the art).
    static let headerGap: CGFloat = 16
    /// Between the header and a pinned card.
    static let cardTopPadding: CGFloat = 4

    /// Your space: the storage totals, Recently Deleted, the things kept and Settings.
    private func menuButton(icon: Bool = true) -> some View {
        Button { showingYourSpace = true } label: {
            headerLabel("Menu", systemImage: "line.3.horizontal", icon: icon)
        }
        .accessibilityIdentifier(AXID.deckMenu)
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

    /// The deck's name as a button that opens Choose what to look at, with the count as a small caption under it.
    /// The caption sits outside the button, so it is its own element (`AXID.deckPosition`).
    private func title(_ deck: DeckModel) -> some View {
        VStack(spacing: 0) {
            Button { showingChooser = true } label: {
                HStack(spacing: 4) {
                    // The deck's colour, as on its tile in Choose what to look at.
                    Circle()
                        .fill(DeckStyle.hue(app.currentSavedDeck))
                        .frame(width: 10, height: 10)
                        .padding(.trailing, 2)
                        .accessibilityHidden(true)
                    Text(DeckTitle.text(deck.launch)).lineLimit(1).fixedSize()
                    Image(systemName: "chevron.down").font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                }
                .font(.headline)
                .frame(minHeight: 44)
            }
            .accessibilityHint(Text("Choose what to look at"))
            .accessibilityIdentifier(AXID.deckChooser)
            ZStack {
                // A deck that grows changes its count every second. Taking the room of a long count keeps the header
                // from switching between its layouts under the person's finger, then or later.
                Text("\(99_999) of \(99_999)").hidden().accessibilityHidden(true)
                // The same for the caption the count replaces while the first scan runs: the header is as wide before
                // the scan ends as after, so nothing in it moves when the count arrives.
                if DeckCopy.showsFindingCaption(deck.launch, hasFullItemSet: false) {
                    Text(verbatim: DeckCopy.findingCaption).hidden().accessibilityHidden(true)
                }
                Text(countText(deck)).accessibilityIdentifier(AXID.deckPosition)
            }
            .lineLimit(1)
            .fixedSize()
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    /// "3 of 15" under the deck's name; while the first scan still looks for the biggest items, that says so instead;
    /// nothing while another deck has no cards.
    private func countText(_ deck: DeckModel) -> String {
        if DeckCopy.showsFindingCaption(deck.launch, hasFullItemSet: app.hasFullItemSet) { return DeckCopy.findingCaption }
        guard deck.count > 0 else { return "" }
        return String(localized: "\(place(deck)) of \(deck.count)")
    }

    private func place(_ deck: DeckModel) -> Int { min(deck.position + 1, max(deck.count, 1)) }

    /// What VoiceOver says before each card: the deck's name and where the card is in it.
    private func positionText(_ deck: DeckModel) -> String {
        guard deck.count > 0 else { return DeckTitle.text(deck.launch) }
        return String(localized: "\(DeckTitle.text(deck.launch)) · \(place(deck)) of \(deck.count)")
    }

    // MARK: Playing

    /// Delete and Keep sit at the bottom of the screen, where a thumb rests, with the card filling the room above
    /// (Ruling 62). Where the card would not fit between the header and the buttons, the deck scrolls with the buttons
    /// under the card, as before: see `pinnedLayout`.
    @ViewBuilder private func playing(_ deck: DeckModel) -> some View {
        if pinnedLayout { pinned(deck) } else { scrolling(deck) }
    }

    /// The room a pinned card needs at the larger standard text sizes: an iPhone mini's screen (728 pt inside the safe
    /// area) fits it, an iPhone SE's (647 pt) does not.
    private static let roomForLargeText: CGFloat = 720

    /// Pinned unless the card would not fit: never at the accessibility text sizes (the buttons alone would take most
    /// of the screen) or with the iPhone on its side, and above the default text size only on a screen tall enough.
    private var pinnedLayout: Bool {
        if typeSize.isAccessibilitySize || verticalSizeClass == .compact { return false }
        if typeSize <= .large { return true }
        return (height ?? .infinity) >= Self.roomForLargeText
    }

    private func pinned(_ deck: DeckModel) -> some View {
        VStack(spacing: 12) {
            if let card = deck.current {
                cardView(deck, card, fills: true, floatsNote: true)
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { pinnedCardSize = $0 }
                if deck.phase == .failed { failedNote }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, Self.cardTopPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .safeAreaInset(edge: .bottom, spacing: 12) {
            if let card = deck.current { bottomBar(deck, card) }
        }
    }

    /// A pinned deck's own toast, on every stage of the deck (a first Delete on the last card shows it over the
    /// summary). It floats over the picture, under the goose (`toastDrop`), so it moves nothing when it comes and goes
    /// and leaves the card's size line in view. Only the toast animates, never the card under it.
    private var deckToast: some View { TopToast() }

    /// Over a card, the toast floats below the goose standing on the picture's top corner: over the top it hid the
    /// goose, and its sweep with the Delete that brought the toast (as the note once did, Ruling 78). The card's
    /// layout size, not its drawn one, so the toast holds still while the card is dragged or swept. Before the card has
    /// been measured (its first frame) there is no place under the goose yet: nil holds the toast back for that frame,
    /// where 0 flashed it over the goose. Off a card (the summary, an empty deck) it floats at the top.
    static func toastDrop(overCard: Bool, cardSize: CGSize?) -> CGFloat? {
        guard overCard else { return 0 }
        guard let cardSize else { return nil }
        return cardTopPadding + GooseSize.onCard(cardSize)
    }

    private func scrolling(_ deck: DeckModel) -> some View {
        ScrollViewReader { proxy in
            scrollingContent(deck)
                // Each new card starts at its top, picture first. Left where Keep was, the next card showed only its
                // buttons, and a second tap decided on a picture nobody had seen (Ruling 65). A jump, not a glide.
                .onChange(of: deck.current?.id) { proxy.scrollTo(Self.scrollTop, anchor: .top) }
        }
    }

    private static let scrollTop = "deck.scrollTop"

    private func scrollingContent(_ deck: DeckModel) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Color.clear.frame(height: 0).id(Self.scrollTop)
                if let note = deck.note, let overview = deck.overview { noteView(note, overview) }
                if let card = deck.current {
                    cardView(deck, card, fills: false)
                    if deck.phase == .failed { failedNote }
                    VStack(spacing: 12) {
                        decisionButtons(deck, card)
                        // Straight under Delete and Keep, so the way to the delete list is in view wherever they are,
                        // not under Skip and See it bigger at the foot of a page that jumps to the top at each card.
                        deleteControl()
                        // One line with the icon, then without it, then wrapped: a label that never wraps made the whole
                        // deck wider than the screen at the largest text sizes, cutting off Close, Undo and the note
                        // (Ruling 64).
                        ViewThatFits(in: .horizontal) {
                            skipButton(deck, card)
                            skipButton(deck, card, icon: false)
                            skipButton(deck, card, icon: false, wraps: true)
                        }
                        ViewThatFits(in: .horizontal) {
                            biggerButton(card)
                            biggerButton(card, icon: false)
                            biggerButton(card, icon: false, wraps: true)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }

    private func cardView(_ deck: DeckModel, _ card: LibraryItem, fills: Bool, floatsNote: Bool = false) -> some View {
        CardView(
            item: card, autoplay: autoplay, mayAutoplay: { autoplay }, contributorsKnown: app.contributorsKnown,
            positionLabel: positionText(deck),
            outcome: { deck.outcome(for: $0, cardID: card.id) },
            beginLeaving: { deck.beginLeaving(card.id) },
            decide: { decide($0, deck, card, viaSwipe: $1) },
            onPhase: { deck.mediaPhase($0, for: card.id) },
            onMissing: { await app.cardVanished(card.id, next: deck.upcomingIDs(AppModel.vanishedWindow)) },
            hint: deck.hintAllowed(reduceMotion: reduceMotion, voiceOver: voiceOverRunning),
            hintStopped: deck.hintStopped,
            onHintPlayed: deck.hintPlayed,
            onTouch: deck.stopHint,
            returnFrom: deck.returning?.cardID == card.id ? deck.returning?.action : nil,
            fills: fills,
            deleteTaps: deleteTaps,
            onSweep: cueSweep)
            .accessibilityFocused($focus, equals: .card(card.id))
            .id(card.id)
            .onAppear { markLaunchStep("cardShown") }
            .overlayPreferenceValue(CardPhotoBounds.self, alignment: .topLeading) { photo in
                if floatsNote, let photo { floatingNote(deck, over: photo) }
            }
            // The goose stands on the photo's top-right corner, drawn above the card. It sits outside the card's own
            // view, so it stays while the card is swiped away and the next one comes in under its feet, and outside
            // its identity, so it is the same goose from card to card. It takes no touches: a drag on it moves the card.
            .overlay { cardGoose }
    }

    /// A pinned deck's first card carries its note over the foot of the picture, so the first card is as tall as the
    /// rest (above the card it took that room from the first card only) and the goose standing on the picture's top
    /// corner stays in view (Ruling 78; over the top, the note hid the goose). Drawn under the goose. It gives way to
    /// the toast, as it did when both floated at the top.
    @ViewBuilder
    private func floatingNote(_ deck: DeckModel, over photo: Anchor<CGRect>) -> some View {
        if let note = deck.note, let overview = deck.overview, app.undo == nil {
            GeometryReader { proxy in
                let rect = proxy[photo]
                noteView(note, overview)
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(12)
                    .frame(width: rect.width, height: rect.height, alignment: .bottom)
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
    }

    private func cueSweep() {
        gooseCue = GooseCue(id: (gooseCue?.id ?? 0) + 1, reaction: .sweep)
    }

    /// Says the milestone to VoiceOver (after the first Delete's reassurance when both are due), and once
    /// the Delete's sweep is over, the goose hops (not with Reduce Motion, where it stands still; the haptic and the
    /// words stay).
    private func celebrate(_ milestone: DeckModel.Milestone) {
        let words = DeckCopy.milestoneAnnouncement(bytes: milestone.bytes)
        let noticeIsUp = app.undo.map { $0.undoAction == nil } ?? false
        if noticeIsUp && voiceOverRunning {
            owedMilestone = words
        } else {
            DeckSpeech.announce(words, DeckSpeech.milestone(noticeIsUp: noticeIsUp))
        }
        guard !reduceMotion else { return }
        // The Delete's own sweep is already cued (its onChange comes first), so a cue that differs after the wait is
        // a newer Delete's sweep, which the hop must not replace.
        let cueNow = gooseCue
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(GooseMove.sweep.duration))
            guard GooseCue.hopStillDue(cueWhenCelebrating: cueNow, now: gooseCue) else { return }
            gooseCue = GooseCue(id: (gooseCue?.id ?? 0) + 1, reaction: .hop)
        }
    }

    private var cardGoose: some View {
        GeometryReader { card in
            GooseView(height: GooseSize.onCard(card.size), cue: gooseCue)
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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

    /// The pinned buttons: the tally, the two quieter choices, then Delete and Keep lowest, nearest the thumb.
    private func bottomBar(_ deck: DeckModel, _ card: LibraryItem) -> some View {
        VStack(spacing: 10) {
            deleteControl()
            // Whole words only ("Not sure, s…" on an iPhone SE): side by side with icons, then without, then stacked.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { skipButton(deck, card); biggerButton(card) }
                HStack(spacing: 12) { skipButton(deck, card, icon: false); biggerButton(card, icon: false) }
                VStack(spacing: 4) { skipButton(deck, card); biggerButton(card) }
            }
            decisionButtons(deck, card)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func decisionButtons(_ deck: DeckModel, _ card: LibraryItem) -> some View {
        let loaded = deck.phase == .loaded
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { deleteButton(deck, card, loaded); keepButton(deck, card) }
            VStack(spacing: 12) { deleteButton(deck, card, loaded); keepButton(deck, card) }
        }
    }

    private func skipButton(_ deck: DeckModel, _ card: LibraryItem, icon: Bool = true, wraps: Bool = false) -> some View {
        Button { deck.decide(.skip, for: card.id) } label: {
            quietLabel("Not sure, skip", systemImage: "forward", icon: icon, wraps: wraps)
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(DeckStyle.quietTint)
        .foregroundStyle(DeckStyle.quietWords)
        .accessibilityIdentifier(AXID.deckSkip)
    }

    private func biggerButton(_ card: LibraryItem, icon: Bool = true, wraps: Bool = false) -> some View {
        Button { deck?.stopHint(); bigger = .single(card) } label: {
            quietLabel("See it bigger", systemImage: "arrow.up.left.and.arrow.down.right", icon: icon, wraps: wraps)
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(DeckStyle.quietTint)
        .foregroundStyle(DeckStyle.quietWords)
        .accessibilityIdentifier(AXID.deckBigger)
    }

    /// One line that never truncates (`fixedSize`), so a layout that would cut a word does not fit and gives way.
    /// `wraps` is the last resort: the words wrap to the width there is.
    @ViewBuilder
    private func quietLabel(_ title: LocalizedStringKey, systemImage: String, icon: Bool, wraps: Bool = false) -> some View {
        if wraps {
            Text(title)
                .font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44)
        } else {
            Group {
                if icon { Label(title, systemImage: systemImage) } else { Text(title) }
            }
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    /// "Check and delete · 12 items · 4.2 GB", under the card where the tally line was, once something is on the list.
    /// An invisible copy of its longest form always holds the room, so Delete and Keep never move when it comes or
    /// goes (Ruling 62).
    private func deleteControl() -> some View {
        let listed = app.deleteListTally
        // Both longest forms: "size unknown" is the wider one at a realistic count, and a line that wrapped inside a
        // fixed height would be cut off (Ruling 64). Measured as the same button, padding and all: measured as the bare
        // words, the button's padding left too little room and the largest size cut the size off ("2 items · 1…").
        return ZStack {
            checkAndDeleteButton(DeckCopy.checkAndDelete(count: 9_999, bytes: 999_900_000_000_000, unknownSize: 0))
            checkAndDeleteButton(DeckCopy.checkAndDelete(count: 9_999, bytes: 0, unknownSize: 9_999))
        }
            .hidden()
            .accessibilityHidden(true)
            .overlay {
                if !app.deleteList.isEmpty {
                    let text = DeckCopy.checkAndDelete(
                        count: listed.count, bytes: listed.bytes, unknownSize: DeleteListHeader.unknownSizes(in: app.deleteList))
                    checkAndDeleteButton(text, fills: true) { showingList = true }
                        .accessibilityLabel(Text(verbatim: text))
                        .accessibilityIdentifier(AXID.deckCheckAndDelete)
                }
            }
    }

    private func checkAndDeleteButton(_ text: String, fills: Bool = false, action: @escaping () -> Void = {}) -> some View {
        Button(action: action) { CheckAndDeleteLabel(text: text).frame(maxHeight: fills ? .infinity : nil) }
            .buttonStyle(.bordered).buttonBorderShape(CheckAndDeleteLabel.shape).tint(.red).foregroundStyle(.primary)
    }

    private func deleteButton(_ deck: DeckModel, _ card: LibraryItem, _ loaded: Bool) -> some View {
        Button { deleteTaps += 1 } label: {
            Label("Delete", systemImage: "trash").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.red)
        .disabled(!loaded)
        .accessibilityHint(loaded ? Text("Adds it to your delete list. Nothing is deleted yet.") : Text("Waiting for the picture to load"))
        .accessibilityIdentifier(AXID.deckDelete)
    }

    private func keepButton(_ deck: DeckModel, _ card: LibraryItem) -> some View {
        Button { deck.decide(.keep, for: card.id) } label: {
            Label("Keep", systemImage: "checkmark.circle").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.blue)
        .accessibilityIdentifier(AXID.deckKeep)
    }

    // MARK: Notes

    /// Said once, with the first card (over its picture in a pinned deck, above it in a scrolling one), when the deck holds fewer items than it covers.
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
            if reason == .stillLooking {
                // The goose sweeps while the first scan finds the first items; standing still, a spinner says it better.
                if reduceMotion { ProgressView() } else { GooseView(height: 72, sweeping: true) }
            }
            Text(emptyText(reason)).font(.title3).multilineTextAlignment(.center)
            if case .onlyFavourites = reason {
                Button { app.includeFavouritesInCurrentDeck() } label: {
                    Text("Include favourites").font(.title3.bold()).frame(minHeight: 56).padding(.horizontal, 24)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(AXID.deckIncludeFavourites)
            }
            if reason == .allListed {
                // The obvious next step, now that a pinned deck has no delete bar (Ruling 62). In the middle of the
                // screen, never where a finger rests after Delete.
                Button { showingList = true } label: {
                    Text("Check your delete list").font(.title3.bold()).frame(minHeight: 56).padding(.horizontal, 24)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(AXID.deckEmptyCheck)
            }
            // No Close: the deck is the app. Another deck is the way on.
            if reason != .stillLooking {
                Button { showingChooser = true } label: {
                    Text("Choose what to look at").font(.body.weight(.semibold)).frame(minHeight: 44)
                }
                .accessibilityIdentifier(AXID.deckChoose)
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
    /// The deck's name. Biggest first with Videos only is the Biggest videos deck.
    static func text(_ launch: DeckLaunch, calendar: Calendar = .current, locale: Locale = .current) -> String {
        if launch.kind == .biggestFirst && launch.options.videosOnly { return String(localized: "Biggest videos") }
        return text(launch.kind, calendar: calendar, locale: locale)
    }

    static func text(_ kind: DeckKind, calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch kind {
        case .biggestFirst: String(localized: "Biggest first")
        case .surprise: String(localized: "Surprise me")
        case .query: String(localized: "Your list")
        case .period(let key): monthName(key, calendar: calendar, locale: locale)
        }
    }

    /// "July 2021", or "2021" for a whole year.
    static func monthName(_ key: PeriodKey, calendar: Calendar, locale: Locale) -> String {
        guard let month = key.month,
              let date = calendar.date(from: DateComponents(year: key.year, month: month, day: 1))
        else { return String(key.year) }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        return formatter.string(from: date)
    }
}

/// The card area's fade while a deck switches. The spinner of a deck still building stays out of it, so it shows at
/// once; the cards and the end screen fade in.
enum DeckFade {
    static func opacity(stage: DeckModel.Stage, fade: Double) -> Double {
        stage == .preparing ? 1 : fade
    }
}
