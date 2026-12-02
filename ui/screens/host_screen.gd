extends Control
## Host Game: lobby name, visibility, capacity (1..product/max_players), late-join preference.

var _name: LineEdit
var _visibility: OptionButton
var _capacity: SpinBox
var _late_join: CheckBox


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := UIKit.centered_panel(self, Vector2(520, 0), 10)
	box.add_child(UIKit.label("Host Game", &"HeaderLabel"))
	box.add_child(UIKit.label("Lobby name"))
	_name = UIKit.line_edit("Lobby name", 32)
	_name.text = "%s's lobby" % Settings.get_player_name()
	box.add_child(_name)
	box.add_child(UIKit.label("Visibility"))
	_visibility = OptionButton.new()
	_visibility.add_item("Public: listed in the lobby browser and joinable by code")
	_visibility.add_item("Private: joinable by code only")
	box.add_child(_visibility)
	var cap_row := UIKit.hbox()
	cap_row.add_child(UIKit.expand(UIKit.label("Player capacity (1–%d)" % Product.max_players())))
	_capacity = SpinBox.new()
	_capacity.min_value = 1
	_capacity.max_value = Product.max_players()
	_capacity.value = Product.max_players()
	cap_row.add_child(_capacity)
	box.add_child(cap_row)
	_late_join = CheckBox.new()
	_late_join.text = "Allow late joining (unavailable until Batch 04)"
	_late_join.disabled = true
	_late_join.button_pressed = false
	_late_join.tooltip_text = "Joining a match already in progress is scheduled for Batch 04."
	box.add_child(_late_join)
	box.add_child(UIKit.label("Players can join only while the lobby is waiting. Joining a running match, reconnection and host migration arrive in Batch 04.", &"DimLabel", true))
	box.add_child(UIKit.spacer(4))
	var row := UIKit.hbox()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button("Back", func() -> void: App.instance.show_main_menu(), &"back"))
	var create := UIKit.button("Create Lobby", _create, &"confirm")
	row.add_child(create)
	box.add_child(row)
	create.grab_focus.call_deferred()


func _create() -> void:
	var lobby_name := TextRules.sanitize_chat(_name.text, 32)
	Session.host_lobby({
		name = lobby_name if lobby_name != "" else "%s's lobby" % Settings.get_player_name(),
		public = _visibility.selected == 0,
		capacity = int(_capacity.value),
		late_join = false,  # Batch 04: enable the checkbox and pass _late_join.button_pressed
	})


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu"):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		App.instance.show_main_menu()
