extends Node
## Autoload "StateSync": registered state sections and authoritative snapshot distribution over
## Session's multiplayer peer (docs/features/recovery.md "State registry", "Snapshots").
##
## Systems register their sections in `registry` (Session: session, Admin: admin, WorldSync:
## players and entities; future games add their own). The host captures snapshots (`capture`)
## and sends them in chunks (`send_to`): reliable, paced (CHUNKS_PER_FRAME), each transfer with an
## id, the receiver acknowledges (`_rpc_ack`) and the host resends a failed or unanswered transfer
## at most MAX_ATTEMPTS times. Receivers validate the envelope (format, game, protocol, epoch,
## sequence) before handing it to `snapshot_received`; applying is the caller's decision.

## A complete, validated snapshot arrived from the host (clients).
signal snapshot_received(envelope: Dictionary, transfer_id: int)
## A client acknowledged a transfer (host). ok = applied; error = the client's reason; reason =
## the snapshot's purpose ("late_join", "reconnect", "migration", "session").
signal snapshot_acked(peer_id: int, transfer_id: int, ok: bool, error: String, reason: String)
## A transfer to a peer failed for good (host): MAX_ATTEMPTS reached, the peer refused it or left.
signal snapshot_failed(peer_id: int, transfer_id: int, error: String, reason: String)

const CHUNKS_PER_FRAME := 4
const IMMEDIATE_CHUNKS := 16
const MAX_ATTEMPTS := 3
const ACK_TIMEOUT_MSEC := 15000
const INCOMPLETE_TIMEOUT_MSEC := 15000

var registry := StateRegistry.new()
## Host: sequence of the last captured snapshot (per authority epoch).
var seq := 0
## Clients: sequence of the last snapshot handed out; older ones are stale.
var last_received_seq := 0
## Last complete session-scope snapshot received from the host (clients keep it for migration).
var last_session_envelope: Dictionary = {}
var last_session_msec := 0  # ticks msec when last_session_envelope arrived
var stats := {sent = 0, chunks_sent = 0, bytes_sent = 0, received = 0, rejected = 0, resent = 0, last_size = 0, last_error = ""}

var _next_transfer := 1
var _queue: Array = []  # [peer_id, chunk]
var _pending: Dictionary = {}  # transfer_id -> {peers: {peer_id: true}, bytes, deadline, attempts, reason}
var _receiver := SnapshotTransfer.Receiver.new()


func _physics_process(_delta: float) -> void:
	var sent := 0
	while not _queue.is_empty() and sent < CHUNKS_PER_FRAME:
		var item: Array = _queue.pop_front()
		var peer := int(item[0])
		if _peer_present(peer):
			_rpc_chunk.rpc_id(peer, item[1])
			stats.chunks_sent += 1
		sent += 1
	_check_timeouts()


# --- Capture and send (host) ----------------------------------------------------------------------

## Builds an envelope from the registry. scopes: StateRegistry.Scope values.
func capture(reason: String, scopes: Array = [StateRegistry.Scope.SESSION, StateRegistry.Scope.WORLD]) -> Dictionary:
	seq += 1
	var context := {reason = reason, as_host = Session.is_host, local_user_id = Session.local_user_id(), epoch = Session.epoch}
	var sections := registry.capture(context, scopes)
	return SnapshotTransfer.make_envelope(sections, {
		epoch = Session.epoch, seq = seq, match_id = Session.match_id, reason = reason,
		map = WorldSync.map_identity(),  # PBZ-179: scene and arena serial
	})


## Host: sends an envelope to the given peers. Returns the transfer id (0 = nothing sent).
func send_to(peers: Array, envelope: Dictionary) -> int:
	var bytes := SnapshotTransfer.encode(envelope)
	var id := _next_transfer
	_next_transfer += 1
	var chunks := SnapshotTransfer.split(bytes, id)
	if chunks.is_empty():
		stats.last_error = "snapshot too large (%d bytes)" % bytes.size()
		return 0
	var targets := {}
	for peer: Variant in peers:
		if int(peer) > 1:
			targets[int(peer)] = true
	if targets.is_empty():
		return 0
	_pending[id] = {peers = targets, bytes = bytes, chunks = chunks, deadline = Time.get_ticks_msec() + ACK_TIMEOUT_MSEC,
		attempts = 1, reason = str(envelope.get("reason", ""))}
	_enqueue(targets.keys(), chunks)
	stats.sent += 1
	stats.bytes_sent += bytes.size()
	stats.last_size = bytes.size()
	AppLog.info("state", "Snapshot %d (%s, seq %d, %d bytes, %d chunks) to %d peer(s)." % [
		id, envelope.get("reason", ""), int(envelope.get("seq", 0)), bytes.size(), chunks.size(), targets.size()])
	return id


