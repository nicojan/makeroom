import MakeRoomCore
import SwiftUI

/// Home: how much space the photo library uses, where it goes, and the quickest ways to get some back.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var putOffRoleQuestion = false
    @State private var showingSettings = false
    private let wording = HeadlineWording(cloudPhotos: CloudPhotos.current())

    var body: some View {
        let summary = model.summary
        let wins = model.wins
        let moved = model.recentlyDeleted
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let top = StartHere.topWin(wins) { startCard(top) }
                    HeadlineCard(
                        summary: summary, recentlyDeleted: moved, wording: wording, plan: model.settings.planBytes,
                        isEmpty: model.items.isEmpty && moved.count == 0 && !model.scan.running
                    ) { plan in
                        model.update { var copy = $0; copy.planBytes = plan; return copy }
                    }
                    LibraryRows(
                        summary: summary, role: model.settings.role, contributorsKnown: model.contributorsKnown,
                        askRole: RoleQuestionPolicy.shouldAsk(
                            hasSharedLibrary: summary.hasSharedLibrary, role: model.settings.role,
                            putOffThisLaunch: putOffRoleQuestion),
                        onRole: { role in model.update { var copy = $0; copy.role = role; return copy } },
                        onNotSure: { putOffRoleQuestion = true })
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
                        Label("Settings", systemImage: "gearshape")
                            .labelStyle(.titleAndIcon)
                            .frame(minHeight: 44)
                    }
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
