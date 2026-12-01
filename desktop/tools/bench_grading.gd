extends SceneTree
## Grading money over 12 market days with one employee on a grading routine:
## godot --headless --path desktop --script res://tools/bench_grading.gd


func _initialize() -> void:
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	for svc in Grading.SERVICE_KEYS:
		for minv in [0.0, 8.0, 20.0, 40.0]:
			Game.set_random(Rng.seeded(5))
			var now := 1795900001000
			var s := Game.new_state(sets, data.order, now)
			s.setupDone = true
			s.shopOpen = true
			s.seed = "bench-grading"
			Game.prepare(s, sets)
			Game.tick(s, sets, 0, now)
			s.money = 1e6
			s.stats.earned = 5000
			for id in data.order:
				var st: Dictionary = sets[id]
				s.binder[id] = {}
				s.seen[id] = {}
				for c in st.cards:
					s.binder[id][c.id] = 2
					s.seen[id][c.id] = true
			for i in 5:
				Game.buy_upgrade(s, "gradingSlots")
				Game.buy_upgrade(s, "slabCase")
			Game.hire(s)
			var r := Routines.create(s)
			var g := Routines.new_step("grade")
			g.svc = svc
			g.val = minv
			g.op = "any"
			g.rep = 5
			r.steps = [g, Routines.new_step("slabsell")]
			Routines.changed(s, r)
			Routines.assign(s.staff[0], r)
			var t := now
			for i in int(Game.DAY_SECONDS) * 12 / 5:
				t += 5000
				Game.tick(s, sets, 5, t)
			var fees := 0.0
			var sales := 0.0
			for e in s.ledger:
				fees += JS.num(e.out.get("grading"))
				sales += JS.num(e["in"].get("slabs"))
			print("%-9s min $%-3d graded %4d  sold %4d  fees %9s  slab sales %9s  in case %d, slabs %d" % [svc, minv, JS.num(s.stats.cardsGraded),
				JS.num(s.stats.slabsSold), Fmt.money(fees), Fmt.money(sales), s.slabCase.size(), Grading.total_slabs(s)])
	quit()
