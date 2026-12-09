class_name AnimatedLogo
extends Control
## PBZ-125 (ART_DIRECTION.md §8 "the in-game logo ... animated in the menu (ring spin, shine,
## splashes)"; presentation.md "Main-menu scene"): the main menu's logo, alive. It bobs gently, a shine
## sweeps across it every SHINE_PERIOD seconds with a slight pulse, a glint runs around its gold ring
## (logo_shine.gdshader), and paint splashes in the interface's paint colours pop out from behind its
## edges and fade. Colours only from UIPalette; a fixed seed, so the splashes repeat the same way.

const SHINE_PERIOD := 4.5
const SHINE_SEC := 0.9
const PULSE := 0.03
const GLINT_PERIOD := 3.4
const BOB := 4.0  ## pixels
const BOB_PERIOD := 3.2
const SPLASH_GAP := Vector2(0.5, 1.3)
const SPLASH_LIFE := 0.8
const MAX_SPLASHES := 6
const SPLASH_SEED := 20261208

var texture_rect: TextureRect
var time := 0.0
## Splashes showing: at (share of the rect), born, colour, size (px), turn.
var splashes: Array[Dictionary] = []
var _next_splash := 0.3
var _random := RandomNumberGenerator.new()
var _material: ShaderMaterial


func _init(logo: Texture2D = null) -> void:
	name = "AnimatedLogo"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_random.seed = SPLASH_SEED
	texture_rect = TextureRect.new()
	texture_rect.name = "Logo"
	texture_rect.texture = logo
	texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = ShaderMaterial.new()
	_material.shader = preload("res://ui/widgets/logo_shine.gdshader")
	texture_rect.material = _material
	add_child(texture_rect)


## The shine band's position across the logo at `t` (s): sweeping 0..1 during the first SHINE_SEC of
## each period, else -1 (none).
static func shine_at(t: float) -> float:
	var k := fmod(t, SHINE_PERIOD) / SHINE_SEC
	return k * 1.3 - 0.15 if k <= 1.0 else -1.0


## The logo's scale at `t`: a small pulse while the shine passes.
static func pulse_at(t: float) -> float:
	var k := fmod(t, SHINE_PERIOD) / SHINE_SEC
	return 1.0 + PULSE * sin(k * PI) if k <= 1.0 else 1.0


## The glint's angle on the ring at `t` (radians).
static func glint_at(t: float) -> float:
	return fposmod(t / GLINT_PERIOD * TAU, TAU)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	time += delta
	texture_rect.size = size
	texture_rect.pivot_offset = size * 0.5
	texture_rect.position = Vector2(0.0, sin(time / BOB_PERIOD * TAU) * BOB)
	texture_rect.scale = Vector2.ONE * pulse_at(time)
	_material.set_shader_parameter(&"shine", shine_at(time))
	_material.set_shader_parameter(&"glint_angle", glint_at(time))
	if texture_rect.texture != null:
		var t_size := texture_rect.texture.get_size()
		_material.set_shader_parameter(&"aspect", t_size.x / maxf(t_size.y, 1.0))
	splashes = splashes.filter(func(s: Dictionary) -> bool: return time - float(s["born"]) < SPLASH_LIFE)
	if time >= _next_splash:
		_next_splash = time + _random.randf_range(SPLASH_GAP.x, SPLASH_GAP.y)
		if splashes.size() < MAX_SPLASHES:
			# Around the logo's edge, on an ellipse a little outside the letters.
			var a := _random.randf() * TAU
			splashes.append({"at": Vector2(0.5 + cos(a) * 0.47, 0.5 + sin(a) * 0.44), "born": time,
				"color": UIPalette.PAINT[_random.randi() % UIPalette.PAINT.size()], "size": _random.randf_range(10.0, 18.0),
				"turn": _random.randf() * TAU})
	queue_redraw()


## Splashes behind the logo (this control draws under its TextureRect child): a blob popping out with
## droplets flung away from the logo, fading over SPLASH_LIFE.
func _draw() -> void:
	for s in splashes:
		var k := clampf((time - float(s["born"])) / SPLASH_LIFE, 0.0, 1.0)
		var grow := 1.0 - pow(1.0 - minf(k * 2.5, 1.0), 3.0)
		var color: Color = s["color"]
		color.a = 1.0 - smoothstep(0.55, 1.0, k)
		var centre := (s["at"] as Vector2) * size
		var radius := float(s["size"]) * grow
		draw_circle(centre, radius, color)
		var out := (centre - size * 0.5).normalized()
		for d in 4:
			var turn := float(s["turn"]) + float(d) * 1.4
			var dir := out.rotated((float(d) - 1.5) * 0.5 + sin(turn) * 0.2)
			draw_circle(centre + dir * radius * (1.3 + 1.1 * k + 0.25 * d), radius * (0.32 - 0.05 * d), color)
