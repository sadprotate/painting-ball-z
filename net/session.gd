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

signal state_changed(new_state: State)
signal roster_changed
signal chat_received(entry: Dictionary)
signal code_visibility_changed(revealed: bool)

enum State { MAIN_MENU, DISCOVERY, CREATING, JOINING, LOBBY, STARTING, LOADING, ACTIVE, LEAVING, FAILED }

const CHAT_HISTORY_LIMIT := 100
const MEMBERSHIP_GRACE_SEC := 5.0
const REJECT_DELIVERY_SEC := 0.5
const SPAWN_COUNT := 8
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

var _generation := 0
var _retry_action := Callable()
var _join_op: AsyncOp
var _join_reject_reason := ""
var _close_reason := ""
var _close_title := ""
var _pending_joins: Dictionary = {}  # peer_id -> {user_id, name}
var _chat_times: Dictionary = {}  # user_id -> Array[float]
var _next_order := 0
var _last_host_contact_msec := 0
var _heartbeat: Timer
var _load_deadline_msec := 0
var _state_entered_msec := 0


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


## Match scene from project setting game/match_scene (any map whose root extends MatchWorld).
static func world_scene() -> String:
	return str(ProjectSettings.get_setting("game/match_scene", "res://world/test_map/test_map.tscn"))


## Stable identity behind a transport peer ID ("" if unknown). Gameplay RPCs use this to decide
## who sent a request, so a client can never act as another player.
func user_for_peer(peer_id: int) -> String:
	return str(_entry_by_peer(peer_id).get("user_id", ""))


func peer_for_user(user_id: String) -> int:
	return int(roster.get(user_id, {}).get("peer_id", 0))


## Measured packet loss of the heartbeat probes (0..1), or -1 when not measured yet (F3,
## testing_diagnostics.md "Diagnostics overlay"). Host: round trip to `user_id`'s peer. Client:
## the host's probes that did not reach this PC (`user_id` ignored).
func packet_loss(user_id := "") -> float:
	if not is_in_session():
		return -1.0
	if is_host:
		var peer := peer_for_user(user_id)
		return _loss.peer_loss(peer, Time.get_ticks_msec()) if peer != 0 else -1.0
	return _loss.host_loss(Time.get_ticks_msec())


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


func all_ready() -> bool:
	if roster.is_empty():
		return false
	for entry: Dictionary in roster.values():
		if not entry.ready:
			return false
	return true


func can_start() -> bool:
	return is_host and state == State.LOBBY and all_ready()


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
			info.get("app_version", "?"), protocol, Product.version(), Product.protocol_version()]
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
	var peer := Online.provider.create_host_peer()
	if peer == null:
		await leave("The peer-to-peer host could not start.")
		return
	is_host = true
	multiplayer.multiplayer_peer = peer
	roster.clear()
	_next_order = 0
	_add_roster_entry(local_user_id(), 1, Settings.get_player_name(), true)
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
	var length := int(Product.online("lobby_code_length", 6))
	var code := LobbyCode.normalize(raw_code)
	var problem := LobbyCode.validate(code, length)
	if problem != "":
		return problem
	_retry_action = join_by_code.bind(code)
	_join({}, code)
	return ""


func _join(info: Dictionary, code: String) -> void:
	var generation := _begin(State.JOINING)
	var provider := Online.provider
	if code != "":
		AppLog.info("session", "Resolving lobby code %s." % code)
		var found := await provider.find_lobby_by_code(code)
		if generation != _generation:
			return
		if not found.ok:
			await leave(found.error)
			return
		info = found.lobby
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
	var peer := provider.create_client_peer(str(lobby.get("host_id", "")))
	if peer == null:
		await leave("The peer-to-peer connection could not start.")
		return
	is_host = false
	_join_reject_reason = ""
	_join_op = AsyncOp.new("Connecting to the host", float(Product.online("p2p_connect_timeout_sec", 20.0)), get_tree())
	multiplayer.multiplayer_peer = peer
	var connected := await _join_op.wait()
	if generation != _generation:
		return
	if not connected.ok:
		var reason: String = _join_reject_reason if _join_reject_reason != "" else str(connected.error)
		if connected.get("timed_out", false) and _join_reject_reason == "":
			reason = "Could not establish a peer-to-peer connection to the host (timed out). The host may have left, " \
					+ "or a firewall blocks the connection. If Windows asked whether MFT may use the network, allow it " \
					+ "on both computers (it can be hidden behind the game window), then try again."
		await leave(reason)
		return
	_last_host_contact_msec = Time.get_ticks_msec()
	AppLog.info("session", "Joined lobby %s as peer %d." % [lobby_code(), multiplayer.get_unique_id()])
	_set_state(State.LOBBY)


