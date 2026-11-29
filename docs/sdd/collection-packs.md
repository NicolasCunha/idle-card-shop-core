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

## Not yet

Collections screen, sources and catalogs, downloads, the launcher's catalog check, keeping data of removed collections (decision 3), first install without bundled cards (decision 4). No save change. No tutorial impact (nothing the player sees changes; the search hint lost its Pokémon example).
