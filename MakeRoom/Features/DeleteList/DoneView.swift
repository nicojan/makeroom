import MakeRoomCore
import SwiftUI

/// After the items have really left the library. It says they are in Recently Deleted, never that space is free.
struct DoneView: View {
    let done: DeleteFlow.Done
    var contributorsKnown = true
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Spacer()
                    // Calm, broom down: the items are in Recently Deleted, not gone, so nothing to celebrate loudly.
                    GooseView(height: 64)
                }
                Text("\(done.count) items moved to Recently Deleted.")
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(AXID.doneTitle)
                Text("You can get them back from Recently Deleted in the Photos app for 30 days.").font(.body)
                if done.fromOthers > 0 {
                    Text(ConfirmText.othersLine(known: contributorsKnown)).font(.body)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Need the space right now?").font(.headline)
                    GetSpaceBackSteps()
                }
                .cardBackground()
                Button(action: onClose) {
                    Text("Done").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.bordered)
                .cancelsWhenScrolled()
                .accessibilityIdentifier(AXID.doneClose)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.doneScreen)
        .onAppear {
            AccessibilityNotification.Announcement(String(localized: "\(done.count) items moved to Recently Deleted.")).post()
        }
    }
}