## Early, friendly checks from advertised lobby metadata (the host enforces them again).
func _precheck(info: Dictionary, check_capacity: bool) -> String:
	if info.is_empty() or info.get("partial", false):
		return ""
	var problem := compatibility_problem(info)
	if problem != "":
		return problem
	if str(info.get("status", "waiting")) != "waiting":
		return "This lobby's match is already in progress. Joining a running match is not supported in this version."
	if check_capacity and int(info.get("members", 0)) >= int(info.get("capacity", 1)):
		return "The lobby is full."
	return ""


## Cancels creating/joining/loading, or leaves the session. Always ends in MAIN_MENU, or in
## FAILED when a message is given. Cleans up the peer connection and lobby membership.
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
	_generation += 1
	var leave_generation := _generation
	var had_clients := is_host and multiplayer.get_peers().size() > 0
	AppLog.info("session", "Leaving (%s)%s." % [State.keys()[state], ": " + message if message != "" else ""])
	_set_state(State.LEAVING)
	if _join_op:
		_join_op.cancel()
	if had_clients:
		_rpc_session_closed.rpc(closing_message)
		await get_tree().create_timer(0.3, true, false, true).timeout
	_close_peer()
	Online.provider.cancel_pending()
	await Online.provider.leave_lobby()
	if leave_generation != _generation:
		return  # the watchdog already finished this leave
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
	lobby = {}
	roster.clear()
	pings.clear()
	_loss = ProbeLoss.new()
	chat_history.clear()
	_pending_joins.clear()
	_chat_times.clear()
	_join_op = null
	_close_reason = ""
	_close_title = ""
	excluded.clear()
	admin_muted.clear()
	set_code_revealed(false)
	roster_changed.emit()


# --- Connection handshake (SceneMultiplayer authentication) ------------------------------------

func _hello() -> Dictionary:
	return {
		game = Product.game_name(), app_version = Product.version(),
		protocol = Product.protocol_version(), user_id = local_user_id(), name = Settings.get_player_name(),
	}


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
			(multiplayer as SceneMultiplayer).complete_auth(1)
		else:
			_join_reject_reason = str(message.get("reason", "The host refused the connection."))
			AppLog.warn("session", "Host rejected the connection: %s" % _join_reject_reason)
			if _join_op:
				_join_op.complete(AsyncOp.failure(_join_reject_reason))


func _validate_join(peer_id: int, hello: Dictionary) -> void:
	var mp := multiplayer as SceneMultiplayer
	var user_id := Online.provider.get_peer_user_id(multiplayer.multiplayer_peer, peer_id)
	var reason := _join_problem(peer_id, hello, user_id)
	if reason == "":
		user_id = user_id if user_id != "" else str(hello.get("user_id", ""))
		_pending_joins[peer_id] = {user_id = user_id, name = ""}
		var deadline := Time.get_ticks_msec() + int(MEMBERSHIP_GRACE_SEC * 1000.0)
		while not Online.provider.is_lobby_member(user_id) and Time.get_ticks_msec() < deadline:
			await get_tree().create_timer(0.5).timeout
		if not _pending_joins.has(peer_id):
			return
		if not Online.provider.is_lobby_member(user_id):
			reason = "You are not a member of this lobby."
	if reason != "":
		_pending_joins.erase(peer_id)
		AppLog.info("session", "Rejected peer %d: %s" % [peer_id, reason])
		mp.send_auth(peer_id, var_to_bytes({ok = false, reason = reason}))
		await get_tree().create_timer(REJECT_DELIVERY_SEC).timeout
		if peer_id in mp.get_authenticating_peers():
			mp.disconnect_peer(peer_id)
		return
	var name := TextRules.sanitize_player_name(str(hello.get("name", "")))
	_pending_joins[peer_id].name = name if TextRules.is_valid_player_name(name) else "Player"
	mp.send_auth(peer_id, var_to_bytes({ok = true}))
	mp.complete_auth(peer_id)


