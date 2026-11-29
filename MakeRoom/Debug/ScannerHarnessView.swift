#if DEBUG && targetEnvironment(simulator)
import MakeRoomCore
import SwiftUI

/// Runs one scanner or deleter scenario against the seeded Simulator library and shows a result label.
struct ScannerHarnessView: View {
    let scenario: String
    @State private var result = "RUNNING"

    var body: some View {
        Text(result)
            .accessibilityIdentifier("harness.result")
            .task { result = await run() }
    }

    private func run() async -> String {
        let ids = await TestLibrarySeeder.trackedIDs()
        do {
            switch scenario {
            case "reconcile": return try await reconcileScenario(ids: ids)
            case "delete": return try await deleteScenario(ids: ids)
            case "cancel": return try await cancelScenario(ids: ids)
            default: return "FAIL unknown scenario \(scenario)"
            }
        } catch {
            return "FAIL \(error)"
        }
    }

    private func reconcileScenario(ids: [String]) async throws -> String {
        guard let target = ids.first(where: { PhotoDeleter.existing(among: [$0]).count == 1 }) else {
            return "FAIL nothing seeded"
        }
        let scanner = LibraryScanner(cacheURL: AppSupport.directory.appending(path: "harness-cache.json"))
        for await _ in await scanner.fullScan() {}
        guard await scanner.existingIDs()?.contains(target) == true else { return "FAIL scan missed target" }
        try await PhotoDeleter().delete(ids: [target])
        var removed: [String] = []
        for await event in await scanner.reconcile() {
            if case .removed(let list) = event { removed += list }
        }
        let existing = await scanner.existingIDs() ?? []
        let others = Set(ids).subtracting([target])
        let keptOthers = PhotoDeleter.existing(among: Array(others)) == others && others.isSubset(of: existing)
        let gone = !existing.contains(target)
        return removed == [target] && gone && keptOthers
            ? "PASS removed=1" : "FAIL removed=\(removed) gone=\(gone) keptOthers=\(keptOthers)"
    }

    private func deleteScenario(ids: [String]) async throws -> String {
        let live = ids.filter { PhotoDeleter.existing(among: [$0]).count == 1 }
        guard live.count >= 2 else { return "FAIL need two seeded assets" }
        let doomed = Array(live.prefix(2))
        let others = Array(live.dropFirst(2))
        try await PhotoDeleter().delete(ids: doomed)
        let left = PhotoDeleter.existing(among: doomed)
        let kept = PhotoDeleter.existing(among: others)
        return left.isEmpty && kept.count == others.count
            ? "PASS deleted=2 kept=\(kept.count)" : "FAIL stillPresent=\(left.count) kept=\(kept.count)/\(others.count)"
    }

    /// The tester refuses the system prompt: expect `.cancelled` and every asset still present.
    private func cancelScenario(ids: [String]) async throws -> String {
        let live = ids.filter { PhotoDeleter.existing(among: [$0]).count == 1 }
        guard !live.isEmpty else { return "FAIL need seeded assets" }
        do {
            try await PhotoDeleter().delete(ids: live)
            return "FAIL delete went through"
        } catch DeleteError.cancelled {
            let kept = PhotoDeleter.existing(among: live)
            return kept.count == live.count ? "PASS cancelled kept=\(kept.count)" : "FAIL kept=\(kept.count)/\(live.count)"
        }
    }
}
#endif
