class_name SaveData
## Versioned saves, ported from js/save.js (GDD section 9, save-schema rule).
## File format: { game, saveVersion, gameVersion, exportedAt, state }.
## Migrations run in order; then the state is merged with defaults and
## sanitized. Unknown cards and collections are skipped.

const GAME_ID := "idlecardshop"
const SAVE_VERSION := 11
const GAME_VERSION := "3.10.0"
## Before 3.2.0 the one save lived here; it moves into SAVES_DIR on first start.
const LEGACY_PATH := "user://save.json"
## 3.2.0: several saves, each its own shop (docs/sdd/start-menu.md). Each save
## is <id>.json with its backups <id>.json.1 .. .3 and a small <id>.meta.json
## (name, day, cash...) that the Load game list reads.
const SAVES_DIR := "user://saves/"
const BACKUPS := 3

static var dir_override := "" # tests
## The save being played ("" before one is picked).
static var slot := ""


static func saves_dir() -> String:
	return dir_override if dir_override != "" else SAVES_DIR


static func slot_path(id: String) -> String:
	return saves_dir().path_join(id + ".json")


static func meta_path(id: String) -> String:
	return saves_dir().path_join(id + ".meta.json")


static func _migrate_1(state):
	if not state.get("binder") is Dictionary:
		state["binder"] = {}
	var binder: Dictionary = state.binder
	var items := []
	items.append_array(state.get("unpriced", []) if state.get("unpriced") is Array else [])
	items.append_array(state.get("priced", []) if state.get("priced") is Array else [])
	for it in items:
		if not it is Dictionary or not it.get("s") is String or not it.get("c") is String:
			continue
		if not binder.has(it.s):
			binder[it.s] = {}
		binder[it.s][it.c] = JS.num(binder[it.s].get(it.c)) + 1
	state.erase("unpriced")
	state.erase("priced")
	if state.get("rules") is Dictionary:
		state.rules.erase("keepFirst")
	for e in state.get("staff", []) if state.get("staff") is Array else []:
		if not e is Dictionary:
			continue
		if e.get("task") == "list":
			e.task = "price"
		if e.get("training") is Dictionary and e.training.get("skill") == "list":
			e.training = null
		if e.get("skills") is Dictionary:
			e.skills.erase("list")
	return state


static func _migrate_4(state):
	if state is Dictionary and state.size():
		state["seed"] = Market.LEGACY_SEED
		for e in state.get("staff", []) if state.get("staff") is Array else []:
			if e is Dictionary:
				e["hiredDay"] = null
	return state


static func _migrate_5(state):
	if state is Dictionary and state.get("staff") is Array:
		for e in state.staff:
			if e is Dictionary:
				e["set"] = null
				e["task2"] = null
				e["set2"] = null
	return state


## v7 (desktop 2.2.0): staff routines. Old saves keep their jobs as they are
## and start with no routines (Nicolas, 2026-11-28).
static func _migrate_6(state):
	if state is Dictionary and state.size():
		state["routines"] = []
		for e in state.get("staff", []) if state.get("staff") is Array else []:
			if e is Dictionary:
				e["routine"] = null
	return state


## v8 (desktop 2.3.0): offline time no longer brings releases closer
## (releaseDelay, market days per collection not out yet) and the $100
## tutorial bonus. Old saves start with no delay, and the bonus is unpaid, so
## saves that already finished or skipped the tutorial get it once on load
## (Nicolas, 2026-11-28).
static func _migrate_7(state):
	if state is Dictionary and state.size():
		state["releaseDelay"] = {}
		if state.get("tutorial") is Dictionary:
			state.tutorial["bonus"] = false
	return state


