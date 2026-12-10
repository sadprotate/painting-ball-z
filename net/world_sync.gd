extends Node
## Autoload "WorldSync": provider-independent gameplay replication over Session's multiplayer peer
## (docs/features/architecture.md "Gameplay architecture", player.md "Network synchronization").
##
## Players: each peer simulates its own character and sends a PlayerStateCodec record to the host
## (unreliable, game/player_send_rate Hz). The host validates it (teleport sequence, ordering,
## speed against PlayerConfig, out-of-bounds), corrects with a sequenced teleport when
## needed, and relays accepted records of every player to all clients in one packet. Remote
## characters interpolate through SnapshotBuffer. A client can only ever send its own state: the
## host derives the identity from the transport peer, never from packet content.
##
## World entities (doors, switches, props; group "net_entity") are indexed by sorted net_id, the
## same on every peer. Interactions are client requests the host validates (reach, line of sight,
## the object's own rules) before changing state; state changes go out reliably
## (broadcast_entity), moving props as compact unreliable snapshots (docs/features/interactions.md).

signal player_added(player: PlayerCharacter)
signal player_removed(user_id: String)
## Emitted on the host and on the affected player's machine.
signal player_recovered(user_id: String, reason: String)
## PBZ-025 (GAME.md §4.3, MOV-13): a gameplay elimination (cause &"void": fell out of the arena;
## PBZ-099: a lethal hazard's kind, &"lava";
## PBZ-041/042: &"hits" or &"headshots", consecutive enemy hits, from Combat). Host: for every player; clients: for
## their own character. Distinct from player_recovered, which is a technical safety net and never a death.
signal player_eliminated(user_id: String, cause: StringName)
## PBZ-044, host: a player was moved by the host (elimination, recovery, placement); poses before
## it belong to the old position (Projectiles forgets its pose history).
signal player_teleported(user_id: String)
## PBZ-179: a match world attached (`map`) or detached (null).
signal world_changed(map: MatchWorld)

var world: MatchWorld
## PBZ-179: "#a<serial>" of the arena this peer's world holds (MatchArena), "" outside a match;
## part of the map identity snapshot envelopes carry.
var arena_tag := ""
var players: Dictionary = {}  # user_id -> PlayerCharacter
var stats := {states_sent = 0, states_received = 0, relays_sent = 0, corrections = 0, recoveries = 0,
	interactions = 0, refused = 0, prop_packets = 0, impulses = 0, impulse_clamps = 0, void_eliminations = 0,
	hazard_eliminations = 0, hit_eliminations = 0, respawning_deaths = 0}
## World entities by wire index (sorted by net_id).
var entities: Array[Node] = []

const REACH_TOLERANCE := 1.0  # host view of a remote player lags behind; metres of slack
const LOS_MASK := 1 | 4 | 8
const MAX_PROPS_PER_PACKET := 28
## A returning player's own position is accepted when within this distance of the host's view.
const RETURN_TOLERANCE := 3.0
## Client state checks (B06): seconds a client's clock may run ahead of the host's in total, and
## the fastest plausible fall (m/s) for a claimed velocity.
const CLOCK_ALLOWANCE_SEC := 0.25
const MAX_FALL_SPEED := 60.0
## PBZ-016 dodge accounting: share of a charge the host's mirror may lack (clock jitter between
## owner and host).
const DODGE_POOL_TOLERANCE := 0.1
## PBZ-018 horizontal speed envelope: slack on a claimed speed (m/s), share of the braking rate a
## grounded, standing character must at least lose above its gait, and seconds after a paid dodge
## during which that rule waits (burst plus network jitter).
const SPEED_TOLERANCE := 0.5
const MIN_BRAKING_SHARE := 0.5
const DODGE_GRACE_SEC := 0.35
## PBZ-021: seconds of ground contact beyond the bunny-hop window before the braking floor applies.
const GROUND_GRACE_SEC := 0.1
## PBZ-022: metres around the previous and the claimed position searched for a launch pad when a
## state exceeds the speed envelope (states arrive a few frames apart).
const PAD_REACH := 3.0
## PBZ-023: a rider follows its carrier's interpolated proxy, so it trails the carrier's latest state
## by about the interpolation delay plus latency; the carrier match allows that much motion.
const CARRY_LAG_SEC := 0.3
## PBZ-097: a rider's state was simulated against its platform up to this long before the host's
## arena clock (latency, send interval, clock estimate), searched in PLATFORM_LAG_STEP steps (and
## PLATFORM_AHEAD_SEC ahead); feet within PLATFORM_MARGIN beyond the slab and PLATFORM_RISE of its
## top ride it. A claimed ride (`ride`, `rt`) is relayed only within RIDE_BEHIND_MS before and
## RIDE_AHEAD_MS after the host's arena clock and only if the claimed feet stand on that platform then.
const PLATFORM_LAG_SEC := 0.6
const PLATFORM_AHEAD_SEC := 0.1
const PLATFORM_LAG_STEP := 0.05
const PLATFORM_MARGIN := 0.6
const PLATFORM_RISE := 0.6
const RIDE_BEHIND_MS := 1000.0
const RIDE_AHEAD_MS := 250.0
## PBZ-024: unacknowledged impulses kept per player (further ones merge into the newest entry) and
## how long an entry waits for its acknowledgement before it is dropped.
const MAX_PENDING_IMPULSES := 64
const IMPULSE_PENDING_SEC := 3.0
## PBZ-025: teleport reason of a void elimination (clients tell it from technical recovery).
const VOID_REASON := "void"
## PBZ-099: teleport reasons of lethal hazard eliminations: the hazard kinds (HazardKit).
const HAZARD_REASONS: Array[String] = ["lava"]
## PBZ-041: teleport reasons that are gameplay eliminations (the cause); every other reason is recovery.
const ELIMINATION_REASONS: Array[String] = [VOID_REASON, "lava", "hits", "headshots"]
## PBZ-025 technical recovery: a body embedded in world geometry this long, or a client sending only
## malformed (nonfinite) states this long, returns to a spawn point. EMBED_MARGIN shrinks the
## tested capsule (radius, and each end) so standing, slopes, steps, walls and ceilings never count.
const STUCK_RECOVERY_SEC := 1.5
const INVALID_RECOVERY_SEC := 1.0
const EMBED_MARGIN := 0.1
const EMBED_LIFT := 0.2
## PBZ-026 jump accounting: a claimed standing state counts when world or prop ground lies within
## GROUND_REACH under the claimed feet (footprint FOOTPRINT × radius, so a ledge edge counts and a
## wall beside the body does not); a new landing counts within GROUND_REACH + the jump rise of the
## interval below either position. The ground jump lapses JUMP_COYOTE_SLACK after the owner's coyote
## time; RISE_SLACK is the per-state vertical tolerance (the step height only while standing).
const GROUND_REACH := 0.6
const FOOTPRINT := 0.75
const GROUND_MASK := 1 | 4
const JUMP_COYOTE_SLACK := 0.1
const RISE_SLACK := 0.15
## PBZ-101: a state that passed portals is explained by a chain of that many (PortalNetwork.explain)
## within max_safe_speed × dt × 1.15 + PORTAL_PATH_SLACK of path, openings widened by PORTAL_MARGIN
## (a real move between two states curves; the straight chord may cross beside the opening).
const PORTAL_PATH_SLACK := 1.0
const PORTAL_MARGIN := 0.5
## Host: interaction, entity-action and release requests per player (token bucket; B06-W11). Each
## accepted request is broadcast to every player, so a flooding client was amplified.
const REQUEST_RATE := 10.0  # per second
const REQUEST_BURST := 10.0
## Format version of capture_snapshot() (bump when its fields change incompatibly).
const SNAPSHOT_VERSION := 1
## PBZ-051: while the match holds (MatchPhases: before the start, after the round's end), a remote
## player's states may still move for this long after the hold began (they were sent before the
## owner learnt of it), then they must stay within HOLD_TOLERANCE of where the hold found it.
const HOLD_GRACE_MSEC := 1000
const HOLD_TOLERANCE := 0.25

var _records: Dictionary = {}  # host only: user_id -> validation record
## PBZ-026 (NET-12): development-only impairment of this peer's outgoing gameplay messages
## (`--net-impair=<lag>,<jitter>,<loss>`, developer mode only); null in normal play.
var impairment: NetImpairment = NetImpairment.from_command_line()
var _relay: Dictionary = {}  # host only: user_id -> latest accepted record bytes
var _request_budget: Dictionary = {}  # host only: user_id -> [tokens, last msec]
var _order_to_user: Dictionary = {}
var _local_seq := 0
var _local_tp := 0
var _tp_carry: Dictionary = {}  # host, PBZ-179: user_id -> teleport sequence carried into the next arena's world
var _send_accum := 0.0
var _prop_accum := 0.0
var _deferred: Array = []  # client: entity states that arrived while a snapshot was incomplete


func _ready() -> void:
	if impairment:
		AppLog.warn("sync", "Development network impairment of gameplay messages: %s." % impairment.describe())
	Session.roster_changed.connect(_rebuild_order_map)
	Session.state_changed.connect(func(s: Session.State) -> void:
		_rebuild_order_map()
		if s == Session.State.ACTIVE and Session.is_host:
			_broadcast_all_entities())
	Session.recovery.phase_changed.connect(func(_phase: RecoveryState.Phase, _previous: RecoveryState.Phase) -> void:
		_apply_freeze())
	# Recoverable world state (recovery.md "State registry"): players, then entities (holders
	# reference players). Future games register their own sections the same way.
	StateSync.registry.register("players", 1, _capture_players, _restore_players,
		{scope = StateRegistry.Scope.WORLD, depends_on = ["session"], validate = _validate_map, on_authority = _on_authority})
	StateSync.registry.register("entities", 1, _capture_entities, _restore_entities,
		{scope = StateRegistry.Scope.WORLD, depends_on = ["players"], validate = _validate_map})


