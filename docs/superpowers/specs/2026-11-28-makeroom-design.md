# Make Room — design

Name: **Make Room** (English) / **照片空間** (Traditional Chinese, Taiwan). App Store subtitle: "Free up photo storage" / 「幫照片騰出空間」. Home-screen label: Make Room / 照片空間. Bundle ID: `com.nicojan.makeroom`. The working name "Reclaim" was dropped because "Reclaim: Phone Storage Cleaner" already exists on the App Store; "iCloud" can't appear in the name (Apple trademark). Final availability must be confirmed by reserving the name in App Store Connect for the US and Taiwan stores. Date: 2026-11-28. Revision 3 (after builder check, UX review, and the plain-language pass for less tech-savvy users).

**Revision 4 (2026-12-14, Nico: "the first screen should dive right into swiping"):** the one-by-one deck is the app. It opens on launch; there is no tab bar, no Home tab and no Biggest list. The design is `docs/superpowers/specs/2026-12-14-swipe-first-design.md`, and it replaces this document's Navigation section, the Home and Biggest screens in Screens, and the delete bar. There is no goose anywhere in the app (Nico, 2026-12-27). Everything else here (deletion rules, two confirmations, languages, privacy, hidden PhotoKit) still holds. New UI terms: Menu 選單, Your space 你的空間, Choose what to look at 要看什麼, Biggest videos 最大的影片, Check and delete 檢查並刪除. Retired: Home 首頁, Biggest 最大項目, More options 更多選項.


## Intent

Nico is about to hit their iCloud storage limit. Photos has no way to sort by size, and most of the library is cloud-only (Optimize Storage), so there is no easy way to see what is actually using the space. Make Room is a **free iPhone app** that shows the items in iCloud Photos that use the most storage, including ones not downloaded to the device, separates Personal Library from Shared Library, and lets the user decide what to delete — by reviewing a size-sorted list or by swiping through photos one at a time (SwipeWipe-style). It will be published on the App Store for anyone to use.

**The measure of every UX decision: how quickly and confidently does it help the user get storage back?** Speed (reaching the high-yield items in seconds) and trust (numbers that are true, nothing lost by accident) carry equal weight.

## Who it's for

Anyone, **including people who aren't comfortable with technology** (Nico is designing it for their parents too). This outranks power features. Rules that follow from it:

- **Plain words only.** No jargon in the UI: never "mark", "review", "scope", "organizer", "iCloud only", "RAW". See the terminology table.
- **One obvious next step on every screen.** Home leads with a single "Start here" card; other ideas come second.
- **Simple by default, power on request.** The everyday controls on Biggest are two plain dropdowns (Show, Date). Sort order, grouping, the other filters, "add all to delete list" and "save to Home" live behind **More options**.
- **Buttons say what they do,** with text inside the button, not icon-only circles. Swiping is optional: every swipe has a labelled button.
- **Big and readable.** Body text 17 pt, nothing under 15 pt except tab labels; controls at least 44 pt tall (primary buttons 56 pt); full Dynamic Type support; sizes shown to one decimal ("4.2 GB").
- **Reassure at every destructive step.** Repeat that nothing is deleted until the list is confirmed, and that deleted items can be recovered for 30 days and leave automatically after that.
- **Slow enough.** Undo messages stay for 10 seconds.

| Concept | UI wording |
|---|---|
| Overview tab | **Home** |
| Largest tab | **Biggest** |
| Swipe tab / deck | **One by one** |
| Mark for deletion | **Delete** (adds to the delete list) → button then reads **✓ On list** |
| Marked items / Review screen | **Your delete list** |
| Marked bar | **Delete list: 5 items · 12.4 GB — Check & delete** |
| Unmark | **Keep it** / **Take off list** |
| Skip (deck) | **Not sure, skip** |
| Preview | **Look closer** |
| Personal / Shared Library | **Your own photos** / **Shared Library** (organizer note: "you set it up, so it counts for you") |
| Largest first / Random decks | **Biggest first** / **Surprise me** |
| Live Photo, RAW | **Live photo**, **Photo (high quality)** |

