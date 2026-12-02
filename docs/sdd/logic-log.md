# Logic log (desktop 3.5.0)

Requested by Nicolas, 2026-12-02: logs of the game's logic in every system, above all staff routines, whose behaviour looked odd. The perf log (`perf.log`, `PerfLog`) says how long things took; the logic log says **why** they happened.

## File

- `user://logic.log` (Windows: `%APPDATA%\Godot\app_userdata\IdleCardShop\logic.log`). The previous three runs are kept as `logic.log.1` .. `.3`; past 8 MB the file rolls the same way.
- Line: `<game time> d<market day> <LEVEL> <category> | <text>`. Game time is the simulated clock, so lines written during offline catch-up carry the time they happened.
- Buffered and written once a second from the main loop (`LogicLog.flush`), thread-safe (the live tick and catch-up run on worker threads).

## Levels

Device preference `prefs.logLevel` (not in the save), set in Settings > Debug (`Log`), default `info`.

| Level | Writes |
|---|---|
| debug | everything below, plus every routine If, the normal end of an x5/All repeat, each customer and collector visit, each collection's daily supply, each job action, every save write |
| info | routine actions and skips, waits, staff changes, daily summary (money in/out by category, showcase, storage, staff), releases, milestones, grading boxes, upgrades, campaigns, loads and migrations, catch-up start/end |
| warn | unpaid staff, unpaid warehouse fees, save and load failures |
| off | nothing |

## Categories

`routine`, `staff`, `economy`, `customer`, `supply`, `grading`, `property`, `save`, `offline`, `tutorial`, plus every kind the in-game log already had (`release`, `milestone`, `day`, `info`...), mirrored from `Game._log`.

## Routines

- Each action step: employee, routine, step number, action, picker and what it resolved to (`Least complete -> fossil (fossil 40%, jungle 52%, ...)`), `ok` with the money it moved and the repeat count, or `skip: <reason>` with the numbers behind it: Buy shows cash, reserve, shop and warehouse room, stock target, the set's stock, price and distributor supply; Open the stock and binder share; Price/Bulk the showcase, keep and bulk cap; Grade the slots, fee and how many spares pass value and registry tests; slab steps the slabs and case room.
- A skip is written once per step and reason: an employee waiting retries every tick, and the same skip is not repeated until the reason changes or the step works again (`_lskip`, runtime).
- A pass with no action writes one `waits (<reason>)` line, again only on change (`_lwait`).
- Assigning, editing and loading routines write the routine as text (`1 Buy Least complete x1 | 2 Open Same set x1 | ...`).

## Offline catch-up

While catching up more than a minute (`LogicLog.begin_quiet`), each line key writes at most 20 lines; the rest are counted and listed at the end (`end_quiet`), so 8 hours away does not write millions of lines. Cost measured with `tools/bench_catchup.gd` on a 30-staff save: within run-to-run noise to +10%.

## Tools

`desktop/tools/sim_routine.gd` runs routines headless with the log on: a new shop with the default routine, or a save, for N hours.

## Save and tutorial impact

None. The level is a device preference; the per-employee memos are runtime `_` keys, never saved. The controls are in the code-locked Debug box, not part of the game's mechanics, so the tutorial does not change.