# --- World and player registry --------------------------------------------------------------

func attach_world(map: MatchWorld) -> void:
	if world != null and world != map:
		detach_world(world)  # match restart: the old world may still be freeing this frame
	world = map
	_local_tp = 0
	_local_seq = 0
	_rebuild_order_map()
	world_changed.emit(map)


func detach_world(map: MatchWorld) -> void:
	if world != map:
		return
	world = null
	players.clear()
	entities.clear()
	_records.clear()
	_relay.clear()
	_deferred.clear()
	if impairment:
		impairment.clear()
	world_changed.emit(null)


## PBZ-179: the identity of the arena this peer's world holds: its scene and arena serial. Snapshot
## envelopes carry it; world sections of another arena are never applied.
func map_identity() -> String:
	return (world.scene_file_path if world else "") + arena_tag


## Host, PBZ-179: before an arena replaces this world, keep every player's teleport sequence for
## the next world's records (MatchArena then places each player with a newer one, so states sent
## from the old arena are recognisably older).
func carry_teleports() -> void:
	for user_id: String in _records:
		_tp_carry[user_id] = int(_records[user_id].tp)


func clear_teleport_carry() -> void:
	_tp_carry.clear()


## PBZ-026: sends one gameplay message now, or through the development impairment (NET-12). A
## delayed message belongs to the connection it was sent on: it is dropped if the multiplayer peer
## has changed (host change, reconnection) or is no longer connected by the time it is due.
func send_gameplay(message: Callable, reliable: bool) -> void:
	if impairment == null:
		message.call()
		return
	var peer := multiplayer.multiplayer_peer
	impairment.send(func() -> void:
		if multiplayer.multiplayer_peer == peer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			message.call(), reliable, Time.get_ticks_msec())


## Indexes every "net_entity" below the map (called by MatchWorld once its children are ready).
## Entities without an explicit net_id get their node path relative to the map root.
func register_entities(map: MatchWorld) -> void:
	var found: Array[Node] = []
	for node in map.get_tree().get_nodes_in_group(&"net_entity"):
		if map.is_ancestor_of(node):
			if str(node.get("net_id")) == "":
				node.set("net_id", str(map.get_path_to(node)))
			found.append(node)
	found.sort_custom(func(a: Node, b: Node) -> bool: return str(a.get("net_id")) < str(b.get("net_id")))
	for i in found.size():
		found[i].set("net_index", i)
		if i > 0 and str(found[i].get("net_id")) == str(found[i - 1].get("net_id")):
			AppLog.error("world", "Duplicate net_id '%s'." % found[i].get("net_id"))
	entities = found


func local_player() -> PlayerCharacter:
	return players.get(Session.local_user_id())


## PBZ-097: the moving platform with rider reference `index` in the current world, or null.
func moving_platform(index: int) -> MovingPlatform:
	return world.moving_platform(index) if world != null and index >= 0 else null


## PBZ-101: the current world's portals (PortalNetwork), or null without a world or portals.
func portal_network() -> PortalNetwork:
	return world.portal_network() if world != null else null


func register_player(player: PlayerCharacter) -> void:
	players[player.user_id] = player
	if Session.is_host:
		_records[player.user_id] = _new_record(player)
	player_added.emit(player)


func unregister_player(user_id: String) -> void:
	if Session.is_host:
		release_objects_of(user_id)
	players.erase(user_id)
	_records.erase(user_id)
	_relay.erase(user_id)
	player_removed.emit(user_id)


func player_config() -> PlayerConfig:
	return world.player_config if world else PlayerConfig.load_default()


# --- Sending --------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not _deferred.is_empty() and not StateSync.receiving():
		# B06-R07: held-back entity states are applied once no transfer is arriving any more,
		# whatever ended it (session or migration snapshot, rejection, timeout).
		flush_deferred()
	if world == null or Session.state != Session.State.ACTIVE or not Session.link_up():
		return  # no world, or the connection to the host is being recovered
	if impairment:
		impairment.flush(Time.get_ticks_msec())
	if Session.is_host:
		_send_props(delta)
	_send_accum += delta
	var interval := 1.0 / maxf(1.0, float(ProjectSettings.get_setting("game/player_send_rate", 20.0)))
	if _send_accum < interval:
		return
	_send_accum = fmod(_send_accum, interval)
	var me := local_player()
	if me and not Session.is_frozen() and MatchArena.in_play(me.user_id) and MatchArena.world_current():  # PBZ-179: not while loading an arena
		var record := _local_state(me)
		if Session.is_host:
			var rec: Dictionary = _records.get(me.user_id, {})
			if not rec.is_empty():
				rec.pos = me.global_position
			if _check_position(me.user_id, me.global_position, me.body_height()):
				_relay[me.user_id] = PlayerStateCodec.encode(record)
		else:
			var state_bytes := PlayerStateCodec.encode(record)
			send_gameplay(func() -> void: _rpc_state.rpc_id(1, state_bytes), false)
			stats.states_sent += 1
	if Session.is_host and not _relay.is_empty():
		if not multiplayer.get_peers().is_empty():
			var packet := PackedByteArray()
			for bytes: PackedByteArray in _relay.values():
				packet.append_array(bytes)
			send_gameplay(func() -> void: _rpc_states.rpc(packet), false)
			stats.relays_sent += 1
		_relay.clear()


func _send_props(delta: float) -> void:
	_prop_accum += delta
	var interval := 1.0 / maxf(1.0, float(ProjectSettings.get_setting("game/prop_send_rate", 20.0)))
	if _prop_accum < interval:
		return
	_prop_accum = fmod(_prop_accum, interval)
	if multiplayer.get_peers().is_empty():
		return
	var now := Time.get_ticks_msec()
	var packet := PackedByteArray()
	var count := 0
	for entity in entities:
		var prop := entity as NetProp
		if prop and prop.wants_snapshot(now):
			packet.append_array(prop.encode_snapshot(now))
			count += 1
			if count == MAX_PROPS_PER_PACKET:
				_rpc_props.rpc(packet)
				stats.prop_packets += 1
				packet = PackedByteArray()
				count = 0
	if count > 0:
		_rpc_props.rpc(packet)
		stats.prop_packets += 1


func _local_state(me: PlayerCharacter) -> Dictionary:
	_local_seq = (_local_seq + 1) & 0xFFFF
	var flags := 0
	# PBZ-097: the platform it stands on and the arena time its position was simulated against.
	var platform := me.on_platform if is_instance_valid(me.on_platform) and me.on_platform.is_inside_tree() else null
	if me.grounded: flags |= PlayerStateCodec.FLAG_GROUNDED
	if me.crouched: flags |= PlayerStateCodec.FLAG_CROUCH
	if me.sliding: flags |= PlayerStateCodec.FLAG_SLIDE  # PBZ-026: proxies show the slide
	if me.flashlight_on: flags |= PlayerStateCodec.FLAG_FLASHLIGHT
	return {
		order = int(Session.roster.get(me.user_id, {}).get("order", 0)), seq = _local_seq, tp = _local_tp,
		t = Time.get_ticks_msec(), pos = me.global_position, vel = me.velocity, yaw = me.rotation.y,
		pitch = me.pitch, flags = flags, jump = me.jump_count, dodge = me.dodge_count,
		land = me.land_count, land_strength = me.land_strength, action_seq = me.action_seq,
		action = me.action_name, impulse = me.impulse_ack,
		ride = platform.index + 1 if platform != null else 0, rt = roundi(platform.last_t * 1000.0) if platform != null else 0,
		hop = me.portal_hops,
	}


# --- Host: receive, validate, relay ---------------------------------------------------------

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_state(bytes: PackedByteArray) -> void:
	if not Session.is_host or world == null or Session.state != Session.State.ACTIVE:
		return
	var user_id := Session.user_for_peer(multiplayer.get_remote_sender_id())
	var rec: Dictionary = _records.get(user_id, {})
	var player: PlayerCharacter = players.get(user_id)
	if rec.is_empty() or player == null or not Session.roster.get(user_id, {}).get("loaded", false):
		return  # unknown, or not synchronized yet (late join / reconnect in progress)
	if not MatchArena.in_play(user_id) or not MatchArena.world_current():
		return  # PBZ-179: it or this host still loads the current arena (states of the previous one)
	var s := PlayerStateCodec.decode(bytes)
	if s.is_empty():
		# PBZ-025: a client that keeps sending unusable (nonfinite) states is recovered.
		if invalid_for(rec, true, Time.get_ticks_msec()) > INVALID_RECOVERY_SEC:
			recover_player(user_id, "invalid state")
		return
	invalid_for(rec, false, 0)
	if int(s.tp) != int(rec.tp):
		return  # sent before the latest correction
	if rec.has_seq and not PlayerStateCodec.seq_newer(s.seq, rec.seq):
		return
	stats.states_received += 1
	s.order = int(Session.roster.get(user_id, {}).get("order", 0))  # never trust the sender's index
	# B06-W03: the claimed velocity drives the proxy, footsteps and throws: keep it plausible.
	# PBZ-014: limits from this player's own movement values (balance, levels, arena gravity).
	var move := player.stats
	var v: Vector3 = s.vel
	# PBZ-018: the horizontal part is limited to the speed envelope in _validate.
	var hv := Vector2(v.x, v.z).limit_length(Balance.active().max_safe_speed)
	# PBZ-022: the upward limit is the rise envelope (jumps, pads, fans), applied in _validate.
	s.vel = Vector3(hv.x, clampf(v.y, -MAX_FALL_SPEED, Balance.active().max_safe_speed), hv.y)
	var problem := _validate(rec, s, move, user_id)
	var back: Vector3 = rec.pos
	if problem == "":
		problem = hold_problem(rec, s.pos, not MatchPhases.controls_live() or Respawns.is_respawning(user_id), Time.get_ticks_msec())
		if problem != "":
			# PBZ-051: back to the hold's anchor itself. The last accepted state may lie up to the
			# tolerance away, and a correction there would let repeated forged moves creep.
			back = rec.get("hold_pos", rec.pos)
	if problem != "":
		stats.corrections += 1
		AppLog.warn("sync", "Correcting %s: %s." % [_name(user_id), problem])
		teleport_player(user_id, back, player.rotation.y)
		return
	rec.seq = s.seq
	rec.has_seq = true
	rec.t = s.t
	rec.pos = s.pos
	rec.vel = s.vel  # PBZ-158: reported_motion
	s.ride = ride_claim(s)  # PBZ-097: only a plausible ride is shown to anyone
	player.push_net_state(s)
	var height := player_config().crouch_height if int(s.flags) & PlayerStateCodec.FLAG_CROUCH != 0 else player_config().standing_height
	if not _check_position(user_id, s.pos, height):
		return
	_relay[user_id] = PlayerStateCodec.encode(s)


