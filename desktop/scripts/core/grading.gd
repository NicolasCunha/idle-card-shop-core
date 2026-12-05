class_name Grading
## Card grading (desktop 3.3.0, save v11, docs/sdd/grading.md).
##
## Mail-in: cards leave the binder in a box with a service (Economy, Standard,
## Express) and come back as slabs after that many market days. The grade is
## fixed when the box is sent, from a hash of the save seed, the box and the
## slot, so offline play and reloads give the same grades as live play.
## Slabs are kept (state.slabs), put in the registry (state.registry, the best
## grade of each card counts toward the collection's tier) or sold in the slab
## case (state.slabCase) to collectors, who come on their own timer.
##
## State:
##   grading:  {boxes: [{id, svc, sent, due, back, seen, items: [[set, card, grade]]}], nextBox}
##   slabs:    {set: {card: {"<grade>": count}}}
##   registry: {set: {card: grade}}
##   slabCase: [{s, c, g, p}]
## Runtime caches: _gradeDue (earliest due day), _slabVer, _regVer, _colT.

const GRADES := [[10, 0.06], [9, 0.28], [8, 0.34], [7, 0.20], [6, 0.08], [5, 0.04]]
const MULT := {10: 6.0, 9: 2.5, 8: 1.4, 7: 1.0, 6: 0.8, 5: 0.6}
## Fee per card and market days away (10-minute days). Picked from
## tools/grading_balance.py: Economy pays off from about $7 raw, Standard from
## about $18, Express from about $49 (docs/sdd/grading.md).
const SERVICES := {
	"economy": {"fee": 6.0, "days": 8},
	"standard": {"fee": 15.0, "days": 4},
	"express": {"fee": 40.0, "days": 1},
}
const SERVICE_KEYS := ["economy", "standard", "express"]
const BOX_MAX := 20
## Grading account per level (3.8.0, Nicolas 2026-12-04: up to 10,000).
const SLOTS_AT := [20, 40, 60, 100, 150, 250, 400, 600, 1000, 1500, 2500, 4000, 6000, 10000]
## Grading deal and Grading speed (3.8.0): 10 levels each, down to half the
## fee and half the time.
const FEE_CUT := 0.05
## Grading speed cuts the trip 5% a level, 50% at level 10 (3.8.3: the same
## steps as Grading deal, so the Office shows +5% .. +50%).
const TIME_CUT := 0.05
const CASE_BASE := 6
const CASE_PER := 3
const COLLECTOR_INTERVAL := 40.0
const LIGHTS_PER := 0.2
const COLLECTOR_LOOKS := 2
const COLLECTOR_MIN := 10.0
const COLLECTOR_MAX := 300.0
const UNLOCK_EARNED := 2500.0
const REG_TIERS := [
	{"at": 0.25, "bonus": 0.02, "name": "Bronze"},
	{"at": 0.5, "bonus": 0.04, "name": "Silver"},
	{"at": 0.75, "bonus": 0.06, "name": "Gold"},
	{"at": 0.9, "bonus": 0.10, "name": "Platinum"},
]
## Comparisons in routine steps: against the registry grade (Grade step, 0 =
## not in the registry) or the slab's grade (Registry and Sell slab steps).
const OPS := ["any", "none", "lt", "le", "eq", "ge", "gt"]


# ---------- Basics ----------

static func is_unlocked(state: Dictionary) -> bool:
	return bool(state.unlocked.get("grading", false))


## Fee per card; with a state, less the Grading deal upgrade.
static func fee(svc: String, state = null) -> float:
	var f: float = SERVICES.get(svc, SERVICES.economy).fee
	if state is Dictionary:
		f *= 1.0 - FEE_CUT * JS.num(state.upgrades.get("gradingFee"))
	return JS.round(f * 100.0) / 100.0


## Market days away; with a state, shorter with the Grading speed upgrade
## (can be part of a day since 3.8.0).
static func days(svc: String, state = null) -> float:
	var d := float(SERVICES.get(svc, SERVICES.economy).days)
	if state is Dictionary:
		d *= 1.0 - TIME_CUT * JS.num(state.upgrades.get("gradingSpeed"))
	return d


static func slots_at(lvl: int) -> int:
	return SLOTS_AT[clampi(lvl, 0, SLOTS_AT.size() - 1)]


static func slots(state: Dictionary) -> int:
	return slots_at(int(JS.num(state.upgrades.get("gradingSlots", 0))))


## The market day as a fraction: day + share of it gone (game clock).
static func day_now(state: Dictionary, now: int) -> float:
	var g := Game.game_now(state, now)
	if Market.day_number(g) != int(state.day):
		return float(state.day)
	return float(state.day) + 1.0 - float(Market.ms_until_next_day(g)) / float(Market.DAY_MS)


