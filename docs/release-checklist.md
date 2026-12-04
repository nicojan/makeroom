# Release checklist · Make Room v1

Everything that has to happen between a green `build/v1` and the App Store. Items marked **Nico** need the physical iPhone, an Apple account, or a person, and were never attempted by Claude.

## 1. Automated checks (anyone)

- [ ] `scripts/test.sh all` is green on the release commit: strings check, core package, unit, unit + UI. Record the counts here.
  - 2026-11-30, at `754203d` (not yet the release commit): strings 0 problems, device locks 0 / 13 classes, core 125, unit + UI 293. Unit alone 232. The test build has no compiler warnings.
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

The library shrank between the two dates, so compare the app against a copy taken the same day, not against the baseline. The table counts originals only. Since Ruling 52 the app adds each Live Photo's original paired video, so compare its bytes with the `app_gb` column of the last query in `spike/ground-truth.sql` (2026-11-30 00:02 copy: Personal 19,601 / 190.78 GB originals + 22.05 GB Live Photo video = 212.84 GB; Shared 10,775 / 91.89 + 12.70 = 104.59 GB). Burst query used on 2026-11-29 (the app counts every frame of a burst, Ruling 14):

```sql
SELECT (z.ZLIBRARYSCOPE IS NOT NULL) AS shared, COUNT(DISTINCT z.ZAVALANCHEUUID) AS bursts, COUNT(*) AS frames, ROUND(SUM(a.ZORIGINALFILESIZE)/1e9,2) AS gb
FROM ZASSET z JOIN ZADDITIONALASSETATTRIBUTES a ON a.ZASSET = z.Z_PK
WHERE z.ZTRASHEDSTATE = 0 AND z.ZSAVEDASSETTYPE NOT IN (4,12) AND z.ZAVALANCHEUUID IS NOT NULL
GROUP BY 1;
```

