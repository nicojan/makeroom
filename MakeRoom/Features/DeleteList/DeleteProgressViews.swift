import SwiftUI

/// Shown while the list is checked against the library, and while iOS asks its question.
struct DeleteProgressPanel: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    let identifier: String
    var showsSpinner = true

    var body: some View {
        VStack(spacing: 16) {
            if showsSpinner { ProgressView() }
            Text(title).font(.title3.bold()).multilineTextAlignment(.center)
            if let detail { Text(detail).font(.body).multilineTextAlignment(.center) }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

/// A request failed. Nothing is retried by itself: the person chooses smaller groups, or goes back to the list.
struct DeleteFailedView: View {
    let failure: DeleteFlow.Failure
    let onSmallerGroups: () -> Void
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Make Room could not move \(failure.remaining.count) items.")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("They are still on your delete list. Nothing was lost.").font(.body)
                if failure.movedBefore > 0 {
                    Text("\(failure.movedBefore) items were already moved to Recently Deleted.").font(.body)
                }
                if failure.smallerGroups != nil {
                    Text("Sometimes iOS can move them if they are sent in smaller groups.").font(.body)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                if failure.smallerGroups != nil {
                    Button(action: onSmallerGroups) {
                        Text("Try again in smaller groups").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier(AXID.deleteSmallerGroups)
                }
                Button(action: onBack) {
                    Text("Back to your list").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(AXID.deleteBackToList)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deleteFailed)
    }
}
