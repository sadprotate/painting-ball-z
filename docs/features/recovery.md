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
   it (`"S" + code` for epoch 0, `"S" + code + "-" + epoch` after), so clients of a new host can never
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

### Expected behaviour and limits (to be confirmed by tests)
- Host selection: eligible = connected, synchronized, not excluded; average client↔client latency is
  unavailable in the star topology, so the documented deterministic fallback (lowest join order,
  then user ID) is used. This is a deliberate deviation from the "best measured latency" wording
  (CLAUDE.md §5), recorded in Batch 04 STATUS.md Decisions.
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