- [x] On the iPhone, the app's totals for Personal and Shared Library are within a few items and about 1% of bytes of a same-day copy. The 1% allows for items that sync between the copy and the scan.
  - 2026-11-29, DeviceCheck build at `9400faa` on nPhone (iOS 27.2.1), copy taken 22:19 right after the scan. The app counts a burst as one item, so expected items = frames − (burst frames − bursts). Personal: copy 19,600 frames, 14 bursts / 138 frames → 19,476 expected; app 19,476 items, 190.8 GB (copy 190.78 GB). Shared Library: 10,775 − (147 − 10) = 10,638 expected; app 10,638 items, 91.9 GB (copy 91.89 GB). Added by you: app 65.6 GB, copy 65.65 GB. Exact match.
  - 2026-11-30: sizes now include the Live Photo video (Ruling 52), so this needs a re-run on the iPhone. Not done: the phone was locked at 02:35. Expected from the 00:02 copy: Personal 212.84 GB, Shared Library 104.59 GB (the `app_gb` column). Take a fresh copy right after the scan, as before.
  - 2026-11-30 15:53, DeviceCheck build at `b04a7e7` on nPhone, copy taken right after test02. The library itself changed since the 00:02 copy (Shared Library originals 91.89 → 77.50 GB: the 6.4 GB video and the next four largest items now sit in Recently Deleted, which holds 22.01 GB, and the app rightly leaves them out; its first row, 1.1 GB, is the largest item not in Recently Deleted), so the comparison is against this copy. Personal: 19,602 − (138 − 14) = 19,478 expected; app 19,478 items, 212.8 GB (copy `app_gb` 212.84). Shared Library: 10,763 − (147 − 10) = 10,626 expected; app 10,626 items, 90.2 GB (copy 90.18). Headline 303.0 GB = the sum. Added by you: app 60.8 GB, copy 60.82 GB (the copy's "others" row double-counts items with two contributors). Exact match with Ruling 52.
- [x] The 95-frame burst shows as one item whose size is about 180 MB, not one frame's size.
  - 2026-11-29: the Biggest row reads "180.2 MB. Burst of 95 photos. Shared Library. Not on this iPhone. Favourite"; the copy has 95 frames, 180.2 MB.

## 3. On the iPhone (Nico)

**Never run the UI test suite on a physical iPhone with a real library.** The fake library and every `-uitest-*` flag exist only in Simulator Debug builds. On a device the tests run against the real library, and `DeleteFlowUITests` and `ScannerDeleteUITests` go through the delete flow. Since `9400faa` those classes skip on a device and their target builds only for the Simulator (`scripts/check-device-locks.py` enforces both).

Read-only checks on a device use the `MakeRoom-DeviceCheck` scheme only: its app is built with `MAKEROOM_NO_DELETE` (the PhotoKit delete call is compiled out and the app shows a `build.noDelete` marker the tests require), and it runs only `MakeRoomDeviceUITests`, where every tap goes through the allowlists in `DeviceGuard.swift`. The tests skip while the phone is in a call. Keep result bundles outside the repo, because screenshots show real photos.

Before a run: the phone is plugged in and unlocked (`xcrun devicectl device info lockState --device <UDID>` shows `passcodeRequired: false`), Settings › Developer › Enable UI Automation is on, and **Nico is at the phone**: when the runner starts, iOS asks for the passcode to enable UI automation, and if nobody answers within 60 s the run fails before any test with "Timed out while enabling automation mode". After the passcode, nobody touches the phone: the test taps Allow Full Access itself, and a person tapping it first fails the test. Turn on Do Not Disturb with time-sensitive notifications off (Settings › Focus › Do Not Disturb › Apps), or check that no calendar alert is due: a banner over the top of the screen can take a tap meant for Close (DeviceGuard waits banners out, but cannot stop one arriving mid-tap). Building first lets the binary check below run on the exact app that will be installed:

```sh
xcrun devicectl device uninstall app --device <UDID> com.nicojan.makeroom   # test01 needs a fresh install
xcodebuild build-for-testing -project MakeRoom.xcodeproj -scheme MakeRoom-DeviceCheck -destination id=<UDID> -derivedDataPath build/phone -allowProvisioningUpdates
# binary check (below), then:
xcodebuild test-without-building -project MakeRoom.xcodeproj -scheme MakeRoom-DeviceCheck -destination id=<UDID> -derivedDataPath build/phone -resultBundlePath /tmp/mr-device.xcresult \
  -only-testing:MakeRoomDeviceUITests/DeviceReadOnlyUITests/test01_firstLaunchWelcomeAlertAndTiming   # one -only-testing per test; test06-08 open Settings and are rarely needed; test09 (first run: deck, Home and Biggest during and after the scan) and test10 (first-run deck held across the scan's end) each need their own fresh install
grep MRCHECK   # in the xcodebuild output: each reading is one line
xcrun devicectl device uninstall app --device <UDID> com.nicojan.makeroom
xcrun devicectl device uninstall app --device <UDID> com.nicojan.makeroom.deviceuitests.xctrunner
```

The uninstall at the start is also what resets the swipe hint (Ruling 58.2): it plays in the first three decks after an install, and a device run uses some of them (the first-run deck and the zh deck check). Before Nico looks at the hint by eye, reinstall the app; a run that skips the uninstall quietly uses up hints.

The device tests skip outside the DeviceCheck scheme, so `scripts/test.sh all` being green says nothing about them: a change to `MakeRoomDeviceUITests` is untested until it runs on the phone.

Re-check the binary before a run: `deleteAssets:` and `PHAssetChangeRequest` are 0 in every Mach-O of the DeviceCheck `.app` and present in a Debug control build (Ruling 46). Last check 2026-12-02 at `22877a3` (Ruling 62 deck layout): DeviceCheck 0 / 0 in `MakeRoom`, `MakeRoom.debug.dylib` and `__preview.dylib`, Debug control 2 / 2 (all in `MakeRoom.debug.dylib`). Before that 2026-11-30 at `e37d678` (and `b04a7e7` before the 15:43 run): the signed DeviceCheck build 0 / 0, an unsigned Debug control 2 / 2 (counted with `grep -a -o` on the raw bytes; `strings` misses `PHAssetChangeRequest`).

- [x] **Primary size vs Apple's figure:** compare the app's headline with Settings › [your name] › iCloud › Photos. If they disagree by more than a few percent, check whether the Live Photo paired video explains it (spec "Left to the builder").
  - 2026-11-29: they disagree by 15.6%, and the Live Photo videos explain most of it. Settings › [name] › iCloud › Manage Storage shows iCloud Photos 326.9 GB (the iCloud page itself shows only "Photos 30,115 Items"). The app's headline is 282.7 GB. The same-day copy gives originals 282.67 GB (videos 230.31 + photos 52.36, which is the app's figure), Live Photo paired videos 34.76 GB (10,743), and Recently Deleted 7.62 GB (1,210 items). Their sum is 325.05 GB, 0.6% under Apple's figure. **Decided by Nico (Ruling 52):** an item's size now includes its Live Photo video, so the expected headline for this library is about 317 GB plus anything waiting in Recently Deleted.
