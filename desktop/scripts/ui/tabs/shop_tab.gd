extends TabPanel
## Shop place (desktop 2.5.0): the four steps of the loop as big cards,
## Distributor > Open > Put on sale > Showcase, each with its staff, then the
## recent log. The shop floor lives in the shell above every place.


func _init() -> void:
	super()
	refresh_ms = 500


func sig() -> String:
	var s := App.state
	return "%s|%s|%s|%d|%s|%d|%d" % [s.unlocked.get("priceList", false), s.unlocked.get("showcase", false), s.unlocked.get("staff", false), s.staff.size(), App.ui.shopSet, App.order.size(), App.lock_sig()]


func _st() -> Dictionary:
	return App.sets[App.released_or(App.ui.shopSet)]


## Staff on one step of the loop: how many, the first names, "+N" for the
## rest (names in the tooltip) and "+ Assign" to the Staff room.
const CHIP_NAMES := 5


func _on_step(e: Dictionary, task: String) -> bool:
	if e.get("training"):
		return false
	if e.get("routine") != null:
		var r = Routines.find(App.state, e.routine)
		if r == null:
			return false
		for st in r.steps:
			var d: String = str(st.get("do", ""))
			if d == task or (task == "price" and d == "bulk"):
				return true
		return false
	return e.task == task or e.get("task2") == task


func _chips(task: String) -> HFlowContainer:
	var f := U.flow()
	U.tag(f, "staff-" + task)
	live(func():
		var on: Array = App.state.staff.filter(func(e): return _on_step(e, task))
		var names: Array = on.map(func(e): return [e.name, e.status])
		var key := str(names) + str(App.state.unlocked.get("staff", false))
		if f.get_meta("k", "") == key:
			return
		f.set_meta("k", key)
		for c in f.get_children():
			c.queue_free()
		if names.is_empty():
			f.add_child(U.label("manual", "Muted", Strings.TIPS.manual))
		else:
			f.add_child(U.label("%d staff" % names.size(), "Muted"))
		for n in names.slice(0, CHIP_NAMES):
			f.add_child(_chip(n[0], n[1]))
		if names.size() > CHIP_NAMES:
			f.add_child(_chip("+%d" % (names.size() - CHIP_NAMES), ", ".join(names.slice(CHIP_NAMES).map(func(n): return n[0]))))
		if App.state.unlocked.get("staff", false):
			f.add_child(U.small("+ Assign", func(): App.main.switch_tab("staff"), Strings.TIPS.assign)))
	return f


func _chip(text: String, tip: String) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.theme_type_variation = "Chip"
	chip.tooltip_text = tip
	var l := U.label(text)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.add_child(l)
	return chip


## One step of the loop: a numbered head, the step's controls, then its staff
## at the bottom.
func _stage(title: String, tag: String, body: Array, task: String) -> PanelContainer:
	var b := U.box([U.label(title, "Head")])
	U.tag(b, tag)
	var v := U.inner(b)
	for c in body:
		v.add_child(c)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	if task != "":
		v.add_child(_chips(task))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_stretch_ratio = 1.15 if tag == "stage-price" else 1.0
	return b


func _arrow() -> Label:
	var a := U.label("›", "Head")
	a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return a


func _big(value: Label, unit: String, tip := "") -> HBoxContainer:
	value.theme_type_variation = "Big"
	var h := U.hbox([value, U.label(unit, "Muted")], 3)
	h.alignment = BoxContainer.ALIGNMENT_BEGIN
	if tip != "":
		value.tooltip_text = tip
		value.mouse_filter = Control.MOUSE_FILTER_PASS
	return h


