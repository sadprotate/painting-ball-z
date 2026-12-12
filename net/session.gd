extends Node
## Autoload "Session": player-hosted, host-authoritative session lifecycle built on the
## provider's lobbies and Godot's high-level multiplayer API (SceneMultiplayer over the
## provider's MultiplayerPeer). Provider-independent. See docs/features/sessions.md.
##
## Authority: the host is multiplayer peer 1 and owns roster, ready states, chat relay and match
## transitions. Clients send requests (any_peer RPCs) that the host validates; host->client
## RPCs are "authority" RPCs that clients accept only from peer 1.
## Identity: roster entries are keyed by stable user_id (provider identity). Peer IDs are
## transient transport handles; display names are labels only.
## Recovery (Batch 04, docs/features/recovery.md): late joining, reserved slots for players who
## lost their connection, reconnection and host transfer/migration. `recovery` holds the phase,
## `epoch` the authority generation; the procedures live in the child node "Recovery".

signal state_changed(new_state: State)
signal roster_changed
## Host: resend authoritative client replicas once its world is ready, before the join snapshot.
signal player_sync_requested(peer_id: int)
signal chat_received(entry: Dictionary)
signal code_visibility_changed(revealed: bool)
## The session authority moved to another player (transfer or migration); user_id = new host.
signal host_changed(user_id: String)

enum State { MAIN_MENU, DISCOVERY, CREATING, JOINING, LOBBY, STARTING, LOADING, ACTIVE, LEAVING, FAILED }

const CHAT_HISTORY_LIMIT := 100
const MEMBERSHIP_GRACE_SEC := 5.0
const REJECT_DELIVERY_SEC := 0.5
const SPAWN_COUNT := 8
## Longest version text from another instance shown in messages and logs (B06 Task 30: remote
## strings are cleaned of control characters and truncated before use).
const VERSION_LABEL_MAX := 24
## Why a player was removed (Session._rpc_removed); texts live on the receiving client.
enum Removal { KICKED, VOTED, SESSION_ENDED }
const REMOVAL_TEXT := {
	Removal.KICKED: ["Removed from session", "You were removed from the session by the host."],
	Removal.VOTED: ["Removed from session", "You were removed from the session by a player vote."],
	Removal.SESSION_ENDED: ["Session ended", "The host ended the session."],
}
const DEFAULT_ERROR_TITLE := "Connection problem"

var state: State = State.MAIN_MENU
var is_host := false
## Provider lobby dictionary (code, name, capacity, public, late_join, host_id, ...).
var lobby: Dictionary = {}
## Streamer safety: lobby codes are masked on screen until the player reveals them (LobbyCodeField).
## The choice lasts for the current lobby/session only; every new one starts hidden.
var code_revealed := false
## user_id -> {user_id, peer_id, name, ready, host, loaded, muted, order, spawn}
## muted = host global voice mute (administration.md), replicated with the roster.
var roster: Dictionary = {}
## user_id -> round-trip ms measured by the host (clients receive the host's table).
var pings: Dictionary = {}
## PBZ-030: this client's estimate of the host's clock (host_msec()); reset with every new host.
var host_clock := HostClock.new()
## Packet loss of the heartbeat probes (F3; ProbeLoss, packet_loss()).
var _loss := ProbeLoss.new()
var chat_history: Array[Dictionary] = []
var match_id := 0
## User-facing reason for the last failure (state FAILED) and the dialog title for it.
var last_error := ""
var last_error_title := DEFAULT_ERROR_TITLE
## Host, session-level moderation (administration.md), keyed by stable user_id and cleared when
## the session ends (never permanent): removed players cannot rejoin this session; globally
## muted players stay muted if they leave and rejoin.
var excluded: Dictionary = {}
var admin_muted: Dictionary = {}
## Authority epoch (recovery.md "Authority epoch"): +1 on every host change. Part of the transport
## address and of every snapshot and recovery message, so a stale host is never obeyed.
var epoch := 0
## Recovery phase on top of `state` (late join, reconnection, host transfer and migration).
var recovery := RecoveryState.new()
## Recovery procedures (child node /root/Session/Recovery).
var recovery_node: SessionRecovery
## Client: the host's answer to the last handshake (target "lobby"/"match", match_id, epoch).
var join_reply: Dictionary = {}
## Client: the last session state the host distributed (reservations for F3; migration input).
var session_replica: Dictionary = {}
## Set by App before leaving because the application exits (the host logs "exited the game").
var exiting := false

var _generation := 0
var _retry_action := Callable()
var _join_op: AsyncOp
var _join_reject_reason := ""
var _close_reason := ""
var _close_title := ""
var _pending_joins: Dictionary = {}  # peer_id -> {user_id, name}
var _chat_times: Dictionary = {}  # user_id -> Array[float]
## Host, PBZ-118 (NET-11): per-player budgets of the lobby requests whose acceptance is broadcast
## to every player (ready here, teams and parties in Groups, votes in Admin).
var requests := RequestBudget.new()
const READY_PER_SECOND := 4.0
const READY_BURST := 6.0
var _next_order := 0
var _last_host_contact_msec := 0
var _heartbeat: Timer
var _load_deadline_msec := 0
var _state_entered_msec := 0
var _reserve_until: Dictionary = {}  # host: user_id -> ticks msec when the reserved place is released
var _replica_msec := 0  # client: ticks msec when session_replica arrived (reservation countdowns)
var _leaving_peers: Dictionary = {}  # host: peer_id -> "leave"|"exit" (announced departures)
var _syncing: Dictionary = {}  # host: peer_id -> user_id waiting for its late-join/reconnect snapshot
var _join_retry := false  # client: the host's last refusal said "try again shortly"
var _rejoin_hint := false  # client: joining with a rejoin record (a reserved place is expected)
var _ending := false  # host: End Session in progress (never migrates)
## Game rules that can refuse a match start (PBZ-177): callables returning "" or the refusal shown
## to the host. Game systems append theirs in _ready (MatchSetup: minimum players).
var start_checks: Array[Callable] = []
var _session_dirty := false
var _lobby_sent: Dictionary = {}
var _lobby_retry_msec := 0
var _record_saved_msec := 0


func _ready() -> void:
	var mp := multiplayer as SceneMultiplayer
	mp.server_relay = false
	mp.auth_callback = _on_auth_data
	mp.auth_timeout = float(Product.online("handshake_timeout_sec", 10.0))
	multiplayer.peer_authenticating.connect(_on_peer_authenticating)
	multiplayer.peer_authentication_failed.connect(_on_peer_authentication_failed)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	Online.provider.lobby_lost.connect(_on_lobby_lost)
	recovery_node = SessionRecovery.new()
	recovery_node.name = "Recovery"
	add_child(recovery_node)
	StateSync.registry.register("session", 1, _capture_section, _restore_section,
		{scope = StateRegistry.Scope.SESSION, validate = _validate_section})
	StateSync.snapshot_received.connect(_on_snapshot_received)
	StateSync.snapshot_acked.connect(_on_snapshot_acked)
	StateSync.snapshot_failed.connect(_on_snapshot_failed)
	_heartbeat = Timer.new()
	_heartbeat.wait_time = 1.0
	_heartbeat.timeout.connect(_on_heartbeat)
	add_child(_heartbeat)
	_heartbeat.start()


# --- Queries --------------------------------------------------------------------------------

func local_user_id() -> String:
	return Online.local_user_id()


func is_in_session() -> bool:
	return state in [State.LOBBY, State.STARTING, State.LOADING, State.ACTIVE]


## Match scene from project setting game/match_scene (any map whose root extends MatchWorld;
## architecture.md "Maps"). No built-in fallback: reusable code never depends on the test map. A
## missing or unloadable scene ends the match start with "The match scene could not be loaded."
## Development only (Product.developer_mode()): another match scene than `game/match_scene`, from
## the user argument --match-scene=res://... or set by tests (PBZ-176: the inherited test map for the
## e2e roles and probes that use its doors, props and signs). Every instance of a session must use
## the same scene; release builds ignore it.
static var match_scene_override := _cli_match_scene()


static func _cli_match_scene() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--match-scene="):
			return arg.get_slice("=", 1)
	return ""


static func world_scene() -> String:
	if match_scene_override != "" and Product.developer_mode():
		return match_scene_override
	return str(ProjectSettings.get_setting("game/match_scene", ""))


## Stable identity behind a transport peer ID ("" if unknown). Gameplay RPCs use this to decide
## who sent a request, so a client can never act as another player.
func user_for_peer(peer_id: int) -> String:
	return str(_entry_by_peer(peer_id).get("user_id", ""))


func peer_for_user(user_id: String) -> int:
	return int(roster.get(user_id, {}).get("peer_id", 0))


## True while local gameplay is frozen (late join, reconnection, host change): movement,
## interaction and stamina stop; networking, voice and text continue (recovery.md "Freeze").
func is_frozen() -> bool:
	return recovery.freezes_gameplay()


## True while a connection to the host is up (on the host: while its listening peer runs).
func link_up() -> bool:
	if not _has_peer():
		return false
	return is_host or multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## PBZ-030: the host's clock (its Time.get_ticks_msec()) in milliseconds: exact on the host, the
## HostClock estimate on a client (NAN until the current host's first heartbeat ping arrived).
func host_msec() -> float:
	if is_host:
		return float(Time.get_ticks_msec())
	return host_clock.host_msec(float(Time.get_ticks_msec()))


## A reserved roster entry: the player lost their connection and may still return.
func is_away(user_id: String) -> bool:
	return bool(roster.get(user_id, {}).get("away", false))


func connected_count() -> int:
	var count := 0
	for entry: Dictionary in roster.values():
		if not entry.get("away", false):
			count += 1
	return count


func reserved_count() -> int:
	return roster.size() - connected_count()


## Roster entries of connected players (votes and other "who is here" rules ignore reserved ones).
func connected_roster() -> Dictionary:
	var out := {}
	for user_id: String in roster:
		if not roster[user_id].get("away", false):
			out[user_id] = roster[user_id]
	return out


