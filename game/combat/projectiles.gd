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
## PBZ-040 (CMB-06, CMB-20): one terminal result per accepted shot. The host keeps a ShotLedger per
## shooter and announces results in firing order (`shot_resolved`: a later close hit waits for an
## earlier long shot; at most ShotLedger.CAPACITY held, beyond it the oldest shot is voided as a
## forced miss), and sends every result as an 18-byte ResultCodec record (`_rpc_results`, reliable,
## batched per physics frame): hits to everyone, misses only to the shooter. Every peer announces
## them with `shot_result` (presentation: the ball ends; hit feedback later).
## PBZ-044 (CMB-07): flight results carry `fired` (the shot's stamp) so Combat can tell shots fired
## at an earlier life; a player's pose history is forgotten at every host teleport
## (WorldSync.player_teleported: elimination, recovery, placement), so no hit lands on a pose from
## before it and no pose is interpolated across the jump.
## Nothing here is recoverable state: records, flights, histories and balls are transient
## (projectiles in flight at a host migration are voided, combat.md); everything resets with the
## match world and the host.

## Every peer: an accepted shot of another player: {seq (16 bits), stamp (host ms), origin,
## direction (unit), barrel, velocity}.
signal remote_shot(user_id: String, shot: Dictionary)
## Host: a projectile ended (once per accepted shot): result {kind (ProjectileFlight.Kind), point,
## normal, time (host ms), collider (world hits), target and part (player hits), muzzle (true when
## the shot started behind geometry), fired (the shot's stamp, host ms; PBZ-044), velocity (the
## ball's velocity at the contact, m/s; PBZ-045)}.
signal flight_ended(user_id: String, seq: int, result: Dictionary)
## Host, PBZ-040: the same results per shooter in firing order (sequence order of acceptance), each
## exactly once; the input of accuracy chains (PBZ-041). Forced misses carry `forced = true`.
signal shot_resolved(user_id: String, seq: int, result: Dictionary)
## Every peer, PBZ-040: a terminal result for presentation: {kind, target (user id or ""), index
## (hit volume or -1), point, forced, muzzle}; seq is the low 16 bits. Peers receive every hit and
## their own misses; the host announces all.
signal shot_result(user_id: String, seq: int, result: Dictionary)

## Host: projectiles in flight at most (8 players × 20 shots/s × 8 s lifetime = 1280; the oldest
## ends as expired beyond it).
const MAX_FLIGHTS := 2048
## Visual muzzle of the local first-person view, in camera space (right, down, forward).
const LOCAL_MUZZLE := Vector3(0.14, -0.13, -0.45)

## Diagnostics and tests: records/packets/bytes the host sent, records/packets this peer received,
## packets refused (malformed), largest packet in bytes, records of unknown shooters.
var stats := {records_sent = 0, packets_sent = 0, bytes_sent = 0, records_received = 0, packets_received = 0,
	bad_packets = 0, largest_packet = 0, unknown_shooter = 0, flights_started = 0, flights_overflow = 0,
	ended_world = 0, ended_out = 0, ended_expired = 0, ended_body = 0, ended_head = 0, muzzle_blocked = 0,
	resolved = 0, ledger_overflow = 0, results_sent = 0, result_packets = 0, results_received = 0, bad_results = 0,
	no_clock = 0, departed_flights = 0}
## PBZ-158: time spent (microseconds) and steps taken: the host's projectile step (poses recorded,
## flights advanced, results and records sent) and this peer's drawn-ball step; read by the load
## profile and the diagnostics (deltas between two readings).
var timing := {host_steps = 0, poses_usec = 0, advance_usec = 0, send_usec = 0, host_max_usec = 0,
	view_steps = 0, view_usec = 0, view_max_usec = 0}
## Host: user id -> PoseHistory.
## PBZ-039: recent one-way delays of each client's fire requests, user id -> [[host ms received,
## host ms received - stamp], ...] (at most FIRE_DELAY_SAMPLES, FIRE_DELAY_WINDOW_MS old).
var fire_delays: Dictionary = {}
const FIRE_DELAY_SAMPLES := 32
const FIRE_DELAY_WINDOW_MS := 3000.0
var histories: Dictionary = {}

