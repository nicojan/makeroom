# Swipe first: the deck is the app (design revision 4)

**Changed 2026-12-27 (Nico), built:** no goose anywhere in the app, and one shade for the whole card. Waiting shows a plain spinner. The first Delete's notice sits at the top of the picture, inside the card, with an outline of its own. The first card's "N items here" note is gone: the count under the deck's name is enough (Nico: "we overwhelm the user"). For the same reason Your space says "Still counting…" once and has no scan banner; its library card shows only with a Shared Library (or hidden or unknown-size items); Settings lists only what this iPhone will not tell the app, never what works; and only the one biggest year is marked, "Uses the most space" (never a month, never an only year). When Your space is opened during the first scan, the library card goes below Things you kept and Settings, so its coming moves neither; otherwise it sits above them. A deck that skipped favourites ends with an Include favourites button, since "You've seen everything" is not true without them. The safety words stay: the first Delete's notice, the two confirmations, the steps to get the space back. A milestone is a success haptic and the VoiceOver line, with nothing moving on screen. Point 2 of the scrutiny below is history. See Ruling 79, fourth and fifth updates.

_2026-12-14 · branch `feat/swipe-first` (from `feat/goose` at `af3b6b3`) · supersedes the parts of `2026-11-28-makeroom-design.md` (revision 3) named below; everything else there still holds._

## Why

Nico, 2026-12-14: "I meant we shouldn't have a screen of a list of items … that should show each media piece by piece." Then: "on launch, the first screen should dive right into swiping", "I'm trying to do the whole Snapchat fastest way to what the user needs to do route." He picked "drop the list, one by one only" over Claude's recommendation to keep it, and asked Claude to scrutinise the plan, add improvements, follow best UI/UX practice, make it delightful, and use more colour, then proceed on its own.

What the person needs to do is get space back. So the fastest route is: open the app → swipe → Check and delete → confirm. Every screen that is not on that route moves one labelled tap away.

## Goals

- Every launch (after Photos access) opens straight onto a card. No Home, no tab bar, no list to choose from.
- The way to delete is on the same screen as the card, always in reach.
- Everything else (storage totals, Recently Deleted, Kept, Settings, other decks) is one labelled tap away.
- More colour and a few moments of delight, without breaking contrast, Dynamic Type, dark mode or Reduce Motion.
- Kept items stay away for a year, then may come back.

## Non-goals

- No new ways to filter. The Biggest tab's filters (type, size, who added, sort, group, saved shortcuts) go away with it; only what decks already offer stays (Videos only, Skip favourites, by year/month).
- No change to deleting: the delete list and both confirmations stay exactly as they are.
- No change to scanning, hidden PhotoKit, or MakeRoomCore's query code (the app stops using parts of it; it stays).

## Anti-goals (a failure even if it works)

- Hidden navigation. Snapchat's speed comes with unlabelled icons and secret swipes, which is what makes it hard for older people. Every control here has words.
- A screen that shouts. Colour marks which deck you're in and celebrates progress; the photo stays the star.
- Anything that makes deleting easier than the rules allow (one swipe never deletes; the delete list and two confirmations stay).
- Claiming space is free while items wait in Recently Deleted.

## Scrutiny of the plan as shown to Nico, and what changed

1. **"1 of 29,941" is discouraging** in a real library and says nothing about space. → The header shows the deck's name as a coloured button; the count moves to a small caption under it. The number that grows and gets celebrated is the space on the delete list.
2. **Two geese on one screen** (the card's goose and the delete bar's goose) would compete. → On the main screen only the card's goose stays; the delete control has no goose. The bar goose retires with the bar (Ruling 77 put it on a bar that no longer exists; the card goose and its trash-can sweep carry the character). Noted for Nico.
3. **A full delete bar under four buttons is too tall** on an iPhone SE. → The existing tally line under the card ("This deck: 0 on your delete list · 0 KB") becomes the delete control: hidden while the list is empty, then a full-width labelled button "Check and delete · 12 items · 4.2 GB". No new row, and it never appears under a finger: it replaces a line already there and keeps that line's height reserved.
4. **"Menu" as one drawer for everything** buries the deck choice, which Nico asked about ("something visible for switching"). → Two labelled controls: the deck's name in the header ("Biggest first ⌄") opens **Choose what to look at**; **Menu** opens **Your space** (totals, Recently Deleted, Kept, Settings).
5. **"Close" means nothing** when the deck is the app. → No Close. The deck's end ("You've seen everything here") offers the other decks and Check and delete.
6. **The scan banner moved the buttons** when it left (Ruling 61). → While the first scan runs, the deck caption says "Still finding your biggest items…" in place of the count. Nothing on screen changes size.
7. **Restarting Biggest first every launch** ignores a choice someone made (Videos only, a year). → Launch reopens the last deck kind and its options (Surprise me gets a fresh shuffle; a period that has nothing left falls back to Biggest first). First ever launch: Biggest first.
8. **The 20-item reminder** (Ruling 58.1) stays: people swipe, leave and never delete.

## Approaches considered

- **A. The deck is the root screen (picked).** The app's root after access is the deck screen; Your space and Choose what to look at are sheets over it. Fastest route, one place to learn. Cost: the biggest rework (tabs, Home, the shell chrome and many UI tests change).
- **B. Keep the tabs, open the deck cover on every launch.** Cheap, but Close lands in a tabbed app with a Home and a One by one tab that both lead back to decks: two front doors, and the deck still feels like a detour.
- **C. Home first with one big Start button.** One tap slower every launch; not the Snapchat route Nico asked for.

## The design

### Screens

