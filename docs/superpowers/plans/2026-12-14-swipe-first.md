# Swipe First Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** After Photos access, the app opens straight onto a deck; the Biggest list, the tab bar and Home as a tab go; everything else is one labelled tap away; colour and small moments of delight; kept items come back after a year.

**Architecture:** `RootView` shows a new `MainDeckScreen` (a generalised `DeckCover`) instead of the `TabView`. `AppModel` owns the current `DeckLaunch`, built from a persisted `SavedDeck`. Two sheets hang off the deck's header: `DeckChooserSheet` (from today's `OneByOneHome`) and `YourSpaceSheet` (from today's `HomeView`). Pure rules (keep expiry, saved deck, delete milestones) live in MakeRoomCore with Swift Testing tests.

**Tech Stack:** SwiftUI, Swift 6, iOS 18+, XCTest/XCUITest, Swift Testing (MakeRoomCore), String Catalogs, xcodegen.

**Spec:** `docs/superpowers/specs/2026-12-14-swipe-first-design.md` (read it first; it overrides this plan on any conflict). Project rules: `CLAUDE.md`. Main design (revision 3, still valid outside the parts the spec replaces): `docs/superpowers/specs/2026-11-28-makeroom-design.md`. History of every layout rule cited below: `docs/superpowers/notes/2026-11-29-build-rulings.md`.

## Global Constraints

- iOS 18+, iPhone only, SwiftUI, Swift 6, no third-party dependencies, no analytics, no network code.
- Plain words; labelled buttons; body 17 pt; controls ≥ 44 pt; Dynamic Type through AX5; dark mode; Reduce Motion; VoiceOver.
- Never "mark", "review", "organizer", "scope" in the UI. New English copy exactly as the spec's Words table.
- Two languages: every new string in `MakeRoom/Resources/Localizable.xcstrings` (or wherever the catalog lives; find it) with zh-Hant in Taiwan Mandarin, the spec's Words table values; edit the catalog from Python keeping key order; plurals as catalog variants; no sentence concatenation. `python3 scripts/check-strings.py` must pass.
- Nothing is ever deleted without the delete list plus two confirmations. Delete list, confirmations, Done, Recently Deleted flows are not changed.
- Device safety: `python3 scripts/check-device-locks.py` must pass; never loosen `DeviceGuard`; device tests never swipe, Keep or Delete. `MakeRoomDeviceUITests` compiles `MakeRoom/App/AXID.swift`, so AXID renames must be mirrored there.
- Tests: `scripts/test.sh core|unit|ui|all [only-testing-id]`. Never two `scripts/test.sh` runs at once (check `pgrep -fl "scripts/test.sh|MakeRoom.xcodeproj"` first). Deck UI tests that read the deck after a Delete use `SeededLaunch.deckDelete`.
- Colour: system hues only (`.orange` Biggest first, `.purple` Biggest videos, `.pink` Surprise me, `.green` By year / a period); text on a tint stays `.primary`; no gradients; Delete red, Keep blue.
- Commits: `<type>: <description>`, stage named paths only (never `-A`), end with the `Claude-Session:` line the controller gives you. Markdown never hard-wrapped.

## Review Focus

- A first launch during the first scan of a large library: the deck opens with "Still finding your biggest items…" and cards arrive; nothing jumps under the finger when the scan ends (Ruling 61). Pinned by Task 2's first-run UI test.
- A saved deck that no longer has anything (a period fully decided, a library with no videos): launch falls back to Biggest first instead of an empty deck. Pinned by Task 1's `SavedDeck` fallback test and Task 2's launch test.
- The delete control appearing after the first Delete must not move Delete/Keep (Ruling 62) and must not take a quick second tap meant for Delete. Pinned by Task 3's "held still" UI test.
- Largest accessibility size and iPhone SE: header (Menu, deck button, Undo) never truncates or pushes off screen (Rulings 61, 64, 65); the scrolling layout keeps every control reachable. Pinned by Task 6's AccessibilityXXXL test and the SE tour.
- A keep exactly 365 days old, and an undo within a deck after expiry pruning: expiry never drops an `onList` decision, and a keep made today is never expired. Pinned by Task 1's boundary tests.

---

### Task 1: Core rules: keeps expire after a year, the saved deck, delete milestones

**Files:**
- Modify: `Packages/MakeRoomCore/Sources/MakeRoomCore/Decisions/DecisionStore.swift`
- Modify: `Packages/MakeRoomCore/Sources/MakeRoomCore/Settings/AppSettings.swift` (property, `CodingKeys` if explicit, tolerant decode)
- Create: `Packages/MakeRoomCore/Sources/MakeRoomCore/Deck/SavedDeck.swift`
- Create: `Packages/MakeRoomCore/Sources/MakeRoomCore/Decisions/DeleteMilestone.swift`
- Modify: `MakeRoom/App/AppModel.swift:178` (apply expiry after loading decisions)
- Test: `Packages/MakeRoomCore/Tests/MakeRoomCoreTests/DecisionStoreTests.swift`, new `SavedDeckTests.swift`, new `DeleteMilestoneTests.swift`

**Interfaces:**
- Produces: `DecisionStore.keepLifetimeDays: Int` (= 365); `func expiringKeeps(now: Date, calendar: Calendar) -> DecisionStore` (drops `.kept(since:)` entries whose `since` is on or before `now` minus 365 days by the calendar; never touches `.onList`).
- Produces: `public enum SavedDeck: Codable, Hashable, Sendable { case biggestFirst, biggestVideos, surprise, period(PeriodKey) }` with `static let firstLaunch: SavedDeck = .biggestFirst`; `func kind(seed: UInt64) -> DeckKind` (`.biggestVideos` → `.biggestFirst`; surprise → `.surprise(seed:)`); `var videosOnly: Bool` (true only for `.biggestVideos`); `func orFallback(hasItems: Bool) -> SavedDeck` (returns `.biggestFirst` when `hasItems` is false, else self).
- Produces: `AppSettings.lastDeck: SavedDeck?` (nil = first launch), decoded with `decodeIfPresent`, unreadable value → nil.
- Produces: `public enum DeleteMilestone { static func crossed(from old: Int64, to new: Int64) -> Int64? }`: milestones are 100 MB…900 MB (decimal, 100_000_000 steps) then every whole 1 GB (1_000_000_000); returns the highest milestone `m` with `old < m <= new`, nil when none or `new <= old`.

- [ ] **Step 1: Write the failing tests**

```swift
// DecisionStoreTests
@Test func keepsOlderThanAYearExpire() {
    let cal = Calendar(identifier: .gregorian)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let old = cal.date(byAdding: .day, value: -365, to: now)!
    let recent = cal.date(byAdding: .day, value: -364, to: now)!
    let store = DecisionStore.empty.settingKept(["a"], at: old).settingKept(["b"], at: recent).settingOnList(["c"], at: old)
    let pruned = store.expiringKeeps(now: now, calendar: cal)
    #expect(pruned.decision(for: "a") == nil)
    #expect(pruned.decision(for: "b") == .kept(since: recent))
    #expect(pruned.decision(for: "c") == .onList(since: old))
    #expect(DecisionStore.empty.settingKept(["d"], at: now).expiringKeeps(now: now, calendar: cal).decision(for: "d") != nil)
}
// SavedDeckTests
@Test func savedDeckRoundTripsAndOldSettingsLoad() throws {
    var s = AppSettings(); s.lastDeck = .period(/* any PeriodKey from Fixtures */)
    let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
    #expect(back.lastDeck == s.lastDeck)
    #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).lastDeck == nil)
}
@Test func biggestVideosIsBiggestFirstWithVideosOnly() {
    #expect(SavedDeck.biggestVideos.kind(seed: 1) == .biggestFirst)
    #expect(SavedDeck.biggestVideos.videosOnly && !SavedDeck.biggestFirst.videosOnly)
    #expect(SavedDeck.surprise.kind(seed: 7) == .surprise(seed: 7))
    #expect(SavedDeck.surprise.orFallback(hasItems: false) == .biggestFirst)
    #expect(SavedDeck.surprise.orFallback(hasItems: true) == .surprise)
}
// DeleteMilestoneTests
@Test func milestones() {
    #expect(DeleteMilestone.crossed(from: 0, to: 50_000_000) == nil)
    #expect(DeleteMilestone.crossed(from: 90_000_000, to: 120_000_000) == 100_000_000)
    #expect(DeleteMilestone.crossed(from: 950_000_000, to: 1_200_000_000) == 1_000_000_000)
    #expect(DeleteMilestone.crossed(from: 1_900_000_000, to: 2_100_000_000) == 2_000_000_000)
    #expect(DeleteMilestone.crossed(from: 0, to: 3_500_000_000) == 3_000_000_000)
    #expect(DeleteMilestone.crossed(from: 2_100_000_000, to: 1_500_000_000) == nil)
    #expect(DeleteMilestone.crossed(from: 1_000_000_000, to: 1_500_000_000) == nil)
}
```

- [ ] **Step 2: Run** `scripts/test.sh core` — expect compile failure / failing tests.
- [ ] **Step 3: Implement** the four Produces above.
- [ ] **Step 4: Apply expiry** in `AppModel` right after decisions load (line ~178): `decisions = decisions.expiringKeeps(now: Date(), calendar: .current)`, and schedule a save if it changed. Add `AppModelTests` case if `AppModelTests` already has a way to inject loaded decisions; otherwise the core tests suffice.
- [ ] **Step 5: Run** `scripts/test.sh core` then `scripts/test.sh unit` — both green.
- [ ] **Step 6: Commit** `feat: keeps expire after a year; saved deck and delete milestones in core`.

---

### Task 2: The deck is the root screen; Menu → Your space; deck button → Choose what to look at

**Files:**
- Modify: `MakeRoom/App/RootView.swift` (`.full` shows `MainDeckScreen()`; no `TabView`)
- Modify: `MakeRoom/App/AppModel.swift` (drop `AppTab`, `selectedTab`, `showBiggest`, `pendingBiggestQuery`, `pendingDeck`, `takePendingDeck`, `takePendingBiggestQuery`, `saveShortcut`, wins computation if nothing else reads it; add the current-deck API below; first run path at line ~197 sets the deck instead of `startDeck`)
- Modify → rename: `MakeRoom/Features/OneByOne/DeckCover.swift` → `MainDeckScreen.swift` (type `MainDeckScreen`, no `launch`/`onLeave`/`onRelaunch` parameters; reads `app.currentDeck`; rebuilds its `DeckModel` when `app.currentDeck.id` changes)
- Create: `MakeRoom/Features/OneByOne/DeckChooserSheet.swift` (from `OneByOneHome.swift`, which is deleted; reuse `PeriodList.swift`)
- Create: `MakeRoom/Features/Home/YourSpaceSheet.swift` (from `HomeView.swift`, which is deleted; keep `HeadlineCard`, `LibraryRows`, `RoleQuestion`, `RecentlyDeletedRow`, `GetSpaceBackSteps` if Home used it, reassurance line; add "Things you kept" → `KeptListView` and "Settings" → `SettingsView` rows)
- Delete: `MakeRoom/Features/Biggest/BiggestView.swift`, `MoreOptionsSheet.swift`, `FilterChips.swift`, `FilterChipLogic.swift`, `ShowAndDateMenus.swift`, `RunningTotalBar.swift`, `BiggestChoices.swift`, `BiggestResults.swift` (check each is unused first; keep anything the delete list, Kept list, Preview or Settings still use), `MakeRoom/Features/Home/WinsSection.swift`, the Start here card; move `ItemRow`, `Thumbnail`, `ThumbnailWindow`, `RowText` to `MakeRoom/Features/Shared/`.
- Modify: `MakeRoom/App/AXID.swift` and `MakeRoomDeviceUITests/*` (mirror any AXID change), `project.yml` only if sources need it (`xcodegen generate`).
- Test: `MakeRoomUITests/ShellUITests.swift`, `LaunchUITests.swift`, `HomeUITests.swift` (becomes Your space tests), delete `BiggestUITests.swift` and `MakeRoomTests/BiggestLogicTests.swift` parts that test deleted code; `MakeRoomTests/AppModelTests.swift`.

**Interfaces:**
- Consumes: `SavedDeck`, `AppSettings.lastDeck` (Task 1).
- Produces on `AppModel`: `private(set) var currentDeck: DeckLaunch`; `func chooseDeck(_ saved: SavedDeck)` (builds a new `DeckLaunch` with a fresh `id`, `options.videosOnly = saved.videosOnly`, `skipFavourites` from settings, library from `BiggestDefaults.library(...)`, saves `settings.lastDeck`); on start, `currentDeck` from `settings.lastDeck ?? .firstLaunch`, with `orFallback(hasItems:)` once items are known (a period with no items left).
- Produces AXIDs: `deck.menu`, `deck.chooser` (the deck button; its label is the deck name), `chooser.sheet`, `chooser.biggestFirst`, `chooser.biggestVideos`, `chooser.surprise`, `chooser.year.<yyyy>`, `chooser.month.<yyyy-mm>`, `chooser.skipFavourites`, `chooser.kept`, `yourSpace.sheet`, `yourSpace.kept`, `yourSpace.settings`, `yourSpace.close`. Remove `deck.close`, tab AXIDs, Biggest/Home-row AXIDs.
- `DeckTitle.text(_:)` gains the Biggest videos name: a `DeckLaunch` with `.biggestFirst` and `videosOnly` reads "Biggest videos".

- [ ] **Step 1: Write the failing UI tests** in `ShellUITests`:
  - `testLaunchOpensOnACard`: seeded launch → `deck.screen` exists within 30 s, no tab bar (`app.tabBars.count == 0`), `deck.menu` and `deck.chooser` hittable, `deck.chooser` label contains "Biggest first".
  - `testMenuOpensYourSpaceWithKeptAndSettings`: tap `deck.menu` → `yourSpace.sheet`; `yourSpace.kept` and `yourSpace.settings` exist; Settings opens `SettingsView`'s screen marker; closing returns to the same card (position label unchanged).
  - `testChoosingADeckChangesItInPlaceAndIsRemembered`: tap `deck.chooser` → `chooser.sheet`; tap `chooser.surprise` → sheet gone, chooser label contains "Surprise me"; `app.terminate()`, relaunch with the same seed arguments minus any reset flag → label contains "Surprise me".
  - `testFirstRunEndsOnTheDeck` (adapt the existing first-run test in `LaunchUITests`/`WelcomeUITests`): after the grant the deck shows; while scanning the caption reads "Still finding your biggest items…" (`deck.position` label) — this caption itself lands in Task 3; assert only the deck here.
- [ ] **Step 2: Run** `scripts/test.sh ui MakeRoomUITests/ShellUITests` — fails.
- [ ] **Step 3: Implement** the files above. Header: `[Menu]` left (`Label("Menu", systemImage: "line.3.horizontal")`), deck button centre (`Button` with the deck name + `chevron.down`, the position text as a `.caption` second line, `AXID.deckPosition` kept on that caption so `positionIndex` helpers keep working), Undo right. Keep `ViewThatFits` fallbacks of the current header (Ruling 61) with the new buttons, and `.dynamicTypeSize(...accessibility1)` on the header (Ruling 65). No Close: `DeckModel.closeLeaves` / `showSummary()`'s Close path goes; the summary is reached only at the deck's end or the 20-item reminder. The deck screen keeps every environment value `DeckCover` set (scan banner off, `shellAboveTabBar` false, delete bar and toast rules) until Task 3 replaces the delete bar.
- [ ] **Step 4: Update** the UI tests that went through tabs or Biggest (`HomeUITests` → open via `deck.menu`; delete `BiggestUITests`; fix `OneByOneUITests.openDeck`, `SeededLaunch` helpers, `DeleteFlowUITests`, `PreviewUITests`, `SettingsUITests`, `SharedWarningUITests`, `DeckGrowthUITests`, `ScannerDeleteUITests`, `AccessibilityUITests.visitScreens`, `ScreenTourUITests` so they compile and reach their screens the new way). `MakeRoomDeviceUITests/DeviceReadOnlyUITests.swift`: replace tab taps with `DeviceGuard` taps on `deck.menu` / sheet close; add those AXIDs to `DeviceGuard`'s allowlist only if it has one, nothing else. Run `python3 scripts/check-device-locks.py`.
- [ ] **Step 5: Run** `scripts/test.sh unit`, then `scripts/test.sh ui MakeRoomUITests/ShellUITests`, `.../OneByOneUITests`, `.../HomeUITests`, `.../DeleteFlowUITests` — green. Build the device target: `xcodebuild -project MakeRoom.xcodeproj -scheme MakeRoom-DeviceCheck -destination 'generic/platform=iOS' build-for-testing CODE_SIGNING_ALLOWED=NO` — succeeds.
- [ ] **Step 6: Commit** `feat: the deck is the app; Menu opens Your space, the deck's name opens Choose what to look at`.

---

### Task 3: Check and delete in the deck; end of deck; the scan caption

**Files:**
- Modify: `MakeRoom/Features/OneByOne/MainDeckScreen.swift` (the tally line becomes the delete control; caption during scan)
- Modify: `MakeRoom/Features/OneByOne/DeckSummary.swift` (end-of-deck wording, Check and delete, other decks' tiles)
- Modify: `MakeRoom/App/ShellChrome.swift` (main screen no longer shows the delete bar or its goose; remove the bar goose and the two-line-while-goose rule; keep the toast; delete-list sheet still reachable)
- Test: `MakeRoomUITests/OneByOneUITests.swift`, `MakeRoomTests/DeckModelTests.swift`, `MakeRoomTests/GooseTests.swift` (drop bar-goose cases)

**Interfaces:**
- Consumes: `currentDeck`, `chooseDeck(_:)` (Task 2); chooser tile view from `DeckChooserSheet` (expose `DeckTiles(onPick: (SavedDeck) -> Void)` as its own view so the summary reuses it).
- Produces AXIDs: `deck.checkAndDelete` (opens `DeleteListView` sheet), `deck.end` (summary screen marker).
- Copy: `"Check and delete · \(count) items · \(size)"` (plural variants), `"You've seen everything in \(deckName)"`, caption `"Still finding your biggest items…"` while `!app.hasFullItemSet` for Biggest first / Biggest videos (other decks keep the count).

- [ ] **Step 1: Write the failing UI tests** in `OneByOneUITests`:
  - `testCheckAndDeleteAppearsInPlaceOfTheTallyAndMovesNothing`: open deck; record `deck.delete`/`deck.keep` frames; `deck.checkAndDelete` does not exist; `SeededLaunch.deckDelete(app) { delete.tap() }`; `deck.checkAndDelete` exists and its label contains "1 item"; Delete/Keep frames equal the recorded ones; tapping it opens `deleteCheck`.
  - `testTheDecksEndOffersOtherDecks`: a seeded deck small enough to finish (reuse an existing small-deck seed); Keep through it; `deck.end` shows "You've seen everything in", a `chooser.surprise` tile exists, and with something on the list `deck.checkAndDelete` exists there.
  - `testScanCaption` (in `ShellUITests`, using the existing slow-scan seed flag if there is one; if none, assert on the first-run path): caption label is "Still finding your biggest items…" while scanning and switches to "1 of N" after, header frame unchanged.
- [ ] **Step 2: Run** them — fail.
- [ ] **Step 3: Implement.** The control reserves the tally line's height always (empty list: an invisible placeholder of the same height, `accessibilityHidden`), so nothing moves (Ruling 62). Full-width bordered red-tinted button, `.primary` text, `trash` icon, ≥ 44 pt.
- [ ] **Step 4: Run** `scripts/test.sh unit` and `scripts/test.sh ui MakeRoomUITests/OneByOneUITests`, `.../ShellUITests`, `.../DeleteFlowUITests` — green.
- [ ] **Step 5: Commit** `feat: check and delete from the deck, an end that offers other decks, a scan caption that moves nothing`.

---

### Task 4: Colour and delight

**Files:**
- Create: `MakeRoom/Features/OneByOne/DeckStyle.swift` (`enum DeckStyle { static func hue(_ saved: SavedDeck) -> Color; static func symbol(_ saved: SavedDeck) -> String }`: orange/`arrow.up.circle.fill`, purple/`video.fill`, pink/`sparkles`, green/`calendar`)
- Modify: `DeckChooserSheet.swift` (tiles: icon disc in the hue, background `hue.opacity(0.14)` light / `0.22` dark, `.primary` title, `.secondary` line, ≥ 72 pt tall, whole tile one button), `MainDeckScreen.swift` (deck button shows a hue dot; numeric count-up on the control; milestone hop + `.sensoryFeedback(.success)`; card cross-fade on deck change), `GooseView`/`GooseMotion` only if the card goose needs a public hop cue (it has `.hop`).
- Test: `MakeRoomTests/DeckStyleTests.swift` (every `SavedDeck` case has a distinct hue and a symbol that exists: `UIImage(systemName:) != nil`), `MakeRoomTests/DeckModelTests.swift` or a new small `MilestoneCueTests` for "once per milestone per launch".

**Interfaces:**
- Consumes: `DeleteMilestone.crossed(from:to:)` (Task 1), `GooseCue`/`GooseMove.hop`.
- Produces: `AppModel.celebratedMilestone: Int64` (highest milestone already celebrated this launch); the deck cues the goose hop only when `crossed` returns a value above it, then raises it.

- [ ] **Step 1: Failing tests** for `DeckStyle` and the once-per-milestone rule (crossing 1 GB, undo below, cross again → one cue).
- [ ] **Step 2: Run** `scripts/test.sh unit` — fail.
- [ ] **Step 3: Implement.** Reduce Motion: no count-up transition, no hop, no cross-fade (haptic stays). VoiceOver: on a milestone, `AccessibilityNotification.Announcement("\(size) on your delete list")`.
- [ ] **Step 4: Check contrast** of each tile's title on its tint in light and dark (system label on `hue.opacity(...)` over grouped background) ≥ 4.5:1 with a small script on the rendered screenshot or the sRGB values; adjust opacity if not.
- [ ] **Step 5: Run** `scripts/test.sh unit` and `scripts/test.sh ui MakeRoomUITests/OneByOneUITests` — green.
- [ ] **Step 6: Commit** `feat: a colour for each deck, numbers that count up, and a goose hop at each milestone`.

---

### Task 5: Strings

**Files:** the String Catalog; `scripts/check-strings.py` unchanged.

- [ ] **Step 1:** List every new or changed English string from Tasks 2–4 (`git diff` on the branch, `String(localized:` and `Text("` literals); add zh-Hant (Taiwan) values from the spec's Words table, and Claude's own translations for the rest, in Apple zh-TW Photos wording, never the Mainland terms listed in the main design doc. Remove catalog entries only for strings whose code is gone.
- [ ] **Step 2:** Run every new English label through `humanizer_check_text` (content_type `label`); fix hard violations.
- [ ] **Step 3:** `scripts/test.sh strings`, `scripts/test.sh unit` (LocalizationTests) — green.
- [ ] **Step 4: Commit** `feat: words for the deck-first screens in English and Traditional Chinese`.

---

### Task 6: Whole suite, tours, and a look at every screen

- [ ] **Step 1:** `scripts/test.sh all` on the default Simulator — green (zero failures). Fix what fails in the task's own style (failing test first where it is a product bug).
- [ ] **Step 2:** Screen tours light and dark on the default Simulator and on iOS 18.6 (`MAKEROOM_SIM_UDID=BCB03FB7-2976-414A-9614-2DBE24FFE287 scripts/test.sh ui MakeRoomUITests/ScreenTourUITests`), and AccessibilityXXXL on the SE (`7930D9DA-…`, find the full id with `xcrun simctl list devices`). Update `ScreenTourUITests` shot list to the new screens (deck, deck with list, chooser, Your space, Settings, Kept, end of deck, delete list, confirm).
- [ ] **Step 3:** Export the shots, make contact sheets, and look at each: truncation, overlap, contrast, the goose fully visible, nothing touching the screen edges.
- [ ] **Step 4: Commit** test and fix changes.

### Task 7: Docs

- [ ] Main design doc: a short "Revision 4" note at the top pointing to the swipe-first spec, and §§ Home / Biggest / Swipe marked as replaced; terminology table rows for Menu, Your space, Choose what to look at, Biggest videos.
- [ ] Rulings note: Ruling 79 (this change: Nico's words, Claude's calls from the spec's scrutiny list, tests, what was not checked).
- [ ] `.claude/HANDOFF.md` updated for the branch.
- [ ] Commit `docs: ...`.