## v9 (desktop 2.4.0): open and close the shop; time only runs while it is
## open (shopOpen, closedMs). Old saves start closed (Nicolas, 2026-11-29):
## the time away since the last session is still simulated as open, then
## main closes the shop (closed_on_load). No closed time, so the market day
## does not move. Saves that started the old tutorial are
## marked as having seen revision 14, so they get only the new steps.
static func _migrate_8(state):
	if state is Dictionary and state.size():
		state["shopOpen"] = true
		closed_on_load = true
		state["closedMs"] = 0
		var t = state.get("tutorial")
		if t is Dictionary and (JS.num(t.get("rev")) > 0 or t.get("skipped") == true or (t.get("done") is Array and t.done.size() > 0)):
			t["rev"] = maxi(14, int(JS.num(t.get("rev"))))
	return state

## v10 (desktop 3.2.0): the shop's name (shopName, at most 40 characters).
## Old saves start with no name, so they show IdleCardShop until renamed
## (Nicolas, 2026-11-30). A name set by Rename in the Load game list on a file
## that was not loaded yet is kept.
static func _migrate_9(state):
	if state is Dictionary and state.size() and not state.get("shopName") is String:
		state["shopName"] = ""
	return state

## v11 (3.3.0, grading): grading, slabs, registry and slabCase start empty and
## the three grading upgrades at 0 (Nicolas, 2026-12-01). merge_defaults adds
## them; nothing else changes.
static func _migrate_10(state):
	return state

## Set when a save from before v9 was migrated: close it after its catch-up.
static var closed_on_load := false


## Runs migrations vN -> SAVE_VERSION. Returns the state, or an error String.
static func migrate(file):
	if not file is Dictionary or not JS.truthy(file.get("state")):
		return "Not a save file"
	if JS.truthy(file.get("game")) and file.game != GAME_ID:
		return "Not a save file"
	var sv = file.get("saveVersion")
	var v: int = int(sv) if (sv is float or sv is int) and float(sv) == floorf(float(sv)) else 1
	if v > SAVE_VERSION:
		return "Save is from a newer version"
	var state = file.state
	if v < SAVE_VERSION:
		LogicLog.i("save", "migrating save v%d -> v%d (game %s)" % [v, SAVE_VERSION, file.get("gameVersion", "?")])
	while v < SAVE_VERSION:
		match v:
			1: state = _migrate_1(state)
			2, 3: state = {}
			4: state = _migrate_4(state)
			5: state = _migrate_5(state)
			6: state = _migrate_6(state)
			7: state = _migrate_7(state)
			8: state = _migrate_8(state)
			9: state = _migrate_9(state)
			10: state = _migrate_10(state)
			_: return "Missing migration v%d -> v%d" % [v, v + 1]
		v += 1
	return state


static func _is_plain(x) -> bool:
	return x is Dictionary


## Merge saved data into defaults. An empty default object is a map (keys are
## ids): it takes the saved object as is. A non-empty one is a record: known
## keys are merged one by one, unknown keys are dropped.
static func merge_defaults(def, saved):
	if saved == null and not def == null:
		# undefined in JS: keep the default. (A saved JSON null for a typed field
		# is also replaced by the default, as typeof null !== typeof default.)
		return def
	if def is Array:
		return saved if saved is Array else def
	if def is Dictionary:
		if not saved is Dictionary:
			return def
		if def.is_empty():
			return saved
		var out := {}
		for k in def.keys():
			out[k] = merge_defaults(def[k], saved.get(k))
		return out
	if def == null:
		return saved
	if (def is int or def is float) and (saved is int or saved is float):
		return saved
	return saved if typeof(saved) == typeof(def) else def


static func _finite(x) -> bool:
	return (x is int or x is float) and not is_nan(float(x)) and not is_inf(float(x))


static func _is_int(x) -> bool:
	return _finite(x) and float(x) == floorf(float(x))


