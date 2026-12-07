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
##     player now). `rewind_ms(shooter)` = the shooter's view delay (interpolation delay + its one-way
##     delay `one_way_ms`, PBZ-039; capped by `[online] lag_comp_max_ms`); PoseHistory.sweep() tests a flight step
##     against the targets as the shooter saw them.
## PBZ-038 (CMB-08): the host simulates every accepted shot as a ProjectileFlight (world collision,
## arena bounds, lifetime; one terminal result, `flight_ended`), at most MAX_FLIGHTS at once; every
## peer draws the balls in a PaintballView under the match world: its own shots at once from the
## prediction (`Markers.local_shot`), other players' from `remote_shot`.
## PBZ-039 (CMB-09): the same steps hit players (swept stickman volumes posed from `histories`,
## `rewind_ms(shooter)` earlier, ball radius `projectile_radius`): BODY or HEAD with the target;
## a shot whose origin no recent eye of the shooter can see ends at once on that wall
## (`muzzle_blocked`).
## Nothing here is recoverable state: records, flights, histories and balls are transient
## (projectiles in flight at a host migration are voided, combat.md); everything resets with the
## match world and the host.

## Every peer: an accepted shot of another player: {seq (16 bits), stamp (host ms), origin,
## direction (unit), barrel, velocity}.
signal remote_shot(user_id: String, shot: Dictionary)
## Host: a projectile ended (once per accepted shot): result {kind (ProjectileFlight.Kind), point,
## normal, time (host ms), collider (world hits), target and part (player hits), muzzle (true when
## the shot started behind geometry)}.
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
	ended_world = 0, ended_out = 0, ended_expired = 0, ended_body = 0, ended_head = 0, muzzle_blocked = 0}
## Host: user id -> PoseHistory.
## PBZ-039: recent one-way delays of each client's fire requests, user id -> [[host ms received,
## host ms received - stamp], ...] (at most FIRE_DELAY_SAMPLES, FIRE_DELAY_WINDOW_MS old).
var fire_delays: Dictionary = {}
const FIRE_DELAY_SAMPLES := 32
const FIRE_DELAY_WINDOW_MS := 3000.0
var histories: Dictionary = {}

var _out := PackedByteArray()  # host: records waiting for the next packets
var _send_accum := 0.0
var _flights: Array[ProjectileFlight] = []  # host, oldest first
var _view: PaintballView
var _config := PlayerConfig.load_default()  # every stickman shares the default proportions


func _ready() -> void:
	Markers.shot_fired.connect(_on_shot_fired)
	Markers.local_shot.connect(_on_local_shot)
	remote_shot.connect(_on_remote_shot)
	Session.state_changed.connect(_on_state)
	Session.host_changed.connect(func(_user: String) -> void: _reset())


func _reset() -> void:
	_out.clear()
	histories.clear()
	fire_delays.clear()
	_flights.clear()
	if is_instance_valid(_view):
		_view.clear()


func _on_state(state: Session.State) -> void:
	if state != Session.State.ACTIVE:
		_reset()


## The shooter's view delay in ms: remote players are drawn `interpolation_delay_ms` in the past,
## and a client sees them a further one-way delay late (`one_way_ms`); capped by `lag_comp_max_ms`.
func rewind_ms(shooter: String) -> float:
	var delay := float(ProjectSettings.get_setting("game/interpolation_delay_ms", 100))
	if shooter != Session.local_user_id():
		delay += one_way_ms(shooter)
	return clampf(delay, 0.0, float(Product.online("lag_comp_max_ms", 250.0)))


## Host, PBZ-039: a client's one-way delay in ms. Its interpolation buffers show other players
## the smallest recent transit delay late (SnapshotBuffer: minimum offset), so this is the smallest
## delay (host receipt − stamp) of its fire requests in the last FIRE_DELAY_WINDOW_MS: measured on
## the gameplay path the shots take, in host time (it includes the client's clock error, which its
## stamps carry too). Without recent requests: half its round trip (`Session.pings`).
func one_way_ms(user: String) -> float:
	var now := Session.host_msec()
	var best := INF
	for sample: PackedFloat64Array in fire_delays.get(user, []):
		if now - sample[0] <= FIRE_DELAY_WINDOW_MS:
			best = minf(best, sample[1])
	return best if is_finite(best) else float(Session.pings.get(user, 0)) * 0.5


func _note_fire_delay(user: String, stamp: float) -> void:
	var now := Session.host_msec()
	var samples: Array = fire_delays.get(user, [])
	samples.append(PackedFloat64Array([now, maxf(0.0, now - stamp)]))
	while samples.size() > FIRE_DELAY_SAMPLES or now - (samples[0] as PackedFloat64Array)[0] > FIRE_DELAY_WINDOW_MS:
		samples.pop_front()
	fire_delays[user] = samples


func describe() -> String:
	return "shots sent %d in %d packets (largest %d B), received %d in %d, refused %d · %d in flight (world %d, body %d, head %d, out %d, expired %d, muzzle %d) · %d balls drawn" % [
		stats.records_sent, stats.packets_sent, stats.largest_packet, stats.records_received, stats.packets_received, stats.bad_packets,
		_flights.size(), stats.ended_world, stats.ended_body, stats.ended_head, stats.ended_out, stats.ended_expired, stats.muzzle_blocked,
		visual_count()]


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
	if user != Session.local_user_id():
		_note_fire_delay(user, float(shot.time))
	var flight := ProjectileFlight.launch(user, int(shot.seq), float(shot.time), shot.origin, shot.velocity, _gravity(),
		Balance.active().projectile_lifetime, rewind_ms(user), Balance.active().projectile_radius)
	stats.flights_started += 1
	var blocked := ProjectileFlight.muzzle_blocked(_space(), _recent_eyes(user, float(shot.time)), shot.origin)
	if not blocked.is_empty():
		stats.muzzle_blocked += 1
		blocked.kind = ProjectileFlight.Kind.WORLD
		blocked.time = flight.stamp
		blocked.muzzle = true
		_end_flight(flight, blocked)
	else:
		_flights.append(flight)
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


func _space() -> PhysicsDirectSpaceState3D:
	var world := WorldSync.world
	return world.get_world_3d().direct_space_state if world != null and world.is_inside_tree() else null


## The shooter's eye now (the host's copy) and as recorded around the shot's stamp, back to the
## longest rewind: where the owner may have been when it fired.
func _recent_eyes(user: String, stamp: float) -> Array[Vector3]:
	var eyes: Array[Vector3] = []
	var player := WorldSync.players.get(user) as PlayerCharacter
	if player != null:
		eyes.append(player.aim_transform().origin)
	var history := histories.get(user) as PoseHistory
	if history != null and history.size() > 0:
		var back := float(Product.online("lag_comp_max_ms", 250.0))
		var t := minf(stamp, history.newest_time())
		while t >= stamp - back and t >= history.oldest_time():
			eyes.append(history.eye(t, _config))
			t -= 50.0
	return eyes


func _advance_flights() -> void:
	if _flights.is_empty():
		return
	var space := _space()
	var now := Session.host_msec()
	var still: Array[ProjectileFlight] = []
	for flight in _flights:
		var result := flight.advance(space, now, WorldSync.world, histories, _config)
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
		ProjectileFlight.Kind.HEAD: stats.ended_head += 1
		_: stats.ended_body += 1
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
