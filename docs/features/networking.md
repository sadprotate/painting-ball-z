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
| RTC voice | Exposed, **verified live (Batch 03)** | Lobby RTC room (`enable_rtc_room`, `local_rtc_options` with manual audio input/output), `RTCInterface`, `RTCAudioInterface`, lobby `hard_mute_member`. Used for all MFT voice: communication.md "Voice architecture" |
| Per-participant audio | Exposed | `rtc_audio_interface_add_notify_audio_before_render` with `unmixed_audio` → signal `rtc_audio_audio_before_render` carrying `participant_id` + PCM buffer; `send_audio`, `update_receiving`, `update_participant_volume` (used since Batch 03) |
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

## Online services, initialization and identity (Tasks 07–08)

- `net/network_provider.gd` (`NetworkProvider`): provider contract: `start()`, `shutdown()`, `cancel_pending()`, lobby coroutines (`create_lobby`, `search_lobbies`, `find_lobby_by_code`, `join_lobby`, `update_lobby`, `leave_lobby`, `is_lobby_member`), transport (`create_host_peer`, `create_client_peer`, `get_peer_user_id`). Signals `status_changed(Status, message)`, `lobby_lost(reason)`. `Status`: OFFLINE, INITIALIZING, AUTHENTICATING, READY, FAILED. Results are `{ok, error (user-facing), ...}`.
- `net/online.gd` (autoload `Online`): creates the provider from `online/provider` (`eos`), starts it at launch, `retry()`, `is_ready()`, `local_user_id()`. Refuses to start when `Profile.is_locked_elsewhere`. Shuts the provider down on exit.
- `net/async_op.gd` (`AsyncOp`): one operation with finite timeout and cancel; the first outcome wins. `EOSProvider._eos_call()` wraps every EOSG callback: matches `client_data` = op id, ignores `OperationWillRetry`, and for create/join keeps listening `LATE_CALLBACK_WINDOW_SEC` (60 s) to destroy/leave lobbies that succeed after a timeout or cancel.
- Init (`EOSProvider._start`): `EOSConfig` → `PlatformInterface.initialize` (product name/version from `Product`) → `create` with `cache_directory = Profile.eos_cache_dir()`, overlay disabled. EOS initializes once per process; Retry re-runs the remaining steps and re-reads credentials. `shutdown()` = release + shutdown at exit.
- Auth: Connect Device ID. Login (`DeviceidAccessToken`); `NotFound` → `create_device_id` → login; `InvalidUser` → `create_user(continuance_token)` → login again (EOSG initializes its P2P mediator only on a successful login callback). `connect_interface_auth_expiration` → silent re-login. No Epic account, launcher or manual credential entry. The display name sent to EOS is cosmetic; identity = PUID (`Online.local_user_id()`).
- Error text: `EOSProvider.describe_result()` maps NoConnection/TimedOut, credential/policy errors and rate limiting to readable messages.

Limitations (verified Batch 01): the EOS SDK stores the Device ID credential in **Windows Credential Manager** (generic credential `eos-sdk:<ProductId>:1`, verified round 3), once per Windows user and EOS product, not in the cache directory. All instances under one Windows account therefore share one PUID, whatever `--profile` they use. Distinct identities on one PC need a second Windows account (run the build with `runas`), or a future developer login (EOS Developer Authentication Tool or OpenID, both needing extra portal setup). Deleting that credential, or using another EOS product, gives that Windows user a new PUID (renaming the game does not).

## Lobbies and transport (Tasks 10, 14–16)

