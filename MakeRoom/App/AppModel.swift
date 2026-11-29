import Foundation
import MakeRoomCore
import Observation
import Photos

enum AccessState: Equatable { case notDetermined, full, limited, denied }

/// Everything the screens read and change: the library, the user's decisions, settings, and the scan.
@Observable @MainActor
final class AppModel {
    private(set) var items: [LibraryItem] = []
    private(set) var decisions: DecisionStore = .empty
    private(set) var log: DeletionLog = .empty
    private(set) var settings = AppSettings()
    private(set) var access: AccessState
    private(set) var scan: (done: Int, total: Int, running: Bool) = (0, 0, false)
    private(set) var summary: LibrarySummary
    private(set) var deleteList: [LibraryItem] = []
    private(set) var deleteListTally: Tally = .zero
    private(set) var undo: UndoToast.Model?

    /// Runs once, after the first scan or reconcile finishes. Debug builds use it for UI test setup.
    @ObservationIgnored var afterFirstScan: (@MainActor (AppModel) -> Void)?

    @ObservationIgnored private let scanner: any LibraryScanning
    @ObservationIgnored private let deleter: any AssetDeleting
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let authorization: @Sendable () -> PHAuthorizationStatus
    @ObservationIgnored private let requestAuthorization: @Sendable () async -> PHAuthorizationStatus
    @ObservationIgnored private let watchesLibrary: Bool
    @ObservationIgnored private let undoDuration: Duration
    @ObservationIgnored private let decisionsStore: JSONFileStore<DecisionStore>
    @ObservationIgnored private let logStore: JSONFileStore<DeletionLog>
    @ObservationIgnored private let settingsStore: JSONFileStore<AppSettings>

