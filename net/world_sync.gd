extends Node
## Autoload "WorldSync": provider-independent gameplay replication over Session's multiplayer peer
## (docs/features/architecture.md "Gameplay architecture", player.md "Network synchronization").
##
## Players: each peer simulates its own character and sends a PlayerStateCodec record to the host
## (unreliable, game/player_send_rate Hz). The host validates it (teleport sequence, ordering,
## speed against its own stamina model, out-of-bounds), corrects with a sequenced teleport when
## needed, and relays accepted records of every player to all clients in one packet. Remote
## characters interpolate through SnapshotBuffer. A client can only ever send its own state: the
## host derives the identity from the transport peer, never from packet content.

signal player_added(player: PlayerCharacter)
signal player_removed(user_id: String)
## Emitted on the host and on the affected player's machine.
signal player_recovered(user_id: String, reason: String)

var world: MatchWorld
var players: Dictionary = {}  # user_id -> PlayerCharacter
var stats := {states_sent = 0, states_received = 0, relays_sent = 0, corrections = 0, recoveries = 0}

var _records: Dictionary = {}  # host only: user_id -> validation record
var _relay: Dictionary = {}  # host only: user_id -> latest accepted record bytes
var _order_to_user: Dictionary = {}
var _local_seq := 0
var _local_tp := 0
var _send_accum := 0.0


func _ready() -> void:
	Session.roster_changed.connect(_rebuild_order_map)
	Session.state_changed.connect(func(_s: Session.State) -> void: _rebuild_order_map())


# --- World and player registry --------------------------------------------------------------

func attach_world(map: MatchWorld) -> void:
	world = map
	_local_tp = 0
	_local_seq = 0
	_rebuild_order_map()


func detach_world(map: MatchWorld) -> void:
	if world != map:
		return
	world = null
	players.clear()
	_records.clear()
	_relay.clear()


func local_player() -> PlayerCharacter:
	return players.get(Session.local_user_id())


func register_player(player: PlayerCharacter) -> void:
	players[player.user_id] = player
	if Session.is_host:
		_records[player.user_id] = _new_record(player)
	player_added.emit(player)


func unregister_player(user_id: String) -> void:
	players.erase(user_id)
	_records.erase(user_id)
	_relay.erase(user_id)
	player_removed.emit(user_id)


func player_config() -> PlayerConfig:
	return world.player_config if world else PlayerConfig.load_default()


# --- Sending --------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world == null or Session.state != Session.State.ACTIVE:
		return
	_send_accum += delta
	var interval := 1.0 / maxf(1.0, float(ProjectSettings.get_setting("game/player_send_rate", 20.0)))
	if _send_accum < interval:
		return
	_send_accum = fmod(_send_accum, interval)
	var me := local_player()
	if me:
		var record := _local_state(me)
		if Session.is_host:
			var rec: Dictionary = _records.get(me.user_id, {})
			if not rec.is_empty():
				rec.pos = me.global_position
				rec.stamina.value = me.stamina.value
			if world.is_out_of_bounds(me.global_position):
				recover_player(me.user_id, "out of bounds")
			else:
				_relay[me.user_id] = PlayerStateCodec.encode(record)
		else:
			_rpc_state.rpc_id(1, PlayerStateCodec.encode(record))
			stats.states_sent += 1
	if Session.is_host and not _relay.is_empty():
		if not multiplayer.get_peers().is_empty():
			var packet := PackedByteArray()
			for bytes: PackedByteArray in _relay.values():
				packet.append_array(bytes)
			_rpc_states.rpc(packet)
			stats.relays_sent += 1
		_relay.clear()


func _local_state(me: PlayerCharacter) -> Dictionary:
	_local_seq = (_local_seq + 1) & 0xFFFF
	var flags := 0
	if me.grounded: flags |= PlayerStateCodec.FLAG_GROUNDED
	if me.sprinting: flags |= PlayerStateCodec.FLAG_SPRINT
	if me.crouched: flags |= PlayerStateCodec.FLAG_CROUCH
	if me.flashlight_on: flags |= PlayerStateCodec.FLAG_FLASHLIGHT
	return {
		order = int(Session.roster.get(me.user_id, {}).get("order", 0)), seq = _local_seq, tp = _local_tp,
		t = Time.get_ticks_msec(), pos = me.global_position, vel = me.velocity, yaw = me.rotation.y,
		pitch = me.pitch, flags = flags, stamina = me.stamina.ratio(), jump = me.jump_count,
		land = me.land_count, land_strength = me.land_strength, action_seq = me.action_seq,
		action = me.action_name,
	}


