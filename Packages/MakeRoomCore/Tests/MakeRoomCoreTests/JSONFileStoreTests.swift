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

@Test func test_fileStoreKeepsFractionalSeconds() async throws {
    let directory = tempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = JSONFileStore<DecisionStore>(url: directory.appendingPathComponent("d.json"))
    let value = DecisionStore.empty.settingKept(["a"], at: Date())
    try await store.save(value)
    #expect(try await store.load() == value)
}

private let shortcutFixture = """
{"id":"11111111-2222-3333-4444-555555555555","name":"Big videos","query":{"library":"shared","show":"videos","date":{"lastDays":{"_0":30}},"minBytes":1000,"minDuration":60,"addedBy":"me","favourites":"exclude","stored":"cloudOnly","status":"showKept","sort":"dateNewest","grouping":{"month":{"heaviestFirst":true}}}}
"""

@Test func test_savedShortcutFormatIsPinned() throws {
    let decoded = try JSONDecoder().decode(SavedShortcut.self, from: Data(shortcutFixture.utf8))
    var expected = ItemQuery()
    expected.library = .shared; expected.show = .videos; expected.date = .lastDays(30)
    expected.minBytes = 1000; expected.minDuration = 60; expected.addedBy = .me
    expected.favourites = .exclude; expected.stored = .cloudOnly; expected.status = .showKept
    expected.sort = .dateNewest; expected.grouping = .month(heaviestFirst: true)
    #expect(decoded.name == "Big videos")
    #expect(decoded.query == expected)
}

@Test func test_queryDecodeToleratesMissingFieldsAndUnknownValues() throws {
    let json = #"{"library":"shared","sort":"somethingNew","date":{"nextWeek":{}}}"#
    let decoded = try JSONDecoder().decode(ItemQuery.self, from: Data(json.utf8))
    var expected = ItemQuery()
    expected.library = .shared
    #expect(decoded == expected)
}

@Test func test_settingsWithMalformedShortcutKeepsTheRest() throws {
    let json = """
    {"planBytes":200000000000,"autoplayOnCellular":true,"savedShortcuts":[\(shortcutFixture),{"id":"bad","name":5},{"name":"no id"}]}
    """
    let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    #expect(decoded.planBytes == 200_000_000_000)
    #expect(decoded.autoplayOnCellular)
    #expect(decoded.savedShortcuts.map(\.name) == ["Big videos"])
}
