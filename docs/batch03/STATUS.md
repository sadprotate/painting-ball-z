# Batch 03 — Communication & Administration: status

Branch: `MFT-03-PG` (from `main` @ `2156942`). Developer: PG.

**State: in progress.**

## Tasks
- [x] 01 — Project preparation and branch creation
- [x] 02 — Update permanent requirements and preserve the roadmap
- [ ] 03 — Research and select the voice architecture
- [ ] 04 — Reusable communication architecture
- [ ] 05 — Global in-game text chat
- [ ] 06 — Chat input and gameplay focus management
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

## Decisions

## Questions

## Issues

## Check

## Releases