# --- Host: receive, validate, relay ---------------------------------------------------------

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_state(bytes: PackedByteArray) -> void:
	if not Session.is_host or world == null or Session.state != Session.State.ACTIVE:
		return
	var user_id := Session.user_for_peer(multiplayer.get_remote_sender_id())
	var rec: Dictionary = _records.get(user_id, {})
	var player: PlayerCharacter = players.get(user_id)
	if rec.is_empty() or player == null:
		return
	var s := PlayerStateCodec.decode(bytes)
	if s.is_empty() or int(s.tp) != int(rec.tp):
		return  # malformed, or sent before the latest correction
	if rec.has_seq and not PlayerStateCodec.seq_newer(s.seq, rec.seq):
		return
	stats.states_received += 1
	s.order = int(Session.roster.get(user_id, {}).get("order", 0))  # never trust the sender's index
	var problem := _validate(rec, s)
	if problem != "":
		stats.corrections += 1
		AppLog.warn("sync", "Correcting %s: %s." % [_name(user_id), problem])
		teleport_player(user_id, rec.pos, player.rotation.y)
		return
	rec.seq = s.seq
	rec.has_seq = true
	rec.t = s.t
	rec.pos = s.pos
	player.push_net_state(s)
	if world.is_out_of_bounds(s.pos):
		recover_player(user_id, "out of bounds")
		return
	_relay[user_id] = PlayerStateCodec.encode(s)


## Plausibility check of a client state against the previous accepted one. Returns "" if fine.
func _validate(rec: Dictionary, s: Dictionary) -> String:
	var cfg := player_config()
	var pos: Vector3 = s.pos
	if not rec.has_seq:
		# First state after spawning or a teleport must start where the host put the player.
		var start: Vector3 = rec.pos
		return "" if pos.distance_to(start) < 3.0 else "started %.1f m away from the expected position" % pos.distance_to(start)
	var dt := clampf(float((int(s.t) - int(rec.t)) & 0xFFFFFFFF) / 1000.0, 0.001, 2.0)
	var previous: Vector3 = rec.pos
	var horizontal := Vector2(pos.x - previous.x, pos.z - previous.z).length()
	var sprint_claimed := int(s.flags) & PlayerStateCodec.FLAG_SPRINT != 0
	var stamina: Stamina = rec.stamina
	stamina.tick(dt, sprint_claimed and horizontal / dt > cfg.min_step_speed)
	var max_speed := cfg.sprint_speed if stamina.can_sprint() else cfg.walk_speed
	var excess := maxf(0.0, horizontal - max_speed * dt * 1.15 - 0.05)
	var rise := pos.y - previous.y
	excess += maxf(0.0, rise - (cfg.jump_velocity * dt + cfg.step_height + 0.15))
	rec.budget = maxf(0.0, float(rec.budget) - dt * 0.5) + excess
	if excess > 3.0 or rec.budget > 2.0:
		return "moved %.2f m more than allowed (stamina %.0f)" % [excess if excess > 3.0 else float(rec.budget), stamina.value]
	return ""


func _new_record(player: PlayerCharacter) -> Dictionary:
	var stamina := Stamina.new(player.config if player.config else player_config())
	return {tp = 0, seq = 0, has_seq = false, t = 0, pos = player.global_position, budget = 0.0, stamina = stamina}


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
	_relay.erase(user_id)
	if user_id == Session.local_user_id():
		_apply_teleport(rec.tp, pos, yaw, rec.stamina.value, reason)
	else:
		player.reset_net_state(pos, yaw)
		var peer := Session.peer_for_user(user_id)
		if peer > 0:
			_rpc_teleport.rpc_id(peer, rec.tp, pos, yaw, float(rec.stamina.value), reason)


## Host: out-of-bounds (or other technical) recovery. Not a death or health mechanic: the held
## object is released, then the player returns to the assigned spawn (or the nearest free valid
## spawn) with zero velocity, and every peer sees the corrected position.
func recover_player(user_id: String, reason: String) -> void:
	if not Session.is_host or world == null or not players.has(user_id):
		return
	stats.recoveries += 1
	release_objects_of(user_id)
	var spawn := world.recovery_spawn(user_id)
	AppLog.info("sync", "%s returned to a spawn point (%s)." % [_name(user_id), reason])
	teleport_player(user_id, spawn.origin, spawn.basis.get_euler().y, reason)
	player_recovered.emit(user_id, reason)


## Releases every object held by the player (Task 14 fills this in).
func release_objects_of(_user_id: String) -> void:
	pass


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
func _rpc_teleport(tp: int, pos: Vector3, yaw: float, stamina_value: float, reason: String) -> void:
	_apply_teleport(tp, pos, yaw, stamina_value, reason)


func _apply_teleport(tp: int, pos: Vector3, yaw: float, stamina_value: float, reason: String) -> void:
	_local_tp = tp
	var me := local_player()
	if me == null or not pos.is_finite():
		return
	me.teleport(pos, yaw)
	me.stamina.value = clampf(stamina_value, 0.0, me.stamina.max_value)
	if reason != "":
		player_recovered.emit(me.user_id, reason)


func _rebuild_order_map() -> void:
	_order_to_user.clear()
	for entry: Dictionary in Session.roster.values():
		_order_to_user[int(entry.order)] = entry.user_id


func _name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", user_id))
