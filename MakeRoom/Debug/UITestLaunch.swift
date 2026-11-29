#if DEBUG && targetEnvironment(simulator)
import SwiftUI

/// Launch flags for UI tests. Compiled only into Debug Simulator builds.
/// `-uitest-reset`, `-uitest-seed photos:videos`, `-uitest-scanner-harness reconcile|delete`.
struct UITestOptions: Equatable {
    var reset = false
    var seed: (photos: Int, videos: Int)?
    var harness: String?
    var addLargest: Int?

    static func parse(_ args: [String]) -> UITestOptions {
        var options = UITestOptions()
        options.reset = args.contains("-uitest-reset")
        if let value = value(after: "-uitest-seed", in: args) {
            let parts = value.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2, parts.allSatisfy({ $0 >= 0 }) { options.seed = (parts[0], parts[1]) }
        }
        if let value = value(after: "-uitest-add-largest", in: args), let count = Int(value), count > 0 {
            options.addLargest = count
        }
        options.harness = value(after: "-uitest-scanner-harness", in: args)
        return options
    }

    static func == (lhs: UITestOptions, rhs: UITestOptions) -> Bool {
        lhs.reset == rhs.reset && lhs.harness == rhs.harness && lhs.addLargest == rhs.addLargest
            && lhs.seed?.photos == rhs.seed?.photos && lhs.seed?.videos == rhs.seed?.videos
    }

    /// `-uitest-add-largest N`: once the first scan finishes, the N largest items go on the delete list.
    @MainActor
    func configure(_ model: AppModel) {
        guard let count = addLargest else { return }
        model.afterFirstScan = { model in
            let largest = model.items.sorted { $0.primaryBytes > $1.primaryBytes }.prefix(count).map(\.id)
            model.addToList(Array(largest))
        }
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
        return args[index + 1]
    }
}

/// Runs reset and seeding, then shows the app (or the scanner harness when asked for).
struct UITestBootstrap<Content: View>: View {
    private let options = UITestOptions.parse(ProcessInfo.processInfo.arguments)
    private let content: Content
    @State private var failure: String?
    @State private var ready = false

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        Group {
            if let failure {
                Text("Setup failed: \(failure)").accessibilityIdentifier("uitest.setup.failed")
            } else if !ready {
                ProgressView().accessibilityIdentifier("uitest.setup.running")
            } else if let scenario = options.harness {
                ScannerHarnessView(scenario: scenario)
            } else {
                content
            }
        }
        .task { await prepare() }
    }

    /// A reset starts from a clean app too: no saved decisions, log, settings or scan cache.
    private static func removeAppFiles() {
        for name in ["decisions.json", "deletions.json", "settings.json", "scan-cache.json"] {
            try? FileManager.default.removeItem(at: AppSupport.directory.appending(path: name))
        }
    }

    private func prepare() async {
        do {
            if options.reset {
                try await TestLibrarySeeder.reset()
                Self.removeAppFiles()
            }
            if let seed = options.seed { try await TestLibrarySeeder.seed(photos: seed.photos, videos: seed.videos) }
            ready = true
        } catch {
            failure = String(describing: error)
        }
    }
}
#endif
