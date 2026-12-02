## Input gating check with the real app (windowed; mouse capture needs a window):
##   godot --path . res://tests/probes/input_gate_probe.tscn -- --profile=dev7 --provider=enet
## Hosts alone, starts the match, holds "move_forward" and checks: the character walks while the
## cursor is captured; opening the escape menu releases the cursor and stops movement at once
## (no stuck input) while the world keeps running; closing it resumes; a focused text field
## blocks movement; the HUD crosshair hides while blocked. Exit 0 = PASS.
extends Node

var _failures := PackedStringArray()


func _ready() -> void:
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
	Input.action_release(&"move_forward")
	await _wait(0.3)
	_finish()


func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)
	var release := InputEventAction.new()
	release.action = action
	Input.parse_input_event(release)


func _hud_crosshair_visible() -> bool:
	var hud := App.instance.hud()
	return hud != null and hud._crosshair.visible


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
