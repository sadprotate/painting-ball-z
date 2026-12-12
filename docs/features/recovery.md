# Recovery (late joining, reconnection, host transfer and migration)

Batch 04. Lobby lifecycle, roster, chat and the join handshake stay in sessions.md; this document
covers everything that keeps a session alive when players arrive late, drop out or the host changes.

## Research summary (Task 04, 2026-12-04)

### What exists (Batches 01–03)
- **Topology:** star. The host is Godot SceneMultiplayer peer 1 on an `EOSGMultiplayerPeer` server
  socket (`"S" + code`); clients connect to the host's PUID. `server_relay = false`: clients never
  talk to each other. Host→client RPCs are `authority` (only peer 1 accepted), client→host RPCs
  `any_peer`, the host maps the sender's peer ID to a stable user ID (`Session.user_for_peer`).
- **Identity:** EOS Connect Device ID → PUID, persistent per Windows user and product (networking.md).
  Roster keyed by user ID; peer IDs are transport handles; names are labels.
- **Lobby:** EOS lobby with ID override from the code, attributes (NAME, HOSTNAME, CODE, APPVER,
  PROTOCOL, STATUS, LATEJOIN, PUBLIC), `disable_host_migration = true` (Batch 01: lobby closes when
  the host leaves), `rejoin_after_kick_requires_invite = true`, lobby RTC room for voice.
- **Authority:** the host owns roster, ready/loaded, chat relay, match transitions, entity state
  (doors, switches, props, voice devices), player validation (`WorldSync`), moderation (`Session`
  `excluded`, `admin_muted`; `Admin` votes and cooldowns). Each peer simulates its own character;
  the host validates and relays. Props are host-simulated rigid bodies, kinematic copies on clients.
- **World state:** `WorldSync.capture_snapshot()/restore_snapshot()` (Batch 02 entry points) keyed
  by user ID and net_id; never sent over the network before Batch 04; 1.5 KB for one player, so
  larger than one EOS packet (1170 bytes, EOSG does not fragment).
- **Failure handling:** every provider call is an `AsyncOp` with a timeout; `Session.leave()` cleans
  up; host loss (`server_disconnected`, `lobby_lost`, 12 s host silence) ends the session for the
  client. No late join (`_join_problem` refuses when state ≠ LOBBY), no reconnect, no migration.

### EOS / EOSG capabilities (EOSG 2.3.1, EOS SDK 1.19.1.2; bindings checked in `eos.gd`)
| Need | Supported? | Evidence / limit |
| --- | --- | --- |
| Automatic lobby ownership transfer | Yes, if the lobby is created with host migration enabled | `CreateLobbyOptions.disable_host_migration`; member status `Promoted` (enum value 4) arrives for the new owner. MFT created lobbies with it disabled. How fast EOS promotes after an **unexpected** owner disconnect (crash, network loss) is not documented in the bindings: **unverified**, human test |
| Explicit ownership transfer | Yes | `LobbyInterface.promote_member(PromoteMemberOptions)` → `lobby_interface_promote_member_callback` |
| Lobby persists after host departure | Yes with host migration enabled and the host *leaving* (not destroying) | `destroy_lobby` still closes it for everyone (End Session) |
| Reconnecting authenticated players | Yes | Same PUID after restart (Device ID); rejoin by lobby ID allowed unless kicked (`rejoin_after_kick_requires_invite`) |
| Joining active matches | EOS has no match concept | STATUS/LATEJOIN are MFT attributes; MFT's handshake enforces admission |
| Updating lobby attributes during migration | Owner only | The new owner can update after `Promoted` |
| Voice room membership across migration | Kept while the member stays in the lobby | The RTC room belongs to the lobby, not to the gameplay host. EOSG does not bind `JoinRTCRoom`/`LeaveRTCRoom`: a member who loses lobby membership gets the room back only by rejoining the lobby (networking.md "Lobby voice room") |
| Reassigning gameplay authority | Not provided by EOS | `EOSGMultiplayerPeer` roles are fixed per socket: migration means closing the peers and creating a new server on the successor and new clients to it |
| Peer-to-peer latency between clients | Not measured | Star topology: only host↔client round trips exist. Measuring client↔client would need extra P2P connections (raw EOS P2P on another socket or a mesh peer), which the EOSG mediator design makes risky to add without two-identity testing |

**EOS lobby ownership ≠ gameplay hosting.** A promoted EOS owner is only the coordination record;
gameplay authority exists only once that player runs the server peer and has restored the state.

### Selected architecture
Extend the validated star architecture; do not replace it.
1. **Single authority record:** the gameplay host is always the EOS lobby owner (the arbiter).
   Lobbies are now created with host migration **enabled**. The development ENet provider has no
   lobby service, so there a deterministic rule over the last shared roster is the arbiter.
2. **Authority epoch:** every host change increments `Session.epoch`. The P2P socket name includes
   it (`"S" + code` for epoch 0, `"S" + code + "E" + epoch` after; EOSG accepts only alphanumeric socket names), so clients of a new host can never
   exchange packets with a stale old host; the hello carries the expected epoch; snapshots and
   freeze/migration messages carry it and are rejected when it does not match. The EPOCH lobby
   attribute tells joiners which socket to use.
3. **Recovery state machine** (`RecoveryState`): phases on top of `Session.State` (which keeps its
   coarse meaning so the world, voice and UI stay up during recovery), with an explicit transition
   table, one deadline per phase and a generation token that makes stale coroutines harmless.
4. **State registry + snapshots** (`StateSync` autoload): sections registered by the systems that own
   them (session, admin, players, entities; future games add their own) with version, dependencies,
   validation and restore hooks. Snapshots are versioned envelopes with a SHA-256 digest, sent in
   ≤ 1 KB chunks on the reliable channel with sequence numbers, completion/timeout detection and
   bounded resends. Incremental updates remain the existing reliable entity messages and unreliable
   player/prop streams.
5. **Reservations in the roster:** an unexpectedly disconnected player keeps their roster entry with
   `away = true` (slot counted, character kept stationary, held objects dropped, device holds
   released) until they reconnect or the reservation (default 180 s, `online/reservation_sec`)
   expires. Intentional leaves notify the host first and release the slot at once; kicks never
   reserve.
   Batch 02: after a late joiner or returning player's world reports loaded, the host
   explicitly resends current group/team/colour, builds and GameSystem replicas (wallets,
   scores and match progression) before the join snapshot on the reliable ordered channel.
   A cached transient peer ID cannot skip initialization of a restarted client. Stable
   authenticated user IDs still select the reserved state; no new rewards or purchases are
   executed. Snapshot copies remain ignored for these client replicas to preserve purchases
   made while an older snapshot was in transit.
6. **Reconnection and migration share one client path:** on losing the host the client freezes,
   asks the arbiter who the authority is, and either reconnects to the same host (reservation),
   becomes the host (it is the new owner), or connects to the new owner (epoch + 1).
7. **Graceful handover** (host leaves or transfers): the host freezes everyone, distributes a full
   snapshot, names the successor (`HostSelector` or the chosen player), promotes it in EOS, then
   leaves (lobby kept) or reconnects as a regular player. No rollback.
8. **Unexpected host loss:** the new host rebuilds authority from its own replica of the world (doors,
   switches and devices are reliable, so current; players and props are the last received states,
   about 50–100 ms old) and the last session state the old host distributed (exclusions, mutes,
   reservations, cooldowns). Reconnecting clients report their own frozen position, accepted within
   a tolerance, which keeps player rollback near zero. Changes the old host made but never sent are
   lost: that is the documented rollback.