- [ ] **Delete flow on a test library, never the real one.** Use a throwaway Apple ID or a test library with: a Shared Library item added by another participant, a favourite, an item in an album, a burst, and a Live Photo. Check:
  - the delete list and confirmation 1 name the others' item, and the in-app sheet is followed by iOS's own alert;
  - the burst deletes as one unit with all its frames;
  - the Live Photo deletes with its video;
  - the Done screen says the items are in Recently Deleted and never says space is freed;
  - tapping Cancel in iOS's alert leaves everything on the list with no error wording (both `PHPhotosError.userCancelled` and NSCocoaErrorDomain 3072 count as cancel; only the first was seen in the Simulator);
  - confirmation 1 shows the bursts line ("iOS will ask about N photos") and N matches the number in iOS's own alert;
  - deleting during the first scan: "Checking your list…" can be closed, and if iOS never shows its alert, "iOS has not answered yet" appears after about a minute with a working Close.
- [ ] **Open Photos button** on the Done screen opens Photos (`photos-redirect://`, never tapped in a test).
- [ ] **First run during the scan (Rulings 59 and 61), fresh install:** the first-run deck and Preview show no "Still scanning" banner, and the deck's Close and Undo are fully visible and work while the scan runs; the deck's card does not move when the scan ends. On Home, Biggest and One by one the banner sits at the bottom above the tab bar, and nothing on screen moves when it leaves (Ruling 61 replaced the 40 pt jump). Home says "Still counting, so this number will grow." until the scan ends, then shows the videos/photos split in the same place. At the largest text size the deck shows Close and Undo on separate rows, each on one line. Checked on the phone at `91f9a03` for the deck and at `2435285` for Ruling 61 (see below); the largest text size not yet on the phone.
  - 2026-12-02 06:14, nPhone, fresh install, `7cf44d6` (signed DeviceCheck 0 / 0 delete symbols in every Mach-O, Debug control 2 / 2). test01 passed (40 s), so the first-run deck flow (Ruling 58.3) works on a real device: `timing.firstCardSeconds` 2.2, deck title "最大的在前 · 第 1 個，共 7 個", first card a 95.8 MB video. Biggest: scanner first batch at 1,672 ms, app applied it at 1,967 ms after the grant (about 2.0 s, as before); top 5 correct; banner 7,775 of 30,133 at the read. Observed: the deck opened on 95.8 MB with 7 cards while Biggest shows a 666.7 MB video of Nico's own, because the deck starts from the first batch and the card on screen never moves (58.3); larger finds go behind it. Not yet confirmed by eye that they appear later in the deck. Nico's by-eye pass was started and cut short (he asked for the animated Undo, Ruling 60); the banner/jump checks above are still open. Next: a read-only device test that screenshots the deck during and after the scan and Home/Biggest before and after the jump (only DeviceGuard-allowed taps), so Claude can check most of this item and Nico only judges.
  - 2026-12-02 17:48 and 18:01, nPhone, fresh install each, `91f9a03` (signed DeviceCheck 0 / 0, Debug control 2 / 2). test09 and test10 passed; screenshots kept outside the repo. **Checked by the frames and by eye:** the first-run deck shows no banner during the scan, and Close and Undo sit at y 70, 44 pt tall, fully clear (scan at 47 of 30,138). test10 stayed in the first-run deck from 6 s (1,240 scanned, "1 of 765") to the scan's end at 59 s ("1 of 19,472"): the card's frame never changed (408 × 314 at y 122 throughout), and neither did Close or Undo. On Home the banner is 92 pt from the top of the screen and the Settings gear sits below it at y 106; on Biggest, More options sits at y 106. After the scan both are at y 66, so **the screen jumps 40 pt once** (not 44), the same on Home and Biggest. Still open: Nico to judge whether that jump is acceptable or the banner should move to the bottom, and the "Und / o" wrap at the largest size (not tested on the phone). Two runs before these failed safely: Nico tapped Allow Full Access on the phone himself, and a time-sensitive Calendar banner (Do Not Disturb lets those through) took the deck's Close tap and opened Calendar, nothing changed there. DeviceGuard now waits out a notification banner before every tap and refuses if it stays 10 s. During the scan each of the test's screen reads took 15-20 s, so whether a person feels lag in that window is not measured. Seen in passing: Home during the scan read "Photos 0 KB" next to 134.0 GB of videos, because the scan hands over the biggest items (videos) first.
  - 2026-12-02, Ruling 61 (Simulator only so far): the banner now sits at the bottom above the tab bar, so the 40 pt jump is gone; Home says "Still counting" in place of the split during the first scan; "Start here" keeps one suggestion through the scan; the deck's Close and Undo never wrap (separate rows at the largest size). Next device run: test09 again; its frames for Home and Biggest should read the same y before and after the scan, and its screenshots should show the banner above the tab bar.
  - 2026-12-02 22:45, DeviceCheck built for nPhone at `22877a3` (`build/phone`, signed, 0 / 0 delete symbols; Debug control 2 / 2). Includes Ruling 62 (Delete and Keep pinned at the bottom of the deck) but not 62.1 (`2435285`). Rebuilt 2026-12-03 00:33 at `2435285` (signed, 0 / 0 in `MakeRoom`, `MakeRoom.debug.dylib` and `__preview.dylib`; Debug control 2 / 2), so the run can start from that build. Not installed and not run: test09 waits for Nico at the phone (uninstall first, then test09 alone; check Home and Biggest frames hold the same y in r59.homeDuring/homeAfter and r59.biggestDuring/biggestAfter, and look at the screenshots for the banner above the tab bar and "Still counting" on Home during the scan).
  - 2026-12-03 22:52, nPhone, fresh install, `2435285` (the build above; app code unchanged at `a897f95`). test09 passed (190 s). **Ruling 61 checked on the phone by the frames:** Home's Settings at y 66 and headline at y 415 both during the scan (6.7 s, 1,374 of 30,150) and after it; Biggest's More options at y 66 and first row at y 255 both during (10.8 s) and after. Nothing moves at the scan's end. The banner sits at y 843 (30 pt tall), above the tab bar, on Home and Biggest during the scan and is gone after. The first-run deck at 2.3 s and the Biggest first deck held across the scan's end (opened at 66 s, "1 of 17,362"; the scan ended at 146.5 s, "1 of 21,676") show no banner; Close and Undo at y 70, 44 pt tall; the second deck's card stayed at 408 × 614 at y 126 throughout (`r59.deck2CardSameAsOpened=true`; the first deck's card read x -26 at 2.3 s, which is the swipe hint). **Checked by eye on the screenshots (Ruling 62 and 62.1, phone, dark mode):** Home during the scan says "Still counting, so this number will grow." with no split, and after the scan shows Videos 216.5 GB / Photos 87.2 GB in the same place; the banner "Still scanning: N of 30,150 · order may change" floats above the tab bar; in both decks Delete and Keep sit side by side at the bottom, "Not sure, skip" and "See it bigger" above them, the tally line above those, the card filling the room under the header. Seen in passing: during the scan the banner floats over the bottom of Home's Shared Library card (its answer buttons), which scroll clear of it. Totals after the scan: 303.7 GB, own 213.5 GB / 19,523, Shared Library 90.2 GB / 10,626. Screenshots kept outside the repo. Runner uninstalled; the app left installed for Nico's deck by hand.
