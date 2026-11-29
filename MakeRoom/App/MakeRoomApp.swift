import SwiftUI

@main
struct MakeRoomApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            UITestBootstrap { RootView() }
            #else
            RootView()
            #endif
        }
    }
}
