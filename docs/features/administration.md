# Administration (player management, moderation, host match controls)

**Painting Ball Z (PBZ-00 note):** inherited and kept. Tab becomes the scoreboard plus this management panel (PBZ-128). The host global mute applies to voice only; with voice retired (PBZ-009) it is no longer offered (the panel shows Mute for All only with `communication/voice_enabled`). Decision PBZ-009: no new text-chat mute is added (not in the approved scope); text-chat moderation is kick, vote kick and the inherited chat rate limits.

Batch 03 Tasks 25–34. Host-authoritative; nothing here is a scoreboard (no scores, kills, deaths, rankings or timers). Team and party membership (v1.1.0) is infrastructure shown in the lobby (groups.md), never a ranking.

## Code
| Concern | Code |
| --- | --- |
| Vote rules and tally (pure) | `net/admin/vote_kick.gd` (`VoteKick`) |
| Vote network side, action entry points, configuration | `net/admin/admin.gd` (autoload `Admin`, after `Voice`) |
| Removal, exclusion, global mute, restart, return to lobby, end session | `net/session.gd` (`remove_player`, `set_admin_muted`, `restart_match`, `return_to_lobby`, `end_session`, `_rpc_removed`, `excluded`, `admin_muted`) |
| Provider lobby kick | `NetworkProvider.kick_member()`; EOS `EOSProvider.kick_member()` (`KickMemberOptions`) |
| Transport voice mute | `VoiceTransport.set_admin_mute()`; EOS lobby `hard_mute_member` |
| UI | `ui/player_management_panel.gd` (`PlayerManagementPanel`), `ui/vote_banner.gd` (`VoteBanner`), `App.open_player_panel()`, Escape menu "Players", lobby "Players" button, HUD compact vote banner |

## Configuration (project settings `administration/*`, `Product.administration()`)
`player_management_enabled` (true), `vote_kick_enabled` (true), `vote_kick_threshold` (0.5), `vote_kick_min_players` (3, never below 2), `vote_kick_duration_sec` (30, 5–300), `vote_kick_cooldown_sec` (60). Moderation timers only: no match timers exist.

