import SwiftUI

@main
struct MakeRoomApp: App {
    @State private var model = MakeRoomApp.makeModel()

    var body: some Scene {
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            UITestBootstrap { RootView().environment(model) }.modifier(BuildMarker())
            #else
            RootView().environment(model).modifier(BuildMarker())
            #endif
        }
    }

    private static func makeModel() -> AppModel {
        AppSupport.removeLegacyScanCache()
        let model = AppModel(
            scanner: LibraryScanner(cacheURL: AppSupport.scanCacheURL),
            deleter: PhotoDeleter(),
            storeDirectory: AppSupport.directory)
        #if DEBUG && targetEnvironment(simulator)
        UITestOptions.parse(ProcessInfo.processInfo.arguments).configure(model)
        #endif
        return model
    }
}