```
 [≡ Menu]     [● Biggest first ⌄]      [↶ Undo]
               1 of 29,941
 ┌──────────────────────────────────────────┐
 │                                     🪿   │
 │            photo / video                  │
 │                                           │
 │   (first card: note over the photo's foot)│
 ├──────────────────────────────────────────┤
 │ 1.1 GB · Video · 3 min · May 23, 2025    │
 └──────────────────────────────────────────┘
 [ 🗑 Check and delete · 12 items · 4.2 GB ]    ← only when the list has something
   [⏩ Not sure, skip]     [⤡ See it bigger]
   [   🗑 Delete   ]       [   ✓ Keep   ]
```

- **Main screen (the deck).** Header: Menu (left, labelled), the deck button (centre: a coloured dot or icon, the deck's name, a chevron; the count or "Still finding…" as a caption), Undo (right). The card starts right under the count and drops into the trash can on Delete (Ruling 77). Under the card, the delete control (point 3). Then Not sure, skip / See it bigger and Delete / Keep, pinned at the bottom as now (Ruling 62); the scrolling layout at the accessibility sizes and in landscape stays as it is.
- **Choose what to look at** (sheet from the deck button). Big coloured tiles, each a labelled button with an icon and one plain line:
  - Biggest first: orange, "The things that take up the most space."
  - Biggest videos: purple, "Videos only, biggest first." (Videos only as a deck, not a switch: one tap, and it reads as a choice.)
  - Surprise me: pink, "A random mix, for a change."
  - By year: green, the year list (expandable to months, heaviest highlighted), from today's `PeriodList`.
  - Below: "Skip favourites" switch, and "Things you kept" (Kept list).
  Picking a tile closes the sheet and the deck changes in place.
- **Your space** (sheet from Menu, its own navigation stack). Today's Home without the Start here card and the biggest-items rows: the headline card (how much the library uses, the plan picker), the library rows and role question, the Recently Deleted row, the reassurance line; then "Things you kept" and Settings as rows. Its title: "Your space".
- **End of a deck.** The summary screen, reworded: "You've seen everything in Biggest first", with "Check and delete" (when the list has something) and the other decks' tiles to start one.
- **Delete list, confirmations, Done, Recently Deleted, Preview, Settings, Kept list, Welcome, access help:** unchanged, opened from the places above.

### Colour (Claude's call)

One hue per deck, from the system palette so light and dark mode and Increase Contrast come for free: Biggest first `.orange`, Biggest videos `.purple`, Surprise me `.pink`, By year / a period `.green`. The hue appears as the tile's icon disc and soft tinted background, and as the dot in the deck button, so the deck in use is recognisable at a glance. Text on tinted backgrounds stays the primary label colour (never coloured text on a tint), so contrast stays ≥ 4.5:1. Delete stays red, Keep blue, as the rest of iOS. No gradients.

### Delight (Claude's call)

- The delete control's numbers count up (`contentTransition(.numericText())`) when something is added.
- Each time the delete list passes another whole gigabyte (1 GB, 2 GB …, or 100 MB steps below 1 GB in small libraries: whichever step comes first), a success haptic plays, once per step. Plain words in VoiceOver: "4 GB on your delete list".
- The deck button's dot takes the deck's colour; switching decks cross-fades the card.
- Reduce Motion: no count-up, no cross-fade; the numbers simply change.

### Kept items come back after a year

A keep older than 365 days no longer counts: the item is undecided again and can show up in decks. Rule in MakeRoomCore (`DecisionStore`, pure, tested with injected dates); applied when decisions load and when a deck is built. The Kept list shows only keeps still in force.

### What goes

The Biggest tab and its screen, More options, the filter chips, the Show and Date menus, the running total, saved shortcuts and the Home "biggest items" rows and Start here card (all only fed Biggest), the tab bar, Home as a tab, the delete bar and its goose (point 2), the scan banner on the main screen (point 6), Close in the deck. Shared row code the delete list, Kept list and Preview still use (`ItemRow`, `Thumbnail`, `RowText`, `ThumbnailWindow`) stays; move it out of `Features/Biggest/` if that folder empties.

### Words (English; zh-Hant-TW in the String Catalog, Taiwan vocabulary)

| Where | English | 繁中 (台灣) |
|------|---------|-------------|
| Header, left | Menu | 選單 |
| Sheet title | Your space | 你的空間 |
| Sheet title | Choose what to look at | 要看什麼 |
| Tile | Biggest videos | 最大的影片 |
| Delete control | Check and delete · %d items · %@ | 檢查並刪除・%d 個項目・%@ |
| End of deck | You've seen everything in %@ | %@ 的項目都看完了 |
| Caption during the first scan | Still finding your biggest items… | 還在找最大的項目… |

Existing strings keep their wording. Every new English label passes `humanizer_check_text` (content_type `label`); plurals through String Catalog variants.

## Constraints

From the project's CLAUDE.md and rulings: plain words, one obvious next step per screen, labelled buttons, body 17 pt, controls ≥ 44 pt, Dynamic Type through AX5, dark mode, Reduce Motion, VoiceOver actions on the card; deck UI tests use `SeededLaunch.deckDelete`; device tests never swipe, Keep or Delete and `scripts/check-device-locks.py` must stay green without loosening any lock; never two `scripts/test.sh` runs at once; iOS 18+, Swift 6, no dependencies.

## Left to the builder

File layout, how the deck screen reuses `DeckCover` (generalise it rather than copy it), how `AppModel` holds the current deck launch, the exact milestone step rule's code, test restructuring (delete what only tested Biggest; move what tested shared behaviour), and the AXIDs for the new controls.
