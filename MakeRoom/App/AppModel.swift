import Foundation
import MakeRoomCore
import Observation
import Photos
import UIKit
import struct MakeRoomCore.LibraryItem

enum AccessState: Equatable { case notDetermined, full, limited, denied, restricted }

/// Everything the screens read and change: the library, the user's decisions, settings, and the scan.
@Observable @MainActor
final class AppModel {
    private(set) var items: [LibraryItem] = []
    /// Bumps whenever `items` is rebuilt, so screens can memoize work on it without comparing 30,000 items.
    private(set) var itemsVersion = 0
    /// True once a scan or reconcile has finished. Before that, an empty library only means "not loaded yet".
    private(set) var hasCompletedScan = false
    /// The items on hand are a whole library: a saved cache was loaded, or a scan has finished. Before that, an
    /// empty list only means the items have not arrived yet (Ruling 55).
    var hasFullItemSet: Bool { hasCompletedScan || startedFromCache }
    private var startedFromCache = false
    private(set) var decisions: DecisionStore = .empty { didSet { decisionsVersion += 1 } }
    /// Bumps on every change to `decisions`, for the same reason as `itemsVersion`.
    private(set) var decisionsVersion = 0
    private(set) var log: DeletionLog = .empty
    private(set) var settings = AppSettings()
    private(set) var access: AccessState
    private(set) var scan: (done: Int, total: Int, running: Bool) = (0, 0, false)
    private(set) var summary: LibrarySummary
    private(set) var deleteList: [LibraryItem] = []
    private(set) var deleteListTally: Tally = .zero
    private(set) var undo: UndoToast.Model?
    /// Whether the last completed scan could tell the user's own shared items from others'.
    private(set) var contributorsKnown = false

    /// The deck on the main screen. Replaced whole, with a new `id`, when the person picks another deck; the deck
    /// screen rebuilds its cards when the `id` changes.
    private(set) var currentDeck = DeckLaunch(kind: .biggestFirst, options: DeckOptions()) {
        didSet { currentDeckIsWhole = hasFullItemSet }
    }
    /// `currentDeck` started once the whole library was known (a saved scan, or the first scan over), not while the
    /// first scan was still finding items.
    private(set) var currentDeckIsWhole = false
    /// The saved choice `currentDeck` was made from (what the chooser shows as the deck in use).
    private(set) var currentSavedDeck: SavedDeck = .firstLaunch
    /// `currentDeck` has been set from the saved choice, the items on hand and the settings. Until then the deck
    /// screen waits, so it never builds a deck it would throw away a moment later.
    private(set) var deckReady = false
    /// The highest delete-list milestone (`DeleteMilestone`) already celebrated in this launch, so undoing below it
    /// and passing it again stays quiet.
    private(set) var celebratedMilestone: Int64 = 0

    #if DEBUG && targetEnvironment(simulator)
    /// `-uitest-shared-others N`: the N largest items read as someone else's in a Shared Library, and the app
    /// knows who added what. Debug Simulator builds only; compiled out of Release and SizesOnly.
    @ObservationIgnored var debugSharedOthers = 0
    /// `-uitest-contributors-unknown`: the app cannot tell who added shared items, even with `debugSharedOthers`.
    @ObservationIgnored var debugContributorsUnknown = false
    /// `-uitest-no-swipe-hint`: decks never play the swipe hint, so a UI test's first touch never meets a moving card.
    @ObservationIgnored var debugNoSwipeHint = false
    /// `-uitest-reminder-every N`: decks remind after every N items put on the list instead of every `DeckReminder.every`.
    @ObservationIgnored var debugReminderEvery: Int?
    /// `-uitest-slow-periods S`: Choose what to look at builds its year list S seconds late, as on a large library.
    @ObservationIgnored var debugPeriodsDelay: Double?
    #endif

    /// Whether the swipe hint is switched off (only ever by a UI test launch flag).
    var swipeHintOff: Bool {
        #if DEBUG && targetEnvironment(simulator)
        debugNoSwipeHint
        #else
        false
        #endif
    }

    /// How many items a deck puts on the list between reminders (lowered only by a UI test launch flag).
    var reminderEvery: Int {
        #if DEBUG && targetEnvironment(simulator)
        debugReminderEvery ?? DeckReminder.every
        #else
        DeckReminder.every
        #endif
    }

    /// Runs once, after the first scan or reconcile finishes. Debug builds use it for UI test setup.
    @ObservationIgnored var afterFirstScan: (@MainActor (AppModel) -> Void)?

    @ObservationIgnored private var scanFlight: Task<Void, Never>?
    @ObservationIgnored private let scanner: any LibraryScanning
    @ObservationIgnored private let deleter: any AssetDeleting
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let authorization: @Sendable () -> PHAuthorizationStatus
    @ObservationIgnored private let requestAuthorization: @Sendable () async -> PHAuthorizationStatus
    /// Which of these ids the library holds right now, asked of Photos itself.
    @ObservationIgnored private let existence: @Sendable ([String]) async -> Set<String>
    @ObservationIgnored private let watchesLibrary: Bool
    @ObservationIgnored private let undoDuration: Duration
    @ObservationIgnored private let voiceOverDuration: Duration
    @ObservationIgnored private let voiceOverRunning: @MainActor () -> Bool
    @ObservationIgnored private let decisionsStore: JSONFileStore<DecisionStore>
    @ObservationIgnored private let logStore: JSONFileStore<DeletionLog>
    @ObservationIgnored private let settingsStore: JSONFileStore<AppSettings>

