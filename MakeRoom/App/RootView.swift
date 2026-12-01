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
            Tab("Biggest", systemImage: "arrow.up.right.square", value: AppTab.biggest) { BiggestView() }
                .accessibilityIdentifier(AXID.tabBiggest)
            Tab("One by one", systemImage: "rectangle.stack", value: AppTab.oneByOne) { OneByOneHome() }
                .accessibilityIdentifier(AXID.tabOneByOne)
        }
        .onAppear { markLaunchStep("tabsShown") }
    }
}

/// Names a screen for UI tests without overriding the identifiers of the views inside it.
struct ScreenMarker: View {
    let id: String
    var body: some View { Color.clear.accessibilityIdentifier(id) }
}
