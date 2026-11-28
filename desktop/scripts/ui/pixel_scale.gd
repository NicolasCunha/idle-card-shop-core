class_name PixelScale
## Whole-step scaling of the 640x360 pixel canvas. The window's content is
## zoomed by the largest whole factor that still fits 640x360, and the rest of
## the window is extra room for the UI, so no size gets black bars and pixels
## stay sharp (Godot's own integer stretch letterboxes 4:3, 16:10 and any
## window that is not an exact multiple of the base size).

const BASE := Vector2i(640, 360)


static func factor_for(size: Vector2i) -> int:
	return maxi(1, mini(size.x / BASE.x, size.y / BASE.y))


static func attach(win: Window) -> void:
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	win.min_size = BASE
	if not win.size_changed.is_connected(_fit.bind(win)):
		win.size_changed.connect(_fit.bind(win))
	_fit(win)


static func _fit(win: Window) -> void:
	var k := float(factor_for(win.size))
	if win.content_scale_factor != k:
		win.content_scale_factor = k