static func sanitize(state: Dictionary, sets: Dictionary) -> Dictionary:
	state.showcase = state.showcase.filter(func(it):
		return it is Dictionary and sets.has(it.get("s")) and sets[it.s].by_id.has(it.get("c")) and _finite(it.get("p")))
	for sid in state.market.keys():
		var m = state.market[sid]
		var ok_num := func(k): return m is Dictionary and _finite(m.get(k)) and m[k] >= 0
		if not sets.has(sid) or not ["run", "printed", "left", "held", "age"].all(ok_num):
			state.market.erase(sid)
		elif not m.get("hist") is Array:
			m["hist"] = []
	state.inbox = state.inbox.filter(func(n): return n is Dictionary and _finite(n.get("id")) and n.get("text") is String)
	for n in state.inbox:
		if n.has("detail") and not n.detail is String:
			n.erase("detail")
	for sid in state.releaseDelay.keys():
		var d = state.releaseDelay[sid]
		if not sets.has(sid) or not _is_int(d) or d <= 0:
			state.releaseDelay.erase(sid)
		else:
			state.releaseDelay[sid] = int(d)
	if not state.shopOpen is bool:
		state.shopOpen = true
	if not _finite(state.closedMs) or state.closedMs < 0:
		state.closedMs = 0
	state.closedMs = int(state.closedMs)
	state.shopName = clean_name(state.shopName)
	if not state.seed is String or state.seed == "":
		state.seed = Market.LEGACY_SEED
	state.shelf = state.shelf.filter(func(it): return it is Dictionary and it.get("g") is String and Game.good_info(sets, it.g) != null \
		and _finite(it.get("p")) and it.p > 0 and _is_int(it.get("n")) and it.n > 0)
	for g in state.goods.keys():
		var n = state.goods[g]
		if Game.good_info(sets, g) == null or g.begins_with("b:") or not _is_int(n) or n <= 0:
			state.goods.erase(g)
	state.ledger = state.ledger.filter(func(e): return e is Dictionary and _finite(e.get("day")) and e.get("in") is Dictionary and e.get("out") is Dictionary)
	for id in state.achievements.keys():
		if not _finite(state.achievements[id]):
			state.achievements.erase(id)
	state.newsSeen = state.newsSeen.filter(func(id): return id is String)
	var c = state.campaign
	if not c is Dictionary or not Game.CAMPAIGNS.has(c.get("kind")) or not (JS.num(c.get("left")) > 0):
		state.campaign = null
	var p: Dictionary = state.properties
	var whs := []
	for w in p.warehouses:
		if w is Dictionary and _is_int(w.get("level")):
			var id = w.id if _finite(w.get("id")) else state.nextId
			if not _finite(w.get("id")):
				state.nextId += 1
			whs.append({"id": id, "level": clampi(int(w.level), 1, Game.WAREHOUSE.maxLevel)})
	p.warehouses = whs
	for m in [p.goods, p.targets]:
		for g in m.keys():
			if Game.good_info(sets, g) == null or not (_is_int(m[g]) and m[g] > 0):
				m.erase(g)
	p.ships = p.ships.filter(func(sh): return sh is Dictionary and sh.get("g") is String and Game.good_info(sets, sh.g) != null \
		and _is_int(sh.get("n")) and sh.n > 0 and _finite(sh.get("arrive")))
	for map in [state.stock, state.binder, state.seen]:
		for sid in map.keys():
			if not sets.has(sid):
				map.erase(sid)
	for m in [state.binder, state.seen]:
		for sid in m.keys():
			if not m[sid] is Dictionary:
				m.erase(sid)
				continue
			for cid in m[sid].keys():
				if not sets[sid].by_id.has(cid):
					m[sid].erase(cid)
	var first: String = sets.keys()[0] if sets.size() else ""
	if not sets.has(state.rules.buySet):
		state.rules.buySet = first
	if not sets.has(state.rules.openSet):
		state.rules.openSet = first
	var staff := []
	for e in state.staff:
		if not e is Dictionary:
			continue
		var skills := {}
		for k in Game.SKILL_KEYS:
			var s = e.get("skills", {}).get(k) if e.get("skills") is Dictionary else null
			var lvl := floorf(JS.num(s.get("lvl"))) if s is Dictionary else 0.0
			skills[k] = {"lvl": clampi(int(lvl) if lvl else 1, 1, 10), "xp": maxf(0.0, JS.num(s.get("xp")) if s is Dictionary else 0.0)}
		var id = e.get("id")
		if id == null:
			id = state.nextId
			state.nextId += 1
		var tr = e.get("training")
		staff.append({
			"id": id,
			"name": str(e.get("name")) if JS.truthy(e.get("name")) else "Clerk",
			"skills": skills,
			"task": e.task if Game.SKILL_KEYS.has(e.get("task")) else null,
			"set": e["set"] if e.get("set") is String and sets.has(e["set"]) else null,
			"task2": e.task2 if Game.SKILL_KEYS.has(e.get("task2")) else null,
			"set2": e.set2 if e.get("set2") is String and sets.has(e.set2) else null,
			"routine": int(e.routine) if _is_int(e.get("routine")) else null,
			"progress": JS.num(e.get("progress")),
			"training": tr if tr is Dictionary and Game.SKILL_KEYS.has(tr.get("skill")) else null,
			"status": "idle",
			"hiredDay": e.hiredDay if _finite(e.get("hiredDay")) else null,
		})
	state.staff = staff
	Routines.sanitize(state, sets)
	Grading.sanitize(state, sets)
	return state


