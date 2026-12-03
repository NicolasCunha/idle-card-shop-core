class_name StartMenu
extends Control
## Main menu (desktop 3.2.0, docs/sdd/start-menu.md): New game, Load game,
## Settings and Quit before the game, on a card over the dimmed shop floor.
## In the game, Esc opens it over the shop (with Resume) and closes it again.
## Pages: menu, new (shop name + Random), load (list + detail), settings
## (before a shop is open), collections, and small confirm cards.

var in_game := false # opened with Esc over a running shop
var _center: CenterContainer
var _page := "menu"
var _sel := "" # selected save in Load game
var _slots: Array = []
var _new_name := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.08, 0.06, 0.04, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_center)
	_new_name = Strings.random_shop_name()
	show_page("menu")


## Rebuilds the page shown (after a theme change).
func refresh() -> void:
	show_page(_page)


func show_page(page: String) -> void:
	_page = page
	for c in _center.get_children():
		_center.remove_child(c)
		c.queue_free()
	var card: Control
	match page:
		"new": card = _new_game()
		"none": card = _no_collections()
		"load": card = _load_game()
		"settings": card = _settings()
		"collections": card = _collections()
		_:
			_page = "menu"
			card = _menu()
	_center.add_child(card)


## Esc: a sub page goes back to the menu; the menu itself closes in the game.
func back() -> void:
	if _page == "collections":
		return # the picker may be downloading; it has its own buttons
	if _page != "menu":
		show_page("menu")
	elif in_game:
		App.main.close_menu()


# ---------- Menu ----------

func _menu() -> Control:
	var title := U.label(SaveData.DEFAULT_NAME, "Big")
	title.add_theme_color_override("font_color", Palette.c.accent)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var col := U.vbox([title, U.gap(6)], 3)
	var has_saves := SaveData.list_slots().size() > 0
	if in_game:
		col.add_child(_wide(U.btn("Resume", func(): App.main.close_menu(), "Primary")))
	var ng := U.btn("New game", func():
		_new_name = Strings.random_shop_name()
		show_page("new"), "" if in_game else "Primary")
	U.tag(ng, "menu-new")
	col.add_child(_wide(ng))
	var lg := U.btn("Load game", func(): show_page("load"))
	lg.disabled = not has_saves
	col.add_child(_wide(lg))
	col.add_child(_wide(U.btn("Settings", func():
		if in_game:
			App.main.close_menu()
			App.main.switch_tab("settings")
		else:
			show_page("settings"))))
	col.add_child(_wide(U.btn("Quit", func(): App.main.quit_game())))
	var card := U.box([col], "Modal")
	card.custom_minimum_size.x = 150
	return card


func _wide(b: Button) -> Button:
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 16
	return b


# ---------- New game ----------

## A name field with Random and a 0/40 counter. on_change gets the text.
static func name_field(text: String, on_change: Callable, width := 180) -> Array:
	var e := LineEdit.new()
	e.text = text
	e.max_length = SaveData.NAME_MAX
	e.placeholder_text = SaveData.DEFAULT_NAME
	e.context_menu_enabled = false
	e.custom_minimum_size.x = width
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.tooltip_text = Strings.TIPS.shopName
	var count := U.label("%d/%d" % [text.length(), SaveData.NAME_MAX], "Muted")
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	e.text_changed.connect(func(t):
		count.text = "%d/%d" % [t.length(), SaveData.NAME_MAX]
		on_change.call(t))
	var rnd := U.btn("Random", func():
		e.text = Strings.random_shop_name()
		e.caret_column = e.text.length()
		e.text_changed.emit(e.text), "", Strings.TIPS.randomName)
	return [e, rnd, count]


func _new_game() -> Control:
	var nf := name_field(_new_name, func(t): _new_name = t)
	var start := U.btn("Start", func():
		if App.main.placeholder:
			show_page("none")
		else:
			App.main.new_game(_new_name), "Primary")
	nf[0].text_submitted.connect(func(_t): start.pressed.emit())
	var col := U.vbox([U.label("New shop", "Head"), U.label("Name", "Muted"), U.hbox([nf[0], nf[1]]), nf[2],
		U.hbox([U.label("Collections", "Muted"), _games_line(App.order if not App.main.placeholder else []), U.grow(),
			U.btn("Change", func(): show_page("collections"))]),
		U.gap(2), U.hbox([U.btn("Back", func(): show_page("menu")), U.grow(), start])], 3)
	var card := U.box([col], "Modal")
	card.custom_minimum_size.x = 260
	nf[0].call_deferred("grab_focus")
	return card


