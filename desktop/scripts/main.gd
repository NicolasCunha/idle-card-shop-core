extends Control
## Root of the desktop game (port of js/main.js and the shell of js/ui.js):
## loading screen, save and autosave, the 4 Hz live tick, offline catch-up on
## a worker thread, the header, tabs, tutorial tip, overlays and actions.

const BASE := Vector2i(640, 360)
const TICK_S := 0.25
const AUTOSAVE_S := 10.0
const LIVE_MAX_DT := 2.0
const TIP_W := 300

const SlabsTabScript := preload("res://scripts/ui/tabs/slabs_tab.gd")
const TABS := {
	"shop": preload("res://scripts/ui/tabs/shop_tab.gd"),
	"binder": preload("res://scripts/ui/tabs/binder_tab.gd"),
	"showcase": preload("res://scripts/ui/tabs/showcase_tab.gd"),
	"market": preload("res://scripts/ui/tabs/market_tab.gd"),
	"storage": preload("res://scripts/ui/tabs/storage_tab.gd"),
	"properties": preload("res://scripts/ui/tabs/properties_tab.gd"),
	"staff": preload("res://scripts/ui/tabs/staff_tab.gd"),
	"marketing": preload("res://scripts/ui/tabs/marketing_tab.gd"),
	"upgrades": preload("res://scripts/ui/tabs/upgrades_tab.gd"),
	"finances": preload("res://scripts/ui/tabs/finances_tab.gd"),
	"settings": preload("res://scripts/ui/tabs/settings_tab.gd"),
	"grading": preload("res://scripts/ui/tabs/grading_tab.gd"),
	"boxes": preload("res://scripts/ui/tabs/boxes_tab.gd"),
	"slabs": preload("res://scripts/ui/tabs/slabs_tab.gd"),
	"registry": preload("res://scripts/ui/tabs/registry_tab.gd"),
}
# Tutorial step -> tagged control (data/tutorial.json targets are CSS selectors
# for the web; tab targets are read from the selector itself).
const TUT_TARGETS := {
	"buy": "buy-1", "open": "open-1", "price-showcase": "price", "sale": "stage-price", "hire": "hire",
	"task": "emp-job", "backup": "backup-job", "supply": "boosters", "news": "news-btn", "shelf": "goods",
	"nextset": "shop-set", "routine": "new-routine", "routine-staff": "emp-routine",
}

var sets := {}
var order: Array = []
var news: Array = []
var tutorial = null
var accessories: Array = []
var state: Dictionary = {}
var prefs: Dictionary = {}

var _loader: Loader
## 3.2.0: no collection installed, so the built-in test set is loaded.
var placeholder := false
var _menu: StartMenu
var _backdrop: Control
var _name_label: Label
var _cu_t0 := 0
var _loading: VBoxContainer
var _rows := {}
var _started_ms := 0
var _bg: ColorRect

# Shell
var _shell: VBoxContainer
var _money: Label
var _day: Label
var _open_btn: Button
var _header: PanelContainer
var _awards_btn: Button
var _news_btn: Button
var _place_bar: HBoxContainer
var _place_btns := {}
var _sub_bar: HBoxContainer
var _sub_btns := {}
var _help_btn: Button
var _place_last := {}
# Market ticker (desktop 2.5.0): today's card news along the bottom.
var _ticker: PanelContainer
var _ticker_clip: Control
var _ticker_label: RichTextLabel
var _ticker_x := 0.0
var _ticker_items: Array = []
var _ticker_day := -999999
var _ticker_job := -1
var _ticker_res = null
var _ticker_mutex := Mutex.new()
var _scroll: ScrollContainer
var _panel_host: MarginContainer
var _panels := {}
var _active := "shop"
var _last_sig := ""
var _last_render := 0
var _tip: PanelContainer
var _tip_text: Label
var _tip_title: Label
var _tip_count: Label
var _tip_next: Button
var _tip_id := ""
var _tip_step = null
var _tip_go := false
var _hl: Spotlight
var _hl_target: Control
var _hl_whole := false
var _toast: PanelContainer
var _toast_label: Label
var _toast_tw: Tween
var _overlay: Control
var _floaters: Control
var floor_view: ShopFloor
var images: CardImages
var sound: Sound

var _tick_acc := 0.0
var _save_acc := 0.0
var _shown_money := -1.0
var _money_tw: Tween
var _last_saved_ms := 0
var _pending_sale := 0.0
var _sale_timer := -1.0

# Catch-up
var _debug_skip := false
var _cu_thread: Thread
var _cu_total := 0
var _cu_done := 0
var _cu_before := {}
var _cu_big := false
var _cu_bar: ProgressBar
var _cu_label: Label
var _cu_after: Callable = Callable()

# News panel state
var _news_tab := "game"
var _news_more := {"game": false, "updates": false}
var _news_unread := {"inboxRead": 0, "seen": {}}
# List form
var _lf := {"key": "", "n": 1, "price": 0.0}


