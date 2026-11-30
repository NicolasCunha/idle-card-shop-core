class_name SetPicker
## Collection picker grouped by game (desktop 3.1.0, docs/sdd/set-picker.md).
## With sets of more than one game installed, the list opens on the games
## (badge, name, set count) and each game opens its sets in a side list.
## With one game it is a flat list, as before. Items that are not sets
## ("Any", routine pickers) stay at the top of the first list.
## Long lists scroll: at most MAX_ROWS rows, fewer when the window has less
## room below the button, never fewer than MIN_ROWS.

const MAX_ROWS := 20
const MIN_ROWS := 8
const ROW_H := 11 # font 9 + PopupMenu v_separation 2
const SCROLL_W := 8 # scrollbar width, kept clear at the end of each row
const MARGIN := 4 # room kept above and under the list, in canvas pixels


## Game id of a collection; collections without one are Pokémon (3.0 files).
static func game_of(st: Dictionary) -> String:
	var g := str(st.get("game", ""))
	return g if g != "" else "pokemon"


static func game_name(g: String) -> String:
	return Strings.GAME_NAMES.get(g, g.capitalize())


## Games of the given set ids, in the order they first appear.
static func games(ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		if App.sets.has(id):
			var g := game_of(App.sets[id])
			if not g in out:
				out.append(g)
	return out


## Rows a list may show before it scrolls (rule 4: the smaller of MAX_ROWS
## and the rows that fit in the window's height, at least MIN_ROWS). Lists
## open beside or under the button and Godot moves them up to stay on screen,
## so the whole visible height counts.
static func rows_for(visible_h: float) -> int:
	var fit := int(floor((visible_h - 2 * MARGIN - 4) / ROW_H))
	return clampi(mini(MAX_ROWS, fit), MIN_ROWS, MAX_ROWS)


## items: [[value, text], ...] or [[value, text, tooltip], ...], like
## U.option. icon_of(value) -> Texture2D or null puts an icon on set rows
## (Binder stars).
const MIN_TEXT_CAP := 120.0


static func make(items: Array, selected, cb: Callable, tip := "", icon_of := Callable()) -> MenuButton:
	var b := MenuButton.new()
	b.theme_type_variation = "Picker"
	b.flat = false
	b.focus_mode = Control.FOCUS_NONE
	b.switch_on_hover = false
	b.tooltip_text = tip
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var arrow := TextureRect.new()
	arrow.texture = Palette.icon("arrow_down")
	arrow.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrow.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	arrow.offset_left = -10
	arrow.offset_right = -3
	b.add_child(arrow)

	var set_ids: Array = items.filter(func(it): return App.sets.has(it[0])).map(func(it): return it[0])
	var gs := games(set_ids)
	var grouped := gs.size() > 1
	var root := b.get_popup()
	var lists: Array = [root]
	var pick := func(it: Array):
		b.text = str(it[1])
		b.icon = Palette.game_icon(game_of(App.sets[it[0]])) if grouped and App.sets.has(it[0]) else null
		b.tooltip_text = str(it[2]) if it.size() > 2 and str(it[2]) != "" else tip
		# 3.2.5: the trimmed text lets the button shrink to its arrow where
		# nothing stretches it (routine steps), so keep room for the name.
		var w := Palette.pixel_font().get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		b.custom_minimum_size.x = minf(MIN_TEXT_CAP, w + 22.0 + (12.0 if b.icon else 0.0))

	var add := func(pm: PopupMenu, it: Array):
		var i := pm.item_count
		pm.add_radio_check_item(str(it[1]))
		pm.set_item_metadata(i, it)
		if it.size() > 2:
			pm.set_item_tooltip(i, str(it[2]))
		if icon_of.is_valid() and App.sets.has(it[0]):
			var t = icon_of.call(it[0])
			if t:
				pm.set_item_icon(i, t)
		if str(it[0]) == str(selected):
			pm.set_item_checked(i, true)
			pick.call(it)

	for it in items:
		if not grouped or not App.sets.has(it[0]):
			add.call(root, it)
	if grouped:
		for g in gs:
			var sub := PopupMenu.new()
			var n := 0
			for it in items:
				if App.sets.has(it[0]) and game_of(App.sets[it[0]]) == g:
					add.call(sub, it)
					n += 1
			root.add_submenu_node_item("%s  %d" % [game_name(g), n], sub)
			var gi := root.item_count - 1
			root.set_item_icon(gi, Palette.game_icon(g))
			lists.append(sub)
	if b.text == "" and items.size():
		pick.call(items[0])

	for pm in lists:
		var list: PopupMenu = pm
		list.index_pressed.connect(func(i):
			var it = list.get_item_metadata(i)
			if not it is Array:
				return
			pick.call(it)
			if U.on_click.is_valid():
				U.on_click.call()
			var t0 := PerfLog.now()
			cb.call(it[0])
			PerfLog.done("select", str(it[1]), t0))
		# Lists are sized before they emit about_to_popup, so every list gets
		# its cap when the button opens; the scroll to the ticked row waits.
		list.about_to_popup.connect(func(): _scroll_to_ticked(list))
	b.about_to_popup.connect(func():
		for pm in lists:
			_fit(pm, b)
		PerfLog.line("open", 0.0, "set picker %d items" % items.size()))
	return b


## Caps the list's height; it scrolls past that.
static func _fit(pm: PopupMenu, b: Control) -> void:
	if App.main:
		pm.theme = App.main.theme # side lists do not inherit the game theme
	var rows := rows_for(b.get_viewport().get_visible_rect().size.y)
	# both axes must be set: a 0 width turns the cap off
	pm.max_size = Vector2i(4096, rows * ROW_H + 4)
	# room for the scrollbar, which would cover the end of long names
	pm.add_theme_constant_override("item_end_padding", 4 + (SCROLL_W if pm.item_count > rows else 0))


static func _scroll_to_ticked(pm: PopupMenu) -> void:
	for i in pm.item_count:
		if pm.is_item_checked(i):
			pm.scroll_to_item.call_deferred(i)
			break
