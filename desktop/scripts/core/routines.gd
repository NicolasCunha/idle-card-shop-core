class_name Routines
## Staff routines (docs/sdd/staff-routines.md): player-built step lists that
## employees run top to bottom, in a loop. Desktop only (save v7).
##
## A routine is {id, name, steps}. A step is a dictionary:
##   do:   "buy" | "open" | "price" | "bulk" (actions) or "if" | "else" | "end"
##   set:  collection picker: a collection id or one of PICKERS
##   rep:  1, 5 or 0 (0 = all: repeat while it works, at most REP_ALL in a row)
##   keep: copies to keep (price, bulk); null = shop rule
##   cond: condition key (if)
##   val:  number: money for "money", value cap for bulk (null = shop rule)
## If / Else / End nest. Jumps only go forward, so one pass over the list always
## ends; a pass with no action means the employee waits until the next tick.
## The place in the routine is runtime (`_pc`, `_cur`, `_rep`, `_acted`, `_why`).

const ACTIONS := ["buy", "open", "price", "bulk", "grade", "slabopen", "slabreg", "slabsell", "slabbulk"]
const KINDS := ["buy", "open", "price", "bulk", "grade", "slabopen", "slabreg", "slabsell", "slabbulk", "if", "else", "end"]
## Grading steps (3.3.0, docs/sdd/grading.md): Grade sends one binder card,
## Open box (3.7.0) opens one box that is back, its slabs to the slab case,
## Registry puts one slab in the registry, Sell slab lists one in the slab case.
## Sell slab as bulk (3.8.0) sells one to the bulk buyer at BULK_RATE.
const GRADE_ACTIONS := ["grade", "slabopen", "slabreg", "slabsell", "slabbulk"]
## Actions whose collection may be Any.
const ANY_OK := ["buy", "price", "bulk", "grade", "slabopen", "slabreg", "slabsell", "slabbulk"]
const PICKERS := ["@same", "@least", "@next", "@reg", "@newest", "@any"]
const CONDS := ["incomplete", "complete", "packs", "nopacks", "room", "money", "slabs", "gradeRoom", "caseRoom"]
const SET_CONDS := ["incomplete", "complete", "packs", "nopacks"]
const REPEATS := [1, 5, 0]
const REP_ALL := 50
## Grade step: copies of one card out for grading at once (3.8.0).
const MAX_OUT := [1, 2, 3, 5, 10]
## Conveyor (3.8.0, Nicolas 2026-12-04): each step works on what the step
## before it made, carried by the employee in runtime `_hand` {k, items}:
## packs (set ids), cards ([set, card]) or slabs ([set, card, grade]).
## MAKES: the hand a step hands on. TAKES: the hand a step works on; with no
## hand of that kind (first step of the pass, or another kind) it works on
## storage or the binder as before. What a step leaves goes on to the next.
const MAKES := {"buy": "packs", "open": "cards", "slabopen": "slabs"}
const TAKES := {"open": "packs", "price": "cards", "bulk": "cards", "grade": "cards", "slabreg": "slabs", "slabsell": "slabs", "slabbulk": "slabs"}
const HAND_MAX := 500
## Offline naps of an employee whose pass did nothing (3.9.2), in seconds.
const NAP_MIN := 5.0
const NAP_MAX := 30.0
static var naps := true # tests compare against a run without naps
const NAME_MAX := 16
const SKILL_OF := {"buy": "buy", "open": "open", "price": "price", "bulk": "price", "grade": "price", "slabopen": "open", "slabreg": "price", "slabsell": "price", "slabbulk": "price"}


# ---------- Editing ----------

static func new_step(kind: String) -> Dictionary:
	match kind:
		"if":
			return {"do": "if", "cond": "incomplete", "set": "@same", "val": 0}
		"else", "end":
			return {"do": kind}
		"price", "bulk":
			return {"do": kind, "set": "@same", "rep": 0, "keep": null, "val": null}
		"grade":
			# val: least raw value; op/gv: test on the card's registry grade;
			# max: copies of one card out for grading at once (3.8.0)
			return {"do": kind, "set": "@any", "rep": 1, "keep": null, "val": 8.0, "svc": "economy", "op": "lt", "gv": 10, "max": 2}
		"slabopen":
			return {"do": kind, "set": "@any", "rep": 0}
		"slabreg":
			return {"do": kind, "set": "@any", "rep": 0, "op": "ge", "gv": 9}
		"slabsell", "slabbulk":
			return {"do": kind, "set": "@any", "rep": 0, "op": "any", "gv": 0}
	return {"do": kind, "set": "@same", "rep": 1}


static func create(state: Dictionary, name: String = "") -> Dictionary:
	var r := {
		"id": state.nextId,
		"name": name if name != "" else "Routine %d" % (state.routines.size() + 1),
		"steps": [
			{"do": "buy", "set": "@least", "rep": 1},
			{"do": "open", "set": "@same", "rep": 1},
			{"do": "price", "set": "@same", "rep": 0, "keep": 1, "val": null},
		],
	}
	state.nextId += 1
	state.routines.append(r)
	return r


static func find(state: Dictionary, id):
	if id == null:
		return null
	for r in state.get("routines", []):
		if JS.num(r.id) == JS.num(id):
			return r
	return null


static func rename(r: Dictionary, name: String) -> void:
	var t := name.strip_edges().left(NAME_MAX)
	if t != "":
		r.name = t


static func remove(state: Dictionary, r: Dictionary) -> void:
	state.routines.erase(r)
	for e in state.staff:
		if e.get("routine") != null and JS.num(e.routine) == JS.num(r.id):
			assign(e, null)


