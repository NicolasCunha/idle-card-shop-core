extends TabPanel
## Grading > Registry (desktop 3.3.0, docs/sdd/grading.md): collections on the
## left with their tier, the chosen one's score and every card's registered
## grade on the right. Add best puts the best owned slab of each card in.

const SlabsTab := preload("res://scripts/ui/tabs/slabs_tab.gd")
const COLS := 6


func _init() -> void:
	super()
	refresh_ms = 1000


func sig() -> String:
	var s := App.state
	App.ui.regSet = App.released_or(App.ui.regSet)
	return "%s|%s|%s|%d" % [App.ui.regSet, s.get("_regVer", 0), s.get("_slabVer", 0), App.lock_sig()]


static func tier_text(sc: Dictionary) -> String:
	return Grading.REG_TIERS[sc.tier].name if sc.tier >= 0 else "-"


func build() -> void:
	var cols := U.hbox([], 4)
	add_child(cols)
	var left := U.box([U.label("Collections", "Head")])
	left.custom_minimum_size.x = 170
	cols.add_child(U.tag(left, "registry-sets"))
	var lv := U.inner(left)
	for id in App.released():
		var st: Dictionary = App.sets[id]
		var sc := Grading.registry_score(App.state, st)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = "PickOn" if id == App.ui.regSet else "Pick"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.x = 60
		b.text = st.name
		b.tooltip_text = st.name
		U.set_badge(b, st)
		var sid: String = id
		b.pressed.connect(func():
			App.ui.regSet = sid
			App.main.redraw(true))
		lv.add_child(U.hbox([b, U.fixed(U.right(U.label(tier_text(sc), "Muted")), 48)], 2))

	var st: Dictionary = App.sets[App.ui.regSet]
	var sc := Grading.registry_score(App.state, st)
	var nxt = null
	for t in Grading.REG_TIERS:
		if sc.frac < t.at - 1e-9:
			nxt = t
			break
	var add := U.small("Add best", func():
		var k := 0
		for row in Grading.slab_rows(App.state, App.sets, st.id):
			if Grading.register(App.state, App.sets, st.id, row.card.id, row.g):
				k += 1
		if k:
			App.main.sfx("coin")
		App.main.redraw(true), Strings.TIPS.slabReg)
	add.disabled = Grading.pick_slab(App.state, App.sets, st.id, "any", 0, true) == null
	var right := U.box([U.hbox([U.label(st.name, "Head"), U.label(tier_text(sc), "", Strings.TIPS.regTier), U.grow(), U.tag(add, "registry-add")], 4)])
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(U.tag(right, "registry-set"))
	var rv := U.inner(right)
	var bar := U.bar("", 4)
	bar.value = sc.frac
	bar.tooltip_text = Strings.TIPS.regTier
	bar.mouse_filter = Control.MOUSE_FILTER_PASS
	rv.add_child(U.hbox([bar, U.label("%s / %s" % [Fmt.num(sc.points), Fmt.num(sc.max)])], 4))
	var line := "+%d%% sale price" % int(round(sc.bonus * 100)) if sc.bonus > 0 else "no bonus yet"
	if nxt != null:
		line += " · %s at %s" % [nxt.name, Fmt.num(ceili(nxt.at * sc.max - 1e-6))]
	rv.add_child(U.label(line, "Muted", Strings.TIPS.regTier))
	var g := U.grid(COLS, [], 3)
	g.add_theme_constant_override("v_separation", 2)
	rv.add_child(U.tag(g, "registry-grid"))
	var seen: Dictionary = App.state.seen.get(st.id, {})
	for c in st.cards:
		var card: Dictionary = c
		var grade := Grading.reg_grade(App.state, st.id, card.id)
		var num := String(card.get("number", "")).split("/")[0]
		var cell := U.hbox([], 2)
		cell.custom_minimum_size = Vector2(58, 13)
		cell.add_child(SlabsTab.grade_tag(grade) if grade else U.fixed(U.label("-", "Muted"), 16))
		var nm := U.label("#" + num, "" if grade else "Muted")
		nm.clip_text = true
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_child(nm)
		var known: bool = seen.has(card.id) or grade > 0
		var tip: String = (card.name if known else "???") + (" · %d %s" % [grade, Grading.word(grade)] if grade else "")
		if grade:
			var b := Button.new()
			b.flat = true
			b.focus_mode = Control.FOCUS_NONE
			b.tooltip_text = tip + " · " + Strings.TIPS.viewSlab
			b.add_theme_stylebox_override("normal", Palette.empty())
			b.add_theme_stylebox_override("hover", Palette.box(Color(0, 0, 0, 0), Palette.c.accent, 1, Vector4()))
			b.add_theme_stylebox_override("pressed", Palette.empty())
			b.custom_minimum_size = Vector2(58, 13)
			cell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for ch in cell.get_children():
				ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(cell)
			b.pressed.connect(func(): App.main.show_slab(st, card, grade, [U.btn("Take out", func():
				Grading.unregister(App.state, App.sets, st.id, card.id)
				App.main.close_overlay()
				App.main.redraw(true), "", Strings.TIPS.regOut)]))
			g.add_child(b)
		else:
			cell.tooltip_text = tip
			cell.mouse_filter = Control.MOUSE_FILTER_PASS
			g.add_child(cell)
