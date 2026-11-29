# Desktop 2.5.0: shop floor layout, flow cards, market ticker

Nicolas found most screens unclear after testing 2.3.0 (2026-11-29, feedback items 4 and 10). We built clickable HTML mocks of three layout directions (project files `layout-mocks/`). He chose direction B, the shop floor, and asked to merge in parts of A and C (2026-11-29):

- B: the shop floor is the menu. No labels on the floor (the places bar already names each place).
- A: the four steps of the loop as big cards with arrows and the staff assigned to each step, on their own Shop place (no minimized copy on other places).
- C: a market ticker with card news along the bottom.

Approved mock: https://claude.ai/artifact/1iDahzQHqwV33K4xo9WFsL. Desktop only (the browser build is frozen). Builds on 2.4.0 (`desktop-2.4.md`) and the UI fixes of PR #8 (Max buttons, sharp dropdowns, Skip opening, routine rows, reset to Shop).

No save change (save v9). The open place is runtime UI state.

## Shell

Top to bottom: header (cash, day, Open/Close shop, Achievements, News), shop floor, places bar with `?` at its right, the place's own tabs when it has more than one, the screen, the market ticker.

### Places

`Strings.PLACES` maps places to the existing tab panels:

| Place | Tabs |
|---|---|
| Shop | shop |
| Counter | showcase |
| Binder desk | binder |
| Phone | market |
| Back room | storage, properties |
| Staff room | staff |
| Office | finances, upgrades, marketing |
| Settings | settings |

- A place shows once one of its tabs is unlocked (progressive reveal unchanged). A dot marks a place with a tab not visited yet.
- Going to a place opens the tab last open there, else its first open tab (`main._go_place`).
- Tutorial targets `tab:<tab>` resolve to the button the player has to press: the place's own tab button when that place is open, else the place button (`main._tab_btn`). "Go to the Office." / "Go to Upgrades." (`Strings.TUTORIAL_GO`).

### Shop floor hotspots

`ShopFloor.hotspots()`; click calls `on_place`, hover shows a dashed outline and a tooltip, the current place keeps a lighter outline.

| Object | Goes to |
|---|---|
| Door | Shop |
| News board (new sprite `board`, always on the wall left of the posters) | News |
| Glass counter | Counter |
| Register desk | Office |
| Wall shelf (once Storage is unlocked) | Back room |

The fame posters moved right to make room for the board (`poster1` x 62, `poster2` x 80). The wall shelf now also shows once Storage is unlocked (was: fame 12 only).

### `?` button

`Strings.HELP[tab]`: two short lines on what the open screen is for, in a small box with OK.

## Shop place

`shop_tab.gd`: four cards in a row with `›` between them, then Recent.

1. Distributor: set picker (when several are out), Price, Supply, Room, next set; Buy 1 / 5 / 10 / 100 / Max (N).
2. Open: sealed count (large), Open 1 / 10 / 100 / Max (N).
3. Put on sale: spares (large), Qty, Price and Keep as labelled rows, Price and Bulk. Before the first opened booster: "open a booster".
4. Showcase: cards on sale / slots (large), cards sold, Counter button. Before the Showcase unlocks: "price a card".

Each card ends with its staff: "N staff", the first 5 names as chips (status in the tooltip), "+N" for the rest (names in the tooltip), and "+ Assign" to the Staff room once Staff is unlocked; "manual" when nobody works on that step. An employee counts for a step through their main or backup job, or a routine with a step of that kind (price includes bulk).

The old Staff box under the stages is gone (the chips replace it).

## Market ticker

- Card news for the last 3 market days, every released set, worked out on a worker thread once per market day (`main._ticker_step`); top 12, newest first.
- Scrolls slowly from right to left; static under Reduce motion.
- Click: News opens on its new Market tab (all ticker items with set, day and copies owned).
- The Market tab no longer has a Card news section.

## Tutorial (rev 15 → 16)

- `shop-tab` explains the floor as the map, the places bar and `?`.
- New core step `shop-steps` on the four cards (target `loop`).
- New `layout-new` (rev 16, upgradeOnly): players who finished an older tutorial get one note on the new layout.
- `market-news` replaced by `ticker` (rev 16, Market tour, target `ticker`).
- Texts and titles use place names: Binder desk, Counter, "New: Finances, in the Office.", titles without "tab".
- `price-stage`/`price-options` now "Put on sale" with Qty, Price, Keep; `sale` points at the Showcase card (`stage-sell`).

## New tags

`places`, `help`, `ticker`, `loop`, `stage-sell`, `to-counter`, `staff-buy`, `staff-open`, `staff-price` (and `floor` now set in the shell).

## Theme

New label variation `Big` (font size 18, twice the pixel font) for the large numbers on the cards.
