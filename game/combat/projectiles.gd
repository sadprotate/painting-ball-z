extends Node
## PBZ-178 (GAME.md §4.1, combat.md "Networked projectile model", CMB-06, CMB-20, NET-12):
## the networked paintball. Autoload "Projectiles".
##
## Model: the owner's fire request (Markers, PBZ-030) is validated by the host, which alone
## simulates the authoritative projectile and decides its result; every peer draws the paintball
## from the accepted shot. This prototype carries the two network parts the later tasks build on:
##   - Shot broadcast: every accepted shot (Markers.shot_fired) becomes a 24-byte ShotCodec record;
##     the host batches them `game/shot_send_rate` (30) times a second into `_rpc_shots` packets (unreliable, ≤ 45 records,
##     below the 1170-byte EOS limit) to every client. A client decodes them, restores the stamp,
##     derives the launch velocity from the recorded barrel tier and announces other players' shots
##     with `remote_shot` (its own shots it already draws from its prediction). The host announces
##     other players' accepted shots locally the same way. A lost packet loses only cosmetic balls.
##   - Lag compensation: the host records every player's hit-pose inputs per physics frame in a
##     PoseHistory (remote players as its proxy shows them, `interpolation_delay_ms` behind; its own
##     player now). `rewind_ms(shooter)` = the shooter's view delay (interpolation delay + half its
##     round trip, capped by `[online] lag_comp_max_ms`); PoseHistory.sweep() tests a flight step
##     against the targets as the shooter saw them.
## PBZ-038 (CMB-08): the host simulates every accepted shot as a ProjectileFlight (world collision,
## arena bounds, lifetime; one terminal result, `flight_ended`), at most MAX_FLIGHTS at once; every
## peer draws the balls in a PaintballView under the match world: its own shots at once from the
## prediction (`Markers.local_shot`), other players' from `remote_shot`.
## Nothing here is recoverable state: records, flights, histories and balls are transient
## (projectiles in flight at a host migration are voided, combat.md); everything resets with the
## match world and the host.

## Every peer: an accepted shot of another player: {seq (16 bits), stamp (host ms), origin,
## direction (unit), barrel, velocity}.
signal remote_shot(user_id: String, shot: Dictionary)
## Host: a projectile ended (once per accepted shot): result {kind (ProjectileFlight.Kind), point,
## normal, time (host ms), collider (world hits)}.
signal flight_ended(user_id: String, seq: int, result: Dictionary)

## Host: projectiles in flight at most (8 players × 20 shots/s × 8 s lifetime = 1280; the oldest
## ends as expired beyond it).
const MAX_FLIGHTS := 2048
## Visual muzzle of the local first-person view, in camera space (right, down, forward).
const LOCAL_MUZZLE := Vector3(0.14, -0.13, -0.45)

## Diagnostics and tests: records/packets/bytes the host sent, records/packets this peer received,
## packets refused (malformed), largest packet in bytes, records of unknown shooters.
var stats := {records_sent = 0, packets_sent = 0, bytes_sent = 0, records_received = 0, packets_received = 0,
	bad_packets = 0, largest_packet = 0, unknown_shooter = 0, flights_started = 0, flights_overflow = 0,
	ended_world = 0, ended_out = 0, ended_expired = 0, ended_players = 0}
## Host: user id -> PoseHistory.
var histories: Dictionary = {}

var _out := PackedByteArray()  # host: records waiting for the next packets
var _send_accum := 0.0
var _flights: Array[ProjectileFlight] = []  # host, oldest first
var _view: PaintballView


func _ready() -> void:
	Markers.shot_fired.connect(_on_shot_fired)
	Markers.local_shot.connect(_on_local_shot)
	remote_shot.connect(_on_remote_shot)
	Session.state_changed.connect(_on_state)
	Session.host_changed.connect(func(_user: String) -> void: _reset())


func _reset() -> void:
	_out.clear()
	histories.clear()
	_flights.clear()
	if is_instance_valid(_view):
		_view.clear()


func _on_state(state: Session.State) -> void:
	if state != Session.State.ACTIVE:
		_reset()


