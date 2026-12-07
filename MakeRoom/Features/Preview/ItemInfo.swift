import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// The facts about one item, in plain words. There is no place or location: finding a place name would send the
/// coordinates off the iPhone.
struct ItemInfo: View {
    let item: LibraryItem
    let contributorsKnown: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var albums: Int?

    var body: some View {
        NavigationStack {
            List {
                row("Size", RowText.size(item))
                if item.sizeKnown, item.allResourcesBytes != item.primaryBytes, item.hasEdits {
                    row("Size with edits", ByteFormat.string(item.allResourcesBytes))
                }
                row("Date", dateText)
                if let length = RowText.length(item) { row("Length", length) }
                if item.pixelWidth > 0, item.pixelHeight > 0 {
                    row("Picture size", String(localized: "\(item.pixelWidth) × \(item.pixelHeight)"))
                }
                row("Library", libraryText)
                if let added = addedBy { row("Added by", added) }
                if item.isFavorite { row("Favourite", String(localized: "Yes")) }
                if let albums { row("Albums", albumText(albums)) }
                if let local = item.isLocal {
                    row("Where it is", local ? String(localized: "On this iPhone") : String(localized: "Not on this iPhone"))
                }
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .accessibilityIdentifier(AXID.previewInfo)
        .task(id: item.id) { albums = await AssetResolver.shared.albumCount(for: item.id) }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        LabeledContent {
            // The fact is what a person came for, so it reads in full colour; the name of the row is the quieter part.
            // At the accessibility sizes the value goes under its name, so a long one (a date) lines up on the left.
            Text(value).font(.body).foregroundStyle(.primary)
                .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
        } label: {
            Text(title).font(.body).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var dateText: String {
        item.created?.formatted(date: .long, time: .shortened) ?? String(localized: "No date")
    }

    private var libraryText: String {
        switch item.scope {
        case .personal, .unknown: String(localized: "Your own photos")
        case .sharedMine, .sharedOthers: String(localized: "Shared Library")
        }
    }

    /// Only said when the app can tell, and only for the Shared Library.
    private var addedBy: String? {
        guard contributorsKnown else { return nil }
        switch item.scope {
        case .sharedMine: return String(localized: "You")
        case .sharedOthers: return String(localized: "Someone else")
        case .personal, .unknown: return nil
        }
    }

    private func albumText(_ count: Int) -> String {
        count == 0 ? String(localized: "Not in any album") : String(localized: "In \(count) albums")
    }
}
