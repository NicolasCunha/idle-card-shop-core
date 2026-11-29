extends TabPanel
## Binder (desktop 2.6.0): one collection at a time with its progress, a rarity
## filter and every card, unseen ones hidden. A filled star marks a master set
## (every card found), an outline star a base set (every card up to the printed
## number, e.g. 1-82 of "/82"). Search looks in every collection by name,
## collection or number and shows only the collections and cards that match.

var search: LineEdit
var _timer: SceneTreeTimer
const MAX_PER_SET := 60


func _init() -> void:
	super()
	refresh_ms = 500
	search = LineEdit.new()
	search.keep_editing_on_text_submit = true # 2.8.0: Enter keeps typing
	search.placeholder_text = Strings.SEARCH_ALL
	search.tooltip_text = Strings.TIPS.binderSearch
	search.custom_minimum_size.x = 200
	search.clear_button_enabled = true
	search.context_menu_enabled = false
	search.text_changed.connect(func(_t):
		var t := get_tree().create_timer(0.2)
		_timer = t
		t.timeout.connect(func():
			if _timer != t:
				return
			App.ui.binderQuery = search.text
			App.main.redraw(true)))
	keep.append(search)


func sig() -> String:
	App.ui.binderSet = App.released_or(App.ui.binderSet)
	var st: Dictionary = App.sets[App.ui.binderSet]
	var q: String = App.ui.binderQuery
	return "%s|%d|%d|%s|%s|%s|%s" % [App.ui.binderSet, Game.collection_progress(App.state, st).seen, App.lock_sig(), q, App.ui.binderRarity,
		_seen_total() if q != "" else 0, _star_sig()]


## Every collection's star, so the picker and the stars follow sales; worked
## out again only when the binder changes.
var _star_memo := {"v": "", "s": ""}


func _star_sig() -> String:
	var v: String = "%d.%d" % [App.state.get("_binderVer", 0), App.state.get("_ownVer", 0)]
	if _star_memo.v != v:
		_star_memo.v = v
		_star_memo.s = "".join(App.released().map(func(id): return star_text(stars(App.state, App.sets[id])) + ","))
	return _star_memo.s


func _seen_total() -> int:
	var n := 0
	for sid in App.state.seen:
		n += App.state.seen[sid].size()
	return n


## The printed set size: the most common "/X" among card numbers (0 if none).
static func printed_total(st: Dictionary) -> int:
	if st.has("_printed"):
		return st._printed
	var count := {}
	for c in st.cards:
		var parts := String(c.get("number", "")).split("/")
		if parts.size() == 2 and parts[1].is_valid_int():
			count[parts[1]] = int(count.get(parts[1], 0)) + 1
	var best := ""
	for k in count:
		if best == "" or count[k] > count[best]:
			best = k
	st._printed = int(best) if best != "" else 0
	return st._printed


## Cards of the base set: numeric number up to X, with denominator X.
static func in_base(st: Dictionary, c: Dictionary) -> bool:
	var x := printed_total(st)
	var parts := String(c.get("number", "")).split("/")
	if x == 0:
		return true
	return parts.size() == 2 and parts[0].is_valid_int() and int(parts[0]) <= x and int(parts[1]) == x


## {found, total, bf, bt}: cards found (seen) for the progress line, and
## owned / base owned for the stars. A set counts only while every card is in
## the binder (Nicolas, 2026-11-29): selling one takes the star away.
static func stars(state: Dictionary, st: Dictionary) -> Dictionary:
	var seen: Dictionary = state.seen.get(st.id, {})
	var have: Dictionary = state.binder.get(st.id, {})
	var r := {"found": 0, "total": st.cards.size(), "bf": 0, "bt": 0, "owned": 0}
	for c in st.cards:
		var b := in_base(st, c)
		var o: bool = JS.num(have.get(c.id)) > 0
		if b:
			r.bt += 1
			if o:
				r.bf += 1
		if o:
			r.owned += 1
		if JS.truthy(seen.get(c.id)):
			r.found += 1
	return r


static func star_text(r: Dictionary) -> String:
	if r.total and r.owned >= r.total:
		return "★"
	if r.bt and r.bf >= r.bt:
		return "☆"
	return ""


## Puts the star icon on each collection of a picker.
static func star_items(o: OptionButton) -> void:
	for i in o.item_count:
		var t := star_text(stars(App.state, App.sets[o.get_item_metadata(i)]))
		o.set_item_icon(i, Palette.star_icon(t == "★") if t != "" else Palette.blank(9, 9))


func _star(r: Dictionary) -> Control:
	var t := star_text(r)
	if t == "":
		return U.gap(0)
	var tr := TextureRect.new()
	tr.texture = Palette.star_icon(t == "★")
	tr.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	tr.tooltip_text = Strings.TIPS.masterSet if t == "★" else Strings.TIPS.baseSet
	return tr


