# The goose · design

2026-12-12 · branch `feat/goose` · Nico asked for it ("make the design more delightful"), shaped it through the mockups in `.superpowers/brainstorm/` (not in git), then said to pick what's worth building and build it while he was away. So this doc records Claude's calls, not choices Nico made, and he reviews them on the branch before it merges into `build/v1`.

## Why

Make Room asks people to throw things away, and for the audience (Nico's parents) that is a nervous job. A small, calm character with a broom makes it feel like tidying, not losing. Duolingo's Duo is delightful because he reacts to what you do. He is not on every pixel, so the goose reacts, and stays still and small the rest of the time.

## Goals, non-goals, anti-goals

- Goals: one recognisable goose (flat, side view, white dot eye, holds a broom at mid-length) that turns up at the moments that matter: the first scan, putting something on the delete list, the end of a deck, the Done screen, the Welcome screen.
- Non-goals for this round: sound, a name, speech bubbles, a new app icon, the goose following your finger, a growing pile, milestones, petting it.
- Anti-goals:
  - The goose never says or implies that something is deleted when it is only on the list.
  - It never appears on the delete list, the confirmation sheet or iOS's own alert.
  - It never takes a tap, never moves a button, never slows a decision, and adds no words.

## Approaches considered

1. **Peek from a different corner of each screen** (the first renders). It looked busy, the deck had no free corner, and on Biggest it was squeezed between controls.
2. **Trash can and filing cabinet in place of Delete and Keep.** Dropped. A can whose lid closes says "gone", which breaks the app's promise. A cabinet doesn't mean "Keep" to most people, and icon circles are weaker buttons than the labelled ones there now.
3. **The goose minds the delete list (picked).** It lives in the delete bar on Home, Biggest and One by one, and next to the deck's own count in a deck. Every Delete lands where the goose is, so the goose has a job and one home.

## What gets built

- **Art:** the v8 mockup goose, drawn in code from its SVG paths, with a light and a dark palette (lighter head and softer browns on black). The broom is held in the beak, at mid-length, in every pose.
- **Delete bar:** a small goose (30 pt tall) at the end of the "Delete list: …" line. When the list grows it flicks its broom (0.35 s). When the item just added is 250 MB or more, it bends down and does a full sweep instead (0.7 s).
- **The delete list's first item:** it brings the bar with it, and the goose arriving with it still flicks: the cue is kept above the bar, and a goose that appears plays a cue less than half a second old.
- **Deck:** the same small goose at the end of "This deck: … on your delete list", reacting the same way. Delete and Keep stay as they are.
- **Scan banner:** a tiny goose sweeping on a loop at the start of "Still scanning".
- **Deck still looking:** the goose sweeping in place of the spinner while the first scan has nothing to show yet.
- **End of a deck and the reminder:** a larger goose (72 pt) above the words that does one small hop when the screen appears.
- **Done (after a real delete):** the goose standing next to the green tick, broom down. It is calm, not celebrating, since the items are in Recently Deleted.
- **Welcome:** the goose standing above the title.
- **Blink:** every few seconds, everywhere it shows.

## Rules for every placement

- It is decorative: `accessibilityHidden`, no hit testing, no new strings.
- **Reduce Motion:** no flick, sweep or hop, and the scanning goose stands still. The blink stays, since it isn't motion across the screen.
- **Accessibility text sizes:** the small goose in the bar, the banner and the deck count hides, so the words get the room. The larger ones (end of deck, Done, Welcome) stay.
- **No placement changes a layout:** in the delete bar and the deck's count the goose stands just past the words' end and rises into the space above, so no line grows taller and Delete and Keep never move. On the end-of-deck screen it shows only when everything fits without scrolling.

## Left to the builder

The exact pivot and timing curves, the blink interval (a random 3 to 6 s), and how big the goose is in each place, within the sizes above.
