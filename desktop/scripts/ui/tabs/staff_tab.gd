extends TabPanel
## Staff room (desktop 2.6.0): Team, Routines and Shop rules. Team is one table
## of every employee with filters, sorting, a select-all box and bulk Work and
## Train for the selected; clicking a row opens its detail on the right (jobs,
## routine, skills with training, salary, firing).

const FILTERS := [["all", "All"], ["buy", "Buy"], ["open", "Open"], ["price", "Price"], ["routine", "Routine"], ["idle", "Idle"]]
const SORTS := [["work", "Work"], ["level", "Level"], ["name", "Name"]]


func _init() -> void:
	super()
	refresh_ms = 500


func _show_routines() -> bool:
	return App.state.staff.size() >= 2 or App.state.routines.size() > 0


func _emp_sig(e: Dictionary) -> String:
	var lv := ""
	for k in Game.SKILL_KEYS:
		lv += str(e.skills[k].lvl) + ","
	return "%s/%s/%s/%s/%s/%s/%s" % [e.id, e.task, e["set"], e.get("task2"), e.get("set2"), e.get("routine"), lv]


func sig() -> String:
	var s := App.state
	var u := App.ui
	var parts: Array = [s.staff.size(), Game.max_staff(s), App.order.size(), App.lock_sig(), _show_routines(), u.staffView, u.staffFilter,
		u.staffSort, str(u.staffSel), str(u.staffPick)]
	for e in s.staff:
		parts.append(_emp_sig(e))
	for r in s.routines:
		parts.append("%s:%s" % [r.id, r.name])
	return "|".join(parts.map(func(x): return str(x)))


static func is_idle(e: Dictionary) -> bool:
	return not e.get("training") and e.get("routine") == null and not e.task


static func work_of(e: Dictionary) -> String:
	if e.get("training"):
		return "training"
	if e.get("routine") != null:
		return "routine"
	return str(e.task) if e.task else "idle"


func _match(e: Dictionary, f: String) -> bool:
	match f:
		"all": return true
		"routine": return e.get("routine") != null
		"idle": return is_idle(e)
		_: return e.get("routine") == null and (e.task == f or e.get("task2") == f)


func _work_text(e: Dictionary) -> String:
	if e.get("routine") != null:
		var r = Routines.find(App.state, e.routine)
		return "Routine: " + (str(r.name) if r else "?")
	var parts: Array = []
	for j in Game.jobs_of(e):
		parts.append(Strings.SKILL_NAMES[j[0]] + (" " + App.sets[j[1]].name if App.sets.has(j[1]) else ""))
	return " / ".join(parts) if parts.size() else "idle"


## What the employee is doing right now: "Opening Base Set", or why it
## waits ("no packs", "cash reserve") (3.7.0, Nicolas 2026-12-03).
func _now_text(e: Dictionary) -> String:
	if e.get("training"):
		return "training " + Fmt.duration(e.training.left)
	var st := str(e.status)
	if e.get("routine") != null:
		var r = Routines.find(App.state, e.routine)
		var pc := int(e.get("_pc", 0))
		if r == null or st != "working" or pc >= r.steps.size():
			return st
		var step: Dictionary = r.steps[pc]
		var sid = null
		if step.do != "slabopen":
			sid = Routines.pick(App.state, App.sets, e, step.get("set", "@same"))
			if sid == null and step.do in ["buy", "open"] and step.get("set") == "@same":
				sid = App.state.rules.get(step.do + "Set")
		return _doing(step.do, sid)
	if st != "working" and st != "backup job":
		return st
	var jobs := Game.jobs_of(e)
	var i: int = int(e.get("_job", 0))
	if jobs.is_empty():
		return st
	var j: Array = jobs[i] if i < jobs.size() else jobs[0]
	return _doing(j[0], j[1])


func _doing(kind: String, sid) -> String:
	var t: String = Strings.DOING_NAMES.get(kind, kind)
	if sid != null and App.sets.has(sid):
		t += " " + str(App.sets[sid].name)
	return t


func _find(id):
	for e in App.state.staff:
		if JS.num(e.id) == JS.num(id):
			return e
	return null


