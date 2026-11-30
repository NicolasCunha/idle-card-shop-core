# Desktop 2.3.0: test feedback on 2.2.0 (save v8)

Nicolas tested the 2.2.0 build on 2026-11-28 and listed these changes. Desktop only (the browser build is frozen).

## Save v8

Decided by Nicolas on 2026-11-28 (decision cards in the project thread):

- `state.releaseDelay`: map of collection id to market days. Offline catch-up (time the game was closed, the PC asleep, or the time since an imported save was exported) no longer brings releases closer: on each day boundary during that catch-up, every collection not out yet gets +1 day. A collection that is out never moves, so its supply and new-set customers are unchanged. Everything else (customers, staff, salaries, supply of released sets) is still simulated offline. Old saves start with `{}`. Debug day skips do not pause releases. Code: `Supply.release_day`, `Game._delay_releases`, `Game.pause_releases`, the `offline` argument of `Game.catch_up_slice`.
- `state.tutorial.bonus`: the $100 tutorial bonus was paid. Paid once per save when the tutorial is finished or skipped (Skip asks first: "Skip the tutorial and get the $100 bonus now?"). Restarting the tutorial does not pay it again. Old saves start unpaid, so a save that already finished or skipped the tutorial gets it once on load (Nicolas chose "everyone gets it"). Booked in Finances as "Bonus"; it does not count as earnings.

Migration `_migrate_7` in `desktop/scripts/core/save.gd`; tests in `desktop/tests/run_tests.gd` (`_test_v8`).

## Window and scaling

Godot's integer stretch letterboxed every window that was not an exact multiple of 640x360 (800x600, 1024x768, 1440x900, and 1920x1080 windowed, which the taskbar makes smaller). `PixelScale` (`desktop/scripts/ui/pixel_scale.gd`) replaces it: stretch mode is `disabled`, the window content is zoomed by the largest whole factor that fits 640x360, and the rest of the window is extra room for the UI. No bars at any size and pixels stay sharp.

Since 3.2.3 (Nicolas, 2026-11-30) windows between 1.5x and 2x of 640x360 (1024x768 and similar) zoom 1.5x instead of 1x, whose menus were tiny; some pixels are then one screen pixel wider than others. From 2x up the zoom stays whole (3.2.3 also used 2.5x, which made a maximised 1080p window too big; Nicolas, 3.2.4). Since 3.2.5 the steps below 2x are 0.25, so 800x600 is 1.25x.

Leaving fullscreen or borderless now waits a few frames for the OS before setting the window size and position (`main.gd` `apply_window`), for the bug where the game was drawn in a corner after switching to Windowed.

## UI

- Long lists fold: Market (Boosters, Card news, Cards), Storage (Shelf, Boosters, Booster boxes, Accessories), Properties (Warehouses, Boosters, Booster boxes, Accessories, Shipments). Click the title. Folded boxes are a device preference (`prefs.folds`), not saved in the game. Helper: `U.fold`.
- Rarity letters are centred in their tag.
- Routine collection pickers each have their own tooltip (`Strings.PICKER_TIPS`), shown in the list and on the picker.
- Header button "Awards" is now "Achievements".
- Settings > System has Quit (saves first).
- Shop "Next set" tooltip says the countdown waits while the game is closed.

Tutorial rev 13 → 14: the first step mentions the $100 bonus.
