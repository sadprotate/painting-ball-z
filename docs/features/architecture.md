# Architecture and product configuration

## Module layout

| Folder | Responsibility | Provider-specific? |
| --- | --- | --- |
| `core/` | Product configuration (`Product`), logging (`AppLog`), text validation (`TextRules`), instance profiles (`Profile`), local settings (`Settings`) | No |
| `net/` | Online services contract (`NetworkProvider`), async helper, session/lobby/match logic | No |
| `net/eos/` | EOS implementation of `NetworkProvider`, credential loading (`EOSConfig`) | **Yes — only place that calls EOSG** |
| `addons/epic-online-services-godot/` | Third-party EOSG GDExtension (patched, see networking.md) | Yes |
| `addons/mft_export/` | Editor plugin syncing product metadata into Windows exports | No |
| `audio/`, `assets/audio/` | Audio manager, bus layout, replaceable sound library | No |
| `ui/` | Theme, screens, dialogs, overlays (no networking calls except through `Session`/`Online`) | No |
| `world/` | Match world content (Batch 01: placeholder room). Future gameplay goes here | No |
| `tests/` | Headless checks and probe scenes | No |
| `tools/` | Developer scripts (credential import, audio generation); not exported | No |

Autoload order (project.godot `[autoload]`): `EOSGRuntime` (EOSG runtime, ticks the SDK) → `Profile` → `Settings` → later `Audio`, `Online`, `Session`.

Identity rules: the authenticated provider ID (EOS Product User ID) is the stable player identity; display names (`Settings`), transient multiplayer peer IDs and host authority are separate fields and never used as identity. Session state is kept in plain dictionaries keyed by stable ID so it can be serialized for late join and host migration (Batch 04).

## Product configuration (Task 05)

Single source: **project.godot**, editable in the editor under Project > Project Settings (toggle "Advanced Settings"). Read only through `core/product.gd` (`Product`).

| Setting | Meaning |
| --- | --- |
| `application/config/name` | Game name: window title, menus, EOS product name, lobby bucket, export product name. Also names the user data folder (`%APPDATA%\Godot\app_userdata\<name>`) |
| `application/config/version` | Application version (menus, diagnostics, lobby metadata, export file/product version) |
| `product/studio_name` | Developer/studio (export company name, menus) |
| `product/network_protocol_version` | Integer; peers must match exactly. Bump on incompatible network changes |
| `product/max_players` | Default/maximum lobby capacity, clamped to 1..8 (`Product.HARD_MAX_PLAYERS`) |
| `online/*` | Provider (`eos`), credentials path, timeouts, lobby code length, chat limits |

Export metadata: `addons/mft_export/product_export_plugin.gd` overrides the Windows preset's `application/product_name`, `file_description`, `company_name`, `file_version` and `product_version` from `Product` at export time (fields are hidden in the export dialog), so the values are never maintained twice. The plugin must stay enabled (`[editor_plugins]`).

**Renaming the game or changing its version:** edit `application/config/name` / `application/config/version` (and `product/studio_name`) in Project Settings. Nothing else. Changing the name changes the user data folder, so saved settings and the EOS device identity start fresh for the renamed game.

## Instance profiles (Task 24 groundwork)

`core/instance_profile.gd` (autoload `Profile`) chooses where settings and the EOS cache live:
- default (players): `user://settings.cfg`, `user://eos_cache/`
- `-- --profile=<name>`: `user://dev_profiles/<name>/`; `-- --profile=auto`: first free of dev1..dev8.

Lock: `<profile dir>/instance.lock` holds `pid unix_time`, rewritten every 2 s; a lock younger than 6 s blocks a second instance (`Profile.is_locked_elsewhere`, `Profile.startup_error`). PID liveness cannot be used: `OS.is_process_running` only knows processes Godot started itself (tested: three concurrent instances all took dev1).

## Local settings

`core/settings.gd` (autoload `Settings`): ConfigFile at `Profile.settings_path()`. `[player] name` (generated `PlayerNNNN` on first launch), `[audio] <bus>_volume`. Names are validated by `TextRules` (2–16 chars; letters, digits, space, `_ . - '`).

## Tests

- `timeout 40 <godot_console> --headless --path . -s res://tests/core_config_test.gd` — product config, credential validation, name/chat sanitizing. Expected `core_config_test: PASS`.
- Profile locks: start 2–3 `res://tests/probes/profile_probe.tscn -- --profile=auto` instances 1.5 s apart → dev1, dev2, dev3; two default instances → second reports `locked_elsewhere=true`.
- Gotcha: `-s` scripts run before autoloads exist (autoload names fail to compile there) and a script error inside `_init` leaves Godot running — always wrap test commands in `timeout`.

## History
- Batch 01 T04–T05: module layout, `Product`, export metadata plugin, `Profile`, `Settings`, `TextRules`.
