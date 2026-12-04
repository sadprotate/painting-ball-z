# Sessions (lobby lifecycle, roster, ready, chat, match flow)

`net/session.gd` (autoload `Session`): provider-independent, player-hosted, host-authoritative. Runs Godot's high-level multiplayer (SceneMultiplayer) over the provider peer (`Online.provider`). RPCs live on `/root/Session` on every peer.

## Authority rules
- Host = multiplayer peer 1. It owns the roster, ready flags, chat relay, match transitions and ping table.
- Client→host requests are `any_peer` RPCs (`_rpc_set_ready`, `_rpc_chat_request`, `_rpc_loaded`, `_rpc_pong`; gameplay requests live in `WorldSync`); the host maps the sender's peer ID to a roster entry and validates state and values.
- Host→client RPCs are `authority` RPCs (only peer 1 is accepted): `_rpc_roster`, `_rpc_chat`, `_rpc_load_match`, `_rpc_match_active`, `_rpc_session_closed`, `_rpc_removed`, `_rpc_return_to_lobby`, `_rpc_ping`, `_rpc_pings`.
- Host-only actions (start, restart, return to lobby, end session, kick, global mute; administration.md) run locally on the host; no client RPC exists for them.
- Helpers for gameplay modules: `Session.user_for_peer(peer_id)`, `Session.peer_for_user(user_id)`, `Session.world_scene()` (project setting `game/match_scene`, default `res://world/test_map/test_map.tscn`).
- `server_relay = false`: clients cannot message each other through the host.
- Starting is host-only: `start_match()` returns an error on clients and no client start RPC exists.

## Join handshake (SceneMultiplayer authentication)
The client sends `{game, app_version, protocol, user_id, name}` via `send_auth`. The host (`_validate_join`, `_join_problem`) rejects with a reason, delivered before disconnecting, when: different game; protocol ≠ `product/network_protocol_version`; claimed user_id ≠ transport identity (`get_peer_user_id`); identity already present or joining; state ≠ LOBBY (no late join yet); capacity reached; not a lobby member within 5 s (`is_lobby_member`). Names are re-sanitized by the host. Timeouts: `online/handshake_timeout_sec` (handshake), `online/p2p_connect_timeout_sec` (whole connection). A player appears in the roster only after this P2P handshake, so lobby membership alone never counts as connectivity.

## Roster
`Session.roster`: user_id → `{user_id, peer_id, name, ready, host, loaded, muted, order, spawn}` (`muted` = host global voice mute), broadcast whole (≤ 8 entries) on every change. Keyed by stable identity for future reconnect and migration (Batch 04).
Wire format (Batch 02): `Session.encode_roster()` sends one array per player `[user_id, peer_id, name, flags(ready=1|host=2|loaded=4|muted=8), order, spawn]`; `decode_roster_entry()` validates and re-sanitizes names. Reason: EOS packets are capped at 1170 bytes without fragmentation; eight dictionary entries measured 1928 bytes (would fail on EOS with about five or more players), the array format 840 bytes. Unit test `test_roster_fits_eos_packet`.

## States (`Session.State`)
MAIN_MENU, DISCOVERY (browser), CREATING, JOINING, LOBBY, STARTING (host only, brief), LOADING, ACTIVE, LEAVING, FAILED (`last_error` + `last_error_title` for the dialog: "Connection problem", "Removed from session", "Session ended"; `retry()` when `has_retry()`, `acknowledge_failure()` → MAIN_MENU).