## Player Stats & Management (`PlayerManagementPanel`)
- Open: Tab (`player_management`, physical Tab) in a match when gameplay input is free; Escape menu "Players (Tab)"; lobby "Players" button. Close: Tab, Escape or Close. While open: cursor released, `App.gameplay_input_allowed()` false (no movement, interaction, device holds), world and session keep running; push-to-talk still works (`App.voice_keys_allowed()`). Closed on every session state change.
- Shows: connected / maximum players (plus "· N reconnecting" for reserved places, Batch 04); one row per player: name with "(you)"/"(host)", ping, PBZ-073 with teams a Team column (a menu: your own row switches your team, also during a match; the host's menu on another row moves that player; "(current)" and "(full)" teams disabled; disabled with the reason as tooltip; groups.md "Team switching in a match"), (round trip to the host measured by the host, `Session.pings`; "host" for the host, "—" when not measured: never estimated; "Reconnecting" for a reserved place), voice state (local: `Voice.transmission_status()`; others: Speaking / Silent / Muted by you / Muted by the host; "—" while reconnecting), your volume (0–200 %) and Mute/Unmute for others, Vote Kick (non-host targets; disabled with the reason as tooltip), host-only **Host** menu per player (Batch 04: Mute/Unmute for All, Make Host — disabled while that player is reconnecting/not synchronized, during recovery or while an offer is pending — and Kick; one menu keeps the row within 1152 px); the running vote with Vote Yes/No; host controls (Restart Match, Next Cycle (PBZ-069: enabled at the cycle results; match.md "Continuation"), Endless Arena (PBZ-070: confirmed; match.md "Endless arena"), New Endless Arena (PBZ-071: during endless play, a random seed, confirmed; match.md "Endless regeneration"), Return Everyone to Lobby, End Session). Disruptive actions ask for confirmation (`ModalDialog`).
- **Scoreboard (PBZ-128, GAME.md §14):** while a match runs (`PlayerManagementPanel.scoreboard_active()`: session ACTIVE and a match phase other than NONE, so also in the shop, the results and endless play) the panel is titled "Scoreboard" with the phase line (`MatchPhases.hud_text()`) as its subtitle. In team play one strip per team: its colour chip, name, round points, map wins of the cycle and cycle points (`ScoreLedger.team_points`, `team_wins`). Per player, between the name and Ping: Score, Kills, Ring-outs, Headshots, Removals (this map's values, the cycle's in each value's tooltip) and Map wins (the cycle's), all read from the replicated `ScoreLedger` (no state of its own, nothing sent). Rows: team order (no team last), then score, equal scores by name (`sorted_users()`); the local row has the gold-edged `RowPanelSelf` style. The player's character colour as a chip before the name and the team's colour chip on the Team menu (when team colours apply). Outside a match (lobby "Players" button) the title is "Players" and the statistic columns and team strips are absent. The panel switches mode by itself when the match starts or ends while it is open. A rebuild (roster change) that frees the focused control puts the focus back on Close, so keyboard and controller navigation never get lost. Every management control (Team menus, Vote Kick, the Host menu, the vote, host controls) is unchanged; 1090 px wide in a match, 900 px outside, within the 1152 px base window.
- Disable: `administration/player_management_enabled = false` (no Tab, no buttons). Extend: `PlayerManagementPanel.row_extensions` (`func(row: HBoxContainer, entry: Dictionary)`) and `section_extensions` (`func(box: VBoxContainer)`).

## Individual voice volume and local mute (Task 26)
`Voice.set_player_volume/set_player_muted` saved by stable user_id (`Settings [voice_players]`). Applied to every playback route of that player (direct, intercoms, radios: the speaker's gain multiplies all taps), so devices cannot bypass a local mute; muting also stops EOS reception (`set_receiving`). Listener-only: never changes the speaker's intensity, hearing range, noise events or anyone else's audio.

## Host global mute (Task 27)
- `Session.set_admin_muted(user_id, on)` (host only, not the host itself): roster flag `muted` (wire flag 8) broadcast to everyone; kept in `Session.admin_muted` so leaving and rejoining the same session keeps it; survives restart and return to lobby; cleared when the session ends. Does not change the player's saved microphone settings.
- Enforcement: the muted client stops capture and sending (`Voice._update_capture`, `_can_send`), shows "Muted by the host" (HUD, settings, panel) and gets a private notice; the host rejects its voice metadata (no proximity/device routes, no voice noise events); every legitimate client drops its audio (`Voice._on_frames`) and zeroes its taps; EOS additionally hard-mutes the member in the lobby RTC room. Applies to lobby, proximity, intercom and radio voice alike.
- Limitation: over EOS the RTC audio goes peer to peer, not through the host. The hard mute is the transport-level enforcement EOS offers; the development ENet transport has none, so there a modified client could still send audio that unmodified clients then drop.

## Host kick and session exclusion (Task 28)
`Session.remove_player(user_id, by_vote)` (host only; never the host): adds the stable id to `Session.excluded`, sends `_rpc_removed(KICKED|VOTED)` to that player, removes the roster entry at once (character removed by `MatchWorld`, held objects dropped by `WorldSync.unregister_player`, device holds released by `VoiceDevice`, voice speaker removed by `Voice`, vote cancelled if they were its target/initiator), posts "<name> was removed by the host/by a player vote.", kicks the provider lobby membership (EOS: lobbies use `rejoin_after_kick_requires_invite`, and MFT never sends invites) and disconnects the peer after 0.5 s. The removed client leaves immediately and shows "Removed from session: You were removed from the session by the host." (or "...by a player vote.") and returns to the main menu. Rejoining by code or browser is refused in the handshake ("You were removed from this session and cannot rejoin it.") for the rest of the session; a new session admits them again (no permanent bans). PBZ-116: the removed player's game state goes with its place (wallet, build, score row, ammunition; its balls in the air end without a result or push; recovery.md "Reservation expiry, the away body and kick exclusions").

## Vote kick (Tasks 29–30)
- Any player may start one against another non-host player (Player Management, confirmation). The host can never be a target (permanent decision); the host may start or join votes too.
- Required Yes = ceil(connected players at initiation × threshold), frozen: 3→2, 4→2, 5→3, 6→3, 7→4, 8→4; ties pass. The initiator's Yes is automatic; the target can vote No, never Yes; only players connected at initiation vote, once each; uncast votes are not Yes; a voter who leaves loses their vote (the requirement never drops).
- One vote at a time; at least `vote_kick_min_players` connected. Cooldown: the same initiator cannot start another vote, and no new vote can target the same player, for `vote_kick_cooldown_sec` (from the initiator's last start / the end of the last vote about that target).
- Resolution on the host (`Admin._host_update`, also every 0.25 s): passes as soon as Yes reaches the requirement → `Session.remove_player(target, true)`; fails at the deadline or once the requirement is out of reach; cancelled when the target or the initiator leaves or the match restarts/loads. Messages: "Vote passed/failed (n Yes, m No…)", "Vote cancelled: …" (system chat, never the lobby code).
- Network: `_rpc_vote_start(target)` and `_rpc_vote_cast(id, yes)` are any_peer requests (PBZ-118: types checked first, at most 1/s burst 3 and 2/s burst 4 per player through `Session.requests`; networking.md "Client request validation"); the host derives the sender from the transport peer and validates everything (duplicates, outsiders, target Yes, host target, cooldowns, min players). `_rpc_vote_state(packet)` is authority-only (peer 1); packet ≤ 8 ids per list, under the EOS packet limit.
- UI: `VoteBanner` in the lobby (with Vote Yes/No) and in Player Management; compact HUD line in the match ("press Tab to vote").

## Host match controls (Tasks 31–34; sessions.md)
- Restart match (`Session.restart_match`, ACTIVE only): new match id and spawns, every peer drops its world and loads a fresh one (`App` and the e2e loader unload first; `WorldSync.attach_world` detaches a still-freeing old world). Resets player positions/velocities/stamina, ball, held objects, doors, lights, flashlights, intercom/radio holds and recorder (the station is part of the world). Keeps roster, identities, preferences, global mutes, exclusions and the connected voice channel.
- Return everyone to lobby (`Session.return_to_lobby`, STARTING/LOADING/ACTIVE): clears ready/loaded/spawn, `_rpc_return_to_lobby`, everyone to LOBBY on the same lobby and code (code display hidden again), world and characters removed, voice falls back to global lobby voice, lobby status "waiting"; the group can ready up and start again. Mutes and exclusions kept.
- End session (`Session.end_session`): `_rpc_removed(SESSION_ENDED)` to every client ("Session ended: The host ended the session."), then the normal host leave (peers closed, lobby destroyed, voice transport stopped, microphone released, recorder cleared with the world). Everyone ends on the main menu and can host or join again.
- No client RPC exists for any host action; host→client messages are authority RPCs (only peer 1 accepted) and `server_relay` is off.

## Diagnostics (Task 37)
F3 `Admin:` line (`Admin.diagnostics_text()`): host controls or player, number muted by the host, (host only) excluded identities this session, running vote (target name, Yes/required, No, seconds left) or none; "Admin: -" outside a session. Counts and names only.

## Batch 04 entry points
Batch 03 planning note, implemented in Batch 04: see "Recovery and host changes" below (exclusions, admin mutes and vote cooldowns migrate; a running vote is cancelled; device holders migrate as entity state; the recorder stays local; excluded ids stay refused on reconnection).

## Recovery and host changes (Batch 04)
- Authority follows the gameplay host (`Session.is_host`): after a transfer or migration the new host
  gets every host control and the old host none (it returns as a regular player, or is reserved/released).
- Migrated with the `session`/`admin` state sections (recovery.md): exclusions, admin mutes (reapplied
  to the voice transport by `Session.become_host`), vote-kick cooldowns (as ages), next vote id. The
  `admin` section has a validator (`Admin.validate_section`): a malformed section is rejected before
  restore instead of resetting the cooldown tables (O-11).
- An active vote is cancelled on every host change (`Session.host_changed`) or recovery phase on a
  client, with the local notice "The vote was cancelled because the host changed."; votes are refused
  while recovering ("Votes are paused while the session recovers."); thresholds count connected players
  only (reserved places do not vote and cannot be targeted). The 50 % rule and host immunity are
  unchanged and apply to the new host.
- Kicked players stay excluded through reconnection, application restart and migration; exclusion is
  checked before readmission even when late joining is enabled (recovery group e2e).
- "Make Host" (voluntary transfer): see settings_ui.md / recovery.md.
- Human (owner, real EOS, two PCs, Batch 04 closure): administrative authority moves to the new host
  and stays there after the old host reconnects; host global mute blocks intercom, radio and the local
  recording station; a kicked player cannot rejoin a joinable active match (repeated attempts); End
  Session returns both PCs to the main menu: PASS.
- Human (Batch 06 final validation, owner, real EOS, desktop + laptop, 2026-12-05): host global mute and its restrictions (not overridable by the muted player, local recorder restricted), unmute, Restart Match with a world reset, Return Everyone to Lobby, a new match from the lobby, End Session, Make Host: PASS.

## Tests
| Test | Command | Result |
| --- | --- | --- |
| Unit: vote rules | `godot --headless --path . res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none --only=vote_kick_rules` | PASS (required table 3–8, initiator Yes, target Yes/duplicate/outsider refused, tie passes, early failure, deadline, frozen requirement, packet size) |
| Unit: roster mute flag | `... --only=roster_muted_flag` | PASS |
| Admin pair (local ENet) | `bash tests/e2e/run_pair.sh <godot> <dir> host_admin:client_admin --provider=enet` | PASS: client host-actions refused (6), forged vote against the host refused by the host; global mute (client told, capture stopped, nothing heard on the host), unmute (heard again); restart (new match id, door/ball/position/stamina reset on both, mute and voice channel kept); return to lobby (same code, world gone, ready reset) and second match; kick (roster, character, speaker, exclusion, message; client "Removed from session", voice released; rejoin refused); end session; new session admits the player; end session for everyone ("Session ended") |
| Vote group (three instances, local ENet) | `bash tests/e2e/run_group.sh <godot> <dir> host_vote client_vote,client_target --provider=enet` | PASS: vote against the host refused; vote 1 (2 of 3 needed): initiator auto-Yes, duplicate refused, target Yes refused, target No + host No → failed early; cooldown refused; vote 2 cancelled when the target left (target rejoins, not excluded); vote 3 passed with the host's Yes → target removed by vote, rejoin refused |
| Layout | `screenshot_probe ... --shot-match --shot-players` | checked once (Batch 03) |
| PBZ-123 unit: controller administration | `... --only=management_controller` | PASS: no voice transport, column, volume, mute or Mute for All; Make Host and Kick in the host menu; both Team menus, Vote Kick, the Host menu, Restart Match, Return Everyone to Lobby and Close in the focus chain (keyboard and controller) |
| PBZ-128 unit: scoreboard | `... --only=scoreboard` | PASS: title and phase subtitle, team strips (round points, map wins with singular, cycle points), rows by team then score, the local row gold-edged, score, kills, ring-outs and map wins from the ledger with cycle tooltips, headings aligned over their values, skin and team chips, fits 1152 × 648, management controls in the focus chain, focus back on Close after a rebuild, the plain Players list outside a match, no colours of its own |
| PBZ-123: inherited pairs on the run branch | `admin`, `vote`, `session_ui`, `session_private`, `groups` (ENet) | PASS (2026-12-09; communication.md "Verification (PBZ-123)") |
| Real EOS: lobby kick, hard mute, two PCs | — | PASS (owner: Batch 03 approval; Batch 04 B13–B15) |
| Real multiplayer vote kick and other 3+ player human tests | — | Deferred to Batch 06 (owner decision, Batch 03 round 2), then deferred after MFT 1.0.0 (owner-accepted, docs/archive/mft-1.1.0/batch06/PLAYTEST.md; not passed); the automated group and unit rules above stay in the regression suite |

## History
- Batch 03 T37: F3 admin line. T36: `PlayersSign` in the arena explains the panel, vote kick and host controls.
- Batch 03 T25–T34: player management panel, per-player volume/mute UI, host global mute, kick with session exclusion, vote kick, host controls, restart/return/end. Found by the admin pair: a restarted world could start without characters when the new world was created before the old one was freed (same frame) → `WorldSync.attach_world` now detaches the previous world.
- Batch 06 (BUG_REGISTER.md): a host entering a handover cancels the running vote through `_host_cancel`, so the target gets its cooldown before the state is handed on (R06; a vote running when the host crashes is still lost without cooldown); a globally muted player who becomes host is unmuted (`become_host`, V02); kicking a player the new host waits for ends the restore wait (R09); host menu and volume focusable (U07).
