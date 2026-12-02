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
- [x] 26 — Categorized implementation documentation
- [x] 27 — Final integration and regression test
- [x] 28 — Human playtest and batch completion

## Progress notes
- 01: Working directory is the MFT repo. Godot `4.7.2.stable.mono.official.ed1daf0bf` (exit 0). `main` = `origin/main` = `2388af8` after fetch; only untracked file is the owner's `Roadmap.png`. Batch 00 merged (PR #1, `2388af8`). No `MFT-01-PG` existed locally or on GitHub; created from `main`. Export templates `4.7.2.stable.mono` and .NET SDK 10.0.401 are installed.
- 02: CLAUDE.md gained §5 "Permanent design requirements", §10 "Master roadmap" (points to `Roadmap.png` as visual reference; written roadmap wins), and an `audio.md` category in §3. Existing sections unchanged otherwise. `Roadmap.png` committed at project root.
- 03: Selected EOSG 2.3.1 (EOS SDK 1.19.1.2); evaluation in `docs/features/networking.md`. Downloaded the Windows release zip (owner approved; SHA-256 `929d1fcb24c9f10834408f5c9fb80d76a6c942b2deadff553ff3f0ff57a30ee1`), installed `addons/epic-online-services-godot/` without the 11 MB debug `.pdb`. `EOSSDK-Win64-Shipping.dll` Authenticode-valid (Epic Games Inc.), `xaudio2_9redist.dll` valid (Microsoft); EOSG DLLs unsigned CI builds. Test `tests/eosg_smoke_test.gd`: PASS (IEOS singleton and EOSG classes load in Godot 4.7.2 headless).
- 04: Module layout and autoload order in `docs/features/architecture.md`. `Profile` (instance profiles + heartbeat lock), `Settings`, `TextRules`, `AppLog`. Tests: profile probes PASS (auto → dev1/dev2/dev3; second default instance blocked; invalid name falls back).
- 05: Product config in project.godot (`application/config/*`, `product/*`, `online/*`) read via `core/product.gd`; Windows export metadata synced by `tools/export_windows.ps1` (an editor-plugin approach was replaced in T25). Version `0.0.1` (from the owner's credentials file). Test `tests/core_config_test.gd`: PASS.
- 06: `config/eos_credentials.example.cfg` (committed), `config/eos_credentials.cfg` (gitignored), `EOSConfig` validation, `tools/import_eos_credentials.py`. Import of `Desktop\Creds.txt`: values empty → not imported (owner action needed).
- 07–08: `NetworkProvider`, `Online`, `AsyncOp`, `EOSProvider` init + persistent Device ID login (networking.md). Tests: online probe without credentials → clear config error PASS; fake credentials → SDK init/platform create OK, InvalidCredentials reported clearly, clean shutdown PASS. Real EOS sign-in and PUID persistence: PASS in Task 27 after the owner supplied credentials.
- 09, 13–20: `App` main scene and screens (main menu with name editing, host, join/browser, lobby with chat/ready/start, progress/loading with Cancel, escape menu, settings, dialogs) and `world/placeholder_room.tscn` (room, 8 spawn markers, camera with mouse look, plain avatars turned by unreliable look messages; no nameplates). Tests: compile probe 33/33 PASS; e2e pair with full UI and real world loading (ENet) PASS; name persistence PASS. EOS lobby creation, search listing, private exclusion and code lookup: PASS in Task 27; joining from another identity: HUMAN TEST REQUIRED.
- 10: `Session` (host-authoritative over SceneMultiplayer + provider peer, auth handshake), EOS lobbies/P2P in `EOSProvider`, dev-only `LocalENetProvider`. Tests (local ENet, two headless instances): full session e2e PASS, protocol mismatch rejection PASS, invalid/unknown code PASS. Real EOS P2P between two identities: HUMAN TEST REQUIRED (one Windows user = one EOS identity, see 27).
- 11: `ui/theme/mft_theme.tres` (grayscale, square, default font) via `gui/theme/custom`; `UIKit` layout helpers. Screenshots (main menu, lobby): layout and theme OK.
- 12: Buses Master/Music/UI/Effects/Ambience/Voice, `Audio` autoload (volumes persisted per profile, automatic button sounds, de-duplication, non-restarting looped music), `AudioLibrary` resource, generated original WAVs (`tools/generate_audio.py`). Tests: settings probe PASS (volume + mute + name persisted, 6 buses); generator deterministic PASS. Audible check: HUMAN TEST REQUIRED.
- 21: Cancel (creating/joining/loading) and leave all go through `Session.leave()` with cleanup; failures show a dialog with Retry where meaningful; finite timeouts in `online/*`. New e2e roles: cancel joining, graceful host leave, host process kill, chat burst. All PASS (ENet).
- 22: Separate app version / protocol version; lobby metadata, browser column, join precheck and handshake enforcement (`client_badproto` PASS).
- 23: F3 overlay (`ui/diagnostics_overlay.gd`) and `AppLog` categories; screenshot with overlay OK; unmeasured values labelled.
- 24: `tools/launch_instances.ps1` (tiled windows, dev profiles, optional `-Enet`/`-EngineArgs`), profile isolation and locks, headless scripted clients (`tests/e2e`). Launcher smoke test PASS (2 headless instances, profiles dev1/dev2). Distinct EOS identities per profile: not possible on one Windows user (Device ID in Windows Credential Manager; verified in 27).
- 25: `export_presets.cfg` ("Windows Desktop", packs `config/eos_credentials.cfg`, excludes tests/tools/docs) and `tools/export_windows.ps1` (credential check without printing, metadata sync, export, output check). Tests: export with temporary fake credentials → exported exe loads packed cfg and initializes EOS from bundled DLLs (InvalidCredentials as expected) PASS; exe properties MFT/MFT/0.0.1.0 PASS; smoke exit clean (windowed and headless) PASS. Final `build/windows/` re-exported in Task 27 with the real credentials and signs in. Second-PC launch: HUMAN TEST REQUIRED.
- 26: Feature docs maintained per task: `docs/features/` README, architecture, networking, sessions, audio, settings_ui, testing_diagnostics (credential, name/version, audio, theme replacement; multi-instance; export procedures).
- 27: Final regression (`tests/run_regression.sh`, EOS probes, export check); see Check.
- 28: `docs/batch01/PLAYTEST.md` (23 desktop+laptop checks, diagnostics to collect); branch pushed.

## Decisions
- 03 (owner): credentials come from `Desktop\Creds.txt` (the brief's `eos_credentials.txt` does not exist); EOSG download approved; addon committed to the repo rather than installed by a script.
- 03: EOSG editor plugin left disabled. Its `_enable_plugin` only adds sample `H*` autoloads and an export plugin; MFT ticks `IEOS` itself and Godot's GDExtension `[dependencies]` export copies the EOS DLLs (verified in Task 25).
- 03: `HAuth.login_anonymous_async` deletes the device ID on every login (new identity each launch), so MFT implements its own persistent Device ID login.
- 04: Third-party addon patched (one line in `eos.gd`), documented in networking.md.
- 05: Project Settings (project.godot) chosen as the single source over a separate config file, because the engine already uses `application/config/name|version` for window title, user data folder and export defaults.
- 10: Added the dev-only local ENet provider (`-- --provider=enet`) because EOS credentials are missing; CLAUDE.md §4 allows it. Labelled "LOCAL ENet (dev only, not EOS)"; never counted as EOS evidence.
- 10: Session, roster, ready, chat and match logic live together in `net/session.gd` (one protocol); the UI-facing tasks 17–20 are committed with their screens.
- 10: Join validation uses SceneMultiplayer's authentication hook, so incompatible or unauthorized peers never become connected peers.

- 12/13: Settings shows only Master, Music and Interface volume; Effects/Ambience/Voice buses exist but get sliders when something plays on them (no controls that pretend to work).
- 20: The placeholder room shows plain avatars turned by unreliable "look" messages, so humans can see live P2P data; no movement controller, no nameplates.
- 20: Returning a running match to the lobby is a Batch 03 host-admin control and is not implemented; leaving always returns to the main menu.
- 25: Export metadata sync moved from an editor plugin to `tools/export_windows.ps1` (Godot ignores plugin option overrides in CLI exports).
- 25: The exported build is unsigned (SmartScreen warning on first launch); code signing is outside this batch.
- 27: Private lobbies use `JoinViaPresence` + join-by-ID; ID search was verified to find them; a fallback to join-by-ID covers EOS refusing a details-based join.


## Questions
- Resolved: the owner filled `Desktop\Creds.txt` during the batch; imported into the gitignored `config/eos_credentials.cfg` (values never displayed).
- For the owner (not blocking): EOS stores the Device ID per Windows user, so local multi-instance EOS testing needs a second Windows account or PC. Should a developer-only login (EOS Developer Authentication Tool, needs Epic Account Services setup) be scheduled in a later batch?

## Issues
- Resolved: lobby-join errors showed raw EOS text ("Joining the lobby failed (NotFound)") because `AsyncOp.failure()` let the attached result overwrite the friendly message; fixed, retested on EOS and ENet.
- Resolved: exit leak warning (music stream playing at shutdown); see testing_diagnostics.md.
- Resolved: regression harness reused a killed instance's profile within the 6 s lock window; harness now waits.
- Known limit: one Windows user = one EOS identity (Credential Manager). Profiles isolate settings and locks only.
- Known limit: public lobbies take a few seconds to appear in search after creation (EOS indexing); the browser has Refresh.

## Check
Automated (this PC), final pass:
- Unit/config: `eosg_smoke_test` PASS, `core_config_test` PASS, compile probe (31 files) PASS, settings persistence PASS, profile locks PASS, launcher smoke PASS.
- Sessions over local ENet (dev-only, not EOS): `run_regression.sh` 12/12 PASS after the harness fix; affected scenarios re-run after the final fixes (UI session, protocol mismatch, cancel joining) PASS.
- Real EOS (one identity): sign-in READY and persistent PUID PASS; second profile shares the PUID (limit documented); `eos_lobby_probe` PASS twice (public/private create, attributes, P2P host socket, search listing/absence, code lookup, close); invalid code PASS; exported build signs in PASS.
- Export: `tools/export_windows.ps1` with real credentials PASS; exe properties MFT / MFT / 0.0.1.0; output check PASS; windowed and headless smoke exits clean. No credential value in Git history or tracked files (scripted scan: 0 hits).
- Screenshots: 3 (main menu, lobby, diagnostics overlay), all inspected.

Not run / human:
- EOS P2P between two identities (join, handshake, chat, ready, start, look sync, ping, leave, host loss), private code join from another identity, NAT/relay across networks, second-PC launch, audible checks, keyboard/mouse navigation: HUMAN TEST REQUIRED → `docs/batch01/PLAYTEST.md`.

## Completion report
- Completed: Tasks 01–28. Every code path is automated-tested over local ENet; EOS is verified up to single-identity lobby operations. Two-identity EOS multiplayer is HUMAN TEST REQUIRED.
- Build: `build\windows\` (MFT.exe, MFT.pck, EOSSDK-Win64-Shipping.dll, libeosg.windows.template_release.x86_64.dll, xaudio2_9redist.dll, plus vcruntime140.dll, vcruntime140_1.dll, msvcp140.dll since playtest round 1), exported with the real credentials; regenerate with `tools\export_windows.ps1`.
- Configuration: product identity in `project.godot` (`application/config/*`, `product/*`, `online/*`) read via `core/product.gd`; EOS credentials in `config/eos_credentials.cfg` (gitignored; template `config/eos_credentials.example.cfg`; importer `tools/import_eos_credentials.py`).
- External setup: none beyond the filled credentials. Optional later: code signing; a developer-auth path for local multi-identity EOS tests.

## Playtest feedback — round 1 (2026-12-02)
Owner results: desktop single-PC test PASS (lobby, chat, placeholder room). Laptop (fresh Windows install, all updates) FAIL: game ran at 60 FPS, but F3 showed `Provider: <null> (<null>)`, "not signed in", lobby creation stuck in CREATING; lobby discovery impossible.

- Root cause (verified): `EOSSDK-Win64-Shipping.dll` imports the Microsoft Visual C++ 2015–2022 runtime (`vcruntime140.dll`, `vcruntime140_1.dll`, `msvcp140.dll`). A clean Windows lacks it; the desktop had it from other software. The EOSG extension therefore failed to load (Error 126), all EOS scripts failed to compile, `Online` (which referenced `EOSProvider` statically) failed with them, and `Session.host_lobby` hit a null provider and never left CREATING. Credentials, first-time device authentication and EOS initialization were not involved (they never ran). No other dependency on the development PC: the exe, `libeosg` and `xaudio2_9redist` import only Windows system DLLs.
- Fixes: runtime DLLs bundled app-locally by `tools/export_windows.ps1` (Microsoft-signed, from the installed x64 runtime 14.51.36247.0); new `tools/check_dll_dependencies.py` run by every export; `Online` loads the EOS provider only when the library is loaded and otherwise reports a clear, file-specific error (no null provider, Retry hidden); `Session` refuses host/join without a signed-in provider (immediate error dialog, never CREATING) and has a watchdog for stuck CREATING/JOINING/LEAVING; F3 shows "EOS library: loaded/NOT LOADED"; the compile probe now detects scripts that fail to parse (`load()` alone did not).
- Tests: dependency check on the new build → "every dependency is available on clean Windows" PASS; running exported game loads EOSSDK/libeosg/vcruntime140/vcruntime140_1/msvcp140 from its own folder (not System32) PASS; real EOS sign-in from the exported build PASS; build copy without `EOSSDK-Win64-Shipping.dll` → Error 126 reproduced, clear `[online]` message naming the file PASS; `offline_guard` e2e (no provider → immediate FAILED, never CREATING/JOINING) PASS; compile probe 31/31 and broken-script negative test PASS; session UI pair, host leave pair, cancel join (ENet) PASS; `eos_lobby_probe` (real EOS) PASS; `core_config_test` PASS.
- Not verifiable here: a clean Windows PC (this PC has the runtime in System32, and Windows Sandbox is unavailable on Windows Home) → laptop recheck is HUMAN TEST REQUIRED (PLAYTEST.md round 2).
- Decision: app-local runtime instead of asking players to install the Visual C++ Redistributable, so the build stays standalone. Redistribution terms to be re-checked before a public release (networking.md).
- Release: new prerelease `v0.0.1-batch01-playtest2` with `MFT-v0.0.1-Batch01-Windows-r2.zip`; the first prerelease was left untouched.

## Human playtest — round 2 and approval (2026-12-02)
Owner-confirmed with build r2 (`v0.0.1-batch01-playtest2`) on desktop + laptop over real EOS (HUMAN PASS): standalone build launches on both; EOS library loads on both (the Visual C++ runtime issue is resolved on the laptop); different player IDs; names change independently and persist; both PCs host public lobbies and discover/join each other's; both host private lobbies and join them by code; chat both directions; ready/unready sync; both load into the same match; avatar movement (look direction) synchronized; leaving matches; repeated hosting/joining/starting; host departure closes the session as expected for Batch 01. The owner approved the core Batch 01 functionality.

Not confirmed by humans (not counted as passed; most have automated coverage): sounds/music, volume persistence, private lobby absent from the browser, Copy Code, Escape-menu code copy, world running behind the Escape menu, Leave Lobby button, cancel during joining/loading, invalid-code messages, host crash and offline/Retry paths, ping display, full F3 review, player ID unchanged after relaunch. Host migration, late joining and reconnection are not implemented (Batch 04 by design).

## Final corrections (owner request, 2026-12-02)
- Join screen searches automatically on entry (already did) and now refreshes itself every `online/browser_refresh_sec` (5 s) measured from the end of the previous search: never overlapping, about 12 searches per minute at most, doubling up to 30 s after a failure; Refresh kept; Cancel Search pauses automatic refresh until Refresh; the selected lobby stays selected across refreshes.
- Late-join option disabled and labelled "unavailable until Batch 04" on the host screen; the lobby header says the same; lobbies are always created with late_join = false.
- Host migration remains Batch 04 (no change).
- CLAUDE.md: permanent end-of-batch release workflow (§2, §7 steps 10–19, "Playtest releases"); Batch 01 marked completed in the roadmap.
- Tests: `tests/probes/browser_probe.tscn` on real EOS → late-join checkbox disabled, automatic first search, a lobby created afterwards appeared after 12.8 s without Refresh (EOS indexing delay included), 3 searches in 16 s, never more than one in flight, no searches after leaving the browser: PASS. Compile probe 31/31 PASS. Session UI pair (ENet) PASS.

## Releases
| Tag | Commit | ZIP | State |
| --- | --- | --- | --- |
| `v0.0.1-batch01-playtest` | `04c6efe` | `MFT-v0.0.1-Batch01-Windows.zip` | OBSOLETE: no Visual C++ runtime, EOS fails on clean Windows (tag kept) |
| `v0.0.1-batch01-playtest2` | `3ecdf60` | `MFT-v0.0.1-Batch01-Windows-r2.zip` | Approved by the owner's round-2 playtest |
| `v0.0.1-batch01-playtest3` | final Batch 01 commit | `MFT-v0.0.1-Batch01-Windows-r3.zip` | Final Batch 01 build (browser auto-refresh, late-join label) |
