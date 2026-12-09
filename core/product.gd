@tool
class_name Product
extends RefCounted
## Authoritative product configuration (read-only at runtime).
##
## Every value lives in project.godot, editable in the editor under Project > Project Settings
## (enable "Advanced Settings"):
##   application/config/name      display name (window title, menus, EOS product name, export)
##   application/config/custom_user_dir_name  local data folder (settings, EOS identity, logs)
##   product/app_id               internal application ID (lobby search, joining, snapshots)
##   product/executable_name      file name of the exported exe, .pck and package (export only)
##   product/template_origin      template provenance, e.g. "MFT 1.1.0" (diagnostics only)
##   application/config/version   game/application version (menus, diagnostics, export)
##   application/config/icon      application icon (window, taskbar, exported executable)
##   product/*                    studio name, network protocol version, player limits, logo,
##                                menu background (docs/features/settings_ui.md "Identity")
##   gui/theme/custom             UI theme: fonts, font sizes, colours, panels, buttons, focus
##   online/*                     provider, credentials path, timeouts, chat limits, lobby defaults
## Do not duplicate these values elsewhere; read them through this class.

## Engine-level ceiling for one session. product/max_players may be lower, never higher.
const HARD_MAX_PLAYERS := 8


static func game_name() -> String:
	return str(ProjectSettings.get_setting("application/config/name", "Painting Ball Z"))


## Internal application identifier (product/app_id): what makes two builds the same game for
## lobby search, joining and snapshots (EOS lobby bucket, handshake, provider lobby IDs). Separate
## from the display name, so renaming the game changes nothing players depend on. Painting Ball Z
## uses "PBZ" (MFT uses "MFT", O.N.L.Y. "ONLY"; architecture.md "Product configuration").
static func app_id() -> String:
	var value := str(ProjectSettings.get_setting("product/app_id", "")).strip_edges()
	return value if value != "" else game_name()


## File name (without extension) of the exported executable, .pck and Windows package
## (product/executable_name, e.g. "PBZ" -> PBZ.exe). Empty = the game name without characters
## Windows forbids in file names. tools/export_windows.ps1 applies the same rule.
static func executable_name() -> String:
	var value := str(ProjectSettings.get_setting("product/executable_name", "")).strip_edges()
	if value == "":
		value = game_name()
	return RegEx.create_from_string("[\\\\/:*?\"<>|]").sub(value, "", true).strip_edges().rstrip(".")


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


## Developer configuration (testing_diagnostics.md "Development test tools"): a run from the editor
## or a debug export, or an exported game started with `-- --dev-tools`. Test overrides that change
## session behaviour (`--reservation-sec`, `--provider=enet`) are ignored without it, so they can
## never be active in ordinary play by accident.
static func developer_mode() -> bool:
	return OS.is_debug_build() or "--dev-tools" in OS.get_cmdline_user_args()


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


## Optional logo above the game name in the main menu ("" = none; MFT ships none).
static func logo() -> Texture2D:
	return _texture("product/logo")


## Optional picture behind every menu screen ("" = plain menu_background_color; none: PBZ-125 animates the menu).
static func menu_background() -> Texture2D:
	return _texture("product/menu_background")


static func menu_background_color() -> Color:
	var value: Variant = ProjectSettings.get_setting("product/menu_background_color", Color(0.1, 0.1, 0.1))
	return value if value is Color else Color(0.1, 0.1, 0.1)


static func _texture(key: String) -> Texture2D:
	var path := str(ProjectSettings.get_setting(key, ""))
	if path == "":
		return null
	var texture := load(path) as Texture2D if ResourceLoader.exists(path) else null
	if texture == null:
		push_warning("%s: '%s' is not a texture; ignored." % [key, path])
	return texture


## Lobby code length (online/lobby_code_length): generated codes, the join field, provider lobby IDs.
static func lobby_code_length() -> int:
	return int(online("lobby_code_length", 6))


## Longest chat message in characters (online/chat_max_length): input fields and host validation.
static func chat_max_length() -> int:
	return int(online("chat_max_length", 200))


## Controller support (game/controller_enabled): false hides the controller settings and prompts
## and ignores controller input (controls.md).
static func controller_enabled() -> bool:
	return bool(ProjectSettings.get_setting("game/controller_enabled", true))


## Default lobby visibility and late-join choice on the Host Game screen (online/*).
static func default_lobby_public() -> bool:
	return bool(online("default_lobby_public", true))


static func default_late_join() -> bool:
	return late_join_allowed() and bool(online("default_late_join", false))


## Painting Ball Z (PBZ-008): new players never join a match in progress (online/late_join_allowed,
## false). Reconnection into a reserved place is separate and stays enabled (recovery.md).
static func late_join_allowed() -> bool:
	return bool(online("late_join_allowed", false))


static func title() -> String:
	return "%s %s" % [game_name(), version()]


static func build_info() -> String:
	var origin := template_origin()
	return "%s %s · protocol %d · Godot %s%s" % [
		game_name(), version(), protocol_version(), Engine.get_version_info().string, " · from " + origin if origin != "" else ""]


## Template provenance (product/template_origin), e.g. "MFT 1.0.0" in a game created from MFT; empty
## in MFT itself. Shown only in diagnostics (F3, logs), never in ordinary menus.
static func template_origin() -> String:
	return str(ProjectSettings.get_setting("product/template_origin", "")).strip_edges()


## Windows file/product version needs four numeric parts ("0.0.1" -> "0.0.1.0").
static func numeric_version() -> String:
	var parts := PackedStringArray()
	for part in version().split("."):
		parts.append(str(part.to_int()))
	while parts.size() < 4:
		parts.append("0")
	return ".".join(parts.slice(0, 4))
