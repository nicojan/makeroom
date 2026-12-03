import MakeRoomCore
import SwiftUI

/// The big number, the optional plan size, and the video/photo bar with a text legend.
struct HeadlineCard: View {
    let summary: LibrarySummary
    let recentlyDeleted: Tally
    let wording: HeadlineWording
    let plan: Int64?
    let isEmpty: Bool
    /// True during the first full scan: the total is partial, and the scan hands over the biggest items (mostly
    /// videos) first, so the split would read as "Photos 0 KB" (Ruling 61).
    let counting: Bool
    let onPlanChange: (Int64?) -> Void

    var body: some View {
        let total = HomeTotals.total(counted: summary.counted, recentlyDeleted: recentlyDeleted)
        let size = ByteFormat.string(total.bytes)
        VStack(alignment: .leading, spacing: 8) {
            if isEmpty {
                Text("No photos or videos yet.").font(.title3.weight(.semibold))
            } else {
                headline(size)
                if recentlyDeleted.count > 0 {
                    Text("Includes up to \(ByteFormat.string(recentlyDeleted.bytes)) in Recently Deleted")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if wording.showsPlan { planSection(total.bytes) }
                if counting {
                    // The hidden bar keeps the card's height, so nothing below it moves when the scan ends.
                    SplitBar(videos: summary.videos.bytes, photos: summary.photos.bytes)
                        .hidden()
                        .accessibilityHidden(true)
                        .overlay(alignment: .topLeading) {
                            Text("Still counting, so this number will grow.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier(AXID.homeCounting)
                        }
                } else {
                    SplitBar(videos: summary.videos.bytes, photos: summary.photos.bytes)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func headline(_ size: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(wording.text).font(.headline)
            Text(size).font(.largeTitle.bold())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(wording.text), \(size)")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier(AXID.homeHeadline)
    }

    @ViewBuilder private func planSection(_ bytes: Int64) -> some View {
        PlanSizeMenu(plan: plan, onChange: onPlanChange)
        if let status = PlanStatus.make(planBytes: plan, countedBytes: bytes) {
            Text(status.text)
                .font(.title3.weight(.semibold))
                .accessibilityIdentifier(AXID.homePlanStatus)
            Text("Photos only. Other iCloud data also counts.").font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// Videos and photos as a bar, always with the words and sizes beside it so colour is never the only clue.
private struct SplitBar: View {
    let videos: Int64
    let photos: Int64

    var body: some View {
        let total = max(videos + photos, 1)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    Rectangle().fill(Color.blue).frame(width: proxy.size.width * CGFloat(videos) / CGFloat(total))
                    Rectangle().fill(Color.orange)
                }
                .clipShape(Capsule())
            }
            .frame(height: 12)
            .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { videoKey; photoKey }
                VStack(alignment: .leading, spacing: 4) { videoKey; photoKey }
            }
        }
    }

    private var videoKey: some View { key(.blue, "Videos \(ByteFormat.string(videos))") }
    private var photoKey: some View { key(.orange, "Photos \(ByteFormat.string(photos))") }

    private func key(_ color: Color, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10).accessibilityHidden(true)
            Text(text).font(.subheadline)
        }
    }
}

extension View {
    func cardBackground() -> some View {
        padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}
