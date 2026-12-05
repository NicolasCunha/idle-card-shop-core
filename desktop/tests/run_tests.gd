extends SceneTree
## Headless test runner: godot --headless --path desktop --script res://tests/run_tests.gd
## Exits with code 0 when every check passes, 1 otherwise.

var _passed := 0
var _failed := 0


## Native: achievements are checked once per catch-up slice, so their day
## (and their notices' place in the inbox) can be later than every 5 s.
static func strip_achievements(saved: Dictionary) -> void:
	saved.erase("achievements")
	saved.erase("nextId")
	var inbox := []
	for n in saved.get("inbox", []):
		if n.get("kind") != "achievement":
			n.erase("id")
			inbox.append(n)
	saved["inbox"] = inbox


## Hash of the busy shop after an hour (see the native engine test): the
## GDScript simulation (3.9.2 rules) gave the same, checked on 2026-12-05.
const NATIVE_HOUR := "af3b543e3a68a9159ca79e80a5d8caca9a323e92e076593fdca75760926f3530"


## One routine step of `emp` in the native engine; `end` hands its output on.
func _step(s: Dictionary, sets: Dictionary, emp: Dictionary, st: Dictionary, end := false) -> bool:
	var res: Dictionary = Game.native.world_step(s, sets, s.staff.find(emp), st, end, Game._world_flags(), Game.rng)
	Game._world_after(s, sets, res)
	return res.ok


func _hand(emp: Dictionary, kind: String):
	var h = emp.get("_hand")
	return h.items if h is Dictionary and h.k == kind else null


## Card id of the last card sent for grading.
func _last_sent(s: Dictionary) -> String:
	var boxes: Array = s.grading.boxes
	return boxes.back().items.back()[1] if boxes.size() and boxes.back().items.size() else ""


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("ok    %s  %s" % [name, detail])
	else:
		_failed += 1
		printerr("FAIL  %s  %s" % [name, detail])


