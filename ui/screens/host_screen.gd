extends Control
## Host Game: lobby name, visibility, capacity (BalanceConfig.min_players..product/max_players, 2–8;
## PBZ-177; team play, income and rotation are chosen in the lobby). Painting Ball Z never lets
## new players join a running match (PBZ-008); reconnection into a reserved place always works.
## PBZ-126: Painting Ball Z panel with a painted title; Create Lobby is the accented primary action.

var _name: LineEdit
var _visibility: OptionButton
var _capacity: SpinBox


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := UIKit.centered_panel(self, Vector2(560, 0), 10)
	box.add_child(UIKit.title_block("Host Game", "Open a lobby for your friends: %d to %d players." % [
		Balance.active().min_players, Product.max_players()]))
	box.add_child(UIKit.spacer(2))
	box.add_child(UIKit.label("Lobby name"))
	_name = UIKit.line_edit("Lobby name", 32)
	_name.text = "%s's lobby" % Settings.get_player_name()
	box.add_child(_name)
	box.add_child(UIKit.label("Visibility"))
	_visibility = OptionButton.new()
	_visibility.add_item("Public: listed in the lobby browser and joinable by code")
	_visibility.add_item("Private: joinable by code only")
	_visibility.select(0 if Product.default_lobby_public() else 1)
	box.add_child(_visibility)
	var cap_row := UIKit.hbox()
	cap_row.add_child(UIKit.expand(UIKit.label("Player capacity (%d–%d)" % [Balance.active().min_players, Product.max_players()])))
	_capacity = SpinBox.new()
	_capacity.min_value = Balance.active().min_players
	_capacity.max_value = Product.max_players()
	_capacity.value = Product.max_players()
	cap_row.add_child(_capacity)
	box.add_child(cap_row)
	var note := UIKit.label("New players cannot join a match in progress. Players who lose their connection can return to their place for %d minutes." % roundi(float(Product.online("reservation_sec", 180.0)) / 60.0), &"DimLabel")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	box.add_child(UIKit.spacer(4))
	var row := UIKit.hbox()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button("Back", func() -> void: App.instance.show_main_menu(), &"back"))
	var create := UIKit.accent(UIKit.button("Create Lobby", _create, &"confirm"))
	row.add_child(create)
	box.add_child(row)
	create.grab_focus.call_deferred()
	UIKit.reveal(self, box.get_children())


func _create() -> void:
	var lobby_name := TextRules.sanitize_chat(_name.text, 32)
	Session.host_lobby({
		name = lobby_name if lobby_name != "" else "%s's lobby" % Settings.get_player_name(),
		public = _visibility.selected == 0,
		capacity = int(_capacity.value),
		late_join = false,
	})


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu") or event.is_action_pressed("ui_cancel"):  # Escape or B
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		App.instance.show_main_menu()