    @ObservationIgnored private var itemsByID: [String: LibraryItem] = [:]
    /// Every id the library currently holds, burst members included.
    @ObservationIgnored private(set) var presentIDs: Set<String> = []
    @ObservationIgnored private var blockedStores: Set<String> = []
    @ObservationIgnored private var started = false
    /// A move to Recently Deleted has been sent and has not finished (iOS may still be asking).
    @ObservationIgnored private(set) var moveInFlight = false
    /// What the move in flight has really asked iOS for, so an item taken off in time is never counted as moved.
    @ObservationIgnored private var sentThisMove: Set<String> = []
    /// What the move in flight has already logged, so nothing is logged twice.
    @ObservationIgnored private var recordedThisMove: Set<String> = []
    /// The scans and reconciles being applied, oldest first. Each remembers what left the library after it fetched.
    @ObservationIgnored private var scanRuns: [ScanRun] = []
    @ObservationIgnored private var firstScanDone = false
    @ObservationIgnored private var storesLoaded = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var saveDebounce: Task<Void, Never>?
    @ObservationIgnored private var reconcileDebounce: Task<Void, Never>?
    /// The reconcile that was last queued (running, or waiting behind the one running). Never cancelled: once a
    /// run starts, the scanner has applied its result and saved its token, so the app must receive every event.
    @ObservationIgnored private var reconcileWork: Task<Void, Never>?
    /// A reconcile is queued but has not started. A run that starts after the latest notification covers every
    /// earlier one (the scanner takes its token at run start), so no further request needs its own.
    @ObservationIgnored private var reconcileQueued = false
    @ObservationIgnored private var undoTimer: Task<Void, Never>?
    @ObservationIgnored private var observer: LibraryChangeObserver?

    init(
        scanner: any LibraryScanning,
        deleter: any AssetDeleting,
        storeDirectory: URL,
        now: @escaping () -> Date = Date.init,
        authorization: @escaping @Sendable () -> PHAuthorizationStatus = {
            PHPhotoLibrary.authorizationStatus(for: .readWrite)
        },
        requestAuthorization: @escaping @Sendable () async -> PHAuthorizationStatus = {
            await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        },
        existence: @escaping @Sendable ([String]) async -> Set<String> = { Set($0) },
        watchesLibrary: Bool = true,
        undoDuration: Duration = .seconds(10),
        voiceOverDuration: Duration = .seconds(20),
        voiceOverRunning: @escaping @MainActor () -> Bool = { UIAccessibility.isVoiceOverRunning }
    ) {
        self.scanner = scanner
        self.deleter = deleter
        directory = storeDirectory
        self.now = now
        self.authorization = authorization
        self.requestAuthorization = requestAuthorization
        self.existence = existence
        self.watchesLibrary = watchesLibrary
        self.undoDuration = undoDuration
        self.voiceOverDuration = voiceOverDuration
        self.voiceOverRunning = voiceOverRunning
        decisionsStore = JSONFileStore(url: storeDirectory.appending(path: Self.decisionsName))
        logStore = JSONFileStore(url: storeDirectory.appending(path: Self.deletionsName))
        settingsStore = JSONFileStore(url: storeDirectory.appending(path: Self.settingsName))
        access = Self.accessState(authorization())
        summary = Counting.summarize([], role: nil)
    }

    private static let decisionsName = "decisions.json"
    private static let deletionsName = "deletions.json"
    private static let settingsName = "settings.json"

    private static func accessState(_ status: PHAuthorizationStatus) -> AccessState {
        switch status {
        case .authorized: .full
        case .limited: .limited
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        default: .denied
        }
    }

    // MARK: Lifecycle

    /// Loads the saved stores and cached items, then reconciles (or scans from scratch when there is no cache).
    func start() async {
        guard !started else { return }
        started = true
        let loadedDecisions = await load(decisionsStore, name: Self.decisionsName, fallback: DecisionStore.empty)
        decisions = loadedDecisions.expiringKeeps(now: now(), calendar: .current)
        if decisions != loadedDecisions { scheduleSave() }
        log = await load(logStore, name: Self.deletionsName, fallback: .empty)
        settings = await load(settingsStore, name: Self.settingsName, fallback: AppSettings())
        storesLoaded = true
        let cached = await scanner.cached()
        contributorsKnown = await knownContributors()
        itemsByID = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        startedFromCache = !cached.isEmpty
        refreshItems()
        await openSavedDeck()
        await beginScanning(hasCache: !cached.isEmpty)
    }

    func requestAccess() async {
        access = Self.accessState(await requestAuthorization())
        guard access == .full else { return }
        #if DEBUG
        ScanTimings.shared.markGranted()
        #endif
        // The first run ends in a Biggest first deck (Ruling 58.3); it fills as the scan finds items.
        currentDeck = DeckLaunch.firstRun(.biggestFirst, settings: settings)
        currentSavedDeck = .biggestFirst
        deckReady = true
        await beginScanning(hasCache: !itemsByID.isEmpty)
    }

