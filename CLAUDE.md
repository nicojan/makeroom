# Make Room · 照片空間

Free iOS app (iPhone first) that finds the largest items in iCloud Photos, including cloud-only ones, and helps people delete what they choose. Public repo `nicojan/makeroom`, MIT.

## Source of truth

- Design: `docs/superpowers/specs/2026-11-28-makeroom-design.md` (revision 3, with revision 4's note on top). Read it before planning or building; it overrides anything here that seems to conflict. **On `feat/swipe-first` the app is the swipe deck:** `docs/superpowers/specs/2026-12-14-swipe-first-design.md` (revision 4) replaces the navigation, Home and Biggest parts. Newest decisions: Ruling 79 and its updates in `docs/superpowers/notes/2026-11-29-build-rulings.md`.
- Mockups: `design/mockups/` (`Main.dc.html` holds all screens and both languages; the other files are thin wrappers; they show the design before swipe first). Published copy: https://claude.ai/artifact/5gUEK9ef6ufVb4GbnyjY4q (private to Nico).
- Spike: `spike/` (xcodegen `project.yml`; `Sources/M0.swift` shows the exact hidden-PhotoKit calls that work). Ground truth for counts and sizes: `spike/ground-truth.sql` against a copy of `~/Pictures/Photos Library.photoslibrary/database/Photos.sqlite`.

## Rules that are easy to break

- **The audience includes people who aren't comfortable with technology** (Nico's parents). Plain words only, one obvious next step per screen, labelled buttons, body 17 pt, controls ≥44 pt, Dynamic Type, dark mode. **Say less (Nico, 2026-12-27):** don't show information a person doesn't need for the next step, and never the same thing twice on a screen; the safety words stay (the first Delete's notice, both confirmations, the steps to get the space back). No mascot. Use the terminology table in the design doc; never "mark", "review", "organizer", "scope" in the UI.
- **Nothing is ever deleted without the delete list plus two confirmations** (in-app sheet, then iOS's own alert). The app can't empty Recently Deleted and must never claim space is freed while items sit there.
- **Two languages from day one:** English and Traditional Chinese with **Taiwan Mandarin vocabulary** (台灣華語, zh-Hant-TW). Never Mainland terms (視頻, 屏幕, 設置, 相冊, 存儲, 設備, 撤銷). Match Apple's own zh-TW Photos wording. Use String Catalogs with plural variants; no sentence concatenation.
- **English UI copy must pass the mcp-humanizer check** (`humanizer_check_text`, content_type `label`): no em-dashes, no AI-tell phrasing.
- **Hidden PhotoKit keys** go only through the capability-checked `HiddenPhotoKit` layer, and every private call goes through an Objective-C `@try/@catch` shim: some raise NSExceptions Swift cannot catch. Check `responds(to:)` for both `key` and `isKey`.
- **Never run destructive tests on Nico's real photo library.** Delete tests run in the iOS Simulator or on a throwaway test library only.
- iOS 18+, iPhone only for v1, SwiftUI, Swift 6, no third-party dependencies, no analytics, no network code. Bundle ID `com.nicojan.makeroom`, team `3CY4DX3K45`.
- Markdown: never hard-wrap. Commits: `<type>: <description>`; stage named paths, never `-A`.
