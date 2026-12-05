IdleCardShop for Windows and Linux, built with Godot 4.7.2.

3.10.0
- Faster offline catch-up: booster rolls, customer picks and warehouse space run in a native library (C++), and Bulk sells its cards in one go. Same results as before; on a 30-staff shop two hours of catch-up went from 11.7 s to about 8.4 s.
- The Windows and Linux downloads include the native library. A copy updated by the launcher from an older download keeps working without it (slower, same results); download the full zip once to get it.

3.9.3
- Fixed the downloaded game deleting its own file when it started, so every other start ran the old game built into the download (3.5.1).

3.9.2
- Slab view: the card stays put in its slab while the slab turns; it no longer slides inside the case.
- Fixed the Download button in the collection picker staying off after the list loaded (since 3.2.0), so a new player could not download any collection.
- Offline catch-up simulates every second again (the estimate from 3.6.0 is gone) and runs about twice as fast as 3.9.1 on a big shop. Staff with nothing to do wait a little longer between tries while catching up.
- perf.log lists where the catch-up spent its time.
- The launcher downloads the game again when its file is missing, instead of quietly running the older built-in version.

3.9.1
- Slab view: the whole slab turns with the mouse as one object, case, label and card together. Clear grey case, dark label with the grade big on the right and its word below, the card set in its well a little deeper than the case.

3.9.0
- Slab view: click a slab in Slabs, the slab case or the registry to see the card in its case, with parallax as the mouse moves (still with Reduce motion). The registry's Take out moved into this view.
- New routine collection choice, Registry incomplete: the first released collection whose registry is not all grade 10. Shown once the registry is unlocked.
- Fixed storage going over its limit. A warehouse shipment now waits at the door while the shop is full, and Recall puts back on storage only what fits; the rest stays on the shelf.

3.8.3
- Fixed grade boxes coming back in seconds. A box counted its trip from the start of the market day, so one sent late in the day was already due. Boxes now leave when they are sent, and staff add cards to a box only early in its trip.
- Grading speed cuts the trip 5% a level, up to half at level 10. The Office shows the total: Grading speed +50%, Grading deal -50% at max.

3.8.2
- Grading > Boxes: an opened grade box leaves the list and the save; its slabs are with your slabs. Boxes opened before 3.8.2 are cleared on load. The list now shows only boxes that are out or back to open.

3.8.1
- Fixed slab steps (Upgrade registry, Sell slab, Sell slab as bulk) that did nothing after switching the Grade test from any to <, <=, =, >= or >. The menu showed 10, but the step tested against 0, so no slab passed. Such steps now test against 10, also in saved routines.
- The grade menu on slab steps lists 10 down to 1.

