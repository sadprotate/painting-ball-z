# Batch 01 — Multiplayer Foundation & Lobby System: status

Branch: `MFT-01-PG` (from `main` @ `2388af8`). Developer: PG.

## Tasks
- [x] 01 — Project preparation
- [x] 02 — Preserve roadmap and permanent requirements in CLAUDE.md
- [x] 03 — EOS integration research and technical validation
- [x] 04 — Modular project architecture
- [x] 05 — Centralized product configuration
- [x] 06 — Centralized EOS credentials
- [x] 07 — EOS initialization
- [x] 08 — Authentication and persistent identity
- [x] 09 — Player display name
- [x] 10 — Network transport and authority
- [x] 11 — Centralized neutral UI theme
- [x] 12 — Foundational audio system
- [x] 13 — Main menu
- [x] 14 — Public and private lobby creation
- [x] 15 — Lobby browser
- [x] 16 — Lobby codes
- [x] 17 — Multiplayer lobby interface
- [x] 18 — Ready system and start conditions
- [x] 19 — Basic lobby text chat
- [x] 20 — Basic match lifecycle
- [x] 21 — Navigation, cancellation and failure recovery
- [x] 22 — Multiplayer compatibility
- [x] 23 — Network diagnostics
- [x] 24 — Multiple local instance testing
- [x] 25 — Standalone Windows export
- [ ] 26 — Categorized implementation documentation
- [ ] 27 — Final integration and regression test
- [ ] 28 — Human playtest and batch completion

## Progress notes
- 01: Working directory is the MFT repo. Godot `4.7.2.stable.mono.official.ed1daf0bf` (exit 0). `main` = `origin/main` = `2388af8` after fetch; only untracked file is the owner's `Roadmap.png`. Batch 00 merged (PR #1, `2388af8`). No `MFT-01-PG` existed locally or on GitHub; created from `main`. Export templates `4.7.2.stable.mono` and .NET SDK 10.0.401 are installed.

