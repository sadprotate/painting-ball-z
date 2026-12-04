# Batch 06 — Final Validation & Template Preparation: status

Branch: `MFT-06-PG` (from `main` @ `a154aee`). Developer: PG. Target validation version: 0.0.6 (MFT 1.0.0 not assigned; owner authorization required).

**State: in progress.**

## Tasks
### Phase A — Baseline and preparation
- [x] 01 — Project preparation
- [x] 02 — Preserve the authoritative roadmap
- [x] 03 — Original technical baseline
- [x] 04 — Performance measurements
- [x] 05 — Consolidate known limitations and outstanding checks
### Phase B — Systematic bug discovery
- [x] 06 — Technical bug register (`BUG_REGISTER.md`)
- [x] 07 — Independent source code audit
- [x] 08 — Authentication and application lifecycle
- [x] 09 — Lobby and admission
- [x] 10 — Networking and synchronization
- [x] 11 — Reconnection and reservation
- [x] 12 — Host migration
- [x] 13 — Host candidate selection review
- [x] 14 — Character controller and camera
- [x] 15 — Physics and object ownership
- [x] 16 — World interactions and acoustics
- [x] 17 — Voice communication
- [x] 18 — Remote communication and recording
- [x] 19 — Administration and vote kick
- [x] 20 — Settings and configuration
- [x] 21 — Display and graphics
- [x] 22 — Input and controller
- [x] 23 — UI usability and consistency
- [x] 24 — Resource lifecycle and shutdown
### Phase C — Stress and endurance
- [x] 25 — Repeated operation testing
- [x] 26 — Multi-instance endurance testing
- [x] 27 — Maximum-capacity simulated multiplayer
- [x] 28 — Controlled adverse network conditions
### Phase D — Security and integrity
- [x] 29 — Multiplayer authority and authorization
- [x] 30 — Network input validation
- [x] 31 — Credentials and sensitive information
- [x] 32 — Certificate security
- [x] 33 — Dependency review
### Phase E — Bug correction and stabilization
- [x] 34 — Classify findings
- [x] 35 — Correct confirmed defects
- [x] 36 — Debugged baseline checkpoint
### Phase F — Performance
- [x] 37 — Identify measurable inefficiencies
- [x] 38 — Proportionate optimization
### Phase G — Controlled refactoring and cleanup
- [x] 39 — Refactoring boundaries
- [x] 40 — Code cleanup
- [x] 41 — Responsibility separation
- [ ] 42 — Project and folder organization
- [ ] 43 — Asset library organization
- [ ] 44 — Removable demonstration environment
- [ ] 45 — Diagnostics cleanup
- [ ] 46 — Developer testing infrastructure cleanup
### Phase H — Template identity and versioning
- [ ] 47 — Centralized game identity
- [ ] 48 — Identity versus internal identifiers
- [ ] 49 — Semantic versioning preparation
- [ ] 50 — Centralized developer configuration review
- [ ] 51 — EOS project portability
### Phase I — Template reusability validation
- [ ] 52 — Isolated temporary template copy
- [ ] 53 — Game identity replacement
- [ ] 54 — Demonstration map replacement and removal
- [ ] 55 — Extension mechanisms
- [ ] 56 — Temporary project export
### Phase J — Developer documentation
- [ ] 57 — Developer quick-start guide
- [ ] 58 — Project structure and asset documentation
- [ ] 59 — System extension documentation
- [ ] 60 — Documentation cleanup and consistency
### Phase K — Final regression and technical acceptance
- [ ] 61 — Refactoring verification checkpoint
- [ ] 62 — Comprehensive final automated regression
- [ ] 63 — Final performance comparison
- [ ] 64 — Final security and stability review
- [ ] 65 — Preserve outstanding human validation (`PLAYTEST.md`)
### Phase L — Distribution and report
- [ ] 66 — Windows export verification
- [ ] 67 — Automatic GitHub validation prerelease
- [ ] 68 — Final technical completion report
- [ ] 69 — Stop for owner acceptance

