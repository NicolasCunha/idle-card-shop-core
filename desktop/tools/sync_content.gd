extends SceneTree
## Copies the game data from the repo root into res://content/ before an
## export: data/*.json, and an empty collections.json. Collections are not
## part of the build since 3.0.0: the player downloads them as collection packs
## (docs/sdd/collection-packs.md).
## godot --headless --path desktop --script res://tools/sync_content.gd


func _initialize() -> void:
	var src := ProjectSettings.globalize_path("res://").path_join("..").simplify_path() + "/"
	var dst := ProjectSettings.globalize_path("res://content/")
	DirAccess.make_dir_recursive_absolute(dst + "data")
	var list := FileAccess.open(dst + "collections.json", FileAccess.WRITE)
	list.store_string('{"collections": []}')
	list.close()
	var files := []
	for f in DirAccess.get_files_at(src + "data"):
		if f.ends_with(".json"):
			files.append("data/" + f)
	var n := 0
	for f in files:
		if DirAccess.copy_absolute(src + f, dst + f) == OK:
			n += 1
		else:
			printerr("could not copy " + f)
	print("content: %d files copied" % n)
	quit(0 if n == files.size() else 1)
