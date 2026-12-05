extends SceneTree
## Runs a save's catch-up twice, with the native core and with the GDScript
## twins, and compares the saves (docs/sdd/native-core.md).
## godot --headless --path desktop --script res://tools/native_parity.gd -- <save.json> <seconds>


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var acc = GameData.read_json(GameData.content_root() + "data/accessories.json")
	Game.set_accessories(acc.items)
	Achievements.register()
	PerfLog.enabled = false
	LogicLog.set_level_name("info")
	LogicLog.begin_quiet()
	var text := FileAccess.get_file_as_string(args[0])
	var total := int(args[1])
	var keep = Game.native
	if keep == null:
		printerr("native core not loaded")
		quit(1)
		return
	var outs := []
	var times := []
	for k in 2:
		Game.native = keep if k == 0 else null
		Game.set_random(Rng.seeded(7))
		for cs in sets.values():
			cs.erase("_roll")
		var state = SaveData.restore(JSON.parse_string(text), sets, data.order)
		Game.prepare(state, sets)
		var from := int(state.lastTick)
		var done := 0
		var t0 := Time.get_ticks_usec()
		while done < total:
			done = Game.catch_up_slice(state, sets, from, total, done, Time.get_ticks_usec() + 40_000, true)
		times.append((Time.get_ticks_usec() - t0) / 1000.0)
		var saved: Dictionary = JSON.parse_string(SaveData.to_json(state)).state
		strip_achievements(saved)
		outs.append(saved)
	Game.native = keep
	print("native %.0f ms, GDScript %.0f ms" % times)
	var diffs := []
	_diff(outs[0], outs[1], "state", diffs)
	if diffs.is_empty():
		print("SAME save after %d s" % total)
	else:
		print("DIFFERENT (%d):" % diffs.size())
		for d in diffs.slice(0, 30):
			print("  " + d)
	quit(0 if diffs.is_empty() else 1)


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


func _diff(a, b, path: String, out: Array) -> void:
	if out.size() > 200:
		return
	if a is Dictionary and b is Dictionary:
		for k in a:
			if not b.has(k):
				out.append("%s.%s only native" % [path, k])
			else:
				_diff(a[k], b[k], "%s.%s" % [path, k], out)
		for k in b:
			if not a.has(k):
				out.append("%s.%s only GDScript" % [path, k])
	elif a is Array and b is Array:
		if a.size() != b.size():
			out.append("%s size %d vs %d" % [path, a.size(), b.size()])
		for i in mini(a.size(), b.size()):
			_diff(a[i], b[i], "%s[%d]" % [path, i], out)
	elif typeof(a) != typeof(b) or a != b:
		out.append("%s: %s vs %s" % [path, str(a), str(b)])