func _ready() -> void:
	_started_ms = Time.get_ticks_msec()
	PerfLog.start()
	prefs = SaveData.load_prefs()
	LogicLog.set_level_name(prefs.get("logLevel", "info"))
	LogicLog.start()
	App.prefs = prefs
	App.main = self
	Game.clock_offset = int(prefs.get("clockOffset", 0))
	Palette.use(prefs.theme)
	theme = Palette.build_theme()
	PixelScale.attach(get_window())
	get_window().size_changed.connect(_on_window_resized)
	apply_window()
	_bg = $Background
	_bg.color = Palette.c.bg
	images = CardImages.new()
	add_child(images)
	sound = Sound.new()
	add_child(sound)
	sound.set_prefs(prefs)
	U.on_click = func(): sfx("click")
	_build_loading_screen()
	_loader = Loader.new()
	_loader.step_changed.connect(_on_step)
	_loader.finished.connect(_on_loaded)
	_loader.start()
	get_tree().set_auto_accept_quit(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		save_game()


## Saves and closes the game (window close button and Settings > Quit).
func quit_game() -> void:
	save_game()
	_finish_thread()
	PerfLog.stop()
	LogicLog.stop()
	get_tree().quit()


## Starts the game again with the same arguments (after collections change),
## so every collection pack is mounted and loaded from scratch.
func restart_game() -> void:
	if not state.is_empty():
		save_game()
		# Come back to this shop, not to the menu.
		prefs.resumeSlot = SaveData.slot
		prefs_changed()
	_finish_thread()
	PerfLog.stop()
	LogicLog.stop()
	var args := OS.get_cmdline_args()
	var user := OS.get_cmdline_user_args()
	if user.size():
		args.append("--")
		args.append_array(user)
	OS.create_process(OS.get_executable_path(), args)
	get_tree().quit()


## Settings > Collections: pick, download and remove collections, then restart.
func show_collections() -> void:
	save_game() # fresh save list for the remove confirm
	var picker := CollectionPicker.new()
	picker.can_cancel = true
	picker.finished.connect(func(changed):
		if changed:
			restart_game()
		else:
			close_overlay())
	_modal([picker], 310)


## Static references to resources must go before the engine shuts down.
func _exit_tree() -> void:
	_finish_thread()
	for p in _panels.values():
		for k in p.keep:
			if is_instance_valid(k) and not k.is_inside_tree():
				k.free()
		if not p.is_inside_tree():
			p.free()
	_panels.clear()
	if _ticker_job != -1:
		WorkerThreadPool.wait_for_task_completion(_ticker_job)
		_ticker_job = -1
	if floor_view and is_instance_valid(floor_view) and not floor_view.is_inside_tree():
		floor_view.free()
	Palette.font = null
	Palette.ui_sheet = null
	Palette._badges.clear()
	Palette._stars.clear()
	CardImages.inst = null
	App.main = null
	U.tags.clear()
	U.on_click = Callable()
	Game.customer_listener = Callable()
	Game.sale_listener = Callable()
	Game.achievement_listener = Callable()
	Game.achievement_check = Callable()


func _unhandled_key_input(ev: InputEvent) -> void:
	if ev.pressed and ev.keycode == KEY_F11:
		prefs.windowMode = "windowed" if prefs.windowMode == "fullscreen" else "fullscreen"
		prefs_changed()
		apply_window()


## Esc is read before the controls (3.2.5): a focused control (a search box,
## a list) used to eat it, so the menu did not open. A text box only loses
## its focus; the booster opening keeps its own Esc.
func _input(ev: InputEvent) -> void:
	if not (ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_ESCAPE) or App.catching_up:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		focus.release_focus()
		get_viewport().set_input_as_handled()
		return
	if _menu:
		_menu.back()
	elif _overlay and _overlay.visible and _overlay.get_child_count():
		if _overlay.get_child(0) is Opening:
			return
		if state.get("setupDone", false):
			close_overlay()
	elif not state.is_empty() and state.get("setupDone", false):
		show_menu() # 3.2.0: Esc opens the main menu over the shop
	else:
		return
	get_viewport().set_input_as_handled()


# ---------- Loading ----------

func _build_loading_screen() -> void:
	_loading = VBoxContainer.new()
	_loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_loading.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_loading.grow_vertical = Control.GROW_DIRECTION_BOTH
	_loading.add_theme_constant_override("separation", 2)
	add_child(_loading)
	var title := U.label(Strings.LOADING, "Head")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading.add_child(title)
	for s in Strings.LOAD_STEPS:
		var mark := U.label("·", "Muted")
		mark.custom_minimum_size.x = 8
		var row := U.hbox([mark, U.label(s[1], "Muted"), U.label("", "")])
		_loading.add_child(row)
		_rows[s[0]] = row.get_children()


func _on_step(key: String, status: String, detail: String) -> void:
	if not _rows.has(key):
		return
	var row: Array = _rows[key]
	row[0].text = "✓" if status == "done" else ("…" if status == "active" else "·")
	row[0].theme_type_variation = "Head" if status == "done" else "Muted"
	row[1].theme_type_variation = "" if status != "" else "Muted"
	row[2].text = detail


func _process(delta: float) -> void:
	PerfLog.frame(delta * 1000.0)
	LogicLog.flush()
	if _loader:
		_loader.poll()
		return
	if state.is_empty():
		return
	if App.catching_up:
		_poll_catch_up()
		return
	_tick_acc += delta
	if _tick_acc >= TICK_S:
		_tick_acc = 0.0
		_loop()
	_save_acc += delta
	if _save_acc >= AUTOSAVE_S:
		_save_acc = 0.0
		save_game(true)
	if _sale_timer >= 0:
		_sale_timer -= delta
		if _sale_timer < 0:
			_float_money(_pending_sale)
			_pending_sale = 0.0
	_update_highlight()
	if floor_view:
		floor_view.advance(delta)
	_ticker_step(delta)


func _on_loaded(ok: bool) -> void:
	sets = _loader.sets
	order = _loader.order
	news = _loader.news.filter(func(n): return n is Dictionary and n.get("id") and n.get("title"))
	tutorial = _loader.tutorial
	accessories = _loader.accessories
	_loader = null
	if order.is_empty():
		# 3.2.0: no collection installed: the built-in test set (1 card per
		# rarity), with a warning on New game.
		var path := GameData.content_root() + "data/placeholder.json"
		var built := GameData.build_collections([path], [GameData.read_json(path)], [""])
		sets = built.sets
		order = built.order
		placeholder = true
	if order.is_empty():
		for c in _loading.get_children():
			c.queue_free()
		_loading.add_child(U.label(Strings.LOAD_FAILED))
		return
	Tutorial.set_data(tutorial)
	Game.set_accessories(accessories)
	Achievements.register()
	_on_step("save", "active", "")
	App.sets = sets
	App.order = order
	App.news = news
	App.ui.shopSet = order[0]
	App.ui.binderSet = order[0]
	# The save from before 3.2.0 becomes the first shop in the list.
	var moved := SaveData.migrate_legacy()
	if moved != "":
		prefs.lastSlot = moved
		prefs_changed()
	_on_step("save", "done", "")
	var cards := 0
	for id in order:
		cards += sets[id].cards.size()
	print("Loaded %d collections, %d cards, %d news, %d accessories in %d ms" % [
		order.size(), cards, news.size(), accessories.size(), Time.get_ticks_msec() - _started_ms])
	sound.start()
	Game.customer_listener = func(ev): if floor_view: floor_view.customer(ev)
	Game.sale_listener = func(v): if not floor_view: _sale_feedback(v)
	Game.achievement_listener = func(name): toast("Achievement: " + name)
	Game.achievement_check = func(st, ss, silent): _floor_sales_hidden(st, func(): Achievements.check(st, ss, silent))
	var tw := create_tween()
	tw.tween_property(_loading, "modulate:a", 0.0, 0.25)
	tw.tween_callback(_loading.queue_free)
	var args := OS.get_cmdline_user_args()
	var hooks := ["--shots", "--tutorial-shots", "--perf-staff", "--perf", "--shots26", "--shots-ui", "--shot-later", "--shots-grading"]
	var scripted := hooks.any(func(h): return h in args)
	# After a restart for collections, or for the screenshot and perf scripts,
	# go straight back into the shop.
	var resume: String = prefs.get("resumeSlot", "")
	if resume != "":
		prefs.resumeSlot = ""
		prefs_changed()
	if scripted and resume == "":
		resume = prefs.get("lastSlot", "")
	if "--shots-menu" in args:
		show_menu()
		_shots_menu()
		return
	if resume != "" and FileAccess.file_exists(SaveData.slot_path(resume)):
		load_shop(resume)
	elif scripted:
		new_game("")
	else:
		show_menu()
	if not scripted:
		return
	if "--shots" in args:
		_shots()
	elif "--tutorial-shots" in args:
		_tutorial_shots()
	elif "--perf-staff" in args:
		_perf_staff()
	elif "--perf" in args:
		_perf()
	elif "--shots26" in args:
		_shots26()
	elif "--shots-ui" in args:
		_shots_ui()
	elif "--shots-grading" in args:
		_shots_grading()
	elif "--shot-later" in args:
		await get_tree().create_timer(6.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOTS_DIR").path_join("offline.png"))
		get_tree().quit()


# ---------- Main menu and shops (3.2.0, docs/sdd/start-menu.md) ----------

## Opens the main menu: over the dimmed shop in the game (Esc), or over an
## empty shop floor before one is open.
func show_menu() -> void:
	if _menu:
		return
	if not state.is_empty():
		save_game()
		SaveData.finish_async()
	elif _backdrop == null:
		# An empty shop floor behind the menu: a throwaway state, never saved.
		App.state = Game.new_state(sets, order)
		var vb := VBoxContainer.new()
		vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fl := ShopFloor.new()
		fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(fl)
		add_child(vb)
		_backdrop = vb
	_menu = StartMenu.new()
	_menu.in_game = not state.is_empty()
	add_child(_menu)


func close_menu() -> void:
	if _menu:
		_menu.queue_free()
		_menu = null
	redraw(true)


## Starts a new shop in a new save (New game > Start).
func new_game(name: String) -> void:
	var s := Game.new_state(sets, order, Game.now_ms())
	s.shopName = SaveData.clean_name(name)
	_start(s, SaveData.new_slot_id())


## Loads a save from the list (Load game > Load), saving the shop open first.
func load_shop(id: String) -> void:
	if id == SaveData.slot and not state.is_empty():
		close_menu()
		return
	var s = SaveData.load_slot(id, sets, order)
	if s is String:
		_say("Could not load: " + s)
		return
	_start(s, id)


## A short note: a toast in the game, a card on the menu before a shop is open.
func _say(text: String) -> void:
	if _shell:
		toast(text)
	elif _menu:
		_menu.notice(text)


func _start(s: Dictionary, id: String) -> void:
	if not state.is_empty():
		save_game()
		SaveData.finish_async()
	SaveData.slot = id
	prefs.lastSlot = id
	prefs_changed()
	if prefs.get("releaseAll") != null:
		s._releaseAll = prefs.releaseAll
	Game.prepare(s, sets)
	if _shell == null:
		state = s
		App.state = s
		_build_shell()
	else:
		_set_state(s)
		_active = "shop"
		_tip_id = ""
		_clear_overlay()
		_overlay.visible = false
	if _backdrop:
		_backdrop.queue_free()
		_backdrop = null
	if _menu:
		_menu.queue_free()
		_menu = null
	if not state.get("setupDone", false):
		_show_setup()
	else:
		run_catch_up(Game.now_ms(), true, func(): _close_migrated())
	redraw(true)


## Settings > Shop and Load game > Rename on the shop being played.
func rename_shop(name: String) -> void:
	if state.is_empty():
		return
	var n := SaveData.clean_name(name)
	if n == state.get("shopName", ""):
		return
	state.shopName = n
	if _name_label:
		_name_label.text = SaveData.shop_name(n)
	save_game()


## Load game > Export: copies a save file somewhere the player picks.
func export_slot(id: String) -> void:
	if id == SaveData.slot and not state.is_empty():
		save_game()
	var meta := SaveData.read_meta(id)
	var d := FileDialog.new()
	d.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.use_native_dialog = true
	d.filters = PackedStringArray(["*.json ; Save file"])
	d.current_file = "%s-%s.json" % [SaveData.shop_name(meta.get("name")).to_lower().replace(" ", "-").validate_filename(), Time.get_date_string_from_system()]
	d.file_selected.connect(func(path):
		_say("Exported" if DirAccess.copy_absolute(ProjectSettings.globalize_path(SaveData.slot_path(id)), path) == OK else "Export failed")
		d.queue_free())
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(560, 320))


## Screenshots of every screen for review (godot --path desktop -- --shots).
## Uses a throwaway save: run it with XDG_DATA_HOME pointing at a temp folder.
func _shots() -> void:
	var dir := OS.get_environment("SHOTS_DIR")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var snap := func(name: String):
		await get_tree().create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	await snap.call("00-setup")
	state.setupDone = true
	state.shopOpen = true
	state.lastTick = Game.now_ms()
	close_overlay()
	await snap.call("01-shop-new")
	Game.buy_boosters(state, sets[order[0]], 1)
	redraw(true)
	await snap.call("02-tutorial-open")
	open_one(sets[order[0]])
	await snap.call("03-opening-pack")
	_overlay.get_child(0)._tear()
	await get_tree().create_timer(0.8).timeout
	await snap.call("04-opening-stack")
	_overlay.get_child(0)._summary()
	await snap.call("05-opening-summary")
	close_overlay()
	DebugTools.set_money(state, 2000000)
	DebugTools.unlock_all(state)
	for i in 9:
		DebugTools.hire_free(state)
	for e in state.staff:
		Game.set_job(state, e, 1, "buy" if int(e.id) % 2 else "price", null)
	DebugTools.add_cards(state, sets, sets[order[0]], 60)
	Game.price_spares(state, sets, 200, 0.0, 0.0)
	DebugTools.set_upgrade(state, "fame", 20)
	DebugTools.set_upgrade(state, "showcase", 6)
	Game.buy_warehouse(state)
	Game.start_campaign(state, "flyers")
	for i in 40:
		Game.tick(state, sets, 1, Game.now_ms())
	for i in 12:
		Game._customer_visit(state, sets)
	redraw(true)
	await get_tree().create_timer(2.5).timeout
	await snap.call("06-shop-busy")
	var res := DebugTools.add_cards(state, sets, sets[order[0]], 10)
	show_bulk_result(sets[order[0]], res)
	await snap.call("07-bulk-result")
	close_overlay()
	var n := 8
	for t in Strings.TAB_ORDER:
		switch_tab(t)
		await snap.call("%02d-tab-%s" % [n, t])
		n += 1
	show_card(sets[order[0]], sets[order[0]].cards[0])
	await snap.call("%02d-card" % n)
	n += 1
	var tilt_card: Control = _overlay.find_children("*", "CardTilt", true, false)[0]
	get_viewport().warp_mouse(tilt_card.get_global_transform_with_canvas() * Vector2(tilt_card.size.x * 0.95, tilt_card.size.y * 0.1))
	await snap.call("%02d-card-tilt" % n)
	n += 1
	for rar in Foil.MODES:
		var found := false
		for sid in order:
			for fc in sets[sid].cards:
				if Foil.MODES.get(sets[sid].rarities[fc.rarity].foil, 0) == Foil.MODES[rar] and not found:
					found = true
					show_card(sets[sid], fc)
					var tc: Control = _overlay.find_children("*", "CardTilt", true, false)[0]
					await get_tree().process_frame
					get_viewport().warp_mouse(tc.get_global_transform_with_canvas() * Vector2(tc.size.x * 0.8, tc.size.y * 0.3))
					await snap.call("%02d-foil-%s" % [n, rar])
					n += 1
	show_list_form(sets[order[0]], sets[order[0]].cards[0])
	await snap.call("%02d-list-form" % n)
	n += 1
	show_news()
	await snap.call("%02d-news" % n)
	n += 1
	show_awards()
	await snap.call("%02d-awards" % n)
	n += 1
	close_overlay()
	var rt := Routines.create(state, "Complete sets")
	rt.steps = [
		{"do": "if", "cond": "incomplete", "set": "@next", "val": 0},
		{"do": "buy", "set": "@same", "rep": 1},
		{"do": "open", "set": "@same", "rep": 1},
		{"do": "if", "cond": "room", "set": "@same", "val": 0},
		{"do": "price", "set": "@same", "rep": 0, "keep": 1, "val": null},
		{"do": "else"},
		{"do": "bulk", "set": "@same", "rep": 0, "keep": 1, "val": 0.0},
		{"do": "end"},
		{"do": "end"},
	]
	Routines.changed(state, rt)
	Routines.assign(state.staff[0], rt)
	Routines.assign(state.staff[1], rt)
	Routines.create(state, "Buy & open")
	switch_tab("staff")
	await snap.call("%02d-staff-routines" % n)
	n += 1
	RoutineEditor.open(rt)
	await snap.call("%02d-routine-editor" % n)
	n += 1
	close_overlay()
	prefs.theme = "dark"
	apply_theme()
	switch_tab("shop")
	await snap.call("%02d-shop-dark" % n)
	n += 1
	switch_tab("market")
	await snap.call("%02d-market-dark" % n)
	n += 1
	RoutineEditor.open(rt)
	await snap.call("%02d-routine-editor-dark" % n)
	close_overlay()
	n += 1
	print("shots: ", dir)
	get_tree().quit()


## Every place of the 2.6.0 layout with a busy late-game shop, at the window
## size given with --resolution (godot --path desktop -- --shots26).
func _shots26() -> void:
	var want := OS.get_environment("SHOT_SIZE").split("x")
	if want.size() == 2:
		get_window().size = Vector2i(int(want[0]), int(want[1]))
	var dir := OS.get_environment("SHOTS_DIR")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var snap := func(name: String):
		await get_tree().create_timer(0.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	state.setupDone = true
	state.lastTick = Game.now_ms()
	close_overlay()
	redraw(true)
	await snap.call("a00-new")
	Tutorial.skip(state)
	if OS.get_environment("SHOT_DARK") != "":
		prefs.theme = "dark"
		apply_theme()
	if OS.get_environment("SHOT_THEME") != "":
		prefs.theme = OS.get_environment("SHOT_THEME")
		apply_theme()
	state.shopOpen = true
	DebugTools.set_money(state, 2e6)
	DebugTools.release_all(state, sets, prefs)
	DebugTools.unlock_all(state)
	for i in 14:
		var e = DebugTools.hire_free(state)
		if e:
			Game.set_job(state, e, 1, Game.SKILL_KEYS[i % Game.SKILL_KEYS.size()], order[i % 3])
	for id in order.slice(0, 4):
		DebugTools.add_cards(state, sets, sets[id], 80)
	for id in order.slice(0, 6):
		Game.buy_boosters(state, sets[id], 20)
	Game.price_spares(state, sets, 120, 0.0, 0.0)
	for i in 20:
		Game.tick(state, sets, 1, Game.now_ms())
	redraw(true)
	var n := 1
	for pl in Strings.PLACES:
		for t in pl.tabs:
			switch_tab(t)
			await snap.call("a%02d-%s" % [n, t])
			n += 1
	App.ui.staffSel = [state.staff[0].id, state.staff[2].id]
	App.ui.staffFilter = "all"
	switch_tab("staff")
	await snap.call("b01-staff-sel")
	App.ui.staffView = "routines"
	redraw(true)
	await snap.call("b02-staff-routines")
	App.ui.staffView = "rules"
	redraw(true)
	await snap.call("b03-staff-rules")
	App.ui.staffView = "team"
	App.ui.binderQuery = "char"
	switch_tab("binder")
	await snap.call("b04-binder-search")
	App.ui.binderQuery = ""
	App.ui.roomSel = "acc"
	switch_tab("storage")
	await snap.call("b05-room-acc")
	switch_tab("market")
	await get_tree().create_timer(1.0).timeout
	await snap.call("b06-phone-later")
	show_card(sets[order[0]], sets[order[0]].cards[3])
	show_card_full(sets[order[0]], sets[order[0]].cards[3])
	await snap.call("b07-card-full")
	close_overlay()
	switch_tab("shop")
	await snap.call("b08-shop-later")
	var rt := Routines.create(state, "Long routine")
	for e in state.staff:
		Routines.assign(e, rt)
	RoutineEditor.open(rt)
	await snap.call("b09-routine")
	close_overlay()
	for i in 30:
		Game._customer_visit(state, sets)
	switch_tab("showcase")
	await snap.call("b10-counter")
	# 2.8.0: Phone search, warehouse rows, bulk in the card view.
	App.ui.marketQuery = "char"
	_panel("market").search.text = "char"
	switch_tab("market")
	await get_tree().create_timer(1.0).timeout
	redraw(true)
	await snap.call("b11-phone-search")
	App.ui.marketQuery = ""
	_panel("market").search.text = ""
	for i in 3:
		Game.buy_warehouse(state)
	Game.upgrade_warehouse(state, state.properties.warehouses[1].id)
	switch_tab("properties")
	await snap.call("b12-warehouses")
	var bc: Dictionary = sets[order[0]].cards[40]
	state.binder[order[0]][bc.id] = 3
	switch_tab("binder")
	show_card(sets[order[0]], bc)
	await snap.call("b13-card-bulk")
	close_overlay()
	print("shots: ", dir)
	get_tree().quit()


## Grading screens (3.3.0): godot --path desktop -- --shots-grading, with
## SHOTS_DIR, SHOT_SIZE and SHOT_DARK as in --shots26.
func _shots_grading() -> void:
	var want := OS.get_environment("SHOT_SIZE").split("x")
	if want.size() == 2:
		get_window().size = Vector2i(int(want[0]), int(want[1]))
	var dir := OS.get_environment("SHOTS_DIR")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var snap := func(name: String):
		await get_tree().create_timer(0.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	while App.catching_up: # the catch-up thread works on the same state
		await get_tree().process_frame
	if _ticker_job != -1: # the ticker job reads the sets the setup below changes
		WorkerThreadPool.wait_for_task_completion(_ticker_job)
		_ticker_job = -1
	state.setupDone = true
	state.lastTick = Game.now_ms()
	close_overlay()
	Tutorial.skip(state)
	if OS.get_environment("SHOT_DARK") != "":
		prefs.theme = "dark"
		apply_theme()
	state.shopOpen = true
	DebugTools.set_money(state, 2e6)
	DebugTools.release_all(state, sets, prefs)
	DebugTools.unlock_all(state)
	for id in order.slice(0, 5):
		DebugTools.add_cards(state, sets, sets[id], 80)
	state["_binderVer"] = int(state.get("_binderVer", 0)) + 1
	for i in 3:
		Game.buy_upgrade(state, "staffRoom")
		DebugTools.hire_free(state)
	var base: Dictionary = sets[order[0]]
	var holos: Array = base.cards.filter(func(c): return c.rarity == "holo")
	Grading.send(state, holos.slice(0, 8).map(func(c): return [base, c]), "express")
	Grading.send(state, holos.slice(8, 14).map(func(c): return [base, c]), "economy")
	var t := Game.now_ms()
	for i in int(Game.DAY_SECONDS) * 2 / 5:
		t += 5000
		Game.tick(state, sets, 5, t)
	state.closedMs = int(state.closedMs) - (t - Game.now_ms())
	state.lastTick = Game.now_ms()
	Grading.send(state, base.cards.filter(func(c): return c.rarity == "rare").slice(0, 5).map(func(c): return [base, c]), "standard")
	App.ui.gradeBox = holos.slice(14, 16).map(func(c): return [base.id, c.id])
	App.ui.gradeQuery = ""
	switch_tab("grading")
	await snap.call("g01-send")
	switch_tab("boxes")
	await snap.call("g01b-boxes")
	show_grades(state.grading.boxes[0])
	await snap.call("g02-reveal")
	close_overlay()
	for r in Grading.slab_rows(state, sets).slice(0, 3):
		Grading.register(state, sets, r.set.id, r.card.id, r.g)
	var rows := Grading.slab_rows(state, sets)
	for r in rows.slice(0, 4):
		Grading.list_slab(state, sets, r.set.id, r.card.id, r.g, 1, Game.tag_price(r.mv, 0.0))
	switch_tab("slabs")
	await snap.call("g03-slabs")
	App.ui.regSet = base.id
	switch_tab("registry")
	await snap.call("g04-registry")
	var sr = Grading.slab_rows(state, sets)
	if sr.size():
		show_slab(sr[0].set, sr[0].card, sr[0].g)
		get_viewport().warp_mouse(Vector2(size.x * 0.6, size.y * 0.3))
		await snap.call("g04b-slab")
		close_overlay()
	switch_tab("shop")
	await snap.call("g05-floor")
	var rt := Routines.create(state, "Grading")
	rt.steps = [Routines.new_step("if"), Routines.new_step("grade"), Routines.new_step("end"), Routines.new_step("slabopen"), Routines.new_step("slabreg"), Routines.new_step("slabsell")]
	rt.steps[0].cond = "gradeRoom"
	Routines.changed(state, rt)
	Routines.assign(state.staff[0], rt)
	RoutineEditor.open(rt)
	await snap.call("g06-routine")
	close_overlay()
	App.ui.staffView = "team"
	for i in range(1, state.staff.size()):
		Game.set_job(state, state.staff[i], 1, Game.SKILL_KEYS[i % 3], base.id)
	for i in 40:
		t += 1000
		Game.tick(state, sets, 1, t)
	App.ui.staffPick = state.staff[1].id
	switch_tab("staff")
	await snap.call("g07-staff")
	switch_tab("binder")
	await snap.call("g08-binder")
	print("shots: ", dir)
	get_tree().quit()


## Dropdowns, tooltips and the opening at the window's real zoom
## (godot --path desktop -- --shots-ui), for checking pixel sharpness.
func _shots_ui() -> void:
	var dir := OS.get_environment("SHOTS_DIR")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var snap := func(name: String):
		await get_tree().create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	get_window().size = Vector2i(1280, 720)
	if OS.get_environment("SHOT_THEME") != "":
		prefs.theme = OS.get_environment("SHOT_THEME")
		apply_theme()
	state.setupDone = true
	state.lastTick = Game.now_ms()
	close_overlay()
	DebugTools.set_money(state, 2000000)
	DebugTools.unlock_all(state)
	DebugTools.hire_free(state)
	Routines.create(state, "Buy & open")
	switch_tab("shop")
	await snap.call("ui-00-shop")
	var opts := _panel_host.find_children("*", "OptionButton", true, false)
	if opts.size():
		opts[0].show_popup()
		await snap.call("ui-01-dropdown")
		opts[0].get_popup().hide()
	# 3.1.0: the collection picker, its game list and a game's sets.
	DebugTools.release_all(state, sets, prefs)
	for tab in ["shop", "binder"]:
		switch_tab(tab)
		await snap.call("ui-%s-picker" % tab)
		var picks := _panel_host.find_children("*", "MenuButton", true, false).filter(func(m): return m.theme_type_variation == "Picker")
		if picks.is_empty():
			continue
		var b: MenuButton = picks[0]
		b.show_popup()
		await snap.call("ui-%s-picker-games" % tab)
		var root := b.get_popup()
		for i in root.item_count:
			var sub := root.get_item_submenu_node(i)
			if sub:
				# where hovering the game's row opens it, kept on screen
				sub.reset_size()
				var at := root.position + Vector2i(root.size.x, i * 11)
				at.y = mini(at.y, int(get_viewport().get_visible_rect().size.y) - sub.size.y)
				sub.position = at
				sub.popup()
				await snap.call("ui-%s-picker-%d" % [tab, i])
				sub.hide()
		root.hide()
	for tab in ["market", "storage", "showcase"]:
		switch_tab(tab)
		await snap.call("ui-%s-badges" % tab)
	Game.buy_boosters(state, sets[order[0]], 3)
	open_one(sets[order[0]])
	await snap.call("ui-02-opening")
	close_overlay()
	switch_tab("staff")
	await snap.call("ui-03-staff")
	print("shots: ", dir)
	get_tree().quit()


## 3.2.0 main menu screens (godot --path desktop -- --shots-menu), with a
## throwaway user folder (XDG_DATA_HOME) so real saves are not touched.
func _shots_menu() -> void:
	var dir := OS.get_environment("SHOTS_DIR")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var theme_name := OS.get_environment("SHOT_THEME")
	if theme_name != "":
		prefs.theme = theme_name
		apply_theme()
	var tag := "-" + (theme_name if theme_name != "" else "default")
	var snap := func(name: String):
		await get_tree().create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + tag + ".png"))
	get_window().size = Vector2i(1280, 720)
	await snap.call("m1-menu")
	_menu.show_page("settings")
	await snap.call("m2-settings")
	_menu.show_page("new")
	await snap.call("m3-new-game")
	if placeholder:
		_menu.show_page("none")
		await snap.call("m3b-no-collections")
	new_game("The Extraordinarily Calm Card Emporium")
	state.setupDone = true
	state.lastTick = Game.now_ms()
	close_overlay()
	DebugTools.set_money(state, 84200)
	save_game()
	await snap.call("m4-game-header")
	switch_tab("settings")
	await snap.call("m5-settings-tab")
	show_menu()
	await snap.call("m6-esc-menu")
	close_menu()
	new_game("Dusty Otter")
	state.setupDone = true
	close_overlay()
	save_game()
	show_menu()
	_menu.show_page("load")
	await snap.call("m7-load")
	var other := SaveData.list_slots().filter(func(m): return m.id != SaveData.slot)
	if other.size():
		_menu._sel = other[0].id
		_menu.show_page("load")
		await snap.call("m8-load-other")
		_menu._confirm_delete(other[0])
		await snap.call("m9-delete")
	print("shots: ", dir)
	get_tree().quit()


## Walks the guided intro step by step with a throwaway save, one PNG per
## step (godot --path desktop -- --tutorial-shots), for review.
func _tutorial_shots() -> void:
	var dir := OS.get_environment("SHOTS_DIR")
	if dir == "":
		dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var snap := func(name: String):
		await get_tree().create_timer(0.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	await snap.call("t00-welcome")
	state.setupDone = true
	state.lastTick = Game.now_ms()
	close_overlay()
	redraw(true)
	var n := 1
	var guard := 0
	while guard < 60:
		guard += 1
		redraw(true)
		var step = _floor_sales_hidden(state, func(): return Tutorial.current_step(state))
		if step == null or not step.get("core", false):
			break
		await snap.call("t%02d-%s" % [n, step.id])
		n += 1
		if step.get("tab") and step.tab != _active:
			switch_tab(step.tab)
			continue
		if Tutorial.is_info(step):
			# open and close an overlay first: Next must still work (2.7.1)
			show_news()
			close_overlay()
			_update_tutorial()
			_tip_next.pressed.emit()
			var now_step = _floor_sales_hidden(state, func(): return Tutorial.current_step(state))
			if now_step != null and now_step.id == step.id:
				print("TUTORIAL STUCK at ", step.id)
				_tutorial_next()
			continue
		match str(step.done):
			"boostersBought": act_buy(sets[order[0]], 1)
			"boostersOpened":
				open_one(sets[order[0]])
				await snap.call("t%02d-opening" % n)
				n += 1
				close_overlay()
			"cardsPriced": act_price()
			"shopOpen": toggle_shop()
			"customers", "cardsSold":
				for i in 40:
					Game.tick(state, sets, 1, Game.now_ms())
					if Tutorial.check(step.done, state):
						break
				await get_tree().create_timer(2.0).timeout
			_:
				var d: String = str(step.done)
				if d.begins_with("visited:"):
					switch_tab(d.substr(8))
	await snap.call("t%02d-end" % n)
	print("tutorial shots: ", dir)
	get_tree().quit()


## Frame times per tab with a busy shop (godot --path desktop -- --perf), for
## tuning. Uses a throwaway save like --shots.
func _perf() -> void:
	state.setupDone = true
	state.shopOpen = true
	state.lastTick = Game.now_ms()
	close_overlay()
	DebugTools.set_money(state, 2e7)
	DebugTools.release_all(state, sets, prefs)
	DebugTools.unlock_all(state)
	for i in 12:
		var e = DebugTools.hire_free(state)
		if e:
			Game.set_job(state, e, 1, Game.SKILL_KEYS[i % Game.SKILL_KEYS.size()], null)
	for id in order.slice(0, 6):
		DebugTools.add_cards(state, sets, sets[id], 200)
	for t in ["shop", "staff", "market", "binder"]:
		switch_tab(t)
		await get_tree().create_timer(0.5).timeout
		rebuilds = 0
		rebuild_ms = 0.0
		var times: Array = []
		var t0 := Time.get_ticks_usec()
		for f in 1200:
			var a := Time.get_ticks_usec()
			await get_tree().process_frame
			times.append((Time.get_ticks_usec() - a) / 1000.0)
		times.sort()
		var total := (Time.get_ticks_usec() - t0) / 1e6
		printerr("perf %-7s fps %5.1f  median %5.1f ms  p95 %5.1f ms  max %5.1f ms" % [t, 1200 / total, times[600], times[1140], times[1199]])
		printerr("   rebuilds %d (%.1f ms)" % [rebuilds, rebuild_ms])
	get_tree().quit()


## Staff tab actions with a full staff room (godot --path desktop -- --perf-staff):
## times each step and prints the perf log lines.
func _perf_staff() -> void:
	state.setupDone = true
	state.shopOpen = true
	state.lastTick = Game.now_ms()
	close_overlay()
	DebugTools.set_money(state, 2e7)
	DebugTools.release_all(state, sets, prefs)
	DebugTools.unlock_all(state)
	DebugTools.set_upgrade(state, "staffRoom", 30)
	for i in 30:
		var e = DebugTools.hire_free(state)
		if e:
			Game.set_job(state, e, 1, Game.SKILL_KEYS[i % Game.SKILL_KEYS.size()], null)
	for i in 3:
		Routines.create(state)
	var step := func(name: String, f: Callable):
		await get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		f.call()
		var a := (Time.get_ticks_usec() - t0) / 1000.0
		await RenderingServer.frame_post_draw
		printerr("perf-staff %-28s call %7.1f ms   to next frame drawn %7.1f ms" % [name, a, (Time.get_ticks_usec() - t0) / 1000.0])
	await step.call("switch to Staff", func(): switch_tab("staff"))
	await step.call("idle redraw", func(): redraw(false, true))
	await step.call("Work picker -> routine", func(): act(func(): Routines.assign(state.staff[0], state.routines[0])))
	await step.call("job picker change", func(): act(func(): Game.set_job(state, state.staff[1], 1, "open", null)))
	await step.call("New routine (open editor)", func():
		RoutineEditor.open(Routines.create(state))
		redraw())
	await step.call("editor: add step", func(): RoutineEditor._act(func(): Routines.add_step(state, state.routines.back(), "if")))
	await step.call("editor Done", func(): close_overlay())
	await step.call("switch to Shop", func(): switch_tab("shop"))
	await step.call("Shop idle refresh", func(): redraw(false, false))
	for id in order.slice(0, 8):
		DebugTools.add_cards(state, sets, sets[id], 120)
	DebugTools.set_upgrade(state, "showcase", 20)
	Game.price_spares(state, sets, 440, 0.0, 0.0)
	await step.call("switch to Showcase (%d)" % state.showcase.size(), func(): switch_tab("showcase"))
	await step.call("Showcase: 5 customers", func():
		for i in 5:
			Game._customer_visit(state, sets)
		redraw(false, true))
	await step.call("Shop refresh (big binder)", func():
		switch_tab("shop")
		redraw(false, false))
	await step.call("Shop refresh again", func(): redraw(false, false))
	await step.call("autosave (background)", func(): save_game(true))
	SaveData.finish_async()
	PerfLog.stop()
	LogicLog.stop()
	get_tree().quit()


# ---------- Shell ----------

func _build_shell() -> void:
	_tip_id = ""
	_shell = VBoxContainer.new()
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell.add_theme_constant_override("separation", 0)
	add_child(_shell)
	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", Palette.box(Palette.c.surface, Palette.c.border, 0, Vector4(6, 3, 6, 3), 1))
	var hb := U.hbox([], 8)
	header.add_child(hb)
	_name_label = U.label(SaveData.shop_name(state.get("shopName", "")), "Head", Strings.TIPS.shopName)
	U.tag(_name_label, "shop-name")
	hb.add_child(_name_label)
	_day = U.label("", "Muted", Strings.TIPS.day)
	hb.add_child(_day)
	_open_btn = U.small("Open shop", func(): toggle_shop())
	U.tag(_open_btn, "shop-toggle")
	hb.add_child(_open_btn)
	hb.add_child(U.grow())
	_news_btn = U.small("News", func(): show_news(), Strings.TIPS.news)
	U.tag(_news_btn, "news-btn")
	hb.add_child(_news_btn)
	_awards_btn = U.small("Achievements", func(): show_awards(), Strings.TIPS.awards)
	hb.add_child(_awards_btn)
	_shell.add_child(header)
	_header = header
	U.tag(header, "header")
	# Desktop 2.6.0 (Bento): one centred column at most 960 px wide, so a wide
	# window does not spread the numbers, the floor and the work apart.
	var center := CenterMax.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell.add_child(center)
	var col := U.vbox([], 4)
	center.add_child(col)
	col.add_child(U.gap(1))
	col.add_child(_build_kpis())
	# The shop floor is the menu: it stays above every place.
	if floor_view == null:
		floor_view = ShopFloor.new()
		floor_view.on_paid = func(v): _sale_feedback(v)
	elif floor_view.get_parent():
		floor_view.get_parent().remove_child(floor_view)
	floor_view.on_place = func(id): _go_place(id)
	U.tag(floor_view, "floor")
	var floor_box := PanelContainer.new()
	floor_box.add_theme_stylebox_override("panel", Palette.box(Palette.c.bg, Palette.c.border, 1, Vector4(0, 0, 0, 0)))
	floor_box.add_child(floor_view)
	col.add_child(floor_box)
	# The place tabs sit on the operations panel they switch (not on the floor).
	var ops := U.vbox([], 0)
	ops.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(ops)
	_place_bar = U.hbox([], 1)
	U.tag(_place_bar, "places")
	_place_btns.clear()
	for pl in Strings.PLACES:
		var id: String = pl.id
		var b := U.btn(pl.name, func(): _go_place(id), "Tab", Strings.PLACE_TIPS.get(id, ""))
		_place_btns[id] = b
		_place_bar.add_child(b)
	_help_btn = U.small("?", func(): _show_help(), Strings.TIPS.help)
	U.tag(_help_btn, "help")
	var prow := U.hbox([_place_bar, U.grow(), _help_btn], 2)
	prow.alignment = BoxContainer.ALIGNMENT_END
	ops.add_child(prow)
	var body := PanelContainer.new()
	body.add_theme_stylebox_override("panel", Palette.box(Palette.c.surface, Palette.c.border, 1, Vector4(0, 0, 0, 0)))
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ops.add_child(body)
	col.add_child(U.gap(1))
	var body_v := U.vbox([], 0)
	body.add_child(body_v)
	_sub_bar = U.hbox([], 2)
	_sub_btns.clear()
	var sub_wrap := MarginContainer.new()
	for side in ["left", "top", "right"]:
		sub_wrap.add_theme_constant_override("margin_" + side, 4)
	sub_wrap.add_child(_sub_bar)
	body_v.add_child(sub_wrap)
	for pl in Strings.PLACES:
		if pl.tabs.size() < 2:
			continue
		for t in pl.tabs:
			var key: String = t
			var b := U.btn(Strings.TABS[key], func(): switch_tab(key), "Tab", Strings.TAB_TIPS.get(key, ""))
			_sub_btns[key] = b
			_sub_bar.add_child(b)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_v.add_child(_scroll)
	_panel_host = MarginContainer.new()
	_panel_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		_panel_host.add_theme_constant_override("margin_" + side, 5)
	_scroll.add_child(_panel_host)
	_build_ticker()

	# Tutorial: the spotlight dims everything but the step's target, and the
	# tip box sits above it, centred, away from the target.
	_hl = Spotlight.new()
	_hl.scroll = _scroll
	_hl.visible = false
	add_child(_hl)
	_tip = PanelContainer.new()
	_tip.theme_type_variation = "Tip"
	_tip.mouse_filter = Control.MOUSE_FILTER_STOP
	_tip_title = U.label("", "Head")
	_tip_text = U.label("")
	_tip_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_text.custom_minimum_size.x = TIP_W
	_tip_count = U.label("", "Muted")
	var skip := U.btn("Skip tutorial", func():
		confirm_box(Strings.SKIP_TUTORIAL, "Skip", func():
			# 2.8.0: the toast only when the bonus is paid now (once per save).
			if Tutorial.skip(state):
				_bonus_paid()
			redraw()), "Link")
	_tip_next = U.btn("Next", func(): _tutorial_next(), "Primary", Strings.TIPS.tutorialNext)
	_tip.add_child(U.vbox([_tip_title, _tip_text, U.hbox([_tip_count, U.grow(), skip, _tip_next], 6)], 4))
	_tip.visible = false
	add_child(_tip)
	_floaters = Control.new()
	_floaters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_floaters.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_floaters)
	_toast = PanelContainer.new()
	_toast.theme_type_variation = "Toast"
	_toast_label = U.label("")
	_toast_label.add_theme_color_override("font_color", Palette.c.bg)
	_toast.add_child(_toast_label)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.position.y -= 40
	_toast.modulate.a = 0
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast)
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)


