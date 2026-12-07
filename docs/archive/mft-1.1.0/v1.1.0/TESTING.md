# MFT v1.1.0 — Testing record

All automated testing ran on the developer PC (PG, Windows 10, Godot 4.7.2, two 1920 × 1080 monitors at 60 Hz and 240 Hz) in this session. Results: **PASS** (performed and passed), **FAIL** (performed and failed; every failure listed was fixed and retested), **NOT RUN** (could not be performed here), **HUMAN TEST REQUIRED** (deferred to the development of the next game built from MFT, as the brief allows). Local ENet runs check session logic with several game instances on one PC; they are not EOS, not a real network and not human evidence. Commands: docs/features/testing_diagnostics.md "Automated tests".

## Final pass (Task 15, after Tasks 01–14)
| Check | Result |
| --- | --- |
| Full ENet regression `bash tests/run_regression.sh <godot> <dir> enet` (31 entries: EOSG smoke, core config, compile, unit, voice setup, player course, test map, acoustics, settings persistence set/check, voice solo, session pairs, bad protocol, gameplay, objects, voice, admin, authorization, vote kick, host leave, host crash, recovery, migration, **groups**, dev keys, adverse network, capacity, cancel join, offline guard, bad code) | PASS 31/31 (648 s) |
| Runtime error inspection of every regression log | PASS: only the deliberate forged-RPC refusals of the authorization test and the known exit-time engine messages (testing_diagnostics.md "Known exit-time messages") |
| Compile probe (every script parses and compiles) | PASS 147 files |
| Unit tests (51 after Task 16, including the new nameplate checks for camera-facing, grayscale, sprinting and jumping and the recipe test) | PASS 51/51 (first run 49/50: the new sprint check started while the plate was still catching up with an instant stand-up set by the test; test corrected to settle first, not a defect) |
| Recovery and migration groups with the new nameplate and team checks (late joiner team/colour, team and colour kept through reconnection, nameplates after late join, reconnection, kick, host transfer, crash migration, none left after leaving) | PASS |
| Windowed input gating `input_gate_probe` | PASS 63/63 |
| Windowed display `display_probe` (two real monitors) | PASS 44 checks, 0 failures |
| Windowed interface layout `ui_layout_probe` (every screen at 16:9, 16:10, 4:3, 5:4, 21:9, 32:9, 640 × 360) | PASS 140/140 |
| Real EOS, one identity: `online_probe` (sign-in), `eos_lobby_probe`, `eos_p2p_probe`, `browser_probe`, `voice_solo_probe` | PASS (5/5) |
| Eight simulated players (local ENet: host + 7 clients + a 9th refused; soak rounds, simultaneous pickup, reservations, vote kick, host loss and takeover) with teams, colours and nameplates active | PASS 9/9 instances: 7 clients joined in 14.8 s, 9th refused; 13 soak rounds, 0 state mismatches; 1 ball holder, 6 competing requests refused; vote kick passed at 4 of 8; successor took over at epoch 1 |
| Windows export (`tools/export_windows.ps1`), DLL check, exported exe smoke test (`MFT.exe --resolution 640x360 -- --profile=dev7 --smoke-exit=20`) | PASS (Task 17, branch commit `2ba1338`): "every dependency is available on clean Windows"; the exe started as "MFT 1.1.0 · protocol 5", signed in to EOS, exited with code 0; build folder holds only the exe, `MFT.pck` and the six DLLs (no standalone credentials). The release ZIP is exported again from the merged `main` commit (Task 18) |

