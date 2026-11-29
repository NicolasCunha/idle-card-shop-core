extends TabPanel
## Staff (ui.js PANELS.staff): hire, main and backup jobs per collection or a
## routine, skills with training, salary and firing, and the shop rules.
## With up to 30 employees a full rebuild costs hundreds of ms, so the tab only
## rebuilds when staff join or leave; each employee card and the Routines box
## are rebuilt on their own when what they show changes (see refresh).

var _cards := {} # employee id -> {sig, emp, node, live, work}
var _grid: GridContainer
var _rhost: VBoxContainer
var _rsig := ""
var _built_sig := ""
var _gen := 0
const FIRST_CARDS := 6
const CARDS_PER_FRAME := 3


func _show_routines() -> bool:
	return App.state.staff.size() >= 2 or App.state.routines.size() > 0


func sig() -> String:
	var s := App.state
	var parts: Array = [s.staff.size(), Game.max_staff(s), App.order.size(), App.lock_sig(), _show_routines()]
	for e in s.staff:
		parts.append(e.id)
	return "|".join(parts.map(func(x): return str(x)))


## What a card's controls depend on; the card is rebuilt only when this changes.
func _card_sig(e: Dictionary) -> String:
	var lv := ""
	for k in Game.SKILL_KEYS:
		lv += "m" if e.skills[k].lvl >= Game.MAX_SKILL else "."
	var r = e.get("routine")
	return "%s/%s/%s/%s/%s/%s/%s/%s" % [e.task, e["set"], e.get("task2"), e.get("set2"), e.training.skill if e.training else "", lv,
		r, Routines.find(App.state, r) != null]


func _routines_sig() -> String:
	var parts := []
	for r in App.state.routines:
		parts.append("%s:%s" % [r.id, r.name])
	for e in App.state.staff:
		parts.append(str(e.get("routine")))
	return ",".join(parts)


## A forced redraw with the same staff only refreshes: no full rebuild.
func rebuild() -> void:
	if _built_sig != "" and _built_sig == sig() and get_child_count() > 0 and is_instance_valid(_grid):
		refresh()
		return
	super.rebuild()
	_built_sig = sig()


func refresh(idle := false) -> void:
	if is_instance_valid(_grid):
		var rs := _routines_sig()
		if rs != _rsig:
			_rsig = rs
			_build_routines_box()
			for id in _cards:
				var c: Dictionary = _cards[id]
				if c.work and is_instance_valid(c.work):
					_fill_work(c.work, c.emp)
		for e in App.state.staff:
			var c = _cards.get(e.id)
			if c == null or not is_same(c.emp, e):
				continue
			if c.sig != _card_sig(e):
				var old: Control = c.node
				var at := old.get_index()
				_make_card(e)
				_grid.add_child(_cards[e.id].node)
				_grid.move_child(_cards[e.id].node, at)
				_grid.remove_child(old)
				old.queue_free()
	super.refresh(idle)


func _make_card(e: Dictionary) -> void:
	var before := _live.size()
	var node := _emp_card(e)
	var mine := _live.slice(before)
	_live.resize(before)
	var work = node.get_meta("work") if node.has_meta("work") else null
	_cards[e.id] = {"sig": _card_sig(e), "emp": e, "node": node, "live": mine, "work": work}


func _cur_job(e: Dictionary):
	var jobs := Game.jobs_of(e)
	var i: int = int(e.get("_job", 0))
	if i < jobs.size():
		return jobs[i]
	return jobs[0] if jobs.size() else null


func _job_row(e: Dictionary, slot: int) -> HBoxContainer:
	var task = e.get("task2") if slot == 2 else e.task
	var sid = e.get("set2") if slot == 2 else e["set"]
	var items: Array = [["", "None"]]
	for k in Game.SKILL_KEYS:
		items.append([k, Strings.SKILL_NAMES[k]])
	var job := U.option(items, task if task else "", func(v):
		var t = v if v != "" else null
		App.main.act(func(): Game.set_job(App.state, e, slot, t, e.get("set2") if slot == 2 else e["set"])), Strings.TIPS.jobBackup if slot == 2 else Strings.TIPS.jobMain)
	if slot == 2:
		U.tag(job, "backup-job")
	elif not U.tags.has("emp-job"):
		U.tag(job, "emp-job")
	var sets: Array = [["", "Any"]]
	sets.append_array(App.set_items())
	var cs := U.option(sets, sid if sid else "", func(v):
		var s = v if v != "" else null
		App.main.act(func(): Game.set_job(App.state, e, slot, e.get("task2") if slot == 2 else e.task, s)), Strings.TIPS.jobSet)
	cs.disabled = not task
	return U.hbox([U.fixed(U.label("Backup" if slot == 2 else "Job", "Muted"), 30), job, cs])


func _fill_work(o: OptionButton, e: Dictionary) -> void:
	o.clear()
	o.add_item("Jobs", 0)
	o.set_item_metadata(0, "")
	var sel := 0
	for r in App.state.routines:
		var i := o.item_count
		o.add_item(r.name, i)
		o.set_item_metadata(i, r.id)
		if e.get("routine") != null and JS.num(e.routine) == JS.num(r.id):
			sel = i
	o.select(sel)