## Languages

Launches in **English** and **Traditional Chinese with Taiwan Mandarin vocabulary** (台灣華語, zh-Hant-TW). Never Mainland vocabulary, even in Traditional characters.

| Use (Taiwan) | Never (Mainland) |
|---|---|
| 影片 | 視頻 |
| 螢幕 | 屏幕 |
| 設定 | 設置 |
| 相簿 | 相冊 |
| 儲存空間 | 存儲空間 |
| 裝置 | 設備 |
| 重設 | 重置 |
| 範例 | 示例 |
| 選取 | 選擇 (for selecting items) |
| 還原 (Undo) | 撤銷 / 復原 |
| 佔用 | 占用 |
| 一支影片 | 一個視頻 |
| 畫質 | 質量 |
| 「」 quotation marks | “” |

- The app follows the iPhone's language; iOS's per-app language setting (Settings › Make Room › Language) covers anyone who wants the other one. No in-app language switch.
- Every Photos concept uses **Apple's own zh-TW wording** so the app matches the phone: 照片 (Photos), 影片 (videos), 最近刪除 (Recently Deleted), 共享的圖庫 (Shared Library), 喜好項目 (Favourites), 原況照片 (Live Photos), 螢幕錄影 (screen recordings), 截圖 (screenshots), 相簿 (albums), 設定 (Settings), 允許完整取用 (Allow Full Access; corrected 2026-11-29 from the iOS 27.2 Simulator alert, which reads 選取照片 / 允許完整取用 / 不允許). **Verify each against a zh-TW iPhone before release**; the permission button label especially.
- UI terms: 首頁 (Home), 最大項目 (Biggest), 逐一查看 (One by one), 刪除清單 (delete list), 刪除 / ✓ 已加入 (Delete / On list), 保留 (Keep), 不確定，先跳過 (Not sure, skip), 還原 (Undo), 放大看看 (See it bigger), 檢查並刪除 (Check & delete), 從這裡開始 (Start here).
- Dates as 2026 年 11 月 14 日; sizes keep "GB"/"MB"; counts use the right measure word (個項目, 支影片, 張照片, 段錄影).
- Chinese text gets line-height 1.5 and slight letter-spacing; layouts must allow for labels that are shorter in Chinese and longer in English.
- Use String Catalogs (`Localizable.xcstrings`) with plural variants for English; never build sentences by concatenating fragments.
- English copy passed the mcp-humanizer check (no em-dashes, no AI-tell phrasing). Chinese copy is written natively in plain, warm 你-register, not translated word for word; have a native reader check it before release.
- A Hong Kong variant (zh-HK: 相片, etc.) is possible later.

## Goals

- Show, truthfully, how much storage the photo library uses against *the user's* iCloud quota, where it goes, and how much is waiting in Recently Deleted.
- List every item — local or cloud-only — sortable by size or date, filterable by library and type, with a running total that tells the user when they've found enough.
- Preview any item (photo, Live Photo, video) before deciding, streaming from iCloud when it isn't on the device.
- Two ways to choose: the **Largest list** (fast, high-yield) and **Swipe** decks (by period, random, largest-first).
- Deletion only after **two explicit confirmations**, and never as a side effect of marking. Nothing is permanently deleted by the app.
- Free, no ads, no account, no tracking; nothing leaves the device.

## Non-goals (v1)

- Video compression ("shrink"), duplicate or similar-photo detection, CSV export, iPad-specific layout, Mac app, widgets, streaks, iCloud sync of app state, "On this day" deck, Shared Albums. Listed under Later; v1 must not block them.
- Emptying Recently Deleted or permanent deletion of any kind. No API exists, and it's the user's safety net.
- Reading the user's iCloud plan size or free space. No API; the user can optionally enter their plan size.

## Anti-goals (failure even if it technically works)