## Seconds until a reserved place is released (host: exact; clients: from the last session
## state). -1 when the player is not reserved.
func reservation_left(user_id: String) -> float:
	if is_host:
		if not _reserve_until.has(user_id):
			return -1.0
		return maxf(0.0, (int(_reserve_until[user_id]) - Time.get_ticks_msec()) / 1000.0)
	var reserve: Dictionary = session_replica.get("reserve", {})
	if not reserve.has(user_id):
		return -1.0
	return maxf(0.0, (float(reserve[user_id]) - (Time.get_ticks_msec() - _replica_msec)) / 1000.0)  # B06-S09


## Reservation length: online/reservation_sec (default 180 s), or a developer override with
## `-- --reservation-sec=N` for testing (testing_diagnostics.md; only with the developer
## configuration, Product.developer_mode()). Never set from a player menu.
static func reservation_sec() -> float:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--reservation-sec=") and Product.developer_mode():
			return clampf(arg.get_slice("=", 1).to_float(), 5.0, 3600.0)
	return float(Product.online("reservation_sec", 180.0))


static func reconnect_enabled() -> bool:
	return bool(Product.online("reconnect_enabled", true))


## Measured packet loss of the heartbeat probes (0..1), or -1 when not measured yet (F3,
## testing_diagnostics.md "Diagnostics overlay"). Host: round trip to `user_id`'s peer. Client:
## the host's probes that did not reach this PC (`user_id` ignored).
func packet_loss(user_id := "") -> float:
	if not is_in_session():
		return -1.0
	if is_host:
		var peer := peer_for_user(user_id)
		return _loss.peer_loss(peer, Time.get_ticks_msec()) if peer != 0 else -1.0
	return _loss.host_loss()


func local_peer_id() -> int:
	return multiplayer.get_unique_id() if _has_peer() else 0


func lobby_code() -> String:
	return str(lobby.get("code", ""))


func set_code_revealed(revealed: bool) -> void:
	if code_revealed != revealed:
		code_revealed = revealed
		code_visibility_changed.emit(revealed)


func host_entry() -> Dictionary:
	for entry: Dictionary in roster.values():
		if entry.host:
			return entry
	return {}


func roster_list() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for entry: Dictionary in roster.values():
		list.append(entry)
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.order < b.order)
	return list


## Everyone connected is ready (reserved players do not block the start).
func all_ready() -> bool:
	var any := false
	for entry: Dictionary in roster.values():
		if entry.get("away", false):
			continue
		any = true
		if not entry.ready:
			return false
	return any


func can_start() -> bool:
	return is_host and state == State.LOBBY and all_ready() and Groups.start_problem() == "" and game_start_problem() == ""


## The first refusal of the game's start checks (start_checks), "" when none refuses.
func game_start_problem() -> String:
	for check in start_checks:
		if check.is_valid():
			var problem := str(check.call())
			if problem != "":
				return problem
	return ""


## Host: makes a player unready (Groups: a team change needs a new Ready).
func clear_ready(user_id: String) -> void:
	if is_host and roster.has(user_id) and roster[user_id].ready:
		roster[user_id].ready = false
		_broadcast_roster()


func connection_status_text() -> String:
	if not _has_peer():
		return "No peer connection"
	match multiplayer.multiplayer_peer.get_connection_status():
		MultiplayerPeer.CONNECTION_CONNECTED:
			return "Hosting" if is_host else "Connected to host"
		MultiplayerPeer.CONNECTION_CONNECTING:
			return "Connecting"
	return "Disconnected"


func has_retry() -> bool:
	return _retry_action.is_valid()


# --- Discovery ------------------------------------------------------------------------------

func open_browser() -> void:
	if state == State.MAIN_MENU:
		_set_state(State.DISCOVERY)


func close_browser() -> void:
	if state == State.DISCOVERY:
		Online.provider.cancel_pending()
		_set_state(State.MAIN_MENU)


## Returns the provider result ({ok, error, lobbies}); cancelled if the browser closes.
func search_lobbies() -> Dictionary:
	var generation := _generation
	var result := await Online.provider.search_lobbies()
	if generation != _generation or state != State.DISCOVERY:
		return AsyncOp.failure("Search cancelled.", {cancelled = true})
	return result


func cancel_search() -> void:
	Online.provider.cancel_pending()


## Compatibility of a lobby's advertised metadata with this build: "" if compatible.
## Final enforcement happens in the connection handshake, not here.
static func compatibility_problem(info: Dictionary) -> String:
	if info.get("partial", false):
		return ""
	var protocol := int(info.get("protocol", -1))
	if protocol != Product.protocol_version():
		return "Incompatible version: the lobby runs %s (network protocol %d); you run %s (protocol %d)." % [
			TextRules.sanitize_chat(str(info.get("app_version", "?")), VERSION_LABEL_MAX), protocol, Product.version(), Product.protocol_version()]
	return ""


# --- Hosting and joining --------------------------------------------------------------------

## options: name, public, capacity, late_join.
func host_lobby(options: Dictionary) -> void:
	if not (state in [State.MAIN_MENU, State.FAILED]):
		return
	if not _online_or_fail("create a lobby"):
		return
	_retry_action = host_lobby.bind(options.duplicate())
	var generation := _begin(State.CREATING)
	var opts := options.duplicate()
	opts.host_name = Settings.get_player_name()
	opts.late_join = bool(opts.get("late_join", false)) and Product.late_join_allowed()  # PBZ-008
	opts.capacity = clampi(int(opts.get("capacity", Product.max_players())), Balance.active().min_players, Product.max_players())  # PBZ-177: 2–8
	AppLog.info("session", "Creating %s lobby '%s' (capacity %d)." % [
		"public" if opts.get("public", true) else "private", opts.get("name", ""), opts.get("capacity", 0)])
	var created := await Online.provider.create_lobby(opts)
	if generation != _generation:
		if created.ok:
			Online.provider.leave_lobby()
		return
	if not created.ok:
		await leave(created.error)
		return
	lobby = created.lobby
	lobby.late_join = bool(opts.get("late_join", false))
	epoch = 0
	var peer := Online.provider.create_host_peer(epoch)
	if peer == null:
		await leave("The peer-to-peer host could not start.")
		return
	is_host = true
	multiplayer.multiplayer_peer = peer
	roster.clear()
	_next_order = 0
	_add_roster_entry(local_user_id(), 1, Settings.get_player_name(), true)
	RejoinRecord.save(lobby)
	_set_state(State.LOBBY)
	# Never put the code in chat or notices (streamer safety): it is shown only by LobbyCodeField.
	_system_chat("%s lobby created." % ("Public" if lobby.get("public", true) else "Private"), false)
	roster_changed.emit()


func join_lobby(info: Dictionary) -> void:
	if not (state in [State.MAIN_MENU, State.DISCOVERY, State.FAILED]):
		return
	if not _online_or_fail("join a lobby"):
		return
	var code := str(info.get("code", ""))
	_retry_action = join_by_code.bind(code) if code != "" else join_lobby.bind(info)
	await _join(info, "")


## Returns "" when joining started, otherwise a user-facing format error.
func join_by_code(raw_code: String) -> String:
	if not (state in [State.MAIN_MENU, State.DISCOVERY, State.FAILED]):
		return "Already in a session."
	if not Online.is_ready():
		return "Cannot join: %s" % Online.unavailable_reason()
	var length := Product.lobby_code_length()
	var code := LobbyCode.normalize(raw_code)
	var problem := LobbyCode.validate(code, length)
	if problem != "":
		return problem
	_retry_action = join_by_code.bind(code)
	_join({}, code)
	return ""


## Main menu "Rejoin": the session this PC was in when the game closed unexpectedly. The host
## restores the reserved place, or treats the player as a new one when it expired.
func rejoin_last() -> String:
	var record := RejoinRecord.load_valid()
	if record.is_empty():
		return "There is no recent session to rejoin."
	return join_by_code(str(record.code))


func _join(info: Dictionary, code: String) -> void:
	var generation := _begin(State.JOINING)
	var provider := Online.provider
	if code != "":
		AppLog.info("session", "Resolving lobby code %s." % LobbyCode.log_tag(code))
		var found := await provider.find_lobby_by_code(code)
		if generation != _generation:
			return
		if not found.ok:
			await leave(found.error)
			return
		info = found.lobby
	_rejoin_hint = RejoinRecord.matches(str(info.get("code", code)))
	var problem := _precheck(info, true)
	if problem != "":
		await leave(problem)
		return
	var joined := await provider.join_lobby(info)
	if generation != _generation:
		return
	if not joined.ok:
		await leave(joined.error)
		return
	lobby = joined.lobby
	problem = _precheck(lobby, false)
	if problem != "":
		await leave(problem)
		return
	epoch = int(lobby.get("epoch", 0))
	var peer := provider.create_client_peer(str(lobby.get("host_id", "")), epoch)
	if peer == null:
		await leave("The peer-to-peer connection could not start.")
		return
	is_host = false
	_join_reject_reason = ""
	join_reply = {}
	_join_op = AsyncOp.new("Connecting to the host", float(Product.online("p2p_connect_timeout_sec", 20.0)), get_tree())
	multiplayer.multiplayer_peer = peer
	var connected := await _join_op.wait()
	if generation != _generation:
		return
	if not connected.ok:
		var reason: String = _join_reject_reason if _join_reject_reason != "" else str(connected.error)
		if connected.get("timed_out", false) and _join_reject_reason == "":
			reason = "Could not establish a peer-to-peer connection to the host (timed out). The host may have left, " \
					+ "or a firewall blocks the connection. If Windows asked whether %s may use the network, allow it " % Product.game_name() \
					+ "on both computers (it can be hidden behind the game window), then try again."
		await leave(reason)
		return
	AppLog.info("session", "Joined lobby %s as peer %d." % [LobbyCode.log_tag(lobby_code()), multiplayer.get_unique_id()])
	_after_connected()