## Game badges with how many collections of each (P 30 · M 1), or "none".
func _games_line(ids: Array) -> HBoxContainer:
	var h := U.hbox([], 2)
	var count := {}
	var games := []
	for id in ids:
		if not App.sets.has(id):
			continue
		var g := SetPicker.game_of(App.sets[id])
		if not count.has(g):
			games.append(g)
		count[g] = count.get(g, 0) + 1
	if games.is_empty():
		h.add_child(U.label("none", "Muted"))
	for g in games:
		var t := TextureRect.new()
		t.texture = Palette.game_icon(g)
		t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		t.tooltip_text = SetPicker.game_name(g)
		h.add_child(t)
		h.add_child(U.label(str(count[g])))
	return h


func _no_collections() -> Control:
	var title := U.label("No collections", "Head")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var a := U.label(Strings.PLACEHOLDER_ONLY)
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var b := U.label("not the real game", "Muted")
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var card := U.box([title, a, b, U.gap(3), U.hbox([U.grow(), U.btn("Start anyway", func(): App.main.new_game(_new_name)),
		U.btn("Pick collections", func(): show_page("collections"), "Primary"), U.grow()])], "Modal")
	card.custom_minimum_size.x = 240
	return card


func _collections() -> Control:
	var picker := CollectionPicker.new()
	picker.can_cancel = true
	picker.finished.connect(func(changed):
		if changed:
			App.main.restart_game()
		else:
			show_page("menu"))
	return U.box([picker], "Modal")


# ---------- Load game ----------

func _load_game() -> Control:
	_slots = SaveData.list_slots()
	if _slots.is_empty():
		_sel = ""
	elif not _slots.any(func(m): return m.id == _sel):
		_sel = SaveData.slot if in_game and _slots.any(func(m): return m.id == SaveData.slot) else _slots[0].id
	var list := U.vbox([], 1)
	for m in _slots:
		var id: String = m.id
		var row := U.pick(SaveData.shop_name(m.get("name")), "", id == _sel, func():
			_sel = id
			show_page("load"))
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.tooltip_text = "%s · %s" % [SaveData.shop_name(m.get("name")), m.get("day", "")]
		list.add_child(row)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(170, 200)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var detail := _detail()
	detail.custom_minimum_size = Vector2(250, 200)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var foot := U.hbox([U.btn("Back", func(): show_page("menu")), U.grow(),
		U.btn("Import", func(): App.main.import_save(), "", Strings.TIPS.import),
		U.btn("Open save folder", func():
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SaveData.saves_dir()))
			OS.shell_open(ProjectSettings.globalize_path(SaveData.saves_dir())), "", Strings.TIPS.saveFolder)])
	var card := U.box([U.label("Load game", "Head"), U.hbox([sc, detail], 6), foot], "Modal")
	return card


func _detail() -> Control:
	var m := {}
	for s in _slots:
		if s.id == _sel:
			m = s
	if m.is_empty():
		return U.box([U.label("no saves", "Muted")], "Inset")
	var id: String = m.id
	var playing: bool = in_game and id == SaveData.slot
	var ago := Fmt.duration(Time.get_unix_time_from_system() - JS.num(m.get("savedAt")))
	var stats := U.hbox([], 3)
	for kv in [["Cash", Fmt.money(JS.num(m.get("money")))], ["Cards", Fmt.num(JS.num(m.get("cards")))],
			["Staff", str(int(JS.num(m.get("staff"))))], ["Fame", str(int(JS.num(m.get("fame"))))]]:
		var k := U.label(kv[0], "Muted")
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var v := U.label(kv[1], "Strong")
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var b := U.box([k, v], "Inset")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stats.add_child(b)
	var sets: Array = m.get("sets", []) if m.get("sets") is Array else []
	var load := U.btn("Resume" if playing else "Load", func():
		if playing:
			App.main.close_menu()
		else:
			App.main.load_shop(id), "Primary")
	load.custom_minimum_size.x = 60
	var del := U.btn("Delete", func(): _confirm_delete(m), "Danger")
	del.disabled = playing
	if playing:
		del.tooltip_text = "playing"
	var name := U.label(SaveData.shop_name(m.get("name")), "Big")
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.clip_text = true
	name.custom_minimum_size.x = 200
	var body := U.vbox([name, U.label("%s · %s" % [m.get("day", ""), "playing" if playing else "saved %s ago" % ago], "Muted"), U.gap(2), stats,
		U.hbox([U.label("Collections", "Muted"), _games_line(sets)]), _vgrow(),
		U.hbox([load, U.btn("Rename", func(): _rename(m)), U.btn("Export", func(): App.main.export_slot(id)), U.grow(), del])], 3)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return U.box([body], "Inset")


func _vgrow() -> Control:
	var c := Control.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


func _small_card(children: Array, w := 220) -> void:
	for c in _center.get_children():
		_center.remove_child(c)
		c.queue_free()
	var card := U.box(children, "Modal")
	card.custom_minimum_size.x = w
	_center.add_child(card)


