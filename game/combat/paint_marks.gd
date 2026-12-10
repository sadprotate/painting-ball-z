class_name PaintMarks
extends MultiMeshInstance3D
## PBZ-137 (GAME.md §13.1, GEN-16, PERF-03; presentation.md "Paint trails and splats"), every peer: the
## paint splats on the scenery. One MultiMesh holds a fixed pool of splat quads (paint_splat.gdshader):
## a paintball that ends on a static surface leaves a splat in its shooter's colour, lying on the
## surface a few millimetres above it, turned and shaped by its shot (the same on every peer). The pool
## size is the decal budget of the current `graphics/effects` level (BalanceConfig.decal_budgets: low,
## medium, high); when it is full the oldest splat is replaced. Splats stay fully visible for
## `decal_hold_seconds`, fade out until `decal_fade_end_seconds` and are then gone (their slot
## hidden). Moving platforms and collapsing tiles take no splat (it would float when they move). The
## pool lives under the match world and is cleared with every new arena. Presentation only: nothing
## reads it, nothing is replicated, eviction changes nothing in play; no collision.

## Splat diameter range (m) and the lift above the surface (m) with a little more per newer splat so
## overlapping splats do not fight for depth.
const SIZE_MIN := 0.34
const SIZE_MAX := 0.52
const LIFT := 0.008
const LIFT_STEP := 0.00004
const LIFT_STEPS := 64
## How often fading splats are updated (s).
const FADE_INTERVAL := 0.1
## The budget index of each `graphics/effects` level.
const LEVELS := {low = 0, medium = 1, high = 2}

var budget := 0
var hold_sec := 30.0
var fade_end_sec := 60.0
## Splats added since the pool was made (tests, diagnostics).
var added := 0

var _born := PackedFloat64Array()  # seconds, -1 for an empty slot
var _color := PackedColorArray()  # the splat's full colour
var _shown := PackedColorArray()  # its colour as drawn now (faded)
var _xform: Array[Transform3D] = []  # as drawn (the GPU copy cannot be read back on every renderer)
var _next := 0  # the slot the next splat takes (the oldest when full)
var _fade_left := 0.0


func _init() -> void:
	name = "PaintMarks"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var material := ShaderMaterial.new()
	material.shader = preload("res://game/combat/paint_splat.gdshader")
	quad.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	configure(Balance.active(), GraphicsSettings.effects().get("level", "medium"))


## Sizes the pool for `level` from `config` (empties it).
func configure(config: BalanceConfig, level: String) -> void:
	hold_sec = config.decal_hold_seconds
	fade_end_sec = maxf(config.decal_fade_end_seconds, hold_sec)
	var budgets := config.decal_budgets
	var index := mini(int(LEVELS.get(level, 1)), budgets.size() - 1)
	budget = clampi(budgets[index] if index >= 0 else 256, 1, 4096)
	multimesh.instance_count = budget
	_born.resize(budget)
	_color.resize(budget)
	_shown.resize(budget)
	_xform.resize(budget)
	clear()


## Opacity of a splat `age` seconds old: full until the hold, then fading to zero at the end.
func alpha_at(age: float) -> float:
	if age <= hold_sec:
		return 1.0
	if age >= fade_end_sec or fade_end_sec <= hold_sec:
		return 0.0
	return 1.0 - (age - hold_sec) / (fade_end_sec - hold_sec)


## Splats drawn now.
func active() -> int:
	var n := 0
	for born in _born:
		if born >= 0.0:
			n += 1
	return n


## Whether a ball ending on `collider` leaves a splat: static scenery only (not moving platforms,
## doors or other animated bodies, not collapsing tiles, not characters).
static func paintable(collider: Object) -> bool:
	return collider is StaticBody3D and not collider is AnimatableBody3D and not (collider as Node).has_meta(&"collapse_tile") \
		and not (collider as Node).has_meta(&"no_paint")


## Adds a splat at `point` on a surface with `normal`, in `color`; `key` (the shot's "user/seq16")
## turns and shapes it the same way on every peer. `now` in seconds (Time by default).
func add_splat(point: Vector3, normal: Vector3, color: Color, key: String = "", now: float = -1.0) -> int:
	if budget <= 0 or not point.is_finite() or not normal.is_finite() or normal.length_squared() < 1e-6:
		return -1
	var n := normal.normalized()
	var h := absi(hash(key)) if key != "" else randi()
	var turn := float(h % 3600) / 3600.0 * TAU
	var size := lerpf(SIZE_MIN, SIZE_MAX, float((h >> 12) % 1000) / 1000.0)
	var helper := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
	var x := helper.cross(n).normalized().rotated(n, turn)
	var y := n.cross(x)
	var slot := _next
	_next = (_next + 1) % budget
	var lift := LIFT + LIFT_STEP * float(added % LIFT_STEPS)
	_put(slot, Transform3D(Basis(x * size, y * size, n), point + n * lift), color)
	multimesh.set_instance_custom_data(slot, Color(float((h >> 4) % 997) / 997.0, 0.0, 0.0, 0.0))
	_born[slot] = now if now >= 0.0 else _now()
	_color[slot] = color
	added += 1
	multimesh.visible_instance_count = maxi(multimesh.visible_instance_count, slot + 1)
	return slot


## Fades splats past their hold and hides those past the end (`now` in seconds).
func update_fade(now: float) -> void:
	for slot in budget:
		var born := _born[slot]
		if born < 0.0:
			continue
		var age := now - born
		if age <= hold_sec:
			continue
		if age >= fade_end_sec:
			_hide(slot)
			continue
		var c := _color[slot]
		c.a *= alpha_at(age)
		_shown[slot] = c
		multimesh.set_instance_color(slot, c)


func clear() -> void:
	for slot in budget:
		_hide(slot)
	_next = 0
	multimesh.visible_instance_count = 0


## The splat in `slot` (tests): {born, transform, color}, or {} for an empty slot.
func splat(slot: int) -> Dictionary:
	if slot < 0 or slot >= budget or _born[slot] < 0.0:
		return {}
	return {born = _born[slot], transform = _xform[slot], color = _shown[slot]}


## The transform drawn in `slot` (tests: an empty slot has a zero basis).
func drawn_transform(slot: int) -> Transform3D:
	return _xform[slot]


func _process(delta: float) -> void:
	_fade_left -= delta
	if _fade_left <= 0.0:
		_fade_left = FADE_INTERVAL
		update_fade(_now())


func _hide(slot: int) -> void:
	_born[slot] = -1.0
	_put(slot, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO), Color(0, 0, 0, 0))


func _put(slot: int, xform: Transform3D, color: Color) -> void:
	_xform[slot] = xform
	_shown[slot] = color
	multimesh.set_instance_transform(slot, xform)
	multimesh.set_instance_color(slot, color)


static func _now() -> float:
	return Time.get_ticks_msec() * 0.001