func build() -> void:
	var ui := App.ui
	ui.shopSet = App.released_or(ui.shopSet)
	var sid: String = ui.shopSet
	var stages := U.hbox([], 3)
	stages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	U.tag(stages, "loop")
	add_child(stages)

	# 1 Distributor
	var bv: Array = []
	if App.released().size() > 1:
		bv.append(U.tag(U.option(App.set_items(), sid, func(v):
			App.ui.shopSet = v
			App.main.redraw(true), ""), "shop-set"))
	var fields := U.vbox([], 1)
	U.tag(fields, "buy-fields")
	bv.append(fields)
	var price := live_text(U.label(""), func(): return Fmt.money(Game.booster_price(App.state, _st())) + " each")
	fields.add_child(U.kv("Price", price, Strings.TIPS.buy))
	fields.add_child(U.kv("Supply", live_text(U.label(""), func():
		var st := _st()
		return "sold out" if Game.sold_out(App.state, st) else Fmt.num(Game.supply(App.state, st).left)), Strings.TIPS.supply))
	fields.add_child(U.kv("Room", live_text(U.label(""), func():
		return "%s / %s%s" % [Fmt.num(Game.storage_used(App.state)), Fmt.num(Game.stock_capacity(App.state)),
			" · warehouse" if Game.room_for(App.state) == "warehouse" else ""]), Strings.TIPS.sealed))
	var nxt = Game.next_release(App.state, App.sets)
	if nxt:
		fields.add_child(U.hbox([U.label("Next: " + nxt.name, "Muted", Strings.TIPS.nextSet), U.grow(), live_text(U.label("", "Muted", Strings.TIPS.nextSet), func():
			var n = Game.next_release(App.state, App.sets)
			if n == null:
				return ""
			var days: int = Supply.release_day(App.state, n) - int(App.state.day)
			return "%d days" % days if days > 1 else ("tomorrow" if days == 1 else "soon"))]))
	var buttons := U.flow()
	for n in [[1, "Buy 1"], [5, "Buy 5"], [10, "Buy 10"], [100, "Buy 100"], [0, "Max"]]:
		var count: int = n[0]
		var b := U.btn(n[1], func(): App.main.act_buy(_st(), count), "Primary" if count == 1 else "", Strings.TIPS.buyAll if count == 0 else Strings.TIPS.buy if count == 1 else Strings.TIPS.buyN)
		live_dis(b, func(): return _can_buy(_st()) < maxi(1, count))
		if count == 0:
			live_btn_text(b, func(): return "Max (%s)" % Fmt.num(_can_buy(_st())))
		if count == 1:
			U.tag(b, "buy-1")
		buttons.add_child(b)
	bv.append(buttons)
	stages.add_child(_stage("1 · Distributor", "stage-buy", bv, "buy"))
	stages.add_child(_arrow())

	# 2 Open
	var sealed := live_text(U.label(""), func(): return Fmt.num(App.state.stock.get(_st().id, 0)))
	var ob := U.flow()
	for n in [[1, "Open 1"], [10, "Open 10"], [100, "Open 100"], [0, "Max"]]:
		var count: int = n[0]
		var b := U.btn(n[1], func(): App.main.act_open(_st(), count), "Primary" if count == 1 else "", Strings.TIPS.open1 if count == 1 else Strings.TIPS.openN)
		live_dis(b, func(): return float(App.state.stock.get(_st().id, 0)) < maxi(1, count))
		if count == 0:
			live_btn_text(b, func(): return "Max (%s)" % Fmt.num(App.state.stock.get(_st().id, 0)))
		if count == 1:
			U.tag(b, "open-1")
		ob.add_child(b)
	stages.add_child(_stage("2 · Open", "stage-open", [_big(sealed, "sealed", Strings.TIPS.open), ob], "open"))
	stages.add_child(_arrow())

	# 3 Put on sale
	if App.state.unlocked.get("priceList", false):
		var spares := live_text(U.label(""), func(): return Fmt.num(_avail()))
		var opts := U.vbox([
			U.hbox([U.label("Qty", "Muted"), U.grow(), U.option([["1", "1"], ["10", "10"], ["100", "100"], ["all", "Max"]], ui.priceQty, func(v): App.ui.priceQty = v, Strings.TIPS.priceQty)], 3),
			U.hbox([U.label("Price", "Muted"), U.grow(), U.option(App.level_items(), ui.priceLevel, func(v): App.ui.priceLevel = v, Strings.TIPS.priceLevel)], 3),
			U.hbox([U.label("Keep", "Muted"), U.grow(), U.option([["0", "0"], ["1", "1"]], ui.priceKeep, func(v): App.ui.priceKeep = v, Strings.TIPS.priceKeep)], 3),
		], 1)
		U.tag(opts, "price-opts")
		var pb := U.btn("Price", func(): App.main.act_price(), "Primary", Strings.TIPS.price)
		U.tag(pb, "price")
		live_dis(pb, func(): return _avail() == 0 or Game.free_slots(App.state) <= 0)
		var bulk := U.btn("Bulk", func(): App.main.act_bulk(), "", Strings.TIPS.bulk)
		live(func():
			var r := _bulk()
			bulk.text = "Bulk " + Fmt.money(r.total) if r.n else "Bulk"
			bulk.disabled = not r.n)
		stages.add_child(_stage("3 · Put on sale", "stage-price", [_big(spares, "spares", Strings.TIPS.spares), opts, U.flow([pb, bulk])], "price"))
	else:
		stages.add_child(_stage("3 · Put on sale", "stage-price", [U.label("open a booster", "Muted")], ""))
	stages.add_child(_arrow())

	# 4 Showcase
	if App.state.unlocked.get("showcase", false):
		var on := live_text(U.label(""), func(): return Fmt.num(App.state.showcase.size()))
		var cap := live_text(U.label("", "Muted"), func(): return "/ " + Fmt.num(Game.showcase_capacity(App.state)))
		var row := _big(on, "", Strings.TIPS.customers)
		row.add_child(cap)
		var sold := live_text(U.label(""), func(): return Fmt.num(App.state.stats.cardsSold))
		var view := U.btn("Counter", func(): App.main.switch_tab("showcase"), "", Strings.TIPS.counter)
		U.tag(view, "to-counter")
		stages.add_child(_stage("4 · Showcase", "stage-sell", [row, U.kv("Cards sold", sold), U.flow([view])], ""))
	else:
		stages.add_child(_stage("4 · Showcase", "stage-sell", [U.label("price a card", "Muted")], ""))

	# Recent
	var log_box := U.box([U.label("Recent", "Head")])
	U.tag(log_box, "recent")
	log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var log_list := U.vbox([], 1)
	U.inner(log_box).add_child(log_list)
	live(func():
		var lines: Array = App.state.log.slice(0, 10).map(func(l): return [l.text, l.kind])
		var key := str(lines)
		if log_list.get_meta("k", "") == key:
			return
		log_list.set_meta("k", key)
		for c in log_list.get_children():
			c.queue_free()
		if lines.is_empty():
			log_list.add_child(U.label("—", "Muted"))
		for l in lines:
			log_list.add_child(U.wrap(l[0], "Muted" if l[1] == "info" else "")))
	add_child(log_box)


