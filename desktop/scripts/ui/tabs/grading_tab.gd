extends TabPanel
## Grading > Send (desktop 3.3.0, docs/sdd/grading.md): binder cards on the
## left, the box being packed and its service on the right, the boxes out and
## back below. A box that is back opens with the grades (Open), once.

var search: LineEdit
var _timer: SceneTreeTimer
const MAX_ROWS := 30
const MINS := [[0, "All"], [1, "$1+"], [8, "$8+"], [20, "$20+"]]


func _init() -> void:
	super()
	refresh_ms = 500
	# 3.3.2: idle rebuilds at most every 3 s (clicks and the search are at once).
	min_render_ms = 3000
	search = LineEdit.new()
	search.keep_editing_on_text_submit = true
	search.placeholder_text = Strings.SEARCH_ALL
	search.tooltip_text = Strings.TIPS.binderSearch
	search.custom_minimum_size.x = 150
	search.clear_button_enabled = true
	search.context_menu_enabled = false
	search.text_changed.connect(func(_t):
		var t := get_tree().create_timer(0.2)
		_timer = t
		t.timeout.connect(func():
			if _timer != t:
				return
			App.ui.gradeQuery = search.text
			App.main.redraw(true)))
	keep.append(search)


static func _ui() -> Dictionary:
	return App.ui


func sig() -> String:
	var s := App.state
	var u := _ui()
	return "%s|%s.%s|%s|%s|%s|%s|%s|%s|%d" % [s.day, s.get("_ownVer", 0), _slow_bv(), s.get("_regVer", 0), s.get("_gradeVer", 0),
		u.gradeQuery, u.gradeMin, u.gradeSvc, ",".join(u.gradeBox.map(func(x): return x[0] + ":" + x[1])), App.lock_sig()]


func _in_box(sid: String, cid: String) -> int:
	var n := 0
	for x in App.ui.gradeBox:
		if x[0] == sid and x[1] == cid:
			n += 1
	return n


var _memo_key := ""
var _memo: Array = []


## Owned cards that match the search and the least value, priciest first.
## Kept until ownership, the day, the search or the filter changes
## (adding to the box or staff restocking does not walk every card again).
func _cards() -> Array:
	var u := _ui()
	var s := App.state
	var key := "%s|%s.%s|%s|%s|%s" % [s.day, s.get("_ownVer", 0), _slow_bv(), u.gradeQuery, u.gradeMin, App.lock_sig()]
	if key == _memo_key:
		return _memo
	_memo_key = key
	_memo = _walk(u)
	return _memo


func _walk(u: Dictionary) -> Array:
	var match := GameData.card_filter(u.gradeQuery)
	var minv := float(u.gradeMin)
	var out := []
	for id in App.released():
		var st: Dictionary = App.sets[id]
		var b: Dictionary = App.state.binder.get(id, {})
		for cid in b:
			var card = st.by_id.get(cid)
			if card == null or b[cid] < 1:
				continue
			var mv := Game.market_value(App.state, st, card)
			if mv < minv or not match.call(card, st):
				continue
			out.append({"set": st, "card": card, "n": int(b[cid]), "mv": mv})
	out.sort_custom(func(a, b): return a.mv > b.mv)
	return out


static func name_label(text: String, style := "") -> Label:
	var l := U.label(text, style)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 40
	return l


