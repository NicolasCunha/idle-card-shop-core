extends TabPanel
## Phone (desktop 2.6.0): collections in release order on the left; the chosen
## one's boosters (buy from and sell to rival shops) and booster box (from the
## distributor) with 5 / 10 / 100 / Max, then its card prices with search,
## rarity filter and sort.

var search: LineEdit
var _timer: SceneTreeTimer
# Card rows, sorting and the shown page's price lines are computed
# on a worker thread (thousands of cards); the tab shows the last result until
# the new one is in.
var _mutex := Mutex.new()
var _job := -1
var _job_key := ""
var _done = null # result from the worker, picked up in _process
var _result := {} # last finished result


func _init() -> void:
	super()
	refresh_ms = 1000
	search = LineEdit.new()
	search.keep_editing_on_text_submit = true # 2.8.0: Enter keeps typing
	search.placeholder_text = Strings.SEARCH_ALL
	search.tooltip_text = Strings.TIPS.search
	search.custom_minimum_size.x = 200
	search.clear_button_enabled = true
	search.context_menu_enabled = false
	search.text_changed.connect(func(_t):
		var t := get_tree().create_timer(0.15)
		_timer = t
		t.timeout.connect(func():
			if _timer != t:
				return
			App.ui.marketQuery = search.text
			App.ui.marketPage = 0
			App.main.redraw(true)
			search.grab_focus()))
	keep.append(search)


func sig() -> String:
	var u := App.ui
	return "%s|%s|%s|%s|%s|%s|%d|%s|%s" % [App.state.day, u.marketSet, u.marketSort, u.marketPage, u.marketQuery, App.prefs.marketPageSize, App.lock_sig(), u.phoneSel, u.phoneRarity]


func _pager(page: int, pages: int, total: int, size: int) -> HBoxContainer:
	var h := U.hbox([U.label("Per page", "Muted"), U.option(App.PAGE_SIZES.map(func(n): return [n, str(n) if n else "All"]), size, func(v):
		App.prefs.marketPageSize = int(v)
		SaveData.save_prefs(App.prefs)
		App.ui.marketPage = 0
		App.main.redraw(true)), U.grow()])
	if pages > 1:
		var prev := U.small("‹", func(): _page(page - 1))
		prev.disabled = page <= 0
		var nxt := U.small("›", func(): _page(page + 1))
		nxt.disabled = page >= pages - 1
		h.add_child(prev)
		h.add_child(U.label("%d / %d" % [page + 1, pages], "Muted"))
		h.add_child(nxt)
	else:
		h.add_child(U.label("%d cards" % total, "Muted"))
	return h


func _page(p: int) -> void:
	App.ui.marketPage = p
	App.main.redraw(true)
	App.main.scroll_top()


func _key(ids: Array) -> String:
	var u := App.ui
	return "%s|%s|%s|%s|%s|%s|%s|%s" % [App.state.day, u.marketSort, u.marketPage, u.marketQuery, App.prefs.marketPageSize, ids.size(), ",".join(ids), u.phoneRarity]


func _process(_d: float) -> void:
	if _job == -1 or not WorkerThreadPool.is_task_completed(_job):
		return
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1
	_mutex.lock()
	_result = _done
	_done = null
	_mutex.unlock()
	if is_visible_in_tree():
		var t0 := PerfLog.now()
		App.main.redraw(true)
		PerfLog.done("market", "show rows", t0)


func _exit_tree() -> void:
	if _job != -1:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1


