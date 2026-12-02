# Sessions (lobby lifecycle, roster, ready, chat, match flow)

`net/session.gd` (autoload `Session`): provider-independent, player-hosted, host-authoritative. Runs Godot's high-level multiplayer (SceneMultiplayer) over the provider peer (`Online.provider`). RPCs live on `/root/Session` on every peer.

## Authority rules
- Host = multiplayer peer 1. It owns the roster, ready flags, chat relay, match transitions and ping table.
- Client→host requests are `any_peer` RPCs (`_rpc_set_ready`, `_rpc_chat_request`, `_rpc_loaded`, `_rpc_pong`; gameplay requests live in `WorldSync`); the host maps the sender's peer ID to a roster entry and validates state and values.
- Host→client RPCs are `authority` RPCs (only peer 1 is accepted): `_rpc_roster`, `_rpc_chat`, `_rpc_load_match`, `_rpc_match_active`, `_rpc_session_closed`, `_rpc_ping`, `_rpc_pings`.
- Helpers for gameplay modules: `Session.user_for_peer(peer_id)`, `Session.peer_for_user(user_id)`, `Session.world_scene()` (project setting `game/match_scene`, default `res://world/test_map/test_map.tscn`).
- `server_relay = false`: clients cannot message each other through the host.
- Starting is host-only: `start_match()` returns an error on clients and no client start RPC exists.

## Join handshake (SceneMultiplayer authentication)
The client sends `{game, app_version, protocol, user_id, name}` via `send_auth`. The host (`_validate_join`, `_join_problem`) rejects with a reason, delivered before disconnecting, when: different game; protocol ≠ `product/network_protocol_version`; claimed user_id ≠ transport identity (`get_peer_user_id`); identity already present or joining; state ≠ LOBBY (no late join yet); capacity reached; not a lobby member within 5 s (`is_lobby_member`). Names are re-sanitized by the host. Timeouts: `online/handshake_timeout_sec` (handshake), `online/p2p_connect_timeout_sec` (whole connection). A player appears in the roster only after this P2P handshake, so lobby membership alone never counts as connectivity.

## Roster
`Session.roster`: user_id → `{user_id, peer_id, name, ready, host, loaded, order, spawn}`, broadcast whole (≤ 8 entries) on every change. Keyed by stable identity for future reconnect and migration (Batch 04).
Wire format (Batch 02): `Session.encode_roster()` sends one array per player `[user_id, peer_id, name, flags(ready=1|host=2|loaded=4), order, spawn]`; `decode_roster_entry()` validates and re-sanitizes names. Reason: EOS packets are capped at 1170 bytes without fragmentation; eight dictionary entries measured 1928 bytes (would fail on EOS with about five or more players), the array format 840 bytes. Unit test `test_roster_fits_eos_packet`.

## States (`Session.State`)
MAIN_MENU, DISCOVERY (browser), CREATING, JOINING, LOBBY, STARTING (host only, brief), LOADING, ACTIVE, LEAVING, FAILED (`last_error`; `retry()` when `has_retry()`, `acknowledge_failure()` → MAIN_MENU). Returning a running match to the lobby is a Batch 03 admin control and is not implemented.

- Host: `host_lobby({name, public, capacity, late_join})` → CREATING → provider lobby → host peer → LOBBY.
- Join: `join_lobby(info)` or `join_by_code(code)` (format errors returned immediately) → JOINING → resolve code → precheck (protocol, status, capacity from lobby metadata) → provider join → client peer → handshake → LOBBY.
- Start: everyone ready (host included) → `start_match()` → STARTING → `_rpc_load_match` → LOADING everywhere → the world loader calls `report_loaded()` → host waits for all → `_rpc_match_active` → ACTIVE. Lobby status becomes `starting`, then `in_match`. The host disconnects players not loaded within `online/loading_timeout_sec`; clients give up 10 s later.
- `leave(message = "")`: cancels pending provider operations, host notifies clients (`_rpc_session_closed`), closes the peer, leaves or destroys the lobby, resets; ends in MAIN_MENU, or FAILED(message). Used for cancel (creating/joining/loading), leave lobby, leave match and failures. A generation counter makes late coroutine results harmless.
- Host loss: `server_disconnected`, provider `lobby_lost`, or no host ping for `online/host_silence_timeout_sec` → FAILED "Connection to the host was lost." → main menu. Host migration is Batch 04.

## Chat
`send_chat(text)` → host `_host_chat`: `TextRules.sanitize_chat` (control characters removed, whitespace collapsed, `online/chat_max_length`), burst limit `online/chat_burst_count` per `online/chat_burst_window_sec` (excess gets a private notice), then broadcast `{kind: player|system|notice, user_id, name, text}`. Receivers sanitize again; the UI renders plain text only. Join/leave system messages; the last 20 messages are sent to new joiners. `Session.chat_history` keeps 100. Signal `chat_received(entry)`.

## Ping and unreliable messages
The host pings each client every second (unreliable), stores RTT per user_id in `Session.pings` and broadcasts the table. Clients display the host-measured RTT. Packet loss is not measured. Batch 02 removed the placeholder `send_look` RPCs; player states (`WorldSync`, player.md) are the unreliable traffic now.

## Tests
`tests/e2e/session_e2e.tscn`, driven by `tests/e2e/run_pair.sh <godot_console> <dir> <role> [args]` (host = profile dev1, client = dev2):
- `client`: join by code, roster, chat both ways, client start refused, ready, start, loading, active, ping, client leave, host leave. Local ENet (`--provider=enet`): PASS (Batch 01 T10, T27). EOS: needs two identities (one Windows user = one EOS identity) → HUMAN TEST REQUIRED.
- `client_badproto`: client protocol 999 → host rejects in the handshake, client FAILED "Incompatible version…": PASS (ENet).
- `client_badcode` (single instance): "AB" → format error; unknown code → FAILED after a finite timeout: PASS (ENet; with EOS the message is "no longer exists or the code is wrong").
- Recovery (Task 21, ENet): `client_cancel` (cancel while joining → MAIN_MENU, no late failure after the connect timeout), `host_leave:client_hostleft` (client FAILED "The host closed the session." → main menu, lobby left), `host_crash:client_hostleft` (host process killed → "Connection to the host was lost."), chat burst notice in `client`: all PASS.
- Compatibility (Task 22): lobby metadata (`app_version`, `protocol`) shown in the browser and prechecked before joining; the handshake enforces it (`client_badproto` PASS). Application version and protocol version are separate settings (architecture.md).

## Guards (Batch 01 playtest fix)
- `host_lobby()` / `join_lobby()` call `_online_or_fail()`: when `Online.is_ready()` is false (provider failed, EOS library missing, still signing in) they go straight to FAILED with "Cannot create a lobby: <reason>" / "Cannot join a lobby: <reason>" and never enter CREATING/JOINING. `join_by_code()` returns "Cannot join: <reason>" inline. The main menu also keeps Host/Join disabled until signed in.
- `_check_stuck_state()` (every heartbeat) is a last-resort watchdog: CREATING/JOINING longer than 3 × `online/operation_timeout_sec` + `online/p2p_connect_timeout_sec` + 15 s → cancelled with a message; LEAVING longer than `operation_timeout_sec` + 10 s → closed locally. `leave()` keeps its generation so a forced cleanup is not overwritten later.
- Test: `res://tests/e2e/session_e2e.tscn -- --profile=dev5 --e2e-role=offline_guard --provider=none` → immediate FAILED with readable reasons, never CREATING/JOINING: PASS.