## Early, friendly checks from advertised lobby metadata (the host enforces them again). A
## player with a rejoin record for this lobby skips the late-join and capacity checks: their
## place may be reserved, which only the host knows.
func _precheck(info: Dictionary, check_capacity: bool) -> String:
	if info.is_empty() or info.get("partial", false):
		return ""
	var problem := compatibility_problem(info)
	if problem != "":
		return problem
	if _rejoin_hint:
		return ""
	if str(info.get("status", "waiting")) != "waiting" and not bool(info.get("late_join", false)):
		return "This match is in progress and does not allow late joining."
	if check_capacity:
		var occupied := maxi(int(info.get("members", 0)), int(info.get("players", 0)) + int(info.get("reserved", 0)))
		if occupied >= int(info.get("capacity", 1)):
			return "The lobby is full." if int(info.get("reserved", 0)) == 0 \
					else "The lobby is full (places are reserved for disconnected players)."
	return ""


## Client: the host admitted us; continue where the session is (its lobby or its running match).
func _after_connected() -> void:
	_last_host_contact_msec = Time.get_ticks_msec()
	_close_reason = ""
	_close_title = ""
	var target := str(join_reply.get("target", "lobby"))
	var host_match := int(join_reply.get("match_id", 0))
	epoch = int(join_reply.get("epoch", epoch))
	StateSync.reset(true)
	RejoinRecord.save(lobby)
	_record_saved_msec = Time.get_ticks_msec()
	if target != "match":
		if state in [State.STARTING, State.LOADING, State.ACTIVE]:
			match_id = 0
			_system_chat("The match ended while you were away.", false)
		_set_state(State.LOBBY)
		if recovery.is_active():
			recovery.complete("back in the lobby")
		return
	var sync_sec := float(Product.online("late_join_sync_timeout_sec", 30.0))
	if state in [State.ACTIVE, State.LOADING] and host_match == match_id and WorldSync.world != null:
		recovery.enter(RecoveryState.Phase.SYNCING, sync_sec, "reconnected")
		_rpc_loaded.rpc_id(1, match_id)
		return
	# Late join, rejoin after an application restart, or the match was restarted while away:
	# load the match world, then ask for the authoritative state (report_loaded).
	var load_sec := sync_sec + float(Product.online("loading_timeout_sec", 45.0))
	if recovery.is_active():
		recovery.enter(RecoveryState.Phase.SYNCING, load_sec, "loading the match")
	else:
		recovery.enter(RecoveryState.Phase.LATE_JOIN, load_sec, "loading the match")
	_begin_loading(host_match)


## Client recovery: one connection attempt to host_id at the given authority epoch, announcing a
## rejoin. Returns {ok, error, retry} (retry false = the host refused for good).
func reconnect_to(host_id: String, target_epoch: int) -> Dictionary:
	_close_peer()
	is_host = false
	var peer := Online.provider.create_client_peer(host_id, target_epoch)
	if peer == null:
		return AsyncOp.failure("The peer-to-peer connection could not start.", {retry = true})
	var previous_epoch := epoch
	epoch = target_epoch
	_join_reject_reason = ""
	_join_retry = false
	join_reply = {}
	var op := AsyncOp.new("Reconnecting to the host", float(Product.online("reconnect_attempt_timeout_sec", 10.0)), get_tree())
	_join_op = op
	multiplayer.multiplayer_peer = peer
	var result := await op.wait()
	if _join_op == op:
		_join_op = null
	if not result.ok:
		_close_peer()
		epoch = previous_epoch
		var refused := _join_reject_reason != "" and not _join_retry
		return AsyncOp.failure(_join_reject_reason if _join_reject_reason != "" else str(result.error), {retry = not refused})
	lobby.host_id = host_id
	AppLog.info("session", "Reconnected to the host as peer %d (epoch %d)." % [multiplayer.get_unique_id(), epoch])
	_after_connected()
	return AsyncOp.success()


## Client recovery: closes the dead connection without leaving the lobby or the session state.
func drop_link() -> void:
	if _join_op:
		_join_op.cancel()
		_join_op = null
	_close_peer()
	_pending_joins.clear()
	_syncing.clear()
	pings.clear()
	host_clock.reset()
	_loss = ProbeLoss.new()  # B06-S05: the next host's probes start a new measurement
	StateSync.reset(true)


## Recovery: this peer takes over the session authority at new_epoch (migration). Everyone else
## becomes "away" until they reconnect; the departed host is removed when it left on purpose.
## Returns the user IDs expected back, or null when the host peer could not start.
func become_host(new_epoch: int, departed: String, departed_leaves: bool, departed_returns := true) -> Variant:
	_close_peer()
	var peer := Online.provider.create_host_peer(new_epoch)
	if peer == null:
		return null
	is_host = true
	epoch = new_epoch
	multiplayer.multiplayer_peer = peer
	StateSync.reset(true)
	_pending_joins.clear()
	_leaving_peers.clear()
	_syncing.clear()
	pings.clear()
	host_clock.reset()
	_loss = ProbeLoss.new()
	lobby.host_id = local_user_id()
	var me := local_user_id()
	var now := Time.get_ticks_msec()
	var expected: Array[String] = []
	for user_id: String in roster.keys():
		var entry: Dictionary = roster[user_id]
		entry.host = user_id == me
		_next_order = maxi(_next_order, int(entry.order) + 1)
		if user_id == me:
			entry.peer_id = 1
			entry.away = false
			entry.loaded = state == State.ACTIVE
			entry.muted = false  # B06-V02: the host can never be muted for everyone, nor unmute itself
			_reserve_until.erase(me)
		elif user_id == departed and departed_leaves:
			roster.erase(user_id)
			_reserve_until.erase(user_id)
		else:
			if not entry.get("away", false) and (user_id != departed or departed_returns):
				expected.append(user_id)
				_reserve_until[user_id] = now + int(reservation_sec() * 1000.0)
			elif not _reserve_until.has(user_id):
				_reserve_until[user_id] = now + int(reservation_sec() * 1000.0)
			entry.peer_id = 0
			entry.away = true
			entry.loaded = false
			entry.ready = false
			entry.returning = true
	if admin_muted.erase(me) and Voice.transport:
		Voice.transport.set_admin_mute(me, false)
	for user_id: String in admin_muted:
		if Voice.transport:
			Voice.transport.set_admin_mute(user_id, true)
	_session_dirty = true
	AppLog.info("session", "This PC is now the host (epoch %d); %d player(s) expected back." % [epoch, expected.size()])
	host_changed.emit(me)
	roster_changed.emit()
	return expected


## Recovery: the old host hands over and stays as a regular player (voluntary transfer).
func step_down() -> void:
	is_host = false
	for entry: Dictionary in roster.values():
		entry.host = false
	_reserve_until.clear()
	_leaving_peers.clear()
	_syncing.clear()


func mark_session_dirty() -> void:
	_session_dirty = true


## Leave dialogs: what leaving means for the others when this PC is the host ("" for a client).
## B06: the old text always said the session ends, although a host hands it over when it can.
func host_leave_note() -> String:
	if not is_host:
		return ""
	if recovery_node.wants_handover():
		return "\nAnother player becomes the host and the session continues."
	return "\nAs the host, this closes the session for everyone."


## Cancels creating/joining/loading, or leaves the session. Always ends in MAIN_MENU, or in
## FAILED when a message is given. Cleans up the peer connection and lobby membership.
## A host leaving on purpose (no message) first hands the session to another connected player
## when one is eligible (recovery.md "Graceful host departure"); End Session never does.
func leave(message: String = "", title: String = DEFAULT_ERROR_TITLE, closing_message: String = "The host closed the session.") -> void:
	if state == State.LEAVING:
		return
	if state == State.MAIN_MENU or state == State.DISCOVERY:
		Online.provider.cancel_pending()
		if message != "":
			_enter_failed(message, title)
		elif state == State.DISCOVERY:
			_set_state(State.MAIN_MENU)
		return
	if recovery_node.handing_over():
		await recovery_node.handover_ended  # B06-R08: leave once the running handover has settled
		if state in [State.LEAVING, State.MAIN_MENU, State.FAILED]:
			return
	if message == "" and is_host and not _ending and recovery_node.wants_handover():
		if await recovery_node.hand_over_and_leave():
			return
		if state == State.LEAVING:
			return
	await finish_leave(message, title, closing_message, false)


## Leaves now (no handover). keep_lobby_open: the host leaves the lobby without closing it, so the
## lobby service keeps it for the new host (only after a completed handover).
func finish_leave(message: String = "", title: String = DEFAULT_ERROR_TITLE, closing_message: String = "The host closed the session.",
		keep_lobby_open: bool = false) -> void:
	if state == State.LEAVING or state == State.MAIN_MENU:
		return
	_generation += 1
	var leave_generation := _generation
	recovery_node.abort()
	var had_clients := is_host and link_up() and multiplayer.get_peers().size() > 0
	var announce := not is_host and link_up() and message == ""
	AppLog.info("session", "Leaving (%s)%s" % [State.keys()[state], (": " + message.trim_suffix(".") if message != "" else "") + "."])
	if recovery.phase != RecoveryState.Phase.NONE:
		recovery.reset()
	_set_state(State.LEAVING)
	if _join_op:
		_join_op.cancel()
	if had_clients and not keep_lobby_open:
		_rpc_session_closed.rpc(closing_message)
		await get_tree().create_timer(0.3, true, false, true).timeout
	elif announce:
		# Intentional leave: the host releases the place at once instead of reserving it.
		_rpc_leaving.rpc_id(1, "exit" if exiting else "leave")
		await get_tree().create_timer(0.15, true, false, true).timeout
	_close_peer()
	Online.provider.cancel_pending()
	await Online.provider.leave_lobby(keep_lobby_open)
	if leave_generation != _generation:
		return  # the watchdog already finished this leave
	if message == "" or _close_reason != "" or Online.provider.lobby_lost_kind in ["closed", "kicked"]:
		RejoinRecord.clear()  # left on purpose, removed or closed: nothing to rejoin
	_reset_session()
	if message != "":
		_enter_failed(message, title)
	else:
		_retry_action = Callable()
		_set_state(State.MAIN_MENU)


func retry() -> void:
	if state == State.FAILED and _retry_action.is_valid():
		var action := _retry_action
		action.call()


func acknowledge_failure() -> void:
	if state == State.FAILED:
		_set_state(State.MAIN_MENU)