- 02: CLAUDE.md gained §5 "Permanent design requirements", §10 "Master roadmap" (points to `Roadmap.png` as visual reference; written roadmap wins), and an `audio.md` category in §3. Existing sections unchanged otherwise. `Roadmap.png` committed at project root.
- 03: Selected EOSG 2.3.1 (EOS SDK 1.19.1.2); evaluation in `docs/features/networking.md`. Downloaded the Windows release zip (owner approved; SHA-256 `929d1fcb24c9f10834408f5c9fb80d76a6c942b2deadff553ff3f0ff57a30ee1`), installed `addons/epic-online-services-godot/` without the 11 MB debug `.pdb`. `EOSSDK-Win64-Shipping.dll` Authenticode-valid (Epic Games Inc.), `xaudio2_9redist.dll` valid (Microsoft); EOSG DLLs unsigned CI builds. Test `tests/eosg_smoke_test.gd`: PASS (IEOS singleton and EOSG classes load in Godot 4.7.2 headless).
- 04: Module layout and autoload order in `docs/features/architecture.md`. `Profile` (instance profiles + heartbeat lock), `Settings`, `TextRules`, `AppLog`. Tests: profile probes PASS (auto → dev1/dev2/dev3; second default instance blocked; invalid name falls back).
- 05: Product config in project.godot (`application/config/*`, `product/*`, `online/*`) read via `core/product.gd`; Windows export metadata synced by `tools/export_windows.ps1` (an editor-plugin approach was replaced in T25). Version `0.0.1` (from the owner's credentials file). Test `tests/core_config_test.gd`: PASS.
- 06: `config/eos_credentials.example.cfg` (committed), `config/eos_credentials.cfg` (gitignored), `EOSConfig` validation, `tools/import_eos_credentials.py`. Import of `Desktop\Creds.txt`: values empty → not imported (owner action needed).
- 07–08: `NetworkProvider`, `Online`, `AsyncOp`, `EOSProvider` init + persistent Device ID login (networking.md). Tests: online probe without credentials → clear config error PASS; fake credentials → SDK init/platform create OK, InvalidCredentials reported clearly, clean shutdown PASS. Real EOS sign-in and PUID persistence: BLOCKED (credentials empty).
- 10: `Session` (host-authoritative over SceneMultiplayer + provider peer, auth handshake), EOS lobbies/P2P in `EOSProvider`, dev-only `LocalENetProvider`. Tests (local ENet, two headless instances): full session e2e PASS, protocol mismatch rejection PASS, invalid/unknown code PASS. Real EOS P2P: BLOCKED (credentials).
- 11: `ui/theme/mft_theme.tres` (grayscale, square, default font) via `gui/theme/custom`; `UIKit` layout helpers. Screenshots (main menu, lobby): layout and theme OK.
- 12: Buses Master/Music/UI/Effects/Ambience/Voice, `Audio` autoload (volumes persisted per profile, automatic button sounds, de-duplication, non-restarting looped music), `AudioLibrary` resource, generated original WAVs (`tools/generate_audio.py`). Tests: settings probe PASS (volume + mute + name persisted, 6 buses); generator deterministic PASS. Audible check: HUMAN TEST REQUIRED.
- 09, 13–20: `App` main scene and screens (main menu with name editing, host, join/browser, lobby with chat/ready/start, progress/loading with Cancel, escape menu, settings, dialogs) and `world/placeholder_room.tscn` (room, 8 spawn markers, camera with mouse look, plain avatars turned by unreliable look messages; no nameplates). Tests: compile probe 33/33 PASS; e2e pair with full UI and real world loading (ENet) PASS; name persistence PASS. EOS lobby creation/browser/private code join: BLOCKED (credentials).
- 21: Cancel (creating/joining/loading) and leave all go through `Session.leave()` with cleanup; failures show a dialog with Retry where meaningful; finite timeouts in `online/*`. New e2e roles: cancel joining, graceful host leave, host process kill, chat burst. All PASS (ENet).
- 22: Separate app version / protocol version; lobby metadata, browser column, join precheck and handshake enforcement (`client_badproto` PASS).
- 23: F3 overlay (`ui/diagnostics_overlay.gd`) and `AppLog` categories; screenshot with overlay OK; unmeasured values labelled.
- 24: `tools/launch_instances.ps1` (tiled windows, dev profiles, optional `-Enet`/`-EngineArgs`), profile isolation and locks, headless scripted clients (`tests/e2e`). Launcher smoke test PASS (2 headless instances, profiles dev1/dev2). Distinct EOS identities per profile: BLOCKED (credentials).
- 25: `export_presets.cfg` ("Windows Desktop", packs `config/eos_credentials.cfg`, excludes tests/tools/docs) and `tools/export_windows.ps1` (credential check without printing, metadata sync, export, output check). Tests: export with temporary fake credentials → exported exe loads packed cfg and initializes EOS from bundled DLLs (InvalidCredentials as expected) PASS; exe properties MFT/MFT/0.0.1.0 PASS; smoke exit clean (windowed and headless) PASS. Current `build/windows/` was exported with `-AllowMissingCredentials` (cannot sign in) — re-export after filling credentials. Second-PC launch: HUMAN TEST REQUIRED.

## Decisions
- 03 (owner): credentials come from `Desktop\Creds.txt` (the brief's `eos_credentials.txt` does not exist); EOSG download approved; addon committed to the repo rather than installed by a script.
- 03: EOSG editor plugin left disabled. Its `_enable_plugin` only adds sample `H*` autoloads and an export plugin; MFT ticks `IEOS` itself and Godot's GDExtension `[dependencies]` export copies the EOS DLLs (verified in Task 25).
- 03: `HAuth.login_anonymous_async` deletes the device ID on every login (new identity each launch), so MFT implements its own persistent Device ID login.
- 04: Third-party addon patched (one line in `eos.gd`), documented in networking.md.
- 05: Project Settings (project.godot) chosen as the single source over a separate config file, because the engine already uses `application/config/name|version` for window title, user data folder and export defaults.
- 10: Added the dev-only local ENet provider (`-- --provider=enet`) because EOS credentials are missing; CLAUDE.md §4 allows it. Labelled "LOCAL ENet (dev only, not EOS)"; never counted as EOS evidence.
- 10: Session, roster, ready, chat and match logic live together in `net/session.gd` (one protocol); the UI-facing tasks 17–20 are committed with their screens.
- 10: Join validation uses SceneMultiplayer's authentication hook, so incompatible or unauthorized peers never become connected peers.

## Questions
- OPEN (owner): fill the five EOS values in `Desktop\Creds.txt` (or `config/eos_credentials.cfg`). Real EOS init/auth/lobby/P2P tests are blocked until then.

## Issues

## Check
