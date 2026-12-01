# Proposal: first rows from a sorted fetch, before the survey ends

_2026-11-30 · status: proposal only, nothing built. Waits for Nico's decision after the Ruling 57 timeline run._

## The problem in numbers

Device run 2026-11-30 15:43 (DeviceCheck, which builds with Debug settings so the scanner's CPU-bound code runs unoptimised; nPhone, 30,104 items): the scanner handed over its first batch 1,661 ms after the scan began (survey 1,173, contributors +371, order +39, mapping 12 items +78). The first Biggest row was visible 4.2 s after Allow Full Access. So about 2.5 s of the 4.2 s is outside the scanner and includes the test's own tab tap; the Ruling 57 timeline will split it.

This only matters on a launch with no usable cache: the first launch, a cache version bump, or iOS clearing Caches when storage is low. With a cache, rows come from it at once.

## The idea

Before the survey enumerates the whole library, run one small fetch that is likely to contain the largest items, map just those, and send them to the app as a preview. The survey and the real scan then run exactly as now and replace the preview.

1. **The fetch.** A new `PHFetchOptions` built from `AssetMapper.fetchOptions()` (same hidden-item and burst rules as the full scan), never the scan's own `options` object: a `fetchLimit` left on that object would cut the survey to 40 items, and the finished scan would then remove everything else and prune its saved choices. Plus `predicate: mediaType == video`, `sortDescriptors: [duration descending]`, `fetchLimit: 40`. PhotoKit cannot sort by file size (size lives only on `PHAssetResource`, behind the hidden `fileSize` key), so duration is the proxy. This is a weaker proxy than the scan's own (`ScanOrder` ranks videos by duration × pixels): 40 long low-resolution clips can push a short 4K or slow-motion video out of the preview, and the scan's first batch then inserts it above rows the person may be about to tap. Mapping gives the preview real sizes, so its own order is right; what it can miss is items it never fetched. A second limited fetch sorted by `pixelWidth` would narrow the gap at the cost of one more fetch. Unverified: that `duration` is accepted as a sort key on a device. A one-off Simulator check settles it; if it is refused, the preview is skipped (nothing breaks), not worked around.
2. **Map and pick.** Map the 40 with `AssetMapper.mergedItem`, sort by real size, and send the largest 12 (one screen, `LibraryScanner.firstBatchSize`). At the measured rate (78 ms for 12 items) mapping 40 costs about 260 ms, so mapping only the first 12 by duration is the cheaper variant; pick after the Simulator check.
3. **Where it runs.** Inside `runFullScan`, in the same one-run-at-a-time chain, after the access check and the change token, before `survey`, and **only when the scanner holds no cache**. `runFullScan` also serves the expired-token fallback of a reconcile and "Scan library again"; there the cached rows are already on screen and the preview would only add its 100-300 ms. No new actor, no new run.

## Shared items before the contributor set is known

The contributor set (who added each Shared Library item) is only known after the survey: `trustedContributors` needs the survey's personal IDs to check the hidden fetch was not ignored. Without it, `AssetMapper.scope` already maps a shared item to `.sharedOthers`, the cautious answer that keeps totals right.

Recommendation: the preview holds back shared items and sends only `.personal` ones (and `.unknown`, which the scan would show the same way). Then no row ever changes from "added by someone else" to "added by you" a second later, which would confuse exactly the people this app is for. If all 12 largest are shared, the preview is thinner or empty and the screen behaves as it does today. On the test phone about 30% of the bytes are in the Shared Library (90.2 GB of 303 GB), so a few of the 12 would likely be held back; a query on a fresh `Photos.sqlite` copy (the 40 longest videos, how many are in the Shared Library) would give the real share before deciding. The alternative, sending them as `.sharedOthers` and letting the scan correct them, is faster on shared-heavy libraries but shows a wrong label briefly; I would not take it.

## Merging without duplicates or wrong counts

- **A new event, not `.batch`.** `ScanEvent.preview([LibraryItem])`. The app puts these into `itemsByID` by id like a batch, but does not add them to `received`, so the banner's "N of total" never counts an item twice. When the scan's own batch carries the same id, the dictionary write replaces the preview item (same id, now with the trusted scope).
- **Event order.** `.fullScanBegan` must go out before the preview. `consume` sets `hadItemsAtStart` from `itemsByID` at `.fullScanBegan`; a preview arriving first would make an empty first launch look like a cache and could steer the empty-library rule (Ruling 29). Today `.fullScanBegan` is yielded after the survey; it moves to the start of `runFullScan` (its other effects, resetting the banner, are the same either way).
- **Items that vanish.** The scanner's cache and `removed` list never see preview items, so nothing changes there. If a preview item is deleted in Photos before the scan reaches it, the scan never sends it, and `pruneAfterScan` already drops every app item not in `existingIDs()` when the scan finishes.
- **The banner during the preview.** With `.fullScanBegan` first, the banner would read "0 of 0" beside 12 rows for about 1.3 s, until `.started(total:)` arrives after the survey (`ShellChrome.swift`). Today "0 of 0" only shows over an empty list. The banner needs a no-total state for this window (for example "Still scanning · order may change" without the count), which means a string in both languages and a native zh-TW read.
- **Counts on screen.** `hasFullItemSet` stays false until the scan finishes, so Biggest says "Still looking" for empty results and Home's totals behave as they do during any first scan (they grow as batches arrive). The preview adds at most 12 items to those running totals early, all of which the finished scan confirms or prunes.
- **Bursts.** The preview is videos only, so no burst merging is involved.
- **Cancellation.** The preview checks `Task.isCancelled` like the batch loop and sends nothing after a cancel. Items it already sent stay in `itemsByID` if the scan is then cancelled, and the next scan's `hadItemsAtStart` counts them as a cache, which holds back the empty-library rule. Batches of a cancelled scan already do this today; the preview adds up to 12 items to it.

## What it would save

Scanner side, estimated (not measured): one sorted, limited fetch should take tens of ms, plus about 78 ms to map 12 items, so preview rows would leave the scanner roughly 150-300 ms after the scan began instead of 1,661 ms, about **1.4 s earlier**. The full scan then finishes about 100-300 ms later than now, since it does the preview's work first.

All of these numbers come from the unoptimised DeviceCheck build. A Release build runs the survey's Swift code optimised (the PhotoKit share is the same), so both the scanner's 1.66 s and the saving would likely be smaller; there is no Release baseline yet. Measuring one would need a Release-like timing build, which does not exist today.

What a person sees: at most that 1.4 s off the 4.2 s, and only if the app side does not hold the rows back for some other reason. If the timeline run shows that most of the 2.5 s outside the scanner is the test's tap plus app work after `batchApplied`, the preview moves that later step earlier but cannot shrink it. So the decision depends on the timeline:

- `scanStart` and `batchApplied` close to the scanner's marks, and `rowShown − (biggestShown − tabsShown)` near 3 s: the target is met for a person; don't build this.
- `batchApplied` early but `rowShown` late after the tap: the delay is drawing the row (thumbnail, layout); the preview does not help, look there instead.
- Person-visible time well over 3 s with the scanner's 1.66 s as the largest part: the preview is worth building.

## A smaller option

Move the contributor lookup after the first batch: map the first 12 with no contributor set, send the personal ones, then fetch contributors and carry on. Saves the 371 ms contributor phase from the first row with no new fetch and no PhotoKit sort question, but still waits for the 1.2 s survey. Same merge rules (hold back shared items until the set is known), plus one more: shared items mapped before the set exists must be mapped again once it does. Otherwise they reach `fresh` and the saved cache as `.sharedOthers` while `contributorsTrusted` is true, and "added by you" would be wrong until the next full scan.

## Cost if built

About 60-100 lines in `LibraryScanner` and `consume`, one new event, a banner state with its strings in both languages, tests for the order rule (`.fullScanBegan` before `.preview`), the no-double-count rule, the cache-only condition, the separate fetch options and the shared hold-back, and one device run to measure it.

## After the timeline run (2026-11-30 20:52)

A person who taps Biggest at once sees the first row about 2.0 s after Allow Full Access (scanStart 258 ms, batchApplied 1,874, rowShown about 0.1 s after that), under the 3 s target even in the unoptimised build. The test's 4.1 s is XCUITest overhead. And 4 of the 5 largest items on the test phone are Shared Library items, so the recommended shared hold-back would leave the preview nearly empty. Recommendation: don't build this unless a slower phone or a larger library shows a person-visible time well over 3 s.
