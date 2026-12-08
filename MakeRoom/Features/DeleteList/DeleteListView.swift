import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// Your delete list: the only screen that deletes anything. Presented as a sheet from the delete bar, from a deck's
/// summary and from nowhere else.
struct DeleteListView: View {
    @Environment(AppModel.self) private var app
    @State private var flow: DeleteFlow?

    var body: some View {
        Group {
            if let flow { DeleteListScreen(flow: flow) } else { Color.clear }
        }
        .background(ScreenMarker(id: AXID.deleteCheck))
        .task { if flow == nil { flow = DeleteFlow(app: app) } }
    }
}

/// The header line of the delete list, from the items actually on it.
enum DeleteListHeader {
    static func unknownSizes(in listed: [LibraryItem]) -> Int { listed.filter { !$0.sizeKnown }.count }

    static func text(listed: [LibraryItem], tally: Tally) -> String {
        MatchLine.text(count: tally.count, bytes: tally.bytes, unknownSize: unknownSizes(in: listed))
    }
}

private struct DeleteListScreen: View {
    let flow: DeleteFlow
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var filter: CalloutKind?
    @State private var preview: PreviewRequest?

    /// Only the wait for iOS's own alert holds the person here. Checking only reads, and a stalled move can be left.
    private var busy: Bool { flow.phase == .moving }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Your delete list")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !isDone {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Close") { dismiss() }
                                .frame(minWidth: 44, minHeight: 44)
                                .disabled(busy)
                                .accessibilityIdentifier(AXID.deleteCheckClose)
                        }
                    }
                }
        }
        .interactiveDismissDisabled(busy)
        .sheet(isPresented: confirmationShown) {
            if case .confirming(let plan) = flow.phase {
                ConfirmSheet(plan: plan, contributorsKnown: app.contributorsKnown, onMove: { Task { await flow.confirmMove() } }, onCancel: flow.cancelConfirmation)
            }
        }
        .fullScreenCover(item: $preview) { request in
            PreviewPager(request: request) { preview = nil }
                .environment(\.showsDeleteBar, false)
        }
        .task(id: app.decisionsVersion) { await flow.loadAlbumCounts(for: app.deleteList.map(\.id)) }
    }

    private var isDone: Bool {
        if case .done = flow.phase { true } else { false }
    }

    /// The sheet is shown exactly while the flow is asking. Any other way of closing it is a cancel.
    private var confirmationShown: Binding<Bool> {
        Binding(
            get: { if case .confirming = flow.phase { true } else { false } },
            set: { if !$0 { flow.cancelConfirmation() } })
    }

    @ViewBuilder private var content: some View {
        switch flow.phase {
        case .list, .confirming:
            ListContent(flow: flow, filter: $filter, onOpen: { preview = $0 })
        case .checking:
            DeleteProgressPanel(title: "Checking your list…", identifier: AXID.deleteListChecking)
        case .moving:
            DeleteProgressPanel(
                title: "Moving to Recently Deleted…",
                detail: "iOS will ask you to confirm. Nothing moves until you say yes there.",
                identifier: AXID.deleteListMoving)
        case .stalled:
            DeleteProgressPanel(
                title: "iOS has not answered yet",
                detail: "You can close this screen. If nothing changes, close Make Room and open it again.",
                identifier: AXID.deleteListStalled, showsSpinner: false)
        case .failed(let failure):
            DeleteFailedView(
                failure: failure, onSmallerGroups: { Task { await flow.retrySmaller() } }, onBack: flow.backToList)
        case .done(let done):
            DoneView(done: done, contributorsKnown: app.contributorsKnown) { dismiss() }
        }
    }
}

/// The list itself: header, callouts, one row per item, and the buttons at the bottom.
private struct ListContent: View {
    let flow: DeleteFlow
    @Binding var filter: CalloutKind?
    let onOpen: (PreviewRequest) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let listed = app.deleteList
        let tally = app.deleteListTally
        let rules = CalloutFilter(
            albumCounts: flow.albumCounts, decisions: app.decisions, now: Date(), calendar: .current)
        let callouts = rules.callouts(for: listed)
        let active = callouts.contains { $0.kind == filter } ? filter : nil
        let shown = rules.items(listed, matching: active)
        // Below the list, not over it in a bottom inset: in a sheet on iOS 18 an inset's backing stops at the home
        // indicator whatever it ignores, and the list ran on under it, so a line showed sharp below the buttons at the
        // largest text sizes (Ruling 72). Here the list ends where the buttons start.
        VStack(spacing: 0) {
            Group {
                if listed.isEmpty {
                    Text("Your delete list is empty. Tap Delete on anything in Biggest or One by one and it will show up here.")
                        .font(.title3).multilineTextAlignment(.center)
                        .padding(24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier(AXID.deleteListEmpty)
                } else {
                    List {
                        Section {
                            top(header: DeleteListHeader.text(listed: listed, tally: tally), callouts: callouts,
                                active: active, listedCount: listed.count)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                        Section {
                            ForEach(shown) { item in
                                DeleteListRow(item: item, contributorsKnown: app.contributorsKnown) {
                                    onOpen(request(shown, startID: item.id))
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .undoToastInset()
            if !listed.isEmpty { DeleteListButtons(flow: flow) }
        }
    }

    private func top(header: String, callouts: [Callout], active: CalloutKind?, listedCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(header)
                .font(.title3.bold())
                .accessibilityIdentifier(AXID.deleteListHeader)
            ForEach(callouts) { callout in
                CalloutButton(callout: callout, contributorsKnown: app.contributorsKnown, isOn: callout.kind == active) {
                    filter = callout.kind == active ? nil : callout.kind
                }
            }
            if active != nil {
                Text("Delete still moves all \(listedCount) items on your list, not just these.").font(.body)
                Button { filter = nil } label: {
                    Text("Show the whole list").font(.body.weight(.semibold)).frame(minHeight: 44)
                }
                .accessibilityIdentifier(AXID.deleteListShowAll)
            }
        }
    }

    private func request(_ items: [LibraryItem], startID: String) -> PreviewRequest {
        PreviewRequest(
            items: items,
            indexByID: Dictionary(items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first }),
            startID: startID)
    }
}

/// "Delete N items" and "Take all off the list", at the bottom of the delete list.
private struct DeleteListButtons: View {
    let flow: DeleteFlow
    @Environment(AppModel.self) private var app

    var body: some View {
        let count = app.deleteListTally.count
        return VStack(spacing: 8) {
            Button { Task { await flow.begin() } } label: {
                // Wraps instead of cutting the count ("Delete 2 ite…" at the largest text size, Ruling 64).
                Text("Delete \(count) items").font(.title3.bold())
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .accessibilityIdentifier(AXID.deleteListDelete)
            Button { app.clearDeleteList() } label: {
                // Wraps too: on an iPhone SE at the largest text size it read 「全部移出…」 (Ruling 72).
                Text("Take all off the list").font(.body.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier(AXID.deleteListTakeAll)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background { Rectangle().fill(.bar).ignoresSafeArea(edges: .bottom) }
    }
}
