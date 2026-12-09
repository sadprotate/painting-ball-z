class_name EscapeMenu
extends Control
## In-match menu (Escape, the "Pause Menu" binding). The cursor is released while open; the world
## and the multiplayer session keep running: nothing is paused (SES-12), and the title says so.
## "Players" opens Player Stats & Management with the host controls (administration.md).
## PBZ-127: painted title, Resume accented, the buttons fading in; the match shows through a light
## dim layer. PBZ-141: Seed Library (the arena being played can be copied or saved there).

signal resumed


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.scrim(self, UIKit.SCRIM_MENU)
	var box := UIKit.centered_panel(self, Vector2(440, 0), 10)
	box.add_child(UIKit.title_block("Match Menu", "The match keeps running while this menu is open."))
	var resume := UIKit.accent(UIKit.button("Resume", _resume, &"confirm"))
	box.add_child(resume)
	if Admin.player_management_enabled():
		var players := UIKit.button("", func() -> void: App.instance.open_player_panel())
		UIKit.live_text(players, func() -> String:  # PBZ-142: the key follows the active device
			return "Players%s (%s)" % [" and Host Controls" if Session.is_host else "", PlayerInput.action_label(&"player_management")])
		box.add_child(players)
	box.add_child(UIKit.button("Seed Library", func() -> void: App.instance.open_seed_library()))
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
	UIKit.reveal(self, box.get_children(), 0.03)


func _resume() -> void:
	resumed.emit()


func _leave_match() -> void:
	var choice := await ModalDialog.ask(App.instance.dialog_layer(), "Leave match",
		"Leave the match and return to the main menu?" + Session.host_leave_note(),
		["Leave", "Stay"], "", self)  # B06-U08: closes with the Escape menu
	if choice == "Leave":
		Session.leave()
