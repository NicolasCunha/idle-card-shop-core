extends TabPanel
## Counter (desktop 2.7.0): the showcase on the left, tagged cards grouped by
## card and price (a group that sells out fades with "Sold" for 3 s), and the
## customers on the right, each with the card's collection and number.


func _init() -> void:
	super()
	refresh_ms = 500
	min_render_ms = 2000


const PAGE := 60
var _limit := PAGE
var _counts := {} # group key -> copies now in the showcase
var _counts_n := -1


## Sales only lower counts (patched live); the table is rebuilt when cards are
## added, the day changes, or the showcase empties.
func sig() -> String:
	var s := App.state
	return "%s|%s|%s|%s" % [s.day, s.stats.cardsListed, s.showcase.is_empty(), _limit]


static func _gkey(it: Dictionary) -> String:
	return "%s:%s:%s" % [it.s, it.c, it.p]


func _count_now() -> void:
	if _counts_n == App.state.showcase.size():
		return
	_counts_n = App.state.showcase.size()
	_counts = {}
	for it in App.state.showcase:
		var k := _gkey(it)
		_counts[k] = _counts.get(k, 0) + 1


## Groups sold out in the last few seconds: shown faded with "Sold", then
## dropped (2.7.0). key -> {"it": showcase item, "at": msec}
var _sold := {}
const SOLD_MS := 3000
var _prev := {}
var _prev_sold := 0


func build() -> void:
	var groups := {}
	var rows: Array = []
	_counts_n = -1
	for it in App.state.showcase:
		var k := _gkey(it)
		if not groups.has(k):
			groups[k] = {"it": it, "n": 0}
			rows.append(groups[k])
		groups[k].n += 1
	var now := Time.get_ticks_msec()
	# groups that sold out since the last build still get their 3 s of "Sold"
	for k in _prev:
		if not groups.has(k) and not _sold.has(k) and App.state.stats.cardsSold > _prev_sold:
			_sold[k] = {"it": _prev[k], "at": now}
	_prev = {}
	for k in groups:
		_prev[k] = groups[k].it
	_prev_sold = App.state.stats.cardsSold
	for k in _sold.keys():
		if now - _sold[k].at > SOLD_MS or groups.has(k):
			_sold.erase(k)
		else:
			rows.append({"it": _sold[k].it, "n": 0})
	rows.sort_custom(func(a, b): return a.it.p > b.it.p)
	var cols := U.hbox([], 4)
	add_child(cols)

	# Left: what is for sale now.
	var left := U.box([])
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	cols.add_child(left)
	var lv := U.inner(left)
	var recall := U.small("Recall all", func(): App.main.act(func(): Game.recall_showcase(App.state)), Strings.TIPS.recall)
	recall.disabled = App.state.showcase.is_empty()
	lv.add_child(U.hbox([U.label("Showcase", "Head"), live_text(U.label("", "Muted", Strings.TIPS.showcaseCount), func():
		return "%s / %s" % [Fmt.num(App.state.showcase.size()), Fmt.num(Game.showcase_capacity(App.state))]), U.grow(), recall]))
	var table := U.vbox([], 1)
	U.tag(table, "showcase-table")
	lv.add_child(U.hbox([U.fixed(U.label("", "Muted"), 10), U.expand(U.label("Card", "Muted")), U.right(U.fixed(U.label("Tag", "Muted"), 40) as Label),
		U.fixed(U.label("Customers", "Muted"), 50)], 4))
	var shown := 0
	for g in rows:
		if shown >= _limit:
			break
		shown += 1
		table.add_child(_sale_row(g.it, g.n == 0))
	lv.add_child(table)
	if rows.size() > shown:
		lv.add_child(U.hbox([U.label("%d more" % (rows.size() - shown), "Muted"), U.small("Show more", func():
			_limit += PAGE
			App.main.redraw())]))
	if rows.is_empty():
		lv.add_child(U.label("Empty", "Muted"))

	# Right: what customers did.
	var cust := U.box([])
	U.tag(cust, "customers")
	cust.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(cust)
	var cv := U.inner(cust)
	var sum := U.flow()
	cv.add_child(U.label("Customers", "Head", Strings.TIPS.feelings))
	cv.add_child(sum)
	var list := U.vbox([], 2)
	cv.add_child(list)
	live(func(): _feel(sum, list))


