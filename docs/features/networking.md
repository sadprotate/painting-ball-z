# Networking (EOS integration, identity, transport)

Actual networking of Painting Ball Z (PBZ). Everything below "Selected integration" is inherited from MFT v1.1.0 unchanged (verified in MFT, not re-verified on real EOS for Painting Ball Z); MFT's original file is archived in `docs/archive/mft-1.1.0/features/networking.md`. Intended Painting Ball Z behaviour is in GAME.md §12; planned work in ROADMAP.md.

## Painting Ball Z network summary (PBZ-00, 2026-12-07)

| Topic | Current behaviour (inherited, verified in MFT) | Painting Ball Z change (task) |
| --- | --- | --- |
| Provider | `NetworkProvider` → `EOSProvider` (EOSG 2.3.1, EOS SDK 1.19.1.2); `LocalENetProvider` with `--provider=enet` for development only | Unchanged |
| EOS configuration | Five values in gitignored `config/eos_credentials.cfg`, packed into the .pck at export | **Shared with MFT temporarily (owner decision)**; file absent in this repository (below) |
| Application isolation | `product/app_id` = `PBZ`: lobby bucket, lobby-ID prefix, handshake and snapshot `game` checks; data folder `Sad Dev/PBZ` | Done by PBZ-00 (below) |
| Lobbies | Public (bucket search, browser) and private (code only); host-chosen name, capacity, late-join option; attributes NAME, HOSTNAME, CODE, APPVER, PROTOCOL, STATUS, LATEJOIN, PUBLIC, EPOCH, PLAYERS, RESERVED | Host match configuration: Team/FFA, capacity 2–8, start minimum 2, shared income, rotation (PBZ-177); no late-join option (PBZ-008) |
| Lobby codes | Six characters (`online/lobby_code_length`), masked while typing/pasting, Show/Copy Code (sessions.md, settings_ui.md) | Unchanged; reskinned (PBZ-126) |
| Identities | EOS Product User ID (device ID sign-in) is the stable identity; names cosmetic; peer IDs transient; ENet identity `local-<profile>-<hex>` | Unchanged; one Windows account = one PUID, shared with MFT while the EOS product is shared |
| Protocol | `product/network_protocol_version` = 5, exact match at browser, handshake and snapshots | Stays 5 until the first incompatible wire change, then 6 (architecture.md policy) |
| Host authority | Host = peer 1; clients send requests to the host only; host maps transport sender → roster identity; `server_relay=false` | All new state host-authoritative (CLAUDE.md §4.2) |
| Validation | Join admission (game = app ID, protocol, capacity, exclusion, late join, reservation; the display version is informational); `WorldSync` request checks (distance, line of sight, ownership); movement plausibility; chat sanitizing and burst limit (5 per 5 s, 200 characters) | Extend movement plausibility (PBZ-026); validate every new request (PBZ-118 audit) |
| Teams, colours, nameplates | `Groups`: parties, teams, colours as a host-owned StateSync section with RPC requests; nameplates (Label3D) read team/colour locally; team mode from project settings; team changes lobby-only | Team/FFA per lobby (PBZ-177), team switching through Tab in matches (PBZ-073), presentation (PBZ-028, PBZ-143) |
| Chat | Text chat through `Session` (all / team / party channels), sanitized, rate-limited, host relays | Kept; voice removed (PBZ-009) |
| Reconnection | Reserved place for `online/reservation_sec` = 180 s, rejoin with saved state, also with late join off | Kept; covers all new state (M07) |
| Host migration | Deliberate transfer and unexpected host loss; successor by join order; authority epoch in socket names and messages; EOS lobby owner promotion (crash migration took about 10 s over EOS in MFT tests) | Kept; restores all new authoritative state exactly once (PBZ-117) |
| State sync / recovery | `StateSync` sections `session`, `admin`, `players`, `entities`, `groups`; envelopes `{format, game, protocol, epoch, seq, match_id, map, …}` sent in ≤ 900-byte chunks by `SnapshotTransfer` | Each new system adds its section (PBZ-012 rule); `map` becomes the arena descriptor (PBZ-179, PBZ-089) |
| Transport limits | EOS packet ≤ 1170 bytes, no fragmentation; reliable and unreliable modes; ENet has no such limit (unit tests measure encoded sizes) | Projectile and event budgets (PBZ-178, PBZ-119) |
| Voice | Lobby RTC voice rooms, proximity voice, intercoms, radios, push-to-talk, voice settings, certificate repair | Removed from the game (PBZ-009, below) |
| Security | Credentials never logged (sanitized EOS SDK log), only game-client credentials shipped, host validates, no anti-cheat claim | Unchanged; development tools stay host-validated |

## Painting Ball Z EOS configuration (temporary shared configuration)

**Owner decision (2026-12-07):** Painting Ball Z keeps the EOS configuration inherited from MFT — the same EOS product, sandbox, deployment and game-client credential — instead of a dedicated product. This is intentional and temporary. Never create a new EOS product, sandbox or deployment, change the credentials, client ID, client secret or client policies, modify anything in the Epic Developer Portal or the original MFT EOS configuration, or print, log or commit credential values (CLAUDE.md §4.4).

Current state of this repository:
- `config/eos_credentials.cfg` does **not** exist (a `git clone` never contains it; it is gitignored). Painting Ball Z therefore cannot sign in to EOS yet: the game shows the inherited readable "credentials not found" error, and `tools/export_windows.ps1` refuses to export without `-AllowMissingCredentials`.
- PBZ-00 did not read, copy or fingerprint MFT's local credentials file. Providing the file (for example by the owner copying MFT's local `config/eos_credentials.cfg`, or running `python tools/import_eos_credentials.py <file>`) is the owner's decision; once present, PBZ-005 records a non-secret fingerprint and the real-EOS probes run.