3.8.0
- Routines work like a conveyor belt. Each step works on what the step before made: Open opens the boosters Buy bought, Grade, Price and Bulk take the cards Open pulled, Upgrade registry, Sell slab and Sell slab as bulk take the slabs Open grade box returned. What a step leaves goes on to the next. The first step of a pass, or a step after one that makes something else, works from storage, the binder or your slabs as before. If Buy buys nothing, Open opens nothing that pass.
- Grade: Max out caps how many copies of one card are out for grading at once (default 2). 3.7.1 had no cap, so a routine could fill whole boxes with one card.
- New step Sell slab as bulk: sells a slab to the bulk buyer at 30% of its value.
- Buy can pick Any: the cheapest booster the distributor has today.
- Open box is now Open grade box. Opening a grade box (step, Open, Open all) no longer moves its slabs to the slab case; they stay with your slabs. To slab case in the box view still lists them.
- Grading upgrades, now in the Office with the others once grading is unlocked: Grading account goes up to 10,000 cards out; new Grading deal (fees down to half) and Grading speed (time down to half; boxes can come back mid-day). Bigger slab case and Case lights moved there too.
- Card counts in the Binder are sharp again (the number badges were drawn with the scans' smooth filter).

3.7.1
- Routine Grade sends several copies of the same card at once, as long as the binder keeps the step's Keep. Before, a card already out for grading was skipped, so a routine on one collection sent at most one copy of each card per trip.

3.7.0
- The game remembers a maximised window. Maximise it with the title bar or Win+Up and it opens maximised next time; Fullscreen, Borderless and the window size were already remembered.
- Staff room: a Now column shows what each employee is doing (Opening Jungle, Grading, Pricing Fossil) or why they wait (no packs, grading full, cash reserve). The detail panel shows the same.
- Routines: new Open box step. It opens one box that is back and sends its slabs to the slab case, like Open in the Boxes tab.
- Routines: the Registry step is now Upgrade registry, with a tooltip. It also takes better slabs from the slab case, so Open box then Upgrade registry works.
- Grading > Boxes: Open all opens every box that is back.

3.6.0
- Faster offline catch-up. Past 30 minutes away, the game simulates 15 minutes in full, measures what the shop did per second (cash, sales, stock, cards, slabs, distributor supply, staff XP) and applies it to the time that follows, then simulates the next 15 minutes and measures again. A jump stops before cash, stock, cards or supply would run out, before storage fills, and at a level-up, a campaign's end or a training's end, so nothing goes negative. A 10-hour absence on a 30-staff shop: about 10 minutes before, under 10 seconds now. Results are close to the full simulation, not identical.
- Routine Grade steps that find nothing to grade no longer slow the game: after an Open, only the new cards are checked instead of the whole binder (same picks).

3.5.1
- Routine Open takes packs from the warehouses when the shop has none. With a full shop, Buy sends packs there, and until now Open never found them, so Grade and Price had nothing to work with.
- Grade step: "Registry" is now "In registry" and "none" is "not in". The test is on the grade of the card's slab already in the registry; a card with no slab counts as 0, so "< 10" includes it. Tooltips for In registry, Min $ and Keep say so.
- Logic log: a Grade skip counts the cards already out for grading.

3.5.0
- Logic log: the game writes why things happen to logic.log (in the folder Settings > Debug > Open logs opens). Every routine step says what it did or why it skipped, with the numbers behind it (cash, reserve, stock, storage, distributor, picked collection); waiting staff, unpaid salaries, daily money in and out, releases, grading boxes, saves and offline catch-up are there too.
- Settings > Debug: Log level (Debug, Info, Warn, Off) and Open logs. Debug adds every If, each customer visit and the daily supply of each collection.

3.4.4
- A graded box's window has "To slab case": it puts the box's slabs you still have in the slab case, best first, and opens the Slab case tab. It works for boxes opened before, and says "Slab case full" when there is no room.

3.4.3
- Buy Max is one calculation: any amount of boosters in under a millisecond. The price still rises with scarcity across the lot, so the total is the same as buying one at a time (within cents).

3.4.2
- Buy Max on boosters no longer freezes the game with a large cash pile. It bought one booster at a time (minutes for a million); now it buys a whole price step at once, under a quarter second even for a full print run. Same boosters, same total price.

3.4.1
- Opening a box that is back puts its slabs in the slab case, best first, while the case has room. The rest wait in Slab case > Slabs. The box shows how many went.

3.4.0
- Grading > Boxes: every box you sent, where it is (to grader, grading, on the way back, back), a progress bar and the time left. Open boxes that are back from here.
- Send box names the box it sent.

3.3.3
- Send box works with a very large cash pile. Past about $370 quintillion the fee check overflowed and nothing was sent ("Cards no longer in binder").

3.3.2
- Grading > Send no longer hitches: Add, x and Send box redraw only the box side (about 10 ms instead of 100 ms in a big shop), and staff restocking no longer redraws the card list every few seconds.
- The card list shows 30 cards (search or the $ filter for more); copies update in place.
- Next to Send box: why it is off (grading full, need $40.00).

3.3.1
- Buttons no longer miss clicks while staff restock the shop (Send box did nothing).
- Send box says why when nothing can go: grading full, not enough money, or cards gone from the binder.

3.3.0
- Card grading: a new Grading place (after $2,500 earned). Pack up to 20 binder cards in a box, pick Economy ($6 a card, 8 market days), Standard ($15, 4 days) or Express ($40, 1 day), and the box comes back as slabs graded 5 to 10. Open it to see the grades, lowest first.
- A slab is worth today's card price times its grade: 10 x6, 9 x2.5, 8 x1.4, 7 x1, 6 x0.8, 5 x0.6. Grades are fixed when the box leaves, so reloading never changes them.
- Slab case: collectors buy slabs from their own case on the wall, with its own upgrades (Bigger slab case, Case lights, Grading account).
- Registry: keep your best slab of each card. Each collection's tier (Bronze, Silver, Gold, Platinum) adds 2% to 10% to what customers pay for that collection.
- Routines get Grade, Registry and Sell slab steps, with tests on the registry grade or the slab's grade (any, none, <, <=, =, >=, >), and the conditions Has slabs, Grading room and Slab case room.
- Older saves start with no slabs and an empty registry.

3.2.5
- Small windows zoom in quarter steps: 800x600 shows everything at 1.25x instead of 1x. Large windows and fullscreen are unchanged.
- Routine steps and the Binder show the selected collection, not only the arrow.
- Staff keep working while the shop is closed, and are paid for it, also while you are away. Customers and market days still wait.
- A routine Buy step on All fills your storage, past the stock target.
- Esc opens the menu even when a box or list has focus (it only leaves a search box first).
- Quit in Settings asks: Exit to menu or Exit to desktop.
- Achievements are listed like News: the name on top, what it asks below.

3.2.4
- Large windows and fullscreen are back to the 3.2.2 size. Only small windows (like 1024x768) keep the bigger 1.5x zoom.

3.2.3
- Bigger menus in smaller windows: the zoom now moves in half steps, so a 1024x768 window shows everything at 1.5x instead of 1x, and a maximised 1920x1080 window at 2.5x instead of 2x.

3.2.2
- Collection sizes sit inside their row in the collection list (they overlapped the row's top edge).

3.2.1
- Faster catch-up after time away: about 5 times faster in a large shop (13.5 hours took over 3 minutes, now under 40 seconds). Time away past a minute is replayed in 5-second steps.

3.2.0
- A main menu before the game: New game, Load game, Settings and Quit. Esc opens it in the game, and Esc again closes it.
- Name your shop (up to 40 characters, or Random). The name replaces IdleCardShop at the top left; change it any time in Settings, Shop. Empty means IdleCardShop.
- Several saves: every New game is its own shop. Load game lists them with their day, cash, cards, staff and Fame, to load, rename, export or delete. Your current save is the first shop in the list.
- Collections are in the menu's Settings too. Removing a collection names the saves that have its cards; their cards are deleted.
- With no collection installed, New game warns and starts with a test set of one card per rarity.
- Import adds the file as a new shop instead of replacing the one you play.

3.1.0
- With Pokémon and Magic collections installed, every collection list opens on the games first (P and M badges), then the game's collections.
- Long collection lists scroll: 20 rows at most, fewer on short windows.
- Phone, Showcase and Storage show the game badge next to each collection.

3.0.1
- First sale unlocks when the customer pays, not when they walk in.
- Tutorial: one customer, who buys your card; nobody else comes in until the tutorial ends.

3.0.0
- Card collections are downloads now: pick the ones you want on the first start, and add or remove them in Settings, Collections. Removing one deletes its cards from your save. The game download no longer carries 400 MB of card images.
- Collections come from sources (GitHub repos with a catalog). Pokémon is there from the start; add others in Settings, Collections.

2.9.1
- Updates come from the game's new home, github.com/NicolasCunha/idle-card-shop-core. Copies from 2.9.0 or older need one new download from the download page.

2.9.0
- New themes from the download page: Midnight (navy and gold, replaces the old blue Midnight), Violet, Holo and Sage. Settings, Theme.

2.8.2
- The game has its own icon: a gold holo card (window, taskbar and the Windows .exe).

2.8.1
- Phone search: fast typing no longer drops letters or the focus.
- The money you earn floats next to Today.
- Very large cash shows as T, Qa, Qi... and then 1.23e45.

2.8.0
- Search boxes keep taking text after Enter (Binder, Phone and every other field).
- Phone: search across all collections at the top; the list keeps only collections with a matching card.
- Binder card: Bulk sells one copy (or all) for 30% of market.
- Warehouses: one per row, with Upgrade (max). Upgrading or buying a warehouse no longer stalls.
- Switching back to a tab you already opened is instant when nothing changed (Back room, Properties, Staff room).
- The tutorial bonus message shows only when the bonus is paid, once per save.
- Binder stars update as soon as the last copy of a card leaves.
- Counter: bigger card thumbnails with their full border; collection lines no longer touch the rarity letter.

2.7.1
- Binder: a drawn pixel star, centred on the collection name (filled for a full set, outline for the base set).
- Tutorial: Next works again after opening News or a card.
- Tutorial: the highlight stays on its control while a list scrolls.
- Tutorial: clearer shop step, click hints while opening a booster, what C / U / R / H mean, and the full-size card view.

2.7.0
- The column is centred with room on both sides, as in the mock.
- Numbers bar: taller, label on top and value below, each centred.
- Shop: step cards narrower with one action per row, wider Pending.
- Button and tab text centred.
- Binder: the yellow star sits in the collection list and counts only cards in your binder; selling one takes it away.
- Routine editor fits the window; Delete and Done always show.
- Phone and Back room: the collection list sits in its own card.
- Counter: Showcase on the left, Customers on the right with each card's collection and number. A card that sells shows Sold, fades and leaves after 3 seconds.
- News: the Market tab is gone (the ticker shows the market). Clicking the ticker opens the Phone.

2.6.0
- One centred column: your numbers (cash, today, sealed, spares, on sale, staff) above the shop floor, and the places on the panel they open.
- Shop: the four step cards line up, a faint >>> shows the flow, each step shows only its staff count (click it for the list), Pending lists what waits on you, Recent scrolls in its own box.
- Market ticker: each card's name, collection and number with today's change, green up, red down.
- Back room: collections in release order, then accessories. Put on sale 5 / 10 / 100 / Max and Open box. Two-column shelf.
- Phone: buy and sell boosters 5 / 10 / 100 / Max per collection, buy booster boxes, and the collection's card prices with a rarity filter.
- Binder: search every collection by name, collection or number, rarity filter, a filled star for a full set and an outline star for the base set. Click the big card for full size with tilt and foil.
- Staff room: Team, Routines and Shop rules. The team table filters, sorts, selects all and gives work or training to everyone selected.
- Search boxes keep their focus while you type.

2.5.0
- New shop layout: the shop floor is the menu. Click the counter, shelves, desk, staff poster or news board, or use the places bar.
- Shop place: four big cards, Distributor > Open > Put on sale > Showcase, each with its staff.
- Market news runs along the bottom of every screen.
- A ? button on every screen.
- Sharp text in dropdown lists and tooltips; no more purple dots in the lists.
- Buy 5 / 10 / 100 and Open 10 / 100 light up only when the whole amount goes through. "All" buttons are now "Max".
- Bigger Skip button on the booster opening, and a Skip opening setting.
- Routines list each routine's name and staff count.
- Reset goes back to the Shop.

2.4.0
- Open and close your shop. Time only runs while it is open; every save starts closed.
- New tutorial: a welcome screen, a spotlight on each section, and a short tour of every tab the first time it opens. One customer at a time while you learn.
- Tooltips on every tab and on many more buttons.

2.3.0
- $100 bonus for finishing or skipping the tutorial.
- New collections wait while the game is closed: only time you play counts toward the next release.
- Every window size fills the window, without black bars.
- Market, Storage and Properties lists fold.
- Quit button in Settings. "Awards" is now "Achievements".
- Clearer tooltips for routine collection pickers; rarity letters centred.

2.1.0
- Updates itself: the game checks for a new version at start and downloads only what changed.
- Window, borderless or fullscreen, and window sizes from 800x600 to 1920x1080 (Settings).
- Card detail: the card turns with the mouse.
- Bigger, sharper cards in the Binder.
- Smoother Staff tab and job bars; the Market computes prices in the background.

Unzip and run `IdleCardShop.exe` (Windows) or `IdleCardShop.x86_64` (Linux). Keep the `packs` folder next to the game: it holds the card images. Import your browser save in Settings.