static func out_count(state: Dictionary) -> int:
	var n := 0
	for b in state.grading.boxes:
		if not b.back:
			n += b.items.size()
	return n


static func slots_free(state: Dictionary) -> int:
	return maxi(0, slots(state) - out_count(state))


static func case_capacity(state: Dictionary) -> int:
	return CASE_BASE + CASE_PER * int(state.upgrades.get("slabCase", 0))


static func case_free(state: Dictionary) -> int:
	return maxi(0, case_capacity(state) - state.slabCase.size())


static func collector_interval(state: Dictionary) -> float:
	var fame: float = JS.num(state.upgrades.get("fame"))
	return COLLECTOR_INTERVAL / ((1.0 + LIGHTS_PER * JS.num(state.upgrades.get("slabLights"))) * (1.0 + Game.FAME_CUSTOMERS * fame))


static func word(g: int) -> String:
	return Strings.GRADE_WORDS.get(g, Strings.GRADE_WORDS[5])


static func slab_value(state: Dictionary, cset: Dictionary, card: Dictionary, g: int) -> float:
	return Game.market_value(state, cset, card) * MULT.get(clampi(g, 5, 10), 0.6)


static func op_ok(op: String, x: float, gv: float) -> bool:
	match op:
		"none": return x <= 0
		"lt": return x < gv
		"le": return x <= gv
		"eq": return x == gv
		"ge": return x >= gv
		"gt": return x > gv
	return true


static func _bump(state: Dictionary, key: String) -> void:
	state[key] = int(state.get(key, 0)) + 1


## The grade of slot `slot` in box `box`: seeded, never rerolled.
static func roll(box: int, slot: int, sid: String, cid: String) -> int:
	var r := Market.rand(["grade", box, slot, sid, cid])
	var acc := 0.0
	for g in GRADES:
		acc += g[1]
		if r < acc:
			return g[0]
	return GRADES.back()[0]


# ---------- Sending ----------

## Sends cards [[cset, card], ...] in one new box. Returns how many went.
static func send(state: Dictionary, items: Array, svc: String) -> int:
	if not SERVICES.has(svc):
		return 0
	var n := mini(items.size(), mini(BOX_MAX, slots_free(state)))
	# 3.3.3: cap in floats first; int() of a huge cash / fee (past ~9.2e18)
	# wrapped to a negative number and nothing was sent.
	n = int(minf(float(n), floorf(state.money / fee(svc, state) + 1e-9)))
	if n <= 0:
		return 0
	var box := _new_box(state, svc)
	var sent := 0
	for i in n:
		if _put(state, box, items[i][0], items[i][1]):
			sent += 1
	if box.items.is_empty():
		state.grading.boxes.erase(box)
		return 0
	Game._log(state, "info", "Box #%d sent: %d cards, %s" % [box.id, sent, Strings.SERVICE_NAMES[svc]])
	return sent


## One card from a staff routine: it joins today's box of that service while
## that box has room, else starts a new one.
static func send_one(state: Dictionary, cset: Dictionary, card: Dictionary, svc: String) -> bool:
	if slots_free(state) <= 0 or state.money < fee(svc, state):
		return false
	var box = null
	for b in state.grading.boxes:
		if not b.back and b.svc == svc and b.items.size() < BOX_MAX and _fresh(state, b):
			box = b
	if box == null:
		box = _new_box(state, svc)
	if not _put(state, box, cset, card):
		if box.items.is_empty():
			state.grading.boxes.erase(box)
		return false
	return true


## The market day now, with its fraction, from the last tick's clock (live or
## catch-up). 3.8.3: boxes were stamped with the whole day, so a box sent late
## in a 10-minute day came back as soon as its trip counted from the day's
## start had passed (Express at full speed: seconds instead of 5 minutes).
static func sent_now(state: Dictionary) -> float:
	var t = state.get("lastTick")
	if t == null or JS.num(t) <= 0:
		return float(state.day)
	return day_now(state, int(JS.num(t)))


## A box still taking cards: sent in the first tenth of its trip, so a card
## added later still travels about the full time.
static func _fresh(state: Dictionary, b: Dictionary) -> bool:
	return sent_now(state) - float(b.sent) <= 0.1 * (float(b.due) - float(b.sent))


static func _new_box(state: Dictionary, svc: String) -> Dictionary:
	var id := int(JS.num(state.grading.get("nextBox", 1)))
	state.grading.nextBox = id + 1
	var sent := sent_now(state)
	var box := {"id": id, "svc": svc, "sent": sent, "due": sent + days(svc, state), "back": false, "seen": false, "items": []}
	state.grading.boxes.append(box)
	state.erase("_gradeDue")
	return box


