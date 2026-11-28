# Perf log (desktop)

Asked by Nicolas on 2026-11-28 to find slow spots while he plays: the game logs every event with its duration.

- Files in the save folder (Settings > Open save folder; Windows `%APPDATA%\Godot\app_userdata\IdleCardShop`): `perf.log` for the game, `boot.log` for the launcher. The previous run is kept as `.1`.
- Line: `<engine ms> <kind> <ms taken> <what>`. Frames over 50 ms add a `SLOW` line listing what ran in them (or "nothing logged" when the time went to Godot's layout, drawing or memory).
- Kinds: `click`, `select`, `open` (dropdowns), `act` (game rule of a click), `tab`, `rebuild` (tab rebuilt, node count, signature change), `refresh` / `idle` (live updates over 2 ms), `sig`, `modal`, `ui` (card view, list form, booster opening, bulk results, tutorial, theme, prefs), `opening`, `routine` (editor), `tick` / `tickpart` (live ticks over 4 ms: customers, staff, properties), `staff` (one employee over 2 ms), `awards`, `game` (shop log events), `notice` (News), `save` (autosave, load, import, export), `offline` (catch-up start, progress, end), `load` (each collection file, build, tutorial/news/goods), `image` (card image decode on a worker, texture upload batches), `market` (rows job on the worker), `sound` (synthesis on a worker), `boot` (launcher: release check, manifest, hashes, downloads, launch).
- Code: `desktop/scripts/core/perf_log.gd` (`PerfLog.start/line/done/frame/stop`). `--perf` and `--perf-staff` modes measure tabs and Staff actions headless under xvfb.
