@tool
class_name Product
extends RefCounted
## Authoritative product configuration (read-only at runtime).
##
## Every value lives in project.godot, editable in the editor under Project > Project Settings
## (enable "Advanced Settings"):
##   application/config/name      game name (window title, menus, EOS product name, export)
##   application/config/version   game/application version (menus, diagnostics, export)
##   product/*                    studio name, network protocol version, player limits
##   online/*                     provider, credentials path, timeouts, chat limits
## Do not duplicate these values elsewhere; read them through this class.

## Engine-level ceiling for one session. product/max_players may be lower, never higher.
const HARD_MAX_PLAYERS := 8


static func game_name() -> String:
	return str(ProjectSettings.get_setting("application/config/name", "MFT"))


static func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


static func studio_name() -> String:
	return str(ProjectSettings.get_setting("product/studio_name", ""))


## Bump whenever network messages or lobby attributes change incompatibly.
## Independent of version(): a patch release may keep the same protocol.
static func protocol_version() -> int:
	return int(ProjectSettings.get_setting("product/network_protocol_version", 1))


static func max_players() -> int:
	return clampi(int(ProjectSettings.get_setting("product/max_players", HARD_MAX_PLAYERS)), 1, HARD_MAX_PLAYERS)


## Reads an online/* setting with a fallback.
static func online(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("online/" + key, default)


## Reads a communication/* setting (text_chat_enabled, voice_enabled; communication.md).
static func communication(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("communication/" + key, default)


## Reads an administration/* setting (player management, vote kick; administration.md).
static func administration(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("administration/" + key, default)


static func text_chat_enabled() -> bool:
	return bool(communication("text_chat_enabled", true))


static func voice_enabled() -> bool:
	return bool(communication("voice_enabled", true))


static func title() -> String:
	return "%s %s" % [game_name(), version()]


static func build_info() -> String:
	return "%s %s · protocol %d · Godot %s" % [
		game_name(), version(), protocol_version(), Engine.get_version_info().string]


## Windows file/product version needs four numeric parts ("0.0.1" -> "0.0.1.0").
static func numeric_version() -> String:
	var parts := PackedStringArray()
	for part in version().split("."):
		parts.append(str(part.to_int()))
	while parts.size() < 4:
		parts.append("0")
	return ".".join(parts.slice(0, 4))