func build() -> void:
	U.tags.erase("emp-job")
	U.tags.erase("emp-routine")
	U.tags.erase("backup-job")
	U.tags.erase("new-routine")
	U.tags.erase("emp")
	var s := App.state
	var u := App.ui
	# drop selections of staff who left
	u.staffSel = u.staffSel.filter(func(id): return _find(id) != null)
	if u.staffPick != null and _find(u.staffPick) == null:
		u.staffPick = null
	if u.staffPick == null and s.staff.size():
		u.staffPick = s.staff[0].id
	var cost := Game.hire_cost(s.staff.size())
	var room: bool = s.staff.size() < Game.max_staff(s)
	var views: Array = [["team", "Team"]]
	if _show_routines():
		views.append(["routines", "Routines"])
	views.append(["rules", "Shop rules"])
	if not views.any(func(v): return v[0] == u.staffView):
		u.staffView = "team"
	var head := U.hbox([U.seg(views, u.staffView, func(v):
		App.ui.staffView = v
		App.main.redraw(true)), U.label("%d / %d" % [s.staff.size(), Game.max_staff(s)], "Muted")], 4)
	if s.staff.size():
		head.add_child(U.label("Payroll", "Muted", Strings.TIPS.salary))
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
	match u.staffView:
		"routines": _build_routines()
		"rules": add_child(_build_rules())
		_: _build_team()


func _build_team() -> void:
	var s := App.state
	var u := App.ui
	if s.staff.is_empty():
		add_child(U.label("No staff yet", "Muted"))
		return
	var filters: Array = []
	for f in FILTERS:
		var k: String = f[0]
		var n: int = s.staff.filter(func(e): return _match(e, k)).size()
		filters.append([k, "%s %d" % [f[1], n]])
	add_child(U.hbox([U.seg(filters, u.staffFilter, func(v):
		App.ui.staffFilter = v
		App.main.redraw(true), Strings.TIPS.staffFilter), U.grow(), U.label("Sort", "Muted"), U.seg(SORTS, u.staffSort, func(v):
		App.ui.staffSort = v
		App.main.redraw(true))], 3))
	var list: Array = s.staff.filter(func(e): return _match(e, u.staffFilter))
	match u.staffSort:
		"name": list.sort_custom(func(a, b): return str(a.name) < str(b.name))
		"level": list.sort_custom(func(a, b): return _lv_sum(a) > _lv_sum(b))
		_: list.sort_custom(func(a, b): return _work_text(a) < _work_text(b))
	var sel: Array = u.staffSel
	if sel.size():
		add_child(_bulk_bar(sel))
	var body := U.hbox([], 4)
	add_child(body)
	# table
	var tbl := U.vbox([], 0)
	tbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(tbl)
	var ids: Array = list.map(func(e): return e.id)
	var picked: int = ids.filter(func(id): return sel.any(func(x): return JS.num(x) == JS.num(id))).size()
	var all_box := U.small("✓" if picked and picked == ids.size() else ("–" if picked else " "), func():
		if picked == ids.size():
			App.ui.staffSel = App.ui.staffSel.filter(func(x): return not ids.any(func(id): return JS.num(id) == JS.num(x)))
		else:
			for id in ids:
				if not App.ui.staffSel.any(func(x): return JS.num(x) == JS.num(id)):
					App.ui.staffSel.append(id)
		App.main.redraw(true), Strings.TIPS.selectAll)
	all_box.custom_minimum_size = Vector2(11, 0)
	U.tag(all_box, "staff-all")
	var hdr := U.hbox([all_box, U.fixed(U.label("", "Muted"), 6), U.fixed(U.label("Name", "Muted"), 52), U.expand(U.label("Work", "Muted")),
		U.expand(U.label("Now", "Muted"))], 3)
	for k in Game.SKILL_KEYS:
		hdr.add_child(U.right(U.fixed(U.label(Strings.SKILL_NAMES[k], "Muted"), 28) as Label))
	tbl.add_child(hdr)
	for emp in list:
		tbl.add_child(_row(emp, sel))
	# detail
	var e = _find(u.staffPick)
	if e != null:
		var det := _detail(e)
		det.custom_minimum_size.x = 168
		body.add_child(det)


func _lv_sum(e: Dictionary) -> int:
	var n := 0
	for k in Game.SKILL_KEYS:
		n += int(e.skills[k].lvl)
	return n