- Host: `host_lobby({name, public, capacity, late_join})` → CREATING → provider lobby → host peer → LOBBY.
- Lobby creation posts a local system chat line "Public lobby created." / "Private lobby created." (never the code; settings_ui.md "Lobby code privacy").
- Join: `join_lobby(info)` or `join_by_code(code)` (format errors returned immediately) → JOINING → resolve code → precheck (protocol, status, capacity from lobby metadata) → provider join → client peer → handshake → LOBBY.
- Start: everyone ready (host included) → `start_match()` → STARTING → `_rpc_load_match` → LOADING everywhere → the world loader calls `report_loaded()` → host waits for all → `_rpc_match_active` → ACTIVE. Lobby status becomes `starting`, then `in_match`. The host disconnects players not loaded within `online/loading_timeout_sec`; clients give up 10 s later.
- Host match controls (Batch 03, administration.md): `restart_match()` (ACTIVE → STARTING/LOADING with a new match id and spawns via `_launch_match()`; clients accept `_rpc_load_match` in LOBBY or ACTIVE; every peer reloads the world), `return_to_lobby()` (`_rpc_return_to_lobby`, ready/loaded/spawn reset, lobby status `waiting`, code hidden again), `end_session()` (`_rpc_removed(SESSION_ENDED)` to every client, then `leave()` with that closing message).
- Removal: `remove_player(user_id, by_vote)` → `excluded` (stable ids refused by `_join_problem` for the rest of the session), `_rpc_removed(KICKED|VOTED)` (client leaves at once with the matching title/message), roster entry removed, provider `kick_member`, peer disconnected after 0.5 s. `set_admin_muted(user_id, on)` → roster `muted`, `admin_muted` (kept across rejoin), transport hard mute, notices. `excluded`/`admin_muted` are cleared by `_reset_session()` (no permanent bans).
- `leave(message = "", title, closing_message)`: cancels pending provider operations, host notifies clients (`_rpc_session_closed`), closes the peer, leaves or destroys the lobby, resets; ends in MAIN_MENU, or FAILED(message). Used for cancel (creating/joining/loading), leave lobby, leave match and failures. A generation counter makes late coroutine results harmless.
- Host loss: `server_disconnected`, provider `lobby_lost`, or no host ping for `online/host_silence_timeout_sec` → FAILED "Connection to the host was lost." → main menu. Host migration is Batch 04.

## Communication and administration lifecycle (Batch 03 Task 35)
| Transition | Voice | Devices / recorder | Administration / UI |
| --- | --- | --- | --- |
| Enter lobby (host or join) | transport starts (EOS lobby RTC room); microphone notice once; global playback | — | Players button; vote banner |
| Start match / restart | same room stays connected; spatial playback once ACTIVE | restart reloads the world: holds end (`VoiceDevice._exit_tree` → `Voice.end_device_hold`), recorder cleared (`RecorderStation._exit_tree`) | panel and recorder panel close on every state change; running vote cancelled |
| Return to lobby | back to global playback (no local character) | world freed: holds/recorder cleared | ready reset; mutes/exclusions kept; vote cancelled |
| Player leaves / kicked / removed by vote | speaker removed (`Voice._on_roster`), device hold released by the host | held objects dropped (`WorldSync.unregister_player`) | vote cancelled if target/initiator; removed player: FAILED with title, transport stopped, microphone released |
| Leave / end session / connection lost / close app | `Voice._end_session` (transport stopped, speakers freed, holds and suppressions cleared, microphone released) | world freed | `Admin` clears votes and cooldowns; `Session._reset_session` clears exclusions, mutes, roster; `App.quit_app` leaves first |
| Microphone device lost | chunk watchdog stops transmission after 300 ms; device falls back to the default | device hold stays but sends nothing | HUD/panel show "Microphone problem" |
| Microphone preference changed (Off, mode, device) | `_update_capture` stops/starts capture at once; transmission released | holds respect "Microphone off" | — |
Tests: voice pair, admin pair, vote group, `voice_solo_probe` (mode change mid-transmission), unit `test_dialog_follows_owner` (confirmation dialogs owned by a panel vanish with it). Confirmation dialogs of Player Management are tied to the panel (`ModalDialog.ask(..., owner_node)`), so a state change never leaves an orphaned host-action dialog.

## Chat
`send_chat(text)` → host `_host_chat`: `TextRules.sanitize_chat` (control characters removed, whitespace collapsed, `online/chat_max_length`), burst limit `online/chat_burst_count` per `online/chat_burst_window_sec` (excess gets a private notice), then broadcast `{kind: player|system|notice, user_id, name, text}`. Receivers sanitize again; the UI renders plain text only. Join/leave system messages; the last 20 messages are sent to new joiners. `Session.chat_history` keeps 100. Signal `chat_received(entry)`.

## Ping and unreliable messages
The host pings each client every second (unreliable), stores RTT per user_id in `Session.pings` and broadcasts the table. Clients display the host-measured RTT. Round 6: packet loss is measured from the same probes, without new messages (`net/probe_loss.gd` `ProbeLoss`, `Session.packet_loss(user_id)`): the host counts pings without a pong within 3 s (round trip, per peer, last 30 probes); a client counts the host's pings that never arrived from the gaps in their send times (one way; frame hitches on either PC are not counted; pings not yet received are not counted, so a total outage shows as the connection status and the 12 s host silence timeout instead). −1 until 5 probes are due; reset with the session, forgotten when a peer leaves. Shown in F3 (testing_diagnostics.md "Diagnostics overlay"). It counts every probe that did not make it, whatever the reason (network, a full queue, the transport discarding unreliable packets). Automated ENet pairs on one PC usually show 0 %, but one run in three right after a match start showed 71 % (client) / 80 % (host), consistent with each other; the likely cause, not confirmed, is ENet's packet throttle, which discards unreliable packets while heavy reliable match-start traffic raises the round-trip time. Player states are unreliable too, so such a value is a real symptom. Not yet observed over EOS. Batch 02 removed the placeholder `send_look` RPCs; player states (`WorldSync`, player.md) are the unreliable traffic now.