## PBZ-097, host: the state's ride reference if it is plausible (the platform exists, the claimed
## arena time lies within RIDE_BEHIND_MS before and RIDE_AHEAD_MS after the host's arena clock, and
## the claimed feet stand on the platform at that time), else 0: a forged ride never moves how
## others see a player beyond the platform's own motion over that window.
func ride_claim(s: Dictionary) -> int:
	var ride := int(s.get("ride", 0))
	var platform := moving_platform(ride - 1)
	if platform == null:
		return 0
	var rt := float(s.get("rt", 0))
	var now := MatchPhases.arena_ms()
	if rt < now - RIDE_BEHIND_MS or rt > now + RIDE_AHEAD_MS:
		return 0
	return ride if platform.carries(platform.top_at(rt / 1000.0), s.pos, PLATFORM_MARGIN, PLATFORM_RISE) else 0


## PBZ-051, host: "" or why a state moved while the match holds (`held`): during the first
## HOLD_GRACE_MSEC of a hold the anchor follows the player, then it must stay within HOLD_TOLERANCE.
## A live state clears the hold; a teleport moves its anchor (teleport_player).
static func hold_problem(rec: Dictionary, pos: Vector3, held: bool, now_msec: int) -> String:
	if not held:
		rec.erase("hold_at")
		return ""
	if not rec.has("hold_at"):
		rec.hold_at = now_msec
	if now_msec - int(rec.hold_at) < HOLD_GRACE_MSEC:
		rec.hold_pos = pos
		return ""
	var anchor: Vector3 = rec.get("hold_pos", pos)
	if pos.distance_to(anchor) > HOLD_TOLERANCE:
		return "moved %.2f m while the match holds" % pos.distance_to(anchor)
	return ""


## PBZ-025 (MOV-13), host: the position class of an accepted state. Void → gameplay elimination;
## invalid, or embedded in world geometry for STUCK_RECOVERY_SEC → technical recovery. PBZ-099: feet
## in a lethal hazard's volume → gameplay elimination. Returns whether the state stands (false: the
## player was moved).
func _check_position(user_id: String, pos: Vector3, height: float) -> bool:
	match world.classify(pos):
		MatchWorld.Zone.VOID:
			eliminate_void(user_id)
			return false
		MatchWorld.Zone.INVALID:
			recover_player(user_id, "invalid position")
			return false
	var hazard := world.lethal_hazard(pos)
	if not hazard.is_empty():
		eliminate_hazard(user_id, hazard)
		return false
	var rec: Dictionary = _records.get(user_id, {})
	# PBZ-097: moving platforms are not tested (a rider's state is older than the host's platform).
	var embedded := embedded_in_world(_space(), pos, height, player_config().radius, _platform_rids())
	if not rec.is_empty() and stuck_for(rec, embedded, Time.get_ticks_msec()) > STUCK_RECOVERY_SEC:
		recover_player(user_id, "stuck in geometry")
		return false
	return true


## PBZ-025: whether a body standing at `feet` (height, radius) is inside world geometry: a capsule
## shrunk by EMBED_MARGIN and lifted EMBED_LIFT off both ends overlaps the world layer. Standing,
## slopes, steps and touching walls or ceilings never overlap it; other players, props and
## environment volumes are not tested.
static func embedded_in_world(space: PhysicsDirectSpaceState3D, feet: Vector3, height: float, radius: float, exclude: Array[RID] = []) -> bool:
	if space == null or not feet.is_finite():
		return false
	var shape := CapsuleShape3D.new()
	shape.radius = maxf(0.05, radius - EMBED_MARGIN)
	shape.height = maxf(shape.radius * 2.0, height - 2.0 * EMBED_LIFT)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis(), feet + Vector3.UP * (height * 0.5))
	query.collision_mask = PlayerCharacter.WORLD_LAYER
	query.exclude = exclude
	return not space.intersect_shape(query, 1).is_empty()


## PBZ-097: the bodies of the world's moving platforms.
func _platform_rids() -> Array[RID]:
	var out: Array[RID] = []
	if world != null:
		for platform in world.moving_platforms():
			out.append(platform.get_rid())
	return out


## PBZ-025: seconds a player has been continuously embedded (host clock); 0 when not embedded.
static func stuck_for(rec: Dictionary, embedded: bool, now_msec: int) -> float:
	if not embedded:
		rec.stuck_since = 0
		return 0.0
	if int(rec.get("stuck_since", 0)) == 0:
		rec.stuck_since = maxi(now_msec, 1)
	return (now_msec - int(rec.stuck_since)) / 1000.0


## PBZ-025: seconds a client has sent only malformed states (host clock); 0 after a usable one.
static func invalid_for(rec: Dictionary, invalid: bool, now_msec: int) -> float:
	if not invalid:
		rec.invalid_since = 0
		return 0.0
	if int(rec.get("invalid_since", 0)) == 0:
		rec.invalid_since = maxi(now_msec, 1)
	return (now_msec - int(rec.invalid_since)) / 1000.0


