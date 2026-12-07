# MFT v1.1.0 — Template expansion: status

Branch: `MFT-1.1.0-PG` (from `main` @ `d825d0a`, tag `v1.0.0`). Developer: PG. Template version 1.1.0, network protocol 5. Brief: `PROMPT.md` (verbatim). Testing records: `TESTING.md`. Merge and release authorized by the brief without a separate manual playtest (brief §14).

**State: in progress.**

## Tasks
### Phase A — Preparation
- [x] 01 — Records, brief and repository validation (`main` = `origin/main` = `v1.0.0`, clean)
- [x] 02 — CLAUDE.md and documentation rule updates (parties, teams, colours, team/party text chat, nameplates)
- [x] 03 — Version 1.1.0 and network protocol 5
### Phase B — Parties, teams and colours
- [x] 04 — Group configuration and the skin colour palette
- [x] 05 — Groups module: host-authoritative state, sync, state section, join/leave/away handling
- [x] 06 — Party system (create, invite, accept/decline, leave, remove, leadership, capacity)
- [x] 07 — Team system (selection, capacity, auto-assignment, balancing, host assignment, ready/start, late join, return to lobby)
- [x] 08 — Player skin colours on the character model (material isolation, team override, original shades)
- [x] 09 — Lobby interface for parties, teams and colours
- [x] 10 — Team and party text chat (host-validated routing, channel selection)
### Phase C — Nameplates
- [x] 11 — Nameplate system (placement, posture, billboard, distance, occlusion, visibility modes, configuration)
### Phase D — Display
- [x] 12 — Expanded resolutions, desktop resolution detection, fullscreen render resolution, custom window size, monitor changes, fallbacks
- [x] 13 — UI compatibility across resolutions and aspect ratios
### Phase E — Validation and release
- [x] 14 — Automated tests (unit, three-instance groups e2e)
- [x] 15 — Integration and regression pass, corrections
- [ ] 16 — Documentation (feature docs, template guide, configuration recipes, release notes)
- [ ] 17 — Windows export, package and smoke test
- [ ] 18 — Pull request, review, merge, tag `v1.1.0`, GitHub release, final verification