func apply_theme() -> void:
	PerfLog.line("ui", 0.0, "theme " + str(prefs.theme))
	Palette.use(prefs.theme)
	theme = Palette.build_theme()
	if _bg:
		_bg.color = Palette.c.bg
	if _shell:
		_shell.queue_free()
		_tip.queue_free()
		_hl.queue_free()
		_floaters.queue_free()
		_toast.queue_free()
		var overlay_open := _overlay.visible
		_overlay.queue_free()
		if floor_view.get_parent():
			floor_view.get_parent().remove_child(floor_view)
		_panels.clear()
		_build_shell()
		_last_sig = ""
		if overlay_open and not state.get("setupDone", false):
			_show_setup()
		redraw(true)
	if _menu:
		move_child(_menu, -1)
		_menu.refresh()


## Window mode and size (Settings > Display). PixelScale zooms the 640x360
## canvas (whole steps, 0.25 steps below 2x) and gives the rest of the window to the UI, so every
## size fills the window. Borderless covers the screen.
## Leaving fullscreen or borderless takes the OS a few frames; the size and
## position are set only once the window is really windowed again, or Windows
## can keep the old fullscreen surface and draw the game in a corner.
## 3.7.0 (Nicolas, 2026-12-03): a window maximised by the OS (title bar,
## double click, Win+Up) is remembered in prefs.maximized and opens maximised
## again; resizes the game makes itself are ignored while `_window_busy`.
var _window_job := 0
var _window_busy := false


