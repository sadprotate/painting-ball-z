class_name EscapeMenu
extends Control
## In-match menu (Escape). The cursor is released while open; the world and the multiplayer
## session keep running (nothing is paused). Player management and host administration
## controls arrive in Batches 03 and 05.

signal resumed


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := UIKit.centered_panel(self, Vector2(440, 0), 10)
	box.add_child(UIKit.label("Menu", &"HeaderLabel"))
	box.add_child(UIKit.label("The match keeps running while this menu is open.", &"DimLabel", true))
	var resume := UIKit.button("Resume", _resume, &"confirm")
	box.add_child(resume)
	box.add_child(UIKit.button("Settings", func() -> void: App.instance.open_settings()))
	box.add_child(UIKit.label("Lobby code"))
	var code_row := UIKit.hbox()
	code_row.add_child(UIKit.readonly_field(Session.lobby_code()))
	var copy_message := UIKit.label("", &"DimLabel")
	code_row.add_child(UIKit.button("Copy", func() -> void:
		DisplayServer.clipboard_set(Session.lobby_code())
		copy_message.text = "Copied to the clipboard."))
	box.add_child(code_row)
	box.add_child(copy_message)
	box.add_child(UIKit.button("Leave Match", _leave_match, &"back"))
	box.add_child(UIKit.button("Exit Game", func() -> void: App.instance.confirm_exit(), &"back"))
	resume.grab_focus.call_deferred()


func _resume() -> void:
	resumed.emit()


func _leave_match() -> void:
	var choice := await ModalDialog.ask(App.instance.dialog_layer(), "Leave match",
		"Leave the match and return to the main menu?" + ("\nAs the host, this ends the session for everyone." if Session.is_host else ""),
		["Leave", "Stay"])
	if choice == "Leave":
		Session.leave()
