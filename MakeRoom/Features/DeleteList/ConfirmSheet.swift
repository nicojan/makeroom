import MakeRoomCore
import SwiftUI

/// The words under the confirmation title, from what the plan holds.
enum ConfirmText {
    /// "52 videos · 9 photos · 3 favourites · 5 from others in the Shared Library". Only parts with something in them.
    static func breakdown(_ summary: DeleteSummary) -> String {
        var parts: [String] = []
        if summary.videos > 0 { parts.append(String(localized: "\(summary.videos) videos")) }
        if summary.photos > 0 { parts.append(String(localized: "\(summary.photos) photos")) }
        if summary.favourites > 0 { parts.append(String(localized: "\(summary.favourites) favourites")) }
        if summary.fromOthers > 0 {
            parts.append(String(localized: "\(summary.fromOthers) from others in the Shared Library"))
        }
        return parts.joined(separator: " · ")
    }

    /// Only when iOS will ask more than once.
    static func asksMoreThanOnce(_ summary: DeleteSummary) -> Bool { summary.requestCount > 1 }
}

/// Confirmation 1: the in-app sheet. Moving only starts from its red button; iOS's own alert is confirmation 2.
struct ConfirmSheet: View {
    let plan: DeleteFlow.Plan
    let onMove: () -> Void
    let onCancel: () -> Void

    var body: some View {
        let summary = plan.summary
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Move \(summary.total.count) items (\(ByteFormat.string(summary.total.bytes))) to Recently Deleted?")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(AXID.confirmTitle)
                Text(ConfirmText.breakdown(summary))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(AXID.confirmBreakdown)
                if plan.isRetry {
                    Text("Make Room will send them in smaller groups this time.").font(.body)
                }
                Text("They stay recoverable in Photos for 30 days. Your iCloud space comes back when Recently Deleted is emptied (items others added: when they empty it, or after 30 days).")
                    .font(.body)
                if ConfirmText.asksMoreThanOnce(summary) {
                    Text("iOS will ask you \(summary.requestCount) times. Tap Delete each time to move everything.")
                        .font(.body.weight(.semibold))
                        .accessibilityIdentifier(AXID.confirmAsks)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        .presentationDetents([.medium, .large])
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.confirmSheet)
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            Button(action: onMove) {
                Text("Move to Recently Deleted").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .accessibilityIdentifier(AXID.confirmMove)
            Button(action: onCancel) {
                Text("Cancel").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier(AXID.confirmCancel)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(.bar)
    }
}