## Plausibility check of a client state against the previous accepted one. Returns "" if fine.
func _validate(rec: Dictionary, s: Dictionary, move: MovementStats, user_id: String = "") -> String:
	var cfg := player_config()
	var pos: Vector3 = s.pos
	if not rec.has_seq:
		# First state after spawning or a teleport must start where the host put the player.
		rec.rt = Time.get_ticks_msec()
		rec.credit = 0.0
		rec.dodge_seen = int(s.get("dodge", 0))
		# PBZ-026: the jump mirror starts full at the spawn or teleport target.
		rec.jump_seen = int(s.get("jump", 0))
		rec.land_seen = int(s.get("land", 0))
		rec.jumps_left = move.jump_charges
		rec.air_time = 0.0
		rec.hop = int(s.get("hop", 0))  # PBZ-101: the portal counter starts where the owner's stands
		# PBZ-024: an impulse sent after the teleport may already be acknowledged here.
		var first_kick := credit_impulses(rec, int(s.get("impulse", 0)), Time.get_ticks_msec())
		if first_kick.x > 0.0:
			rec.grace = DODGE_GRACE_SEC + move.knockback_burst_seconds
		rec.hspeed = minf(Vector2((s.vel as Vector3).x, (s.vel as Vector3).z).length(), maxf(float(rec.get("hspeed", 0.0)), move.move_speed) + first_kick.x)
		rec.flags = int(s.flags)
		rec.vcap = minf(move.jump_speed + first_kick.y, rise_limit())
		s.vel = Vector3((s.vel as Vector3).x, minf((s.vel as Vector3).y, float(rec.vcap) * 1.5), (s.vel as Vector3).z)
		var start: Vector3 = rec.pos
		return "" if pos.distance_to(start) < 3.0 else "started %.1f m away from the expected position" % pos.distance_to(start)
	# B06-W02: the client's clock may not claim more time than passed on the host (plus a small
	# jitter allowance), or any distance would pass by inflating its timestamps.
	var now := Time.get_ticks_msec()
	rec.credit = minf(float(rec.get("credit", 0.0)) + (now - int(rec.get("rt", now))) / 1000.0, 2.0)
	rec.rt = now
	var client_dt := clampf(float((int(s.t) - int(rec.t)) & 0xFFFFFFFF) / 1000.0, 0.001, 2.0)
	var dt := clampf(minf(client_dt, float(rec.credit) + CLOCK_ALLOWANCE_SEC), 0.001, 2.0)
	rec.credit = float(rec.credit) - dt
	var previous: Vector3 = rec.pos
	# PBZ-101: a state that passed portals since the previous one is measured from where that one
	# lies carried through the same portals (`origin`, the chain PortalNetwork.explain finds for the
	# counter's advance); environment, ground, carriers and pads are sampled at the real positions.
	var origin := previous
	var passed := (int(s.get("hop", 0)) - int(rec.get("hop", 0))) & 0xFF
	rec.hop = int(s.get("hop", 0))
	if passed > 0:
		var chain := portal_chain(previous, pos, passed, dt, int(s.flags) & PlayerStateCodec.FLAG_CROUCH != 0)
		if chain.is_empty():
			return "passed %d portal(s) no straight move reaches" % passed
		origin = (chain["transform"] as Transform3D) * previous
	var horizontal := Vector2(pos.x - origin.x, pos.z - origin.z).length()
	# PBZ-010: no sprint or stamina; PBZ-026 extends these checks for jumps, impulses, pads and portals.
	# PBZ-161: a gait above the safety envelope (an extreme Movement speed level) allows no more than
	# the owner's simulation can move.
	var max_speed := minf(move.move_speed, Balance.active().max_safe_speed)
	# PBZ-018 speed envelope: the claimed horizontal speed may only rise above the gait through
	# dodges the host paid (PBZ-016); standing on the ground it must brake. The distance moved is
	# checked against the larger of the previous and the new allowed speed.
	var paid := _account_dodges(rec, int(s.get("dodge", 0)), dt, move)
	if paid > 0:
		rec.grace = DODGE_GRACE_SEC + move.dodge_burst_seconds
	else:
		rec.grace = maxf(0.0, float(rec.get("grace", 0.0)) - dt)
	# PBZ-024: impulses the host sent and this state acknowledges raise the horizontal limit and the
	# rise envelope once by their size; a horizontal push also waives the braking floor for its burst.
	var kick := credit_impulses(rec, int(s.get("impulse", 0)), now)
	if kick.x > 0.0:
		rec.grace = maxf(float(rec.grace), DODGE_GRACE_SEC + move.knockback_burst_seconds)
	var flags := int(s.flags)
	# PBZ-021: the braking floor waits for the bunny-hop window (plus GROUND_GRACE_SEC) after a
	# landing, so a timely hop keeps its speed on the host too.
	rec.ground_time = float(rec.get("ground_time", 0.0)) + dt if flags & PlayerStateCodec.FLAG_GROUNDED != 0 else 0.0
	var on_ground := braking_applies(float(rec.ground_time), move)
	var crouching := flags & PlayerStateCodec.FLAG_CROUCH != 0
	# PBZ-022: the host's own view of the environment at the previous and the claimed position:
	# floor surface (ice) and normal from one ray, water and airflow from the environment layer.
	var space := _space()
	var floor_info := {}
	var on_ice := MovementEnvironment.surface_below(space, pos, PlayerCharacter.WORLD_LAYER, [], floor_info).slippery
	var env_now := MovementEnvironment.sample(space, pos)
	var env_before := MovementEnvironment.sample(space, previous)
	var brake_scale := (move.ice_traction if on_ice else 1.0) * (move.water_factor if env_now.water or env_before.water else 1.0)
	var wind_gain := maxf(Vector2(env_now.force.x, env_now.force.z).length(), Vector2(env_before.force.x, env_before.force.z).length()) * dt * 1.2
	var lift := maxf(0.0, maxf(env_now.force.y, env_before.force.y))
	# PBZ-019: a crouched character on a slope may gain the slope's acceleration (host ray).
	var slope_gain := move.slope_acceleration(floor_info.normal).length() * dt * 1.2 if crouching else 0.0
	var limit := horizontal_speed_limit(float(rec.get("hspeed", 0.0)), on_ground, crouching,
		paid, float(rec.grace) > 0.0, dt, move, brake_scale) + slope_gain + wind_gain + kick.x
	var vel: Vector3 = s.vel
	var claimed := Vector2(vel.x, vel.z)
	var rise := pos.y - origin.y
	# PBZ-023: a rider on another character's head moves with it (its claimed velocity is its own,
	# relative motion): the carrier's speed is added to the distance and rise allowances.
	var carrier := _carrier_of(user_id, previous, pos)
	# PBZ-097: a rider on a moving platform moves with it (its claimed velocity is its own): the
	# platform's speed is added to the distance and rise allowances, and it is ground contact.
	var platform := _platform_carrier(previous, pos)
	# PBZ-026: jumps are paid from the host's mirror of the charges, refilled only by a ground
	# contact the host can verify; only a paid jump lifts the rise envelope to the jump speed.
	var contact := _ground_contact(rec, s, space, previous, pos, env_now.water or env_before.water,
		not carrier.is_empty() or not platform.is_empty(), dt, move)
	var standing := contact == Contact.STANDING
	var jumps := account_jumps(rec, int(s.get("jump", 0)), contact != Contact.NONE, dt, move, cfg.coyote_time)
	# PBZ-022/026 rise envelope: the fastest upward speed possible since the previous state, falling
	# with gravity (less any upward airflow); raised by a paid jump, an impulse, a pad or (on the
	# ground) climbing at up to 45° at the horizontal speed.
	var vcap_before := minf(maxf(0.0, float(rec.get("vcap", 0.0))) + kick.y, rise_limit())
	var vcap := maxf(0.0, vcap_before - (move.gravity - lift) * dt)
	if jumps > 0:
		vcap = maxf(vcap, move.jump_speed)
	if standing:
		vcap = maxf(vcap, maxf(float(rec.get("hspeed", 0.0)), claimed.length()))
	if not platform.is_empty():
		# PBZ-097: a jump off a platform adds its motion (PLATFORM_ON_LEAVE_ADD_VELOCITY).
		vcap = maxf(vcap, (move.jump_speed if jumps > 0 else 0.0) + float(platform.vspeed))
	var rise_allowance := maxf(vcap_before, vcap) * dt + RISE_SLACK + (cfg.step_height if standing else 0.0)
	if not carrier.is_empty():
		rise_allowance += float(carrier.vcap) * dt
		limit += float(carrier.hspeed)  # a jump off a carrier keeps its horizontal motion
	if not platform.is_empty():
		rise_allowance += float(platform.vspeed) * dt
		limit += float(platform.hspeed)
	if claimed.length() > limit or vel.y > vcap * 1.5 or rise > rise_allowance:
		# PBZ-022: a launch pad near either position replaces the velocity with its launch.
		var launch := _pad_launch_near(space, previous, pos)
		if launch != Vector3.ZERO:
			limit = maxf(limit, Vector2(launch.x, launch.z).length() + SPEED_TOLERANCE)
			vcap = maxf(vcap, launch.y + SPEED_TOLERANCE)
			rise_allowance = vcap * dt + cfg.step_height + RISE_SLACK
	vcap = minf(vcap, rise_limit())
	rec.vcap = vcap
	if claimed.length() > limit:
		claimed = claimed.limit_length(limit)
	s.vel = Vector3(claimed.x, minf(vel.y, vcap * 1.5), claimed.y)
	max_speed = (maxf(maxf(float(rec.get("hspeed", 0.0)), claimed.length()), max_speed) + float(carrier.get("hspeed", 0.0))
		+ float(platform.get("hspeed", 0.0)))
	rec.hspeed = claimed.length()
	rec.flags = flags
	var excess := maxf(0.0, horizontal - max_speed * dt * 1.15 - 0.05)
	excess += maxf(0.0, rise - rise_allowance)
	rec.budget = maxf(0.0, float(rec.budget) - dt * 0.5) + excess
	if excess > 3.0 or rec.budget > 2.0:
		return "moved %.2f m more than allowed" % (excess if excess > 3.0 else float(rec.budget))
	return ""


## PBZ-161 (PERF-05, MOV-12): the highest rise envelope (m/s) the host keeps for a client: the
## owner's simulation never moves faster than max_safe_speed, so a burst of acknowledged upward
## impulses, pads or jumps cannot leave the host accepting any rise for seconds afterwards (the
## envelope only decays with gravity, very slowly at 0.1× gravity).
static func rise_limit() -> float:
	return Balance.active().max_safe_speed + SPEED_TOLERANCE


## PBZ-101, host: the chain of `count` portals (PortalNetwork.explain: {hops, transform}) that
## carried a body from feet `a` to feet `b` within `dt` seconds, traced at its centre (the standing
## or crouched height), or {} when none explains the move.
func portal_chain(a: Vector3, b: Vector3, count: int, dt: float, crouched: bool) -> Dictionary:
	var net := portal_network()
	if net == null or net.is_empty():
		return {}
	var cfg := player_config()
	var up := Vector3.UP * (cfg.crouch_height if crouched else cfg.standing_height) * 0.5
	var reach := Balance.active().max_safe_speed * dt * 1.15 + PORTAL_PATH_SLACK
	return net.explain(a + up, b + up, count, reach, PORTAL_MARGIN)


## PBZ-019: normal of the world floor under a claimed position (Vector3.UP when none is found):
## one short ray on the world layer, so a client cannot claim slope acceleration on flat ground.
func _floor_normal_at(pos: Vector3) -> Vector3:
	var out := {}
	MovementEnvironment.surface_below(_space(), pos, PlayerCharacter.WORLD_LAYER, [], out)
	return out.normal


func _space() -> PhysicsDirectSpaceState3D:
	return world.get_world_3d().direct_space_state if world != null and world.is_inside_tree() else null


## PBZ-023: {hspeed, vcap} of a character carrying `user_id` on its head at position `a` or `b`
## (another client's latest accepted state, or the host's own character), or {} when none does.
func _carrier_of(user_id: String, a: Vector3, b: Vector3) -> Dictionary:
	if user_id == "":
		return {}
	var radius := player_config().radius
	for other_id: String in players:
		var other: PlayerCharacter = players[other_id]
		if other_id == user_id or not is_instance_valid(other):
			continue
		var other_rec: Dictionary = _records.get(other_id, {})
		var feet: Vector3 = other.global_position if other.is_local or other_rec.is_empty() else other_rec.pos
		var hspeed := other.horizontal_speed() if other.is_local else float(other_rec.get("hspeed", 0.0))
		var vcap := maxf(other.velocity.y if other.is_local else float(other_rec.get("vcap", 0.0)), other.stats.jump_speed)
		var slack := Vector2(hspeed, vcap) * CARRY_LAG_SEC
		if carries(feet, other.body_height(), a, radius, slack) or carries(feet, other.body_height(), b, radius, slack):
			return {hspeed = hspeed, vcap = vcap}
	return {}