- Creation: lobby ID override `LobbyCode.lobby_id_for(code)` (alphanumeric game prefix + code); collisions (`LobbyLobbyAlreadyExists`/`DuplicateNotAllowed`) retry with a new code up to 5 times. Bucket = game name. Public = `PublicAdvertised`; private = `JoinViaPresence` + `enable_join_by_id`. `presence_enabled=false`, `allow_invites=false`, `disable_host_migration=true` (Batch 01). Batch 03: `enable_rtc_room = Product.voice_enabled()` with `local_rtc_options = EOSProvider.rtc_options()` (manual audio input and output) on create, `JoinLobbyOptions` and `JoinLobbyByIdOptions` (communication.md "Voice architecture"), and `rejoin_after_kick_requires_invite = true` (a kicked member cannot rejoin the lobby by ID; administration.md). `NetworkProvider.create_voice_transport()`: EOS → `EOSVoiceTransport`, local ENet → `PeerVoiceTransport` (dev only), base → null.
- Attributes (neutral key → EOS key): name→NAME, host_name→HOSTNAME, code→CODE, app_version→APPVER, protocol→PROTOCOL, status→STATUS (`waiting|starting|in_match`), late_join→LATEJOIN, public→PUBLIC.
- Code lookup: `EOSGLobbySearch.set_lobby_id`. Verified: lookup by ID returns private (`JoinViaPresence`) lobbies too, while bucket searches never list them. If a lookup returns nothing, the provider tries `join_lobby_by_id` (unknown code → NotFound → "That lobby no longer exists or the code is wrong."). If EOS refuses a details-based join to a private lobby (`LobbyNoPermission`, `LobbyNotAllowed`, `InvalidParameters`), it retries with `join_lobby_by_id`. Joining a private lobby from a second identity is a human test (it needs two identities).
- Searches run one at a time (EOSG's find callback has no request tag).
- Kick (Batch 03): `NetworkProvider.kick_member(user_id)` (host; base no-op). EOS: `LobbyInterface.kick_member` (result logged); with `rejoin_after_kick_requires_invite` the member cannot rejoin by ID. Session exclusion by stable id is enforced in the handshake for every provider (administration.md).
- `lobby_lost` fires on member status Closed (any member), or Kicked/Disconnected (self). Every other member's status change is logged (`Lobby member <puid>: Joined|Left|...`).
- Transport: `EOSGMultiplayerPeer` (`create_server(socket)`, `create_client(socket, host_puid)`), socket `"S" + code`. Public and private lobbies use the identical P2P path; they differ only in how the lobby is found and joined (bucket search + details join vs. ID lookup, with `join_lobby_by_id` fallback).
- P2P lifecycle logging (`_watch_peer`, playtest C04): the host logs each `incoming_connection_request` (`P2P connection request from <puid>`); both sides log `peer_connection_established` (`P2P connected with <puid> (direct|relayed)`), `peer_connection_interrupted` and `peer_connection_closed` with the EOS `ConnectionClosedReason`. `transport_links()` feeds the diagnostics line "Transport link" (direct/relayed per connection). EOS reports nothing while a host is unreachable (verified: no event within 30 s), so the client's own `p2p_connect_timeout_sec` is the only failure signal; a host log without a "connection request" line means the request never reached it.
- **Packet size limit (Batch 02):** `EOSGMultiplayerPeer._put_packet` refuses packets larger than the EOS maximum (1170 bytes; library messages "Failed to send packet. Packet size exceeds limits.") and does not fragment. Every RPC must stay below about 1.1 KB including SceneMultiplayer overhead; gameplay packets are compact binary (architecture.md, "Gameplay architecture"). The local ENet provider has no such limit, so ENet tests alone cannot catch oversize packets: unit tests measure the encoded sizes. EOS P2P does NAT traversal and falls back to Epic relays automatically (default relay control). Godot reliable and unreliable transfer modes are supported.

## Gameplay traffic (Batch 02)
`WorldSync` (`net/world_sync.gd`) uses the same SceneMultiplayer peer as `Session`:
- Players: `_rpc_state` (client→host, unreliable, 37 bytes), `_rpc_states` (host→clients, unreliable, 37 bytes × players), `_rpc_teleport` (host→owner, reliable). Details: player.md "Network synchronization".
- World entities: `_rpc_interact` and `_rpc_release` (client→host requests, reliable), `_rpc_entity_state` (host→clients, reliable, small dictionaries), `_rpc_props` (host→clients, unreliable, 37-byte prop records, ≤ 28 per packet = 1036 bytes). Details: interactions.md.
- Every gameplay packet stays below the 1170-byte EOS limit (unit tests measure them). The world snapshot (sessions.md) is larger (1.5 KB for the test map with one player) and is not sent in Batch 02; Batch 04 must chunk it.

## Development-only local provider
`net/local/enet_provider.gd` (`LocalENetProvider`), selected per instance with `-- --provider=enet`, never by project settings. ENet on 127.0.0.1 (or `--enet-address=`), code → UDP port 24600–24799, no browser, identity `local-<profile>-<hex>` stored in the profile. Used to test session logic without EOS; diagnostics show its name ("LOCAL ENet (dev only, not EOS)"). It is not evidence of EOS connectivity.

## Tests
- `tests/probes/online_probe.tscn` (`-- --profile=<p>`): exit 0 with `status=READY puid=...` when signed in; exit 2 with the message on failure. Batch 01 results: no credentials → clear config error (PASS); fake well-formed credentials → SDK init and platform creation OK, sign-in fails `InvalidCredentials` with a readable message, clean shutdown (PASS). Real sign-in (after the owner filled the credentials): READY; the same PUID across restarts (PASS); a second profile on the same Windows user gets the same PUID (see Limitations).

- `tests/probes/eos_lobby_probe.tscn -- --profile=dev1` (real EOS, one identity): sign-in; public lobby created with ID override, attributes, P2P host socket, listed by bucket search (after an indexing delay of about 5 s: the first search right after creation returned 0), code resolves by ID search; private lobby absent from search, found by ID search; both closed cleanly → PASS (run twice, Batch 01).
- `tests/probes/eos_p2p_probe.tscn -- --profile=dev1` (real EOS, one identity, playtest C04): relay control AllowRelays (NAT type query: EOSG never answers, info only); a client attempt to an unreachable PUID stays "connecting" with no EOS event for 30 s; after closing it, a retry on the same socket and a host on that socket start; a host socket restarts; two private lobbies hosted and left in a row in one process → PASS (Batch 02).
- `client_badcode` on real EOS: format error inline; unknown code → "That lobby no longer exists or the code is wrong." → PASS.
- Exported build: signs in with the packed credentials on this PC → PASS.
- Not verifiable with one identity: joining another player's lobby, EOS P2P handshake/chat/ready/match between two PUIDs, NAT/relay behaviour → HUMAN TEST REQUIRED (desktop + laptop, docs/batch01/PLAYTEST.md).

## Private lobby P2P failure (Batch 02 playtest C04, 2026-12-03)
- Report: laptop hosted a private lobby; the desktop joined by code; "could not establish a peer-to-peer connection to the host (timed out)" (the client's 20 s `p2p_connect_timeout_sec`); retrying failed; public hosting on the laptop seemed unreliable until the game was restarted; then a public session worked, and a Windows network access prompt appeared and was accepted.
- Findings: no regression in the private path. `git diff` against Batch 01 shows no change to `eos_provider.gd`, `lobby_code.gd`, `online.gd`, `async_op.gd` or the `Session` join path; the only Batch 02 session change is the compact roster, which runs after the P2P connection and identically for public lobbies (and an auth problem would have produced a handshake message, not the P2P timeout). The message means the EOS P2P connection itself never formed. Failed-attempt cleanup was checked with real EOS (`eos_p2p_probe`): retry on the same socket, re-hosting and consecutive private lobbies all start cleanly in one process. A private lobby join from a second identity needs two Windows accounts or PCs.
- Likely contributors (unconfirmed): that game process on the laptop (all failures happened there until it was restarted) and Windows Firewall. A new build folder is a new program for Windows Firewall; its prompt can open behind the game window, and the owner saw (and accepted) one only during the later, working session. Not proven: EOS relays normally work through an outbound-only firewall.
- Changes: P2P lifecycle and lobby member logging (above), "Transport link" in diagnostics, and the timeout message now ends with the recovery steps (allow MFT's Windows network access prompt on both computers, it may be hidden behind the game window, then try again). No change to the validated EOS calls.
- HUMAN TEST REQUIRED: private lobby join by code between two PCs (both directions), including a retry after a failed attempt; on failure, collect both computers' logs (the host log shows whether the connection request arrived).

## Intermittent sign-in timeouts (Batch 02 playtest round 3, 2026-12-03) — open, Batch 04
- Report (owner): on the laptop, EOS authentication intermittently timed out after about 15 s; it succeeded after several retries, and multiplayer then worked normally. The desktop was not reported as affected. No logs were collected. Cause unconfirmed.
- What the code shows: sign-in is `EOSProvider._device_login()` through `_eos_call("Sign-in", …)`, limited by `online/operation_timeout_sec` (default 15 s, not overridden in the product config), so a timeout of about 15 s means the EOS Connect login callback did not arrive within MFT's own operation timeout. The sign-in call registers no late-success handler, so an EOS success arriving after the timeout is ignored and the player must press Retry. Not established: whether EOS later answered, failed, or never responded.
- Investigation leads (Batch 04, no conclusion implied): collect the laptop's `godot*.log` from a failing launch (`eos` lines "Sign-in timed out after N seconds." or "Sign-in failed: …" with the EOS result, and the time from initialization to the failure); compare the laptop's network path, DNS and Windows Firewall state; check whether a late login callback arrives after the timeout; then decide between a longer sign-in timeout, automatic retry with backoff, or accepting a late success.

## Runtime dependencies and load failures (Batch 01 playtest fix, 2026-12-02)
- **Failure seen:** on a freshly installed Windows laptop the game ran but F3 showed `Provider: <null>`, sign-in never happened and lobby creation hung. On the desktop the same build worked.
- **Root cause (verified from the PE import tables, `tools/check_dll_dependencies.py`):** `EOSSDK-Win64-Shipping.dll` imports `vcruntime140.dll`, `vcruntime140_1.dll` and `msvcp140.dll` (Microsoft Visual C++ 2015–2022 runtime). A clean Windows install does not have them; the desktop had them in System32 from other software. Windows then refuses `libeosg…dll` ("Error 126: The specified module could not be found"), the EOSG extension does not load, `IEOS` is undefined, every EOS script fails to compile, and the old `Online` failed with it (null provider). Reproduced on this PC by deleting the EOS DLL from a build copy: same Error 126 chain.
- **Fix:** the three runtime DLLs ship app-locally next to `MFT.exe` (Microsoft-supported local deployment; Windows searches the application folder first). `tools/export_windows.ps1` copies them from the installed runtime (`-VcRuntimeDir`, default System32), requires a valid Microsoft signature, and then fails the export if any DLL import is neither in the folder nor part of clean Windows. Verified: the running exported game loads all five EOS/runtime DLLs from its own folder, not System32.
- **Graceful failure:** `Online` checks `Online.is_eos_library_loaded()` (IEOS singleton + EOSG classes) before loading `net/eos/eos_provider.gd` dynamically, so no script references EOS classes when the library is absent. Otherwise it creates an inert `NetworkProvider` labelled `EOS (unavailable)` in FAILED state whose message lists the missing files next to the exe and suggests the Visual C++ Redistributable; `Online.can_retry` is false (Retry hidden). `Online.unavailable_reason()` feeds Session's guard. Expected remaining log noise in that state: EOSG's `runtime.gd` autoload fails to parse (`IEOS` undefined); harmless.
- Licensing note: the Visual C++ runtime files are Microsoft redistributables. Before a public release (Batch 06), re-check the redistribution terms and source them from an official Microsoft redistributable/Visual Studio install.
