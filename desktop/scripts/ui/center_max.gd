class_name CenterMax
extends Container
## Centres its children at most `max_w` wide (desktop 2.6.0): on a wide
## window the game keeps one column instead of stretching edge to edge.

var max_w := 960
var pad := 6


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		var w := minf(size.x - pad * 2, max_w)
		var x := floorf((size.x - w) / 2)
		for c in get_children():
			if c is Control and c.visible:
				fit_child_in_rect(c, Rect2(x, 0, w, size.y))


func _get_minimum_size() -> Vector2:
	var m := Vector2.ZERO
	for c in get_children():
		if c is Control and c.visible:
			var cm: Vector2 = c.get_combined_minimum_size()
			m.x = maxf(m.x, cm.x)
			m.y = maxf(m.y, cm.y)
	return m
