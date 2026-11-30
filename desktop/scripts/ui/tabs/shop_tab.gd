extends TabPanel
## Shop place (desktop 2.6.0, Bento): the four steps of the loop as cards that
## line up, Distributor > Open > Put on sale > Showcase, each with its staff
## count; Recent below them and Pending on the right.


func _init() -> void:
	super()
	refresh_ms = 500


func sig() -> String:
	var s := App.state
	return "%s|%s|%s|%d|%s|%d|%d" % [s.unlocked.get("priceList", false), s.unlocked.get("showcase", false), s.unlocked.get("staff", false), s.staff.size(), App.ui.shopSet, App.order.size(), App.lock_sig()]


func _st() -> Dictionary:
	return App.sets[App.released_or(App.ui.shopSet)]


func _on_step(e: Dictionary, task: String) -> bool:
	return _on_step_s(e, task)


## Staff on one step of the loop (2.6.0): only how many, as a button that lists
## them, and "+ Assign" to the Staff room filtered on that job.
func _crew(task: String) -> HBoxContainer:
	var h := U.hbox([], 3)
	U.tag(h, "staff-" + task)
	var n := U.small("", func(): show_crew(task), Strings.TIPS.crew)
	live(func():
		var k: int = App.state.staff.filter(func(e): return _on_step(e, task)).size()
		var t := "manual" if k == 0 else "%d staff" % k
		if n.text != t:
			n.text = t
		n.disabled = k == 0)
	h.add_child(n)
	h.add_child(U.grow())
	if App.state.unlocked.get("staff", false):
		h.add_child(U.small("+ Assign", func():
			App.ui.staffFilter = task
			App.main.switch_tab("staff"), Strings.TIPS.assign))
	return h


const STEP_NAMES := {"buy": "Distributor", "open": "Open", "price": "Put on sale"}


static func show_crew(task: String) -> void:
	var on: Array = App.state.staff.filter(func(e): return _on_step_s(e, task))
	var g := U.grid(3, [], 8)
	for e in on:
		var why := "Routine: " + str(Routines.find(App.state, e.routine).name) if e.get("routine") != null else ("Main job" if e.task == task else "Backup job")
		var sk: String = "price" if task == "price" else task
		g.add_child(U.label(e.name))
		g.add_child(U.label(why, "Muted"))
		g.add_child(U.label("Lv %d" % e.skills[sk].lvl, "Muted"))
	var close := func(): App.main.close_overlay()
	App.main._modal([U.label("%s · %d staff" % [STEP_NAMES.get(task, task), on.size()], "Head"), g, U.gap(4),
		U.hbox([U.grow(), U.btn("Staff room", func():
			App.ui.staffFilter = task
			App.main.close_overlay()
			App.main.switch_tab("staff")), U.btn("Done", close, "Primary")])], 200)


static func _on_step_s(e: Dictionary, task: String) -> bool:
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


## One step of the loop (2.6.0): title with a faint ››› toward the next step,
## a big number, a fixed-height info block and controls block so the four
## cards line up, then the staff row at the bottom.
const INFO_H := 42
const CTRL_H := 66


func _stage(title: String, tag: String, big: Control, info: Array, ctrls: Array, task: String, flow := true) -> PanelContainer:
	var head := U.hbox([U.label(title, "Head")], 2)
	if flow:
		head.add_child(U.grow())
		var ch := U.label("›››", "Muted")
		ch.modulate.a = 0.45
		ch.tooltip_text = Strings.TIPS.flow
		ch.mouse_filter = Control.MOUSE_FILTER_PASS
		head.add_child(ch)
	var b := U.box([head])
	U.tag(b, tag)
	var v := U.inner(b)
	v.add_theme_constant_override("separation", 2)
	if big:
		v.add_child(big)
	var iv := U.vbox(info, 3) # room between the set picker and Supply
	iv.custom_minimum_size.y = INFO_H
	v.add_child(iv)
	var cv := U.vbox(ctrls, 2)
	cv.custom_minimum_size.y = CTRL_H
	v.add_child(cv)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	if task != "":
		v.add_child(_crew(task))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_stretch_ratio = 1.0
	return b


func _big(value: Label, unit: String, tip := "") -> HBoxContainer:
	value.theme_type_variation = "Big"
	var h := U.hbox([value, U.label(unit, "Muted")], 3)
	h.alignment = BoxContainer.ALIGNMENT_BEGIN
	if tip != "":
		value.tooltip_text = tip
		value.mouse_filter = Control.MOUSE_FILTER_PASS
	return h


