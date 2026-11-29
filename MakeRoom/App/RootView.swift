import MakeRoomCore
import SwiftUI

/// The three-tab shell. Photos access comes first; the screens inside the tabs arrive in later tasks.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch model.access {
            case .full: tabs
            case .notDetermined: WelcomeView()
            case .limited, .denied, .restricted: AccessHelpView(access: model.access)
            }
        }
        .task { await model.start() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.appDidBecomeActive()
            case .background: model.appDidEnterBackground()
            default: break
            }
        }
    }

    private var tabs: some View {
        @Bindable var model = model
        return TabView(selection: $model.selectedTab) {
            Tab("Home", systemImage: "house", value: AppTab.home) { HomeView() }
                .accessibilityIdentifier(AXID.tabHome)
            Tab("Biggest", systemImage: "arrow.up.right.square", value: AppTab.biggest) { BiggestPlaceholder() }
                .accessibilityIdentifier(AXID.tabBiggest)
            Tab("One by one", systemImage: "rectangle.stack", value: AppTab.oneByOne) { DeckPlaceholder() }
                .accessibilityIdentifier(AXID.tabOneByOne)
        }
    }
}

/// Stands in for Biggest until its task lands. It takes the query Home sent and shows the match line for it,
/// so the hand-off from Home can be seen and tested.
private struct BiggestPlaceholder: View {
    @Environment(AppModel.self) private var model
    @State private var query = ItemQuery()

    var body: some View {
        let eligible = model.items.filter { Counting.counts($0.scope, role: model.settings.role) }
        let total = query.apply(eligible, decisions: model.decisions, now: .now, calendar: .current).total
        NavigationStack {
            VStack(alignment: .leading) {
                Text("\(total.count) items match · \(ByteFormat.string(total.bytes))")
                    .font(.body)
                    .padding()
                    .accessibilityIdentifier(AXID.biggestMatchLine)
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .navigationTitle("Biggest")
            .background(ScreenMarker(id: AXID.screenBiggest))
        }
        .shellChrome()
        .onAppear(perform: take)
        .onChange(of: model.pendingBiggestQuery) { _, _ in take() }
    }

    private func take() {
        if let pending = model.takePendingBiggestQuery() { query = pending }
    }
}

/// Stands in for the One by one deck until its task lands.
private struct DeckPlaceholder: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                Text("One by one is coming soon.")
                    .font(.body)
                    .padding()
                    .accessibilityIdentifier(AXID.deckPlaceholder)
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .navigationTitle("One by one")
            .background(ScreenMarker(id: AXID.screenOneByOne))
        }
        .shellChrome()
        .onAppear { _ = model.takePendingDeck() }
        .onChange(of: model.pendingDeck) { _, _ in _ = model.takePendingDeck() }
    }
}


/// Names a screen for UI tests without overriding the identifiers of the views inside it.
private struct ScreenMarker: View {
    let id: String
    var body: some View { Color.clear.accessibilityIdentifier(id) }
}
