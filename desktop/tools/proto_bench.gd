extends SceneTree
## Measures native/src/proto.cpp on a save (prototype, not shipped).


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var data := GameData.load_collections()
	var sets: Dictionary = data.sets
	var state = SaveData.restore(GameData.read_json(args[0]), sets, data.order)
	Game.prepare(state, sets)
	print(Game.native.proto_run(state, sets, int(args[1])))
	quit(0)
