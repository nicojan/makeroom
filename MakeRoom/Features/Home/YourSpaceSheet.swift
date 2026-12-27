import MakeRoomCore
import SwiftUI

/// Your space, from Menu on the deck: how much space the photo library uses and where it goes, what Make Room moved to
/// Recently Deleted, then the things kept and Settings. Its own navigation stack, so the kept list opens inside it.
struct YourSpaceSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var putOffRoleQuestion = false
    @State private var showingSettings = false
    /// Opened during the first scan, for as long as it is open: the libraries' card can come at any moment then, so it
    /// goes under the rows and never pushes them from under a finger. Otherwise it sits over them, where the delete bar
    /// does not cover the Shared Library question's answers.
    @State private var openedDuringFirstScan: Bool?
    private let wording = HeadlineWording(cloudPhotos: CloudPhotos.current())

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    total
                    if !librariesBelow { libraries }
                    rows
                    if librariesBelow { libraries }
                    Text("Nothing gets deleted until you check your delete list and say yes. Even then, you can get things back from Recently Deleted for 30 days.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Your space")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: KeptRoute.self) { _ in KeptListView() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text("Close").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityIdentifier(AXID.yourSpaceClose)
                }
            }
            .background(ScreenMarker(id: AXID.yourSpaceSheet))
        }
        .shellChrome()
        // A sheet of its own over the deck: the delete bar and the toast as on any list screen, and no
        // tab bar under them.
        .environment(\.showsDeleteBar, true)
        .environment(\.showsToast, true)
        .environment(\.shellAboveTabBar, false)
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .onAppear { if openedDuringFirstScan == nil { openedDuringFirstScan = !model.hasFullItemSet } }
    }

    private var librariesBelow: Bool { openedDuringFirstScan ?? !model.hasFullItemSet }

    @ViewBuilder private var total: some View {
        let summary = model.summary
        let moved = model.recentlyDeleted
        HeadlineCard(
            summary: summary, recentlyDeleted: moved, wording: wording, plan: model.settings.planBytes,
            isEmpty: model.libraryIsEmpty && moved.count == 0, counting: !model.hasFullItemSet
        ) { plan in
            model.update { var copy = $0; copy.planBytes = plan; return copy }
        }
        if moved.count > 0 {
            RecentlyDeletedRow(tally: moved, waiting: model.recentlyDeletedWaiting) {
                await model.recentlyDeletedWasEmptied()
            }
        }
    }

    private var libraries: some View {
        let summary = model.summary
        return LibraryRows(
            summary: summary, role: model.settings.role, contributorsKnown: model.contributorsKnown,
            askRole: RoleQuestionPolicy.shouldAsk(
                hasSharedLibrary: summary.hasSharedLibrary, role: model.settings.role,
                putOffThisLaunch: putOffRoleQuestion),
            onRole: { role in model.update { var copy = $0; copy.role = role; return copy } },
            onNotSure: { putOffRoleQuestion = true })
    }

    /// Things you kept (opens inside this sheet) and Settings (its own sheet, with its own Close). Neither acts on a
    /// scroll that starts on it (an iOS 18 sheet bug: `cancelsWhenScrolled()`), nor do
    /// the role question's answers and the Recently Deleted row's buttons.
    private var rows: some View {
        VStack(spacing: 0) {
            NavigationLink(value: KeptRoute()) {
                rowLabel("Things you kept", systemImage: "checkmark.circle", detail: model.decisions.keptIDsNewestFirst.count.formatted())
            }
            .buttonStyle(.plain)
            .cancelsWhenScrolled()
            .accessibilityIdentifier(AXID.yourSpaceKept)
            Divider().padding(.leading, 52)
            Button { showingSettings = true } label: {
                rowLabel("Settings", systemImage: "gearshape", detail: nil)
            }
            .buttonStyle(.plain)
            .cancelsWhenScrolled()
            .accessibilityIdentifier(AXID.yourSpaceSettings)
        }
        .padding(.vertical, 4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func rowLabel(_ title: LocalizedStringKey, systemImage: String, detail: String?) -> some View {
        HStack(spacing: 12) {
            // Stops growing at the largest standard size: in its 28 pt column, the gear at the largest accessibility
            // size ran into "Settings" and out to the row's edge. Decorative; the words say what the row is.
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.tint)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(title).font(.body).frame(maxWidth: .infinity, alignment: .leading)
            if let detail { Text(detail).font(.body).foregroundStyle(.secondary) }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// Opens the kept list inside a sheet's navigation stack.
struct KeptRoute: Hashable {}
