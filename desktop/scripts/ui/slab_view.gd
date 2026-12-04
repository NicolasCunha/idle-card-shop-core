extends Control
## A graded card in its slab (desktop 3.9.0, Nicolas 2026-12-04): the label on
## top, the card in the well, a clear front. Parallax: the mouse moves the
## layers by different amounts (label a little, card more, the front's shine
## the other way) while the card itself tilts (CardTilt). Reduce motion: still.

const GradingTab := preload("res://scripts/ui/tabs/grading_tab.gd")
const PAD := 6 # plastic around the well
const WELL := 5 # room around the card, so it can shift inside the well
const SHIFT := 4.0 # card shift at full tilt, in px (x zoom)
const SHINE := 18.0
const FOLLOW := 8.0

var _tilt := Vector2.ZERO
var _z := 1.0
var _card: CardTilt
var _card_at := Vector2.ZERO
var _strip: Control
var _strip_at := Vector2.ZERO
var _shine: TextureRect
var _shine_at := Vector2.ZERO


func setup(st: Dictionary, card: Dictionary, g: int, zoom := 1.0) -> Control:
	_z = zoom
	var csz: Vector2 = (CardView.SIZES.lg * zoom).round()
	var well := csz + Vector2.ONE * WELL * 2 * zoom
	var strip_h := roundf(28 * zoom)
	var pad := roundf(PAD * zoom)
	custom_minimum_size = Vector2(well.x + pad * 2, strip_h + well.y + pad * 3)
	mouse_filter = Control.MOUSE_FILTER_PASS
	# The case: clear plastic, a darker rim.
	var shell := Panel.new()
	shell.add_theme_stylebox_override("panel", Palette.box(Color(Palette.c.text, 0.10), Color(Palette.c.text, 0.45), 1, Vector4()))
	shell.size = custom_minimum_size
	shell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shell)
	# The label.
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", Palette.box(Palette.c.surface, Palette.c.border, 1, Vector4(4, 2, 4, 2)))
	strip.position = Vector2(pad, pad)
	strip.size = Vector2(well.x, strip_h)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var names := U.vbox([GradingTab.name_label(card.name), GradingTab.name_label("%s %s" % [st.name, card.get("number", "")], "Muted")], 0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var grade := U.vbox([U.right(U.label(str(g), "Head")), U.right(U.label(Grading.word(g).to_upper(), "Muted"))], 0)
	strip.add_child(U.hbox([names, grade], 4))
	add_child(strip)
	_strip = strip
	_strip_at = strip.position
	# The well, clipped, with the card and the front's shine.
	var w := Control.new()
	w.clip_contents = true
	w.position = Vector2(pad, pad * 2 + strip_h)
	w.size = well
	w.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := ColorRect.new()
	back.color = Color(Palette.c.bg, 0.6)
	back.size = well
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.add_child(back)
	_card = CardTilt.new().setup(st, card, zoom)
	_card.driven = true
	_card_at = Vector2.ONE * WELL * zoom
	_card.position = _card_at
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.add_child(_card)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0))
	grad.set_color(1, Color(1, 1, 1, 0))
	grad.add_point(0.5, Color(1, 1, 1, 0.16))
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
	_shine.size = well + Vector2.ONE * SHINE * 2 * zoom
	_shine_at = -Vector2.ONE * SHINE * zoom
	_shine.position = _shine_at
	_shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.add_child(_shine)
	add_child(w)
	return self


func _process(delta: float) -> void:
	var want := Vector2.ZERO
	if not App.prefs.get("reduceMotion", false):
		var m := get_local_mouse_position()
		if Rect2(Vector2.ZERO, size).grow(40).has_point(m):
			want = ((m / size) * 2.0 - Vector2.ONE).clamp(-Vector2.ONE, Vector2.ONE)
	_tilt = _tilt.lerp(want, 1.0 - exp(-FOLLOW * delta))
	_card.position = (_card_at + _tilt * SHIFT * _z).round()
	_strip.position = (_strip_at + _tilt * 1.0 * _z).round()
	_shine.position = (_shine_at - _tilt * SHINE * _z).round()
	# The card turns with the slab, wherever the mouse is on it.
	_card.tilt = _tilt
