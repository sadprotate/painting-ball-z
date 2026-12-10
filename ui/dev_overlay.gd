class_name DevOverlay
extends MeshInstance3D
## PBZ-156 (DEV-03, GAME.md §16 "inspect projectiles/hitboxes"): development lines in this PC's match
## world (docs/features/testing_diagnostics.md "Physics, hitbox and projectile diagnostics").
## - Hitboxes: every character's hit volumes (StickmanHitboxes) posed from the state this PC has, the
##   head red and the body cyan; on a client that is each proxy as drawn, which is what the host
##   rewinds a shot to (combat.md "Networked projectile model"). Characters the host would not test
##   (respawning, out of play, away) are left out, like the host's pose histories.
## - Shot paths: the aim arc of this PC's player, a ProjectileFlight run like the host's (1/60 s
##   steps, world rays, portals, the arena's gravity and bounds, the characters' volumes as they
##   stand now) to its first contact, and the last SHOT_HISTORY shots of this PC with the path it
##   predicted and the host's terminal result.
## Lines lie SURFACE_MARGIN outside each volume and are depth-tested: walls still hide what they hide.
## Read-only: showing either is a shared action the host checks and announces to every player
## (DevControl.OVERLAY_ACTION), so nobody uses it unnoticed; hiding is local. Bounded: MAX_SEGMENTS
## lines a frame, rebuilt only while something is shown.

const NODE_NAME := &"DevOverlay"
## Nodes in this group with hit_pose_sample() -> {pos, yaw, crouch, pitch} are drawn and aimed at
## like characters (test fixtures; the game itself adds none).
const HIT_POSE_GROUP := &"dev_hit_pose"
const RING_SEGMENTS := 12
const SURFACE_MARGIN := 0.01
const MAX_SEGMENTS := 6000
const SHOT_HISTORY := 12
## One drawn point per this many milliseconds of flight (the flight itself steps like the host's).
const POINT_STEP_MS := 1000.0 / 30.0
const AIM_REFRESH_SEC := 0.05
## Half the size of the cross marking a flight's end.
const MARK_SIZE := 0.08
const HEAD_COLOR := Color(1.0, 0.3, 0.25)
const BODY_COLOR := Color(0.3, 0.9, 1.0)
const ARC_COLOR := Color(1.0, 0.9, 0.25)
const FLYING_COLOR := Color(1.0, 0.9, 0.25, 0.6)
## Per ProjectileFlight.Kind: world, body, head, out, expired.
const KIND_COLORS: Array[Color] = [Color(0.85, 0.85, 0.85), BODY_COLOR, HEAD_COLOR, Color(0.7, 0.45, 1.0), Color(0.5, 0.5, 0.5)]

var show_hitboxes := false
var show_shots := false
## The kind asked of the host and not answered yet ("" = none); `last_answer` is its last answer.
var asked := ""
var last_answer := ""
## This PC's last shots, newest last: {seq (low 16 bits), origin, velocity, predicted (a trace() while
## shot paths were shown, else {}), result ({kind, point, target, part} from the host, or {})}.
var shots: Array[Dictionary] = []
## The aim arc last traced (trace()), {} before the first.
var aim: Dictionary = {}
var segments_drawn := 0
var _mesh := ImmediateMesh.new()
var _config: PlayerConfig
var _aim_timer := 0.0


## The overlay in the current match world of this PC (made when `create`), or null without a world.
static func current(create := false) -> DevOverlay:
	var world := WorldSync.world
	if world == null or not world.is_inside_tree():
		return null
	var found := world.get_node_or_null(NodePath(String(NODE_NAME))) as DevOverlay
	if found == null and create:
		found = DevOverlay.new()
		found.name = NODE_NAME
		world.add_child(found)
	return found


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material_override = material
	Markers.local_shot.connect(_on_local_shot)
	Projectiles.shot_result.connect(_on_shot_result)
	DevControl.answered.connect(_on_answered)


# --- Showing -------------------------------------------------------------------------------------