## How many boosters the distributor can sell right now (cash, supply, room),
## so Buy 5 / 10 / 100 only light up when the whole lot goes through.
func _can_buy(st: Dictionary) -> int:
	var s := App.state
	if not Game.set_unlocked(s, st):
		return 0
	var price := Game.booster_price(s, st)
	var cash := floorf((s.money + 1e-9) / price) if price > 0 else INF
	var room := floorf(Game.storage_free(s) + Game.warehouse_free(s))
	return int(minf(minf(cash, room), floorf(Game.supply(s, st).left)))


func _job_text(e: Dictionary) -> String:
	var parts: Array = []
	for j in Game.jobs_of(e):
		parts.append(Strings.SKILL_NAMES[j[0]] + (" " + App.sets[j[1]].name if App.sets.has(j[1]) else ""))
	return " / ".join(parts) if parts.size() else "—"


## Binder numbers change only when cards move; both scans of the whole binder
## are cached on that (they cost ~20 ms with every collection out).
var _memo := {}


func _binder_key() -> String:
	var s := App.state
	return "%s|%s|%s|%s|%s|%s|%s" % [s.get("_binderVer", 0), s.day, App.ui.priceKeep, s.rules.bulkBelow, s.stats.cardsListed,
		s.stats.bulkSold, s.showcase.size()]


func _bulk() -> Dictionary:
	var k := _binder_key()
	if _memo.get("bulkKey") != k:
		_memo.bulkKey = k
		_memo.bulk = Game.bulk_spares(App.state, App.sets, float(App.ui.priceKeep))
	return _memo.bulk


func _avail() -> int:
	var k := _binder_key()
	if _memo.get("availKey") != k:
		_memo.availKey = k
		_memo.avail = _avail_scan()
	return _memo.avail


func _avail_scan() -> int:
	var keep := float(App.ui.priceKeep)
	var n := 0.0
	for sid in App.state.binder:
		var cards: Dictionary = App.state.binder[sid]
		for cid in cards:
			if cards[cid] > keep:
				n += cards[cid] - keep
	return int(n)
