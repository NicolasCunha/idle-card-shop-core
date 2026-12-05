class_name CollectionPicker
extends VBoxContainer
## Collections screen (docs/sdd/collection-packs.md): lists the collections of
## every source (a GitHub repo whose latest release has catalog.json), lets the
## player pick which to have, downloads the picked packs into
## user://collections/ (checked against the catalog's SHA-256) and deletes the
## ones taken off, after a confirm. Installed packs with a new checksum in the
## catalog are updated. Emits finished(changed) when the player is done; the
## game then restarts to load the new set of collections.

signal finished(changed: bool)

const API := "https://api.github.com/repos/%s/releases/latest"
const HEADERS := ["Accept: application/vnd.github+json", "User-Agent: IdleCardShop"]

## Picks every listed collection the first time (a save from before 3.0 uses
## them all); otherwise only the first one.
var preselect_all := false
## Shows Cancel (opened from Settings) instead of nothing (first start).
var can_cancel := false

var _st := {} # CollectionPacks.load_state()
var _catalogs: Array = [] # [{repo, name, items: [catalog entry + url]}], in source order
var _want := {} # id -> bool
var _http: HTTPRequest
var _src_i := 0
var _list: VBoxContainer
var _status: Label
var _bar: ProgressBar
var _go: Button
var _foot: HBoxContainer
var _queue: Array = [] # catalog entries to download
var _total := 0
var _done_bytes := 0
var _cur = null
var _changed := false
var _busy := false


func _ready() -> void:
	add_theme_constant_override("separation", 4)
	custom_minimum_size.x = 300
	_st = CollectionPacks.load_state()
	var title := U.label("Collections", "Head")
	add_child(title)
	_status = U.label("", "Muted")
	add_child(_status)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(300, 190)
	_list = U.vbox([], 1)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	add_child(sc)
	var src := U.edit("", func(_t): pass, 150, "owner/repo")
	add_child(U.hbox([U.label("Source"), src, U.small("Add", func(): _add_source(src.text.strip_edges()), Strings.TIPS.addSource)]))
	_bar = U.bar("", 3)
	_bar.visible = false
	add_child(_bar)
	_go = U.btn("Play", _apply, "Primary")
	_foot = U.hbox([U.grow()])
	if can_cancel:
		_foot.add_child(U.btn("Cancel", func(): if not _busy: finished.emit(false)))
	_foot.add_child(_go)
	add_child(_foot)
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.timeout = 10.0
	add_child(_http)
	_fetch_all()


func _process(_d: float) -> void:
	if _bar.visible and _total > 0 and _cur != null:
		_bar.value = float(_done_bytes + maxi(0, _http.get_downloaded_bytes())) / _total


# ---------- Catalogs ----------

func _fetch_all() -> void:
	_catalogs.clear()
	_src_i = 0
	_status.text = "Loading list"
	_go.disabled = true
	_fetch_next()


func _fetch_next() -> void:
	if _src_i >= _st.sources.size():
		_render()
		return
	var repo: String = _st.sources[_src_i]
	_http.request_completed.connect(func(r, c, _h, b): _on_release(repo, r, c, b), CONNECT_ONE_SHOT)
	if _http.request(API % repo, HEADERS) != OK:
		_skip_source(repo)


func _skip_source(repo: String) -> void:
	push_warning("Collections: no catalog from " + repo)
	_src_i += 1
	_fetch_next()


func _on_release(repo: String, result: int, code: int, body: PackedByteArray) -> void:
	var rel = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
	if not rel is Dictionary:
		_skip_source(repo)
		return
	var assets := {}
	for a in rel.get("assets", []):
		assets[a.name] = a.browser_download_url
	if not assets.has("catalog.json"):
		_skip_source(repo)
		return
	_http.request_completed.connect(func(r, c, _h, b): _on_catalog(repo, assets, r, c, b), CONNECT_ONE_SHOT)
	if _http.request(assets["catalog.json"], ["User-Agent: IdleCardShop"]) != OK:
		_skip_source(repo)


func _on_catalog(repo: String, assets: Dictionary, result: int, code: int, body: PackedByteArray) -> void:
	var cat = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
	if not cat is Dictionary or not cat.get("collections") is Array:
		_skip_source(repo)
		return
	var items := []
	for e in cat.collections:
		if e is Dictionary and e.get("id") and assets.has(e.get("file", "")):
			var it: Dictionary = e.duplicate()
			it.url = assets[e.file]
			it.source = repo
			it.rank = _src_i * 1000 + int(e.get("order", 0))
			items.append(it)
	var src: Dictionary = cat.get("source") if cat.get("source") is Dictionary else {}
	_catalogs.append({"repo": repo, "name": str(src.get("name", repo)), "items": items})
	_src_i += 1
	_fetch_next()


func _add_source(repo: String) -> void:
	if _busy or repo.count("/") != 1 or repo in _st.sources:
		return
	_st.sources.append(repo)
	CollectionPacks.save_state(_st)
	_fetch_all()


# ---------- List ----------