func _routine_row(e: Dictionary) -> HBoxContainer:
	var o := U.option([["", "Jobs"]], "", func(v):
		App.main.act(func(): Routines.assign(e, Routines.find(App.state, v) if str(v) != "" else null)), Strings.TIPS.routinePick)
	_fill_work(o, e)
	if not U.tags.has("emp-routine"):
		U.tag(o, "emp-routine")
	var row := U.hbox([U.fixed(U.label("Work", "Muted"), 30), o])
	row.set_meta("work", o)
	var r = Routines.find(App.state, e.get("routine"))
	if r != null:
		row.add_child(live_text(U.label("", "Muted"), func(): return Routines.where(e, r)))
		row.add_child(U.small("Edit", func(): RoutineEditor.open(r), Strings.TIPS.editRoutine))
	return row


func _build_routines_box() -> void:
	if not is_instance_valid(_rhost):
		return
	for c in _rhost.get_children():
		_rhost.remove_child(c)
		c.queue_free()
	if not _show_routines():
		return
	var s := App.state
	var nb := U.small("New routine", func():
		RoutineEditor.open(Routines.create(App.state))
		App.main.redraw(), Strings.TIPS.routine)
	U.tag(nb, "new-routine")
	var bx := U.box([U.hbox([U.label("Routines", "Head", Strings.TIPS.routine), U.grow(), nb])])
	U.tag(bx, "routines")
	var v := U.inner(bx)
	for rr in s.routines:
		var r: Dictionary = rr
		var n: int = Routines.staff_on(s, r).size()
		v.add_child(U.hbox([U.label(r.name), U.label("no staff" if n == 0 else "%d staff" % n, "Muted", Strings.TIPS.routineStaff),
			U.grow(), U.small("Edit", func(): RoutineEditor.open(r))]))
	_rhost.add_child(bx)


func build() -> void:
	U.tags.erase("emp-job")
	U.tags.erase("emp-routine")
	U.tags.erase("backup-job")
	U.tags.erase("new-routine")
	U.tags.erase("emp")
	var s := App.state
	var cost := Game.hire_cost(s.staff.size())
	var room: bool = s.staff.size() < Game.max_staff(s)
	var head := U.hbox([U.label("Staff", "Head"), U.label("%d / %d" % [s.staff.size(), Game.max_staff(s)], "Muted")])
	if s.staff.size():
		head.add_child(U.label("  Payroll", "Muted", Strings.TIPS.salary))
		head.add_child(live_text(U.label(""), func(): return Fmt.money(Game.payroll(App.state)) + "/day"))
	head.add_child(U.grow())
	if room:
		var hb := U.btn("Hire " + Fmt.money(cost), func(): App.main.act(func(): return Game.hire(App.state) != null, "coin"), "Primary", Strings.TIPS.hire)
		cost_btn(hb, cost)
		U.tag(hb, "hire")
		head.add_child(hb)
	else:
		head.add_child(U.label("No free slot", "Muted"))
	U.tag(head, "staff-head")
	add_child(head)

	if s.staff.is_empty():
		add_child(U.label("No staff yet", "Muted"))
	_rhost = U.vbox([], 0)
	add_child(_rhost)
	_rsig = _routines_sig()
	_build_routines_box()
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 4)
	_grid.add_theme_constant_override("v_separation", 4)
	for id in _cards:
		if is_instance_valid(_cards[id].node):
			_cards[id].node.queue_free()
	_cards.clear()
	var rest := []
	for emp in s.staff:
		var e: Dictionary = emp
		if _cards.size() < FIRST_CARDS:
			_make_card(e)
			_grid.add_child(_cards[e.id].node)
		else:
			rest.append(e)
		var id = e.id
		live(func():
			var c = _cards.get(id)
			if c != null:
				for f in c.live:
					f.call())
	add_child(_grid)
	_build_rules()
	_gen += 1
	if rest.size():
		_add_later(rest, _gen)


## Cards past the first screen are added a few per frame, so opening the tab
## with 30 employees does not freeze it.
func _add_later(rest: Array, gen: int) -> void:
	var i := 0
	while i < rest.size():
		await (Engine.get_main_loop() as SceneTree).process_frame
		if gen != _gen or not is_instance_valid(_grid):
			return
		var t0 := PerfLog.now()
		for k in CARDS_PER_FRAME:
			if i >= rest.size():
				break
			var e: Dictionary = rest[i]
			i += 1
			if App.state.staff.has(e) and not _cards.has(e.id):
				_make_card(e)
				_grid.add_child(_cards[e.id].node)
		PerfLog.done("cards", "staff cards to %d" % i, t0)
	super.refresh()


