import MakeRoomCore
import SwiftUI

/// Where closing or finishing a deck lands: what was looked at and what is on the delete list, then two clear ways on.
struct DeckSummary: View {
    let looked: Int
    let added: Tally
    /// The reminder at each milestone of items put on the list (`DeckReminder`), instead of the end-of-deck look.
    var isReminder = false
    let canKeepGoing: Bool
    let onCheck: () -> Void
    let onKeepGoing: () -> Void

    var body: some View {
        // Centred when it fits; scrolls when it does not, instead of cutting lines short ("0 on your del…" at the
        // largest text size, Ruling 64).
        // The goose only where everything fits: where the words must scroll it would push the buttons further down.
        ViewThatFits(in: .vertical) {
            content(goose: true).frame(maxWidth: .infinity, maxHeight: .infinity)
            content(goose: false).frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView { content(goose: false).frame(maxWidth: .infinity) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deckSummary)
    }

    private func content(goose: Bool) -> some View {
        VStack(spacing: 24) {
            // A small, pleased hop: never sad, whatever was kept or put on the list (the goose design).
            if goose { GooseView(height: 72, hopsOnAppear: true) }
            if isReminder { reminderText } else { endText }
            // With nothing put on the list in this deck, going on is the likely next step, so it leads (Ruling 63).
            let keepGoingLeads = canKeepGoing && added.count == 0 && !isReminder
            VStack(spacing: 12) {
                if keepGoingLeads { keepGoingButton(prominent: true) }
                Button(action: onCheck) {
                    Text("Check your delete list").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(ProminenceStyle(prominent: !keepGoingLeads))
                .accessibilityIdentifier(AXID.deckSummaryCheck)
                if canKeepGoing && !keepGoingLeads { keepGoingButton(prominent: false) }
            }
        }
        .padding(24)
    }

    private func keepGoingButton(prominent: Bool) -> some View {
        Button(action: onKeepGoing) {
            Text("Keep going").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(ProminenceStyle(prominent: prominent))
        .accessibilityIdentifier(AXID.deckSummaryKeepGoing)
    }

    private var endText: some View {
        VStack(spacing: 8) {
            Text("Looked at \(looked) items").font(.title.bold())
            Text("\(added.count) on your delete list").font(.title3)
            // "0 KB" under "0 on your delete list" says nothing new.
            if added.count > 0 { Text(ByteFormat.string(added.bytes)).font(.title3).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
    }

    private var reminderText: some View {
        VStack(spacing: 8) {
            Text("\(added.count) on your delete list").font(.title.bold()).accessibilityAddTraits(.isHeader)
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