static func _put(state: Dictionary, box: Dictionary, cset: Dictionary, card: Dictionary) -> bool:
	if Game.copies(state, cset, card) < 1 or state.money < fee(box.svc, state):
		return false
	Game._take_from_binder(state, cset, card, 1)
	_bump(state, "_binderVer")
	Game._spend(state, fee(box.svc, state), "grading")
	var slot: int = box.items.size()
	box.items.append([cset.id, card.id, roll(int(box.id), slot, cset.id, card.id)])
	state.stats.cardsGraded = JS.num(state.stats.get("cardsGraded")) + 1
	_log_send(state, box, cset, card)
	# 3.9.2: out_cards counts this card in place instead of walking every box
	# again on the next Grade step.
	var memo = state.get("_outMemo")
	var live: bool = memo != null and memo.v == int(state.get("_gradeVer", 0))
	_bump(state, "_gradeVer")
	if live:
		var k := "%s:%s" % [cset.id, card.id]
		memo.m[k] = int(memo.m.get(k, 0)) + 1
		memo.v = int(state._gradeVer)
	return true


static func _log_send(state: Dictionary, box: Dictionary, cset: Dictionary, card: Dictionary) -> void:
	if not LogicLog.skip(LogicLog.INFO, "grading", "send"):
		LogicLog.i("grading", "%s/%s into box #%d (%s, %s, back day %.2f); cash %s" % [cset.id, card.id, box.id, box.svc, LogicLog.money(fee(box.svc, state)), float(box.due), LogicLog.money(state.money)], "send")


## Cards out for grading now, as "set:card" -> count (for routine filters).
static func out_cards(state: Dictionary) -> Dictionary:
	var c = state.get("_outMemo")
	var v := int(state.get("_gradeVer", 0))
	if c == null or c.v != v:
		var m := {}
		for b in state.grading.boxes:
			if not b.back:
				for it in b.items:
					var k := "%s:%s" % [it[0], it[1]]
					m[k] = int(m.get(k, 0)) + 1
		c = {"v": v, "m": m}
		state["_outMemo"] = c
	return c.m


# ---------- Coming back ----------

## Boxes whose day has come turn into slabs (called from Game.tick).
static func tick(state: Dictionary, sets: Dictionary, now: int = -1) -> void:
	var dn := float(state.day) if now < 0 else day_now(state, now)
	var due = state.get("_gradeDue")
	if due == null:
		due = INF
		for b in state.grading.boxes:
			if not b.back:
				due = minf(due, float(b.due))
		state["_gradeDue"] = due
	if dn < due:
		return
	for b in state.grading.boxes:
		if b.back or dn < float(b.due):
			continue
		b.back = true
		var best := 0
		for it in b.items:
			if sets.has(it[0]) and sets[it[0]].by_id.has(it[1]):
				add_slab(state, it[0], it[1], int(it[2]), 1)
			best = maxi(best, int(it[2]))
		Game.notify(state, "grading", "Box #%d is back: %d slabs, best %d" % [b.id, b.items.size(), best])
		Game._log(state, "info", "Box #%d back" % b.id)
		LogicLog.i("grading", "box #%d back: %s" % [b.id, ", ".join(PackedStringArray(b.items.map(func(it): return "%s/%s %d" % it)))], "back")
	state.erase("_gradeDue")
	_bump(state, "_gradeVer")


static func unseen(state: Dictionary) -> Array:
	return state.grading.boxes.filter(func(b): return b.back and not b.seen)


## Opening a box that is back takes it off the list; its slabs are already in
## your slabs (3.8.0: never to the slab case). 3.8.2 (Nicolas 2026-12-04): an
## opened box leaves the save, "either closed or opened and gone to the slabs".
## The reveal's "To slab case" still works on the box it shows. Returns how
## many slabs the box held, 0 if it was not back or already opened.
static func open_box(state: Dictionary, sets: Dictionary, box: Dictionary) -> int:
	if not box.back or box.seen:
		return 0
	box.seen = true
	state.grading.boxes.erase(box)
	_bump(state, "_gradeVer")
	LogicLog.i("grading", "box #%d opened: %d slabs" % [box.id, box.items.size()])
	return box.items.size()


