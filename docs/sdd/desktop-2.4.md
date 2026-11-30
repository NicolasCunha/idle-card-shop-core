# Desktop 2.4.0: hand-holding tutorial, open and closed shop (save v9)

Nicolas tested 2.3.0 on 2026-11-29 and asked for a tutorial that explains the game instead of only giving orders, and for a shop that opens and closes. Desktop only (the browser build is frozen).

## Open and close the shop

- Top bar: `Open shop` / `Close shop` next to the market day (`Day 3 · closed` while closed). Tag `shop-toggle`.
- Time only runs while the shop is open. `state.closedMs` adds up every millisecond the shop was closed, and the game clock is real time minus it (`Game.game_now`), so market days, releases, customers, staff, salaries, warehouse fees and campaigns all stand still. Manual buy, open, price and list still work.
- `Game.tick` with the shop closed only moves `closedMs`, `lastTick` and play time (and sets the first day). Offline catch-up with the shop closed simulates nothing (`Game.pass_closed`). With it open, offline time is simulated as before.
- 3.2.5 (Nicolas, 2026-11-30): staff keep working while the shop is closed, and are paid per second as when open; the market day, customers, campaigns, warehouse fees and shipments still wait. Time away with the shop closed is simulated when there is staff (`Game.closed_needs_catch_up`), otherwise skipped as before. Tutorial rev 25 (`closed-staff`, upgraders only; `open-shop`, `close-shop` and `shop-toggle-new` texts).
- Debug day skips open the shop first.

### Save v9

Decided by Nicolas on 2026-11-29 (decision card): every save starts closed.

- `state.shopOpen` (bool). New shops start closed. Saves from v8 or older: the time away since their last session is still simulated as open, then the shop closes (`SaveData.closed_on_load`, `main._close_migrated`).
- `state.closedMs` (int, ms). Old saves start at 0, so their market day does not move.
- `state.tutorial.rev`: a save that had started or finished the old tutorial is set to at least 14, so it sees only the new steps (see below).

Migration `_migrate_8` in `desktop/scripts/core/save.gd`; tests `_test_v9` in `desktop/tests/run_tests.gd`.

## Tutorial (rev 15)

Data: `data/tutorial-desktop.json` (the web game keeps `data/tutorial.json`). Engine: `desktop/scripts/core/tutorial.gd`. UI: `main.gd` (`_update_tutorial_body`, `_update_highlight`) and `scripts/ui/spotlight.gd`.

- Welcome screen before the first step: the goal of the game (`Strings.WELCOME`), button `Start`.
- Step kinds: info (`"next": true`, waits for Next) and action (`"done": <condition>`). Optional `title`, `tab` (the player is sent to that tab first: "Open the X tab."), `when`, `core`, `tour`, `rev`, `upgradeOnly`.
- Targets are tag names (`U.tag`), `tab:<tab>` for a tab button, or empty for a step about the whole screen. Re-targeting a step after a layout change only needs the tag moved or the JSON edited.
- Spotlight: everything but the target is dimmed. Info steps, tab changes and the guided intro block clicks outside the target (the wheel still scrolls); later action steps only dim, so a step the player cannot do yet never locks the game. The tip box (300 px text, title, step count `3 / 22`, Skip, Next) is centred horizontally, above or below the target.
- Steps finish in order: only the step on screen can complete. A condition met in the background marks a later step done only when it comes up, so messages never skip.
- Guided intro (`core` steps): Shop tab, Distributor and its fields, Buy, Open, Binder tour, Price and its options, Price, Showcase tour, Open the shop, first customer, how customers decide, first sale, top bar, closing the shop, done. While it runs (`Tutorial.guided`, runtime `state._guided`) customers are controlled: one every 8 s, the same sprite, one look, no budget limit, only with cards in the showcase, no sealed-goods or new-set customers. Since 3.0.1 (Nicolas, 2026-11-30) that customer always buys, and once a card has sold (`state._guidedHold`, runtime) nobody else comes in until the guided intro ends, so the intro shows exactly one customer. The tutorial's `cardsSold` step and the achievements leave out sales whose customer has not reached the counter on the shop floor yet (`ShopFloor.pending_cards`), so "First sale" appears when the floor shows the sale, not when the customer walks in.
- The $100 bonus is paid when the guided intro ends (was: when every step was done).
- Tab tours: Finances, Upgrades, Staff (with hire, skills, jobs, rules, backup, routines), Market, Storage, Marketing, Properties; News and Settings tips; the next-set step.
- Conditions: `unlocked:<tab>`, `visited:<tab>`, `shopOpen`, `customers`, `coreDone` and the old ones.
- Old saves (rev 1 to 14): every step is marked done except steps newer than their revision (`shop-toggle-new`, `upgradeOnly`) and the tours of tabs they have not unlocked yet. `upgradeOnly` steps are skipped for new players.

### Progressive reveal

- Showcase tab: first card priced or listed (was: first sale), so the guided intro can show it before the shop opens.
- Finances tab: first sale (was: with the Showcase).

## Tooltips

Added: every tab button, Achievements, News, Open/Close shop, Buy and Open buttons, Distributor Price and Sealed, price amount, binder progress bar, showcase count, Hire, Train, Settings buttons (Restart tutorial, Save now, Export, Import, Open save folder, Reset, Quit), Storage Buy and Recall, Properties Buy warehouse and Upgrade, routine Edit and step buttons, list form Max. The market day tooltip no longer says the day is the same for everyone.

## Review

`godot --path desktop -- --tutorial-shots` walks the guided intro with a throwaway save and writes one PNG per step (see README).
