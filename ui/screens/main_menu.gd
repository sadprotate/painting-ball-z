extends Control
## Main menu: game identity, editable player name, Host / Join / Settings / Exit, online status.

var _name_edit: LineEdit
var _name_message: Label
var _status: Label
var _retry: Button
var _host: Button
var _join: Button
var _settings_button: Button
var _rejoin: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := UIKit.centered_panel(self, Vector2(540, 0), 10)
	var logo := Product.logo()
	if logo:
		var rect := TextureRect.new()
		rect.texture = logo
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.custom_minimum_size.y = 230  # PBZ-124: the Painting Ball Z logo carries the game's name
		box.add_child(rect)
	else:
		box.add_child(UIKit.label(Product.game_name(), &"TitleLabel"))
	box.add_child(UIKit.label("Version %s · network protocol %d" % [Product.version(), Product.protocol_version()], &"DimLabel"))
	box.add_child(UIKit.spacer(4))
	box.add_child(UIKit.label("Player name"))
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
	box.add_child(UIKit.spacer(4))
	# Rejoin after the game closed unexpectedly (recovery.md "Rejoin after restart"): lobby name only.
	var record := RejoinRecord.load_valid()
	if not record.is_empty():
		_rejoin = UIKit.button("Rejoin %s" % record.name, _rejoin_pressed, &"confirm")
		_rejoin.custom_minimum_size.y = 44
		box.add_child(_rejoin)
	_host = UIKit.button("Host Game", func() -> void: App.instance.show_host_screen(), &"confirm")
	_join = UIKit.button("Join Game", func() -> void: Session.open_browser(), &"confirm")
	_settings_button = UIKit.button("Settings", func() -> void: App.instance.open_settings())
	for b: Button in [_host, _join, _settings_button,
			UIKit.button("Exit Game", func() -> void: App.instance.confirm_exit(), &"back")]:
		b.custom_minimum_size.y = 44
		box.add_child(b)
	box.add_child(UIKit.spacer(4))
	var status_row := UIKit.hbox()
	_status = UIKit.label("", &"DimLabel", true)
	UIKit.expand(_status)
	_retry = UIKit.button("Retry", func() -> void: Online.retry(), &"confirm")
	_retry.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_row.add_child(_status)
	status_row.add_child(_retry)
	box.add_child(status_row)
	var footer := Product.studio_name()
	if Profile.is_dev_profile():
		footer += " · development profile: %s" % Profile.display_name()
	box.add_child(UIKit.label(footer, &"DimLabel"))
	Online.status_changed.connect(func(_s: NetworkProvider.Status, _m: String) -> void: _refresh_status())
	_refresh_status()
	(_host if not _host.disabled else _settings_button).grab_focus.call_deferred()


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
