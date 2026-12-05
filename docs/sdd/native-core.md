# Native core (desktop 3.10.0)

Asked by Nicolas on 2026-12-05. After 3.9.2, a 24-hour catch-up on his shop took about 2 min 40 s. That shop has 30 staff, buys and opens about 227,000 boosters a day, bulk sells 1.36 million cards a day, and serves 135,000 customers a day. Each operation cost 10 to 60 µs in GDScript, and typed GDScript gained only 6% on Open, so Nicolas chose C++ (decision card, 2026-12-05).

Then he asked to move the whole simulation ("migra todo o resto pra C++"). On the decision cards he chose:
- C++ only, with the game downloading the library when it is missing (no GDScript twins);
- C++ owning its own data, prototyped and measured first.

No save change, no tutorial impact.

## Shape

- `native/` holds `SConstruct` and `src/`. Class `IcsCore` has static methods only.
- godot-cpp is cloned at build time, tag `godot-4.5-stable`. It is not vendored; see `.gitignore`.
- The libraries are built into `desktop/bin/`. The project loads them through `desktop/bin/icscore.gdextension`.
- `Game.native` is an `IcsCore` instance. The game does not run without it: the launcher fetches it first (below).

## World engine

`native/src/world*.cpp`, class `ics_world::World` (one instance):

- `load(state, sets, rng)` reads the save state into C++ structs. It reloads only when the state dictionary, the collections or the seed change.
- `tick(dt, now)` runs one tick: customers, supply and releases, properties, staff, routines, grading, collectors.
- `store()` writes back only what changed, into the same dictionaries.
- `result()` hands back log lines, scene events, sales, line counts and the profile.

Files:
- `world.cpp`: load and store, logs, the tick loop, catch-up slices.
- `world_rules.cpp`: customers, supply, releases, properties, unlocks.
- `world_staff.cpp`: salaries, training, jobs, routine steps.
- `world_grading.cpp`: grade boxes, slab case, registry, collectors.

Bindings:
- `world_setup(env)`: the GDScript classes the engine calls back.
- `world_tick`: one live tick.
- `world_catch_up`: offline slices.
- `world_do`: one customer visit or a supply day.
- `world_step`: one routine step (tests).
- `market_seed`, `market_multiplier`, `hash53`: market prices.

Still in GDScript, called back from C++:
- text helpers (`Game._fmt_count`, `Market.day_label`, `LogicLog.money`, ...);
- `Supply.supply_of`;
- slab and box moves in `Grading`.

`game.gd` keeps everything the player does by hand, the unlock reveal and achievements. Achievements are checked once per 5 s slice in catch-up, so their day can come a little later than before.

## Checks

- The C++ engine was checked against the old GDScript simulation on Nicolas's save: two hours gave the same saved state, byte for byte, apart from achievements. The test constant `NATIVE_HOUR` is the hash of that state for the busy test shop; the test "native engine: same save after an hour as the GDScript simulation" checks it.
- `tools/bench_catchup.gd` on Nicolas's save, 2 h: 11.7 s (3.9.x) and 9.2 s (GDScript, 3.10 work) became about 1.2 s, or 1 s with logs off.
- `tools/bench_world.gd -- <save> <seconds>` times the engine alone.

## Builds and updates

- CI builds the libraries in `.github/workflows/desktop.yml`:
  - Linux debug, for the tests;
  - Linux release;
  - Windows release, with MinGW.
- The export copies each library next to the executable.
- Each release also has the libraries as assets, listed in `manifest.json` under `native.windows` and `native.linux` (`file`, `sha256`, `size`).
- The launcher (`boot.gd`):
  - downloads the library with a newer `game.pck`, into `user://update/native/`, unless the bundled one has the same checksum;
  - copies it (or the bundled one) into `user://update/run/` beside the game copy it starts.
- A game that starts without a usable library (a launcher from before 3.10.0, or a library without `world_tick`) fetches the library from its own version's release (`desktop-v<version>`), puts it beside its executable and starts again once (`--core-tried`). If that fails, it shows "Game core missing" with a Download button.
