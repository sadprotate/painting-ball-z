class_name NetProp
extends RigidBody3D
## Host-simulated networked physics object that players can pick up, carry, drop and throw
## (docs/features/interactions.md "Props and ownership"). The beach ball is one instance.
##
## Host: a normal RigidBody3D. It alone decides the exclusive holder (first valid request wins),
## detects impacts and sends compact snapshots (WorldSync, unreliable) while the prop moves, plus
## a keyframe every second. Clients: a frozen kinematic copy interpolated through SnapshotBuffer.
## While held, the prop is frozen with collisions off on every peer and follows the holder's hold
## point computed locally from that player's pose, so the holder sees it in hand without delay.
## Players do not collide with props (no standing on or getting stuck on them); instead the host
## pushes a prop away from any player walking into it. A prop that leaves the playable bounds is
## returned to where the map placed it (technical recovery; there is no manual reset).

signal holder_changed(user_id: String)

const PROP_LAYER := 4
const PROP_MASK := 1 | 4  # world, props
const SNAPSHOT_SIZE := 37
const FLAG_SLEEPING := 1
const KEYFRAME_MS := 1000

## Stable id on the wire ("" = node path relative to the map root).
@export var net_id := ""
@export var prompt := "Pick up"
## Collision radius, used for carrying clearance and player pushes.
@export var radius := 0.28
## How strongly a walking player pushes the prop (multiplier of the player's approach speed).
@export var push_strength := 1.3
## Sound ids: <prefix>_pickup, <prefix>_throw, <prefix>_drop, <prefix>_impact_<surface id>
## (falls back to the surface's impact sound).
@export var sound_prefix: StringName = &"ball"
## Minimum velocity change (m/s) that counts as an audible impact.
@export var min_impact_speed := 0.9

var net_index := -1
var holder := ""

var _home: Transform3D
var _tp := 0
var _prev_velocity := Vector3.ZERO
var _impact_cooldown := 0.0
var _impact_seq := 0
var _impact_strength := 0.0
var _impact_surface := 0
var _rest_sends := 0
var _last_keyframe := 0
# Clients
var _buffer: SnapshotBuffer
var _seen_impact := -1


func _ready() -> void:
	add_to_group(&"net_entity")
	add_to_group(&"interactable")
	_home = global_transform
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	can_sleep = true
	_set_collisions(true)
	if not Session.is_host:
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
	sleeping_state_changed.connect(func() -> void:
		if sleeping:
			_rest_sends = 3)


# --- Interactable ---------------------------------------------------------------------------

func interaction_prompt(_player: PlayerCharacter) -> String:
	return prompt if holder == "" else ""


func host_interact(player: PlayerCharacter) -> void:
	if holder != "":
		return
	_set_holder(player.user_id)
	_play(&"pickup")
	WorldSync.broadcast_entity(self, &"pickup")
	GameNoise.emit_noise(global_position, net_id, &"interaction", GameNoise.config.interaction * 0.5)


## Host: lets go of the prop. pos/dir come from the holder's machine and are checked against the
## host's view of the holder (distance to the expected hold point, clear path from the eye).
func host_release(player: PlayerCharacter, throw: bool, pos: Vector3, dir: Vector3) -> void:
	if holder == "":
		return
	var expected := player.get_hold_point(radius) if player else global_position
	if not pos.is_finite() or pos.distance_to(expected) > 1.5 or (player and not _clear_path(player, pos)):
		pos = expected
	if player and (not dir.is_finite() or dir.length() < 0.5):
		dir = player.aim_forward()
	dir = dir.normalized() if dir.is_finite() and dir.length() > 0.001 else Vector3.ZERO
	var cfg := player.config if player else PlayerConfig.load_default()
	var base := player.velocity if player else Vector3.ZERO
	var speed := cfg.throw_speed if throw else cfg.drop_speed
	_set_holder("")
	global_position = pos
	freeze = false
	linear_velocity = base * (1.0 if throw else 0.5) + dir * speed
	angular_velocity = dir.cross(Vector3.UP) * (-6.0 if throw else -1.0)
	_prev_velocity = linear_velocity
	_rest_sends = 3
	var event := &"throw" if throw else &"drop"
	_play(event)
	WorldSync.broadcast_entity(self, event)