func build() -> void:
	if search.get_parent():
		search.get_parent().remove_child(search)
	var q: String = App.ui.binderQuery
	if q != "":
		_build_search(q)
		return
	var st: Dictionary = App.sets[App.ui.binderSet]
	var prog := Game.collection_progress(App.state, st)
	var bonus := Game.milestone_bonus(App.state, st)
	var nxt = null
	for m in Game.MILESTONES:
		if prog.frac < m.at:
			nxt = m
			break
	var head := U.hbox([search], 4)
	if App.released().size() > 1:
		var o := U.option(App.set_items(), st.id, func(v):
			App.ui.binderSet = v
			App.ui.binderRarity = ""
			App.main.redraw(true))
		star_items(o)
		head.add_child(o)
	else:
		head.add_child(U.label(st.name, "Head"))
		head.add_child(_star(stars(App.state, st)))
	var sr := stars(App.state, st)
	head.add_child(U.grow())
	var txt := ""
	if bonus:
		txt = "+%d%% sale price" % int(round(bonus * 100))
	if nxt:
		txt += (" · " if txt != "" else "") + "next at %d%%" % int(round(nxt.at * 100))
	head.add_child(U.label(txt, "Muted", Strings.TIPS.milestone))
	add_child(head)
	var bar := U.bar("", 4)
	bar.value = prog.frac
	bar.tooltip_text = Strings.TIPS.binderBar
	bar.mouse_filter = Control.MOUSE_FILTER_PASS
	var found := live_text(U.label(""), func():
		var r := stars(App.state, st)
		var t := "Found %d / %d · in binder %d" % [r.found, r.total, r.owned]
		if r.bt and r.bt < r.total:
			t += " · base %d / %d" % [r.bf, r.bt]
		return t)
	add_child(U.tag(U.hbox([bar, found]), "binder-progress"))
	add_child(U.tag(_rarity_row(st), "binder-rarity"))
	var r: String = App.ui.binderRarity
	var grid := _grid(st, st.cards.filter(func(c): return r == "" or c.rarity == r))
	U.tag(grid, "binder-grid")
	add_child(grid)


func _rarity_row(st: Dictionary) -> HBoxContainer:
	var rars: Array = [["", "All"]]
	for k in st.rarities:
		rars.append([k, st.rarities[k].short, st.rarities[k].name])
	return U.hbox([U.label("Rarity", "Muted"), U.seg(rars, App.ui.binderRarity, func(v):
		App.ui.binderRarity = v
		App.main.redraw(true), Strings.TIPS.rarityFilter)], 3)


## Every collection with a card that matches; cards that do not are left out.
## Unseen cards never match by name, so search does not spoil them.
func _build_search(q: String) -> void:
	add_child(U.hbox([search, U.grow()], 4))
	var match := GameData.card_filter(q)
	var any := false
	for id in App.released():
		var st: Dictionary = App.sets[id]
		var seen: Dictionary = App.state.seen.get(id, {})
		var hits: Array = st.cards.filter(func(c): return seen.has(c.id) and match.call(c, st))
		if hits.is_empty():
			continue
		any = true
		var sr := stars(App.state, st)
		var more := hits.size() - MAX_PER_SET
		var bx := U.box([U.hbox([U.label(st.name, "Head"), _star(sr), U.label("%d found" % hits.size(), "Muted"), U.grow(),
			U.small("Open", func():
				App.ui.binderSet = id
				App.ui.binderQuery = ""
				search.text = ""
				App.main.redraw(true))], 4)])
		U.inner(bx).add_child(_grid(st, hits.slice(0, MAX_PER_SET)))
		if more > 0:
			U.inner(bx).add_child(U.label("+%d more" % more, "Muted"))
		add_child(bx)
	if not any:
		add_child(U.label("No cards", "Muted"))


func _grid(st: Dictionary, cards: Array) -> HFlowContainer:
	var binder: Dictionary = App.state.binder.get(st.id, {})
	var seen: Dictionary = App.state.seen.get(st.id, {})
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	for c in cards:
		var card: Dictionary = c
		var was_seen := seen.has(card.id)
		var n: int = int(binder.get(card.id, 0))
		var cv := CardView.new()
		cv.unseen = not was_seen
		cv.setup(st, card, "md")
		cv.count = n
		cv.dim = was_seen and n == 0
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_stylebox_override("normal", Palette.empty())
		b.add_theme_stylebox_override("hover", Palette.box(Color(0, 0, 0, 0), Palette.c.accent, 1, Vector4()))
		b.add_theme_stylebox_override("pressed", Palette.empty())
		b.custom_minimum_size = cv.custom_minimum_size
		b.disabled = not was_seen
		b.tooltip_text = "%s · %s" % [card.name, st.rarities[card.rarity].name] if was_seen else "???"
		b.add_child(cv)
		b.pressed.connect(func(): App.main.show_card(st, card))
		grid.add_child(b)
		if was_seen:
			live(func():
				var k: int = int(App.state.binder.get(st.id, {}).get(card.id, 0))
				if k != cv.count:
					cv.count = k
					cv.dim = k == 0
					cv.queue_redraw())
	return grid