func pending_count() -> int:
	return _pending.size()


## Forgets every queued and pending transfer (session reset, authority change).
func reset(keep_session_envelope := false) -> void:
	_queue.clear()
	_pending.clear()
	_receiver = SnapshotTransfer.Receiver.new()
	seq = 0
	last_received_seq = 0
	if not keep_session_envelope:
		last_session_envelope = {}


## Small transfers go out at once, in order with any later reliable entity update; larger ones
## are paced (CHUNKS_PER_FRAME) so they never starve movement and voice, and receivers defer
## entity updates while a transfer is incomplete (WorldSync).
func _enqueue(peers: Array, chunks: Array[PackedByteArray]) -> void:
	var immediate := chunks.size() <= IMMEDIATE_CHUNKS and _queue.is_empty()
	for chunk in chunks:
		for peer: Variant in peers:
			if immediate:
				if _peer_present(int(peer)):
					_rpc_chunk.rpc_id(int(peer), chunk)
					stats.chunks_sent += 1
			else:
				_queue.append([int(peer), chunk])


## True while this client is receiving a snapshot (WorldSync defers entity updates meanwhile).
func receiving() -> bool:
	return _receiver.in_progress()


func _check_timeouts() -> void:
	var now := Time.get_ticks_msec()
	for id: int in _pending.keys():
		var p: Dictionary = _pending[id]
		for peer: int in (p.peers as Dictionary).keys():
			if not _peer_present(peer):
				p.peers.erase(peer)
				snapshot_failed.emit(peer, id, "peer left", str(p.reason))
		if (p.peers as Dictionary).is_empty():
			_pending.erase(id)
		elif now > int(p.deadline):
			_retry(id, (p.peers as Dictionary).keys(), "no acknowledgement")
	if _receiver.timed_out(now, INCOMPLETE_TIMEOUT_MSEC):
		AppLog.warn("state", "Snapshot %d incomplete (%d/%d chunks); asking for it again." % [_receiver.transfer_id, _receiver.received, _receiver.count])
		var id := _receiver.transfer_id
		_receiver.abandon()
		if _peer_present(1):
			_rpc_ack.rpc_id(1, id, false, "incomplete")


func _retry(id: int, peers: Array, why: String) -> void:
	var p: Dictionary = _pending.get(id, {})
	if p.is_empty():
		return
	if int(p.attempts) >= MAX_ATTEMPTS:
		for peer: Variant in peers:
			p.peers.erase(int(peer))
			snapshot_failed.emit(int(peer), id, why, str(p.reason))
		if (p.peers as Dictionary).is_empty():
			_pending.erase(id)
		AppLog.warn("state", "Snapshot %d failed after %d attempts: %s." % [id, int(p.attempts), why])
		return
	# A new transfer id (receivers treat the old id as stale). The host captures the content again
	# under a new sequence number: a receiver that got any newer snapshot meanwhile would reject
	# the old one as stale (B06-R05), and the fresh capture is the current state anyway.
	var bytes: PackedByteArray = p.bytes
	if Session.is_host and str(p.reason) != "":
		var scopes: Array = [StateRegistry.Scope.SESSION] if str(p.reason) == "session" \
				else [StateRegistry.Scope.SESSION, StateRegistry.Scope.WORLD]
		bytes = SnapshotTransfer.encode(capture(str(p.reason), scopes))
	var new_id := _next_transfer
	_next_transfer += 1
	var chunks := SnapshotTransfer.split(bytes, new_id)
	if chunks.is_empty():
		for peer: Variant in peers:
			p.peers.erase(int(peer))
			snapshot_failed.emit(int(peer), id, "snapshot too large", str(p.reason))
		if (p.peers as Dictionary).is_empty():
			_pending.erase(id)
		return
	var targets := {}
	for peer: Variant in peers:
		targets[int(peer)] = true
		p.peers.erase(int(peer))
	if (p.peers as Dictionary).is_empty():
		_pending.erase(id)
	_pending[new_id] = {peers = targets, bytes = bytes, chunks = chunks, deadline = Time.get_ticks_msec() + ACK_TIMEOUT_MSEC,
		attempts = int(p.attempts) + 1, reason = p.reason}
	_enqueue(targets.keys(), chunks)
	stats.resent += 1
	AppLog.info("state", "Resending snapshot %d as %d (%s, attempt %d)." % [id, new_id, why, int(p.attempts) + 1])