- [x] **A deck by hand on the phone (Rulings 60 and 62), Nico:** Delete and Keep sit at the bottom within thumb reach; nothing moves after the first Delete (the "Nothing is deleted yet" notice floats over the top of the picture, and there is no delete-list bar in the deck); Undo brings the card back from the left after Delete, from the right after Keep, and fades it in after "Not sure, skip"; the card reads well in dark mode. All of this is safe on the real library: Delete in a deck only adds to the list (take the items back off afterwards), and nothing is deleted without the list and two confirmations.
  - 2026-12-02, Simulator only: Undo after Keep seen coming back from the right in a 30 fps recording (Ruling 60 checked); `testDeleteAndKeepSitAtTheBottomAndHoldStill` green. Not yet tried on the phone.
  - 2026-12-03 23:20, nPhone, `2435285`, Nico by hand, dark mode: all four pass. Delete and Keep are within thumb reach; nothing moves after the first Delete (the notice floats over the top of the picture, no delete-list bar in the deck); Undo returns the card from the left after Delete, from the right after Keep, and fades it in after a skip; the card reads well in dark mode. Items he put on the list stay there (16 items, 1.2 GB at the time); take them off before a release check. **The DeviceCheck build is too slow to judge by hand:** left installed after test09, it was "so laggy" Nico could barely use it, because DeviceCheck is a Debug configuration (`-Onone`, Swift and the core package unoptimised, debug dylib). The same code built with optimisation was smooth: `xcodebuild build -project MakeRoom.xcodeproj -scheme MakeRoom-DeviceCheck -configuration DeviceCheck -destination id=<UDID> -derivedDataPath build/phone-opt -allowProvisioningUpdates SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule ENABLE_DEBUG_DYLIB=NO`, then `xcrun devicectl device install app`. Binary check on that build: 0 / 0 in its one Mach-O (`MakeRoom`), with a control on the same file (`PHAsset` 108, `PHFetchOptions` 6, the no-delete marker 6) and every Swift compile `-O`, none `-Onone`. So any hand check of speed or feel on the phone uses the optimised build, and the timings recorded from DeviceCheck runs (first row about 2.0 s, the slow screen reads during the scan) are Debug numbers; a release-speed run is still owed.