## One button per row, full width (2.7.0: the cards stack their actions).
func _pairs(btns: Array) -> VBoxContainer:
	var v := U.vbox([], 2)
	for b in btns:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(b)
	return v


func build() -> void:
	var ui := App.ui
	ui.shopSet = App.released_or(ui.shopSet)
	var sid: String = ui.shopSet
	var main := U.hbox([], 4)
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(main)
	var left := U.vbox([], 4)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(left)
	var stages := U.hbox([], 3)
	stages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	U.tag(stages, "loop")
	left.add_child(stages)

	# Distributor
	var info: Array = []
	if App.released().size() > 1:
		var pick := SetPicker.make(App.set_items(), sid, func(v):
			App.ui.shopSet = v
			App.main.redraw(true), "")
		# long names would widen the first card: clip them
		pick.clip_text = true
		pick.custom_minimum_size.x = 40
		info.append(U.tag(pick, "shop-set"))
	var fields := U.vbox([], 0)
	U.tag(fields, "buy-fields")
	info.append(fields)
	fields.add_child(U.kv("Supply", live_text(U.label(""), func():
		var st := _st()
		return "sold out" if Game.sold_out(App.state, st) else Fmt.num(Game.supply(App.state, st).left)), Strings.TIPS.supply))
	fields.add_child(U.kv("Room", live_text(U.label(""), func():
		return "%s / %s" % [Fmt.num(Game.storage_used(App.state)), Fmt.num(Game.stock_capacity(App.state))]), Strings.TIPS.sealed))
	if App.released().size() == 1 and Game.next_release(App.state, App.sets) != null:
		fields.add_child(U.kv("Next", live_text(U.label("", "", Strings.TIPS.nextSet), func():
			var n = Game.next_release(App.state, App.sets)
			if n == null:
				return ""
			var days: int = Supply.release_day(App.state, n) - int(App.state.day)
			return "%d days" % days if days > 1 else ("tomorrow" if days == 1 else "soon")), Strings.TIPS.nextSet))
	elif info.size() > 1 and Game.next_release(App.state, App.sets) != null:
		live(func():
			var n = Game.next_release(App.state, App.sets)
			if n == null:
				return
			var days: int = Supply.release_day(App.state, n) - int(App.state.day)
			info[0].tooltip_text = "Next: %s, %s" % [n.name, "%d days" % days if days > 1 else ("tomorrow" if days == 1 else "soon")])
	var price := live_text(U.label(""), func(): return Fmt.money(Game.booster_price(App.state, _st())))
	var bb: Array = []
	for n in [[1, "Buy 1"], [10, "Buy 10"], [100, "Buy 100"], [0, "Max"]]:
		var count: int = n[0]
		var b := U.btn(n[1], func(): App.main.act_buy(_st(), count), "Primary" if count == 1 else "", Strings.TIPS.buyAll if count == 0 else Strings.TIPS.buy if count == 1 else Strings.TIPS.buyN)
		live_dis(b, func(): return _can_buy(_st()) < maxi(1, count))
		if count == 0:
			live_btn_text(b, func(): return "Max (%s)" % Fmt.num(_can_buy(_st())))
		if count == 1:
			U.tag(b, "buy-1")
		bb.append(b)
	stages.add_child(_stage("Distributor", "stage-buy", _big(price, "each", Strings.TIPS.buy), info, [_pairs(bb)], "buy"))

	# Open
	var sealed := live_text(U.label(""), func(): return Fmt.num(App.state.stock.get(_st().id, 0)))
	var ob: Array = []
	for n in [[1, "Open 1"], [10, "Open 10"], [100, "Open 100"], [0, "Max"]]:
		var count: int = n[0]
		var b := U.btn(n[1], func(): App.main.act_open(_st(), count), "Primary" if count == 1 else "", Strings.TIPS.open1 if count == 1 else Strings.TIPS.openN)
		live_dis(b, func(): return float(App.state.stock.get(_st().id, 0)) < maxi(1, count))
		if count == 0:
			live_btn_text(b, func(): return "Max (%s)" % Fmt.num(App.state.stock.get(_st().id, 0)))
		if count == 1:
			U.tag(b, "open-1")
		ob.append(b)
	var oinfo := [U.kv("All sealed", live_text(U.label(""), func():
		var t := 0.0
		for k in App.state.stock:
			t += float(App.state.stock[k])
		return Fmt.num(t)), Strings.TIPS.sealed)]
	stages.add_child(_stage("Open", "stage-open", _big(sealed, "sealed", Strings.TIPS.open), oinfo, [_pairs(ob)], "open"))

	# Put on sale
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
		stages.add_child(_stage("Put on sale", "stage-price", _big(spares, "spares", Strings.TIPS.spares), [opts], [_pairs([pb, bulk])], "price"))
	else:
		stages.add_child(_stage("Put on sale", "stage-price", null, [U.label("open a booster", "Muted")], [], ""))

	# Showcase
	if App.state.unlocked.get("showcase", false):
		var on := live_text(U.label(""), func(): return Fmt.num(App.state.showcase.size()))
		var row := _big(on, "", Strings.TIPS.customers)
		row.add_child(live_text(U.label("", "Muted"), func(): return "/ " + Fmt.num(Game.showcase_capacity(App.state))))
		var sold := live_text(U.label(""), func(): return Fmt.num(App.state.stats.cardsSold))
		var view := U.btn("Counter", func(): App.main.switch_tab("showcase"), "", Strings.TIPS.counter)
		U.tag(view, "to-counter")
		stages.add_child(_stage("Showcase", "stage-sell", row, [U.kv("Cards sold", sold)], [_pairs([view])], "", false))
	else:
		stages.add_child(_stage("Showcase", "stage-sell", null, [U.label("price a card", "Muted")], [], "", false))

	# Recent: below the cards, a fixed height that scrolls inside.
	var log_box := U.box([U.label("Recent", "Head")])
	U.tag(log_box, "recent")
	log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = 44
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var log_list := U.vbox([], 0)
	log_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(log_list)
	U.inner(log_box).add_child(sc)
	log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	live(func():
		var lines: Array = App.state.log.slice(0, 14).map(func(l): return [l.text, l.kind])
		var key := str(lines)
		if log_list.get_meta("k", "") == key:
			return
		log_list.set_meta("k", key)
		for c in log_list.get_children():
			c.queue_free()
		if lines.is_empty():
			log_list.add_child(U.label("—", "Muted"))
		for l in lines:
			var w := U.label(l[0], "Muted" if l[1] == "info" else "")
			w.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			w.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			log_list.add_child(w))
	left.add_child(log_box)

	# Pending: what waits on the player, each with the button that does it.
	var pend := U.box([U.label("Pending", "Head", Strings.TIPS.pending)])
	U.tag(pend, "pending")
	pend.custom_minimum_size.x = 150
	pend.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var pv := U.vbox([], 4)
	U.inner(pend).add_child(pv)
	live(func():
		var items := _pending()
		var key := str(items.map(func(it): return [it[0], it[1]]))
		if pv.get_meta("k", "") == key:
			return
		pv.set_meta("k", key)
		for c in pv.get_children():
			c.queue_free()
		if items.is_empty():
			pv.add_child(U.label("all running", "Muted"))
		for it in items:
			var t := U.label(it[0])
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var d := U.label(it[1], "Muted")
			d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var b := U.btn(it[2], it[3], "Primary")
			b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			pv.add_child(U.vbox([t, d, b], 1)))
	main.add_child(pend)


