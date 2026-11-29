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
        let gone = await scanner.existingIDs()?.contains(target) == false
        return removed == [target] && gone ? "PASS removed=1" : "FAIL removed=\(removed) gone=\(gone)"
    }

    private func deleteScenario(ids: [String]) async throws -> String {
        let live = ids.filter { PhotoDeleter.existing(among: [$0]).count == 1 }
        guard live.count >= 2 else { return "FAIL need two seeded assets" }
        let doomed = Array(live.prefix(2))
        try await PhotoDeleter().delete(ids: doomed)
        let left = PhotoDeleter.existing(among: doomed)
        return left.isEmpty ? "PASS deleted=2" : "FAIL still present=\(left.count)"
    }
}
#endif