static func assign(emp: Dictionary, r) -> void:
	emp["routine"] = r.id if r is Dictionary else null
	emp.progress = 0
	_reset(emp)
	LogicLog.i("routine", "%s now on %s" % [emp.get("name", "?"), "routine %s \"%s\"" % [r.id, r.name] if r is Dictionary else "jobs"])


static func staff_on(state: Dictionary, r: Dictionary) -> Array:
	return state.staff.filter(func(e): return e.get("routine") != null and JS.num(e.routine) == JS.num(r.id))


## Inserts a step (an If comes with its End) at `at` (-1 = the end).
static func add_step(state: Dictionary, r: Dictionary, kind: String, at: int = -1) -> void:
	if not KINDS.has(kind):
		return
	var i: int = r.steps.size() if at < 0 or at > r.steps.size() else at
	r.steps.insert(i, new_step(kind))
	if kind == "if":
		r.steps.insert(i + 1, new_step("end"))
	changed(state, r)


static func remove_step(state: Dictionary, r: Dictionary, i: int) -> void:
	if i >= 0 and i < r.steps.size():
		r.steps.remove_at(i)
		changed(state, r)


static func move_step(state: Dictionary, r: Dictionary, i: int, d: int) -> void:
	var j := i + d
	if i < 0 or j < 0 or i >= r.steps.size() or j >= r.steps.size():
		return
	var t = r.steps[i]
	r.steps[i] = r.steps[j]
	r.steps[j] = t
	changed(state, r)


## Sets one field of a step; changing an action keeps what still applies.
static func set_field(state: Dictionary, r: Dictionary, i: int, key: String, value) -> void:
	if i < 0 or i >= r.steps.size():
		return
	var st: Dictionary = r.steps[i]
	if key == "do":
		if not ACTIONS.has(value) or not ACTIONS.has(st.do):
			return
		var n := new_step(value)
		n.set = st.get("set", "@same")
		if n.set == "@any" and not ANY_OK.has(value):
			n.set = "@same"
		r.steps[i] = n
	else:
		st[key] = value
		# 3.8.1: a test picked from "any" kept gv 0 while the menu showed 10,
		# so "< 10" really was "< 0" and nothing passed.
		if key == "op" and st.has("gv"):
			st.gv = _fix_gv(st.op, st.gv)
	changed(state, r)


## A grade to test against for a comparison: 1-10; 0 or less becomes 10 (what
## the grade menu shows first).
static func _fix_gv(op, gv) -> int:
	var g := int(JS.num(gv))
	if op in ["lt", "le", "eq", "ge", "gt"] and g < 1:
		return 10
	return clampi(g, 0, 10)


## Every edit resets the employees on this routine to its top.
static func changed(state: Dictionary, r: Dictionary) -> void:
	r.erase("_j")
	for e in staff_on(state, r):
		_reset(e)
	if LogicLog.on(LogicLog.INFO):
		LogicLog.i("routine", "routine %s \"%s\" edited, its staff start from the top: %s" % [r.id, r.name, describe(r)])


static func _reset(emp: Dictionary) -> void:
	for k in ["_pc", "_cur", "_rep", "_acted", "_why", "_cap", "_sid", "_lskip", "_lwait", "_hand", "_out", "_nap", "_napLeft"]:
		emp.erase(k)


# ---------- Structure ----------

## Indent level of each step (for the editor) and the forward jumps:
## if -> index after its Else (or its End), else -> index after its End.
static func jumps(r: Dictionary) -> Dictionary:
	if r.has("_j"):
		return r._j
	var n: int = r.steps.size()
	var jump := []
	var depth := []
	jump.resize(n)
	depth.resize(n)
	var open := [] # [if index, else index or -1]
	for i in n:
		var k: String = r.steps[i].do
		jump[i] = -1
		match k:
			"if":
				depth[i] = open.size()
				open.append([i, -1])
			"else":
				if open.is_empty() or open.back()[1] >= 0:
					depth[i] = open.size()
					continue # stray: ignored
				depth[i] = open.size() - 1
				open.back()[1] = i
				jump[open.back()[0]] = i + 1
			"end":
				if open.is_empty():
					depth[i] = 0
					continue # stray: ignored
				var o: Array = open.pop_back()
				depth[i] = open.size()
				if o[1] >= 0:
					jump[o[1]] = i + 1
				else:
					jump[o[0]] = i + 1
			_:
				depth[i] = open.size()
	for o in open: # no End: the block runs to the end of the list
		if o[1] >= 0:
			jump[o[1]] = n
		else:
			jump[o[0]] = n
	var out := {"jump": jump, "depth": depth}
	r["_j"] = out
	return out


# ---------- Pickers and conditions ----------

## Released collections in release order, cached for the market day.
static func _released(state: Dictionary, sets: Dictionary) -> Array:
	var c = state.get("_relCache")
	if c == null or c.day != state.day or c.n != sets.size() or c.first != state.get("firstDay"):
		c = {"day": state.day, "n": sets.size(), "first": state.get("firstDay"), "list": Game.released_sets(state, sets)}
		state["_relCache"] = c
	return c.list


static func owned_frac(state: Dictionary, cset: Dictionary) -> float:
	var total: int = cset.cards.size()
	if not total:
		return 1.0
	var b = state.binder.get(cset.id)
	return (float(b.size()) / total) if b is Dictionary else 0.0


static func complete(state: Dictionary, cset: Dictionary) -> bool:
	return owned_frac(state, cset) >= 1.0 - 1e-9