func apply_window() -> void:
	_window_job += 1
	var job := _window_job
	_window_busy = true
	await _apply_window_body(job)
	await _settle()
	if job == _window_job:
		_window_busy = false


func _apply_window_body(job: int) -> void:
	var win := get_window()
	var mode: String = prefs.get("windowMode", "windowed")
	PerfLog.line("window", 0.0, "%s %s%s from mode %d size %s" % [mode, prefs.get("resolution", ""), " maximized" if prefs.get("maximized", false) else "", win.mode, win.size])
	if mode == "fullscreen":
		win.borderless = false
		win.mode = Window.MODE_FULLSCREEN
		return
	var was_windowed := win.mode == Window.MODE_WINDOWED and not win.borderless
	if win.mode != Window.MODE_WINDOWED:
		win.mode = Window.MODE_WINDOWED
	var screen := win.current_screen
	if mode == "borderless":
		win.borderless = true
		await _settle()
		if job != _window_job:
			return
		win.size = DisplayServer.screen_get_size(screen)
		win.position = DisplayServer.screen_get_position(screen)
		return
	win.borderless = false
	if not was_windowed:
		await _settle()
		if job != _window_job:
			return
	var area := DisplayServer.screen_get_usable_rect(screen)
	var parts: PackedStringArray = str(prefs.get("resolution", "1280x720")).split("x")
	var want := Vector2i(int(parts[0]), int(parts[1])) if parts.size() == 2 else Vector2i(1280, 720)
	want = want.clamp(BASE, area.size if area.size.x > 0 else want)
	if win.size != want or not was_windowed:
		win.size = want
		if area.size.x > 0:
			win.position = area.position + (area.size - want) / 2
	if prefs.get("maximized", false):
		win.mode = Window.MODE_MAXIMIZED


## The player maximised or restored the window with the OS: remember it.
func _on_window_resized() -> void:
	if _window_busy or prefs.get("windowMode", "windowed") != "windowed":
		return
	var win := get_window()
	if win.mode == Window.MODE_MINIMIZED or win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		return
	var m := win.mode == Window.MODE_MAXIMIZED
	if m != bool(prefs.get("maximized", false)):
		prefs.maximized = m
		PerfLog.line("window", 0.0, "maximized" if m else "restored")
		prefs_changed()


## Waits a few frames so the OS finishes a window mode change.
func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


func tab_visible(tab: String) -> bool:
	if tab == "shop" or tab == "settings":
		return true
	if tab == "boxes": # 3.4.0: no unlock of its own (no save change)
		return bool(state.unlocked.get("grading", false))
	return bool(state.unlocked.get(tab, false))


func switch_tab(tab: String) -> void:
	if not tab_visible(tab):
		return
	PerfLog.line("tab", 0.0, tab)
	_active = tab
	state.flags.visited[tab] = true
	_switching = true
	redraw(true)
	_switching = false
	scroll_top()


func scroll_top() -> void:
	if _scroll:
		_scroll.scroll_vertical = 0


func _panel(tab: String) -> TabPanel:
	if not _panels.has(tab):
		var p: TabPanel = TABS[tab].new()
		_panels[tab] = p
	return _panels[tab]


## Re-renders the active tab when its signature changed (or when forced) and
## patches live numbers. `idle` is the 4 Hz loop's own refresh: heavy tabs
## rebuild at most every min_render_ms.
var rebuilds := 0
var rebuild_ms := 0.0
var _switching := false


func redraw(force := false, idle := false) -> void:
	if state.is_empty() or _shell == null or App.catching_up:
		return
	_update_header()
	_update_places()
	var p := _panel(_active)
	var sg0 := PerfLog.now()
	var sig := _active + "|" + p.sig()
	var sg_ms := (PerfLog.now() - sg0) / 1000.0
	if sg_ms >= 1.0:
		PerfLog.line("sig", sg_ms, _active)
	var now := Time.get_ticks_msec()
	var due: bool = not idle or p.min_render_ms == 0 or now - _last_render >= p.min_render_ms
	# 2.8.0: coming back to a tab whose signature did not change reuses the
	# controls built last time (switching Back room / Properties lagged).
	if force and _switching and p.built_sig == sig and p.get_child_count() > 0:
		if _panel_host.get_child_count() and _panel_host.get_child(0) != p:
			_panel_host.remove_child(_panel_host.get_child(0))
		if p.get_parent() == null:
			_panel_host.add_child(p)
		p.refresh()
		_last_sig = sig
		_last_render = now
		PerfLog.line("rebuild", 0.0, "%s reused" % _active)
	elif force or (sig != _last_sig and due):
		var fo := get_viewport().gui_get_focus_owner()
		var typing: bool = fo is LineEdit and _panel_host.is_ancestor_of(fo)
		# 3.3.1: a rebuild between a button's press and release lost the click
		# (staff restocking changes the binder all the time), so an idle
		# rebuild waits while the mouse button is down.
		var holding := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		if (typing or holding) and not force:
			p.refresh(idle)
		else:
			if _panel_host.get_child_count() and _panel_host.get_child(0) != p:
				_panel_host.remove_child(_panel_host.get_child(0))
			if p.get_parent() == null:
				_panel_host.add_child(p)
			var rb0 := Time.get_ticks_usec()
			p.rebuild()
			p.built_sig = sig
			rebuilds += 1
			rebuild_ms += (Time.get_ticks_usec() - rb0) / 1000.0
			PerfLog.done("rebuild", _active, rb0, "%d nodes%s  sig %s -> %s" % [PerfLog.count(p), " forced" if force else "", _last_sig.left(80), sig.left(80)])
			_last_sig = sig
			_last_render = now
	else:
		var rf0 := PerfLog.now()
		p.refresh(idle)
		var rf := (PerfLog.now() - rf0) / 1000.0
		if rf >= 2.0:
			PerfLog.line("refresh", rf, _active)
	_update_tutorial()


