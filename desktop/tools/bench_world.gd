extends SceneTree
## Native world catch-up timing: one slice vs 40 ms slices, and load/store cost.
## godot --headless --path desktop --script res://tools/bench_world.gd -- <save.json> <seconds>


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var acc = GameData.read_json(GameData.content_root() + "data/accessories.json")
	Game.set_accessories(acc.items)
	Achievements.register()
	PerfLog.enabled = false
	LogicLog.set_level_name("off")
	var text := FileAccess.get_file_as_string(args[0])
	var total := int(args[1])
	for slice in [40_000, 600_000_000]:
		Game.set_random(Rng.seeded(7))
		var state = SaveData.restore(JSON.parse_string(text), sets, data.order)
		Game.prepare(state, sets)
		var from := int(state.lastTick)
		var done := 0
		var n := 0
		var t0 := Time.get_ticks_usec()
		while done < total:
			done = Game.catch_up_slice(state, sets, from, total, done, Time.get_ticks_usec() + slice, true)
			n += 1
		print("slice %d us: %d calls, %.0f ms" % [slice, n, (Time.get_ticks_usec() - t0) / 1000.0])
		var t1 := Time.get_ticks_usec()
		for i in 20:
			Game.tick(state, sets, 0, from + total * 1000)
		print("  tick(0) with load/store: %.2f ms each" % ((Time.get_ticks_usec() - t1) / 20000.0))
	quit(0)