## The box's slabs you still own go to the slab case, best first, while it
## has room (3.4.4: the reveal's "To slab case", also for a box seen before).
static func box_to_case(state: Dictionary, sets: Dictionary, box: Dictionary) -> int:
	var items: Array = box.items.duplicate()
	items.sort_custom(func(a, b): return a[2] > b[2])
	var level := JS.num(state.rules.get("priceLevel"))
	var k := 0
	for it in items:
		if case_free(state) <= 0:
			break
		if not sets.has(it[0]) or not sets[it[0]].by_id.has(it[1]):
			continue
		var cset: Dictionary = sets[it[0]]
		var g := int(it[2])
		if slab_count(state, it[0], it[1], g) < 1:
			continue
		var price := Game.tag_price(slab_value(state, cset, cset.by_id[it[1]], g), level)
		k += list_slab(state, sets, it[0], it[1], g, 1, price)
	if k:
		_bump(state, "_slabVer")
	LogicLog.i("grading", "box #%d opened: %d of %d slabs to the case (case %d free)" % [box.id, k, items.size(), case_free(state)])
	return k


# ---------- Slabs ----------

static func slab_count(state: Dictionary, sid: String, cid: String, g: int) -> int:
	return int(JS.num(state.slabs.get(sid, {}).get(cid, {}).get(str(g))))


static func add_slab(state: Dictionary, sid: String, cid: String, g: int, n: int) -> void:
	if not state.slabs.has(sid):
		state.slabs[sid] = {}
	if not state.slabs[sid].has(cid):
		state.slabs[sid][cid] = {}
	var m: Dictionary = state.slabs[sid][cid]
	var c = state.get("_slabOrder")
	if c is Dictionary:
		var k := "%s|%s|%d" % [sid, cid, g]
		if not c.seen.has(k):
			# A new card and grade: _slab_order slots it in on the next pick.
			c.seen[k] = true
			c.new.append([sid, cid, g])
	m[str(g)] = int(JS.num(m.get(str(g)))) + n
	_bump(state, "_slabVer")
	_bump(state, "_slabAdds") # rows skipped by pick_slab may pass again


static func take_slab(state: Dictionary, sid: String, cid: String, g: int, n: int) -> int:
	var have := slab_count(state, sid, cid, g)
	var k := mini(have, n)
	if k <= 0:
		return 0
	var m: Dictionary = state.slabs[sid][cid]
	if have - k > 0:
		m[str(g)] = have - k
	else:
		m.erase(str(g))
		if m.is_empty():
			state.slabs[sid].erase(cid)
			if state.slabs[sid].is_empty():
				state.slabs.erase(sid)
	_bump(state, "_slabVer")
	return k


static func total_slabs(state: Dictionary) -> int:
	var n := 0
	for sid in state.slabs:
		for cid in state.slabs[sid]:
			for g in state.slabs[sid][cid]:
				n += int(state.slabs[sid][cid][g])
	return n


## Owned slabs [{set, card, g, n, mv}], priciest first (one row per card and grade).
static func slab_rows(state: Dictionary, sets: Dictionary, only_set = null) -> Array:
	var out := []
	for sid in JS.keys(state.slabs):
		var cset = sets.get(sid)
		if cset == null or (only_set != null and sid != only_set):
			continue
		for cid in JS.keys(state.slabs[sid]):
			var card = cset.by_id.get(cid)
			if card == null:
				continue
			for gk in state.slabs[sid][cid]:
				var g := int(gk)
				out.append({"set": cset, "card": card, "g": g, "n": int(state.slabs[sid][cid][gk]), "mv": slab_value(state, cset, card, g)})
	out.sort_custom(_row_before)
	return out


## slab_rows order: priciest, then best grade, then by set and card id (3.9.2:
## a full order, so new rows can be slotted in where a sort would put them).
static func _row_before(a: Dictionary, b: Dictionary) -> bool:
	if a.mv != b.mv:
		return a.mv > b.mv
	if a.g != b.g:
		return a.g > b.g
	if a.set.id != b.set.id:
		return a.set.id < b.set.id
	return a.card.id < b.card.id