    /// Called when the app returns to the foreground.
    func appDidBecomeActive() {
        guard started else { return }
        // The user may have changed the Photos permission in Settings while the app was away.
        let before = access
        access = Self.accessState(authorization())
        // `.notDetermined` -> full is the first grant: `requestAccess()` is still running and owns that scan.
        if access == .full, before != .full, before != .notDetermined {
            // Access was just granted in Settings: start the scan and the library observer like a first grant.
            Task { await beginScanning(hasCache: !itemsByID.isEmpty) }
        } else if access == .full || access == .limited {
            scheduleReconcile()
        }
    }

    /// Called when the app leaves the foreground: nothing should wait on the debounce. A scan or reconcile under way gets
    /// the time iOS allows to finish: one that is cut off saves nothing, and the next launch starts from the same old scan.
    func appDidEnterBackground() {
        let application = UIApplication.shared
        let box = BackgroundTaskBox()
        box.id = application.beginBackgroundTask { box.end() }
        Task {
            await flush()
            await scanFlight?.value
            await reconcileWork?.value
            await flush()
            box.end()
        }
    }

    /// One scan at a time: a second caller waits for the one already running instead of starting another.
    private func beginScanning(hasCache: Bool) async {
        if let running = scanFlight {
            await running.value
            return
        }
        let flight = Task { await self.runScanning(hasCache: hasCache) }
        scanFlight = flight
        await flight.value
        scanFlight = nil
    }

    private func runScanning(hasCache: Bool) async {
        access = Self.accessState(authorization())
        guard access != .notDetermined else { return }
        startWatching()
        if hasCache {
            await consume(await scanner.reconcile(), startsAsFullScan: false)
        } else {
            await consume(await scanner.fullScan(), startsAsFullScan: true)
        }
    }

    // MARK: Scanning

    func reconcileNow() async {
        guard access != .notDetermined else { return }
        await consume(await scanner.reconcile(), startsAsFullScan: false)
    }

