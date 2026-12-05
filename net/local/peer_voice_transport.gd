class_name PeerVoiceTransport
extends VoiceTransport
## Development-only voice transport for the local ENet provider (--provider=enet): raw int16
## frames (packed 2 bytes per sample: a 10 ms frame at 48 kHz is 960 bytes, under the ENet MTU)
## over the session's SceneMultiplayer peer, relayed by the host (server_relay is off).
## Lets several local instances exercise capture, routing, playback, mutes and moderation
## without EOS. Uncompressed (~0.77 Mbit/s per speaker at 48 kHz) — acceptable on 127.0.0.1 only; it is
## never used with EOS and is not evidence that EOS voice works. Lives at /root/Voice/Transport
## on every peer (RPC path). The host drops frames of globally muted players (set_admin_mute).

var _muted: Dictionary = {}  # host: user_id -> true
var _receiving_off: Dictionary = {}
var _rx: Dictionary = {}  # user_id -> frames received (diagnostics)


func transport_name() -> String:
	return "LOCAL P2P (dev only)"


func start() -> void:
	_muted.clear()
	_receiving_off.clear()
	_set_state(State.CONNECTED, "Connected (development transport).")


func stop() -> void:
	_muted.clear()
	_receiving_off.clear()
	_rx.clear()
	super.stop()


func send_frames(frames: PackedInt32Array, sample_rate: int) -> void:
	if state != State.CONNECTED or not Session.is_in_session() or not Session.link_up():
		return
	stats.frames_sent += 1
	var data := pack_frames(frames)
	if Session.is_host:
		_relay(Session.local_user_id(), data, sample_rate, 0)
	else:
		_rpc_frames.rpc_id(1, data, sample_rate)


## int16 samples (in an int32 array, the VoiceTransport contract) -> 2 bytes per sample.
static func pack_frames(frames: PackedInt32Array) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(frames.size() * 2)
	for i in frames.size():
		data.encode_s16(i * 2, clampi(frames[i], -32768, 32767))
	return data


static func unpack_frames(data: PackedByteArray) -> PackedInt32Array:
	var frames := PackedInt32Array()
	frames.resize(data.size() / 2)
	for i in frames.size():
		frames[i] = data.decode_s16(i * 2)
	return frames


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
func _rpc_frames(data: PackedByteArray, sample_rate: int) -> void:
	if not Session.is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	var user_id := Session.user_for_peer(sender)
	if user_id == "" or data.size() > 4096 or data.is_empty() or data.size() % 2 != 0 \
			or sample_rate < 8000 or sample_rate > 96000:
		return  # B06-V07: 16-bit mono at a sane rate only (a bad rate sized every client's buffer)
	_relay(user_id, data, sample_rate, sender)
	_deliver(user_id, data, sample_rate)


func _relay(user_id: String, data: PackedByteArray, sample_rate: int, except_peer: int) -> void:
	if _muted.has(user_id):
		return
	for peer_id in multiplayer.get_peers():
		if peer_id != except_peer:
			_rpc_deliver.rpc_id(peer_id, user_id, data, sample_rate)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_deliver(user_id: String, data: PackedByteArray, sample_rate: int) -> void:
	_deliver(user_id, data, sample_rate)


func _deliver(user_id: String, data: PackedByteArray, sample_rate: int) -> void:
	if state != State.CONNECTED or user_id == Session.local_user_id() or _receiving_off.has(user_id):
		return
	if Session.is_host and _muted.has(user_id):
		return
	stats.frames_received += 1
	_rx[user_id] = int(_rx.get(user_id, 0)) + 1
	frames_received.emit(user_id, unpack_frames(data), sample_rate)


func participant_summary(user_id: String) -> String:
	return "dev transport: rx %d" % int(_rx.get(user_id, 0))