- [ ] **The Ruling 63 screens on the phone, Nico, optimised build:** in Preview from Biggest, Delete is on the left, Keep on the right, and after a Delete the undo toast appears at the top over the picture while Delete and Keep stay put; the Details sheet is solid, not see-through; Biggest's two menus are one line each; One by one has one big blue "Biggest first" button, a "Surprise me" row and a year list with chevrons and "Start"; with nothing put on the list, a deck's summary leads with "Keep going"; Settings shows no clearing rows when there is nothing to clear; the delete bar's button spans the bar. Say which of these look worse than before. Seen only in the Simulator (light and dark, `ScreenTourUITests`).
- [ ] **Dark mode with the real system switch** (Settings › Display & Brightness). The Simulator's switch didn't reach the app, so colours were proven only with a debug flag.
- [ ] **Shared Library items someone else added:** the warning appears in a deck, "Don't ask again this deck" works, and iCloud-only and Live Photo items from others load in Preview.
  - 2026-11-29, Preview part verified on nPhone. Each item opened in Preview and showed no "Couldn't load" after 30 s, and Details read "Added by: Someone else · Where it is: Not on this iPhone". The items: a 374.7 MB video and Live Photos of 7.5 MB and 8.1 MB, all added by someone else and only in iCloud, plus a 1.1 GB edited video that is only in iCloud. The deck warning and "Don't ask again this deck" need a Keep or Delete tap, so they were not tried on the real library. They are left for the test library (§3 delete flow).
  - 2026-11-30, `b04a7e7`: the shared iCloud-only video (374.7 MB), the iCloud-only edited video (1.1 GB) and a shared iCloud-only Live Photo (23.9 MB) each loaded in Preview with no "Couldn't load" after 30 s. The Live Photo's Details read came back empty, and no Live Photo matching "added by someone else" alone or "Not on this iPhone" alone turned up within 20 swipes of the Live Photos filter. test05 then failed at cleanup: DeviceGuard refused "Clear all" because it was not hittable (the chip row had scrolled away). That is a safe refusal of an allowlisted button, not a guard problem.
