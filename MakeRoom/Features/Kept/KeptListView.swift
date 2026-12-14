import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// Everything the person kept, newest decision first. Tapping one takes it off the kept list, with Undo.
struct KeptListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let kept = keptItems
        Group {
            if kept.isEmpty {
                Text("You haven't kept anything yet.")
                    .font(.title3).multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier(AXID.keptEmpty)
            } else {
                List(kept) { item in
                    Button { app.takeOffKept([item.id]) } label: { row(item) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Take off kept list: \(RowText.spoken(item, contributorsKnown: app.contributorsKnown))")
                        .accessibilityIdentifier(AXID.keptRow)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Things you kept")
        .navigationBarTitleDisplayMode(.inline)
        .background(ScreenMarker(id: AXID.keptList))
    }

    private var keptItems: [LibraryItem] {
        app.decisions.keptIDsNewestFirst.compactMap { app.item(id: $0) }
    }

    private func row(_ item: LibraryItem) -> some View {
        Group {
            // At the accessibility sizes "Take off" goes under the words: beside them, an iPhone SE at the largest size
            // broke the size and the date one word to a line ("3.1 / MB").
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 12) { Thumbnail(item: item); words(item) }
                    takeOff
                }
            } else {
                HStack(spacing: 12) { Thumbnail(item: item); words(item); takeOff }
            }
        }
        .contentShape(Rectangle())
    }

    private func words(_ item: LibraryItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(RowText.size(item)).font(.body.bold())
            Text(RowText.description(item)).font(.subheadline)
            Text(RowText.dateLine(item, contributorsKnown: app.contributorsKnown))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var takeOff: some View {
        Text("Take off").font(.subheadline.weight(.semibold)).foregroundStyle(.tint).frame(minHeight: 44)
    }
}
