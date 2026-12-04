class_name LobbyCodeField
extends HBoxContainer
## Streamer-safe lobby code display (permanent interface rule, docs/features/settings_ui.md
## "Lobby code privacy"). The code is masked until Show Code is pressed; Copy Code always copies
## the real code without revealing it (the confirmation never contains the code). The reveal
## state is Session.code_revealed, shared by every code field of the current lobby/session and
## reset to hidden for each new lobby or session. Use this wherever a lobby code is displayed.

signal copied

const MASK_CHAR := "•"

var _field: LineEdit
var _toggle: Button


func _ready() -> void:
	_field = UIKit.readonly_field("")
	_field.custom_minimum_size.x = 110
	add_child(_field)
	_toggle = UIKit.button("Show Code", func() -> void: Session.set_code_revealed(not Session.code_revealed))
	_toggle.set_meta(&"no_default_focus", true)  # B06-U02: never the controller's default focus
	add_child(_toggle)
	add_child(UIKit.button("Copy Code", _copy))
	Session.code_visibility_changed.connect(_refresh)
	_refresh()


## Masked form of a code: one mask character per code character ("-" when there is no code).
static func mask(code: String) -> String:
	return MASK_CHAR.repeat(code.length()) if code != "" else "-"


## The code as players may see it right now (masked unless revealed).
static func display_text(code: String) -> String:
	return code if Session.code_revealed and code != "" else mask(code)


func shown_text() -> String:
	return _field.text


func _refresh(_revealed: bool = false) -> void:
	var revealed := Session.code_revealed
	_field.text = display_text(Session.lobby_code())
	_field.selecting_enabled = revealed
	_field.tooltip_text = "" if revealed else "Hidden for streaming safety. Show Code reveals it; Copy Code copies it without showing it."
	_toggle.text = "Hide Code" if revealed else "Show Code"


func _copy() -> void:
	DisplayServer.clipboard_set(Session.lobby_code())
	copied.emit()
