import SwiftUI

/// Shown each time Delete is chosen for a Shared Library item someone else added, until the person picks
/// "Don't ask again this deck". Closing it decides nothing: the next Delete asks again.
struct SharedWarningSheet: View {
    let onDelete: () -> Void
    let onKeep: () -> Void
    let onDontAsk: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Someone else added this one").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("It's in the Shared Library. Deleting it removes it for everyone there. Only the person who added it can get it back, and they'll get a notice. Nothing is deleted yet.")
                .font(.body)
            Button(action: onDelete) {
                Text("Delete").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent).tint(.red)
            .accessibilityIdentifier(AXID.deckWarningDelete)
            Button(action: onKeep) {
                Text("Keep").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier(AXID.deckWarningKeep)
            Button(action: onDontAsk) {
                Text("Don't ask again this deck").font(.body).frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier(AXID.deckWarningDontAsk)
        }
        .padding(24)
        .presentationDetents([.medium, .large])
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deckSharedWarning)
    }
}