var _out := PackedByteArray()  # host: records waiting for the next packets
var _ledgers: Dictionary = {}  # host: user id -> ShotLedger
var _hits_out := PackedByteArray()  # host: hit results for every peer (this physics frame)
var _misses_out: Dictionary = {}  # host: user id -> miss results for that shooter only
var _send_accum := 0.0
var _flights: Array[ProjectileFlight] = []  # host, oldest first
var _view: PaintballView
## PBZ-137: this peer's splats on the scenery (PaintMarks), made with the view.
var _marks: PaintMarks
var _config := PlayerConfig.load_default()  # every stickman shares the default proportions


func _ready() -> void:
	Markers.shot_fired.connect(_on_shot_fired)
	Markers.local_shot.connect(_on_local_shot)
	remote_shot.connect(_on_remote_shot)
	shot_result.connect(_on_shot_result)
	Session.state_changed.connect(_on_state)
	Session.host_changed.connect(func(_user: String) -> void: _reset())
	WorldSync.player_teleported.connect(func(user: String) -> void: histories.erase(user))
	WorldSync.player_removed.connect(_forget)
	(func() -> void: MatchArena.arena_replaced.connect(func(_serial: int) -> void: _reset())).call_deferred()  # PBZ-179: balls of the old arena


func _reset() -> void:
	_out.clear()
	histories.clear()
	fire_delays.clear()
	_flights.clear()
	_ledgers.clear()
	_hits_out.clear()
	_misses_out.clear()
	if is_instance_valid(_view):
		_view.clear()
	if is_instance_valid(_marks):
		_marks.clear()  # PBZ-137: paint of the old arena


func _on_state(state: Session.State) -> void:
	if state != Session.State.ACTIVE:
		_reset()


## PBZ-116 (NET-04): a player who left the roster (left, reservation expired, kicked): its balls in
## the air end on the host without a result (no impact, push, score or record naming a departed
## player); its ledger, poses and fire delays go. Clients' drawn balls end on their own (geometry or
## lifetime).
func _forget(user: String) -> void:
	var kept: Array[ProjectileFlight] = []
	for flight in _flights:
		if flight.user == user:
			stats.departed_flights += 1
		else:
			kept.append(flight)
	_flights = kept
	_ledgers.erase(user)
	histories.erase(user)
	fire_delays.erase(user)
	_misses_out.erase(user)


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
		visual_count()] + " · results sent %d in %d, received %d, resolved in order %d, ledger overflow %d" % [stats.results_sent,
		stats.result_packets, stats.results_received, stats.resolved, stats.ledger_overflow] + timing_text()


## PBZ-158: the projectile steps' mean and worst time since the start ("" before the first step).
func timing_text() -> String:
	var out := ""
	if int(timing.host_steps) > 0:
		out += " · host step %.2f ms (flights %.2f, worst %.1f)" % [(int(timing.poses_usec) + int(timing.advance_usec) + int(timing.send_usec)) / 1000.0
			/ int(timing.host_steps), int(timing.advance_usec) / 1000.0 / int(timing.host_steps), int(timing.host_max_usec) / 1000.0]
	if int(timing.view_steps) > 0:
		out += " · drawn balls step %.2f ms (worst %.1f)" % [int(timing.view_usec) / 1000.0 / int(timing.view_steps), int(timing.view_max_usec) / 1000.0]
	return out


## Host, PBZ-040: shots of `user` held in its ledger (in flight, or ended and waiting for an earlier one).
func pending_shots(user: String) -> int:
	return (_ledgers[user] as ShotLedger).size() if _ledgers.has(user) else 0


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
	_marks = PaintMarks.new()  # PBZ-137
	world.add_child(_marks)
	_view.landed.connect(_on_landed)
	return _view


## PBZ-137: this peer's splats on the scenery (null before the first ball of the match world).
func marks() -> PaintMarks:
	return _marks if is_instance_valid(_marks) and _marks.is_inside_tree() else null


## PBZ-137: a drawn ball ended on world geometry: a splat on static scenery. PBZ-148: droplets and a
## splat sound on any surface (moving ones too).
func _on_landed(point: Vector3, normal: Vector3, color: Color, key: String, collider: Object) -> void:
	if is_instance_valid(_marks) and PaintMarks.paintable(collider):
		_marks.add_splat(point, normal, color, key)
	var impacts := ImpactEffects.current()
	if impacts != null:
		impacts.splash(point, normal, color)


