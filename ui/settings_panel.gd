class_name SettingsPanel
extends Control
## Settings available in this version: volume for the buses that currently carry sound.
## Effects, Ambience and Voice buses exist (audio_manager.gd) but get sliders only once
## something plays on them (Batches 02–03), so no control pretends to work.
## Opening settings never pauses the game or the multiplayer session.

signal closed

const SHOWN_BUSES := {Master = "Master volume", Music = "Music", UI = "Interface sounds", Effects = "Effects", Ambience = "Ambience"}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := UIKit.centered_panel(self, Vector2(520, 0), 12)
	box.add_child(UIKit.label("Settings", &"HeaderLabel"))
	box.add_child(UIKit.label("Audio", &"DimLabel"))
	var first: Control
	for bus: String in SHOWN_BUSES:
		var row := UIKit.hbox(12)
		var name_label := UIKit.label(SHOWN_BUSES[bus])
		name_label.custom_minimum_size.x = 170
		row.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = 0
		slider.max_value = 100
		slider.step = 1
		slider.value = round(Audio.get_volume(bus) * 100.0)
		slider.custom_minimum_size.x = 220
		UIKit.expand(slider)
		var value_label := UIKit.label("%d%%" % slider.value)
		value_label.custom_minimum_size.x = 52
		slider.value_changed.connect(func(v: float) -> void:
			Audio.set_volume(bus, v / 100.0)
			value_label.text = "%d%%" % v)
		slider.drag_ended.connect(func(_changed: bool) -> void: Audio.play_ui(&"select"))
		row.add_child(slider)
		row.add_child(value_label)
		box.add_child(row)
		if first == null:
			first = slider
	box.add_child(UIKit.label("Saved automatically for this profile. Graphics, controls and voice settings arrive in later versions.", &"DimLabel", true))
	var row := UIKit.hbox()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button("Close", _close, &"back"))
	box.add_child(row)
	first.grab_focus.call_deferred()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu"):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		_close()


func _close() -> void:
	if is_queued_for_deletion():
		return
	closed.emit()
	queue_free()
