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


# ---------- Text ----------
# Running a routine (tick, steps, the conveyor hands, its logic log lines) is
# native since 3.10.0: native/src/world_staff.cpp.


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