## Every card and grade you have held as a slab, priciest first: [[set id,
## card id, grade, set, card, value]]. Built once per market day (3.9.2:
## routines rebuilt and sorted the whole list on every pick); a new card and
## grade is slotted in where the sort would put it, counts and the registry
## are read live, so sold-out rows are skipped.
static func _slab_order(state: Dictionary, sets: Dictionary) -> Array:
	var key := str(state.day)
	var c = state.get("_slabOrder")
	if c is Dictionary and c.key == key:
		for it in c.new:
			var cset = sets.get(it[0])
			var card = cset.by_id.get(it[1]) if cset != null else null
			if card == null:
				continue
			var r := {"set": cset, "card": card, "g": it[2], "mv": slab_value(state, cset, card, it[2])}
			var lo := 0
			var hi: int = c.rows.size()
			while lo < hi:
				var mid := (lo + hi) >> 1
				var m: Array = c.rows[mid]
				if _row_before({"set": m[3], "card": m[4], "g": m[2], "mv": m[5]}, r):
					lo = mid + 1
				else:
					hi = mid
			c.rows.insert(lo, [cset.id, card.id, it[2], cset, card, r.mv])
			c.at.clear()
		c.new.clear()
		return c.rows
	var tq := Time.get_ticks_usec()
	var rows := []
	var seen := {}
	for r in slab_rows(state, sets):
		rows.append([r.set.id, r.card.id, r.g, r.set, r.card, r.mv])
		seen["%s|%s|%d" % [r.set.id, r.card.id, r.g]] = true
	state["_slabOrder"] = {"key": key, "rows": rows, "seen": seen, "at": {}, "new": []}
	if Game.prof != null:
		Game._prof("slabs: order rebuild", Time.get_ticks_usec() - tq)
	return rows


# ---------- Registry ----------

static func reg_grade(state: Dictionary, sid: String, cid: String) -> int:
	return int(JS.num(state.registry.get(sid, {}).get(cid)))


static func can_register(state: Dictionary, sid: String, cid: String, g: int) -> bool:
	return slab_count(state, sid, cid, g) > 0 and g > reg_grade(state, sid, cid)


## Puts one owned slab in the registry; the one it replaces goes back to the slabs.
static func register(state: Dictionary, sets: Dictionary, sid: String, cid: String, g: int) -> bool:
	if not can_register(state, sid, cid, g):
		return false
	take_slab(state, sid, cid, g, 1)
	var old := reg_grade(state, sid, cid)
	if old > 0:
		add_slab(state, sid, cid, old, 1)
	if not state.registry.has(sid):
		state.registry[sid] = {}
	state.registry[sid][cid] = g
	state.stats.slabsRegistered = JS.num(state.stats.get("slabsRegistered")) + 1
	LogicLog.i("grading", "registry %s/%s: grade %d (was %d)" % [sid, cid, g, old], "registry")
	_reg_changed(state, sets, sid)
	return true


static func unregister(state: Dictionary, sets: Dictionary, sid: String, cid: String) -> bool:
	var g := reg_grade(state, sid, cid)
	if g <= 0:
		return false
	state.registry[sid].erase(cid)
	if state.registry[sid].is_empty():
		state.registry.erase(sid)
	add_slab(state, sid, cid, g, 1)
	_reg_changed(state, sets, sid)
	return true


static func _reg_changed(state: Dictionary, sets: Dictionary, sid: String) -> void:
	_bump(state, "_regVer")
	if sets.has(sid):
		Game._refresh_bonus(state, sets, sid)


## {points, max, frac, tier (index or -1), bonus}
static func registry_score(state: Dictionary, cset: Dictionary) -> Dictionary:
	var reg: Dictionary = state.registry.get(cset.id, {})
	var pts := 0
	for cid in reg:
		if cset.by_id.has(cid):
			pts += int(reg[cid])
	var mx: int = 10 * cset.cards.size()
	var frac := float(pts) / mx if mx else 0.0
	var tier := -1
	for i in REG_TIERS.size():
		if frac >= REG_TIERS[i].at - 1e-9:
			tier = i
	return {"points": pts, "max": mx, "frac": frac, "tier": tier, "bonus": REG_TIERS[tier].bonus if tier >= 0 else 0.0}


static func registry_bonus(state: Dictionary, cset: Dictionary) -> float:
	if state.registry.is_empty() or not state.registry.has(cset.id):
		return 0.0
	return registry_score(state, cset).bonus


# ---------- Slab case ----------

static func list_slab(state: Dictionary, sets: Dictionary, sid: String, cid: String, g: int, n: int, price: float) -> int:
	if not (price > 0) or not sets.has(sid):
		return 0
	var k := take_slab(state, sid, cid, g, mini(n, case_free(state)))
	var p := JS.round(price * 100.0) / 100.0
	for i in k:
		state.slabCase.append({"s": sid, "c": cid, "g": g, "p": p})
	return k


static func recall_case(state: Dictionary) -> int:
	var n: int = state.slabCase.size()
	for it in state.slabCase:
		add_slab(state, it.s, it.c, int(it.g), 1)
	state.slabCase = []
	return n


static func recall_group(state: Dictionary, sid: String, cid: String, g: int, p: float) -> int:
	var n := 0
	for it in state.slabCase.duplicate():
		if it.s == sid and it.c == cid and int(it.g) == g and it.p == p:
			state.slabCase.erase(it)
			add_slab(state, sid, cid, g, 1)
			n += 1
	return n


