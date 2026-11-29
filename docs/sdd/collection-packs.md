# Collection packs (stage 2 of pluggable collections)

Plan and open decisions: [IdleCardShop: pluggable collections and repo split](https://claude.ai/artifact/XPbMX5tXFmzFQFc2W4F87L) (2026-11-29). Nicolas wants collections out of the game repo, in one CDN repo per franchise (`idle-card-shop-pokemon-cdn` first), downloaded by the game, and added or removed by the player.

## Pack format

One zip per collection, `<id>.zip`, files stored uncompressed:

| Path in the zip | Contents |
| --- | --- |
| `collections/<id>.json` | The collection JSON (GDD section 4), unchanged |
| `images/<id>/<file>` | Card scans, at the paths the JSON's `image` fields give |
| `collections/<id>.foil.json` | Optional: artwork windows for the foil, `{card id: [x, y, w, h]}` in UV |

`desktop/tools/make_collection_pack.py <collection.json> <out dir> [--foil-rects desktop/data/foil_rects.json]` builds one and prints `{id, name, file, size, sha256}` for a catalog.

## Loading

- Installed packs live in `user://collections/` (`CollectionPacks.DIR`; `--collections-dir=<dir>` for tests). `CollectionPacks.mount_installed()` mounts every zip with `ProjectSettings.load_resource_pack`, so the files appear at `res://collections/` and `res://images/`.
- `GameData.collection_entries(root)` lists the built-in collections (`collections.json`) first, then the packs. Card and booster image paths of a pack get the `res://` prefix; built-in ones stay relative to the content root. `CardImages` reads absolute paths as they are.
- A pack with the id of a built-in collection replaces it in place (same release slot). Any other duplicate id is skipped with a warning, as before.
- New packs join the release order after the built-in collections, in file name order. **Pending decision 2** (release day per save, save v10) settles how they get their release day.

## Foil per rarity

Each rarity may carry `"foil"`: `holo` (artwork window), `sheen`, `full` or `gold` (`Foil.MODES`); `none` or no foil means no foil. Rarities without the field keep the old mapping by key (`GameData.LEGACY_FOIL`: holo, ex, secret, star), so the Pokémon JSONs need no change.

## Collections screen and downloads (3.0.0)

Nicolas, 2026-11-29: the game ships without card images; the player picks sets and downloads them then. Removing a set deletes its cards, stock and supply from the save, after a confirm (his choice on the decision card).

- `CollectionPicker` (`desktop/scripts/ui/collection_picker.gd`) lists every source's latest-release `catalog.json`, one row per collection with its size. Click toggles; the button reads `Download N · X MB`, `Remove N` or `Play`/`Done`. Removing asks first. Installed packs whose SHA-256 changed in the catalog show `update` and download again.
- Shown in the loading screen when no collection is installed (first start, or a 2.x install updated to 3.0: then every collection is preselected when a save exists, so nothing is lost), and in Settings > System > Collections. After a change the game saves and restarts itself (`restart_game`).
- Device state: `user://collections/state.json` = `{sources: [owner/repo], installed: {id: {file, sha256, size, name, source, rank, releaseDate}}}`. `rank` = source index x 1000 + catalog `order`; packs load in rank order. Default source: `NicolasCunha/idle-card-shop-pokemon-cdn`. Source row: type `owner/repo`, `Add`.
- Builds: `tools/sync_content.gd` writes an empty `collections.json`; the workflow no longer makes `cards-*.pck` and the zips carry no images.
- CDN repos: `idle-card-shop-pokemon-cdn`, `idle-card-shop-magic-the-gathering-cdn` (test set `mtg-test`, placeholders). `tools/build_release.py` makes the zips and `catalog.json` (`{format, version, source, collections: [{id, name, releaseDate, releaseYear, order, cards, file, size, sha256}]}`); Actions > Collection release > Run workflow publishes `v<N>`.

Tutorial: no step. The screen shows before the game (first start) or from a Settings button with a tooltip.

## Not yet

- Release calendar by official release date (Nicolas, 2026-11-29): a set newer than the last released one queues by date, an older one comes out at once. Needs `releaseDate` in every collection JSON (dates from Nicolas) and a save field (v10); waiting on his answer for old saves.

Earlier notes: no save change in stage 2. No tutorial impact (nothing the player sees changes; the search hint lost its Pokémon example).
