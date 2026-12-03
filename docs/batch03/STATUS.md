# Batch 03 — Communication & Administration: status

Branch: `MFT-03-PG` (from `main` @ `2156942`). Developer: PG.

**State: round 2 (solo playtest corrections) in progress; Part B (desktop + laptop) human testing pending.**

## Tasks
- [x] 01 — Project preparation and branch creation
- [x] 02 — Update permanent requirements and preserve the roadmap
- [x] 03 — Research and select the voice architecture
- [x] 04 — Reusable communication architecture
- [x] 05 — Global in-game text chat
- [x] 06 — Chat input and gameplay focus management
- [x] 07 — Microphone capture and device management
- [x] 08 — Voice transmission modes
- [x] 09 — Functional voice settings
- [x] 10 — Global lobby voice communication
- [x] 11 — In-game proximity voice
- [x] 12 — Dynamic speaking intensity
- [x] 13 — Voice gameplay noise events
- [x] 14 — Universal acoustic architecture
- [x] 15 — Solid-wall sound obstruction
- [x] 16 — Closed and open door acoustics
- [x] 17 — Sound propagation around corners and between rooms
- [x] 18 — Integrate all positional sound sources
- [x] 19 — Reusable remote voice routing
- [x] 20 — Basic communication audio profiles
- [x] 21 — Two test intercoms
- [x] 22 — Walkie-talkie demonstration
- [x] 23 — Solo audio recording station
- [x] 24 — Spatial playback and acoustic testing with the recorder
- [x] 25 — Player Stats & Management interface
- [x] 26 — Individual voice adjustment and local muting
- [x] 27 — Host-controlled global muting
- [x] 28 — Host immediate kick
- [x] 29 — Vote-kick initiation
- [x] 30 — Vote-kick threshold and resolution
- [x] 31 — Host administration interface
- [x] 32 — Restart match
- [x] 33 — Return everyone to lobby
- [x] 34 — End session
- [x] 35 — Communication and administration lifecycle integration
- [x] 36 — Expand the existing testing environment
- [x] 37 — Test instructions and diagnostics
- [x] 38 — Performance, privacy and robustness
- [x] 39 — Categorized implementation documentation
- [x] 40 — Final integration and regression testing
- [x] 41 — Human multiplayer playtest checklist
- [x] 42 — Windows export and automatic GitHub prerelease
- [x] 43 — Batch completion report

## Round 2 — solo playtest corrections (owner brief 2026-12-03, PROMPT.md)
- [x] C01 — Invisible in-game text chat
- [x] C02 — Push-to-talk investigation and indicators
- [ ] C03 — Uniform settings window dimensions
- [ ] C04 — Settings save feedback