## Asks the host to show `kind` (DevControl.OVERLAY_HITBOXES or OVERLAY_SHOTS): "" once asked (shown
## when the host accepts, which announces it), else why nothing was sent.
func ask(kind: String) -> String:
	if asked != "":
		return "Waiting for the host's answer…"
	asked = kind
	var sent := DevControl.request(DevControl.OVERLAY_ACTION, {text = kind})
	if sent != "":
		asked = ""
	return sent


func _on_answered(id: String, result: String) -> void:
	if id != DevControl.OVERLAY_ACTION or asked == "":
		return
	last_answer = result
	if result == "":
		set_shown(asked, true)
	asked = ""


func shown(kind: String) -> bool:
	return show_hitboxes if kind == DevControl.OVERLAY_HITBOXES else (show_shots if kind == DevControl.OVERLAY_SHOTS else false)


## Shows or hides `kind` on this PC (showing goes through ask(); tests and the answer call this).
func set_shown(kind: String, on: bool) -> void:
	if kind == DevControl.OVERLAY_HITBOXES:
		show_hitboxes = on
	elif kind == DevControl.OVERLAY_SHOTS:
		show_shots = on
		_aim_timer = 0.0
	if not show_hitboxes and not show_shots:
		_mesh.clear_surfaces()
		segments_drawn = 0


# --- Shots of this PC ----------------------------------------------------------------------------

func _on_local_shot(seq: int, shot: Dictionary) -> void:
	var loadout := shot.get("loadout") as Loadout
	if loadout == null or not (shot.get("origin") is Vector3) or not (shot.get("direction") is Vector3):
		return
	var entry := {seq = seq & 0xFFFF, origin = shot.origin, velocity = Ballistics.launch_velocity(shot.direction, loadout.launch_speed()),
		predicted = {}, result = {}}
	if show_shots and is_inside_tree():
		entry.predicted = trace(get_world_3d().direct_space_state, WorldSync.world, entry.origin, entry.velocity, gravity_now(),
			Balance.active().projectile_lifetime, histories_now(Session.local_user_id()), config(), Balance.active().projectile_radius)
	shots.append(entry)
	while shots.size() > SHOT_HISTORY:
		shots.pop_front()


func _on_shot_result(user: String, seq: int, result: Dictionary) -> void:
	if user != Session.local_user_id():
		return
	for i in range(shots.size() - 1, -1, -1):
		var entry := shots[i]
		if int(entry.seq) == (seq & 0xFFFF) and (entry.result as Dictionary).is_empty():
			var point: Variant = result.get("point")
			entry.result = {kind = int(result.get("kind", ProjectileFlight.Kind.EXPIRED)), point = point if point is Vector3 else entry.origin,
				target = str(result.get("target", "")), part = part_name(int(result.get("index", -1)))}
			return


# --- What the host would test --------------------------------------------------------------------

func config() -> PlayerConfig:
	var me := WorldSync.local_player()
	if me != null and me.config != null:
		return me.config
	if _config == null:
		_config = PlayerConfig.load_default()
	return _config


## The paintball gravity of this arena (Ballistics, as the host's flights).
static func gravity_now() -> Vector3:
	return Ballistics.gravity(Balance.active(), WorldSync.world.gravity_multiplier_value() if WorldSync.world != null else 1.0)


## Whether the host tests shots against `user` now (Projectiles keeps the same players).
static func targetable(user: String) -> bool:
	return not Respawns.is_respawning(user) and MatchArena.in_play(user) and not Session.is_away(user)


## Hit volumes now, key -> StickmanHitboxes.Pose: user ids, and "fixture:<instance id>" for nodes of
## HIT_POSE_GROUP.
func poses_now() -> Dictionary:
	var out := {}
	for user: String in WorldSync.players:
		var player := WorldSync.players[user] as PlayerCharacter
		if is_instance_valid(player) and targetable(user):
			out[user] = player.hit_pose()
	var histories := _fixture_histories()
	for key: String in histories:
		var pose := (histories[key] as PoseHistory).pose(0.0, config())
		if pose != null:
			out[key] = pose
	return out