## Parsed save file -> ready state, or an error String.
static func restore(file, sets: Dictionary, order: Array):
	var migrated = migrate(file)
	if migrated is String:
		return migrated
	var state = merge_defaults(Game.new_state(sets, order), migrated)
	return sanitize(state, sets)


static func serialize(state: Dictionary) -> Dictionary:
	return {
		"game": GAME_ID,
		"saveVersion": SAVE_VERSION,
		"gameVersion": GAME_VERSION,
		"exportedAt": Time.get_datetime_string_from_system(true) + "Z",
		"state": JS.strip(state),
	}


static func to_json(state: Dictionary, indent: String = "") -> String:
	return JSON.stringify(serialize(state), indent, false)


## Writes the current save, keeping the last BACKUPS as <id>.json.1 .. .3,
## and its meta file.
static func save_local(state: Dictionary) -> bool:
	return write_local(JSON.stringify(serialize(state), "", false), meta_of(state))


## Autosave off the main thread: the state is copied here (serialize strips
## runtime keys into a new dictionary), the JSON text and the file writes run
## on a worker. Returns false when the previous autosave is still writing.
static var _save_task := -1


static func save_local_async(state: Dictionary) -> bool:
	if _save_task != -1:
		if not WorkerThreadPool.is_task_completed(_save_task):
			return false
		WorkerThreadPool.wait_for_task_completion(_save_task)
		_save_task = -1
	var data := serialize(state)
	var meta := meta_of(state)
	var id := slot
	_save_task = WorkerThreadPool.add_task(func():
		var t0 := PerfLog.now()
		write_local(JSON.stringify(data, "", false), meta, id)
		PerfLog.done("save", "autosave write (worker)", t0), false, "Autosave")
	return true


## Waits for an autosave still writing (before a synchronous save or quitting).
static func finish_async() -> void:
	if _save_task != -1:
		WorkerThreadPool.wait_for_task_completion(_save_task)
		_save_task = -1


