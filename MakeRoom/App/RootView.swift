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
        TabView {
            Tab("Home", systemImage: "house") {
                PlaceholderScreen(title: "Home", id: AXID.screenHome)
            }
            .accessibilityIdentifier(AXID.tabHome)
            Tab("Biggest", systemImage: "arrow.up.right.square") {
                PlaceholderScreen(title: "Biggest", id: AXID.screenBiggest)
            }
            .accessibilityIdentifier(AXID.tabBiggest)
            Tab("One by one", systemImage: "rectangle.stack") {
                PlaceholderScreen(title: "One by one", id: AXID.screenOneByOne)
            }
            .accessibilityIdentifier(AXID.tabOneByOne)
        }
    }
}

/// Stands in for a tab's real screen until its task lands.
private struct PlaceholderScreen: View {
    let title: LocalizedStringKey
    let id: String

    var body: some View {
        NavigationStack {
            Color.clear
                .navigationTitle(title)
                .accessibilityIdentifier(id)
        }
        .shellChrome()
    }
}
