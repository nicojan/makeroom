import MakeRoomCore
import SwiftUI

/// The words of the swipe-first deck that depend on state, kept apart from the views so they can be tested.
enum DeckCopy {
    /// In the header's caption in place of "3 of 15" while the first scan still looks for the biggest items.
    static var findingCaption: String { String(localized: "Still finding your biggest items…") }

    /// Biggest first and Biggest videos only: the decks the first scan feeds. Others keep their count.
    static func showsFindingCaption(_ launch: DeckLaunch, hasFullItemSet: Bool) -> Bool {
        !hasFullItemSet && launch.kind == .biggestFirst
    }

    /// The delete control: "Check and delete · 12 items · 4.2 GB". With no known size at all "0 KB" would read as a
    /// real total, so the size says it is unknown.
    static func checkAndDelete(count: Int, bytes: Int64, unknownSize: Int) -> String {
        if bytes == 0 && unknownSize > 0 { return String(localized: "Check and delete · \(count) items · size unknown") }
        return String(localized: "Check and delete · \(count) items · \(ByteFormat.string(bytes))")
    }

    /// Said by VoiceOver when the delete list passes a milestone: "4 GB on your delete list".
    static func milestoneAnnouncement(bytes: Int64) -> String {
        String(localized: "\(ByteFormat.string(bytes)) on your delete list")
    }

    static func endLine(deckName: String) -> String { String(localized: "You've seen everything in \(deckName)") }
}

/// Where finishing a deck lands (and the reminder at each milestone of items put on the list): what the deck was, then
/// the way to the delete list and the other decks to start. The deck is the app, so the way on is always here.
struct DeckSummary: View {
    let deckName: String
    /// The whole delete list, which "Check and delete" opens.
    let listed: Tally
    let unknownSizes: Int
    /// What this deck added that is still on the list, for the reminder.
    let added: Tally
    /// The reminder at each milestone of items put on the list (`DeckReminder`), instead of the end-of-deck look.
    var isReminder = false
    let canKeepGoing: Bool
    /// The deck that just ended, so its own tile is left out of the others.
    var current: SavedDeck?
    let onCheck: () -> Void
    let onKeepGoing: () -> Void
    let onPick: (SavedDeck) -> Void
    /// The deck left favourites out: "You've seen everything" is only true once they can be looked at too. Nil when none were.
    var onIncludeFavourites: (() -> Void)?
    /// Brings VoiceOver to the heading when the summary takes the screen.
    let focus: AccessibilityFocusState<DeckFocus?>.Binding

    var body: some View {
        // Centred when it fits; scrolls when it does not, instead of cutting lines short ("0 on your del…" at the
        // largest text size, Ruling 64).
        ViewThatFits(in: .vertical) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView { content.frame(maxWidth: .infinity) }
        }
    }

    private var content: some View {
        Group {
            if isReminder { reminder } else { ending }
        }
        .padding(24)
    }

    private var reminder: some View {
        VStack(spacing: 24) {
            reminderText
            VStack(spacing: 12) {
                Button(action: onCheck) {
                    Text("Check your delete list").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(ProminenceStyle(prominent: true))
                .accessibilityIdentifier(AXID.deckSummaryCheck)
                if canKeepGoing { keepGoingButton(prominent: false) }
            }
        }
    }

    private var ending: some View {
        // With nothing on the list, going on (when there is somewhere to go back to) is the likely next step, so it
        // leads (Ruling 63).
        let keepGoingLeads = canKeepGoing && listed.count == 0
        return VStack(spacing: 24) {
            Text(DeckCopy.endLine(deckName: deckName))
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused(focus, equals: .summary)
            VStack(spacing: 12) {
                if keepGoingLeads { keepGoingButton(prominent: true) }
                if listed.count > 0 { checkAndDeleteButton }
                if canKeepGoing && !keepGoingLeads { keepGoingButton(prominent: false) }
                if let onIncludeFavourites {
                    Button(action: onIncludeFavourites) {
                        Text("Include favourites").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(ProminenceStyle(prominent: false))
                    .accessibilityIdentifier(AXID.deckIncludeFavourites)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Choose what to look at").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                DeckTiles(current: nil, hiding: current, onPick: onPick)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deckEnd)
    }

    private var checkAndDeleteButton: some View {
        Button(action: onCheck) {
            CheckAndDeleteLabel(
                text: DeckCopy.checkAndDelete(count: listed.count, bytes: listed.bytes, unknownSize: unknownSizes),
                minHeight: 56)
        }
        .buttonStyle(.bordered).buttonBorderShape(CheckAndDeleteLabel.shape).tint(.red).foregroundStyle(.primary)
        .accessibilityIdentifier(AXID.deckCheckAndDelete)
    }

    private func keepGoingButton(prominent: Bool) -> some View {
        Button(action: onKeepGoing) {
            Text("Keep going").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(ProminenceStyle(prominent: prominent))
        .accessibilityIdentifier(AXID.deckSummaryKeepGoing)
    }

    private var reminderText: some View {
        VStack(spacing: 8) {
            Text("\(added.count) on your delete list").font(.title.bold()).accessibilityAddTraits(.isHeader)
                .accessibilityFocused(focus, equals: .summary)
            Text(ByteFormat.string(added.bytes)).font(.title3).foregroundStyle(.secondary)
            Text("Nothing is deleted yet. When you're ready, delete them from your delete list.")
                .font(.body)
                .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deckReminder)
    }
}

/// Filled for the one obvious next step, tinted grey for the other.
private struct ProminenceStyle: PrimitiveButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        if prominent {
            Button(role: configuration.role, action: configuration.trigger) { configuration.label }.buttonStyle(.borderedProminent)
        } else {
            Button(role: configuration.role, action: configuration.trigger) { configuration.label }.buttonStyle(.bordered)
        }
    }
}