func _join_problem(peer_id: int, hello: Dictionary, transport_user_id: String) -> String:
	if str(hello.get("game", "")) != Product.game_name():
		return "This lobby belongs to a different game."
	if int(hello.get("protocol", -1)) != Product.protocol_version():
		return "Incompatible version: the host runs %s (network protocol %d); you run %s (protocol %d). Use the same game version." % [
			Product.version(), Product.protocol_version(), str(hello.get("app_version", "?")), int(hello.get("protocol", -1))]
	var claimed := str(hello.get("user_id", ""))
	if claimed == "" or (transport_user_id != "" and transport_user_id != claimed):
		return "Your identity could not be verified."
	if excluded.has(claimed):
		return "You were removed from this session and cannot rejoin it."
	for pending: Dictionary in _pending_joins.values():
		if pending.user_id == claimed:
			return "This player identity is already joining."
	if roster.has(claimed):
		return "This player identity is already in the session (another instance using the same profile?)."
	if state != State.LOBBY:
		return "The match is already in progress. Joining a running match is not supported in this version."
	if roster.size() + _pending_joins.size() >= int(lobby.get("capacity", Product.max_players())):
		return "The lobby is full."
	if peer_id == 1:
		return "Invalid peer."
	return ""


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
	if not is_host and is_in_session():
		_connection_lost(_close_reason if _close_reason != "" else "Connection to the host was lost.")


func _on_lobby_lost(reason: String) -> void:
	if is_in_session() or state == State.JOINING:
		_connection_lost(_close_reason if _close_reason != "" else reason)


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
	_add_roster_entry(pending.user_id, peer_id, pending.name, false)
	AppLog.info("session", "Player joined: %s (%s, peer %d)." % [pending.name, pending.user_id, peer_id])
	_broadcast_roster()
	_send_chat_history(peer_id)
	_system_chat("%s joined." % pending.name)


func _on_peer_disconnected(peer_id: int) -> void:
	_pending_joins.erase(peer_id)
	_loss.forget(peer_id)
	if not is_host:
		return
	var entry := _entry_by_peer(peer_id)
	if entry.is_empty():
		return
	roster.erase(entry.user_id)
	pings.erase(entry.user_id)
	AppLog.info("session", "Player left: %s (peer %d)." % [entry.name, peer_id])
	_broadcast_roster()
	_system_chat("%s left." % entry.name)
	if state in [State.STARTING, State.LOADING]:
		_check_all_loaded()


func _add_roster_entry(user_id: String, peer_id: int, name: String, host: bool) -> void:
	roster[user_id] = {
		user_id = user_id, peer_id = peer_id, name = name, ready = false, host = host,
		loaded = false, muted = admin_muted.has(user_id), order = _next_order, spawn = -1,
	}
	_next_order += 1
	if admin_muted.has(user_id) and Voice.transport:
		Voice.transport.set_admin_mute(user_id, true)


func _entry_by_peer(peer_id: int) -> Dictionary:
	for entry: Dictionary in roster.values():
		if entry.peer_id == peer_id:
			return entry
	return {}


func _sender_entry() -> Dictionary:
	return _entry_by_peer(multiplayer.get_remote_sender_id())


func _broadcast_roster() -> void:
	_rpc_roster.rpc(encode_roster(roster_list()))
	roster_changed.emit()


## Compact wire format: one array per player [user_id, peer_id, name, flags, order, spawn]
## (flags: ready 1, host 2, loaded 4, muted 8).
## EOS P2P packets are limited to 1170 bytes and EOSG does not fragment; an eight-player roster
## as dictionaries is about 1.9 KB, this format about 0.85 KB (docs/features/sessions.md).
static func encode_roster(entries: Array[Dictionary]) -> Array:
	var out := []
	for e in entries:
		var flags := (1 if e.ready else 0) | (2 if e.host else 0) | (4 if e.loaded else 0) | (8 if e.get("muted", false) else 0)
		out.append([e.user_id, e.peer_id, e.name, flags, e.order, e.spawn])
	return out