static func write_local(text: String, meta: Dictionary = {}, id: String = "") -> bool:
	if id == "":
		id = slot
	if id == "":
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(saves_dir()))
	var path := slot_path(id)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Save failed: %s" % error_string(FileAccess.get_open_error()))
		LogicLog.w("save", "save %s failed: %s" % [id, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(text)
	f.close()
	var dir := DirAccess.open(saves_dir())
	if FileAccess.file_exists(path):
		for i in range(BACKUPS - 1, 0, -1):
			var from := "%s.%d" % [path, i]
			if FileAccess.file_exists(from):
				dir.rename(from, "%s.%d" % [path, i + 1])
		dir.rename(path, path + ".1")
	var ok := dir.rename(tmp, path) == OK
	if ok and meta.size():
		_write_meta(id, meta)
	if ok:
		LogicLog.d("save", "saved %s (%d KB)" % [id, text.length() / 1024], "write")
	else:
		LogicLog.w("save", "save %s: rename failed" % id)
	return ok


## The save `id` restored, or an error String (a broken save is copied aside
## as <id>.json.broken).
static func load_slot(id: String, sets: Dictionary, order: Array):
	var path := slot_path(id)
	if not FileAccess.file_exists(path):
		return "Save not found"
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	var state = restore(data, sets, order) if data != null else "Invalid JSON"
	if state is String:
		push_error("Could not load save %s: %s" % [id, state])
		LogicLog.w("save", "could not load %s: %s (copied to .broken)" % [id, state])
		DirAccess.open(saves_dir()).copy(path, path + ".broken")
	else:
		LogicLog.i("save", "loaded %s: v%s game %s, day %s, cash %s, staff %d, routines %d" % [id, data.get("saveVersion"), data.get("gameVersion"),
			state.day, LogicLog.money(state.money), state.staff.size(), state.get("routines", []).size()])
		LogicLog.forget()
		for r in state.get("routines", []):
			LogicLog.i("routine", "routine %s \"%s\": %s | staff: %s" % [r.id, r.name, Routines.describe(r),
				", ".join(PackedStringArray(Routines.staff_on(state, r).map(func(e): return e.name)))])
	return state


## A new save id: time plus a random tail, so two shops never share a file.
static func new_slot_id() -> String:
	return "shop-%d-%04x" % [int(Time.get_unix_time_from_system()), randi() % 0x10000]


## Deletes a save with its backups and meta file.
static func delete_slot(id: String) -> void:
	var path := slot_path(id)
	for p in [path, path + ".1", path + ".2", path + ".3", path + ".tmp", meta_path(id)]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


## Renames a save that is not loaded: sets state.shopName in its file.
static func rename_slot(id: String, name: String) -> bool:
	var path := slot_path(id)
	var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if not data is Dictionary or not data.get("state") is Dictionary:
		return false
	data.state["shopName"] = clean_name(name)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "", false))
	f.close()
	var meta := read_meta(id)
	if meta.size():
		meta.name = data.state.shopName
		_write_meta(id, meta)
	return true


## Moves the save from before 3.2.0 (user://save.json and its backups) into
## the saves folder as the first shop. Returns its id, or "".
static func migrate_legacy() -> String:
	if not FileAccess.file_exists(LEGACY_PATH):
		return ""
	var id := new_slot_id()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(saves_dir()))
	var to := slot_path(id)
	for suffix in ["", ".1", ".2", ".3", ".broken"]:
		var from: String = LEGACY_PATH + suffix
		if FileAccess.file_exists(from):
			DirAccess.rename_absolute(ProjectSettings.globalize_path(from), ProjectSettings.globalize_path(to + suffix))
	return id


# ---------- Save list (meta files) ----------

## What the Load game list shows of a save, without loading it.
static func meta_of(state: Dictionary) -> Dictionary:
	var cards := 0
	var used := {}
	for which in ["binder", "stock"]:
		var map = state.get(which)
		if not map is Dictionary:
			continue
		for sid in map:
			var m = map[sid]
			var n := 0
			if m is Dictionary:
				for k in m:
					n += int(JS.num(m[k]))
			elif m is float or m is int:
				n = int(m)
			if n > 0:
				used[sid] = true
			if which == "binder":
				cards += n
	var day = state.get("day")
	return {
		"name": clean_name(state.get("shopName", "")),
		"day": Market.day_label(int(day), state.get("firstDay")) if day is int or day is float else "Day 1",
		"money": JS.num(state.get("money")),
		"cards": cards,
		"staff": state.staff.size() if state.get("staff") is Array else 0,
		"fame": int(JS.num(state.get("upgrades", {}).get("fame", 0))) if state.get("upgrades") is Dictionary else 0,
		"sets": used.keys(),
		"savedAt": int(Time.get_unix_time_from_system()),
	}