- Anything deleted that the user didn't clearly intend, or never actually saw. A single accidental swipe or tap must never delete.
- Numbers that mislead: counting storage that isn't the user's, or implying space is freed while it sits in Recently Deleted.
- Cleaner-app dark patterns: paywalls, timers, nags, scare copy ("junk detected"), subscription prompts.
- A slow, janky first experience. A full scan of ~30k items takes ~45 s; the user must reach the biggest items within a few seconds.
- Silently burning cellular data on multi-GB video downloads.

## Deletion: what actually happens

- `PHAssetChangeRequest.deleteAssets` moves items to **Recently Deleted** in Photos. They're recoverable there for 30 days, then iOS removes them. Make Room cannot empty Recently Deleted or delete anything permanently.
- iOS always shows its own confirmation alert for each delete request.
- **Shared Library items** go to Recently Deleted too, but only the person who **added** an item can recover it or remove it early, and that person is notified (repeatedly) until it's gone (support.apple.com/guide/photos/pht9c596faf7/mac). So when the organizer deletes an item someone else added, the space returns only when that contributor empties it, or after 30 days.
- Space is only freed in iCloud when items leave Recently Deleted.

## Constraints and verified findings

Verified 2026-11-28 by a throwaway spike on macOS 27.2 and an iPhone 16 Pro Max, cross-checked against the Mac's `Photos.sqlite` for the same library (31,517 PhotoKit-visible items). The spike and DB queries are in the repo: `spike/Sources/App.swift`, `spike/project.yml`, `spike/ground-truth.sql`.

| Need | Mechanism | Public? | Status |
|---|---|---|---|
| File size, including cloud-only | `PHAssetResource.value(forKey: "fileSize")` | Undocumented KVC (used by every competitor) | **Verified**: 0 missing; totals match DB `ZORIGINALFILESIZE` exactly |
| Personal vs Shared Library | `PHAsset.value(forKey: "participatesInLibraryScope")` (Bool) | Undocumented | **Verified**: 20,534 / 10,983 split matches DB exactly |
| Shared items the user added | `PHFetchOptions.setValue(true, forKey: "includeOnlyContentContributedByCurrentUser")` | Undocumented | **Verified**: 7,650 items / 67.3 GB matches DB |
| Organizer or participant | Private `PHLibraryScope` / `PHShareParticipant` fetches | Undocumented | **Blocked**: all library-scope and participant fetches return empty for third-party apps on iOS and macOS (Milestone 0). DB confirms Nico = organizer. → **Ask the user once.** |
| Recently Deleted contents | `includeTrashedAssets`, trash smart album (subtype 1000000201), `trashedState` predicate | Undocumented | **Blocked**: all return 0 items while the DB holds 55 trashed (Recently Deleted is Face ID-locked). → App tracks only what it moved itself. |
| iCloud Photos on? | `PHPhotoLibrary.shared().value(forKey: "isCloudPhotoLibraryEnabled")`; per asset `isCloudPhotoLibraryAsset` | Undocumented | **Verified** on iPhone and Mac (library: 1). Per-asset flag is mostly 1 (2,835 of 3,152 sampled on iPhone); meaning of 0 not yet known, so use the library-level flag. |
| Original on device? | `PHAssetResource` `locallyAvailable` (getter is `isLocallyAvailable`) | Undocumented | **Verified**: iPhone 1,852 local / 1,300 cloud-only of 3,152 sampled; Mac 1 / 3,151. |
| Deletability flag | `PHAsset.cloudIsDeletable` | Undocumented | **Useless** (0 for everything). Do not use. |
| Full-library scan time | `assetResources(for:)` per asset | Public | 46 s on iPhone 16 Pro Max |
| Bursts | `representsBurst`, `burstIdentifier`, `includeAllBurstAssets` | Public | 24 burst stacks; 31,257 assets collapsed vs 31,517 frames. Design: a burst is one unit (marking marks all frames; size = all frames). |

Capability checks: every key is checked before use with `responds(to:)` on both the key and its `is`-prefixed getter (`locallyAvailable` → `isLocallyAvailable`). **Some private calls raise Objective-C exceptions** (e.g. `PHLibraryScope` fetches throw "Valid PHPhotoLibrary must be specified via fetch options"), which Swift cannot catch, so the `HiddenPhotoKit` layer must route every private call through a tiny Objective-C `@try/@catch` shim.