func _enter_failed(message: String, title: String = DEFAULT_ERROR_TITLE) -> void:
	last_error = message
	last_error_title = title
	AppLog.warn("session", "Failed: %s" % message)
	_set_state(State.FAILED)


## Refuses to start a network action while online services are unavailable (provider failed,
## library missing, still signing in): shows the reason instead of entering CREATING/JOINING.
func _online_or_fail(action: String) -> bool:
	if Online.is_ready():
		return true
	_retry_action = Callable()
	_enter_failed("Cannot %s: %s" % [action, Online.unavailable_reason()])
	return false


## Last-resort guard against hanging transient states (every provider call already has its own
## timeout; this covers unexpected script errors). See online/* timeouts.
func _check_stuck_state() -> void:
	if not (state in [State.CREATING, State.JOINING, State.LEAVING]):
		return
	var op_timeout := float(Product.online("operation_timeout_sec", 15.0))
	var limit_sec := op_timeout + 10.0 if state == State.LEAVING \
			else 3.0 * op_timeout + float(Product.online("p2p_connect_timeout_sec", 20.0)) + 15.0
	if Time.get_ticks_msec() - _state_entered_msec < int(limit_sec * 1000.0):
		return
	AppLog.error("session", "%s did not finish within %d s; forcing cleanup." % [State.keys()[state], int(limit_sec)])
	if state == State.LEAVING:
		_generation += 1
		_close_peer()
		Online.provider.cancel_pending()
		_reset_session()
		_retry_action = Callable()
		_enter_failed("Leaving took too long; the connection was closed locally.")
	else:
		_retry_action = Callable()
		leave("The operation did not finish within %d seconds and was cancelled." % int(limit_sec))


func _begin(new_state: State) -> int:
	_generation += 1
	last_error = ""
	set_code_revealed(false)
	_set_state(new_state)
	return _generation


func _set_state(new_state: State) -> void:
	if state == new_state:
		return
	state = new_state
	_state_entered_msec = Time.get_ticks_msec()
	AppLog.info("session", "State -> %s" % State.keys()[new_state])
	state_changed.emit(new_state)


func _has_peer() -> bool:
	return multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)


func _close_peer() -> void:
	if _has_peer():
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func _reset_session() -> void:
	is_host = false
	epoch = 0
	match_id = 0
	recovery.reset()
	join_reply = {}
	session_replica = {}
	_reserve_until.clear()
	_leaving_peers.clear()
	_syncing.clear()
	_ending = false
	_rejoin_hint = false
	_session_dirty = false
	_lobby_sent.clear()
	Online.provider.lobby_lost_kind = ""
	StateSync.reset()
	lobby = {}
	roster.clear()
	pings.clear()
	host_clock.reset()
	_loss = ProbeLoss.new()
	chat_history.clear()
	_pending_joins.clear()
	_chat_times.clear()
	requests.clear()
	_join_op = null
	_close_reason = ""
	_close_title = ""
	excluded.clear()
	admin_muted.clear()
	set_code_revealed(false)
	roster_changed.emit()


# --- Connection handshake (SceneMultiplayer authentication) ------------------------------------

## The handshake hello. rejoin: this player expects a reserved place (reconnection or a rejoin
## record); pos/yaw: where the local character stood when the connection was lost (the host
## accepts it within a tolerance, recovery.md "Player positions"); chat: lines already shown.
func _hello() -> Dictionary:
	var hello := {
		game = Product.app_id(), app_version = Product.version(),
		protocol = Product.protocol_version(), balance = Balance.fingerprint(), user_id = local_user_id(), name = Settings.get_player_name(),
		epoch = epoch, rejoin = _rejoin_hint or recovery.is_active(), match_id = match_id, chat = chat_history.size(),
	}
	var me := WorldSync.local_player()
	if me != null and recovery.is_active():
		hello.pos = me.global_position
		hello.yaw = me.rotation.y
	return hello


func _on_peer_authenticating(peer_id: int) -> void:
	if not is_host and peer_id == 1:
		(multiplayer as SceneMultiplayer).send_auth(1, var_to_bytes(_hello()))


func _on_auth_data(peer_id: int, data: PackedByteArray) -> void:
	var message: Variant = bytes_to_var(data)
	if typeof(message) != TYPE_DICTIONARY:
		return
	if is_host:
		_validate_join(peer_id, message)
	elif peer_id == 1:
		if message.get("ok", false):
			join_reply = message
			(multiplayer as SceneMultiplayer).complete_auth(1)
		else:
			_join_reject_reason = str(message.get("reason", "The host refused the connection."))
			_join_retry = bool(message.get("retry", false))
			AppLog.warn("session", "Host rejected the connection: %s" % _join_reject_reason)
			if _join_op:
				_join_op.complete(AsyncOp.failure(_join_reject_reason))


func _validate_join(peer_id: int, hello: Dictionary) -> void:
	var mp := multiplayer as SceneMultiplayer
	var user_id := Online.provider.get_peer_user_id(multiplayer.multiplayer_peer, peer_id)
	var verdict := admission(hello, user_id, _admission_context(peer_id))
	var reason: String = verdict.reason
	if reason == "":
		user_id = user_id if user_id != "" else str(hello.get("user_id", ""))
		_pending_joins[peer_id] = {user_id = user_id, name = "", hello = hello}
		var deadline := Time.get_ticks_msec() + int(MEMBERSHIP_GRACE_SEC * 1000.0)
		while not Online.provider.is_lobby_member(user_id) and Time.get_ticks_msec() < deadline:
			await get_tree().create_timer(0.5).timeout
		if not _pending_joins.has(peer_id):
			return
		if not Online.provider.is_lobby_member(user_id):
			reason = "You are not a member of this lobby."
		else:
			# B06-S03: the session may have changed during the wait (a kick, the match starting, the
			# host leaving); the admission decision is made again on the current state.
			verdict = admission(hello, user_id, _admission_context(peer_id))
			reason = verdict.reason
	if reason != "":
		_pending_joins.erase(peer_id)
		AppLog.info("session", "Rejected peer %d: %s" % [peer_id, reason])
		mp.send_auth(peer_id, var_to_bytes({ok = false, reason = reason, retry = bool(verdict.retry)}))
		await get_tree().create_timer(REJECT_DELIVERY_SEC).timeout
		if peer_id in mp.get_authenticating_peers():
			mp.disconnect_peer(peer_id)
		return
	var name := TextRules.sanitize_player_name(str(hello.get("name", "")))
	_pending_joins[peer_id].name = name if TextRules.is_valid_player_name(name) else "Player"
	var target := "match" if state == State.ACTIVE else "lobby"
	mp.send_auth(peer_id, var_to_bytes({ok = true, target = target, match_id = match_id, epoch = epoch}))
	mp.complete_auth(peer_id)


func _admission_context(peer_id: int) -> Dictionary:
	var pending: Array = []
	for other: int in _pending_joins:
		if other != peer_id:
			pending.append(_pending_joins[other].user_id)
	var state_name := "lobby"
	match state:
		State.STARTING: state_name = "starting"
		State.LOADING: state_name = "loading"
		State.ACTIVE: state_name = "active"
	if _ending or not is_in_session():
		state_name = "closed"  # B06-S08: leaving or ending; nobody is admitted any more
	return {
		excluded = excluded, pending = pending, roster = roster, state = state_name,
		late_join = bool(lobby.get("late_join", false)), capacity = int(lobby.get("capacity", Product.max_players())),
		peer_id = peer_id, restoring = recovery.phase in [RecoveryState.Phase.HOST_TRANSFER, RecoveryState.Phase.HOST_MIGRATION,
			RecoveryState.Phase.RESTORING],
	}


## Host admission rules (recovery.md "Admission"); pure, so every rule is unit-tested.
## ctx: excluded (user_id -> true), pending (user IDs mid-handshake), roster, state ("lobby",
## "starting", "loading", "active", "closed"), late_join, capacity, peer_id, restoring (a host change is
## in progress). Returns {reason ("" = admitted), retry (try again shortly), rejoin (the player
## takes back their reserved place, or replaces a connection the host still thinks is alive)}.
## Reserved places count toward capacity; returning players never need late joining.
static func admission(hello: Dictionary, transport_user_id: String, ctx: Dictionary) -> Dictionary:
	if str(hello.get("game", "")) != Product.app_id():
		return _refusal("This lobby belongs to a different game.")
	if int(hello.get("protocol", -1)) != Product.protocol_version():
		return _refusal("Incompatible version: the host runs %s (network protocol %d); you run %s (protocol %d). Use the same game version." % [
			Product.version(), Product.protocol_version(), TextRules.sanitize_chat(str(hello.get("app_version", "?")), VERSION_LABEL_MAX), int(hello.get("protocol", -1))])
	if str(hello.get("balance", "")) != Balance.fingerprint():  # PBZ-011: same gameplay configuration
		return _refusal("Incompatible game data: the host runs %s with different gameplay values. Use the same game build." % Product.version())
	var claimed := str(hello.get("user_id", ""))
	if claimed == "" or (transport_user_id != "" and transport_user_id != claimed):
		return _refusal("Your identity could not be verified.")
	if (ctx.get("excluded", {}) as Dictionary).has(claimed):
		return _refusal("You were removed from this session and cannot rejoin it.")
	if int(ctx.get("peer_id", 0)) == 1:
		return _refusal("Invalid peer.")
	if claimed in (ctx.get("pending", []) as Array):
		return _refusal("This player identity is already joining.", true)
	var state_name := str(ctx.get("state", "lobby"))
	if state_name == "closed":
		return _refusal("The session is closing.")
	if state_name in ["starting", "loading"]:
		return _refusal("The match is starting. Try again in a moment.", true)
	var roster_now: Dictionary = ctx.get("roster", {})
	if roster_now.has(claimed):
		if bool(roster_now[claimed].get("away", false)) or bool(hello.get("rejoin", false)):
			return {reason = "", retry = false, rejoin = true}
		return _refusal("This player identity is already in the session (another instance using the same profile?).")
	if bool(ctx.get("restoring", false)):
		return _refusal("The session is changing hosts. Try again in a moment.", true)
	if state_name == "active" and not bool(ctx.get("late_join", false)):
		return _refusal("This match is in progress and does not allow late joining.")
	var reserved := 0
	for entry: Dictionary in roster_now.values():
		if entry.get("away", false):
			reserved += 1
	if roster_now.size() + (ctx.get("pending", []) as Array).size() >= int(ctx.get("capacity", Product.max_players())):
		return _refusal("The lobby is full." if reserved == 0 else "The lobby is full (places are reserved for disconnected players).")
	return {reason = "", retry = false, rejoin = false}