## Runs on a worker: reads only collection data and the Market caches (locked).
static func _compute(key: String, ids: Array, sets: Dictionary, query: String, sort: String, day: int, page: int, size: int, rarity: String) -> Dictionary:
	var match := GameData.card_filter(query)
	var rows: Array = []
	for id in ids:
		var st: Dictionary = sets[id]
		for c in st.cards:
			if (rarity != "" and c.rarity != rarity) or not match.call(c, st):
				continue
			var r := {"st": st, "c": c}
			if sort != "number":
				var now := Market.market_value(st, c, day)
				r.now = now
				r.d1 = now / Market.market_value(st, c, day - 1) - 1.0
				r.d7 = now / Market.market_value(st, c, day - 7) - 1.0
			rows.append(r)
	match sort:
		"price": rows.sort_custom(func(a, b): return a.now > b.now)
		"d1": rows.sort_custom(func(a, b): return a.d1 > b.d1)
		"d7": rows.sort_custom(func(a, b): return a.d7 > b.d7)
	var pages := maxi(1, ceili(rows.size() / float(size))) if size else 1
	page = clampi(page, 0, pages - 1)
	var shown: Array = rows.slice(page * size, (page + 1) * size) if size else rows
	for r in shown:
		r.hist = Market.history(r.st, r.c, day, 30)
	return {"key": key, "shown": shown, "total": rows.size(), "pages": pages, "page": page}


func _start(key: String, ids: Array, size: int) -> void:
	if _job != -1:
		if _job_key == key:
			return
		var tw := PerfLog.now()
		WorkerThreadPool.wait_for_task_completion(_job) # finishes quickly; keeps one job at a time
		PerfLog.done("market", "waited for old rows job", tw)
		_job = -1
	_job_key = key
	var u := App.ui
	var args := [key, ids.duplicate(), App.sets, str(u.marketQuery), str(u.marketSort), int(App.state.day), int(u.marketPage), size, str(u.phoneRarity)]
	PerfLog.line("market", 0.0, "rows job start " + key)
	_job = WorkerThreadPool.add_task(func():
		var t0 := PerfLog.now()
		var r: Dictionary = _compute.callv(args)
		PerfLog.done("market", "rows job (worker) %d rows" % int(r.total), t0)
		_mutex.lock()
		_done = r
		_mutex.unlock(), false, "Market rows")


const QTYS := [5, 10, 100, 0]

var _match_memo := {"k": "", "ids": []}


## Released collections with at least one card matching the search.
func _matching(rel: Array, q: String) -> Array:
	var k := q + "|" + ",".join(rel)
	if _match_memo.k != k:
		var match := GameData.card_filter(q)
		_match_memo.k = k
		_match_memo.ids = rel.filter(func(id):
			var st: Dictionary = App.sets[id]
			return st.cards.any(func(c): return match.call(c, st)))
	return _match_memo.ids


## 5 / 10 / 100 / Max (N); each lights up only when the whole lot goes through.
func _qty_row(label: String, can: Callable, act: Callable, tip := "") -> VBoxContainer:
	var row := U.hbox([], 2)
	for n in QTYS:
		var count: int = n
		var b := U.small(str(count) if count else "Max", func():
			var k: int = int(can.call()) if count == 0 else count
			if k > 0 and int(act.call(k)) > 0:
				App.main.sfx("coin")
			App.main.redraw(), tip)
		live_dis(b, func(): return int(can.call()) < maxi(1, count))
		if count == 0:
			live_btn_text(b, func(): return "Max (%s)" % Fmt.num(int(can.call())))
		row.add_child(b)
	return U.vbox([U.label(label, "Muted"), row], 1)


func _room() -> float:
	return floorf(Game.storage_free(App.state) + Game.warehouse_free(App.state))


func _can_buy_market(st: Dictionary) -> int:
	if not Game.set_unlocked(App.state, st):
		return 0
	var p := Game.market_booster_buy_price(App.state, st)
	var cash := floorf((App.state.money + 1e-9) / p) if p > 0 else 0.0
	return int(minf(minf(cash, floorf(Game.supply(App.state, st).held)), _room()))


func _can_buy_box(st: Dictionary) -> int:
	if not Game.set_unlocked(App.state, st):
		return 0
	var p := Game.box_price(App.state, st)
	var cash := floorf((App.state.money + 1e-9) / p) if p > 0 else 0.0
	return int(minf(minf(cash, floorf(Game.supply(App.state, st).left / Game.BOX_SIZE)), floorf(_room() / Game.BOX_SPACE)))


