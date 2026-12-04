## "Voice chat setup" dialogs (VoiceRepair, round 6) with a scripted transport: never runs the real
## repair and needs no network. Windowed or headless:
##   godot --path . res://tests/probes/voice_setup_dialog_probe.tscn -- --profile=dev1
## (The real lobby with the dialog: voice_cert_flow_probe --shot.)
## Checks: consent first (Not Now focused, Escape = Not Now, nothing runs); success → "Voice chat
## ready" with Restart Game / Later (Later chosen: no restart); failure → Retry / Details /
## Continue Without Voice, Details shows the technical text and returns, Retry runs the repair
## again; one flow at a time; the EOS transport's real texts. Exit 0 = PASS.
extends Node


class ScriptedTransport extends VoiceTransport:
	var results: Array = []
	var runs := 0

	func repair_action() -> String:
		return EOSVoiceTransport.SETUP_ACTION

	func repair_explanation() -> String:
		return EOSVoiceTransport.SETUP_TEXT

	func run_repair() -> Dictionary:
		runs += 1
		await Engine.get_main_loop().create_timer(0.2).timeout
		return results.pop_front()


var _failures := PackedStringArray()
var _layer: Control
var _transport := ScriptedTransport.new()


func _ready() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	_layer = Control.new()
	_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(_layer)
	add_child(_transport)
	await get_tree().process_frame

	# 1. Consent first; cancelling runs nothing.
	VoiceRepair.run(_layer, null, _transport)
	await _frames(2)
	var d := _dialog()
	_check(d != null and _text(d).contains(VoiceRepair.SETUP_TITLE) and _text(d).contains(EOSVoiceTransport.SETUP_TEXT),
		"setup dialog: title and text")
	_check(_buttons(d) == PackedStringArray([EOSVoiceTransport.SETUP_ACTION, VoiceRepair.NOT_NOW]), "setup dialog: Enable Voice Chat / Not Now (%s)" % _buttons(d))
	var focus := get_viewport().gui_get_focus_owner()
	_check(focus is Button and (focus as Button).text == VoiceRepair.NOT_NOW, "Not Now has the focus (Enter cannot consent by accident)")
	VoiceRepair.run(_layer, null, _transport)
	await _frames(2)
	_check(_dialogs().size() == 1, "one flow at a time")
	_escape()
	await _frames(3)
	_check(_dialog() == null and _transport.runs == 0 and not VoiceRepair.is_open(), "Escape = Not Now: closed, nothing ran")

	# 2. Success: ready dialog, Later does not restart.
	_transport.results = [EOSVoiceTransport.repair_result({ok = true, message = "Windows now has a root certificate.", detail = "exit 0"})]
	VoiceRepair.run(_layer, null, _transport)
	await _frames(2)
	_press(EOSVoiceTransport.SETUP_ACTION)
	await _frames(2)
	_check(_transport.runs == 1 and _text(_dialog()).contains(VoiceRepair.WORKING_TEXT), "consent runs the repair once; working notice shown")
	await _until(func() -> bool: return _dialog() != null and _text(_dialog()).contains(VoiceRepair.READY_TITLE), 3.0)
	d = _dialog()
	_check(d != null and _text(d).contains(EOSVoiceTransport.READY_TEXT) and _buttons(d) == PackedStringArray([VoiceRepair.RESTART, VoiceRepair.LATER]),
		"success: Voice chat ready, Restart Game / Later (%s)" % _buttons(d))
	_press(VoiceRepair.LATER)
	await _frames(3)
	_check(_dialog() == null and not VoiceRepair.is_open() and not OS.is_restart_on_exit_set(), "Later closes without restarting")

	# 3. Failure: Details and back, Retry, then Continue Without Voice.
	var failed := EOSVoiceTransport.repair_result({ok = false, message = "Windows did not add the missing root certificate (exit 6).", detail = "exit 6"})
	_transport.results = [failed, failed]
	VoiceRepair.run(_layer, null, _transport)
	await _frames(2)
	_press(EOSVoiceTransport.SETUP_ACTION)
	await _until(func() -> bool: return _dialog() != null and _buttons(_dialog()).has(VoiceRepair.RETRY), 3.0)
	d = _dialog()
	_check(d != null and _text(d).contains(EOSVoiceTransport.FAILED_TEXT)
		and _buttons(d) == PackedStringArray([VoiceRepair.RETRY, VoiceRepair.DETAILS, VoiceRepair.CONTINUE]),
		"failure: short text, Retry / Details / Continue Without Voice (%s)" % _buttons(d))
	_check(not _text(d).contains("exit 6"), "failure text has no technical detail")
	_press(VoiceRepair.DETAILS)
	await _frames(2)
	_check(_dialog() != null and _text(_dialog()).contains("(exit 6)") and _buttons(_dialog()) == PackedStringArray([VoiceRepair.BACK]),
		"Details shows the technical text")
	_press(VoiceRepair.BACK)
	await _frames(2)
	_check(_dialog() != null and _buttons(_dialog()).has(VoiceRepair.RETRY), "Back returns to the failure dialog")
	_press(VoiceRepair.RETRY)
	await _until(func() -> bool: return _transport.runs == 3 and _dialog() != null and _buttons(_dialog()).has(VoiceRepair.CONTINUE), 3.0)
	_check(_transport.runs == 3, "Retry runs the repair again (%d runs)" % _transport.runs)
	_escape()
	await _frames(3)
	_check(_dialog() == null and not VoiceRepair.is_open() and _transport.runs == 3, "Escape = Continue Without Voice: closed, nothing more ran")

	# 4. Offered unasked only once per run.
	VoiceRepair.offer(_layer, null, _transport)
	await _frames(2)
	var first := _dialog() != null
	_escape()
	await _frames(3)
	VoiceRepair.offer(_layer, null, _transport)
	await _frames(2)
	_check(first and _dialog() == null, "offer shows the dialog once, then never again in this run")
	print("VOICE_SETUP %s %s" % ["PASS" if _failures.is_empty() else "FAIL", _failures])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _dialogs() -> Array:
	return _layer.get_children().filter(func(n: Node) -> bool: return n is ModalDialog and not n.is_queued_for_deletion())


func _dialog() -> ModalDialog:
	var list := _dialogs()
	return list[list.size() - 1] if not list.is_empty() else null


func _all(node: Node, out: Array) -> Array:
	for child in node.get_children():
		out.append(child)
		_all(child, out)
	return out


func _text(d: Node) -> String:
	if d == null:
		return ""
	var parts := PackedStringArray()
	for n in _all(d, []):
		if n is Label:
			parts.append((n as Label).text)
	return "\n".join(parts)


func _buttons(d: Node) -> PackedStringArray:
	var names := PackedStringArray()
	if d != null:
		for n in _all(d, []):
			if n is Button:
				names.append((n as Button).text)
	return names


func _press(label: String) -> void:
	var d := _dialog()
	for n in _all(d, []) if d != null else []:
		if n is Button and (n as Button).text == label:
			(n as Button).pressed.emit()
			return
	_check(false, "button %s not found" % label)


func _escape() -> void:
	var e := InputEventAction.new()
	e.action = &"ui_cancel"
	e.pressed = true
	Input.parse_input_event(e)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _until(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures.append(label)
	print("%s %s" % ["PASS" if ok else "FAIL", label])