static func _refusal(reason: String, retry: bool = false) -> Dictionary:
	return {reason = reason, retry = retry, rejoin = false}


func _on_peer_authentication_failed(peer_id: int) -> void:
	_pending_joins.erase(peer_id)
	if not is_host and peer_id == 1 and _join_op:
		_join_op.complete(AsyncOp.failure(_join_reject_reason if _join_reject_reason != "" else "The connection handshake with the host failed or timed out."))


func _on_connected_to_server() -> void:
	if _join_op:
		_join_op.complete(AsyncOp.success())


func _on_connection_failed() -> void:
	if _join_op:
		_join_op.complete(AsyncOp.failure(_join_reject_reason if _join_reject_reason != "" else "Could not connect to the host."))


func _on_server_disconnected() -> void:
	if is_host or not is_in_session():
		return
	if _recoverable():
		recovery_node.host_link_lost("the connection to the host closed")
	else:
		_connection_lost(_close_reason if _close_reason != "" else "Connection to the host was lost.")


func _on_lobby_lost(reason: String) -> void:
	if not (is_in_session() or state == State.JOINING):
		return
	if Online.provider.lobby_lost_kind == "disconnected" and _recoverable():
		recovery_node.lobby_link_lost(reason)
	else:
		_connection_lost(_close_reason if _close_reason != "" else reason)


## A lost connection is recovered (instead of leaving) in the lobby and in a running match,
## unless the host already said why the session ended for us.
func _recoverable() -> bool:
	return reconnect_enabled() and _close_reason == "" and (state in [State.LOBBY, State.ACTIVE] or recovery.is_active()) \
			and not recovery.phase in [RecoveryState.Phase.LATE_JOIN, RecoveryState.Phase.FAILED, RecoveryState.Phase.TERMINATED]


func _connection_lost(reason: String) -> void:
	AppLog.warn("session", "Connection lost: %s" % reason)
	_retry_action = Callable()
	leave(reason, _close_title if _close_title != "" else DEFAULT_ERROR_TITLE)


# --- Roster ---------------------------------------------------------------------------------

func _on_peer_connected(peer_id: int) -> void:
	if not is_host:
		return
	var pending: Dictionary = _pending_joins.get(peer_id, {})
	_pending_joins.erase(peer_id)
	if pending.is_empty():
		(multiplayer as SceneMultiplayer).disconnect_peer(peer_id)
		return
	var user_id: String = pending.user_id
	var hello: Dictionary = pending.get("hello", {})
	if excluded.has(user_id) or not is_in_session():
		(multiplayer as SceneMultiplayer).disconnect_peer(peer_id)  # B06-S04: removed meanwhile
		return
	var text: String
	if roster.has(user_id):
		text = _readmit(roster[user_id], peer_id, hello)
	else:
		_add_roster_entry(user_id, peer_id, pending.name, false)
		if state == State.ACTIVE:
			roster[user_id].spawn = WorldSync.late_join_spawn(user_id)
		AppLog.info("session", "Player joined: %s (%s, peer %d)%s." % [pending.name, user_id, peer_id,
			" during the match" if state == State.ACTIVE else ""])
		text = "%s joined%s." % [pending.name, " the match" if state == State.ACTIVE else ""]
	_broadcast_roster()
	if state in [State.STARTING, State.LOADING] and not roster[user_id].get("loaded", false):
		# B06-S03: admitted to the lobby just as the match started (the start broadcast went out
		# before this connection completed): load the match too instead of stalling everyone.
		_rpc_load_match.rpc_id(peer_id, match_id)
	if int(hello.get("chat", 0)) == 0:
		_send_chat_history(peer_id)
	_system_chat(text)
	recovery_node.on_player_connected(user_id)


## Host: a player takes back their reserved place (or replaces a connection the host still
## thought alive). Identity was checked by the handshake; the roster entry, character, global
## mute and order are kept. Returns the chat line.
func _readmit(entry: Dictionary, peer_id: int, hello: Dictionary) -> String:
	var user_id: String = entry.user_id
	var old_peer := int(entry.peer_id)
	if old_peer > 1 and old_peer != peer_id and _has_peer() and old_peer in multiplayer.get_peers():
		AppLog.info("session", "%s connected again; closing the previous connection (peer %d)." % [entry.name, old_peer])
		entry.peer_id = 0  # the old connection's disconnect is then ignored
		(multiplayer as SceneMultiplayer).disconnect_peer(old_peer)
	entry.peer_id = peer_id
	entry.away = false
	entry.ready = false
	entry.loaded = false
	entry.returning = true
	_reserve_until.erase(user_id)
	if admin_muted.has(user_id) and Voice.transport:
		Voice.transport.set_admin_mute(user_id, true)
	WorldSync.prepare_return(user_id, hello.get("pos"), hello.get("yaw"))
	AppLog.info("session", "%s reconnected (peer %d)." % [entry.name, peer_id])
	return "%s reconnected." % entry.name


func _on_peer_disconnected(peer_id: int) -> void:
	_pending_joins.erase(peer_id)
	_loss.forget(peer_id)
	_syncing.erase(peer_id)
	if not is_host or recovery_node.handing_over():
		return  # a handover moves everyone to the new host; their places are its business now
	var intent := str(_leaving_peers.get(peer_id, ""))
	_leaving_peers.erase(peer_id)
	var entry := _entry_by_peer(peer_id)
	if entry.is_empty() or peer_id <= 1:
		return  # removed (kick, vote, end), replaced by a newer connection, or never admitted
	if intent != "" or not reconnect_enabled() or not is_in_session():
		_release_entry(entry, "%s %s." % [entry.name, "exited the game" if intent == "exit" else "left"])
	else:
		_reserve(entry)


## Host, after a cancelled handover: handles the connections that closed while it ran
## (disconnects are not handled during a handover; B06-R01).
func recheck_peers() -> void:
	if not is_host:
		return
	var live := multiplayer.get_peers()
	for entry: Dictionary in roster.values():
		var peer := int(entry.get("peer_id", 0))
		if peer > 1 and not (peer in live):
			_on_peer_disconnected(peer)


## Host: an unexpected disconnect (network loss, crash or timeout; the host cannot tell them
## apart). The place is kept for reservation_sec(): the character stays where it was, held
## objects drop, voice from that player stops; returning within the time restores everything.
func _reserve(entry: Dictionary) -> void:
	var user_id: String = entry.user_id
	entry.away = true
	entry.peer_id = 0
	entry.ready = false
	entry.loaded = false
	pings.erase(user_id)
	_reserve_until[user_id] = Time.get_ticks_msec() + int(reservation_sec() * 1000.0)
	WorldSync.release_objects_of(user_id)
	AppLog.info("session", "%s lost connection; place reserved for %d s." % [entry.name, int(reservation_sec())])
	_broadcast_roster()
	_system_chat("%s lost connection. Their place is kept for %s." % [entry.name, duration_text(reservation_sec())])
	if state in [State.STARTING, State.LOADING]:
		_check_all_loaded()


## Host: removes an entry for good (intentional leave, expired reservation).
func _release_entry(entry: Dictionary, text: String) -> void:
	var user_id: String = entry.user_id
	roster.erase(user_id)
	pings.erase(user_id)
	_reserve_until.erase(user_id)
	_chat_times.erase(user_id)
	WorldSync.release_objects_of(user_id)
	recovery_node.on_player_released(user_id)
	AppLog.info("session", "Player removed from the roster: %s (%s)." % [entry.name, text])
	_broadcast_roster()
	_system_chat(text)
	if state in [State.STARTING, State.LOADING]:
		_check_all_loaded()


func _expire_reservations() -> void:
	var now := Time.get_ticks_msec()
	for user_id: String in _reserve_until.keys():
		var entry: Dictionary = roster.get(user_id, {})
		if entry.is_empty() or not entry.get("away", false):
			_reserve_until.erase(user_id)
		elif now >= int(_reserve_until[user_id]):
			_release_entry(entry, "%s did not return; their place was released." % entry.name)


static func duration_text(sec: float) -> String:
	if sec >= 120.0 and is_equal_approx(fmod(sec, 60.0), 0.0):
		return "%d minutes" % int(sec / 60.0)
	return "%d seconds" % int(sec)


func _add_roster_entry(user_id: String, peer_id: int, name: String, host: bool) -> void:
	# B06-V08: voice metadata and state routing carry order & 0xFF; never reuse a byte in use.
	var taken := {}
	for other: String in roster:
		if other != user_id:
			taken[int(roster[other].get("order", 0)) & 0xFF] = true
	for i in 256:
		if not taken.has(_next_order & 0xFF):
			break
		_next_order += 1
	roster[user_id] = {
		user_id = user_id, peer_id = peer_id, name = name, ready = false, host = host,
		loaded = false, muted = admin_muted.has(user_id), order = _next_order, spawn = -1, away = false,
	}
	_next_order += 1
	if admin_muted.has(user_id) and Voice.transport:
		Voice.transport.set_admin_mute(user_id, true)


func _entry_by_peer(peer_id: int) -> Dictionary:
	if peer_id <= 0:
		return {}  # reserved entries have peer_id 0: never a sender (B06 hardening)
	for entry: Dictionary in roster.values():
		if entry.peer_id == peer_id:
			return entry
	return {}


func _sender_entry() -> Dictionary:
	return _entry_by_peer(multiplayer.get_remote_sender_id())


func _broadcast_roster() -> void:
	if link_up():
		_rpc_clients(_rpc_roster, encode_roster(roster_list()))
	_session_dirty = true
	roster_changed.emit()