Other constraints:
- **Who pays for the Shared Library:** all Shared Library content counts against the **organizer's** iCloud storage; participants use none of their own (support.apple.com/118229).
- Apple confirms there is **no public API** for library scope (developer forum thread 833093). These keys can change in any iOS release.
- Requires **Full Access** to Photos.
- "Primary" size = the first resource of type `.photo` / `.video` / `.audio`; this matches iCloud's original file size. Sum of all resources (edits, Live Photo paired video) is larger (357 GB vs 290 GB). See "Left to the builder". **Update 2026-11-29 (Ruling 52, Nico's decision):** an item's size now adds its original Live Photo paired video (`.pairedVideo`), which is what Apple's iCloud Photos figure counts; edited versions stay out.
- Platform: SwiftUI, **iOS 18+**, **iPhone only** for v1 (runs on iPad in compatibility mode), Swift 6, no third-party dependencies, no network code of our own.

## Approaches considered

1. **Use the undocumented properties, each behind a capability check** — *chosen by Nico.* If a key disappears in a future iOS, that feature switches off gracefully. If App Review rejects the scope/contributor keys, ship approach 2 and re-add later.
2. **Sizes only** — lowest review risk, but no library switch and no accurate quota number. Kept as a build flag (`MAKEROOM_SIZES_ONLY`).
3. **Public API only** — rejected: can't size cloud-only items.
4. **Mac app reading `Photos.sqlite`** — rejected for the product (not App Store-distributable); kept as the test oracle.

## Design

### Data model

`LibraryItem` (value type), one per `PHAsset`: `localIdentifier`, `mediaType`, `mediaSubtypes` (Live, screenshot, HDR…), `isScreenRecording`, `burstIdentifier`, `isFavorite`, `hasAdjustments` (edited), `creationDate`, `duration`, `pixelWidth/Height`, `primaryBytes` (sort key and all totals), `allResourcesBytes`, `scope` (`.personal | .sharedMine | .sharedOthers | .unknown`), `isLocal` (if available), `albumCount` (number of user albums containing it; computed lazily, used for badges and the confirmation sheet).

**User's role**: `.organizer | .participant | .noSharedLibrary`. Not detectable by apps (Milestone 0), so: no Shared Library items → `.noSharedLibrary`; otherwise **ask once** — at the moment it first affects a number (when the Overview first shows the Shared row), not during first run. Changeable in Settings.

**What "counts against your iCloud"** (the headline and every space number):
- Organizer or no Shared Library: personal + all shared.
- Participant: personal only. Shared items are labelled "In the organizer's iCloud" and excluded from totals.

**iCloud Photos off**: if detectable, wording switches from "your iCloud" to "this iPhone" everywhere; same features. If not detectable, neutral wording ("Photo library").

**Hidden items**: not in default fetches. Shown only as a count-and-size line ("Hidden: 2.1 GB — review in Photos"), with no thumbnails, so as not to bypass Photos' Face ID lock on the Hidden album. (Requires `includeHiddenAssets`, which is public.)

**Cache**: persisted locally, keyed by `localIdentifier`, reconciled on launch via `PHPhotoLibrary.fetchPersistentChanges(since:)` so only changed items are re-sized; `PHPhotoLibraryChangeObserver` while running. Full rescan in Settings.

**Decisions** (persisted, keyed by `localIdentifier`): `marked` (with date marked) or `kept`. Pruned when the asset no longer exists. Kept items are viewable and individually un-keepable (see Kept list).

### Scan strategy (first run)

1. Fetch all assets (fast), then size **videos first**, ordered by `duration × pixel count` descending, then photos. About 80% of bytes are in video, so the Largest list and Biggest wins are close to final within seconds.
2. Results stream in; the Largest list and Overview update live. Until done, a slim banner reads "Still scanning — 12,400 of 31,517 · order may change".
3. Subsequent launches show the cache instantly and reconcile in the background.

### Navigation

_Replaced by revision 4 (swipe-first design) where it describes Home, Biggest, the tab bar or the delete bar._