## A note with OK (export done, import failed...), back to the page it came from.
func notice(text: String) -> void:
	var back_to := _page if _page in ["load", "menu", "new", "settings"] else "menu"
	var l := U.wrap(text, "", 200)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_small_card([l, U.hbox([U.grow(), U.btn("OK", func(): show_page(back_to), "Primary"), U.grow()])])
	_page = "confirm"


func _confirm_delete(m: Dictionary) -> void:
	var title := U.label("Delete %s?" % SaveData.shop_name(m.get("name")), "Head")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var sub := U.label("cannot be undone", "Muted")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var id: String = m.id
	_small_card([title, sub, U.gap(2), U.hbox([U.grow(), U.btn("Cancel", func(): show_page("load")), U.btn("Delete", func():
		SaveData.delete_slot(id)
		_sel = ""
		if App.prefs.get("lastSlot") == id:
			App.prefs.lastSlot = ""
			App.main.prefs_changed()
		show_page("load" if SaveData.list_slots().size() else "menu"), "Danger"), U.grow()])], 240)
	_page = "confirm"


func _rename(m: Dictionary) -> void:
	var id: String = m.id
	var val := [str(m.get("name", ""))]
	var nf := name_field(val[0], func(t): val[0] = t)
	var save := func():
		if in_game and id == SaveData.slot:
			App.main.rename_shop(val[0])
		else:
			SaveData.rename_slot(id, val[0])
		show_page("load")
	nf[0].text_submitted.connect(func(_t): save.call())
	_small_card([U.label("Rename", "Head"), U.hbox([nf[0], nf[1]]), nf[2],
		U.hbox([U.btn("Cancel", func(): show_page("load")), U.grow(), U.btn("Save", save, "Primary")])], 260)
	_page = "confirm"
	nf[0].call_deferred("grab_focus")


# ---------- Settings (before a shop is open) ----------

func _settings() -> Control:
	var p := App.prefs
	var display := U.box([U.label("Display", "Head"),
		U.hbox([U.fixed(U.label("Theme"), 44), U.option(Strings.THEMES, p.theme, func(v):
			App.prefs.theme = v
			App.main.prefs_changed()
			App.main.apply_theme())]),
		U.hbox([U.fixed(U.label("Window"), 44), U.option([["windowed", "Windowed"], ["borderless", "Borderless"], ["fullscreen", "Fullscreen"]], p.windowMode, func(v):
			App.prefs.windowMode = v
			App.main.prefs_changed()
			App.main.apply_window()
			refresh())]),
		U.hbox([U.fixed(U.label("Size"), 44), _size_option()]),
		U.flow([_toggle("Reduce motion", "reduceMotion"), _toggle("Skip opening", "skipOpening", Strings.TIPS.skipOpening)])])
	var sound := U.box([U.label("Sound", "Head"), _vol("master", "Master"), _vol("music", "Music"), _vol("effects", "Effects")])
	var cols := U.vbox([], 2)
	var installed := App.order if not App.main.placeholder else []
	var coll := U.box([U.label("Collections", "Head"), U.hbox([_games_line(installed), U.grow(),
		U.btn("Manage", func(): show_page("collections"), "Primary", Strings.TIPS.collections)])])
	cols.add_child(display)
	cols.add_child(sound)
	cols.add_child(coll)
	var card := U.box([U.label("Settings", "Head"), cols, U.hbox([U.btn("Back", func(): show_page("menu")), U.grow()])], "Modal")
	card.custom_minimum_size.x = 260
	return card


func _size_option() -> OptionButton:
	var sizes: Array = SaveData.RESOLUTIONS.map(func(r): return [r, r.replace("x", "×")])
	var o := U.option(sizes, App.prefs.resolution, func(v):
		App.prefs.resolution = v
		App.prefs.maximized = false
		App.main.prefs_changed()
		App.main.apply_window())
	o.disabled = App.prefs.windowMode != "windowed"
	return o


func _toggle(text: String, key: String, tip := "") -> Button:
	var on: bool = App.prefs.get(key, false)
	var b := U.btn(("✓ " if on else "· ") + text, func():
		App.prefs[key] = not on
		App.main.prefs_changed()
		refresh(), "Primary" if on else "", tip)
	return b


func _vol(key: String, label: String) -> HBoxContainer:
	var val := U.label(str(App.prefs[key]))
	U.fixed(val, 18)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var step := func(d: int):
		App.prefs[key] = clampi(int(App.prefs[key]) + d, 0, 100)
		val.text = str(App.prefs[key])
		App.main.prefs_changed()
	return U.hbox([U.fixed(U.label(label), 44), U.small("−", func(): step.call(-10)), val, U.small("+", func(): step.call(10))])
