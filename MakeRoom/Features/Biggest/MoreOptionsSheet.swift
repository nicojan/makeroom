import MakeRoomCore
import SwiftUI

/// Everything that is not on the main screen: whose photos, order, grouping, every filter, and the handy extras.
struct MoreOptionsSheet: View {
    @Binding var query: ItemQuery
    /// How many items the list shows now, or nil while it is still catching up with the latest choice.
    let shownCount: Int?
    let hasSharedLibrary: Bool
    let contributorsKnown: Bool
    let onAddAll: () -> Void
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingYears = false
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                if hasSharedLibrary { librarySection }
                Section("Order") { picker("Order", $query.sort, SortChoice.all, SortChoice.label) }
                Section("Group by year or month") { picker("Group", $query.grouping, GroupChoice.all, GroupChoice.label) }
                filtersSection
                extrasSection
            }
            .navigationTitle("More options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { query = FilterChips.resettingChoices(query) }.frame(minWidth: 44, minHeight: 44)
                }
            }
            .safeAreaInset(edge: .bottom) { showButton }
            .sheet(isPresented: $showingYears) {
                YearRangeSheet(current: query.date) { query.date = $0 }
            }
            .alert("Name this list", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Save") { onSave(name.trimmingCharacters(in: .whitespacesAndNewlines)) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It will show up on Home.")
            }
        }
        .presentationDetents([.large])
        .accessibilityIdentifier(AXID.biggestMoreSheet)
    }

    // MARK: Sections

    private var librarySection: some View {
        Section("Whose photos") { picker("Whose photos", $query.library, LibraryChoice.all, LibraryChoice.label) }
    }

    private var filtersSection: some View {
        Section("Filters") {
            LabeledContent("Date taken") { DateMenu(date: $query.date, identifier: "biggest.more.date", plain: true) { showingYears = true } }
            picker("Type", $query.show, ShowChoice.all, ShowChoice.label)
            picker("Size", $query.minBytes, SizeChoice.options, SizeChoice.label)
            picker("Video length", $query.minDuration, LengthChoice.options, LengthChoice.label)
            if hasSharedLibrary && contributorsKnown {
                picker("In the Shared Library, added by", $query.addedBy, AddedByChoice.all, AddedByChoice.label)
            }
            picker("Favourites", $query.favourites, FavouriteChoice.all, FavouriteChoice.label)
            picker("Where it is stored", $query.stored, StoredChoice.all, StoredChoice.label)
            picker("Things I chose to keep", $query.status, StatusChoice.all, StatusChoice.label)
        }
    }

    private var extrasSection: some View {
        Section {
            Button(action: onAddAll) {
                Group {
                    if let shownCount { Text("Add all \(shownCount) items to the delete list") } else { Text("Add all to the delete list") }
                }
                .frame(minHeight: 44, alignment: .leading)
            }
            .disabled((shownCount ?? 0) == 0)
            .accessibilityIdentifier(AXID.biggestAddAll)
            // Shown only when it can be used: greyed out it read as faint and broken (Ruling 64). The footer says how
            // to get it.
            if ShortcutNaming.canSave(query) {
                Button {
                    name = ShortcutNaming.suggestedName(for: query)
                    naming = true
                } label: {
                    Text("Save these choices to Home").frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier(AXID.biggestSave)
            }
        } header: {
            Text("Handy extras")
        } footer: {
            if !ShortcutNaming.canSave(query) { Text("Pick a filter or an order first, then you can save these choices to Home.") }
        }
    }

    private var showButton: some View {
        Button { dismiss() } label: {
            Group {
                if let shownCount { Text("Show \(shownCount) items") } else { Text("Show items") }
            }
            .font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityIdentifier(AXID.biggestShowResults)
    }

    private func picker<V: Hashable>(
        _ title: LocalizedStringKey, _ selection: Binding<V>, _ options: [V], _ label: @escaping (V) -> String
    ) -> some View {
        let picker = Picker(title, selection: selection) {
            ForEach(options, id: \.self) { Text(label($0)).tag($0) }
        }
        // At the accessibility sizes a menu cut its choice short ("Bigg…t first" on an iPhone SE); a list of choices
        // on its own page has room for every word (Ruling 65).
        return Group {
            if typeSize.isAccessibilitySize { picker.pickerStyle(.navigationLink) } else { picker }
        }
        .frame(minHeight: 44)
    }
}