    /// Restarts the debounce wait. Only the wait is ever cancelled: once it ends, the reconcile runs in its own
    /// task, queued behind any reconcile still being consumed, so a later request never cuts one off. At most one
    /// reconcile waits: a request that finds one already waiting is covered by it.
    private func scheduleReconcile() {
        guard started else { return }
        reconcileDebounce?.cancel()
        reconcileDebounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, let work = queueReconcile() else { return }
            await work.value
        }
    }

    /// Queues a reconcile behind any running one (see `reconcileWork`) and returns it, or nil when one is already
    /// waiting and so covers this request. Does not wait for it.
    @discardableResult
    private func queueReconcile() -> Task<Void, Never>? {
        guard !reconcileQueued else { return nil }
        reconcileQueued = true
        let previous = reconcileWork
        let work = Task { [self] in
            await previous?.value
            reconcileQueued = false
            await reconcileNow()
        }
        reconcileWork = work
        return work
    }

    private func startWatching() {
        guard watchesLibrary, observer == nil else { return }
        observer = LibraryChangeObserver { [weak self] in
            Task { @MainActor in self?.scheduleReconcile() }
        }
    }

    /// One run being applied. What it fetched can be older than a move, so ids that left since are kept out of its
    /// batches and its id set. They go with the run: the next one fetches afresh, so a recovered item comes back.
    private struct ScanRun {
        let id = UUID()
        var hasReported = false
        var gone: Set<String> = []
    }

    private func gone(during run: UUID) -> Set<String> { scanRuns.first { $0.id == run }?.gone ?? [] }

    /// Applies one run's events. The running state (`scan`) and the empty-set pruning exception belong to full scans only,
    /// including a reconcile that fell back to one (its `started` total is a change count otherwise).
    private func consume(_ events: AsyncStream<ScanEvent>, startsAsFullScan: Bool) async {
        let run = ScanRun()
        scanRuns.append(run)
        defer { scanRuns.removeAll { $0.id == run.id } }
        var isFull = startsAsFullScan
        if isFull { scan = (0, 0, true) }
        // Whether a cache existed when this full scan began; batches of the scan itself do not count.
        var hadItemsAtStart = !itemsByID.isEmpty
        var reportedTotal: Int?
        var finished = false
        var received = 0
        for await event in events {
            scanRuns = scanRuns.map { var copy = $0; if copy.id == run.id { copy.hasReported = true }; return copy }
            switch event {
            case .fullScanBegan:
                isFull = true
                hadItemsAtStart = !itemsByID.isEmpty
                received = 0
                scan = (0, 0, true)
            case .started(let total):
                reportedTotal = total
                if isFull { scan = (0, total, true) }
            case .batch(let batch):
                received += batch.count
                let gone = gone(during: run.id)
                for item in batch where !gone.contains(item.id) { itemsByID[item.id] = item }
                if isFull { scan = (received, max(scan.total, received), true) }
                refreshItems()
                markLaunchStep("batchApplied")
            case .removed(let ids):
                for id in ids { itemsByID[id] = nil }
                refreshItems()
            case .finished:
                finished = true
            case .accessDenied:
                let status = Self.accessState(authorization())
                access = status == .full ? .denied : status
            }
        }
        if isFull { scan = (scan.done, scan.total, false) }
        guard finished else { return }
        contributorsKnown = await knownContributors()
        // A full scan found nothing over a cache that had items. The scanner owns the rule (Ruling 29): it counts
        // consecutive empty full scans across every run it completes, including runs this side stopped reading,
        // and drops its cache only after two in a row with nothing in between. The library is treated as empty
        // only if it says it did.
        var emptyConfirmed = true
        if isFull, reportedTotal == 0, hadItemsAtStart {
            emptyConfirmed = await scanner.commitEmptyLibrary()
        }
        await pruneAfterScan(run.id, fullScanTotal: isFull ? reportedTotal : nil, emptyConfirmed: emptyConfirmed)
        hasCompletedScan = true
        if !firstScanDone {
            firstScanDone = true
            afterFirstScan?(self)
        }
    }

    /// Drops decisions, log entries and items for things the library no longer has. Only ever with a
    /// completed scan's ID set, and never an empty set unless a full scan reported a total of zero
    /// (and, when items were cached, the scanner committed the empty library).
    private func pruneAfterScan(_ run: UUID, fullScanTotal: Int?, emptyConfirmed: Bool) async {
        guard let reported = await scanner.existingIDs() else { return }
        if reported.isEmpty {
            guard fullScanTotal == 0 else { return }
            // A single scan reporting nothing could be a glitch: with items cached, only the scanner's commit
            // (two empty full scans in a row, by its own count) lets anything be pruned.
            guard emptyConfirmed else { return }
        }
        let existing = reported.subtracting(gone(during: run))
        decisions = decisions.pruned(existing: existing)
        log = log.current(now: now(), existingIDs: existing)
        for id in itemsByID.keys where !existing.contains(id) { itemsByID[id] = nil }
        refreshItems()
        scheduleSave()
    }

    // MARK: Derived state

    private func knownContributors() async -> Bool {
        let real = await scanner.contributorsKnown()
        #if DEBUG && targetEnvironment(simulator)
        return !debugContributorsUnknown && (real || debugSharedOthers > 0)
        #else
        return real
        #endif
    }

    private func refreshItems() {
        #if DEBUG && targetEnvironment(simulator)
        // The override belongs on the lookup itself, so the delete list and Preview read the same items as the rest.
        if debugSharedOthers > 0 {
            let changed = Self.applyingSharedOthers(Array(itemsByID.values), count: debugSharedOthers)
            itemsByID = Dictionary(changed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        #endif
        items = Array(itemsByID.values)
        presentIDs = Set(items.flatMap(\.memberIDs))
        itemsVersion += 1
        summary = Counting.summarize(items, role: settings.role)
        refreshList()
    }

    /// A decision changed. It costs the size of the delete list, not of the library: the summary does not depend
    /// on decisions.
    private func refreshDecisionsDerived() {
        refreshList()
    }

    #if DEBUG && targetEnvironment(simulator)
    private static func applyingSharedOthers(_ items: [LibraryItem], count: Int) -> [LibraryItem] {
        guard count > 0 else { return items }
        let chosen = Set(items.sorted { $0.primaryBytes != $1.primaryBytes ? $0.primaryBytes > $1.primaryBytes : $0.id < $1.id }
            .prefix(count).map(\.id))
        return items.map { item in
            guard chosen.contains(item.id) else { return item }
            return LibraryItem(
                id: item.id, memberIDs: item.memberIDs, kind: item.kind, traits: item.traits, isFavorite: item.isFavorite,
                hasEdits: item.hasEdits, isHidden: item.isHidden, created: item.created, duration: item.duration,
                pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight, primaryBytes: item.primaryBytes,
                allResourcesBytes: item.allResourcesBytes, sizeKnown: item.sizeKnown, scope: .sharedOthers,
                isLocal: item.isLocal)
        }
    }
    #endif

    private func refreshList() {
        deleteList = DeletePlanner.listedItems(decisions: decisions) { [itemsByID] in itemsByID[$0] }
        deleteListTally = deleteList.reduce(Tally.zero) { $0.adding($1) }
    }

    /// What Make Room moved to Recently Deleted that has not yet expired. It still uses iCloud space.
    /// Entries whose item is in the library right now (just moved and not yet pruned, or recovered) are left out,
    /// so nothing is counted both as in the library and as waiting.
    var recentlyDeleted: Tally {
        _ = itemsVersion  // re-read when the library changes
        return log.unexpired(now: now(), excludingPresent: presentIDs).tally(role: settings.role)
    }

    /// The library is known to hold nothing: a scan has finished and found no items.
    var libraryIsEmpty: Bool { hasCompletedScan && items.isEmpty }

    // MARK: The deck on screen

    /// The person picked a deck in Choose what to look at (or at the end of one): it replaces the deck on screen and
    /// is the one the app opens to next time.
    func chooseDeck(_ saved: SavedDeck) {
        currentDeck = launch(for: saved)
        currentSavedDeck = saved
        deckReady = true
        update { var copy = $0; copy.lastDeck = saved; return copy }
    }

    /// A pick in Choose what to look at. It is always remembered, but the deck in use is not started over: that would
    /// drop its place and its Undo. The two differ after a launch that fell back to Biggest first (`openSavedDeck`).
    func pickDeck(_ saved: SavedDeck) {
        guard isDeckInUse(saved) else { return chooseDeck(saved) }
        guard settings.lastDeck != saved else { return }
        update { var copy = $0; copy.lastDeck = saved; return copy }
    }

    /// Picking `saved` again in Choose what to look at would only start the deck on screen over: it is the same choice,
    /// built from the whole library. Then the sheet just closes, so the deck keeps its place and its Undo. A deck
    /// started during the first scan does start over, from everything the scan found.
    func isDeckInUse(_ saved: SavedDeck) -> Bool {
        saved == currentSavedDeck && currentDeckIsWhole
    }

    /// The milestone the list passed in growing from `old` to `new` bytes, when it is above every one celebrated so
    /// far in this launch; it then counts as celebrated. Nil otherwise.
    func celebrateMilestone(from old: Int64, to new: Int64) -> Int64? {
        guard let milestone = DeleteMilestone.crossed(from: old, to: new), milestone > celebratedMilestone else { return nil }
        celebratedMilestone = milestone
        return milestone
    }

    /// Skip favourites, from Choose what to look at: saved as the setting; `update` starts the deck on screen again
    /// with it, so the switch does what it says straight away.
    func setSkipFavourites(_ skip: Bool) {
        guard skip != settings.skipFavouritesInDecks else { return }
        update { var copy = $0; copy.skipFavouritesInDecks = skip; return copy }
    }

    /// After a change to a setting that defines decks (Skip favourites, the role answer, Show first), from wherever it
    /// was made: the deck on screen starts again when its options change, or when the role answer changes whether the
    /// shared items in it count. One path, so Settings, the role question and the chooser's switch all reach it.
    private func restartDeckIfItsSettingsChanged(from before: AppSettings) {
        guard deckReady,
              before.skipFavouritesInDecks != settings.skipFavouritesInDecks || before.role != settings.role
                || before.defaultLibrary != settings.defaultLibrary else { return }
        let optionsChanged = deckOptions(videosOnly: currentSavedDeck.videosOnly) != currentDeck.options
        let sharedCountChanged = Counting.counts(.sharedOthers, role: before.role)
            != Counting.counts(.sharedOthers, role: settings.role)
        let coversShared = currentDeck.options.library != .personal && summary.hasSharedLibrary
        if optionsChanged || (sharedCountChanged && coversShared) {
            currentDeck = launch(for: currentSavedDeck)
        }
    }

    /// "Include favourites" on a deck left with only favourites: the same deck again, favourites in, this time
    /// only (the setting stays as it is).
    func includeFavouritesInCurrentDeck() {
        var options = currentDeck.options
        options.skipFavourites = false
        currentDeck = DeckLaunch(kind: currentDeck.kind, options: options)
    }

    /// The options every deck starts with: Videos only for Biggest videos, Skip favourites as the setting says, and
    /// the library `BiggestDefaults` picks (only the person's own until they say they set up the Shared Library).
    /// Until the whole library has been read, a Shared Library may simply not have been reached yet, so it counts as
    /// there (as the first-run deck does): an unanswered role keeps to the own library during the first scan too.
    func deckOptions(videosOnly: Bool = false) -> DeckOptions {
        var options = DeckOptions()
        options.videosOnly = videosOnly
        options.skipFavourites = settings.skipFavouritesInDecks
        options.library = BiggestDefaults.library(
            role: settings.role, hasSharedLibrary: summary.hasSharedLibrary || !hasFullItemSet,
            preference: settings.defaultLibrary)
        return options
    }

    /// A new launch for a saved deck. Surprise me gets a fresh shuffle each time.
    private func launch(for saved: SavedDeck) -> DeckLaunch {
        DeckLaunch(kind: saved.kind(seed: .random(in: .min ... .max)), options: deckOptions(videosOnly: saved.videosOnly))
    }

    /// At launch: the deck the person last chose (Biggest first the very first time). Until the library is known
    /// (no saved scan yet), Biggest first, the one deck that fills as the scan finds items; a saved deck with nothing
    /// left to look at (a period fully decided, no videos left) falls back to Biggest first too. The saved choice
    /// itself is left as it is.
    private func openSavedDeck() async {
        guard !deckReady else { return }
        let saved = settings.lastDeck ?? .firstLaunch
        let opening: SavedDeck
        if !hasFullItemSet {
            opening = saved.videosOnly ? saved : .biggestFirst
        } else {
            await dropVanishedFirstCards(of: saved)
            let chosen = saved.orFallback(hasItems: await !firstCards(of: saved, 1).isEmpty)
            if chosen != saved { await dropVanishedFirstCards(of: chosen) }
            opening = chosen
        }
        guard !deckReady else { return }  // the first grant set the first-run deck meanwhile
        currentDeck = launch(for: opening)
        currentSavedDeck = opening
        deckReady = true
    }

    /// The first cards a saved deck would show, worked out off the main actor. None: a period fully decided, Biggest
    /// videos with no video left, any deck with nothing left to look at.
    private func firstCards(of saved: SavedDeck, _ limit: Int) async -> [String] {
        let (items, decisions, role) = (items, decisions, settings.role)
        let options = deckOptions(videosOnly: saved.videosOnly)
        let kind = saved.kind(seed: 0)
        return await Task.detached(priority: .userInitiated) {
            DeckBuilder.cards(kind, options: options, items: items, decisions: decisions, calendar: .current,
                              role: role, now: .now).prefix(limit).map(\.id)
        }.value
    }

    // MARK: Items that left the library

    /// How many cards ahead are checked against Photos at once.
    static let vanishedWindow = 200

    /// The saved scan can be days old, and what was deleted in Photos since is most likely the biggest items, right at
    /// the front of the deck. The refresh that takes them out can run for minutes, so the first cards are checked before
    /// the deck opens, until one of them is still there.
    private func dropVanishedFirstCards(of saved: SavedDeck) async {
        while true {
            let ids = await firstCards(of: saved, Self.vanishedWindow)
            guard !ids.isEmpty, let gone = await vanished(ids), !gone.isEmpty else { return }
            libraryNoLongerHolds(Array(gone))
            if gone.count < ids.count { return }
        }
    }

    /// A card's picture could not be loaded. True when the item has really left the library: it is taken out, with those
    /// of `next` that have gone too, and the deck moves on. False: it is still there, or the app cannot tell.
    func cardVanished(_ id: String, next: [String]) async -> Bool {
        guard let gone = await vanished([id] + next), gone.contains(id) else { return false }
        libraryNoLongerHolds(Array(gone))
        return true
    }

    /// Which of these the library no longer has; nil when the app cannot tell. With Photos not ready every answer is
    /// empty, so "none of them exist" counts only when Photos does find other items.
    private func vanished(_ ids: [String]) async -> Set<String>? {
        guard Self.accessState(authorization()) == .full else { return nil }
        let asked = Set(ids)
        let present = await existence(ids)
        if present.isEmpty {
            let others = items.lazy.filter { !asked.contains($0.id) }.prefix(Self.vanishedWindow).map(\.id)
            guard await !existence(Array(others)).isEmpty else { return nil }
        }
        guard Self.accessState(authorization()) == .full else { return nil }
        return asked.subtracting(present)
    }

    // MARK: Decisions

    /// `undoable` shows the 10 second Undo toast for this change. Callers decide: bulk and hiding actions do.
    func addToList(_ ids: [String], undoable: Bool = false) {
        change(ids, undoable: undoable, message: { String(localized: "Added \($0) items to the delete list") }) {
            $0.settingOnList(ids, at: now())
        }
    }

    func keep(_ ids: [String], undoable: Bool = false) {
        change(ids, undoable: undoable, message: { String(localized: "Kept \($0) items") }) {
            $0.settingKept(ids, at: now())
        }
    }

    func takeOff(_ ids: [String], undoable: Bool = false) {
        change(ids, undoable: undoable, message: { String(localized: "Took \($0) items off the delete list") }) {
            $0.clearing(ids)
        }
    }

    /// The item with this id as the library holds it now, or nil when it is gone (deleted in Photos since).
    func item(id: String) -> LibraryItem? { itemsByID[id] }

    /// The Delete button in Preview: adds the item with an Undo, or (when already on the list) takes it off with Undo.
    /// The very first add ever says that nothing is deleted yet, in the same toast.
    func toggleOnListFromViewer(_ id: String) {
        if case .onList? = decisions.decision(for: id) {
            takeOff([id], undoable: true)
            return
        }
        let first = !settings.hasSeenFirstAddMessage
        if first { update { var copy = $0; copy.hasSeenFirstAddMessage = true; return copy } }
        change([id], undoable: true, message: {
            first ? String(localized: "Added to your delete list. Nothing is deleted yet.")
                : String(localized: "Added \($0) items to the delete list")
        }) { $0.settingOnList([id], at: now()) }
    }

    /// Takes items off the kept list, with Undo.
    func takeOffKept(_ ids: [String]) {
        change(ids, undoable: true, message: { String(localized: "Took \($0) items off your kept list") }) {
            $0.clearing(ids)
        }
    }

    /// The first add to the delete list ever also explains that nothing is deleted yet (a notice, no Undo).
    func noteFirstAddIfNeeded() {
        guard !settings.hasSeenFirstAddMessage else { return }
        update { var copy = $0; copy.hasSeenFirstAddMessage = true; return copy }
        offerNotice(message: String(localized: "Added to your delete list. Nothing is deleted yet."))
    }

    /// A deck played the swipe hint; after `SwipeHint.decks` of them it stops.
    func noteSwipeHintPlayed() {
        update { var copy = $0; copy.swipeHintsShown += 1; return copy }
    }

    /// The Delete button on a row: adds the item, or (when it is already on the list) takes it off with Undo.
    /// The very first add ever also explains that nothing is deleted yet.
    func toggleOnList(_ id: String) {
        if case .onList? = decisions.decision(for: id) {
            takeOff([id], undoable: true)
            return
        }
        addToList([id])
        noteFirstAddIfNeeded()
    }

    func restore(_ snapshot: DecisionStore) {
        decisions = snapshot
        refreshDecisionsDerived()
        scheduleSave()
    }

    /// Takes back the last offered change.
    func performUndo() {
        guard let toast = undo else { return }
        clearUndo()
        toast.undoAction?()
    }

    func update(_ change: (AppSettings) -> AppSettings) {
        let before = settings
        settings = change(settings)
        // Only a change of role alters what counts; the other settings never touch the summary.
        if settings.role != before.role { summary = Counting.summarize(items, role: settings.role) }
        scheduleSave()
        restartDeckIfItsSettingsChanged(from: before)
    }

    /// Shows the Undo toast for any reversible action (saving a shortcut, hiding, and so on). The toast stays
    /// 10 seconds, or 20 while VoiceOver is running.
    func offerUndo(message: String, undo action: @escaping @MainActor () -> Void) {
        show(UndoToast.Model(message: message, undoAction: action))
    }

    /// A message with no Undo button, for reassurance that nothing needs taking back.
    func offerNotice(message: String) {
        show(UndoToast.Model(message: message, undoAction: nil))
    }

    private func show(_ toast: UndoToast.Model) {
        undo = toast
        undoTimer?.cancel()
        let duration = voiceOverRunning() ? max(undoDuration, voiceOverDuration) : undoDuration
        undoTimer = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            if self?.undo?.id == toast.id { self?.undo = nil }
        }
    }

    private func change(
        _ ids: [String], undoable: Bool, message: (Int) -> String, _ apply: (DecisionStore) -> DecisionStore
    ) {
        guard !ids.isEmpty else { return }
        let before = decisions
        decisions = apply(before)
        refreshDecisionsDerived()
        scheduleSave()
        guard undoable else { return }
        // Remember what each item was and what this action made it, so Undo only puts back items that
        // still hold the decision this action gave them. Anything changed since is left alone.
        let steps = ids.map { UndoStep(id: $0, before: before.decision(for: $0), after: decisions.decision(for: $0)) }
        offerUndo(message: message(ids.count)) { [weak self] in self?.revert(steps) }
    }

    private struct UndoStep {
        let id: String
        let before: Decision?
        let after: Decision?
    }

    private func revert(_ steps: [UndoStep]) {
        var store = decisions
        for step in steps where itemsByID[step.id] != nil && decisions.decision(for: step.id) == step.after {
            store = store.restoring(step.id, to: step.before)
        }
        decisions = store
        refreshDecisionsDerived()
        scheduleSave()
    }

    private func clearUndo() {
        undoTimer?.cancel()
        undo = nil
    }

    // MARK: Moving to Recently Deleted

    /// Moves the listed items to Recently Deleted. Items that moved are logged and leave the list; the rest stay.
    /// Never retries: the caller decides what to offer next. The list is read again before each request, so an item
    /// taken off meanwhile is not sent; `willSend` runs just before each one that is. With `existence`, what moved is
    /// what that lookup says has left the library, whatever the requests reported, and each request's result is
    /// saved before the next is sent: the person may close the app while iOS is asking.
    func moveToRecentlyDeleted(
        _ listed: [LibraryItem], maxPerRequest: Int = DeletePlanner.maxPerRequest,
        willSend: @escaping @MainActor () -> Void = {}, existence: (@MainActor ([String]) async -> Set<String>)? = nil
    ) async -> DeleteOutcome {
        clearUndo()
        moveInFlight = true
        sentThisMove = []
        recordedThisMove = []
        let reported = await DeletePlanner.run(
            DeletePlanner.batches(listed, maxPerRequest: maxPerRequest), using: deleter,
            stillWanted: { [self] batch in
                if let existence { await recordWhatLeft(of: listed, existence: existence) }
                // Read the list last, right before the request goes out.
                return await stillListed(batch, willSend: willSend)
            })
        var outcome = reported
        if let existence {
            let present = await existence(listed.flatMap(\.memberIDs))
            let left = listed.filter { present.isDisjoint(with: $0.memberIDs) }
            outcome = reported.verified(
                moved: left.filter { sentThisMove.contains($0.id) },
                // Taken off the list meanwhile: not moved, and not something that failed either.
                remaining: deleteListed(listed.filter { !present.isDisjoint(with: $0.memberIDs) }))
            libraryNoLongerHolds(left.map(\.id))
        }
        recordMoved(outcome.moved)
        await flush()
        // iOS has answered and the result is saved: the move is over. The follow-up reconcile can sit behind a
        // running scan, so it is queued, never awaited. The delete flow checks what is gone through PhotoKit itself.
        moveInFlight = false
        queueReconcile()
        return outcome
    }

    /// Logs and saves what earlier requests of this move really moved.
    private func recordWhatLeft(of listed: [LibraryItem], existence: @MainActor ([String]) async -> Set<String>) async {
        let unrecorded = listed.filter { sentThisMove.contains($0.id) && !recordedThisMove.contains($0.id) }
        guard !unrecorded.isEmpty else { return }
        let present = await existence(unrecorded.flatMap(\.memberIDs))
        let left = unrecorded.filter { present.isDisjoint(with: $0.memberIDs) }
        guard !left.isEmpty else { return }
        libraryNoLongerHolds(left.map(\.id))
        recordMoved(left)
        await flush()
    }

    /// Moved items are logged once and leave the list.
    private func recordMoved(_ moved: [LibraryItem]) {
        let new = moved.filter { !recordedThisMove.contains($0.id) }
        guard !new.isEmpty else { return }
        recordedThisMove.formUnion(new.map(\.id))
        log = log.recording(new, at: now())
        decisions = decisions.clearing(new.map(\.id))
        refreshDecisionsDerived()
    }

    private func deleteListed(_ items: [LibraryItem]) -> [LibraryItem] {
        let onList = decisions.onListIDs
        return items.filter { onList.contains($0.id) }
    }

    /// Which of a batch's items are on the delete list right now. They are about to be sent.
    private func stillListed(_ batch: [LibraryItem], willSend: @MainActor () -> Void) -> Set<String> {
        let ids = Set(deleteListed(batch).map(\.id))
        guard !ids.isEmpty else { return [] }
        sentThisMove.formUnion(ids)
        willSend()
        return ids
    }

    /// The person said the items are gone from Recently Deleted. Make Room cannot check that, so it takes their
    /// word: what it moved there until now stops counting (items others added still wait in their Recently
    /// Deleted), with Undo, and the change is saved at once.
    func recentlyDeletedWasEmptied() async {
        let shown = recentlyDeletedWaiting.own
        let before = log
        log = log.emptied(through: now())
        let dropped = before.entries.filter { !log.entries.contains($0) }
        guard !dropped.isEmpty else { return }
        if shown > 0 {
            offerUndo(message: String(localized: "Stopped counting \(shown) items")) { [weak self] in
                guard let self else { return }
                log = log.restoring(dropped)
                Task { await self.flush() }
            }
        }
        await flush()
    }

    /// What waits in Recently Deleted and counts for this person, split by whose Recently Deleted holds it. The
    /// row offers "I deleted them" only while `own` is above zero.
    var recentlyDeletedWaiting: (own: Int, others: Int) {
        _ = itemsVersion
        return log.waiting(now: now(), excludingPresent: presentIDs, role: settings.role)
    }

    /// The delete flow checked with PhotoKit that these items have left the library. Drops them from what the app
    /// shows now, as a reconcile's removal would, so counts are right without waiting for a scan to finish.
    func libraryNoLongerHolds(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        // A run queued behind another has not fetched yet: it will see the library as it is, so it needs no filter.
        scanRuns = scanRuns.enumerated().map { index, run in
            var copy = run
            if index == 0 || run.hasReported { copy.gone.formUnion(ids) }
            return copy
        }
        for id in ids { itemsByID[id] = nil }
        refreshItems()
    }

    // MARK: Settings actions

    /// Scans the whole library again from scratch. What is on screen stays until the scan replaces it.
    func rescanLibrary() async {
        guard access == .full || access == .limited else { return }
        await beginScanning(hasCache: false)
    }

    /// Takes everything off the delete list, with Undo. The items themselves are untouched.
    func clearDeleteList() {
        takeOff(deleteList.map(\.id), undoable: true)
    }

    /// Forgets every item the person kept, with Undo.
    func resetKept() {
        takeOffKept(decisions.keptIDsNewestFirst)
    }

    /// How many items are kept.
    var keptCount: Int { decisions.keptIDsNewestFirst.count }

    // MARK: Persistence

    private func scheduleSave() {
        saveDebounce?.cancel()
        saveDebounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    /// Writes everything now, after any write already in flight.
    func flush() async {
        saveDebounce?.cancel()
        let previous = saveTask
        let task = Task { [weak self] in
            await previous?.value
            await self?.writeAll()
        }
        saveTask = task
        await task.value
    }

    private func writeAll() async {
        await write(decisions, to: decisionsStore, name: Self.decisionsName)
        await write(log, to: logStore, name: Self.deletionsName)
        await write(settings, to: settingsStore, name: Self.settingsName)
    }

    private func write<V: Codable & Sendable>(_ value: V, to store: JSONFileStore<V>, name: String) async {
        // A store whose bad file could not be moved aside is never overwritten.
        guard storesLoaded, !blockedStores.contains(name) else { return }
        do { try await store.save(value) } catch { NSLog("MakeRoom: could not save \(name): \(error)") }
    }

    /// A missing file starts empty. An unreadable one is renamed `.corrupt-<time>` so the user's data is
    /// never overwritten, and the store starts empty.
    private func load<V: Codable & Sendable>(_ store: JSONFileStore<V>, name: String, fallback: V) async -> V {
        do {
            return try await store.load() ?? fallback
        } catch {
            let url = directory.appending(path: name)
            let stamp = Int(now().timeIntervalSince1970)
            var target = URL(fileURLWithPath: url.path + ".corrupt-\(stamp)")
            if FileManager.default.fileExists(atPath: target.path) {
                target = URL(fileURLWithPath: target.path + "-\(UUID().uuidString.prefix(8))")
            }
            do {
                try FileManager.default.moveItem(at: url, to: target)
            } catch {
                blockedStores.insert(name)
                NSLog("MakeRoom: could not move aside unreadable \(name): \(error)")
            }
            return fallback
        }
    }
}

/// Keeps a background task id so the save on leaving the app is allowed to finish.
@MainActor
private final class BackgroundTaskBox {
    var id = UIBackgroundTaskIdentifier.invalid

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Tells the model when the Photos library changes. Unregisters when released.
private final class LibraryChangeObserver: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let onChange: @Sendable () -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }

    func photoLibraryDidChange(_ changeInstance: PHChange) { onChange() }
}