## Paint colour of a player's balls: the team colour, the FFA player colour, else the default.
static func paint_color(user: String) -> Color:
	var color: Variant = Groups.skin_color(user)
	return color if color is Color else PaintballView.PAINT_DEFAULT


func _gravity() -> Vector3:
	return Ballistics.gravity(Balance.active(), WorldSync.world.gravity_multiplier_value() if WorldSync.world != null else 1.0)


# --- Visuals (every peer) ---------------------------------------------------------------------

func _on_local_shot(seq: int, shot: Dictionary) -> void:
	var v := view()
	var player := WorldSync.local_player()
	if v == null or player == null:
		return
	var loadout := shot.loadout as Loadout
	var speed := loadout.launch_speed() if loadout != null else Balance.active().barrel_speed_at(0)
	var aim := player.crosshair_transform()
	# PBZ-133: the ball leaves the view model's barrel (LOCAL_MUZZLE without a marker model).
	var muzzle: Variant = player.rig.muzzle_position() if player.rig != null else null
	var offset: Vector3 = (muzzle as Vector3) - (shot.origin as Vector3) if muzzle is Vector3 else aim.basis * LOCAL_MUZZLE
	v.add_ball(float(shot.stamp), shot.origin, Ballistics.launch_velocity(shot.direction, speed), _gravity(),
		offset, paint_color(player.user_id), "%s/%d" % [player.user_id, seq & 0xFFFF])
	player.draw_shot()  # PBZ-134/PBZ-136: the marker kicks, vapour or air


func _on_remote_shot(user: String, shot: Dictionary) -> void:
	var v := view()
	if v == null:
		return
	var offset := Vector3.ZERO
	var shooter := WorldSync.players.get(user) as PlayerCharacter
	if shooter != null:
		# PBZ-133: from the held marker's barrel; without a marker model, just ahead of the leading
		# hand (StickmanHitboxes glove_l).
		var muzzle: Variant = shooter.rig.muzzle_position() if shooter.rig != null else null
		if muzzle is Vector3:
			offset = (muzzle as Vector3) - (shot.origin as Vector3)
		else:
			var pose := shooter.hit_pose()
			offset = pose.a[7] + (shot.direction as Vector3) * 0.15 - (shot.origin as Vector3)
	v.add_ball(float(shot.stamp), shot.origin, shot.velocity, _gravity(), offset, paint_color(user), "%s/%d" % [user, int(shot.seq) & 0xFFFF])
	if shooter != null:
		shooter.draw_shot()  # PBZ-134/PBZ-136


func _on_shot_result(user: String, seq: int, result: Dictionary) -> void:
	var key := "%s/%d" % [user, seq & 0xFFFF]
	var point: Variant = result.get("point")
	if is_instance_valid(_view):
		# PBZ-137: a world result that ends a ball still drawn here (it arrived before the ball reached
		# the surface on this peer) leaves the splat at the host's contact point.
		var heading := _view.heading(key, Session.host_msec())
		if _view.end_ball(key) and int(result.get("kind", -1)) == ProjectileFlight.Kind.WORLD and point is Vector3 and heading != Vector3.ZERO:
			_splat_at(point, heading, paint_color(user), key)
	# PBZ-134: the character a ball hit flinches away from the impact (every peer gets every hit).
	var target := WorldSync.players.get(str(result.get("target", ""))) as PlayerCharacter
	if target != null and target.rig != null and point is Vector3:
		target.rig.play_action(&"hit", point)
		CharacterPaint.of(target).add_hit(point, paint_color(user), key)  # PBZ-137
	if target != null and point is Vector3:  # PBZ-148: the spray and the splat's sound
		var impacts := ImpactEffects.current()
		if impacts != null:
			impacts.character_hit(target, point, paint_color(user), int(result.get("kind", -1)) == ProjectileFlight.Kind.HEAD,
				Combat.is_enemy(user, target.user_id))


## PBZ-137: a splat where a ball flying along `heading` met the surface at `point` (its normal and
## body found by a short ray through the point).
func _splat_at(point: Vector3, heading: Vector3, color: Color, key: String) -> void:
	var world := WorldSync.world
	if not is_instance_valid(_marks) or world == null or not world.is_inside_tree():
		return
	var query := PhysicsRayQueryParameters3D.create(point - heading * 0.3, point + heading * 0.3, PlayerCharacter.WORLD_LAYER)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and PaintMarks.paintable(hit.collider):
		_marks.add_splat(hit.position, hit.normal, color, key)
	var impacts := ImpactEffects.current()
	if impacts != null and not hit.is_empty():
		impacts.splash(hit.position, hit.normal, color)  # PBZ-148


