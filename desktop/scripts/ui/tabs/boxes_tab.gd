extends TabPanel
## Grading > Boxes (desktop 3.4.0, docs/sdd/grading.md): every box, where it
## is (to the grader, grading, on the way back, back) and the time left.
## Back boxes open here; opened ones move to the folded Opened list (3.8.2,
## Nicolas 2026-12-04: they read as still waiting to be opened).

const STAGES := [[0.2, "to grader"], [0.85, "grading"], [1.01, "on the way back"]]


func _init() -> void:
	super()
	refresh_ms = 500


func sig() -> String:
	var s := App.state
	var ids := []
	for b in s.grading.boxes:
		ids.append("%d%s%s" % [b.id, "b" if b.back else "", "s" if b.seen else ""])
	return "%s|%s" % [",".join(ids), App.lock_sig()]


## Share of the trip done, 0..1, from the market clock (stops while closed).
static func progress(box: Dictionary) -> float:
	var s := App.state
	var span := maxf(0.01, float(box.due) - float(box.sent))
	return clampf((Grading.day_now(s, Game.now_ms()) - float(box.sent)) / span, 0.0, 1.0)


## Real time until the box is back, in seconds (the shop open all along).
static func time_left(box: Dictionary) -> float:
	var dn := Grading.day_now(App.state, Game.now_ms())
	return maxf(0.0, (float(box.due) - dn) * Market.DAY_MS / 1000.0)


static func stage(box: Dictionary) -> String:
	if box.back:
		return "back"
	var p := progress(box)
	for st in STAGES:
		if p < st[0]:
			return st[1]
	return STAGES.back()[1]


func build() -> void:
	var boxes: Array = App.state.grading.boxes.duplicate()
	# back and unseen first, then out (soonest first), then opened
	boxes.sort_custom(func(a, b):
		var ka: int = 0 if a.back and not a.seen else (1 if not a.back else 2)
		var kb: int = 0 if b.back and not b.seen else (1 if not b.back else 2)
		if ka != kb:
			return ka < kb
		return a.due < b.due if ka == 1 else a.id > b.id)
	var out := 0
	for b in boxes:
		if not b.back:
			out += 1
	var head := U.hbox([U.label("Boxes", "Head"), U.label("%d out" % out, "Muted"), U.grow(),
		live_text(U.label("", "Muted", Strings.TIPS.gradeOut), func(): return "%d / %d cards" % [Grading.out_count(App.state), Grading.slots(App.state)])], 4)
	var unopened := Grading.unseen(App.state).size()
	if unopened:
		var all := U.small("Open all %d" % unopened, func():
			var r := Grading.open_all(App.state, App.sets)
			if r[0]:
				App.main.sfx("tear")
				App.main.toast("%d boxes, %d slabs" % r)
			App.main.redraw(true), Strings.TIPS.openAll)
		head.add_child(U.tag(all, "boxes-open-all"))
	var bx := U.box([head])
	add_child(U.tag(bx, "grade-boxes"))
	var live := boxes.filter(func(b): return not b.seen)
	var opened := boxes.filter(func(b): return b.seen)
	var v := U.inner(bx)
	if live.is_empty():
		v.add_child(U.label("none", "Muted"))
	else:
		v.add_child(_grid(live))
	if opened.size():
		var ob := U.fold("grade-boxes-opened", "Opened", [U.grow(), U.label("%d" % opened.size(), "Muted")], Strings.TIPS.openedBoxes, true)
		add_child(ob)
		U.inner(ob).add_child(_grid(opened))


func _grid(boxes: Array) -> GridContainer:
	var g := U.grid(7, [], 6)
	for b in boxes:
		var box: Dictionary = b
		g.add_child(U.label("#%d" % box.id))
		g.add_child(U.label(Strings.SERVICE_NAMES[box.svc], "Muted"))
		g.add_child(U.right(U.label("%d cards" % box.items.size(), "Muted")))
		if box.back:
			var best := 0
			for it in box.items:
				best = maxi(best, int(it[2]))
			g.add_child(U.fixed(U.label("back", "Up"), 96))
			g.add_child(U.expand(U.label("best %d" % best if box.seen else "", "Muted")))
			g.add_child(U.label(""))
			g.add_child(U.small("View" if box.seen else "Open", func(): App.main.show_grades(box), Strings.TIPS.openBack))
		else:
			g.add_child(U.fixed(live_text(U.label("", "", Strings.TIPS.boxStage), func(): return stage(box)), 96))
			var bar := U.bar("", 4, 80)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			live_bar(bar, func(): return progress(box))
			g.add_child(bar)
			g.add_child(U.fixed(U.right(live_text(U.label("", "Muted", Strings.TIPS.boxLeft), func():
				return "shop closed" if not Game.is_open(App.state) else Fmt.duration(time_left(box)))), 70))
			g.add_child(U.label(""))
	return g