func _loop() -> void:
	if not state.get("setupDone", false):
		return
	var now := Game.now_ms()
	var dt: float = (now - state.lastTick) / 1000.0
	if dt > LIVE_MAX_DT:
		run_catch_up(now, dt > 60)
		return
	elif dt > 0:
		var t0 := PerfLog.now()
		Game.tick(state, sets, dt, now)
		var ms := (PerfLog.now() - t0) / 1000.0
		if ms >= PerfLog.TICK_LOG_MS:
			PerfLog.line("tick", ms, "dt %.2fs staff %d" % [dt, state.staff.size()])
	var r0 := PerfLog.now()
	redraw(false, true)
	var rms := (PerfLog.now() - r0) / 1000.0
	if rms >= 2.0:
		PerfLog.line("idle", rms, "live update %s" % _active)


# ---------- Places (desktop 2.5.0) ----------

func _place_of(tab: String) -> Dictionary:
	for pl in Strings.PLACES:
		if tab in pl.tabs:
			return pl
	return Strings.PLACES[0]


func _place_by_id(id: String) -> Dictionary:
	for pl in Strings.PLACES:
		if pl.id == id:
			return pl
	return {}


func _place_tabs(pl: Dictionary) -> Array:
	return pl.tabs.filter(func(t): return tab_visible(t))


## Places bar and floor hotspots: go to a place's last open tab (or its first
## open one). The news board opens News.
func _go_place(id: String) -> void:
	if id == "news":
		show_news()
		return
	var pl := _place_by_id(id)
	var tabs := _place_tabs(pl)
	if tabs.is_empty():
		return
	var last: String = _place_last.get(id, "")
	switch_tab(last if last in tabs else tabs[0])


## The button the player presses to reach a tab: the place's own tab button
## when the place is open and has several, else the place button.
func _tab_btn(tab: String) -> Control:
	var pl := _place_of(tab)
	if pl.tabs.size() > 1 and _place_of(_active).id == pl.id:
		return _sub_btns.get(tab)
	return _place_btns.get(pl.id)


func _go_name(tab: String) -> String:
	var pl := _place_of(tab)
	if pl.tabs.size() > 1 and _place_of(_active).id == pl.id:
		return Strings.TABS[tab]
	return "the " + pl.name if pl.id in ["counter", "binder", "phone", "backroom", "staffroom", "office"] else pl.name


func _update_places() -> void:
	var here := _place_of(_active)
	_place_last[here.id] = _active
	for pl in Strings.PLACES:
		var b: Button = _place_btns.get(pl.id)
		if b == null:
			continue
		var tabs := _place_tabs(pl)
		b.visible = tabs.size() > 0
		b.theme_type_variation = "TabOn" if pl.id == here.id else "Tab"
		var fresh := false
		for t in tabs:
			if t != "settings" and t != "shop" and not state.flags.visited.get(t, false):
				fresh = true
		b.text = pl.name + (" ●" if fresh else "")
	var subs := _place_tabs(here) if here.tabs.size() > 1 else []
	_sub_bar.get_parent().visible = subs.size() > 1
	for t in _sub_btns:
		var b: Button = _sub_btns[t]
		b.visible = t in subs
		b.theme_type_variation = "TabOn" if t == _active else "Tab"
		var fresh: bool = b.visible and not state.flags.visited.get(t, false)
		b.text = Strings.TABS[t] + (" ●" if fresh else "")
	if floor_view and floor_view.current != here.id:
		floor_view.current = here.id
		floor_view.queue_redraw()


func _show_help() -> void:
	var title: String = Strings.TABS.get(_active, "")
	var here := _place_of(_active)
	if here.tabs.size() == 1:
		title = here.name
	_modal([U.label(title, "Head"), U.wrap(Strings.HELP.get(_active, ""), "", 240), U.hbox([U.grow(), U.btn("OK", close_overlay, "Primary")])], 260)


# ---------- Market ticker (desktop 2.5.0) ----------

func _build_ticker() -> void:
	_ticker = PanelContainer.new()
	_ticker.add_theme_stylebox_override("panel", Palette.box(Palette.c.surface, Palette.c.border, 0, Vector4(4, 1, 4, 1), 1))
	_ticker.mouse_filter = Control.MOUSE_FILTER_STOP
	_ticker.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_ticker.tooltip_text = Strings.TIPS.ticker
	_ticker.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			switch_tab("market"))
	U.tag(_ticker, "ticker")
	_ticker_clip = Control.new()
	_ticker_clip.clip_contents = true
	_ticker_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ticker_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker_label = RichTextLabel.new()
	_ticker_label.bbcode_enabled = true
	_ticker_label.fit_content = true
	_ticker_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_ticker_label.scroll_active = false
	_ticker_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker_label.add_theme_color_override("default_color", Palette.c.text)
	_ticker_clip.add_child(_ticker_label)
	var head := U.label("Market", "Head")
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := U.hbox([head, _ticker_clip], 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker.add_child(row)
	_ticker_clip.custom_minimum_size.y = 11
	_shell.add_child(_ticker)
	_ticker_text()


## One ticker item (desktop 2.6.0): card, collection and number, then the day's
## change in value, green with an up arrow or red with a down arrow.
func _ticker_item(it: Dictionary) -> String:
	var up: bool = it.d >= 0
	var col: Color = Palette.c.up if up else Palette.c.down
	return "%s [color=#%s]%s · %s[/color] [color=#%s]%s %s%s (%s%.1f%%)[/color]" % [it.name, Palette.c.muted.to_html(false), it.set, it.num,
		col.to_html(false), "▲" if up else "▼", "+" if up else "−", Fmt.money(absf(it.d)), "+" if up else "−", absf(it.p) * 100.0]


func _ticker_text() -> void:
	if _ticker_label == null:
		return
	var parts: Array = _ticker_items.map(func(n): return _ticker_item(n))
	var sep := "   [color=#%s]·[/color]   " % Palette.c.muted.to_html(false)
	_ticker_label.text = sep.join(parts) if parts.size() else "[color=#%s]Quiet market today[/color]" % Palette.c.muted.to_html(false)
	_ticker_label.reset_size()
	_ticker_label.size.x = _ticker_label.get_content_width() + 4
	_ticker_x = 0.0


## The day's biggest moves in card value, every card of every released set,
## worked out off the main thread once per market day. The ticker shows the
## market whether or not the player owns the cards (Nicolas, 2026-11-29).
func _ticker_step(delta: float) -> void:
	if state.is_empty() or _ticker == null or not state.get("setupDone", false):
		return
	if _ticker_job != -1 and WorkerThreadPool.is_task_completed(_ticker_job):
		WorkerThreadPool.wait_for_task_completion(_ticker_job)
		_ticker_job = -1
		_ticker_mutex.lock()
		_ticker_items = _ticker_res if _ticker_res != null else []
		_ticker_mutex.unlock()
		_ticker_text()
	if _ticker_job == -1 and int(state.day) != _ticker_day:
		_ticker_day = int(state.day)
		var ids := App.released().duplicate()
		var day := _ticker_day
		var all_sets := sets
		_ticker_job = WorkerThreadPool.add_task(func():
			var moves: Array = []
			for id in ids:
				var st: Dictionary = all_sets[id]
				for c in st.cards:
					var v := Market.market_value(st, c, day)
					var v0 := Market.market_value(st, c, day - 1)
					if v0 <= 0:
						continue
					var p := v / v0 - 1.0
					if absf(p) >= 0.005 and v >= 0.25:
						moves.append({"name": c.name, "set": st.name, "num": str(c.get("number", c.id)), "d": v - v0, "p": p})
			moves.sort_custom(func(a, b): return absf(a.p) > absf(b.p))
			_ticker_mutex.lock()
			_ticker_res = moves.slice(0, 16)
			_ticker_mutex.unlock(), false, "Ticker moves")
	var w := _ticker_clip.size.x
	var lw := _ticker_label.size.x
	if prefs.get("reduceMotion", false) or lw <= w:
		_ticker_label.position = Vector2(0, 0)
		return
	_ticker_x -= delta * 14.0
	if _ticker_x < -(lw + 40.0):
		_ticker_x = w
	_ticker_label.position = Vector2(roundf(_ticker_x), 0)


# ---------- KPI strip (desktop 2.6.0) ----------

var _kpi := {}
var _kpi_memo := {}


func _build_kpis() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Palette.box(Palette.c.surface, Palette.c.border, 1, Vector4(4, 3, 4, 3)))
	var h := U.hbox([], 4)
	p.add_child(h)
	U.tag(p, "kpis")
	_kpi.clear()
	# 2.7.0: label on top, value below, each centred in an equal share.
	for k in [["cash", "Cash"], ["today", "Today"], ["sealed", "Sealed"], ["spares", "Spares"], ["onsale", "On sale"], ["staff", "Staff"]]:
		var v := U.label("", "Strong")
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if k[0] == "cash":
			_money = v
			_money.tooltip_text = "Cash"
			_money.mouse_filter = Control.MOUSE_FILTER_PASS
		_kpi[k[0]] = v
		var l := U.label(k[1], "Muted", Strings.KPI_TIPS.get(k[0], ""))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var col := U.vbox([l, v], 1)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(col)
	return p


func _update_kpis() -> void:
	if _kpi.is_empty():
		return
	var s := state
	var L: Array = s.get("ledger", [])
	var tin := 0.0
	if L.size() and L.back().day == s.day:
		for k in L.back().in:
			tin += float(L.back().in[k])
	var sealed := 0.0
	for id in s.stock:
		sealed += float(s.stock[id])
	var key := "%s|%s|%s|%s|%s" % [s.get("_binderVer", 0), s.stats.cardsListed, s.showcase.size(), s.day, App.ui.get("priceKeep", "1")]
	if _kpi_memo.get("k") != key:
		_kpi_memo.k = key
		var n := 0.0
		var keep := float(App.ui.get("priceKeep", "1"))
		for sid in s.binder:
			var cards: Dictionary = s.binder[sid]
			for cid in cards:
				if cards[cid] > keep:
					n += cards[cid] - keep
		_kpi_memo.spares = n
	var vals := {"today": "+" + Fmt.money(tin), "sealed": Fmt.num(sealed), "spares": Fmt.num(_kpi_memo.spares),
		"onsale": "%s / %s" % [Fmt.num(s.showcase.size()), Fmt.num(Game.showcase_capacity(s))], "staff": Fmt.num(s.staff.size())}
	for k in vals:
		if _kpi[k].text != vals[k]:
			_kpi[k].text = vals[k]


# ---------- Header ----------

func _update_header() -> void:
	var nm := SaveData.shop_name(state.get("shopName"))
	if _name_label and _name_label.text != nm:
		_name_label.text = nm
	_set_money(state.money)
	_update_kpis()
	var open := Game.is_open(state)
	var t := (Market.day_label(state.day, state.firstDay) if state.get("day") != null else "") + (" · next " + Fmt.clock(Market.ms_until_next_day(Game.game_now(state, Game.now_ms()))) if open else " · closed")
	_open_btn.text = "Close shop" if open else "Open shop"
	_open_btn.theme_type_variation = "Small" if open else "Primary"
	_open_btn.tooltip_text = Strings.TIPS.closeShop if open else Strings.TIPS.openShop
	if _day.text != t:
		_day.text = t
	_awards_btn.text = "Achievements %d/%d" % [state.achievements.size(), Achievements.list(sets).size()]
	var n := unread_count()
	_news_btn.text = "News" + (" (%d)" % n if n else "")
	_news_btn.theme_type_variation = "Primary" if n else "Small"


func _set_money(target: float) -> void:
	if _shown_money < 0 or prefs.reduceMotion or absf(target - _shown_money) < 0.005:
		_shown_money = target
		_money.text = Fmt.money(target)
		return
	if _money_tw and _money_tw.is_running() and _money.get_meta("to", -1.0) == target:
		return
	if _money_tw:
		_money_tw.kill()
	_money.set_meta("to", target)
	_money_tw = create_tween()
	_money_tw.tween_method(func(v):
		_shown_money = v
		_money.text = Fmt.money(v), _shown_money, target, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)


func _sale_feedback(v: float) -> void:
	sfx("sale")
	_pending_sale += v
	if _sale_timer < 0:
		_sale_timer = 0.9