## One group of copies on sale: card, collection and number, tag, and what
## customers think of the tag. Sold out: faded, "Sold", gone after 3 s.
func _sale_row(it: Dictionary, sold: bool) -> PanelContainer:
	var gk := _gkey(it)
	var st: Dictionary = App.sets[it.s]
	var c: Dictionary = st.by_id[it.c]
	var mv := Game.market_value(App.state, st, c)
	var off: float = it.p / mv - 1.0
	var p := PanelContainer.new()
	p.theme_type_variation = "Flat"
	var cnt := U.label("", "Muted")
	var nm := U.label(c.name)
	nm.clip_text = true
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var info := U.vbox([U.hbox([U.rarity_tag(st, c), nm, cnt], 2),
		U.label("%s · %s" % [st.name, c.number if c.number != "" else str(c.index)], "Muted")], 2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var feel := U.feeling_tag(Game.feeling(it.p, mv), "market %s · %s" % [Fmt.money(mv), "at market" if absf(off) < 0.005 else Fmt.pct(off)])
	var last: Control = U.fixed(feel, 50)
	var sold_l := U.label("Sold", "Strong")
	sold_l.visible = sold
	feel.visible = not sold
	var h := U.hbox([_thumb(st, c), info, U.right(U.fixed(U.label(Fmt.money(it.p)), 40) as Label), U.hbox([last, sold_l], 0)], 4)
	p.add_child(h)
	if sold:
		p.modulate.a = 0.4
	live(func():
		_count_now()
		var n: int = _counts.get(gk, 0)
		cnt.text = "×%d" % n if n > 1 else ""
		if n == 0:
			if not _sold.has(gk):
				_sold[gk] = {"it": it, "at": Time.get_ticks_msec()}
			var gone: bool = Time.get_ticks_msec() - _sold[gk].at > SOLD_MS
			p.modulate.a = 0.4
			feel.visible = false
			sold_l.visible = true
			p.visible = not gone
		else:
			p.modulate.a = 1.0
			feel.visible = true
			sold_l.visible = false
			p.visible = true)
	return p


## 2.8.0: a 15x21 thumbnail, centred, so the art keeps its shape and borders.
func _thumb(st: Dictionary, c: Dictionary) -> CardView:
	var cv := CardView.new().setup(st, c, "xs")
	cv.custom_minimum_size = Vector2(15, 21)
	cv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return cv


func _feel(sum: Container, list: VBoxContainer) -> void:
	var fb := Game.feedback_summary(App.state)
	var total: Dictionary = fb.total
	var recent: Array = App.state.get("_feedback", []).slice(-14)
	recent.reverse()
	var key := str(App.state.get("_feedbackVer", 0))
	if list.get_meta("k", "") == key:
		return
	list.set_meta("k", key)
	for c in sum.get_children():
		c.queue_free()
	for c in list.get_children():
		c.queue_free()
	var looks: float = total.get("looks", 0)
	if looks:
		for f in Game.FEELINGS:
			var l := U.feeling_tag(f.key)
			l.text += " %d%%" % int(round(total.get(f.key, 0) / looks * 100))
			sum.add_child(l)
	if total.get("missed", 0):
		var m := U.label("✕ wanted new set %d%%" % int(round(total.missed / (total.missed + looks) * 100)))
		m.add_theme_color_override("font_color", Palette.c.down)
		sum.add_child(m)
	for e in recent:
		var st = App.sets.get(e.s)
		if e.get("miss"):
			if st:
				var m := U.label("✕ wanted " + st.name)
				m.add_theme_color_override("font_color", Palette.c.down)
				list.add_child(U.hbox([m, U.label("left", "Muted")]))
			continue
		if st == null or not st.by_id.has(e.c):
			continue
		var c: Dictionary = st.by_id[e.c]
		var nm := U.label(c.name)
		nm.clip_text = true
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var res := U.label("bought" if e.b else "passed", "Up" if e.b else "Muted")
		list.add_child(U.vbox([U.hbox([U.rarity_tag(st, c), nm, U.label(Fmt.money(e.p)), U.feeling_tag(e.f), U.fixed(res, 34)], 3),
			U.label("%s · %s" % [st.name, c.number if c.number != "" else str(c.index)], "Muted")], 2))
	if list.get_child_count() == 0:
		list.add_child(U.label("no customers yet", "Muted"))
