import SwiftUI

/// The words of the Shared Library warning. When the app cannot tell who added an item (`contributorsKnown` false,
/// Ruling 22), it says only what is true: the item is shared, and what happens if someone else added it.
enum SharedWarningText {
    static func title(contributorsKnown: Bool) -> String {
        contributorsKnown
            ? String(localized: "Someone else added this one")
            : String(localized: "This one is in the Shared Library")
    }

    static func body(contributorsKnown: Bool) -> String {
        contributorsKnown
            ? String(localized: "It's in the Shared Library. Deleting it removes it for everyone there. Only the person who added it can get it back, and they'll get a notice. Nothing is deleted yet.")
            : String(localized: "It's in the Shared Library. If someone else added it, deleting it removes it for everyone there. Only the person who added it can get it back, and they'll get a notice. Nothing is deleted yet.")
    }
}

/// Shown each time Delete is chosen for a Shared Library item someone else added (or may have added), until the
/// person picks "Don't ask again this deck". Closing it decides nothing: the next Delete asks again.
/// The text scrolls and the buttons stay pinned, as in the delete confirmation, so large text never hides a button.
struct SharedWarningSheet: View {
    var contributorsKnown = true
    let onDelete: () -> Void
    let onKeep: () -> Void
    let onDontAsk: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(SharedWarningText.title(contributorsKnown: contributorsKnown))
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(SharedWarningText.body(contributorsKnown: contributorsKnown)).font(.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deckSharedWarning)
    }

    private var buttons: some View {
        VStack(spacing: 12) {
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
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(.bar)
    }
}