func _row(e: Dictionary, sel: Array) -> PanelContainer:
	var on: bool = sel.any(func(x): return JS.num(x) == JS.num(e.id))
	var picked: bool = JS.num(App.ui.staffPick) == JS.num(e.id)
	var p := PanelContainer.new()
	p.theme_type_variation = "Row" if picked else "Flat"
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			App.ui.staffPick = e.id
			App.main.redraw(true))
	var chk := U.small("✓" if on else " ", func():
		if on:
			App.ui.staffSel = App.ui.staffSel.filter(func(x): return JS.num(x) != JS.num(e.id))
		else:
			App.ui.staffSel.append(e.id)
		App.main.redraw(true))
	chk.custom_minimum_size = Vector2(11, 0)
	var dot := U.label("●")
	live(func():
		var st: String = "training" if e.get("training") else str(e.status)
		dot.tooltip_text = st
		var col: Color = Palette.c.up if st == "working" or st == "backup job" else (Palette.c.accent if st == "training" else Palette.c.muted)
		dot.add_theme_color_override("font_color", col))
	dot.mouse_filter = Control.MOUSE_FILTER_PASS
	var now := U.label("")
	live_text(now, func(): return _now_text(e))
	var h := U.hbox([chk, U.fixed(dot, 6), U.fixed(U.label(e.name), 52), U.expand(U.label(_work_text(e), "Muted")), U.expand(now)], 3)
	h.get_child(3).clip_text = true
	h.get_child(4).clip_text = true
	for k in Game.SKILL_KEYS:
		var key: String = k
		var on_job: bool = e.get("routine") == null and (e.task == key or e.get("task2") == key)
		h.add_child(U.right(U.fixed(live_text(U.label("", "" if on_job else "Muted"), func(): return "Lv %d" % e.skills[key].lvl), 28) as Label))
	p.add_child(h)
	return p


func _bulk_bar(sel: Array) -> PanelContainer:
	var emps: Array = sel.map(func(id): return _find(id)).filter(func(e): return e != null)
	var bx := U.box([], "Inset")
	U.tag(bx, "staff-bulk")
	var h := U.hbox([U.label("%d selected" % emps.size()), U.label("Work", "Muted")], 3)
	for k in Game.SKILL_KEYS:
		var key: String = k
		h.add_child(U.small(Strings.SKILL_NAMES[key], func():
			for e in emps:
				if e.get("routine") != null:
					Routines.assign(e, null)
				Game.set_job(App.state, e, 1, key, e["set"])
			App.main.redraw(true), Strings.TIPS.bulkWork))
	if App.state.routines.size():
		var items: Array = [["", "Routine"]]
		for r in App.state.routines:
			items.append([r.id, r.name])
		h.add_child(U.option(items, "", func(v):
			var r = Routines.find(App.state, v)
			if r != null:
				for e in emps:
					Routines.assign(e, r)
			App.main.redraw(true), Strings.TIPS.routinePick))
	h.add_child(U.label("  Train", "Muted"))
	for k in Game.SKILL_KEYS:
		var key: String = k
		var b := U.small(Strings.SKILL_NAMES[key], func():
			var n := 0
			for e in emps:
				if Game.can_train(App.state, e, key) and Game.train(App.state, e, key):
					n += 1
			if n:
				App.main.sfx("coin")
			App.main.redraw(true), Strings.TIPS.bulkTrain)
		live_dis(b, func(): return not emps.any(func(e): return Game.can_train(App.state, e, key)))
		h.add_child(b)
	h.add_child(U.grow())
	h.add_child(U.small("Clear", func():
		App.ui.staffSel = []
		App.main.redraw(true)))
	U.inner(bx).add_child(h)
	return bx


