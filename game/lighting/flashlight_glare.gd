class_name FlashlightGlare
extends CanvasLayer
## Reusable directional glare from light sources aimed at the viewer (docs/features/interactions.md
## "Flashlight glare", playtest R03). A purely visual effect: no gameplay state, no status effect.
##
## Sources: every SpotLight3D in group GROUP (remote players' flashlights join it; any future
## light can). For each visible source the strength is
##   beam   1 inside BEAM_CORE of the spot cone, fading to 0 at the cone edge (spot_angle),
##   view   1 when the viewer looks straight at it, 0 beyond view_angle off-centre,
##   range  falling with distance to 0 at `range` (and never beyond the light's spot_range),
##   sight  0 when the world (walls, closed doors) or a prop blocks camera -> source,
## multiplied together and low-pass filtered (time constant fade_in rising, fade_out falling), so it
## never flashes or strobes: it reaches 90 % after ~2.3 × fade_in and fades to 10 % after
## ~2.3 × fade_out; even a flashlight toggled 5 times a second only leaves a ripple of ~15 % of
## the glare (defaults).
## Several sources combine as 1 - Π(1 - s) capped at max_total. Drawn on a canvas layer below the
## HUD: a soft flare at each source's screen position (additive, in the light's colour) plus a
## light whole-screen haze. Cost: one ray per visible source per frame.
##
## Parameters come from PlayerConfig ("Flashlight glare" group): flashlight_glare_enabled,
## _intensity, _range, _view_angle, _size, _veil, _max_total, _fade_in, _fade_out. To disable it set
## flashlight_glare_enabled = false; to replace it, disable it and add another node that reads the
## same group.

const GROUP := &"glare_source"
## Share of the spot cone with full beam strength.
const BEAM_CORE := 0.35
const NEAR := 1.0
const SIGHT_MASK := 1 | 4  # world (walls, closed doors), props

var intensity := 0.8
var glare_range := 14.0
var view_angle := 50.0
var size := 0.35
var veil := 0.3
var max_total := 0.85
var fade_in := 0.25
var fade_out := 0.4
## Bodies the sight ray ignores (the viewer's own character).
var exclude: Array[RID] = []

## Smoothed strength per source (instance id -> 0..1) and their latest screen data.
var _strength := {}
var _draw_list: Array[Dictionary] = []
var _total := 0.0
var _canvas: Control
var _flare: Texture2D


static func from_config(config: PlayerConfig) -> FlashlightGlare:
	var glare := FlashlightGlare.new()
	glare.intensity = config.flashlight_glare_intensity
	glare.glare_range = config.flashlight_glare_range
	glare.view_angle = config.flashlight_glare_view_angle
	glare.size = config.flashlight_glare_size
	glare.veil = config.flashlight_glare_veil
	glare.max_total = config.flashlight_glare_max_total
	glare.fade_in = config.flashlight_glare_fade_in
	glare.fade_out = config.flashlight_glare_fade_out
	return glare


func _ready() -> void:
	name = "FlashlightGlare"
	layer = 0  # below the HUD and menus (App layers 1+)
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_canvas.material = additive
	_canvas.draw.connect(_draw_glare)
	add_child(_canvas)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.15, 0.45, 1.0])
	gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.18), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 128
	texture.height = 128
	_flare = texture


## Combined glare (0..max_total) after smoothing: for tests and diagnostics.
func total() -> float:
	return _total


## Unsmoothed strength (0..1) of `source` for a viewer `camera`; `space` for the sight ray.
func target_strength(source: SpotLight3D, camera: Camera3D, space: PhysicsDirectSpaceState3D) -> float:
	if not source.is_visible_in_tree() or source.light_energy <= 0.0:
		return 0.0
	var from := source.global_position
	var eye := camera.global_position
	var to_eye := eye - from
	var distance := to_eye.length()
	var reach := minf(glare_range, source.spot_range)
	if distance <= 0.01 or distance >= reach:
		return 0.0
	var cone := deg_to_rad(source.spot_angle)
	var beam := 1.0 - smoothstep(cone * BEAM_CORE, cone, (-source.global_basis.z).angle_to(to_eye))
	var view_limit := deg_to_rad(view_angle)
	var view := 1.0 - smoothstep(view_limit * 0.4, view_limit, (-camera.global_basis.z).angle_to(-to_eye))
	var near_to_far := clampf((distance - NEAR) / maxf(0.01, reach - NEAR), 0.0, 1.0)
	var falloff := (1.0 - near_to_far) * (1.0 - near_to_far)
	var strength := beam * view * falloff
	if strength <= 0.001:
		return 0.0
	var query := PhysicsRayQueryParameters3D.create(eye, from, SIGHT_MASK, exclude)
	if not space.intersect_ray(query).is_empty():
		return 0.0  # wall, closed door or prop in between
	return strength


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	_draw_list.clear()
	if camera == null:
		_strength.clear()
		_total = 0.0
		_canvas.queue_redraw()
		return
	var space := camera.get_world_3d().direct_space_state
	var seen := {}
	var keep := 1.0
	var sum := 0.0
	for node in get_tree().get_nodes_in_group(GROUP):
		var source := node as SpotLight3D
		if source == null:
			continue
		var id := source.get_instance_id()
		seen[id] = true
		var target := target_strength(source, camera, space) * intensity
		var current: float = _strength.get(id, 0.0)
		var fade := fade_in if target > current else fade_out
		current = lerpf(target, current, exp(-delta / maxf(0.01, fade)))
		if target == 0.0 and current < 0.005:
			current = 0.0
		_strength[id] = current
		if current <= 0.002 or camera.is_position_behind(source.global_position):
			continue
		keep *= 1.0 - current
		sum += current
		_draw_list.append({at = camera.unproject_position(source.global_position), strength = current, color = source.light_color})
	for id: int in _strength.keys():
		if not seen.has(id):
			_strength.erase(id)
	_total = minf(1.0 - keep, max_total)
	# Several sources: scale the flares so together they never exceed max_total.
	var share := minf(1.0, max_total / sum) if sum > 0.0 else 1.0
	for item in _draw_list:
		item.strength *= share
	_canvas.queue_redraw()


func _draw_glare() -> void:
	if _draw_list.is_empty():
		return
	var screen := _canvas.get_viewport_rect().size
	var tint := Color.WHITE
	for item in _draw_list:
		var s: float = item.strength
		var radius := screen.y * size * (0.5 + 0.5 * s)
		var color: Color = item.color
		color.a = s
		_canvas.draw_texture_rect(_flare, Rect2(item.at - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false, color)
		tint = color
	tint.a = veil * _total
	_canvas.draw_rect(Rect2(Vector2.ZERO, screen), tint)
