extends TabPanel
## Back room storage (desktop 2.6.0): the shelf customers buy from, then a
## list of collections in release order (accessories last) with the chosen
## one's boosters and box on the right: Put on sale 5 / 10 / 100 / Max, Open box.
## Boosters and boxes are bought at the Phone.


func _init() -> void:
	super()
	refresh_ms = 1000


static func good_keys() -> Array:
	var out: Array = []
	for id in App.released():
		out.append("b:" + id)
	for id in App.released():
		out.append("x:" + id)
	for a in Game.accessories():
		out.append("a:" + a.id)
	return out


static func good_name(g: String) -> String:
	var info = Game.good_info(App.sets, g)
	return info.name if info else g


static func good_price(g: String) -> float:
	var typed = App.ui.gp.get(g)
	if typed != null and float(typed) > 0:
		return float(typed)
	return round(Game.good_value(App.state, App.sets, g) * (1.0 + float(App.ui.goodLevel)) * 100.0) / 100.0


static func pct_text(p: float, v: float) -> String:
	if v <= 0:
		return ""
	return "0%" if absf(p / v - 1.0) < 0.005 else Fmt.pct(p / v - 1.0)


func sig() -> String:
	var s := App.state
	return "%s|%d|%s|%d|%d|%s|%s" % [s.day, App.lock_sig(), App.ui.goodLevel, Game.accessories().size(), s.shelf.size(),
		";".join(s.shelf.map(func(it): return "%s@%s" % [it.g, it.p])), App.ui.roomSel]


const QTYS := [5, 10, 100, 0]


## 5 / 10 / 100 / Max (N) buttons; each lights up only when the whole lot can
## go through (2.6.0). can() says how many can, act(n) does n.
func _qty_row(label: String, can: Callable, act: Callable, tip := "") -> VBoxContainer:
	var row := U.hbox([], 2)
	for n in QTYS:
		var count: int = n
		var b := U.small(str(count) if count else "Max", func():
			var k: int = int(can.call()) if count == 0 else count
			if k > 0:
				act.call(k)
			App.main.redraw(), tip)
		live_dis(b, func(): return int(can.call()) < maxi(1, count))
		if count == 0:
			live_btn_text(b, func(): return "Max (%s)" % Fmt.num(int(can.call())))
		row.add_child(b)
	return U.vbox([U.label(label, "Muted"), row], 1)


func _sell_can(g: String) -> int:
	return mini(int(Game.goods_owned(App.state, g)), int(Game.shelf_free(App.state)))


func _sell(g: String, n: int) -> void:
	if Game.list_good(App.state, App.sets, g, n, good_price(g)):
		App.main.sfx("coin")
	elif Game.shelf_free(App.state) <= 0:
		App.main.toast(Strings.TOASTS.shelfFull)


func _on_shelf(g: String) -> float:
	var n := 0.0
	for it in App.state.shelf:
		if it.g == g:
			n += it.n
	return n


## One good in the detail: what you have, its value, the tag price, Put on
## sale, and per kind Open box or Buy.
func _good_box(title: String, g: String) -> PanelContainer:
	var info: Dictionary = Game.good_info(App.sets, g)
	var bx := U.box([U.label(title, "Head")])
	bx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := U.inner(bx)
	v.add_child(U.kv("Yours", live_text(U.label(""), func(): return Fmt.num(Game.goods_owned(App.state, g)))))
	v.add_child(U.kv("Market", live_text(U.label(""), func(): return Fmt.money(Game.good_value(App.state, App.sets, g))), Strings.TIPS.boosterMarket))
	v.add_child(U.kv("On shelf", live_text(U.label(""), func(): return Fmt.num(_on_shelf(g)))))
	var pct := U.label(pct_text(good_price(g), Game.good_value(App.state, App.sets, g)), "Muted")
	var price := LineEdit.new()
	price.keep_editing_on_text_submit = true # 2.8.0: Enter keeps typing
	price.text = "%.2f" % good_price(g)
	price.custom_minimum_size.x = 46
	price.tooltip_text = Strings.TIPS.goodPrice
	price.context_menu_enabled = false
	price.text_changed.connect(func(t):
		App.ui.gp[g] = t
		pct.text = pct_text(float(t), Game.good_value(App.state, App.sets, g)))
	v.add_child(U.hbox([U.label("Price", "Muted"), U.grow(), U.label("$", "Muted"), price, pct], 2))
	if info.kind == "a":
		var acc: Dictionary = info.acc
		v.add_child(_qty_row("Buy " + Fmt.money(acc.cost), func():
			var cash := floorf((App.state.money + 1e-9) / acc.cost)
			return int(minf(cash, floorf(Game.storage_free(App.state) + Game.warehouse_free(App.state)))),
			func(n): if Game.buy_accessory(App.state, acc.id, n): App.main.sfx("coin"), Strings.TIPS.accessory))
	v.add_child(_qty_row("Put on sale", func(): return _sell_can(g), func(n): _sell(g, n), Strings.TIPS.listGood))
	if info.kind == "x":
		var st: Dictionary = info.set
		var ob := U.small("Open box", func(): App.main.act(func(): return Game.open_box(App.state, st), "tear"), Strings.TIPS.openBox)
		live_dis(ob, func(): return not Game.can_open_box(App.state, st))
		v.add_child(U.hbox([ob]))
	return bx


