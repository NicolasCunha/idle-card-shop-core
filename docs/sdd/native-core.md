# Native core (desktop 3.10.0)

Asked by Nicolas on 2026-12-05. After 3.9.2, a 24-hour catch-up on his shop took about 2 min 40 s. That shop has 30 staff, buys and opens about 227,000 boosters a day, bulk sells 1.36 million cards a day, and serves 135,000 customers a day. The remaining time was real work, each operation costing 10 to 60 µs in GDScript. Typed GDScript gained only 6% on Open, so Nicolas chose C++ (decision card, 2026-12-05). No save change, no tutorial impact.

## Shape

- `native/` holds `SConstruct` and `src/` (class `IcsCore`, static methods only).
- godot-cpp is cloned at build time, tag `godot-4.5-stable`. It is not vendored; see `.gitignore`.
- The libraries are built into `desktop/bin/`. The project loads them through `desktop/bin/icscore.gdextension`.
- `Game.native` is an `IcsCore` instance when the library loaded, otherwise `null`.
- Every native call has its GDScript twin beside it. Without the library, the game runs the same rules with the same results, only slower.

## What runs native

Each native function does the same steps, in the same order and with the same random draws, as its GDScript twin.

| GDScript | Native | Notes |
|---|---|---|
| `Game.roll_booster` | `roll_booster(plan, by_rarity, rarities, rng)` | The slot plan (`cset._roll`, runtime) is built once per collection. Draws come from `Rng`: Godot's `RandomNumberGenerator`, or mulberry32 in tests, whose state is written back. |
| `Game._customer_visit`: weights and pick | `weight_total`, `weight_pick` | Loops over the packed showcase arrays, summed in index order. |
| `Game.warehouse_used` | `goods_space(goods, BOX_SPACE)` | Key order is the same as GDScript's. |

Also in 3.10.0, in GDScript only:
- A Bulk step working from the binder (no hand) keeps selling inside `Routines.tick` while time, the repeat and the skill level allow. It no longer walks the whole routine loop for every card. A failed sale is left for the loop, which runs the step again and stops there.
- `open_booster` has a typed loop.

## Checks

- Test "native core: same save as GDScript after an hour": runs the busy shop with and without `Game.native` and compares the saved state byte for byte.
- `tools/bench_catchup.gd` on Nicolas's save, 2 h: 11.7 s became 8.4 s, with the same stats.
- Without the library, all other tests pass. The engine logs that the library is missing and the game goes on.

## Builds and updates

- CI builds the libraries in `.github/workflows/desktop.yml`:
  - Linux debug, for the tests;
  - Linux release;
  - Windows release, with MinGW.
- The export copies each library next to the executable.
- The launcher (`boot.gd` `_launch`) copies `libicscore*` into `user://update/run/` beside the game copy it starts.
- The launcher only downloads `game.pck`. A player whose launcher comes from an older zip runs the GDScript twins until they download a full zip once.

## Next candidates

Each one needs a native twin:
- the daily spares and slab-order rebuilds;
- the Grade pick on the hand;
- the whole Buy and Open steps.
