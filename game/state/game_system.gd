class_name GameSystem
extends Node
## Base of every Painting Ball Z host-authoritative system (docs/features/architecture.md "How a
## Painting Ball Z system integrates"). A subclass is networked and recoverable from its first
## line (CLAUDE.md §4.2):
##   - its state is plain data: _capture_state() / _restore_state() / _validate_state() / _reset_state();
##   - _ready() registers that state as a StateSync section (late join is disabled, but reconnection,
##     host transfer and host migration carry it), so M07 only verifies;
##   - the host replicates it with publish(): every connected client receives _replicate_state()
##     (reliable, also to peers that connect later) and the session envelope is marked dirty, so a
##     client that becomes host after an unexpected host loss restores the latest values;
##   - clients send requests only to the host; request_user() maps the transport sender to its
##     roster identity (never a client-supplied id) and allow_request() applies a rate budget;
##   - session end resets it; becoming or losing host calls _on_authority();
##   - host steps that complete a takeover (late settlements, payments, purchases) go in
##     _after_takeover(), requested from _restore_state() by _complete_takeover(): a takeover
##     restores the sections before the peer is the host (PBZ-113);
##   - a client orders replications by the subclass's serial, except the first one on each new host
##     connection, which it adopts whatever its serial (`adopting`, PBZ-117): a new host continues
##     from its own replica, so its serials can be lower than those of a peer that saw more of the
##     previous host (a former host that woke after a takeover, a client one publication ahead).
## Subclasses override the virtual methods below and add their own @rpc request handlers that call
## request_user() first and validate every argument with Wire.

signal state_changed

var _flush_queued := false
var _sent_peers: Dictionary = {}  # host: peer_id -> true once the current state was sent
var _budgets: Dictionary = {}  # host: "user_id|op" -> [tokens, last_msec]
var _takeover_due := false  # PBZ-113: _after_takeover() waits for this peer to become the host
var _followed_link := 0  # client, PBZ-117: instance id of the host connection this peer last followed
## Client, PBZ-117: true while _restore_state() applies the first replication received on a new host
## connection (a reconnection, transfer or migration). Every replication is the host's whole current
## state, so that one replaces this peer's replica even when its serials are lower; subclasses skip
## their "late message" serial checks while it is set. Later replications on the same connection are
## ordered by serial again.
var adopting := false


# --- Virtual interface ---------------------------------------------------------------------------

## StateSync section key (unique, stable).
func _section_key() -> String:
	return ""


## Section version: raise it when the captured layout changes (old snapshots are then rejected).
func _section_version() -> int:
	return 1


func _section_scope() -> StateRegistry.Scope:
	return StateRegistry.Scope.SESSION


func _section_depends() -> Array:
	return ["session"]


## Host: the state to save and replicate (plain data). null = nothing right now.
func _capture_state() -> Variant:
	return null


## "" when `data` is acceptable; checked before every restore and every replicated update.
func _validate_state(_data: Variant) -> String:
	return ""


## Applies validated data: as the new host after a transfer/migration (as_host = true) or as a
## client receiving the host's replication (as_host = false).
func _restore_state(_data: Variant, _as_host: bool) -> void:
	pass


## Back to the initial state (session ended or a new session).
func _reset_state() -> void:
	pass


## This peer became (true) or stopped being (false) the authority.
func _on_authority(_as_host: bool) -> void:
	pass


## New host, PBZ-113: the host steps that complete a takeover restore (a late settlement, payment,
## purchase or finalization). Requested by _complete_takeover(); runs once this peer is the host.
func _after_takeover() -> void:
	pass


# --- Lifecycle -------------------------------------------------------------------------------------

func _ready() -> void:
	var key := _section_key()
	if key != "":
		StateSync.registry.register(key, _section_version(), _capture_section, _restore_section,
			{scope = _section_scope(), depends_on = _section_depends(), validate = _validate_state, on_authority = _authority_hook})
	Session.state_changed.connect(_on_session_state)
	Session.roster_changed.connect(_send_to_new_peers)
	Session.player_sync_requested.connect(_on_player_sync_requested)
	Session.host_changed.connect(_on_host_changed)


func _on_session_state(_state: Session.State) -> void:
	if not Session.is_in_session():
		_sent_peers.clear()
		_budgets.clear()
		_takeover_due = false
		_reset_state()
		state_changed.emit()


func _on_host_changed(_user_id: String) -> void:
	_sent_peers.clear()
	_budgets.clear()
	if Session.is_host:
		publish()