## Collection id for a picker, or null (none fits, or Any / Same with nothing before).
static func pick(state: Dictionary, sets: Dictionary, emp: Dictionary, picker):
	match picker:
		"@same":
			var c = emp.get("_cur")
			return c if c is String and sets.has(c) else null
		"@any":
			return null
		"@least":
			var best = null
			var bf := 2.0
			for s in _released(state, sets):
				var f := owned_frac(state, s)
				if f < 1.0 - 1e-9 and f < bf:
					bf = f
					best = s.id
			return best
		"@next":
			for s in _released(state, sets):
				if not complete(state, s):
					return s.id
			return null
		"@reg":
			# 3.9.0 (Nicolas 2026-12-04): the first released collection whose
			# registry is not all grade 10 yet.
			# Cached until the registry or the released sets change (3.9.2).
			var rel := _released(state, sets)
			var key := "%s|%d" % [state.get("_regVer", 0), rel.size()]
			var c = state.get("_regPick")
			if c is Dictionary and c.key == key:
				return c.id
			var found = null
			for s in rel:
				var sc := Grading.registry_score(state, s)
				if sc.points < sc.max:
					found = s.id
					break
			state["_regPick"] = {"key": key, "id": found}
			return found
		"@newest":
			var rel := _released(state, sets)
			return rel.back().id if rel.size() else null
	return picker if picker is String and sets.has(picker) else null


static func check(state: Dictionary, sets: Dictionary, emp: Dictionary, st: Dictionary) -> bool:
	var cond: String = str(st.get("cond", ""))
	if SET_CONDS.has(cond):
		var sid = pick(state, sets, emp, st.get("set", "@same"))
		if sid == null and st.get("set", "@same") == "@same":
			sid = state.rules.buySet
		if sid == null or not sets.has(sid):
			return cond == "complete" and st.get("set") in ["@least", "@next", "@reg"]
		emp["_cur"] = sid
		match cond:
			"incomplete": return not complete(state, sets[sid])
			"complete": return complete(state, sets[sid])
			"packs": return JS.num(state.stock.get(sid)) >= 1
			"nopacks": return JS.num(state.stock.get(sid)) < 1
	match cond:
		"room": return Game.free_slots(state) > 0
		"money": return state.money > JS.num(st.get("val"))
		"slabs": return not state.slabs.is_empty()
		"gradeRoom": return Grading.slots_free(state) > 0
		"caseRoom": return Grading.case_free(state) > 0
	return false


# ---------- Running ----------

## One action. Returns true if it happened; otherwise emp.status says why.
static func run_step(state: Dictionary, sets: Dictionary, emp: Dictionary, st: Dictionary) -> bool:
	var picker = st.get("set", "@same")
	var sid = pick(state, sets, emp, picker)
	emp["_sid"] = sid # for the logic log
	if sid == null and (picker == "@least" or picker == "@next" or picker == "@reg"):
		emp.status = "all complete"
		return false
	if st.do == "buy" and picker == "@any":
		# Any (3.8.0): the cheapest booster the distributor has today.
		sid = cheapest_booster(state, sets)
		if sid == null:
			emp.status = "sold out"
			return false
	if sid != null:
		emp["_cur"] = sid
	if MAKES.has(st.do) and int(emp.get("_rep", 0)) == 0:
		emp["_out"] = {"k": MAKES[st.do], "items": []}
	var hand = _hand_of(emp, TAKES.get(st.do, ""))
	match st.do:
		"buy":
			# All (rep 0) fills storage, past the shop's stock target (3.2.5).
			if Game._do_task(state, sets, emp, [st.do, sid], int(JS.num(st.get("rep", 1))) == 0):
				_put_out(emp, sid if sid != null else state.rules.buySet)
				return true
			return false
		"open":
			if hand != null:
				# Opens the packs the step before bought.
				while hand.size():
					var ps = hand.pop_front()
					if not sets.has(ps):
						continue
					if JS.num(state.stock.get(ps)) < 1 and Game.take_from_warehouse(state, "b:" + ps, 1) == 1:
						state.stock[ps] = JS.num(state.stock.get(ps)) + 1
					if Game.open_booster(state, sets, sets[ps]) != null:
						_out_pack(state, emp)
						return true
				emp.status = "nothing passed"
				return false
			if Game._do_task(state, sets, emp, [st.do, sid]):
				_out_pack(state, emp)
				return true
			# 3.5.1 (Nicolas, 2026-12-02): with a full shop, Buy sends packs to
			# the warehouses; Open takes them from there when the shop has none.
			if sid != null and sets.has(sid) and Game.take_from_warehouse(state, "b:" + sid, 1) == 1:
				state.stock[sid] = JS.num(state.stock.get(sid)) + 1
				if Game.open_booster(state, sets, sets[sid]) != null:
					_out_pack(state, emp)
					return true
			return false
		"price":
			if hand != null:
				return _price_hand(state, sets, emp, hand, _keep(state, st))
			var r := Game._staff_price_one(state, sets, sid, _keep(state, st))
			if r == "full":
				emp.status = "showcase full"
				return false
			if r == "none":
				emp.status = "nothing to price"
				return false
			return true
		"bulk":
			if hand != null:
				var cap: float = JS.num(state.rules.bulkBelow) if st.get("val") == null else JS.num(st.get("val"))
				var keep := _keep(state, st)
				for i in hand.size():
					var cset = sets.get(hand[i][0])
					var card = cset.by_id.get(hand[i][1]) if cset != null else null
					if card == null or Game.copies(state, cset, card) <= keep:
						continue
					var mv := Game.market_value(state, cset, card)
					if cap > 0 and mv >= cap:
						continue
					hand.remove_at(i)
					Game._take_from_binder(state, cset, card, 1)
					Game._earn(state, mv * Game.BULK_RATE, "bulk")
					state.stats.bulkSold += 1
					return true
				emp.status = "nothing to sell"
				return false
			if bulk_one(state, sets, sid, _keep(state, st), st.get("val")):
				return true
			emp.status = "nothing to sell"
			return false
		"grade":
			var svc: String = st.get("svc", "economy")
			if Grading.slots_free(state) <= 0:
				emp.status = "grading full"
				return false
			if state.money - Grading.fee(svc, state) < JS.num(state.rules.cashReserve):
				emp.status = "cash reserve"
				return false
			var mx := int(JS.num(st.get("max", 2)))
			var c = null
			if hand != null:
				c = Grading.pick_from(state, sets, hand, _keep(state, st), JS.num(st.get("val")), str(st.get("op", "any")), JS.num(st.get("gv")), mx)
			else:
				c = Grading.pick_card(state, sets, sid, _keep(state, st), JS.num(st.get("val")), str(st.get("op", "any")), JS.num(st.get("gv")), mx)
			if c == null:
				emp.status = "nothing to grade"
				return false
			return Grading.send_one(state, c[0], c[1], svc)
		"slabopen":
			var box = Grading.next_unopened(state)
			if box == null:
				emp.status = "no boxes"
				return false
			Grading.open_box(state, sets, box)
			for it in box.items:
				_put_out(emp, [it[0], it[1], int(it[2])])
			return true
		"slabreg":
			var p = null
			if hand != null:
				p = Grading.pick_slab_from(state, sets, hand, str(st.get("op", "any")), JS.num(st.get("gv")), true)
			else:
				p = Grading.pick_slab(state, sets, sid, str(st.get("op", "any")), JS.num(st.get("gv")), true)
			if p == null:
				emp.status = "no slabs"
				return false
			if p[3] and not Grading.recall_one(state, p[0].id, p[1].id, p[2]):
				return false
			return Grading.register(state, sets, p[0].id, p[1].id, p[2])
		"slabsell":
			if Grading.case_free(state) <= 0:
				emp.status = "case full"
				return false
			var p = null
			if hand != null:
				p = Grading.pick_slab_from(state, sets, hand, str(st.get("op", "any")), JS.num(st.get("gv")), false)
			else:
				p = Grading.pick_slab(state, sets, sid, str(st.get("op", "any")), JS.num(st.get("gv")), false)
			if p == null:
				emp.status = "no slabs"
				return false
			var tag := Game.tag_price(Grading.slab_value(state, p[0], p[1], p[2]), JS.num(state.rules.get("priceLevel")))
			return Grading.list_slab(state, sets, p[0].id, p[1].id, p[2], 1, tag) > 0
		"slabbulk":
			var p = null
			if hand != null:
				p = Grading.pick_slab_from(state, sets, hand, str(st.get("op", "any")), JS.num(st.get("gv")), false)
			else:
				p = Grading.pick_slab(state, sets, sid, str(st.get("op", "any")), JS.num(st.get("gv")), false)
			if p == null:
				emp.status = "no slabs"
				return false
			return Grading.bulk_slab(state, p[0], p[1], p[2])
	return false


