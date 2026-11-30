# Release checklist · Make Room v1

Everything that has to happen between a green `build/v1` and the App Store. Items marked **Nico** need the physical iPhone, an Apple account, or a person, and were never attempted by Claude.

## 1. Automated checks (anyone)

- [ ] `scripts/test.sh all` is green on the release commit: strings check, core package, unit, unit + UI. Record the counts here.
- [ ] SizesOnly binary check (method from Ruling 19). Build a normal Release first as the control, then the SizesOnly scheme, and count key strings in every Mach-O inside each `.app` with `command grep -a -c`, never `strings` alone:
  - Release control: `participatesInLibraryScope` ≥ 1, `includeOnlyContentContributedByCurrentUser` ≥ 1, `fileSize` ≥ 1.
  - SizesOnly: the first two are 0, `fileSize` is still ≥ 1.
  - Last runs 2026-11-29: at `5b5c218` control 1 / 1 / 1, SizesOnly 0 / 0 / 1; at `31b58d8` (after the private reads moved into the Objective-C shim) the same. Pass.
- [ ] `HiddenPhotoKitTests` pass in the Release configuration too (Objective-C exceptions are caught inside the shim; last run 9 / 9 at `31b58d8`).

```sh
xcodebuild build -project MakeRoom.xcodeproj -scheme MakeRoom -configuration Release -destination "$(scripts/sim-dest.sh)" -derivedDataPath build/rel
xcodebuild build -project MakeRoom.xcodeproj -scheme MakeRoom-SizesOnly -destination "$(scripts/sim-dest.sh)" -derivedDataPath build/so
for k in participatesInLibraryScope includeOnlyContentContributedByCurrentUser fileSize; do command grep -a -c "$k" build/rel/Build/Products/Release-iphonesimulator/MakeRoom.app/MakeRoom build/so/Build/Products/SizesOnly-iphonesimulator/MakeRoom.app/MakeRoom; done
```

## 2. Ground truth against a copy of Photos.sqlite (Mac, read-only)

Run before each release and after each iOS major. Never open the live database: copy it first.

```sh
mkdir -p /tmp/gt && cp ~/Pictures/"Photos Library.photoslibrary"/database/Photos.sqlite* /tmp/gt/
sqlite3 /tmp/gt/Photos.sqlite < spike/ground-truth.sql
# ... compare, then:
rm -rf /tmp/gt
```

Run a known query first (the per-scope totals) and check it returns plausible numbers before trusting any zero or empty result.

Reference numbers for Nico's library:

| Class | 2026-11-28 baseline | 2026-11-29 copy |
|---|---|---|
| Personal, visible | 20,534 / 196.1 GB | 19,603 / 190.9 GB |
| Shared Library, visible | 10,983 / 93.6 GB | 10,775 / 91.9 GB |
| Shared, added by Nico | 7,650 / 67.3 GB | not re-run |
| Burst frames, personal | not measured | 14 bursts, 138 frames, 0.31 GB |
| Burst frames, shared | not measured | 10 bursts, 147 frames, 0.29 GB |
| Largest single burst | not measured | 95 frames, 180.2 MB |

The library shrank between the two dates, so compare the app against a copy taken the same day, not against the baseline. Burst query used on 2026-11-29 (the app counts every frame of a burst, Ruling 14):

```sql
SELECT (z.ZLIBRARYSCOPE IS NOT NULL) AS shared, COUNT(DISTINCT z.ZAVALANCHEUUID) AS bursts, COUNT(*) AS frames, ROUND(SUM(a.ZORIGINALFILESIZE)/1e9,2) AS gb
FROM ZASSET z JOIN ZADDITIONALASSETATTRIBUTES a ON a.ZASSET = z.Z_PK
WHERE z.ZTRASHEDSTATE = 0 AND z.ZSAVEDASSETTYPE NOT IN (4,12) AND z.ZAVALANCHEUUID IS NOT NULL
GROUP BY 1;
```

- [ ] **Nico:** on the iPhone, the app's totals for Personal and Shared Library are within a few items and about 1% of bytes of a same-day copy. The 1% allows for items that sync between the copy and the scan.
- [ ] **Nico:** the 95-frame burst shows as one item whose size is about 180 MB, not one frame's size.

## 3. On the iPhone (Nico)

**Never run the UI test suite on a physical iPhone with a real library.** The fake library and every `-uitest-*` flag exist only in Simulator Debug builds. On a device the tests run against the real library, and `DeleteFlowUITests` and `ScannerDeleteUITests` go through the delete flow. Automated checks on a device need a build with deletion compiled out and tests that are read-only.