## Party, team and colour validation
| Item | How | Result |
| --- | --- | --- |
| Party creation and invitations, membership changes (accept, decline, leave, remove, expiry, capacity) | unit `test_groups_host`; e2e `groups` (invite → accept → team move; non-leader invite refused) | PASS |
| Party leadership transfer | unit (leave, removal, disconnect/away); e2e `groups` (leader's process killed → next member leads, reserved leader stays a member) | PASS |
| Team selection, capacity enforcement | unit; e2e `groups` (full team refused by the host, unchanged on every peer) | PASS |
| Team balancing, automatic party-aware assignment, host assignment | unit `test_group_rules`, `test_groups_host` | PASS |
| Team colour override, original shades, uniform look | unit `test_skin_colors`, `test_groups_host` | PASS |
| Skin colour synchronization | e2e `groups` (colours on every character model on all three peers; refused colour not applied or saved) | PASS |
| Material isolation (one player's colour never changes another's or the shared materials) | unit `test_skin_colors` | PASS |
| Text chat channel permissions (team/party lines only to current members, refusals, history to joiners excludes them) | unit `test_group_chat`, `test_comm_packet_sizes`; e2e `groups` (host never receives A's party or team lines) | PASS |
| Host authority (requests validated on the host, sender from the transport) | unit; e2e `groups`; regression `authz` | PASS |
| Reconnection (team, colour, party kept for a reserved player) | unit; e2e `groups` (reserved member stays in the party), `recovery` (team and colour kept) | PASS |
| Host migration (groups restored from the snapshot section) | unit (section round trip); e2e `groups` (voluntary transfer keeps teams, colours and the party with the reserved member) | PASS |
| Packet size (eight players, four parties, 16 invitations) | unit `test_group_packets`: 512 B of 1170 B | PASS |
| Developer recipes and disabling every system (template guide) | unit `test_group_recipes` (everything off, co-operative, team-based, original look); nameplates disabled: unit `test_nameplates` | PASS (first run found an empty 6 px lobby panel with everything off; fixed) |

## Nameplate validation
| Item | How | Result |
| --- | --- | --- |
| Correct player names, long names | unit `test_nameplates` (roster name, rename follows, names cut with "…"); e2e `groups`, `recovery`, `migration` | PASS |
| Position above the model, follows crouching, sprinting and jumping | unit (above the head; crouch; sprint animation; a jump with sideways movement) | PASS |
| Camera-facing, grayscale | unit (billboard, fixed on-screen size, gray text and outline); screenshot inspected (Task 11) | PASS |
| Movement synchronization | the plate follows the synchronized character each frame (unit movement check; e2e characters in matches) | PASS |
| Environmental occlusion (walls, closed doors are world geometry) | unit (hidden behind a world wall, not behind interactable-only bodies, occlusion off) | PASS |
| Maximum distance, distance scaling and fading | unit (`distance_look`, hidden beyond the limit) | PASS |
| Visibility modes all, teammates, opponents, disabled (no node at all) | unit | PASS |
| Late joining, reconnection, host migration, disconnection (away: hidden), kick and scene transition cleanup | e2e `recovery`, `migration` (new checks), unit (away) | PASS |
| Readability at different resolutions | size follows the interface canvas (unit size formula at any window height); one capture at 1152 × 648 inspected | PASS (formula); other window sizes not visually inspected |
| Performance with eight connected players | eight simulated instances on one PC (above); direct measurement of seven visible nameplates | PASS (simulated): host 44–58 kB/s sent (Batch 06: 50 kB/s), steady rounds 2.2–4.7 ms process per frame (Batch 06: 2.8 ms; spikes only in rounds with a reload or a client interruption, 8 instances sharing 4 CPUs), memory and object counts flat over 13 rounds; seven nameplates 0.15 ms per frame (about 22 µs each, headless). Real eight-player hardware: HUMAN TEST REQUIRED |

## Display validation
| Item | How | Result |
| --- | --- | --- |
| Resolution detection (desktop size per monitor) and selection | unit `test_display_resolutions`; `display_probe` | PASS |
| 2560 × 1440, 3840 × 2160, 7680 × 4320, 3440 × 1440, 3840 × 1600, 5120 × 1440, 5120 × 2160 offered when the monitor is that large | unit (generated lists for simulated 1440p, 4K, 8K, ultrawide and super-ultrawide desktops) | PASS (list logic) |
| The same sizes on real monitors | no such monitor here (both are 1920 × 1080) | HUMAN TEST REQUIRED |
| Ultrawide and other shapes: interface | `ui_layout_probe` at 21:9 and 32:9 window shapes (layout depends only on the shape) | PASS |
| Windowed, Borderless, Fullscreen; fullscreen resolution (3D render size) | `display_probe` | PASS |
| Monitor selection, moving to the second monitor, Borderless on it, missing monitor fallback | `display_probe` with the real second monitor | PASS |
| Settings persistence | `settings_set`/`settings_check`; unit | PASS |
| Confirmation countdown and automatic rollback; Revert; Keep Changes | `display_probe`; unit `test_display_confirmation` | PASS |
| Invalid or oversized saved configuration recovery | unit; `display_probe` (oversized size fits the monitor; missing monitor) | PASS |
| Interface scaling across shapes; F3 fits | `ui_layout_probe` (140 screens); two screenshots inspected (Task 13) | PASS |
| Physical 1440p, 4K, 8K, ultrawide, super-ultrawide monitors; Windows DPI scaling above 100 %; mixed-DPI multi-monitor; monitor hot-plug while running | hardware not available | HUMAN TEST REQUIRED |

## Failures found and fixed during v1.1.0
| Found by | Problem | Fix |
| --- | --- | --- |
| Unit (Task 07) | After a snapshot restore, players no longer in the roster stayed in the group tables | Reconciliation scans every table |
| Lobby screenshots (Task 09) | Roster squeezed under the group controls; team selector clipped | Groups panel moved beside the chat; widths adjusted |
| Match start (Task 11) | Script error: untyped array assigned to a typed one when the lobby closed | Typed variable in `LobbyGroupsPanel._refresh_invites` |
| `display_probe` (Task 12) | V-Sync check expected 60 FPS in a window; Windows shows the fastest monitor's rate (240 Hz) | Check and FPS note use the fastest monitor (environment, not a regression; Decision D-05) |
| Investigation (Task 12) | 2560 × 1440 and larger sizes missing: the list was limited to the usable area minus the frame; fullscreen offered nothing | Sizes up to the desktop size; fullscreen resolution choice |
| `ui_layout_probe` (Task 13) | F3 overlay ran past the bottom of the window in a match at 16:9 and wider | Two columns, text shrinks to fit |
| e2e `groups` (Task 14) | A client saved a colour as its preference even when the host refused it | Saved only once the host's state confirms it |
| Unit `test_group_recipes` (Task 16) | With teams, parties and individual colours off, the lobby still kept an empty 6 px group panel (cosmetic) | Empty rows and the empty panel hide themselves; UI layout probe 140/140 and the lobby UI session pairs rerun: PASS |
| Code review of PR #9 (Task 18) | An inviter who left the party kept its open invitations (the invitee could still join); a refused invitation could leave a new one-person party; refused team/party chat lines were answered before the rate limit | Invitations end with the inviter's membership; all refusals checked before a party is created; rate limit first. Unit `test_group_recipes` (two new checks) 51/51, compile 147, ENet `groups`, `voice`, `authz`, `session_ui` (chat burst limit) PASS |
| Test corrections (not defects) | Nameplate test expected "P2" (roster name is "P 2"); a freed wall still occluded within the same frame; wrong expected smallest size; one e2e check that could not fail | Tests corrected |

No release-blocking defect is known.

## Visual inspection performed
Screenshots inspected in this session: lobby with sample teams, colours, a party and an invitation at 1152 × 648 (3, Task 09); a remote character's nameplate (1, Task 11); the Video page (1, Task 12); F3 before and after the fix (2, Task 13). Every other screen and window shape was checked automatically (containment and minimum sizes), not looked at.

## Not performed here (HUMAN TEST REQUIRED; deferred to the next game's development)
- Real EOS sessions between computers with parties, teams, colours, team/party chat and nameplates; three to eight real players; eight-player performance on real hardware and networks.
- Physical monitors other than 1920 × 1080 (1440p, 4K, 8K, ultrawide, super-ultrawide), DPI scaling above 100 %, mixed-DPI monitors, hot-plugging a monitor while the game runs.
- Nameplate readability judged by people on large and small monitors.
- Items carried from 1.0.0 (docs/batch06/PLAYTEST.md "Deferred after MFT 1.0.0").
