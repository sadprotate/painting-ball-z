## Real-EOS voice capability probe with a single identity (Batch 03 Task 03).
## Creates a lobby with an RTC voice room using manual audio input and output, waits for the room
## connection, sends synthetic audio frames, exercises sending/receiving toggles and the lobby hard
## mute, then destroys the lobby. Receiving another participant's audio needs a second identity
## (HUMAN TEST). Run: godot --headless --path . res://tests/probes/eos_voice_probe.tscn -- --profile=dev1
## Exit 0 = every check passed.
extends Node

var _failures := 0
var _room_events: Array = []
var _render_frames := 0
var _participant_events := 0
var _input_states: Array = []
## --echo: join the room with EOS echo mode (the voice server returns this identity's own audio),
## a real EOS send -> server -> receive round trip with one identity.
var _echo := OS.get_cmdline_user_args().has("--echo")
## --early: register the before-render notification right after the lobby is created, before its
## RTC room is connected (what MFT did until round 3).
var _early := OS.get_cmdline_user_args().has("--early")
var _early_id := -1
## --rate=N: sample rate of the synthetic frames (default 48000; Godot often mixes at 44100).
var _rate := 48000
var _echo_frames := 0
var _echo_samples := 0
var _echo_peak := 0
var _echo_info := ""
var _render_threads := {}
var _echo_mutex := Mutex.new()


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rate="):
			_rate = int(arg.trim_prefix("--rate="))
	if not await _wait(func() -> bool: return Online.is_ready() or Online.provider.status == NetworkProvider.Status.FAILED, 60):
		return _finish()
	_check("signed in", Online.is_ready(), Online.provider.status_message)
	if not Online.is_ready():
		return _finish()
	var provider: Node = Online.provider
	var me := Online.local_user_id()
	IEOS.lobby_interface_rtc_room_connection_changed_callback.connect(func(d: Dictionary) -> void:
		_room_events.append(d)
		print("PROBE info: RTC room connection changed: connected=%s reason=%s" % [d.get("is_connected"), EOS.result_str(int(d.get("disconnect_reason", 0)))]))
	var code := LobbyCode.generate(6)
	var created: Dictionary = await provider._eos_call("Voice lobby creation", IEOS.lobby_interface_create_lobby_callback,
		func(tag: int) -> void:
			var opts := EOS.Lobby.CreateLobbyOptions.new()
			opts.local_user_id = me
			opts.lobby_id = LobbyCode.lobby_id_for(code)
			opts.bucket_id = Product.game_name() + "-probe"
			opts.max_lobby_members = 2
			opts.permission_level = EOS.Lobby.LobbyPermissionLevel.JoinViaPresence
			opts.presence_enabled = false
			opts.allow_invites = false
			opts.enable_join_by_id = true
			opts.disable_host_migration = true
			opts.enable_rtc_room = true
			opts.local_rtc_options = {flags = EOS.RTC.JoinRoomFlags.EnableEcho if _echo else 0, use_manual_audio_input = true, use_manual_audio_output = true,
				local_audio_device_input_starts_muted = false}
			opts.client_data = tag
			EOS.Lobby.LobbyInterface.create_lobby(opts))
	_check("lobby with RTC room created", created.ok, str(created.get("error", "")))
	if not created.ok:
		return _finish()
	var lobby_id := str(created.lobby_id)
	var room: Dictionary = EOS.Lobby.LobbyInterface.get_rtc_room_name(provider._options(EOS.Lobby.GetRtcRoomNameOptions.new(), {lobby_id = lobby_id, local_user_id = me}))
	var room_name := str(room.get("rtc_room_name", ""))
	_check("RTC room name available", room_name != "", "result=%s" % EOS.result_str(int(room.get("result_code", -1))))
	if _early:
		var c0: Dictionary = EOS.Lobby.LobbyInterface.is_rtc_room_connected(provider._options(EOS.Lobby.IsRtcRoomConnectedOptions.new(), {lobby_id = lobby_id, local_user_id = me}))
		var early := EOS.RTCAudio.AddNotifyAudioBeforeRenderOptions.new()
		early.room_name = room_name
		early.unmixed_audio = true
		_early_id = EOS.RTCAudio.RTCAudioInterface.add_notify_audio_before_render(early)
		print("PROBE info: early before-render registration (room connected=%s): id %d" % [c0.get("is_connected"), _early_id])
	var connected := await _wait(func() -> bool:
		var c: Dictionary = EOS.Lobby.LobbyInterface.is_rtc_room_connected(provider._options(EOS.Lobby.IsRtcRoomConnectedOptions.new(), {lobby_id = lobby_id, local_user_id = me}))
		return bool(c.get("is_connected", false)), 20)
	_check("RTC room connected", connected, "events=%s" % str(_room_events))
	if connected and room_name != "":
		await _audio_checks(room_name, me, lobby_id)
	var destroyed: Dictionary = await provider._eos_call("Destroy probe lobby", IEOS.lobby_interface_destroy_lobby_callback,
		func(tag: int) -> void:
			EOS.Lobby.LobbyInterface.destroy_lobby(provider._options(EOS.Lobby.DestroyLobbyOptions.new(),
				{lobby_id = lobby_id, local_user_id = me, client_data = tag})))
	_check("lobby destroyed", destroyed.ok, str(destroyed.get("error", "")))
	_finish()