## Collectors come on their own timer while the slab case has slabs.
static func tick_collectors(state: Dictionary, sets: Dictionary, dt: float) -> void:
	if state.slabCase.is_empty():
		state.erase("_colT")
		return
	if not state.has("_colT"):
		state["_colT"] = collector_interval(state) * 0.5
	state._colT -= dt
	var guard := 0
	while state._colT <= 0 and guard < 200 and state.slabCase.size():
		guard += 1
		_collector_visit(state, sets)
		state._colT += collector_interval(state) * (0.5 + Game._r())


static func collector_budget_max(state: Dictionary) -> float:
	return maxf(COLLECTOR_MAX, Game.rich_cap(JS.num(state.upgrades.get("fame"))))


static func _collector_visit(state: Dictionary, sets: Dictionary) -> void:
	state.stats.collectors = JS.num(state.stats.get("collectors")) + 1
	var lo := log(COLLECTOR_MIN)
	var budget := exp(lo + (log(collector_budget_max(state)) - lo) * Game._r())
	var looked := {}
	var looks := []
	for i in COLLECTOR_LOOKS:
		var total := 0.0
		var w := []
		for it in state.slabCase:
			var x := 0.0
			if it.p <= budget and not looked.has(Game._id(it)) and sets.has(it.s) and sets[it.s].by_id.has(it.c):
				x = maxf(0.01, slab_value(state, sets[it.s], sets[it.s].by_id[it.c], int(it.g)))
			w.append(x)
			total += x
		if total <= 0:
			break
		var r := Game._r() * total
		var pick := 0
		while pick < w.size() - 1:
			r -= w[pick]
			if r > 0:
				pick += 1
			else:
				break
		var it: Dictionary = state.slabCase[pick]
		looked[Game._id(it)] = true
		var cset: Dictionary = sets[it.s]
		var mv := slab_value(state, cset, cset.by_id[it.c], int(it.g))
		var bought := Game._r() < Game.buy_chance(it.p, mv, Game.RICH_LENIENCE)
		var look := {"s": it.s, "c": it.c, "p": it.p, "f": Game.feeling(it.p, mv), "b": bought, "paid": 0.0}
		looks.append(look)
		if not bought:
			continue
		state.slabCase.remove_at(pick)
		budget -= it.p
		var paid: float = it.p * Game._sale_multiplier(state, it.s)
		look.paid = paid
		Game._earn(state, paid, "slabs")
		state.stats.slabsSold = JS.num(state.stats.get("slabsSold")) + 1
		if Game.sale_listener.is_valid() and not Game.quiet:
			Game.sale_listener.call(paid)
	Game._tell_scene({"looks": looks, "collector": true})
	if LogicLog.on(LogicLog.DEBUG):
		LogicLog.d("grading", "collector budget %s: %s" % [LogicLog.money(budget), Game._looks_text(looks)], "collector")


# ---------- Routine helpers ----------

## The priciest binder card that a Grade step may send, or null.
## only_set: a set id or null (any); keep: copies left in the binder;
## minv: least raw value; op/gv: test on the card's registry grade.
## Off in the test that checks the journal picks what a full rebuild picks.
static var use_journal := true


static func pick_card(state: Dictionary, sets: Dictionary, only_set, keep: float, minv: float, op: String, gv: float, max_out: int = 0):
	# 3.7.1 (Nicolas, 2026-12-03): several copies of a card may be out at once;
	# 3.7.2: at most max_out of them (0 = no limit).
	var out := out_cards(state) if max_out > 0 else {}
	var key := "%s|%s|%s|%s|%s" % [only_set if only_set != null else "*", keep, minv, op, gv]
	if not state.has("_gradeQ"):
		state["_gradeQ"] = {}
	# Rebuilt on a new day, or when the list ran out and the binder or the
	# registry changed since; entries are checked again as they come up.
	# 3.5.2: when the list ran out and only boosters were opened since (same
	# registry, nothing sent or back), only the cards those boosters added can
	# have become eligible, so the new list holds just them (same pick as a
	# full rebuild, without walking the binder on every failed Grade step).
	var bv := int(state.get("_binderVer", 0))
	var rv := int(state.get("_regVer", 0))
	var gv2 := int(state.get("_gradeVer", 0))
	var q = state._gradeQ.get(key)
	if q == null or q.day != state.day or (q.i >= q.list.size() and (q.bv != bv or q.rv != rv)):
		var only = null
		if q != null and q.day == state.day and q.rv == rv and q.gv == gv2 and use_journal:
			only = Game.binder_adds_since(state, q.bv)
		var list := Game.spares(state, sets, keep, only_set, only).filter(func(sp): return sp.mv >= minv)
		q = {"day": state.day, "bv": bv, "rv": rv, "gv": gv2, "i": 0, "list": list}
		state._gradeQ[key] = q
	while q.i < q.list.size():
		var sp: Dictionary = q.list[q.i]
		if Game.copies(state, sp.set, sp.card) <= keep \
				or (max_out > 0 and int(out.get("%s:%s" % [sp.set.id, sp.card.id], 0)) >= max_out) \
				or not op_ok(op, reg_grade(state, sp.set.id, sp.card.id), gv):
			q.i += 1
			continue
		return [sp.set, sp.card]
	return null


