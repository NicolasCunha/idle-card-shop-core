class_name CatchUp
## Estimated offline catch-up (desktop 3.6.0, Nicolas 2026-12-03).
##
## Long absences are not replayed tick by tick to the end: the catch-up
## simulates SAMPLE seconds in full (the same tick as live play), measures
## what changed per second (cash, stats, sealed stock, binder copies, slabs,
## goods, the player's share of distributor supply, staff XP, the ledger) and
## applies that rate to the time left. Then it simulates the next SAMPLE in
## full again, so day changes, releases on hold, supply events and grading
## boxes still run through the real tick, and a shop that changed (cash ran
## low, storage filled up, a campaign ended) is measured again.
##
## A jump never takes anything below zero or past a capacity: it stops at
## SAFETY of the time until the first level that is falling would run out
## (cash above the reserve, sealed stock, goods, binder copies, slabs,
## showcase, distributor supply) or a capacity that is filling would be full,
## and at the end of a campaign or a training. A jump shorter than MIN_JUMP is
## not taken: the next SAMPLE is simulated in full instead.
##
## Runtime only: state._cu (sampler) and Game.probe; nothing is saved.
## docs/sdd/estimated-catch-up.md

const SAMPLE := 900
const MIN_JUMP := 900
const SAFETY := 0.5
## Stats that are money or seconds; every other stat is a count and rounds.
const FLOAT_STATS := ["earned", "spent", "salariesPaid", "feesPaid", "playTime"]
## Counted by the level-ups the jump applies itself.
const SKIP_STATS := ["levelsGained"]

## Off in tests that compare full simulations.
static var enabled := true
## Seconds estimated (not simulated) in the current or last catch-up.
static var jumped := 0


## Called before each catch-up tick. Starts a sample, or ends one and jumps.
## Returns the new `done` (seconds already covered).
static func before_tick(state: Dictionary, sets: Dictionary, from_ms: int, total: int, done: int) -> int:
	if not enabled:
		return done
	var cu = state.get("_cu")
	if cu == null or cu.from != from_ms or cu.total != total:
		cu = {"from": from_ms, "total": total, "start": done, "s0": null}
		state["_cu"] = cu
		jumped = 0
	if cu.s0 == null:
		# Not worth sampling when a jump could not follow.
		if total - done < SAMPLE + MIN_JUMP + Game.CATCH_UP_STEP:
			return done
		cu.start = done
		cu.s0 = snapshot(state)
		Game.probe = {"in": {}, "out": {}, "world": {}}
		return done
	if done - cu.start < SAMPLE:
		return done
	var span := float(done - cu.start)
	var s1 := snapshot(state)
	# Leave the last tick to the real simulation: it runs the day change.
	var room := total - done - Game.CATCH_UP_STEP
	var jump := plan(state, cu.s0, s1, Game.probe, span, room)
	if jump >= MIN_JUMP:
		apply(state, sets, cu.s0, s1, Game.probe, span, jump, from_ms + done * 1000)
		done += jump
		jumped += jump
	cu.s0 = null
	Game.probe = null
	return done


## Called when the catch-up is over (or stopped).
static func finish(state: Dictionary) -> void:
	state.erase("_cu")
	Game.probe = null


# ---------- Measuring ----------

static func snapshot(state: Dictionary) -> Dictionary:
	var sup := {}
	for sid in state.market:
		var m: Dictionary = state.market[sid]
		sup[sid] = [float(m.left), float(m.held)]
	var xp := {}
	for emp in state.staff:
		var sk := {}
		for k in emp.skills:
			sk[k] = [int(emp.skills[k].lvl), float(emp.skills[k].xp)]
		xp[emp.id] = sk
	return {
		"money": float(state.money),
		"stats": state.stats.duplicate(),
		"stock": state.stock.duplicate(),
		"goods": state.goods.duplicate(),
		"wh": state.properties.goods.duplicate(),
		"binder": state.binder.duplicate(true),
		"slabs": state.slabs.duplicate(true),
		"supply": sup,
		"showcase": state.showcase.size(),
		"xp": xp,
	}


