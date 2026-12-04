extends Control
## A graded card in its slab (desktop 3.9.0; 3.9.1 Nicolas 2026-12-04: the
## whole slab turns as one object, like a slab held in the hand). The slab
## (clear grey plastic, a dark label with the grade, the card in its well) is
## drawn once into a SubViewport and shown through card_tilt.gdshader, so case,
## label and card tilt together toward the mouse. Inside, the card sits a
## little deeper than the plastic: it shifts against the case (parallax) and a
## shine slides over the front. Reduce motion: still.

const RS := 4 # render scale of the viewport
const FOLLOW := 8.0
const M := 8 # plastic around the card
const LABEL_H := 30
const GAP := 6
const DEPTH := 2.0 # card shift against the case at full tilt, base px
const SHINE := 40.0

var _tilt := Vector2.ZERO
var _vp: SubViewport
var _mat: ShaderMaterial
var _foil: ShaderMaterial
var _foil_mode := 0
var _scan: CardView
var _over: CardView
var _card_at := Vector2.ZERO
var _shine: TextureRect
var _shine_at := Vector2.ZERO
var _face: TextureRect


class SlabFace extends Control:
	var st: Dictionary
	var card: Dictionary
	var g := 10

	func _draw() -> void:
		var font := Palette.pixel_font()
		var w := size.x
		var csz: Vector2 = CardView.SIZES.lg
		# Case: clear grey plastic with a light rim and an inner edge.
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.58, 0.62, 0.66, 0.78))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.86, 0.89, 0.92, 0.95), false, 1)
		draw_rect(Rect2(Vector2(2, 2), size - Vector2(4, 4)), Color(1, 1, 1, 0.22), false, 1)
		# Label: dark, the shop's mark, name and set, the grade big on the right.
		var lr := Rect2(4, 4, w - 8, LABEL_H - 2)
		draw_rect(lr, Color(0.11, 0.11, 0.12))
		var mark := Rect2(lr.position + Vector2(3, 3), Vector2(20, lr.size.y - 6))
		draw_rect(mark, Palette.c.accent)
		_text(font, "ICS", mark.position + Vector2(mark.size.x * 0.5, mark.size.y * 0.5 + 3), 9, Palette.c.accent_text, true)
		# Top row: name, the grade big on the right. Bottom row: set and
		# number, the grade's word on the right.
		var x := mark.end.x + 4
		var right := lr.end.x - 3
		var num := str(g)
		var nw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		_text(font, num, Vector2(right - nw, lr.position.y + 15), 18, Color(1, 1, 1))
		_text(font, _fit(font, card.name, right - nw - 4 - x, 9), Vector2(x, lr.position.y + 12), 9, Color(0.96, 0.96, 0.96))
		var word := Grading.word(g)
		var ww := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		_text(font, word, Vector2(right - ww, lr.position.y + 24), 9, Color(0.85, 0.85, 0.88))
		var no := " " + String(card.get("number", "")).split("/")[0]
		var room := right - ww - 4 - x - font.get_string_size(no, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		_text(font, _fit(font, st.name, room, 9) + no, Vector2(x, lr.position.y + 24), 9, Color(0.66, 0.67, 0.7))
		# Well: the recess the card sits in.
		var well := Rect2(Vector2(M - 3, LABEL_H + GAP - 3), csz + Vector2(6, 6))
		draw_rect(well, Color(0.30, 0.33, 0.37, 0.75))
		draw_rect(well, Color(1, 1, 1, 0.25), false, 1)

	func _fit(font: Font, t: String, max_w: float, fs: int) -> String:
		while t.length() > 1 and font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > max_w:
			t = t.substr(0, t.length() - 1)
		return t

	func _text(font: Font, t: String, p: Vector2, fs: int, col: Color, center := false, max_w := -1.0) -> void:
		if center:
			if max_w > 0:
				t = _fit(font, t, max_w, fs)
			p.x -= font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5
		draw_string(font, p.round(), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func setup(st: Dictionary, card: Dictionary, g: int, zoom := 1.0) -> Control:
	var csz: Vector2 = CardView.SIZES.lg
	var base := Vector2(csz.x + M * 2, LABEL_H + GAP + csz.y + M)
	var sz := (base * zoom).round()
	var rs: float = RS * zoom
	custom_minimum_size = sz
	mouse_filter = Control.MOUSE_FILTER_PASS
	_vp = SubViewport.new()
	_vp.transparent_bg = true
	_vp.size = Vector2i(base * rs)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var root := SlabFace.new()
	root.st = st
	root.card = card
	root.g = g
	root.size = base
	root.scale = Vector2.ONE * rs
	_vp.add_child(root)
	_card_at = Vector2(M, LABEL_H + GAP)
	_scan = CardView.new().setup(st, card, "lg")
	_scan.part = "scan"
	_foil = Foil.material_for(st, card)
	if _foil:
		_foil_mode = Foil.mode_for(st, card)
		_scan.material = _foil
	_over = CardView.new().setup(st, card, "lg")
	_over.part = "overlay"
	for v in [_scan, _over]:
		v.size = csz
		v.position = _card_at
		root.add_child(v)
	# Shine on the front plastic, over the whole slab.
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0))
	grad.set_color(1, Color(1, 1, 1, 0))
	grad.add_point(0.5, Color(1, 1, 1, 0.20))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(1, 1)
	tex.width = 64
	tex.height = 64
	_shine = TextureRect.new()
	_shine.texture = tex
	_shine.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shine.stretch_mode = TextureRect.STRETCH_SCALE
	_shine.size = base + Vector2.ONE * SHINE * 2
	_shine_at = -Vector2.ONE * SHINE
	_shine.position = _shine_at
	root.add_child(_shine)
	root.clip_contents = true
	add_child(_vp)
	_face = TextureRect.new()
	_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_face.stretch_mode = TextureRect.STRETCH_SCALE
	_face.size = sz
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/card_tilt.gdshader")
	_mat.set_shader_parameter("size", sz)
	_mat.set_shader_parameter("distance", 260.0 * zoom * 1.4)
	_mat.set_shader_parameter("max_angle", 0.3)
	_face.material = _mat
	add_child(_face)
	return self


func _ready() -> void:
	_face.texture = _vp.get_texture()


func _process(delta: float) -> void:
	var want := Vector2.ZERO
	var calm: bool = App.prefs.get("reduceMotion", false)
	if not calm:
		var m := get_local_mouse_position()
		if Rect2(Vector2.ZERO, size).grow(60).has_point(m):
			want = ((m / size) * 2.0 - Vector2.ONE).clamp(-Vector2.ONE, Vector2.ONE)
	_tilt = _tilt.lerp(want, 1.0 - exp(-FOLLOW * delta))
	_mat.set_shader_parameter("tilt", _tilt)
	var p := _card_at - _tilt * DEPTH
	_scan.position = p
	_over.position = p
	_shine.position = _shine_at - _tilt * SHINE
	if _foil:
		var has_scan := CardImages.inst != null and CardImages.inst.get_tex(_scan.card.image, true) != null
		_foil.set_shader_parameter("mode", _foil_mode if has_scan else 0)
		_foil.set_shader_parameter("tilt", _tilt)
		_foil.set_shader_parameter("motion", 0.0 if calm else 1.0)
