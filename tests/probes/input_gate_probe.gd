## Input gating check with the real app (windowed; mouse capture needs a window):
##   godot --path . res://tests/probes/input_gate_probe.tscn -- --profile=dev7 --provider=enet
## Hosts alone, starts the match, holds "move_forward" and checks: the character walks while the
## cursor is captured; opening the escape menu releases the cursor and stops movement at once
## (no stuck input) while the world keeps running; closing it resumes; a focused text field
## blocks movement; the HUD crosshair hides while blocked; reading a sign opens its panel (cursor
## released, input blocked) and the interact key or Escape closes it without opening the escape
## menu. Exit 0 = PASS.
extends Node

var _failures := PackedStringArray()


func _ready() -> void:
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 3600.0}  # PBZ-051: play at once (developer test timings)
	Settings.set_value("voice", "consent", "granted")  # no microphone notice dialog in the probe
	get_window().grab_focus()
	add_child(load("res://ui/app.tscn").instantiate())
	await _wait(1.5)
	Session.host_lobby({name = "Input probe", public = false, capacity = 2, late_join = false})
	await _wait(1.5)
	Session.set_ready(true)
	await _wait(0.3)
	MatchSetup.solo_cli = true  # PBZ-177: this probe starts alone (development-only solo start)
	Session.match_scene_override = "res://tests/fixtures/test_map/test_map.tscn"  # PBZ-176: the sign checks need the test map
	Session.start_match()
	var deadline := Time.get_ticks_msec() + 15000
	while Session.state != Session.State.ACTIVE and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await _wait(1.0)
	var me := WorldSync.local_player()
	_check(me != null, "local player spawned")
	if me == null:
		_finish()
		return
	_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "cursor captured in match (window focus needed)")
	Input.action_press(&"move_forward")
	await _wait(0.6)
	_check(me.horizontal_speed() > 3.0, "walks while captured (%.2f m/s)" % me.horizontal_speed())

	_press(&"pause_menu")
	await _wait(0.15)
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "escape menu releases the cursor")
	_check(not App.instance.gameplay_input_allowed(), "gameplay input blocked by the menu")
	await _wait(0.4)
	_check(me.horizontal_speed() < 0.1, "movement stops under the menu (%.2f m/s)" % me.horizontal_speed())
	var frames := Engine.get_physics_frames()
	await _wait(0.3)
	_check(Engine.get_physics_frames() > frames and not get_tree().paused, "world keeps running")
	_check(not _hud_crosshair_visible(), "crosshair hidden under the menu")

	_press(&"pause_menu")
	await _wait(0.6)
	_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "closing the menu captures again")
	_check(me.horizontal_speed() > 3.0, "held key acts again after resume (%.2f m/s)" % me.horizontal_speed())

	var field := LineEdit.new()
	App.instance.overlay_layer().add_child(field)
	field.grab_focus()
	await _wait(0.4)
	_check(me.horizontal_speed() < 0.1, "focused text field blocks movement (%.2f m/s)" % me.horizontal_speed())
	field.queue_free()
	await _wait(0.6)

	# In-match text chat (Batch 03): Enter opens, blocks input, Enter sends, Escape cancels.
	var chat := App.instance.hud().chat
	_check(chat != null and me.horizontal_speed() > 3.0, "walking again before opening chat")
	_press(&"chat_open")
	await _wait(0.4)
	_check(chat.is_open and not App.instance.gameplay_input_allowed(), "Enter opens chat and blocks gameplay input")
	_check(me.horizontal_speed() < 0.1 and not _hud_crosshair_visible(), "no movement or crosshair while typing")
	# Visibility (playtest round 2, correction 01): the input field and the history are drawn
	# inside the window, opaque, not only focused.
	_check(_on_screen(chat._field) and _on_screen(chat._log) and chat.modulate.a > 0.99,
			"open chat input and history are visible on screen (field %s, window %s)" % [chat._field.get_global_rect(), chat.get_viewport_rect()])
	await _type_text("hi")
	await _wait(0.1)
	_check(chat._field.text == "hi" and chat._field.has_focus(), "typed text appears in the visible field ('%s')" % chat._field.text)
	var before := Session.chat_history.size()
	chat._field.text = "gate probe message"
	chat._field.text_submitted.emit(chat._field.text)
	await _wait(0.6)
	_check(Session.chat_history.size() == before + 1 and Session.chat_history[-1].text == "gate probe message", "Enter sends the message")
	_check(not chat.is_open and App.instance.gameplay_input_allowed() and me.horizontal_speed() > 3.0, "sending closes chat and restores input")
	_check(chat._log.get_parsed_text().contains("gate probe message") and _on_screen(chat._log) and chat.modulate.a > 0.9,
			"sent message shown in the HUD history")
	chat._idle = ChatPanel.VISIBLE_SECONDS + ChatPanel.FADE_SECONDS + 1.0
	await _wait(0.1)
	_check(chat.modulate.a < 0.01, "inactive history fades out (alpha %.2f)" % chat.modulate.a)
	_press(&"chat_open")
	await _wait(0.3)
	_check(chat.is_open and chat.modulate.a > 0.99 and chat._log.get_parsed_text().contains("gate probe message"),
			"reopening shows the recent history")
	_press(&"pause_menu")
	await _wait(0.4)
	_check(not chat.is_open and App.instance._escape_menu == null and App.instance.gameplay_input_allowed(), "Escape closes chat without opening the menu")
	Input.action_release(&"move_forward")
	await _wait(0.3)

	# PBZ-123 (NET-13): the Painting Ball Z actions under chat. While the field has focus nothing
	# fires, dodges or reloads; a fire key held through chat waits for its release; then all three
	# work again.
	var reloads := [0]
	Markers.local_reload.connect(func(_seq: int, _duration: float) -> void: reloads[0] += 1)
	Input.action_press(&"fire")
	await _wait(0.3)
	Input.action_release(&"fire")
	await _wait(0.2)
	var fired := Markers.local_fired
	_check(fired > 0, "fire works with gameplay input free (%d shots)" % fired)
	var dodges := me.dodge_count
	_press(&"chat_open")
	await _wait(0.2)
	Input.action_press(&"fire")
	_press(&"dodge")
	_press(&"reload")
	await _wait(0.4)
	_check(chat.is_open and Markers.local_fired == fired and me.dodge_count == dodges and reloads[0] == 0,
			"typing in chat: no shot, dodge or reload (shots %d, dodges %d, reloads %d)" % [Markers.local_fired - fired, me.dodge_count - dodges, reloads[0]])
	_press(&"pause_menu")
	await _wait(0.4)
	_check(not chat.is_open and App.instance.gameplay_input_allowed() and Markers.local_fired == fired,
			"a fire key held through chat waits for its release (shots %d)" % (Markers.local_fired - fired))
	Input.action_release(&"fire")
	await _wait(0.1)
	Input.action_press(&"fire")
	await _wait(0.3)
	Input.action_release(&"fire")
	_press(&"reload")
	await _wait(0.2)
	_press(&"dodge")
	await _wait(0.3)
	_check(Markers.local_fired > fired and reloads[0] >= 1 and me.dodge_count != dodges,
			"after chat: fire, reload and dodge work again (shots %d, reloads %d, dodges %d)" % [Markers.local_fired - fired, reloads[0], me.dodge_count - dodges])
	await _wait(0.3)

	# Push-to-talk (Batch 03): transmits only while held with gameplay input free; typing in chat
	# or opening a menu never transmits and releases a held key (no stuck transmission).
	if Product.voice_enabled():  # PBZ-009: no voice in Painting Ball Z; kept for builds that enable it
		Voice.set_mode(Voice.Mode.PUSH_TO_TALK)
		await _ensure_window_focus()
		_key(KEY_T, true)
		await _wait(0.1)
		# Push-to-talk listens only while the window has OS focus (App.voice_keys_allowed); a probe
		# window started behind another application reports it here instead of a false gate failure.
		_check(Voice._ptt_held(), "push-to-talk key held arms transmission (window focused: %s)" % get_window().has_focus())
		_key(KEY_T, false)
		await _wait(0.1)
		_check(not Voice._ptt_held(), "releasing push-to-talk stops")
		_press(&"chat_open")
		await _wait(0.2)
		_key(KEY_T, true)
		await _wait(0.1)
		_check(not Voice._ptt_held(), "typing T in chat does not transmit")
		_key(KEY_T, false)
		_press(&"pause_menu")
		await _wait(0.3)
		_key(KEY_T, true)
		await _wait(0.1)
		_check(Voice._ptt_held(), "push-to-talk works again after chat (window focused: %s)" % get_window().has_focus())
		_press(&"pause_menu")
		await _wait(0.3)
		_check(App.instance._escape_menu != null and not Voice._ptt_held(), "opening the menu releases a held push-to-talk")
		_key(KEY_T, false)
		_press(&"pause_menu")
		await _wait(0.3)
		Voice.set_mode(Voice.Mode.VOICE_ACTIVATION)
		await _outgoing_voice_checks()

	# Readable sign (arena start sign at (4, 0, -10.5), facing +Z).
	WorldSync.teleport_player(me.user_id, Vector3(4.0, 0.05, -8.8), 0.0)
	me.pitch = deg_to_rad(-5.0)
	await _wait(0.4)
	_check(me.interaction_prompt == "Read sign", "sign prompt in view ('%s')" % me.interaction_prompt)
	_press(&"interact")
	await _wait(0.3)
	_check(ReadablePanel.is_open(), "interact opens the sign panel")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not App.instance.gameplay_input_allowed(), "sign panel releases the cursor and blocks input")
	_press(&"interact")
	await _wait(0.5)
	_check(not ReadablePanel.is_open(), "interact closes the panel (and does not reopen it)")
	_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "cursor captured after closing")
	_press(&"interact")
	await _wait(0.3)
	_press(&"pause_menu")
	await _wait(0.4)
	_check(not ReadablePanel.is_open() and App.instance.gameplay_input_allowed(), "escape closes the panel without opening the menu")

	# Player Stats & Management (Batch 03 Task 25): Tab opens, blocks gameplay, Tab/Escape close.
	WorldSync.teleport_player(me.user_id, Vector3(12.0, 0.05, 2.0), PI / 2.0)
	await _wait(0.3)
	Input.action_press(&"move_forward")
	await _wait(0.4)
	_key(KEY_TAB, true)
	_key(KEY_TAB, false)
	await _wait(0.4)
	_check(App.instance._player_panel != null and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Tab opens Player Management and releases the cursor")
	_check(me.horizontal_speed() < 0.1 and not App.instance.gameplay_input_allowed(), "no movement while Player Management is open (%.2f m/s)" % me.horizontal_speed())
	_key(KEY_TAB, true)
	_key(KEY_TAB, false)
	await _wait(0.4)
	_check(App.instance._player_panel == null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and me.horizontal_speed() > 3.0, "Tab closes it and input returns")
	_key(KEY_TAB, true)
	_key(KEY_TAB, false)
	await _wait(0.3)
	_press(&"pause_menu")
	await _wait(0.4)
	_check(App.instance._player_panel == null and App.instance._escape_menu == null and App.instance.gameplay_input_allowed(), "Escape closes it without opening the menu")
	Input.action_release(&"move_forward")
	_press(&"pause_menu")
	await _wait(0.4)
	(App.instance._escape_menu.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text.begins_with("Players"))[0] as Button).pressed.emit()
	await _wait(0.3)
	_check(App.instance._player_panel != null and App.instance._escape_menu == null, "Escape menu Players button opens it")
	App.instance._player_panel.close()
	await _wait(0.2)
	await _settings_window_checks()
	_finish()