    @ObservationIgnored private var itemsByID: [String: LibraryItem] = [:]
    @ObservationIgnored private var blockedStores: Set<String> = []
    @ObservationIgnored private var started = false
    @ObservationIgnored private var firstScanDone = false
    @ObservationIgnored private var activeRuns = 0
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var saveDebounce: Task<Void, Never>?
    @ObservationIgnored private var reconcileDebounce: Task<Void, Never>?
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
        watchesLibrary: Bool = true,
        undoDuration: Duration = .seconds(10)
    ) {
        self.scanner = scanner
        self.deleter = deleter
        directory = storeDirectory
        self.now = now
        self.authorization = authorization
        self.requestAuthorization = requestAuthorization
        self.watchesLibrary = watchesLibrary
        self.undoDuration = undoDuration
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
        default: .denied
        }
    }

    // MARK: Lifecycle

    /// Loads the saved stores and cached items, then reconciles (or scans from scratch when there is no cache).
    func start() async {
        guard !started else { return }
        started = true
        decisions = await load(decisionsStore, name: Self.decisionsName, fallback: .empty)
        log = await load(logStore, name: Self.deletionsName, fallback: .empty)
        settings = await load(settingsStore, name: Self.settingsName, fallback: AppSettings())
        let cached = await scanner.cached()
        itemsByID = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        refreshItems()
        await beginScanning(hasCache: !cached.isEmpty)
    }

    func requestAccess() async {
        access = Self.accessState(await requestAuthorization())
        guard access == .full else { return }
        await beginScanning(hasCache: !itemsByID.isEmpty)
    }

    /// Called when the app returns to the foreground.
    func appDidBecomeActive() { scheduleReconcile() }

    /// Called when the app leaves the foreground: nothing should wait on the debounce.
    func appDidEnterBackground() { Task { await flush() } }

    private func beginScanning(hasCache: Bool) async {
        access = Self.accessState(authorization())
        guard access != .notDetermined else { return }
        startWatching()
        if hasCache {
            await consume(await scanner.reconcile(), visible: false)
        } else {
            await consume(await scanner.fullScan(), visible: true)
        }
    }

    // MARK: Scanning

    func reconcileNow() async {
        guard access != .notDetermined else { return }
        await consume(await scanner.reconcile(), visible: false)
    }

    private func scheduleReconcile() {
        guard started else { return }
        reconcileDebounce?.cancel()
        reconcileDebounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.reconcileNow()
        }
    }

    private func startWatching() {
        guard watchesLibrary, observer == nil else { return }
        observer = LibraryChangeObserver { [weak self] in
            Task { @MainActor in self?.scheduleReconcile() }
        }
    }

    private func consume(_ events: AsyncStream<ScanEvent>, visible: Bool) async {
        activeRuns += 1
        if visible { scan = (0, 0, true) }
        var reportedTotal: Int?
        var finished = false
        var received = 0
        for await event in events {
            switch event {
            case .started(let total):
                reportedTotal = total
                if visible { scan = (0, total, true) }
            case .batch(let batch):
                received += batch.count
                for item in batch { itemsByID[item.id] = item }
                if visible { scan = (received, max(scan.total, received), true) }
                refreshItems()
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
        activeRuns -= 1
        if visible { scan = (scan.done, scan.total, false) }
        guard finished else { return }
        await pruneAfterScan(reportedTotal: reportedTotal)
        if !firstScanDone {
            firstScanDone = true
            afterFirstScan?(self)
        }
    }

    /// Drops decisions, log entries and items for things the library no longer has. Only ever with a
    /// completed scan's ID set, and never an empty set unless that scan itself reported a total of zero.
    private func pruneAfterScan(reportedTotal: Int?) async {
        guard let existing = await scanner.existingIDs() else { return }
        guard !existing.isEmpty || reportedTotal == 0 else { return }
        decisions = decisions.pruned(existing: existing)
        log = log.current(now: now(), existingIDs: existing)
        for id in itemsByID.keys where !existing.contains(id) { itemsByID[id] = nil }
        refreshItems()
        scheduleSave()
    }

    // MARK: Derived state

    private func refreshItems() {
        items = Array(itemsByID.values)
        refreshDerived()
    }

    private func refreshDerived() {
        summary = Counting.summarize(items, role: settings.role)
        deleteList = DeletePlanner.listedItems(items: items, decisions: decisions)
        deleteListTally = deleteList.reduce(Tally.zero) { $0.adding($1) }
    }

    // MARK: Decisions

    func addToList(_ ids: [String]) {
        change(ids, message: { String(localized: "Added \($0) items to the delete list") }) {
            $0.settingOnList(ids, at: now())
        }
    }

    func keep(_ ids: [String]) {
        change(ids, message: { String(localized: "Kept \($0) items") }) { $0.settingKept(ids, at: now()) }
    }

    func takeOff(_ ids: [String]) {
        change(ids, message: { String(localized: "Took \($0) items off the delete list") }) { $0.clearing(ids) }
    }

    func restore(_ snapshot: DecisionStore) {
        decisions = snapshot
        refreshDerived()
        scheduleSave()
    }

    /// Takes back the last bulk change.
    func performUndo() {
        guard let toast = undo else { return }
        restore(toast.snapshot)
        clearUndo()
    }

    func update(_ change: (AppSettings) -> AppSettings) {
        settings = change(settings)
        refreshDerived()
        scheduleSave()
    }

    /// A bulk change (two or more items) offers an undo; a single item does not.
    private func change(_ ids: [String], message: (Int) -> String, _ apply: (DecisionStore) -> DecisionStore) {
        guard !ids.isEmpty else { return }
        let before = decisions
        decisions = apply(before)
        refreshDerived()
        scheduleSave()
        if ids.count > 1 { offerUndo(UndoToast.Model(message: message(ids.count), snapshot: before)) }
    }

    private func offerUndo(_ model: UndoToast.Model) {
        undo = model
        undoTimer?.cancel()
        let duration = undoDuration
        undoTimer = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            if self?.undo?.id == model.id { self?.undo = nil }
        }
    }

    private func clearUndo() {
        undoTimer?.cancel()
        undo = nil
    }

    // MARK: Moving to Recently Deleted

    /// Moves the listed items to Recently Deleted. Items that moved are logged and leave the list; the rest stay.
    /// Never retries: the caller decides what to offer next.
    func moveToRecentlyDeleted(_ listed: [LibraryItem]) async -> DeleteOutcome {
        clearUndo()
        let outcome = await DeletePlanner.run(DeletePlanner.batches(listed), using: deleter)
        if !outcome.moved.isEmpty {
            log = log.recording(outcome.moved, at: now())
            decisions = decisions.clearing(outcome.moved.map(\.id))
            refreshDerived()
        }
        await flush()
        // Do not trust the outcome alone: ask the library what is really still there.
        await reconcileNow()
        await flush()
        return outcome
    }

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
        guard !blockedStores.contains(name) else { return }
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
