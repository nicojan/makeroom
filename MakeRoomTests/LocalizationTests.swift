import XCTest
import SwiftUI
@testable import MakeRoom

/// Reads Localizable.xcstrings straight from the source tree (located from this file) and checks the language rules.
final class LocalizationTests: XCTestCase {
    private struct Entry {
        let key: String
        let comment: String?
        let en: [String: Any]?
        let zh: [String: Any]?
    }

    private static let catalogURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("MakeRoom/Resources/Localizable.xcstrings")

    private func entries() throws -> [Entry] {
        let data = try Data(contentsOf: Self.catalogURL)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])
        XCTAssertGreaterThan(strings.count, 100, "the catalog was not read")
        return strings.map { key, value in
            let body = value as? [String: Any] ?? [:]
            let locs = body["localizations"] as? [String: Any] ?? [:]
            return Entry(key: key, comment: body["comment"] as? String,
                         en: locs["en"] as? [String: Any], zh: locs["zh-Hant"] as? [String: Any])
        }.sorted { $0.key < $1.key }
    }

    /// Every string unit under a localization: the plain one, or each plural variant.
    private func units(_ localization: [String: Any]?) -> [(state: String?, value: String)] {
        guard let localization else { return [] }
        func unit(_ dict: [String: Any]) -> (state: String?, value: String)? {
            guard let u = dict["stringUnit"] as? [String: Any], let value = u["value"] as? String else { return nil }
            return (u["state"] as? String, value)
        }
        if let single = unit(localization) { return [single] }
        let plural = (localization["variations"] as? [String: Any])?["plural"] as? [String: Any] ?? [:]
        return plural.values.compactMap { ($0 as? [String: Any]).flatMap(unit) }
    }

    func test_everyKeyHasZhHantTranslation() throws {
        for entry in try entries() {
            let zh = units(entry.zh)
            XCTAssertFalse(zh.isEmpty, "no zh-Hant for \(entry.key)")
            for unit in zh {
                XCTAssertEqual(unit.state, "translated", "zh-Hant not translated: \(entry.key)")
                XCTAssertFalse(unit.value.trimmingCharacters(in: .whitespaces).isEmpty, "empty zh-Hant: \(entry.key)")
            }
        }
    }

    func test_noMainlandTerms() throws {
        let banned = ["視頻", "屏幕", "設置", "相冊", "存儲", "設備", "重置", "示例", "撤銷", "復原", "占用", "質量", "“", "”"]
        for entry in try entries() {
            for unit in units(entry.zh) {
                for term in banned where unit.value.contains(term) {
                    XCTFail("Mainland term \(term) in zh-Hant of \(entry.key): \(unit.value)")
                }
            }
        }
    }

    func test_noEmDashesInEnglish() throws {
        for entry in try entries() {
            XCTAssertFalse(entry.key.contains("—"), "em-dash in key \(entry.key)")
            for unit in units(entry.en) { XCTAssertFalse(unit.value.contains("—"), "em-dash in \(entry.key)") }
        }
    }

    func test_bannedWordsAbsentFromEnglishUI() throws {
        let banned = ["mark", "review", "scope", "organizer", "iCloud only", "RAW"]
        for entry in try entries() {
            let texts = [entry.key] + units(entry.en).map(\.value)
            for text in texts {
                for word in banned {
                    let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b"
                    if text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                        XCTFail("banned word \(word) in English UI text: \(text)")
                    }
                }
            }
        }
    }

    func test_countStringsHavePluralVariants() throws {
        // Numbers that are not a count of things: durations, a position, a size in pixels and a range. They read the
        // same for 1 and for 2, so they have no plural forms to choose between.
        let notCounts: Set<String> = [
            "%lld min", "%lld sec", "Over %lld min", "%lld of %lld", "%@ · %lld of %lld", "%lld × %lld", "%lld to %lld",
        ]
        for entry in try entries() where entry.key.contains("%lld") && !notCounts.contains(entry.key) {
            let plural = (entry.en?["variations"] as? [String: Any])?["plural"] as? [String: Any]
            XCTAssertNotNil(plural?["one"], "no en plural one for \(entry.key)")
            XCTAssertNotNil(plural?["other"], "no en plural other for \(entry.key)")
        }
    }

    // MARK: Copy fixes from the audit

    func test_appleProductAndPlainWordCopy() throws {
        let all = try entries()
        let english = all.flatMap { units($0.en).map(\.value) } + all.map(\.key)
        XCTAssertFalse(english.contains { $0.contains("Live photo") }, "Apple writes Live Photo")
        XCTAssertFalse(english.contains { $0.contains("&") }, "VoiceOver reads & awkwardly; write and")
        XCTAssertFalse(english.contains { $0.contains("recoverable") }, "plain words: you can get them back")
        XCTAssertTrue(english.contains("Check and delete"))
        XCTAssertTrue(english.contains("Live Photo"))
    }

    func test_voiceOverJoinKeyIsCommentedAndUsesChineseComma() throws {
        let join = try XCTUnwrap(try entries().first { $0.key == "%@. %@" })
        XCTAssertFalse((join.comment ?? "").isEmpty, "explain what the join is for")
        XCTAssertEqual(units(join.zh).first?.value, "%1$@，%2$@")
    }

    func test_appleZhTwTermsAreUsedVerbatim() throws {
        let all = try entries()
        let zh = all.flatMap { units($0.zh).map(\.value) }.joined(separator: "\n")
        for term in ["允許完整取用", "最近刪除", "共享的圖庫", "更多項目", "喜好項目", "原況照片", "行動數據", "打開「設定」", "不允許"] {
            XCTAssertTrue(zh.contains(term), "zh-Hant never uses \(term)")
        }
    }

    /// The Home Screen and Settings call the app 照片空間, so Chinese text must too. Photos' own files (iOS 18.6 and 27.2)
    /// say 共享的圖庫 everywhere.
    func test_chineseUsesTheAppsChineseNameAndApplesSharedLibraryName() throws {
        for entry in try entries() {
            for unit in units(entry.zh) {
                XCTAssertFalse(unit.value.contains("Make Room"), "say 照片空間: \(unit.value)")
                XCTAssertFalse(unit.value.contains("共享圖庫"), "Apple says 共享的圖庫: \(unit.value)")
                XCTAssertFalse(unit.value.contains("共享的圖庫的"), "two 的 in a row: \(unit.value)")
            }
        }
    }

    /// From iOS 26 Photos has a Collections tab, and Utilities sits only there. Earlier Photos is one long page.
    @MainActor
    func test_getSpaceBackStepsMatchThePhotosAppOfEachIOS() throws {
        let newer = GetSpaceBackSteps.steps(photosHasCollectionsTab: true)
        let older = GetSpaceBackSteps.steps(photosHasCollectionsTab: false)
        XCTAssertEqual(newer.count, older.count)
        XCTAssertEqual(newer[1], "Tap Collections, scroll down to Utilities, then tap Recently Deleted.")
        XCTAssertEqual(older[1], "Scroll down to Utilities, then tap Recently Deleted.")
        let all = try entries()
        func zh(_ key: String) -> String { units(all.first { $0.key == key }?.zh).first?.value ?? "" }
        for word in ["「選集」", "「更多項目」", "「最近刪除」"] {
            XCTAssertTrue(zh("Tap Collections, scroll down to Utilities, then tap Recently Deleted.").contains(word), word)
        }
        XCTAssertTrue(zh("Scroll down to Utilities, then tap Recently Deleted.").contains("「更多項目」"))
        // The lock's button, in Photos' own words (PXContentPrivacyAuthenticationRequiredUnlockButtonTitleAlbum).
        for steps in [newer, older] {
            XCTAssertEqual(steps[2], "If you see View Album, tap it. Then unlock with Face ID or your passcode.")
        }
        XCTAssertTrue(zh("If you see View Album, tap it. Then unlock with Face ID or your passcode.").contains("「檢視相簿」"))
    }

    /// Read from the real alert in the iOS 27.2 and 18.6 Simulators (PermissionAlertLabelsUITests keeps this true), top
    /// to bottom. The Welcome picture draws exactly these, so a parent can match it to the alert.
    func test_permissionPictureUsesTheRealAlertLabels() throws {
        let all = try entries()
        func values(_ key: String, _ localization: KeyPath<Entry, [String: Any]?>) throws -> [String] {
            let entry = try XCTUnwrap(all.first { $0.key == key }, "no key \(key)")
            return units(entry[keyPath: localization]).map(\.value)
        }
        let real: [(key: String, zh: String)] = [
            ("Select Photos", "選取照片"), ("Allow Full Access", "允許完整取用"), ("Don’t Allow", "不允許"),
            // iOS 18 to 25 word the first button this way (the iOS 18.6 prompt and its TCC strings, Ruling 66).
            ("Limit Access…", "限制取用⋯"),
        ]
        for item in real {
            XCTAssertEqual(try values(item.key, \.en), [item.key])
            XCTAssertEqual(try values(item.key, \.zh), [item.zh], "zh-Hant of \(item.key)")
        }
        let zh = all.flatMap { units($0.zh).map(\.value) }
        XCTAssertFalse(zh.contains { $0.contains("允許完整取用權") }, "the alert says 允許完整取用, not ...權")
        // Settings › 隱私權與安全性 › 照片 › [app] names the option 完整取用權限 (read on iOS 27.2.1, Ruling 50).
        XCTAssertTrue(zh.contains { $0.contains("再選擇「完整取用權限」") }, "the access help names the Settings option exactly")
        XCTAssertFalse(zh.contains { $0.contains("選擇照片") }, "the alert says 選取照片")
        let tapLine = try values("Tap Allow Full Access", \.zh)
        XCTAssertEqual(tapLine, ["請點「允許完整取用」"])
    }
}
