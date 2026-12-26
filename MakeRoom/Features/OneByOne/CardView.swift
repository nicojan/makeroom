import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// One card: the picture or video with its size and badges. Drag left to delete, right to keep, with a tint and a
/// stamp that says which. On Delete (swiped or tapped) the card is swept down into the Delete button's trash can while
/// the goose on it sweeps; on Keep it flies off to the right. With Reduce Motion the card fades instead. When `hint`
/// turns on, the card slides a little left and right on its own to show that it can be swiped; it never decides
/// anything. A pinch zooms the picture, which stays zoomed until pinched or double-tapped back (see `CardZoom`).
struct CardView: View {
    let item: LibraryItem
    let autoplay: Bool
    /// Asks again whether a video may play by itself, at the moment it is about to.
    let mayAutoplay: () -> Bool
    let contributorsKnown: Bool
    let positionLabel: String
    /// Asks the deck whether a swipe may go through, so the card flies off only when it will.
    let outcome: (CardAction) -> DeckModel.Outcome
    /// Claims the card for a swipe's exit; false when something else is already happening to it.
    let beginLeaving: () -> Bool
    /// `viaSwipe` marks the decision that ends a swipe's exit.
    let decide: (CardAction, _ viaSwipe: Bool) -> Void
    let onPhase: (MediaPhase) -> Void
    /// The picture did not load. True when the item has left the library, and the deck is moving past this card.
    var onMissing: () async -> Bool = { false }
    /// Play the swipe hint now (the deck decides when; see `DeckModel.hintAllowed`).
    var hint = false
    /// The deck has stopped the hint (a decision or "See it bigger"): a hint in progress settles back at once.
    var hintStopped = false
    /// The hint started moving the card.
    var onHintPlayed: () -> Void = {}
    /// The person touched the card while a hint could still play or was playing.
    var onTouch: () -> Void = {}
    /// Undo brought this card back: it comes back in from the side it left by (Delete left, Keep right), or fades in
    /// after "Not sure, skip" and with Reduce Motion.
    var returnFrom: CardAction?
    /// The card takes all the height it is given (the deck with its buttons pinned at the bottom); otherwise its picture
    /// is 220 to 420 pt tall (the scrolling deck at the largest text sizes).
    var fills = false
    /// Goes up each time the deck's Delete button is tapped: the card is swept off the way a swipe would send it.
    var deleteTaps = 0
    /// The card has started into the trash can: the goose sweeps with it, not after it.
    var onSweep: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var faded = false
    @State private var leaving = false
    @State private var dragging = false
    /// The card on its way into the Delete button's trash can.
    @State private var sweptAway = false
    @State private var zoom: CGFloat = 1
    @State private var zoomBase: CGFloat = 1
    @State private var pan = CardPan()
    /// The photo was pinched or zoomed at some time since the first finger came down, so this touch decides nothing.
    @State private var zoomTookPart = false
    @State private var photoSize: CGSize = .zero
    /// True while two fingers pinch; resets on its own when the system cancels the gesture.
    @GestureState private var pinching = false
    /// True while a finger drags the card; resets on its own when the system cancels the gesture.
    @GestureState private var pressing = false
    @State private var hintTask: Task<Void, Never>?
    /// The hint has started moving the card (after its pause).
    @State private var hintMoving = false

    private static let flyDistance: CGFloat = 520
    private static let flyTime: Duration = .milliseconds(180)
    private static let sweepTime: Duration = .milliseconds(400)
    /// Where the Delete button's trash can sits, in the card's own units: under the card, a fifth of the way across.
    /// Close enough on every layout (pinned or scrolling, the button is under the card on the left).
    private static let trashCan = UnitPoint(x: 0.2, y: 1.2)
    /// Each of the hint's three moves (left, right, back), about 1.2 s in all, after a short pause.
    private static let hintStep: Duration = .milliseconds(400)
    private static let hintPause: Duration = .milliseconds(500)