func _peer_present(peer: int) -> bool:
	var mp := multiplayer
	if mp.multiplayer_peer == null or mp.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	return peer in mp.get_peers()


# --- Receive (clients) ----------------------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _rpc_chunk(chunk: PackedByteArray) -> void:
	var status := _receiver.push(chunk, Time.get_ticks_msec())
	match status:
		SnapshotTransfer.Status.REJECTED:
			stats.rejected += 1
			stats.last_error = _receiver.last_error
			AppLog.warn("state", "Snapshot chunk rejected: %s." % _receiver.last_error)
			var h := SnapshotTransfer.read_header(chunk)
			if not h.is_empty():
				_rpc_ack.rpc_id(1, int(h.id), false, _receiver.last_error)
		SnapshotTransfer.Status.COMPLETE:
			var id := _receiver.transfer_id
			var env := SnapshotTransfer.decode(_receiver.result())
			_receiver.abandon()
			var problem := SnapshotTransfer.envelope_problem(env, {epoch = Session.epoch, min_seq = last_received_seq})
			if problem == "":
				problem = registry.problem(env.get("sections"))
			if problem != "":
				stats.rejected += 1
				stats.last_error = problem
				AppLog.warn("state", "Snapshot %d rejected: %s." % [id, problem])
				_rpc_ack.rpc_id(1, id, false, problem)
				return
			stats.received += 1
			stats.last_size = _receiver.total
			if int(env.get("seq", 0)) > last_received_seq:
				last_received_seq = int(env.seq)
			if str(env.get("reason", "")) == "session":
				last_session_envelope = env
				last_session_msec = Time.get_ticks_msec()
				_rpc_ack.rpc_id(1, id, true, "")
			snapshot_received.emit(env, id)


## Client → host: the outcome of applying a snapshot (called by whoever applied it).
func acknowledge(transfer_id: int, ok: bool, error: String = "") -> void:
	if _peer_present(1) and not Session.is_host:
		_rpc_ack.rpc_id(1, transfer_id, ok, error)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ack(transfer_id: Variant, ok: Variant, error: Variant) -> void:
	if not Session.is_host or typeof(transfer_id) != TYPE_INT or typeof(ok) != TYPE_BOOL or not error is String:
		return  # PBZ-118: wrong types are refused, never converted
	var peer := multiplayer.get_remote_sender_id()
	var id := int(transfer_id)
	var p: Dictionary = _pending.get(id, {})
	if p.is_empty() or not (p.peers as Dictionary).has(peer):
		return
	if bool(ok):
		p.peers.erase(peer)
		if (p.peers as Dictionary).is_empty():
			_pending.erase(id)
		snapshot_acked.emit(peer, id, true, "", str(p.reason))
		return
	var why := str(error).left(120)
	AppLog.warn("state", "Peer %d could not use snapshot %d: %s." % [peer, id, why])
	snapshot_acked.emit(peer, id, false, why, str(p.reason))
	if why == "incomplete" or why.contains("integrity") or why.contains("does not match"):
		_retry(id, [peer], why)
	else:
		p.peers.erase(peer)
		if (p.peers as Dictionary).is_empty():
			_pending.erase(id)
		snapshot_failed.emit(peer, id, why, str(p.reason))


func diagnostics_text() -> String:
	return "Snapshots: seq %d sent %d (%d chunks, %d resent, last %d B) · received %d (seq %d), rejected %d%s · pending %d" % [
		seq, stats.sent, stats.chunks_sent, stats.resent, stats.last_size, stats.received, last_received_seq,
		stats.rejected, (" (%s)" % stats.last_error) if stats.last_error != "" else "", _pending.size()]
