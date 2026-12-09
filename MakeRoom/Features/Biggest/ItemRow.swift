import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// One item: picture, size, what it is, when, and a labelled Delete button.
struct ItemRow: View {
    let item: LibraryItem
    let contributorsKnown: Bool
    let tracker: ScrollTracker
    /// Opens Preview on this item.
    var onOpen: () -> Void = {}

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    private var onList: Bool {
        if case .onList? = model.decisions.decision(for: item.id) { true } else { false }
    }

    var body: some View {
        #if DEBUG && targetEnvironment(simulator)
        let _ = RowBuildCounter.note(item.id)
        #endif
        let onList = onList
        layout(onList: onList)
            .padding(.vertical, 4)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(onList ? Color.red.opacity(0.08) : Color.clear)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button { model.toggleOnList(item.id) } label: {
                    if onList {
                        Label("Take off list", systemImage: "arrow.uturn.backward")
                    } else {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .tint(onList ? .gray : .red)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button { model.keep([item.id], undoable: true) } label: {
                    Label("Keep", systemImage: "checkmark.circle")
                }
                .tint(.blue)
            }
            .onAppear {
                tracker.appeared(item.id)
                markLaunchStep("rowShown")
            }
            .onDisappear { tracker.disappeared(item.id) }
    }

    /// One view whatever the text size: an `if` at the top of a row made List build every row in the list to count
    /// them (Ruling 75), so the choice sits inside a container.
    private func layout(onList: Bool) -> some View {
        VStack(spacing: 0) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) { opening(Thumbnail(item: item)); opening(info(onList: onList)) }
                    deleteButton(onList: onList).frame(maxWidth: .infinity)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    opening(Thumbnail(item: item))
                    opening(info(onList: onList))
                    deleteButton(onList: onList)
                }
            }
        }
    }

    /// A tap on the picture or the words looks closer. The Delete button keeps its own tap.
    private func opening<Content: View>(_ content: Content) -> some View {
        content.contentShape(Rectangle()).onTapGesture(perform: onOpen)
    }

    private func info(onList: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(RowText.size(item)).font(.body.bold())
            Text(RowText.description(item)).font(.subheadline)
            Text(RowText.dateLine(item, contributorsKnown: contributorsKnown))
                .font(.subheadline).foregroundStyle(.secondary)
            badges
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RowText.spoken(item, contributorsKnown: contributorsKnown))
        .accessibilityIdentifier(AXID.rowInfo)
        .accessibilityAction(named: onList ? Text("Take off list") : Text("Delete")) { model.toggleOnList(item.id) }
        .accessibilityAction(named: Text("Keep")) { model.keep([item.id], undoable: true) }
        .accessibilityAction(named: Text("Look closer"), onOpen)
    }

    @ViewBuilder private var badges: some View {
        let list = RowText.badges(item)
        if !list.isEmpty {
            HStack(spacing: 8) {
                ForEach(list) { badge in
                    Image(systemName: badge.symbol).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func deleteButton(onList: Bool) -> some View {
        Button { model.toggleOnList(item.id) } label: {
            Group {
                if onList {
                    Label("On list", systemImage: "checkmark")
                } else {
                    Label("Delete", systemImage: "trash")
                }
            }
            .labelStyle(.titleAndIcon)
            .font(.subheadline.weight(.bold))
            .frame(minWidth: 92, minHeight: 44)
        }
        .buttonStyle(RowButtonStyle(isOn: onList))
        .accessibilityHint(onList ? Text("Takes it off your delete list") : Text("Adds it to your delete list. Nothing is deleted yet."))
        .accessibilityAddTraits(onList ? .isSelected : [])
        .accessibilityIdentifier(AXID.rowDelete)
    }
}

/// Calm grey until it is on the list, then red. The words change too, so colour is never the only clue.
private struct RowButtonStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .background(isOn ? Color(red: 0.84, green: 0, blue: 0.08) : Color(.secondarySystemFill),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isOn ? Color.clear : Color(.separator), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}