## Card name over its collection and number, cut with "…" when too long.
static func card_cell(st: Dictionary, card: Dictionary, extra := "") -> VBoxContainer:
	var v := U.vbox([name_label(card.name + extra), name_label("%s %s" % [st.name, card.get("number", "")], "Muted")], 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return v


## The binder version, but only every 10 s: new cards join the list without
## a rebuild each time staff restock.
func _slow_bv() -> int:
	var bv: int = App.state.get("_binderVer", 0)
	return bv if Time.get_ticks_msec() - _left_ms >= 10000 else _left_bv


var _left_bv := -1
var _left_ms := -100000
var _left: Control = null
var _left_key := ""
var _adds: Array = [] # [button, set id, card id, copies] of the reused list


## 3.3.2: rebuilt in place. The card list stays in the tree while only the
## box, the service or the boxes change, so Add, x and Send box don't hitch
## (putting a few hundred controls back in the tree took ~30 ms).
func rebuild() -> void:
	S = App.state
	_live.clear()
	var vp := get_viewport()
	var focus: Control = vp.gui_get_focus_owner() if vp else null
	var caret: int = focus.caret_column if focus == search else -1
	build()
	refresh()
	if caret >= 0 and search.is_inside_tree() and not search.has_focus():
		search.grab_focus()
		search.caret_column = mini(caret, search.text.length())


var _cols: HBoxContainer = null
var _right: Control = null
var _boxes_box: Control = null


func build() -> void:
	var u := _ui()
	if _cols == null:
		_cols = U.hbox([], 4)
		add_child(_cols)

	# Left: binder cards to pick from, rebuilt only when the list changes.
	var key := "%s|%s.%s|%s|%s|%s|%s" % [App.state.day, App.state.get("_ownVer", 0), _slow_bv(), App.state.get("_regVer", 0),
		u.gradeQuery, u.gradeMin, App.lock_sig()]
	if _left == null or key != _left_key:
		if _left:
			if search.get_parent():
				search.get_parent().remove_child(search)
			_cols.remove_child(_left)
			_left.queue_free()
		_left = _build_left(u)
		_left_key = key
		_left_bv = App.state.get("_binderVer", 0)
		_left_ms = Time.get_ticks_msec()
		_cols.add_child(U.tag(_left, "grade-cards"))
		_cols.move_child(_left, 0)
	# Copies change all the time (staff restock): counts and Add update in place.
	for a in _adds:
		var b: Button = a[0]
		var l: Label = a[3]
		var st: Dictionary = a[1]
		var card: Dictionary = a[2]
		live_dis(b, func(): return App.ui.gradeBox.size() >= Grading.BOX_MAX or _in_box(st.id, card.id) >= Game.copies(App.state, st, card))
		live_text(l, func(): return "x%d" % int(Game.copies(App.state, st, card)))

	# Right: the box and its service.
	if _right:
		_cols.remove_child(_right)
		_right.queue_free()
	var right := U.box([U.hbox([U.label("Box", "Head"), U.grow(), U.label("%d / %d" % [u.gradeBox.size(), Grading.BOX_MAX], "Muted")])])
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right = right
	_cols.add_child(U.tag(right, "grade-box"))
	var rv := U.inner(right)
	var i := 0
	for x in u.gradeBox:
		var idx := i
		i += 1
		var st = App.sets.get(x[0])
		var card = st.by_id.get(x[1]) if st != null else null
		if card == null:
			continue
		rv.add_child(U.hbox([U.rarity_tag(st, card), name_label(card.name), U.label(Fmt.money(Game.market_value(App.state, st, card)), "Muted"),
			U.small("x", func():
				App.ui.gradeBox.remove_at(idx)
				App.main.redraw(true), Strings.TIPS.stepRemove)], 3))
	if u.gradeBox.is_empty():
		rv.add_child(U.label("empty", "Muted"))
	rv.add_child(U.sep())
	var svcs: Array = Grading.SERVICE_KEYS.map(func(k): return [k, Strings.SERVICE_NAMES[k]])
	rv.add_child(U.tag(U.seg(svcs, u.gradeSvc, func(v):
		App.ui.gradeSvc = v
		App.main.redraw(true), Strings.TIPS.service), "grade-service"))
	var svc: String = u.gradeSvc
	var n: int = u.gradeBox.size()
	rv.add_child(U.kv("Fee", U.label("%s per card" % Fmt.money(Grading.fee(svc))), Strings.TIPS.service))
	rv.add_child(U.kv("Away", U.label("%d market days" % Grading.days(svc)), Strings.TIPS.service))
	rv.add_child(U.kv("Total", U.label(Fmt.money(Grading.fee(svc) * n))))
	rv.add_child(U.kv("Out", live_text(U.label(""), func(): return "%d / %d" % [Grading.out_count(App.state), Grading.slots(App.state)]), Strings.TIPS.gradeOut))
	var send := U.btn("Send box", func():
		var items := []
		for x in App.ui.gradeBox:
			if App.sets.has(x[0]) and App.sets[x[0]].by_id.has(x[1]):
				items.append([App.sets[x[0]], App.sets[x[0]].by_id[x[1]]])
		var k := Grading.send(App.state, items, App.ui.gradeSvc)
		if k > 0:
			App.ui.gradeBox = App.ui.gradeBox.slice(k)
			App.main.sfx("coin")
		elif Grading.slots_free(App.state) <= 0:
			App.main.toast("Grading full")
		elif App.state.money < Grading.fee(App.ui.gradeSvc):
			App.main.toast("Need %s" % Fmt.money(Grading.fee(App.ui.gradeSvc)))
		else:
			App.ui.gradeBox = App.ui.gradeBox.filter(func(x): return App.sets.has(x[0]) and App.sets[x[0]].by_id.has(x[1]) \
				and Game.copies(App.state, App.sets[x[0]], App.sets[x[0]].by_id[x[1]]) >= 1)
			App.main.toast("Cards no longer in binder")
		App.main.redraw(true), "Primary", Strings.TIPS.sendBox)
	live_dis(send, func(): return App.ui.gradeBox.is_empty() or Grading.slots_free(App.state) <= 0 \
		or App.state.money < Grading.fee(App.ui.gradeSvc))
	# Why Send box is off, next to it (3.3.2).
	var why := live_text(U.label("", "Muted"), func():
		if App.ui.gradeBox.is_empty():
			return ""
		if Grading.slots_free(App.state) <= 0:
			return "grading full"
		if App.state.money < Grading.fee(App.ui.gradeSvc):
			return "need %s" % Fmt.money(Grading.fee(App.ui.gradeSvc))
		return "")
	rv.add_child(U.hbox([U.grow(), why, U.tag(send, "grade-send")], 4))

	if _boxes_box:
		remove_child(_boxes_box)
		_boxes_box.queue_free()
	_boxes_box = _boxes()
	add_child(U.tag(_boxes_box, "grade-boxes"))


func _build_left(u: Dictionary) -> PanelContainer:
	if search.get_parent():
		search.get_parent().remove_child(search)
	_adds = []
	var left := U.box([U.hbox([search, U.seg(MINS, u.gradeMin, func(v):
		App.ui.gradeMin = v
		App.main.redraw(true), Strings.TIPS.gradeMin)], 4)])
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.3
	var lv := U.inner(left)
	var cards := _cards()
	if cards.is_empty():
		lv.add_child(U.label("No cards", "Muted"))
	for row in cards.slice(0, MAX_ROWS):
		var st: Dictionary = row.set
		var card: Dictionary = row.card
		var reg := Grading.reg_grade(App.state, st.id, card.id)
		var add := U.small("Add", func():
			if App.ui.gradeBox.size() < Grading.BOX_MAX and _in_box(st.id, card.id) < Game.copies(App.state, st, card):
				App.ui.gradeBox.append([st.id, card.id])
				App.main.redraw(true), Strings.TIPS.gradeAdd)
		var n_l := U.label("x%d" % row.n, "Muted")
		_adds.append([add, st, card, n_l])
		lv.add_child(U.hbox([U.rarity_tag(st, card), card_cell(st, card),
			U.fixed(U.right(U.label(Fmt.money(row.mv))), 46),
			U.fixed(U.right(n_l), 26),
			U.fixed(U.right(U.label("R%d" % reg if reg else "R-", "Muted", "Registry grade")), 24), add], 3))
	if cards.size() > MAX_ROWS:
		lv.add_child(U.label("+%d more" % (cards.size() - MAX_ROWS), "Muted"))
	return left


func _boxes() -> PanelContainer:
	var bx := U.box([U.label("Boxes", "Head")])
	var v := U.inner(bx)
	var boxes: Array = App.state.grading.boxes.duplicate()
	# back and unseen first, then out (soonest first), then seen
	boxes.sort_custom(func(a, b):
		var ka: int = 0 if a.back and not a.seen else (1 if not a.back else 2)
		var kb: int = 0 if b.back and not b.seen else (1 if not b.back else 2)
		if ka != kb:
			return ka < kb
		return a.due < b.due if ka == 1 else a.id > b.id)
	if boxes.is_empty():
		v.add_child(U.label("none", "Muted"))
	var g := U.grid(5, [], 6)
	v.add_child(g)
	for b in boxes.slice(0, 12):
		var box: Dictionary = b
		g.add_child(U.label("#%d" % box.id))
		g.add_child(U.label(Strings.SERVICE_NAMES[box.svc], "Muted"))
		g.add_child(U.label("%d cards" % box.items.size(), "Muted"))
		if box.back:
			var best := 0
			for it in box.items:
				best = maxi(best, int(it[2]))
			g.add_child(U.expand(U.label("back · best %d" % best if box.seen else "back", "Up")))
			g.add_child(U.small("View" if box.seen else "Open", func(): App.main.show_grades(box), Strings.TIPS.openBack))
		else:
			var bar := U.bar("", 4, 80)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			live_bar(bar, func(): return _progress(box))
			g.add_child(bar)
			g.add_child(U.label("day %s" % Market.day_label(int(box.due), App.state.firstDay).trim_prefix("Day "), "Muted"))
	return bx


static func _progress(box: Dictionary) -> float:
	var s := App.state
	var span := maxf(1.0, float(box.due) - float(box.sent))
	var now := Game.game_now(s, Game.now_ms())
	var in_day := 1.0 - Market.ms_until_next_day(now) / float(Market.DAY_MS)
	return clampf((float(s.day) - float(box.sent) + in_day) / span, 0.0, 1.0)
