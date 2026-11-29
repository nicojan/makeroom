import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// Everything the person kept, newest decision first. Tapping one takes it off the kept list, with Undo.
struct KeptListView: View {
    @Environment(AppModel.self) private var app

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
        HStack(spacing: 12) {
            Thumbnail(item: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(RowText.size(item)).font(.body.bold())
                Text(RowText.description(item)).font(.subheadline)
                Text(RowText.dateLine(item, contributorsKnown: app.contributorsKnown))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("Take off").font(.subheadline.weight(.semibold)).foregroundStyle(.tint).frame(minHeight: 44)
        }
        .contentShape(Rectangle())
    }
}