static func _write_meta(id: String, meta: Dictionary) -> void:
	var f := FileAccess.open(meta_path(id), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(meta))


static func read_meta(id: String) -> Dictionary:
	var p := meta_path(id)
	var m = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null
	return m if m is Dictionary else {}


## Every save, newest first: [{id, name, day, money, cards, staff, fame,
## sets, savedAt}]. A save without a meta file (moved from before 3.2.0) is
## read once to make one.
static func list_slots() -> Array:
	var out := []
	var d := saves_dir()
	if not DirAccess.dir_exists_absolute(d):
		return out
	for f in DirAccess.get_files_at(d):
		var fname := String(f)
		if not fname.ends_with(".json") or fname.ends_with(".meta.json"):
			continue
		var id := fname.trim_suffix(".json")
		var m := read_meta(id)
		if m.is_empty():
			var data = JSON.parse_string(FileAccess.get_file_as_string(slot_path(id)))
			if not data is Dictionary or not data.get("state") is Dictionary:
				continue
			m = meta_of(data.state)
			m.savedAt = int(FileAccess.get_modified_time(slot_path(id)))
			_write_meta(id, m)
		m.id = id
		out.append(m)
	out.sort_custom(func(a, b): return JS.num(a.get("savedAt")) > JS.num(b.get("savedAt")))
	return out


## The saves that hold cards of collection `set_id` (Collections remove confirm).
static func slots_using(set_id: String) -> Array:
	return list_slots().filter(func(m): return m.get("sets") is Array and set_id in m.sets)


# ---------- Shop name ----------

const NAME_MAX := 40
const DEFAULT_NAME := "IdleCardShop"


static func clean_name(v) -> String:
	if not v is String:
		return ""
	return v.strip_edges().left(NAME_MAX)


static func shop_name(name) -> String:
	var n := clean_name(name)
	return n if n != "" else DEFAULT_NAME


## Import from a file path (web or desktop export). Returns state or error String.
static func import_file(path: String, sets: Dictionary, order: Array):
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data == null:
		return "Not a save file"
	return restore(data, sets, order)


static func export_file(state: Dictionary, path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(to_json(state, "  "))
	return true


# ---------- Device preferences (never inside the save) ----------
const PREFS_PATH := "user://prefs.json"
const DEFAULT_PREFS := {
	"theme": "system",
	"master": 70,
	"music": 50,
	"effects": 70,
	"muteMaster": false,
	"muteMusic": false,
	"muteEffects": false,
	"reduceMotion": false,
	"skipOpening": false,
	"marketPageSize": 25,
	"debug": false,
	"clockOffset": 0,
	"releaseAll": null,
	"resolution": "1280x720",
	"folds": {}, # folded list boxes, by key (U.fold)
	"windowMode": "", # windowed, borderless or fullscreen; "" = from the old fullscreen pref
	"maximized": false, # 3.7.0: the window was maximised (title bar or Win+Up) when last seen
	"lastSlot": "", # 3.2.0: the save played last
	"resumeSlot": "", # 3.2.0: save to reopen after a restart (collections changed)
}


const RESOLUTIONS := ["800x600", "1024x768", "1280x720", "1440x900", "1920x1080"]


static func load_prefs() -> Dictionary:
	var data = null
	if FileAccess.file_exists(PREFS_PATH):
		data = JSON.parse_string(FileAccess.get_file_as_string(PREFS_PATH))
	var p: Dictionary = merge_defaults(DEFAULT_PREFS.duplicate(true), data if data is Dictionary else {})
	if not p.windowMode in ["windowed", "borderless", "fullscreen"]:
		p.windowMode = "fullscreen" if data is Dictionary and data.get("fullscreen", false) else "windowed"
	if not p.resolution in RESOLUTIONS:
		p.resolution = "1280x720"
	return p


static func save_prefs(prefs: Dictionary) -> void:
	var f := FileAccess.open(PREFS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(prefs))