## Task notes
- **01:** working directory `C:\Users\orsin\OneDrive\Desktop\MFT`; Godot `4.7.2.stable.mono.official.ed1daf0bf`. `main` clean and equal to `origin/main` @ `a154aee` (Batch 05 merge, PR #7, `MFT-05-PG` merged); no open PRs, no merge/rebase/cherry-pick/bisect in progress, no stashes. `MFT-06-PG` created from `main`; branches `MFT-00..05-PG` and all 14 release tags preserved. EOS configuration and renderer untouched.
- **02:** CLAUDE.md §10 keeps the seven batches (00–06); Batch 06 marked current, with the brief's authorization of systematic debugging and controlled refactoring; MFT 1.0.0, merging and closure still need separate owner authorization. No batches added.
- **07, 09–12, 15–20, 22–23 (investigations):** the Task 07 audit ran as six read-only reviews split by system (sessions/admission; recovery, state sync, administration; EOS; voice and recording; world, physics, interactions; settings, input, UI). Every reported defect was re-read in the code before acceptance; 54 confirmed defects are in BUG_REGISTER.md (none Critical or High; 19 Medium), 12 items stay observations. The reviews' "checked and sound" lists (authority checks, decoders, bounded buffers, vote rules, epoch guards, lobby-code masking on screen, TLS/certificate repair) found no defect. Nothing was reproduced with real players.
- **35 (part 1):** all 54 corrected in one change set (files overlap across systems). Tests: compile 139 files PASS; unit 43 PASS (new `test_batch06_fixes`); ENet scenarios `session_ui`, `session_private`, `admin`, `vote`, `host_leave`, `host_crash`, `recovery`, `migration`, `devkeys`, `voice`, `objects`, `gameplay_ui` PASS; `settings_set`/`settings_check`, `voice_setup`, `voice_solo` PASS; real EOS single identity `online_ready`, `eos_lobbies`, `lobby_browser`, `eos_p2p` PASS (2026-12-04). Not automated: the timing-dependent interleavings named per entry, controller hardware, EOS promotion timing, three-player cases (PLAYTEST.md).
- **35 (complete):** 67 confirmed defects in the register, all Resolved (19 Medium, 43 Low including one latent, 5 Cosmetic; no Critical or High). After part 1, corrections were committed with the task that found them: Task 24 (B06-L01, L02), Tasks 25 and 29–31 (cycles, authorization, input validation, redaction: W11, S10), Tasks 27–28 and 34 (S11, S12, S13, V09, V10). Each has a focused test or a regression scenario named in the register. No defect is open, deferred or blocked; accepted limitations and human checks are listed in the register's "Other findings" and carried to PLAYTEST.md.
- **36 (debugged baseline, tested commit `340e5f4`; this checkpoint commit adds only this record):** full ENet regression `bash tests/run_regression.sh <godot> <dir> enet` → 30/30 PASS in 9 min 52 s: eosg_smoke, core_config, compile (139 files), unit (43 tests, 0 failures), voice_setup, player_course, test_map, acoustics, settings_set/check, voice_solo, session_ui, session_private, badproto, gameplay_ui, objects, voice, admin, authz, vote, host_leave, host_crash, recovery, migration, devkeys, adverse, capacity (4 instances), cancel_join, offline_guard, bad_code. Real EOS, single identity (dev1): online_ready (READY), eos_lobbies, eos_p2p, lobby_browser, voice_solo_eos all PASS. Engine errors in the logs, all explained: the refused forged RPCs the authz pair sends on purpose; one "Unable to send packet" pair after the adverse pair's raw transport cut (`ENetMultiplayerPeer.disconnect_peer` from the test leaves SceneMultiplayer's peer list stale until the next poll; the game's own disconnects go through SceneMultiplayer or ENet's poll); the exit leak of the killed badproto host (present in the Task 03 baseline). Resolved defects: 67 (BUG_REGISTER). Remaining limitations and uncertainties: Task 05 list unchanged, plus the register's "Other findings" (O-05, O-10, O-13 accepted; O-07 → Task 60; O-09 → Tasks 22/46). Performance at this baseline: Task 04 solo figures unchanged by the fixes (no hot path touched; Task 63 re-measures); 4 ENet instances: host 10.7–12.8 kB/s sent, physics 0.42–0.47 ms, about 185 MB and 15 % of one core per instance, flat over 30 min (Task 26); 8 instances: host 50.0 kB/s sent, 7.2 kB/s received (Task 27). Two-PC EOS, three or more real players and all human checks: HUMAN TEST REQUIRED. Refactoring starts after this commit.
- **37:** measured, not guessed. (1) Per-system frame cost on the host, new `--e2e-profile` step in `host_group` (4 ENet instances on this PC, clients walking; each system's processing disabled for 1.5 s against 1.5 s with everything on, 218 frames each): whole process step 1.0–2.0 ms and physics 0.38–0.52 ms per frame; differences: Acoustics up to 0.69 ms (the largest; its baseline sample was also the noisiest), Voice 0.12, WorldSync 0.15 process + 0.06 physics, StateSync 0.16, Audio 0.15, local player 0.35, three remote players 0.11 physics in total, world entities (21) 0.07; most differences are within the sample-to-sample noise (about ±0.5 ms). (2) Network: host 10.7–12.8 kB/s sent with 4 players and 50.0 kB/s with 8 (Tasks 26–27); player states are 37 bytes at `game/player_send_rate` (20 Hz), relayed in one batched packet; world props only while moving; lobby attributes and session sections only on change. (3) Memory and lifecycle: no growth over 30 min or 50 repeated cycles (Tasks 25–26); match load 0.5 s (Task 04). (4) Code review of the brief's checklist: per-frame UI work is throttled (Player Management 0.25 s, F3 0.25 s, lobby refresh 1 s, HUD indicators on a timer); acoustics re-evaluates sources on a staggered budget with distance culling; settings writes are debounced; the rejoin record is rewritten every 15 s; voice statistics are logged only when they change; no per-frame logging; no stray `print`. Candidates found: the host's relay packet also carries each recipient's own state (37 bytes × 20 Hz per client, about 10 % of the host's upload with 8 players: 5 kB/s of 50 kB/s); the crosshair is redrawn every frame (a few draw commands). No meaningful inefficiency: the whole host frame costs about 1.5 ms of 16.7 ms headless, and 0.4 Mbit/s of upload at 8 players.
- **38:** no optimization applied. The relay candidate would save about 5 kB/s of host upload at 8 players but means per-recipient packets in the validated player synchronization path; with the total at 0.4 Mbit/s and no bandwidth problem observed, the benefit does not justify the risk to a validated network path; recorded as a future option (architecture.md packet budget). The crosshair redraw is too small to measure. No performance improvement is claimed. Gameplay, physics, network, voice, acoustics and recovery are unchanged (Task 36 baseline).
- **35 (follow-up after the checkpoint):** the two UI parts of O-09 confirmed and fixed: B06-U16 (keyboard arrow keys get the controller's default-focus fallback) and B06-U17 (Keep Changes no longer applies the display a second time). Tests: compile 139 PASS, unit 43 PASS (new Keep check), windowed `display_probe` 0 failures (new moved-window check), ENet `session_ui` with the app PASS (new keyboard focus step). Register: 69 confirmed defects, all Resolved.
- **39 (refactoring boundaries):** protected, no structural change: `Session` admission/handshake/roster, `SessionRecovery`, `StateSync`/`StateRegistry`, `WorldSync` validation and relay, `EOSProvider`, `EOSVoiceTransport` and the certificate repair, `Voice` capture/transmission (validated by the regression, the EOS probes and the Batch 03–05 human playtests; moving their `_rpc_*` methods would also change RPC node paths, i.e. the network protocol). Planned groups, each with focused tests and its own commit: **G1 (Task 40)** the 10 collapsed continuation lines (`net/local/peer_voice_transport.gd`, `net/state/state_sync.gd`, `ui/app.gd`, 7 in tests), stale comments met in passing; the 7 functions without a caller are small public accessors kept as extension API (`AudioManager.current_music`, `Acoustics.set_source_volume`, `Voice.device_hold`, `Settings.is_resetting`, `RecoveryState.elapsed_sec`, `StateRegistry.unregister`/`version_of`). **G2 (Task 41)** no system split: the host match controls stay in `Session` (moving them to `Admin` changes RPC paths and the validated recovery integration for readability only). **G3 (Task 42)** keep the layout (`core/ net/ game/ audio/ ui/ world/ assets/ config/ tests/ tools/ docs/`), which already has the brief's separation; no mass moves. **G4 (Tasks 43–44)** move the demo-only beach ball scene and shader into `world/test_map/`; remove `Session.world_scene()`'s implicit test-map fallback; classify assets in the docs. **G5 (Task 45)** diagnostics are already proportionate (no per-frame logging, change-only voice statistics); review messages only. **G6 (Task 46)** test overrides that change session behaviour (`--reservation-sec`, `--provider=enet`) need the developer configuration (an editor/debug run or `--dev-tools`) in exported builds; the player-facing voice diagnostics (`--voice-echo`, `--voice-selftest`), `--smoke-exit` and `--profile` stay. **G7 (Tasks 47–48)** player messages use `Product.game_name()` instead of "MFT"; a separate internal application id for compatibility identifiers (lobby bucket, handshake, snapshots, provider lobby id) and a fixed user-data namespace, both defaulting to MFT's current values so existing installs keep their settings and identity.
- **40:** unused-code check with GDScript warnings raised to errors (temporary `override.cfg`, removed after each run): one unused class variable (`MicCapture._in_rate`, left over from Batch 03 round 4) removed; no unused locals, constants or unreachable code; `unused_signal` only flags contract signals declared in `NetworkProvider`/`VoiceTransport` and emitted by subclasses (kept). Unreferenced functions: 7 small public accessors, kept as API (Task 39). The 10 collapsed continuation lines restored to proper `\` continuations (identical code). One stale comment updated (`WorldSync` world snapshot section). No `TODO`/`FIXME`/temporary code found. Verification-sensitive references (scenes, signals, dynamic loading, export scripts, tests) checked before removal. Tests: compile 139 PASS (also with warnings as errors), unit 43 PASS, ENet `voice`, `session_ui` (with the app), `recovery` PASS.
- **41:** reviewed the dependencies between layers (`grep` of UI classes and `App.instance` from `core/`, `net/`, `audio/`, `game/`): the existing separation holds: non-UI code only queries `App.instance` for input gating (gameplay/voice keys, default focus, HUD notice), always null-checked; provider calls stay in `net/eos/` and `net/local/`; voice devices and the recorder are reached through duck-typed contracts. No code moved (no new abstraction layer; protected systems per Task 39). The responsibility map and dependency rules are now in architecture.md "Responsibilities and dependency rules". Demonstration-content separation is done in Tasks 43–44.
- **08:** real EOS (dev1), single identity: successful sign-in ×3 (same PUID, clean exits); interrupted startup at 0/400/1500 ms; forced timeout with automatic retry/late answer (temporary `override.cfg`, removed after each run); missing credentials, then Retry after restoring the path → READY; fake well-formed credentials → `InvalidCredentials`, Retry fails again cleanly, real identity unchanged; `offline_guard`, EOS `bad_code`, ENet `cancel_join`, `eos_lobbies` PASS. Found and fixed B06-E09 (Medium: engine crash at exit after a timed-out EOS call, 3/3 → 0/3) and B06-E08 (cosmetic). Test changes: `online_probe` gained `--quit-after-ms` and `--retry`; the regression runs the `-s` scripts with `--profile=dev7 --provider=none` (O-12) and `cancel_join` only with ENet (EOS rejects an unknown code before it can be cancelled). Laptop sign-in timeouts: software review found no cause; not claimed fixed (HUMAN).
- **13:** reviewed `HostSelector`, the `Session` ping path and the EOSG P2P surface (method list of `EOSGMultiplayerPeer`, `EOS.P2P.P2PInterface`). Result: Decision D-13, documented in recovery.md; `test_host_selector` (unit) still covers the all-pairs ranking and the fallback. No code change.
- **14:** existing coverage kept (`player_course` 31 checks: walk/sprint/stamina/jump/crouch/stairs/slopes/walls/pitch clamp; `test_map`: third-person camera in 7 placements, crosshair targeting first/third person, out of bounds). Added to `map_probe`: camera settings at their limits, out-of-range FOV, rapid view switching, flashlight against walls/doors. Found and fixed B06-W09 (camera behind a wall at a high Camera Height) and B06-W10 (flashlight behind walls); a probe helper that ignored the Camera Angle tilt was fixed (not a game defect). Hold/Toggle: code review (no stuck latch paths found). Tests: compile, unit 43, `player_course`, `test_map`, ENet `gameplay_ui`, `objects` PASS. HUMAN: flashlight against a wall in the dark room; third-person views at the extreme settings.
- **21:** new windowed `tests/probes/display_probe.tscn` (application window only; no Windows display settings touched; renderer unchanged; no excluded effect enabled): 38 checks PASS on one 1920×1080 60 Hz monitor (modes, sizes, real 15 s rollback, Keep/Revert, missing monitor, oversized size, V-Sync, FPS limit measured 30.0, render scale, presets, AA/shadows/AO/bloom). Found and fixed B06-U15 (monitor fallback). Unit `test_display_confirmation`, `test_graphics_presets` unchanged and passing. Multiple monitors: not available here (HUMAN).
- **24:** reviewed scene/player/peer/EOS/lobby/voice/audio/recording/physics/timer/reservation/migration/UI/signal lifecycles through the Task 07 reviews plus exit-time leak tracing (`--verbose`, `Node.print_orphan_nodes()`). Found and fixed two exit leaks: B06-L01 (dev-tools F7 preview transport never freed; `devkeys` leaked every run) and B06-L02 (audio playbacks alive at exit: a focus sound could start after `stop_all()`, and exit paths quit before the audio thread released stopped streams; new `Audio.shutdown()`). Harness vs application: B06-L02 affected `App.quit_app()` as well as the test exits; B06-L01 only `--dev-tools`; the session harness now leaves the session before quitting, as the application does. Tests: compile, unit 43, `player_course`, `test_map` ×6, `acoustics`, `voice_solo`, ENet `session_ui` ×4, `devkeys` ×2, `host_crash`: PASS with clean exits. Remaining O-12 items (EOSG release message, `-s` scripts) → Task 08.
- **25:** new ENet pair roles `host_cycles:client_cycles` (`session_e2e.gd`, `--e2e-cycles`): 20 lobby join/leave/ready/unready/voice-mode/settings cycles, 20 match cycles (every fifth a restart or return to lobby), 10 voluntary host transfers, 10 host losses with automatic takeover and rejoin, then End Session. Full run PASS (host 198 s, client 196 s). `METRIC` (Performance monitors) after each cycle: lobby nodes 24→24, match nodes 749→749, resources flat (160 lobby, 394 match), no orphan nodes, memory +0.1 MB; client object count +26 over the lobby cycles but back to the host's level at the end (2270 vs 2265: pending timers, not retained). One rejoin during a takeover timed out and succeeded on retry (O-13). `run_pair.sh` gained `E2E_TIMEOUT`.
- **29–31:** authority review (Task 07 reviews re-checked: every `any_peer` RPC derives the user from the transport sender and checks host role/epoch; admin, vote and recovery permissions host-side; no client-trusted authority found). Controlled test, new ENet pair `authz` (`host_authz:client_authz`, added to the regression): the client sends 13 forged host-only messages (session close, removal/kick, load match, return to lobby, roster, chat, freeze, migrate/host claim, transfer offer, teleport, props, vote state, state chunk) — all refused by the engine (RPC mode "authority") — and hostile requests (bad types, unknown vote, a vote against the host, an unoffered transfer reply, a bogus state ack, garbage state bytes, invalid indexes, NaN points, an out-of-reach flood, a release it does not hold, a forged voice route); the host stays host in the same epoch, the match, roster, mute, vote, ball, door and its character are unchanged, 42 requests refused: PASS. Invalid identity/reservation claims and stale epochs: unit `admission` and epoch-guard tests (unchanged, PASS) and input validation (decoders bounded, names/chat re-sanitized on the host). Found and fixed B06-W11 (request flooding, releases during a freeze) and B06-S10 (unfiltered remote version text). O-01: lobby codes no longer appear in MFT log lines (fingerprint tag). O-02: SDK log redaction hardened (fails closed). O-08: remaining items classified (climb rate accepted as a peer-hosted limit; step-down ordering harmless). Credentials: only `config/eos_credentials.example.cfg` (placeholders) is tracked; `eos_credentials.cfg`, `build/` and now `override.cfg` are ignored; `tools/export_windows.ps1` and `tools/import_eos_credentials.py` never print values; no ZIP/PCK/EXE/key files tracked. Recording privacy unchanged (in-memory, never sent or written; communication.md). Tests: compile 139, unit 43, ENet `objects`, `gameplay_ui`, `session_ui`, `admin`, `client_badproto` PASS; logs of those runs contain no lobby code.
- **32:** `EOSCertificates` reviewed: checks are read-only (Windows ROOT store read; `verify_server` uses `TLSOptions.client(roots)`, full verification, never unsafe); the repair runs only when the player starts it, as Epic's documented request through Windows' own `%SystemRoot%\System32\curl.exe` (no `-k`, fixed URL, 30 s limit, output sanitized); MFT never installs certificates, never edits the store or a Windows setting, never disables verification. Root pins are SPKI SHA-256 of the two published roots. O-04 kept (matches the validated repair). The "MFT" product name in its messages moves to Task 47. No code change.
- **33:** inventory, no change: Godot 4.7.2 stable (Mono editor; the project is GDScript only, no C#), EOSG 2.3.1 (MIT, `plugin.cfg`), EOS SDK 1.19.1.2 (`EOSSDK-Win64-Shipping.dll`, shipped by EOSG) with `xaudio2_9redist.dll`, Visual C++ runtime DLLs copied from the build PC by `tools/export_windows.ps1`, Python 3 standard library only for tools (`math os random re struct sys wave`). No upgrade has a demonstrated reason (every Batch 03–05 issue was resolved without one; the brief forbids unnecessary upgrades). An untracked editor copy of a locked DLL (`~libeosg…TMP` in the addon `bin` folder) is ignored by `.gitignore` and not exported (checked again in Task 66).
- **26:** 30-minute endurance session, local ENet, host dev1 + 3 clients on this PC: `E2E_TIMEOUT=2500 bash tests/e2e/run_group.sh <godot> <dir> host_group client_group,client_group,client_group --provider=enet --e2e-clients=3 --e2e-soak-sec=1800 --e2e-walk-sec=15`, with a read-only process sampler (CPU seconds and working set of every engine process once a minute). 81 soak rounds in 1814 s (random walking and jumping, door/lamp/ball changes, global mute on/off, return to lobby and restart every 3rd round, a client interruption with reservation and reconnect every 4th; voice lifecycle limited to channel start/stop and mute, no microphone headless), then the end phases (simultaneous pickup, 3 reserved at once, vote kick and exclusion, host loss, successor, former host rejoining, End Session): all 4 instances PASS. 0 state mismatches, 0 unexpected disconnections. Host: nodes 829 → 829, objects 3601 → 3603, orphans 0, static memory 91.7 → 91.8 MB; clients the same within 3 objects. Working set per process 184.6–186.4 MB at minutes 2–5 and 185.1–186.9 MB at the end (+0.5 MB, no trend); CPU 14.6–15.5 % of one core per instance, steady. Host traffic 10.7–12.8 kB/s sent, 3.1–3.2 kB/s received in every round, no drift. Physics 0.42–0.47 ms per frame throughout; process time single samples 0.6–2.5 ms with no upward trend. Warnings: only the deliberate interruptions and the headless "No audio from the microphone" line, logged once per capture start (not per frame). No degradation found. Local ENet with simulated participants: EOS and human endurance remain HUMAN TEST REQUIRED.
- **27:** new ENet group roles `host_group` / `client_group` / `client_full` (`session_e2e.gd`; testing_diagnostics.md "Groups"). Run on this PC: host dev1 + 7 clients (dev2–dev8) + a ninth player for the full-lobby check. 7 clients joined in 10.8 s; 14 soak rounds in 244 s (random walking, door/lamp/ball changes, global mute, return to lobby every 3rd round, a client interruption every 4th) with 0 state mismatches and 0 unexpected disconnections; nodes 989→989, objects 3881→3883 (no growth); all seven clients grabbing the ball at the same moment: 1 holder, 6 refused, all agree; 3 reserved places at once, all restored; vote kick passed at 4 of 8 required (initiator + voters 2, 3, 4) and the target's rejoin was refused; the ninth player was refused ("The lobby is full."); host loss → successor client 1 at epoch 1, the others followed and the original host rejoined as a player. Host 50.0 kB/s sent, 7.2 kB/s received; frame process 2.80 ms, physics 0.85 ms; about 185 MB working set per instance; total CPU about 79 % of the 4 logical CPUs. Warnings: only the expected ones (no microphone headless, deliberate interruptions). Found and fixed B06-S11 (engine send errors when the host announced a disconnect). Local ENet with simulated participants on one PC: not EOS, not a real network, not human evidence; eight-player EOS sessions, voice and performance: HUMAN TEST REQUIRED.
- **28:** new ENet pair `host_adverse:client_adverse` (`E2E_TIMEOUT=700`). Packet loss and latency simulation: NOT RUN (no supported facility in Godot/ENet here; the brief forbids touching Windows network settings), so the conditions are produced inside the two game processes. A/B: 4 s main-thread stall on the client, then on the host (delayed messages): no reservation, no recovery, state intact. C: the host cuts the client while its reconnect snapshot is in flight: recovered. D: 20 s client stall (past the silence timeout): 1 reservation, restored on reconnect. F: End Session while the client reconnects: found B06-S12 (the client took the ended lobby over and kept it running alone); fixed, the client now ends on the main menu. E: 25 s host stall in a new lobby: the client takes over; found B06-S13 (the woken host kept hosting its old epoch and overwrote the lobby record); fixed, the record refuses the stale update and the old host follows the new owner. Each phase checks a door change on both sides afterwards. Both pairs PASS after the fixes; added to `tests/run_regression.sh` (ENet only, the capacity group shortened to 3 clients and a 60 s soak). EOS under stalls, Wi-Fi loss and real latency: HUMAN TEST REQUIRED.
- **34:** every open finding has a disposition (BUG_REGISTER "Other findings"): O-03 → B06-V09 and O-06 → B06-V10, confirmed and fixed; O-11 validator added and StateRegistry header corrected (sub-heartbeat rollback disclosed); O-05 accepted with reason; O-07 → Task 60; O-09 → Tasks 22/46; O-12 closed; O-13 accepted with a human check. Tests after the fixes: compile 139 PASS; unit `batch06_fixes`, `state_registry` PASS; ENet `recovery`, `migration`, `host_crash`, `host_leave`, `voice`, `admin` PASS; real EOS `eos_lobbies`, `voice_solo_eos` PASS; `voice_solo --voice-echo` 172 echo frames, 0 FAIL. Mute while holding an intercom over EOS: HUMAN TEST REQUIRED.

## Original technical baseline (Task 03)
| Item | Value |
| --- | --- |
| Starting commit | `a154aee` (main, Batch 05 merge); branch created at `f032045` with records only |
| Application / protocol version | 0.0.5 / `product/network_protocol_version` 4 |
| Godot | 4.7.2.stable.mono.official.ed1daf0bf (export templates 4.7.2.stable.mono) |
| Renderer / physics | Forward+ (`rendering_device/driver.windows="d3d12"`; reported driver d3d12) / Jolt Physics |
| EOS plugin / SDK | EOSG 2.3.1 (MIT) / EOS C SDK 1.19.1.2 (networking.md) |
| Tooling | Python 3.11.9 (export DLL check), Git 2.55.0, GitHub CLI 2.100.0 |
| Automated suite | `bash tests/run_regression.sh <godot> <dir> enet`: **27/27 PASS** in 6 min 22 s (compile probe 139 files; unit, player course, test map, acoustics, settings, voice solo, 10 ENet pairs, 3 ENet groups, cancel/offline/bad code). No failures or retries. |
| Runtime warnings in that run | Expected scenario warnings only (sessions ending, kicks, simulated interruptions). Every pair instance logs "The microphone delivers no audio data (Windows did not open it: Failed)" under `--headless` (dummy audio driver, no capture; not a product issue). Engine exit warnings: "ObjectDB instances leaked at exit" / "resources still in use at exit" in unit (4/2), player course (13/5), voice host (4), session_ui host (2/1), objects client (4); the `badproto` host is killed by the harness and prints engine teardown errors (unreferenced static strings, thread, RID and PagedAllocator leaks). `-s` scripts (`eosg_smoke`, `core_config`) start the autoloads with the **default** profile, begin a real EOS sign-in, and print EOSG "Failed to add connection … callback" errors from `EOS.release` at exit (examined in Tasks 08/24). |
| Windows export (v0.0.5) | `tools/export_windows.ps1`: 8 files, 132.9 MB folder (MFT.exe 109.4 MB, MFT.pck 1.12 MB, EOSSDK 19.5 MB, libeosg 1.14 MB, xaudio2_9redist, 3 VC++ runtime DLLs); ZIP `MFT-v0.0.5-Batch05-Windows.zip` 48,219,340 bytes |
| Known limitations / uncertainties | "Baseline: known limitations and outstanding checks" below |

## Performance baseline (Task 04)
Hardware: Intel Core i5-7600K (4 cores, 3.8 GHz), NVIDIA GeForce GTX 1070 (driver 32.0.15.8266), 64 GB RAM, Windows 10 Home 22H2 (19045); the game window opened on a 60 Hz display (`screen_get_refresh_rate` 60). Editor runtime (not the exported exe), D3D12, window 1152×648 (the probe's `--resolution` is overridden by the saved windowed size), dev profiles with default settings, local ENet provider (offline, reproducible), nothing else running except the regression-free desktop. Tools added for comparisons: `tests/probes/perf_probe.tscn` (frame statistics per phase) and `tests/perf_run.ps1` (process CPU/memory and nvidia-smi GPU sampling once per second). Each phase 10 s.

| Phase | V-Sync on (default): FPS, frame p99/max ms | CPU % of 4 cores | Private MB | GPU % | Uncapped FPS (mean/p99 ms) | Static mem MB | Objects / nodes | Draw calls |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Main menu idle | 60, 16.97/17.28 | 1.2 | 399 | 12 | 2119 (0.47/0.85) | 104.8 | 2260 / 71 | 20 |
| Lobby (host alone) | 60, 16.90/17.00 | 1.2 | 415 | 18 | 1693 (0.59/1.02) | 105.7 | 2336 / 101 | 42 |
| Test map, solo, standing at spawn | 60, 16.87/16.95 | 3.1 | 1223 | 18 | 595 (1.68/2.33) | 123.5 | 3449 / 742 | 156 |
| Test map, solo, walking and turning | 60, 16.95/19.67 | 3.4 | 1223 | 19 | 576 (1.74/2.59) | 124.1 | 3529 / 766 | 153 |

- Physics step: 0.08 ms (menu), 0.45 ms (match standing), 0.79 ms (walking) per physics frame (`TIME_PHYSICS_PROCESS`). No stutter frames (> 2× mean and > 20 ms) in any phase. Orphan nodes 0.
- Scene loading / match startup: `start_match()` → ACTIVE 0.51–0.55 s solo (map load included); 0.61 s with a client. Provider ready (ENet) 0.02 s; EOS sign-in is network-bound (not part of this baseline).
- Local multiplayer (two windowed instances on this PC, ENet, host + 1 client): both 60 FPS, p99 ≤ 18.6 ms. Host traffic: lobby 0.93 kbit/s sent / 0.55 received; match standing 11.9 / 8.2; host walking 18.4 / 8.4. Client in match 8.4 sent / 13.8 received. (ENet totals including protocol overhead; EOS relay overhead differs.)
- Host migration (ENet `migration` group, one PC): voluntary transfer completes within the same second; simulated crash: interruption → first reconnect attempt times out after 10 s → recovered 11 s after the loss. Human EOS (B04): about 10 s; owner accepts about 20 s.
- Not measured: voice processing overhead (no per-system CPU timing outside the editor profiler; the solo map has no remote voices) — compared through the synthetic voice pair if a voice change is made; exported-exe performance (same engine; Task 63 measures with the same probe); EOS traffic (only measurable with two EOS identities).
- These numbers describe this PC only and are not guarantees for other hardware (the owner's laptop is weaker).

## Baseline: known limitations and outstanding checks (Task 05)
Consolidated from docs/batch03–05 PLAYTEST.md/STATUS.md and the feature docs at `a154aee`. Not reopened without a demonstrated reason.

**Confirmed defects open at the start of Batch 06:** none recorded (Batches 03–05 closed with no open confirmed defect).

**Unperformed human tests (HUMAN TEST REQUIRED; never mark passed without the owner's result):**
| Item | Origin |
| --- | --- |
| Automatic reconnection after a temporary interruption without restarting (F8 / Wi-Fi off) | B04 B4 |
| Reserved-player reconnection with late joining disabled | B04 B5 |
| Multi-player synchronization, recovery and host migration with 3+ players; consecutive migrations; reconnect during migration; simultaneous late joins | B04 Part C |
| Group voice: several simultaneous speakers, multi-player voice routing (intercoms/radios with 3+) | B03 Part C |
| Vote kick: initiation, resolution, 50 % threshold, ties, cooldown, group moderation | B03 Part C (C1–C11) |
| Connection-quality-based host candidate selection (needs several real players) | CLAUDE.md §10 |
| Eight-player capacity, performance and stability over EOS | B03/B04 Part C |
| Voice certificate setup dialogs (F7 preview) visual check; F3 overlay visual check | B04 A4/A5 |
| Video: automatic display rollback after timeout, Borderless, multiple monitors, V-Sync, FPS limit, render scale, brightness | B05 A8/A9 |
| Graphics presets and individual graphics settings; individual audio settings; Voice page review | B05 A10–A12 |
| Show FPS / Show Ping (real two-PC ping), crosshair, screen shake, head bob, third-person height/angle/distance, Reset All Settings, toggles ending on menus/Alt-Tab, keyboard-only navigation | B05 A3–A7, A17, C2 |
| Keyboard/mouse custom rebinding, conflicts, prompts after rebinding | B05 A13/A14 |
| Controller: custom rebinding, camera sensitivity, deadzones, LB push-to-talk, Menu button, diagonal speed, stick drift, prompt switching, two controllers, other models, unfocused window | B05 B2–B8 |
| Push-to-talk rebinding with host Mute for All; settings after host transfer or reconnection | B05 C3/C4 |
| Not reported in B04 (not failed, not passed): A1, A3, A6, B1, B16 (application closure), B17 (performance glance), B18 (laptop sign-in) | B04 |

**Accepted limitations (owner-accepted or documented, preserved):** successor chosen by deterministic join order / EOS lobby owner (accepted "for now", B04); host migration about 10 s measured, about 20 s accepted; possible small rollback to the latest snapshot after an unexpected host loss; text chat typing needs a keyboard (no on-screen keyboard); controllers validated only on the tested hardware; no refresh-rate setting, Motion Blur/Texture Quality/Anisotropic Filtering/Vibration hidden, one audio output device for all game audio (B05); all instances under one Windows account share one EOS PUID (EOS Device ID credential in Credential Manager); movement validation is a plausibility check, not anti-cheat; peer-hosted trust model (the host is trusted); EOS P2P packet limit 1170 bytes (no fragmentation; MFT chunks snapshots); current held-object restoration behaviour (owner, B06 brief).

**Unconfirmed observations (cause not established):** intermittent laptop EOS sign-in timeouts (mitigated by 3 automatic attempts and use of a late answer, B04 T39; no laptop log yet); ENet packet-loss spikes right after match start in about one run in three (71 %/80 %, probably ENet's packet throttle discarding unreliable packets; never observed over EOS); F8 not activated on the owner's PCs in B04 (no defect reproduced; likely flag placement, host vs client or Fn key).

**Previously resolved (kept for history, not reopened):** music stream leak at exit (B01); harness reusing a killed instance's profile (B01); voice certificate root missing on the laptop (B03 round 5, human-validated repair); microphone silent after device changes (B03 round 4); exit-time segfault of `-s` EOS scripts (B04 T45); "ObjectDB instances leaked at exit" at the end of unit-test runs from UI sounds playing at teardown — classified as a test artefact in B05 (re-examined in Task 24).

## Decisions
- **D-13 (Task 13, routine decision within the brief's own fallback):** keep deterministic join-order host selection. Client↔client latency is not measurable in the current EOS star topology; EOSG offers no raw P2P API, so measurement would need a second mesh peer per player (up to 28 extra connections for eight players) that cannot be validated on one PC. Limitation and future work: recovery.md "Batch 06 Task 13 review". No latency is fabricated and latency to the previous host is not used.

## Questions

## Issues

## Check
