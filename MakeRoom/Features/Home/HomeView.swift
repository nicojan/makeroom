import MakeRoomCore
import SwiftUI

/// Home: how much space the photo library uses, where it goes, and the quickest ways to get some back.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var putOffRoleQuestion = false
    @State private var showingSettings = false
    private let wording = HeadlineWording(cloudPhotos: HiddenPhotoKit.isCloudPhotosEnabled())

    var body: some View {
        let summary = model.summary
        let wins = BiggestWins.rows(
            items: model.items, decisions: model.decisions, role: model.settings.role,
            shortcuts: model.settings.savedShortcuts, now: .now, calendar: .current)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let top = StartHere.topWin(wins) { startCard(top) }
                    HeadlineCard(summary: summary, wording: wording, plan: model.settings.planBytes) { plan in
                        model.update { var copy = $0; copy.planBytes = plan; return copy }
                    }
                    LibraryRows(
                        summary: summary, role: model.settings.role, contributorsKnown: model.contributorsKnown,
                        askRole: RoleQuestionPolicy.shouldAsk(
                            hasSharedLibrary: summary.hasSharedLibrary, role: model.settings.role,
                            putOffThisLaunch: putOffRoleQuestion),
                        onRole: { role in model.update { var copy = $0; copy.role = role; return copy } },
                        onNotSure: { putOffRoleQuestion = true })
                    let moved = model.log.tally(role: model.settings.role)
                    if moved.count > 0 { RecentlyDeletedRow(tally: moved) }
                    if !wins.isEmpty {
                        WinsSection(rows: wins, onShow: model.showBiggest, onOneByOne: model.startDeck)
                    }
                    Text("Nothing gets deleted until you check your delete list and say yes. Even then, you can get things back from Recently Deleted for 30 days.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: {
                        Image(systemName: "gearshape").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier(AXID.homeSettings)
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsPlaceholder() }
            .accessibilityIdentifier(AXID.screenHome)
        }
        .shellChrome()
    }

    private func startCard(_ top: WinRow) -> some View {
        StartHereCard(row: top) {
            switch top.action {
            case .show(let query): model.showBiggest(query)
            case .oneByOne(let kind): model.startDeck(kind)
            }
        }
    }
}

/// Stands in for Settings until its task lands.
private struct SettingsPlaceholder: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Color.clear
                .navigationTitle("Settings")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Close") { dismiss() }.frame(minWidth: 44, minHeight: 44)
                    }
                }
        }
    }
}
