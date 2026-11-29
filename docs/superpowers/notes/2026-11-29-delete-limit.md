# Delete-request limit

Question: how many assets can one PhotoKit `deleteAssets` request take?

Answer: at least 10,000. `DeletePlanner.maxPerRequest` is 10,000, the cap set in the plan. The real limit may be higher; it was not probed past 10,000.

## Setup

- Runtime: iOS 27.2 (24B8117), Xcode 27.2.
- Device: throwaway simulator "MakeRoom-DelTest", iPhone 18 Pro, deleted after the run. Nothing ran on a physical device or the Mac's Photos library.
- Spike: `spike/` (`com.nicojan.sizespike`), launch arg `-deltest N` creates N tiny images, then deletes them in one request. UI test `SizeSpikeUI` taps the system alert.
- Command: `TEST_RUNNER_DELTEST_N=<N> DELTEST_N=<N> xcodebuild test -project SizeSpike.xcodeproj -scheme SizeSpikeUI -destination "platform=iOS Simulator,id=<udid>"`.

## Results

| N | RESULT line | Wall clock for the whole xcodebuild run |
|---|-------------|-----|
| 500 | `RESULT: DELTEST n=500 created in 8.4s; one delete request OK in 5.2s (incl. alert); remaining visible 0` | 58 s (includes first build) |
| 2000 | `RESULT: DELTEST n=2000 created in 22.9s; one delete request OK in 2.8s (incl. alert); remaining visible 0` | 36 s |
| 10000 | `RESULT: DELTEST n=10000 created in 101.4s; one delete request OK in 11.6s (incl. alert); remaining visible 0` | 122 s |

Each run reported the requested N, so the environment variable reached the test.

## iOS alert buttons

The system alert shows two buttons: "Don’t Allow" and "Delete". The existing test taps "Delete" unchanged, so no spike source change was needed. The apostrophe in "Don’t Allow" is a curly one.

## Notes for the build

- The delete request itself took about 3 to 12 s including the alert, and grew with N. The app should show progress and not assume instant completion.
- Simulator timings are not iPhone timings; treat them as a rough guide.