## Released collection with the cheapest booster today, or null (all sold out).
static func cheapest_booster(state: Dictionary, sets: Dictionary):
	var best = null
	var bp := INF
	for cs in _released(state, sets):
		if not Game.set_unlocked(state, cs) or Game.sold_out(state, cs):
			continue
		var p := Game.booster_price(state, cs)
		if p < bp:
			bp = p
			best = cs.id
	return best


# ---------- Conveyor (3.8.0) ----------

## The items of the employee's hand when it is of `kind`, else null.
static func _hand_of(emp: Dictionary, kind: String):
	var h = emp.get("_hand")
	if kind == "" or not h is Dictionary or h.k != kind:
		return null
	return h.items


static func _put_out(emp: Dictionary, item) -> void:
	var o = emp.get("_out")
	if o is Dictionary and o.items.size() < HAND_MAX:
		o.items.append(item)


## The cards the booster just opened added (the binder journal's last entry).
static func _out_pack(state: Dictionary, emp: Dictionary) -> void:
	var j = state.get("_bj")
	if j == null or j.adds.is_empty():
		return
	var e: Array = j.adds.back()
	for cid in e[1]:
		_put_out(emp, [e[0], cid])


## A step is over: what it made becomes the hand for the next one.
static func _end_step(emp: Dictionary) -> void:
	if emp.has("_out"):
		emp["_hand"] = emp._out
		emp.erase("_out")


## Price on the hand: lists the first card with copies above keep (cards under
## the shop's bulk rule go to the bulk buyer, like the Price job).
static func _price_hand(state: Dictionary, sets: Dictionary, emp: Dictionary, hand: Array, keep: float) -> bool:
	for i in hand.size():
		var cset = sets.get(hand[i][0])
		var card = cset.by_id.get(hand[i][1]) if cset != null else null
		if card == null or Game.copies(state, cset, card) <= keep:
			continue
		var mv := Game.market_value(state, cset, card)
		if mv < JS.num(state.rules.bulkBelow):
			hand.remove_at(i)
			Game._take_from_binder(state, cset, card, 1)
			Game._earn(state, mv * Game.BULK_RATE, "bulk")
			state.stats.bulkSold += 1
			return true
		if not Game.free_slots(state):
			emp.status = "showcase full"
			return false
		hand.remove_at(i)
		Game.list_card(state, cset, card, 1, Game.tag_price(mv, JS.num(state.rules.get("priceLevel"))))
		return true
	emp.status = "nothing to price"
	return false


static func _keep(state: Dictionary, st: Dictionary) -> float:
	var k = st.get("keep")
	return maxf(0.0, floorf(JS.num(k) if k != null else JS.num(state.rules.keepCopies)))