- [ ] **Primary size vs Apple's figure:** compare the app's headline with Settings › [your name] › iCloud › Photos. If they disagree by more than a few percent, check whether the Live Photo paired video explains it (spec "Left to the builder").
- [ ] **Delete flow on a test library, never the real one.** Use a throwaway Apple ID or a test library with: a Shared Library item added by another participant, a favourite, an item in an album, a burst, and a Live Photo. Check:
  - the delete list and confirmation 1 name the others' item, and the in-app sheet is followed by iOS's own alert;
  - the burst deletes as one unit with all its frames;
  - the Live Photo deletes with its video;
  - the Done screen says the items are in Recently Deleted and never says space is freed;
  - tapping Cancel in iOS's alert leaves everything on the list with no error wording (both `PHPhotosError.userCancelled` and NSCocoaErrorDomain 3072 count as cancel; only the first was seen in the Simulator);
  - confirmation 1 shows the bursts line ("iOS will ask about N photos") and N matches the number in iOS's own alert;
  - deleting during the first scan: "Checking your list…" can be closed, and if iOS never shows its alert, "iOS has not answered yet" appears after about a minute with a working Close.
- [ ] **Open Photos button** on the Done screen opens Photos (`photos-redirect://`, never tapped in a test).
- [ ] **Dark mode with the real system switch** (Settings › Display & Brightness). The Simulator's switch didn't reach the app, so colours were proven only with a debug flag.
- [ ] **Shared Library items someone else added:** the warning appears in a deck, "Don't ask again this deck" works, and iCloud-only and Live Photo items from others load in Preview.
- [ ] **Performance:** the Biggest list shows the top items within about 3 s of the first scan starting; scrolling stays smooth with the full library; a video downloads only when played.

## 4. Traditional Chinese on a Taiwan-region iPhone (Nico, then a native reader)

Set the iPhone to 繁體中文（台灣）, region Taiwan, and walk every screen. Confirm against iOS's own wording:

- [ ] The access-help step names the Settings option 「完整取用」 (taken from the alert's 允許完整取用; the Settings › 照片 screen itself was never read). Check what iOS Settings actually shows there.
- [ ] The drawn permission prompt on the Welcome screen matches the real alert word for word and in the same order. In the iOS 27.2 Simulator the alert reads Select Photos / Allow Full Access / Don’t Allow and 選取照片 / 允許完整取用 / 不允許.
- [ ] 喜好項目 and 關閉 match Apple's Photos and Settings.
- [ ] The "iOS will ask you N times" line matches the alert's 「刪除」 button.
- [ ] "Size unknown" reads 無法得知大小 everywhere.
- [ ] A native reader checks the strings added in the final fix wave, especially 連拍照片 and 一直沒有變化 (see `git show 31b58d8 -- MakeRoom/Resources/Localizable.xcstrings`).
- [ ] No Mainland terms anywhere (視頻, 屏幕, 設置, 相冊, 存儲, 設備, 撤銷).

## 5. App Store Connect (Nico)

- [ ] Reserve the name **Make Room** (US) and **照片空間** (Taiwan). Subtitle "Free up photo storage" / 「幫照片騰出空間」. If either name is taken, stop and pick a new one before anything else.
- [ ] App icon chosen (Ruling 6, concepts at https://claude.ai/artifact/AEEWQSG7nz31JpT3UFEHDA); a 1024 px light, dark and tinted set is added to the AppIcon asset in a small commit.
- [ ] Privacy label: Data Not Collected. No analytics, no crash SDK, no network code. The scan cache is excluded from iCloud Backup; only the person's choices (delete list, kept list, settings) are backed up.
- [ ] Export compliance: `ITSAppUsesNonExemptEncryption` is NO in the build settings, so App Store Connect should not ask the encryption question.
- [ ] Price free, no in-app purchases, iPhone only, iOS 18 minimum.
- [ ] App Review notes (text below).
- [ ] Merge `build/v1` into `main` only after the checks above.

App Review notes:

```text
Make Room helps people find the largest photos and videos in their library so they can free up iCloud and iPhone storage. It reads each item's file size and whether it belongs to the person's Shared Library, so it can sort by size and show what counts against their own storage. Nothing leaves the device: the app has no network code, no analytics and no accounts.

The app never deletes anything on its own. People add items to a list, look at the list, confirm in the app, and then confirm again in the standard iOS alert. Deleted items go to Recently Deleted in Photos, where they can be recovered for 30 days.

To test: allow full photo access on the first screen, wait for the scan to finish, open Biggest, add a few items to the list, then tap Check and delete.
```

## 6. TestFlight and the parents' test (Nico)

- [ ] Archive with the `MakeRoom` scheme (Release), upload, and add Nico's parents as internal testers.
- [ ] Watch them use it without help, on their own phones. Note every place they hesitate or ask a question. For each one, the fix is plainer words or one fewer step, not a help screen.
- [ ] Ask: did they understand that deleted items wait in Recently Deleted, and did they find out how to empty it?

## If App Review rejects the hidden keys

Ship the `MakeRoom-SizesOnly` build. It keeps file sizes and drops the Shared Library keys: every item counts as the user's own, there are no Shared rows and no library switch. Re-add the keys later if Apple allows them.
