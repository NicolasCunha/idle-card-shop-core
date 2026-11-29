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


## Mounts every installed pack and returns the JSON path of each, in file name
## order. A zip without its collection JSON is skipped with a warning.
static func mount_installed() -> Array:
	var d := dir()
	if not DirAccess.dir_exists_absolute(d):
		return []
	var files := Array(DirAccess.get_files_at(d))
	files.sort()
	var paths := []
	for f in files:
		if not String(f).ends_with(".zip"):
			continue
		var id := String(f).get_basename()
		var p := ProjectSettings.globalize_path(d.path_join(String(f)))
		if not _mounted.has(p):
			if not ProjectSettings.load_resource_pack(p, true):
				push_warning("Could not mount collection pack " + f)
				continue
			_mounted[p] = true
		if FileAccess.file_exists(json_path(id)):
			paths.append(json_path(id))
		else:
			push_warning("Collection pack %s has no %s" % [f, json_path(id)])
	return paths
