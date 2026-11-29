class_name Foil
extends RefCounted
## Rarity foil for the big card (card_foil.gdshader, docs/desktop/foil.md).
## Each rarity names its foil in the collection JSON ("foil", GameData):
## holo foils only the artwork window, sheen adds a faint sheen, full covers the
## whole card, gold is the fancy one. Artwork windows per card come from
## data/foil_rects.json (tools/foil_rects.py) or, for a collection pack, from
## its collections/<id>.foil.json.

const MODES := {"holo": 1, "sheen": 2, "full": 3, "gold": 4}
const DEFAULT_RECT := [0.09, 0.12, 0.81, 0.40]

static var _rects = null


## Foil mode of a rarity key named before the "foil" field (old data, tests).
static func mode_of(rarity: String) -> int:
	return MODES.get(GameData.LEGACY_FOIL.get(rarity, ""), 0)


## Foil mode of a card in its collection.
static func mode_for(s: Dictionary, c: Dictionary) -> int:
	var r = s.get("rarities", {}).get(c.get("rarity"))
	return MODES.get(r.get("foil", ""), 0) if r is Dictionary else 0


## Artwork window of a card in UV (x, y, w, h); the set's first card, then a
## default, when the card is missing from the file.
static func rect_of(set_id: String, card_id: String) -> Array:
	if _rects == null:
		_rects = GameData.read_json("res://data/foil_rects.json")
		if not _rects is Dictionary:
			_rects = {}
	if not _rects.has(set_id):
		var own = GameData.read_json(CollectionPacks.foil_path(set_id)) if FileAccess.file_exists(CollectionPacks.foil_path(set_id)) else null
		_rects[set_id] = own if own is Dictionary else {}
	var rs: Dictionary = _rects.get(set_id, {})
	if rs.has(card_id):
		return rs[card_id]
	return rs.values()[0] if rs.size() else DEFAULT_RECT


## A material for the card scan, or null when the rarity has no foil.
static func material_for(s: Dictionary, c: Dictionary) -> ShaderMaterial:
	var mode := mode_for(s, c)
	if mode == 0 or c.get("image", "") == "":
		return null
	var r := rect_of(s.id, c.id)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/card_foil.gdshader")
	mat.set_shader_parameter("mode", mode)
	mat.set_shader_parameter("art_rect", Vector4(r[0], r[1], r[2], r[3]))
	mat.set_shader_parameter("grid", CardView.SIZES.lg)
	return mat