What application-level isolation separates, and what stays shared:
| Layer | Separated? | How |
| --- | --- | --- |
| Public lobby browser | Yes | EOS lobby `bucket_id` = `Product.app_id()` (`PBZ`); searches filter by that bucket (`net/eos/eos_provider.gd`). MFT's bucket is `MFT` |
| Join by code | Yes | Lobby ID = alphanumeric app ID + code (`LobbyCode.lobby_id_for`: `PBZ7K2QP9`). The same code typed into MFT looks up `MFT7K2QP9` |
| Join handshake | Yes | `Session` admission refuses a hello whose `game` differs: "This lobby belongs to a different game."; protocol must match too |
| Recovery snapshots | Yes | `SnapshotTransfer.envelope_problem` rejects envelopes of another game ("snapshot of another game") or protocol |
| Local data | Yes | `%APPDATA%\Sad Dev\PBZ`: settings, EOS cache directory, rejoin record, logs, ENet lobby records |
| EOS player identity (PUID) | **No** | The EOS SDK keeps the Device ID credential in Windows Credential Manager per Windows user and EOS product (`eos-sdk:<ProductId>:1`), so the same Windows user has the same PUID in MFT and Painting Ball Z |
| EOS product services, quotas, client policy, portal settings, sandbox/deployment | **No** | Shared with MFT; MFT's usage and Painting Ball Z's usage count against the same product |
| EOS product name at SDK initialization | Display only | `PlatformInterface.initialize` sends `Painting Ball Z` / `0.0.1` from `Product`; it does not separate anything |

Consequences: running MFT and Painting Ball Z at the same time on one Windows account means one PUID signed in twice to the same product (the same situation as two MFT profiles on one account, which MFT handled; not tested across the two games). Moving to a dedicated EOS product later is possible only on explicit owner instruction; it would give every player a new PUID (reservations and saved per-player data keyed by PUID would not carry over).

Verification (PBZ-00): automated, without EOS — `core_config_test` (identity, data folder, lobby prefix) PASS; unit `test_pbz_application_isolation` (PBZ hello admitted, MFT protocol-5 hello and O.N.L.Y. protocol-7 hello refused, MFT snapshot envelope rejected) PASS. Real EOS (sign-in, bucket separation, code lookup, two-PC session): NOT RUN, needs the credentials file (NET-15, NET-16).

## No new joins into an active game (PBZ-008)

MFT allows joining a match in progress when the host enables it (`online/default_late_join`, currently `true`, and the Host dialog option "Allow joining a match in progress"). Painting Ball Z forbids new joins after the match starts; reconnection into a reserved place stays (MFT already supports returning to a reserved place with late joining off, archived Batch 04 test B5). PBZ-008 sets the default off, removes the host option and keeps the admission refusal for unknown identities during a match.

## Voice removal plan (PBZ-009)

Painting Ball Z has no voice chat, microphone use or voice settings. Inherited voice spans `Voice` (`audio/voice/`), EOS lobby RTC rooms (`enable_rtc_room = Product.voice_enabled()`), `EOSVoiceTransport` / `PeerVoiceTransport`, voice devices, intercoms, radios and the recorder, push-to-talk (`push_to_talk`, T / LB), per-player voice volume, host global mute (voice only), the voice settings page, voice certificate checks and repair, and F7 voice setup preview. Plan: set `communication/voice_enabled=false` (lobbies are then created without an RTC room, so no voice certificates or microphone are needed), remove every game-facing voice element and the push-to-talk action, keep text chat (all/team/party) and its moderation, and delete or isolate dormant voice code only where keeping it costs more than it saves. Decide in PBZ-009 whether the host's global mute (wire flag `muted`) becomes a text-chat mute, so moderation stays meaningful without voice. Verify that no microphone access is requested.

## Planned Painting Ball Z network extensions

Design rules: host-authoritative, requests validated by sender identity, compact binary packets under 1170 bytes, StateSync section per system, exactly-once effects across migration (event IDs and the authority epoch). Each row is implemented by the named tasks and documented in the feature document named there; nothing here is implemented yet.