func _float_money(v: float) -> void:
	if prefs.reduceMotion or v <= 0 or _money == null:
		return
	var l := U.label("+" + Fmt.money(v), "Up")
	# 2.8.1: right after the Today value (it sat between Cash and Today).
	var at: Label = _kpi.get("today", _money)
	var f := at.get_theme_font("font")
	var w := f.get_string_size(at.text, HORIZONTAL_ALIGNMENT_LEFT, -1, at.get_theme_font_size("font_size")).x
	var x := at.global_position.x + (at.size.x + w) / 2.0 if at.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER else at.global_position.x + w
	l.position = Vector2(x + 4, at.global_position.y)
	_floaters.add_child(l)
	var tw := create_tween().set_parallel()
	tw.tween_property(l, "position:y", l.position.y + 10, 1.4)
	tw.tween_property(l, "modulate:a", 0.0, 1.4).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)


func toast(text: String) -> void:
	if _toast == null:
		return
	_toast_label.text = text
	if _toast_tw:
		_toast_tw.kill()
	_toast.reset_size()
	_toast.position.x = (size.x - _toast.size.x) / 2
	_toast_tw = create_tween()
	_toast_tw.tween_property(_toast, "modulate:a", 1.0, 0.15)
	_toast_tw.tween_interval(2.3)
	_toast_tw.tween_property(_toast, "modulate:a", 0.0, 0.4)


func sfx(name: String) -> void:
	if sound:
		sound.sfx(name)


# ---------- Tutorial ----------

func _update_tutorial() -> void:
	var t0 := PerfLog.now()
	_update_tutorial_body()
	var ms := (PerfLog.now() - t0) / 1000.0
	if ms >= 1.0:
		PerfLog.line("ui", ms, "update_tutorial")


## Runs fn with the sales still walking to the counter left out of
## stats.cardsSold, so "First sale" and the tutorial match the floor (3.0.1).
func _floor_sales_hidden(st: Dictionary, fn: Callable):
	var hide := floor_view.pending_cards() if floor_view else 0
	st.stats.cardsSold -= hide
	var out = fn.call()
	st.stats.cardsSold += hide
	return out


func _update_tutorial_body() -> void:
	var paid: bool = state.tutorial.get("bonus", false)
	state["_games"] = SetPicker.games(App.released()).size()
	var step = _floor_sales_hidden(state, func(): return Tutorial.current_step(state))
	state["_guided"] = Tutorial.guided(state)
	state["_guidedHold"] = state["_guided"] and Tutorial.check("cardsSold", state)
	if not paid and state.tutorial.get("bonus", false):
		_bonus_paid()
	if step == null or _overlay.visible:
		_tip.visible = false
		_hl.visible = false
		_hl_target = null
		_tip_step = null
		# 2.7.1: forget the shown step too, so it is set up again (with its
		# Next button wired to it) when the overlay closes.
		_tip_id = ""
		return
	var go_tab := ""
	if step.get("tab") and step.tab != _active and tab_visible(step.tab):
		go_tab = step.tab
	var key: String = step.id + "|" + go_tab
	if _tip_id != key:
		_tip_id = key
		_tip_step = step
		_tip_go = go_tab != ""
		if go_tab != "":
			_tip_title.text = step.get("title", Strings.TABS[go_tab])
			_tip_text.text = Strings.TUTORIAL_GO % _go_name(go_tab)
		else:
			_tip_title.text = step.get("title", "")
			_tip_text.text = step.text
		_tip_title.visible = _tip_title.text != ""
		_tip_next.visible = go_tab == "" and Tutorial.is_info(step)
		_tip_count.text = _core_count(step)
		_tip.reset_size()
		_hl_target = null
		var t := _tut_target(step, go_tab)
		if t and _scroll.is_ancestor_of(t):
			_scroll.ensure_control_visible(t)
	_tip.visible = true
	var target := _tut_target(step, go_tab)
	_hl_target = target
	_hl_whole = target == null and (go_tab == "" and Tutorial.is_info(step))
	_update_highlight()


## Step count of the guided intro, "3 / 22".
func _core_count(step: Dictionary) -> String:
	if not step.get("core", false):
		return ""
	var core: Array = Tutorial.data.steps.filter(func(st): return st.get("core", false))
	return "%d / %d" % [core.find(step) + 1, core.size()]


## The control a step points at: "tab:<tab>", a U.tag name, or the tab button
## when the player has to go to another tab first.
func _tut_target(step: Dictionary, go_tab: String) -> Control:
	if go_tab != "":
		return _tab_btn(go_tab)
	var sel: String = str(step.get("target", "")) if step.get("target") != null else ""
	if sel == "":
		return null
	if sel.begins_with("tab:"):
		return _tab_btn(sel.substr(4))
	var t = U.tags.get(sel)
	return t if t is Control and is_instance_valid(t) and t.is_visible_in_tree() else null


func _tutorial_next() -> void:
	if _tip_step != null:
		Tutorial.ack(state, _tip_step.id)
		_tip_id = ""
		save_game(true)
		redraw()


## Every frame: follow the target (layouts move), place the tip away from it.
func _update_highlight() -> void:
	if _hl == null or not _tip.visible:
		return
	var t := _hl_target
	var info: bool = _tip_next.visible
	if t != null and is_instance_valid(t) and t.is_visible_in_tree():
		_hl.pulse = not prefs.reduceMotion
		# Info steps, tab changes and the guided intro hold the player to the
		# step; later action steps (tours) only dim, so nothing can lock up.
		var hold: bool = info or _tip_step == null or _tip_step.get("core", false) or _tip_go
		var r := t.get_global_rect()
		# A target inside the scrolling panel is cut to the visible part, so
		# the spotlight stays right while the player scrolls (2.7.1).
		if _scroll.is_ancestor_of(t):
			r = r.intersection(_scroll.get_global_rect())
		_hl.show_hole(r, hold)
	elif _hl_whole:
		_hl.pulse = false
		_hl.show_hole(Rect2(), true)
	else:
		# Target not on screen: no spotlight, nothing blocked.
		_hl.visible = false
	_tip.reset_size()
	var w := _tip.size.x
	var h := _tip.size.y
	var y := (size.y - h) / 2.0
	if _hl.visible and _hl.has_hole:
		var r := _hl.hole
		if r.get_center().y > size.y / 2.0:
			y = maxf(4.0, r.position.y - h - 10.0)
		else:
			y = minf(size.y - h - 4.0, r.end.y + 10.0)
	_tip.position = Vector2(roundf((size.x - w) / 2.0), roundf(y))
	if not info and not _hl.visible:
		_tip.position.y = size.y - h - 6


func _bonus_paid() -> void:
	toast(Strings.TOASTS.tutorialBonus)
	sfx("coin")


func restart_tutorial() -> void:
	Tutorial.restart(state)
	_tip_id = ""
	switch_tab("shop")


# ---------- Save ----------

## The 10 s autosave writes on a worker; other saves (close, focus lost,
## Save now, export) are written before returning.
func save_game(background := false) -> void:
	if state.is_empty() or App.catching_up or not state.get("setupDone", false) or SaveData.slot == "":
		return
	var t0 := PerfLog.now()
	var ok := true
	if background:
		ok = SaveData.save_local_async(state)
		PerfLog.done("save", "autosave copy (main)", t0)
	else:
		SaveData.finish_async()
		ok = SaveData.save_local(state)
		PerfLog.done("save", "save", t0)
	if ok:
		_last_saved_ms = Time.get_ticks_msec()


func last_saved_text() -> String:
	if not _last_saved_ms:
		return ""
	return "Saved %s ago" % Fmt.duration((Time.get_ticks_msec() - _last_saved_ms) / 1000.0)


func prefs_changed() -> void:
	var t0 := PerfLog.now()
	_prefs_changed_body()
	PerfLog.done("ui", "prefs_changed", t0)


func _prefs_changed_body() -> void:
	prefs.clockOffset = Game.clock_offset
	SaveData.save_prefs(prefs)
	if sound:
		sound.set_prefs(prefs)


func export_save() -> void:
	save_game()
	var d := FileDialog.new()
	d.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.use_native_dialog = true
	d.filters = PackedStringArray(["*.json ; Save file"])
	d.current_file = "%s-%s.json" % [SaveData.shop_name(state.get("shopName")).to_lower().replace(" ", "-").validate_filename(), Time.get_date_string_from_system()]
	d.file_selected.connect(func(path):
		PerfLog.line("save", 0.0, "export")
		if SaveData.export_file(state, path):
			toast("Exported")
		else:
			message("Export failed.")
		d.queue_free())
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(560, 320))


func import_save() -> void:
	var d := FileDialog.new()
	d.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.use_native_dialog = true
	d.filters = PackedStringArray(["*.json ; Save file"])
	d.file_selected.connect(func(path):
		d.queue_free()
		_import_path(path))
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(560, 320))


func _import_path(path: String) -> void:
	var ti := PerfLog.now()
	var next = SaveData.import_file(path, sets, order)
	PerfLog.done("save", "import", ti, "failed: %s" % next if next is String else "ok")
	if next is String:
		if _shell:
			message("Import failed: " + next)
		else:
			_say("Import failed: " + next)
		return
	next.setupDone = true
	_clear_release_all()
	# 3.2.0: an imported save is a new shop in the list.
	var id := SaveData.new_slot_id()
	SaveData.write_local(JSON.stringify(SaveData.serialize(next), "", false), SaveData.meta_of(next), id)
	_start(next, id)
	toast("Save imported")


func _set_state(s: Dictionary) -> void:
	state = s
	App.state = s
	_shown_money = -1
	_last_sig = ""
	_panels.clear()
	for c in _panel_host.get_children():
		_panel_host.remove_child(c)
	floor_view.people.clear()
	_ticker_day = -999999


func _clear_release_all() -> void:
	if prefs.get("releaseAll") == null:
		return
	prefs.releaseAll = null
	prefs_changed()


func ask_reset() -> void:
	confirm_box("Erase this save and start over?", "Reset", func():
		SaveData.finish_async()
		SaveData.delete_slot(SaveData.slot)
		_clear_release_all()
		var s := Game.new_state(sets, order, Game.now_ms())
		s.shopName = state.get("shopName", "")
		Game.prepare(s, sets)
		_set_state(s)
		_active = "shop"
		_show_setup())


# ---------- Offline catch-up ----------

## Simulates the time since the last tick. Over a minute, with the overlay,
## it runs on a worker thread with a progress bar, then the summary.
func run_catch_up(now: int, show_overlay: bool, after: Callable = Callable()) -> void:
	# Time the game was closed (or asleep) holds back releases; a debug skip does not.
	var offline := not _debug_skip
	_debug_skip = false
	if not Game.is_open(state) and not Game.closed_needs_catch_up(state):
		# A closed shop with no staff waits: nothing to simulate.
		Game.pass_closed(state, now)
		if after.is_valid():
			after.call()
		return
	var seconds: float = (now - state.lastTick) / 1000.0
	if seconds < 1:
		state.lastTick = now
		if after.is_valid():
			after.call()
		return
	var total := int(floor(seconds))
	PerfLog.line("offline", 0.0, "catch-up start %ds" % total)
	LogicLog.i("offline", "catch-up start: %s (%s)" % [Fmt.duration(total), "time away" if offline else "debug skip"])
	if total > Game.CATCH_UP_FINE:
		LogicLog.begin_quiet()
		# 3.9.2: where the catch-up spends its time, written to perf.log at the end.
		Game.prof = {}
	_cu_t0 = PerfLog.now()
	_cu_before = {"money": state.money, "earned": state.stats.earned, "sold": state.stats.cardsSold,
		"opened": state.stats.boostersOpened, "bought": state.stats.boostersBought, "levels": state.stats.levelsGained}
	_cu_total = total
	_cu_done = 0
	_cu_after = after
	_cu_big = show_overlay and seconds > 60
	if not _cu_big:
		Game.catch_up_slice(state, sets, int(state.lastTick), total, 0, Time.get_ticks_usec() + 60_000_000, offline)
		_cu_done = total
		_finish_catch_up()
		return
	App.catching_up = true
	var box := _modal([U.label(Strings.OFFLINE.simulating, "Head")], 220)
	_cu_bar = U.bar("", 5)
	_cu_label = U.label("", "Muted")
	U.inner(box).add_child(_cu_bar)
	U.inner(box).add_child(_cu_label)
	_cu_thread = Thread.new()
	var from := int(state.lastTick)
	var s := state
	_cu_thread.start(func():
		var done := 0
		var slices := 0
		while done < total and App.catching_up:
			done = Game.catch_up_slice(s, sets, from, total, done, Time.get_ticks_usec() + 40_000, offline)
			_cu_done = done
			slices += 1
			if slices % 25 == 0:
				PerfLog.line("offline", 0.0, "catch-up %d / %d s" % [done, total]))


func _poll_catch_up() -> void:
	if _cu_bar:
		_cu_bar.value = _cu_done / float(maxi(1, _cu_total))
		_cu_label.text = "%s / %s" % [Fmt.duration(_cu_done), Fmt.duration(_cu_total)]
	if _cu_thread and not _cu_thread.is_alive():
		_cu_thread.wait_to_finish()
		_cu_thread = null
		App.catching_up = false
		_finish_catch_up()


func _finish_thread() -> void:
	if _cu_thread:
		App.catching_up = false
		_cu_thread.wait_to_finish()
		_cu_thread = null
		Game.prof = null


## The catch-up profile (Game.prof) in perf.log, slowest part first:
## customers, grading, staff and each routine step, done (ok) or not (skip).
func _log_catch_up_profile() -> void:
	var p = Game.prof
	Game.prof = null
	if p == null or p.is_empty():
		return
	var keys: Array = p.keys()
	keys.sort_custom(func(a, b): return p[a][0] > p[b][0])
	for k in keys:
		PerfLog.line("offline", p[k][0] / 1000.0, "catch-up part %s, %d calls" % [k, p[k][1]])