func _boosters_box(st: Dictionary) -> PanelContainer:
	var id: String = st.id
	var bx := U.box([U.label("Boosters", "Head")])
	U.tag(bx, "boosters")
	bx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := U.inner(bx)
	v.add_child(U.kv("Yours", live_text(U.label(""), func(): return Fmt.num(App.state.stock.get(id, 0)))))
	var ch := U.label("")
	live(func():
		var m := Game.supply(App.state, st)
		var d := Game.market_booster_value(App.state, st) / Supply.market_value_ago(st, m, App.state.day, 7) - 1.0
		ch.text = "%s · 7d %s" % [Fmt.money(Game.market_booster_value(App.state, st)), Fmt.pct(d)])
	v.add_child(U.kv("Market", ch, Strings.TIPS.boosterMarket))
	v.add_child(U.kv("Rivals hold", live_text(U.label(""), func(): return Fmt.num(Game.supply(App.state, st).held)), Strings.TIPS.supply))
	v.add_child(_qty_row("Buy " + Fmt.money(Game.market_booster_buy_price(App.state, st)), func(): return _can_buy_market(st),
		func(n): return Game.repeat(Game.buy_market_booster, App.state, st, n), Strings.TIPS.marketBuy))
	v.add_child(_qty_row("Sell " + Fmt.money(Game.market_booster_sell_price(App.state, st)), func(): return int(App.state.stock.get(id, 0)),
		func(n): return Game.repeat(Game.sell_market_booster, App.state, st, n), Strings.TIPS.marketSell))
	return bx


func _box_box(st: Dictionary) -> PanelContainer:
	var g: String = "x:" + st.id
	var bx := U.box([U.label("Booster box", "Head")])
	bx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := U.inner(bx)
	v.add_child(U.kv("Yours", live_text(U.label(""), func(): return Fmt.num(Game.goods_owned(App.state, g)))))
	v.add_child(U.kv("Market", live_text(U.label(""), func(): return Fmt.money(Game.good_value(App.state, App.sets, g))), Strings.TIPS.boosterMarket))
	v.add_child(U.kv("Distributor", live_text(U.label(""), func():
		return "sold out" if Game.supply(App.state, st).left < Game.BOX_SIZE else Fmt.num(floorf(Game.supply(App.state, st).left / Game.BOX_SIZE))), Strings.TIPS.supply))
	v.add_child(_qty_row("Buy " + Fmt.money(Game.box_price(App.state, st)), func(): return _can_buy_box(st),
		func(n): return Game.repeat(Game.buy_box, App.state, st, n), Strings.TIPS.box))
	return bx


