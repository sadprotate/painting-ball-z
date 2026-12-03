# Batch 03 — Communication & Administration: status

Branch: `MFT-03-PG` (from `main` @ `2156942`). Developer: PG.

**State: in progress.**

## Tasks
- [x] 01 — Project preparation and branch creation
- [x] 02 — Update permanent requirements and preserve the roadmap
- [x] 03 — Research and select the voice architecture
- [ ] 04 — Reusable communication architecture
- [x] 05 — Global in-game text chat
- [x] 06 — Chat input and gameplay focus management
- [ ] 07 — Microphone capture and device management
- [ ] 08 — Voice transmission modes
- [ ] 09 — Functional voice settings
- [ ] 10 — Global lobby voice communication
- [ ] 11 — In-game proximity voice
- [ ] 12 — Dynamic speaking intensity
- [ ] 13 — Voice gameplay noise events
- [ ] 14 — Universal acoustic architecture
- [ ] 15 — Solid-wall sound obstruction
- [ ] 16 — Closed and open door acoustics
- [ ] 17 — Sound propagation around corners and between rooms
- [ ] 18 — Integrate all positional sound sources
- [ ] 19 — Reusable remote voice routing
- [ ] 20 — Basic communication audio profiles
- [ ] 21 — Two test intercoms
- [ ] 22 — Walkie-talkie demonstration
- [ ] 23 — Solo audio recording station
- [ ] 24 — Spatial playback and acoustic testing with the recorder
- [ ] 25 — Player Stats & Management interface
- [ ] 26 — Individual voice adjustment and local muting
- [ ] 27 — Host-controlled global muting
- [ ] 28 — Host immediate kick
- [ ] 29 — Vote-kick initiation
- [ ] 30 — Vote-kick threshold and resolution
- [ ] 31 — Host administration interface
- [ ] 32 — Restart match
- [ ] 33 — Return everyone to lobby
- [ ] 34 — End session
- [ ] 35 — Communication and administration lifecycle integration
- [ ] 36 — Expand the existing testing environment
- [ ] 37 — Test instructions and diagnostics
- [ ] 38 — Performance, privacy and robustness
- [ ] 39 — Categorized implementation documentation
- [ ] 40 — Final integration and regression testing
- [ ] 41 — Human multiplayer playtest checklist
- [ ] 42 — Windows export and automatic GitHub prerelease
- [ ] 43 — Batch completion report

## Progress notes
- 01: Working directory is the MFT repo. Godot `4.7.2.stable.mono.official.ed1daf0bf` (exit 0). After fetch, `main` = `origin/main` = `2156942` (round 3 acceptance merge, PR #4), working tree clean, no merge/rebase in progress, no open pull requests (PRs #1–#4 merged). `origin/MFT-02-PG` is an ancestor of `main`. No `MFT-03-PG` existed locally or on GitHub; created from `main`. Branches `MFT-00/01/02-PG` and the six playtest tags preserved. EOS credentials file (gitignored) and renderer untouched.
- 02: CLAUDE.md: roadmap order 00–06 kept (00–02 completed, 03 current); Batch 03 entry rewritten with the confirmed communication/administration decisions; match timer and add-time removed from §5 (lifecycle, host migration, administration), §6 acceptance and the 03/04 roadmap entries; permanent boundaries extended (match timers/countdowns/duration/add-time, scoring, kills, deaths, rankings/scoreboards, team/party systems, voice cloning/impersonation/transformation, permanent microphone recordings). New §5 voice/text rules (global text only, voice activation default, propagation rules, remote playback, temporary local recorder) and administration rules (Player Stats & Management, global mute, kick exclusion, vote-kick formula, host never vote-kicked). The old line "Do not record … player voices" became: never record other players, recordings are local, temporary and explicit. Playtest release workflow (§7) unchanged.
- 03: Inspected EOSG 2.3.1 bindings and C++ sources (RTC audio, lobby RTC options, callback dispatch), Godot capture/device APIs and the existing audio/transport limits. New real-EOS probe `tests/probes/eos_voice_probe.tscn` (one identity): RTC lobby created and connected, manual frames accepted at 48 and 44.1 kHz, sending toggles and owner hard mute OK → PASS. Benchmark: 21 µs (receive) / 34 µs (send) per 10 ms frame in GDScript. Selected EOS lobby RTC voice with manual audio input/output (communication.md "Voice architecture"). Receiving a second identity's audio: HUMAN TEST REQUIRED.
- 05–06 (one commit; done before 04 because chat does not depend on the voice modules; 04 is grouped with the voice core): `ChatPanel` HUD widget (fading history, Enter/Escape, scrollable), `MatchHud.chat`, `App.text_input_focused()` / `refresh_input()`, project settings `communication/text_chat_enabled` and `voice_enabled` (`Product.text_chat_enabled()` / `voice_enabled()`), host and `send_chat` honour the text switch, lobby input row hidden when disabled. Tests: compile probe 84 files PASS; windowed input gate probe 23/23 PASS (6 new chat checks).

## Decisions
- 03: Voice = EOS lobby RTC room with manual input (MFT captures, gates and sends) and manual output (MFT renders each participant's PCM through Godot 2D/3D players). Noise suppression and echo cancellation are not offered (EOS AEC applies only to EOS-captured devices; Godot has none). Voice metadata (intensity, routes) on the existing P2P session. Development ENet provider gets a PCM-over-P2P transport for local tests only.

## Questions

## Issues

## Check

## Releases