## PBZ-097: {hspeed, vspeed} (the platform's peak speed, horizontal and vertical parts) of a moving
## platform carrying feet at `a` or `b` at an arena time within PLATFORM_LAG_SEC before (or
## PLATFORM_AHEAD_SEC after) the host's arena clock, or {} when none does.
func _platform_carrier(a: Vector3, b: Vector3) -> Dictionary:
	if world == null:
		return {}
	var platforms := world.moving_platforms()
	if platforms.is_empty():
		return {}
	var now := MatchPhases.arena_ms() / 1000.0
	var margin := PLATFORM_MARGIN + player_config().radius
	for platform in platforms:
		var reach := FeatureKit.reach(platform.record) + margin + 1.0
		var middle: Vector3 = platform.record["center"]
		if Vector2(a.x - middle.x, a.z - middle.z).length() > reach and Vector2(b.x - middle.x, b.z - middle.z).length() > reach:
			continue
		var t := now - PLATFORM_LAG_SEC
		while t <= now + PLATFORM_AHEAD_SEC + 0.001:
			var top := platform.top_at(t)
			if platform.carries(top, a, margin, PLATFORM_RISE) or platform.carries(top, b, margin, PLATFORM_RISE):
				var span: Vector3 = (platform.record["to"] as Vector3) - (platform.record["from"] as Vector3)
				var peak := FeatureKit.platform_peak_speed(platform.record)
				var share := Vector2(span.x, span.z).length() / maxf(span.length(), 0.001)
				return {hspeed = peak * share, vspeed = peak * absf(span.y) / maxf(span.length(), 0.001)}
			t += PLATFORM_LAG_STEP
	return {}


## PBZ-023: whether a character whose feet are at rider_feet can be standing on the head of one at
## carrier_feet with carrier_height (generous: states of the two arrive at different times; `slack`
## adds metres horizontally (x) and vertically (y) for a moving carrier).
static func carries(carrier_feet: Vector3, carrier_height: float, rider_feet: Vector3, radius: float, slack := Vector2.ZERO) -> bool:
	var top := carrier_feet.y + carrier_height
	return Vector2(rider_feet.x - carrier_feet.x, rider_feet.z - carrier_feet.z).length() < radius * 2.0 + 0.3 + slack.x 		and rider_feet.y > top - 0.6 - slack.y and rider_feet.y < top + 0.6 + slack.y


