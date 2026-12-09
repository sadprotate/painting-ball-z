class_name RecorderPanel
extends Control
## Controls of a RecorderStation (communication.md "Recording station"): Record, Stop, Play,
## Clear, Loop, duration, recording level and status. Modal over the match like ReadablePanel
## (cursor released, gameplay input blocked, the world keeps running); playback continues after
## closing so the player can walk away. Closes with Close, Escape or the interact key.

static var _current: RecorderPanel

var _station: RecorderStation
var _status: Label
var _duration: Label
var _meter: ProgressBar
var _record: Button
var _stop: Button
var _play: Button
var _clear: Button
var _loop: CheckBox
var _message := ""


static func open(station: RecorderStation) -> void:
	if is_instance_valid(_current):
		_current.queue_free()
	var panel := RecorderPanel.new()
	panel._station = station
	panel._build()
	App.instance.overlay_layer().add_child(panel)
	_current = panel


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := UIKit.centered_panel(self, Vector2(560, 0), 10)
	box.add_child(UIKit.label("Recording station", &"HeaderLabel"))
	box.add_child(UIKit.label("Records only your own microphone, up to %d s. Local and temporary: nothing is sent to other players or saved; it is cleared when you leave the match. Nothing is transmitted while recording." % roundi(_station.recorder.max_seconds()), &"DimLabel", true))
	var row := UIKit.hbox()
	_record = UIKit.button("Record", _on_record, &"confirm")
	_stop = UIKit.button("Stop", _on_stop)
	_play = UIKit.button("Play", _on_play, &"confirm")
	_clear = UIKit.button("Clear", _on_clear, &"back")
	for b in [_record, _stop, _play, _clear]:
		row.add_child(b)
	_loop = CheckBox.new()
	_loop.text = "Loop"
	_loop.button_pressed = _station.looping
	row.add_child(_loop)
	box.add_child(row)
	_duration = UIKit.label("")
	box.add_child(_duration)
	_meter = ProgressBar.new()
	_meter.min_value = -70.0
	_meter.max_value = 0.0
	_meter.show_percentage = false
	_meter.custom_minimum_size.y = 14
	box.add_child(_meter)
	_status = UIKit.label("", &"DimLabel", true)
	box.add_child(_status)
	box.add_child(UIKit.label("Then close this panel and walk away: through doors, around corners, behind walls. Looped playback stops after %d minutes." % roundi(_station.max_loop_seconds / 60.0), &"DimLabel", true))
	var close_hint := UIKit.label("", &"DimLabel")
	UIKit.live_text(close_hint, func() -> String:  # PBZ-142: the keys follow the active device
		return "Close: %s, %s or the button" % [PlayerInput.action_label(&"interact"), PlayerInput.action_label(&"pause_menu")])
	box.add_child(close_hint)
	var close_button := UIKit.button("Close", close, &"back")
	box.add_child(close_button)
	_refresh()
	_record.grab_focus.call_deferred()


func _on_record() -> void:
	_message = _station.start_recording()
	if _message != "":
		Audio.play_ui(&"error")


func _on_stop() -> void:
	_message = ""
	_station.stop_all()


func _on_play() -> void:
	_message = ""
	_station.recorder.stop()
	_station.play(_loop.button_pressed)


func _on_clear() -> void:
	_message = "Recording cleared."
	_station.clear()


func _process(_delta: float) -> void:
	if Session.state != Session.State.ACTIVE or not is_instance_valid(_station):
		close()
		return
	_refresh()


func _refresh() -> void:
	var r := _station.recorder
	_duration.text = "Recorded %.1f s of %d s" % [r.seconds(), roundi(r.max_seconds())]
	_meter.value = clampf(r.level_db, -70.0, 0.0) if r.recording else -70.0
	_record.disabled = r.recording
	_stop.disabled = not (r.recording or _station.is_playing())
	_play.disabled = not r.has_recording()
	_clear.disabled = r.seconds() <= 0.0
	var state := "Recording... (microphone %s)" % Voice.mic.status_message.trim_suffix(".").to_lower() if r.recording \
			else ("Playing%s" % (" (loop)" if _station.looping else "") if _station.is_playing() \
			else ("Ready to play" if r.has_recording() else "No recording"))
	_status.text = state if _message == "" else "%s\n%s" % [state, _message]


func _enter_tree() -> void:
	App.instance.push_modal_panel()


func _exit_tree() -> void:
	App.instance.pop_modal_panel()


func _input(event: InputEvent) -> void:
	if UIKit.menu_key(event, &"pause_menu") or UIKit.menu_key(event, &"interact") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	if not is_queued_for_deletion():
		queue_free()