| State or event | Authority and transport (planned) | Recovery | Tasks / doc |
| --- | --- | --- | --- |
| Seeds and generation descriptor | Host chooses; reliable broadcast of the canonical descriptor (small) before the round; clients generate | Descriptor + signature in a section; never regenerated by a new host | PBZ-074, PBZ-089; generation.md |
| Deterministic generation, signature | Every peer builds the arena from the descriptor and reports its signature; mismatch → bounded fallback (layout through `SnapshotTransfer`) or graceful failure | Arena identity in the envelope `map` field | PBZ-075–089, PBZ-179 |
| World state (moving/breaking platforms, hazards, portals) | Host-owned phase clocks; deterministic motion from shared time where possible, otherwise `net_entity` states | `entities` section, phase times | PBZ-097, PBZ-098, PBZ-114 |
| Projectiles | Client fire request (sequence, time, aim); host validates cadence/resources and simulates authoritatively; clients draw visual projectiles from fire events; host sends terminal results (hit/miss, body/head, target) | Pending-shot ledger or documented safe resolution | PBZ-178, PBZ-038–040; combat.md |
| Knockback | Host decides the impulse from a confirmed hit; reliable message to the victim's owner, who applies it; plausibility check allows it | Velocity is in the player state | PBZ-024, PBZ-045, PBZ-026 |
| Movement and collision | Owner-simulated `CharacterBody3D`, host plausibility check extended for dodges, jumps, pads, portals, gravity, purchased speed | `players` section | PBZ-014–026; movement.md |
| Scoring, accuracy chains, attribution | Host only, from authoritative shot results and deaths; unique event IDs | Ledger section | PBZ-041–050, PBZ-056 |
| Auras and bounties | Host derives tier from scoring; broadcast tier changes; cosmetic only | In the scoring section | PBZ-058 |
| Loot | Host decides pickups (first valid arrival), once-only reward IDs | Loot availability + transaction IDs | PBZ-109, PBZ-110 |
| Wallets, shared income | Host-owned integers; idempotent transactions | Wallet section | PBZ-061, PBZ-062 |
| Upgrades and shop | Client purchase request; host validates phase, price, prerequisites, wallet; atomic | Build + wallet section | PBZ-063–067 |
| Respawn and protection | Host timers; protection ends on host-confirmed fire | Phase/timer section | PBZ-053–055 |
| Hazards and portals | Host decides lethal outcomes and attribution; portal transforms deterministic from the descriptor | Descriptor + entities | PBZ-099–104 |
| Rounds, cycles, results | Host phase machine with round/cycle IDs and host-clock timers; late messages from finished rounds rejected | Phase section | PBZ-051, PBZ-059, PBZ-068 |
| Extended sessions, endless | Host choice after the tenth round; endless freezes the economy | Phase + economy flags | PBZ-069–072 |
| Team switching in a match | Client request through Tab; host validates; Groups section updated | `groups` section | PBZ-073 |
| All of the above after reconnection or migration | Restored exactly once; stale-epoch messages rejected; no duplicate rewards, deaths, purchases or pickups | — | PBZ-112–122 |

Provider: Epic Online Services through the **EOSG** GDExtension. Provider-specific code stays behind the provider interface (architecture.md). Painting Ball Z has no Steam integration.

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
| Gameplay authority migration | Not provided by EOS | Built in MFT (Batch 04, recovery.md); `EOSGMultiplayerPeer` server/client roles are fixed per socket, so migration re-creates peers to the new host on a new epoch socket |
| Lobby ownership transfer | Exposed | `promote_member` (`EOSProvider.promote_member`), member status `Promoted` → `NetworkProvider.lobby_owner_changed(owner)`; automatic promotion after an owner disconnect when host migration is enabled (timing unverified, human test) |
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

MFT status (inherited record): real game-client credentials have been configured in MFT's own folder on PG's PC since the MFT Batch 01 playtest. Painting Ball Z status: no credentials file yet ("Painting Ball Z EOS configuration" above).