### Expected behaviour and limits (as researched; see Implementation for the result)
- Host selection: eligible = connected, synchronized, not excluded; average client↔client latency is
  unavailable in the star topology, so the documented deterministic fallback (lowest join order,
  then user ID) is used. This is a deliberate deviation from the "best measured latency" wording
  (MFT's CLAUDE.md §5, archived), recorded in MFT Batch 04 STATUS.md Decisions (`docs/archive/mft-1.1.0/batch04/`).
- Split-brain: a host that loses EOS lobby membership or sees another member promoted steps down at
  once; a new host serves only after the arbiter names it. A network partition where EOS still
  considers the old host owner is treated as the client's own interruption (reconnect, not migrate).
  Consistency is preferred over availability: if no authority can be established within
  `online/recovery_timeout_sec`, the session ends with "Unable to recover session."
- Unexpected host loss on EOS depends on how quickly EOS promotes a new owner (unverified).
- Voice: EOS voice keeps flowing during gameplay recovery because the RTC room belongs to the lobby;
  speaking intensity/route metadata pauses while there is no host. A client that lost the lobby
  itself rejoins it, and its voice transport restarts.

### Security considerations
- Reconnect identity = the transport-authenticated user ID (EOS PUID) matched against the
  authoritative reservation; names, peer IDs and claims in the hello are never trusted.
- Exclusions travel with the session state through every migration; EOS kicks additionally block
  rejoining the lobby.
- Snapshots carry no secrets, codes, credentials, voice or recordings; receivers validate format,
  version, epoch, sequence, size limits and the digest before applying anything.
- The restart-recovery record stores only the lobby code, lobby name and a timestamp in the
  profile folder (no tokens), and is deleted on intentional leave, removal and end of session.

## Implementation (Batch 04)

### Components
| Path | Class / autoload | Role |
| --- | --- | --- |
| `net/recovery/recovery_state.gd` | `RecoveryState` | Phases, transition table, deadlines, `token()`, history; `MESSAGES` (player text), `FREEZING` |
| `net/recovery/session_recovery.gd` | `SessionRecovery` (node `/root/Session/Recovery`) | Client recovery loop, takeover, graceful handover, voluntary transfer offer, split-brain step-down, dev interruptions, F3 text |
| `net/recovery/host_selector.gd` | `HostSelector` | Eligibility (`candidates`), ranking (`rank`/`select`), `explain` |
| `net/recovery/rejoin_record.gd` | `RejoinRecord` | Restart-recovery record (`save`, `clear`, `load_valid`, `matches`) |
| `net/state/state_registry.gd` | `StateRegistry` | Section registration, dependency order, versions, validation, `authority_changed` |
| `net/state/snapshot_transfer.gd` | `SnapshotTransfer` | Envelope, validation (`envelope_problem`), chunk header, `Receiver` |
| `net/state/state_sync.gd` | autoload `StateSync` | `registry`, `capture`, `send_to`, pacing, acks, resends, receive/validate, `last_session_envelope` |
| `ui/recovery_overlay.gd` | `RecoveryOverlay` (App layer 7) | Phase message, elapsed seconds, Leave button |
| `net/session.gd` | autoload `Session` | Admission, reservations, `reconnect_to`, `become_host`, `step_down`, `finish_leave`, session section |

### Recovery state machine (Task 05)
`Session.recovery` (a `RecoveryState`) runs on top of `Session.State`. Phases: NONE, LATE_JOIN,
SYNCING, INTERRUPTED, RECONNECTING, HOST_TRANSFER, HOST_MIGRATION, RESTORING, COMPLETE (transient),
FAILED, TERMINATED; only the transitions in `TRANSITIONS` are accepted (refusals are logged).
`enter(phase, timeout_sec, detail)` sets a deadline (−1 = none; the loop has its own),
`SessionRecovery.tick()` (1 Hz, Session heartbeat) acts on expiry: LATE_JOIN/SYNCING fail with a short
message, HOST_TRANSFER without a handover resumes play, RESTORING finishes, others fail. The client
loop is bounded by `online/recovery_timeout_sec`. Every operation checks a loop id / token after each
`await`, so a cancelled or superseded operation stops harmlessly. `Session.finish_leave` aborts
everything (`SessionRecovery.abort`, phase TERMINATED/reset).

### State registry and snapshots (Tasks 08–10)
- Sections (scope, owner): `session` (SESSION, Session: match id, state, host, roster incl. away
  entries, reservations as seconds left, exclusions, admin mutes, late-join setting, next join order),
  `admin` (SESSION, Admin: vote cooldown ages, next vote id), `groups` (SESSION, Groups), `builds`
  (SESSION, Builds, PBZ-029: every player's upgrade levels; new host only, then resent; progression.md), `markers`
  (SESSION, Markers, PBZ-030: accepted shots per player; the new host starts every shot clock afresh; equipment.md "Firing"), `marker_ammo`
  (SESSION, Markers, PBZ-031 to PBZ-034: every hopper and tank, a running reload as time left and the last refill as time since; new host only, then acknowledged to each owner; equipment.md "Hopper and ammunition", "Reload"), `game_ids`
  (SESSION, GameState, PBZ-012: cycle, round, round serial, lives, event serial; architecture.md
  "Authoritative identifiers"; later Painting Ball Z systems add theirs through `GameSystem`), `match_setup`
  (SESSION, MatchSetup, PBZ-177: Team/FFA, shared income, rotation, solo option; after `groups`, the new host reapplies
  Team/FFA to the restored teams; match.md), `match_phases` (SESSION, MatchPhases, PBZ-051: phase, serial, round,
  timer; after `game_ids`; the timer pauses while a host change freezes the session and the new host continues
  from its own estimate of the time left; match.md "Match phases"), `match_arena` (SESSION, MatchArena, PBZ-179: arena serial,
  round, scene, loaded and late players; after `match_phases`; a new host continues the arena with its own timeout window
  and loads it if its own world is older; clients report their loaded arena again; match.md "Arena lifecycle"), `auras` (SESSION, Auras, PBZ-058: every player's aura units of its current life and the last
  applied event; a new host keeps its replica unless the capture is newer; match.md "Power aura and bounty"), `cycle_results` (SESSION, CycleResults, PBZ-068: the last finalized cycle and the session totals; after `score_ledger`; a new host keeps its replica unless the capture is newer and finalizes a last map its ledger holds settled but unfinalized, once; match.md "Cycle results"), `score_ledger` (SESSION, ScoreLedger, PBZ-056: the per-player and per-team round
  and cycle tables with the last applied event and death ids; after `game_ids` and `match_phases`; a new host keeps its replica
  unless the capture is newer and never re-applies an event; PBZ-059: the round's settlement and map wins, never settled twice, a
  round its replica saw end unsettled is settled by the new host; match.md "Scoring ledgers", "Round settlement and ties"), `economy`
  (SESSION, Economy, PBZ-060: wallets and the last paid round's rewards; PBZ-061: audit counters and the arena's loot claims, so
  a claim and its credit recover together; PBZ-062: fighter buckets per team and shared-income cursors, so a new host continues the rotation; PBZ-066: each player's last purchase, so a new host completes one whose build message was lost; after `score_ledger` and `builds`; a new host keeps its replica unless the capture is newer and pays a
  settled round its state has not paid, once; progression.md "Wallets and round rewards", "Atomic accounting", "Shared team income", "Purchases"), `shop` (SESSION, Shop, PBZ-067: the shop phase's ready set; after `match_phases`; a new host keeps it only for the same shop phase and ends the shop once everyone connected is ready after the freeze; progression.md "Shop phase and ready-up"), `respawns` (SESSION, Respawns, PBZ-053: every
  respawn countdown as time left; after `match_arena`; a new host keeps its own estimate and respawns nobody while frozen;
  match.md "Death and respawn"; PBZ-055: every spawn protection as time left, none ends while frozen, a reconnection
  never grants one; match.md "Spawn protection"), `collapses` (SESSION, Collapses, PBZ-098: the arena's breaking-bridge
  trigger times on the arena clock, with the arena and change serials; after `match_arena`; a new host adopts the capture for
  the current arena when it is at least as new as its replica, so every tile gives way and stands again at the same moment,
  never twice; an arena change starts empty; generation.md "Breaking and collapsing bridges"), `objectives` (SESSION, Objectives,
  PBZ-106: each zone's status and holder, the award rotation and every side's held time, with the arena and change serials;
  after `match_arena` and `match_phases`; published before the awards' score events, so a new host never awards a held second
  twice and may lose under a second of held time per zone; an arena change starts empty; objectives.md), `players` (WORLD, WorldSync: position,
  rotation, velocity, crouch, flashlight; sprint, stamina and the third-person flag removed by PBZ-010), `entities` (WORLD,
  WorldSync: every `NetEntity.get_state()` — doors, switches, props incl. holder, voice devices). Chat
  history is not part of snapshots; a returning client keeps its own (hello `chat` count), a new one
  gets the host's recent history as before. Not included: audio, recordings, local preferences.
- Restore runs in dependency order per pass; a dependency outside the pass's scopes (session restored
  separately before world) does not block. Unknown sections are ignored (newer peers), version
  mismatches and validator failures skip the section.
- Envelope: `{format, game, protocol, epoch, seq, match_id, map, reason, created_unix, sections}`,
  `var_to_bytes` without objects. Receivers reject other formats/games/protocols, another epoch, a
  sequence not newer than the last, and malformed sections. `map` is the arena identity
  (`WorldSync.map_identity()`: scene + `#a<serial>`, PBZ-179): world sections of another arena are never applied
  (a late-join or reconnection snapshot falls back to its session scope; a takeover keeps its own world replica).
- Transfer: ≤ 900-byte payload + 21-byte header per chunk (fits one EOS packet), SHA-256 prefix,
  ≤ 256 KB / 300 chunks, one transfer at a time per receiver (newer id replaces, older is stale),
  15 s incomplete timeout → the client asks again; the host resends on no ack / integrity failure up
  to 3 attempts (new transfer id), then `snapshot_failed`. ≤ 16 chunks go out at once, larger ones at
  4 chunks per physics frame; clients defer reliable entity updates while a transfer is incomplete
  (`WorldSync.flush_deferred`). Typical sizes: session 1.0 KB (2 chunks), full 3.6 KB (5 chunks) with
  three players.
- Incremental state stays the existing streams: reliable entity messages, unreliable player/prop
  updates. The host sends a session-only snapshot when the session state changes (`mark_session_dirty`,
  checked by the heartbeat) so every client always holds the latest moderation/reservation state for a
  possible takeover.

### Late joining (Tasks 06, 07, 11, 12)
- Host option `late_join` at lobby creation (lobby attribute LATEJOIN). Admission (`Session.admission`,
  static, unit-tested) for a running match: excluded → refused for good; known reserved player →
  readmitted (reconnect) even when late joining is off; otherwise late join must be on and a
  connected+reserved count below capacity. Other refusals: version/protocol, full (reserved places
  count), closed, migration in progress (retry). Client precheck uses lobby attributes (players,
  reserved, status) for an early short message; the host decides.
- Joiner flow: LATE_JOIN (load the world) → `_rpc_loaded` → host captures a `late_join` snapshot and
  sends it; client restores (session, then world), acks; host marks it loaded and sends
  `_rpc_match_active`; SYNCING → COMPLETE. The joiner's gameplay is frozen until then; existing players
  continue (no global freeze for a late join).
- Spawn: `WorldSync.late_join_spawn` → `MatchWorld.late_join_spawn_index` picks the first spawn point
  not used by a present character (join order), so a late joiner never lands inside another player.

### Disconnects, reservations, reconnection (Tasks 15–21)
- Classification on the host: a client that announces `_rpc_leaving("leave"/"exit")` before closing is
  released at once ("X left." / "X exited the game."); kicks and votes remove first; anything else is
  unexpected → `_reserve`: roster entry `away = true` (wire flag 16), slot counted, character kept and
  frozen at its last position (PBZ-116: hidden and out of play, "Reservation expiry, the away body
  and kick exclusions" below), held objects released, voice device holds end, voice from that user
  stops, system chat "X lost connection. Their place is kept for 3 minutes." The host expires it after
  `reservation_sec()` (`online/reservation_sec`, default 180; dev override `--reservation-sec=N`,
  clamped 5–3600) → "X did not return; their place was released."
- Clients detect host loss by `server_disconnected`, the EOS lobby being lost, or host silence
  (`online/host_silence_timeout_sec`, 12 s); they freeze, show "Reconnecting...", and run the loop: resolve target → connect
  (`Session.reconnect_to`, `online/reconnect_attempt_timeout_sec` per attempt) → backoff 1, 2, 4, 8,
  15 s. Bounded by `online/recovery_timeout_sec` (120 s). Leave on the overlay cancels.
- Identity: the host matches the transport-authenticated user ID (EOS PUID; ENet dev identity) to the
  reservation; hello names/claims are labels only. A newer connection replaces an older one.
- Restoration (`_readmit`): same match and world → the client keeps its world, reports its frozen
  position/yaw in the hello (accepted within `RETURN_TOLERANCE` 3 m, else the host's last position),
  gets a `reconnect` snapshot. Match restarted → loads the new match; returned to lobby → lobby with
  "The match ended while you were away."; host changed → handled by the loop (new epoch).
- After an application restart: `RejoinRecord` (profile `rejoin.cfg`: code, lobby name ≤ 40 chars,
  provider, time; no tokens/IDs) offers "Rejoin <lobby>" on the main menu while
  reservation + 20 s has not passed; the hello carries `rejoin = true`, so the precheck does not
  refuse a running match without late join. Deleted on intentional leave, removal, end of session.
  Limit: on EOS the identity is the same only on the same Windows user and PC (Device ID).
- Security: exclusions (`Session.excluded`, by user ID) are checked before any readmission, travel in
  the session section through every migration, and EOS kicks also block the lobby. Rejoin records are
  never proof of anything; the host's roster is.

### Host selection, transfer and migration (Tasks 22–33)
- Eligible (`HostSelector.candidates`): in roster, connected (not away), not excluded, not the
  departing host, loaded during a match. Ranking: average measured latency to the other candidates
  only when every pair is measured (never in MFT's star topology); otherwise join order, then user ID
  (`explain` gives the reason for F3/log). Decision D1.
- **Owner decision (Batch 04 closure, 2026-12-04):** join order is accepted for the current template.
  Preferred final behaviour: the eligible player with the lowest average latency to the remaining
  players, taking connection reliability (e.g. heartbeat probe loss) into account where meaningful;
  join order stays the fallback when peer-to-peer measurements are missing. Carried to Batch 06
  (implement or validate with several real players); needs client↔client measurements first.
- **Batch 06 Task 13 review (2026-12-04): join order kept.** Findings: (1) MFT's EOS transport is a
  star: clients hold one `EOSGMultiplayerPeer` client connection to the host, so the only round trips
  measured are host↔client (`Session` ping RPCs), i.e. latency to the departing host, which must not
  stand in for latency between the remaining players. (2) EOSG exposes no raw P2P send/receive or
  connection-request API (`EOS.P2P.P2PInterface` has only queue, port, NAT and relay settings); the
  only route to client↔client packets is a second `EOSGMultiplayerPeer` per player in mesh mode
  (`create_mesh`, `add_mesh_peer`) on its own socket. (3) That adds up to n(n−1)/2 extra P2P
  connections (28 for eight players, relayed where NAT requires), shares the EOSG mediator and packet
  queue with the validated gameplay sockets, and cannot be verified on one PC: two instances on one
  Windows user share one PUID (networking.md "Limitations"). Not proportionate or low-risk under the
  Batch 06 feature freeze; migration reliability comes first. `HostSelector.rank` already accepts a
  complete latency matrix and falls back to join order otherwise, so no code changed.
- **Future work (connection-quality selection):** (a) each player opens a measurement mesh peer on a
  dedicated socket (e.g. `<lobby>_q<epoch>`) to every other member, auto-accepting only lobby
  members; (b) small timestamped ping packets every few seconds, keeping a rolling RTT average and
  loss ratio per pair; (c) each player reports its row to the host through the existing session RPC;
  the host stores the matrix in the replicated session envelope, so every peer ranks identically on
  an unexpected loss; (d) pass it to `HostSelector.rank` (unchanged rule: a complete matrix only,
  otherwise join order), optionally penalising loss above a threshold for reliability; (e) validate
  with at least three PCs under distinct Windows users/EOS identities, including relayed pairs, and
  confirm migration time does not grow.
- **Voluntary transfer (Task 24):** host → `offer_transfer(user_id)` (Player Stats & Management "Make
  Host") → the player sees "Become host" Accept/Decline (`online/host_transfer_reply_sec`) → on accept
  the host runs `_hand_over(successor, leaving = false)`: freeze RPC (HOST_TRANSFER everywhere),
  `migration` snapshot to the successor, wait for its ack (`online/handover_timeout_sec`), promote in
  EOS, `_rpc_migrate(epoch, successor, epoch + 1, leaving)`, then step down and reconnect to the new
  host as a regular player. Any failure cancels and unfreezes ("handover cancelled").
- **Graceful departure (Task 25):** Leave Match / Leave Lobby / Exit Game by the host with another
  eligible player → the same handover with `leaving = true`, then `finish_leave(keep_lobby_open)`: the
  host leaves the EOS lobby without destroying it and is released at once on the new host.
  **End Session never migrates**: it ends the session for everyone and destroys the lobby.
- **Unexpected loss (Tasks 26–27):** clients detect as above. EOS: the lobby service promotes a new
  owner; the owner re-promotes the `HostSelector` choice once if that is someone else; the final owner
  takes over at `max(epoch, lobby EPOCH) + 1`, others connect to it. ENet dev: one attempt at the old
  host, then everyone computes the same `HostSelector` successor. Before trying the old host, a
  reconnecting client reads the lobby record (`find_lobby_by_code`): no record (`partial`) means the
  host ended the session ("The host ended the session.", no takeover; B06-S12); a newer epoch announced
  by another player is followed instead of a takeover. The record itself refuses an update from a stale
  host when another player already hosts a newer epoch (`EnetProvider.update_lobby` fails and emits
  `lobby_owner_changed`), so a stalled former host cannot overwrite the successor (B06-S13). Since the M07
  checkpoint the hosting PC also reads the record every second (`LocalENetProvider.OWNER_CHECK_SEC`) and reports a
  newer host once through `lobby_owner_changed`, as EOS's lobby update would, so a host that froze and woke steps
  down at once instead of when its peers time out (about 9 s later; the `stalehost` regression lost that race by
  about 1 s once). The new host rebuilds from its own
  replica + the last session envelope; the lost host gets a normal reservation (nobody waits for it).
- **Takeover (`_take_over`):** restore session section → `Session.become_host` (new server peer at the
  new epoch; other players become `away` + `returning`; reservations kept; admin mutes reapplied;
  `host_changed`) → `registry.authority_changed(true)` (props become host-simulated) → world restore
  from the handover snapshot when there is one → release objects of players not expected → lobby
  update (EPOCH, PLAYERS, RESERVED; the host heartbeat retries every 3 s while it fails, e.g. before
  EOS's "Promoted" reaches the new owner) → RESTORING until every expected player is synchronized or
  released, at most `online/migration_rejoin_sec` → "X is now the host.".
- **Split-brain (Task 28):** epochs in socket names and every snapshot/freeze/migrate message; a host
  that sees another lobby owner or loses the lobby steps down immediately and recovers as a client;
  the old host never serves the new epoch; stale-epoch messages are ignored. PBZ-117: a woken former
  host's own stale state is replaced by the new host's ("One new authority, stale host events" below).
- **Objects (Task 30):** holders are user IDs and survive migration; held objects of departed or
  not-returning players are released; props switch kinematic ↔ simulated through `on_authority`.
- **Held objects in future games (owner, closure):** the template's rule — an away player's held
  object is released (`WorldSync.release_objects_of`, called from `Session` and `SessionRecovery`)
  and drops where it is — is accepted. A game can define its own rules for physical world objects,
  inventory items and equipped items during disconnection and reconnection (e.g. keep an equipped
  item with the reserved player, return a carried object to its stand) by replacing those calls and
  storing the extra state in its entities' `get_state`/`set_state`. MFT has no inventory or equipment.
- **Lobby continuity (Task 31):** same EOS lobby, code, name, visibility and settings; the code display
  stays masked (streamer-safe rules unchanged).
- **Admin (Tasks 32–33):** `is_host` moves with authority; the old host loses kick/mute/end controls
  at once. Exclusions, admin mutes and vote cooldowns migrate; an active vote is cancelled on any host
  change or recovery ("The vote was cancelled because the host changed."); votes are refused while
  recovering; the 50 % threshold and host vote-kick immunity are unchanged (now for the new host).

### Freeze (Task 14)
`Session.is_frozen()` = recovery phase in `RecoveryState.FREEZING`. Frozen: local character input and
movement (`Player._physics_process`), interactions (host refuses), prop simulation
(`NetProp.set_sim_frozen`), local state sends, voice device holds. Not frozen: the engine, networking,
voice, text chat, menus. Bounded by the phase deadlines and the loop timeout. A late join freezes
only the joiner; a host change freezes everyone.

### Voice, devices, preferences (Tasks 34–37)
- EOS voice: the RTC room belongs to the EOS lobby, so voice keeps working while gameplay authority
  moves (members stay in the lobby). A client that lost the lobby rejoins it and restarts the voice
  transport (`Voice.restart_transport`). Route/intensity metadata needs a host link and pauses during
  recovery. Certificate repair (communication.md) and validation are unchanged.
- Intercoms/radios: device holds end when the holder is away or the session is frozen; device state is
  an entity and migrates; admin mutes keep applying through devices after migration.
- Local preferences (settings, per-player volume, local mute, microphone mode) are never in snapshots
  and are untouched by recovery.

### Recovery UI (Task 13)
`RecoveryOverlay` (in LOBBY/ACTIVE while a recovery phase is active): one line from
`RecoveryState.MESSAGES` ("Joining match...", "Synchronizing game state...", "Reconnecting...",
"Transferring host...", "Recovering session...", "Unable to recover session."), elapsed seconds (no
fake percentage) and Leave. The progress screen title follows the same message while loading.
Failures return to the main menu with a short message. Gameplay input is blocked while frozen.

### Measured timings (ENet dev, one PC, 2026-12-04)
Reconnect after a dropped link: < 1 s. Late join (3.6 KB snapshot): < 1 s. Voluntary transfer with three
players: < 1 s. Unexpected host loss (process killed): about 11 s to detect (no heartbeat), one 10 s
attempt at the old host, then takeover and reconnection in < 1 s (about 22 s total). EOS timings are
not measured (one PUID per Windows user): HUMAN TEST REQUIRED.
Human (owner, real EOS, desktop + laptop, 2026-12-04): host process ended in Task Manager → play resumed
after about 10 s (one measurement). The owner accepts about 20 s for the template; the synchronized
freeze during recovery stays.

### Rollback (Task 29)
Graceful handover and voluntary transfer: none (the departing host's snapshot is applied after a
freeze). Unexpected loss: entity changes are current (reliable); players and props are the last
received updates (≈ 50–100 ms), each returning player keeps its own frozen position; the old host's
unsent work is lost. Players see "Recovering session..." and then "X is now the host.".

### Tests
- Unit (`tests/unit/unit_tests.gd`): `test_recovery_state_machine`, `test_state_registry`,
  `test_snapshot_transfer`, `test_host_selector`, `test_admission_rules`,
  `test_reservations_and_session_state`, `test_rejoin_record`.
- ENet e2e (session logic only, **not EOS**): recovery group `host_recover` + `client_recover` +
  `client_cancel_recover` (`--reservation-sec=30`; ported to Painting Ball Z's no-late-join rule in PBZ-009: reservation + reconnect with kept position, team/colour and freeze; second client: interruption → Leave while reconnecting: main menu at once, stays there 4 s, lobby/world/snapshots/roster/epoch/voice/rejoin record released, then joining again is refused as a late join while the host still holds its reservation; first client: intentional leave releases the place at once, then its join is refused "does not allow late joining"; kick exclusion is covered by the admin pair and `test_admission_rules`); migration group
  `host_migrate` + `client_succ_migrate` + `client_follow_migrate` (voluntary transfer, new host
  crash → deterministic successor at epoch 2, ball holder and door kept, reservation expiry, End
  Session without migration; PBZ-012: round, lives and event serial carried by the transfer and
  replicated to the follower, a round begun by the successor kept through its crash, event ids
  skip ahead after each takeover; PBZ-061: a credit and a loot claim by each host carried by the transfer
  and the migration, the follower's own wallet on both sides, the audit holding, repeated claims refused; PBZ-062: shared
  income on, each claim divided exactly among the follower's team, wallets and cursors identical on the next host); pairs `host_leave`/`host_crash` + `client_hostleft` (the other player
  takes over the lobby). All in `tests/run_regression.sh` (groups run with `--reservation-sec=8`).
  v1.1.0 adds to these roles: the late joiner gets a team and a colour, the reconnected player keeps
  its team and colour, and nameplates are checked after late join, reconnection, kick, host transfer
  and migration (one per remote character with its roster name, hidden while reserved, none left
  over after a kick or after leaving the match: `_nameplates_ok`, `_nameplate_count`).
- Real EOS, one identity (`tests/probes/eos_lobby_probe.tscn -- --profile=dev1`): lobby owner = host,
  `Session.become_host(1)` re-hosts on the epoch-1 socket, EPOCH/PLAYERS/RESERVED/STATUS/LATEJOIN
  updated and read back by code lookup, public and private: PASS. Its first run found that EOSG
  refuses `-` in socket names (epoch sockets could not be created on EOS; ENet did not show it) → now
  `"E"` + epoch.
- Task 44 coverage map: late join on/off, full, reserved accounting, concurrent joins, identity,
  exclusion, reconnect eligibility (unit `test_admission_rules`; e2e recovery group and admin pair);
  public active-match admission (recovery group lobby is public; private uses the same admission code,
  unit-tested, and the migration group's private lobby readmits reconnecting players); snapshot
  creation/validation/versioning/restore/incomplete (unit `test_state_registry`,
  `test_snapshot_transfer`); late-join sync, disconnect detection, intentional leave, reservation
  expiry and character cleanup, kicked exclusion (recovery group, migration group); host eligibility and
  deterministic selection (unit `test_host_selector`); voluntary transfer, graceful departure, crash
  migration, obsolete authority (epoch checks: unit snapshot tests; e2e old host steps down and
  reconnects at the new epoch), no duplicate authority (exactly one host per epoch in the groups),
  player/physics/admin restoration (migration group: positions, ball holder, door; unit session
  state), voice lifecycle (transport connected again after reconnect and after migration; released on
  cancel), cancellation (Leave while reconnecting), failure (state machine deadlines, unit),
  session termination (End Session without migration).
- EOS two-identity behaviour (promotion speed, P2P on new epochs, RTC continuity): HUMAN TEST
  REQUIRED (docs/archive/mft-1.1.0/batch04/PLAYTEST.md). ENet and single-identity EOS results do not establish
  production EOS host migration.

### Cancellation, failure and cleanup (Tasks 38, 40)
- Every recovery path has a way out: the overlay's Leave (any phase), the progress screen's Cancel while
  loading, Exit Game (`App.quit_app` leaves first, bounded by `EXIT_LEAVE_LIMIT_MSEC`), and the phase
  deadlines / loop timeout that end in "Unable to recover session." with the main menu.
- `Session.finish_leave` → `SessionRecovery.abort()` (loop id cleared, offers withdrawn, handover and
  expected-player state dropped), recovery phase reset, `StateSync.reset()` (queues, pending transfers,
  receiver), provider lobby left (ENet record deleted when the host closes it), peer closed, world freed,
  voice transport stopped and microphone released, rejoin record cleared when the leave is final.
  Late results of abandoned coroutines are ignored (loop ids, recovery tokens, session generation).
- PBZ-122 (NET-14, SES-11), Painting Ball Z phases: a client leaving mid-combat with a ball in the
  air, a host abandoning, a client cancelling while a generated match loads and a client joining a
  lobby again all end clean on both peers (`MatchCleanup.session_residue()` / `fresh_match_residue()`,
  ENet `abandon_gen`, match.md "Return to the lobby and fresh matches"). Failures and timeouts keep
  their own coverage: a generation failure reported with a reconnection (`fail_gen`, PBZ-089), the
  arena load timeout with a late player out of play (`arena`, PBZ-179), the inherited join failures,
  cancels and version refusal (`session_ui`, `badproto`), host loss (`host_leave`, `host_crash`).
  Real EOS: HUMAN TEST REQUIRED.

### Known limits
- Successor by join order, not latency (no client↔client measurements in the star topology).
- Unexpected host loss detection takes up to ~12 s (heartbeat silence or transport timeout).
- A player whose own connection is down during a host change may miss it; it returns through the
  lobby owner (EOS) or the deterministic rule (ENet) within the recovery timeout, else fails cleanly.
- EOS promotion after a crash: about 10 s in the owner's two-PC test (one measurement).
- Human-tested over real EOS (Batch 04 closure, docs/archive/mft-1.1.0/batch04/PLAYTEST.md "Results"): late join with
  state, late-join refusal, voluntary transfer, graceful and crash migration, rejoin after restart,
  reservation expiry, kick exclusion, End Session, voice after recovery. Not human-tested (Batch 06):
  reconnection after a temporary interruption without restarting (F8/Wi-Fi), reconnection with late
  joining disabled, three or more players.
- Human (Batch 06 final validation, owner, real EOS, desktop + laptop, 2026-12-05, build 0.0.6): voluntary transfer laptop → desktop, play resumed after about 1–2 s; the desktop (host) ended in Task Manager → recovery screen on the laptop, takeover, play resumed after about 10 s; the desktop restarted MFT, the main menu offered the reserved session and it rejoined within 3 minutes as a regular player while the laptop stayed host; ball, doors, lights and two-way voice preserved: PASS. Still not human-tested (deferred after MFT 1.0.0, docs/archive/mft-1.1.0/batch06/PLAYTEST.md): reconnection without restarting (F8/Wi-Fi), late joining disabled, three or more players, joining during a takeover (O-13).

## Batch 06 corrections (docs/archive/mft-1.1.0/batch06/BUG_REGISTER.md)
- Handover (R01/R03/R08): `_hand_over` runs only in LOBBY/ACTIVE; after a cancelled handover the host re-checks every roster peer (`Session.recheck_peers`), because disconnects are not handled while it runs; `Session.leave` during a handover waits for `handover_ended`, then leaves. The promotion path (`_on_lobby_owner_changed`) starts recovery only when `Session._recoverable()`.
- Unexpected loss (R04): a PC that EOS promoted awaits `promote_member` for the deterministic successor; only a failed promotion makes it take over.
- Reservations after a crash (R02): `StateSync.last_session_msec` records when the last session snapshot arrived; `_take_over` passes it as `received_msec` and the restore subtracts that age.
- Snapshots (R05/R07): every resend is a fresh capture under a new sequence number; WorldSync applies held-back entity states whenever no transfer is in progress.
- New host (V02/W06/R09): its own global mute is cleared; props restored while frozen stay frozen with the restored velocity; a kicked expected player ends the restore wait.
- Verified: unit, ENet `recovery`, `migration`, `host_leave`, `host_crash`, `devkeys` PASS; EOS promotion timing and three-player cases are HUMAN (PLAYTEST.md).

## Painting Ball Z game state (M07)

Each Painting Ball Z system registers its own section and host validation in the task that created
it (CLAUDE.md §4.2); the M07 tasks verify every group end to end across a reconnection, a host
transfer and a host migration, and complete what is missing.

### Equipment, pending shots, life and movement (PBZ-112)

| State | Where it lives | Reconnection | Transfer, migration |
| --- | --- | --- | --- |
| Upgrade levels (loadout, movement statistics) | `builds` section (PBZ-029) | replicated | the new host adopts and resends every build |
| Hopper, tank, running reload, refill cut | `marker_ammo` section (PBZ-031 to PBZ-034): times as age and time left | re-sent on the new connection (PBZ-112) | restored on the new host's own clock, then sent to every owner as a host refill, and again to each owner when it is synchronized on its new connection (PBZ-112) |
| Shot cadence, shot ledgers, balls in flight, accuracy chains, fall attribution | transient (combat.md) | kept by the host | void: a ball in the air never resolves (no hit, push, chain or death); chains and attribution start afresh; a fall in progress becomes uncredited |
| Lives, deaths | `game_ids` and `score_ledger` sections | replicated | kept; a death counts once |
| Respawn countdown and protection | `respawns` section (PBZ-053, PBZ-055) | replicated | the new host keeps its own estimate of each countdown and protection; the player respawns exactly once, protected once |
| Dodge charges and recharge | world snapshot players (`capture_player`, PBZ-016) | the owner restores the host's mirror | the new host's mirror starts from the captured pool |
| Jump charges, slides, hop windows, pending impulses | transient owner state (movement.md) | reset by landing | the same |

**Completed (PBZ-112):**
- `Markers._send_to_returning` (host, on every roster change): a player synchronized on a new connection (a reconnection, a restarted game, every follower reaching the new host after a migration) is sent its authoritative ammunition at once, as a host refill; `_ack_peers` remembers the connection of each player's last acknowledgement, so it is sent once per connection. Before, such a player kept its own prediction (a restarted game assumed a full hopper; after a migration the prediction kept the lost host's clock) until its next shot.
- `Markers._restore_ammo` uses the new host's own clock. A takeover restores the section before this peer is the host, while its estimate of the lost host's clock is reset (`Session.host_msec()` NAN): `roundi(NAN)` wrapped every running reload and refill cut to about 2^63, and the owner's next shots and reload were refused locally as stamped before the last refill (found by the group test: the follower fired nothing after the transfer).
- `MarkerAmmo.advance` completes nothing at an unknown time: `NAN < reload_end` is false, so a client's view before its first ping from a new host showed every running reload as finished.

**Tests:** ENet group `liferec` (`bash tests/e2e/run_group.sh <godot> <dir> host_liferec client_succ_liferec,client_follow_liferec --provider=enet --reservation-sec=30 [--net-impair=80,30,0.05]`; regression `liferec`, ENet only also `liferec_impaired`), free for all on the graybox arena, reloads 6 s on every peer: PASS clean and with 80 ± 30 ms lag and 5 % loss (2026-12-08).
- (A) reconnection: the follower (two dodge charges) fires and spends both charges, drops its connection and returns on a new connection (hopper 199/200, gas 99/100 kept on both sides, re-sent on the new connection, same life); it then dodges twice, both paid with 0 corrections; its later shots need no correction.
- (B) transfer during a respawn: the host fires (49/50), drops the follower into the void and hands the host role to the successor during the countdown: the follower respawns once (life 1 → 2, deaths 0 → 1, one protection that expires), the old host keeps 49/50 as a client.
- (C) migration during combat: the follower fires, starts a 6 s reload and spends both charges; the successor drops the original host into the void, fires one ball at the follower and crashes with it in the air: the original host takes over (reload restored with 1.7 s left clean, 0.9 s impaired), completes it (hopper full, tank 99/100: restored, not refilled), respawns itself once (life 1 → 2, one death); the ball never resolves (0 results, the follower's life and deaths unchanged); the follower receives its ammunition on its new connection and its two dodges are paid with 0 corrections.
- Unit `test_marker_ammo` (a takeover restore before this peer is the host keeps the reload and refill cut on its own clock: fails without the fix), `test_marker_reload` (an unknown host time completes nothing).
- Not covered: a restarted game rejoining during combat (the same host path as the follower after the migration; HUMAN TEST REQUIRED), real EOS (HUMAN TEST REQUIRED).

**Decisions:** PBZ-112:
- **Re-send on every new connection rather than only at the takeover:** the takeover's sends reach only the peers already connected, and a reconnection or a restarted game never passes through a takeover; one rule on the host covers all three.
- **A ball in flight at a host change stays void** (combat.md, PBZ-178): the new host never saw its flight and replaying it would need trusting the old host's last frame; the test proves it never resolves.

### Wallets, purchases, teams and ledgers (PBZ-113)

| State | Where it lives | Reconnection | Transfer, migration |
| --- | --- | --- | --- |
| Wallets, round rewards, paid round, credited and spent totals, loot claims, shared-income buckets and cursors, each player's last purchase | `economy` (PBZ-060 to PBZ-066) | replicated | the new host keeps its replica unless the capture is newer; once it is the host it completes a charged purchase its builds lack and pays a settled round it has not paid, once |
| Upgrade levels | `builds` (PBZ-029) | every build re-sent on the new connection | the new host keeps its replica (PBZ-113) and resends every build |
| Teams and team colours | `groups` (inherited) | replicated | kept |
| Round and cycle score rows, team rows, map wins | `score_ledger` (PBZ-056) | replicated | the new host keeps its replica unless the capture is newer; once it is the host it follows the current round and settles a round that ended without its settlement arriving, once |
| Cycle results | `cycle_results` (PBZ-068) | replicated | once it is the host, the new host finalizes a settled last map whose finalization never arrived, once |
| Shop ready set | `shop` (PBZ-067) | replicated; a reconnecting player stays ready | kept while the same shop continues; a reserved player never holds the shop |

**Completed (PBZ-113):**
- **Host steps of a takeover run once the peer is the host.** `session_recovery._take_over` restores the session sections before `Session.become_host` (the expected players come from the restored roster), so every host-gated repair inside a takeover restore was a silent no-op: Economy's purchase completion (counted and logged as completed while `Builds.set_levels` refused), its late payment, ScoreLedger's round synchronization and late settlement, and CycleResults' late finalization. `GameSystem._complete_takeover()` (called from `_restore_state(as_host)`) now runs `_after_takeover()` at once when the peer already hosts, otherwise from the authority hook that `_take_over` calls right after `become_host`, in section dependency order (the ledger settles before the economy pays and the cycle is finalized), exactly once. `Economy._complete_purchases` counts only completions `Builds` accepted.
- **The new host keeps its builds replica.** Build changes are sent at once (reliable, ordered), while a snapshot is captured first and its chunks may be paced over later frames on the same channel, so a completed snapshot is never newer than the replica and can be older. Adopting it dropped any purchase made while it was in transit; Economy completes only each player's last purchase, so two quick purchases before a host crash left the first charged and missing. `Builds._restore_section` now keeps the replica (logging how many builds the older snapshot differed in) and resends every build.
- Found by the group test: a host crash right after a purchase left the follower charged for Move Speed without the level.

**Tests:** ENet group `shoprec` (`bash tests/e2e/run_group.sh <godot> <dir> host_shoprec client_succ_shoprec,client_follow_shoprec --provider=enet --reservation-sec=30 [--net-impair=80,30,0.05]`; regression `shoprec`, ENet only also `shoprec_impaired`): team play with shared income on the graybox arena (one 15 s round, a 90 s shop). PASS clean and with 80 ± 30 ms lag and 5 % loss (2026-12-08). Each phase compares one signature of every player's wallet, team, round and cycle points, cycle deaths, marker tier, Move Speed and Jump Height levels and ready flag, plus both teams' points and map wins.
- Setup: the follower on the host's team, the successor opposite; in round 1 the host scores 6, the successor 5 and the follower 3, then the follower switches team and scores 2: its earlier points stay with its old team (9 against 7). In the shop the follower is credited 5000.
- (A) reconnection in the shop: the follower readies and drops its connection; after its return the signature is identical on the host and the follower, and it is still ready.
- (B) host transfer in the shop: the follower buys a marker tier from the original host, which hands the host role to the successor; the successor's signature equals the original host's; the follower buys the next tier from the successor, charged once.
- (C) host crash after two purchases: the follower requests Jump Height and Move Speed in one frame; the successor accepts both and is killed one frame later, its last snapshot older than both. The original host takes over: the signature is the one before both purchases or after both, never money without the upgrade or the reverse (both runs: after both; the new host kept its replica over the older snapshot, which differed in one build). With the previous Builds restore this phase fails: the follower charged for both, Jump Height missing (the new host completed only the last purchase). The audit (credited − spent = wallets) holds. The follower then buys the next Move Speed level from the new host, charged once; the host's ready ends the shop (the reserved successor never holds it); round 2 scores on top of the kept cycle rows.
- Unit `test_economy_rewards` and `test_purchases`: a takeover restored before the peer is the host pays the round and completes the purchase only from the authority hook, once (both fail without the fix); `test_builds`: the new host keeps a purchase received after the snapshot's capture.
- Not covered here: a host crash at a round's settlement and a transfer at the cycle results are PBZ-115's `phaserec`; a snapshot holding a settlement without its payment, and the last map's finalization after a crash, are unit-tested (the same `_after_takeover` path) and covered by PBZ-120's `settlerec` ("Settlement, loot and deaths across host crashes"); real EOS (HUMAN TEST REQUIRED).

**Decisions:** PBZ-113:
- **One deferral in `GameSystem` instead of reordering `_take_over`:** the session sections must be restored before hosting starts (the expected players come from the restored roster), and the authority hook already runs in dependency order right after it.
- **Builds keep the replica rather than a per-player version:** the ordering argument above makes the replica always at least as new, without changing the build messages; the successor is always a synchronized client. Economy's single last-purchase record stays as the safety net for a build message lost with the old host.

### Generated arena state (PBZ-114)

| State | Where it lives | Reconnection | Transfer, migration |
| --- | --- | --- | --- |
| Arena record: resolved descriptor, seed, signature, loaded players, load progress | `match_arena` (PBZ-088, PBZ-089, PBZ-179) | replicated; the world is rebuilt from the record or the host's layout | the new host continues the same arena; a migration during the load resumes it (the new host resolves an unresolved request itself, with the same descriptor) |
| The arena's world | each peer's own nodes | kept or rebuilt from the record | kept: never regenerated into another arena |
| Moving platforms, scheduled bridges, relocating hills | derived from the record and the arena clock (`match_phases`) | follow the clock | follow the clock, which holds during the recovery freeze and continues under the new host; a hill's first step after a takeover gathers its held times at the location the clock gives |
| Breaking bridge triggers | `collapses` (PBZ-098): arena-clock times | replicated | the new host keeps the newer of its replica and the snapshot |
| Lava, pads, portals, spawns | static content of the signed definition | — | the new host validates movement and portal traversal against its own world |
| Loot claims | `economy` (PBZ-061, PBZ-109) | replicated | kept with the wallets (PBZ-113) |
| Objective zones: status, holder, award turns, held times | `objectives` (PBZ-105 to PBZ-108) | replicated | the new host keeps the newer of its replica and the snapshot for the current arena |

**Completed (PBZ-114):** verification only; every generated system already registers its section or derives its state from the record and the arena clock, and the group test found nothing to complete.

**Tests:** ENet group `genrec` (`E2E_TIMEOUT=420 bash tests/e2e/run_group.sh <godot> <dir> host_genrec client_succ_genrec,client_follow_genrec --provider=enet --reservation-sec=30 [--net-impair=80,30,0.05]`; regression `genrec`, ENet only also `genrec_impaired`): free for all, every feature forced on every peer, a hill, triggered tiles down 120 s, seed 4128 (the first developer seed whose three-player arena at gravity ×1 holds every feature, three walkable loot items and a step bridge of three tiles or more). PASS clean and with 80 ± 30 ms lag and 5 % loss (2026-12-08), about 4 minutes. Each phase compares one signature of the arena (serial, seed, signature), the bridge triggers with their arena times, the loot arena and its claims, every zone's status, holder, turns and held times, and every player's money, round points and occupancy points.
- (A) the original host holds the hill alone (2 occupancy points), collects an item and triggers a bridge tile: both clients hold its signature, their platforms where the arena clock puts them.
- (B) host transfer: the successor keeps its world (no regeneration) and the same signature; the other two peers keep the arena (both kept their worlds) with platforms on the clock. On the new host the follower walks through a portal: one traversal, 0 corrections, 0 recoveries. The successor then holds the hill, collects an item and triggers another tile: everyone agrees.
- (C) host crash: after the session envelope has carried (B), the successor collects a last item and is killed one frame later. The original host takes over with its world kept and the state after that claim (both runs: its replica held it), the audit intact and platforms on the clock; the follower agrees; it walks through a portal on the new host (one traversal, 0 corrections, 0 recoveries); the hill scores on top of the kept points.
- (D) host crash during an arena load: when round 1 ends the original host is killed one frame after arena 2 begins, while both peers are still generating it. The follower takes over and resumes arena 2 with the same serial and seed (4129, the next of the sequence), plays it, with the previous world freed, no stale collision, and fresh bridges, hill and loot.
- Not covered: a host change while a hill relocates (by construction, above; `relocate_gen` covers a reconnection); a host change during a later arena's combat (the same paths as (B) and (C)); real EOS and slower PCs (HUMAN TEST REQUIRED).

**Decisions:** PBZ-114: the crash during the load is placed one frame after the arena record changes, so the new host takes over before any peer has finished generating: the hardest point for resuming the same descriptor.

### Phase timers, shop ready state and results (PBZ-115)

| State | Where it lives | Reconnection | Transfer, migration |
| --- | --- | --- | --- |
| Phase, serial, deadline or stopwatch, maps per cycle | `match_phases` (PBZ-051, PBZ-097) | replicated; each client tracks the deadline in its own clock | the new host continues the phase from its own estimate of the time left (a newer capture wins, never an older one), paused until the freeze ends, then on its own clock: never restarted, never skipped |
| Round and cycle indices | `game_ids` | replicated | kept |
| Shop ready set, for the shop's phase serial | `shop` (PBZ-067) | replicated | kept for the same shop, dropped for another phase; the host checks every frame, so the shop ends once every connected player is ready (a reserved player never holds it) |
| Round settlement | `score_ledger` (PBZ-059) | replicated | never settled twice; a round the replica saw end without its settlement is settled late, once the peer hosts (PBZ-113) |
| Round rewards | `economy` (PBZ-060) | replicated | never paid twice (`paid_round`); a settled round without its payment is paid late, once (PBZ-113) |
| Cycle results | `cycle_results` (PBZ-068) | replicated | never finalized twice; finalized late, once, when the ledger holds the last map settled (PBZ-113) |
| Continuation or endless | the host's choice at CYCLE_RESULTS (PBZ-069, PBZ-070) | — | the new host chooses; the phase has no deadline |

**Completed (PBZ-115):** verification only; every section above was registered with host validation by the task that created it, and PBZ-113's takeover deferral already runs late settlement, payment and finalization once the peer hosts. The group test found no product gap.

**Crash detection:** a host crash is noticed only when the transport gives up on the host; locally, ENet's peer timeout noticed the killed host about 9.4 to 9.5 s after the kill in most runs, but once after 5.3 s on one survivor while the other took 9.4 s (PBZ-118 rerun: the timeout depends on retransmission timing; EOS has its own timeout). Until then every client's estimate of the phase keeps running: that time really passes. So a phase shorter than the delay ends on the clients' estimates, and the new host continues with the next phase (an early run with 6 s results went straight from results to the shop, correctly). Each client's view of the phase during which the crash happened differs from the new host's by the gap between the moments they noticed it: in one run the successor noticed it 131 ms before the new host, and its results ran 144 ms shorter; other runs +405 ms and +407 ms; in the PBZ-118 rerun 4173 ms earlier, its results 4195 ms shorter. The new host's timer stays exact. PBZ-118 (test correction): a peer that follows a new host after a crash now checks that phase against its length minus the detection gap, from the run the new host recorded for it (`mark_pr_crashrun_<serial>`); before, the check assumed both survivors noticed the crash within the tolerance and failed spuriously.

**Tests:** ENet group `phaserec` (`E2E_TIMEOUT=400 bash tests/e2e/run_group.sh <godot> <dir> host_phaserec client_succ_phaserec,client_follow_phaserec --provider=enet --reservation-sec=30 [--net-impair=80,30,0.05]`; regression `phaserec`, ENet only also `phaserec_impaired`): three players, free for all, the graybox arena, two maps with overview 6 s, countdown 3 s, round 14 s, results 22 s (longer than the crash detection) and shop 40 s. PASS clean (three runs) and with 80 ± 30 ms lag and 5 % loss (2026-12-08), about 4 minutes. Every peer records each phase it enters and how long that phase's timer ran there while neither frozen nor paused, and logs when it freezes and unfreezes.
- (A) transfer during round 1's overview with 4 s left: the successor continues the same overview, never restarted.
- (B) the successor gives the three players 3, 2 and 1 points and hands the host role to the follower with 7 s of combat left.
- (C) the follower's timer ends the round; it settles and pays the round and is killed one frame later. The original host takes over during the results and the successor follows it. The results continue. Round 1 was settled once and paid once: every wallet equals its round reward and the wallets and settlement signature the follower sent before it was killed.
- (D) in the shop the successor readies; the original host hands it the host role: the same shop (same serial, its time not extended) with the successor still ready; the original host's ready ends it at once (the reserved follower never holds it).
- (E) round 2 on the successor is settled and paid once more (each wallet holds both rewards) and the cycle finalized once. At the cycle results the successor hands the host role back: the same finalized results, never finalized again by the new host (`stats.finalized` and `stats.late` 0); it continues: the continuation shop, once.
- Every peer saw overview, countdown, combat, results, shop, overview, countdown, combat, results, cycle results, shop, each once and in order; every timed phase ran within 0.75 s of its length (measured: within 20 ms through the transfers; the crash phase as above).
- Not covered: a host crash at the last map's finalization (PBZ-120's `settlerec`); real EOS (HUMAN TEST REQUIRED).

**Decisions:** PBZ-115: the timer record counts only time a peer was neither frozen nor paused, so the invariant reads "every phase ran its length while the session was live"; the results last 22 s so the crash at the settlement is noticed during them; the roles are fixed by who took over in (C), because a peer accepting an offer can already be host when its script reaches the next branch.

### Reservation expiry, the away body and kick exclusions (PBZ-116)

The session layer is inherited ("Disconnects, reservations, reconnection" above, administration.md "Host kick and session exclusion"): an unexpected disconnect reserves the place for `online/reservation_sec` (180 s); the reservation then expires and the place is released; a kick or a successful vote kick removes the player at once and excludes its stable id for the rest of the session. PBZ-116 completes what that means for the game:

| Situation | Character | Game state | Return |
| --- | --- | --- | --- |
| Reserved (away) | stays where it froze (its return continues from there) but out of play on every peer: hidden, no obstacle, no target, no bridge trigger, no zone occupant, no loot collector; its respawn countdown and protection run on | kept: money, build, ammunition, score rows, team, aura; a participant of the round's rewards and of its team's shared income; never holds the shop or an arena load | readmitted with everything kept; back in play at once |
| Reservation expired | removed | released: wallet (counted in `Economy.removed`, so the audit holds), build, score row (its team keeps the points), ammunition and shot clock, poses, chains, countdown and protection, aura; no longer a reward or shared-income recipient; its balls in the air end without a result | refused while the match runs (no late join); allowed into the lobby again, as a new player of the next match |
| Kicked or voted out | removed | as an expired reservation | refused for the rest of the session (`Session.excluded`, kept through host changes); EOS also blocks the lobby |

**Completed (PBZ-116):**
- **The away body is out of play.** The frozen body of a reserved player remained a full target: other players' balls hit it, built chains on it, scored and could eliminate it, while its knockback was refused, so it could be farmed for points without moving. `PlayerCharacter.set_away` (applied by `Respawns` with the other out-of-play states at every roster change, never to the local player's own character) hides it and removes it as an obstacle; Projectiles keeps no pose of an away player (balls pass through) and `Combat.target_present` treats it as absent; Collapses ignores its feet. Objectives and LootPickups already excluded away players.
- **A departed shooter's balls end without a result.** When a player leaves the roster (left, expired, kicked) its balls in the air kept flying on the host: they could still push players, and their result records named the shooter by a join order no longer in the roster (order 0 is another player). `Projectiles._forget` ends them silently (`stats.departed_flights`) and drops the player's ledger, poses and fire delays; `Combat._on_impact` ignores a shooter no longer in the roster; `Markers._forget` drops its ammunition and shot clock. Clients' drawn balls end on their own (geometry or lifetime).

**Tests:**
- Unit `test_away_body`: in play before; away: hidden, no obstacle (layer 0), no target (`Combat.target_present` false, no pose), no bridge trigger; the local player's own character never away; back while still respawning stays no obstacle, back in play after the countdown; a departed shooter's balls end without a result (`departed_flights` +1, nothing resolved) and its ammunition and shot clock go. Unit suite 175/0.
- ENet pair `reserve` (`E2E_TIMEOUT=400 bash tests/e2e/run_pair.sh <godot> <dir> host_reserve:client_reserve --provider=enet --reservation-sec=20`; regression `reserve`, ENet only: the client goes silent by stalling its main thread until the host writes a mark). PASS twice (2026-12-08).
  - (A) away body: reserved with 17.7 s left, its body hidden, no obstacle, no target; two of the host's balls flew through it (no result, no push, no enemy hit); the host stood inside it (0.00 m from where it froze); money 700, build and 5 points kept. Back: visible, an obstacle, its state kept, hit again.
  - (B) expiry: the client silent past its 20 s reservation: place and character released; wallet (700 into `Economy.removed`, the audit intact), build, score row, ammunition and poses gone; not excluded. Its later reconnection was refused ("This match is in progress and does not allow late joining.") and it was never readmitted.
  - (C) kick: back in the lobby the expired player joined again (no exclusion) and the next match started; the client fired a ball straight up and the host kicked it while the ball was in the air: the flight ended without a result (`departed_flights` +1), no push by it, place, wallet, build and ammunition gone, excluded. Its join by the same code was refused during the match (the client's own late-join precheck) and again while the host waited in its lobby, by the host's exclusion ("You were removed from this session and cannot rejoin it.").
- Rerun after the change, unchanged: ENet `respawn` pair, `recovery` and `liferec` groups PASS; `adverse` pair: see STATUS.md "Focused tests".
- Not covered: real EOS (an EOS kick also blocks the lobby; HUMAN TEST REQUIRED), a vote kick with a ball in the air (the same `remove_player` path), an expiry during a host change (the reservation travels as seconds left, inherited).

**Decisions:** PBZ-116:
- **Hidden rather than shown frozen:** an intangible figure that balls pass through would read as a bug, and a frozen body on a moving platform would float; nameplates already hid away players. The character stays in the world, where it froze, so the inherited return within `RETURN_TOLERANCE` is unchanged.
- **One presentation point:** `Respawns._present` already owned the out-of-play states (respawning, protection) on every peer, so the away state joins them instead of a new system; `PlayerCharacter.is_obstacle()` combines respawning and away.
- **Drop, not resolve, a departed shooter's balls:** a result needs the shooter's roster entry (scoring and its wire order), and pushes by a player who has left would be effects without a player; the visual balls end on their own.

### One new authority, stale host events (PBZ-117)

**One new authority (inherited, verified):** every host change raises `Session.epoch`; the transport's socket (EOS) or port (ENet) carries it, so clients of the new host never exchange packets with the old one; every authority RPC is accepted only from the server of the client's current connection; the lobby record refuses an update from a host whose epoch was superseded, and a host that sees another owner steps down at once and recovers as a client ("Split-brain" above). A takeover restores the sections once and runs each system's completing host steps once (`GameSystem._complete_takeover`, PBZ-113).

**Stale host events:** a host that stalls past the takeover (a frozen PC) still believes it hosts when it wakes, until its next lobby check. In those frames it runs host steps: a round whose deadline passed during the stall ends, is settled and paid on that PC alone. Nothing of it reaches the other players (their connections now belong to the new epoch), and it processes no client request (those connections are gone). But its own serials are then ahead of the new host's, which continues from its own replica (+1).

**Completed (PBZ-117):** client replications were ordered by each system's serial (`MatchPhases`, `MatchArena`, `ScoreLedger`, `Economy`, `CycleResults`, `Respawns`, `Auras`, `Objectives`, `Collapses`: "a late message" when lower), so such a former host, once following the new host, ignored the new host's state until its serials caught up: it showed the stale results of a round still being played (proven by the test with the fix disabled: the former host in "results #5" while the new host played combat #4). The same applied to a client that had received one more publication from a crashed host than its successor. `GameSystem._replicate_state` now adopts the first replication received on each new host connection whatever its serial (`adopting`; every replication is the host's whole current state), and orders later ones by serial again; `MatchArena` treats an adopted different arena as a new one (its world is reloaded).

**Tests:**
- Unit `test_new_authority_adoption`: on the same connection a lower serial is ignored (ScoreLedger, Economy, Respawns, MatchPhases); the first replication of a new host connection is adopted with lower serials; ordered again after it.
- ENet pair `stalehost` (`E2E_TIMEOUT=300 bash tests/e2e/run_pair.sh <godot> <dir> host_stalehost:client_stalehost --provider=enet`; regression `stalehost`, ENet only): the test arena, a 40 s round; the host gives 3 and 2 points and stalls its main thread for 24 s with 22 s of combat left. The client takes over in combat (12.1 s left) and continues the round. Woken, the former host runs one host step (as it would before its lobby check): its round ends, is settled and paid (phase serial 5). It steps down once and follows the new host: combat #4, the round neither settled nor paid, both wallets 0; then the new host's settlement and payment (200 and 120), once, identical on both; the new host saw combat then results once each, its round timer ran 39 992 ms of 40 000, one takeover, no late settlement, audit intact; the former host never hosted again. PASS (2026-12-08); with the adoption disabled it fails as described above.
- Not covered: real EOS (the lobby service's owner change; HUMAN TEST REQUIRED); a former host that began a new arena while stale (the same adoption, MatchArena reloads the world; not run).

**Decisions:** PBZ-117: adopt per host connection rather than per epoch: the epoch changes on a client before its old connection is replaced, so a last message from the old host could arrive with the new epoch; a new connection only ever carries the new host's messages, and its first replication is that host's current state by construction (sent to every new peer).

### Settlement, loot and deaths across host crashes (PBZ-120)

**What a crash in an event's frame leaves:** the host sends some messages at once and replicates state later. ENet sends an RPC as soon as it is put (2026-12-09: a host killed in a frame of its own still delivered that frame's immediate messages), while most systems' state goes out at the end of the frame (`GameSystem.publish`), the ledger and the economy's fighter buckets at most every 250 ms. A host killed in the frame of an event therefore leaves its immediate effects (the victim's teleport to its spawn, the elimination announcement, `CycleResults`' finalization) without the replicated state. The replicated state is the authority:
- An elimination announced but never replicated did not happen: the new host counts no death and no credit, and the victim plays on in the same life. Its client was moved to its spawn by the teleport, with the lost host's teleport sequence; the new host's snapshot on its return gives it the new host's sequence (0 in the test) and position, so its movement is accepted again (checked). The announcement stays on the clients' kill feed: a cosmetic leftover of the crash, nothing counted twice.
- A loot claim lost with the host is unclaimed on the new host: claimable once more, divided from the recovered shared-income cursor; a claim that was replicated is refused there.
- **Settlement order (fixed):** `CycleResults` sends its finalization at once, while the ledger sent the settlement it derives from in a later frame. A host killed in the settlement's frame left the survivors with the cycle finalized and the round open; the new host then settled from its replica, which lacked the last 250 ms of events. Found by the group test with 100 points scored in the round's last frame: the killed host's finalization named the blue team the cycle's winner, the new host settled the map for the red team and paid it the winner's reward, and refused to finalize the cycle again (it already was). Now `ScoreLedger.host_settle_round` sends the settlement, with every event recorded until then, before `round_settled` (the payment and the finalization follow it on the same reliable channel), so a peer holding a result holds its settlement. With the fix the survivors held the settled ledger and the finalization without the payment, and the new host paid late, once: the killed host's exact wallets and results.

**Tests:** ENet group `settlerec` (`E2E_TIMEOUT=300 bash tests/e2e/run_group.sh <godot> <dir> host_settlerec client_a_settlerec,client_b_settlerec,client_c_settlerec --provider=enet --reservation-sec=180 [--net-impair=80,30,0.05]`; regression `settlerec`, ENet only also `settlerec_impaired`): four players, teams {host, a} and {b, c}, shared income on, the graybox arena, one map (its round is the cycle's last). PASS clean (two runs) and with 80 ± 30 ms lag and 5 % loss (2026-12-09; earlier versions of the scenario without phase (D)'s last-frame points passed twice each), about 2.5 minutes; without the settlement fix the last phase fails as described.
- (A) CMB-19: the host and a each hit b four times with balls resolved like real ones (`Combat._on_shot_resolved`); in one frame the host's fifth eliminates b and a's fifth finds b gone: one death, one kill credited to the host, a's four hits; a claims loot item 1 for its team. Every client holds the same state.
- (B) In one frame a eliminates c, c claims item 2 for its team, and the host is killed before the frame ends.
- (C) The first successor (join order) takes over: every survivor holds exactly the state before (B): c alive in the same life, no death or kill, item 2 unclaimed, wallets and cursors unchanged. The new host accepts every survivor's movement states, refuses item 1 again, makes item 2's claim once (the expected split from the recovered cursor), eliminates c's life once (a sixth ball finds c gone, no duplicate death) and everyone agrees.
- (D) In the round's last frame (`SceneTree.process_frame` runs before the phase timer; the deadline is brought to that frame) c's team scores 100 points, enough to win the map; the timer ends the round, and the successor is killed in its `round_settled` handler, after settling, paying and finalizing. The last two players take over: the map's settlement, every wallet and the cycle's finalization equal what the killed host computed, settled once, paid once (late), finalized once (a repeat refused); both reach the cycle results with the same state.
- Not covered: real EOS (HUMAN TEST REQUIRED; EOSG's sending of immediate messages may differ from ENet's); a crash while a purchase is answered is PBZ-113's `shoprec`.

**Decisions:** PBZ-120:
- **Send the settlement at once rather than delay CycleResults:** every derived result (payment, finalization) then follows its source on the one ordered channel, whichever system computes it; throttling the ledger's routine publications (every 250 ms) stays.
- **Phantom eliminations accepted as a recorded leftover:** sending the teleport and the announcement only after the replicated state would touch the hot elimination path for a crash in one frame; nothing is counted twice and the victim's movement recovers, so it is recorded rather than restructured.