func build() -> void:
	var ui := App.ui
	var rel := App.released()
	# 2.8.0: the search covers every collection; the list keeps only the
	# collections with a matching card.
	var q: String = ui.marketQuery
	if search.text != q and not search.has_focus():
		search.text = q
	if q != "":
		rel = _matching(rel, q)
	if not ui.phoneSel in rel:
		ui.phoneSel = rel[0] if rel.size() else ""
	var sel: String = ui.phoneSel
	var ids := [sel] if sel != "" else []
	ui.marketSet = sel
	var sort: String = ui.marketSort
	var size: int = App.prefs.marketPageSize if int(App.prefs.marketPageSize) in App.PAGE_SIZES else 25
	var key := _key(ids)
	var ready: bool = _result.get("key", "") == key
	if not ready:
		_start(key, ids, size)
	var res: Dictionary = _result
	var shown: Array = res.get("shown", []) if ready or res.get("key", "").contains(sel) else []
	var pages: int = res.get("pages", 1)
	if ready:
		ui.marketPage = res.page

	if search.get_parent():
		search.get_parent().remove_child(search)
	add_child(U.hbox([search, U.grow()], 4))
	# List + detail: collections in release order.
	var md := U.hbox([], 4)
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
		list.add_child(U.pick("%02d %s" % [App.order.find(sid) + 1, App.sets[sid].name], "", sel == sid, func():
			App.ui.phoneSel = sid
			App.ui.marketPage = 0
			App.ui.phoneRarity = ""
			App.main.redraw(true)))
	var det := U.vbox([], 3)
	det.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	md.add_child(det)
	if rel.is_empty():
		U.inner(lbox).add_child(U.label("No cards", "Muted"))
	if sel == "":
		return
	var st: Dictionary = App.sets[sel]
	det.add_child(U.label(st.name, "Head"))
	det.add_child(U.hbox([_boosters_box(st), _box_box(st)], 4))

	# Card prices of the chosen collection.
	var rars: Array = [["", "All"]]
	for r in st.rarities:
		rars.append([r, st.rarities[r].short, st.rarities[r].name])
	var cb := U.box([U.hbox([U.label("Cards", "Head"), U.grow(), U.label("Sort", "Muted"), U.option([["number", "Number"], ["price", "Price"], ["d1", "1 day"], ["d7", "7 days"]], sort, func(v):
		App.ui.marketSort = v
		App.ui.marketPage = 0
		App.main.redraw(true))], 3)])
	U.tag(cb, "market-cards")
	det.add_child(cb)
	var cv := U.inner(cb)
	cv.add_child(U.hbox([U.label("Rarity", "Muted"), U.seg(rars, ui.phoneRarity, func(v):
		App.ui.phoneRarity = v
		App.ui.marketPage = 0
		App.main.redraw(true), Strings.TIPS.rarityFilter)], 3))
	var total: int = res.get("total", 0)
	cv.add_child(_pager(ui.marketPage, pages, total, size))
	var table := U.grid(8, [], 6)
	for h in ["", "#", "Card", "Today", "1d", "7d", "30d", ""]:
		table.add_child(U.label(h, "Muted"))
	for r in shown:
		var rst: Dictionary = r.st
		var c: Dictionary = r.c
		var hist: Array = r.hist
		var now: float = hist.back()
		var d1: float = now / hist[hist.size() - 2] - 1.0
		var d7: float = now / hist[hist.size() - 8] - 1.0
		var thumb := Button.new()
		thumb.flat = true
		thumb.focus_mode = Control.FOCUS_NONE
		thumb.add_theme_stylebox_override("normal", Palette.empty())
		thumb.add_theme_stylebox_override("hover", Palette.box(Color(0, 0, 0, 0), Palette.c.accent, 1, Vector4()))
		thumb.custom_minimum_size = CardView.SIZES.xs
		thumb.add_child(CardView.new().setup(rst, c, "xs"))
		thumb.tooltip_text = c.name
		thumb.pressed.connect(func(): App.main.show_card(rst, c))
		table.add_child(thumb)
		table.add_child(U.right(U.label(c.number if c.number != "" else str(c.index), "Muted")))
		table.add_child(U.expand(U.hbox([U.rarity_tag(rst, c), U.label(c.name)], 2)))
		table.add_child(U.right(U.label(Fmt.money(now))))
		table.add_child(U.right(U.signed(d1, Fmt.pct(d1))))
		table.add_child(U.right(U.signed(d7, Fmt.pct(d7))))
		table.add_child(Spark.new().setup(hist, 40, 9))
		var cost := now * Game.MARKET_BUY_RATE
		var b := U.small("Buy " + Fmt.money(cost), func(): App.main.act(func(): return Game.buy_single(App.state, App.sets, rst, c), "coin"), Strings.TIPS.single)
		cost_btn(b, cost)
		table.add_child(b)
	table.modulate.a = 1.0 if ready else 0.5
	cv.add_child(table)
	if res.is_empty():
		cv.add_child(U.label("loading", "Muted"))
	elif ready and shown.is_empty():
		cv.add_child(U.label("No cards", "Muted"))
	if pages > 1:
		cv.add_child(_pager(ui.marketPage, pages, total, size))