## PBZ-022: the launch velocity of the fastest launch pad within PAD_REACH of `a` or `b`, or zero.
func _pad_launch_near(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> Vector3:
	var best := Vector3.ZERO
	for pad: LaunchPad in MovementEnvironment.pads_near(space, a, PAD_REACH) + MovementEnvironment.pads_near(space, b, PAD_REACH):
		var launch := pad.launch_velocity()
		if launch.length() > best.length():
			best = launch
	return best


## PBZ-158, host: where the latest state of `user_id` the host accepted puts the player: {pos (feet),
## vel}, or {} (no record). The host's copy of a remote player trails this by the interpolation
## delay; the shot origin check (Markers) also accepts origins near it.
func reported_motion(user_id: String) -> Dictionary:
	var rec: Dictionary = _records.get(user_id, {})
	if not Session.is_host or not rec.has("pos"):
		return {}
	return {pos = rec.pos as Vector3, vel = rec.get("vel", Vector3.ZERO) as Vector3}


## PBZ-024: credit {x: horizontal, y: upward} (m/s) of the pending impulses a state acknowledges
## with `ack`: every entry up to the one with that sequence, oldest first, each once; nothing when
## the acknowledgement did not change or names no pending entry. Entries waiting longer than
## IMPULSE_PENDING_SEC are dropped (an owner that never acknowledges gets no credit).
static func credit_impulses(rec: Dictionary, ack: int, now_msec: int) -> Vector2:
	var pending: Array = rec.get("impulses", [])
	var credit := Vector2.ZERO
	if ack != int(rec.get("impulse_seen", 0)):
		var upto := -1
		for i in pending.size():
			if int(pending[i].seq) == ack:
				upto = i
		for i in upto + 1:
			credit += pending[i].credit as Vector2
		pending = pending.slice(upto + 1)
	while not pending.is_empty() and now_msec - int(pending[0].msec) > int(IMPULSE_PENDING_SEC * 1000.0):
		pending.pop_front()
	rec.impulses = pending
	rec.impulse_seen = ack
	# PBZ-161 (PERF-05): many impulses acknowledged together never credit more than the owner's own
	# simulation can reach (it limits every velocity to max_safe_speed).
	var envelope := Balance.active().max_safe_speed
	return Vector2(minf(credit.x, envelope), minf(credit.y, envelope))


## PBZ-024 (GAME.md §4.3, MOV-12), host: applies an external velocity change (knockback, boost) to
## a player; returns the change sent (limited to max_impact_delta_v, with a diagnostic when it
## clamps; zero when refused: nonfinite, negligible, unknown or disconnected player). The host's own
## character applies it at once. A client's owner gets a reliable message with the next impulse
## sequence and applies it in its own simulation; its states acknowledge the sequence and the host
## credits the impulse to its movement check then (credit_impulses). Combat (PBZ-045) supplies
## BalanceConfig.impact_velocity(); spawn protection and team rules are decided by the caller.
func apply_impulse(user_id: String, delta_v: Vector3) -> Vector3:
	var player: PlayerCharacter = players.get(user_id)
	if not Session.is_host or world == null or player == null:
		return Vector3.ZERO
	if not delta_v.is_finite():
		AppLog.warn("sync", "Refused a nonfinite impulse for %s." % _name(user_id))
		return Vector3.ZERO
	var dv := delta_v.limit_length(Balance.active().max_impact_delta_v)
	if dv.length() < delta_v.length() - 0.001:
		stats.impulse_clamps += 1
		AppLog.warn("sync", "Impulse for %s limited to %.1f m/s (%.1f m/s requested)." % [_name(user_id), dv.length(), delta_v.length()])
	if dv.length_squared() < 0.000001:
		return Vector3.ZERO
	if user_id == Session.local_user_id():
		stats.impulses += 1
		return player.apply_impulse(dv)
	var rec: Dictionary = _records.get(user_id, {})
	var peer := Session.peer_for_user(user_id)
	if rec.is_empty() or peer <= 0:
		return Vector3.ZERO  # reserved (disconnected) player: nobody simulates it
	stats.impulses += 1
	var credit := Vector2(Vector2(dv.x, dv.z).length(), maxf(0.0, dv.y))
	var pending: Array = rec.impulses
	var entry: Dictionary
	if pending.size() >= MAX_PENDING_IMPULSES:
		entry = pending.back()  # same sequence again: acknowledged together
		var merged := (entry.credit as Vector2) + credit
		var envelope := Balance.active().max_safe_speed
		entry.credit = Vector2(minf(merged.x, envelope), minf(merged.y, envelope))  # PBZ-161: bounded
		entry.msec = Time.get_ticks_msec()
	else:
		rec.impulse_seq = int(rec.impulse_seq) % 255 + 1  # 1..255; 0 means none since the teleport
		entry = {seq = rec.impulse_seq, credit = credit, msec = Time.get_ticks_msec()}
		pending.append(entry)
	var seq := int(entry.seq)
	send_gameplay(func() -> void: _rpc_impulse.rpc_id(peer, seq, dv), true)
	return dv


@rpc("authority", "call_remote", "reliable")
func _rpc_impulse(seq: int, delta_v: Vector3) -> void:
	var me := local_player()
	if me == null:
		return
	me.apply_impulse(delta_v)  # limits it again (defence in depth)
	me.impulse_ack = seq & 0xFF


enum Contact { NONE, TOUCHED, STANDING }


## PBZ-026: the ground contact the host can verify between two states. STANDING: the state claims
## grounded and world or prop ground lies under the claimed feet (or a carrier's head): jumps
## refill, ground climbing and step-ups are allowed. TOUCHED: in water, or a new landing on the
## counter (a bunny hop can touch the ground between two states) near ground below either
## position: jumps refill only. A claim away from any ground verifies nothing.
func _ground_contact(rec: Dictionary, s: Dictionary, space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3,
		in_water: bool, on_carrier: bool, dt: float, move: MovementStats) -> Contact:
	var landed := int(s.get("land", 0)) != int(rec.get("land_seen", -1))
	rec.land_seen = int(s.get("land", 0))
	var radius := player_config().radius
	if int(s.flags) & PlayerStateCodec.FLAG_GROUNDED != 0 and (on_carrier or ground_within(space, b, GROUND_REACH, radius)):
		return Contact.STANDING
	if in_water:
		return Contact.TOUCHED
	var reach := GROUND_REACH + move.jump_speed * dt
	if landed and (on_carrier or ground_within(space, a, reach, radius) or ground_within(space, b, reach, radius)):
		return Contact.TOUCHED
	return Contact.NONE


## PBZ-026: world or prop ground within `depth` below `feet`, over a round footprint of
## FOOTPRINT × radius (a body resting on a ledge edge counts, a wall beside it does not).
static func ground_within(space: PhysicsDirectSpaceState3D, feet: Vector3, depth: float, radius: float) -> bool:
	if space == null or not feet.is_finite() or depth <= 0.0:
		return false
	var foot := CylinderShape3D.new()
	foot.radius = maxf(0.02, radius * FOOTPRINT)
	foot.height = depth + 0.05
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = foot
	query.transform = Transform3D(Basis(), feet + Vector3.DOWN * ((depth + 0.05) * 0.5 - 0.05))
	query.collision_mask = GROUND_MASK
	return not space.intersect_shape(query, 1).is_empty()


## PBZ-026 (GAME.md §6.1, MOV-05): the host mirrors the owner's jump charges. A verified contact
## refills them; in the air the ground jump lapses after the coyote time (+ JUMP_COYOTE_SLACK), as in
## the owner simulation; each new jump on the counter (at most three per state) spends one charge.
## Returns how many the host paid (an unpaid jump raises nothing, so its rise counts as excess).
static func account_jumps(rec: Dictionary, count: int, contact: bool, dt: float, move: MovementStats, coyote: float) -> int:
	var cap := move.jump_charges
	if contact:
		rec.jumps_left = cap
		rec.air_time = 0.0
	else:
		rec.air_time = float(rec.get("air_time", 0.0)) + dt
		if float(rec.air_time) > coyote + JUMP_COYOTE_SLACK and int(rec.get("jumps_left", cap)) >= cap:
			rec.jumps_left = cap - 1
	var seen := int(rec.get("jump_seen", -1))
	var new_jumps := (count - seen) & 0xFF if seen >= 0 else 0
	var paid := 0
	for i in mini(new_jumps, 3):
		if int(rec.get("jumps_left", cap)) > 0:
			rec.jumps_left = int(rec.get("jumps_left", cap)) - 1
			paid += 1
	rec.jump_seen = count
	return paid


## PBZ-016: the host mirrors the owner's dodge charges (same balance values: sequential recovery
## as a fractional pool, one charge per cooldown). Each new dodge on the counter (at most three per
## state) spends one charge; returns how many the host paid. An unpaid dodge raises nothing, so its
## speed and distance count as excess (horizontal_speed_limit).
func _account_dodges(rec: Dictionary, count: int, dt: float, move: MovementStats) -> int:
	var cap := float(move.dodge_charges)
	var pool := float(rec.dodge_pool)
	pool = cap if pool < 0.0 else minf(cap, pool + dt / move.dodge_cooldown)
	var new_dodges := (count - int(rec.dodge_seen)) & 0xFF if int(rec.dodge_seen) >= 0 else 0
	var paid := 0
	for i in mini(new_dodges, 3):
		if pool >= 1.0 - DODGE_POOL_TOLERANCE:
			pool -= 1.0
			paid += 1
	rec.dodge_pool = pool
	rec.dodge_seen = count
	return paid


## PBZ-021: whether a character on the ground for ground_time seconds must be braking (above its
## gait, standing): only after the bunny-hop window and GROUND_GRACE_SEC.
static func braking_applies(ground_time: float, move: MovementStats) -> bool:
	return ground_time > move.bunny_hop_window + GROUND_GRACE_SEC


## PBZ-018: highest horizontal speed a state may claim (m/s). The previous accepted speed (or the
## gait, if slower: acceleration reaches it within a few frames) plus the impulse of each dodge the
## host paid in this interval, plus SPEED_TOLERANCE. In the air and while crouched momentum is
## kept (air control and crouch momentum never brake it); standing on the ground outside a dodge
## burst, speed above the gait must fall at least at MIN_BRAKING_SHARE × braking, so a client cannot
## drop friction to keep dodge speed. Never above the balance safety envelope.
## PBZ-022: brake_scale is the host's traction factor at the claimed position (ice, water).
static func horizontal_speed_limit(previous: float, on_ground: bool, crouched: bool, paid_dodges: int, in_burst: bool,
		dt: float, move: MovementStats, brake_scale: float = 1.0) -> float:
	var base := maxf(previous, move.move_speed)
	if on_ground and not crouched and not in_burst and previous > move.move_speed:
		base = maxf(move.move_speed, previous - MIN_BRAKING_SHARE * move.ground_braking * brake_scale * dt)
	return minf(base + paid_dodges * move.dodge_impulse + SPEED_TOLERANCE, Balance.active().max_safe_speed)


func _new_record(player: PlayerCharacter) -> Dictionary:
	var tp := int(_tp_carry.get(player.user_id, 0))  # PBZ-179: carried across an arena change
	_tp_carry.erase(player.user_id)
	return {tp = tp, seq = 0, has_seq = false, t = 0, pos = player.global_position, budget = 0.0,
		dodge_pool = -1.0, dodge_seen = -1, hspeed = 0.0, flags = 0, grace = 0.0, ground_time = 0.0, vcap = 0.0,
		impulses = [], impulse_seq = 0, impulse_seen = 0, jump_seen = -1, land_seen = -1, jumps_left = 1, air_time = 0.0}


## Host: moves a player (validation correction or recovery). The owner applies it and
## acknowledges by sending states with the new teleport sequence; older states are ignored.
func teleport_player(user_id: String, pos: Vector3, yaw: float, reason: String = "") -> void:
	var rec: Dictionary = _records.get(user_id, {})
	var player: PlayerCharacter = players.get(user_id)
	if rec.is_empty() or player == null:
		return
	rec.tp = (int(rec.tp) + 1) & 0xFF
	rec.pos = pos
	rec.has_seq = false
	rec.budget = 0.0
	# PBZ-024: the owner restarts its acknowledgement at the teleport (ordered after any earlier
	# impulse message), so the impulse sequence restarts here too.
	rec.impulses = []
	rec.impulse_seq = 0
	rec.impulse_seen = 0
	if rec.has("hold_at"):
		rec.hold_pos = pos  # PBZ-051: a held player stays where the host put it (no new grace)
	_relay.erase(user_id)
	player_teleported.emit(user_id)
	if user_id == Session.local_user_id():
		_apply_teleport(rec.tp, pos, yaw, reason)
	else:
		player.reset_net_state(pos, yaw)
		var peer := Session.peer_for_user(user_id)
		if peer > 0:
			var tp := int(rec.tp)
			send_gameplay(func() -> void: _rpc_teleport.rpc_id(peer, tp, pos, yaw, reason), true)


## Host: technical recovery (PBZ-025: invalid position, stuck in world geometry, only malformed
## states). Not a death or health mechanic: the held object is released, then the player returns
## to the assigned spawn (or the nearest free valid spawn) with zero velocity, and every peer sees
## the corrected position. Falling out of the arena is eliminate_void, not this.
func recover_player(user_id: String, reason: String) -> void:
	if not Session.is_host or world == null or not players.has(user_id):
		return
	stats.recoveries += 1
	release_objects_of(user_id)
	var spawn := world.recovery_spawn(user_id)
	AppLog.info("sync", "%s returned to a spawn point (%s)." % [_name(user_id), reason])
	teleport_player(user_id, spawn.origin, spawn.basis.get_euler().y, reason)
	player_recovered.emit(user_id, reason)


## PBZ-025 (GAME.md §4.3, MOV-13), host: a player fell out of the arena (below or beside
## playable_bounds): a gameplay elimination, logged and counted apart from technical recovery.
## One elimination per fall: the teleport makes later states of the falling body stale (old
## teleport sequence).
func eliminate_void(user_id: String) -> void:
	if not Session.is_host or world == null or not players.has(user_id):
		return
	AppLog.info("sync", "%s fell into the void." % _name(user_id))
	eliminate(user_id, &"void")


## PBZ-099 (GAME.md §4.4 and §9.2, CMB-15), host: a player's feet entered a lethal hazard's volume
## (MatchWorld.lethal_hazard; lava: its footprint from its floor to HazardKit.LETHAL_HEIGHT over its
## surface). A gameplay elimination whose cause is the hazard's kind, credited like a fall to the last
## opposing hitter (Combat, PBZ-049). One per contact: the teleport makes the later states of the
## dying body stale, and a respawning player cannot die again.
func eliminate_hazard(user_id: String, hazard: Dictionary) -> void:
	if not Session.is_host or world == null or not players.has(user_id):
		return
	AppLog.info("sync", "%s fell into %s (%s)." % [_name(user_id), str(hazard.get("kind", "?")), str(hazard.get("id", "?"))])
	eliminate(user_id, StringName(str(hazard.get("kind", ""))))


## Host: a gameplay elimination (cause in ELIMINATION_REASONS: &"void" PBZ-025, &"lava" PBZ-099, &"hits" PBZ-041,
## &"headshots" PBZ-042),
## announced with player_eliminated (the owner gets it with the teleport). PBZ-053: the player goes
## to its fixed assigned spawn (GAME.md §11: never another one), where it counts down to its respawn
## (Respawns, started by Combat); a respawning player cannot be eliminated again. PBZ-054: it starts
## its next life fresh: the host's mirror of its dodge and jump charges is full again
## (reset_life_record), the owner resets its own with the teleport (PlayerCharacter.reset_life) and
## Markers refills its hopper and gas (player_eliminated).
func eliminate(user_id: String, cause: StringName) -> void:
	if not Session.is_host or world == null or not players.has(user_id) or not String(cause) in ELIMINATION_REASONS:
		return
	if Respawns.is_respawning(user_id):
		stats.respawning_deaths += 1
		return
	if cause == &"void":
		stats.void_eliminations += 1
	elif String(cause) in HAZARD_REASONS:
		stats.hazard_eliminations += 1
	else:
		stats.hit_eliminations += 1
	release_objects_of(user_id)
	var spawn := world.spawn_transform(world.assigned_spawn(user_id))
	teleport_player(user_id, spawn.origin, spawn.basis.get_euler().y, String(cause))
	reset_life_record(_records.get(user_id, {}), (players[user_id] as PlayerCharacter).stats)
	if user_id != Session.local_user_id():
		player_eliminated.emit(user_id, cause)


## PBZ-054: the host's mirror of a player a death placed at its spawn: full dodge pool (at the next
## state) and full jump charges, as the owner resets its own (PlayerCharacter.reset_life). Without
## it, a player who died with spent charges and dodged at once after its respawn would be corrected
## (the mirror recovers one charge per dodge cooldown only). No record (the host's own character):
## nothing to do.
static func reset_life_record(rec: Dictionary, move: MovementStats) -> void:
	if rec.is_empty():
		return
	rec.dodge_pool = -1.0
	rec.jumps_left = move.jump_charges
	rec.air_time = 0.0


## Host: drops every object the player holds where it is (disconnect, recovery, removal).
func release_objects_of(user_id: String) -> void:
	if not Session.is_host:
		return
	for entity in entities:
		var prop := entity as NetProp
		if prop and prop.holder == user_id:
			prop.host_release(players.get(user_id), false, prop.global_position, Vector3.ZERO)


## The prop a player holds, or null.
func held_by(user_id: String) -> NetProp:
	for entity in entities:
		var prop := entity as NetProp
		if prop and prop.holder == user_id:
			return prop
	return null


# --- Interactions (client request -> host validation -> reliable state) ---------------------

## Local player: asks the host to use an interactable at the aimed point.
func request_interact(entity: Node, point: Vector3) -> void:
	if Session.is_host:
		_host_interact(Session.local_user_id(), entity, point)
	elif int(entity.get("net_index")) >= 0:
		_rpc_interact.rpc_id(1, int(entity.get("net_index")), point)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_interact(index: int, point: Vector3) -> void:
	if not Session.is_host or world == null or Session.state != Session.State.ACTIVE:
		return
	var user_id := Session.user_for_peer(multiplayer.get_remote_sender_id())
	if user_id != "" and index >= 0 and index < entities.size():
		_host_interact(user_id, entities[index], point)


func _host_interact(user_id: String, entity: Node, point: Vector3) -> void:
	var player: PlayerCharacter = players.get(user_id)
	if player == null or not entity.is_in_group(&"interactable"):
		return
	if Session.is_frozen() or not MatchPhases.controls_live() or Respawns.is_respawning(user_id) \
			or not Session.roster.get(user_id, {}).get("loaded", false) or not _request_allowed(user_id):
		stats.refused += 1
		return  # the session is frozen, the match holds (PBZ-051), this player is still synchronizing, or requests too fast
	var problem := check_reach(player, entity, point)
	if problem == "" and entity.interaction_prompt(player) == "":
		problem = "not available"  # e.g. already held by someone else (first request won)
	if problem != "":
		stats.refused += 1
		AppLog.info("interact", "Refused %s for %s: %s." % [entity.get("net_id"), _name(user_id), problem])
		return
	stats.interactions += 1
	entity.host_interact(player)


## Host: can this player reach this point on the entity? "" when yes, else the reason.
func check_reach(player: PlayerCharacter, entity: Node, point: Vector3) -> String:
	if not point.is_finite():
		return "invalid point"
	var eye := player.aim_transform().origin
	var distance := eye.distance_to(point)
	if distance > player.config.interact_distance + REACH_TOLERANCE:
		return "too far (%.1f m)" % distance
	var bounds: AABB = entity.interaction_bounds() if entity.has_method("interaction_bounds") else collision_bounds(entity)
	if not bounds.grow(0.35).has_point(point):
		return "point is not on the object"
	var exclude: Array[RID] = []
	var held := held_by(player.user_id)
	if held:
		exclude.append(held.get_rid())
	var query := PhysicsRayQueryParameters3D.create(eye, point, LOS_MASK, exclude)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and PlayerInteractor.find_interactable(hit.collider) != entity \
			and (hit.position as Vector3).distance_to(point) > 0.15:
		return "line of sight blocked"
	return ""


## Global AABB of every enabled collision shape below a node.
static func collision_bounds(root: Node) -> AABB:
	var result := AABB()
	var first := true
	for node in root.find_children("*", "CollisionShape3D", true, false):
		var shape_node := node as CollisionShape3D
		if shape_node.shape == null or shape_node.disabled:
			continue
		var box := shape_node.global_transform * shape_node.shape.get_debug_mesh().get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


## Host: sends an entity's state to every client (reliable). event names a one-shot cue
## (e.g. &"pickup", &"throw") so each peer plays the matching sound exactly once.
func broadcast_entity(entity: Node, event: StringName = &"") -> void:
	if Session.is_host and world != null and not multiplayer.get_peers().is_empty():
		_rpc_entity_state.rpc(int(entity.get("net_index")), entity.get_state(), event)


func _broadcast_all_entities() -> void:
	for entity in entities:
		broadcast_entity(entity)


@rpc("authority", "call_remote", "reliable")
func _rpc_entity_state(index: int, state: Dictionary, event: StringName) -> void:
	if world == null:
		return
	if StateSync.receiving():
		_deferred.append([index, state, event])  # applied after the snapshot, never before it
		return
	_apply_entity_state(index, state, event)


func _apply_entity_state(index: int, state: Dictionary, event: StringName) -> void:
	if world != null and index >= 0 and index < entities.size():
		entities[index].apply_state(state, event)


## Client: applies entity states held back while a snapshot was arriving (after applying it).
func flush_deferred() -> void:
	var pending := _deferred
	_deferred = []
	for item: Array in pending:
		_apply_entity_state(int(item[0]), item[1], item[2])


## Generic follow-up request on an entity (e.g. &"release" of a held voice device). The host
## calls entity.host_action(player, action); the entity validates it (Batch 03).
func request_entity_action(entity: Node, action: StringName) -> void:
	if Session.is_host:
		var player: PlayerCharacter = players.get(Session.local_user_id())
		if player != null and entity.has_method("host_action"):
			entity.host_action(player, action)
	elif int(entity.get("net_index")) >= 0 and Session.is_in_session():
		_rpc_entity_action.rpc_id(1, int(entity.get("net_index")), action)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_entity_action(index: int, action: StringName) -> void:
	if not Session.is_host or world == null or index < 0 or index >= entities.size():
		return
	var player: PlayerCharacter = players.get(Session.user_for_peer(multiplayer.get_remote_sender_id()))
	if player != null and entities[index].has_method("host_action") and _request_allowed(player.user_id):
		entities[index].host_action(player, action)


## Local holder: asks the host to throw or drop the held prop from where the holder sees it.
func request_release(prop: NetProp, throw: bool) -> void:
	var me := local_player()
	if me == null or Session.is_frozen():
		return  # B06-W11: not while frozen (a handover snapshot already holds the current state)
	if Session.is_host:
		prop.host_release(me, throw, prop.global_position, me.aim_forward())
	else:
		_rpc_release.rpc_id(1, prop.net_index, throw, prop.global_position, me.aim_forward())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_release(index: int, throw: bool, pos: Vector3, dir: Vector3) -> void:
	if not Session.is_host or world == null or index < 0 or index >= entities.size():
		return
	var user_id := Session.user_for_peer(multiplayer.get_remote_sender_id())
	var prop := entities[index] as NetProp
	if Session.is_frozen() or not _request_allowed(user_id):
		stats.refused += 1
		return
	if prop and user_id != "" and prop.holder == user_id:
		prop.host_release(players.get(user_id), throw, pos, dir)


## Host: one more request from this player within REQUEST_RATE/REQUEST_BURST (B06-W11).
func _request_allowed(user_id: String) -> bool:
	var now := Time.get_ticks_msec()
	var bucket: Array = _request_budget.get(user_id, [REQUEST_BURST, now])
	var tokens := minf(REQUEST_BURST, float(bucket[0]) + (now - int(bucket[1])) / 1000.0 * REQUEST_RATE)
	if tokens < 1.0:
		_request_budget[user_id] = [tokens, now]
		return false
	_request_budget[user_id] = [tokens - 1.0, now]
	return true


@rpc("authority", "call_remote", "unreliable")
func _rpc_props(packet: PackedByteArray) -> void:
	if world == null:
		return
	for i in packet.size() / NetProp.SNAPSHOT_SIZE:
		var s := NetProp.decode_snapshot(packet, i * NetProp.SNAPSHOT_SIZE)
		var index := int(s.get("index", -1))
		if index >= 0 and index < entities.size() and entities[index] is NetProp:
			(entities[index] as NetProp).push_snapshot(s)


# --- Clients: relayed states and corrections ------------------------------------------------

@rpc("authority", "call_remote", "unreliable")
func _rpc_states(packet: PackedByteArray) -> void:
	if world == null:
		return
	var local_id := Session.local_user_id()
	for i in packet.size() / PlayerStateCodec.SIZE:
		var s := PlayerStateCodec.decode(packet, i * PlayerStateCodec.SIZE)
		if s.is_empty():
			continue
		var user_id: String = _order_to_user.get(int(s.order), "")
		if user_id == "" or user_id == local_id:
			continue
		var player: PlayerCharacter = players.get(user_id)
		if player:
			player.push_net_state(s)
			stats.states_received += 1


@rpc("authority", "call_remote", "reliable")
func _rpc_teleport(tp: int, pos: Vector3, yaw: float, reason: String) -> void:
	_apply_teleport(tp, pos, yaw, reason)


func _apply_teleport(tp: int, pos: Vector3, yaw: float, reason: String) -> void:
	_local_tp = tp
	var me := local_player()
	if me == null or not pos.is_finite():
		return
	me.teleport(pos, yaw)
	if reason in ELIMINATION_REASONS:
		me.reset_life()  # PBZ-054: the next life starts fresh at the spawn
		player_eliminated.emit(me.user_id, StringName(reason))
	elif reason != "":
		player_recovered.emit(me.user_id, reason)


# --- World snapshot (recovery.md) ---------------------------------------------------------------
# The complete restorable state of a running match, keyed only by stable ids: players by user_id
# (never peer ids or display names), entities by net_id. Plain values only (no objects), so it
# survives var_to_bytes/bytes_to_var. Late join, reconnection and host migration send and apply
# it through the "players" and "entities" state sections (StateRegistry, WORLD scope).

## The world as this peer's authority sees it. On the host: remote players at their last
## accepted state. {} entries when no world is loaded.
func capture_snapshot() -> Dictionary:
	var snap := {
		version = SNAPSHOT_VERSION, protocol = Product.protocol_version(),
		map = world.scene_file_path if world else "", time_ms = Time.get_ticks_msec(),
		players = {}, entities = {},
	}
	if world == null:
		return snap
	for user_id: String in players:
		snap.players[user_id] = capture_player(user_id)
	for entity in entities:
		snap.entities[str(entity.get("net_id"))] = entity.get_state()
	return snap


## One player's restorable state: position, yaw, pitch, crouch, flashlight, held object.
func capture_player(user_id: String) -> Dictionary:
	var player: PlayerCharacter = players.get(user_id)
	if player == null:
		return {}
	var pos := player.global_position
	var rec: Dictionary = _records.get(user_id, {})
	if not rec.is_empty() and user_id != Session.local_user_id():
		pos = rec.pos
	var held := held_by(user_id)
	# PBZ-016: dodge charges (the host's own character, or the host's mirror of a client's).
	var charges := player.dodge_charges
	var recharge := player.dodge_recharge
	if not rec.is_empty() and user_id != Session.local_user_id():
		var pool := float(rec.get("dodge_pool", -1.0))
		if pool < 0.0:
			charges = player.stats.dodge_charges  # PBZ-054: a full mirror (a new record, a death)
			recharge = 0.0
		else:
			charges = floori(pool)
			recharge = (pool - floorf(pool)) * player.stats.dodge_cooldown
	return {
		pos = pos, yaw = player.rotation.y, pitch = player.pitch, crouched = player.crouched,
		flashlight = player.flashlight_on, holding = str(held.net_id) if held else "",
		dodge_charges = charges, dodge_recharge = recharge,
	}


## Host (or offline): applies a capture_snapshot() result to the running world of the same map
## and sends the outcome to every client: entities by net_id (apply_state + broadcast), players
## present by user_id (teleported with yaw; held objects of absent players are
## dropped). Crouch, pitch and flashlight stay owner-controlled: they are restored only for the
## host's own character. Unknown ids are skipped and logged. Returns false if incompatible.
func restore_snapshot(snap: Dictionary) -> bool:
	if world == null or not multiplayer.is_server():
		return false
	if int(snap.get("version", 0)) != SNAPSHOT_VERSION or str(snap.get("map", "")) != world.scene_file_path:
		AppLog.error("world", "Snapshot rejected: version %s, map '%s'." % [snap.get("version"), snap.get("map")])
		return false
	var by_id := {}
	for entity in entities:
		by_id[str(entity.get("net_id"))] = entity
	var skipped := 0
	var entity_states: Dictionary = snap.get("entities", {})
	for net_id: Variant in entity_states:
		var entity: Node = by_id.get(str(net_id))
		var state: Variant = entity_states[net_id]
		if entity == null or not state is Dictionary:
			skipped += 1
			continue
		var copy := (state as Dictionary).duplicate()
		if copy.has("holder") and not players.has(str(copy.holder)):
			copy.holder = ""  # the holder is not in the match: the object stays where it was
		entity.apply_state(copy)
		broadcast_entity(entity)
	var player_states: Dictionary = snap.get("players", {})
	for user_id: Variant in player_states:
		var state: Variant = player_states[user_id]
		if not players.has(str(user_id)) or not state is Dictionary:
			skipped += 1
			continue
		restore_player(str(user_id), state)
	AppLog.info("world", "Snapshot restored: %d entities, %d players, %d skipped." % [
			entity_states.size(), player_states.size(), skipped])
	return true


## Host: moves a present player to a captured state (see restore_snapshot).
func restore_player(user_id: String, state: Dictionary) -> void:
	var pos: Variant = state.get("pos")
	var player: PlayerCharacter = players.get(user_id)
	if player == null or not pos is Vector3 or not (pos as Vector3).is_finite():
		return
	teleport_player(user_id, pos, float(state.get("yaw", 0.0)))
	var rec: Dictionary = _records.get(user_id, {})
	if not rec.is_empty() and state.get("dodge_charges") is int:
		var recharge := float(state.get("dodge_recharge", 0.0))
		rec.dodge_pool = clampf(float(state.dodge_charges) + (recharge / player.stats.dodge_cooldown if is_finite(recharge) else 0.0),
			0.0, float(player.stats.dodge_charges))
	if user_id == Session.local_user_id():
		if state.get("dodge_charges") is int:
			player.restore_dodges(int(state.dodge_charges), float(state.get("dodge_recharge", 0.0)))
		player.pitch = float(state.get("pitch", 0.0))
		if bool(state.get("flashlight", false)) != player.flashlight_on:
			player.set_flashlight(bool(state.get("flashlight", false)))


## Snapshot encoding for transfer or storage (Godot binary serialization, objects never decoded).
## Size grows with players and entities; the test map with 8 players exceeds one EOS packet
## (1170 bytes), so Batch 04 sends it in chunks over the reliable channel.
static func snapshot_to_bytes(snap: Dictionary) -> PackedByteArray:
	return var_to_bytes(snap)


static func snapshot_from_bytes(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 4:
		return {}
	var value: Variant = bytes_to_var(bytes)
	return value if value is Dictionary else {}


# --- Recovery (Batch 04, recovery.md) ---------------------------------------------------------

## Host: spawn index for a player joining a running match (the map decides; MatchWorld picks a
## free spawn point so nobody spawns inside another player).
func late_join_spawn(user_id: String) -> int:
	if world:
		return world.late_join_spawn_index(user_id)
	return int(Session.roster.get(user_id, {}).get("order", 0)) % Session.SPAWN_COUNT


## Host: a player takes back their reserved place. Their own last position (reported in the
## handshake) is accepted when it is within RETURN_TOLERANCE of the host's view; the first state
## they send then starts from there.
func prepare_return(user_id: String, pos: Variant, yaw: Variant) -> void:
	var rec: Dictionary = _records.get(user_id, {})
	var player: PlayerCharacter = players.get(user_id)
	if rec.is_empty() or player == null:
		return
	rec.has_seq = false
	rec.budget = 0.0
	rec.pos = player.global_position
	if pos is Vector3 and (pos as Vector3).is_finite() and world and not world.is_out_of_bounds(pos) \
			and (pos as Vector3).distance_to(player.global_position) <= RETURN_TOLERANCE:
		rec.pos = pos
		player.reset_net_state(pos, float(yaw) if yaw is float and is_finite(yaw) else player.rotation.y)  # B06-W08


## This peer became (true) or stopped being (false) the host: validation records from the
## current characters, props switch simulation mode.
func _on_authority(as_host: bool) -> void:
	if impairment:
		impairment.clear()  # messages of the old authority epoch are never delivered late
	_records.clear()
	_relay.clear()
	_request_budget.clear()
	if as_host:
		for user_id: String in players:
			var player: PlayerCharacter = players[user_id]
			_records[user_id] = _new_record(player)
	for entity in entities:
		if entity.has_method("on_authority_changed"):
			entity.on_authority_changed(as_host)
	_apply_freeze()


## Host: props hold still while the session is frozen (recovery.md "Freeze").
func _apply_freeze() -> void:
	var frozen := Session.is_host and Session.is_frozen()
	for entity in entities:
		if entity is NetProp:
			(entity as NetProp).set_sim_frozen(frozen)


func _validate_map(data: Variant) -> String:
	if not data is Dictionary:
		return "not a dictionary"
	for value: Variant in (data as Dictionary).values():
		if not value is Dictionary:
			return "malformed entry"
	return ""


func _capture_players(_ctx: Dictionary) -> Variant:
	if world == null:
		return null
	var out := {}
	for user_id: String in players:
		var state := capture_player(user_id)
		state.tp = int(_records.get(user_id, {}).get("tp", 0))
		out[user_id] = state
	return out


## Clients: own character to the authoritative state (and the host's teleport sequence), others
## as remote proxies. A new host (graceful handover) takes the old host's view of everyone else;
## its own character stays where it is.
func _restore_players(data: Variant, ctx: Dictionary) -> void:
	if world == null:
		return
	var me_id := Session.local_user_id()
	for user_id: Variant in data:
		var state: Variant = data[user_id]
		var player: PlayerCharacter = players.get(str(user_id))
		if not state is Dictionary or player == null:
			continue
		if ctx.get("as_host", false):
			if str(user_id) != me_id:
				restore_player(str(user_id), state)
		elif str(user_id) == me_id:
			_restore_local(state)
		else:
			player.restore_remote(state)


func _restore_local(state: Dictionary) -> void:
	var me := local_player()
	var pos: Variant = state.get("pos")
	if me == null or not pos is Vector3 or not (pos as Vector3).is_finite():
		return
	_local_tp = int(state.get("tp", 0))
	me.teleport(pos, float(state.get("yaw", me.rotation.y)))
	me.pitch = float(state.get("pitch", 0.0))
	if state.get("dodge_charges") is int:
		me.restore_dodges(int(state.dodge_charges), float(state.get("dodge_recharge", 0.0)))
	if bool(state.get("flashlight", false)) != me.flashlight_on:
		me.set_flashlight(bool(state.get("flashlight", false)))


func _capture_entities(_ctx: Dictionary) -> Variant:
	if world == null:
		return null
	var out := {}
	for entity in entities:
		out[str(entity.get("net_id"))] = entity.get_state()
	return out


## Entities by net_id. On a new host an object held by someone no longer in the session is
## dropped where it is.
func _restore_entities(data: Variant, ctx: Dictionary) -> void:
	if world == null:
		return
	var by_id := {}
	for entity in entities:
		by_id[str(entity.get("net_id"))] = entity
	var as_host := bool(ctx.get("as_host", false))
	var skipped := 0
	for net_id: Variant in data:
		var entity: Node = by_id.get(str(net_id))
		var state: Variant = data[net_id]
		if entity == null or not state is Dictionary:
			skipped += 1
			continue
		var copy := (state as Dictionary).duplicate()
		if as_host and str(copy.get("holder", "")) != "" and not players.has(str(copy.holder)):
			copy.holder = ""
		entity.apply_state(copy)
	if skipped > 0:
		AppLog.warn("world", "%d entity state(s) in the snapshot did not match this map." % skipped)


func _rebuild_order_map() -> void:
	_order_to_user.clear()
	for entry: Dictionary in Session.roster.values():
		_order_to_user[int(entry.order) & 0xFF] = entry.user_id  # the codec carries order & 0xFF (B06-W04)


func _name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", user_id))