    var body: some View {
        VStack(spacing: 0) {
            MediaView(item: item, mode: .card(autoplay: autoplay), onPhase: onPhase, onMissing: onMissing, mayAutoplay: mayAutoplay)
                .scaleEffect(zoom)
                .offset(pan.offset)
                .frame(maxWidth: .infinity)
                .frame(minHeight: fills ? 140 : 220, maxHeight: fills ? .infinity : 420)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { photoSize = $0 }
                .background(Color(.tertiarySystemFill), ignoresSafeAreaEdges: [])
                .clipped()
                .anchorPreference(key: CardPhotoBounds.self, value: .bounds) { $0 }
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: doubleTapped)
            details
        }
        // Kept to the card's own bounds: a colour background otherwise spreads into the safe area, and in the deck the
        // pinned buttons are safe area, so the card would reach under them and take their taps.
        .background(Color(.secondarySystemGroupedBackground), ignoresSafeAreaEdges: [])
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .overlay { tint }
        .overlay { stamp }
        .offset(x: offset)
        .rotationEffect(.degrees(reduceMotion ? 0 : Double(offset / 25)))
        .scaleEffect(sweptAway ? 0.04 : 1, anchor: Self.trashCan)
        .opacity(faded ? 0 : 1)
        .gesture(drag)
        .simultaneousGesture(magnify)
        .gesture(TouchWatcher(onNewTouch: touchBegan))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(positionLabel). \(RowText.spoken(item, contributorsKnown: contributorsKnown))")
        .accessibilityAction(named: Text("Delete")) { decide(.delete, false) }
        .accessibilityAction(named: Text("Keep")) { decide(.keep, false) }
        .accessibilityAction(named: Text("Not sure, skip")) { decide(.skip, false) }
        .accessibilityIdentifier(AXID.deckCard)
        .onChange(of: hint, initial: true) { _, now in
            if now {
                startHint()
            } else if !hintMoving {
                // VoiceOver came on or the picture failed during the pause: the hint never starts.
                cancelHint(settle: false)
            }
        }
        .onChange(of: pressing) { _, now in if !now { dragEndedOrCancelled() } }
        .onChange(of: hintStopped) { _, now in if now { cancelHint(settle: !dragging && !leaving) } }
        .onChange(of: pinching) { _, now in if !now { settlePinch() } }
        .onChange(of: deleteTaps) { deleteTapped() }
        .onDisappear { cancelHint(settle: false) }
        .onAppear(perform: comeBack)
    }

    // MARK: Undo

    /// Where the card starts when Undo brings it back, before `comeBack` moves it into place.
    private func startOffscreen() {
        guard let action = returnFrom else { return }
        if reduceMotion || action == .skip {
            faded = true
        } else {
            offset = (action == .delete ? -1 : 1) * Self.flyDistance
        }
    }

    private func comeBack() {
        guard returnFrom != nil, !dragging, !leaving else { return }
        startOffscreen()
        // The start position must reach the screen before the move, or the card would simply appear in place.
        Task { @MainActor in
            await Task.yield()
            if reduceMotion || returnFrom == .skip {
                withAnimation(.easeOut(duration: 0.2)) { faded = false }
            } else {
                withAnimation(.spring(duration: 0.3, bounce: 0.15)) { offset = 0 }
            }
        }
    }

    // MARK: Hint

    private func startHint() {
        guard hintTask == nil, !leaving, !dragging, !reduceMotion, !CardZoom.isZoomed(zoom) else { return }
        hintTask = Task { @MainActor in
            try? await Task.sleep(for: Self.hintPause)
            guard !Task.isCancelled, !leaving, !dragging else { return }
            hintMoving = true
            onHintPlayed()
            let distance = CGFloat(SwipeHint.distance)
            for target in [-distance, distance, 0] {
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.4)) { offset = target }
                try? await Task.sleep(for: Self.hintStep)
            }
        }
    }

    /// Stops a hint. `settle` puts the card back where it belongs; a drag or a swipe's exit owns the offset instead.
    private func cancelHint(settle: Bool) {
        guard let task = hintTask else { return }
        task.cancel()
        hintTask = nil
        hintMoving = false
        if settle { withAnimation(.easeOut(duration: 0.15)) { offset = 0 } }
    }

    // MARK: Pieces

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(RowText.size(item)).font(.title2.bold())
            Text(RowText.description(item)).font(.body)
            Text(RowText.dateLine(item, contributorsKnown: contributorsKnown))
                .font(.subheadline).foregroundStyle(.secondary)
            badges
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    @ViewBuilder private var badges: some View {
        let list = RowText.badges(item)
        if !list.isEmpty {
            HStack(spacing: 12) {
                ForEach(list) { badge in
                    Label(badge.label, systemImage: badge.symbol).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var progress: Double { min(1, abs(offset) / CardDragEnd.commit) }

    @ViewBuilder private var tint: some View {
        if offset != 0 {
            (offset < 0 ? Color.red : Color.blue).opacity(0.28 * progress).allowsHitTesting(false)
        }
    }

    @ViewBuilder private var stamp: some View {
        if offset != 0 {
            Group {
                if offset < 0 {
                    Label("Delete", systemImage: "trash")
                } else {
                    Label("Keep", systemImage: "checkmark.circle")
                }
            }
            .font(.largeTitle.bold())
            .textCase(.uppercase)
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(offset < 0 ? Color.red : Color.blue, in: RoundedRectangle(cornerRadius: 12))
            .rotationEffect(.degrees(offset < 0 ? 8 : -8))
            .opacity(progress)
            .allowsHitTesting(false)
        }
    }

    // MARK: Drag

    private var drag: some Gesture {
        DragGesture(minimumDistance: 16)
            .updating($pressing) { _, state, _ in state = true }
            .onChanged { value in
                if pinching || CardZoom.isZoomed(zoom) { zoomTookPart = true }
                guard !zoomTookPart else {
                    if !pinching, CardZoom.isZoomed(zoom) {
                        pan = pan.dragged(to: value.translation, scale: zoom, in: photoSize)
                    }
                    return
                }
                let wide = abs(value.translation.width) > abs(value.translation.height)
                if !dragging {
                    dragging = true
                    // A sideways drag takes the card from wherever the hint left it; any other drag (scrolling the
                    // deck) never moves the card, so put it back.
                    cancelHint(settle: !wide && !leaving)
                    onTouch()
                }
                guard !leaving, wide else { return }
                offset = value.translation.width
            }
            .onEnded { value in
                let moved = dragging
                dragging = false
                pan = pan.released()
                guard !leaving else { return }
                let end = CardDragEnd.of(
                    translation: value.translation, predicted: value.predictedEndTranslation,
                    zoomTookPart: zoomTookPart || pinching || CardZoom.isZoomed(zoom))
                guard case .decide(let action) = end else {
                    // A drag that only moved the zoomed photo left the card where it was.
                    if moved || !zoomTookPart { snapBack() }
                    return
                }
                switch outcome(action) {
                case .done:
                    guard beginLeaving() else { return snapBack() }
                    leaving = true
                    Task { await leave(action, toward: action == .delete ? -1 : 1) }
                case .needsWarning:
                    decide(action, false)  // raises the warning sheet; the card stays
                    snapBack()
                case .refused: snapBack()
                }
            }
    }

    /// A finger came down on a card nobody was touching: what an earlier touch did no longer counts.
    private func touchBegan() {
        zoomTookPart = false
        pan = pan.released()
    }

    /// The gesture is over. When the system cancelled it, `onEnded` never ran: settle the card here so it cannot be
    /// left off-centre under a stamp. Runs after `onEnded` when both happen, which has already handled the card.
    private func dragEndedOrCancelled() {
        pan = pan.released()
        Task { @MainActor in
            guard dragging else { return }
            dragging = false
            if !leaving { snapBack() }
        }
    }

    private func snapBack() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.25)) { offset = 0 }
    }

    /// Sweeps into the trash can (Delete), flies off (Keep) or fades, decides, and leaves the next card to appear in
    /// the same place.
    private func leave(_ action: CardAction, toward sign: CGFloat) async {
        let sweeps = action == .delete && !reduceMotion
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.15)) { faded = true }
        } else if sweeps {
            onSweep()
            withAnimation(.easeIn(duration: 0.4)) { sweptAway = true }
        } else {
            withAnimation(.easeIn(duration: 0.18)) { offset = sign * Self.flyDistance }
        }
        try? await Task.sleep(for: reduceMotion ? .milliseconds(150) : sweeps ? Self.sweepTime : Self.flyTime)
        decide(action, true)
        // A new card is a new view. If the decision was refused this card stays, so put it back.
        leaving = false
        offset = 0
        faded = false
        sweptAway = false
    }

    /// The deck's Delete button: the same way out as a swipe to the left, so the card is swept into the trash can and
    /// a second tap while it goes is refused, as a second swipe would be.
    private func deleteTapped() {
        guard !leaving else { return }
        cancelHint(settle: !dragging)
        switch outcome(.delete) {
        case .done:
            guard beginLeaving() else { return }
            leaving = true
            Task { await leave(.delete, toward: -1) }
        case .needsWarning:
            decide(.delete, false)  // raises the warning sheet; the card stays
        case .refused: break
        }
    }

    // MARK: Zoom

    private var magnify: some Gesture {
        MagnifyGesture()
            .updating($pinching) { _, state, _ in state = true }
            .onChanged { value in
                zoomTookPart = true
                if !CardZoom.isZoomed(zoom) {
                    onTouch()
                    cancelHint(settle: !leaving)
                    if !leaving { snapBack() }
                }
                zoom = CardZoom.scale(from: zoomBase, pinch: value.magnification)
                pan = pan.pinched(to: zoom, in: photoSize)
            }
    }

    /// The pinch is over (ended or cancelled by the system): the zoom stays where it is, unless it is nearly normal.
    private func settlePinch() {
        let rest = CardZoom.settled(zoom)
        let restPan = pan.pinched(to: rest, in: photoSize)
        withAnimation(reduceMotion ? nil : .spring(duration: 0.25)) {
            zoom = rest
            pan = restPan
        }
        zoomBase = rest
    }

    private func doubleTapped() {
        guard !leaving else { return }
        onTouch()
        cancelHint(settle: !dragging)
        zoomTookPart = true
        let next = CardZoom.doubleTapped(from: zoom)
        withAnimation(reduceMotion ? nil : .spring(duration: 0.3)) {
            zoom = next
            pan = CardPan()
        }
        zoomBase = next
    }
}

/// Where the card's picture is, so the deck can float the first card's note over the foot of the picture.
struct CardPhotoBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

