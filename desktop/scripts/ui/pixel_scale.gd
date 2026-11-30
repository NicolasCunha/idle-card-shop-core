class_name PixelScale
## Half-step scaling of the 640x360 pixel canvas. The window's content is
## zoomed by the largest factor in steps of 0.5 that still fits 640x360, and
## the rest of the window is extra room for the UI, so no size gets black bars
## (Godot's own integer stretch letterboxes 4:3, 16:10 and any window that is
## not an exact multiple of the base size). 3.2.3 (Nicolas, 2026-11-30): whole
## steps left 1024x768 and similar windows at 1x with tiny menus; half steps
## (1.5x there) fill them, at the cost of some pixels drawn one screen pixel
## wider than others.

const BASE := Vector2i(640, 360)


const STEP := 0.5


static func factor_for(size: Vector2i) -> float:
	var fit := minf(float(size.x) / BASE.x, float(size.y) / BASE.y)
	return maxf(1.0, floorf(fit / STEP) * STEP)


static func attach(win: Window) -> void:
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	win.min_size = BASE
	if not win.size_changed.is_connected(_fit.bind(win)):
		win.size_changed.connect(_fit.bind(win))
	_fit(win)
	var tree := win.get_tree()
	if tree and not tree.node_added.is_connected(_crisp_popup):
		tree.node_added.connect(_crisp_popup)


## Dropdown lists and tooltips are windows of their own, and a new window
## filters its canvas linearly, which blurs the pixel font when zoomed.
static func _crisp_popup(n: Node) -> void:
	if n is Window:
		n.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
		n.snap_2d_transforms_to_pixel = true
		n.snap_2d_vertices_to_pixel = true


static func _fit(win: Window) -> void:
	var k := factor_for(win.size)
	if win.content_scale_factor != k:
		win.content_scale_factor = k