func _detail(e: Dictionary) -> PanelContainer:
	var s := App.state
	var bx := U.box([])
	U.tag(bx, "emp")
	var v := U.inner(bx)
	var status := U.label("", "Muted")
	live_text(status, func(): return _now_text(e))
	status.clip_text = true
	v.add_child(U.hbox([U.label(e.name, "Head"), U.grow(), status], 3))
	if s.staff.size() >= 2 or s.routines.size():
		v.add_child(_routine_row(e))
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
		var jobs := Game.jobs_of(e)
		var i: int = int(e.get("_job", 0))
		var j = jobs[i] if i < jobs.size() else (jobs[0] if jobs.size() else null)
		if j and (e.status == "working" or e.status == "backup job"):
			return minf(1.0, e.progress / Game.skill_duration(j[0], e.skills[j[0]].lvl))
		return 0.0)
	v.add_child(pg)
	var sk := U.grid(4, [], 4)
	sk.tooltip_text = Strings.TIPS.skillSpeed
	for key in Game.SKILL_KEYS:
		var k: String = key
		var lvl: int = e.skills[k].lvl
		sk.add_child(U.label(Strings.SKILL_NAMES[k]))
		sk.add_child(live_text(U.label(""), func(): return "Lv %d" % e.skills[k].lvl))
		var xp := U.bar("Up", 2, 24)
		live_bar(xp, func():
			var sv: Dictionary = e.skills[k]
			return 1.0 if sv.lvl >= Game.MAX_SKILL else sv.xp / Game.xp_to_next(sv.lvl))
		sk.add_child(xp)
		if lvl >= Game.MAX_SKILL:
			sk.add_child(U.label("Max", "Muted"))
		else:
			var tb := U.small("Train " + Fmt.money(Game.train_cost(lvl)), func(): App.main.act(func(): return Game.train(App.state, e, k), "coin"), Strings.TIPS.train)
			live_btn_text(tb, func(): return "Train " + Fmt.money(Game.train_cost(e.skills[k].lvl)))
			live_dis(tb, func(): return not Game.can_train(App.state, e, k))
			sk.add_child(tb)
	v.add_child(sk)
	var sal := live_text(U.label(""), func(): return Fmt.money(Game.salary_per_day(App.state, e)) + "/day")
	var fire := U.small("Fire", func(): App.main.ask_fire(e), Strings.TIPS.fire)
	live_btn_text(fire, func(): return "Fire " + Fmt.money(Game.severance(App.state, e)))
	live_dis(fire, func(): return not Game.can_fire(App.state, e))
	v.add_child(U.hbox([U.label("Salary", "Muted", Strings.TIPS.salary), sal, U.grow(), fire], 3))
	return bx


func _build_routines() -> void:
	var s := App.state
	var nb := U.small("New routine", func():
		RoutineEditor.open(Routines.create(App.state))
		App.main.redraw(), Strings.TIPS.routine)
	U.tag(nb, "new-routine")
	add_child(U.hbox([U.label("Routines", "Head", Strings.TIPS.routine), U.grow(), nb]))
	var f := U.flow()
	U.tag(f, "routines")
	for rr in s.routines:
		var r: Dictionary = rr
		var who: Array = Routines.staff_on(s, r)
		var bx := U.box([U.hbox([U.label(r.name, "Head"), U.grow(), U.small("Edit", func(): RoutineEditor.open(r))], 3)])
		bx.custom_minimum_size.x = 150
		var v := U.inner(bx)
		v.add_child(U.label("%d steps" % r.steps.size(), "Muted"))
		v.add_child(U.wrap(", ".join(who.map(func(e): return e.name)) if who.size() else "no staff", "Muted" if who.is_empty() else "", 140))
		f.add_child(bx)
	if s.routines.is_empty():
		add_child(U.label("No routines yet", "Muted"))
	add_child(f)
	# who can be put on a routine from here: everyone, in the Team table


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
	var cs := SetPicker.make(sets, sid if sid else "", func(v):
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


func _build_rules() -> Control:
	var s := App.state
	var r: Dictionary = s.rules
	var rb := U.box([U.label("Shop rules", "Head")])
	U.tag(rb, "shop-rules")
	var g := U.grid(4, [], 6)
	if App.released().size() > 1:
		g.add_child(U.label("Buyer collection", "Muted"))
		g.add_child(SetPicker.make(App.set_items(), r.buySet, func(v): _rule("buySet", v)))
		g.add_child(U.label("Opener collection", "Muted"))
		g.add_child(SetPicker.make(App.set_items(), r.openSet, func(v): _rule("openSet", v)))
	for item in [["stockTarget", "Stock target"], ["cashReserve", "Cash reserve"], ["bulkBelow", "Bulk below"], ["keepCopies", "Keep copies"]]:
		var key: String = item[0]
		g.add_child(U.label(item[1], "Muted", Strings.TIPS[key]))
		g.add_child(U.edit(str(r[key]), func(t): _rule(key, t), 50))
	g.add_child(U.label("Staff price", "Muted", Strings.TIPS.priceLevel))
	g.add_child(U.option(App.level_items(), str(r.priceLevel) if r.priceLevel != 0 else "0", func(v): _rule("priceLevel", v)))
	U.inner(rb).add_child(g)
	return rb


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