- C01: **Cause:** `ChatPanel._ready` applied the bottom-left anchor preset and then assigned `position = (16, -320)`. With anchors set, `position` is absolute in the parent, so the panel sat 320 px above the top of the screen: Enter focused an off-screen field, messages were sent and stored (hence visible later in the lobby log) but nothing was drawn. HUD visibility, CanvasLayer order, transparency and lifecycle were fine. **Fix:** anchor offsets (`PANEL_SIZE`, `MARGIN`; panel 80 px above the bottom, clear of the controls hint). **Tests:** windowed `input_gate_probe` 38/38 PASS (5 new on-screen checks: open input/history inside the window, real key events typed into the visible field, sent message in the visible history, fade-out after inactivity, history on reopen; the old code failed the visibility checks with the field at y = −124); one screenshot (`--shot-chat`: history, a sent and a sample received message, typed text visible, bottom-left above the controls hint) inspected → PASS. Lobby chat untouched. Receiving another player's message over EOS in the HUD: HUMAN TEST REQUIRED (Part B).
- C02: **Finding:** no network gating bug. The outgoing path (`Voice._on_chunk` → `transport.send_frames`) sends only when the mode's condition holds and `_can_send()`; in push-to-talk the condition is `_ptt_held()` (key pressed after a press while voice keys are allowed). The owner's observations are by design: the input meter, the microphone test with "Hear myself" and the recording station read the microphone in every mode and send nothing. **Confusing UI (cause of the uncertainty):** Settings > Voice showed "Input level … · speech" and a status of just "Push-to-talk"; nothing said whether audio was being sent. **Corrections:** `Voice.transmission_status()` ("Transmitting to the session" / "Not transmitting (reason)") in a new "Outgoing voice" row (Settings), the lobby voice line (mode · outgoing · channel), the local Player Management row and F3; the meter row is now "Microphone input" and mentions the threshold only in voice activation; `App.voice_keys_block_reason()` explains a paused push-to-talk (settings open, menu open, game window not focused, typing in a text field; e.g. the lobby chat field keeps focus after sending). **Tests:** windowed `input_gate_probe` 49/49 PASS with new `_outgoing_voice_checks` counting frames the development transport actually sends (push-to-talk: 0 frames without the key at −13 dB input, 20/20 held with HUD "Transmitting", 0 after release, 0 with the menu open and after it until a new press, immediate release on a mode change, Off 0 frames with the key held; voice activation sends and stops after the hangover; mic test 0 frames). Earlier intermittent push-to-talk failures in this probe: the probe window had no OS focus (keys are ignored without focus by design); the probe now grabs focus or checks the focus gate and continues with a probe-only hook. **Not tested here:** two-PC EOS push-to-talk, real key holds on a real microphone, Alt-Tab while holding (code path shared with the menu release): HUMAN TEST REQUIRED (Part B).