# --- Host -------------------------------------------------------------------------------------

func _on_shot_fired(user: String, shot: Dictionary) -> void:
	if not Session.is_host:
		return
	var loadout := shot.loadout as Loadout
	var seq := int(shot.seq)
	if user != Session.local_user_id():
		_note_fire_delay(user, float(shot.time))
	# Presentation first (broadcast record, the host's ball), so an immediate result can end it.
	_out.append_array(ShotCodec.encode(_order(user), seq, int(shot.time), shot.origin, shot.direction,
		loadout.barrel_tier if loadout != null else 0))
	if user != Session.local_user_id():
		remote_shot.emit(user, {seq = seq & 0xFFFF, stamp = int(shot.time), origin = shot.origin,
			direction = shot.direction, barrel = loadout.barrel_tier if loadout != null else 0, velocity = shot.velocity})
	if not _ledgers.has(user):
		_ledgers[user] = ShotLedger.new()
	var oldest := (_ledgers[user] as ShotLedger).add(seq)
	if oldest >= 0:
		stats.ledger_overflow += 1
		_void_flight(user, oldest)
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
		var first := _flights.pop_front() as ProjectileFlight
		stats.flights_overflow += 1
		_end_flight(first, {kind = ProjectileFlight.Kind.EXPIRED, point = first.position_at(first.t), normal = Vector3.ZERO, time = first.t})


## Host: the ledger overflowed: the shot `seq` of `user` ends at once as a forced miss (its flight,
## if still flying, is voided).
func _void_flight(user: String, seq: int) -> void:
	for i in _flights.size():
		var flight := _flights[i]
		if flight.user == user and flight.seq == seq:
			_flights.remove_at(i)
			_end_flight(flight, {kind = ProjectileFlight.Kind.EXPIRED, point = flight.position_at(flight.t), normal = Vector3.ZERO,
				time = flight.t, forced = true})
			return
	_finish(user, seq, {kind = ProjectileFlight.Kind.EXPIRED, point = Vector3.ZERO, normal = Vector3.ZERO, time = Session.host_msec(),
		forced = true})


func _order(user: String) -> int:
	return int(Session.roster.get(user, {}).get("order", 0))


func _physics_process(delta: float) -> void:
	if not Session.is_host or Session.state != Session.State.ACTIVE or WorldSync.world == null:
		return
	var t0 := Time.get_ticks_usec()
	_record_poses()
	var t1 := Time.get_ticks_usec()
	_advance_flights()
	var t2 := Time.get_ticks_usec()
	_flush_results()
	_send_accum += delta
	var interval := 1.0 / maxf(1.0, float(ProjectSettings.get_setting("game/shot_send_rate", 30.0)))
	if _send_accum >= interval:
		_send_accum = fmod(_send_accum, interval)
		_flush()
	var t3 := Time.get_ticks_usec()
	timing.host_steps += 1
	timing.poses_usec += t1 - t0
	timing.advance_usec += t2 - t1
	timing.send_usec += t3 - t2
	timing.host_max_usec = maxi(int(timing.host_max_usec), t3 - t0)


func _space() -> PhysicsDirectSpaceState3D:
	var world := WorldSync.world
	return world.get_world_3d().direct_space_state if world != null and world.is_inside_tree() else null


## The shooter's eye now (the host's copy) and as recorded around the shot's stamp, back to the
## longest rewind: where the owner may have been when it fired. PBZ-158: also where its latest
## accepted state puts it (WorldSync.reported_motion), from which Markers also accepts the origin.
func _recent_eyes(user: String, stamp: float) -> Array[Vector3]:
	var eyes: Array[Vector3] = []
	var player := WorldSync.players.get(user) as PlayerCharacter
	if player != null:
		var eye := player.aim_transform().origin
		eyes.append(eye)
		var reported := WorldSync.reported_motion(user)
		if not reported.is_empty():
			eyes.append((reported.pos as Vector3) + (eye - player.global_position))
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
	result.fired = flight.fired
	result.velocity = flight.velocity_at(float(result.get("time", flight.t)))
	_finish(flight.user, flight.seq, result)