## Compact wire format: one array per player [user_id, peer_id, name, flags, order, spawn]
## (flags: ready 1, host 2, loaded 4, muted 8, away 16 = reserved place).
## EOS P2P packets are limited to 1170 bytes and EOSG does not fragment; an eight-player roster
## as dictionaries is about 1.9 KB, this format about 0.85 KB (docs/features/sessions.md).
static func encode_roster(entries: Array[Dictionary]) -> Array:
	var out := []
	for e in entries:
		var flags := (1 if e.ready else 0) | (2 if e.host else 0) | (4 if e.loaded else 0) | (8 if e.get("muted", false) else 0) \
				| (16 if e.get("away", false) else 0)
		out.append([e.user_id, e.peer_id, e.name, flags, e.order, e.spawn])
	return out


static func decode_roster_entry(item: Variant) -> Dictionary:
	if typeof(item) != TYPE_ARRAY or item.size() < 6 or str(item[0]) == "":
		return {}
	var flags := int(item[3])
	return {
		user_id = str(item[0]), peer_id = int(item[1]), name = TextRules.sanitize_player_name(str(item[2])),
		ready = flags & 1 != 0, host = flags & 2 != 0, loaded = flags & 4 != 0, muted = flags & 8 != 0,
		away = flags & 16 != 0, order = int(item[4]), spawn = int(item[5]),
	}


@rpc("authority", "call_remote", "reliable")
func _rpc_roster(entries: Array) -> void:
	roster.clear()
	for item: Variant in entries:
		var entry := decode_roster_entry(item)
		if not entry.is_empty():
			roster[entry.user_id] = entry
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_session_closed(reason: String) -> void:
	_close_reason = str(reason)


## Client -> host: this player leaves on purpose (Leave button or exiting the game). The host
## releases the place at once instead of reserving it (recovery.md "Disconnect classification").
@rpc("any_peer", "call_remote", "reliable")
func _rpc_leaving(kind: Variant) -> void:
	if is_host:
		_leaving_peers[multiplayer.get_remote_sender_id()] = "exit" if str(kind) == "exit" else "leave"


## Host -> one client: you are being removed (kick, vote, end of session). The client leaves at
## once with the matching message; the host disconnects it shortly after anyway.
@rpc("authority", "call_remote", "reliable")
func _rpc_removed(kind: int) -> void:
	var text: Array = REMOVAL_TEXT.get(kind, REMOVAL_TEXT[Removal.KICKED])
	_close_title = str(text[0])
	_close_reason = str(text[1])
	RejoinRecord.clear()
	if is_in_session():
		_connection_lost.call_deferred(_close_reason)


# --- Ready and match start ------------------------------------------------------------------

func set_ready(value: bool) -> void:
	if state != State.LOBBY:
		return
	if is_host:
		_host_set_ready(local_user_id(), value)
	else:
		_rpc_set_ready.rpc_id(1, value)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_ready(value: Variant) -> void:
	if is_host and state == State.LOBBY and typeof(value) == TYPE_BOOL:  # PBZ-118: types, then a rate
		var entry := _sender_entry()
		if not entry.is_empty() and requests.allow(entry.user_id, "ready", READY_PER_SECOND, READY_BURST):
			_host_set_ready(entry.user_id, value)


func _host_set_ready(user_id: String, value: bool) -> void:
	if value and Groups.ready_problem(user_id) != "":
		notice(user_id, Groups.ready_problem(user_id))  # v1.1.0: a team is needed first (groups.md)
		return
	if roster.has(user_id) and roster[user_id].ready != value:
		roster[user_id].ready = value
		_broadcast_roster()


## Host only. Returns "" when the match start began, otherwise the reason it cannot start.
## Clients have no start RPC; the request is refused here and by RPC authority checks.
func start_match() -> String:
	if not is_host:
		return "Only the host can start the match."
	if state != State.LOBBY:
		return "The match cannot start right now."
	if not all_ready():
		return "Everyone, including the host, must be ready."
	var groups_problem := Groups.start_problem()
	if groups_problem != "":
		return groups_problem
	var game_problem := game_start_problem()
	if game_problem != "":
		return game_problem
	Groups.prepare_start()  # automatic team balancing, when enabled (groups.md)
	_launch_match()
	return ""