Three tabs: **Home · Biggest · One by one** (see terminology table; screen sections below keep their working names). A persistent **Marked bar** sits above the tab bar whenever anything is marked: `Marked 61 · 14.6 GB   Review ›`. Swipe decks open as a **full-screen cover** (no edge-swipe-back gesture to collide with Keep).

### Gesture grammar (one rule everywhere)

**Drag left = mark for deletion. Drag right = keep.** Same in the list (trailing swipe action = Mark, leading = Keep) and in the deck. Every gesture has a visible button equivalent. Marking is always reversible until the final delete.

### Screens

_Replaced by revision 4 (swipe-first design) where it describes Home, Biggest, the tab bar or the delete bar._

**1. First run** (Welcome)
One short screen (Ruling 58.4): the title, one line telling the person to tap **Allow Full Access**, a picture of the permission prompt with it highlighted, and Continue. The pre-permission step stays because iOS asks only once, and Select Photos or Don't Allow leaves the app unable to see the library. What the app does and the privacy promise are not on this screen: the privacy line lives in Settings ("No data leaves your iPhone") and on the App Store page. Then the system prompt. Limited/Denied → plain explanation and "Open Settings". Then, with Full Access, straight into a **Biggest first** deck while the scan runs (Ruling 58.3): it says "Still looking through your photos…" until the first items arrive, and grows as the scan finds bigger ones, never changing the card on screen. Closing it lands on Home (Overview); "Check your delete list" from the deck opens the list instead. Later launches open on Home. No other onboarding.

**2. Overview**
```
 Counts against your iCloud
 289.7 GB                          of 2 TB  ✎   ← optional plan size
 ████████████████████░░  Videos 237 GB · Photos 52 GB

 Personal library          196.1 GB   20,534 items
 Shared library             93.6 GB   10,983 items   You're the organizer
   added by you 67.3 · by others 26.3 GB
 In Recently Deleted        14.6 GB   still uses space    [How to empty]
 Hidden                      2.1 GB   review in Photos

 Biggest wins
  The 100 largest items          51.2 GB   [Show]
  Videos over 1 GB (38)          74.0 GB   [Show]
  Long videos (over 10 min)      22.4 GB   [Show]
  Screen recordings               3.1 GB   [Show]
  Jul 2021 — heaviest month       9.8 GB   [Swipe]
```
- Apps can't read Recently Deleted (Milestone 0), so this row is what the app moved there itself in the last 30 days: "Moved to Recently Deleted with Make Room: 14.6 GB — still uses space until emptied". Each entry expires 30 days after deletion. If the item IDs reappear in the library (user recovered them), they drop off the row. **Update 2026-11-30 (Ruling 53, Nico's decision):** the row also has an "I deleted them" button; after one in-app question it stops counting what the person moved there (with Undo). Items someone else added stay counted until they expire, because they wait in that person's Recently Deleted.
- Biggest wins only show rows with items; thresholds scale with library size (e.g. "Videos over 1 GB" becomes "over 200 MB" in a small library). "Show" opens Largest pre-filtered; "Swipe" opens a pre-scoped deck.
- Plan size: tap ✎ → menu of common tiers (50 GB, 200 GB, 2 TB, 6 TB, 12 TB) + Custom. Then "X GB over / left (Photos only — other iCloud data also counts)".

