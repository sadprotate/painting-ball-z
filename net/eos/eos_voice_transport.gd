class_name EOSVoiceTransport
extends VoiceTransport
## EOS voice: the lobby's RTC room with manual audio input and output (communication.md "Voice
## architecture"). The lobby is created/joined with enable_rtc_room and local_rtc_options
## {use_manual_audio_input, use_manual_audio_output} (EOSProvider), so EOS joins the room with the
## lobby, never opens audio devices and never plays anything: MFT sends its own 10 ms frames and
## renders every participant's decoded PCM itself (audio_before_render, unmixed).
## EOS may deliver audio callbacks off the main thread: they are only queued under a mutex and
## emitted from _process. Provider-specific: the only voice code that calls EOS.

const CONNECT_TIMEOUT_SEC := 20.0
const MAX_QUEUE := 400  # ~0.5 s per participant for eight participants

var _lobby_id := ""
var _room := ""
var _local_user := ""
var _render_id := -1
var _mutex := Mutex.new()
var _queue: Array = []
var _send_opts: EOS.RTCAudio.SendAudioOptions
var _connect_deadline := 0
var _receiving_off: Dictionary = {}


func transport_name() -> String:
	return "EOS RTC"


func _ready() -> void:
	IEOS.lobby_interface_rtc_room_connection_changed_callback.connect(_on_room_connection)
	IEOS.rtc_audio_audio_before_render.connect(_on_before_render)


func start() -> void:
	stop()
	_lobby_id = Online.provider.current_lobby_id()
	_local_user = Online.local_user_id()
	if _lobby_id == "":
		_set_state(State.FAILED, "No lobby; voice is unavailable.")
		return
	var room: Dictionary = EOS.Lobby.LobbyInterface.get_rtc_room_name(_lobby_opts(EOS.Lobby.GetRtcRoomNameOptions.new()))
	_room = str(room.get("rtc_room_name", ""))
	if _room == "":
		_set_state(State.FAILED, "This lobby has no voice room (%s)." % EOS.result_str(int(room.get("result_code", -1))))
		return
	var render := EOS.RTCAudio.AddNotifyAudioBeforeRenderOptions.new()
	render.local_user_id = _local_user
	render.room_name = _room
	render.unmixed_audio = true
	_render_id = EOS.RTCAudio.RTCAudioInterface.add_notify_audio_before_render(render)
	_send_opts = EOS.RTCAudio.SendAudioOptions.new()
	_send_opts.local_user_id = _local_user
	_send_opts.room_name = _room
	_send_opts.channels = 1
	_connect_deadline = Time.get_ticks_msec() + int(CONNECT_TIMEOUT_SEC * 1000.0)
	_set_state(State.CONNECTING, "Connecting to the voice channel.")
	_check_connected()


func stop() -> void:
	if _render_id > 0:
		EOS.RTCAudio.RTCAudioInterface.remove_notify_audio_before_render(_render_id)
	_render_id = -1
	_mutex.lock()
	_queue.clear()
	_mutex.unlock()
	_receiving_off.clear()
	_room = ""
	_lobby_id = ""
	_connect_deadline = 0
	super.stop()


func send_frames(frames: PackedInt32Array, sample_rate: int) -> void:
	if state != State.CONNECTED:
		return
	_send_opts.frames = frames
	_send_opts.sample_rate = sample_rate
	var result := EOS.RTCAudio.RTCAudioInterface.send_audio(_send_opts)
	if result == EOS.Result.Success:
		stats.frames_sent += 1
	else:
		stats.send_errors += 1
		if stats.send_errors % 200 == 1:
			AppLog.warn("voice", "Sending voice failed: %s." % EOS.result_str(result))


func set_receiving(user_id: String, enabled: bool) -> void:
	if _room == "" or user_id == "" or user_id == _local_user:
		return
	if enabled == not _receiving_off.has(user_id):
		return
	if enabled:
		_receiving_off.erase(user_id)
	else:
		_receiving_off[user_id] = true
	var o := EOS.RTCAudio.UpdateReceivingOptions.new()
	o.local_user_id = _local_user
	o.room_name = _room
	o.participant_id = user_id
	o.audio_enabled = enabled
	EOS.RTCAudio.RTCAudioInterface.update_receiving(o)


func set_admin_mute(user_id: String, muted: bool) -> void:
	if _lobby_id == "" or user_id == "":
		return
	var o := EOS.Lobby.HardMuteMemberOptions.new()
	o.local_user_id = _local_user
	o.lobby_id = _lobby_id
	o.target_user_id = user_id
	o.hard_mute = muted
	var handler := func(data: Dictionary) -> void:
		AppLog.info("voice", "EOS hard mute %s: %s." % ["on" if muted else "off", EOS.result_str(int(data.get("result_code", -1)))])
	IEOS.lobby_interface_hard_mute_member_callback.connect(handler, CONNECT_ONE_SHOT)
	EOS.Lobby.LobbyInterface.hard_mute_member(o)


func _process(_delta: float) -> void:
	if state == State.CONNECTING:
		_check_connected()
		if state == State.CONNECTING and Time.get_ticks_msec() > _connect_deadline:
			_set_state(State.FAILED, "The voice channel did not connect within %d s." % int(CONNECT_TIMEOUT_SEC))
	_mutex.lock()
	var pending := _queue
	_queue = []
	_mutex.unlock()
	for item: Array in pending:
		stats.frames_received += 1
		frames_received.emit(item[0], item[1], item[2])


func _check_connected() -> void:
	var c: Dictionary = EOS.Lobby.LobbyInterface.is_rtc_room_connected(_lobby_opts(EOS.Lobby.IsRtcRoomConnectedOptions.new()))
	if bool(c.get("is_connected", false)):
		_set_state(State.CONNECTED, "Connected to the voice channel.")


func _on_room_connection(data: Dictionary) -> void:
	if _lobby_id == "" or str(data.get("lobby_id", "")) != _lobby_id:
		return
	if bool(data.get("is_connected", false)):
		_set_state(State.CONNECTED, "Connected to the voice channel.")
	elif state != State.OFF:
		_set_state(State.CONNECTING, "Voice channel interrupted (%s); reconnecting." % EOS.result_str(int(data.get("disconnect_reason", 0))))
		_connect_deadline = Time.get_ticks_msec() + int(CONNECT_TIMEOUT_SEC * 1000.0)


## Possibly called on an EOS audio thread: copy and queue only.
func _on_before_render(data: Dictionary) -> void:
	var buffer: Variant = data.get("buffer")
	if typeof(buffer) != TYPE_DICTIONARY or str(data.get("room_name", "")) != _room:
		return
	var participant := str(data.get("participant_id", ""))
	if participant == "" or participant == _local_user:
		return
	var frames := PackedInt32Array(buffer.get("frames", []))
	var channels := int(buffer.get("channels", 1))
	if channels > 1:
		var mono := PackedInt32Array()
		mono.resize(frames.size() / channels)
		for i in mono.size():
			mono[i] = frames[i * channels]
		frames = mono
	_mutex.lock()
	if _queue.size() < MAX_QUEUE:
		_queue.append([participant, frames, int(buffer.get("sample_rate", 48000))])
	_mutex.unlock()


func _lobby_opts(opts: Object) -> Object:
	opts.set("local_user_id", _local_user)
	opts.set("lobby_id", _lobby_id)
	return opts
