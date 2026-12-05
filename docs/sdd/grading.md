# Card grading (desktop 3.3.0, save v11)

Nicolas asked for a grading system on 2026-12-01 and picked design A (mail-in) with D's slab case from the five mocks (`/mnt/project-files/grading-mocks/index.html`), plus the registry (E) and routine steps for grading. He asked for prices higher than the mock, rising with speed. Old saves: everything starts empty (Nicolas, 2026-12-01).

## Loop

```
Binder --send (box, service)--> out for grading --N market days--> slabs
slabs --Registry--> registry (best grade per card, tier bonus)
slabs --Sell--> slab case --collectors--> money
```

## Place and tabs

New place **Grading** (after Binder), unlocked with $2,500 earned (`Grading.UNLOCK_EARNED`, unlocks the tabs `grading`, `slabs`, `registry`). The floor gets a glass slab case on the wall, left of the window, with one small slab per slab for sale (up to 8); clicking it opens Grading.

- **Send** (`ui/tabs/grading_tab.gd`): binder cards (search, least value All / $1+ / $8+ / $20+), priciest first, each with its registry grade (`R10`, `R-`) and Add. The box (up to 20 cards), the service (Economy / Standard / Express), fee, days away, total, cards out / account, Send box (a toast names the box sent; a status next to it says why it is off). Rebuilt in place (3.3.2): the card list stays while only the box changes.
- **Boxes** (3.4.0, `ui/tabs/boxes_tab.gd`, shown with the Grading place, no unlock of its own): every box with its service, cards, stage (`to grader` under 20% of the trip, `grading` under 85%, `on the way back`, `back`), progress bar and the real time left (market days stop while the shop is closed: `shop closed`). Back boxes: Open. An opened box leaves `state.grading.boxes` (3.8.2, Nicolas: a box is either closed or opened and gone to the slabs); `sanitize` drops boxes saved as opened. `seen` stays in the box shape so old saves load.
- **Open** shows the slabs of a box, lowest grade first and the best last (`main.gd show_grades`), with the box's raw value and slab value. The first Open (3.4.1, Nicolas) puts the box's slabs in the slab case at today's tag price, best first, while it has room (`Grading.open_box`); the rest stay with your slabs, and the head says "6 to the case, 2 kept". The reveal's primary button **To slab case** (3.4.4, `Grading.box_to_case`) moves the box's slabs you still own to the case the same way, also for a box opened before; Done only closes. Tutorial rev 28 (`slab-case` text).
- **Slab case** (`ui/tabs/slabs_tab.gd`): owned slabs (Sell 1 at today's slab value and the shop price level, Registry when it beats the registered grade, Sell all), the case (grouped, recall one group or all), collectors' visit time, slabs sold, and the three grading upgrades.
- **Registry** (`ui/tabs/registry_tab.gd`): collections with their tier; the chosen one's score bar, bonus, next tier, Add best, and a grid of every card with its registered grade. Clicking a registered card asks to take it out.

## Rules (`core/grading.gd`)

| Service | Fee per card | Market days away |
| --- | --- | --- |
| Economy | $6 | 8 (80 min) |
| Standard | $15 | 4 |
| Express | $40 | 1 |

- Grade odds: 10 6%, 9 28%, 8 34%, 7 20%, 6 8%, 5 4%. Multipliers: 10 x6, 9 x2.5, 8 x1.4, 7 x1, 6 x0.8, 5 x0.6 (average x1.82).
- Break-even raw value (slab sold at market): Economy $7.28, Standard $18.20, Express $48.54. Over every collection, 22% of cards pay off on Economy (holos and better), 1.9% on Standard (Gold Stars, secrets), 0.7% on Express. `tools/grading_balance.py` prints the table; `desktop/tools/bench_grading.gd` runs one grader for 12 market days per service and least value.
- The grade is fixed when a card is boxed: `Market.rand(["grade", box id, slot, set, card])` with the save seed. Reloading or catching up never changes it.
- A box holds up to 20 cards; cards out at once are capped by the grading account (20, +20 per Grading account level). Staff add to today's box of the same service while it has room.
- A box comes back on its due day (market days only pass while the shop is open). Its slabs go to `state.slabs` at once, and a News note says so; Open shows the grades and takes the box off the list (3.8.2).
- Slab value = today's card market value x the grade multiplier. Never saved.
- Slab case: 6 slots, +3 per Bigger slab case level (max 15). Collectors come every 40 s on average, divided by (1 + 20% per Case lights level) x (1 + 3% per Fame level), only while the case has slabs. Budget log-uniform from $10 to max($300, rich customer cap). They look at up to 2 slabs weighted by value and buy with the shop's buy-chance table, judging like rich customers. They pay the tag x reputation x collection bonus (milestones + registry). The timer is runtime only.
- Registry: one grade per card. A better slab swaps the old one back to the slabs; a card can be taken out. Score = sum of grades / (10 x cards). Tiers: Bronze 25% +2%, Silver 50% +4%, Gold 75% +6%, Platinum 90% +10% sale price for that collection (cards and slabs), added to the discovery milestone bonus.
- Upgrades (shown in Slab case, not in the Office): Bigger slab case $500 x1.6, max 15; Case lights $800 x1.7, max 10; Grading account $400 x1.8, max 10.
- Ledger: `grading` (fees, out) and `slabs` (sales, in).

## Routines (`core/routines.gd`, `ui/routine_editor.gd`)

New actions (Price skill time and XP), shown once grading is unlocked; their settings sit on a second line under the collection so nothing overlaps:

| Step | Settings | Does |
| --- | --- | --- |
| Grade | collection (Any allowed), repeat, service, Registry test, Min $ (raw), Keep | Sends the priciest binder card that passes: copies above Keep, value at least Min, registry grade passes the test. Several copies of a card may be out at once (3.7.1, Nicolas; before, a card already out was skipped when the test was not any), at most **Max out** (1, 2, 3, 5, 10; default 2, 3.8.0; old steps load with 2). Since 3.8.0 a Grade after an Open works on the cards that Open pulled (conveyor, docs/sdd/staff-routines.md). Waits on `grading full`, `cash reserve`, `nothing to grade`. |
| Open grade box (3.7.0; renamed 3.8.0) | repeat | Opens the oldest box that is back and not opened (Open skill time and XP). Since 3.8.0 opening (step, Open, Open all) only marks the box opened: slabs stay in your slabs (they were already there when the box came back); the reveal's To slab case lists them. Hands its slabs on. Waits on `no boxes`. |
| Sell slab as bulk (3.8.0) | collection, repeat, Grade test | Sells one of your slabs to the bulk buyer at `Game.BULK_RATE` (30%) of its slab value. |
| Upgrade registry | collection, repeat, Grade test | Puts the best slab that passes and beats the registry in; the lower one comes back to your slabs. Since 3.7.0 it also looks at slabs listed in the slab case and takes the winner off the case, so Open box → Upgrade registry works. Named "Registry" before 3.7.0 (id `slabreg` unchanged). |
| Sell slab | collection, repeat, Grade test | Lists the best owned slab that passes in the slab case at today's slab value and the shop price level. Waits on `case full`, `no slabs`. |

Tests: any, none (not in the registry), <, <=, =, >=, > against 1-10 (registry grade 0 when missing). New If conditions: Has slabs, Grading room, Slab case room.

Boxes tab: **Open all N** (3.7.0) opens every box that is back, oldest first, same as Open on each.

Upgrades (3.8.0, Nicolas 2026-12-04), in the Office with the rest once grading is unlocked: Grading account (`gradingSlots`, levels index `Grading.SLOTS_AT`, 20 up to 10,000 cards out), Grading deal (`gradingFee`, -5% fee per level, 10 levels = half), Grading speed (`gradingSpeed`, days x (1 - 0.05 x level), 10 levels = half; 3.8.3, was days / (1 + 0.1 x level)), Bigger slab case, Case lights. New upgrade keys start at 0 in old saves (Nicolas). The Office shows each one's total so far and the next level's (-25% → -30%, +25% → +30%; 3.8.3). Box `due` is a fractional market day since 3.8.0, and `sent` since 3.8.3 (`Grading.sent_now`, from the last tick's clock; before, a box sent late in a day came back early); staff add to a box only in the first tenth of its trip; a box comes back when the game clock passes it (`Grading.day_now`).

Example from Nicolas: "grade a card when its registry grade is under 10, Economy" = Grade · Any · Registry < 10; then a second routine: Registry · Grade >= 9, Sell slab · Grade any.

## Save v11

`grading {boxes: [{id, svc, sent, due, back, seen, items: [[set, card, grade]]}], nextBox}`, `slabs {set: {card: {"grade": n}}}`, `registry {set: {card: grade}}`, `slabCase [{s, c, g, p}]`, upgrades `gradingSlots`, `slabCase`, `slabLights`, unlocked `grading`, `slabs`, `registry`, stats `cardsGraded`, `slabsSold`, `slabsRegistered`, `collectors`. Routine steps gain `svc`, `op`, `gv`. `_migrate_10` is a no-op: `merge_defaults` adds every field empty (Nicolas, 2026-12-01). Unknown collections and cards are dropped on load like the binder.

## Tutorial (rev 25 → 26 → 27)

Grading tour: `grading-go`, `grading-cards`, `grading-box`, `grading-boxes` (rev 27: go to Boxes), `slab-case`, `registry`, `grading-routines`. Progressive reveal: $2,500 earned → Grading place.

## Review shots

`godot --path desktop -- --shots-grading` (SHOTS_DIR, SHOT_SIZE, SHOT_DARK).

## 3.9.0 (Nicolas 2026-12-04)

- Slab view (`ui/slab_view.gd`, `main.show_slab`): a slab's grade or name in Slabs and the slab case, or a registry cell, opens the card in its case. 3.9.1 (Nicolas: the card moved but the slab did not): the whole slab (grey plastic, dark label with the ICS mark, name, set and number, grade big and its word, the card in its well) is drawn into one SubViewport and tilted as one quad by `card_tilt.gdshader`. A shine slides over the front; the card stays fixed in its well (3.9.2, Nicolas: it looked like it slid inside the slab). Reduce motion: still. The registry's Take out is a button in this view (no confirm: it can be put back).
- Routine picker `@reg` "Registry incomplete": the first released collection whose registry points are below 10 x its cards. Listed once `unlocked.registry`.