## The shooter's view delay in ms: remote players are drawn `interpolation_delay_ms` in the past,
## and a client sees them a further half round trip late; capped by `lag_comp_max_ms`.
func rewind_ms(shooter: String) -> float:
	var delay := float(ProjectSettings.get_setting("game/interpolation_delay_ms", 100))
	if shooter != Session.local_user_id():
		delay += float(Session.pings.get(shooter, 0)) * 0.5
	return clampf(delay, 0.0, float(Product.online("lag_comp_max_ms", 250.0)))


func describe() -> String:
	return "shots sent %d in %d packets (largest %d B), received %d in %d, refused %d · %d in flight (world %d, out %d, expired %d) · %d balls drawn" % [
		stats.records_sent, stats.packets_sent, stats.largest_packet, stats.records_received, stats.packets_received, stats.bad_packets,
		_flights.size(), stats.ended_world, stats.ended_out, stats.ended_expired, visual_count()]


## Host: projectiles still in flight.
func flights_in_air() -> int:
	return _flights.size()


## Balls drawn on this peer.
func visual_count() -> int:
	return _view.count() if is_instance_valid(_view) else 0


## This peer's PaintballView in the current match world (made on first use), or null.
func view() -> PaintballView:
	if is_instance_valid(_view) and _view.is_inside_tree():
		return _view
	var world := WorldSync.world
	if world == null or not world.is_inside_tree():
		return null
	_view = PaintballView.new()
	_view.world = world
	_view.lifetime_ms = Balance.active().projectile_lifetime * 1000.0
	world.add_child(_view)
	return _view


## Paint colour of a player's balls: the team colour, the FFA player colour, else the default.
static func paint_color(user: String) -> Color:
	var color: Variant = Groups.skin_color(user)
	return color if color is Color else PaintballView.PAINT_DEFAULT


func _gravity() -> Vector3:
	return Ballistics.gravity(Balance.active(), WorldSync.world.gravity_multiplier_value() if WorldSync.world != null else 1.0)


# --- Visuals (every peer) ---------------------------------------------------------------------

func _on_local_shot(_seq: int, shot: Dictionary) -> void:
	var v := view()
	var player := WorldSync.local_player()
	if v == null or player == null:
		return
	var loadout := shot.loadout as Loadout
	var speed := loadout.launch_speed() if loadout != null else Balance.active().barrel_speed_at(0)
	var aim := player.crosshair_transform()
	v.add_ball(float(shot.stamp), shot.origin, Ballistics.launch_velocity(shot.direction, speed), _gravity(),
		aim.basis * LOCAL_MUZZLE, paint_color(player.user_id))


func _on_remote_shot(user: String, shot: Dictionary) -> void:
	var v := view()
	if v == null:
		return
	var offset := Vector3.ZERO
	var shooter := WorldSync.players.get(user) as PlayerCharacter
	if shooter != null:
		# The leading hand holds the barrel (StickmanHitboxes glove_l); the muzzle is just ahead of it.
		var pose := shooter.hit_pose()
		offset = pose.a[7] + (shot.direction as Vector3) * 0.15 - (shot.origin as Vector3)
	v.add_ball(float(shot.stamp), shot.origin, shot.velocity, _gravity(), offset, paint_color(user))


# --- Host -------------------------------------------------------------------------------------

func _on_shot_fired(user: String, shot: Dictionary) -> void:
	if not Session.is_host:
		return
	var loadout := shot.loadout as Loadout
	_flights.append(ProjectileFlight.launch(user, int(shot.seq), float(shot.time), shot.origin, shot.velocity, _gravity(),
		Balance.active().projectile_lifetime))
	stats.flights_started += 1
	if _flights.size() > MAX_FLIGHTS:
		var oldest := _flights.pop_front() as ProjectileFlight
		stats.flights_overflow += 1
		_end_flight(oldest, {kind = ProjectileFlight.Kind.EXPIRED, point = oldest.position_at(oldest.t), normal = Vector3.ZERO, time = oldest.t})
	var order := int(Session.roster.get(user, {}).get("order", 0))
	_out.append_array(ShotCodec.encode(order, int(shot.seq), int(shot.time), shot.origin, shot.direction,
		loadout.barrel_tier if loadout != null else 0))
	if user != Session.local_user_id():
		remote_shot.emit(user, {seq = int(shot.seq) & 0xFFFF, stamp = int(shot.time), origin = shot.origin,
			direction = shot.direction, barrel = loadout.barrel_tier if loadout != null else 0, velocity = shot.velocity})


