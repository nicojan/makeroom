import MakeRoomCore
import SwiftUI

/// Photos access comes first; after that the deck is the app (swipe first, design revision 4): no tabs, one screen,
/// with Your space and Choose what to look at as sheets over it.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch model.access {
            case .full: MainDeckScreen()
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
}

/// Names a screen for UI tests without overriding the identifiers of the views inside it.
struct ScreenMarker: View {
    let id: String
    var body: some View { Color.clear.accessibilityIdentifier(id) }
}