## Grade on the routine's hand (3.8.0): the priciest card in `hand`
## ([[set, card], ...]) that passes the step's tests; it is taken off the hand.
## The rest stay for the next step.
static func pick_from(state: Dictionary, sets: Dictionary, hand: Array, keep: float, minv: float, op: String, gv: float, max_out: int):
	var out := out_cards(state) if max_out > 0 else {}
	var best = null
	var best_mv := -1.0
	var best_i := -1
	for i in hand.size():
		var it: Array = hand[i]
		var cset = sets.get(it[0])
		var card = cset.by_id.get(it[1]) if cset != null else null
		if card == null or Game.copies(state, cset, card) <= keep \
				or (max_out > 0 and int(out.get("%s:%s" % [it[0], it[1]], 0)) >= max_out) \
				or not op_ok(op, reg_grade(state, it[0], it[1]), gv):
			continue
		var mv := Game.market_value(state, cset, card)
		if mv >= minv and mv > best_mv:
			best_mv = mv
			best = [cset, card]
			best_i = i
	if best_i >= 0:
		hand.remove_at(best_i)
	return best


## A slab from the routine's hand ([[set, card, grade], ...], 3.8.0) that is
## still yours (in your slabs, or the slab case for the registry) and passes
## the test; best value first. Taken off the hand. Same result shape as
## pick_slab.
static func pick_slab_from(state: Dictionary, sets: Dictionary, hand: Array, op: String, gv: float, for_registry: bool):
	var best = null
	var best_i := -1
	for i in hand.size():
		var it: Array = hand[i]
		var cset = sets.get(it[0])
		var card = cset.by_id.get(it[1]) if cset != null else null
		if card == null:
			continue
		var g := int(it[2])
		if not op_ok(op, g, gv) or (for_registry and g <= reg_grade(state, it[0], it[1])):
			continue
		var owned := slab_count(state, it[0], it[1], g) > 0
		var in_case := false
		if not owned and for_registry:
			for x in state.slabCase:
				if x.s == it[0] and x.c == it[1] and int(x.g) == g:
					in_case = true
					break
		if not owned and not in_case:
			continue
		var mv := slab_value(state, cset, card, g)
		if best == null or mv > best[4]:
			best = [cset, card, g, not owned, mv]
			best_i = i
	if best_i >= 0:
		hand.remove_at(best_i)
	return best


## An owned slab [cset, card, g, in_case] that passes op/gv on its grade, best
## value first; with `for_registry` only slabs that beat the registry, and
## slabs listed in the slab case count too (3.7.0, so a routine can open boxes
## to the case and then pick for the registry).
static func pick_slab(state: Dictionary, sets: Dictionary, only_set, op: String, gv: float, for_registry: bool):
	var best = null
	var rows := _slab_order(state, sets)
	# 3.9.2: each filter keeps a cursor past the rows that failed it; a
	# failed row only passes again after a slab comes in (_slabAdds) or the
	# registry changes (that rebuilds the order).
	var at: Dictionary = state._slabOrder.at
	var ck := "%s|%s|%s|%s" % [only_set, op, gv, for_registry]
	var adds: int = state.get("_slabAdds", 0)
	var cur = at.get(ck)
	var i := 0
	if cur != null and cur[1] == adds:
		i = cur[0]
	while i < rows.size():
		var row: Array = rows[i]
		var g: int = row[2]
		if (only_set != null and row[0] != only_set) or not op_ok(op, g, gv) \
				or (for_registry and g <= reg_grade(state, row[0], row[1])) \
				or slab_count(state, row[0], row[1], g) < 1:
			i += 1
			continue
		best = [row[3], row[4], g, false, row[5]]
		break
	at[ck] = [i, adds]
	var tc := Time.get_ticks_usec()
	if for_registry:
		for it in state.slabCase:
			var cset = sets.get(it.s)
			if cset == null or (only_set != null and it.s != only_set) or not cset.by_id.has(it.c):
				continue
			var g := int(it.g)
			if not op_ok(op, g, gv) or g <= reg_grade(state, it.s, it.c):
				continue
			var mv := slab_value(state, cset, cset.by_id[it.c], g)
			if best == null or mv > best[4] or (mv == best[4] and g > best[2]):
				best = [cset, cset.by_id[it.c], g, true, mv]
		if Game.prof != null:
			Game._prof("slabs: case scan", Time.get_ticks_usec() - tc)
	return best


