extends SceneTree
## Loads every script so parse errors show up headless (godot --headless --path desktop --script res://tests/check_scripts.gd).
func _init() -> void:
	var bad := 0
	for dir in ["res://scripts", "res://scripts/core", "res://scripts/ui", "res://scripts/ui/tabs"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				var s = load(dir + "/" + f)
				if s == null or not s.can_instantiate():
					print("BAD ", dir, "/", f)
					bad += 1
	print("checked, bad=", bad)
	quit(bad)
