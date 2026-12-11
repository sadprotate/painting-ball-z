class_name CharacterPaint
extends Node
## PBZ-137 (GAME.md §13.1 "visible on scenery, and preferably characters"; presentation.md "Paint
## trails and splats"), every peer: paint splats on one character. A hit leaves a small splat in the
## shooter's colour on the body part nearest the contact point (a mesh of the character's rig, never
## the first-person view model), facing out from that part and following it as it animates. At most
## MAX_SPLATS per character (the oldest goes first); they fade like the scenery's splats
## (BalanceConfig decal hold and fade end) and are all removed when the character is eliminated or
## respawns. Each splat copies its part's render layers, so the owner's own (hidden) body keeps its
## splats out of the first-person view. Presentation only.

const MAX_SPLATS := 6
const SIZE_MIN := 0.12
const SIZE_MAX := 0.18
const LIFT := 0.006

static var _material: ShaderMaterial
static var _mesh: QuadMesh

var player: PlayerCharacter
var hold_sec := 30.0
var fade_end_sec := 60.0
var _splats: Array[MeshInstance3D] = []
var _born := PackedFloat64Array()
var _color := PackedColorArray()


## The paint of `character`, made on first use.
static func of(character: PlayerCharacter) -> CharacterPaint:
	var paint := character.get_node_or_null("CharacterPaint") as CharacterPaint
	if paint == null:
		paint = CharacterPaint.new()
		paint.name = "CharacterPaint"
		paint.player = character
		character.add_child(paint)
	return paint


func _ready() -> void:
	var config := Balance.active()
	hold_sec = config.decal_hold_seconds
	fade_end_sec = maxf(config.decal_fade_end_seconds, hold_sec)
	Combat.eliminated.connect(_on_eliminated)
	Respawns.respawned.connect(_on_respawned)


func _on_eliminated(victim: String, _attacker: String, _cause: StringName, _event: int) -> void:
	if player != null and victim == player.user_id:
		clear()


func _on_respawned(user: String) -> void:
	if player != null and user == player.user_id:
		clear()


func count() -> int:
	return _splats.size()


## A hit at `point` (global) by paint of `color`; `key` ("user/seq16") shapes it. The splat, or null
## when the character has no visible body part.
func add_hit(point: Vector3, color: Color, key: String = "", now: float = -1.0) -> MeshInstance3D:
	if player == null or player.rig == null or not point.is_finite():
		return null
	var part := nearest_part(player.rig, point)
	if part == null:
		return null
	var box := part.global_transform * part.get_aabb()
	var out := point - box.get_center()
	if out.length_squared() < 1e-8:
		out = -player.aim_forward()
	var n := out.normalized()
	var surface := _closest_on(box, point) + n * LIFT
	var h := absi(hash(key)) if key != "" else randi()
	var size := lerpf(SIZE_MIN, SIZE_MAX, float((h >> 8) % 1000) / 1000.0)
	var helper := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
	var x := helper.cross(n).normalized().rotated(n, float(h % 3600) / 3600.0 * TAU)
	var splat := MeshInstance3D.new()
	splat.name = "Splat"
	splat.mesh = _quad()
	splat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	splat.layers = part.layers
	part.add_child(splat)
	splat.global_transform = Transform3D(Basis(x * size, n.cross(x) * size, n), surface)
	splat.set_instance_shader_parameter(&"tint", color)
	splat.set_instance_shader_parameter(&"seed", float((h >> 4) % 997) / 997.0)
	if _splats.size() >= MAX_SPLATS:
		_remove(0)
	_splats.append(splat)
	_born.append(now if now >= 0.0 else PaintMarks._now())
	_color.append(color)
	# Paint is parented to rig parts, not this registry. Shop equipment rebuilds remove those
	# parts immediately; retire their entries before their rendering instances are destroyed.
	splat.tree_exiting.connect(_forget_splat.bind(splat), CONNECT_ONE_SHOT)
	return splat


## Fades splats past the hold and removes those past the end (`now` in seconds).
func update_fade(now: float) -> void:
	for i in range(_splats.size() - 1, -1, -1):
		if not is_instance_valid(_splats[i]) or _splats[i].is_queued_for_deletion():
			_remove(i)
			continue
		var age := now - _born[i]
		if age >= fade_end_sec:
			_remove(i)
		elif age > hold_sec:
			var c := _color[i]
			c.a *= 1.0 - (age - hold_sec) / maxf(0.001, fade_end_sec - hold_sec)
			_splats[i].set_instance_shader_parameter(&"tint", c)


func clear() -> void:
	for i in range(_splats.size() - 1, -1, -1):
		_remove(i)


## The rig's body mesh nearest `point` (visible, not the first-person view model), or null.
static func nearest_part(rig: Node, point: Vector3) -> MeshInstance3D:
	var best: MeshInstance3D = null
	var best_distance := INF
	for node: Node in rig.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.name == "Splat" or not mi.is_visible_in_tree() or mi.layers & PlayerCamera.VIEW_MODEL_LAYER != 0:
			continue
		var box := mi.global_transform * mi.get_aabb()
		var distance := point.distance_to(_closest_on(box, point))
		if distance < best_distance:
			best_distance = distance
			best = mi
	return best


func _process(_delta: float) -> void:
	if not _splats.is_empty():
		update_fade(PaintMarks._now())


func _remove(i: int) -> void:
	var splat := _splats[i]
	_splats.remove_at(i)
	_born.remove_at(i)
	_color.remove_at(i)
	if is_instance_valid(splat) and not splat.is_queued_for_deletion():
		splat.queue_free()


## Called synchronously when the owning body/equipment part leaves the tree. The parent owns
## destruction; only release our bookkeeping here, without freeing during tree teardown.
func _forget_splat(splat: MeshInstance3D) -> void:
	var i := _splats.find(splat)
	if i >= 0:
		_splats.remove_at(i)
		_born.remove_at(i)
		_color.remove_at(i)


static func _closest_on(box: AABB, point: Vector3) -> Vector3:
	return point.clamp(box.position, box.end)


static func _quad() -> QuadMesh:
	if _mesh == null:
		_material = ShaderMaterial.new()
		_material.shader = preload("res://game/combat/paint_splat.gdshader")
		_mesh = QuadMesh.new()
		_mesh.size = Vector2.ONE
		_mesh.material = _material
	return _mesh
