extends Node
## Autoload "Settings": local preferences persisted per profile (Profile.settings_path()).
## Sections: [player] name; [audio] <bus>_volume (linear 0..1).

signal player_name_changed(new_name: String)
## After every save attempt; the Settings window shows "Saved" or the failure (settings_ui.md).
signal saved(ok: bool)

var _config := ConfigFile.new()
var _path := ""


func _ready() -> void:
	_path = Profile.settings_path()
	var err := _config.load(_path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		AppLog.warn("settings", "Could not read %s (error %d); using defaults." % [_path, err])
	if not TextRules.is_valid_player_name(TextRules.sanitize_player_name(str(_config.get_value("player", "name", "")))):
		_config.set_value("player", "name", "Player%04d" % (randi() % 10000))
		save()


func get_value(section: String, key: String, default: Variant) -> Variant:
	return _config.get_value(section, key, default)


func set_value(section: String, key: String, value: Variant) -> void:
	_config.set_value(section, key, value)
	save()


func save() -> void:
	var err := _config.save(_path)
	if err != OK:
		AppLog.error("settings", "Could not save %s (error %d)." % [_path, err])
	saved.emit(err == OK)


func get_player_name() -> String:
	return str(_config.get_value("player", "name", "Player"))


## Validates, sanitizes and saves a new display name. Returns "" or a user-facing error.
func set_player_name(raw: String) -> String:
	var clean := TextRules.sanitize_player_name(raw)
	if not TextRules.is_valid_player_name(clean):
		return "Names need at least %d letters or digits." % TextRules.NAME_MIN_LENGTH
	if clean != get_player_name():
		set_value("player", "name", clean)
		player_name_changed.emit(clean)
	return ""

