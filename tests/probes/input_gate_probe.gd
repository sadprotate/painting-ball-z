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
	Settings.set_value("voice", "consent", "granted")  # no microphone notice dialog in the probe
	add_child(load("res://ui/app.tscn").instantiate())
	await _wait(1.5)
	Session.host_lobby({name = "Input probe", public = false, capacity = 2, late_join = false})
	await _wait(1.5)
	Session.set_ready(true)
	await _wait(0.3)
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

	# Push-to-talk (Batch 03): transmits only while held with gameplay input free; typing in chat
	# or opening a menu never transmits and releases a held key (no stuck transmission).
	Voice.set_mode(Voice.Mode.PUSH_TO_TALK)
	_key(KEY_T, true)
	await _wait(0.1)
	_check(Voice._ptt_held(), "push-to-talk key held arms transmission")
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
	_check(Voice._ptt_held(), "push-to-talk works again after chat")
	_press(&"pause_menu")
	await _wait(0.3)
	_check(App.instance._escape_menu != null and not Voice._ptt_held(), "opening the menu releases a held push-to-talk")
	_key(KEY_T, false)
	_press(&"pause_menu")
	await _wait(0.3)
	Voice.set_mode(Voice.Mode.VOICE_ACTIVATION)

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
	_finish()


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


func _on_screen(control: Control) -> bool:
	var rect := control.get_global_rect()
	return control.is_visible_in_tree() and rect.size.x > 10.0 and rect.size.y > 10.0 			and control.get_viewport_rect().encloses(rect)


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
	Audio.stop_all()  # release playing streams before exit (no leak report)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(0 if _failures.is_empty() else 1)
