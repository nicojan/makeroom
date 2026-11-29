import Testing
import Foundation
@testable import MakeRoomCore

private func tempDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("makeroom-tests-\(UUID().uuidString)")
}

@Test func test_fileStoreRoundTripAndMissingFileIsNil() async throws {
    let directory = tempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("nested/decisions.json")
    let store = JSONFileStore<DecisionStore>(url: url)

    #expect(try await store.load() == nil)
    let value = DecisionStore.empty.settingOnList(["a"], at: day(2026, 1, 1)).settingKept(["b"], at: day(2026, 2, 1))
    try await store.save(value)
    #expect(try await store.load() == value)

    let second = value.clearing(["a"])
    try await store.save(second)
    #expect(try await JSONFileStore<DecisionStore>(url: url).load() == second)
}

@Test func test_fileStoreThrowsOnCorruptFile() async throws {
    let directory = tempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("bad.json")
    try Data("not json".utf8).write(to: url)
    await #expect(throws: (any Error).self) { try await JSONFileStore<DecisionStore>(url: url).load() }
}

@Test func test_settingsRoundTripAndDefaults() async throws {
    let directory = tempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = JSONFileStore<AppSettings>(url: directory.appendingPathComponent("settings.json"))
    var settings = AppSettings()
    #expect(settings.skipFavouritesInDecks && !settings.autoplayOnCellular)
    settings.planBytes = AppSettings.planTiers[1]
    settings.savedShortcuts = [SavedShortcut(name: "Big videos", query: ItemQuery())]
    try await store.save(settings)
    #expect(try await store.load() == settings)
    #expect(AppSettings.planTiers == [50_000_000_000, 200_000_000_000, 2_000_000_000_000, 6_000_000_000_000, 12_000_000_000_000])
}

@Test func test_settingsDecodeToleratesMissingKeys() throws {
    let decoded = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
    #expect(decoded == AppSettings())
}
