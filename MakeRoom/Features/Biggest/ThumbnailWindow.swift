import SwiftUI

/// Keeps the pictures around the visible rows preloaded in the caching image manager, and nothing else. It reads
/// the scroll tracker in its own tiny view, so scrolling redraws this and never the row list.
struct ThumbnailWindow: View {
    let snapshot: BiggestSnapshot
    let tracker: ScrollTracker

    @Environment(\.displayScale) private var displayScale

    private static let bucket = 8
    private static let behind = 6
    private static let ahead = 28

    private struct Key: Hashable {
        let bucket: Int
        let snapshot: ObjectIdentifier
    }

    var body: some View {
        let top = tracker.top(in: snapshot.indexByID) ?? 0
        Color.clear
            .frame(width: 0, height: 0)
            .task(id: Key(bucket: top / Self.bucket, snapshot: ObjectIdentifier(snapshot))) {
                let items = snapshot.result.items
                let start = max(0, (top / Self.bucket) * Self.bucket - Self.behind)
                let end = min(items.count, start + Self.behind + Self.ahead)
                guard start < end else { return }
                await MediaLoader.shared.setCachedWindow(
                    .biggest, ids: items[start..<end].map(\.id), pixels: Thumbnail.side * displayScale, mode: .aspectFill)
            }
            .onDisappear { Task { await MediaLoader.shared.clearCachedWindow(.biggest) } }
            .accessibilityHidden(true)
    }
}