## Sells one spare card worth less than `below` (null = shop rule, 0 = any) to
## the bulk buyer. The spare list is cached until the binder or the day changes.
static func bulk_one(state: Dictionary, sets: Dictionary, only_set, keep: float, below) -> bool:
	var cap: float = JS.num(state.rules.bulkBelow) if below == null else JS.num(below)
	if not state.has("_bulkQ"):
		state["_bulkQ"] = {}
	var key := "%s|%s|%s" % [only_set if only_set != null else "*", keep, cap]
	var ver: int = state.get("_binderVer", 0)
	var q = state._bulkQ.get(key)
	for pass_i in 2:
		# 3.9.2: the list is rebuilt when the day changes or when it runs out
		# and the binder changed since, not after every booster opened (that
		# rebuilt it every tick). Copies are checked live as it goes.
		if q == null or q.day != state.day or (q.i >= q.list.size() and q.ver != ver):
			var tq := Time.get_ticks_usec()
			var list := Game.spares(state, sets, keep, only_set)
			if Game.prof != null:
				Game._prof("bulk: spares rebuild", Time.get_ticks_usec() - tq)
			if cap > 0:
				list = list.filter(func(sp): return sp.mv < cap)
			list.reverse() # cheapest first
			q = {"day": state.day, "ver": ver, "i": 0, "list": list}
			state._bulkQ[key] = q
		while q.i < q.list.size():
			var sp: Dictionary = q.list[q.i]
			if Game.copies(state, sp.set, sp.card) <= keep:
				q.i += 1
				continue
			Game._take_from_binder(state, sp.set, sp.card, 1)
			Game._earn(state, sp.mv * Game.BULK_RATE, "bulk")
			state.stats.bulkSold += 1
			return true
		if q.ver == ver:
			break
	return false


## Runs `emp` on routine `r` for dt seconds (called from Game._tick_employee).
static func tick(state: Dictionary, sets: Dictionary, emp: Dictionary, r: Dictionary, dt: float) -> void:
	if Game.native != null:
		# 3.10.0: the same tick in C++ (native/src/routines.cpp).
		Game.native.routine_tick(state, sets, emp, r, dt, _nflags(), Game.rng)
		return
	var steps: Array = r.steps
	if not steps.any(func(st): return ACTIONS.has(st.do)):
		emp.status = "no steps"
		emp.progress = 0
		LogicLog.once(LogicLog.INFO, "routine", "wait %s" % emp.id, "no steps", "%s: routine has no action steps" % _who(emp, r))
		return
	# 3.9.2 (Nicolas 2026-12-05): offline, an employee whose whole pass did
	# nothing naps before trying again: 5 s, then 10, 20, then 30 (NAP_MAX),
	# instead of rerunning every failing step every tick.
	# The nap counts as work time, so a waking employee catches up on what
	# piled up meanwhile.
	if Game.pause_releases and float(emp.get("_napLeft", 0.0)) > 0.0:
		emp._napLeft -= dt
		emp.progress += dt
		return
	var j := jumps(r)
	emp.progress += dt
	var guard := 0
	while guard < 4000:
		guard += 1
		var pc: int = clampi(int(emp.get("_pc", 0)), 0, steps.size())
		# Walk control rows (and wrap) up to the next action.
		var walked := 0
		while walked <= 2 * steps.size() + 2:
			walked += 1
			if pc >= steps.size():
				if not emp.get("_acted", false):
					emp["_pc"] = 0
					emp.erase("_hand")
					emp.erase("_out")
					emp.status = emp.get("_why", "waiting")
					emp.erase("_why")
					emp.progress = minf(emp.progress, float(emp.get("_cap", emp.progress)))
					if Game.pause_releases and naps:
						var nap := clampf(float(emp.get("_nap", 0.0)) * 2.0, NAP_MIN, NAP_MAX)
						emp["_nap"] = nap
						emp["_napLeft"] = nap
					if LogicLog.on(LogicLog.INFO) and emp.get("_lwait") != emp.status:
						emp["_lwait"] = emp.status
						LogicLog.i("routine", "%s: pass with no action, waits (%s); tries again next tick" % [_who(emp, r), emp.status], "wait")
					return
				pc = 0
				emp["_acted"] = false
				emp.erase("_why")
				emp.erase("_hand") # a new pass starts empty-handed
				emp.erase("_out")
				if LogicLog.on(LogicLog.DEBUG):
					LogicLog.d("routine", "%s: end of pass, back to the top" % _who(emp, r), "%s top" % emp.id)
				continue
			var st: Dictionary = steps[pc]
			match st.do:
				"if":
					var yes := check(state, sets, emp, st)
					if LogicLog.on(LogicLog.DEBUG):
						LogicLog.d("routine", "%s #%d If %s: %s" % [_who(emp, r), pc + 1, _cond_text(state, sets, emp, st), "yes" if yes else "no, jump to #%d" % ((j.jump[pc] if j.jump[pc] >= 0 else pc + 1) + 1)],
							"%s #%d if" % [emp.id, pc + 1])
					pc = pc + 1 if yes else (j.jump[pc] if j.jump[pc] >= 0 else pc + 1)
				"else":
					pc = j.jump[pc] if j.jump[pc] >= 0 else pc + 1
				"end":
					pc += 1
				_:
					break
		emp["_pc"] = pc
		if pc >= steps.size() or not ACTIONS.has(steps[pc].do):
			emp["_pc"] = 0
			emp.status = "waiting"
			return
		var step: Dictionary = steps[pc]
		var skill: String = SKILL_OF[step.do]
		var dur := Game.skill_duration(skill, int(emp.skills[skill].lvl))
		emp["_cap"] = maxf(float(emp.get("_cap", 0.0)), dur)
		if emp.progress < dur:
			emp.status = "working"
			return
		var rep := int(emp.get("_rep", 0))
		var m0: float = state.money
		var tp := Time.get_ticks_usec()
		var did := run_step(state, sets, emp, step)
		if Game.prof != null:
			Game._prof("step:%s %s" % [step.do, "ok" if did else "skip"], Time.get_ticks_usec() - tp)
		if did:
			emp.erase("_nap")
			emp.progress -= dur
			Game._gain_xp(state, emp, skill)
			emp["_acted"] = true
			rep += 1
			var want := int(JS.num(step.get("rep", 1)))
			var next := (want > 0 and rep >= want) or rep >= REP_ALL
			if LogicLog.on(LogicLog.INFO):
				_log_step(state, sets, emp, r, pc, step, true, m0,
					"%d/%s%s" % [rep, str(want) if want > 0 else "all", ", next step" if next else ""])
			# 3.10.0: Bulk from the binder (no hand) repeats here while time and
			# the repeat allow and the skill level holds, instead of walking the
			# whole loop per card. Same sales in the same order; a failed sale
			# is left for the loop, which runs the step again and stops there.
			if not next and step.do == "bulk" and _hand_of(emp, "cards") == null:
				var lvl := int(emp.skills[skill].lvl)
				var keep := _keep(state, step)
				var sid = emp.get("_sid")
				var lim := mini(want, REP_ALL) if want > 0 else REP_ALL
				while emp.progress >= dur and rep < lim and int(emp.skills[skill].lvl) == lvl:
					if not bulk_one(state, sets, sid, keep, step.get("val")):
						break
					emp.progress -= dur
					Game._gain_xp(state, emp, skill)
					rep += 1
				next = rep >= lim
			if next:
				emp["_pc"] = pc + 1
				rep = 0
				_end_step(emp)
			emp["_rep"] = rep
			emp.status = "working"
		else:
			if LogicLog.on(LogicLog.INFO):
				_log_step(state, sets, emp, r, pc, step, false, m0, "after %d done" % rep if rep else "")
			if not emp.has("_why"):
				emp["_why"] = emp.status
			emp["_pc"] = pc + 1
			emp["_rep"] = 0
			_end_step(emp)