## Sells one of your slabs to the bulk buyer at Game.BULK_RATE of its value
## (routine Sell slab as bulk, 3.8.0).
static func bulk_slab(state: Dictionary, cset: Dictionary, card: Dictionary, g: int) -> bool:
	if take_slab(state, cset.id, card.id, g, 1) < 1:
		return false
	Game._earn(state, slab_value(state, cset, card, g) * Game.BULK_RATE, "slabs")
	state.stats.slabsSold = JS.num(state.stats.get("slabsSold")) + 1
	_bump(state, "_slabVer")
	return true


## Takes one slab of this card and grade off the slab case, back to your slabs.
static func recall_one(state: Dictionary, sid: String, cid: String, g: int) -> bool:
	for it in state.slabCase:
		if it.s == sid and it.c == cid and int(it.g) == g:
			state.slabCase.erase(it)
			add_slab(state, sid, cid, g, 1)
			_bump(state, "_slabVer")
			return true
	return false


## Opens every box that is back and not opened yet, oldest first (3.7.0,
## Boxes > Open all). Returns [boxes opened, slabs in them].
static func open_all(state: Dictionary, sets: Dictionary) -> Array:
	var n := 0
	var k := 0
	for b in unseen(state).duplicate():
		k += open_box(state, sets, b)
		n += 1
	return [n, k]


## The oldest box that is back and not opened yet, or null.
static func next_unopened(state: Dictionary):
	for b in state.grading.boxes:
		if b.back and not b.seen:
			return b
	return null


# ---------- Save ----------

static func sanitize(state: Dictionary, sets: Dictionary) -> void:
	var gr: Dictionary = state.grading
	var boxes := []
	var top := 0
	for b in gr.get("boxes", []):
		if not b is Dictionary or not b.get("items") is Array or not SERVICES.has(b.get("svc")):
			continue
		var items := []
		for it in b.items:
			if it is Array and it.size() == 3 and it[0] is String and it[1] is String and (it[2] is int or it[2] is float) \
					and sets.has(it[0]) and sets[it[0]].by_id.has(it[1]):
				items.append([it[0], it[1], clampi(int(it[2]), 1, 10)])
		var id := int(JS.num(b.get("id")))
		top = maxi(top, id)
		if items.is_empty() or (bool(b.get("back", false)) and bool(b.get("seen", false))):
			continue # opened boxes leave the save (3.8.2)
		boxes.append({"id": id, "svc": b.svc, "sent": JS.num(b.get("sent")), "due": JS.num(b.get("due")),
			"back": bool(b.get("back", false)), "seen": bool(b.get("seen", false)), "items": items})
	gr.boxes = boxes
	gr.nextBox = maxi(int(JS.num(gr.get("nextBox"))), top + 1)
	for sid in state.slabs.keys():
		var m = state.slabs[sid]
		if not sets.has(sid) or not m is Dictionary:
			state.slabs.erase(sid)
			continue
		for cid in m.keys():
			var gm = m[cid]
			if not sets[sid].by_id.has(cid) or not gm is Dictionary:
				m.erase(cid)
				continue
			for gk in gm.keys():
				var n = gm[gk]
				if not str(gk).is_valid_int() or int(gk) < 1 or int(gk) > 10 or not (n is int or n is float) or n < 1:
					gm.erase(gk)
				else:
					gm[gk] = int(n)
			if gm.is_empty():
				m.erase(cid)
		if m.is_empty():
			state.slabs.erase(sid)
	for sid in state.registry.keys():
		var m = state.registry[sid]
		if not sets.has(sid) or not m is Dictionary:
			state.registry.erase(sid)
			continue
		for cid in m.keys():
			var g = m[cid]
			if not sets[sid].by_id.has(cid) or not (g is int or g is float) or g < 1 or g > 10:
				m.erase(cid)
			else:
				m[cid] = int(g)
		if m.is_empty():
			state.registry.erase(sid)
	state.slabCase = state.slabCase.filter(func(it): return it is Dictionary and sets.has(it.get("s")) and sets[it.s].by_id.has(it.get("c")) \
		and (it.get("g") is int or it.get("g") is float) and it.g >= 1 and it.g <= 10 and SaveData._finite(it.get("p")) and it.p > 0)
	for it in state.slabCase:
		it.g = int(it.g)
