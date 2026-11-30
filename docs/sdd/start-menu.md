# Main menu, shop names and several saves (desktop 3.2.0, save v10)

Asked by Nicolas on 2026-11-30: he could not find where to add or remove collections, and wanted a menu before the game, a name for the shop, and more than one save. Mocks: project files `start-menu-mocks/` (he picked menu A, New game N1, Load game L2, Settings S1).

## Main menu (`desktop/scripts/ui/start_menu.gd`)

- Shown after loading, before any shop: a card over an empty shop floor (a throwaway state, never saved) with **New game**, **Load game** (off when there are no saves), **Settings** and **Quit**.
- In the game, **Esc** opens the same menu over the dimmed shop, with **Resume** on top; Esc on a sub page goes back to the menu, Esc on the menu resumes. Settings > System > **Main menu** does the same. The shop keeps running behind it (no pause, calm pillar). Opening it saves first.
- Settings from the menu (before a shop is open): Display, Sound and **Collections** (Manage opens the collection picker). In the game, Settings goes to the Settings tab.

## New game

Card with the shop name (max 40, filled with a random name, Random button, `n/40` counter, empty = IdleCardShop), the installed collections per game with **Change** (the picker), Back and Start. Start creates a new save and shows the welcome card ("Welcome to <name>").

With no collection installed, the game loads the built-in test set (`data/placeholder.json`: one Test Card per rarity, EX-era booster) and Start shows **No collections**: "Test set only: 1 card per rarity. not the real game", with **Start anyway** and **Pick collections** (Nicolas, 2026-11-30). The collection picker now allows keeping none ("test set only").

## Shop name (save v10)

- `state.shopName`: String, at most 40 characters, trimmed; "" shows IdleCardShop. Shown at the top left (tutorial target `shop-name`).
- Edited in Settings > **Shop** (saves on Enter, on leaving the field, or on Random) and by Rename in Load game.
- Migration v9 -> v10: old saves get "" (Nicolas, 2026-11-30); a name already written into the file by Rename is kept.
- Random names: adjective + noun from `Strings.NAME_ADJECTIVES` / `NAME_NOUNS` (60 x 60), like GitHub's repo name suggestions.

## Several saves

- Each save is its own shop: `user://saves/<id>.json` (id `shop-<unix>-<hex>`), its backups `<id>.json.1 .. .3`, and `<id>.meta.json` (name, day, money, cards, staff, fame, collections with cards, savedAt) written with every save, so the list never loads whole saves. `SaveData.slot` is the one being played; `prefs.lastSlot` the last one played.
- The save from before 3.2.0 (`user://save.json` and its backups) moves into the folder as the first shop on the first start (Nicolas, 2026-11-30).
- Load game (list + detail): name and day on the left; on the right the name, day and how long ago it was saved, Cash, Cards, Staff, Fame, collections per game, and **Load** (Resume for the shop being played), **Rename**, **Export** (copies the file), **Delete** (asks; "cannot be undone"; off for the shop being played). Footer: Back, **Import** (adds the file as a new shop and opens it), Open save folder.
- Reset in Settings starts the same shop over, keeping its name.
- Each shop catches up its own time away when it is loaded.

## Collections and saves

Installed collections belong to the computer, not to a save. Removing collections in the picker names every save whose meta lists cards of them ("Used by A, B. Their cards, stock and supply are deleted."); after the confirm, each save drops them the next time it loads (`SaveData.sanitize`). After a collections change in the game, the restart reopens the same shop (`prefs.resumeSlot`); from the menu it comes back to the menu.

## Tutorial

Revision 24: the `settings` step mentions the shop name and Esc; new upgrade-only step `shop-name` on the header name for players who finished an older revision.

## Checks

`tests/run_tests.gd` `_test_32`: v9 -> v10, name cut to 40, random names, two saves with their own backups and meta, rename and delete, remove-confirm lookup, test set with one card per rarity. Screens: `godot --path desktop -- --shots-menu` with `XDG_DATA_HOME` at a temp folder (`SHOT_THEME=light|dark`).

## 3.2.5

- Esc is read in `main._input`, before the controls: a focused control used to eat it and the menu did not open. With a text box focused, Esc only releases it; the booster opening keeps its own Esc.
- Settings > Quit opens a box (Nicolas, 2026-11-30): Exit to menu (the main menu over the shop) or Exit to desktop (save and close). The main menu's own Quit closes the game as before.