static var _native_ready := false


## Flags for the native tick (native/src/routines.h); sets it up the first time.
static func _nflags() -> int:
	if not _native_ready:
		_native_setup()
	return (1 if Game.pause_releases else 0) | (2 if naps else 0) | (4 if LogicLog.on(LogicLog.INFO) else 0) \
		| (8 if LogicLog.on(LogicLog.DEBUG) else 0) | (16 if Game.prof != null else 0) | (32 if LogicLog.on(LogicLog.WARN) else 0)


## Hands the native tick the scripts it calls back and the rules' constants.
static func _native_setup() -> void:
	Game.native.routine_setup({"game": Game, "routines": Routines, "grading": Grading, "supply": Supply,
		"SPEED_PER_LEVEL": Game.SPEED_PER_LEVEL, "MAX_SKILL": Game.MAX_SKILL, "BULK_RATE": Game.BULK_RATE,
		"BOX_SPACE": Game.BOX_SPACE, "WAREHOUSE_SPACE": float(Game.WAREHOUSE.space), "REP_ALL": REP_ALL,
		"NAP_MIN": NAP_MIN, "NAP_MAX": NAP_MAX, "HAND_MAX": HAND_MAX, "FEE_CUT": Grading.FEE_CUT,
		"DISTRIBUTOR_EXPONENT": Supply.DISTRIBUTOR_EXPONENT, "MIN_LEFT_FRAC": Supply.MIN_LEFT_FRAC,
		"RELEASE_EVERY_DAYS": float(Supply.RELEASE_EVERY_DAYS), "SKILLS": Game.SKILLS, "SERVICES": Grading.SERVICES,
		"SLOTS_AT": Grading.SLOTS_AT, "SKILL_OF": SKILL_OF, "MAKES": MAKES, "TAKES": TAKES, "ACTIONS": ACTIONS,
		"BOX_MAX": Grading.BOX_MAX, "BASE_SHOWCASE": Game.BASE_SHOWCASE, "TIME_CUT": Grading.TIME_CUT, "DAY_MS": Market.DAY_MS, "GRADES": Grading.GRADES,
		"SALARY_PER_LEVEL": Game.SALARY_PER_LEVEL, "TENURE_BONUS": Game.TENURE_BONUS, "TENURE_MAX": Game.TENURE_MAX,
		"DAY_SECONDS": float(Game.DAY_SECONDS), "SKILL_KEYS": Game.SKILL_KEYS})
	_native_ready = true


# ---------- Logic log (docs/sdd/logic-log.md) ----------

## The logic log lines of the native tick (only called while the log is on);
## the same lines as tick() writes.
static func _nlog(what: int, state: Dictionary, sets: Dictionary, emp: Dictionary, r: Dictionary, pc: int, st, a = null, b = null) -> void:
	match what:
		0:
			LogicLog.once(LogicLog.INFO, "routine", "wait %s" % emp.id, "no steps", "%s: routine has no action steps" % _who(emp, r))
		1:
			if emp.get("_lwait") != emp.status:
				emp["_lwait"] = emp.status
				LogicLog.i("routine", "%s: pass with no action, waits (%s); tries again next tick" % [_who(emp, r), emp.status], "wait")
		2:
			LogicLog.d("routine", "%s: end of pass, back to the top" % _who(emp, r), "%s top" % emp.id)
		3:
			var j := jumps(r)
			LogicLog.d("routine", "%s #%d If %s: %s" % [_who(emp, r), pc + 1, _cond_text(state, sets, emp, st), "yes" if a else "no, jump to #%d" % ((j.jump[pc] if j.jump[pc] >= 0 else pc + 1) + 1)],
				"%s #%d if" % [emp.id, pc + 1])
		4:
			var want: int = b[1]
			_log_step(state, sets, emp, r, pc, st, true, a, "%d/%s%s" % [b[0], str(want) if want > 0 else "all", ", next step" if b[2] else ""])
		5:
			_log_step(state, sets, emp, r, pc, st, false, a, "after %d done" % b if b else "")

