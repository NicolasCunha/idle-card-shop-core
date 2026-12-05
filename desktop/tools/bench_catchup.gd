extends SceneTree
## Offline catch-up benchmark: loads a save, replays N seconds like the game's
## catch-up and prints how long it took and what the shop did meanwhile.
## godot --headless --path desktop --script res://tools/bench_catchup.gd -- <save.json> <seconds> [step] [log level]
## step 0 (default) = the game's own catch_up_slice; N = fixed N-second ticks.
## Fixed RNG seed, so two runs of the same code give the same numbers.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var acc = GameData.read_json(GameData.content_root() + "data/accessories.json")
	Game.set_accessories(acc.items)
	Achievements.register()
	PerfLog.enabled = false
	LogicLog.set_level_name(args[3] if args.size() > 3 else "info")
	LogicLog.begin_quiet() # like the game's catch-up
	Game.set_random(Rng.seeded(7))
	var file = GameData.read_json(args[0])
	var state = SaveData.restore(file, sets, data.order)
	if state is String:
		printerr(state)
		quit(1)
		return
	Game.prepare(state, sets)
	var total := int(args[1])
	var from := int(state.lastTick)
	Game.prof = {}
	var t0 := Time.get_ticks_usec()
	var done := 0
	var step := int(args[2]) if args.size() > 2 else 0
	var b0 = {"earned": state.stats.earned, "sold": state.stats.cardsSold, "opened": state.stats.boostersOpened, "bought": state.stats.boostersBought, "cust": state.stats.customers, "slabs": JS.num(state.stats.get("slabsSold")), "graded": JS.num(state.stats.get("cardsGraded")), "reg": JS.num(state.stats.get("slabsRegistered"))}
	if step <= 0:
		while done < total:
			done = Game.catch_up_slice(state, sets, from, total, done, Time.get_ticks_usec() + 40_000, true)
	else:
		Game.quiet = true
		Game.pause_releases = true
		while done < total:
			var dt := mini(step, total - done)
			done += dt
			Game.tick(state, sets, dt, from + done * 1000)
	print("delta earned %.0f sold %d opened %d bought %d customers %d slabsSold %d graded %d registered %d" % [state.stats.earned - b0.earned, state.stats.cardsSold - b0.sold, state.stats.boostersOpened - b0.opened, state.stats.boostersBought - b0.bought, state.stats.customers - b0.cust, JS.num(state.stats.get("slabsSold")) - b0.slabs, JS.num(state.stats.get("cardsGraded")) - b0.graded, JS.num(state.stats.get("slabsRegistered")) - b0.reg])
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	var keys: Array = Game.prof.keys()
	keys.sort_custom(func(a, b): return Game.prof[a][0] > Game.prof[b][0])
	for k in keys:
		print("  %-28s %9.0f ms  %8d calls" % [k, Game.prof[k][0] / 1000.0, Game.prof[k][1]])
	print("catch-up %d s in %.0f ms (%.0f sim-s per s), money %.2f sold %d" % [total, ms, total / (ms / 1000.0), state.money, state.stats.cardsSold])
	quit(0)
