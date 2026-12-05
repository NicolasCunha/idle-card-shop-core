# Estimated offline catch-up (desktop 3.6.0)

**Removed in 3.9.2** (Nicolas, 2026-12-05: "Esquece a parada que te falei de simular só 1 minuto e multiplicar. Vamos fazer a simulação real, e tentar otimizar ela."). Part A (Grade queue journal) stays; part B (`catch_up.gd`, the estimate) is gone. See [fast-catch-up.md](fast-catch-up.md), section 3.9.2.

Asked by Nicolas on 2026-12-03: a 10-hour absence took over a minute to catch
up ("2h 48m / 10h 3m" after about a minute). His idea: simulate a stretch in
full, take the average per minute and multiply by the time left; approximate,
but fast. No save change, no tutorial impact.

## Why it was slow

`perf.log`: about 75 simulated seconds per real second, against ~1,260 for
3.2.1. His shop: 30 staff on "Buy Aquapolis / Open / Grade (keep 1, min $1,
< 10 in registry)". The Grade step failed with "nothing to grade" about 15
times per simulated second, and each failure rebuilt the Aquapolis spares list
because the Open step before it had changed the binder (~1 ms each, ~80% of
the time).

## A. Grade queue journal (same results)

`Game._journal_adds` keeps a short runtime journal (`_bj`) of the cards each
opened booster added. When a Grade queue ran out and only boosters were opened
since (same day, same registry, nothing sent or back), `Grading.pick_card`
builds the new list from those cards only (`Game.spares(..., only)`). Only
those cards can have become eligible, so it picks exactly what a full rebuild
picks; any other binder change breaks the journal and forces a full rebuild.
Test: "grade queue journal: same picks as a full rebuild". His save: 58 → 190
simulated seconds per second, identical results.

## B. Estimate (CatchUp, `scripts/core/catch_up.gd`)

Absences longer than `SAMPLE + MIN_JUMP` (30 minutes) use 5 s catch-up ticks
as before, plus:

1. Simulate `SAMPLE` seconds (15 minutes, 1.5 market days) in full with the
   normal tick. `Game.probe` records money booked by category and how far
   world events (rivals, returns, reprints) moved each distributor.
2. Measure the change per second of: cash, every stat, sealed stock, shop
   goods, warehouse goods, binder copies per card, slabs per card and grade,
   the player's share of distributor supply (left, held), staff XP.
3. Jump: add rate × jump to each, and spread the sample's ledger categories
   over the jump's market days. Campaign and training time go down by the
   jump; a closed shop's clock stays closed.
4. Simulate the next `SAMPLE` in full and repeat. The last tick is always
   simulated, so day changes, releases on hold, supply events, price history,
   grading boxes coming back and achievements run through the real tick.

Limits (a jump stops at `SAFETY` = half the time until the first one is hit,
and is skipped when shorter than `MIN_JUMP`, 15 minutes, so the next sample
is simulated in full instead):

- falling levels reaching zero: cash above the reserve, sealed stock and goods
  per item, binder copies and slabs per collection, showcase, distributor
  supply;
- rising levels reaching a capacity: storage, warehouses;
- a campaign or a training ending (exact time);
- an employee's next level-up (exact time): a level makes staff faster, so
  the rate is measured again after it.

Clamps: nothing goes below zero; a card that was owned keeps at least one
copy; cash never goes below zero.

Sample length: Nicolas suggested 60 minutes. On his save a simulated hour
costs ~17 s, and a run often needs two samples (the first one sees something
run out, e.g. the last slabs), so 15 minutes was chosen; `SAMPLE` is one
constant.

## Results

Nicolas's save, 10 h 3 m (36,197 s), headless on the cloud machine:

| Version | Time |
|---|---|
| 3.5.1 | ~10 min (58 sim-s per s) |
| Grade journal only | ~3 min |
| 3.6.0 (journal + estimate) | 8.5 s (34,385 s estimated) |

Boosters opened in those 10 hours: 563,497 estimated vs 563,659 with the
first sample settings at 60 minutes, both matching the full-simulation rate
(9,339 per 10 minutes).

Small test shop over 4 hours, 3 seeds (staff still levelling up, so many
jumps stop at a level-up): earnings +2.7%, cards sold +0.6%, boosters opened
−4.7% against the full simulation.

## What it gives up

The design pillar "true idle" said offline time is simulated 100% with the
same tick. Nicolas chose speed over exactness for long absences
(2026-12-03): live play and short absences are unchanged; long ones are
simulated in 15-minute stretches with estimates in between. Cards first
pulled during an estimated stretch are not discovered, showcase contents and
the registry stay as the last simulated tick left them, and prices in an
estimated stretch follow the sample's days.

Tests: `_test_estimated_catch_up` in `desktop/tests/run_tests.gd`.
Benchmark: `desktop/tools/bench_catchup.gd` (step `-1` turns the estimate off).