static func _who(emp: Dictionary, r: Dictionary) -> String:
	return "%s [%s]" % [emp.get("name", "?"), r.get("name", "?")]


## One routine as text: "1 Buy Least complete x1 | 2 Open Same set x1 | ...".
static func describe(r: Dictionary) -> String:
	var parts := []
	var dep: Array = jumps(r).depth
	for i in r.steps.size():
		parts.append("%d %s%s" % [i + 1, "  ".repeat(int(dep[i]) if i < dep.size() else 0), step_text(r.steps[i])])
	return " | ".join(PackedStringArray(parts))


static func step_text(st: Dictionary) -> String:
	var name: String = Strings.STEP_NAMES.get(st.do, st.do)
	match st.do:
		"else", "end":
			return name
		"if":
			var c := str(st.get("cond", ""))
			var t := "If %s" % c
			if SET_CONDS.has(c):
				t += " " + _picker_name(st.get("set"))
			elif c == "money":
				t += " > %s" % LogicLog.money(st.get("val"))
			return t
	var t := "%s %s x%s" % [name, _picker_name(st.get("set")), str(st.get("rep", 1)) if int(JS.num(st.get("rep", 1))) > 0 else "all"]
	if st.has("keep"):
		t += " keep %s" % ("rule" if st.keep == null else str(int(st.keep)))
	if st.do == "bulk":
		t += " below %s" % ("rule" if st.get("val") == null else LogicLog.money(st.val))
	if st.do == "grade":
		t += " %s min %s grade %s %s max %s" % [st.get("svc"), LogicLog.money(st.get("val")), st.get("op"), st.get("gv"), st.get("max", 2)]
	if st.do in ["slabreg", "slabsell", "slabbulk"]:
		t += " grade %s %s" % [st.get("op"), st.get("gv")]
	return t


static func _picker_name(p) -> String:
	return Strings.PICKER_NAMES.get(p, str(p))


## What the picker sees: "Least complete -> fossil (40%; next jungle 52%, base 61%)".
static func picker_text(state: Dictionary, sets: Dictionary, emp: Dictionary, picker, sid) -> String:
	var t := _picker_name(picker)
	if picker == "@same" or picker == "@any" or picker == "@newest" or picker == "@next" or picker == "@reg":
		if picker == "@same" and sid == null:
			return t + " -> none yet"
		return t + (" -> %s" % sid if sid != null else (" -> all sets" if picker == "@any" else " -> none"))
	if picker == "@least":
		var rows := []
		for s in _released(state, sets):
			rows.append([owned_frac(state, s), s.id])
		rows.sort()
		var shown := []
		for row in rows.slice(0, 4):
			shown.append("%s %d%%" % [row[1], int(row[0] * 100.0)])
		return t + " -> %s (%s)" % [sid, ", ".join(PackedStringArray(shown))]
	return t if sid == null else "%s" % sid


## The numbers an action depends on, for the log line.
static func context(state: Dictionary, sets: Dictionary, st: Dictionary, sid) -> String:
	var rules: Dictionary = state.rules
	var cset = sets.get(sid) if sid != null else null
	match st.do:
		"buy":
			var target = "fill" if int(JS.num(st.get("rep", 1))) == 0 else str(rules.stockTarget)
			var t := "cash %s reserve %s | storage %d free, warehouse %d free | target %s" % [LogicLog.money(state.money), LogicLog.money(rules.cashReserve),
				int(Game.storage_free(state)), int(Game.warehouse_free(state)), target]
			if cset != null:
				t += " | %s stock %d, price %s, distributor %d left" % [cset.id, int(JS.num(state.stock.get(cset.id))),
					LogicLog.money(Game.booster_price(state, cset)), int(Game.supply(state, cset).left)]
			elif sid == null:
				t += " | shop rule set %s" % rules.buySet
			return t
		"open":
			if cset == null:
				return "no set picked, shop rule set %s stock %d" % [rules.openSet, int(JS.num(state.stock.get(rules.openSet)))]
			var owned := owned_frac(state, cset)
			return "%s stock %d, warehouse %d, binder %d%%" % [cset.id, int(JS.num(state.stock.get(cset.id))), int(Game.warehouse_owned(state, "b:" + cset.id)), int(owned * 100.0)]
		"price", "bulk":
			return "showcase %d/%d | keep %s | bulk below %s | set %s" % [state.showcase.size(), Game.showcase_capacity(state),
				int(_keep(state, st)), LogicLog.money(rules.bulkBelow if st.do == "price" or st.get("val") == null else st.val), sid if sid != null else "all"]
		"grade":
			var t := "slots %d free | cash %s fee %s reserve %s" % [Grading.slots_free(state), LogicLog.money(state.money),
				LogicLog.money(Grading.fee(str(st.get("svc", "economy")), state)), LogicLog.money(rules.cashReserve)]
			# Why nothing fits: spares past keep, worth the least value, whose
			# registry grade passes the test.
			var sp := Game.spares(state, sets, _keep(state, st), sid)
			var worth := sp.filter(func(x): return x.mv >= JS.num(st.get("val")))
			var op := str(st.get("op", "any"))
			var gv := JS.num(st.get("gv"))
			var fits := worth.filter(func(x): return Grading.op_ok(op, Grading.reg_grade(state, x.set.id, x.card.id), gv))
			return t + " | set %s: %d spares past keep %d, %d worth >= %s, %d with registry grade %s %d" % [sid if sid != null else "all",
				sp.size(), int(_keep(state, st)), worth.size(), LogicLog.money(st.get("val")), fits.size(), op, int(gv)]
		"slabopen", "slabreg", "slabsell", "slabbulk":
			return "slabs %d | case %d/%d | boxes to open %d" % [Grading.total_slabs(state), state.slabCase.size(), Grading.case_capacity(state), Grading.unseen(state).size()]
	return ""


