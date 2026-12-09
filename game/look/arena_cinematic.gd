class_name ArenaCinematic
extends Camera3D
## PBZ-138 (GAME.md §3 and §9.5, GEN-13): the camera of the round's overview. It circles the arena
## once in the overview's length (360 degrees), high above its terrain and looking at its centre,
## so the whole map can be seen; in the last BLEND_SEC it glides into this player's own view, so
## the countdown begins where the player stands. Its position comes from the overview's progress on
## the host clock (CinematicPanel), so every player sees the same shot at the same moment; the
## blend's end is each player's own. Presentation only: no collision, nothing networked.
## Framing (frame_of): a generated arena's terrain box (GenGeometry.terrain_aabb); for a hand-made
## scene the box of its meshes. The circle stays inside the playable bounds' circle, which the
## backdrop scenery never enters (ArenaDressing), and above the highest terrain, so the camera never
## passes through geometry.

## The last seconds of the overview, gliding into the player's view.
const BLEND_SEC := 1.6
const ORBIT_FOV := 62.0
## Height above the highest terrain: this share of the arena's radius, at least MIN_LIFT metres.
const LIFT_SHARE := 0.35
const MIN_LIFT := 6.0
## A slow rise and fall over the circle (share of the radius, always above the base height).
const RISE_SHARE := 0.1
## Distance from the centre: this share of the arena's radius plus EXTRA metres, at least MIN_DISTANCE.
const DISTANCE_SHARE := 1.05
const DISTANCE_EXTRA := 8.0
const MIN_DISTANCE := 12.0
## The point looked at: this share of the way from the lowest walkable ground to the highest terrain.
const TARGET_SHARE := 0.3
## A hand-made scene's meshes counted for its box (bounded).
const MAX_MESHES := 4000

## {center (look target), radius, top, ground, distance, lift, rise, start (yaw)}.
var frame: Dictionary = {}


func _init() -> void:
	name = "Cinematic"
	fov = ORBIT_FOV
	# Like every camera but the player's own: the world-view character (head included), never the
	# first-person view model (PlayerCamera.VIEW_MODEL_LAYER).
	cull_mask = (cull_mask & ~PlayerCamera.VIEW_MODEL_LAYER) | PlayerCamera.SELF_LAYER


## The framing of `world`'s arena.
static func frame_of(world: Node3D) -> Dictionary:
	var box := AABB()
	var limit := INF
	var ground := NAN
	var start := 0.25 * PI
	var generated := world as GeneratedArena
	if generated != null and generated.definition.get("terrain") is Array and not (generated.definition["terrain"] as Array).is_empty():
		var terrain: Array = generated.definition["terrain"]
		box = GenGeometry.terrain_aabb(terrain)
		ground = GenGeometry.lowest_walkable(terrain)
		var bounds := generated.playable_bounds
		limit = Vector2(bounds.size.x, bounds.size.z).length() * 0.5
		if generated.descriptor != null:
			start = float(posmod(generated.descriptor.seed_value, 360)) * PI / 180.0
	else:
		box = _mesh_box(world)
		if box.size == Vector3.ZERO and world is MatchWorld:
			box = (world as MatchWorld).playable_bounds
	if not is_finite(ground):
		ground = box.position.y
	var centre := box.get_center()
	var radius := maxf(4.0, 0.5 * maxf(box.size.x, box.size.z))
	var top := box.end.y
	var distance := maxf(MIN_DISTANCE, radius * DISTANCE_SHARE + DISTANCE_EXTRA)
	if is_finite(limit):
		distance = minf(distance, maxf(1.0, limit - 1.0))
	return {center = Vector3(centre.x, ground + (top - ground) * TARGET_SHARE, centre.z), radius = radius, top = top, ground = ground,
		distance = distance, lift = maxf(MIN_LIFT, radius * LIFT_SHARE), rise = radius * RISE_SHARE, start = start, limit = limit}


## The orbit's camera transform at `t` (0–1 of the overview): one full turn, a slow rise and fall.
static func orbit(f: Dictionary, t: float) -> Transform3D:
	var u := clampf(t, 0.0, 1.0)
	var yaw := float(f.start) + TAU * u
	var centre: Vector3 = f.center
	var height := float(f.top) + float(f.lift) + float(f.rise) * (0.5 - 0.5 * cos(TAU * u))
	var eye := Vector3(centre.x + cos(yaw) * float(f.distance), height, centre.z + sin(yaw) * float(f.distance))
	return Transform3D(Basis.looking_at(centre - eye, Vector3.UP), eye)


## The camera transform at `t` with `left_sec` of the overview left: the orbit, gliding into `view`
## (the player's own camera, null for none) during the last BLEND_SEC.
static func pose(f: Dictionary, t: float, left_sec: float, view: Variant) -> Transform3D:
	var shot := orbit(f, t)
	if not view is Transform3D or left_sec >= BLEND_SEC:
		return shot
	var w := blend_weight(left_sec)
	var target: Transform3D = view
	return Transform3D(shot.basis.orthonormalized().slerp(target.basis.orthonormalized(), w), shot.origin.lerp(target.origin, w))


## 0 before the blend, 1 at the overview's end (smooth).
static func blend_weight(left_sec: float) -> float:
	var x := clampf(1.0 - left_sec / BLEND_SEC, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


## Places the camera (`view_fov`: the player's camera's field of view for the blend).
func place(t: float, left_sec: float, view: Variant, view_fov := ORBIT_FOV) -> void:
	if frame.is_empty():
		return
	global_transform = pose(frame, t, left_sec, view)
	fov = lerpf(ORBIT_FOV, view_fov, blend_weight(left_sec) if view is Transform3D else 0.0)


static func _mesh_box(world: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var count := 0
	var players: Node = (world as MatchWorld).players_root if world is MatchWorld else null
	var stack: Array[Node] = [world]
	while not stack.is_empty() and count < MAX_MESHES:
		var node: Node = stack.pop_back()
		if node == players:
			continue
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and (node as MeshInstance3D).is_inside_tree():
			var b := (node as MeshInstance3D).global_transform * (node as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b)
			first = false
			count += 1
		stack.append_array(node.get_children())
	return box
