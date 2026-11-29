extends TabPanel
## Showcase (ui.js PANELS.showcase): tagged cards grouped by card and price,
## and what customers think of the tags.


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
	rows.sort_custom(func(a, b): return a.it.p > b.it.p)
	var recall := U.btn("Recall all", func(): App.main.act(func(): Game.recall_showcase(App.state)), "", Strings.TIPS.recall)
	recall.disabled = App.state.showcase.is_empty()
	add_child(U.hbox([U.label("Showcase", "Head"), live_text(U.label("", "Muted", Strings.TIPS.showcaseCount), func():
		return "%s / %s" % [Fmt.num(App.state.showcase.size()), Fmt.num(Game.showcase_capacity(App.state))]), U.grow(), recall]))

	var table := U.grid(7, [], 6)
	for h in ["", "Card", "#", "Collection", "Tag", "Market", "Customers"]:
		table.add_child(U.label(h, "Muted"))
	var shown := 0
	for g in rows:
		if shown >= _limit:
			break
		shown += 1
		var it: Dictionary = g.it
		var gk := _gkey(it)
		var cells: Array = []
		var st: Dictionary = App.sets[it.s]
		var c: Dictionary = st.by_id[it.c]
		var mv := Game.market_value(App.state, st, c)
		var off: float = it.p / mv - 1.0
		cells.append(CardView.new().setup(st, c, "xs"))
		var name := U.hbox([U.rarity_tag(st, c), U.label(c.name)], 2)
		var cnt := U.label("", "Muted")
		name.add_child(cnt)
		cells.append(name)
		cells.append(U.right(U.label(c.number if c.number != "" else str(c.index), "Muted")))
		cells.append(U.label(st.name, "Muted"))
		cells.append(U.right(U.label(Fmt.money(it.p))))
		cells.append(U.right(U.label(Fmt.money(mv), "Muted")))
		cells.append(U.feeling_tag(Game.feeling(it.p, mv), "market" if absf(off) < 0.005 else Fmt.pct(off)))
		for cell in cells:
			table.add_child(cell)
		live(func():
			_count_now()
			var n: int = _counts.get(gk, 0)
			cnt.text = "×%d" % n if n > 1 else ""
			for cell in cells:
				cell.visible = n > 0)
	U.tag(table, "showcase-table")
	add_child(table)
	if rows.size() > shown:
		add_child(U.hbox([U.label("%d more" % (rows.size() - shown), "Muted"), U.small("Show more", func():
			_limit += PAGE
			App.main.redraw())]))
	if rows.is_empty():
		add_child(U.label("Empty", "Muted"))

	var cust := U.box([])
	U.tag(cust, "customers")
	var cv := U.inner(cust)
	var sum := U.hbox([], 6)
	cv.add_child(U.hbox([U.label("Customers", "Head", Strings.TIPS.feelings), U.grow(), sum]))
	var list := U.vbox([], 1)
	cv.add_child(list)
	add_child(cust)
	live(func(): _feel(sum, list))


func _feel(sum: HBoxContainer, list: VBoxContainer) -> void:
	var fb := Game.feedback_summary(App.state)
	var total: Dictionary = fb.total
	var recent: Array = App.state.get("_feedback", []).slice(-12)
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
		list.add_child(U.hbox([U.rarity_tag(st, c), U.label(c.name), U.label(Fmt.money(e.p)), U.feeling_tag(e.f),
			U.label("bought" if e.b else "passed", "Muted")]))
	if list.get_child_count() == 0:
		list.add_child(U.label("no customers yet", "Muted"))