## Settings window (playtest round 2, correction 03; Batch 05): the same window rectangle on every
## category, while capturing a binding and during the microphone test, inside the screen, footer
## buttons visible, content scrollable.
func _settings_window_checks() -> void:
	App.instance.open_settings()
	await _wait(0.3)
	var panel: SettingsPanel = App.instance._settings
	var rects := {}
	for c in Settings.visible_categories():
		panel.show_category(c.id)
		await _wait(0.1)
		rects[c.id] = panel._window.get_global_rect()
	panel.show_category("keybinds")
	await _wait(0.1)
	var page := panel._page.find_children("*", "VBoxContainer", true, false).filter(func(n: Node) -> bool: return n is BindingsPage)
	if not page.is_empty():
		(page[0] as BindingsPage)._start_capture(&"jump", 0)
		await _wait(0.15)
		rects["capturing"] = panel._window.get_global_rect()
		(page[0] as BindingsPage)._end_capture()
	_check(Product.voice_enabled() or not panel._tabs.has("voice"), "no Voice tab while voice is disabled (PBZ-009)")
	if Product.voice_enabled():  # PBZ-009: no microphone test without voice
		panel.show_category("voice")
		Voice.set_mic_test(true)
		await _wait(0.15)
		rects["test"] = panel._window.get_global_rect()
		Voice.set_mic_test(false)
	panel.show_category("audio")
	await _wait(0.15)
	rects["audio again"] = panel._window.get_global_rect()
	var audio: Rect2 = rects.audio
	_check(rects.values().all(func(r: Rect2) -> bool: return r.is_equal_approx(audio)) and panel.get_viewport_rect().encloses(audio),
			"settings window keeps its size on every category and fits the screen (%s; screen %s)" % [
				", ".join(rects.keys().map(func(k: String) -> String: return "%s %s" % [k, rects[k]])), panel.get_viewport_rect().size])
	for text in ["Back", "Save Settings", "Reset Defaults", "Reset All Settings"]:
		var found := panel.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == text)
		_check(found.size() == 1 and _on_screen(found[0]), "settings footer button '%s' visible on screen" % text)
	if Product.voice_enabled():  # PBZ-009: the Voice page only says that voice is disabled
		panel.show_category("voice")
		await _wait(0.15)
		panel._scroll.scroll_vertical = 100000
		await _wait(0.15)
		_check(panel._scroll.scroll_vertical > 0 and _on_screen(panel._calibration_label), "Voice page scrolls to its last rows (%d px)" % panel._scroll.scroll_vertical)
	await _settings_feedback_checks(panel)
	panel._close()
	await _wait(0.2)