func _finish_catch_up() -> void:
	PerfLog.done("offline", "catch-up %ds" % _cu_total, _cu_t0)
	_log_catch_up_profile()
	if LogicLog.quiet:
		LogicLog.end_quiet("catch-up %s" % Fmt.duration(_cu_total))
	var r := {
		"seconds": _cu_total,
		"money": state.money - _cu_before.money,
		"earned": state.stats.earned - _cu_before.earned,
		"sold": state.stats.cardsSold - _cu_before.sold,
		"opened": state.stats.boostersOpened - _cu_before.opened,
		"bought": state.stats.boostersBought - _cu_before.bought,
		"levels": state.stats.levelsGained - _cu_before.levels,
	}
	var quiet: bool = not r.earned and not r.bought and not r.opened and not r.sold and not r.levels
	LogicLog.i("offline", "catch-up done: %s simulated, cash %+.2f, earned %s, bought %d, opened %d, sold %d, levels %d" % [Fmt.duration(r.seconds),
		r.money, LogicLog.money(r.earned), int(r.bought), int(r.opened), int(r.sold), int(r.levels)])
	if _cu_big:
		if not quiet:
			_show_offline(r)
		else:
			close_overlay()
	_cu_bar = null
	save_game()
	redraw(true)
	if _cu_after.is_valid():
		var f := _cu_after
		_cu_after = Callable()
		f.call()


func _show_offline(r: Dictionary) -> void:
	var rows := U.grid(2, [], 16)
	for item in [["Time away", Fmt.duration(r.seconds)], ["Earned", Fmt.money(r.earned)], ["Cash change", Fmt.money(r.money)],
			["Boosters bought", Fmt.num(r.bought)], ["Boosters opened", Fmt.num(r.opened)], ["Cards sold", Fmt.num(r.sold)],
			["Levels gained", Fmt.num(r.levels)]]:
		rows.add_child(U.expand(U.label(item[0], "Muted")))
		rows.add_child(U.right(U.label(item[1])))
	_modal([U.label(Strings.OFFLINE.title, "Head"), rows, U.hbox([U.grow(), U.btn("Continue", close_overlay, "Primary")])], 200)


# ---------- Overlays ----------

## Shows a centred modal box over a dim backdrop; returns the box.
func _modal(children: Array, min_w := 0, max_h := 0) -> PanelContainer:
	PerfLog.line("modal", 0.0, "open")
	_clear_overlay()
	var dim := ColorRect.new()
	dim.color = Color(0.08, 0.06, 0.04, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)
	var box := U.box(children, "Modal")
	if min_w:
		box.custom_minimum_size.x = min_w
	center.add_child(box)
	_overlay.visible = true
	_update_tutorial()
	return box


## A modal whose body scrolls when it is taller than the screen.
func _scroll_modal(head: Array, body: Control, foot: Array, w: int) -> PanelContainer:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(w, 0)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(body)
	var children := head.duplicate()
	children.append(sc)
	children.append_array(foot)
	var box := _modal(children, w)
	sc.custom_minimum_size.y = mini(int(size.y) - 90, 250)
	return box


func _clear_overlay() -> void:
	for c in _overlay.get_children():
		_overlay.remove_child(c)
		c.queue_free()


func close_overlay() -> void:
	_clear_overlay()
	_overlay.visible = false
	redraw(true)


func confirm_box(text: String, yes: String, on_yes: Callable) -> void:
	_modal([U.wrap(text, "", 200), U.hbox([U.grow(), U.btn("Cancel", close_overlay), U.btn(yes, func():
		close_overlay()
		on_yes.call(), "Danger")])], 220)


## Settings > Quit (3.2.5, Nicolas): back to the main menu or to the desktop.
func ask_quit() -> void:
	_modal([U.wrap(Strings.QUIT_ASK, "", 200), U.hbox([U.grow(), U.btn("Cancel", close_overlay),
		U.btn("Exit to menu", func():
			close_overlay()
			show_menu()),
		U.btn("Exit to desktop", quit_game, "Primary")])], 240)


func message(text: String) -> void:
	_modal([U.wrap(text, "", 200), U.hbox([U.grow(), U.btn("OK", close_overlay, "Primary")])], 220)


func _show_setup() -> void:
	var title := U.label(Strings.WELCOME_TITLE % SaveData.shop_name(state.get("shopName")), "Head")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal([title, U.gap(4), U.wrap(Strings.WELCOME, "", 260), U.gap(6), U.hbox([U.grow(), U.btn("Start", func():
		state.setupDone = true
		var now := Game.now_ms()
		state.lastTick = now
		state.createdAt = now
		Game.tick(state, sets, 0, now)
		close_overlay()
		save_game()
		redraw(true), "Primary"), U.grow()])], 280)


# ---------- News and awards ----------

func _visible_notes() -> Array:
	return news.filter(func(n): return not n.get("requires"))


func unread_count() -> int:
	var n := Game.unread_notices(state)
	for note in _visible_notes():
		if not state.newsSeen.has(note.id):
			n += 1
	return n


func _release_note(title: String):
	for n in news:
		if n.get("requires") and n.title == title:
			return n
	return null


func show_news(open_tab := "") -> void:
	_news_more = {"game": false, "updates": false}
	var seen := {}
	for id in state.newsSeen:
		seen[id] = true
	_news_unread = {"inboxRead": state.inboxRead, "seen": seen}
	var upd := 0
	for n in _visible_notes():
		if not seen.has(n.id):
			upd += 1
	_news_tab = "updates" if Game.unread_notices(state) == 0 and upd > 0 else "game"
	if open_tab in ["game", "updates"]:
		_news_tab = open_tab
	Game.mark_notices_read(state)
	for n in _visible_notes():
		if not state.newsSeen.has(n.id):
			state.newsSeen.append(n.id)
	state.flags.visited.news = true
	_render_news()
	_update_header()


func _note(title: String, meta: String, text: String, unread: bool) -> PanelContainer:
	var head := U.hbox([U.label(("● " if unread else "") + title, "Head" if unread else ""), U.grow(), U.label(meta, "Muted")])
	var p := U.box([head], "Inset")
	if text != "":
		U.inner(p).add_child(U.wrap(text, "", 300))
	return p


func _news_list(key: String, items: Array, is_unread: Callable, make: Callable, body: VBoxContainer, empty_ok := false) -> void:
	if items.is_empty():
		if not empty_ok:
			body.add_child(U.label("—", "Muted"))
		return
	var unread := items.filter(func(it): return is_unread.call(it)).size()
	var n: int = items.size() if _news_more[key] else maxi(5, unread)
	for it in items.slice(0, n):
		body.add_child(make.call(it, is_unread.call(it)))
	if items.size() > n:
		body.add_child(U.hbox([U.btn("Read more", func():
			_news_more[key] = true
			_render_news(), "Link")]))


func _render_news() -> void:
	var notes := _visible_notes()
	notes.sort_custom(func(a, b): return String(a.get("date", "")) > String(b.get("date", "")))
	var game_unread := func(n): return n.id > _news_unread.inboxRead
	var upd_unread := func(n): return not _news_unread.seen.has(n.id)
	var body := U.vbox([], 3)
	if _news_tab == "game":
		var nxt = Game.next_release(state, sets)
		var has_next: bool = nxt != null and state.get("firstDay") != null
		if has_next:
			var rn = _release_note(nxt.name + " is out")
			body.add_child(_note("Next: " + nxt.name, Market.day_label(Supply.release_day(state, nxt), state.firstDay), rn.text if rn else "", false))
		_news_list("game", state.inbox, game_unread, func(n, u):
			var extra := ""
			if n.get("kind") == "release":
				var rn = _release_note(n.text)
				extra = rn.text if rn else ""
			var text := " ".join([extra, n.get("detail", "")].filter(func(x): return x != null and x != ""))
			return _note(n.text, Market.day_label(n.day, state.firstDay) if n.get("day") else "", text, u), body, has_next)
	else:
		_news_list("updates", notes, upd_unread, func(n, u):
			var meta: String = (n.version + " · " if n.get("version") else "") + String(n.get("date", ""))
			return _note(n.title, meta, n.get("text", ""), u), body)
	var count := func(items: Array, f: Callable) -> String:
		var c := items.filter(func(x): return f.call(x)).size()
		return " (%d)" % c if c else ""
	var tabs := U.hbox([
		U.btn("Game news" + count.call(state.inbox, game_unread), func():
			_news_tab = "game"
			_render_news(), "TabOn" if _news_tab == "game" else "Tab"),
		U.btn("Updates" + count.call(notes, upd_unread), func():
			_news_tab = "updates"
			_render_news(), "TabOn" if _news_tab == "updates" else "Tab")], 1)
	_scroll_modal([U.label("News", "Head"), tabs], body, [U.hbox([U.grow(), U.btn("Done", close_overlay, "Primary")])], 340)


## A grading box that came back (3.3.0): its slabs, lowest grade first and
## the best last, like a booster's rarest card. Opening marks it seen.
func show_grades(box: Dictionary) -> void:
	var items: Array = box.items.duplicate()
	items.sort_custom(func(a, b): return a[2] < b[2])
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 4)
	var raw := 0.0
	var worth := 0.0
	for it in items:
		var st = sets.get(it[0])
		var card = st.by_id.get(it[1]) if st != null else null
		if card == null:
			continue
		var g := int(it[2])
		raw += Game.market_value(state, st, card)
		worth += Grading.slab_value(state, st, card, g)
		var cv := CardView.new()
		cv.setup(st, card, "sm")
		cv.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var cell := U.vbox([cv, U.hbox([SlabsTabScript.grade_tag(g), U.label(Grading.word(g), "Muted")], 2)], 2)
		cell.tooltip_text = "%s · %s" % [card.name, Fmt.money(Grading.slab_value(state, st, card, g))]
		flow.add_child(cell)
	var head := U.hbox([U.label("Box #%d · %s" % [box.id, Strings.SERVICE_NAMES.get(box.svc, "")], "Head"), U.grow(),
		U.label("%d slabs" % items.size(), "Muted")], 6)
	Grading.open_box(state, sets, box)
	var foot := U.hbox([U.label("Raw %s" % Fmt.money(raw), "Muted"), U.label("Slabs %s" % Fmt.money(worth), "Up", Strings.TIPS.slabValue), U.grow(),
		U.btn("Done", close_overlay),
		U.btn("To slab case", func():
			var k := Grading.box_to_case(state, sets, box)
			if k:
				sfx("coin")
				toast("%d to the slab case" % k)
			elif Grading.case_free(state) <= 0:
				toast("Slab case full")
			close_overlay()
			switch_tab("slabs"), "Primary", Strings.TIPS.toCase)], 6)
	_scroll_modal([head], flow, [foot], mini(460, int(size.x) - 28))
	sfx("tear")
	redraw(true)


func show_awards() -> void:
	var all := Achievements.list(sets)
	var got := all.filter(func(a): return state.achievements.get(a.id) != null).size()
	# 3.2.5 (Nicolas): laid out like News, the name on top and what it asks below.
	var g := U.vbox([], 3)
	for a in all:
		var day = state.achievements.get(a.id)
		var head := U.hbox([U.label(("★ " if day != null else "☆ ") + a.name, "Head" if day != null else ""), U.grow(),
			U.label(Market.day_label(day, state.firstDay) if day != null else "", "Muted")])
		g.add_child(U.box([head, U.wrap(a.desc, "Muted", 300)], "Inset"))
	_scroll_modal([U.hbox([U.label("Achievements", "Head"), U.label("%d / %d" % [got, all.size()], "Muted")])], g,
		[U.hbox([U.grow(), U.btn("Done", close_overlay, "Primary")])], 380)


# ---------- Card detail and list form ----------

func show_card(st: Dictionary, c: Dictionary) -> void:
	var t0 := PerfLog.now()
	_show_card_body(st, c)
	PerfLog.done("ui", "show_card", t0)


