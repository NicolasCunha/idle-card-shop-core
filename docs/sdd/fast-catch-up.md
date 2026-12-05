# Faster offline catch-up (desktop 3.2.1)

3.6.0 to 3.9.1 estimated long absences ([estimated-catch-up.md](estimated-catch-up.md)); 3.9.2 removed the estimate, see the last section.

Decided by Nicolas on 2026-11-30 (options A + B of the design). No save change,
no tutorial impact.

## Problem

Nicolas's shop (30 staff on routines, 440 cards in the showcase, 27
collections) was away 13.5 hours; the catch-up took 189 s (`perf.log`:
`catch-up 48493s` in 189,128 ms), about 265 simulated seconds per real second.
The time grows with the absence and with the size of the shop.

Where the time went (headless benchmark on a copy of that save):

- Customers, ~60%: every visit walked the whole showcase 4 times (weigh each
  entry by market value, then once per look), reading dictionaries in
  GDScript; `wanted_set` walked every collection on every visit.
- Staff, ~40%: blocked employees ("all complete") rerun their routine every
  second; the pricing queue (`spares`) sorted every binder key in JS order and
  then all spares with a GDScript lambda (2.6 ms per rebuild).
- Perf log: one `tickpart` line per slow tick (22K lines per catch-up).

## What changed

### A. Same results, less work (bit-identical with 1 s ticks)

- **Showcase cache** (`Game._showcase_cache`, runtime `_sc`): per market day,
  packed arrays in step with the showcase (market value, its square root,
  price, collection). `list_card` only appends, so new entries are added at
  the end; a sale removes the same index from the cache; a new array (recall,
  load) or a new day rebuilds it. A visit copies the arrays and the look
  passes run on packed arrays.
- **`wanted_set` cache** (runtime `_wanted`), keyed by day, first day,
  release delays and the number of collections.
- **Feedback memory** trims in place instead of copying 200 entries per look.
- **`spares`** filters first, puts only the spares in JS key order
  (`JS.order`), and sorts `[-mv, index]` with the native sort: same list, same
  order.
- **No per-tick perf lines** (`tickpart`, `staff`, `awards`) while `quiet`
  (catch-up); the catch-up start, progress and total lines stay.

With 1 s ticks the benchmark gives exactly the same earnings, sales and
customers as 3.2.0; the golden test passes unchanged.

### B. 5 s catch-up ticks

`Game.catch_up_step(total)`: gaps over `CATCH_UP_FINE` (60 s) are replayed in
`CATCH_UP_STEP` (5 s) ticks, shorter ones in 1 s ticks (was 1 s, 2 s past a
day). It is the same `tick`: customers keep their own timer and arrive several
per tick, staff do several tasks per tick, salaries, campaigns, training and
shipments scale with `dt`. Nothing is skipped; only the order inside each 5 s
differs from live play. Deterministic for a given save and absence.

Measured drift against 1 s ticks: ±0.2% in Nicolas's save over 8,000 s; about
+4% earnings and −0.1% sales in the small test shop over 3 hours (3 seeds).

### Considered, not done

- **Sleeping blocked staff** (skip the routine until something changes):
  with 5 s ticks a blocked employee costs a fifth as much, and sales change
  the showcase every tick, so a safe wake-up stamp would wake them almost
  every tick anyway.
- **More threads:** the catch-up already runs on a worker thread; each second
  depends on the one before, so the simulation cannot be split across cores.
- **C++ GDExtension** for the visit and routine loops: 10–50× on those loops,
  at the cost of a C++ build in `desktop.yml`. Only if 3.2.1 is not enough.
- **Statistical shortcut:** breaks "same tick function" and live = offline.

## Results

Nicolas's save, 13.5 h (48,493 s), same machine speed as his PC:

| Version | Time | Sim-s per s |
|---|---|---|
| 3.2.0 | 189 s on his PC, 196 s benchmark | ~250 |
| 3.2.1 | 38 s benchmark | ~1,260 |

Same absence, 3.2.0 vs 3.2.1: earnings 1,350,346 vs 1,350,396, cards sold
206,597 vs 206,636, customers 76,180 vs 76,141.

Customers are now most of what is left (~0.23 ms per visit, ~1.6 visits per
simulated second in that shop).

## Tests

`_test_fast_catch_up` in `desktop/tests/run_tests.gd`: step choice, `JS.order`,
`spares` against the old algorithm, the showcase cache against the showcase
after sales, listings and a recall, and 5 s against 1 s ticks within 10% over
3 hours (3 seeds). Benchmark: `desktop/tools/bench_catchup.gd`.

## 3.9.2: full simulation again, made faster (Nicolas, 2026-12-05)

Nicolas saw about 60 simulated seconds per real second and asked for the real
simulation, optimized, instead of the estimate. (His copy was running the
bundled 3.5.1: the launcher's `installed.json` named a `game-3.9.1.pck` that
was not on disk. `boot.gd` now downloads the game again when that file is
missing.) No save change, no tutorial impact (nothing the player sees changes).

Profile of his save (30 staff, routines Buy Registry incomplete / Open / Grade,
Open grade box, Upgrade registry, Sell slab as bulk, Bulk Any), 24 hours,
`tools/bench_catchup.gd`: 303 s before, 171 s after, identical results
(same RNG seed: earned, sold, opened, graded, slabs sold and registered match).

- **Offline naps** (`Routines.NAP_MIN/NAP_MAX`): only during catch-up, an
  employee whose whole pass did nothing waits 5 s, then 10, 20, 30 before
  trying again; the wait counts as work time, so on waking they catch up on
  what piled up. Live play is unchanged. Test: within 5% of no naps over
  3 x 4 hours.
- **Bulk spares queue**: rebuilt on a new day, or when it runs out and the
  binder changed, not after every booster opened.
- **Slab picks** (`Grading._slab_order`): built once per market day; a new card
  and grade is slotted into place (`_row_before`, a full order); each filter
  keeps a cursor past rows that failed, reset when a slab comes in.
- **Registry incomplete** pick cached until the registry or the released sets
  change.
- **Cards out for grading** (`out_cards`) counted in place when a card is sent,
  not rebuilt from every box on the next Grade step.
- **Quiet logic log**: `LogicLog.skip` lets routine steps and grading sends skip
  building a line that would only be counted (this alone was ~25% of staff
  time).
- **Catch-up profile in perf.log**: catch-ups over a minute set `Game.prof`;
  at the end `main._log_catch_up_profile` writes one `catch-up part` line per
  part (customers, grading, staff, each routine step ok/skip, rebuilds),
  slowest first.

