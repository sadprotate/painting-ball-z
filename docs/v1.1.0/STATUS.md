# MFT v1.1.0 — Template expansion: status

Branch: `MFT-1.1.0-PG` (from `main` @ `d825d0a`, tag `v1.0.0`). Developer: PG. Template version 1.1.0, network protocol 5. Brief: `PROMPT.md` (verbatim). Testing records: `TESTING.md`. Merge and release authorized by the brief without a separate manual playtest (brief §14).

**State: in progress.**

## Tasks
### Phase A — Preparation
- [x] 01 — Records, brief and repository validation (`main` = `origin/main` = `v1.0.0`, clean)
- [x] 02 — CLAUDE.md and documentation rule updates (parties, teams, colours, team/party text chat, nameplates)
- [x] 03 — Version 1.1.0 and network protocol 5
### Phase B — Parties, teams and colours
- [ ] 04 — Group configuration and the skin colour palette
- [ ] 05 — Groups module: host-authoritative state, sync, state section, join/leave/away handling
- [ ] 06 — Party system (create, invite, accept/decline, leave, remove, leadership, capacity)
- [ ] 07 — Team system (selection, capacity, auto-assignment, balancing, host assignment, ready/start, late join, return to lobby)
- [ ] 08 — Player skin colours on the character model (material isolation, team override, original shades)
- [ ] 09 — Lobby interface for parties, teams and colours
- [ ] 10 — Team and party text chat (host-validated routing, channel selection)
### Phase C — Nameplates
- [ ] 11 — Nameplate system (placement, posture, billboard, distance, occlusion, visibility modes, configuration)
### Phase D — Display
- [ ] 12 — Expanded resolutions, desktop resolution detection, fullscreen render resolution, custom window size, monitor changes, fallbacks
- [ ] 13 — UI compatibility across resolutions and aspect ratios
### Phase E — Validation and release
- [ ] 14 — Automated tests (unit, three-instance groups e2e)
- [ ] 15 — Integration and regression pass, corrections
- [ ] 16 — Documentation (feature docs, template guide, configuration recipes, release notes)
- [ ] 17 — Windows export, package and smoke test
- [ ] 18 — Pull request, review, merge, tag `v1.1.0`, GitHub release, final verification

## Task notes
- 02: CLAUDE.md §1, §3 (new `groups.md` category), §5 (interface, names, boundaries, lobbies, player controller, voice and text), §6, §11 updated; contradicting lines in administration.md, communication.md and settings_ui.md revised. Historical `docs/batchNN/` records and the §10 batch history are unchanged.
- 03: `application/config/version` 1.1.0, `product/network_protocol_version` 5, export preset file/product version 1.1.0.0 (also synced by `tools/export_windows.ps1`). Test: `core_config_test` PASS. Protocol mismatch handling is existing behaviour (browser filter, handshake, snapshot envelope; e2e `badproto`), rerun in the final pass.

## Decisions

## Questions

## Issues

## Check
