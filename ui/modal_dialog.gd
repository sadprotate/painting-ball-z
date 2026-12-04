class_name ModalDialog
extends Control
## Modal message/confirmation dialog drawn inside the game window with the project theme.
## Usage: var choice: String = await ModalDialog.ask(parent, "Title", "Message", ["Yes", "No"])
## Escape selects the cancel choice (default: the last one). With owner_node, the dialog vanishes
## unanswered when that node leaves the tree (e.g. a panel closed by a session change).
## focus_choice: the button focused first (default: the first one); use the safe choice for
## dialogs that can appear while the player is typing (Enter must not accept by accident).

signal closed(choice: String)

var _cancel_choice := ""
var _message: Label


static func ask(parent: Node, title: String, message: String, choices: PackedStringArray, cancel_choice: String = "",
		owner_node: Node = null, focus_choice: String = "") -> String:
	var dialog := open(parent, title, message, choices, cancel_choice, owner_node, focus_choice)
	return await dialog.closed


## Non-blocking variant: returns the dialog (await `closed`, or free it to dismiss it unanswered).
static func open(parent: Node, title: String, message: String, choices: PackedStringArray, cancel_choice: String = "",
		owner_node: Node = null, focus_choice: String = "") -> ModalDialog:
	var dialog := ModalDialog.new()
	dialog._build(title, message, choices, cancel_choice if cancel_choice != "" else choices[choices.size() - 1], focus_choice)
	parent.add_child(dialog)
	if owner_node != null:
		owner_node.tree_exiting.connect(dialog.queue_free)
	return dialog


func _build(title: String, message: String, choices: PackedStringArray, cancel_choice: String, focus_choice := "") -> void:
	_cancel_choice = cancel_choice
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := UIKit.centered_panel(self, Vector2(480, 0))
	box.add_child(UIKit.label(title, &"HeaderLabel"))
	_message = UIKit.label(message, &"", true)
	box.add_child(_message)
	var row := UIKit.hbox()
	row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(row)
	var first: Button
	for choice in choices:
		var b := UIKit.button(choice, _choose.bind(choice), &"back" if choice == cancel_choice else &"confirm")
		row.add_child(b)
		if first == null or choice == focus_choice:
			first = b
	first.grab_focus.call_deferred()


## Updates the message (e.g. a countdown) while the dialog is open.
func set_message(text: String) -> void:
	_message.text = text


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_choose(_cancel_choice)


func _choose(choice: String) -> void:
	if is_queued_for_deletion():
		return
	closed.emit(choice)
	queue_free()
