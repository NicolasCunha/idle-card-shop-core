class_name CollectionPacks
extends RefCounted
## Collection packs (docs/sdd/collection-packs.md): one zip per collection,
## installed in user://collections/<id>.zip. A pack holds
## collections/<id>.json, images/<id>/<file> and, optionally,
## collections/<id>.foil.json (artwork windows for the foil). Mounted packs
## appear at res://collections/ and res://images/, so the image paths in the
## collection JSON stay as they are, relative to res://.

const DIR := "user://collections/"
const IMAGE_ROOT := "res://"
const STATE_FILE := "state.json"
## Sources a new install starts with: GitHub repos whose latest release has a
## catalog.json (docs/sdd/collection-packs.md).
const DEFAULT_SOURCES := ["NicolasCunha/idle-card-shop-pokemon-cdn"]

static var dir_override := "" # tests
static var _mounted := {} # absolute zip path -> true


static func dir() -> String:
	if dir_override != "":
		return dir_override
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--collections-dir="):
			return a.trim_prefix("--collections-dir=")
	return DIR


static func json_path(id: String) -> String:
	return "res://collections/%s.json" % id


static func foil_path(id: String) -> String:
	return "res://collections/%s.foil.json" % id


## This device's collections: {sources: [repo], installed: {id: {file, sha256,
## size, name, source, rank}}}. rank = source index x 1000 + catalog order,
## the release order. A device file, never part of the save.
static func load_state() -> Dictionary:
	var path := dir().path_join(STATE_FILE)
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var st: Dictionary = raw if raw is Dictionary else {}
	if not st.get("sources") is Array or st.sources.is_empty():
		st.sources = DEFAULT_SOURCES.duplicate()
	if not st.get("installed") is Dictionary:
		st.installed = {}
	return st


static func save_state(st: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir()))
	var f := FileAccess.open(dir().path_join(STATE_FILE), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(st, " "))
	return true


## Ids of the zips in the packs folder.
static func zip_ids() -> Array:
	var d := dir()
	var ids := []
	if DirAccess.dir_exists_absolute(d):
		for f in DirAccess.get_files_at(d):
			if String(f).ends_with(".zip"):
				ids.append(String(f).get_basename())
	return ids


## Mounts every installed pack and returns the JSON path of each, in release
## order (rank in the state file), then any other zip by file name. A zip
## without its collection JSON is skipped with a warning.
static func mount_installed() -> Array:
	var d := dir()
	if not DirAccess.dir_exists_absolute(d):
		return []
	var inst: Dictionary = load_state().installed
	var ids := zip_ids()
	ids.sort_custom(func(a, b):
		var ra: float = float(inst[a].get("rank", 1e9)) if inst.get(a) is Dictionary else 1e9
		var rb: float = float(inst[b].get("rank", 1e9)) if inst.get(b) is Dictionary else 1e9
		return ra < rb or (ra == rb and a < b))
	var paths := []
	for id in ids:
		var f: String = id + ".zip"
		var p := ProjectSettings.globalize_path(d.path_join(f))
		var stamp := FileAccess.get_modified_time(p)
		if _mounted.get(p) != stamp: # new, or replaced by an update
			if not ProjectSettings.load_resource_pack(p, true):
				push_warning("Could not mount collection pack " + f)
				continue
			_mounted[p] = stamp
		if FileAccess.file_exists(json_path(id)):
			paths.append(json_path(id))
		else:
			push_warning("Collection pack %s has no %s" % [f, json_path(id)])
	return paths
