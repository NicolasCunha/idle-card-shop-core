# Desktop 2.8.0: search, bulk single cards, warehouses, tab reuse

Nicolas's feedback of 2026-11-29 (with perf logs). No save change; tutorial rev 19 → 20.

- **Search after Enter.** Godot 4.4+ LineEdits leave edit mode on Enter, so typing stopped. Every LineEdit sets `keep_editing_on_text_submit = true`.
- **Phone search across collections.** One search box above the list and detail (`Strings.SEARCH_ALL` placeholder, also used in the Binder). With a query, the list keeps only released collections with a matching card (`_matching`, memoised per query), the selection moves to the first match, and the card table shows the matches of the chosen collection.
- **Bulk one card.** `Game.bulk_card(state, set, card, n)` sells copies to the bulk buyer at `BULK_RATE` (30%) of market. Card view: `Bulk $x` (one copy) and `Bulk all`. Routines keep their existing Bulk step (Nicolas chose no per-card step, so no save change).
- **Tutorial bonus once.** `Tutorial.skip` returns whether the bonus was paid now; the toast only shows then. The money was already paid once.
- **Warehouses.** One per row, `Upgrade` and `Upgrade (max)` (as many levels as the cash allows). The tab signature no longer holds warehouse levels; rows are added and updated in place by a live callable, so Upgrade and Buy warehouse stopped rebuilding the ~950-node tab (75-95 ms each in the log).
- **Tab switch reuse.** `TabPanel.built_sig` remembers the signature of the last build. Switching to a tab whose signature did not change reattaches the built controls and refreshes live values instead of rebuilding (Storage ⇄ Properties took 90-155 ms, Staff room 50 ms).
- **Binder stars.** `_take_from_binder` bumps `_ownVer` when the last copy of a card leaves (listing, bulk, staff); the star memo keys on `_binderVer` and `_ownVer`. Before, a listing did not bump `_binderVer`, so the star waited for an unrelated change.
- **Counter.** Thumbnails are 15x21 and vertically centred (they were stretched to the row height and lost their right border); the collection line sits 2 px below the name row in Showcase and Customers.
- Tutorial rev 20: `binder-tools` (bulk), `market-cards` (search) and `properties-warehouses` (Upgrade max) texts.

## 2.8.1 (2026-11-29)

- Phone search: 2.8.0 copied `ui.marketQuery` back into the box on every build when the box had no focus, and a box always loses focus while the tab rebuilds. A rebuild from the price worker while typing reset the text to the last debounced query. The copy is gone (the shots set the box text directly).
- The `+$` floater starts right after the Today value's text, not after the Cash cell.
- `Fmt.money` above $1T: T, Qa, Qi, Sx, Sp, Oc, No, Dc, then `$1.23e45`.

## 2.8.2 and 2.9.0 (2026-11-29)

- 2.8.2: game icon, a gold holo card with a blue diagonal shine (Nicolas's pick). `desktop/icon.png` is the window icon (`config/icon`), `desktop/icon.ico` the Windows exe icon (`application/icon`, `modify_resources=true`; Godot 4.7 writes it without rcedit) and `config/windows_native_icon`. Only a fresh download gets the new exe icon; the auto-update replaces the game pack, not the exe.
- 2.9.0: the download page's four palettes are game themes (`Palette.THEMES`, `Strings.THEMES`): Midnight now uses the page's navy and gold (it was blue), plus Violet (light), Holo and Sage (dark). Themes are a device preference, so no save change; no tutorial impact.
