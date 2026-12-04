class_name EscapeMenu
extends Control
## In-match menu (Escape). The cursor is released while open; the world and the multiplayer
## session keep running (nothing is paused). "Players" opens Player Stats & Management with
## the host controls (administration.md); the full Escape menu is Batch 05.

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
	if Admin.player_management_enabled():
		box.add_child(UIKit.button("Players%s (%s)" % [" and Host Controls" if Session.is_host else "", PlayerInput.action_label(&"player_management")],
			func() -> void: App.instance.open_player_panel()))
	box.add_child(UIKit.button("Settings", func() -> void: App.instance.open_settings()))
	box.add_child(UIKit.label("Lobby code"))
	var code_field := LobbyCodeField.new()
	var copy_message := UIKit.label("", &"DimLabel")
	code_field.copied.connect(func() -> void: copy_message.text = "Lobby code copied to the clipboard.")
	box.add_child(code_field)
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
