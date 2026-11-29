import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// One item on the delete list: picture, size, what it is, and a labelled Keep it button.
struct DeleteListRow: View {
    let item: LibraryItem
    let contributorsKnown: Bool
    let onOpen: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        layout
            .padding(.vertical, 4)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AXID.deleteListRow)
    }

    @ViewBuilder private var layout: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) { opening(Thumbnail(item: item)); opening(info) }
                keepButton.frame(maxWidth: .infinity)
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                opening(Thumbnail(item: item))
                opening(info)
                keepButton
            }
        }
    }

    private func opening<Content: View>(_ content: Content) -> some View {
        content.contentShape(Rectangle()).onTapGesture(perform: onOpen)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(RowText.size(item)).font(.body.bold())
            Text(RowText.description(item)).font(.subheadline)
            Text(RowText.dateLine(item, contributorsKnown: contributorsKnown))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RowText.spoken(item, contributorsKnown: contributorsKnown))
        .accessibilityAction(named: Text("Look closer"), onOpen)
    }

    private var keepButton: some View {
        Button { model.takeOff([item.id], undoable: true) } label: {
            Text("Keep it").font(.subheadline.weight(.bold)).frame(minWidth: 92, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(Text("Keep it, \(RowText.size(item))"))
        .accessibilityHint(Text("Takes it off your delete list"))
        .accessibilityIdentifier(AXID.deleteListKeepIt)
    }
}
