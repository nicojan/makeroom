#if DEBUG && targetEnvironment(simulator)
import MakeRoomCore
import SwiftUI

/// Launch flags for UI tests. Compiled only into Debug Simulator builds.
/// `-uitest-reset`, `-uitest-seed photos:videos`, `-uitest-scanner-harness reconcile|delete`,
/// `-uitest-fail-loads` (every full-size load, card picture and player item fails),
/// `-uitest-add-favourites` (once scanned, every favourite goes on the delete list),
/// `-uitest-dark` (the whole app is drawn in dark mode; the Simulator's own appearance switch does not reach it),
/// `-uitest-shared-others N` (the N largest items read as added by someone else in a Shared Library),
/// `-uitest-contributors-unknown` (with it, the app cannot tell who added them, as when the contributor list is unavailable),
/// `-uitest-no-swipe-hint` (decks never play the swipe hint),
/// `-uitest-reminder-every N` (decks remind after every N items put on the list, instead of `DeckReminder.every`),
/// `-uitest-paced-scan S` (the scan hands on one item every S seconds; see `PacedScanner`),
/// `-uitest-slow-periods S` (Choose what to look at builds its year list S seconds late).
struct UITestOptions: Equatable {
    var reset = false
    var seed: (photos: Int, videos: Int)?
    var harness: String?
    var addLargest: Int?
    var addFavourites = false
    var videoShortcut = false
    var failLoads = false
    var sharedOthers = 0
    var contributorsUnknown = false
    var dark = false
    var noSwipeHint = false
    var reminderEvery: Int?
    var pacedScan: Double?
    var slowPeriods: Double?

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
        options.addFavourites = args.contains("-uitest-add-favourites")
        options.videoShortcut = args.contains("-uitest-video-shortcut")
        options.failLoads = args.contains("-uitest-fail-loads")
        options.dark = args.contains("-uitest-dark")
        options.noSwipeHint = args.contains("-uitest-no-swipe-hint")
        options.contributorsUnknown = args.contains("-uitest-contributors-unknown")
        if let value = value(after: "-uitest-reminder-every", in: args), let every = Int(value), every > 0 {
            options.reminderEvery = every
        }
        if let value = value(after: "-uitest-shared-others", in: args), let count = Int(value), count > 0 {
            options.sharedOthers = count
        }
        if let value = value(after: "-uitest-paced-scan", in: args), let seconds = Double(value), seconds > 0, seconds <= 10 {
            options.pacedScan = seconds
        }
        if let value = value(after: "-uitest-slow-periods", in: args), let seconds = Double(value), seconds > 0, seconds <= 10 {
            options.slowPeriods = seconds
        }
        options.harness = value(after: "-uitest-scanner-harness", in: args)
        return options
    }

    static func == (lhs: UITestOptions, rhs: UITestOptions) -> Bool {
        lhs.reset == rhs.reset && lhs.harness == rhs.harness && lhs.addLargest == rhs.addLargest
            && lhs.addFavourites == rhs.addFavourites
            && lhs.videoShortcut == rhs.videoShortcut && lhs.failLoads == rhs.failLoads
            && lhs.sharedOthers == rhs.sharedOthers && lhs.contributorsUnknown == rhs.contributorsUnknown && lhs.dark == rhs.dark
            && lhs.noSwipeHint == rhs.noSwipeHint && lhs.reminderEvery == rhs.reminderEvery
            && lhs.pacedScan == rhs.pacedScan && lhs.slowPeriods == rhs.slowPeriods
            && lhs.seed?.photos == rhs.seed?.photos && lhs.seed?.videos == rhs.seed?.videos
    }

    /// `-uitest-video-shortcut`: once the first scan finishes, a saved shortcut "Test videos" (videos only) exists.
    /// `-uitest-add-largest N`: once the first scan finishes, the N largest items go on the delete list.
    /// `-uitest-add-favourites`: the same for every favourite.
    @MainActor
    func configure(_ model: AppModel) {
        if sharedOthers > 0 { model.debugSharedOthers = sharedOthers }
        model.debugContributorsUnknown = contributorsUnknown
        model.debugNoSwipeHint = noSwipeHint
        model.debugReminderEvery = reminderEvery
        model.debugPeriodsDelay = slowPeriods
        guard addLargest != nil || videoShortcut || addFavourites else { return }
        let count = addLargest
        let videoShortcut = videoShortcut
        let addFavourites = addFavourites
        model.afterFirstScan = { model in
            if let count {
                let largest = model.items.sorted { $0.primaryBytes > $1.primaryBytes }.prefix(count).map(\.id)
                model.addToList(Array(largest))
            }
            if addFavourites { model.addToList(model.items.filter(\.isFavorite).map(\.id)) }
            if videoShortcut {
                var query = ItemQuery()
                query.show = .videos
                let shortcut = SavedShortcut(name: "Test videos", query: query)
                model.update { var copy = $0; copy.savedShortcuts = [shortcut]; return copy }
            }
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
        .preferredColorScheme(options.dark ? .dark : nil)
        .task { await prepare() }
    }

    /// A reset starts from a clean app too: no saved decisions, log, settings or scan cache.
    private static func removeAppFiles() {
        for name in ["decisions.json", "deletions.json", "settings.json"] {
            try? FileManager.default.removeItem(at: AppSupport.directory.appending(path: name))
        }
        try? FileManager.default.removeItem(at: AppSupport.scanCacheURL)
        AppSupport.removeLegacyScanCache()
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