## Configuring another game's EOS project (inherited MFT guidance)
**Painting Ball Z exception:** MFT's guidance below says a derived game uses its own EOS product. By owner decision Painting Ball Z temporarily shares MFT's EOS configuration instead ("Painting Ball Z EOS configuration" above); the steps below apply if the owner later instructs a dedicated product. A game derived from MFT normally uses **its own** EOS product, sandbox, deployment and client; no networking source changes are needed. Every EOS project value is in one file, `config/eos_credentials.cfg`, plus the identity values in project.godot. Never ship MFT's credentials in another game and never point a separately named game at MFT's deployment. Batch 06 review: the MFT configuration was not changed, no credential was rotated, no EOS project was created and the owner's Epic account was not touched.
| What | Where | Ships with the game? |
| --- | --- | --- |
| Display name (EOS product name at SDK init), version | `application/config/name`, `application/config/version` (architecture.md) | Yes (project settings) |
| Application ID (public lobby bucket, handshake, lobby-ID prefix) | `product/app_id` (architecture.md "Product configuration"; Batch 06 Task 48) | Yes (project settings) |
| Local data folder (EOS device identity cache, settings) | `application/config/custom_user_dir_name` | Yes (project settings) |
| Network compatibility | `product/network_protocol_version` (bump on incompatible changes; separate from the display version) | Yes |
| Product ID, Sandbox ID, Deployment ID | `config/eos_credentials.cfg` `[eos] product_id`, `sandbox_id`, `deployment_id` (Developer Portal > Product Settings; the deployment selects the sandbox's environment, e.g. Live) | Yes, packed in `<Game>.pck` |
| Client ID and client secret | same file, `client_id`, `client_secret`: a **game-client** credential whose client policy allows device-ID sign-in (Connect), lobbies, P2P and voice, and has no trusted-server privileges | Yes, packed in `<Game>.pck` (extractable by design, therefore restricted) |
| Developer Portal accounts, organization/admin tokens, trusted-server or other privileged client credentials | never in the project | **Never** |
| Provider choice | `online/provider` (`eos`); credentials path `online/eos_credentials_path` | Yes |
| Voice certificate checks and repair | none: Epic's public endpoints and roots are the same for every product (communication.md) | n/a |

Steps for a new game:
1. Start from a clean copy: a `git clone` has no `config/eos_credentials.cfg` (gitignored); after a plain folder copy, delete that file first.
2. In project.godot set the display name, version, `product/app_id`, `custom_user_dir_name` and `product/template_origin` (architecture.md "Product configuration"); keep or reset the protocol version.
3. In the Developer Portal (the game's own organization/product, done by its owner): create the product with a sandbox and deployment, enable the EOS services MFT uses (Connect with device ID, Lobbies with RTC voice rooms, P2P) and create a client with a game-client policy.
4. Copy `config/eos_credentials.example.cfg` to `config/eos_credentials.cfg` or run `python tools/import_eos_credentials.py <KEY=VALUE file>`, and fill the five values. Never commit the file.
5. Verify (below), then export with `tools/export_windows.ps1` (validates the values without printing them and packs them into the .pck).

What can be verified where:
| Check | Needs |
| --- | --- |
| The five values are present, not placeholders, loosely well-formed (`EOSConfig.load_from`, `tools/export_windows.ps1`); the file is gitignored and only packed into the .pck; the ZIP holds no standalone credential file (`-Zip` check) | Local only |
| Identity separation: new `app_id` changes the lobby bucket, handshake and lobby-ID prefix; new data folder keeps settings and device identity apart (`core_config_test`, ENet pairs) | Local only (ENet; no EOS) |
| SDK initialization and device-ID sign-in (`online_probe`: READY + PUID) | The game's live EOS product |
| Lobby create/search/join by code, attributes, owner migration (`eos_lobby_probe`, `browser_probe`) | Live product with Lobbies enabled in the client policy |
| P2P transport and handshake (`eos_p2p_probe`), voice rooms (`voice_solo_probe`) | Live product with P2P and voice; a two-PC playtest for real connectivity |
Wrong but well-formed values can only fail at SDK initialization or sign-in (the provider reports a readable failure and never logs the values); this was not exercised with another product. The local checks above were verified in MFT; sign-in and lobby checks of a separately configured product cannot be verified until that product exists (Batch 06 Task 51 created none).

## Online services, initialization and identity (Tasks 07–08)

- `net/network_provider.gd` (`NetworkProvider`): provider contract: `start()`, `shutdown()`, `cancel_pending()`, lobby coroutines (`create_lobby`, `search_lobbies`, `find_lobby_by_code`, `join_lobby`, `update_lobby`, `leave_lobby`, `is_lobby_member`), transport (`create_host_peer`, `create_client_peer`, `get_peer_user_id`). Signals `status_changed(Status, message)`, `lobby_lost(reason)`. `Status`: OFFLINE, INITIALIZING, AUTHENTICATING, READY, FAILED. Results are `{ok, error (user-facing), ...}`.
- `net/online.gd` (autoload `Online`): creates the provider from `online/provider` (`eos`), starts it at launch, `retry()`, `is_ready()`, `local_user_id()`. Refuses to start when `Profile.is_locked_elsewhere`. Shuts the provider down on exit.
- `net/async_op.gd` (`AsyncOp`): one operation with finite timeout and cancel; the first outcome wins. `EOSProvider._eos_call()` wraps every EOSG callback: matches `client_data` = op id, ignores `OperationWillRetry`, and for create/join keeps listening `LATE_CALLBACK_WINDOW_SEC` (60 s) to destroy/leave lobbies that succeed after a timeout or cancel.
- Init (`EOSProvider._start`): `EOSConfig` → `PlatformInterface.initialize` (product name/version from `Product`) → `create` with `cache_directory = Profile.eos_cache_dir()`, overlay disabled. EOS initializes once per process and the platform is created once with the credentials read at start: Retry re-runs the steps that failed but keeps those values, so edited credentials need a restart (the configuration error says so; B06-E05). `shutdown()` = release + shutdown at exit.
- Auth: Connect Device ID. Login (`DeviceidAccessToken`); `NotFound` → `create_device_id` → login; `InvalidUser` → `create_user(continuance_token)` → login again (EOSG initializes its P2P mediator only on a successful login callback). `connect_interface_auth_expiration` → silent re-login. No Epic account, launcher or manual credential entry. The display name sent to EOS is cosmetic; identity = PUID (`Online.local_user_id()`).
- Error text: `EOSProvider.describe_result()` maps NoConnection/TimedOut, credential/policy errors and rate limiting to readable messages.

Limitations (verified Batch 01): the EOS SDK stores the Device ID credential in **Windows Credential Manager** (generic credential `eos-sdk:<ProductId>:1`, verified round 3), once per Windows user and EOS product, not in the cache directory. All instances under one Windows account therefore share one PUID, whatever `--profile` they use. Distinct identities on one PC need a second Windows account (run the build with `runas`), or a future developer login (EOS Developer Authentication Tool or OpenID, both needing extra portal setup). Deleting that credential, or using another EOS product, gives that Windows user a new PUID (renaming the game does not).

## Lobbies and transport (Tasks 10, 14–16)

- Creation: lobby ID override `LobbyCode.lobby_id_for(code)` (alphanumeric game prefix + code); collisions (`LobbyLobbyAlreadyExists`/`DuplicateNotAllowed`) retry with a new code up to 5 times. Bucket = `Product.app_id()` (`PBZ`). Public = `PublicAdvertised`; private = `JoinViaPresence` + `enable_join_by_id`. `presence_enabled=false`, `allow_invites=false`, `disable_host_migration=false` (Batch 04: the lobby survives the host leaving, so the gameplay host can move; Batch 01 had it disabled; End Session still destroys it). Batch 03: `enable_rtc_room = Product.voice_enabled()` with `local_rtc_options = EOSProvider.rtc_options()` (manual audio input and output) on create, `JoinLobbyOptions` and `JoinLobbyByIdOptions` (communication.md "Voice architecture"), and `rejoin_after_kick_requires_invite = true` (a kicked member cannot rejoin the lobby by ID; administration.md). `NetworkProvider.create_voice_transport()`: EOS → `EOSVoiceTransport`, local ENet → `PeerVoiceTransport` (dev only), base → null.
- Attributes (neutral key → EOS key): name→NAME, host_name→HOSTNAME, code→CODE, app_version→APPVER, protocol→PROTOCOL, status→STATUS (`waiting|starting|in_match`), late_join→LATEJOIN, public→PUBLIC; Batch 04: epoch→EPOCH (authority epoch), players→PLAYERS (connected), reserved→RESERVED (reserved places). Only the owner updates them (`update_lobby`). `lobby_lost_kind` (`closed|kicked|disconnected`) tells recovery why the lobby was lost; `leave_lobby(keep_open)` leaves without destroying when the host hands over; `lobby_owner_id()`, `current_lobby()`, `has_lobby_service()` (EOS true, ENet false).
- Code lookup: `EOSGLobbySearch.set_lobby_id`. Verified: lookup by ID returns private (`JoinViaPresence`) lobbies too, while bucket searches never list them. If a lookup returns nothing, the provider tries `join_lobby_by_id` (unknown code → NotFound → "That lobby no longer exists or the code is wrong."). If EOS refuses a details-based join to a private lobby (`LobbyNoPermission`, `LobbyNotAllowed`, `InvalidParameters`), it retries with `join_lobby_by_id`. Joining a private lobby from a second identity is a human test (it needs two identities).
- Searches run one at a time (EOSG's find callback has no request tag).
- Kick (Batch 03): `NetworkProvider.kick_member(user_id)` (host; base no-op). EOS: `LobbyInterface.kick_member` (result logged); with `rejoin_after_kick_requires_invite` the member cannot rejoin by ID. Session exclusion by stable id is enforced in the handshake for every provider (administration.md).
- `lobby_lost` fires on member status Closed (any member), or Kicked/Disconnected (self). Every other member's status change is logged (`Lobby member <puid>: Joined|Left|...`).
- Transport: `EOSGMultiplayerPeer` (`create_server(socket)`, `create_client(socket, host_puid)`), socket `"S" + code` for epoch 0 and `"S" + code + "E" + epoch` after a host change (alphanumeric only: EOSG refuses `-`, "Socket id is not valid", found by `eos_lobby_probe`) (`create_host_peer(epoch)`, `create_client_peer(host, epoch)`), so peers of different authority epochs never exchange packets. Public and private lobbies use the identical P2P path; they differ only in how the lobby is found and joined (bucket search + details join vs. ID lookup, with `join_lobby_by_id` fallback).
- P2P lifecycle logging (`_watch_peer`, playtest C04): the host logs each `incoming_connection_request` (`P2P connection request from <puid>`); both sides log `peer_connection_established` (`P2P connected with <puid> (direct|relayed)`), `peer_connection_interrupted` and `peer_connection_closed` with the EOS `ConnectionClosedReason`. `transport_links()` feeds the diagnostics line "Transport link" (direct/relayed per connection). EOS reports nothing while a host is unreachable (verified: no event within 30 s), so the client's own `p2p_connect_timeout_sec` is the only failure signal; a host log without a "connection request" line means the request never reached it.
- **Packet size limit (Batch 02):** `EOSGMultiplayerPeer._put_packet` refuses packets larger than the EOS maximum (1170 bytes; library messages "Failed to send packet. Packet size exceeds limits.") and does not fragment. Every RPC must stay below about 1.1 KB including SceneMultiplayer overhead; gameplay packets are compact binary (architecture.md, "Gameplay architecture"). The local ENet provider has no such limit, so ENet tests alone cannot catch oversize packets: unit tests measure the encoded sizes. EOS P2P does NAT traversal and falls back to Epic relays automatically (default relay control). Godot reliable and unreliable transfer modes are supported.

## Gameplay traffic (Batch 02)
`WorldSync` (`net/world_sync.gd`) uses the same SceneMultiplayer peer as `Session`:
- Players: `_rpc_state` (client→host, unreliable, 37 bytes), `_rpc_states` (host→clients, unreliable, 37 bytes × players), `_rpc_teleport` (host→owner, reliable). Details: player.md "Network synchronization".
- World entities: `_rpc_interact` and `_rpc_release` (client→host requests, reliable), `_rpc_entity_state` (host→clients, reliable, small dictionaries), `_rpc_props` (host→clients, unreliable, 37-byte prop records, ≤ 28 per packet = 1036 bytes). Details: interactions.md.
- Every gameplay packet stays below the 1170-byte EOS limit (unit tests measure them). The world snapshot (sessions.md) is larger (1.5 KB for the test map with one player) and is not sent in Batch 02; Batch 04 must chunk it.

## Development-only local provider
`net/local/enet_provider.gd` (`LocalENetProvider`), selected per instance with `-- --provider=enet`, never by project settings. ENet on 127.0.0.1 (or `--enet-address=`), code → UDP port 24600–24799, no browser, identity `local-<profile>-<hex>` stored in the profile. Used to test session logic without EOS; diagnostics show its name ("LOCAL ENet (dev only, not EOS)"). It is not evidence of EOS connectivity. Batch 04: the port also depends on the epoch; a shared local lobby record (`user://enet_lobbies/<code>.cfg`, written by the host on create/update, deleted when it closes the lobby) gives other local instances the lobby's status, late join, players, reserved, epoch and host for code lookups; no lobby service, so the recovery arbiter is the deterministic `HostSelector` rule.

## Tests
- `tests/probes/online_probe.tscn` (`-- --profile=<p>`): exit 0 with `status=READY puid=...` when signed in; exit 2 with the message on failure. Batch 01 results: no credentials → clear config error (PASS); fake well-formed credentials → SDK init and platform creation OK, sign-in fails `InvalidCredentials` with a readable message, clean shutdown (PASS). Real sign-in (after the owner filled the credentials): READY; the same PUID across restarts (PASS); a second profile on the same Windows user gets the same PUID (see Limitations).

- `tests/probes/eos_lobby_probe.tscn -- --profile=dev1` (real EOS, one identity): sign-in; public lobby created with ID override, attributes, P2P host socket, listed by bucket search (after an indexing delay of about 5 s: the first search right after creation returned 0), code resolves by ID search; private lobby absent from search, found by ID search; both closed cleanly → PASS (run twice, Batch 01).
- `tests/probes/eos_p2p_probe.tscn -- --profile=dev1` (real EOS, one identity, playtest C04): relay control AllowRelays (NAT type query: EOSG never answers, info only); a client attempt to an unreachable PUID stays "connecting" with no EOS event for 30 s; after closing it, a retry on the same socket and a host on that socket start; a host socket restarts; two private lobbies hosted and left in a row in one process → PASS (Batch 02).
- `client_badcode` on real EOS: format error inline; unknown code → "That lobby no longer exists or the code is wrong." → PASS.
- Exported build: signs in with the packed credentials on this PC → PASS.
- Not verifiable with one identity: joining another player's lobby, EOS P2P handshake/chat/ready/match between two PUIDs, NAT/relay behaviour. Since then human-validated by the owner on a desktop + laptop (Batch 01–05 playtests: lobbies, join by code, P2P, matches, voice). Not tested: PCs on different networks (NAT traversal, relays) and three or more players (Batch 06 human tests).

## Private lobby P2P failure (Batch 02 playtest C04, 2026-12-03)
- Report: laptop hosted a private lobby; the desktop joined by code; "could not establish a peer-to-peer connection to the host (timed out)" (the client's 20 s `p2p_connect_timeout_sec`); retrying failed; public hosting on the laptop seemed unreliable until the game was restarted; then a public session worked, and a Windows network access prompt appeared and was accepted.
- Findings: no regression in the private path. `git diff` against Batch 01 shows no change to `eos_provider.gd`, `lobby_code.gd`, `online.gd`, `async_op.gd` or the `Session` join path; the only Batch 02 session change is the compact roster, which runs after the P2P connection and identically for public lobbies (and an auth problem would have produced a handshake message, not the P2P timeout). The message means the EOS P2P connection itself never formed. Failed-attempt cleanup was checked with real EOS (`eos_p2p_probe`): retry on the same socket, re-hosting and consecutive private lobbies all start cleanly in one process. A private lobby join from a second identity needs two Windows accounts or PCs.
- Likely contributors (unconfirmed): that game process on the laptop (all failures happened there until it was restarted) and Windows Firewall. A new build folder is a new program for Windows Firewall; its prompt can open behind the game window, and the owner saw (and accepted) one only during the later, working session. Not proven: EOS relays normally work through an outbound-only firewall.
- Changes: P2P lifecycle and lobby member logging (above), "Transport link" in diagnostics, and the timeout message now ends with the recovery steps (allow the game's Windows network access prompt on both computers, it may be hidden behind the game window, then try again). No change to the validated EOS calls.
- Later playtests joined private lobbies by code between the two PCs (Batch 03 voice tests: "same lobby and match"; Batch 04 B1 not reported separately). Not specifically reported: the other direction and a retry after a failed attempt. On a failure, collect both computers' logs (the host log shows whether the connection request arrived).

## Intermittent sign-in timeouts (Batch 02 playtest round 3, 2026-12-03) — mitigated in Batch 04, cause unconfirmed
- Report (owner): on the laptop, EOS authentication intermittently timed out after about 15 s; it succeeded after several retries, and multiplayer then worked normally. The desktop was not reported as affected. No logs were collected. Cause unconfirmed.
- What the code shows: sign-in is `EOSProvider._device_login()` through `_eos_call("Sign-in", …)`, limited by `online/operation_timeout_sec` (default 15 s, not overridden in the product config), so a timeout of about 15 s means the EOS Connect login callback did not arrive within MFT's own operation timeout. The sign-in call registers no late-success handler, so an EOS success arriving after the timeout is ignored and the player must press Retry. Not established: whether EOS later answered, failed, or never responded.
- Investigation leads (Batch 04, no conclusion implied): collect the laptop's `godot*.log` from a failing launch (`eos` lines "Sign-in timed out after N seconds." or "Sign-in failed: …" with the EOS result, and the time from initialization to the failure); compare the laptop's network path, DNS and Windows Firewall state; check whether a late login callback arrives after the timeout; then decide between a longer sign-in timeout, automatic retry with backoff, or accepting a late success.
- **Batch 04 Task 39 (mitigation, not a diagnosis):** `EOSProvider._device_login` now retries a timed-out sign-in automatically (`online/sign_in_attempts`, default 3; waits `SIGN_IN_RETRY_SEC` 2 s then 5 s; status "Signing in to Epic Online Services (attempt N of 3)..."), and keeps listening for the timed-out attempt's answer: a late success is logged ("Sign-in answer (Success) arrived N s after the attempt started, after its timeout.") and used instead of another attempt ("Using the late sign-in answer of attempt N."). Other failures are not retried (they are not transient). Verified with real EOS (`online_probe`, dev1): normal sign-in unchanged; with a temporary `override.cfg` setting `online/operation_timeout_sec=0.3` the first attempt timed out, its success arrived 0.5 s after the start and was used → READY. The override file was removed and is never committed. The logs now show whether the laptop's EOS answers late or not at all. Out of scope by the owner's brief: router, Wi-Fi, firewall and ISP investigation. HUMAN TEST: note whether the laptop still needs manual retries and send its `godot*.log` if so.
- **Batch 06 (B06-E01, E04):** a token refresh (`_on_auth_expiration`) runs `_device_login(quiet = true)` and never changes the provider status (a retried refresh used to leave it "Signing in..." for good). After the last attempt times out, a late success is still awaited for `SIGN_IN_FINAL_GRACE_SEC` (5 s); earlier attempts use a late answer as soon as it arrives.
- Batch 04 playtest (2026-12-04): no laptop sign-in observation or log reported; the question stays open for Batch 06 (technical uncertainty, not a confirmed defect).
- Batch 06 final validation (2026-12-05): EOS sign-in succeeded on the desktop and the laptop; attempt counts were not reported. The cause stays unconfirmed; not claimed fixed.

## Lobby voice room and EOS SDK log (MFT Batch 03 round 4, BUG-001)
The voice room part goes away with PBZ-009; the EOS SDK log and clock check stay.
- **Lobby voice room:** `create_lobby` / `join_lobby` set `enable_rtc_room` / `local_rtc_options` (`EOSProvider.rtc_options()`), so EOS joins the lobby's RTC room by itself as part of the lobby join and rejoins it after interruptions. EOSG 2.3.1 implements `EOS_Lobby_JoinRTCRoom` / `LeaveRTCRoom` in C++ but does not bind them (no `IEOS_BIND_METHOD`; only the `lobby_interface_join_rtc_room_callback` signals exist): **MFT cannot start a new voice room attempt**; the voice transport's FAILED state keeps checking (round 3) but only a lobby leave and rejoin makes EOS try again. A local EOSG patch (§"EOSG local patch") would be needed to add it.
- **Evidence recorded (`EOSProvider`, "Voice room and connection evidence"):** `rtc_interface_room_before_join` (registered after sign-in, logged "EOS is joining a voice room (#tag)"); `lobby_interface_rtc_room_connection_changed_callback` always logged ("Lobby voice room connected / disconnected (reason …)"), also before the voice transport starts (round 3 dropped those); after creating or joining a lobby, when voice starts and after the 20 s voice timeout, "Lobby voice room <context>: name #tag (<result>), connected yes/no (<result>); EOS join notifications N, connection events N; network online" (`log_rtc_room`, `query_rtc_room`: a room name is accepted only with `Success`; EOSG leaves its buffer unset on failure); `rtc_summary()` for F3 and the periodic voice log. Room names appear only as a fingerprint `#xxxxxxxx` (`room_tag`, a hash: equal on every PC in the same room).
- **Clock check (after sign-in):** compares this PC's Unix time with the `iat` (issued-at) claim of the Connect ID token Epic just issued (`copy_id_token`; only the payload's issue time is decoded, the token is never logged) and logs "Clock check: this PC's clock is within 5 s of / N ahead of / behind Epic's sign-in time (local time zone UTC±hh:mm)"; a warning above 2 min. A PC whose displayed time is wrong only because of its time zone shows "within 5 s" with a different zone. Also logs the EOS network status.
- **EOS SDK log (`net/eos/eos_sdk_log.gd`, `EOSSdkLog`, child of the provider):** EOSG sets the SDK log callback at `EOS_Initialize` and emits `logging_interface_callback` from whichever EOS thread logs; until round 4 MFT ignored it, so EOS's own explanation of a failure never reached the logs. Messages are queued under a mutex and written on the main thread as `[eos-sdk] <category> <level>: <message>`. Levels (set after initialization, `apply_levels`): all categories Warning, `Rtc`/`RTCAdmin`/`Lobby` Info; user arg `--eos-log=off|warning|info|verbose` (verbose: those and `P2P` at Verbose). Each line is sanitized (`EOSSdkLog.sanitize`, unit-tested): JSON web tokens, bearer/basic values, `key=value`, `key: value` and JSON secrets, URL query strings, URL path segments of 20+ characters, IPv4/IPv6 addresses (compressed forms too; version numbers such as 1.19.1.2 are masked as `<ip>` as well), the configured product/client values and the current lobby code are removed, lobby IDs become `<lobby>`, room names their fingerprint; a pattern that cannot be used drops the line (fails closed, Batch 06 O-02); 400 characters at most; repeats are collapsed; Info lines are rate-limited (bursts of 200, then 20/s, a voice room join logs about 40 lines in one second), warnings and errors always written. The last RTC/lobby warning is kept for F3 and the timeout log line.
- **Host sequence observed (desktop, dev1, 2026-12-03), for comparing with a joiner's log:** `LogEOSRTC [Core] Initializing LibRTC` at platform creation → lobby created "has an associated RTC Room" → `RTCAudio UpdateSending/UpdateInput/UpdateOutput … Result=[EOS_Success]` → `RTCRoom JoinRoom. Tag=[LobbyApi] MsUrl=[wss://signaling-service-prod.<region>.live.rtcp.on.epicgames.com/…] Features=[Audio]` → "EOS is joining a voice room" → `[MediaService] Control channel connected` → `[Rtcp] PeerConnection has been created` → "Lobby voice room connected" → `[Core] Connection to the conference succeeded` → `RTCRoom Participant connected to room` (about 1 s in total). Leaving: `RTCRoom LeaveRoom` → `Conference End. ResultCode=[…]`. EOS also warns once that `EOS_RTCAudio_SendAudio should not be called in a game thread context` (performance advice; sending works).
- **TLS trust (round 5):**
  - The SDK's HTTP (sign-in, lobby REST) uses libcurl with Windows' Schannel, so Windows verifies those certificates and fetches missing roots by itself.
  - Its websockets (lobby notifications at `api.epicgames.dev`, voice signaling at `signaling-service-prod.<region>.live.rtcp.on.epicgames.com`) use libwebsockets with OpenSSL 1.1.1n, trusting only the roots copied from the Windows `ROOT` store. Windows never fetches roots on their behalf.
  - Voice signaling chains to `Amazon Root CA 1` (cross-signed by `Starfield Services Root CA G2`), so a PC whose store lacks both rejects it: "unable to get local issuer certificate … depth=2" in `[eos-sdk]`.
  - The voice transport fails with a certificate message, and `EOSCertificates` checks the store and the server and offers the player-started repair (communication.md "Voice certificate failure").
  - The SDK has no option for a certificate bundle.
- **Round 3/4 laptop failure:** the joiner was never in the room because the certificate was rejected (round 4 log; communication.md "Voice certificate failure"). The laptop's store contents are not confirmed yet.

## Runtime dependencies and load failures (Batch 01 playtest fix, 2026-12-02)
- **Failure seen:** on a freshly installed Windows laptop the game ran but F3 showed `Provider: <null>`, sign-in never happened and lobby creation hung. On the desktop the same build worked.
- **Root cause (verified from the PE import tables, `tools/check_dll_dependencies.py`):** `EOSSDK-Win64-Shipping.dll` imports `vcruntime140.dll`, `vcruntime140_1.dll` and `msvcp140.dll` (Microsoft Visual C++ 2015–2022 runtime). A clean Windows install does not have them; the desktop had them in System32 from other software. Windows then refuses `libeosg…dll` ("Error 126: The specified module could not be found"), the EOSG extension does not load, `IEOS` is undefined, every EOS script fails to compile, and the old `Online` failed with it (null provider). Reproduced on this PC by deleting the EOS DLL from a build copy: same Error 126 chain.
- **Fix:** the three runtime DLLs ship app-locally next to the exe (`PBZ.exe`) (Microsoft-supported local deployment; Windows searches the application folder first). `tools/export_windows.ps1` copies them from the installed runtime (`-VcRuntimeDir`, default System32), requires a valid Microsoft signature, and then fails the export if any DLL import is neither in the folder nor part of clean Windows. Verified: the running exported game loads all five EOS/runtime DLLs from its own folder, not System32.
- **Graceful failure:** `Online` checks `Online.is_eos_library_loaded()` (IEOS singleton + EOSG classes) before loading `net/eos/eos_provider.gd` dynamically, so no script references EOS classes when the library is absent. Otherwise it creates an inert `NetworkProvider` labelled `EOS (unavailable)` in FAILED state whose message lists the missing files next to the exe and suggests the Visual C++ Redistributable; `Online.can_retry` is false (Retry hidden). `Online.unavailable_reason()` feeds Session's guard. Expected remaining log noise in that state: EOSG's `runtime.gd` autoload fails to parse (`IEOS` undefined); harmless.
- Licensing note: the Visual C++ runtime files are Microsoft redistributables. Before a public release (Batch 06), re-check the redistribution terms and source them from an official Microsoft redistributable/Visual Studio install.

## Batch 06 corrections (docs/archive/mft-1.1.0/batch06/BUG_REGISTER.md)
- Lobby search (B06-E02): EOSG search callbacks carry no request tag. After a search timed out or was cancelled, `_run_search` marks `_stale_search` and the next search first waits up to `STALE_SEARCH_WAIT_SEC` (5 s) for the abandoned answer, so it cannot complete the new search.
- Late join answers (B06-E03): an answer after its timeout releases its lobby only when that is not the lobby this PC is in now (a retry may have joined it meanwhile).
- Voice failure flag (B06-E06): a connected voice room of the current lobby clears `rtc.failure` and the SDK-log classification.
- Host actions (B06-E07): kick and hard-mute results are logged through `_log_call`, matched to their own request (`client_data`).
- Closing during sign-in (B06-E08): `_fail_auth` logs "Sign-in stopped: the application is closing." (info) during shutdown instead of a sign-in failure. EOSG then prints "Failed to add connection … callback" from its P2P mediator (platform released with a login pending): addon-internal, harmless, accepted.
- Late-answer listeners (B06-E09): handlers kept on an EOSG signal after a timeout (`LATE_CALLBACK_WINDOW_SEC`) are tracked in `_late_listeners` and disconnected in `shutdown()`; quitting within that window used to crash the engine at exit.
- Verified: compile, real EOS single-identity probes (sign-in, lobbies, browser, P2P) PASS on 2026-12-04; token refresh is not reproducible on demand.
- Task 08 lifecycle checks (real EOS, dev1; `online_probe` options `--quit-after-ms=N`, `--retry=same|default`; temporary `override.cfg` removed after each run): three launches READY with the same PUID and clean exits; quit at 0/400/1500 ms during startup: clean; forced sign-in timeout (`operation_timeout_sec=0.3`): late answer used, READY, clean exit (after E09); missing credentials file: clear FAILED message, then restoring the path and Retry: READY; fake well-formed credentials: `InvalidCredentials` message, Retry fails again cleanly ("Retry keeps the values it started with"), the real profile's PUID unchanged afterwards. `offline_guard` (provider unavailable, app usable), `bad_code` (EOS) PASS. Laptop sign-in timeouts, software level: no cause found in the code; the timed-out path now logs and exits cleanly (E09). Not claimed fixed; HUMAN: send the laptop log if it recurs.