## World snapshot (Task 29, Batch 04 entry points)
`WorldSync` (net/world_sync.gd) "World snapshot" section; the restorable state of a running match keyed by stable ids only:
- `capture_snapshot() -> {version (SNAPSHOT_VERSION 1), protocol, map, time_ms, players: {user_id: capture_player()}, entities: {net_id: get_state()}}`. Player state: `pos`, `yaw`, `pitch`, `crouched`, `flashlight`, `stamina`, `holding` (net_id); on the host, remote players use their last accepted state and the host's stamina model. Entity states: door `{open, swing}`, switch `{on}`, prop `{holder, tp, t, pos, rot, vel, ang}`.
- `snapshot_to_bytes()` / `snapshot_from_bytes()` (Godot binary, objects never decoded; malformed → `{}`). Size: 1468 bytes for the test map with one player, so more than one EOS packet (1170): Batch 04 must chunk it on the reliable channel.
- `restore_snapshot(snap) -> bool` (host or offline; same version and map, else rejected): entity states applied by net_id and broadcast; holders not in the match are cleared (object stays where it was); present players teleported with yaw and stamina (`restore_player`); pitch/crouch/flashlight are owner-controlled and restored only for the host's own character. Unknown ids are skipped and logged.
- Not yet: late join, reconnect, slot reservation, migration (Batch 04) — these call the functions above; nothing in Batch 02 sends a snapshot over the network.
- Test: unit `test_world_snapshot` (test map: encode/decode unchanged, keyed by net_id/user_id, malformed rejected, change door/switch/ball/player then restore → all back, other map rejected). PASS.

## Tests
`tests/e2e/session_e2e.tscn`, driven by `tests/e2e/run_pair.sh <godot_console> <dir> <role> [args]` (host = profile dev1, client = dev2):
- `client`: join by code, roster, chat both ways, client start refused, ready, start, loading, active, ping, client leave, host leave. Local ENet (`--provider=enet`): PASS (Batch 01 T10, T27). EOS: needs two identities (one Windows user = one EOS identity) → HUMAN TEST REQUIRED.
- `client_badproto`: client protocol 999 → host rejects in the handshake, client FAILED "Incompatible version…": PASS (ENet).
- `client_badcode` (single instance): "AB" → format error; unknown code → FAILED after a finite timeout: PASS (ENet; with EOS the message is "no longer exists or the code is wrong").
- Administration (Batch 03, ENet): `host_admin:client_admin` pair and the three-instance `run_group.sh host_vote client_vote,client_target` (administration.md "Tests"): PASS.
- Recovery (Task 21, ENet): `client_cancel` (cancel while joining → MAIN_MENU, no late failure after the connect timeout), `host_leave:client_hostleft` (client FAILED "The host closed the session." → main menu, lobby left), `host_crash:client_hostleft` (host process killed → "Connection to the host was lost."), chat burst notice in `client`: all PASS.
- Compatibility (Task 22): lobby metadata (`app_version`, `protocol`) shown in the browser and prechecked before joining; the handshake enforces it (`client_badproto` PASS). Application version and protocol version are separate settings (architecture.md).

## Guards (Batch 01 playtest fix)
- `host_lobby()` / `join_lobby()` call `_online_or_fail()`: when `Online.is_ready()` is false (provider failed, EOS library missing, still signing in) they go straight to FAILED with "Cannot create a lobby: <reason>" / "Cannot join a lobby: <reason>" and never enter CREATING/JOINING. `join_by_code()` returns "Cannot join: <reason>" inline. The main menu also keeps Host/Join disabled until signed in.
- `_check_stuck_state()` (every heartbeat) is a last-resort watchdog: CREATING/JOINING longer than 3 × `online/operation_timeout_sec` + `online/p2p_connect_timeout_sec` + 15 s → cancelled with a message; LEAVING longer than `operation_timeout_sec` + 10 s → closed locally. `leave()` keeps its generation so a forced cleanup is not overwritten later.
- Test: `res://tests/e2e/session_e2e.tscn -- --profile=dev5 --e2e-role=offline_guard --provider=none` → immediate FAILED with readable reasons, never CREATING/JOINING: PASS.