func _physics_process(delta: float) -> void:
	if not Session.is_host or Session.state != Session.State.ACTIVE or WorldSync.world == null:
		return
	_record_poses()
	_advance_flights()
	_send_accum += delta
	var interval := 1.0 / maxf(1.0, float(ProjectSettings.get_setting("game/shot_send_rate", 30.0)))
	if _send_accum >= interval:
		_send_accum = fmod(_send_accum, interval)
		_flush()


func _advance_flights() -> void:
	if _flights.is_empty():
		return
	var space := WorldSync.world.get_world_3d().direct_space_state
	var now := Session.host_msec()
	var still: Array[ProjectileFlight] = []
	for flight in _flights:
		var result := flight.advance(space, now, WorldSync.world)
		if result.is_empty():
			still.append(flight)
		else:
			_end_flight(flight, result)
	_flights = still


func _end_flight(flight: ProjectileFlight, result: Dictionary) -> void:
	match int(result.kind):
		ProjectileFlight.Kind.WORLD: stats.ended_world += 1
		ProjectileFlight.Kind.OUT: stats.ended_out += 1
		ProjectileFlight.Kind.EXPIRED: stats.ended_expired += 1
		_: stats.ended_players += 1
	flight_ended.emit(flight.user, flight.seq, result)


func _record_poses() -> void:
	var now := Session.host_msec()
	var behind := float(ProjectSettings.get_setting("game/interpolation_delay_ms", 100))
	var me := Session.local_user_id()
	for user: String in WorldSync.players:
		var player := WorldSync.players[user] as PlayerCharacter
		if not histories.has(user):
			histories[user] = PoseHistory.new()
		(histories[user] as PoseHistory).record(now if user == me else now - behind, player.global_position,
			player.rotation.y, player.crouch_amount, player.pitch)
	for user: String in histories.keys():
		if not WorldSync.players.has(user):
			histories.erase(user)


func _flush() -> void:
	if _out.is_empty():
		return
	if multiplayer.get_peers().is_empty():
		_out.clear()
		return
	var chunk := ShotCodec.RECORD_SIZE * ShotCodec.MAX_PER_PACKET
	for at in range(0, _out.size(), chunk):
		var packet := _out.slice(at, mini(at + chunk, _out.size()))
		stats.records_sent += packet.size() / ShotCodec.RECORD_SIZE
		stats.packets_sent += 1
		stats.bytes_sent += packet.size()
		stats.largest_packet = maxi(int(stats.largest_packet), packet.size())
		WorldSync.send_gameplay(func() -> void: _rpc_shots.rpc(packet), false)
	_out.clear()


# --- Clients ----------------------------------------------------------------------------------

@rpc("authority", "call_remote", "unreliable")
func _rpc_shots(packet: Variant) -> void:
	if Session.is_host or Session.state != Session.State.ACTIVE:
		return
	if not packet is PackedByteArray:
		stats.bad_packets += 1
		return
	var records := ShotCodec.decode_batch(packet)
	if records.is_empty():
		stats.bad_packets += 1
		return
	stats.packets_received += 1
	var me := Session.local_user_id()
	var now := roundi(Session.host_msec())
	var balance := Balance.active()
	for record: Dictionary in records:
		stats.records_received += 1
		var user := _user_for_order(int(record.order))
		if user == "":
			stats.unknown_shooter += 1
			continue
		if user == me:
			continue  # drawn from this peer's own prediction
		var barrel := clampi(int(record.barrel), 0, balance.barrel_speeds.size() - 1)
		remote_shot.emit(user, {seq = int(record.seq), stamp = ShotCodec.unwrap(int(record.stamp), now), origin = record.origin,
			direction = record.direction, barrel = barrel,
			velocity = Ballistics.launch_velocity(record.direction, balance.barrel_speed_at(barrel))})


func _user_for_order(order: int) -> String:
	for entry: Dictionary in Session.roster.values():
		if int(entry.get("order", -1)) & 0xFF == order:
			return str(entry.get("user_id", ""))
	return ""
