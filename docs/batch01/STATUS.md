# Batch 01 — Multiplayer Foundation & Lobby System: status

Branch: `MFT-01-PG` (from `main` @ `2388af8`). Developer: PG.

## Tasks
- [x] 01 — Project preparation
- [x] 02 — Preserve roadmap and permanent requirements in CLAUDE.md
- [x] 03 — EOS integration research and technical validation
- [ ] 04 — Modular project architecture
- [ ] 05 — Centralized product configuration
- [ ] 06 — Centralized EOS credentials
- [ ] 07 — EOS initialization
- [ ] 08 — Authentication and persistent identity
- [ ] 09 — Player display name
- [ ] 10 — Network transport and authority
- [ ] 11 — Centralized neutral UI theme
- [ ] 12 — Foundational audio system
- [ ] 13 — Main menu
- [ ] 14 — Public and private lobby creation
- [ ] 15 — Lobby browser
- [ ] 16 — Lobby codes
- [ ] 17 — Multiplayer lobby interface
- [ ] 18 — Ready system and start conditions
- [ ] 19 — Basic lobby text chat
- [ ] 20 — Basic match lifecycle
- [ ] 21 — Navigation, cancellation and failure recovery
- [ ] 22 — Multiplayer compatibility
- [ ] 23 — Network diagnostics
- [ ] 24 — Multiple local instance testing
- [ ] 25 — Standalone Windows export
- [ ] 26 — Categorized implementation documentation
- [ ] 27 — Final integration and regression test
- [ ] 28 — Human playtest and batch completion

## Progress notes
- 01: Working directory is the MFT repo. Godot `4.7.2.stable.mono.official.ed1daf0bf` (exit 0). `main` = `origin/main` = `2388af8` after fetch; only untracked file is the owner's `Roadmap.png`. Batch 00 merged (PR #1, `2388af8`). No `MFT-01-PG` existed locally or on GitHub; created from `main`. Export templates `4.7.2.stable.mono` and .NET SDK 10.0.401 are installed.

- 02: CLAUDE.md gained §5 "Permanent design requirements", §10 "Master roadmap" (points to `Roadmap.png` as visual reference; written roadmap wins), and an `audio.md` category in §3. Existing sections unchanged otherwise. `Roadmap.png` committed at project root.
- 03: Selected EOSG 2.3.1 (EOS SDK 1.19.1.2); evaluation in `docs/features/networking.md`. Downloaded the Windows release zip (owner approved; SHA-256 `929d1fcb24c9f10834408f5c9fb80d76a6c942b2deadff553ff3f0ff57a30ee1`), installed `addons/epic-online-services-godot/` without the 11 MB debug `.pdb`. `EOSSDK-Win64-Shipping.dll` Authenticode-valid (Epic Games Inc.), `xaudio2_9redist.dll` valid (Microsoft); EOSG DLLs unsigned CI builds. Test `tests/eosg_smoke_test.gd`: PASS (IEOS singleton and EOSG classes load in Godot 4.7.2 headless).

## Decisions
- 03 (owner): credentials come from `Desktop\Creds.txt` (the brief's `eos_credentials.txt` does not exist); EOSG download approved; addon committed to the repo rather than installed by a script.
- 03: EOSG editor plugin left disabled. Its `_enable_plugin` only adds sample `H*` autoloads and an export plugin; MFT ticks `IEOS` itself and Godot's GDExtension `[dependencies]` export copies the EOS DLLs (verified in Task 25).
- 03: `HAuth.login_anonymous_async` deletes the device ID on every login (new identity each launch), so MFT implements its own persistent Device ID login.

## Questions

## Issues

## Check