## [title, detail, button, action] for each thing waiting on the player, at
## most three, in the order they matter.
func _pending() -> Array:
	var s := App.state
	var P: Array = []
	if not Game.is_open(s):
		P.append(["Shop closed", "no customers", "Open shop", func(): App.main.toggle_shop()])
	var cap := Game.showcase_capacity(s)
	if s.unlocked.get("priceList", false) and cap > 0 and s.showcase.size() < cap * 0.5 and _avail() > 0:
		P.append(["Showcase low", "%s / %s on sale" % [Fmt.num(s.showcase.size()), Fmt.num(cap)], "Put on sale", func(): App.main.act_price()])
	var sealed_id := ""
	var sealed := 0.0
	for k in s.stock:
		if float(s.stock[k]) > 0:
			sealed += float(s.stock[k])
			if sealed_id == "":
				sealed_id = k
	if sealed > 0 and not s.staff.any(func(e): return _on_step(e, "open")):
		var oid: String = _st().id if float(s.stock.get(_st().id, 0)) > 0 else sealed_id
		P.append(["Sealed waiting", "%s boosters" % Fmt.num(sealed), "Open", func(): App.main.act_open(App.sets[oid], 0)])
	if Game.storage_free(s) + Game.warehouse_free(s) < 1:
		P.append(["Room full", "%s / %s" % [Fmt.num(Game.storage_used(s)), Fmt.num(Game.stock_capacity(s))], "Back room", func(): App.main.switch_tab("storage")])
	elif sealed == 0 and _can_buy(_st()) >= 1:
		P.append(["Nothing to open", "0 sealed", "Buy 10", func(): App.main.act_buy(_st(), 10)])
	return P.slice(0, 3)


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
