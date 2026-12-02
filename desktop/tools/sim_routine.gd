extends SceneTree
## Runs staff routines headless with the logic log on and writes it to a file,
## to read what each employee decided and why (docs/sdd/logic-log.md).
## godot --headless --path desktop --script res://tools/sim_routine.gd -- <out.log> [hours] [level] [save.json|-] [all]
## Without a save: a new shop with $2,000, 2 staff on the default routine,
## [all] releases every collection now. level: debug | info (default).


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://sim_routine.log"
	var hours := float(args[1]) if args.size() > 1 else 2.0
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var acc = GameData.read_json(GameData.content_root() + "data/accessories.json")
	Game.set_accessories(acc.items)
	PerfLog.enabled = false
	Game.set_random(Rng.seeded(7))
	LogicLog.set_level_name(args[2] if args.size() > 2 else "info")
	LogicLog.start(out)
	var state
	if args.size() > 3 and args[3] != "-":
		state = SaveData.restore(GameData.read_json(args[3]), sets, data.order)
		if state is String:
			printerr(state)
			quit(1)
			return
	else:
		var now := 1795800001000
		state = Game.new_state(sets, data.order, now)
		state.setupDone = true
		state.tutorial.skipped = true
		state.shopOpen = true
		Game.tick(state, sets, 0, now)
		if args.size() > 4 and args[4] == "all":
			DebugTools.release_all(state, sets, {})
		state.money = 2000.0
		state.upgrades.staffRoom = 3
		for i in 2:
			var e = Game.hire(state)
			Routines.assign(e, null)
		var r := Routines.create(state, "Sets")
		for e in state.staff:
			Routines.assign(e, r)
	Game.prepare(state, sets)
	var from := int(state.lastTick)
	var total := int(hours * 3600)
	var done := 0
	while done < total:
		done += 1
		Game.tick(state, sets, 1, from + done * 1000)
		if done % 600 == 0:
			LogicLog.flush(true)
	LogicLog.stop()
	print("simulated %d s, money %.2f, bought %d opened %d sold %d -> %s" % [total, state.money, state.stats.boostersBought,
		state.stats.boostersOpened, state.stats.cardsSold, LogicLog.path()])
	quit(0)