func _initialize() -> void:
	_test_project_settings()
	_test_main_scene()
	_test_collections()
	_test_market()
	_test_golden_sim()
	_test_ui_helpers()
	_test_foil()
	_test_routines()
	_test_v8()
	_test_v9()
	_test_26()
	_test_set_picker()
	_test_32()
	_test_fast_catch_up()
	_test_325()
	_test_grading()
	_test_bulk_buy()
	_test_logic_log()
	_test_grade_journal()
	_test_collection_packs() # last: mounts test packs over res://
	print("%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_project_settings() -> void:
	ok(ProjectSettings.get_setting("display/window/size/viewport_width") == 640, "base width 640")
	ok(ProjectSettings.get_setting("display/window/size/viewport_height") == 360, "base height 360")
	ok(ProjectSettings.get_setting("display/window/stretch/mode") == "disabled", "stretch done by PixelScale")
	var fits := {Vector2i(800, 600): 1.25, Vector2i(1152, 648): 1.75, Vector2i(1024, 768): 1.5, Vector2i(1038, 780): 1.5, Vector2i(1280, 720): 2.0, Vector2i(1440, 900): 2.0,
		Vector2i(1600, 900): 2.0, Vector2i(1920, 1032): 2.0, Vector2i(1920, 1080): 3.0, Vector2i(2560, 1440): 4.0, Vector2i(1366, 768): 2.0, Vector2i(500, 300): 1.0}
	for sz in fits:
		ok(PixelScale.factor_for(sz) == fits[sz], "zoom %s" % sz, str(PixelScale.factor_for(sz)))
	ok(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter") == 0, "nearest filter")
	ok(ProjectSettings.get_setting("application/config/version") == SaveData.GAME_VERSION, "project version matches the save's game version",
		"%s vs %s" % [ProjectSettings.get_setting("application/config/version"), SaveData.GAME_VERSION])


func _test_main_scene() -> void:
	ok(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/boot.tscn", "launcher is the first scene")
	ok(load("res://scenes/boot.tscn") is PackedScene, "launcher scene loads")
	ok(load("res://scripts/boot.gd").get_script_constant_map().has("API"), "launcher script compiles")
	var path := "res://scenes/main.tscn"
	var packed := load(path) as PackedScene
	ok(packed != null, "main scene loads", path)
	if packed:
		var node := packed.instantiate()
		ok(node is Control, "main scene root is a Control")
		ok(node.get_node_or_null("Background") is ColorRect, "background present")
		node.free()


var _data := {}


func _test_collections() -> void:
	_data = GameData.load_collections()
	var ref = GameData.read_json("res://tests/ref/market_ref.json")
	ok(ref is Dictionary, "reference file loads")
	if not ref is Dictionary:
		return
	ok(_data.order.size() == int(ref.collections), "every collection loads", "%d of %d" % [_data.order.size(), int(ref.collections)])
	var count := 0
	var bad := 0
	for id in _data.order:
		for card in _data.sets[id].cards:
			count += 1
			var want = ref["values"].get("%s:%s" % [id, card.id])
			if want == null or not _close(card.value, want):
				bad += 1
				if bad <= 3:
					printerr("  value %s:%s = %s, JS %s" % [id, card.id, card.value, want])
	ok(count == int(ref.cards), "every card loads", "%d of %d" % [count, int(ref.cards)])
	ok(bad == 0, "card values match JS (reprints included)", "%d differ" % bad)
	var a: Dictionary = _data.sets[_data.order[0]]
	ok(a.release_index == 0 and a.prev == null and a.next_id == _data.order[1], "release order linked")
	_ref = ref


var _ref := {}


func _close(a: float, b: float) -> bool:
	return absf(a - b) <= 1e-11 * maxf(1.0, absf(b))


func _test_market() -> void:
	if _ref.is_empty():
		return
	var bad_rand := 0
	for r in _ref.rands:
		Market.set_seed(r.seed)
		var parts := []
		for p in r.parts:
			parts.append(int(p) if p is float else p)
		var got := int(Market.rand(parts) * 9007199254740992.0)
		if got != int(r.hash):
			bad_rand += 1
			printerr("  hash %s %s = %d, JS %d" % [r.seed, r.parts, got, int(r.hash)])
	ok(bad_rand == 0, "seeded hash matches JS bit for bit", "%d of %d differ" % [bad_rand, _ref.rands.size()])
	var day0 := int(_ref.day0)
	var days := int(_ref.days)
	for run in _ref.runs:
		Market.set_seed(run.seed)
		var checked := 0
		var bad := 0
		var worst := 0.0
		for key in run.cards.keys():
			var parts: PackedStringArray = key.split(":")
			var cset: Dictionary = _data.sets[parts[0]]
			var card: Dictionary = cset.by_id[parts[1]]
			var want: Array = run.cards[key]
			for i in days:
				var got := Market.card_multiplier(cset, card, day0 + i)
				checked += 1
				var rel: float = absf(got - want[i]) / want[i]
				worst = maxf(worst, rel)
				if rel > 1e-11:
					bad += 1
					if bad <= 3:
						printerr("  %s day %d: %s, JS %s" % [key, day0 + i, got, want[i]])
		ok(bad == 0 and checked > 0, "prices match JS over %d days (%s seed, %d values)" % [days,
			"legacy" if run.seed == Market.LEGACY_SEED else "per-save", checked], "%d differ, worst %s" % [bad, worst])
	Market.set_seed(Market.LEGACY_SEED)
	var news := []
	for n in _ref.news:
		news.append(n)
	var got_news := []
	for id in _data.order.slice(0, 5):
		for card in _data.sets[id].cards.slice(0, 20):
			for d in range(day0, day0 + days):
				for n in Market.news_for(_data.sets[id], card, d):
					got_news.append(["%s:%s" % [id, card.id], d, n.day, n.kind, n.text])
	var same := got_news.size() == news.size()
	if same:
		for i in news.size():
			var w: Array = news[i]
			var g: Array = got_news[i]
			if w[0] != g[0] or int(w[1]) != g[1] or int(w[2]) != g[2] or w[3] != g[3] or w[4] != g[4]:
				same = false
				printerr("  news %s vs JS %s" % [g, w])
				break
	ok(same, "market news match JS", "%d vs %d" % [got_news.size(), news.size()])
	ok(Market.day_number(1795800000000) == 2993000, "market day number")
	ok(Market.day_label(2993004, 2993000) == "Day 5", "day label")
	ok(Fmt.num(1234567) == "1,234,567", "thousands separator")


func _test_golden_sim() -> void:
	var acc = GameData.read_json(GameData.content_root() + "data/accessories.json")
	var res := GoldenSim.run(_data.sets, _data.order, acc.items)
	for t in res.keys():
		var d: Array = res[t]
		ok(d.is_empty(), "golden simulation matches JS at %ds" % t, "" if d.is_empty() else "\n    " + "\n    ".join(PackedStringArray(d)))


## Formatting, search, tutorial and debug helpers used by the UI (S13-S17).
func _test_ui_helpers() -> void:
	ok(Fmt.money(1234.5) == "$1,234.50" and Fmt.money(12400) == "$12.4K" and Fmt.money(-3) == "-$3.00" and Fmt.money(2.5e6) == "$2.50M",
		"money format like format.js", "%s %s %s %s" % [Fmt.money(1234.5), Fmt.money(12400), Fmt.money(-3), Fmt.money(2.5e6)])
	ok(Fmt.pct(0.123) == "+12.3%" and Fmt.pct(-0.05) == "-5.0%" and Fmt.pct(0) == "0.0%", "percent format", Fmt.pct(0.123))
	ok(Fmt.duration(3700) == "1h 1m" and Fmt.duration(59) == "59s" and Fmt.duration(90061) == "1d 1h", "duration format")
	ok(Fmt.clock(65000) == "1:05" and Fmt.clock(3725000) == "1:02:05", "clock format", Fmt.clock(3725000))
	ok(Fmt.sec(0.5) == "500ms" and Fmt.sec(6.24) == "6.2s" and Fmt.sec(10) == "10s", "seconds format", Fmt.sec(6.24))
	var data := GameData.load_collections()
	var base: Dictionary = data.sets[data.order[0]]
	var f := GameData.card_filter("alakazam 1")
	var hits: Array = base.cards.filter(func(c): return f.call(c, base))
	ok(hits.size() == 1 and hits[0].name == "Alakazam", "market search by name and number", str(hits.size()))
	var g := GameData.card_filter(base.name.split(" ")[0])
	ok(base.cards.all(func(c): return g.call(c, base)), "market search by collection name")
	ok(GameData.celebration(base, base.cards[0]) == "big", "holo pull is a big reveal")
	Tutorial.set_data(GameData.read_json(GameData.content_root() + "data/tutorial-desktop.json"))
	var s := Game.new_state(data.sets, data.order, 1795800001000)
	ok(Tutorial.current_step(s) == null, "no tutorial before the shop opens")
	s.setupDone = true
	var step = Tutorial.current_step(s)
	ok(step != null and step.id == "shop-tab" and Tutorial.is_info(step), "tutorial starts with the Shop tab tour")
	ok(Tutorial.guided(s), "guided intro while core steps are open")
	s.stats.boostersBought = 1
	step = Tutorial.current_step(s)
	ok(step != null and step.id == "shop-tab" and not "buy" in s.tutorial.done, "a later step never finishes before it is shown")
	Tutorial.ack(s, "shop-tab")
	Tutorial.ack(s, "shop-steps")
	Tutorial.ack(s, "distributor")
	Tutorial.ack(s, "distributor-fields")
	step = Tutorial.current_step(s)
	ok(step != null and step.id == "open-stage" and "buy" in s.tutorial.done, "action step done when shown and its condition holds", str(step.id if step else null))
	Tutorial.skip(s)
	ok(Tutorial.current_step(s) == null and s.tutorial.skipped, "skip tutorial")
	ok(not DebugTools.check_code("") and not DebugTools.check_code("wrong code"), "debug code rejects wrong codes")
	var p := Palette.pixel_font()
	ok(p != null and p.get_string_size("Hello", HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x > 10, "pixel font builds from the sheet")
	for t in Palette.THEMES:
		Palette.use(t)
	ok(Palette.c.has("accent") and Palette.dark, "%d themes load" % Palette.THEMES.size())
	ok(Strings.THEMES.all(func(t): return t[0] == "system" or Palette.THEMES.has(t[0])) and Strings.DARK_THEMES.all(func(t): return Palette.THEMES.has(t)), "every theme in Settings has colours")
	Palette.font = null


func _test_foil() -> void:
	ok(load("res://shaders/card_foil.gdshader") is Shader, "foil shader loads")
	ok(Foil.mode_of("holo") == 1 and Foil.mode_of("star") == 4 and Foil.mode_of("rare") == 0, "foil modes by rarity")
	var rects = GameData.read_json("res://data/foil_rects.json")
	ok(rects is Dictionary, "foil rects load")
	if not rects is Dictionary:
		return
	var missing := 0
	var bad := 0
	var n := 0
	for id in _data.order:
		for c in _data.sets[id].cards:
			if Foil.mode_of(c.rarity) == 0 or c.get("image", "") == "":
				continue
			n += 1
			var r = rects.get(id, {}).get(c.id)
			if r == null:
				missing += 1
			elif r.size() != 4 or r[0] < 0 or r[1] < 0 or r[2] < 0.5 or r[3] < 0.25 or r[0] + r[2] > 1 or r[1] + r[3] > 1:
				bad += 1
	ok(missing == 0, "every foil card has an artwork window", "%d of %d missing" % [missing, n])
	ok(bad == 0, "artwork windows inside the card", "%d bad" % bad)


## Staff routines (docs/sdd/staff-routines.md).
func _test_routines() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var now := 1795800001000
	var s := Game.new_state(sets, data.order, now)
	s.setupDone = true
	Game.tick(s, sets, 0, now)
	var base: Dictionary = sets[data.order[0]]
	ok(Routines.pick(s, sets, {}, "@least") == base.id and Routines.pick(s, sets, {}, "@next") == base.id, "pickers: only Base Set is out")
	s.money = 100000.0
	s.rules.cashReserve = 0
	var emp = Game.hire(s)
	for k in Game.SKILL_KEYS:
		emp.skills[k].lvl = 10
	var r := Routines.create(s, "Sets")
	Routines.assign(emp, r)
	ok(emp.routine == r.id and Routines.staff_on(s, r).size() == 1, "employee runs a routine")
	var t := 0.0
	while t < 600.0:
		Game.tick(s, sets, 1.0, int(s.lastTick) + 1000) # shop closed: staff only
		t += 1.0
	ok(s.stats.boostersBought > 0 and s.stats.boostersOpened > 0 and s.stats.cardsPriced > 0, "routine buys, opens and prices",
		"%d bought, %d opened, %d priced" % [s.stats.boostersBought, s.stats.boostersOpened, s.stats.cardsPriced])
	var over := 0
	for cid in s.binder.get(base.id, {}):
		if s.binder[base.id][cid] > 1:
			over += 1
	ok(over == 0 or s.showcase.size() >= Game.showcase_capacity(s), "Keep 1 sends duplicates to the showcase", "%d cards with spares" % over)
	ok(emp.task == null, "jobs untouched while on a routine")
	# Tree: If / Else / End jump forward; nesting and a missing End.
	var r2 := {"id": 999, "name": "t", "steps": [
		{"do": "if"}, {"do": "buy"}, {"do": "if"}, {"do": "open"}, {"do": "end"}, {"do": "else"}, {"do": "price"}, {"do": "end"}, {"do": "if"}, {"do": "bulk"}]}
	var j := Routines.jumps(r2)
	ok(j.jump[0] == 6 and j.jump[2] == 5 and j.jump[5] == 8 and j.jump[8] == 10, "If / Else / End jumps", str(j.jump))
	ok(j.depth[3] == 2 and j.depth[5] == 0 and j.depth[6] == 1 and j.depth[9] == 1, "tree indent levels", str(j.depth))
	# A routine that can't do anything waits and comes back.
	var r3 := Routines.create(s, "Bulk")
	r3.steps = [{"do": "if", "cond": "money", "val": 1e12, "set": "@same"}, {"do": "buy", "set": "@same", "rep": 1}, {"do": "end"}]
	Routines.changed(s, r3)
	Routines.assign(emp, r3)
	var bought: int = s.stats.boostersBought
	for i in 50:
		Game.tick(s, sets, 1.0, int(s.lastTick) + 1000)
	ok(s.stats.boostersBought == bought and emp.status == "waiting", "false If skips its block, employee waits", emp.status)
	# Save: v6 saves keep jobs and get no routines; v7 round trip keeps routines.
	var old := {"game": "idlecardshop", "saveVersion": 6, "state": {"money": 5, "staff": [{"id": 1, "name": "Ada", "task": "buy", "set": null, "task2": null, "set2": null, "skills": {}}]}}
	var st = SaveData.restore(old, sets, data.order)
	ok(st is Dictionary and st.routines.is_empty() and st.staff[0].task == "buy" and st.staff[0].routine == null, "v6 save: jobs kept, no routines")
	var back = SaveData.restore(JSON.parse_string(SaveData.to_json(s)), sets, data.order)
	ok(back is Dictionary and back.routines.size() == 2 and back.staff[0].routine == r3.id and back.routines[0].steps.size() == 3, "v7 save keeps routines")
	Routines.remove(s, r3)
	ok(emp.routine == null, "deleting a routine sends its staff back to jobs")
	Tutorial.set_data(GameData.read_json(GameData.content_root() + "data/tutorial-desktop.json"))
	ok(Tutorial.data.steps.any(func(x): return x.id == "routine"), "tutorial has the routine step")


## Save v8: offline time holds back releases; the $100 tutorial bonus.
func _test_v8() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	if data.order.size() < 3:
		ok(false, "v8 tests need 3 collections")
		return
	var now := 1795800001000
	var s := Game.new_state(sets, data.order, now)
	s.setupDone = true
	s.shopOpen = true
	Game.tick(s, sets, 0, now)
	var second: Dictionary = sets[data.order[1]]
	var day0: int = s.day
	ok(Supply.release_day(s, second) == day0 + Supply.RELEASE_EVERY_DAYS, "second set out 12 days after the first")
	# Live: 5 days pass, then 20 days offline.
	var t := now
	var five := 5 * Market.DAY_MS
	Game.catch_up_slice(s, sets, t, five / 1000, 0, Time.get_ticks_usec() + 60_000_000, false)
	t += five
	ok(s.day == day0 + 5 and s.releaseDelay.is_empty(), "live days hold nothing back")
	var twenty := 20 * Market.DAY_MS
	Game.catch_up_slice(s, sets, t, twenty / 1000, 0, Time.get_ticks_usec() + 60_000_000, true)
	t += twenty
	ok(s.day == day0 + 25 and not Supply.is_released(s, second), "offline days do not release a set", "day %d, out on %d" % [s.day, Supply.release_day(s, second)])
	ok(Supply.release_day(s, second) - s.day == 7, "countdown resumes where it stopped", str(Supply.release_day(s, second) - s.day))
	Game.catch_up_slice(s, sets, t, 7 * Market.DAY_MS / 1000, 0, Time.get_ticks_usec() + 60_000_000, false)
	t += 7 * Market.DAY_MS
	ok(Supply.is_released(s, second), "set comes out after 12 days of play")
	var out_day := Supply.release_day(s, second)
	Game.catch_up_slice(s, sets, t, 3 * Market.DAY_MS / 1000, 0, Time.get_ticks_usec() + 60_000_000, true)
	ok(Supply.release_day(s, second) == out_day and Supply.is_released(s, second), "a released set never moves")
	ok(Supply.release_day(s, sets[data.order[2]]) == out_day + Supply.RELEASE_EVERY_DAYS + 3, "later sets keep waiting offline")
	ok(Supply.release_day(s, sets[data.order[0]]) == day0, "first set never moves")
	# Save round trip and v7 migration.
	var back = SaveData.restore(JSON.parse_string(SaveData.to_json(s)), sets, data.order)
	ok(back is Dictionary and back.releaseDelay.get(second.id) == 20, "releaseDelay saved", str(back.releaseDelay if back is Dictionary else back))
	var v7 := {"game": "idlecardshop", "saveVersion": 7, "state": {"money": 5, "tutorial": {"rev": 13, "done": ["buy"], "skipped": true}}}
	var m = SaveData.restore(v7, sets, data.order)
	ok(m is Dictionary and m.releaseDelay.is_empty() and m.tutorial.bonus == false, "v7 save: no delay, bonus unpaid")
	# Bonus: once per save.
	Tutorial.set_data(GameData.read_json(GameData.content_root() + "data/tutorial-desktop.json"))
	var b := Game.new_state(sets, data.order, now)
	b.setupDone = true
	Game.tick(b, sets, 0, now)
	var money: float = b.money
	Tutorial.skip(b)
	ok(b.money == money + 100 and b.tutorial.bonus, "skipping pays the $100 bonus")
	Tutorial.restart(b)
	Tutorial.skip(b)
	Tutorial.current_step(b)
	ok(b.money == money + 100, "bonus paid only once")
	m.setupDone = true
	var mm: float = m.money
	m.tutorial.done = Tutorial.data.steps.map(func(x): return x.id)
	Tutorial.current_step(m)
	ok(m.money == mm + 100, "old finished save gets the bonus on load")


## Save v9 (desktop 2.4.0): open and close the shop; the tutorial rework.
func _test_v9() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var now := 1795800001000
	var s := Game.new_state(sets, data.order, now)
	s.setupDone = true
	ok(not s.shopOpen, "a new shop starts closed")
	Game.tick(s, sets, 0, now)
	var day0: int = s.day
	var cust: int = s.stats.customers
	Game.catch_up_slice(s, sets, now, 3 * Market.DAY_MS / 1000, 0, Time.get_ticks_usec() + 60_000_000, false)
	ok(s.day == day0 and s.stats.customers == cust and s.closedMs == 3 * Market.DAY_MS, "closed: no days, no customers", "day +%d, closed %d ms" % [s.day - day0, s.closedMs])
	var t := now + 3 * Market.DAY_MS
	Game.set_open(s, true)
	Game.catch_up_slice(s, sets, t, Market.DAY_MS / 1000, 0, Time.get_ticks_usec() + 60_000_000, false)
	ok(s.day == day0 + 1, "open: market days run on shop time", str(s.day - day0))
	Game.set_open(s, false)
	t += Market.DAY_MS + 5000
	Game.pass_closed(s, t)
	ok(s.day == day0 + 1 and s.lastTick == t and s.closedMs == 3 * Market.DAY_MS + 5000, "time away with the shop closed is skipped")
	# Guided intro: one customer looking at one card, only with cards out.
	var g := Game.new_state(sets, data.order, now)
	g.setupDone = true
	g.shopOpen = true
	g["_guided"] = true
	Game.tick(g, sets, 0, now)
	var c0: int = g.stats.customers
	Game.catch_up_slice(g, sets, now, 60, 0, Time.get_ticks_usec() + 60_000_000, false)
	ok(g.stats.customers == c0, "guided: no customers with an empty showcase")
	var base: Dictionary = sets[data.order[0]]
	DebugTools.add_cards(g, sets, base, 3)
	Game.price_spares(g, sets, 30, 0.0, 0.0)
	var listed: int = g.showcase.size()
	Game.catch_up_slice(g, sets, now + 60000, 80, 0, Time.get_ticks_usec() + 60_000_000, false)
	ok(g.stats.customers - c0 == 1 and listed - g.showcase.size() == 1 and g.get("_guidedHold", false), "guided: one customer, who buys, then nobody until the intro ends", "%d customers, %d sold" % [g.stats.customers - c0, listed - g.showcase.size()])
	g["_guided"] = false
	g.erase("_guidedHold")
	Game.catch_up_slice(g, sets, now + 140000, 600, 0, Time.get_ticks_usec() + 60_000_000, false)
	ok(g.stats.customers - c0 > 1, "after the intro: customers come again")
	# The floor holds back a sale until the customer reaches the counter.
	var fl := ShopFloor.new()
	fl.customer({"looks": [{"s": base.id, "c": base.cards[0].id, "p": 1.0, "f": "fair", "b": true, "paid": 1.0}]})
	ok(fl.pending_cards() == 1, "floor: sale pending while walking in")
	fl.advance(40.0)
	ok(fl.pending_cards() == 0, "floor: no pending sale once paid")
	fl.free()
	# Migration: old saves start closed after their catch-up, no closed time;
	# a finished old tutorial shows only the new step and future tours.
	SaveData.closed_on_load = false
	var v8 := {"game": "idlecardshop", "saveVersion": 8, "state": {"money": 5, "setupDone": true, "unlocked": {"staff": true},
		"tutorial": {"rev": 14, "done": ["buy", "open"], "skipped": false, "bonus": true}}}
	var m = SaveData.restore(v8, sets, data.order)
	ok(m is Dictionary and m.shopOpen == true and m.closedMs == 0 and SaveData.closed_on_load, "v8 save: open until its catch-up, then closed")
	SaveData.closed_on_load = false
	Tutorial.set_data(GameData.read_json(GameData.content_root() + "data/tutorial-desktop.json"))
	var step = Tutorial.current_step(m)
	ok(step != null and step.id == "layout-new" and not Tutorial.guided(m), "old tutorial: only the new steps, no guided intro", str(step.id if step else null))
	Tutorial.ack(m, "layout-new")
	step = Tutorial.current_step(m)
	while step != null and step.id in ["kpis", "pending"]: # 2.6.0 steps come first
		Tutorial.ack(m, step.id)
		step = Tutorial.current_step(m)
	ok(step != null and step.id == "shop-toggle-new", "old tutorial: then the open and close step", str(step.id if step else null))
	ok("staff-go" in m.tutorial.done and not "market-go" in m.tutorial.done, "old tutorial: tours wait for tabs not unlocked yet")
	var fresh := Game.new_state(sets, data.order, now)
	fresh.setupDone = true
	ok(Tutorial.current_step(fresh).id == "shop-tab", "a new player does not see the upgrade note first")
	var ids := {}
	var tags_ok := true
	for st in Tutorial.data.steps:
		if ids.has(st.id):
			tags_ok = false
		ids[st.id] = true
		if not (st.get("next", false) or st.get("done")):
			tags_ok = false
	ok(tags_ok, "tutorial steps: unique ids, each is info or action")
	var back = SaveData.restore(JSON.parse_string(SaveData.to_json(s)), sets, data.order)
	ok(back is Dictionary and back.shopOpen == false and back.closedMs == s.closedMs, "v9 save keeps shopOpen and closedMs")


## Desktop 2.6.0: base and master set stars, tutorial rev 17 for old players.
func _test_26() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var BT := preload("res://scripts/ui/tabs/binder_tab.gd")
	var tr: Dictionary = sets.get("team-rocket", {})
	if not tr.is_empty():
		ok(BT.printed_total(tr) == 82, "Team Rocket prints /82", str(BT.printed_total(tr)))
		var secret = tr.cards.filter(func(c): return String(c.number).begins_with("83/"))
		ok(secret.size() == 1 and not BT.in_base(tr, secret[0]), "83/82 is outside the base set")
		var s := Game.new_state(sets, data.order, 1795800001000)
		var seen := {}
		for c in tr.cards:
			if BT.in_base(tr, c):
				seen[c.id] = 1
		s.seen["team-rocket"] = seen
		ok(BT.star_text(BT.stars(s, tr)) == "", "seen is not enough for a star")
		var have := {}
		for c in tr.cards:
			if BT.in_base(tr, c):
				have[c.id] = 1
		s.binder["team-rocket"] = have
		ok(BT.star_text(BT.stars(s, tr)) == "☆", "base set in the binder: outline star")
		for c in tr.cards:
			have[c.id] = 1
		ok(BT.star_text(BT.stars(s, tr)) == "★", "every card in the binder: filled star")
		have[secret[0].id] = 0
		ok(BT.star_text(BT.stars(s, tr)) == "☆", "selling a secret takes the filled star away")
	Tutorial.set_data(GameData.read_json(GameData.content_root() + "data/tutorial-desktop.json"))
	ok(int(Tutorial.data.revision) == 33, "tutorial rev 33")
	ok(Fmt.money(1.5e12) == "$1.50T" and Fmt.money(1e15) == "$1.00Qa" and Fmt.money(2e40).contains("e40"), "big money uses T, Qa and e", Fmt.money(1e15) + " " + Fmt.money(2e40))
	# 2.8.0: bulk one card, ownership version, tutorial bonus once, warehouse upgrades.
	var bk := Game.new_state(sets, data.order, 1795800001000)
	var bs: Dictionary = sets[data.order[0]]
	var bc: Dictionary = bs.cards[0]
	bk.binder[bs.id] = {bc.id: 2}
	var m0: float = bk.money
	var ov: int = bk.get("_ownVer", 0)
	ok(Game.bulk_card(bk, bs, bc, 1) > 0 and int(bk.binder[bs.id][bc.id]) == 1 and bk.money > m0 and int(bk.get("_ownVer", 0)) == ov, "bulk one copy keeps ownership")
	Game.bulk_card(bk, bs, bc, 5)
	ok(not bk.binder[bs.id].has(bc.id) and int(bk.get("_ownVer", 0)) == ov + 1, "bulking the last copy bumps the ownership version")
	ok(_close(bk.money - m0, 2 * Game.market_value(bk, bs, bc) * Game.BULK_RATE), "bulk pays 30% of market per copy")
	bk.tutorial.bonus = false
	var mb: float = bk.money
	ok(Tutorial.skip(bk) and not Tutorial.skip(bk) and _close(bk.money - mb, Game.TUTORIAL_BONUS), "skipping twice pays the bonus once")
	bk.money = 1e9
	Game.buy_warehouse(bk)
	var wid = bk.properties.warehouses[0].id
	var ups := 0
	while Game.upgrade_warehouse(bk, wid):
		ups += 1
	ok(int(bk.properties.warehouses[0].level) == int(Game.WAREHOUSE.maxLevel) and ups == int(Game.WAREHOUSE.maxLevel) - 1, "upgrade max stops at the top level")
	var m := Game.new_state(sets, data.order, 1795800001000)
	m.setupDone = true
	m.tutorial = {"rev": 16, "done": Tutorial.data.steps.filter(func(x): return int(x.get("rev", 0)) < 17).map(func(x): return x.id), "skipped": false, "bonus": true}
	var step = Tutorial.current_step(m)
	ok(step != null and step.id == "kpis" and not Tutorial.guided(m), "rev 16 player sees the new numbers step first", str(step.id if step else null))


## Collection packs (docs/sdd/collection-packs.md): a zip in the packs folder
## loads as a collection, after the built-in ones; a pack with a built-in id
## replaces it in place; rarities carry their foil.
## 3.1.0: collection picker grouped by game, list height cap.
func _test_set_picker() -> void:
	ok(SetPicker.rows_for(360) == 20 and SetPicker.rows_for(600) == 20, "picker shows 20 rows on normal windows")
	ok(SetPicker.rows_for(200) == 17 and SetPicker.rows_for(60) == 8, "picker shows fewer rows on short windows, at least 8")
	ok(SetPicker.game_of({}) == "pokemon" and SetPicker.game_of({"game": "magic"}) == "magic", "collections without a game are Pokemon")
	var keep := App.sets
	App.sets = {"a": {"name": "A"}, "b": {"name": "B", "game": "magic"}, "c": {"name": "C", "game": "pokemon"}}
	ok(SetPicker.games(["a", "b", "c"]) == ["pokemon", "magic"], "games in first-seen order")
	var got := []
	var m := SetPicker.make([["@any", "Any"], ["a", "A"], ["b", "B"], ["c", "C"]], "b", func(v): got.append(v))
	var root := m.get_popup()
	ok(root.item_count == 3 and root.get_item_submenu_node(1) != null and root.get_item_submenu_node(1).item_count == 2, "picker groups sets by game, other items on top", str(root.item_count))
	ok(m.text == "B" and m.icon != null, "picker shows the chosen set with its game badge")
	root.get_item_submenu_node(1).index_pressed.emit(1)
	ok(got == ["c"] and m.text == "C", "picking in a game list calls back with the set id", str(got))
	var one := SetPicker.make([["a", "A"], ["c", "C"]], "a", func(_v): pass)
	ok(one.get_popup().item_count == 2 and one.get_popup().get_item_submenu_node(0) == null and one.icon == null, "one game keeps a flat list")
	m.free()
	one.free()
	App.sets = keep
	var s := {}
	ok(not Tutorial.check("twoGames", s), "games tip waits for a second game")
	s["_games"] = 2
	ok(Tutorial.check("twoGames", s), "games tip shows with two games")


func _write_pack(path: String, id: String, cards: int, foil_rects: Dictionary = {}) -> void:
	var img := Image.create(50, 70, false, Image.FORMAT_RGB8)
	img.fill(Color(0.8, 0.6, 0.2))
	var png := img.save_png_to_buffer()
	var cs := []
	for i in cards:
		cs.append({"id": str(i + 1), "index": i + 1, "number": "%d/%d" % [i + 1, cards], "name": "Card %d" % (i + 1),
			"rarity": "shiny" if i == 0 else "plain", "image": "images/%s/%d.png" % [id, i + 1]})
	var raw := {"id": id, "name": "Pack " + id, "game": "test", "releaseYear": 2030,
		"booster": {"wholesalePrice": 3, "slots": [{"count": 4, "rarity": "plain"}, {"count": 1, "rarity": "shiny"}]},
		"rarities": {"plain": {"name": "Plain", "short": "P", "value": 0.1}, "shiny": {"name": "Shiny", "short": "S", "value": 5, "foil": "gold"}},
		"cards": cs}
	var z := ZIPPacker.new()
	z.open(path)
	z.start_file("collections/%s.json" % id)
	z.write_file(JSON.stringify(raw).to_utf8_buffer())
	z.close_file()
	if foil_rects.size():
		z.start_file("collections/%s.foil.json" % id)
		z.write_file(JSON.stringify(foil_rects).to_utf8_buffer())
		z.close_file()
	for i in cards:
		z.start_file("images/%s/%d.png" % [id, i + 1])
		z.write_file(png)
		z.close_file()
	z.close()


## 3.2.0: shop name (save v10), several saves, the test set, the menu.
## 3.2.1 faster catch-up (docs/sdd/fast-catch-up.md): same spares order, the
## showcase cache in step, 5 s offline ticks close to 1 s ones.
func _old_spares(state: Dictionary, sets: Dictionary, keep: float, only_set = null) -> Array:
	var out := []
	for sid in JS.keys(state.binder):
		var cset = sets.get(sid)
		if cset == null or (only_set != null and sid != only_set):
			continue
		var cards: Dictionary = state.binder[sid]
		for cid in JS.keys(cards):
			var n: float = cards[cid]
			var card = cset.by_id.get(cid)
			if card != null and n > keep:
				out.append({"set": cset, "card": card, "n": n - keep, "mv": Game.market_value(state, cset, card), "_i": out.size()})
	out.sort_custom(func(a, b): return a.mv > b.mv or (a.mv == b.mv and a._i < b._i))
	return out


func _busy_shop(sets: Dictionary, order: Array, now: int) -> Dictionary:
	Game.set_random(Rng.seeded(99))
	var s := Game.new_state(sets, order, now)
	s.setupDone = true
	s.shopOpen = true
	s.seed = "fast-catch-up"
	Game.prepare(s, sets)
	Game.tick(s, sets, 0, now)
	s.money = 1e6
	var base: Dictionary = sets[order[0]]
	for i in 6:
		Game.buy_upgrade(s, "storage")
		Game.buy_upgrade(s, "showcase")
		Game.buy_upgrade(s, "staffRoom")
	Game.buy_boosters(s, base, 60)
	Game.open_boosters(s, sets, base, 40)
	Game.price_spares(s, sets, 80, 0.05, 1)
	for i in 3:
		Game.hire(s)
	Game.set_job(s, s.staff[0], 1, "buy", null)
	Game.set_job(s, s.staff[1], 1, "open", null)
	Game.set_job(s, s.staff[2], 1, "price", null)
	return s


func _test_fast_catch_up() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	ok(Game.catch_up_step(60) == 1 and Game.catch_up_step(61) == 5 and Game.catch_up_step(48493) == 5, "catch-up ticks: 1 s up to a minute, 5 s past it")
	ok(JS.order(["10", "x", "2", "007", "1"]) == ["1", "2", "10", "x", "007"], "JS key order of a subset", str(JS.order(["10", "x", "2", "007", "1"])))
	var now := 1795800001000
	var s := _busy_shop(sets, data.order, now)
	# Spares: same list, same order as before (every keep, one set or all).
	var same := true
	for keep in [0.0, 1.0, 2.0]:
		for only in [null, data.order[0]]:
			var a := Game.spares(s, sets, keep, only)
			var b := _old_spares(s, sets, keep, only)
			if a.size() != b.size():
				same = false
				continue
			for i in a.size():
				if a[i].card != b[i].card or a[i].set != b[i].set or a[i].n != b[i].n or a[i].mv != b[i].mv:
					same = false
	ok(same and Game.spares(s, sets, 0.0).size() > 10, "spares list unchanged", str(Game.spares(s, sets, 0.0).size()))
	# Customers buy from the showcase across a recall and new listings made
	# between ticks (the native engine reloads the showcase every tick).
	var t := now
	var in_step := true
	for i in 900:
		t += 1000
		Game.tick(s, sets, 1, t)
		if i == 400:
			Game.recall_showcase(s)
			Game.price_spares(s, sets, 50, 0.0, 1)
		for it in s.showcase:
			if not sets.has(it.s) or not sets[it.s].by_id.has(it.c) or not (it.p > 0):
				in_step = false
	ok(in_step and s.stats.cardsSold > 20, "showcase stays sound through sales, a recall and listings", "sold %d" % s.stats.cardsSold)
	# 5 s ticks against 1 s ticks over 3 hours, summed over 3 seeds: close,
	# not identical (the order inside each 5 s differs).
	var copy: Dictionary = JSON.parse_string(SaveData.to_json(s))
	var runs := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	for seed in [6, 7, 8]:
		for k in 2:
			var step: int = [1, 5][k]
			var r = SaveData.restore(copy, sets, data.order)
			Game.prepare(r, sets)
			Game.set_random(Rng.seeded(seed))
			var before := [r.stats.earned, r.stats.cardsSold, r.stats.boostersOpened]
			var from: int = int(r.lastTick)
			var done := 0
			Game.quiet = true
			while done < 3 * 3600:
				done += step
				Game.tick(r, sets, step, from + done * 1000)
			Game.quiet = false
			runs[k][0] += r.stats.earned - before[0]
			runs[k][1] += r.stats.cardsSold - before[1]
			runs[k][2] += r.stats.boostersOpened - before[2]
	var close := true
	for k in 3:
		if runs[0][k] <= 0 or absf(runs[1][k] - runs[0][k]) > 0.1 * runs[0][k]:
			close = false
	ok(close, "5 s catch-up ticks within 10% of 1 s ticks", str(runs))


## 3.2.5: staff work with the shop closed; routine Buy All fills storage.
func _test_325() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var now := 1795800001000
	var s := _busy_shop(sets, data.order, now)
	Game.set_open(s, false)
	ok(Game.closed_needs_catch_up(s), "closed shop with staff gets a catch-up")
	var day0: int = s.day
	var cust: int = s.stats.customers
	var opened: int = s.stats.boostersOpened
	var paid: float = s.stats.salariesPaid
	var from: int = int(s.lastTick)
	Game.catch_up_slice(s, sets, from, 3600, 0, Time.get_ticks_usec() + 60_000_000, true)
	ok(s.day == day0 and s.stats.customers == cust, "closed: no days, no customers with staff either")
	ok(s.stats.boostersOpened > opened and s.stats.salariesPaid > paid, "closed: staff work and are paid",
		"opened +%d, paid +%.2f" % [s.stats.boostersOpened - opened, s.stats.salariesPaid - paid])
	var empty := Game.new_state(sets, data.order, now)
	ok(not Game.closed_needs_catch_up(empty), "closed shop without staff skips its time away")
	# Buy All in a routine buys past the stock target; x1 stops there.
	var base: Dictionary = sets[data.order[0]]
	for rep in [1, 0]:
		var b := Game.new_state(sets, data.order, now)
		b.setupDone = true
		b.shopOpen = true
		Game.prepare(b, sets)
		Game.tick(b, sets, 0, now)
		b.money = 1e6
		for i in 4:
			Game.buy_upgrade(b, "storage")
		Game.hire(b)
		var r := Routines.create(b)
		r.steps = [{"do": "buy", "set": base.id, "rep": rep}]
		Routines.changed(b, r)
		Routines.assign(b.staff[0], r)
		var t := now
		for i in 3000:
			t += 1000
			Game.tick(b, sets, 1, t)
		var stock := int(JS.num(b.stock.get(base.id)))
		if rep == 1:
			ok(stock == int(b.rules.stockTarget), "routine Buy x1 stops at the stock target", str(stock))
		else:
			ok(stock > int(b.rules.stockTarget) and Game.storage_free(b) < 1, "routine Buy All fills storage past the target",
				"%d boosters, %d free" % [stock, Game.storage_free(b)])


## Grade queue journal (3.5.2 fix, shipped in 3.6.0). The estimated catch-up
## it shipped with was removed in 3.9.2 (Nicolas: simulate it all).
func _test_grade_journal() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var now := 1795900001000
	var base: Dictionary = sets[data.order[0]]
	# Grade queue: the journal of opened cards picks what a full rebuild picks.
	var res := []
	for journal in [true, false]:
		Grading.use_journal = journal
		var g := _grading_shop(sets, data.order, now)
		for i in 3:
			Game.buy_upgrade(g, "staffRoom")
			Game.hire(g)
		var r := Routines.create(g)
		r.steps = [{"do": "buy", "set": base.id, "rep": 1}, {"do": "open", "set": "@same", "rep": 1},
			{"do": "grade", "set": "@same", "rep": 1, "keep": 3.0, "val": 0.0, "svc": "economy", "op": "any", "gv": 0}]
		Routines.changed(g, r)
		for e in g.staff:
			Routines.assign(e, r)
		Game.set_random(Rng.seeded(5))
		_run(g, sets, 1800)
		res.append([g.money, g.stats.cardsGraded, g.stats.boostersOpened, JSON.stringify(g.binder), g.grading.boxes.size()])
	Grading.use_journal = true
	ok(res[0] == res[1] and res[0][1] > 0, "grade queue journal: same picks as a full rebuild", "graded %s / %s" % [res[0][1], res[1][1]])
	# 3.9.2: offline naps of idle staff give the same shop as no naps.
	var shop := _busy_shop(sets, data.order, 1795800001000)
	var copy: Dictionary = JSON.parse_string(SaveData.to_json(shop))
	var runs := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	for seed in [6, 7, 8]:
		for k in 2:
			Routines.naps = k == 0
			var st = SaveData.restore(copy, sets, data.order)
			Game.prepare(st, sets)
			Game.set_random(Rng.seeded(seed))
			var b := [st.stats.earned, st.stats.cardsSold, st.stats.boostersOpened]
			Game.catch_up_slice(st, sets, int(st.lastTick), 4 * 3600, 0, Time.get_ticks_usec() + 120_000_000, true)
			runs[k][0] += st.stats.earned - b[0]
			runs[k][1] += st.stats.cardsSold - b[1]
			runs[k][2] += st.stats.boostersOpened - b[2]
	Routines.naps = true
	var close := true
	for i in 3:
		if runs[1][i] <= 0 or absf(runs[0][i] - runs[1][i]) > 0.05 * runs[1][i]:
			close = false
	ok(close, "offline naps within 5% of a catch-up without them, 3 x 4 hours", str(runs))
	# 3.10.0: the native engine gave this exact save after an hour of the busy
	# shop, the same as the GDScript simulation it replaced (checked with both
	# before the GDScript one was removed). A change in the rules changes it:
	# check the change on purpose, then update NATIVE_HOUR.
	var st = SaveData.restore(JSON.parse_string(SaveData.to_json(shop)), sets, data.order)
	Game.prepare(st, sets)
	for cs in sets.values():
		cs.erase("_roll")
	Game.set_random(Rng.seeded(11))
	Game.catch_up_slice(st, sets, int(st.lastTick), 3600, 0, Time.get_ticks_usec() + 120_000_000, true)
	var saved: Dictionary = JSON.parse_string(SaveData.to_json(st)).state
	strip_achievements(saved)
	var h := JSON.stringify(saved).sha256_text()
	ok(h == NATIVE_HOUR, "native engine: same save after an hour as the GDScript simulation", h)


## Grading (3.3.0, save v11, docs/sdd/grading.md).
func _grading_shop(sets: Dictionary, order: Array, now: int) -> Dictionary:
	Game.set_random(Rng.seeded(7))
	var s := Game.new_state(sets, order, now)
	s.setupDone = true
	s.shopOpen = true
	s.seed = "grading-test"
	Game.prepare(s, sets)
	Game.tick(s, sets, 0, now)
	s.money = 1e6
	s.stats.earned = 5000
	var base: Dictionary = sets[order[0]]
	s.binder[base.id] = {}
	s.seen[base.id] = {}
	for c in base.cards:
		s.binder[base.id][c.id] = 3
		s.seen[base.id][c.id] = true
	s["_binderVer"] = 1
	Game.tick(s, sets, 1, now + 1000)
	return s


func _run(s: Dictionary, sets: Dictionary, seconds: int, step := 5) -> void:
	var t: int = int(s.lastTick)
	for i in range(0, seconds, step):
		t += step * 1000
		Game.tick(s, sets, step, t)


func _test_grading() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var now := 1795900001000
	var base: Dictionary = sets[data.order[0]]
	# Services: slower is cheaper.
	ok(Grading.fee("economy") < Grading.fee("standard") and Grading.fee("standard") < Grading.fee("express")
		and Grading.days("economy") > Grading.days("standard") and Grading.days("standard") > Grading.days("express"), "grading: faster services cost more")
	var ev := 0.0
	var sum := 0.0
	for g in Grading.GRADES:
		ev += g[1] * Grading.MULT[g[0]]
		sum += g[1]
	ok(absf(sum - 1.0) < 1e-9, "grading: grade odds add up to 1")
	var be := Grading.fee("economy") / (ev - 1.0)
	ok(be > 5.0 and be < 10.0, "grading: Economy pays off for holos, not for rares", "break-even $%.2f, average x%.2f" % [be, ev])
	# Seeded grades, close to the odds.
	Market.set_seed("grading-test")
	ok(Grading.roll(3, 1, "base", "4") == Grading.roll(3, 1, "base", "4"), "grading: a grade never rerolls")
	var count := {}
	for i in 20000:
		var g := Grading.roll(i, i % 20, "base", str(i % 97))
		count[g] = int(count.get(g, 0)) + 1
	var close := true
	for g in Grading.GRADES:
		close = close and absf(count.get(g[0], 0) / 20000.0 - g[1]) < 0.015
	ok(close, "grading: grades follow the odds", str(count))

	var s := _grading_shop(sets, data.order, now)
	ok(Grading.is_unlocked(s) and s.unlocked.slabs and s.unlocked.registry, "grading: unlocks with earnings")
	var holos: Array = base.cards.filter(func(c): return c.rarity == "holo")
	var items := holos.slice(0, 6).map(func(c): return [base, c])
	var money: float = s.money
	ok(Grading.send(s, items, "economy") == 6, "grading: a box of 6 goes out")
	ok(absf(money - s.money - 6 * Grading.fee("economy")) < 1e-6, "grading: fee per card")
	ok(Game.copies(s, base, holos[0]) == 2 and Grading.out_count(s) == 6, "grading: cards leave the binder")
	var box: Dictionary = s.grading.boxes[0]
	ok(absf(box.due - box.sent - Grading.days("economy")) < 1e-9 and absf(box.sent - Grading.day_now(s, int(s.lastTick))) < 1e-9 and not box.back, "grading: due after the service's days, from the moment it was sent")
	var room := Grading.slots_free(s)
	var sent := Grading.send(s, holos.map(func(c): return [base, c]), "express")
	ok(sent == mini(mini(holos.size(), Grading.BOX_MAX), room) and Grading.slots_free(s) == room - sent, "grading: a box fits the account's free slots", "%d of %d" % [sent, holos.size()])
	# 3.9.0: Registry incomplete picks the first set whose registry is not all 10s.
	var rp := _grading_shop(sets, data.order, now)
	var first_rel = Routines._released(rp, sets)[0].id
	ok(Routines.pick(rp, sets, {}, "@reg") == first_rel, "picker Registry incomplete: an empty registry counts")
	rp.registry[base.id] = {}
	for c in base.cards:
		rp.registry[base.id][c.id] = 10
	Grading._bump(rp, "_regVer") # the game writes the registry through Grading
	var nxt = Routines.pick(rp, sets, {}, "@reg")
	ok(nxt != base.id, "picker Registry incomplete skips a set with every card at 10", str(nxt))
	# 3.9.0: storage never goes over its cap (shipments wait, recall fits).
	var full := _grading_shop(sets, data.order, now)
	full.stock[base.id] = Game.stock_capacity(full) - Game.storage_used(full) + JS.num(full.stock.get(base.id))
	full.properties.ships.append({"g": "b:" + base.id, "n": 5, "arrive": full.day})
	full.shelf.append({"g": "b:" + base.id, "p": 4.0, "n": 3})
	Game.recall_shelf(full)
	_run(full, sets, 10)
	ok(Game.storage_used(full) <= Game.stock_capacity(full) and full.properties.ships.size() == 1 and full.shelf.size() == 1,
		"storage full: shipment waits, shelf stays", "%d / %d" % [Game.storage_used(full), Game.stock_capacity(full)])
	# 3.8.3: a box sent late in the day still travels the whole trip.
	var late := _grading_shop(sets, data.order, now)
	_run(late, sets, int(Game.DAY_SECONDS * 0.9))
	late.upgrades.gradingSpeed = 10
	Grading.send(late, holos.slice(0, 1).map(func(c): return [base, c]), "express")
	var lb: Dictionary = late.grading.boxes[0]
	_run(late, sets, int(Game.DAY_SECONDS * 0.3))
	var early_back: bool = lb.back
	_run(late, sets, int(Game.DAY_SECONDS * 0.3))
	ok(not early_back and lb.back and absf(Grading.days("express", late) - 0.5) < 1e-9, "grading: a box sent late in a day travels its whole trip")
	# 3.3.3: a huge cash pile (cash / fee past int range) still sends.
	var rich := _grading_shop(sets, data.order, now)
	rich.money = 1e24
	ok(Grading.send(rich, holos.slice(0, 2).map(func(c): return [base, c]), "express") == 2, "grading: sends with a huge cash pile")
	_run(s, sets, int(Game.DAY_SECONDS) * 2)
	ok(s.grading.boxes[1].back and not box.back, "grading: Express is back first")
	_run(s, sets, int(Game.DAY_SECONDS) * 7)
	ok(box.back and Grading.unseen(s).size() == 2, "grading: Economy back after 8 days, both unseen")
	ok(Grading.total_slabs(s) == 6 + sent and Grading.out_count(s) == 0, "grading: every card came back as a slab")
	var same := true
	for it in box.items:
		same = same and Grading.slab_count(s, it[0], it[1], int(it[2])) >= 1
	ok(same, "grading: slabs carry the box's grades")
	# 3.8.0: opening a box only marks it opened; its slabs stay in your slabs.
	# To slab case lists them, best first, while the case has room.
	var op := _grading_shop(sets, data.order, now)
	Grading.send(op, holos.slice(0, 8).map(func(c): return [base, c]), "express")
	_run(op, sets, int(Game.DAY_SECONDS) * 2)
	var ob: Dictionary = op.grading.boxes[0]
	var cap := Grading.case_capacity(op)
	ok(Grading.open_box(op, sets, ob) == 8 and ob.seen and op.slabCase.is_empty() and Grading.total_slabs(op) == 8,
		"grading: opening a box keeps its slabs in your slabs")
	ok(Grading.open_box(op, sets, ob) == 0, "grading: a box opens once")
	ok(not op.grading.boxes.has(ob), "grading: an opened box leaves the list")
	var keep_n: int = op.grading.boxes.size()
	op.grading.boxes.append({"id": 9999, "svc": "economy", "sent": 0, "due": 1.0, "back": true, "seen": true, "items": ob.items.duplicate(true)})
	Grading.sanitize(op, sets)
	ok(op.grading.boxes.size() == keep_n and op.grading.nextBox > 9999, "grading: boxes saved as opened are dropped on load")
	var went := Grading.box_to_case(op, sets, ob)
	var low_in := 10
	for it in op.slabCase:
		low_in = mini(low_in, int(it.g))
	var high_kept := 0
	for r in Grading.slab_rows(op, sets):
		high_kept = maxi(high_kept, r.g)
	ok(went == mini(8, cap) and op.slabCase.size() == went, "grading: To slab case fills the case", "%d of 8, case %d" % [went, cap])
	ok(low_in >= high_kept, "grading: the best slabs go to the case first", "%d >= %d" % [low_in, high_kept])
	ok(Grading.box_to_case(op, sets, ob) == 0, "grading: To slab case with a full case moves nothing")
	op.upgrades.slabCase = 1
	var more := Grading.box_to_case(op, sets, ob)
	ok(more == mini(8 - went, Grading.case_capacity(op) - went) and Grading.total_slabs(op) == 8 - went - more,
		"grading: To slab case moves the box's slabs left", "%d more" % more)
	# Registry: a better slab swaps the old one back.
	var c0: Dictionary = holos[0]
	Grading.add_slab(s, base.id, c0.id, 7, 1)
	Grading.add_slab(s, base.id, c0.id, 9, 1)
	var before := Grading.total_slabs(s)
	ok(Grading.register(s, sets, base.id, c0.id, 7) and Grading.reg_grade(s, base.id, c0.id) == 7, "registry: a slab goes in")
	ok(not Grading.register(s, sets, base.id, c0.id, 7) or Grading.slab_count(s, base.id, c0.id, 7) > 0, "registry: an equal grade does not replace")
	ok(Grading.register(s, sets, base.id, c0.id, 9) and Grading.reg_grade(s, base.id, c0.id) == 9 and Grading.slab_count(s, base.id, c0.id, 7) >= 1,
		"registry: a better slab swaps the old one back")
	ok(Grading.total_slabs(s) == before - 1, "registry: one slab held in the registry")
	# Tiers and the sale bonus.
	var t := Game.new_state(sets, data.order, now)
	Game.prepare(t, sets)
	var m0 := Game._sale_multiplier(t, base.id)
	t.registry[base.id] = {}
	for c in base.cards:
		t.registry[base.id][c.id] = 10
	Game._refresh_bonus(t, sets, base.id)
	var sc := Grading.registry_score(t, base)
	ok(sc.tier == 3 and absf(sc.frac - 1.0) < 1e-9, "registry: all 10s is Platinum")
	ok(absf(Game._sale_multiplier(t, base.id) / m0 - (1.0 + Game.milestone_bonus(t, base) + 0.10) / (1.0 + Game.milestone_bonus(t, base))) < 1e-9,
		"registry: Platinum adds 10% to sale price")
	# Slab case and collectors.
	var listed := 0
	for r in Grading.slab_rows(s, sets):
		listed += Grading.list_slab(s, sets, r.set.id, r.card.id, r.g, r.n, Game.tag_price(r.mv, -0.1))
	ok(listed == Grading.case_capacity(s) and Grading.case_free(s) == 0, "slab case: fills to its capacity", "%d" % listed)
	var earned: float = s.stats.earned
	_run(s, sets, 1800)
	ok(JS.num(s.stats.slabsSold) > 0 and s.stats.earned > earned, "slab case: collectors buy", "%d sold" % JS.num(s.stats.slabsSold))
	ok(Game.buy_upgrade(s, "slabCase") and Grading.case_capacity(s) == Grading.CASE_BASE + Grading.CASE_PER, "slab case: upgrade adds slots")
	var n_case: int = s.slabCase.size()
	ok(Grading.recall_case(s) == n_case and s.slabCase.is_empty(), "slab case: recall all")
	# Routines: grade cards not in the registry at 10, register 9+, sell the rest.
	var u := _grading_shop(sets, data.order, now)
	Game.buy_upgrade(u, "staffRoom")
	Game.hire(u)
	Game.hire(u)
	var r1 := Routines.create(u)
	r1.steps = [Routines.new_step("grade")]
	r1.steps[0].svc = "express"
	r1.steps[0].val = 0.0
	r1.steps[0].set = base.id
	var r2 := Routines.create(u)
	r2.steps = [Routines.new_step("slabreg"), Routines.new_step("slabsell")]
	Routines.changed(u, r1)
	Routines.changed(u, r2)
	Routines.assign(u.staff[0], r1)
	Routines.assign(u.staff[1], r2)
	_run(u, sets, int(Game.DAY_SECONDS) * 3)
	ok(JS.num(u.stats.cardsGraded) > 0 and Grading.out_count(u) <= Grading.slots(u), "routine Grade sends cards within the account",
		"%d graded" % JS.num(u.stats.cardsGraded))
	ok(JS.num(u.stats.slabsRegistered) > 0, "routine Registry puts 9+ slabs in", "%d" % JS.num(u.stats.slabsRegistered))
	var low := true
	for sid in u.registry:
		for cid in u.registry[sid]:
			low = low and u.registry[sid][cid] >= 9
	ok(low, "routine Registry only takes 9 and up")
	ok(u.slabCase.size() > 0 or JS.num(u.stats.slabsSold) > 0, "routine Sell slab fills the slab case")
	# 3.7.1: several copies of a card may be out at once, never past Keep.
	var dup := {}
	var many := false
	for b in u.grading.boxes:
		for it in b.items:
			var k: String = it[0] + ":" + it[1]
			dup[k] = int(dup.get(k, 0)) + 1
			many = many or dup[k] > 1
	var kept := true
	for c in base.cards:
		kept = kept and Game.copies(u, base, c) >= mini(3, int(JS.num(u.rules.keepCopies)))
	ok(many and kept, "routine Grade sends several copies of a card, keeping Keep")
	# 3.8.0: Max out caps copies of a card out at once; the conveyor hands
	# each step what the step before made.
	var m1 := _grading_shop(sets, data.order, now)
	var common: Dictionary = base.cards.filter(func(c): return c.rarity == "common")[0]
	var holo: Dictionary = base.cards.filter(func(c): return c.rarity == "holo")[0]
	Game.buy_upgrade(m1, "staffRoom")
	Game.hire(m1)
	var cw: Dictionary = m1.staff[0]
	var sg := Routines.new_step("grade")
	sg.set = "@same"
	sg.val = 0.0
	sg.op = "any"
	sg.keep = 1.0
	sg.max = 2
	cw["_hand"] = {"k": "cards", "items": [[base.id, common.id], ["nope", "x"]]}
	var ok_hand := _step(m1, sets, cw, sg)
	ok(ok_hand and _last_sent(m1) == common.id and cw._hand.items.size() == 1, "Grade on the hand picks a card from it, not the priciest in the binder",
		"%s %s" % [ok_hand, _last_sent(m1)])
	cw.erase("_hand")
	Grading.send(m1, [[base, holo]], "economy")
	var sm := sg.duplicate()
	sm.set = base.id
	sm.max = 1
	ok(_step(m1, sets, cw, sm) and _last_sent(m1) != holo.id, "Grade Max out 1 skips a card already out", _last_sent(m1))
	var sb := Routines.new_step("buy")
	sb.set = base.id
	var so := Routines.new_step("open")
	sg.keep = 0.0
	sg.max = 10
	cw["_rep"] = 0
	var stock0 := JS.num(m1.stock.get(base.id))
	var ok_buy := _step(m1, sets, cw, sb, true)
	var packs = _hand(cw, "packs")
	packs = packs.duplicate() if packs != null else null
	var ok_open := _step(m1, sets, cw, so, true)
	var pulled = _hand(cw, "cards")
	pulled = pulled.duplicate() if pulled != null else null
	var pulled_ids := {}
	for it in (pulled if pulled != null else []):
		pulled_ids[it[1]] = true
	var out0 := Grading.out_count(m1)
	var ok_grade := _step(m1, sets, cw, sg)
	var left := {}
	for it in (_hand(cw, "cards") if _hand(cw, "cards") != null else []):
		left[it[1]] = int(left.get(it[1], 0)) + 1
	var sent_id := ""
	for it in pulled:
		if int(left.get(it[1], 0)) > 0:
			left[it[1]] -= 1
		else:
			sent_id = it[1]
	ok(ok_buy and packs is Array and packs.size() == 1 and ok_open and JS.num(m1.stock.get(base.id)) == stock0 and pulled is Array and pulled.size() > 5
		and ok_grade and Grading.out_count(m1) == out0 + 1 and pulled_ids.has(sent_id), "conveyor: Buy hands its pack to Open, Open hands its cards to Grade", "%s %s %s %s %s %s %s" % [ok_buy, packs, ok_open, JS.num(m1.stock.get(base.id)) - stock0, ok_grade, Grading.out_count(m1) - out0, pulled_ids.keys()])
	# a failed Buy hands on nothing: Open does not touch storage
	cw.erase("_hand")
	cw["_rep"] = 0
	var cash: float = m1.money
	m1.money = 0.0
	_step(m1, sets, cw, sb, true)
	var opened0 := JS.num(m1.stats.boostersOpened)
	ok(not _step(m1, sets, cw, so) and JS.num(m1.stats.boostersOpened) == opened0 and cw.status == "nothing passed", "conveyor: nothing bought, nothing opened")
	m1.money = cash
	# 3.8.1: picking "<" from "any" tests against 10, not the old 0
	var rf := Routines.create(m1)
	rf.steps = [Routines.new_step("slabbulk")]
	Routines.set_field(m1, rf, 0, "op", "lt")
	var fixed_ok: bool = rf.steps[0].gv == 10
	var raw := {"routines": [{"id": 999, "name": "x", "steps": [{"do": "slabbulk", "set": "@any", "rep": 0, "op": "lt", "gv": 0}]}]}
	ok(fixed_ok and Routines._fix_gv("lt", 0) == 10 and Routines._fix_gv("any", 0) == 0, "slab step test from any gets grade 10")
	# Grading upgrades
	ok(Grading.slots_at(13) == 10000 and Grading.slots_at(0) == 20, "grading account goes to 10,000")
	m1.upgrades.gradingFee = 10
	m1.upgrades.gradingSpeed = 10
	ok(is_equal_approx(Grading.fee("express", m1), 20.0) and is_equal_approx(Grading.days("economy", m1), 4.0) and is_equal_approx(Grading.days("express", m1), 0.5),
		"grading deal halves fees, speed halves days")
	var g10 := Routines.new_step("grade")
	g10.op = "ge"
	g10.gv = 11
	ok(not Grading.op_ok("lt", 10, 10) and Grading.op_ok("none", 0, 0) and Grading.op_ok("le", 9, 9) and not Grading.op_ok("gt", 9, 9), "routine registry tests")
	# 3.7.0: Open box sends returned slabs to the case; Upgrade registry also
	# takes the better ones back out of the case.
	var w := _grading_shop(sets, data.order, now)
	Game.buy_upgrade(w, "staffRoom")
	Game.hire(w)
	Game.hire(w)
	var w1 := Routines.create(w)
	w1.steps = [Routines.new_step("grade")]
	w1.steps[0].svc = "express"
	w1.steps[0].val = 0.0
	w1.steps[0].op = "any"
	var w2 := Routines.create(w)
	w2.steps = [Routines.new_step("slabopen"), Routines.new_step("slabreg")]
	w2.steps[1].op = "any"
	Routines.changed(w, w1)
	Routines.changed(w, w2)
	Routines.assign(w.staff[0], w1)
	Routines.assign(w.staff[1], w2)
	_run(w, sets, int(Game.DAY_SECONDS) * 3)
	var backs: int = w.grading.boxes.filter(func(b): return b.back).size()
	ok(backs == 0 and JS.num(w.stats.cardsGraded) > 0, "routine Open box opens the boxes that are back", "%d back" % backs)
	ok(JS.num(w.stats.slabsRegistered) > 0, "routine Upgrade registry takes slabs from the slab case", "%d" % JS.num(w.stats.slabsRegistered))
	var better := false
	for it in w.slabCase:
		better = better or int(it.g) > Grading.reg_grade(w, it.s, it.c)
	ok(not better, "no slab in the case beats the registry after Upgrade registry")
	# Boxes > Open all
	var oa := _grading_shop(sets, data.order, now)
	var spare: Array = Game.spares(oa, sets, 0.0, null).slice(0, 3)
	Grading.send(oa, spare.map(func(x): return [x.set, x.card]), "express")
	_run(oa, sets, int(Game.DAY_SECONDS) * 2)
	var un: int = Grading.unseen(oa).size()
	var r_all := Grading.open_all(oa, sets)
	ok(un > 0 and r_all[0] == un and Grading.unseen(oa).is_empty() and r_all[1] == 3 and oa.slabCase.is_empty(), "Open all opens every box that is back", str(r_all))
	# Save: round trip, and a v10 save gets empty grading fields.
	var file = JSON.parse_string(SaveData.to_json(u))
	var back = SaveData.restore(file, sets, data.order)
	ok(back is Dictionary and back.slabs.hash() == JSON.parse_string(JSON.stringify(u.slabs)).hash() 		and back.registry.size() == u.registry.size() and back.grading.boxes.size() == u.grading.boxes.size()
		and back.slabCase.size() == u.slabCase.size(), "save v11 keeps slabs, registry, boxes and the slab case")
	ok(back is Dictionary and back.routines[0].steps[0].svc == "express" and back.routines[1].steps[0].do == "slabreg", "save keeps grading routine steps")
	var old = JSON.parse_string(SaveData.to_json(Game.new_state(sets, data.order, now)))
	old.saveVersion = 10
	for k in ["grading", "slabs", "registry", "slabCase"]:
		old.state.erase(k)
	for k in Game.GRADING_UPGRADES:
		old.state.upgrades.erase(k)
	var mig = SaveData.restore(old, sets, data.order)
	ok(mig is Dictionary and mig.grading.boxes.is_empty() and mig.slabs.is_empty() and mig.registry.is_empty() and mig.slabCase.is_empty()
		and mig.upgrades.slabCase == 0 and not mig.unlocked.grading, "save v10 -> v11: grading starts empty")
	Game.set_random()


func _test_32() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	# v9 -> v10: old saves get an empty name; a name set by Rename is kept.
	var old := {"game": "idlecardshop", "saveVersion": 9, "state": {"money": 50, "seed": "x"}}
	var r = SaveData.restore(old, sets, data.order)
	ok(r is Dictionary and r.shopName == "", "v9 save gets an empty shop name")
	old.state["shopName"] = "Dusty Otter"
	r = SaveData.restore(old, sets, data.order)
	ok(r.shopName == "Dusty Otter", "a name written into a v9 file is kept")
	old.state["shopName"] = "  " + "x".repeat(60)
	r = SaveData.restore(old, sets, data.order)
	ok(r.shopName.length() == 40, "names are cut to 40", str(r.shopName.length()))
	old.state["shopName"] = 12
	r = SaveData.restore(old, sets, data.order)
	ok(r.shopName == "", "a bad name is dropped")
	ok(SaveData.shop_name("") == "IdleCardShop" and SaveData.shop_name(" Fox ") == "Fox", "empty name shows IdleCardShop")
	var long := 0
	for a in Strings.NAME_ADJECTIVES:
		for n in Strings.NAME_NOUNS:
			long = maxi(long, ("%s %s" % [a, n]).length())
	ok(long <= 40 and Strings.random_shop_name().split(" ").size() == 2, "random names: adjective + noun, at most 40", str(long))
	# Save slots in a temp folder.
	var dir := "user://test-saves-%d/" % Time.get_ticks_usec()
	SaveData.dir_override = dir
	var a := Game.new_state(sets, data.order, 1795800001000)
	a.setupDone = true
	a.shopName = "Shop A"
	a.binder[data.order[0]] = {sets[data.order[0]].cards[0].id: 3}
	var b := Game.new_state(sets, data.order, 1795800001000)
	b.setupDone = true
	b.shopName = "Shop B"
	var ia := SaveData.new_slot_id()
	SaveData.slot = ia
	ok(SaveData.save_local(a), "save shop A")
	SaveData.save_local(a)
	var ib := ia + "b"
	SaveData.slot = ib
	SaveData.save_local(b)
	var list := SaveData.list_slots()
	ok(list.size() == 2, "two saves listed", str(list.size()))
	ok(FileAccess.file_exists(SaveData.slot_path(ia) + ".1"), "each save keeps its own backups")
	var ma := SaveData.read_meta(ia)
	ok(ma.name == "Shop A" and ma.cards == 3 and data.order[0] in ma.sets, "meta: name, cards, collections used", str(ma))
	ok(SaveData.slots_using(data.order[0]).map(func(m): return m.id) == [ia], "remove confirm finds the save that uses a collection")
	ok(SaveData.rename_slot(ib, "Renamed B") and SaveData.load_slot(ib, sets, data.order).shopName == "Renamed B" and SaveData.read_meta(ib).name == "Renamed B", "rename a save that is not loaded")
	var la = SaveData.load_slot(ia, sets, data.order)
	ok(la is Dictionary and la.shopName == "Shop A" and la.binder[data.order[0]].size() == 1, "load a save back")
	SaveData.delete_slot(ia)
	ok(SaveData.list_slots().size() == 1 and not FileAccess.file_exists(SaveData.slot_path(ia) + ".1"), "delete removes a save with its backups")
	SaveData.delete_slot(ib)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
	SaveData.dir_override = ""
	SaveData.slot = ""
	# The test set used when no collection is installed.
	var path := GameData.content_root() + "data/placeholder.json"
	var built := GameData.build_collections([path], [GameData.read_json(path)], [""])
	ok(built.order == ["placeholder"], "test set loads")
	if built.order.size():
		var ph: Dictionary = built.sets.placeholder
		var rar := {}
		for c in ph.cards:
			rar[c.rarity] = rar.get(c.rarity, 0) + 1
		ok(rar.size() == ph.rarities.size() and rar.values().all(func(n): return n == 1), "test set: one card per rarity", str(rar))
		var ps := Game.new_state(built.sets, built.order, 1795800001000)
		ps.setupDone = true
		ps.money = 1000
		Game.tick(ps, built.sets, 0, 1795800001000)
		var bought := Game.buy_boosters(ps, ph, 2)
		var opened := Game.open_boosters(ps, built.sets, ph, bought)
		ok(bought == 2 and opened.size() > 0, "test set: buy and open boosters", "%d bought, %d opened" % [bought, opened.size()])
	ok(load("res://scripts/ui/start_menu.gd").can_instantiate(), "start menu script loads")


func _bulk_buy_state(sets: Dictionary, order: Array, now: int, left_frac: float) -> Dictionary:
	var s := Game.new_state(sets, order, now)
	s.setupDone = true
	Game.prepare(s, sets)
	Game.tick(s, sets, 0, now)
	s.upgrades.storage = Game.UPGRADES.storage.max
	s.properties.warehouses = [{"id": 1, "level": 100000}]
	var m := Game.supply(s, sets[order[0]])
	m.left = floorf(m.printed * left_frac)
	return s


## Buy Max is one formula with about the same total as one at a time (3.4.3).
func _test_logic_log() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var now := 1795800001000
	var s := Game.new_state(sets, data.order, now)
	s.setupDone = true
	s.shopOpen = true
	Game.tick(s, sets, 0, now)
	s.money = 1000.0
	var emp = Game.hire(s)
	var r := Routines.create(s, "Log")
	Routines.assign(emp, r)
	LogicLog.set_level_name("info")
	LogicLog.clear()
	for i in 120:
		Game.tick(s, sets, 1, now + (i + 1) * 1000)
	var lines := LogicLog.pending()
	var buys := Array(lines).filter(func(l): return l.contains("#1 Buy Least complete -> base") and l.contains(": ok"))
	ok(buys.size() > 0, "logic log: routine buys are logged with the picked set", str(lines.size()))
	# A waiting employee retries every tick; the same skip is written once.
	s.money = 0.5
	s.rules.cashReserve = 0
	s.shopOpen = false # no sales meanwhile: the cash stays short
	LogicLog.clear()
	for i in 60:
		Game.tick(s, sets, 1, now + (200 + i) * 1000)
	s.shopOpen = true
	lines = LogicLog.pending()
	var waits := Array(lines).filter(func(l): return l.contains("skip: cash reserve"))
	ok(waits.size() <= 1, "logic log: a repeated skip is written once", "%d lines" % waits.size())
	# 3.5.1: a routine Open takes packs from the warehouses when the shop has none.
	s.money = 100000.0
	s.properties.warehouses.append({"id": 999, "level": 1})
	var bid: String = data.order[0]
	s.stock[bid] = 0
	s.properties.goods["b:" + bid] = 3.0
	var e2: Dictionary = s.staff[0]
	e2["_cur"] = bid
	e2.erase("_hand")
	e2["_rep"] = 0
	ok(_step(s, sets, e2, {"do": "open", "set": "@same", "rep": 1}) and Game.warehouse_owned(s, "b:" + bid) == 2.0,
		"routine Open takes a pack from the warehouse", str(Game.warehouse_owned(s, "b:" + bid)))
	s.properties.goods.erase("b:" + bid)
	ok(not _step(s, sets, e2, {"do": "open", "set": "@same", "rep": 1}) and e2.status == "no packs", "routine Open: no packs anywhere")
	# Quiet (catch-up): each key writes QUIET_LINES lines, then only counts.
	LogicLog.clear()
	LogicLog.begin_quiet()
	for i in 100:
		LogicLog.i("test", "line %d" % i, "k")
	ok(LogicLog.pending().size() == LogicLog.QUIET_LINES, "logic log: catch-up caps lines per key", str(LogicLog.pending().size()))
	LogicLog.end_quiet("test")
	ok(Array(LogicLog.pending()).any(func(l): return l.contains("80 more")), "logic log: catch-up summary counts the rest")
	LogicLog.set_level_name("off")
	LogicLog.clear()
	LogicLog.i("test", "hidden")
	ok(LogicLog.pending().is_empty(), "logic log: off writes nothing")
	LogicLog.set_level_name("info")
	LogicLog.clear()
	# Rolls: logic.log -> .1 at start.
	var path := "user://test_logic.log"
	LogicLog.start(path)
	LogicLog.i("test", "first")
	LogicLog.stop()
	LogicLog.start(path)
	LogicLog.stop()
	ok(FileAccess.file_exists(path + ".1") and FileAccess.get_file_as_string(path + ".1").contains("first"), "logic log: previous run kept as .1")
	for k in ["", ".1", ".2", ".3"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + k))


func _test_bulk_buy() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var base: Dictionary = sets[data.order[0]]
	var now := 1795800001000
	for c in [[1.0, 3000.0, 1e9], [0.05, 500.0, 1e9], [0.3, 1e9, 30000.0], [0.021, 1e9, 1e9], [1.0, 1e12, 1e9]]:
		var a := _bulk_buy_state(sets, data.order, now, c[0])
		var b := _bulk_buy_state(sets, data.order, now, c[0])
		a.money = c[1]
		b.money = c[1]
		var n := 0
		while n < int(c[2]) and Game.buy_booster(a, base):
			n += 1
		var k := Game.buy_boosters(b, base, int(c[2]))
		var pa: float = c[1] - a.money
		var pb: float = c[1] - b.money
		var near := absf(k - n) <= maxi(1, n / 100000) and absf(pa - pb) <= 1e-4 * pa + Game.booster_price(a, base)
		var same_place: bool = JS.num(a.stock.get(base.id)) + JS.num(a.properties.goods.get("b:" + base.id)) == float(n) \
			and JS.num(b.stock.get(base.id)) + JS.num(b.properties.goods.get("b:" + base.id)) == float(k) and b.money >= 0
		ok(near and same_place and float(Game.supply(b, base).left) == float(Game.supply(a, base).left) + n - k,
			"bulk buy close to one at a time (left %s, cash %s)" % [c[0], c[1]], "%d vs %d, paid $%.4f vs $%.4f" % [n, k, pa, pb])
	# A huge cash pile: Max is one formula.
	var h := _bulk_buy_state(sets, data.order, now, 1.0)
	h.money = 1e30
	var t0 := Time.get_ticks_usec()
	var got := Game.buy_boosters(h, base, 1_000_000_000)
	var us := Time.get_ticks_usec() - t0
	ok(got > 0 and Game.sold_out(h, base) and h.money > 0, "Max with a huge cash pile buys the whole supply", str(got))
	ok(us < 5000, "Max with a huge cash pile is instant", "%d us" % us)
	print("bulk buy of %d boosters: %d us" % [got, us])


func _test_collection_packs() -> void:
	var before := GameData.load_collections()
	var dir := "user://test-collection-packs/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + f))
	_write_pack(ProjectSettings.globalize_path(dir + "zz-test.zip"), "zz-test", 3, {"1": [0.1, 0.1, 0.8, 0.5]})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir + "ignored"))
	CollectionPacks.dir_override = dir
	var data := GameData.load_collections()
	var s = data.sets.get("zz-test")
	ok(s != null, "collection pack loads")
	if s == null:
		CollectionPacks.dir_override = ""
		return
	ok(data.order.size() == before.order.size() + 1 and data.order[-1] == "zz-test", "pack comes after the built-in collections",
		"%d -> %d" % [before.order.size(), data.order.size()])
	ok(s.release_index == data.order.size() - 1 and s.cards.size() == 3, "pack has its release slot and cards")
	var c: Dictionary = s.cards[0]
	ok(c.image == "res://images/zz-test/1.png" and FileAccess.file_exists(c.image), "pack image path resolves", str(c.image))
	ok(Foil.mode_for(s, c) == Foil.MODES.gold and Foil.mode_for(s, s.cards[1]) == 0, "rarity foil from the collection JSON")
	ok(Foil.rect_of("zz-test", "1") == [0.1, 0.1, 0.8, 0.5], "pack artwork window")
	var base_set: Dictionary = before.sets[before.order[0]]
	ok(Foil.mode_for(base_set, {"rarity": "holo"}) == Foil.MODES.holo or not base_set.rarities.has("holo"), "old rarity keys keep their foil")
	ok(base_set.cards[0].get("image", "") == "" or not String(base_set.cards[0].image).is_absolute_path(), "built-in image paths stay relative")
	# A pack with a built-in id replaces it where it stands.
	var first: String = before.order[0]
	_write_pack(ProjectSettings.globalize_path(dir + first + ".zip"), first, 2)
	data = GameData.load_collections()
	ok(data.order[0] == first and data.sets[first].cards.size() == 2 and data.sets[first].image_root == "res://",
		"pack replaces the built-in collection in place")
	ok(data.order.size() == before.order.size() + 1, "no duplicate collection")
	var st := Game.new_state(data.sets, data.order, 1795800001000)
	ok(st is Dictionary, "a new game starts with packs installed")
	# The state file orders packs (release order) and survives a round trip.
	_write_pack(ProjectSettings.globalize_path(dir + "aa-test.zip"), "aa-test", 2)
	var cs := CollectionPacks.load_state()
	ok(cs.sources == CollectionPacks.DEFAULT_SOURCES and cs.installed.is_empty(), "collections state defaults")
	cs.installed = {"zz-test": {"file": "zz-test.zip", "rank": 1}, "aa-test": {"file": "aa-test.zip", "rank": 2}}
	ok(CollectionPacks.save_state(cs), "collections state saves")
	var ids := CollectionPacks.mount_installed().map(func(p): return String(p).get_file().get_basename())
	ok(ids.find("zz-test") >= 0 and ids.find("zz-test") < ids.find("aa-test"), "packs load in rank order", str(ids))
	var pk := CollectionPicker.new()
	ok(pk is VBoxContainer, "collections screen script loads")
	# 3.9.2: once the list is in, Download is enabled (it stayed off since 3.2.0).
	pk._st = CollectionPacks.load_state()
	pk._list = VBoxContainer.new()
	pk._status = Label.new()
	pk._go = Button.new()
	pk._go.disabled = true
	pk._catalogs = [{"repo": "x/y", "name": "Test", "items": [{"id": "zz-new", "name": "New", "file": "zz-new.zip", "size": 10, "sha256": "a", "url": "", "source": "x/y", "rank": 0}]}]
	pk._want = {"zz-new": true}
	pk._render()
	ok(not pk._go.disabled and pk._go.text.begins_with("Download 1"), "collections: Download is on after the list loads", pk._go.text)
	pk._list.free()
	pk._status.free()
	pk._go.free()
	pk.free()
	CollectionPacks.dir_override = ""
