extends TabPanel
## Grading > Slab case (desktop 3.3.0, docs/sdd/grading.md): the slabs you
## own (sell or put in the registry), the slab case collectors buy from, and
## the slab case's own upgrades.

const GradingTab := preload("res://scripts/ui/tabs/grading_tab.gd")
const MAX_ROWS := 60


func _init() -> void:
	super()
	refresh_ms = 500
	min_render_ms = 1500


func sig() -> String:
	var s := App.state
	return "%s|%s|%s|%d|%s|%s" % [s.day, s.get("_slabVer", 0), s.get("_regVer", 0), s.slabCase.size(),
		Game.GRADING_UPGRADES.map(func(k): return s.upgrades[k]), App.lock_sig()]


## Makes `c` open the slab view on click (3.9.0).
static func viewable(c: Control, st: Dictionary, card: Dictionary, g: int) -> Control:
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	c.tooltip_text = Strings.TIPS.viewSlab
	for ch in c.get_children():
		if ch is Control:
			ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			App.main.show_slab(st, card, g))
	return c


## The grade on the accent colour, with its number (never colour alone).
static func grade_tag(g: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Palette.box(Palette.c.accent, Palette.c.accent, 0, Vector4(3, 2, 2, 0)))
	var l := Label.new()
	l.text = str(g)
	l.add_theme_color_override("font_color", Palette.c.accent_text)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.custom_minimum_size.x = 16
	p.tooltip_text = Grading.word(g)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


static func _tag_of(st: Dictionary, card: Dictionary, g: int) -> float:
	return Game.tag_price(Grading.slab_value(App.state, st, card, g), JS.num(App.state.rules.get("priceLevel")))


func build() -> void:
	var cols := U.hbox([], 4)
	add_child(cols)
	var rows := Grading.slab_rows(App.state, App.sets)
	var total := 0
	for r in rows:
		total += r.n

	# Left: slabs you own.
	var sell_all := U.small("Sell all", func():
		var k := 0
		for r in Grading.slab_rows(App.state, App.sets):
			k += Grading.list_slab(App.state, App.sets, r.set.id, r.card.id, r.g, r.n, _tag_of(r.set, r.card, r.g))
		if k:
			App.main.sfx("coin")
		elif Grading.case_free(App.state) <= 0:
			App.main.toast("Slab case full")
		App.main.redraw(true), Strings.TIPS.slabSellAll)
	sell_all.disabled = rows.is_empty()
	var left := U.box([U.hbox([U.label("Slabs", "Head"), U.label(str(total), "Muted"), U.grow(), sell_all], 4)])
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.3
	cols.add_child(U.tag(left, "slab-list"))
	var lv := U.inner(left)
	if rows.is_empty():
		lv.add_child(U.label("No slabs", "Muted"))
	for r in rows.slice(0, MAX_ROWS):
		var st: Dictionary = r.set
		var card: Dictionary = r.card
		var g: int = r.g
		var sell := U.small("Sell", func():
			if Grading.list_slab(App.state, App.sets, st.id, card.id, g, 1, _tag_of(st, card, g)):
				App.main.sfx("coin")
			else:
				App.main.toast("Slab case full")
			App.main.redraw(true), Strings.TIPS.slabSell)
		var reg := U.small("Registry", func():
			if Grading.register(App.state, App.sets, st.id, card.id, g):
				App.main.sfx("coin")
			App.main.redraw(true), Strings.TIPS.slabReg)
		reg.disabled = not Grading.can_register(App.state, st.id, card.id, g)
		lv.add_child(U.hbox([viewable(grade_tag(g), st, card, g), viewable(GradingTab.card_cell(st, card), st, card, g),
			U.fixed(U.right(U.label(Fmt.money(r.mv), "", Strings.TIPS.slabValue)), 50),
			U.fixed(U.right(U.label("x%d" % r.n, "Muted")), 26), sell, reg], 3))
	if rows.size() > MAX_ROWS:
		lv.add_child(U.label("+%d more" % (rows.size() - MAX_ROWS), "Muted"))

	# Right: the slab case, collectors and upgrades.
	var count := live_text(U.label("", "Muted", Strings.TIPS.caseCount), func():
		return "%d / %d" % [App.state.slabCase.size(), Grading.case_capacity(App.state)])
	var recall := U.small("Recall all", func():
		Grading.recall_case(App.state)
		App.main.redraw(true), Strings.TIPS.recallCase)
	recall.disabled = App.state.slabCase.is_empty()
	var right := U.box([U.hbox([U.label("Slab case", "Head"), count, U.grow(), recall], 4)])
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(U.tag(right, "slab-case"))
	var rv := U.inner(right)
	var groups := {}
	var order := []
	for it in App.state.slabCase:
		var k := "%s:%s:%s:%s" % [it.s, it.c, it.g, it.p]
		if not groups.has(k):
			groups[k] = {"it": it, "n": 0}
			order.append(k)
		groups[k].n += 1
	order.sort_custom(func(a, b): return groups[a].it.p > groups[b].it.p)
	if order.is_empty():
		rv.add_child(U.label("empty", "Muted"))
	for k in order.slice(0, 30):
		var it: Dictionary = groups[k].it
		var st = App.sets.get(it.s)
		var card = st.by_id.get(it.c) if st != null else null
		if card == null:
			continue
		var n_l := live_text(U.label("", "Muted"), func():
			var n := 0
			for x in App.state.slabCase:
				if x.s == it.s and x.c == it.c and x.g == it.g and x.p == it.p:
					n += 1
			return "x%d" % n)
		rv.add_child(U.hbox([viewable(grade_tag(int(it.g)), st, card, int(it.g)), viewable(GradingTab.name_label(card.name), st, card, int(it.g)), U.label(Fmt.money(it.p)), U.fixed(U.right(n_l), 26),
			U.small("x", func():
				Grading.recall_group(App.state, it.s, it.c, int(it.g), it.p)
				App.main.redraw(true), Strings.TIPS.recallCase)], 3))
	rv.add_child(U.sep())
	rv.add_child(U.kv("Collectors", live_text(U.label(""), func():
		return "about every %s" % Fmt.sec(Grading.collector_interval(App.state))), Strings.TIPS.collectors))
	rv.add_child(U.kv("Sold", live_text(U.label(""), func(): return Fmt.num(JS.num(App.state.stats.get("slabsSold"))))))