static func _cond_text(state: Dictionary, sets: Dictionary, emp: Dictionary, st: Dictionary) -> String:
	var c := str(st.get("cond", ""))
	if SET_CONDS.has(c):
		var sid = emp.get("_cur")
		var t := "%s %s" % [c, picker_text(state, sets, emp, st.get("set"), sid)]
		if sid != null and sets.has(sid):
			t += " (binder %d%%, stock %d)" % [int(owned_frac(state, sets[sid]) * 100.0), int(JS.num(state.stock.get(sid)))]
		return t
	match c:
		"room": return "showcase room (%d free)" % Game.free_slots(state)
		"money": return "money %s > %s" % [LogicLog.money(state.money), LogicLog.money(st.get("val"))]
		"slabs": return "has slabs (%d)" % Grading.total_slabs(state)
		"gradeRoom": return "grading room (%d free)" % Grading.slots_free(state)
		"caseRoom": return "case room (%d free)" % Grading.case_free(state)
	return c


static func _log_step(state: Dictionary, sets: Dictionary, emp: Dictionary, r: Dictionary, pc: int, st: Dictionary, ok: bool, m0: float, note: String) -> void:
	var sid = emp.get("_sid")
	# Last skip per step (runtime, `_lskip`): an employee waiting retries every
	# tick, and the same skip is written once, then again when it changes.
	if not emp.has("_lskip"):
		emp["_lskip"] = {}
	var memo: Dictionary = emp._lskip
	var last = memo.get(pc)
	if not ok and note == "" and last is Array and last[0] == emp.status and last[1] == sid:
		return
	var key := "%s #%d %s" % [emp.id, pc + 1, "ok" if ok else str(emp.status)]
	var lvl := LogicLog.DEBUG if not ok and note != "" else LogicLog.INFO
	if LogicLog.skip(lvl, "routine", key):
		if ok or note != "":
			memo.erase(pc)
		else:
			memo[pc] = [emp.status, sid]
		if ok:
			emp.erase("_lwait")
		return
	var dm: float = state.money - m0
	var head := "%s #%d %s %s" % [_who(emp, r), pc + 1, Strings.STEP_NAMES.get(st.do, st.do), picker_text(state, sets, emp, st.get("set"), sid)]
	var res := ("ok%s" % (" %s%s" % ["+" if dm >= 0 else "-", LogicLog.money(absf(dm))] if absf(dm) > 1e-9 else "")) if ok else "skip: %s" % emp.status
	var line := "%s: %s%s" % [head, res, " (%s)" % note if note != "" else ""]
	if not ok or LogicLog.on(LogicLog.DEBUG):
		line += " | " + context(state, sets, st, sid)
	if ok:
		LogicLog.write(LogicLog.INFO, "routine", line, key)
		memo.erase(pc)
		emp.erase("_lwait")
	elif note != "":
		# The normal end of a repeat (x5, All): the step ran out of work.
		LogicLog.write(LogicLog.DEBUG, "routine", line, key)
		memo.erase(pc)
	else:
		memo[pc] = [emp.status, sid]
		LogicLog.write(LogicLog.INFO, "routine", line, key)


## Text for an employee's place in its routine: "2 Open".
static func where(emp: Dictionary, r: Dictionary) -> String:
	var pc := int(emp.get("_pc", 0))
	if pc < 0 or pc >= r.steps.size():
		return ""
	return "%d %s" % [pc + 1, Strings.STEP_NAMES.get(r.steps[pc].do, "")]


# ---------- Save ----------

## Cleans saved routines: known kinds, known pickers, sane numbers.
static func sanitize(state: Dictionary, sets: Dictionary) -> void:
	var out := []
	var ids := {}
	for r in state.get("routines", []):
		if not r is Dictionary or not r.get("steps") is Array:
			continue
		var id = r.get("id")
		if not (id is int or id is float) or ids.has(int(id)):
			id = state.nextId
			state.nextId += 1
		ids[int(id)] = true
		var steps := []
		for st in r.steps:
			if not st is Dictionary or not KINDS.has(st.get("do")):
				continue
			var n := new_step(st.do)
			var s = st.get("set")
			if n.has("set") and s is String and (PICKERS.has(s) or sets.has(s)):
				if s != "@any" or ANY_OK.has(st.do):
					n.set = s
			if n.has("rep") and (st.get("rep") is int or st.get("rep") is float) and REPEATS.has(int(st.rep)):
				n.rep = int(st.rep)
			if n.has("keep"):
				n.keep = maxf(0.0, floorf(st.keep)) if st.get("keep") is int or st.get("keep") is float else null
			if n.has("cond") and CONDS.has(st.get("cond")):
				n.cond = st.cond
			if n.has("val"):
				var v = st.get("val")
				if (v is int or v is float) and is_finite(float(v)) and v >= 0:
					n.val = float(v)
			if n.has("svc") and Grading.SERVICES.has(st.get("svc")):
				n.svc = st.svc
			if n.has("op") and Grading.OPS.has(st.get("op")):
				n.op = st.op
			if n.has("gv") and (st.get("gv") is int or st.get("gv") is float):
				n.gv = clampi(int(st.gv), 0, 10)
			if n.has("gv"):
				n.gv = _fix_gv(n.get("op", "any"), n.gv)
			if n.has("max") and (st.get("max") is int or st.get("max") is float) and MAX_OUT.has(int(st.max)):
				n.max = int(st.max)
			steps.append(n)
		var name := str(r.get("name", "")).strip_edges().left(NAME_MAX)
		out.append({"id": int(id), "name": name if name != "" else "Routine", "steps": steps})
	state.routines = out
	for e in state.staff:
		if e.get("routine") != null and find(state, e.routine) == null:
			e.routine = null
