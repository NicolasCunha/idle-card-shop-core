class_name U
## Small helpers to build controls in code, so each tab reads like the web
## markup it replaces.

static var on_click: Callable = Callable() # click sound, set by main
static var tags := {} # tutorial target name -> Control


static func label(text: String, variation := "", tip := "") -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	if tip != "":
		l.tooltip_text = tip
		l.mouse_filter = Control.MOUSE_FILTER_PASS
	return l


static func wrap(text: String, variation := "", width := 0) -> Label:
	var l := label(text, variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if width:
		l.custom_minimum_size.x = width
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func btn(text: String, cb: Callable, variation := "", tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	if variation != "":
		b.theme_type_variation = variation
	if tip != "":
		b.tooltip_text = tip
	b.pressed.connect(func():
		var t0 := PerfLog.now()
		if on_click.is_valid():
			on_click.call()
		cb.call()
		PerfLog.done("click", b.text if is_instance_valid(b) else text, t0))
	return b


static func small(text: String, cb: Callable, tip := "") -> Button:
	return btn(text, cb, "Small", tip)


static func hbox(children: Array = [], sep := -1) -> HBoxContainer:
	var h := HBoxContainer.new()
	if sep >= 0:
		h.add_theme_constant_override("separation", sep)
	for c in children:
		if c:
			h.add_child(c)
	return h


static func vbox(children: Array = [], sep := -1) -> VBoxContainer:
	var v := VBoxContainer.new()
	if sep >= 0:
		v.add_theme_constant_override("separation", sep)
	for c in children:
		if c:
			v.add_child(c)
	return v


static func flow(children: Array = []) -> HFlowContainer:
	var f := HFlowContainer.new()
	for c in children:
		if c:
			f.add_child(c)
	return f


static func grid(cols: int, children: Array = [], hsep := -1) -> GridContainer:
	var g := GridContainer.new()
	g.columns = cols
	if hsep >= 0:
		g.add_theme_constant_override("h_separation", hsep)
	for c in children:
		if c:
			g.add_child(c)
	return g


static func box(children: Array = [], variation := "") -> PanelContainer:
	var p := PanelContainer.new()
	if variation != "":
		p.theme_type_variation = variation
	var v := vbox(children)
	p.add_child(v)
	return p


## The VBox inside a box() or fold() for adding more rows.
static func inner(p: PanelContainer) -> VBoxContainer:
	return p.get_meta("body") if p.has_meta("body") else p.get_child(0)


## A box whose title opens and folds it, for long lists (Market, Storage,
## Properties). `key` names it in prefs.folds, a device preference, so it stays
## folded across rebuilds and sessions. `extra` goes on the title row.
## `folded` is how it starts before the player has touched it.
static func fold(key: String, title: String, extra: Array = [], tip := "", folded := false) -> PanelContainer:
	var p := PanelContainer.new()
	var outer := vbox()
	p.add_child(outer)
	var body := vbox()
	var folds: Dictionary = App.prefs.get("folds", {})
	body.visible = not bool(folds.get(key, folded))
	var arrow := func(open: bool) -> String: return ("▼ " if open else "▶ ") + title
	var head := Button.new()
	head.theme_type_variation = "Link"
	head.focus_mode = Control.FOCUS_NONE
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.text = arrow.call(body.visible)
	if tip != "":
		head.tooltip_text = tip
	head.pressed.connect(func():
		if on_click.is_valid():
			on_click.call()
		body.visible = not body.visible
		head.text = arrow.call(body.visible)
		if not App.prefs.get("folds") is Dictionary:
			App.prefs.folds = {}
		App.prefs.folds[key] = not body.visible
		SaveData.save_prefs(App.prefs)
		PerfLog.line("click", 0.0, "fold " + key))
	outer.add_child(hbox([head] + extra))
	outer.add_child(body)
	p.set_meta("body", body)
	return p


static func grow() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func gap(h := 2) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(h, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func fixed(c: Control, w: int) -> Control:
	c.custom_minimum_size.x = w
	return c


static func right(l: Label) -> Label:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


static func expand(c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


## Key / value line.
static func kv(key: String, value: Label, tip := "") -> HBoxContainer:
	var h := hbox([label(key, "Muted", tip), grow(), value])
	return h


static func option(items: Array, selected, cb: Callable, tip := "") -> OptionButton:
	# items: [[value, text], ...] or [[value, text, tooltip], ...]; an item's
	# tooltip shows in the list and on the button while it is selected.
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.fit_to_longest_item = true
	var sel := 0
	for i in items.size():
		o.add_item(str(items[i][1]), i)
		o.set_item_metadata(i, items[i][0])
		if items[i].size() > 2:
			o.get_popup().set_item_tooltip(i, str(items[i][2]))
		if str(items[i][0]) == str(selected):
			sel = i
	o.select(sel)
	var tip_of := func(i: int) -> String:
		var t: String = items[i][2] if i >= 0 and i < items.size() and items[i].size() > 2 else ""
		return t if t != "" else tip
	o.tooltip_text = tip_of.call(sel)
	o.item_selected.connect(func(i):
		o.tooltip_text = tip_of.call(i)
		var t0 := PerfLog.now()
		var what := o.get_item_text(i)
		if on_click.is_valid():
			on_click.call()
		cb.call(o.get_item_metadata(i))
		PerfLog.done("select", what, t0))
	o.pressed.connect(func(): PerfLog.line("open", 0.0, "dropdown %d items" % o.item_count))
	return o


static func edit(text: String, cb: Callable, width := 40, placeholder := "") -> LineEdit:
	var e := LineEdit.new()
	e.keep_editing_on_text_submit = true # 2.8.0: Enter keeps typing
	e.text = text
	e.custom_minimum_size.x = width
	e.placeholder_text = placeholder
	e.context_menu_enabled = false
	e.text_submitted.connect(func(t):
		cb.call(t)
		e.release_focus())
	e.focus_exited.connect(func(): cb.call(e.text))
	return e


static func bar(variation := "", h := 3, w := 0) -> ProgressBar:
	var p := SmoothBar.new()
	p.show_percentage = false
	p.min_value = 0
	p.max_value = 1
	p.step = 0
	p.custom_minimum_size = Vector2(w, h)
	if variation != "":
		p.theme_type_variation = variation
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if w == 0:
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p


static func sep() -> HSeparator:
	return HSeparator.new()


static func tag(node: Control, name: String) -> Control:
	tags[name] = node
	return node


## Rarity letter on its colour, so rarity never shows by colour alone.
static func rarity_tag(cset: Dictionary, card: Dictionary) -> PanelContainer:
	var r: Dictionary = cset.rarities[card.rarity]
	var p := PanelContainer.new()
	# The font is 9 px tall with a 7 px cap and 2 px of descent, and each glyph
	# carries 1 px of spacing on its right: these pads centre the letter.
	p.add_theme_stylebox_override("panel", Palette.box(Color(r.color), Color(r.color), 0, Vector4(3, 2, 2, 0)))
	var l := Label.new()
	l.text = r.short
	l.add_theme_color_override("font_color", Color(0.16, 0.12, 0.1))
	p.add_child(l)
	p.tooltip_text = r.name
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


static func feeling_tag(f: String, tip := "") -> Label:
	var l := label("%s %s" % [Strings.FEEL_ICON[f], Strings.FEELING_TEXT[f]], "", tip)
	var col: Color = {"cheap": Palette.c.up, "fair": Palette.c.text, "pricey": Palette.c.accent, "steep": Palette.c.down}[f]
	l.add_theme_color_override("font_color", col)
	return l


static func signed(x: float, text: String) -> Label:
	return label(text, "Up" if x >= 0 else "Down")


## Segmented choice (2.6.0): small buttons, the selected one lit. items:
## [[value, text], ...]; cb gets the value.
static func seg(items: Array, selected, cb: Callable, tip := "") -> HBoxContainer:
	var h := hbox([], 1)
	for it in items:
		var v = it[0]
		var b := small(str(it[1]), func(): cb.call(v), tip if it.size() < 3 else str(it[2]))
		b.toggle_mode = false
		if str(v) == str(selected):
			b.theme_type_variation = "SmallOn"
		h.add_child(b)
	return h


## One row of a list + detail picker: text on the left, a muted count on the
## right, lit when selected.
## 3.1.0: true when released collections come from more than one game; only
## then do collection names carry a game badge.
static func many_games() -> bool:
	return SetPicker.games(App.released()).size() > 1


## The game badge of a collection (P, M...), or an empty spacer with one game.
static func game_badge(st: Dictionary) -> Control:
	if not many_games():
		return gap(0)
	var t := TextureRect.new()
	t.texture = Palette.game_icon(SetPicker.game_of(st))
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.tooltip_text = SetPicker.game_name(SetPicker.game_of(st))
	return t


## Collection name with its game badge in front (Showcase, Storage, Phone).
static func set_line(st: Dictionary, rest: String, style := "Muted") -> HBoxContainer:
	return hbox([game_badge(st), label(st.name + rest, style)], 2)


## A list button for a collection, with the game badge as its icon.
static func set_badge(b: Button, st: Dictionary) -> Button:
	if many_games():
		b.icon = Palette.game_icon(SetPicker.game_of(st))
		for k in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color"]:
			b.add_theme_color_override(k, Color.WHITE)
	return b


static func pick(text: String, count: String, on: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = "PickOn" if on else "Pick"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.text = text
	if count != "":
		var c := label(count, "Muted")
		c.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		c.offset_left = -40
		c.offset_right = -3
		c.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		# 3.2.2: a count wider than 37 px ("10.8 MB") grows to the left, inside
		# the row, instead of past its right edge.
		c.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(c)
	b.pressed.connect(func():
		if on_click.is_valid():
			on_click.call()
		cb.call())
	return b
