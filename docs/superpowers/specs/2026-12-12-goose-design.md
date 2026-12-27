# The goose · design

**Superseded 2026-12-27 (Nico):** the goose is gone from the whole app; see Ruling 79, fourth and fifth updates. Kept as a record.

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
- **Delete bar (revision 2):** a large goose (160 pt tall, taller than the bar) standing at the bar's right end, its feet on the bar's bottom edge, hanging 10 pt past the bar's right edge and drawn over the bar and "Check and delete". It takes no taps (a tap on it reaches the button) and sits outside the bar's accessibility element, so the bar's frame stays the bar's. The bar always uses its two-line layout while the goose shows: on one line the button ends where the goose stands and the goose covered "delete". The undo toast and the scan banner are drawn above the goose's head, so it never covers Undo. When the list grows it flicks its broom (0.35 s). When the item just added is 250 MB or more, it does the full sweep instead (0.7 s): one big stroke, the broom wound up behind, then swung through to the ground in front as the head goes down (Ruling 78). (Revision 1 had a 30 pt goose at the end of the line; Nico on the phone: "way, way too small".)
- **The delete list's first item:** it brings the bar with it, and the goose arriving with it still flicks: the cue is kept above the bar, and a goose that appears plays a cue less than half a second old.
- **Deck (revision 2):** the goose stands on the photo's top-right corner, drawn over the photo: 160 pt, never more than 40 % of the card's width or 45 % of its height (`GooseSize.onCard`). It sits outside the card's own view, so a swipe moves the card out from under it and the next card comes in under its feet. On every Delete, tapped or swiped, it does the full sweep, one big stroke towards the trash can that lands at 0.32 s, and the card shrinks down into the trash can on the Delete button (0.4 s, `CardView.leave`); the goose's cue is given as the card starts to go, not when the count changes after it. Keep still flies the card off to the right. With Reduce Motion the card fades and the goose stands still. The goose at the end of the deck's count line is gone. The first card's note floats over the foot of the picture, under the goose, so it never hides it (Ruling 78; over the top it covered the goose). Delete and Keep stay labelled buttons. (Revision 1 had a 26 pt goose by the count; Nico wanted the top-right goose from the first mockups back, standing on the photo "so the sweeping into the trash can makes more sense".)
- **Scan banner:** a tiny goose sweeping on a loop at the start of "Still scanning".
- **Deck still looking:** the goose sweeping in place of the spinner while the first scan has nothing to show yet.
- **End of a deck and the reminder:** a larger goose (72 pt) above the words that does one small hop when the screen appears.
- **Done (after a real delete):** the goose standing next to the green tick, broom down. It is calm, not celebrating, since the items are in Recently Deleted.
- **Welcome:** the goose standing above the title.
- **Blink:** every few seconds, everywhere it shows.

## Rules for every placement

- It is decorative: `accessibilityHidden`, no hit testing, no new strings.
- **Reduce Motion:** no flick, sweep or hop, and the scanning goose stands still. The blink stays, since it isn't motion across the screen.
- **Accessibility text sizes:** the goose in the bar and the banner hides, so the words get the room, and the bar goes back to choosing one line or two by itself. The deck's goose stays (it covers the photo, not words) and shrinks with the card. The others (end of deck, Done, Welcome) stay.
- **Layout:** the goose changes no layout except that the delete bar always uses its two-line layout while the goose shows (revision 2). Delete and Keep never move. On the end-of-deck screen it shows only when everything fits without scrolling.

## Revision 2 (2026-12-12 evening, Nico on nPhone)

Picked in the browser mockup `goose-corner-v3` (`.superpowers/brainstorm/`, not in git): "standing on the photo", corner goose 160, 0 pt down from the photo's top, bar goose 160 hanging 10. Also from this round, not about the goose: an 8 pt gap between the bottom stack and the floating tab bar from iOS 26 (the delete bar touched it), and pinch to zoom on the deck's photo (main design doc, §5). Not yet seen by Nico on the phone: the sweep into the trash can and pinch to zoom (installed at the end of the session). Open to look at on the phone: how much of a photo the 160 pt goose covers, the bar goose over the last row of Biggest when scrolled to the bottom (its head rises about 40 pt above the bar), and where exactly the swept card lands (the trash can's place is estimated from the card's size, `CardView.trashCan`).

## Left to the builder

The exact pivot and timing curves and the blink interval (a random 3 to 6 s). Sizes are Nico's picks (revision 2), in `GooseSize`.