## One-sample pose histories of everything a shot of `shooter` could hit now (as ProjectileFlight
## takes them), the shooter left out.
func histories_now(shooter: String) -> Dictionary:
	var out := _fixture_histories()
	for user: String in WorldSync.players:
		var player := WorldSync.players[user] as PlayerCharacter
		if user == shooter or not is_instance_valid(player) or not targetable(user):
			continue
		var history := PoseHistory.new()
		history.record(0.0, player.global_position, player.rotation.y, player.crouch_amount, player.pitch)
		out[user] = history
	return out


func _fixture_histories() -> Dictionary:
	var out := {}
	if not is_inside_tree():
		return out
	for node in get_tree().get_nodes_in_group(HIT_POSE_GROUP):
		if not node.has_method("hit_pose_sample"):
			continue
		var s: Variant = node.call("hit_pose_sample")
		if not (s is Dictionary) or not ((s as Dictionary).get("pos") is Vector3):
			continue
		var history := PoseHistory.new()
		history.record(0.0, s.pos, float(s.get("yaw", 0.0)), float(s.get("crouch", 0.0)), float(s.get("pitch", 0.0)))
		out["fixture:%d" % node.get_instance_id()] = history
	return out


## The aim arc of this PC's player now ({} without a player): from its crosshair at its marker's
## launch speed.
func aim_now() -> Dictionary:
	var me := WorldSync.local_player()
	if me == null or me.loadout == null or not is_inside_tree():
		return {}
	var view := me.crosshair_transform()
	var velocity := Ballistics.launch_velocity(-view.basis.z, me.loadout.launch_speed())
	return trace(get_world_3d().direct_space_state, WorldSync.world, view.origin, velocity, gravity_now(),
		Balance.active().projectile_lifetime, histories_now(me.user_id), config(), Balance.active().projectile_radius)


## The flight of a ball from `origin` at `velocity`, run like the host's (ProjectileFlight: world rays
## when `space` is given, portals and bounds of `world`, the volumes posed from `targets`, key ->
## PoseHistory, with `config`) to its terminal result or the end of `lifetime_sec`:
## {lines (segment pairs, one point per POINT_STEP_MS, broken at portals), kind (ProjectileFlight.Kind),
## point, time (s after launch), distance (straight from the origin), target (key or ""), part (volume
## name or "")}.
static func trace(space: PhysicsDirectSpaceState3D, world: MatchWorld, origin: Vector3, velocity: Vector3, gravity_v: Vector3,
		lifetime_sec: float, targets: Dictionary = {}, player_config: PlayerConfig = null, radius := 0.0) -> Dictionary:
	var flight := ProjectileFlight.launch("", 0, 0.0, origin, velocity, gravity_v, lifetime_sec, 0.0, radius)
	var lines := PackedVector3Array()
	var last := origin
	var to := 0.0
	var steps := 0
	var limit := int(ceil(maxf(0.0, lifetime_sec) * 1000.0 / POINT_STEP_MS)) + 2
	while steps < limit:
		steps += 1
		to += POINT_STEP_MS
		var hops := flight.hops
		var result := flight.advance(space, to, world, targets, player_config)
		var at: Vector3 = result.point if not result.is_empty() else flight.position_at(flight.t)
		if flight.hops == hops:
			lines.append(last)
			lines.append(at)
		last = at
		if not result.is_empty():
			return {lines = lines, kind = int(result.kind), point = at, time = float(result.time) * 0.001, distance = origin.distance_to(at),
				target = str(result.get("target", "")), part = str(result.get("part", ""))}
	return {lines = lines, kind = ProjectileFlight.Kind.EXPIRED, point = last, time = lifetime_sec, distance = origin.distance_to(last),
		target = "", part = ""}


static func part_name(index: int) -> String:
	return String(StickmanHitboxes.NAMES[index]) if index >= 0 and index < StickmanHitboxes.NAMES.size() else ""


# --- Drawing -------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not show_hitboxes and not show_shots:
		return
	_aim_timer -= delta
	if show_shots and _aim_timer <= 0.0:
		_aim_timer = AIM_REFRESH_SEC
		aim = aim_now()
	redraw()