## Host: the one terminal result of shot `seq` of `user`: statistics, `flight_ended`, the ledger
## (`shot_resolved` in firing order), the result records and the host's own presentation.
func _finish(user: String, seq: int, result: Dictionary) -> void:
	var kind := int(result.kind)
	match kind:
		ProjectileFlight.Kind.WORLD: stats.ended_world += 1
		ProjectileFlight.Kind.OUT: stats.ended_out += 1
		ProjectileFlight.Kind.EXPIRED: stats.ended_expired += 1
		ProjectileFlight.Kind.HEAD: stats.ended_head += 1
		_: stats.ended_body += 1
	flight_ended.emit(user, seq, result)
	if _ledgers.has(user):
		for released: Array in (_ledgers[user] as ShotLedger).resolve(seq, result):
			stats.resolved += 1
			shot_resolved.emit(user, int(released[0]), released[1])
	var target := str(result.get("target", ""))
	var point: Vector3 = result.get("point", Vector3.ZERO)
	var forced := bool(result.get("forced", false))
	var muzzle := bool(result.get("muzzle", false))
	var index := int(result.get("index", -1))
	var record := ResultCodec.encode(_order(user), seq, kind, _order(target) if target != "" else -1, index, point, forced, muzzle)
	if target != "":
		_hits_out.append_array(record)
	elif user != Session.local_user_id():
		var queued: PackedByteArray = _misses_out.get(user, PackedByteArray())  # a copy: stored back below
		queued.append_array(record)
		_misses_out[user] = queued
	shot_result.emit(user, seq & 0xFFFF, {kind = kind, target = target, index = index, point = point, forced = forced, muzzle = muzzle})


## Host: this frame's results to every client (reliable): every hit, and each client's own misses.
func _flush_results() -> void:
	if _hits_out.is_empty() and _misses_out.is_empty():
		return
	var chunk := ResultCodec.RECORD_SIZE * ResultCodec.MAX_PER_PACKET
	for peer in multiplayer.get_peers():
		var data := _hits_out.duplicate()
		data.append_array(_misses_out.get(Session.user_for_peer(peer), PackedByteArray()))
		for at in range(0, data.size(), chunk):
			var packet := data.slice(at, mini(at + chunk, data.size()))
			stats.results_sent += packet.size() / ResultCodec.RECORD_SIZE
			stats.result_packets += 1
			WorldSync.send_gameplay(func() -> void: _rpc_results.rpc_id(peer, packet), true)
	_hits_out.clear()
	_misses_out.clear()


func _record_poses() -> void:
	var now := Session.host_msec()
	var behind := float(ProjectSettings.get_setting("game/interpolation_delay_ms", 100))
	var me := Session.local_user_id()
	for user: String in WorldSync.players:
		var player := WorldSync.players[user] as PlayerCharacter
		if Respawns.is_respawning(user) or not MatchArena.in_play(user) or Session.is_away(user):
			histories.erase(user)  # PBZ-053, PBZ-179, PBZ-116 (away): not a target (balls pass through)
			continue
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
	var host_now := Session.host_msec()
	if not is_finite(host_now):
		stats.no_clock += 1  # joined moments ago: no host time to place the balls in yet (cosmetic)
		return
	var me := Session.local_user_id()
	var now := roundi(host_now)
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


@rpc("authority", "call_remote", "reliable")
func _rpc_results(packet: Variant) -> void:
	if Session.is_host or Session.state != Session.State.ACTIVE:
		return
	if not packet is PackedByteArray:
		stats.bad_results += 1
		return
	var records := ResultCodec.decode_batch(packet)
	if records.is_empty():
		stats.bad_results += 1
		return
	for record: Dictionary in records:
		stats.results_received += 1
		var user := _user_for_order(int(record.order))
		var target := _user_for_order(int(record.target_order)) if int(record.target_order) >= 0 else ""
		if user == "" or (int(record.target_order) >= 0 and target == ""):
			stats.unknown_shooter += 1
			continue
		shot_result.emit(user, int(record.seq), {kind = int(record.kind), target = target, index = int(record.index),
			point = record.point, forced = record.forced, muzzle = record.muzzle})


func _user_for_order(order: int) -> String:
	for entry: Dictionary in Session.roster.values():
		if int(entry.get("order", -1)) & 0xFF == order:
			return str(entry.get("user_id", ""))
	return ""