- [ ] **Performance:** the Biggest list shows the top items within about 3 s of the first scan starting; scrolling stays smooth with the full library; a video downloads only when played.
  - 2026-11-29, nPhone, fresh install, 30,115 items. The first row showed 4.1 s after Allow Full Access, and that includes the test's tap on the Biggest tab. The first row was the library's largest item (6.4 GB, checked against the copy). At 10 s the top 5 were the true top 5, with 17,884 of 30,115 items scanned. The full scan settled in about 60 s. Close to the 3 s target, but not under it.
  - Scrolling: 5 fast flings of the full list averaged 83 fps. Hitch time ratio was 10.5, 28.1, 14.1, 0 and 0 ms/s: the first flings hitch while thumbnails load, and the later ones are clean. Nico to judge by eye whether that feels smooth. Whether a video downloads only when played was not measured.
  - 2026-11-30, Ruling 55 changes made, not yet measured on the iPhone (it was locked at 02:35, so the device run was skipped). Simulator, 3,046 items: the first batch now leaves the scanner 157-167 ms after the scan starts, down from 588-616 ms. Thumbnails are decoded off the main thread. Next device run: uninstall, then DeviceCheck test01 (records `timing.firstRowSeconds` and the new `timing.scanPhases`) and test04 (hitches).
  - 2026-11-30 15:43, nPhone, fresh install, `b04a7e7`, 30,105 items. **The first row showed 4.2 s after Allow Full Access (4.1 s before Ruling 55), so the change did not move the device number.** The scanner's own marks, in ms from the scan's start: survey 1,173, contributors done 1,544 (371 ms, first device measurement), order 1,583, first batch of 12 sent 1,661. The scanner therefore hands over the first rows at about 1.7 s; the other 2.5 s lie between Allow Full Access and the scan's start, the test's tap on Biggest, rendering, and XCUITest's own polling. The first row was 1.1 GB, the largest item outside Recently Deleted. Scrolling: 5 flings averaged 83.9 fps, hitch time ratio 14.1, 10.5, 0, 7.0 and 0 ms/s (mean 6.3, was 10.5), 4 / 3 / 0 / 1 / 0 hitches. test01 then failed on a later read: the accessibility snapshot took about 60 s while the scan ran (`timing.rowsAt10s` was recorded at 90 s, not 10 s) and the next query, for the scan banner, failed to get a snapshot. The app was busy scanning and was not stuck: test02 then found the scan finished.
  - Next run (Ruling 57, `e37d678`): `timing.scanPhases` now ends with `app: granted=0 scanStart=… batchApplied=… tabsShown=… biggestShown=… rowShown=…` in ms from iOS's grant. tabsShown to biggestShown is the test's tap on Biggest, so rowShown minus that gap is what a person waits. `timing.rowsRead` gives the real time of the "10 s later" reading. Nico still has to judge whether the result is close enough to 3 s.
  - 2026-11-30 20:52, nPhone, fresh install, `3a8db06` (DeviceCheck binary 0 / 0 delete symbols, Debug control 2 / 2), 30,108 items. test01 passed (the first attempt at 20:42 timed out on the automation passcode before any test ran), then test02-test05 passed in a second runner launch. **Timeline, ms from Allow Full Access:** tabsShown 80, scanStart 258, batchApplied 1,874, biggestShown 2,063 (the test's tap, 1,983 ms after the tabs), rowShown 2,155. Scanner marks: survey 1,151, contributors 1,502, order 1,543, first batch of 12 sent 1,615. The formula rowShown minus the tap gap gives 172 ms, which undercounts: the rows only exist from batchApplied. A person who taps Biggest at once sees "Still looking" until 1.87 s and the first row about 0.1 s later, so **about 2.0 s from Allow Full Access to a visible row**, in the unoptimised Debug build. The test's own `timing.firstRowSeconds` read 4.1 s; the 2 s difference is XCUITest waiting and polling, not the app. Nearly all of what a person waits is the scanner (1.6 s), and the app adds 258 ms before the scan starts and about 0.26 s after the batch leaves the scanner. First row 1.1 GB (the largest item outside Recently Deleted). `timing.rowsRead` read 15.4-17.0 s after the grant (the test's reads are slow during the scan, not the app), top 5 correct, banner 5,630 of 30,108. Totals after a 49 s scan settle: 303.0 GB, own 212.8 GB / 19,481 items, Shared Library 90.2 GB / 10,626, added by you 60.8 GB, by others 29.4 GB. test03: `openBiggest`'s snapshot control passed in test03, test04 and test05; `burst.unreadReads` 0, 53 rows passed, burst found (95 photos, 180.2 MB). test04: 83.3 fps, hitch time ratio 17.5 / 7.1 / 21.1 / 7.0 / 0 ms/s (mean 10.5; 4 / 2 / 4 / 1 / 0 hitches), so Ruling 55's thumbnail change is still unproven (mean 6.3 last run, 10.5 the run before that). test05: all four Preview items loaded with no "Couldn't load" after 30 s, and this time the shared Live Photo's Details read came back in full (Added by: Someone else, Not on this iPhone). App and runner uninstalled afterwards.

## 4. Traditional Chinese on a Taiwan-region iPhone (Nico, then a native reader)

Set the iPhone to 繁體中文（台灣）, region Taiwan, and walk every screen. Confirm against iOS's own wording:

- [x] The access-help step names the Settings option 「完整取用」 (taken from the alert's 允許完整取用; the Settings › 照片 screen itself was never read). Check what iOS Settings actually shows there.
  - 2026-11-29, read on nPhone (iOS 27.2.1, Settings launched in zh-TW): Settings › 隱私權與安全性 › 照片 › 照片空間 offers 無 / 受限制的取用權限 / 完整取用權限, and the Photos list shows each app's level as 完整取用權限 / 受限制的取用權限 / 只加入照片 / 無. The iOS 27.2 Simulator shows the same. The access-help string now says 「完整取用權限」 (Ruling 50). The English option name "Full Access" was not read in English Settings.
- [ ] The drawn permission prompt on the Welcome screen matches the real alert word for word and in the same order. In the iOS 27.2 Simulator the alert reads Select Photos / Allow Full Access / Don’t Allow and 選取照片 / 允許完整取用 / 不允許.
  - 2026-11-29, nPhone: the system language is English, so the real alert read "Allow “Make Room” to access your photo library?" with Select Photos / Allow Full Access / Don’t Allow, top to bottom, the same order as the drawn prompt. The zh-TW drawn prompt reads 選取照片 / 允許完整取用 / 不允許. The real zh-TW alert needs the phone itself set to 繁體中文 (the alert ignores the app's language).
- [ ] 喜好項目 and 關閉 match Apple's Photos and Settings.
- [ ] The "iOS will ask you N times" line matches the alert's 「刪除」 button.
- [ ] "Size unknown" reads 無法得知大小 everywhere.
- [ ] A native reader checks the strings added in the final fix wave, especially 連拍照片 and 一直沒有變化 (see `git show 31b58d8 -- MakeRoom/Resources/Localizable.xcstrings`).
- [ ] No Mainland terms anywhere (視頻, 屏幕, 設置, 相冊, 存儲, 設備, 撤銷).
  - 2026-11-29, nPhone, app launched in zh-Hant-TW: none of the seven terms appeared on Welcome, Home (all of it), Settings, Biggest, More options, Preview, Details, One by one or a deck. The delete list, confirmations and Done screen were not reached (delete flow). Screenshots are kept outside the repo. Still needs the native reader.

## 5. App Store Connect (Nico)

- [ ] Reserve the name **Make Room** (US) and **照片空間** (Taiwan). Subtitle "Free up photo storage" / 「幫照片騰出空間」. If either name is taken, stop and pick a new one before anything else.
- [ ] App icon chosen (Ruling 6, concepts at https://claude.ai/artifact/AEEWQSG7nz31JpT3UFEHDA); a 1024 px light, dark and tinted set is added to the AppIcon asset in a small commit.
  - 2026-11-30: Nico picked concept 1 and asked for it to read at phone size and look like a current iOS icon. The redrawn light, dark and tinted set is in `2a6da78` (Ruling 54, `design/icon/make-icon.py`). Left unticked until Nico has seen it on a Home Screen.
- [ ] App Store description, English and Taiwan Chinese, says plainly that no data leaves the iPhone. Since Ruling 58.4 the Welcome screen no longer says it; Settings and the store page are where a person reads it.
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
