class_name RejoinRecord
extends RefCounted
## Minimal local record for rejoining after the application closed unexpectedly (recovery.md
## "Rejoin after restart"): lobby code, lobby name, provider and the time this PC was last
## connected, in the profile folder (rejoin.cfg). No tokens, identities or credentials. The code
## is never displayed (streamer safety): the main menu shows only the lobby name. Deleted on an
## intentional leave, removal or end of the session; ignored once older than the reservation.

const FILE := "rejoin.cfg"
## Extra seconds beyond the reservation (the record is refreshed every 15 s while connected).
const GRACE_SEC := 20


static func _path() -> String:
	return Profile.data_dir.path_join(FILE)


static func save(lobby: Dictionary) -> void:
	var code := str(lobby.get("code", ""))
	if code == "":
		return
	var cfg := ConfigFile.new()
	cfg.set_value("rejoin", "code", code)
	cfg.set_value("rejoin", "name", TextRules.sanitize_player_name(str(lobby.get("name", "Lobby"))).left(40))
	cfg.set_value("rejoin", "provider", Online.provider.get_provider_name() if Online.provider else "")
	cfg.set_value("rejoin", "saved_unix", int(Time.get_unix_time_from_system()))
	cfg.save(_path())


static func clear() -> void:
	if FileAccess.file_exists(_path()):
		DirAccess.remove_absolute(_path())


## {code, name, age_sec} of a usable record, or {} (none, expired or another provider).
static func load_valid() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(_path()) != OK:
		return {}
	var age := int(Time.get_unix_time_from_system()) - int(cfg.get_value("rejoin", "saved_unix", 0))
	var provider := Online.provider.get_provider_name() if Online.provider else ""
	if age < 0 or age > int(Session.reservation_sec()) + GRACE_SEC or str(cfg.get_value("rejoin", "provider", "")) != provider:
		return {}
	var code := str(cfg.get_value("rejoin", "code", ""))
	return {} if code == "" else {code = code, name = str(cfg.get_value("rejoin", "name", "Lobby")), age_sec = age}


static func matches(code: String) -> bool:
	var record := load_valid()
	return not record.is_empty() and str(record.code) == LobbyCode.normalize(code)