## Seconds to jump (0 when it is not safe to jump at least MIN_JUMP).
static func plan(state: Dictionary, s0: Dictionary, s1: Dictionary, probe: Dictionary, span: float, room: int) -> int:
	if room < MIN_JUMP or span <= 0:
		return 0
	var t := float(room) / SAFETY # time until something runs out or fills up
	# Cash above the reserve.
	t = _until_zero(t, s1.money - JS.num(state.rules.cashReserve), s1.money - s0.money, span)
	# Sealed stock and goods, per collection or good; storage and warehouses.
	for d in [["stock", "stock"], ["goods", "goods"], ["wh", "wh"]]:
		var a: Dictionary = s0[d[0]]
		var b: Dictionary = s1[d[1]]
		for k in b:
			t = _until_zero(t, JS.num(b[k]), JS.num(b[k]) - JS.num(a.get(k)), span)
	var used1 := Game.storage_used(state)
	var used0 := _used(s0.stock, s0.goods)
	t = _until_zero(t, Game.stock_capacity(state) - used1, used0 - used1, span)
	var wh1 := Game.warehouse_used(state)
	var wh0 := _wh_used(s0.wh)
	t = _until_zero(t, Game.warehouse_capacity(state) - wh1, wh0 - wh1, span)
	# Binder and slabs, per collection.
	for sid in s1.binder:
		t = _until_zero(t, _sum(s1.binder[sid]), _sum(s1.binder[sid]) - _sum(s0.binder.get(sid, {})), span)
	for sid in s1.slabs:
		t = _until_zero(t, _sum_slabs(s1.slabs[sid]), _sum_slabs(s1.slabs[sid]) - _sum_slabs(s0.slabs.get(sid, {})), span)
	t = _until_zero(t, s1.showcase, s1.showcase - s0.showcase, span)
	# The player's share of distributor supply (world events excluded).
	for sid in s1.supply:
		var d := _player_supply(s0, s1, probe, sid)
		t = _until_zero(t, s1.supply[sid][0], d[0], span)
		t = _until_zero(t, s1.supply[sid][1], d[1], span)
	# Things that end on their own and change the rates.
	if state.campaign != null:
		t = minf(t, JS.num(state.campaign.left) / SAFETY)
	for emp in state.staff:
		if emp.training != null:
			t = minf(t, JS.num(emp.training.left) / SAFETY)
		# A level makes an employee faster: jump only up to the next level-up.
		var was = s0.xp.get(emp.id)
		if was == null:
			continue
		for k in emp.skills:
			var sk: Dictionary = emp.skills[k]
			if int(sk.lvl) >= Game.MAX_SKILL or not was.has(k):
				continue
			var gained := _xp_gained(sk, was[k])
			if gained > 0:
				t = minf(t, (Game.xp_to_next(int(sk.lvl)) - float(sk.xp)) / (gained / span) / SAFETY)
	var jump := int(floor(minf(float(room), t * SAFETY)))
	jump -= jump % Game.CATCH_UP_STEP
	return jump if jump >= MIN_JUMP else 0


## min(t, seconds until `level` reaches 0 at the rate `delta` per `span`).
static func _until_zero(t: float, level: float, delta: float, span: float) -> float:
	if delta >= 0:
		return t
	if level <= 0:
		return 0.0
	return minf(t, level / (-delta / span))


static func _player_supply(s0: Dictionary, s1: Dictionary, probe: Dictionary, sid: String) -> Array:
	var a: Array = s0.supply.get(sid, s1.supply[sid])
	var b: Array = s1.supply[sid]
	var w: Array = probe.world.get(sid, [0.0, 0.0])
	return [b[0] - a[0] - w[0], b[1] - a[1] - w[1]]


static func _sum(m: Dictionary) -> float:
	var n := 0.0
	for k in m:
		n += JS.num(m[k])
	return n


static func _sum_slabs(m: Dictionary) -> float:
	var n := 0.0
	for cid in m:
		n += _sum(m[cid])
	return n


static func _used(stock: Dictionary, goods: Dictionary) -> float:
	var n := _sum(stock)
	for g in goods:
		n += Game.good_space(g) * JS.num(goods[g])
	return n


static func _wh_used(goods: Dictionary) -> float:
	var n := 0.0
	for g in goods:
		n += Game.good_space(g) * JS.num(goods[g])
	return n


# ---------- Jumping ----------

