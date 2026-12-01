# Networking (EOS integration, identity, transport)

Provider: Epic Online Services through the **EOSG** GDExtension. Provider-specific code stays behind the provider interface (see Architecture) so Steamworks can be added later.

## Selected integration (Batch 01 Task 03)

| Item | Value |
| --- | --- |
| Extension | Epic Online Services Godot (EOSG) by 3ddelano — github.com/3ddelano/epic-online-services-godot |
| Version | 2.3.1 (2026-09-15), MIT licence |
| Wrapped SDK | EOS C SDK 1.19.1.2 |
| Godot | 4.2+; 2.3.1 release notes: "Fix plugin failing to load on Godot 4.7". `eosg.gdextension` `compatibility_minimum = 4.1` |
| Windows asset | `epic-online-services-godot-windows-<sha>.zip`, 12,596,288 bytes |
| Install path | `res://addons/epic-online-services-godot/` |
| Runtime DLLs | `bin/windows/libeosg.windows.template_{debug.dev,release}.x86_64.dll`, `bin/windows/EOSSDK-Win64-Shipping.dll`, `bin/windows/x64/xaudio2_9redist.dll` |

Evidence: release API listing, `SConstruct` (copies `EOSSDK-Win64-Shipping.dll` and `Bin/x64` into the addon `bin/windows/` at build time, so the release zip carries the EOS runtime — no Epic portal SDK download is needed), `eosg.gdextension` (declares the DLL dependencies), `export_plugin.gd` (adds both DLLs next to the exported exe), and the C++ binding sources at tag 2.3.1.

### Capability check (actual bindings at 2.3.1)

| Capability | Status | API |
| --- | --- | --- |
| Init / shutdown | Exposed | `PlatformInterface` initialize/create/release/shutdown; create options include `cache_directory`, `flags`, `tick_budget_in_milliseconds` |
| Connect auth, Device ID | Exposed | `connect_interface_create_device_id`, `_delete_device_id`, `_login`, `_create_user`, `_get_login_status` |
| Persistent PUID | Possible | Login with `DEVICEID_ACCESS_TOKEN`; create device ID only when missing. **`HAuth.login_anonymous_async` deletes and recreates the device ID every call → new PUID each launch; not used.** |
| Public/private lobbies | Exposed | `create_lobby` options: `permission_level`, `bucket_id`, `presence_enabled`, `allow_invites`, `enable_join_by_id`, `lobby_id` (ID override), RTC room flags |
| Attributes / discovery | Exposed | `EOSGLobbyModification` (lobby + member attributes), `EOSGLobbySearch.set_parameter/set_lobby_id/set_target_user_id/set_max_results/find` |
| Join by code | Planned via ID override + `join_lobby_by_id` | **Unverified until tested live** (Task 16) |
| P2P packets | Exposed | Raw `p2p_*` and `EOSGMultiplayerPeer` (Godot `MultiplayerPeerExtension`): `create_server(socket)`, `create_client(socket, remote_puid)`, `create_mesh`, `get_peer_user_id`, `get_peer_id`, connection-request accept/deny |
| Reliable / unreliable | Exposed | Godot transfer modes map to EOS packet reliability; two internal channels (reliable, unreliable) |
| NAT / relay | Exposed | `p2p_interface_set_relay_control`, `query_nat_type`, `set_port_range` (EOS relays are used automatically when direct fails, per SDK defaults) |
| Multiple local instances | Unverified | Separate processes each own an EOS platform; identity isolation depends on where the Device ID is stored (Task 24) |
| Lobby ownership transfer | Exposed | `lobby_interface_promote_member`; owner change arrives as lobby update |
| Gameplay authority migration | Not provided by EOS | Must be built in MFT (Batch 04); `EOSGMultiplayerPeer` server/client roles are fixed per socket, so migration means re-creating peers to a new host |
| RTC voice | Exposed | Lobby RTC room (`enable_rtc_room`, `join_rtc_room`), `RTCInterface`, `RTCAudioInterface` |
| Per-participant audio | Exposed | `rtc_audio_interface_add_notify_audio_before_render` with `unmixed_audio` → signal `rtc_audio_audio_before_render` carrying `participant_id` + PCM buffer; `send_audio`, `update_receiving`, `update_participant_volume` (Batch 03) |
| Windows export | Supported | Export plugin copies `EOSSDK-Win64-Shipping.dll` and `xaudio2_9redist.dll` beside the exe |
| Licensing | MIT (EOSG). EOS SDK runtime binaries are Epic redistributables shipped with the game under the EOS SDK licence; no developer-portal credentials or tokens ship |

Known limits: `EOSGMultiplayerPeer` keeps one static local user ID per process (one EOS user per instance — fine for MFT). EOSG high-level helpers (`HPlatform`, `HAuth`, `HLobbies`) are sample conveniences; MFT calls the low-level `EOS.*` / `IEOS` API for control over persistence, timeouts and cancellation.

### Rejected alternatives
- **GD-EOS (Daylily-Zeleen)** v0.5.2: last release targets Godot 4.2, README states "lack of testing", SDK not redistributed (must be built with the portal SDK), RTC audio access not documented.
- **Godot EOS (Flying-Rat)** 1.1.0: no documented lobby, P2P, MultiplayerPeer or RTC API; "In Development".
- **Official EOS C# SDK via Godot .NET**: complete API, but needs the portal SDK download and C# glue for every interface, and moves MFT away from the preferred typed GDScript. Kept as fallback if EOSG fails a required capability.

## EOSG local patch
`addons/epic-online-services-godot/eos.gd` line 3458 (`RTCAudio.SendAudioOptions.local_user_id`): `HAuth.product_user_id` → `EOSGRuntime.local_product_user_id`. Upstream referenced the sample `HAuth` autoload, which MFT does not register, so the whole `EOS` class failed to compile. Re-apply after upgrading EOSG. Only the `EOSGRuntime` autoload from the addon is registered; the EOSG editor plugin stays disabled.

## EOS credentials (Task 06)

| File | In Git | Purpose |
| --- | --- | --- |
| `config/eos_credentials.example.cfg` | Yes | Placeholders and instructions |
| `config/eos_credentials.cfg` | **No** (`.gitignore`) | Real values: `[eos] product_id, sandbox_id, deployment_id, client_id, client_secret` |
| `tools/import_eos_credentials.py` | Yes | Converts a `KEY=VALUE` text file (`EOS_PRODUCT_ID=` …) into the real cfg; never prints values |

Path comes from project setting `online/eos_credentials_path`. `net/eos/eos_config.gd` (`EOSConfig.load_from`) validates presence, placeholders (`YOUR_` prefix) and a loose format, and returns errors that name the field but never the value. Exports pack the real cfg into the .pck (export include filter, Task 25), so players never supply credentials. Only a game-client credential (client policy without trusted-server privileges) may be used; anything shipped can be extracted.

**Replacing credentials / using another EOS product:** copy the example to `config/eos_credentials.cfg` (or run `python tools/import_eos_credentials.py <file>`), fill in the five values from the Developer Portal (Product Settings > SDK Download & Credentials). No networking source changes.

Owner status (Batch 01): `Desktop\Creds.txt` has the five keys but empty values, so the importer reports them missing; real EOS tests wait for the values.