## Host: sends everyone (back) to loading with fresh spawn assignments. Used by start and restart.
func _launch_match() -> void:
	match_id = randi_range(1, 1 << 30)
	var spawns := {}
	var index := 0
	for entry in roster_list():
		roster[entry.user_id].spawn = index % SPAWN_COUNT
		roster[entry.user_id].loaded = false
		spawns[entry.user_id] = index % SPAWN_COUNT
		index += 1
	AppLog.info("session", "Starting match %d with %d players." % [match_id, roster.size()])
	_syncing.clear()  # B06-S02: late-join/reconnect transfers of the previous match are void
	_set_state(State.STARTING)
	Online.provider.update_lobby({status = "starting"})
	_broadcast_roster()
	_rpc_load_match.rpc(match_id)
	_begin_loading(match_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_load_match(id: int) -> void:
	if state == State.LOBBY or state == State.ACTIVE:  # ACTIVE: host restart
		_begin_loading(id)
	elif state == State.LOADING and id != match_id:
		# B06-S02: the host restarted the match while this client was still joining it (late join
		# or reconnection): load the new match from scratch instead of reporting the old one.
		AppLog.info("session", "The host restarted the match while this PC was joining; loading the new match.")
		if recovery.phase in [RecoveryState.Phase.LATE_JOIN, RecoveryState.Phase.SYNCING]:
			recovery.set_deadline(float(Product.online("loading_timeout_sec", 45.0)) + float(Product.online("late_join_sync_timeout_sec", 30.0)))
		_set_state(State.STARTING)  # the world loader drops a loaded world and loads a fresh one
		_begin_loading(id)


# --- Host match controls (administration.md) -------------------------------------------------

## Host: full match restart with the same participants. Every peer drops its match world and
## loads a fresh one (all objects, doors, lights, devices, recorder back to their initial state;
## players at newly assigned spawns with full stamina). Roster, identities, preferences, global
## mutes and exclusions are kept; the voice channel stays connected.
func restart_match() -> String:
	if not is_host:
		return "Only the host can restart the match."
	if state != State.ACTIVE:
		return "The match is not running."
	AppLog.info("session", "Host restarts the match.")
	_system_chat("The host restarted the match.")
	_launch_match()
	return ""


## Host: ends the running match and brings everyone back to this lobby (same lobby, code and
## participants; ready flags reset). Voice returns to the global lobby channel.
func return_to_lobby() -> String:
	if not is_host:
		return "Only the host can return everyone to the lobby."
	if not (state in [State.STARTING, State.LOADING, State.ACTIVE]):
		return "There is no match to leave."
	AppLog.info("session", "Host returns everyone to the lobby.")
	for entry: Dictionary in roster.values():
		entry.ready = false
		entry.loaded = false
		entry.spawn = -1
	match_id = 0
	_syncing.clear()
	_rpc_return_to_lobby.rpc()
	set_code_revealed(false)
	_set_state(State.LOBBY)
	Online.provider.update_lobby({status = "waiting"})
	_broadcast_roster()
	_system_chat("The host returned everyone to the lobby.")
	return ""


@rpc("authority", "call_remote", "reliable")
func _rpc_return_to_lobby() -> void:
	if state in [State.STARTING, State.LOADING, State.ACTIVE]:
		match_id = 0
		set_code_revealed(false)
		_set_state(State.LOBBY)
		if recovery.phase in [RecoveryState.Phase.LATE_JOIN, RecoveryState.Phase.SYNCING]:
			recovery.complete("back in the lobby")  # B06-S01: not a failed join


## Host: closes the session for everyone (clients see "The host ended the session.").
func end_session() -> String:
	if not is_host:
		return "Only the host can end the session."
	if not is_in_session():
		return "There is no session to end."
	AppLog.info("session", "Host ends the session.")
	_ending = true  # End Session never migrates the session to another host
	for entry: Dictionary in roster.values():
		if not entry.host and int(entry.peer_id) > 1 and link_up():
			_rpc_removed.rpc_id(entry.peer_id, Removal.SESSION_ENDED)
	leave("", DEFAULT_ERROR_TITLE, REMOVAL_TEXT[Removal.SESSION_ENDED][1])
	return ""


## Host: removes a non-host player at once (host kick or a passed vote). The player is excluded
## from this session by stable identity (cannot rejoin by code or browser until the session
## ends), told why, removed from the roster (character, held objects, voice speaker and device
## holds follow) and disconnected; the provider also kicks the lobby membership (EOS: rejoining
## then requires an invite, which MFT never sends).
func remove_player(user_id: String, by_vote: bool = false) -> String:
	if not is_host:
		return "Only the host can remove players."
	var entry: Dictionary = roster.get(user_id, {})
	if entry.is_empty():
		return "That player is no longer in the session."
	if entry.host or user_id == local_user_id():
		return "The host cannot be removed."
	excluded[user_id] = true
	var peer_id := int(entry.peer_id)
	if peer_id > 1 and link_up():
		_rpc_removed.rpc_id(peer_id, Removal.VOTED if by_vote else Removal.KICKED)
	roster.erase(user_id)
	pings.erase(user_id)
	_chat_times.erase(user_id)
	_reserve_until.erase(user_id)
	_syncing.erase(peer_id)
	WorldSync.release_objects_of(user_id)
	recovery_node.on_player_released(user_id)  # B06-R09: a new host stops waiting for them
	AppLog.info("admin", "%s removed %s (peer %d)." % ["Vote" if by_vote else "Host", user_id, peer_id])
	_broadcast_roster()
	_system_chat("%s was removed %s." % [entry.name, "by a player vote" if by_vote else "by the host"])
	if state in [State.STARTING, State.LOADING]:
		_check_all_loaded()
	Online.provider.kick_member(user_id)
	get_tree().create_timer(REJECT_DELIVERY_SEC).timeout.connect(func() -> void:
		if peer_id > 1 and _has_peer() and peer_id in multiplayer.get_peers():
			(multiplayer as SceneMultiplayer).disconnect_peer(peer_id))
	return ""


## Host: global voice mute of another player (all channels: lobby, proximity, devices). Kept in
## the roster (every legitimate client drops that player's audio and the host rejects their
## voice metadata) and, where supported, at the transport (EOS lobby hard mute). Does not touch
## the player's own saved microphone settings.
func set_admin_muted(user_id: String, muted: bool) -> String:
	if not is_host:
		return "Only the host can mute players for everyone."
	var entry: Dictionary = roster.get(user_id, {})
	if entry.is_empty():
		return "That player is no longer in the session."
	if entry.host or user_id == local_user_id():
		return "The host cannot be muted for everyone."
	if bool(entry.get("muted", false)) == muted:
		return ""
	entry.muted = muted
	if muted:
		admin_muted[user_id] = true
	else:
		admin_muted.erase(user_id)
	if Voice.transport:
		Voice.transport.set_admin_mute(user_id, muted)
	AppLog.info("admin", "Host %s %s." % ["muted" if muted else "unmuted", user_id])
	_broadcast_roster()
	_notice(user_id, "The host muted your voice for everyone." if muted else "The host unmuted your voice.")
	_system_chat("%s was %s by the host." % [entry.name, "muted" if muted else "unmuted"])
	return ""


## Host: a system line for everyone (administration messages; never contains the lobby code).
func system_message(text: String) -> void:
	if is_host and is_in_session():
		_system_chat(text)


## A notice only this player sees (recovery status lines).
func local_notice(text: String) -> void:
	_receive_chat({kind = "notice", text = text})


## Host: a private notice to one player.
func notice(user_id: String, text: String) -> void:
	if is_host and is_in_session():
		_notice(user_id, text)


## Host: a private information line to one player (shown like a system line, not as an error;
## party invitations and replies, groups.md).
func info(user_id: String, text: String) -> void:
	if not is_host or not is_in_session():
		return
	_send_entry(user_id, {kind = "system", user_id = "", name = "", text = text, channel = "direct"})


func _begin_loading(id: int) -> void:
	match_id = id
	_load_deadline_msec = Time.get_ticks_msec() + int(float(Product.online("loading_timeout_sec", 45.0)) * 1000.0)
	_set_state(State.LOADING)


## Called by the world loader once the match scene is instantiated.
func report_loaded() -> void:
	if state != State.LOADING:
		return
	if is_host:
		_host_mark_loaded(local_user_id())
	elif link_up():
		_rpc_loaded.rpc_id(1, match_id)
		if recovery.phase == RecoveryState.Phase.LATE_JOIN:
			recovery.enter(RecoveryState.Phase.SYNCING, float(Product.online("late_join_sync_timeout_sec", 30.0)), "waiting for the game state")


## Client -> host: my match world is loaded. During a running match (late join, reconnection)
## the host answers with the authoritative state; the player becomes active once it is applied.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_loaded(id: Variant) -> void:
	if not is_host or typeof(id) != TYPE_INT or int(id) != match_id:
		return
	var entry := _sender_entry()
	if entry.is_empty():
		return
	if state == State.LOADING:
		_host_mark_loaded(entry.user_id)
	elif state == State.ACTIVE and not entry.loaded:
		_send_join_state(entry)


## Host: the complete state for one late joiner or returning player (recovery.md "Late join").
func _send_join_state(entry: Dictionary) -> void:
	var peer := int(entry.peer_id)
	if _syncing.has(peer) or WorldSync.world == null:
		return
	# A reconnect is a new initialization even when the transport reuses a peer ID.
	# Progression snapshot copies are intentionally ignored by clients (they can lag
	# reliable purchases). Put current replicas on that ordered channel first.
	player_sync_requested.emit(peer)
	var reason := "reconnect" if entry.get("returning", false) else "late_join"
	var id := StateSync.send_to([peer], StateSync.capture(reason))
	if id == 0:
		_refuse_peer(peer, "The game state could not be sent. Try joining again.")
		return
	_syncing[peer] = str(entry.user_id)


func _on_snapshot_acked(peer: int, _id: int, ok: bool, _error: String, reason: String) -> void:
	if not is_host or not ok or not reason in ["late_join", "reconnect"] or not _syncing.has(peer):
		return  # failures arrive through snapshot_failed after StateSync's own resends
	var user_id: String = _syncing[peer]
	_syncing.erase(peer)
	var entry: Dictionary = roster.get(user_id, {})
	if entry.is_empty() or int(entry.peer_id) != peer or state != State.ACTIVE:
		return
	entry.loaded = true
	entry.erase("returning")
	AppLog.info("session", "%s is synchronized (match %d)." % [entry.name, match_id])
	_broadcast_roster()
	_rpc_match_active.rpc_id(peer, match_id)
	recovery_node.on_player_synced(user_id)


func _on_snapshot_failed(peer: int, _id: int, error: String, reason: String) -> void:
	if is_host and reason in ["late_join", "reconnect"] and _syncing.has(peer):
		_syncing.erase(peer)
		AppLog.warn("session", "Synchronizing peer %d failed: %s." % [peer, error])
		_refuse_peer(peer, "The game state could not be synchronized. Try joining again.")


func _refuse_peer(peer: int, reason: String) -> void:
	if peer > 1 and link_up() and peer in multiplayer.get_peers():
		_rpc_session_closed.rpc_id(peer, reason)
		get_tree().create_timer(REJECT_DELIVERY_SEC).timeout.connect(func() -> void:
			if _has_peer() and peer in multiplayer.get_peers():
				(multiplayer as SceneMultiplayer).disconnect_peer(peer))


func _host_mark_loaded(user_id: String) -> void:
	if roster.has(user_id):
		roster[user_id].loaded = true
		_broadcast_roster()
		_check_all_loaded()


func _check_all_loaded() -> void:
	if not is_host or state != State.LOADING:
		return
	for entry: Dictionary in roster.values():
		if not entry.loaded and not entry.get("away", false):
			return
	AppLog.info("session", "All players loaded; match %d active." % match_id)
	_rpc_match_active.rpc(match_id)
	_set_state(State.ACTIVE)
	Online.provider.update_lobby({status = "in_match"})


@rpc("authority", "call_remote", "reliable")
func _rpc_match_active(id: int) -> void:
	if id != match_id:
		return
	if state == State.LOADING:
		_set_state(State.ACTIVE)
	if recovery.phase == RecoveryState.Phase.SYNCING:
		recovery.complete("synchronized")


func _check_loading_deadline() -> void:
	if state != State.LOADING or Time.get_ticks_msec() < _load_deadline_msec:
		return
	if not is_host:
		if Time.get_ticks_msec() > _load_deadline_msec + 10000:
			_connection_lost("The match did not start in time.")
		return
	if not roster.get(local_user_id(), {}).get("loaded", false):
		return
	for entry: Dictionary in roster.values():
		if not entry.loaded and not entry.get("away", false) and int(entry.peer_id) > 1:
			AppLog.warn("session", "%s did not finish loading in time; disconnecting." % entry.name)
			_leaving_peers[int(entry.peer_id)] = "leave"
			_rpc_session_closed.rpc_id(entry.peer_id, "You did not finish loading in time.")
			(multiplayer as SceneMultiplayer).disconnect_peer(entry.peer_id)
	_check_all_loaded()


# --- Chat -----------------------------------------------------------------------------------

## Text chat channels (communication.md "Text chat"): global, team and party (v1.1.0; Groups
## decides who may write to and who receives team/party messages). "direct" marks private
## information lines (Session.info); it is never a channel players write to.
const CHAT_CHANNELS: Array[String] = ["global", "team", "party"]


func send_chat(text: String, channel: String = "global") -> void:
	if not is_in_session() or not Product.text_chat_enabled():
		return
	if is_host:
		_host_chat(local_user_id(), text, channel)
	elif link_up() and not recovery.phase in [RecoveryState.Phase.INTERRUPTED, RecoveryState.Phase.RECONNECTING]:
		_rpc_chat_request.rpc_id(1, text, channel)
	else:
		_receive_chat({kind = "notice", text = "Not connected to the host; the message was not sent."})


@rpc("any_peer", "call_remote", "reliable")
func _rpc_chat_request(text: Variant, channel: Variant) -> void:
	if is_host:
		var entry := _sender_entry()
		if not entry.is_empty() and text is String and channel is String:
			_host_chat(entry.user_id, text, channel)


## Host: validates and delivers one message. Team and party messages go only to the current
## connected members (Groups.chat_recipients); a refused channel answers with a notice.
func _host_chat(user_id: String, raw: String, channel: String = "global") -> void:
	if not Product.text_chat_enabled():
		return
	var max_length := Product.chat_max_length()
	var text := TextRules.sanitize_chat(raw.left(max_length * 4), max_length)
	if text == "" or not roster.has(user_id) or not CHAT_CHANNELS.has(channel):
		return
	if not _chat_allowed(user_id):  # before the channel check: refused channels count too
		_notice(user_id, "You are sending messages too quickly. Wait a moment.")
		return
	var problem := Groups.chat_problem(user_id, channel)
	if problem != "":
		_notice(user_id, problem)
		return
	var entry := {kind = "player", user_id = user_id, name = roster[user_id].name, text = text, channel = channel}
	if channel == "global":
		_broadcast_chat(entry)
		return
	for recipient in Groups.chat_recipients(user_id, channel):
		_send_entry(recipient, entry)


func _chat_allowed(user_id: String) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	var window := float(Product.online("chat_burst_window_sec", 5.0))
	var times: Array = _chat_times.get(user_id, [])
	times = times.filter(func(t: float) -> bool: return now - t < window)
	if times.size() >= int(Product.online("chat_burst_count", 5)):
		_chat_times[user_id] = times
		return false
	times.append(now)
	_chat_times[user_id] = times
	return true


## Host: a system line in everyone's chat (PBZ-073: team switches in a match). Clients: nothing.
func system_announce(text: String) -> void:
	if is_host and is_in_session():
		_system_chat(text)


func _system_chat(text: String, broadcast: bool = true) -> void:
	var entry := {kind = "system", user_id = "", name = "", text = text}
	if broadcast and is_host:
		_broadcast_chat(entry)
	else:
		_receive_chat(entry)


func _notice(user_id: String, text: String) -> void:
	_send_entry(user_id, {kind = "notice", user_id = "", name = "", text = text})


## Host: one chat entry to one player (locally for the host itself).
func _send_entry(user_id: String, entry: Dictionary) -> void:
	if user_id == local_user_id():
		_receive_chat(entry)
	elif roster.has(user_id) and int(roster[user_id].peer_id) > 1 and link_up():
		_rpc_chat.rpc_id(roster[user_id].peer_id, entry)


func _broadcast_chat(entry: Dictionary) -> void:
	if link_up():
		_rpc_clients(_rpc_chat, entry)
	_receive_chat(entry)


## Host: sends to each connected client. A plain broadcast (rpc()) made while a disconnect is
## being handled also addresses ENet peers already torn down whose disconnect has not been
## delivered yet ("Unable to send packet on channel 0, max channels: 0"; B06-S11).
func _rpc_clients(method: Callable, arg: Variant) -> void:
	var enet := MeteredPeer.unwrap(multiplayer.multiplayer_peer) as ENetMultiplayerPeer
	for peer_id in multiplayer.get_peers():
		if enet != null:
			var link := enet.get_peer(peer_id)
			if link == null or link.get_state() != ENetPacketPeer.STATE_CONNECTED:
				continue
		method.rpc_id(peer_id, arg)


## Recent public lines for a joining peer: never notices, team, party or private lines.
func _send_chat_history(peer_id: int) -> void:
	for entry in chat_history.slice(maxi(0, chat_history.size() - 20)):
		if entry.kind != "notice" and entry.channel == "global":
			_rpc_chat.rpc_id(peer_id, entry)


@rpc("authority", "call_remote", "reliable")
func _rpc_chat(entry: Dictionary) -> void:
	_receive_chat(entry)


func _receive_chat(entry: Dictionary) -> void:
	var clean := {
		kind = str(entry.get("kind", "system")),
		user_id = str(entry.get("user_id", "")),
		name = TextRules.sanitize_player_name(str(entry.get("name", ""))),
		text = TextRules.sanitize_chat(str(entry.get("text", "")), Product.chat_max_length() * 2),
		channel = str(entry.get("channel", "global")),
	}
	if not (CHAT_CHANNELS.has(clean.channel) or clean.channel == "direct"):
		clean.channel = "global"
	chat_history.append(clean)
	if chat_history.size() > CHAT_HISTORY_LIMIT:
		chat_history.remove_at(0)
	chat_received.emit(clean)


# --- Heartbeat and ping (unreliable messages) ------------------------------

func _on_heartbeat() -> void:
	_check_stuck_state()
	recovery_node.tick()
	if not is_in_session():
		return
	_check_loading_deadline()
	if Time.get_ticks_msec() - _record_saved_msec > 15000 and recovery.phase == RecoveryState.Phase.NONE:
		_record_saved_msec = Time.get_ticks_msec()
		RejoinRecord.save(lobby)  # keeps the rejoin record fresh (age = time since last connected)
	if is_host:
		_expire_reservations()
		_publish_session_state()
		if not link_up():
			return
		var now := Time.get_ticks_msec()
		for peer_id in multiplayer.get_peers():
			_rpc_ping.rpc_id(peer_id, now)
			_loss.sent(peer_id, now)
		_rpc_pings.rpc(pings)
	elif link_up() and not recovery.phase in [RecoveryState.Phase.INTERRUPTED, RecoveryState.Phase.RECONNECTING]:
		var silence := float(Product.online("host_silence_timeout_sec", 12.0))
		if Time.get_ticks_msec() - _last_host_contact_msec > int(silence * 1000.0):
			if _recoverable():
				recovery_node.host_link_lost("the host stopped responding")
			else:
				_connection_lost("The host stopped responding.")


## Host: distributes the session state (roster, reservations, exclusions, mutes, admin state) to
## every client after a change, at most once per heartbeat, so any client can take over as host
## with it (recovery.md "Unexpected host loss"); keeps the lobby's player counts current.
func _publish_session_state() -> void:
	if recovery.phase in [RecoveryState.Phase.HOST_TRANSFER, RecoveryState.Phase.HOST_MIGRATION]:
		return
	var counts := {players = connected_count(), reserved = reserved_count(), epoch = epoch}
	if counts != _lobby_sent and state in [State.LOBBY, State.ACTIVE] and Time.get_ticks_msec() >= _lobby_retry_msec:
		_lobby_sent = counts
		var result: Dictionary = await Online.provider.update_lobby(counts)
		if not result.get("ok", false) and is_host:
			# E.g. a new host whose lobby ownership (EOS "Promoted") has not arrived yet: try again,
			# so joiners never keep reading the previous authority epoch.
			_lobby_sent = {}
			_lobby_retry_msec = Time.get_ticks_msec() + 3000
	if _session_dirty and link_up() and not multiplayer.get_peers().is_empty():
		_session_dirty = false
		StateSync.send_to(multiplayer.get_peers(), StateSync.capture("session", [StateRegistry.Scope.SESSION]))


# --- Session state section (StateRegistry "session", recovery.md) ------------------------------

func _capture_section(_ctx: Dictionary) -> Variant:
	if not is_host:
		return null
	var now := Time.get_ticks_msec()
	var reserve := {}
	for user_id: String in _reserve_until:
		reserve[user_id] = maxi(0, int(_reserve_until[user_id]) - now)
	return {
		epoch = epoch, match_id = match_id, in_match = state in [State.STARTING, State.LOADING, State.ACTIVE],
		late_join = bool(lobby.get("late_join", false)), capacity = int(lobby.get("capacity", Product.max_players())),
		public = bool(lobby.get("public", true)), name = str(lobby.get("name", "")),
		roster = encode_roster(roster_list()), reserve = reserve, excluded = excluded.keys(),
		admin_muted = admin_muted.keys(), next_order = _next_order,
	}


func _validate_section(data: Variant) -> String:
	if not data is Dictionary:
		return "not a dictionary"
	if not data.get("roster") is Array or not data.get("excluded") is Array or not data.get("reserve") is Dictionary:
		return "incomplete"
	return ""


## Clients take the roster and settings; a new host (migration) takes the host-only data:
## exclusions, global mutes, reservation times and the late-join setting. The roster itself is
## never replaced on the host: its own replica is at least as recent (recovery.md).
func _restore_section(data: Variant, ctx: Dictionary) -> void:
	var d: Dictionary = data
	lobby.late_join = bool(d.get("late_join", lobby.get("late_join", false)))
	lobby.capacity = int(d.get("capacity", lobby.get("capacity", Product.max_players())))
	if ctx.get("as_host", false):
		excluded.clear()
		for user_id: Variant in d.excluded:
			excluded[str(user_id)] = true
		admin_muted.clear()
		for user_id: Variant in d.get("admin_muted", []):
			admin_muted[str(user_id)] = true
		var now := Time.get_ticks_msec()
		# B06-R02: the times are relative to when the snapshot arrived, not to now.
		var age := maxi(0, now - int(ctx.get("received_msec", now)))
		_reserve_until.clear()
		for user_id: Variant in d.reserve:
			_reserve_until[str(user_id)] = now + maxi(0, int(d.reserve[user_id]) - age)
		_next_order = maxi(_next_order, int(d.get("next_order", 0)))
		return
	session_replica = d
	_replica_msec = int(ctx.get("received_msec", Time.get_ticks_msec()))
	roster.clear()
	for item: Variant in d.roster:
		var entry := decode_roster_entry(item)
		if not entry.is_empty():
			roster[entry.user_id] = entry
	roster_changed.emit()


## Clients: snapshots from the host. Session-only snapshots are kept (migration input, F3);
## late-join and reconnect snapshots are applied and acknowledged; the migration snapshot goes
## to the recovery procedures.
func _on_snapshot_received(env: Dictionary, id: int) -> void:
	if is_host:
		return
	var reason := str(env.get("reason", ""))
	match reason:
		"session":
			session_replica = (env.sections.get("session", {}) as Dictionary).get("d", {})
		"late_join", "reconnect":
			if int(env.get("match_id", match_id)) != match_id:
				# B06-S02: a transfer for a match the host has since restarted or ended.
				AppLog.info("session", "Ignored a game state for a previous match (%s)." % reason)
				StateSync.acknowledge(id, false, "previous match")
				return
			var scopes: Array = [StateRegistry.Scope.SESSION, StateRegistry.Scope.WORLD]
			if str(env.get("map", "")) != WorldSync.map_identity():
				# PBZ-179: world state of another arena (it changed during the transfer) is not
				# applied; the host places this player in the current arena once it holds it.
				scopes = [StateRegistry.Scope.SESSION]
				AppLog.info("session", "World state of arena '%s' not applied (this PC holds '%s')." % [env.get("map", ""), WorldSync.map_identity()])
			var result := StateSync.registry.restore(env.sections, {reason = reason, as_host = false,
				local_user_id = local_user_id(), epoch = epoch}, scopes)
			WorldSync.flush_deferred()
			StateSync.acknowledge(id, result.ok, result.error)
			AppLog.info("session", "Game state applied (%s): %s%s." % [reason, ", ".join(result.restored),
				"" if result.ok else "; " + str(result.error)])
		"migration":
			recovery_node.on_migration_snapshot(env, id)


@rpc("authority", "call_remote", "unreliable")
func _rpc_ping(sent_msec: int) -> void:
	_last_host_contact_msec = Time.get_ticks_msec()
	host_clock.add_ping(float(sent_msec), float(_last_host_contact_msec))
	_loss.received(sent_msec)
	_rpc_pong.rpc_id(1, sent_msec)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_pong(sent_msec: Variant) -> void:
	if is_host and typeof(sent_msec) == TYPE_INT:
		_loss.answered(multiplayer.get_remote_sender_id(), int(sent_msec))
		var entry := _sender_entry()
		if not entry.is_empty():
			pings[entry.user_id] = maxi(0, Time.get_ticks_msec() - int(sent_msec))


@rpc("authority", "call_remote", "unreliable")
func _rpc_pings(table: Dictionary) -> void:
	pings = table
	var mine: Variant = table.get(local_user_id())
	if mine is int or mine is float:
		host_clock.add_round_trip(float(mine))
