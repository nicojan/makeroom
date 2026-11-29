import MakeRoomCore
import SwiftUI

/// Where closing or finishing a deck lands: what was looked at and what is on the delete list, then two clear ways on.
struct DeckSummary: View {
    let looked: Int
    let added: Tally
    let canKeepGoing: Bool
    let onCheck: () -> Void
    let onKeepGoing: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Looked at \(looked) items").font(.title.bold())
                Text("\(added.count) on your delete list").font(.title3)
                Text(ByteFormat.string(added.bytes)).font(.title3).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .contain)
            VStack(spacing: 12) {
                Button(action: onCheck) {
                    Text("Check your delete list").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(AXID.deckSummaryCheck)
                if canKeepGoing {
                    Button(action: onKeepGoing) {
                        Text("Keep going").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(AXID.deckSummaryKeepGoing)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deckSummary)
    }
}