static func apply(state: Dictionary, sets: Dictionary, s0: Dictionary, s1: Dictionary, probe: Dictionary, span: float, jump: int, now: int) -> void:
	var f := jump / span
	var money0: float = state.money
	state.money = maxf(minf(s1.money, 0.0), s1.money + (s1.money - s0.money) * f)
	for k in state.stats:
		if SKIP_STATS.has(k) or not (state.stats[k] is float or state.stats[k] is int):
			continue
		var d := (JS.num(state.stats[k]) - JS.num(s0.stats.get(k))) * f
		state.stats[k] = JS.num(state.stats[k]) + (d if FLOAT_STATS.has(k) else roundf(d))
	_scale_flat(state.stock, s0.stock, f, false)
	_scale_flat(state.goods, s0.goods, f, true)
	_scale_flat(state.properties.goods, s0.wh, f, true)
	# Binder: a card that was owned stays owned (at least one copy).
	for sid in state.binder:
		var cards: Dictionary = state.binder[sid]
		var was: Dictionary = s0.binder.get(sid, {})
		for cid in cards.keys():
			var c1 := JS.num(cards[cid])
			var d := roundf((c1 - JS.num(was.get(cid))) * f)
			if d:
				cards[cid] = maxf(minf(c1, 1.0), c1 + d)
	state["_binderVer"] = int(state.get("_binderVer", 0)) + 1
	for sid in state.slabs.keys():
		var was: Dictionary = s0.slabs.get(sid, {})
		for cid in state.slabs[sid].keys():
			var m: Dictionary = state.slabs[sid][cid]
			var w: Dictionary = was.get(cid, {})
			for g in m.keys():
				var c1 := JS.num(m[g])
				var d := roundf((c1 - JS.num(w.get(g))) * f)
				if d:
					var v := int(maxf(0.0, c1 + d))
					if v > 0:
						m[g] = v
					else:
						m.erase(g)
			if m.is_empty():
				state.slabs[sid].erase(cid)
		if state.slabs[sid].is_empty():
			state.slabs.erase(sid)
	state["_slabVer"] = int(state.get("_slabVer", 0)) + 1
	for sid in state.market:
		if not s1.supply.has(sid):
			continue
		var d := _player_supply(s0, s1, probe, sid)
		var m: Dictionary = state.market[sid]
		m.left = maxf(0.0, float(m.left) + roundf(d[0] * f))
		m.held = maxf(0.0, float(m.held) + roundf(d[1] * f))
	_scale_xp(state, s0, f)
	if state.campaign != null:
		state.campaign.left = maxf(0.001, JS.num(state.campaign.left) - jump)
	for emp in state.staff:
		if emp.training != null:
			emp.training.left = maxf(0.001, JS.num(emp.training.left) - jump)
	if not Game.is_open(state):
		state.closedMs = int(JS.num(state.get("closedMs"))) + jump * 1000
	_book_jump(state, probe, f, now, jump)
	LogicLog.i("offline", "estimated %s from the last %s: cash %+.2f, earned %s, sold %d, opened %d" % [Fmt.duration(jump), Fmt.duration(int(span)),
		state.money - money0, LogicLog.money(JS.num(state.stats.earned) - JS.num(s1.stats.earned)),
		int(JS.num(state.stats.cardsSold) - JS.num(s1.stats.cardsSold)), int(JS.num(state.stats.boostersOpened) - JS.num(s1.stats.boostersOpened))], "estimate")


static func _scale_flat(now_d: Dictionary, was: Dictionary, f: float, erase_zero: bool) -> void:
	for k in now_d.keys():
		var c1 := JS.num(now_d[k])
		var d := roundf((c1 - JS.num(was.get(k))) * f)
		if d:
			var v := maxf(0.0, c1 + d)
			if v <= 0 and erase_zero:
				now_d.erase(k)
			else:
				now_d[k] = v


## XP gained per skill in the sample, times f, with the level-ups it brings.
static func _scale_xp(state: Dictionary, s0: Dictionary, f: float) -> void:
	for emp in state.staff:
		var was = s0.xp.get(emp.id)
		if was == null:
			continue
		for k in emp.skills:
			var sk: Dictionary = emp.skills[k]
			if int(sk.lvl) >= Game.MAX_SKILL or not was.has(k):
				continue
			var g := roundf(_xp_gained(sk, was[k]) * f)
			while g > 0 and int(sk.lvl) < Game.MAX_SKILL:
				var need := Game.xp_to_next(int(sk.lvl)) - float(sk.xp)
				if g < need:
					sk.xp = float(sk.xp) + g
					break
				g -= need
				Game._level_up(state, emp, k, "practice")


## XP an employee gained in one skill since [level, xp] `was`.
static func _xp_gained(sk: Dictionary, was: Array) -> float:
	var gained := float(sk.xp) - float(was[1])
	for l in range(int(was[0]), int(sk.lvl)):
		gained += Game.xp_to_next(l)
	return gained


## The sample's money in and out by category, spread over the jump's days.
static func _book_jump(state: Dictionary, probe: Dictionary, f: float, now: int, jump: int) -> void:
	var d0 := Game.day_at(state, now)
	var d1 := Game.day_at(state, now + jump * 1000)
	var days := d1 - d0 + 1
	var L: Array = state.ledger
	for day in range(d0, d1 + 1):
		var e = L.back() if L.size() else null
		if e == null or int(e.day) != day:
			e = {"day": day, "in": {}, "out": {}}
			L.append(e)
		for side in ["in", "out"]:
			for cat in probe[side]:
				e[side][cat] = JS.num(e[side].get(cat)) + probe[side][cat] * f / days
	if L.size() > Game.LEDGER_DAYS:
		state.ledger = L.slice(L.size() - Game.LEDGER_DAYS)