func _audio_checks(room_name: String, me: String, lobby_id: String) -> void:
	IEOS.rtc_audio_audio_before_render.connect(_on_render.bind(me))
	IEOS.rtc_audio_participant_updated.connect(func(d: Dictionary) -> void:
		_participant_events += 1
		print("PROBE info: participant updated speaking=%s status=%s self=%s" % [d.get("speaking"), d.get("audio_status"), d.get("participant_id") == me]))
	IEOS.rtc_audio_audio_input_state.connect(func(d: Dictionary) -> void: _input_states.append(int(d.get("status", -1))))
	var render_id := _early_id
	if not _early:
		var render := EOS.RTCAudio.AddNotifyAudioBeforeRenderOptions.new()
		render.room_name = room_name
		render.unmixed_audio = true
		render_id = EOS.RTCAudio.RTCAudioInterface.add_notify_audio_before_render(render)
		_check("before-render notification registered", render_id > 0, str(render_id))
	var upd := EOS.RTCAudio.AddNotifyParticipantUpdatedOptions.new()
	upd.room_name = room_name
	var upd_id := EOS.RTCAudio.RTCAudioInterface.add_notify_participant_updated(upd)
	var inp := EOS.RTCAudio.AddNotifyAudioInputStateOptions.new()
	inp.room_name = room_name
	var inp_id: int = IEOS.rtc_audio_interface_add_notify_audio_input_state(inp)
	# 2 s of a 220 Hz tone in 10 ms frames (mono int16 at --rate), paced in real time.
	var sent_ok := 0
	var last_error := ""
	var phase := 0.0
	var started := Time.get_ticks_msec()
	var per_chunk := _rate / 100
	for chunk in 200:
		var frames := PackedInt32Array()
		frames.resize(per_chunk)
		for i in per_chunk:
			frames[i] = int(sin(phase) * 6000.0)
			phase += TAU * 220.0 / float(_rate)
		var send := EOS.RTCAudio.SendAudioOptions.new()
		send.room_name = room_name
		send.frames = frames
		send.sample_rate = _rate
		var res := EOS.RTCAudio.RTCAudioInterface.send_audio(send)
		if res == EOS.Result.Success:
			sent_ok += 1
		else:
			last_error = EOS.result_str(res)
		while Time.get_ticks_msec() - started < (chunk + 1) * 10:
			await get_tree().process_frame
	_check("manual audio frames accepted", sent_ok == 200, "%d/200 ok, last error %s" % [sent_ok, last_error])
	if _echo:
		await get_tree().create_timer(1.5).timeout
		_echo_mutex.lock()
		var echoed := _echo_frames
		var peak := _echo_peak
		var info := _echo_info
		var threads := _render_threads.keys()
		_echo_mutex.unlock()
		print("PROBE info: sent at %d Hz" % _rate)
		print("PROBE info: echo buffers %d, samples %d, first buffer %s, peak %d, callback threads %s (main %d)" % [echoed, _echo_samples, info, peak, str(threads), OS.get_main_thread_id()])
		_check("EOS echo: own audio returned through the voice server", echoed >= 100, "%d buffers" % echoed)
		_check("EOS echo: returned audio is not silent", peak > 1000, "peak %d" % peak)
	print("PROBE info: own before-render frames while alone: %d; participant updates: %d; input states: %s" % [_render_frames, _participant_events, str(_input_states)])
	var sending := await _rtc_audio_call(IEOS.rtc_audio_interface_update_sending_callback, func() -> void:
		var o := EOS.RTCAudio.UpdateSendingOptions.new()
		o.room_name = room_name
		o.audio_status = EOS.RTCAudio.AudioStatus.Disabled
		EOS.RTCAudio.RTCAudioInterface.update_sending(o))
	_check("update_sending(disabled) succeeds", sending.get("result_code") == EOS.Result.Success, EOS.result_str(int(sending.get("result_code", -1))))
	var sending_on := await _rtc_audio_call(IEOS.rtc_audio_interface_update_sending_callback, func() -> void:
		var o := EOS.RTCAudio.UpdateSendingOptions.new()
		o.room_name = room_name
		o.audio_status = EOS.RTCAudio.AudioStatus.Enabled
		EOS.RTCAudio.RTCAudioInterface.update_sending(o))
	_check("update_sending(enabled) succeeds", sending_on.get("result_code") == EOS.Result.Success, EOS.result_str(int(sending_on.get("result_code", -1))))
	# 44.1 kHz frames (Godot's mix rate when the device runs at 44.1 kHz).
	var f441 := PackedInt32Array()
	f441.resize(441)
	var send441 := EOS.RTCAudio.SendAudioOptions.new()
	send441.room_name = room_name
	send441.frames = f441
	send441.sample_rate = 44100
	print("PROBE info: send_audio at 44100 Hz -> %s" % EOS.result_str(EOS.RTCAudio.RTCAudioInterface.send_audio(send441)))
	var mute: Dictionary = await Online.provider._eos_call("Hard mute", IEOS.lobby_interface_hard_mute_member_callback,
		func(tag: int) -> void:
			var o := EOS.Lobby.HardMuteMemberOptions.new()
			o.lobby_id = lobby_id
			o.target_user_id = me
			o.hard_mute = true
			o.client_data = tag
			EOS.Lobby.LobbyInterface.hard_mute_member(o))
	print("PROBE info: hard mute on self (owner) -> %s" % EOS.result_str(int(mute.get("result_code", -1))))
	print("PROBE info: input device count (EOS) = %d, output = %d" % [
		EOS.RTCAudio.RTCAudioInterface.get_input_devices_count(), EOS.RTCAudio.RTCAudioInterface.get_output_devices_count()])
	print("PROBE info: Godot input devices %s; output devices %s; mix rate %d" % [
		str(AudioServer.get_input_device_list()), str(AudioServer.get_output_device_list()), int(AudioServer.get_mix_rate())])
	EOS.RTCAudio.RTCAudioInterface.remove_notify_audio_before_render(render_id)
	EOS.RTCAudio.RTCAudioInterface.remove_notify_participant_updated(upd_id)
	IEOS.rtc_audio_interface_remove_notify_audio_input_state(inp_id)