static func decode_roster_entry(item: Variant) -> Dictionary:
	if typeof(item) != TYPE_ARRAY or item.size() < 6 or str(item[0]) == "":
		return {}
	var flags := int(item[3])
	return {
		user_id = str(item[0]), peer_id = int(item[1]), name = TextRules.sanitize_player_name(str(item[2])),
		ready = flags & 1 != 0, host = flags & 2 != 0, loaded = flags & 4 != 0, muted = flags & 8 != 0,
		order = int(item[4]), spawn = int(item[5]),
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


## Host -> one client: you are being removed (kick, vote, end of session). The client leaves at
## once with the matching message; the host disconnects it shortly after anyway.
@rpc("authority", "call_remote", "reliable")
func _rpc_removed(kind: int) -> void:
	var text: Array = REMOVAL_TEXT.get(kind, REMOVAL_TEXT[Removal.KICKED])
	_close_title = str(text[0])
	_close_reason = str(text[1])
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
	if is_host and state == State.LOBBY:
		var entry := _sender_entry()
		if not entry.is_empty():
			_host_set_ready(entry.user_id, bool(value))


func _host_set_ready(user_id: String, value: bool) -> void:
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
	_set_state(State.STARTING)
	Online.provider.update_lobby({status = "starting"})
	_broadcast_roster()
	_rpc_load_match.rpc(match_id)
	_begin_loading(match_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_load_match(id: int) -> void:
	if state == State.LOBBY or state == State.ACTIVE:  # ACTIVE: host restart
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


## Host: closes the session for everyone (clients see "The host ended the session.").
func end_session() -> String:
	if not is_host:
		return "Only the host can end the session."
	if not is_in_session():
		return "There is no session to end."
	AppLog.info("session", "Host ends the session.")
	for entry: Dictionary in roster.values():
		if not entry.host:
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
	_rpc_removed.rpc_id(peer_id, Removal.VOTED if by_vote else Removal.KICKED)
	roster.erase(user_id)
	pings.erase(user_id)
	_chat_times.erase(user_id)
	AppLog.info("admin", "%s removed %s (peer %d)." % ["Vote" if by_vote else "Host", user_id, peer_id])
	_broadcast_roster()
	_system_chat("%s was removed %s." % [entry.name, "by a player vote" if by_vote else "by the host"])
	if state in [State.STARTING, State.LOADING]:
		_check_all_loaded()
	Online.provider.kick_member(user_id)
	get_tree().create_timer(REJECT_DELIVERY_SEC).timeout.connect(func() -> void:
		if _has_peer() and peer_id in multiplayer.get_peers():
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


## Host: a private notice to one player.
func notice(user_id: String, text: String) -> void:
	if is_host and is_in_session():
		_notice(user_id, text)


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
	else:
		_rpc_loaded.rpc_id(1, match_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_loaded(id: Variant) -> void:
	if is_host and state == State.LOADING and int(id) == match_id:
		var entry := _sender_entry()
		if not entry.is_empty():
			_host_mark_loaded(entry.user_id)


func _host_mark_loaded(user_id: String) -> void:
	if roster.has(user_id):
		roster[user_id].loaded = true
		_broadcast_roster()
		_check_all_loaded()


func _check_all_loaded() -> void:
	if not is_host or state != State.LOADING:
		return
	for entry: Dictionary in roster.values():
		if not entry.loaded:
			return
	AppLog.info("session", "All players loaded; match %d active." % match_id)
	_rpc_match_active.rpc(match_id)
	_set_state(State.ACTIVE)
	Online.provider.update_lobby({status = "in_match"})


@rpc("authority", "call_remote", "reliable")
func _rpc_match_active(id: int) -> void:
	if state == State.LOADING and id == match_id:
		_set_state(State.ACTIVE)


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
		if not entry.loaded:
			AppLog.warn("session", "%s did not finish loading in time; disconnecting." % entry.name)
			_rpc_session_closed.rpc_id(entry.peer_id, "You did not finish loading in time.")
			(multiplayer as SceneMultiplayer).disconnect_peer(entry.peer_id)
	_check_all_loaded()


# --- Chat -----------------------------------------------------------------------------------

func send_chat(text: String) -> void:
	if not is_in_session() or not Product.text_chat_enabled():
		return
	if is_host:
		_host_chat(local_user_id(), text)
	else:
		_rpc_chat_request.rpc_id(1, text)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_chat_request(text: Variant) -> void:
	if is_host:
		var entry := _sender_entry()
		if not entry.is_empty():
			_host_chat(entry.user_id, str(text))


func _host_chat(user_id: String, raw: String) -> void:
	if not Product.text_chat_enabled():
		return
	var max_length := int(Product.online("chat_max_length", 200))
	var text := TextRules.sanitize_chat(raw.left(max_length * 4), max_length)
	if text == "" or not roster.has(user_id):
		return
	if not _chat_allowed(user_id):
		_notice(user_id, "You are sending messages too quickly. Wait a moment.")
		return
	_broadcast_chat({kind = "player", user_id = user_id, name = roster[user_id].name, text = text})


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


func _system_chat(text: String, broadcast: bool = true) -> void:
	var entry := {kind = "system", user_id = "", name = "", text = text}
	if broadcast and is_host:
		_broadcast_chat(entry)
	else:
		_receive_chat(entry)


func _notice(user_id: String, text: String) -> void:
	var entry := {kind = "notice", user_id = "", name = "", text = text}
	if user_id == local_user_id():
		_receive_chat(entry)
	elif roster.has(user_id):
		_rpc_chat.rpc_id(roster[user_id].peer_id, entry)


func _broadcast_chat(entry: Dictionary) -> void:
	_rpc_chat.rpc(entry)
	_receive_chat(entry)


func _send_chat_history(peer_id: int) -> void:
	for entry in chat_history.slice(maxi(0, chat_history.size() - 20)):
		if entry.kind != "notice":
			_rpc_chat.rpc_id(peer_id, entry)


@rpc("authority", "call_remote", "reliable")
func _rpc_chat(entry: Dictionary) -> void:
	_receive_chat(entry)


func _receive_chat(entry: Dictionary) -> void:
	var clean := {
		kind = str(entry.get("kind", "system")),
		user_id = str(entry.get("user_id", "")),
		name = TextRules.sanitize_player_name(str(entry.get("name", ""))),
		text = TextRules.sanitize_chat(str(entry.get("text", "")), int(Product.online("chat_max_length", 200)) * 2),
	}
	chat_history.append(clean)
	if chat_history.size() > CHAT_HISTORY_LIMIT:
		chat_history.remove_at(0)
	chat_received.emit(clean)


# --- Heartbeat and ping (unreliable messages) ------------------------------

func _on_heartbeat() -> void:
	_check_stuck_state()
	if not is_in_session():
		return
	_check_loading_deadline()
	if is_host:
		var now := Time.get_ticks_msec()
		for peer_id in multiplayer.get_peers():
			_rpc_ping.rpc_id(peer_id, now)
			_loss.sent(peer_id, now)
		_rpc_pings.rpc(pings)
	else:
		var silence := float(Product.online("host_silence_timeout_sec", 12.0))
		if Time.get_ticks_msec() - _last_host_contact_msec > int(silence * 1000.0):
			_connection_lost("The host stopped responding.")


@rpc("authority", "call_remote", "unreliable")
func _rpc_ping(sent_msec: int) -> void:
	_last_host_contact_msec = Time.get_ticks_msec()
	_loss.received(sent_msec, _last_host_contact_msec)
	_rpc_pong.rpc_id(1, sent_msec)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_pong(sent_msec: Variant) -> void:
	if is_host:
		_loss.answered(multiplayer.get_remote_sender_id(), int(sent_msec))
		var entry := _sender_entry()
		if not entry.is_empty():
			pings[entry.user_id] = maxi(0, Time.get_ticks_msec() - int(sent_msec))


@rpc("authority", "call_remote", "unreliable")
func _rpc_pings(table: Dictionary) -> void:
	pings = table