## Rebuilds the lines from what is shown (tests call it directly).
func redraw() -> void:
	var lines := PackedVector3Array()
	var colors := PackedColorArray()
	if show_hitboxes:
		var poses := poses_now()
		for key: String in poses:
			add_pose(poses[key] as StickmanHitboxes.Pose, lines, colors)
	if show_shots:
		add_trace(aim, ARC_COLOR, lines, colors)
		for shot in shots:
			var result := shot.result as Dictionary
			var color := FLYING_COLOR if result.is_empty() else KIND_COLORS[clampi(int(result.kind), 0, KIND_COLORS.size() - 1)]
			add_trace(shot.predicted as Dictionary, Color(color, 0.6), lines, colors)
			if not result.is_empty():
				add_mark(result.point as Vector3, color, lines, colors)
	_mesh.clear_surfaces()
	segments_drawn = mini(lines.size() / 2, MAX_SEGMENTS)
	if segments_drawn == 0:
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in segments_drawn * 2:
		_mesh.surface_set_color(colors[i])
		_mesh.surface_add_vertex(lines[i])
	_mesh.surface_end()


static func add_pose(pose: StickmanHitboxes.Pose, lines: PackedVector3Array, colors: PackedColorArray) -> void:
	if pose == null:
		return
	for i in pose.size():
		var ring := capsule_lines(pose.a[i], pose.b[i], pose.radius[i] + SURFACE_MARGIN)
		lines.append_array(ring)
		var color := HEAD_COLOR if pose.part(i) == StickmanHitboxes.Part.HEAD else BODY_COLOR
		for _j in ring.size():
			colors.append(color)


static func add_trace(traced: Dictionary, color: Color, lines: PackedVector3Array, colors: PackedColorArray) -> void:
	if traced.is_empty():
		return
	var path := traced.lines as PackedVector3Array
	lines.append_array(path)
	for _i in path.size():
		colors.append(color)
	add_mark(traced.point as Vector3, KIND_COLORS[clampi(int(traced.kind), 0, KIND_COLORS.size() - 1)], lines, colors)


## A small three-axis cross at `point`.
static func add_mark(point: Vector3, color: Color, lines: PackedVector3Array, colors: PackedColorArray) -> void:
	for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		lines.append(point - axis * MARK_SIZE)
		lines.append(point + axis * MARK_SIZE)
		colors.append(color)
		colors.append(color)


## Wire lines (segment pairs) of the capsule from `a` to `b` with radius `r`: rings around both ends,
## four lines along its side and half circles over both caps in two planes; a sphere (a == b) as
## three great circles. Every point lies at distance `r` from the segment.
static func capsule_lines(a: Vector3, b: Vector3, r: float, segments := RING_SEGMENTS) -> PackedVector3Array:
	var out := PackedVector3Array()
	var axis := b - a
	var length := axis.length()
	var dir := axis / length if length > 1e-5 else Vector3.UP
	var u := dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.BACK).normalized()
	var v := dir.cross(u)
	var n := maxi(segments, 4)
	if length <= 1e-5:
		for plane: Array in [[u, v], [u, dir], [v, dir]]:
			_arc(out, a, plane[0], plane[1], r, 0.0, TAU, n)
		return out
	for center: Vector3 in [a, b]:
		_arc(out, center, u, v, r, 0.0, TAU, n)
	for k in 4:
		var angle := TAU * float(k) / 4.0
		var offset := (u * cos(angle) + v * sin(angle)) * r
		out.append(a + offset)
		out.append(b + offset)
	for side: Vector3 in [u, v]:
		_arc(out, b, side, dir, r, 0.0, PI, n / 2)
		_arc(out, a, side, -dir, r, 0.0, PI, n / 2)
	return out


## Segment pairs along the circle centre + r (cos t · x + sin t · y) for t from t0 to t1.
static func _arc(out: PackedVector3Array, center: Vector3, x: Vector3, y: Vector3, r: float, t0: float, t1: float, count: int) -> void:
	for i in count:
		var s0 := t0 + (t1 - t0) * float(i) / float(count)
		var s1 := t0 + (t1 - t0) * float(i + 1) / float(count)
		out.append(center + (x * cos(s0) + y * sin(s0)) * r)
		out.append(center + (x * cos(s1) + y * sin(s1)) * r)