## May run on an EOS audio thread: counters only, under a mutex.
func _on_render(d: Dictionary, me: String) -> void:
	_echo_mutex.lock()
	_render_frames += 1
	_render_threads[OS.get_thread_caller_id()] = true
	var buffer: Variant = d.get("buffer")
	if str(d.get("participant_id", "")) == me and typeof(buffer) == TYPE_DICTIONARY:
		_echo_frames += 1
		var frames: Array = buffer.get("frames", [])
		_echo_samples += frames.size()
		if _echo_info == "":
			_echo_info = "frames=%d frames_count=%s rate=%s channels=%s room_match=%s" % [frames.size(), buffer.get("frames_count"), buffer.get("sample_rate"), buffer.get("channels"), d.get("room_name", "") != ""]
		for v in frames:
			_echo_peak = maxi(_echo_peak, absi(int(v)))
	_echo_mutex.unlock()


func _rtc_audio_call(callback: Signal, invoke: Callable) -> Dictionary:
	var box := [{}]
	var handler := func(d: Dictionary) -> void: box[0] = d
	callback.connect(handler)
	invoke.call()
	await _wait(func() -> bool: return not box[0].is_empty(), 10)
	callback.disconnect(handler)
	return box[0]


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("PROBE %s: %s%s" % ["PASS" if ok else "FAIL", label, "" if ok or detail == "" else " (%s)" % detail])


func _wait(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true


func _finish() -> void:
	print("PROBE RESULT: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
