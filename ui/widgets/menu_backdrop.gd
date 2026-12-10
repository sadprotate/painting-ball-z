class_name MenuBackdrop
extends Control
## Backdrop behind every screen outside a match (PBZ-126, ART_DIRECTION.md §7–8): a bright sky
## darkening toward the bottom (Main Menu.png), broad slanted light rays drifting slowly from the
## sun's corner, and faint paint splashes in the corners. Drawn from the interface palette: one
## small gradient texture and a few polygons per frame, redrawn only while visible. The live main-
## menu scene (PBZ-125) is placed over it.

const RAY_COUNT := 7
const RAY_SPEED := 14.0  ## pixels per second
const RAY_ALPHA := 0.07
const SPLASH_ALPHA := 0.16
const SPLASH_SEED := 20261207  ## fixed: the splashes are the same every time

var _time := 0.0
var _splashes: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sky := TextureRect.new()
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sky.stretch_mode = TextureRect.STRETCH_SCALE
	sky.show_behind_parent = true
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([UIPalette.SKY_TOP, UIPalette.SKY_MID, UIPalette.SKY_BOTTOM])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 4
	texture.height = 256
	texture.fill_from = Vector2(0, 0)
	texture.fill_to = Vector2(0, 1)
	sky.texture = texture
	add_child(sky)
	_splashes = splashes()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	# Light rays: wide slanted bands leaning from the top-right sun, drifting left and wrapping.
	var spacing := maxf(w, 1.0) / RAY_COUNT * 1.4
	var lean := h * 0.55
	for i in RAY_COUNT + 2:
		var x := fposmod(i * spacing - _time * RAY_SPEED, spacing * (RAY_COUNT + 2)) - spacing
		var width := spacing * (0.22 + 0.12 * float(i % 3))
		var top := Vector2(x + lean, 0.0)
		draw_colored_polygon(PackedVector2Array([top, top + Vector2(width, 0.0), Vector2(x + width, h), Vector2(x, h)]),
			Color(1, 1, 1, RAY_ALPHA * (0.6 + 0.4 * float(i % 2))))
	for splash: Dictionary in _splashes:
		var center := Vector2(splash.x * w, splash.y * h)
		var color: Color = splash.color
		for blob: Vector3 in splash.blobs:
			draw_circle(center + Vector2(blob.x, blob.y), blob.z, color)


## Paint splashes near the corners (positions as fractions of the screen): a large blob ringed by
## smaller drops, seeded so they never change between runs.
static func splashes() -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = SPLASH_SEED
	var out: Array[Dictionary] = []
	var anchors := [Vector2(0.03, 0.92), Vector2(0.97, 0.1), Vector2(0.9, 0.95), Vector2(0.38, 0.04)]
	for i in anchors.size():
		var blobs: Array[Vector3] = [Vector3(0, 0, rng.randf_range(34, 58))]
		for d in 7:
			var angle := rng.randf() * TAU
			var reach := rng.randf_range(50, 110)
			blobs.append(Vector3(cos(angle) * reach, sin(angle) * reach, rng.randf_range(5, 15)))
		var paint: Color = UIPalette.PAINT[i % UIPalette.PAINT.size()]
		out.append({x = anchors[i].x, y = anchors[i].y, color = Color(paint, SPLASH_ALPHA), blobs = blobs})
	return out
