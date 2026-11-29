import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// One card: the picture or video with its size and badges. Drag left to delete, right to keep, with a tint and a
/// stamp that says which. With Reduce Motion the card fades instead of flying off.
struct CardView: View {
    let item: LibraryItem
    let autoplay: Bool
    let contributorsKnown: Bool
    let positionLabel: String
    /// Asks the deck whether a swipe may go through, so the card flies off only when it will.
    let outcome: (CardAction) -> DeckModel.Outcome
    /// Claims the card for a swipe's exit; false when something else is already happening to it.
    let beginLeaving: () -> Bool
    /// `viaSwipe` marks the decision that ends a swipe's exit.
    let decide: (CardAction, _ viaSwipe: Bool) -> Void
    let onPhase: (MediaPhase) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var faded = false
    @State private var leaving = false

    private static let commit: CGFloat = 90
    private static let flyDistance: CGFloat = 520
    private static let flyTime: Duration = .milliseconds(180)

    var body: some View {
        VStack(spacing: 0) {
            MediaView(item: item, mode: .card(autoplay: autoplay), onPhase: onPhase)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 220, maxHeight: 420)
                .clipped()
            details
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay { tint }
        .overlay { stamp }
        .offset(x: offset)
        .rotationEffect(.degrees(reduceMotion ? 0 : Double(offset / 25)))
        .opacity(faded ? 0 : 1)
        .gesture(drag)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(positionLabel). \(RowText.spoken(item, contributorsKnown: contributorsKnown))")
        .accessibilityAction(named: Text("Delete")) { decide(.delete, false) }
        .accessibilityAction(named: Text("Keep")) { decide(.keep, false) }
        .accessibilityAction(named: Text("Not sure, skip")) { decide(.skip, false) }
        .accessibilityIdentifier(AXID.deckCard)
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

    private var progress: Double { min(1, abs(offset) / Self.commit) }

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
            .onChanged { value in
                guard !leaving, abs(value.translation.width) > abs(value.translation.height) else { return }
                offset = value.translation.width
            }
            .onEnded { value in
                guard !leaving else { return }
                let wide = abs(value.translation.width) > abs(value.translation.height)
                let travelled = max(abs(value.translation.width), abs(value.predictedEndTranslation.width) / 3)
                guard wide, travelled >= Self.commit else { return snapBack() }
                let action: CardAction = value.translation.width < 0 ? .delete : .keep
                switch outcome(action) {
                case .done:
                    guard beginLeaving() else { return snapBack() }
                    leaving = true
                    Task { await leave(action, toward: value.translation.width < 0 ? -1 : 1) }
                case .needsWarning:
                    decide(action, false)  // raises the warning sheet; the card stays
                    snapBack()
                case .refused: snapBack()
                }
            }
    }

    private func snapBack() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.25)) { offset = 0 }
    }

    /// Flies off (or fades), decides, and leaves the next card to appear in the same place.
    private func leave(_ action: CardAction, toward sign: CGFloat) async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.15)) { faded = true }
        } else {
            withAnimation(.easeIn(duration: 0.18)) { offset = sign * Self.flyDistance }
        }
        try? await Task.sleep(for: reduceMotion ? .milliseconds(150) : Self.flyTime)
        decide(action, true)
        // A new card is a new view. If the decision was refused this card stays, so put it back.
        leaving = false
        offset = 0
        faded = false
    }
}