func _clear_path(player: PlayerCharacter, pos: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(player.aim_transform().origin, pos, 1)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


# --- State (reliable changes and Batch 04 snapshots) ----------------------------------------

func get_state() -> Dictionary:
	return {
		holder = holder, tp = _tp, t = Time.get_ticks_msec(), pos = global_position,
		rot = global_basis.get_rotation_quaternion(), vel = linear_velocity, ang = angular_velocity,
	}


func apply_state(state: Dictionary, event: StringName = &"") -> void:
	var pos: Vector3 = state.get("pos", global_position)
	var rot: Quaternion = state.get("rot", Quaternion.IDENTITY)
	if not pos.is_finite():
		return
	_tp = int(state.get("tp", _tp))
	_set_holder(str(state.get("holder", "")))
	if holder == "":
		global_transform = Transform3D(Basis(rot.normalized()), pos)
		if Session.is_host and _frozen_velocity != null:
			# B06-W06: restored while the session is frozen: stay still, resume with this motion.
			_frozen_velocity = [state.get("vel", Vector3.ZERO), state.get("ang", Vector3.ZERO)]
		elif Session.is_host:
			freeze = false
			linear_velocity = state.get("vel", Vector3.ZERO)
			angular_velocity = state.get("ang", Vector3.ZERO)
		else:
			_ensure_buffer()
			_buffer.clear()
			_buffer.push(int(state.get("t", 0)), {pos = pos, rot = rot, vel = state.get("vel", Vector3.ZERO)}, Time.get_ticks_msec())
	if event != &"":
		_play(event)


# --- Snapshots (WorldSync) ------------------------------------------------------------------

## Host: true when this prop should be included in the next unreliable snapshot packet.
func wants_snapshot(now_ms: int) -> bool:
	if holder != "":
		return false
	if not sleeping:
		return true
	if _rest_sends > 0:
		_rest_sends -= 1
		return true
	if now_ms - _last_keyframe >= KEYFRAME_MS:
		_last_keyframe = now_ms
		return true
	return false


func encode_snapshot(now_ms: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(SNAPSHOT_SIZE)
	b.encode_u16(0, net_index)
	b.encode_u32(2, now_ms & 0xFFFFFFFF)
	var pos := global_position
	b.encode_float(6, pos.x)
	b.encode_float(10, pos.y)
	b.encode_float(14, pos.z)
	var q := global_basis.get_rotation_quaternion().normalized()
	b.encode_s16(18, int(roundf(q.x * 32767.0)))
	b.encode_s16(20, int(roundf(q.y * 32767.0)))
	b.encode_s16(22, int(roundf(q.z * 32767.0)))
	b.encode_s16(24, int(roundf(q.w * 32767.0)))
	var v := linear_velocity.clamp(Vector3.ONE * -1000.0, Vector3.ONE * 1000.0)
	b.encode_half(26, v.x)
	b.encode_half(28, v.y)
	b.encode_half(30, v.z)
	b.encode_u8(32, FLAG_SLEEPING if sleeping else 0)
	b.encode_u8(33, _tp & 0xFF)
	b.encode_u8(34, _impact_seq & 0xFF)
	b.encode_u8(35, int(roundf(clampf(_impact_strength, 0.0, 1.0) * 255.0)))
	b.encode_u8(36, _impact_surface & 0xFF)
	return b


## Decodes one snapshot record; {} when short or not finite.
static func decode_snapshot(b: PackedByteArray, offset: int) -> Dictionary:
	if b.size() < offset + SNAPSHOT_SIZE:
		return {}
	var pos := Vector3(b.decode_float(offset + 6), b.decode_float(offset + 10), b.decode_float(offset + 14))
	var q := Quaternion(b.decode_s16(offset + 18) / 32767.0, b.decode_s16(offset + 20) / 32767.0,
		b.decode_s16(offset + 22) / 32767.0, b.decode_s16(offset + 24) / 32767.0)
	var vel := Vector3(b.decode_half(offset + 26), b.decode_half(offset + 28), b.decode_half(offset + 30))
	if not (pos.is_finite() and vel.is_finite()) or q.length_squared() < 0.5:
		return {}
	return {
		index = b.decode_u16(offset), t = b.decode_u32(offset + 2), pos = pos, rot = q.normalized(),
		vel = vel, flags = b.decode_u8(offset + 32), tp = b.decode_u8(offset + 33),
		impact_seq = b.decode_u8(offset + 34), impact_strength = b.decode_u8(offset + 35) / 255.0,
		impact_surface = b.decode_u8(offset + 36),
	}


# --- Authority changes and freeze (Batch 04, recovery.md) -----------------------------------

var _frozen_velocity: Variant = null  # host, while the session is frozen: [linear, angular]


## This peer became (true) or stopped being (false) the host: switch between the authoritative
## rigid body and the interpolated kinematic copy, keeping the current pose and motion.
func on_authority_changed(as_host: bool) -> void:
	_frozen_velocity = null
	if as_host:
		var vel := Vector3.ZERO
		if _buffer and not _buffer.is_empty():
			vel = _buffer.sample(Time.get_ticks_msec()).get("vel", Vector3.ZERO)
			_buffer.clear()
		if holder == "":
			freeze = false
			linear_velocity = vel
			angular_velocity = Vector3.ZERO
			_prev_velocity = vel
			sleeping = false
			_rest_sends = 3
	else:
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
		_ensure_buffer()
		_buffer.clear()


## Host: holds the simulation still while the session is frozen (host change, recovery) and
## resumes with the same motion afterwards.
func set_sim_frozen(on: bool) -> void:
	if not Session.is_host or holder != "":
		return
	if on and _frozen_velocity == null:
		_frozen_velocity = [linear_velocity, angular_velocity]
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
	elif not on and _frozen_velocity != null:
		freeze = false
		linear_velocity = _frozen_velocity[0]
		angular_velocity = _frozen_velocity[1]
		_frozen_velocity = null


## Client: queue a host snapshot.
func push_snapshot(s: Dictionary) -> void:
	if Session.is_host or holder != "":
		return
	_ensure_buffer()
	if int(s.tp) != _tp:
		_tp = int(s.tp)
		_buffer.clear()  # returned home: snap, do not slide
	_buffer.push(int(s.t), s, Time.get_ticks_msec())
	var seq := int(s.impact_seq)
	if _seen_impact == -1:
		_seen_impact = seq
	elif seq != _seen_impact:
		_seen_impact = seq
		# Play when the interpolated copy reaches the bounce, not when the packet arrives.
		var surface := SurfaceLibrary.get_default().by_index(int(s.impact_surface))
		var strength := float(s.impact_strength)
		get_tree().create_timer(_buffer.delay_ms / 1000.0).timeout.connect(func() -> void:
			if is_inside_tree():
				_play_impact(strength, surface))


# --- Simulation -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	if holder != "":
		_follow_holder()
		return
	if Session.is_host and WorldSync.world:
		_push_by_players()
		if WorldSync.world.is_out_of_bounds(global_position):
			_return_home()


func _process(_delta: float) -> void:
	if holder != "":
		_follow_holder()
	elif not Session.is_host and _buffer and not _buffer.is_empty():
		var s := _buffer.sample(Time.get_ticks_msec())
		global_transform = Transform3D(Basis(s.get("rot", Quaternion.IDENTITY)), s.pos)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var velocity := state.linear_velocity
	if state.get_contact_count() > 0 and _impact_cooldown <= 0.0:
		var change := (velocity - _prev_velocity).length()
		if change > min_impact_speed:
			_impact_cooldown = 0.08
			_host_impact(clampf(change / 8.0, 0.0, 1.0), SurfaceLibrary.surface_of(state.get_contact_collider_object(0)))
	_prev_velocity = velocity


func _host_impact(strength: float, surface: SurfaceDefinition) -> void:
	if not Session.is_host:
		return
	_impact_seq = (_impact_seq + 1) & 0xFF
	_impact_strength = strength
	_impact_surface = SurfaceLibrary.get_default().index_of(surface)
	_play_impact(strength, surface)
	GameNoise.emit_noise(global_position, net_id, &"impact", strength * GameNoise.config.impact_scale, surface.id, surface.noise_multiplier)


## Host: players walking into the prop push it away (players never collide with props).
func _push_by_players() -> void:
	for p: PlayerCharacter in WorldSync.players.values():
		var to := global_position - p.global_position
		if to.y < -radius or to.y > p.config.standing_height + radius:
			continue
		var flat := Vector3(to.x, 0.0, to.z)
		var distance := flat.length()
		var reach := radius + p.config.radius + 0.03
		if distance >= reach or distance < 0.001:
			continue
		var normal := flat / distance
		var approach := Vector3(p.velocity.x, 0.0, p.velocity.z).dot(normal)
		var wanted := maxf(approach * push_strength, 0.0) + (reach - distance) * 4.0
		var along := linear_velocity.dot(normal)
		if along < wanted:
			sleeping = false
			apply_central_impulse(normal * (wanted - along) * mass)


func _return_home() -> void:
	AppLog.info("world", "%s left the playable area; returned to its start position." % net_id)
	_tp = (_tp + 1) & 0xFF
	global_transform = _home
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_velocity = Vector3.ZERO
	WorldSync.broadcast_entity(self)


func _follow_holder() -> void:
	var player: PlayerCharacter = WorldSync.players.get(holder)
	if player == null:
		return
	var point := player.get_hold_point(radius)
	global_transform = Transform3D(Basis(Vector3.UP, player.rotation.y), point)
	player.hold_point = point


func _set_holder(user_id: String) -> void:
	if user_id == holder:
		return
	var previous: PlayerCharacter = WorldSync.players.get(holder)
	if previous:
		previous.hold_point = null
	holder = user_id
	if holder != "":
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
		_set_collisions(false)
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		_follow_holder()
	else:
		_set_collisions(true)
		if not Session.is_host:
			freeze = true
	holder_changed.emit(holder)


func _set_collisions(enabled: bool) -> void:
	collision_layer = PROP_LAYER if enabled else 0
	collision_mask = PROP_MASK if enabled else 0


func _ensure_buffer() -> void:
	if _buffer == null:
		_buffer = SnapshotBuffer.new()
		_buffer.delay_ms = float(ProjectSettings.get_setting("game/interpolation_delay_ms", 100))


func _play(event: StringName) -> void:
	Audio.play_at(StringName("%s_%s" % [sound_prefix, event]), global_position, 0.0, randf_range(0.96, 1.04))


func _play_impact(strength: float, surface: SurfaceDefinition) -> void:
	var id := StringName("%s_impact_%s" % [sound_prefix, surface.id])
	if not Audio.has_sound(id):
		id = surface.impact_sound
	Audio.play_at(id, global_position, linear_to_db(lerpf(0.12, 1.0, strength)), lerpf(1.08, 0.94, strength) * randf_range(0.97, 1.03))
