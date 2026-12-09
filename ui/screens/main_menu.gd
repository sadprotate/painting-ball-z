extends Control
## Main menu (PBZ-126; ART_DIRECTION.md §7–8 after Main Menu.png): the logo and a column of large
## slanted buttons on the left (Rejoin after an unexpected close, Host Game, Join Game, Seed Library
## (PBZ-141), Settings, Exit Game), sliding in when the menu opens; the player card at the top right (editable player
## name, online status, Retry); version, network protocol, studio and development profile in a
## strip at the bottom right. The open right side shows the backdrop and the live menu scene
## (MenuScene, PBZ-125); the logo is animated (AnimatedLogo, PBZ-125).

const MARGIN := 48.0
const COLUMN_WIDTH := 470.0
const CARD_WIDTH := 430.0
const LOGO_HEIGHT := 200.0
const SLIDE_SEC := 0.45

var _name_edit: LineEdit
var _name_message: Label
var _status: Label
var _retry: Button
var _host: Button
var _join: Button
var _settings_button: Button
var _rejoin: Button
var _column: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_column = UIKit.vbox(10)
	_column.anchor_bottom = 1.0
	_column.offset_left = MARGIN
	_column.offset_right = MARGIN + COLUMN_WIDTH
	_column.offset_top = 24.0
	_column.offset_bottom = -MARGIN
	add_child(_column)
	var logo := Product.logo()
	if logo:
		var animated := AnimatedLogo.new(logo)  # PBZ-125: bob, shine, ring glint, splashes
		animated.custom_minimum_size.y = LOGO_HEIGHT  # PBZ-124: the logo carries the game's name
		_column.add_child(animated)
	else:
		_column.add_child(UIKit.label(Product.game_name(), &"TitleLabel"))
	_column.add_child(UIKit.spacer(6))
	var buttons: Array[Button] = []
	# Rejoin after the game closed unexpectedly (recovery.md "Rejoin after restart"): lobby name only.
	var record := RejoinRecord.load_valid()
	if not record.is_empty():
		_rejoin = UIKit.menu_button("Rejoin %s" % record.name, _rejoin_pressed, &"confirm")
		_rejoin.clip_text = true
		buttons.append(_rejoin)
	_host = UIKit.menu_button("Host Game", func() -> void: App.instance.show_host_screen(), &"confirm")
	_join = UIKit.menu_button("Join Game", func() -> void: Session.open_browser(), &"confirm")
	_settings_button = UIKit.menu_button("Settings", func() -> void: App.instance.open_settings())
	var seeds := UIKit.menu_button("Seed Library", func() -> void: App.instance.open_seed_library())  # PBZ-141
	buttons.append_array([_host, _join, seeds, _settings_button,
		UIKit.menu_button("Exit Game", func() -> void: App.instance.confirm_exit(), &"back")])
	for b in buttons:
		_column.add_child(b)
	_column.add_child(_filler())
	var card := _player_card()
	var footer := _footer()
	Online.status_changed.connect(func(_s: NetworkProvider.Status, _m: String) -> void: _refresh_status())
	_refresh_status()
	(_host if not _host.disabled else _settings_button).grab_focus.call_deferred()
	# Entrance: the column slides in from the left, its buttons and the cards fade in in turn.
	_column.position.x = -COLUMN_WIDTH
	create_tween().tween_property(_column, "position:x", MARGIN, SLIDE_SEC).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var appearing: Array = []
	appearing.append_array(buttons)
	appearing.append_array([card, footer])
	UIKit.reveal(self, appearing, 0.06)


## Takes the rest of the column's height so the buttons stay together under the logo.
func _filler() -> Control:
	var rest := Control.new()
	rest.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rest


## Top right: player name with Save and its message, then the online status with Retry.
func _player_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.anchor_left = 1.0
	card.anchor_right = 1.0
	card.offset_left = -MARGIN - CARD_WIDTH
	card.offset_right = -MARGIN
	card.offset_top = MARGIN
	card.offset_bottom = MARGIN
	add_child(card)
	var box := UIKit.vbox(8)
	card.add_child(box)
	box.add_child(UIKit.label("Player", &"SectionLabel"))
	var name_row := UIKit.hbox()
	_name_edit = UIKit.line_edit("Your name", TextRules.NAME_MAX_LENGTH)
	_name_edit.text = Settings.get_player_name()
	_name_edit.text_submitted.connect(func(_t: String) -> void: _save_name())
	name_row.add_child(_name_edit)
	name_row.add_child(UIKit.button("Save", _save_name, &"confirm"))
	box.add_child(name_row)
	_name_message = UIKit.label("%d–%d letters or digits. Shown to other players; not your identity." % [
		TextRules.NAME_MIN_LENGTH, TextRules.NAME_MAX_LENGTH], &"DimLabel", true)
	box.add_child(_name_message)
	box.add_child(HSeparator.new())
	var status_row := UIKit.hbox()
	_status = UIKit.label("", &"DimLabel", true)
	UIKit.expand(_status)
	_retry = UIKit.button("Retry", func() -> void: Online.retry(), &"confirm")
	_retry.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_row.add_child(_status)
	status_row.add_child(_retry)
	box.add_child(status_row)
	return card


## Bottom right: version, network protocol, studio and the development profile.
func _footer() -> PanelContainer:
	var strip := UIKit.strip_panel()
	strip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	strip.offset_right = -MARGIN
	strip.offset_bottom = -24.0
	strip.offset_left = -MARGIN
	strip.offset_top = -24.0
	strip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var footer := "Version %s · network protocol %d · %s" % [Product.version(), Product.protocol_version(), Product.studio_name()]
	if Profile.is_dev_profile():
		footer += " · development profile: %s" % Profile.display_name()
	strip.add_child(UIKit.label(footer, &"DimLabel"))
	add_child(strip)
	return strip


func _rejoin_pressed() -> void:
	var error := Session.rejoin_last()
	if error != "":
		_name_message.text = error
		Audio.play_ui(&"error")
		_rejoin.visible = false


func _save_name() -> void:
	var error := Settings.set_player_name(_name_edit.text)
	if error != "":
		_name_message.text = error
		Audio.play_ui(&"error")
	else:
		_name_edit.text = Settings.get_player_name()
		_name_message.text = "Saved as \"%s\"." % Settings.get_player_name()


func _refresh_status() -> void:
	var provider := Online.provider
	var ready := provider.is_ready()
	_host.disabled = not ready
	_join.disabled = not ready
	if _rejoin:
		_rejoin.disabled = not ready
	_retry.visible = provider.status == NetworkProvider.Status.FAILED and not Profile.is_locked_elsewhere and Online.can_retry
	var text := "%s: %s" % [provider.get_provider_name(), provider.status_message]
	if ready:
		text = "%s · Player ID %s" % [provider.status_message, provider.local_user_id]
	_status.text = text