func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)
	var release := InputEventAction.new()
	release.action = action
	Input.parse_input_event(release)


func _key(physical: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = physical
	event.keycode = physical
	event.unicode = 116 if physical == KEY_T else 0
	event.pressed = pressed
	Input.parse_input_event(event)


func _hud_crosshair_visible() -> bool:
	var hud := App.instance.hud()
	return hud != null and hud._crosshair.visible


## Outgoing voice path (playtest round 2, correction 02): the real microphone is paused and loud
## synthetic 10 ms chunks go through the real capture signal, Voice gate and development
## transport; the transport's sent-frame counter is what actually leaves for the network.
func _outgoing_voice_checks() -> void:
	var mic := Voice.mic
	mic.set_process(false)
	var loud := PackedVector2Array()
	loud.resize(mic.chunk_frames)
	for i in loud.size():
		var v := 0.3 * sin(TAU * 300.0 * i / float(mic.sample_rate))
		loud[i] = Vector2(v, v)
	var silent := PackedVector2Array()
	silent.resize(mic.chunk_frames)
	var hud := App.instance.hud()
	_check(Voice.transport != null and Voice.transport.is_connected_to_channel(), "voice channel connected (development transport)")
	Voice.set_mode(Voice.Mode.PUSH_TO_TALK)
	var base := _frames_sent()
	_feed(loud, 20)
	# The HUD voice line may still say "Microphone problem" (real device paused or silent on the
	# test PC); it must never say "Transmitting" here.
	_check(_frames_sent() == base and not Voice.transmitting and mic.last_level_db > -20.0 and not hud._voice_text().begins_with("Transmitting") \
			and Voice.transmission_status().begins_with("Not transmitting (hold"),
			"push-to-talk: loud input reaches the meter (%.0f dB) but sends nothing without the key (%d frames, HUD '%s', '%s')" % [
				mic.last_level_db, _frames_sent() - base, hud._voice_text(), Voice.transmission_status()])
	_key(KEY_T, true)
	await _wait(0.1)
	_feed(loud, 20)
	_check(_frames_sent() >= base + 20 and Voice.transmitting and hud._voice_text() == "Transmitting" \
			and Voice.transmission_status() == "Transmitting to the session", "push-to-talk: holding the key sends (%d frames)" % (_frames_sent() - base))
	_key(KEY_T, false)
	await _wait(0.1)
	base = _frames_sent()
	_feed(loud, 10)
	_check(_frames_sent() == base and not Voice.transmitting and not hud._voice_text().begins_with("Transmitting"),
			"push-to-talk: releasing the key stops sending (%d frames, HUD '%s')" % [_frames_sent() - base, hud._voice_text()])
	_key(KEY_T, true)
	await _wait(0.1)
	_feed(loud, 5)
	_press(&"pause_menu")
	await _wait(0.3)
	base = _frames_sent()
	_feed(loud, 10)
	_check(_frames_sent() == base and not Voice.transmitting, "push-to-talk: opening the menu while held stops sending")
	_press(&"pause_menu")
	await _wait(0.3)
	_feed(loud, 10)
	_check(_frames_sent() == base, "push-to-talk: a key still held after the menu needs a new press")
	_key(KEY_T, false)
	await _wait(0.1)
	_key(KEY_T, true)
	await _wait(0.1)
	_feed(loud, 5)
	Voice.set_mode(Voice.Mode.OFF)
	_check(not Voice.transmitting and not mic.is_requested(&"session"), "mode change while held releases at once (microphone off)")
	base = _frames_sent()
	_feed(loud, 20)
	_check(_frames_sent() == base and not Voice.transmitting and Voice.transmission_status() == "Not transmitting (microphone off)",
			"microphone off: nothing is sent, even with the key held")
	_key(KEY_T, false)
	await _wait(0.1)
	Voice.set_mode(Voice.Mode.VOICE_ACTIVATION)
	base = _frames_sent()
	_feed(loud, 20)
	_check(_frames_sent() > base and Voice.transmitting, "voice activation: speech above the threshold sends")
	_feed(silent, 150)
	base = _frames_sent()
	_feed(silent, 10)
	_check(_frames_sent() == base and not Voice.transmitting, "voice activation: silence stops sending after the hangover")
	Voice.set_mic_test(true)
	_feed(loud, 20)
	_check(_frames_sent() == base and not Voice.transmitting and mic.last_level_db > -20.0 \
			and Voice.transmission_status().contains("microphone test"), "microphone test: meter works, nothing is sent")
	Voice.set_mic_test(false)
	mic.set_process(true)


## Settings save feedback (playtest round 2, correction 04; Batch 05 Task 07): a change applies at
## once and is written automatically; Save Settings writes now and confirms inline; the microphone
## test and calibration are separate local states and save nothing.
func _settings_feedback_checks(panel: SettingsPanel) -> void:
	panel.show_category("audio")
	await _wait(0.1)
	_check(panel.feedback_text() == SettingsPanel.IDLE_TEXT and _on_screen(panel._feedback), "settings footer explains automatic saving")
	var music := panel._rows["audio/music_volume"].control as HSlider
	var old_value := music.value
	music.value = 37.0 if not is_equal_approx(old_value, 37.0) else 38.0
	await _wait(Settings.SAVE_DELAY_SEC + 0.3)
	var disk := ConfigFile.new()
	disk.load(Profile.settings_path())
	_check(is_equal_approx(Audio.get_volume("Music"), music.value / 100.0)
			and is_equal_approx(float(disk.get_value("audio", "music_volume", -1.0)), music.value / 100.0),
			"a change applies at once and is written to the profile file automatically")
	panel._save()
	await _wait(0.1)
	_check(panel.feedback_text() == SettingsPanel.SAVED_TEXT and _on_screen(panel._feedback), "Save Settings shows '%s'" % panel.feedback_text())
	panel._feedback_left = 0.01
	await _wait(0.1)
	_check(panel.feedback_text() == SettingsPanel.IDLE_TEXT, "the saved note returns to the automatic-saving text")
	if Product.voice_enabled():  # PBZ-009: microphone test and calibration exist only with voice
		panel.show_category("voice")
		var mode := Voice.mode()
		Voice.set_mic_test(true)
		await _wait(0.1)
		_check(panel._test_banner.visible and panel._test_banner.text.begins_with("MICROPHONE TEST RUNNING") and _on_screen(panel._test_banner)
				and Voice.mode() == mode, "microphone test shown as a separate local state (nothing saved)")
		Voice.set_mic_test(false)
		await _wait(0.1)
		_check(not panel._test_banner.visible, "test banner hidden after the test")
		Voice.start_calibration()
		await _wait(0.1)
		_check(panel._test_banner.visible and panel._test_banner.text.begins_with("CALIBRATING"), "calibration shown as a separate local state")
		var deadline := Time.get_ticks_msec() + 5000
		while Voice.calibrating and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await _wait(0.1)
		_check(not Voice.calibrating and not panel._test_banner.visible, "calibration banner hidden when it ends")
	Audio.set_volume("Music", old_value / 100.0)


## Push-to-talk ignores keys while the game window lacks OS focus. Windows may start the probe
## window behind another application: then the focus gate itself is checked (key ignored, reason
## shown) and the remaining checks run with App.assume_window_focus, reported as such.
func _ensure_window_focus() -> void:
	get_window().grab_focus()
	var deadline := Time.get_ticks_msec() + 2000
	while not get_window().has_focus() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if get_window().has_focus():
		return
	_key(KEY_T, true)
	await _wait(0.1)
	_check(not Voice._ptt_held() and Voice.transmission_status() == "Not transmitting (push-to-talk paused: game window not focused)",
			"unfocused window: push-to-talk ignored and the reason shown ('%s')" % Voice.transmission_status())
	_key(KEY_T, false)
	await _wait(0.1)
	App.instance.assume_window_focus = true
	print("NOTE window has no OS focus: remaining push-to-talk checks use App.assume_window_focus")


func _feed(raw: PackedVector2Array, chunks: int) -> void:
	for i in chunks:
		Voice.mic._process_chunk(raw)


func _frames_sent() -> int:
	return int(Voice.transport.stats.frames_sent)


func _on_screen(control: Control) -> bool:
	var rect := control.get_global_rect()
	return control.is_visible_in_tree() and rect.size.x > 10.0 and rect.size.y > 10.0 \
			and control.get_viewport_rect().encloses(rect)


## Types into the focused control through real key events (what a player does).
func _type_text(text: String) -> void:
	for c in text:
		for pressed in [true, false]:
			var key := InputEventKey.new()
			key.pressed = pressed
			key.unicode = c.unicode_at(0)
			key.keycode = OS.find_keycode_from_string(c.to_upper())
			key.physical_keycode = key.keycode
			Input.parse_input_event(key)
		await get_tree().process_frame


func _check(condition: bool, label: String) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _finish() -> void:
	print("INPUT GATE %d failures %s" % [_failures.size(), str(_failures)])
	await Session.leave()
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit(0 if _failures.is_empty() else 1)