func _show_card_body(st: Dictionary, c: Dictionary) -> void:
	var day: int = state.day
	var hist := Market.history(st, c, day, 30)
	var now: float = hist.back()
	var have: int = int(state.binder.get(st.id, {}).get(c.id, 0))
	var cost := now * Game.MARKET_BUY_RATE
	var can_list: bool = have > 0 and state.unlocked.get("priceList", false)
	var info := U.vbox([U.label(c.name, "Head"), U.label(st.rarities[c.rarity].name + (" · " + c.number if c.number != "" else ""), "Muted"),
		U.label(st.name, "Muted"),
		U.kv("Market", U.label(Fmt.money(now))),
		U.kv("7 days", U.signed(now - hist[hist.size() - 8], Fmt.pct(now / hist[hist.size() - 8] - 1.0))),
		Spark.new().setup(hist, 150, 30),
		U.kv("In binder", U.label(str(have)))])
	info.custom_minimum_size.x = 160
	var btns := U.hbox()
	var bulk := U.hbox()
	if can_list:
		if Game.free_slots(state) > 0:
			btns.add_child(U.btn("List", func(): show_list_form(st, c), "Primary", Strings.TIPS.list))
		else:
			btns.add_child(U.label("showcase full", "Muted"))
	if have > 0:
		# 2.8.0: sell this card to the bulk buyer for a fraction of market.
		var each := now * Game.BULK_RATE
		bulk.add_child(U.btn("Bulk " + Fmt.money(each), func():
			if Game.bulk_card(state, st, c, 1) > 0:
				sfx("coin")
				show_card(st, c), "", Strings.TIPS.bulkCard))
		if have > 1:
			bulk.add_child(U.btn("Bulk all", func():
				if Game.bulk_card(state, st, c, have) > 0:
					sfx("coin")
					show_card(st, c), "", Strings.TIPS.bulkCardAll))
	if Game.set_unlocked(state, st):
		var b := U.btn("Buy " + Fmt.money(cost), func():
			if Game.buy_single(state, sets, st, c):
				sfx("coin")
				show_card(st, c), "", Strings.TIPS.single)
		b.disabled = state.money < cost
		btns.add_child(b)
	else:
		btns.add_child(U.label("locked", "Muted", Strings.TIPS.locked))
	btns.add_child(U.grow())
	btns.add_child(U.btn("Done", close_overlay))
	info.add_child(U.gap(4))
	if bulk.get_child_count():
		info.add_child(bulk)
	info.add_child(btns)
	var cv := CardTilt.new().setup(st, c)
	cv.tooltip_text = "Full size"
	cv.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	cv.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			show_card_full(st, c))
	U.tag(cv, "card-big")
	_modal([U.hbox([cv, info], 8)])


## A graded card in its slab with parallax (3.9.0): from Slabs, the slab case
## and the registry. `foot` adds buttons next to Done.
func show_slab(st: Dictionary, c: Dictionary, g: int, foot: Array = []) -> void:
	var zoom := clampf(floorf((size.y - 110.0) / 190.0 * 10.0) / 10.0, 1.0, 2.0)
	var sv: Control = preload("res://scripts/ui/slab_view.gd").new().setup(st, c, g, zoom)
	sv.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var worth := Grading.slab_value(state, st, c, g)
	var row := U.hbox([U.label(Fmt.money(worth), "Up", Strings.TIPS.slabValue), U.grow()] + foot + [U.btn("Done", close_overlay)], 6)
	_modal([U.tag(sv, "slab-big"), row])


## The card alone, as big as the window allows, with tilt and foil (2.6.0).
## A click anywhere goes back to the card detail.
func show_card_full(st: Dictionary, c: Dictionary) -> void:
	_clear_overlay()
	var dim := ColorRect.new()
	dim.color = Color(0.06, 0.05, 0.03, 0.85)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(center)
	var zoom := maxf(1.0, floorf((size.y - 16.0) / CardView.SIZES.lg.y * 10.0) / 10.0)
	center.add_child(CardTilt.new().setup(st, c, zoom))
	dim.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			show_card(st, c))
	center.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			show_card(st, c))
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	_overlay.visible = true


func _lf_reset(st: Dictionary, c: Dictionary) -> void:
	var key: String = st.id + ":" + c.id
	if _lf.key != key:
		_lf = {"key": key, "n": 1, "price": Game.tag_price(Game.market_value(state, st, c), 0)}


func _lf_max(st: Dictionary, c: Dictionary) -> int:
	return mini(int(state.binder.get(st.id, {}).get(c.id, 0)), Game.free_slots(state))


func show_list_form(st: Dictionary, c: Dictionary) -> void:
	var t0 := PerfLog.now()
	_show_list_form_body(st, c)
	PerfLog.done("ui", "show_list_form", t0)


func _show_list_form_body(st: Dictionary, c: Dictionary) -> void:
	_lf_reset(st, c)
	var now := Game.market_value(state, st, c)
	var have: int = int(state.binder.get(st.id, {}).get(c.id, 0))
	var mx := _lf_max(st, c)
	_lf.n = maxi(1, mini(_lf.n, maxi(mx, 1)))
	var qty := LineEdit.new()
	qty.keep_editing_on_text_submit = true # 2.8.0: Enter keeps typing
	qty.text = str(_lf.n)
	qty.custom_minimum_size.x = 36
	var price := LineEdit.new()
	price.keep_editing_on_text_submit = true # 2.8.0: Enter keeps typing
	price.text = "%.2f" % _lf.price
	price.custom_minimum_size.x = 50
	var off := U.label("", "Muted", Strings.TIPS.customers)
	var total := U.label("")
	var list_btn := U.btn("List", func(): _list_card(st, c, false), "Primary")
	var upd := func():
		off.text = ("market" if _lf.price == Game.tag_price(now, 0) else Fmt.pct(_lf.price / now - 1.0)) if _lf.price else ""
		off.theme_type_variation = "Down" if _lf.price > now * 1.1 else "Muted"
		total.text = Fmt.money(_lf.n * _lf.price)
		list_btn.text = "List %d" % _lf.n
		list_btn.disabled = not (_lf.n > 0 and _lf.price > 0 and mx > 0)
	qty.text_changed.connect(func(t):
		var v := int(t) if t.is_valid_int() else 0
		_lf.n = mini(v, mx) if v > 0 else 0
		upd.call())
	price.text_changed.connect(func(t):
		var v := roundf(float(t) * 100.0) / 100.0 if t.is_valid_float() else 0.0
		_lf.price = v if v > 0 else 0.0
		upd.call())
	var set_n := func(n: int):
		_lf.n = maxi(1, mini(n, maxi(mx, 1)))
		qty.text = str(_lf.n)
		upd.call()
	var info := U.vbox([U.label(c.name, "Head"), U.kv("Market", U.label(Fmt.money(now))), U.kv("In binder", U.label(str(have))),
		U.hbox([U.label("Quantity", "Muted"), U.grow(), U.small("−", func(): set_n.call(_lf.n - 1)), qty,
			U.small("+", func(): set_n.call(_lf.n + 1)), U.small("Max", func(): set_n.call(mx), Strings.TIPS.listMax)]),
		U.hbox([U.label("Price", "Muted"), U.grow(), off, price, U.small("Market", func():
			_lf.price = Game.tag_price(now, 0)
			price.text = "%.2f" % _lf.price
			upd.call())]),
		U.kv("Total", total),
		U.gap(4),
		U.hbox([U.btn("Back", func(): show_card(st, c)), U.grow(), list_btn])])
	info.custom_minimum_size.x = 190
	upd.call()
	_modal([U.hbox([CardView.new().setup(st, c, "lg"), info], 8)])


func _list_card(st: Dictionary, c: Dictionary, confirmed: bool, n := 0, p := 0.0) -> void:
	var have: int = int(state.binder.get(st.id, {}).get(c.id, 0))
	if not confirmed:
		n = mini(mini(_lf.n, have), Game.free_slots(state))
		p = _lf.price
	if not (n > 0) or not (p > 0):
		return
	if not confirmed and n >= have:
		var nn := n
		var pp := p
		_modal([U.label("List your last %s?" % c.name), U.hbox([U.grow(), U.btn("Cancel", func(): show_card(st, c)),
			U.btn("List", func(): _list_card(st, c, true, nn, pp), "Primary")])], 200)
		return
	if Game.list_card(state, st, c, n, p):
		sfx("click")
		show_card(st, c)


# ---------- Opening ----------

func open_one(st: Dictionary) -> void:
	var t0 := PerfLog.now()
	_open_one_body(st)
	PerfLog.done("ui", "open_one", t0)


func _open_one_body(st: Dictionary) -> void:
	var res = Game.open_booster(state, sets, st)
	if res == null:
		close_overlay()
		return
	_clear_overlay()
	_overlay.visible = true
	if prefs.get("skipOpening", false):
		sfx("tear")
		_opening_summary(st, res)
		_update_tutorial()
		return
	var op := Opening.new().setup(st, res)
	op.finished.connect(func(): _opening_summary(st, res))
	_overlay.add_child(op)
	_update_tutorial()


func _opening_summary(st: Dictionary, res: Array) -> void:
	var total := 0.0
	for r in res:
		total += Game.market_value(state, st, r.card)
	var grid := HFlowContainer.new()
	grid.custom_minimum_size.x = 330
	var rev := res.duplicate()
	rev.reverse()
	for r in rev:
		var cv := CardView.new()
		cv.is_new = r.isNew
		grid.add_child(cv.setup(st, r.card, "md"))
	var again := U.btn("Open another", func(): open_one(st))
	again.disabled = not (float(state.stock.get(st.id, 0)) > 0)
	_modal([grid, U.hbox([U.label("Value"), U.label(Fmt.money(total), "Head"), U.grow(), again, U.btn("Done", close_overlay, "Primary")])])


## Grouped results for Open 10 / 100 / all: rarest first, with count and NEW.
func show_bulk_result(st: Dictionary, result: Array) -> void:
	var t0 := PerfLog.now()
	_show_bulk_result_body(st, result)
	PerfLog.done("ui", "show_bulk_result", t0)


func _show_bulk_result_body(st: Dictionary, result: Array) -> void:
	var groups := {}
	var list: Array = []
	for r in result:
		var id: String = r.card.id
		if not groups.has(id):
			groups[id] = {"card": r.card, "n": 0, "isNew": false}
			list.append(groups[id])
		groups[id].n += 1
		groups[id].isNew = groups[id].isNew or r.isNew
	list.sort_custom(func(a, b):
		var ra: int = st.rarities[a.card.rarity].rank
		var rb: int = st.rarities[b.card.rarity].rank
		if ra != rb:
			return ra > rb
		return Game.market_value(state, st, a.card) > Game.market_value(state, st, b.card))
	var total := 0.0
	for r in result:
		total += Game.market_value(state, st, r.card)
	var per := 0
	for s in st.booster.slots:
		per += int(s.count)
	var packs := int(round(result.size() / float(maxi(1, per))))
	var new_count := list.filter(func(g): return g.isNew).size()
	var grid := HFlowContainer.new()
	for g in list:
		var cv := CardView.new()
		cv.is_new = g.isNew
		cv.setup(st, g.card, "sm")
		if g.n > 1:
			cv.count = g.n
		grid.add_child(U.vbox([cv, U.hbox([U.rarity_tag(st, g.card), U.label(Fmt.money(Game.market_value(state, st, g.card) * g.n), "Muted")], 1)], 1))
	var title := "%d boosters · %d cards%s" % [packs, result.size(), " · %d new" % new_count if new_count else ""]
	_scroll_modal([U.label(title, "Head")], grid, [U.hbox([U.label("Value"), U.label(Fmt.money(total), "Head"), U.grow(),
		U.btn("Done", close_overlay, "Primary")])], 420)


# ---------- Actions ----------

## Runs a rules action, plays its sound when it went through, and refreshes.
func act(fn: Callable, sound_name := "") -> void:
	var t0 := PerfLog.now()
	var r = fn.call()
	PerfLog.done("act", "rules", t0)
	if sound_name != "" and r != null and JS.truthy(r):
		sfx(sound_name)
	redraw()


func act_buy(st: Dictionary, n: int) -> void:
	if Game.buy_boosters(state, st, n if n > 0 else 1_000_000_000):
		sfx("coin")
	redraw()


func act_open(st: Dictionary, n: int) -> void:
	var have := int(state.stock.get(st.id, 0))
	if have <= 0:
		return
	if n == 1:
		open_one(st)
		return
	var k := have if n == 0 else mini(have, n)
	var res := Game.open_boosters(state, sets, st, k)
	sfx("tear")
	show_bulk_result(st, res)


func act_price() -> void:
	var q: String = App.ui.priceQty
	var keep := float(App.ui.priceKeep)
	if Game.price_spares(state, sets, 1_000_000_000 if q == "all" else maxi(1, int(q)), float(App.ui.priceLevel), keep):
		sfx("click")
	if Game.free_slots(state) <= 0 and Game.spares(state, sets, keep).size():
		toast(Strings.TOASTS.showcaseFull)
	redraw()


func act_bulk() -> void:
	var r := Game.sell_bulk(state, sets, float(App.ui.priceKeep))
	if r.n:
		sfx("coin")
	redraw()


func ask_fire(e: Dictionary) -> void:
	if not Game.can_fire(state, e):
		return
	confirm_box("Fire %s for %s?" % [e.name, Fmt.money(Game.severance(state, e))], "Fire", func():
		Game.fire(state, e)
		redraw(true))


## Saves from before v9 start closed, once their time away is simulated.
func _close_migrated() -> void:
	if SaveData.closed_on_load:
		SaveData.closed_on_load = false
		Game.set_open(state, false)
		save_game()
		redraw(true)


func toggle_shop() -> void:
	if App.catching_up:
		return
	var now := Game.now_ms()
	# Settle the time so far under the current state before switching.
	var dt: float = (now - state.lastTick) / 1000.0
	if dt > 0 and dt <= LIVE_MAX_DT:
		Game.tick(state, sets, dt, now)
	elif not Game.is_open(state):
		Game.pass_closed(state, now)
	Game.set_open(state, not Game.is_open(state))
	save_game()
	redraw(true)


func debug_skip(days: int) -> void:
	if App.catching_up:
		return
	var ms := DebugTools.ms_to_next_set(state, sets, Game.game_now(state, Game.now_ms())) if days < 0 else days * Market.DAY_MS
	if ms <= 0:
		return
	Game.set_open(state, true)
	Game.clock_offset += ms
	prefs_changed()
	_debug_skip = true
	_loop()
	_debug_skip = false