func _render() -> void:
	for c in _list.get_children():
		c.queue_free()
	var installed: Dictionary = _st.installed
	var first := installed.is_empty() and _want.is_empty()
	var n := 0
	for cat in _catalogs:
		_list.add_child(U.label(cat.name, "Head"))
		for it in cat.items:
			if not _want.has(it.id):
				_want[it.id] = installed.has(it.id) or (first and (preselect_all or n == 0))
			n += 1
			var tag := ""
			if installed.has(it.id) and installed[it.id].get("sha256") != it.sha256:
				tag = " · update"
			var id: String = it.id
			_list.add_child(U.pick(("✓ " if _want[id] else "   ") + str(it.name) + tag, _mb(int(it.size)), _want[id], func():
				if _busy:
					return
				_want[id] = not _want[id]
				_render()))
	# Installed packs no source lists any more stay as they are.
	for id in installed:
		if not _listed(id):
			_list.add_child(U.label("%s · no source" % installed[id].get("name", id), "Muted"))
	_status.text = "" if _catalogs.size() else "offline"
	_update_go()


func _listed(id: String) -> bool:
	for cat in _catalogs:
		for it in cat.items:
			if it.id == id:
				return true
	return false


func _plan() -> Dictionary:
	var down := []
	var drop := []
	var installed: Dictionary = _st.installed
	for cat in _catalogs:
		for it in cat.items:
			var have: bool = installed.has(it.id) and FileAccess.file_exists(CollectionPacks.dir().path_join(it.file))
			if _want.get(it.id, false) and (not have or installed[it.id].get("sha256") != it.sha256):
				down.append(it)
			elif not _want.get(it.id, false) and installed.has(it.id):
				drop.append(it)
	return {"down": down, "drop": drop}


func _update_go() -> void:
	var p := _plan()
	var bytes := 0
	for it in p.down:
		bytes += int(it.size)
	var kept := 0
	for id in _want:
		if _want[id]:
			kept += 1
	for id in _st.installed:
		if not _listed(id):
			kept += 1
	if p.down.size():
		_go.text = "Download %d · %s" % [p.down.size(), _mb(bytes)]
	elif p.drop.size():
		_go.text = "Remove %d" % p.drop.size()
	else:
		_go.text = "Play" if not can_cancel else "Done"
	# 3.9.2: the list is in, so the button works again. 3.2.0 dropped the line
	# that enabled it after "Loading list", so a new player could not download.
	_go.disabled = _busy
	# 3.2.0: none is allowed; the game then has only the test set.
	if kept == 0:
		_status.text = "test set only" if _catalogs.size() else "offline"


static func _mb(bytes: int) -> String:
	return "%.1f MB" % (bytes / 1048576.0)


# ---------- Apply ----------

func _apply() -> void:
	if _busy:
		return
	var p := _plan()
	if p.drop.size():
		var names := ", ".join(p.drop.map(func(it): return str(it.name)))
		# 3.2.0: name every save that holds cards of them (Nicolas, 2026-11-30).
		var users := {}
		for it in p.drop:
			for m in SaveData.slots_using(str(it.id)):
				users[SaveData.shop_name(m.get("name"))] = true
		var text := "Remove %s?" % names
		if users.size():
			text += "\nUsed by %s.\nTheir cards, stock and supply are deleted." % ", ".join(users.keys())
		_confirm(text, func(): _run(p))
	else:
		_run(p)


## Inline confirm in place of the footer.
func _confirm(text: String, on_yes: Callable) -> void:
	_foot.visible = false
	var row := U.vbox([U.wrap(text, "", 280)])
	var yes := U.btn("Remove", func():
		row.queue_free()
		_foot.visible = true
		on_yes.call(), "Danger")
	var no := U.btn("Keep", func():
		row.queue_free()
		_foot.visible = true)
	row.add_child(U.hbox([U.grow(), no, yes]))
	add_child(row)


func _run(p: Dictionary) -> void:
	_busy = true
	for it in p.drop:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CollectionPacks.dir().path_join(it.file)))
		_st.installed.erase(it.id)
		_changed = true
	CollectionPacks.save_state(_st)
	_queue = p.down.duplicate()
	_total = 0
	for it in _queue:
		_total += int(it.size)
	_done_bytes = 0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CollectionPacks.dir()))
	_next()


func _next() -> void:
	if _queue.is_empty():
		_cur = null
		_bar.visible = false
		_busy = false
		finished.emit(_changed)
		return
	_cur = _queue.pop_front()
	_status.text = str(_cur.name)
	_bar.visible = true
	_go.disabled = true
	_http.timeout = 0.0
	_http.download_file = CollectionPacks.dir().path_join(_cur.file) + ".part"
	_http.request_completed.connect(_on_file, CONNECT_ONE_SHOT)
	if _http.request(_cur.url, ["User-Agent: IdleCardShop"]) != OK:
		_fail()


func _on_file(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	var part: String = CollectionPacks.dir().path_join(_cur.file) + ".part"
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or FileAccess.get_sha256(part) != _cur.sha256:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(part))
		_fail()
		return
	var dest := ProjectSettings.globalize_path(CollectionPacks.dir().path_join(_cur.file))
	DirAccess.remove_absolute(dest)
	DirAccess.rename_absolute(ProjectSettings.globalize_path(part), dest)
	_st.installed[_cur.id] = {"file": _cur.file, "sha256": _cur.sha256, "size": int(_cur.size), "name": str(_cur.name),
		"source": _cur.source, "rank": int(_cur.rank), "releaseDate": _cur.get("releaseDate")}
	CollectionPacks.save_state(_st)
	_changed = true
	_done_bytes += int(_cur.size)
	_next()


## A download failed: keep what is done, let the player try again.
func _fail() -> void:
	_cur = null
	_queue.clear()
	_bar.visible = false
	_busy = false
	_status.text = "download failed"
	_go.disabled = false
	_update_go()
	_go.text = "Retry · " + _go.text
