# Desktop 2.6.0: Bento layout

Nicolas approved the "Bento" mocks (2026-11-29, rounds 1-3 plus Back room, Phone, Binder and Staff room) and asked for them to be built and released. No save change (save v9 stays); tutorial rev 16 → 17.

## Shell (`desktop/scripts/main.gd`)

- One column, centred, at most 960 logical px wide (`ui/center_max.gd`), so a wide window keeps the numbers, the floor and the work together. The logical width is 640 at 1920x1080 (zoom 3) and 960 in a maximised 1080p window (zoom 2).
- Header: logo, day, Open/Close shop, News, Achievements. Cash moved to the KPI strip.
- KPI strip (`kpis`): Cash, Today (income of the current ledger day), Sealed, Spares (binder copies above Keep, memoised on the binder version), On sale (showcase / capacity), Staff.
- The shop floor in its own box, then the places bar sitting on the operations panel it switches.
- Market ticker (full width, bottom): the day's 16 biggest card value moves of every released set (owned or not, Nicolas 2026-11-29), at least 0.5% and $0.25, worked out on a worker thread once per market day. Each item: name, collection and number, then ▲ +$x (+y%) in green or ▼ −$x (−y%) in red.

## Places

- **Shop**: Distributor > Open > Put on sale > Showcase cards with fixed-height info and control blocks so they line up; a faint `›››` in the title of the first three shows the flow. Each step shows only its staff count (a button that lists the staff in a modal with a Staff room button) and `+ Assign` (Staff room filtered on that job). Recent sits below the cards and scrolls inside. Pending (right) lists up to three things waiting on the player, each with its button: Shop closed → Open shop; showcase under half full with spares → Put on sale; sealed boosters and nobody on Open → Open; no room → Back room; nothing sealed and boosters affordable → Buy 10.
- **Back room / Storage**: Storage and Shelf counts, two-column shelf, then list + detail: collections in release order (`01 Base Set` ...), Accessories last. Each good: Yours, Market, On shelf, Price, Put on sale 5/10/100/Max (N); box: Open box; accessories: Buy 5/10/100/Max. Boosters and boxes are no longer bought here (moved to the Phone).
- **Phone / Market**: the same list; detail has Boosters (Yours, Market and 7-day change, Rivals hold, Buy and Sell 5/10/100/Max) and Booster box (from the distributor, Buy 5/10/100/Max), then that collection's card prices with search, a rarity filter, sort and pages (worker thread as before).
- **Binder**: search box (name, collection or number; `GameData.card_filter`) across every released collection, showing only collections and found cards that match (60 per collection at most). Rarity filter. Stars: ★ every card found (master set), ☆ every card of the base set found. Base set = cards whose number is `n/X` with `n ≤ X`, X the most common denominator (`printed_total`); e-Card `H` holos and Unown letters count for master only (Nicolas, 2026-11-29). Found counts use seen cards, like the progress bar. Clicking the big card in the card detail opens it full size (`CardTilt` zoom), with tilt and foil; Reduce motion keeps it still.
- **Staff room**: Team / Routines / Shop rules. Team: filters All/Buy/Open/Price/Routine/Idle with counts, sort Work/Level/Name, a select-all box (✓ all, – some), per-row tick, bulk bar (Work Buy/Open/Price or a routine, Train Buy/Open/Price for everyone selected who can), and the clicked row's detail on the right (work or routine, main and backup job, skills with Train, salary, Fire).

## Search focus

`TabPanel.rebuild()` used to drop the focus of a kept search box (it leaves the tree during the rebuild). It now remembers the focused LineEdit and its caret and gives both back after `build()`. Applies to the Phone and Binder search boxes.

## Tutorial (rev 17)

New: `kpis`, `pending` (after the intro), `staff-team` (staff tour, two staff), `binder-tools` (after visiting the Binder). Changed: `binder-go` ("Binder", not "Binder desk"), `shop-steps`, `market-boosters`, `market-cards`, `ticker`, `storage-goods`. Players on rev 16 see the rev 17 steps only.

## Review shots

`godot --path desktop -- --shots26` (with `SHOTS_DIR`, optional `SHOT_SIZE=1919x1000`) saves every place with a late-game shop. `tests/check_scripts.gd` loads every script headless to catch parse errors.