func _emp_card(e: Dictionary) -> PanelContainer:
	var s := App.state
	var bx := U.box([])
	bx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not U.tags.has("emp") or not is_instance_valid(U.tags.emp) or not U.tags.emp.is_inside_tree():
		U.tag(bx, "emp")
	var v := U.inner(bx)
	var status := U.label("", "Muted")
	live_text(status, func(): return "training " + Fmt.duration(e.training.left) if e.training else e.status)
	var sal := live_text(U.label("", "Muted", Strings.TIPS.salary), func(): return Fmt.money(Game.salary_per_day(App.state, e)) + "/day")
	var fire := U.small("Fire", func(): App.main.ask_fire(e), Strings.TIPS.fire)
	live_btn_text(fire, func(): return "Fire " + Fmt.money(Game.severance(App.state, e)))
	live_dis(fire, func(): return not Game.can_fire(App.state, e))
	v.add_child(U.hbox([U.label(e.name), status, U.grow(), sal, fire]))
	if s.staff.size() >= 2 or s.routines.size():
		var wr := _routine_row(e)
		v.add_child(wr)
		bx.set_meta("work", wr.get_meta("work"))
	if e.get("routine") == null:
		v.add_child(_job_row(e, 1))
		v.add_child(_job_row(e, 2))
	var pg := U.bar("", 2)
	live_bar(pg, func():
		if e.training:
			return 1.0 - e.training.left / e.training.total
		if e.get("routine") != null:
			var rr = Routines.find(App.state, e.routine)
			var pc := int(e.get("_pc", 0))
			if rr and e.status == "working" and pc < rr.steps.size() and Routines.SKILL_OF.has(rr.steps[pc].do):
				var sk: String = Routines.SKILL_OF[rr.steps[pc].do]
				return minf(1.0, e.progress / Game.skill_duration(sk, e.skills[sk].lvl))
			return 0.0
		var j = _cur_job(e)
		if j and (e.status == "working" or e.status == "backup job"):
			return minf(1.0, e.progress / Game.skill_duration(j[0], e.skills[j[0]].lvl))
		return 0.0)
	v.add_child(pg)
	var sk := U.grid(5, [], 4)
	sk.tooltip_text = Strings.TIPS.skillSpeed
	for key in Game.SKILL_KEYS:
		var k: String = key
		var lvl: int = e.skills[k].lvl
		var on: bool = e.task == k or e.get("task2") == k
		sk.add_child(U.label(Strings.SKILL_NAMES[k], "" if on else "Muted"))
		sk.add_child(live_text(U.label(""), func(): return "Lv %d" % e.skills[k].lvl))
		var xp := U.bar("Up", 2, 30)
		live_bar(xp, func():
			var sv: Dictionary = e.skills[k]
			return 1.0 if sv.lvl >= Game.MAX_SKILL else sv.xp / Game.xp_to_next(sv.lvl))
		sk.add_child(xp)
		sk.add_child(live_text(U.label("", "Muted"), func(): return Fmt.sec(Game.skill_duration(k, e.skills[k].lvl))))
		if lvl >= Game.MAX_SKILL:
			sk.add_child(U.label("Max", "Muted"))
		else:
			var tb := U.small("Train " + Fmt.money(Game.train_cost(lvl)), func(): App.main.act(func(): return Game.train(App.state, e, k), "coin"), Strings.TIPS.train)
			live_btn_text(tb, func(): return "Train " + Fmt.money(Game.train_cost(e.skills[k].lvl)))
			live_dis(tb, func(): return not Game.can_train(App.state, e, k))
			sk.add_child(tb)
	v.add_child(sk)
	return bx


func _build_rules() -> void:
	var s := App.state
	var r: Dictionary = s.rules
	var rb := U.box([U.label("Shop rules", "Head")])
	U.tag(rb, "shop-rules")
	var g := U.grid(4, [], 6)
	if App.released().size() > 1:
		g.add_child(U.label("Buyer collection", "Muted"))
		g.add_child(U.option(App.set_items(), r.buySet, func(v): _rule("buySet", v)))
		g.add_child(U.label("Opener collection", "Muted"))
		g.add_child(U.option(App.set_items(), r.openSet, func(v): _rule("openSet", v)))
	for item in [["stockTarget", "Stock target"], ["cashReserve", "Cash reserve"], ["bulkBelow", "Bulk below"], ["keepCopies", "Keep copies"]]:
		var key: String = item[0]
		g.add_child(U.label(item[1], "Muted", Strings.TIPS[key]))
		g.add_child(U.edit(str(r[key]), func(t): _rule(key, t), 50))
	g.add_child(U.label("Staff price", "Muted", Strings.TIPS.priceLevel))
	g.add_child(U.option(App.level_items(), str(r.priceLevel) if r.priceLevel != 0 else "0", func(v): _rule("priceLevel", v)))
	U.inner(rb).add_child(g)
	add_child(rb)


func _rule(key: String, value) -> void:
	var r: Dictionary = App.state.rules
	if key == "priceLevel":
		var v := float(value)
		if v in Game.PRICE_LEVELS:
			r.priceLevel = v
	elif key == "buySet" or key == "openSet":
		if App.sets.has(value):
			r[key] = value
	else:
		var t := str(value).strip_edges()
		if not t.is_valid_float():
			return
		var v := float(t)
		if is_finite(v) and v >= 0:
			r[key] = v if key == "bulkBelow" else floorf(v)
	App.main.redraw()
