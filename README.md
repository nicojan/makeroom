# Make Room · 照片空間

A free iPhone app that shows which photos and videos use the most iCloud storage, including ones that aren't downloaded to the phone, and helps you choose what to delete. Built to be easy for anyone, including people who aren't comfortable with technology. Launches in English and Traditional Chinese (Taiwan).

Status: design approved, build not started. License: MIT.

## Where things are

- Design: [`docs/superpowers/specs/2026-11-28-makeroom-design.md`](docs/superpowers/specs/2026-11-28-makeroom-design.md)
- Clickable mockups (English and 繁體中文): source in [`design/mockups/`](design/mockups/); published copy at https://claude.ai/artifact/5gUEK9ef6ufVb4GbnyjY4q (private)
- Feasibility spike (iOS + macOS SwiftUI app used to verify the hidden PhotoKit properties on a real library): [`spike/`](spike/)
- Ground-truth queries against the Mac's `Photos.sqlite`: [`spike/ground-truth.sql`](spike/ground-truth.sql)

## Process so far (2026-11-28)

1. Researched similar apps. None documented Shared Library support or sizes for cloud-only items.
2. Spike on Mac and iPhone 16 Pro Max: file sizes, Personal/Shared split and "added by me" all matched the Photos database exactly; full scan took 46 s on the phone. Organizer detection and Recently Deleted contents are blocked for third-party apps.
3. Design reviewed by a builder check and a UX review, then simplified for less tech-savvy users (plain words, one clear next step, labelled buttons, larger text).
4. Bilingual mockups; English copy checked with the humanizer rules; Chinese uses Taiwan vocabulary and Apple's own Photos terms.
5. Name chosen: Make Room / 照片空間 ("Reclaim" was taken).

## Next

- Reserve the name in App Store Connect (US and Taiwan) and run a trademark search.
- Write the step-by-step build plan.
- Test the mockup with real users (parents) before building the UI.
