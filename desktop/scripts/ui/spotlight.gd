class_name Spotlight
extends Control
## Tutorial spotlight (desktop 2.4.0): dims the whole screen except one
## rectangle, the control the tutorial step points at. Clicks inside the hole
## reach that control; clicks elsewhere are stopped, so the player does what
## the step asks. The mouse wheel still scrolls the tab. With no hole
## (an info step about the whole screen) everything is dimmed and blocked.

var hole := Rect2()
var has_hole := false
var block := true
var pulse := true
var scroll: ScrollContainer


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func show_hole(r: Rect2, blocking: bool) -> void:
	hole = r.grow(3)
	has_hole = r.size.x > 0
	block = blocking
	visible = true
	queue_redraw()


func _has_point(p: Vector2) -> bool:
	if not block:
		return false
	return not (has_hole and hole.has_point(p))


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and scroll and ev.pressed:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll.scroll_vertical -= 24
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			scroll.scroll_vertical += 24
	accept_event()


func _process(_d: float) -> void:
	if visible and pulse and has_hole:
		queue_redraw()


func _draw() -> void:
	var dim := Color(0, 0, 0, 0.6 if Palette.dark else 0.5)
	var full := Rect2(Vector2.ZERO, size)
	if not has_hole:
		draw_rect(full, dim)
		return
	var h := hole.intersection(full)
	# Four bands around the hole.
	draw_rect(Rect2(0, 0, size.x, h.position.y), dim)
	draw_rect(Rect2(0, h.end.y, size.x, size.y - h.end.y), dim)
	draw_rect(Rect2(0, h.position.y, h.position.x, h.size.y), dim)
	draw_rect(Rect2(h.end.x, h.position.y, size.x - h.end.x, h.size.y), dim)
	var a := 1.0 if not pulse else 0.6 + 0.4 * sin(Time.get_ticks_msec() / 220.0)
	draw_rect(h, Color(Palette.c.accent, a), false, 1)
	draw_rect(h.grow(1), Color(Palette.c.accent, a * 0.4), false, 1)