func _owned_of(id: String) -> float:
	return Game.goods_owned(App.state, "b:" + id) + Game.goods_owned(App.state, "x:" + id)


func build() -> void:
	var s := App.state
	var rel := App.released()
	var sel: String = App.ui.roomSel
	if sel != "acc" and not sel in rel:
		sel = rel[0] if rel.size() else "acc"
		App.ui.roomSel = sel
	add_child(U.hbox([U.label("Storage", "Muted", Strings.TIPS.space), live_text(U.label(""), func():
		return "%s / %s" % [Fmt.num(Game.storage_used(App.state)), Fmt.num(Game.stock_capacity(App.state))]),
		U.label("  Shelf", "Muted", Strings.TIPS.shelf), live_text(U.label(""), func():
		return "%s / %s" % [Fmt.num(Game.shelf_count(App.state)), Fmt.num(Game.shelf_capacity(App.state))]),
		U.grow(), U.label("Price", "Muted"), U.option(App.level_items(), App.ui.goodLevel, func(v):
			App.ui.gp = {}
			App.ui.goodLevel = v
			App.main.redraw(true))], 3))

	# Shelf: what customers can buy, two columns.
	var extra: Array = [U.grow()]
	if s.shelf.size():
		extra.append(U.small("Recall all", func(): App.main.act(func(): Game.recall_shelf(App.state)), Strings.TIPS.recallShelf))
	var shelf := U.fold("storage-shelf", "Shelf", extra, Strings.TIPS.shelf)
	U.tag(shelf, "shelf")
	var sv := U.inner(shelf)
	if s.shelf.is_empty():
		sv.add_child(U.label("Empty", "Muted"))
	else:
		var cols := U.hbox([], 10)
		var halves := [U.grid(5, [], 4), U.grid(5, [], 4)]
		for h in halves:
			h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cols.add_child(h)
		var half := ceili(s.shelf.size() / 2.0)
		for i in s.shelf.size():
			var idx: int = i
			var it: Dictionary = s.shelf[i]
			var g: GridContainer = halves[0 if i < half else 1]
			g.add_child(U.expand(U.label(good_name(it.g))))
			g.add_child(live_text(U.label("", "Muted"), func(): return "×" + Fmt.num(App.state.shelf[idx].n) if idx < App.state.shelf.size() else ""))
			g.add_child(U.label(Fmt.money(it.p)))
			g.add_child(live_text(U.label("", "Muted"), func():
				return pct_text(it.p, Game.good_value(App.state, App.sets, it.g))))
			g.add_child(U.small("Recall", func(): App.main.act(func(): Game.recall_shelf_item(App.state, idx)), Strings.TIPS.recallShelf))
		sv.add_child(cols)
	add_child(shelf)

	# List + detail: collections in release order, accessories last.
	var md := U.hbox([], 4)
	U.tag(md, "goods")
	add_child(md)
	# 2.7.0: the collection list sits in its own card, as in the mock.
	var lbox := U.box([U.label("Collections", "Head")])
	lbox.custom_minimum_size.x = 140
	lbox.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	md.add_child(lbox)
	var list := U.vbox([], 0)
	U.inner(lbox).add_child(list)
	for id in rel:
		var sid: String = id
		var n := App.order.find(sid) + 1
		var b := U.set_badge(U.pick("%02d %s" % [n, App.sets[sid].name], "", sel == sid, func():
			App.ui.roomSel = sid
			App.main.redraw(true)), App.sets[sid])
		live(func():
			var k := _owned_of(sid)
			b.tooltip_text = "%s sealed" % Fmt.num(k)
			var c: Label = b.get_meta("count") if b.has_meta("count") else null
			if c:
				c.text = Fmt.num(k) if k > 0 else "")
		_count_label(b)
		list.add_child(b)
	if Game.accessories().size():
		list.add_child(U.gap(3))
		list.add_child(U.pick("Accessories", "", sel == "acc", func():
			App.ui.roomSel = "acc"
			App.main.redraw(true)))
	var det := U.vbox([], 3)
	det.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	md.add_child(det)
	if sel == "acc":
		det.add_child(U.label("Accessories", "Head"))
		var gr := GridContainer.new()
		gr.columns = 2
		gr.add_theme_constant_override("h_separation", 4)
		gr.add_theme_constant_override("v_separation", 4)
		gr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for a in Game.accessories():
			gr.add_child(_good_box(a.name, "a:" + a.id))
		det.add_child(gr)
	elif sel != "":
		var st: Dictionary = App.sets[sel]
		det.add_child(U.hbox([U.game_badge(st), U.label(st.name, "Head"), U.label("released %d of %d" % [rel.find(sel) + 1, rel.size()], "Muted")], 6))
		det.add_child(U.hbox([_good_box("Boosters", "b:" + sel), _good_box("Booster box", "x:" + sel)], 4))
		det.add_child(U.hbox([U.small("Buy at Phone", func():
			App.ui.phoneSel = sel
			App.main.switch_tab("market"), Strings.TIPS.toPhone)]))


func _count_label(b: Button) -> void:
	var c := U.label("", "Muted")
	c.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	c.offset_left = -40
	c.offset_right = -3
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(c)
	b.set_meta("count", c)