## Progress notes
- 01: Working directory is the MFT repo. Godot `4.7.2.stable.mono.official.ed1daf0bf` (exit 0). After fetch, `main` = `origin/main` = `2156942` (round 3 acceptance merge, PR #4), working tree clean, no merge/rebase in progress, no open pull requests (PRs #1–#4 merged). `origin/MFT-02-PG` is an ancestor of `main`. No `MFT-03-PG` existed locally or on GitHub; created from `main`. Branches `MFT-00/01/02-PG` and the six playtest tags preserved. EOS credentials file (gitignored) and renderer untouched.
- 02: CLAUDE.md: roadmap order 00–06 kept (00–02 completed, 03 current); Batch 03 entry rewritten with the confirmed communication/administration decisions; match timer and add-time removed from §5 (lifecycle, host migration, administration), §6 acceptance and the 03/04 roadmap entries; permanent boundaries extended (match timers/countdowns/duration/add-time, scoring, kills, deaths, rankings/scoreboards, team/party systems, voice cloning/impersonation/transformation, permanent microphone recordings). New §5 voice/text rules (global text only, voice activation default, propagation rules, remote playback, temporary local recorder) and administration rules (Player Stats & Management, global mute, kick exclusion, vote-kick formula, host never vote-kicked). The old line "Do not record … player voices" became: never record other players, recordings are local, temporary and explicit. Playtest release workflow (§7) unchanged.
- 03: Inspected EOSG 2.3.1 bindings and C++ sources (RTC audio, lobby RTC options, callback dispatch), Godot capture/device APIs and the existing audio/transport limits. New real-EOS probe `tests/probes/eos_voice_probe.tscn` (one identity): RTC lobby created and connected, manual frames accepted at 48 and 44.1 kHz, sending toggles and owner hard mute OK → PASS. Benchmark: 21 µs (receive) / 34 µs (send) per 10 ms frame in GDScript. Selected EOS lobby RTC voice with manual audio input/output (communication.md "Voice architecture"). Receiving a second identity's audio: HUMAN TEST REQUIRED.
- 05–06 (one commit; done before 04 because chat does not depend on the voice modules; 04 is grouped with the voice core): `ChatPanel` HUD widget (fading history, Enter/Escape, scrollable), `MatchHud.chat`, `App.text_input_focused()` / `refresh_input()`, project settings `communication/text_chat_enabled` and `voice_enabled` (`Product.text_chat_enabled()` / `voice_enabled()`), host and `send_chat` honour the text switch, lobby input row hidden when disabled. Tests: compile probe 84 files PASS; windowed input gate probe 23/23 PASS (6 new chat checks).
- 04, 07–13 (one commit: one voice pipeline): autoload `Voice` (modes, microphone notice, push-to-talk, VAD with pre-roll, intensity, host-validated metadata, voice noise events, global/spatial playback, per-player prefs, mic test, calibration, chunk watchdog), `MicCapture`, `VoiceActivity`, `SpeakingIntensity`, `VoiceSpeaker`/`VoiceTap`, `VoiceProfile` + 3 profiles, `VoiceConfig` + default resource, `VoiceTransport` contract with `EOSVoiceTransport` and dev `PeerVoiceTransport`, provider factory, EOS lobbies with RTC room (manual audio) and `rejoin_after_kick_requires_invite`, Audio output device + source bus pool, `Acoustics` baseline (distance only; obstruction in 14–18), `GameNoise.emit_event`, Settings Audio/Voice tabs, microphone notice dialog, lobby speaking/mute markers and voice line, HUD transmit line, F3 voice line, `audio/driver/enable_input`. Tests: compile 100 files PASS; unit `voice_activity`, `speaking_intensity`, `voice_capture_and_modes` PASS; ENet voice pair `host_voice:client_voice` PASS (synthetic microphone; first run exposed a stuck transmission when the microphone stops delivering audio → watchdog added; scenario made race-free); real EOS `voice_solo_probe` (one identity) 8/8 PASS (RTC room via Session, 119 frames accepted, release); windowed input gate 28/28 PASS (5 push-to-talk checks). HUMAN TEST REQUIRED: two identities hearing each other over EOS, real microphones/devices, Windows privacy denial, echo with speakers, intensity with real voices.
- 14–18 (one commit: one propagation system): autoload `Acoustics` (ray + room/portal graph, cached/staggered, louder route only), `AcousticMaterial` (solid, wall, low_wall, partition, door), `AcousticConfig` + default resource (`audio/acoustic_config`), `AcousticZone`, `AcousticPortal`, `Door.acoustic_material`, `Audio.play_at` shaping + muffle bucket buses, `Acoustics.register_source` (SoundEmitter), voice taps through `evaluate_cached` with cutoff smoothing, test map tags/zones/portals (generator regenerated), signs transparent. Tests: acoustics probe 17/17 PASS (41 µs/evaluation); map probe PASS (emitter bus check updated: it now plays through a pooled bus sending to Ambience); voice pair + new closed-room/open-door step PASS (0.015 @ 419 Hz closed, 0.14 @ 12.3 kHz open); gameplay pair with UI PASS; compile 110 files PASS. Intercom/radio/recorder playback use the same paths in Tasks 19–24. HUMAN TEST REQUIRED: how walls, doors and the corridor actually sound to players.

- 19–24 (one commit: one routing system and its test devices): `VoiceDevice` (hold-E endpoint, host-owned `holder`, reach validated each frame, release via the new generic `WorldSync.request_entity_action`), voice device holds in `Voice` (route in the metadata, hold = transmission), DEVICE taps with profile buses and acoustics (only the loudest tap of a speaker plays), profiles natural/intercom/radio, `VoiceRecorder` + `RecorderStation` + `RecorderPanel`, test map comms area (two intercom rooms with doors, two radios, recording studio + neighbour room with doors, zones and portals; generator regenerated, 21 entities). Tests: voice pair step 6 intercom routing PASS (first run: scripted hold released at once because the validity check needed an App before checking for scripted characters → fixed); unit `voice_recorder` PASS; map probe PASS (devices paired, crosshair selects intercom/radio/recorder); compile 115 files PASS. HUMAN TEST REQUIRED: how the intercom/radio profiles sound, hold-E feel, recorder with a real microphone, two-PC routed voice.

- 25–34 (one commit: one moderation/lifecycle layer; restart/return/end are the host controls of Task 31): autoload `Admin` (vote RPCs, configuration `administration/*`, action entry points), `VoteKick` (rules/tally), `Session` removal + exclusion (`remove_player`, `_rpc_removed`, `excluded`), global mute (`set_admin_muted`, roster flag 8, `admin_muted`, EOS hard mute), `restart_match`/`_launch_match`, `return_to_lobby`, `end_session`, failure titles; provider `kick_member` (EOS lobby kick); `PlayerManagementPanel` (Tab, Escape menu, lobby button; extension hooks), `VoteBanner` (lobby, panel, HUD); input action `player_management` (Tab). Tests: unit `vote_kick_rules`, `roster_muted_flag` PASS; admin pair PASS (first run exposed a real restart bug: when the fresh world was created before the old one was freed in the same frame, no characters spawned → `WorldSync.attach_world` detaches a previous world; then two test races fixed); three-instance vote group PASS (one test race fixed); input gate 33/33 PASS; basic session, host leave and gameplay-with-UI pairs re-run after the Session changes: PASS; one panel capture checked. HUMAN TEST REQUIRED: EOS lobby kick + rejoin refusal, EOS hard mute, two PCs and 3+ players, panel usability.

- 35: Lifecycle matrix documented (sessions.md "Communication and administration lifecycle"); every transition was already exercised by the voice/admin pairs and the vote group (kick, vote, restart, return, end, leave). Added: voice solo probe check that switching to "Microphone off" mid-transmission stops and releases at once and voice activation reopens (ENet run 11/11 PASS); confirmation dialogs of Player Management now vanish with the panel (`ModalDialog.ask(..., owner_node)`), unit `test_dialog_follows_owner` PASS; Batch 04 entry points listed in administration.md. Not run: closing the application mid-session with a real microphone (HUMAN TEST REQUIRED; the exit path calls `Session.leave()` first, unchanged since Batch 01).

- 36–37 (one commit: the map's new content is mostly its instruction signs): test map generator — `VoiceChatSign` and `PlayersSign` in the arena (chat, voice activation, push-to-talk, microphone settings, ranges from `VoiceConfig`; Player Stats & Management, vote-kick rules, host controls), start sign lists chat/push-to-talk/Players keys and the new areas, `SoundSign` rewritten for acoustic testing, `IntercomSign`, `RadioSign`, wall-mounted `RecordingSign` with five numbered recording test marks (near, through the door, round the corner, behind the wall, next room), an unobstructed voice range lane (z 43, start beside the south radio, marks at whisper/normal/shout/maximum ranges generated from `VoiceConfig`), `DarkRoomDrone` environmental emitter + machine box; new generator helpers `_emitter`, `_floor_marker`, `_voice_range_lane`. Existing Batch 02 areas unchanged. F3: voice line adds microphone device/level, intensity, hearing range and device while transmitting, `Voice error`/`Voice problem` lines; new `Acoustics:` and `Admin:` lines; lobby code stays masked. Tests: compile 119 files PASS; map probe 76/76 PASS (12 signs readable with all placeholders resolved, 2 emitters on Ambience); acoustics probe 17/17 PASS after making it pick `TestEmitter` by name (first run failed because it took the first emitter, now the dark-room drone); one screenshot of the range lane with F3 inspected (labels readable, overlay lines correct). HUMAN TEST REQUIRED: sign readability and usefulness, range lane with two players, recording marks with a real microphone.

- 38–39 (one commit: the review's fixes and the consolidated docs): measured and tightened the communication/acoustics cost. Distance culling for voices (no acoustic evaluation beyond the hearing range or at zero listener volume), continuous sources and one-shots (beyond `max_distance`: no ray, no pooled voice); voice playback without per-frame list copies or key strings (`VoiceTap.acoustic_key`, cache keys forgotten with the tap); development voice transport packs int16 (968-byte frames, under the ENet MTU; was 1828-byte int32 packets with MTU warnings). Found and fixed by the new load step: a positional source registered and freed within one frame crashed Godot at exit (silent exit code 127; the deferred anchor was queue-freed before being added) → `Acoustics._attach_anchor`. Found by the full unit suite: `test_sound_library` had failed since Tasks 14–18 because it still expected emitters directly on Ambience (they use a pooled acoustics bus sending to Ambience, like the map probe already checks) → expectation aligned. Tests: acoustics probe 19/19 PASS, exit 0 (58–84 µs per evaluation; 19 sources with a walking listener ≈ 105 µs per frame; far sources culled); unit suite 21/21 PASS incl. new `comm_packet_sizes` (widest chat 932 bytes, dev voice frame 968 bytes, device state); voice pair (local ENet transport) PASS twice (after culling and after packing; no MTU warning). Docs: communication.md performance/robustness table, adding devices, disable/replace/extend table, known limitations, security/privacy additions; audio.md culling, adding positional sounds and rooms, anchor fix; recorder panel description corrected (Loop checkbox).

- 40: Integration/regression pass. ENet regression (23 checks) 22 PASS first run; `settings_check` failed on a stale expectation (exactly 6 audio buses, but the microphone capture bus exists since Task 07) → probe fixed and extended with voice settings persistence → PASS. `voice_solo` (ENet) added to the regression script. Windowed input gate 33/33 PASS. Real EOS with one identity: sign-in, lobbies, P2P, browser, voice solo PASS. Coverage of the Task 40 list in "Check" below. No implementation errors found in this pass (the two fixes in Task 38 came from that task's own tests).

- 41: `docs/batch03/PLAYTEST.md`: setup (headphones, Windows microphone privacy), diagnostics (new F3 lines, log categories), Part A solo (A1–A14: devices, level, settings persistence, mic test, calibration, chat/menu focus, recording marks 1–5, environmental sound, footsteps, transmission modes, laptop FPS), Part B desktop + laptop over EOS (B1–B19: lobby/proximity voice, ranges on the lane, direction, push-to-talk, local/global mute, doors and corners, intercoms both ways, radios, Player Management, restart, return to lobby and new match, kick + exclusion, new session, end session, performance), Part C three or more players (C1–C11, marked as needing a third PC or a second Windows account), automated coverage reference and a results table.

- 42: Version 0.0.2 → 0.0.3 and network protocol 2 → 3 (`project.godot`): Batch 03 changed the session protocol (roster mute flag, removal/vote/return RPCs, voice metadata, development voice packet format), so Batch 02 builds are refused at the handshake (mismatch path covered by the `badproto` pair). `tools/export_windows.ps1`: export OK, product metadata synced (0.0.3.0), Visual C++ runtime bundled, `check_dll_dependencies.py` "every dependency is available on clean Windows"; `MFT.pck` contains the Batch 03 map, voice/acoustic configs, profiles, panels and admin code; no tests/tools/docs/example credentials. Exported exe smoke test (`MFT.exe --headless -- --profile=dev8 --smoke-exit=8`): SDK initialized (MFT 0.0.3), signed in to EOS — PASS. ZIP `MFT-v0.0.3-Batch03-Windows.zip`: 8 files in a top-level `MFT-v0.0.3-Batch03-Windows/` folder, integrity OK, no standalone credential/config/key or audio recording files (the restricted game-client values are only inside `MFT.pck`), 48.2 MB, SHA-256 `eebb2948a15f79fb5639775d972fd8665d62012296a6f0ce542242523072f13e`.

## Decisions
- 03: Voice = EOS lobby RTC room with manual input (MFT captures, gates and sends) and manual output (MFT renders each participant's PCM through Godot 2D/3D players). Noise suppression and echo cancellation are not offered (EOS AEC applies only to EOS-captured devices; Godot has none). Voice metadata (intensity, routes) on the existing P2P session. Development ENet provider gets a PCM-over-P2P transport for local tests only.
- 07–09: The session microphone stays open in the lobby and match whenever a transmitting mode is accepted (also push-to-talk, so the first syllable is not lost to device start-up); it is closed with "Microphone off", before the notice, outside sessions, and when globally muted. The settings test, calibration and recorder block every transmission while they run.
- 08: Escape on the microphone notice = "Keep microphone off" (saved; Settings > Voice can enable it). Enter/Escape cannot be bound to push-to-talk.
- 12: Intensity uses the gain-adjusted RMS level with a per-player calibration offset (±12 dB); no SDK processing is in the path (manual input), so no AGC interferes. Ranges are clamped by configuration (3–35 m).
- 13: The host emits voice noise events from validated metadata (≤ 1 per speaker per 250 ms); EOS audio does not pass through the host, so the host cannot prove the metadata matches real speech (bounded, documented).
- 14: Room/portal graph + one ray, not geometric path finding: designers place box zones and portal markers (documented); obstacles inside a zone are passed "around" with a constant muffled factor. Untagged world bodies block (walls block by default); small props are tagged `none`. The open-top sound rooms are treated as closed rooms.
- 18: One-shots are shaped once at their start (their position does not move); fully blocked one-shots are skipped rather than played silently. Continuous sources move their player to the apparent position (direction of the opening).
- 19: Devices are fixed world objects on channels, not carried items (no inventory boundary). Holding the use key is the transmission (no mode key needed); a device route is only accepted by the host while that player holds the device. When a listener could hear a voice both directly and through a device, only the louder route plays.
- 23: The recorder keeps audio in memory only, at most 30 s, blocks voice transmission while recording, and is cleared on match end/leave/exit; playback is local and uses the same acoustics as every positional source.
- 27: Global mute = roster flag enforced by every legitimate client and the host (metadata rejected) plus the EOS lobby hard mute; it persists if the player leaves and rejoins the same session and through restart/return to lobby; cleared when the session ends.
- 28: Exclusion is by stable user id for the current session only (handshake refusal + EOS lobby kick with rejoin-by-invite); no permanent bans.
- 29–30: Cooldown applies per initiator (since their last start) and per target (since the last vote about them ended). A vote is cancelled when the target or the initiator leaves, or when the match restarts/loads; a voter who leaves loses their vote while the requirement stays frozen.
- 32: Restart reloads the match world on every peer (simplest complete reset of every object, device and the recorder) instead of resetting objects one by one; the voice channel and roster stay.
- 33: Return to lobby hides the lobby code display again (streamer safety) although the lobby and code stay the same.
- 42: Network protocol bumped to 3 (incompatible session/voice messages); version 0.0.3 as the brief expected.
- 38: Culling uses exact bounds only (straight distance ≥ hearing range / max_distance means every route is silent), so it never changes what is heard. The development transport stays uncompressed (local tests only) but packs int16.
- 36: Range marks and sign ranges are generated from `VoiceConfig` (regenerate the map after changing ranges). Floor marks are mesh + billboard label with no collision or acoustics. The second environmental emitter reuses the placeholder hum at a lower pitch (no new asset).

## Questions

## Issues
- Fixed in Task 38: engine crash at exit after a positional source was registered and freed in the same frame (Tasks 14–18 code); unit `test_sound_library` failing since Tasks 14–18 (stale expectation).

## Check
Automated results (Task 40; local = development ENet transport and synthetic microphone unless "EOS"):
| Requirement | Evidence | Result |
| --- | --- | --- |
| Lobby text chat, lobby voice architecture | session pairs (chat), voice pair (global lobby voice), EOS voice solo (RTC room, one identity) | PASS |
| In-game chat, input focus, menus, push-to-talk keys | input gate 33/33 (windowed) | PASS |
| Transmission modes, voice activation, intensity, noise events | unit `voice_activity`, `speaking_intensity`, `voice_capture_and_modes`; voice pair; voice solo (mode change mid-transmission) | PASS |
| Voice settings persistence | settings probe (mode, gain, threshold, PTT binding, volumes, per-player prefs) | PASS |
| Microphone device handling | device list/selection code and fallback; real devices not available to automation | HUMAN TEST REQUIRED |
| Individual volume, local mute, global mute | voice pair (local mute), admin pair (global mute, unmute) | PASS |
| Proximity attenuation, direct obstruction, closed/open door, corner, environmental sound | acoustics probe 19/19, voice pair closed/open room step, map probe emitters | PASS (calculation only) |
| Remote routing, intercom hold-E | voice pair intercom step; map probe devices paired | PASS |
| Radio demonstration | same routing code and pairing (map probe); no separate radio e2e | PASS (logic) / HUMAN TEST REQUIRED |
| Recording and playback | unit `voice_recorder` | PASS |
| Player Stats & Management | input gate panel checks; one capture (Tasks 25–34) | PASS |
| Vote thresholds 3–8, ties, cooldowns, host protection | unit `vote_kick_rules`; three-instance vote group | PASS |
| Host kick, exclusion, restart, return to lobby, end session, cleanup | admin pair | PASS |
| Batch 01/02 regressions | session pairs, host leave/crash, cancel, offline guard, bad code, player course, test map, gameplay and objects pairs | PASS |
| EOS one identity | online, lobby, P2P, browser, voice solo probes | PASS |
| Two EOS identities voice, real microphones, audio perception, EOS kick and hard mute on a second identity, 3+ players over EOS | — | HUMAN TEST REQUIRED (PLAYTEST.md) |

## Completion report (Task 43)
- **Tasks:** 01–43 done; none blocked. Everything that needs two EOS identities, real microphones, audio perception or three players is HUMAN TEST REQUIRED (PLAYTEST.md), not claimed.
- **Voice architecture:** EOS lobby RTC voice with manual audio input/output (MFT captures, gates and renders; SDK does Opus and relays); metadata over the host-authoritative P2P session; `VoiceTransport` contract (EOS / development ENet). No echo cancellation or noise suppression (not available with manual audio).
- **Routing:** global (lobby), proximity (3D, intensity-based range 5/15/30 m, capped 35 m), explicit device routes (intercoms, radios) with natural/intercom/radio profiles; loudest route only; recorder local only.
- **Acoustics:** one ray + box zones/portals, door state blending, cached/staggered/culled; shared by one-shots, emitters, voices, devices and the recorder.
- **Administration:** Player Stats & Management (Tab), per-player volume/mute, host global mute (roster + EOS hard mute), kick with session exclusion (handshake + EOS lobby kick), vote kick (ceil(n × 0.5), ties pass, host protected, cooldowns), restart, return to lobby, end session.
- **Tests:** see "Check" (ENet regression 23/23 after one stale-probe fix, input gate 33/33, EOS one-identity probes PASS, export and exe EOS sign-in PASS).
- **Configuration:** microphone/voice settings in Settings > Voice (saved per profile, `Settings [voice]`, `[voice_players]`, `[controls] push_to_talk`); `VoiceConfig` (`communication/voice_config`); `AcousticConfig` (`audio/acoustic_config`), zones/portals/materials in the map; profiles `audio/voice/profiles/`; device channels on `VoiceDevice` nodes; vote kick `administration/*` in `project.godot`; switches `communication/voice_enabled`, `communication/text_chat_enabled`.
- **Decisions without explicit owner guidance:** listed under "Decisions" (notably: lobby RTC room as the single voice channel; recorder ≤ 30 s in memory; restart reloads the world; return to lobby hides the code; vote cancelled on restart/target or initiator leave; cooldowns per initiator and per target; culling and int16 dev packets; protocol 3).
- **Stop:** waiting for the owner's playtest results and approval. No pull request, no merge, no Batch 04 branch.

## Releases
| Tag | Commit | ZIP | State |
| --- | --- | --- | --- |
| `v0.0.3-batch03-playtest` | `e829ac4` | `MFT-v0.0.3-Batch03-Windows.zip` (48.2 MB, SHA-256 `eebb2948a15f79fb5639775d972fd8665d62012296a6f0ce542242523072f13e`) | Batch 03 playtest build; dependency check PASS, exe EOS sign-in PASS; ZIP integrity and file list checked (no standalone credentials); awaiting human playtest. https://github.com/sadprotate/MFT/releases/tag/v0.0.3-batch03-playtest |