**3. Largest** (UI name **Biggest**). The default view shows only: the title, a **More options** link, a **Show** dropdown (Everything / Videos / Photos / Screen recordings / Screenshots), the **Date** dropdown, a match line, and the list. Each row: 64 pt thumbnail, size, plain description ("Video · 12 min"), date, and a labelled button: **Delete** in calm grey with a bin icon, turning red **✓ On list** once tapped (a screen full of red buttons reads as danger). The first time anyone adds an item, a message says "Added to your delete list. Nothing is deleted yet." Everything below that is not in this default view lives in the More options sheet; the sketch below is the earlier power-user layout, kept for reference.
```
 [ Personal | Shared | All ]               Size ↓ ▾   Filter ▾
 chips: Videos ✕   Over 100 MB ✕
 ┌──────┬────────────────────────────────┬────┐
 │thumb │ 4.21 GB  ▶ 12:04  ☁  ♥          │ ○  │
 │      │ 14 Jul 2021 · Shared (you) · 2 albums│    │
 ├──────┼────────────────────────────────┼────┤
 │thumb │ 3.87 GB  ▶ 9:51                 │ ●  │  ← marked
 │ ...                                          │
 │ ─── items above: 38 · 74.0 GB ───            │  ← running total at scroll position
 └──────────────────────────────────────────────┘
  Marked 12 · 18.4 GB                    Review ›
```
- Library switch default: **All** for organizers / no Shared Library; **Personal** for participants.
- **Sort** (sheet): size largest/smallest first, date newest/oldest first, length longest first. **Group by period** (same sheet): none, year or month, each ordered newest-first or heaviest-first; items stay sorted inside each group, and each group header shows its item count and size. This is how size and date combine (e.g. "years, heaviest first, largest items within each").
- **Date menu** (always visible beside Sort and Filters): one dropdown, "Any time", then an "In the last…" group (7 days, 30 days, year) and an "Older than…" group (1, 2, 5 years), then "Custom range…" (opens year pickers). One control, so the two directions can never contradict each other; the button shows the active choice.
- **Filter sheet**: date taken (mirrors the Date menu), type (videos, photos incl. RAW, Live Photos, screen recordings, screenshots), minimum size (any / 10 / 100 / 500 MB / 1 GB), video length (over 1 / 5 / 10 min), added by (anyone / me / others), favourites (include / exclude / only), stored (anywhere / iCloud only / on this iPhone), status (hide kept (default) / show kept too / kept only / marked only). Live match count and size in the sheet footer ("Show 38 items"). Active filters appear as removable chips with "Clear all"; the Filters button shows the active count.
- **Save as shortcut**: any filter + sort combination can be saved; it appears in Overview › Biggest wins with live counts.
- A match summary line ("38 items · 74.0 GB") sits above the list; an empty-results state offers "Clear filters".
- Row: thumbnail (type placeholder if it can't load), size (bold), video duration, date, library badge, ☁ if not on device, ♥ favourite, album count, "edited" badge. Tap row → Preview; tap circle → mark/unmark; trailing swipe → Mark; leading swipe → Keep.
- A thin running-total line follows the scroll position ("items above: 38 · 74.0 GB"), so users can see when they've found enough.
- Bulk: "Select" → drag-select; plus **"Mark all shown"** (accessible alternative), with an undo toast.
- Thumbnails via `PHCachingImageManager`, small target size, network allowed (thumbnails are small).

**4. Preview** (full screen)
- Horizontal paging through the current list order. (Paging is horizontal here because Preview is a viewer, not a deck; Keep/Mark are buttons, not swipes.)
- Photos: thumbnail → full image with a progress ring for cloud-only items. Live Photos: press to play. Videos: `requestPlayerItem` streaming; play on tap (no autoplay on cellular).
- Info: size (and "with edits" if different), date, duration, resolution, location name, library + added by, favourite, albums it's in, on device or not.
- Bottom: **Keep** and **Mark** buttons. Marking never deletes.

**5. Swipe** (UI name **One by one**; buttons are large labelled Delete / Keep with "Not sure, skip" and "See it bigger" as text buttons)

- Pinch to zoom on the card's photo (Nico, 2026-12-12): it stays zoomed until pinched back out or double-tapped (double tap zooms in to 2.5× or back out; up to 5×; a pinch that ends near normal size settles at normal). While zoomed, one finger moves the photo and swiping is off; Delete and Keep still work and the next card starts at normal size. Rules in `CardZoom`.
- The card is one shade all over, beside the picture as under it, in light and dark mode (Nico, 2026-12-27).
- On Delete (tapped or swiped) the card shrinks down into the Delete button's trash can; the decision lands when that 0.4 s move ends, and a second tap meanwhile is refused, as a second swipe is.
Entry screen — pick a deck (each respects the library switch and an optional "videos only" toggle; decided items are skipped; favourites skipped by default with a toggle):
- **By period** — years, each expandable to months, every row showing item count and size ("Jul 2021 · 412 items · 9.8 GB"), sorted by date with the heaviest periods highlighted.
- **Largest first** — unreviewed items in descending size.
- **Random** — random unreviewed items.

Deck (full-screen cover):
```
  ✕ Close          Jul 2021 · 37 of 412            ↶ Undo
   ┌───────────────────────────────────┐
   │          (photo / video)          │
   │  2.4 GB  ▶ 6:12   Shared (you) ♥  │
   └───────────────────────────────────┘
      [ 🗑 Mark ]   [ ↷ Skip ]   [ ⓘ ]   [ ✓ Keep ]
   Marked this deck: 9 · 11.2 GB
```
- Drag left = Mark, drag right = Keep, tint and "MARK" / "KEEP" stamp while dragging; buttons for everything, including **Skip**. Haptic on each decision.
- Swipe hint (Ruling 58.2): on the first card of the first three decks, once its picture is on screen, the card slides a little left and right on its own (tint and stamp showing) and settles. Never with Reduce Motion or VoiceOver, never after a touch or a button; it never decides anything.
- **An item must have loaded before it can be marked.** If an item fails to load (offline, iCloud error), show "Couldn't load — Skip" with Mark disabled.
- Videos: muted autoplay only on Wi-Fi and when the system "Auto-Play Video Previews" setting is on; otherwise a poster frame with ▶. Preload the next 2–3 cards' thumbnails and the start of the video stream only, never whole files.
- Unlimited undo within the deck.
- Marking a Shared item someone else added: once per deck, a short sheet: "Deleting this removes it for everyone in the Shared Library. Only [name/the person who added it] can recover it, and they'll be notified." Buttons: Mark / Keep / Don't ask again this deck.
- Leaving or finishing: summary "Reviewed 412 · marked 61 · 14.6 GB" with **Review marked** and **Keep swiping**.
- No limits, timers or streaks.

**6. Kept list** (from Swipe entry and Filter status)
All kept items, newest decision first; tap to un-keep. "Reset all" in Settings.

**7. Review & delete** (UI name **Your delete list**; a list, not a grid, with a labelled **Keep it** button per row; warnings shown as plain sentences; the only place deletion happens)
- Grid of all marked items, largest first. Header: "61 items · 14.6 GB". Tap → preview; ✕ → unmark; "Unmark all" (with undo).
- Callouts above the grid, each tappable to filter: "3 favourites", "40 in albums (they'll disappear from those albums)", "5 added by others (stays in their Recently Deleted)", "40 marked before today".
- Totals are **recomputed when Delete is tapped**, not when the screen opened.
- **Delete 61 items** →
  - **Confirmation 1 (in-app sheet):**
    ```
    Move 61 items (14.6 GB) to Recently Deleted?
    52 videos · 9 photos · 3 favourites · 5 from others in the Shared Library

    They stay recoverable in Photos for 30 days. Your iCloud space comes
    back when Recently Deleted is emptied (items others added: when they
    empty it, or after 30 days).

                [ Move to Recently Deleted ]   (destructive)
                [ Cancel ]
    ```
  - **Confirmation 2 (iOS system alert)** from `performChanges`.
- One `performChanges` request for the whole set (one system alert). Milestone 0 tests the practical maximum; if a split is unavoidable, the sheet says "iOS will ask you N times", and cancelling any alert stops the rest (not treated as a failure; the remaining items stay marked).
- Done screen: "61 items moved to Recently Deleted." Then **how to get the space back**, with steps for the running iOS version (iOS 18+: Photos › scroll to Utilities › Recently Deleted › unlock › Select). Note: "Select just these items, or Delete All only if nothing else in there matters to you." An **Open Photos** button; the steps stay pinned on Overview's "In Recently Deleted" row until that slice reaches zero.

### Settings
Plan size; Shared Library role (if asked); default library; skip favourites in decks; autoplay on cellular (off by default); rescan library; reset kept; clear marked; privacy ("No data leaves your iPhone"); capability status (for support).

### Undo and feedback
Every reversible bulk or hiding action shows a 10-second toast with Undo: Keep (from preview), Mark all shown, Unmark, Unmark all, Save as shortcut. Review's Back returns to wherever the user came from.

### Accessibility and polish
VoiceOver custom actions for Mark/Keep/Skip on rows and cards; "Mark all shown" instead of drag-select; Dynamic Type; Reduce Motion (cards fade instead of fly); **dark mode is required** (the mockup is light-only); `ByteCountFormatter`; never colour alone.

### Privacy and App Store
Privacy label: Data Not Collected. No analytics or crash SDKs. The App Store description says that no data leaves the iPhone (since Ruling 58.4 the Welcome screen does not; Settings does). Free, no in-app purchases. App Review notes explain plainly that the app reads file sizes and library membership to help users reclaim storage.

## Milestone 0 — hidden surface verified on device

Run 2026-11-28 on iPhone 16 Pro Max and macOS 27.2 (results in the constraints table): iCloud-Photos-on ✅, local availability ✅, bursts ✅ (designed as one unit), organizer detection ❌ → ask once, Recently Deleted ❌ → track own deletions. **Delete-request limit (resolved 2026-11-29):** one `deleteAssets` request with 10,000 assets succeeded in the iOS 27.2 Simulator, so `maxPerRequest` is 10,000 (the test cap; the true limit may be higher). This was measured with tiny local-only images in the Simulator; cloud-only or large assets on a device are untested, so the app must handle a failed request by splitting the batch. Details: `docs/superpowers/notes/2026-11-29-delete-limit.md`.

## Testing

- Unit tests: ownership and role rules, totals, filters, sorting, deck generation, scan ordering, decision persistence, delete-request splitting and cancel handling.
- Ground-truth check before each release and each iOS major: compare per-class counts and bytes against `Photos.sqlite` using `spike/ground-truth.sql` (2026-11-28 baseline: personal 20,534 / 196.1 GB, shared 10,983 / 93.6 GB, shared-added-by-user 7,650 / 67.3 GB).
- Delete flow on a test device/library first, including a Shared Library item added by another participant, a favourite, an item in albums, a burst and a Live Photo.
- Performance: Largest list shows the top items within ~3 s of first scan start; 60 fps scrolling with 30k+ rows; no full video downloads unless played.

## Later (not v1)

Video shrink (re-encode to HEVC/1080p, preserving date/location); exact duplicates (same bytes/duration/timestamp — cheap) then near-duplicates; burst cleanup; "On this day" deck; Shared Albums (iOS 27 may count them toward the creator's storage); iPad layout; Mac app; widgets; CSV export.

## Decided by Nico
- Name: Make Room / 照片空間 (with "photos" carried by the Chinese name and the subtitle).
- Free iOS App Store app.
- Use the undocumented properties with capability checks; sizes-only fallback.
- Prioritise UX and the goal of reclaiming storage.
- Deletion only after a second confirmation; nothing permanently deleted.
- SwipeWipe-style swiping by period and random.

## Calls made by Claude (open to correction)
- Repo at `dev/makeroom`.
- Headline follows Apple's organizer-pays rule; role auto-detected, otherwise asked when it first matters.
- One gesture rule everywhere: left = mark, right = keep (SwipeWipe's convention).
- Decks: By period, Largest first, Random. "On this day" moved to Later.
- Favourites skipped in decks by default; marking others' Shared items warns once per deck.
- No video autoplay on cellular by default.
- iOS 18 minimum, iPhone only for v1.
- Hidden items shown only as a total, never as thumbnails.

## Left to the builder
- Persistence technology for cache and decisions.
- Thumbnail sizes; preload depth; scan concurrency.
- Whether "primary size" should include the Live Photo paired video: compare against Apple's own figure (Settings › [name] › iCloud › Photos) and pick the definition that matches, used consistently. **Decided 2026-11-29 (Ruling 52):** it does; see the primary-size line above.
- Visual design within the screens above.
