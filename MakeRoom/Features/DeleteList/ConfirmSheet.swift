import MakeRoomCore
import SwiftUI

/// The words under the confirmation title, from what the plan holds.
enum ConfirmText {
    /// "52 videos · 9 photos · 3 favourites · 5 from others in the Shared Library". Only parts with something in them.
    static func breakdown(_ summary: DeleteSummary, contributorsKnown: Bool = true) -> String {
        var parts: [String] = []
        if summary.videos > 0 { parts.append(String(localized: "\(summary.videos) videos")) }
        if summary.photos > 0 { parts.append(String(localized: "\(summary.photos) photos")) }
        if summary.favourites > 0 { parts.append(String(localized: "\(summary.favourites) favourites")) }
        if summary.fromOthers > 0 {
            parts.append(contributorsKnown
                ? String(localized: "\(summary.fromOthers) from others in the Shared Library")
                : String(localized: "\(summary.fromOthers) in the Shared Library"))
        }
        return parts.joined(separator: " · ")
    }

    /// The title for these totals. `unknown` is how many listed items have no known size; when none of them has one,
    /// no size is stated at all rather than a made-up zero.
    static func title(count: Int, bytes: Int64, unknown: Int) -> String {
        if unknown > 0 && unknown >= count { return String(localized: "Move \(count) items to Recently Deleted?") }
        return String(localized: "Move \(count) items (\(ByteFormat.string(bytes))) to Recently Deleted?")
    }

    /// A second line about sizes that are not known, or nil when every size is.
    static func unknownLine(count: Int, unknown: Int) -> String? {
        guard unknown > 0 else { return nil }
        if unknown >= count { return String(localized: "Size unknown for \(unknown) items.") }
        return String(localized: "Size unknown for \(unknown) items. They are not counted in the size above.")
    }

    /// What happens to the items afterwards: two whole sentences.
    static var body: String {
        String(localized: "You can get them back in Photos for 30 days. Your iCloud space comes back when Recently Deleted is emptied.")
    }

    /// A third whole sentence, only when the list holds Shared Library items someone else may have added.
    static func othersLine(known: Bool) -> String {
        known
            ? String(localized: "Items other people added stay in their Recently Deleted until they empty it, or for 30 days.")
            : String(localized: "If someone else added any of the Shared Library items, those stay in their Recently Deleted until they empty it, or for 30 days.")
    }

    /// Only when the list holds bursts: how many items iOS will ask about, which is more than the items listed.
    /// `iosItemCount` is the number of ids sent (every burst frame, videos included), or nil when no item is a burst.
    static func burstLine(iosItemCount: Int?) -> String? {
        guard let iosItemCount else { return nil }
        return String(localized: "This includes bursts, so iOS will ask about \(iosItemCount) items.")
    }

    /// Only when iOS will ask more than once.
    static func asksMoreThanOnce(_ summary: DeleteSummary) -> Bool { summary.requestCount > 1 }
}

/// Confirmation 1: the in-app sheet. Moving only starts from its red button; iOS's own alert is confirmation 2.
struct ConfirmSheet: View {
    let plan: DeleteFlow.Plan
    var contributorsKnown = true
    let onMove: () -> Void
    let onCancel: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Opens at half height, and grows to full height by itself when the words do not fit there: on an iPhone SE the
    /// half-height sheet cut the Recently Deleted sentence off behind the buttons (Ruling 64).
    @State private var detent = PresentationDetent.medium

    var body: some View {
        let summary = plan.summary
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(ConfirmText.title(count: summary.total.count, bytes: summary.total.bytes, unknown: plan.unknownSizes))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(AXID.confirmTitle)
                Text(ConfirmText.breakdown(summary, contributorsKnown: contributorsKnown))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(AXID.confirmBreakdown)
                if let line = ConfirmText.unknownLine(count: summary.total.count, unknown: plan.unknownSizes) {
                    Text(line).font(.body)
                }
                if plan.isRetry {
                    Text("Make Room will send them in smaller groups this time.").font(.body)
                }
                Text(ConfirmText.body).font(.body).accessibilityIdentifier(AXID.confirmBody)
                if summary.fromOthers > 0 { Text(ConfirmText.othersLine(known: contributorsKnown)).font(.body) }
                if let line = ConfirmText.burstLine(iosItemCount: plan.iosItemCount) {
                    Text(line).font(.body).accessibilityIdentifier(AXID.confirmBursts)
                }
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
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
                > geometry.containerSize.height + 0.5
        } action: { _, overflows in
            if overflows && detent != .large { detent = .large }
        }
        .presentationDetents(
            typeSize.isAccessibilitySize ? [.large] : [.medium, .large],
            selection: Binding(get: { typeSize.isAccessibilitySize ? .large : detent }, set: { detent = $0 }))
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