## Task notes
- 02: CLAUDE.md §1, §3 (new `groups.md` category), §5 (interface, names, boundaries, lobbies, player controller, voice and text), §6, §11 updated; contradicting lines in administration.md, communication.md and settings_ui.md revised. Historical `docs/batchNN/` records and the §10 batch history are unchanged.
- 03: `application/config/version` 1.1.0, `product/network_protocol_version` 5, export preset file/product version 1.1.0.0 (also synced by `tools/export_windows.ps1`). Test: `core_config_test` PASS. Protocol mismatch handling is existing behaviour (browser filter, handshake, snapshot envelope; e2e `badproto`), rerun in the final pass.
- 04–07: `SkinPalette` + `default_skin_palette.tres` (ten colours), `GroupConfig` (`[teams]`, `[parties]`, `[appearance]`), `GroupRules`, autoload `Groups` (requests, host rules, parties, teams, colours, state packet, `groups` snapshot section, reconciliation with the roster, leadership on away), Session hooks (ready needs a team, start check and balancing, `clear_ready`, `info`). Tests: compile probe 144 files PASS; unit `group_rules`, `groups_host`, `group_packets` PASS (one failure found and fixed: after a restore, players no longer in the roster stayed in the tables → reconciliation now scans every table). Docs: new groups.md, README index, architecture.md, sessions.md.
- 08: `CharacterRig.set_skin_color` / `nameplate_anchor` / `tint_material`; procedural rig uses per-instance top, bottom and optional skin materials (`skin_color_parts`); `PlayerCharacter.apply_appearance()` follows `Groups.changed` (also late join, reconnection and migration: the model is recoloured whenever the state arrives). Tests: unit `skin_colors` PASS, `player_probe` PASS. Docs: player.md.
- 09: lobby panel 1100 × 600: roster `Tree` (Player, Team, Colour, Party, Status; feature columns only when enabled), `LobbyGroupsPanel` beside the chat (team and colour selectors, party actions and invitations, host Assign Teams…/Balance Teams), Ready disabled with the reason while `Groups.ready_problem`. Tests: compile probe 145 files PASS; `screenshot_probe --shot-host --shot-groups` (new sample option) inspected: 3 captures (layout corrected twice: the roster was squeezed under the controls and the team selector clipped; final layout has no clipping except long names, which end with "…"). Docs: groups.md "Lobby interface", settings_ui.md "Lobby".
- 10: chat entries carry `channel`; host validation and member-only delivery; private information lines (`direct`) and team/party lines excluded from the history sent to joiners (a leak of the host's own invitations into that history was prevented by this rule); lobby channel selector, HUD Tab cycling, `/g` `/t` `/p`. `_rpc_chat_request` takes two arguments (protocol 5). Tests: unit `group_chat`, `comm_packet_sizes`, `groups_host` PASS. Docs: communication.md "Text chat channels".
- 11: `NameplateConfig` + `Nameplate` (`game/player/nameplate/`), procedural rig `nameplate_anchor`, created by `PlayerCharacter`; defaults `vertical_offset` 0.1 m and `text_size` 16 (interface pixels) chosen after the visual check. Found and fixed while testing: `LobbyGroupsPanel._refresh_invites` assigned an untyped array to a typed one when the lobby closed (script error at match start). Tests: unit `nameplates` PASS (one test-only correction: the wall was freed after the following checks), `skin_colors` PASS, `player_probe` PASS, compile probe 147 files PASS; one screenshot (`--shot-other=ahead`) inspected. Docs: player.md "Nameplates".
- 12: `VideoSettings` generates window sizes per monitor (catalogue for every practical aspect ratio up to 7680 × 4320, the desktop size and fractions, default, saved/custom) limited by the desktop size instead of the usable area minus the frame (root cause of the missing 2560 × 1440); new `video/fullscreen_resolution` (native or a lower 3D render size in the fullscreen modes); one Resolution row per mode (`shown` rows in the settings panel); drag-resize stores a custom size; monitor hot-plug refresh on the Video page; F3 "Display" line (desktop, window, 3D sizes); V-Sync note honest about windowed multi-monitor rates. Environment change found: this PC now has two monitors (60 Hz + 240 Hz); the Batch 06 V-Sync probe check failed (180 FPS in a window at "60 Hz") because the compositor follows the 240 Hz monitor — not a regression; check and note adjusted (Decision D-05). Tests: unit `display_resolutions`, `display_confirmation` PASS; windowed `display_probe` 44/44 PASS (incl. real second-monitor move and Borderless on it); compile probe PASS; one Video page screenshot. Docs: settings_ui.md "Video".
- 13: new windowed `tests/probes/ui_layout_probe.tscn`: every screen at 16:9, 16:10, 4:3, 5:4, 21:9, 32:9 and 640 × 360 (the canvas_items/expand stretch makes layouts depend only on the shape, so these cover 1440p, 4K, 8K, ultrawide and super-ultrawide); first run 5 failures, all the F3 panel running past the bottom of the window in a match at 16:9 and wider (pre-existing, made one line longer by Task 12) → technical lines in two columns with text shrinking to fit (`DiagnosticsOverlay._fit`); rerun 140/140 PASS. Nameplate size now follows the interface canvas height (same size relative to menu text on 4:3/5:4). Unit `nameplates`, `lobby_code_privacy` PASS. Screenshots: 2 inspected (F3 overflow at 16:9 before the fix, fixed F3 at 32:9). Not visually inspected: every screen at every shape (automated containment and minimum-size checks only).
- 14: new e2e roles `host_groups`, `client_party_groups`, `client_solo_groups` (three ENet instances; added to `tests/run_regression.sh` as `groups`): teams, capacity refusal, colour refusal and change, party invite/accept with team move, non-leader refusal, member-only team/party chat, preservation into the match, colours on the models on every peer, nameplates, leadership after the leader's crash, preservation through a host transfer. First run PASS; one weak check removed (it could not fail). Found and fixed while writing it: a client saved a colour as its preference even when the host refused it (`Groups._save_confirmed_color`). Rerun PASS. Unit tests for the rest were added with each task (09–13).
- 15: full ENet regression 31/31 PASS (648 s; logs: only the deliberate forged-RPC refusals of `authz` and the known exit-time engine messages); compile 147 PASS; windowed `input_gate` 63/63, `display_probe` 44 checks, `ui_layout_probe` 140/140 PASS; real EOS single-identity probes (online, lobby, P2P, browser, voice solo) PASS. Added for the brief's nameplate list: e2e checks in `recovery`/`migration` (late joiner team/colour, team and colour kept through reconnection, nameplates after late join, reconnection, kick, transfer and crash migration, hidden while reserved, none left after leaving) → PASS; unit checks (camera-facing, grayscale, sprinting, jump with sideways movement) → first run failed only because the test changed crouch instantly before the sprint loop (plate smoothing still catching up; real stand-ups take 0.14 s), test settles first → 50/50 PASS. Eight simulated players over ENet with the v1.1.0 systems active: PASS 9/9 instances (no growth; steady 2.2–4.7 ms host process per frame, 44–58 kB/s sent, comparable to Batch 06); seven nameplates measured at about 0.15 ms per frame (temporary measurement scene, removed). No defect found; no release blocker. Results: TESTING.md.

## Decisions
- D-01: Teams, parties and colours live in a separate autoload (`Groups`) with its own RPCs and snapshot section instead of new roster fields: the validated roster wire format (840 B of 1170 B) stays unchanged and the system can be disabled or removed without touching Session's admission and recovery code.
- D-02: All group changes happen in the lobby; matches keep the lobby assignments (late joiners are placed automatically). A team change makes the player unready.
- D-03: MFT defaults: teams on (2 × 4 places, manual selection + automatic assignment, no balancing, host assignment, no colour override), parties on (4 members), selectable colours without duplicates. The original team-free look stays available (`teams/enabled=false`, `parties/enabled=false`, `appearance/color_mode="shades"`).
- D-04: Inviting a player without a party creates a party; only leaders invite and remove; open invitations count towards the party size.
- D-05: Fullscreen "resolution" = 3D render resolution at the desktop resolution (Godot cannot and MFT must not change the Windows display mode); window sizes are listed up to the monitor's desktop size (a window as large as the monitor starts at the top-left with its title bar visible); fullscreen resolution changes need no confirmation (they cannot break the display). The V-Sync probe check accepts the fastest connected monitor's rate in a window.

## Questions

## Issues

## Check
