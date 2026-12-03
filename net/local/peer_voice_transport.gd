class_name PeerVoiceTransport
extends VoiceTransport
## Development-only voice transport for the local ENet provider (--provider=enet): raw int16
## frames over the session's SceneMultiplayer peer, relayed by the host (server_relay is off).
## Lets several local instances exercise capture, routing, playback, mutes and moderation
## without EOS. Uncompressed (~0.7 Mbit/s per speaker) — acceptable on 127.0.0.1 only; it is
## never used with EOS and is not evidence that EOS voice works. Lives at /root/Voice/Transport
## on every peer (RPC path). The host drops frames of globally muted players (set_admin_mute).

var _muted: Dictionary = {}  # host: user_id -> true
var _receiving_off: Dictionary = {}


func transport_name() -> String:
	return "LOCAL P2P (dev only)"


func start() -> void:
	_muted.clear()
	_receiving_off.clear()
	_set_state(State.CONNECTED, "Connected (development transport).")


func stop() -> void:
	_muted.clear()
	_receiving_off.clear()
	super.stop()


func send_frames(frames: PackedInt32Array, sample_rate: int) -> void:
	if state != State.CONNECTED or not Session.is_in_session():
		return
	stats.frames_sent += 1
	if Session.is_host:
		_relay(Session.local_user_id(), frames, sample_rate, 0)
	else:
		_rpc_frames.rpc_id(1, frames, sample_rate)


func set_receiving(user_id: String, enabled: bool) -> void:
	if enabled:
		_receiving_off.erase(user_id)
	else:
		_receiving_off[user_id] = true


func set_admin_mute(user_id: String, muted: bool) -> void:
	if muted:
		_muted[user_id] = true
	else:
		_muted.erase(user_id)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _rpc_frames(frames: PackedInt32Array, sample_rate: int) -> void:
	if not Session.is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	var user_id := Session.user_for_peer(sender)
	if user_id == "" or frames.size() > 2048:
		return
	_relay(user_id, frames, sample_rate, sender)
	_deliver(user_id, frames, sample_rate)


func _relay(user_id: String, frames: PackedInt32Array, sample_rate: int, except_peer: int) -> void:
	if _muted.has(user_id):
		return
	for peer_id in multiplayer.get_peers():
		if peer_id != except_peer:
			_rpc_deliver.rpc_id(peer_id, user_id, frames, sample_rate)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_deliver(user_id: String, frames: PackedInt32Array, sample_rate: int) -> void:
	_deliver(user_id, frames, sample_rate)


func _deliver(user_id: String, frames: PackedInt32Array, sample_rate: int) -> void:
	if state != State.CONNECTED or user_id == Session.local_user_id() or _receiving_off.has(user_id):
		return
	if Session.is_host and _muted.has(user_id):
		return
	stats.frames_received += 1
	frames_received.emit(user_id, frames, sample_rate)
