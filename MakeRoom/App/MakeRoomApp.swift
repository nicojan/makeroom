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
        let real = LibraryScanner(cacheURL: AppSupport.scanCacheURL)
        #if DEBUG && targetEnvironment(simulator)
        let options = UITestOptions.parse(ProcessInfo.processInfo.arguments)
        let scanner: any LibraryScanning = options.pacedScan.map { PacedScanner(base: real, secondsPerItem: $0) } ?? real
        #else
        let scanner: any LibraryScanning = real
        #endif
        let model = AppModel(scanner: scanner, deleter: PhotoDeleter(), storeDirectory: AppSupport.directory,
                             existence: DeleteFlow.photoKitExistence)
        #if DEBUG && targetEnvironment(simulator)
        options.configure(model)
        #endif
        return model
    }
}