func _authority_hook(as_host: bool) -> void:
	_on_authority(as_host)
	if not as_host:
		_takeover_due = false
	elif _takeover_due:
		_takeover_due = false
		_after_takeover()
		state_changed.emit()
		publish()


## From _restore_state() of a new host, PBZ-113: runs _after_takeover() now when this peer is
## already the host, else when it becomes the authority (session_recovery `_take_over` restores
## the session sections first, then starts hosting, then calls the authority hooks in dependency
## order, so a system's steps see the systems it depends on completed).
func _complete_takeover() -> void:
	if Session.is_host:
		_takeover_due = false
		_after_takeover()
	else:
		_takeover_due = true


# --- Snapshot section ------------------------------------------------------------------------------

func _capture_section(_ctx: Dictionary) -> Variant:
	return _capture_state() if Session.is_host else null


## The new host adopts the previous host's values; clients ignore snapshot copies (their
## replication by _replicate_state is always at least as new).
func _restore_section(data: Variant, ctx: Dictionary) -> void:
	if not ctx.get("as_host", false) or _validate_state(data) != "":
		return
	_restore_state(data, true)
	state_changed.emit()
	publish()


# --- Replication -----------------------------------------------------------------------------------

## Host: the state changed; replicate it (deferred, once per frame) and mark the session envelope.
func publish() -> void:
	if not Session.is_host:
		return
	Session.mark_session_dirty()
	if not _flush_queued:
		_flush_queued = true
		_flush.call_deferred()


## Host, PBZ-106: like publish(), but sends the current state at once, so it is on the wire before
## anything another system publishes later in this frame (reliable delivery keeps that order).
func publish_now() -> void:
	if not Session.is_host:
		return
	Session.mark_session_dirty()
	_flush()


func _flush() -> void:
	_flush_queued = false
	if not (Session.is_host and Session.is_in_session() and Session.link_up()):
		return
	var data: Variant = _capture_state()
	if data == null:
		return
	Session._rpc_clients(_replicate_state, data)
	for peer_id in multiplayer.get_peers():
		_sent_peers[peer_id] = true


func _on_player_sync_requested(peer_id: int) -> void:
	if Session.is_host:
		_sent_peers.erase(peer_id)
		_send_to_new_peers()


func _send_to_new_peers() -> void:
	if not (Session.is_host and Session.is_in_session() and Session.link_up()):
		return
	var peers := multiplayer.get_peers()
	for peer_id: int in _sent_peers.keys():
		if not peers.has(peer_id):
			_sent_peers.erase(peer_id)
	var data: Variant = null
	for entry: Dictionary in Session.roster.values():
		var peer_id := int(entry.get("peer_id", 0))
		if peer_id > 1 and peers.has(peer_id) and not _sent_peers.has(peer_id):
			if data == null:
				data = _capture_state()
				if data == null:
					return
			_replicate_state.rpc_id(peer_id, data)
			_sent_peers[peer_id] = true


@rpc("authority", "call_remote", "reliable")
func _replicate_state(data: Variant) -> void:
	if Session.is_host:
		return
	var issue := _validate_state(data)
	if issue != "":
		AppLog.warn("state", "Ignored malformed %s state from the host: %s." % [_section_key(), issue])
		return
	var link := multiplayer.multiplayer_peer.get_instance_id() if multiplayer.multiplayer_peer != null else 0
	adopting = link != _followed_link
	_followed_link = link
	_restore_state(data, false)
	adopting = false
	state_changed.emit()


# --- Requests (host) -------------------------------------------------------------------------------

## Host only: the roster identity of the peer that sent the current RPC, or "" (not host, unknown
## peer, or a reserved/away player). Never use an identity carried inside the message.
func request_user() -> String:
	if not Session.is_host:
		return ""
	var user_id := Session.user_for_peer(multiplayer.get_remote_sender_id())
	if user_id == "" or Session.is_away(user_id):
		return ""
	return user_id


## Host: token-bucket rate limit per player and operation (`per_second` sustained, `burst` at most).
## false = drop the request (and log at most once per second per bucket).
func allow_request(user_id: String, op: String, per_second: float, burst: float) -> bool:
	var key := "%s|%s" % [user_id, op]
	var now := Time.get_ticks_msec()
	var bucket: Array = _budgets.get(key, [burst, now])
	var tokens := minf(burst, float(bucket[0]) + float(now - int(bucket[1])) * 0.001 * per_second)
	if tokens < 1.0:
		_budgets[key] = [tokens, now]
		return false
	_budgets[key] = [tokens - 1.0, now]
	return true
