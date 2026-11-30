# Collection picker grouped by game (desktop 3.1.0)

Nicolas, 2026-11-30: with the Magic test set installed, the collection dropdown listed every Pokémon set and then "Magic Test Set" in one flat list. He asked for mocks to keep the games apart and chose option C (game menu with side lists), plus a scroll rule for long lists (rule 4). Mocks: project files `franchise-mocks/index.html`.

## Rules

- `SetPicker` (`desktop/scripts/ui/set_picker.gd`) replaces `U.option` wherever the player picks a collection: Distributor, Binder, staff job collection, Shop rules (buyer/opener), routine steps, Debug.
- A collection's game is its JSON `game` field; files without one count as `pokemon`. Names in `Strings.GAME_NAMES` (`Pokémon`, `Magic`); unknown ids show capitalised.
- With released collections from two or more games, the list opens on the games (badge, name, set count). Hovering or clicking a game opens its collections in a side list, in release order. Items that are not collections (`Any`, routine pickers such as `Same set`) stay at the top of the first list.
- With one game, the list is flat, as before 3.1.0, and the button has no badge.
- The closed button shows the chosen collection's name and, with two or more games, its game badge.
- Game badge: a 9x9 tile with a letter, `P` on red-brown, `M` on violet (`Palette.game_icon`), so the game never shows by colour alone.
- Binder keeps its stars on each collection row.

## Scroll rule (rule 4, Nicolas 2026-11-30)

Every list (game list, side lists, flat list) shows at most `min(20, rows that fit in the visible height)` rows, never fewer than 8, and scrolls past that. A row is 11 canvas pixels (font 9 + separation 2). The visible height in canvas pixels is the window height divided by the pixel scale (`PixelScale`), so 360 at 1280x720, 1920x1080 and 2560x1440, 384 at 1366x768, 600 at 800x600: 20 rows at every common size. A scrolling list opens scrolled to the ticked collection and keeps room at the end of each row for the scrollbar.

Godot note: `PopupMenu.max_size` needs both axes set (a 0 width turns the cap off), and lists are sized before `about_to_popup`, so the caps are set when the button opens.

## Save and tutorial

- No save change (`state._games` is a runtime cache).
- Tutorial rev 22 → 23: info step `games` on the Distributor picker, shown once released collections come from two games (`twoGames`).

## Badges elsewhere

With two or more games out, the game badge also sits before collection names in the Phone and Storage lists and their detail titles, and in Showcase sale and customer rows (`U.game_badge`, `U.set_line`, `U.set_badge`). With one game nothing changes.
