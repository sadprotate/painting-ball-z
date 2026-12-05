# Batch 06 — technical bug register

Every confirmed defect found in Batch 06, including those corrected at once. Updated as work proceeds (not reconstructed at the end). Speculative concerns go to "Unconfirmed observations", never into the confirmed list.

- **Severity:** Critical (serious security failure, unrecoverable session corruption, significant data loss, application instability) · High (important accepted functionality unreliable) · Medium (functional defect that materially affects normal use) · Low (minor, limited impact) · Cosmetic.
- **Status:** Open · Investigating · Resolved · Deferred · Accepted limitation.
- **Evidence kinds:** code trace (path read end to end), automated reproduction (test name), real EOS run, human report.
- **Discovery:** Task 07 source audit, split by system into six read-only reviews (sessions, recovery/state/admin, EOS, voice, world/gameplay, settings/input/UI) whose every finding was re-read in the code before it was accepted here (Tasks 08–23). "Code trace" means both the review and the re-check followed the path end to end; nothing below was reproduced with real players.
- **Verification legend:** `unit` = tests/unit/unit_tests.tscn (43 tests), `compile` = tests/probes/compile_probe.tscn, ENet scenario names = tests/run_regression.sh entries (local ENet, not EOS), `eos:` = real EOS single-identity probes. HUMAN = needs the owner's multi-PC test (PLAYTEST.md).

## Final status (owner approval and MFT 1.0.0, 2026-12-05)
Recorded results, unchanged: **70 confirmed defects, 70 resolved, 0 unresolved**. By severity: 0 Critical, 0 High, 19 Medium, 45 Low (one latent), 6 Cosmetic. Each defect has a focused test.

The investigation and verification behind them, all recorded in STATUS.md:
- the six-system audit;
- the ENet regression (30/30 at Task 62);
- stress cycles, a 30-minute endurance run and eight simulated players (Tasks 25–27);
- in-process network stalls (Task 28);
- the security and integrity review (Tasks 29–33 and 64);
- controlled refactoring (Tasks 39–46);
- the isolated template-reuse copy (Tasks 52–56).

Observations O-01–O-15 all have a disposition (below).

The owner's final two-PC human playtest found **no additional confirmed defect** (PLAYTEST.md "Results"; one owner observation was a settings misunderstanding, not a defect). This register does not claim the application is free of defects. Untested group scenarios are listed in PLAYTEST.md "Deferred after MFT 1.0.0".

## Summary
| ID | System | Severity | Title | Status |
| --- | --- | --- | --- | --- |
| B06-S01 | Sessions | Medium | Return to Lobby strands a late-joining or reconnecting client in recovery | Resolved |
| B06-S02 | Sessions | Medium | Restart during a late join stalls every player and drops the joiner | Resolved |
| B06-S03 | Sessions | Medium | Admission decided before the lobby-membership wait goes stale (joiner stranded when the match starts) | Resolved |
| B06-S04 | Sessions | Medium | A kicked identity gets back in through a handshake that was already pending | Resolved |
| B06-S05 | Sessions | Low | Client packet-loss measurement survives a reconnect or host change | Resolved |
| B06-S06 | Chat | Low | Unicode line separators forge fake chat lines | Resolved |
| B06-S08 | Sessions | Low | The host admits players while leaving or ending the session | Resolved |
| B06-S09 | Diagnostics | Cosmetic | Client reservation countdown (F3, player panel) frozen | Resolved |
| B06-S10 | Sessions | Low | A client's version text is written unfiltered into the host log and the refusal message (line forging, unbounded length) | Resolved |
| B06-S11 | Sessions | Cosmetic | Engine errors "Unable to send packet on channel 0" when the host announces a disconnect (ENet) | Resolved |
| B06-S12 | Sessions | Medium | A client reconnecting while the host ends the session takes it over and keeps it running alone (local ENet path) | Resolved |
| B06-S13 | Sessions | Low | A host that stalls past the silence timeout keeps hosting its old epoch after another player took over, and overwrites the lobby record (local ENet: no ownership arbiter) | Resolved |
| B06-S14 | Sessions | Low | The local ENet provider accepts a lobby capacity above `product/max_players` (EOS clamps it) | Resolved |
| B06-R01 | Recovery | Medium | A player who drops during a cancelled handover stays "connected" forever | Resolved |
| B06-R02 | Recovery | Medium | Reservations extended by the session snapshot's age after a host crash | Resolved |
| B06-R03 | Recovery | Medium | A host transfer can run while the match is starting or loading | Resolved |
| B06-R04 | Recovery | Medium | Brief double host when the lobby service promotes a PC that hands ownership on | Resolved |
| B06-R05 | State sync | Low | A resent snapshot keeps its old sequence number and is refused as stale | Resolved |
| B06-R06 | Administration | Low | The old host keeps a running vote after a handover; its target gets no cooldown | Resolved |
| B06-R07 | State sync | Low (latent) | Entity updates held back during a transfer are applied only after late-join/reconnect snapshots | Resolved |
| B06-R08 | Recovery | Low | Leave pressed by the host during a voluntary transfer is ignored | Resolved |
| B06-R09 | Recovery | Low | Kicking an expected player does not end the new host's restore wait | Resolved |
| B06-E01 | EOS | Medium | A retried token refresh leaves the provider "Signing in" for good | Resolved |
| B06-E02 | EOS | Low | An abandoned lobby search's late answer completes the next search | Resolved |
| B06-E03 | EOS | Low | A late join answer leaves the lobby a retry has just joined | Resolved |
| B06-E04 | EOS | Low | A success that arrives after the last sign-in timeout is discarded | Resolved |
| B06-E05 | EOS | Low | Retry never applies edited credentials, the message says it does | Resolved (message, docs) |
| B06-E06 | EOS voice | Low | A certificate failure stays flagged after the voice room connected | Resolved |
| B06-E07 | EOS | Cosmetic | Overlapping kick/hard-mute results logged against the wrong request | Resolved |
| B06-E08 | EOS | Cosmetic | Closing the game during sign-in logs "Sign-in failed … cancelled" as an error | Resolved |
| B06-E09 | EOS | Medium | Engine crash at exit after a timed-out EOS call (late-answer listener outlives the provider) | Resolved |
| B06-V01 | Voice | Low | The recording station works while the host has muted the player | Resolved |
| B06-V02 | Voice/admin | Medium | A globally muted player who becomes host stays muted for the session | Resolved |
| B06-V03 | Voice | Low | Speaking metadata (route, intensity) never expires for playback | Resolved |
| B06-V04 | Voice | Low | Pre-roll sends audio that was blocked or already sent | Resolved |
| B06-V05 | Voice | Low | A 300 ms frame hitch ends a held push-to-talk | Resolved |
| B06-V06 | Voice | Low | The voice self-test can send the real microphone | Resolved |
| B06-V07 | Voice (ENet) | Low | The development transport relays an unchecked sample rate | Resolved |
| B06-V08 | Voice/world | Low | After 256 admissions two players can share a routing byte | Resolved |
| B06-V09 | EOS voice | Low | The EOS audio thread read the voice room and local user strings without the lock the main thread writes them under (from O-03) | Resolved |
| B06-V10 | Voice/world | Low | A player muted by the host while holding an intercom or radio keeps it busy for everyone (from O-06) | Resolved |
| B06-W01 | Player sync | Medium | Characters of disconnected players walk in place with footsteps | Resolved |
| B06-W02 | Player sync | Medium | Speed validation trusts the client's clock | Resolved |
| B06-W03 | Player sync | Medium | Client-claimed velocity is used without a bound (ball launch, footstep spam) | Resolved |
| B06-W04 | Player sync | Low | Roster order ≥ 256 breaks state routing | Resolved (with V08) |
| B06-W05 | Interactions | Low | An open door is not redrawn when only its swing side changes | Resolved |
| B06-W06 | Physics | Low | After a graceful handover the ball moves during the freeze, then gets a stale velocity | Resolved |
| B06-W07 | Interactions | Low | A losing intercom request leaves a false "transmitting" state | Resolved |
| B06-W08 | Player sync | Low | The reconnect handshake's yaw accepts NaN/INF | Resolved |
| B06-W09 | Camera | Low | At a high Camera Height the third-person camera passes behind a wall the player faces | Resolved |
| B06-W10 | Player | Low | Facing a wall or door up close, the flashlight sits behind it (far side lit, near surface dark) | Resolved |
| B06-W11 | World | Low | A modified client can flood interaction requests (no per-player limit), and releases/device actions skip the recovery freeze | Resolved |
| B06-U01 | Settings | Medium | Settings a game adds to MFT's sections are erased at every start | Resolved |
| B06-U02 | Input/UI | Medium | A controller press with nothing focused also activates the control it focuses (reveals the lobby code) | Resolved |
| B06-U03 | Input/UI | Medium | Menus react to rebindable actions bound to a mouse button or A before their buttons do | Resolved |
| B06-U04 | Input | Medium | A keyboard binding capture cannot be cancelled with a controller | Resolved |
| B06-U05 | UI | Low | Controller focus can move from Settings into the Escape menu behind it | Resolved |
| B06-U07 | UI | Low | Player Management host menu and volume are not reachable by keyboard/controller | Resolved |
| B06-U08 | UI | Low | Leave dialogs survive a state change and block the next screen | Resolved |
| B06-U09 | Input | Low | Focus on the read-only lobby-code field pauses push-to-talk | Resolved |
| B06-U10 | Input | Low | A damaged saved key binding becomes "unbound" instead of the default | Resolved |
| B06-U11 | Settings | Low | An unreadable settings file is overwritten with defaults | Resolved |
| B06-U12 | Settings | Low | A hand-edited player name is used unsanitized | Resolved |
| B06-U13 | Settings UI | Cosmetic | The "First Person" heading disappears after a page rebuild | Resolved |
| B06-U14 | UI | Low | Leave dialogs say a host's departure ends the session, although it is handed over | Resolved |
| B06-U15 | Display | Low | A saved monitor that is no longer connected falls back to the last monitor, not the documented first/primary | Resolved |
| B06-U16 | Input/UI | Low | Keyboard-only players have no way into a menu when nothing is focused (from O-09) | Resolved |
| B06-U17 | Display | Cosmetic | Keep Changes applies the display a second time and re-centres a window moved during the confirmation (from O-09) | Resolved |
| B06-L01 | Dev tools | Low | The F7 voice-setup preview transport is never freed (leaks at exit with `--dev-tools`) | Resolved |
| B06-L02 | Audio lifecycle | Low | Streams still playing at exit are reported as leaked (sound started after the stop; release not awaited) | Resolved |

## Confirmed defects
Fields per entry: system · severity · status; repro; expected / actual; evidence; root cause; action; verification. Commit: the Batch 06 corrections commit "MFT-06 Tasks 07-23, 34-35 …" unless stated.

### Sessions and chat
**B06-S01** — Sessions · Medium · Resolved
- Repro: client late-joins (LATE_JOIN/SYNCING); host presses Return to Lobby before the client is synchronized.
- Expected: the client returns to the lobby. Actual: its recovery phase never ends; it is removed 30–75 s later when the phase deadline fails.
- Evidence: code trace (`_rpc_return_to_lobby` left the phase; host `_syncing` kept the peer). Root cause: lobby return did not end late-join/sync recovery.
- Action: `Session.return_to_lobby` clears `_syncing`; `_rpc_return_to_lobby` completes a LATE_JOIN/SYNCING phase. Verification: compile, unit, ENet `admin`, `recovery` PASS; the exact interleaving is not automated.

**B06-S02** — Sessions · Medium · Resolved
- Repro: host restarts the match while a client is late-joining (LOADING the previous match).
- Expected: the joiner loads the new match. Actual: `_rpc_load_match` ignored a new match id in LOADING, `_syncing` kept the joiner, everyone waited up to 45 s, then the joiner was dropped.
- Evidence: code trace. Root cause: no reload path for a match id change during LOADING; stale per-peer sync state.
- Action: `_launch_match` clears `_syncing`; a client LOADING another match id reloads (`STARTING` → `_begin_loading(id)`, recovery deadline extended); late-join/reconnect snapshots of another match id are refused ("previous match"). Verification: compile, unit, ENet `admin` (restart), `recovery` PASS; interleaving HUMAN/not automated.

**B06-S03** — Sessions · Medium · Resolved
- Repro: a client's hello arrives in LOBBY; while the host waits for its EOS lobby membership the host starts the match.
- Expected: the joiner is refused or loads the match. Actual: the earlier LOBBY admission was used; the joiner stayed in the lobby screen while everyone else loaded.
- Evidence: code trace (`_validate_join` decided before the await). Root cause: stale decision across an await.
- Action: admission re-runs after the membership wait; a peer admitted during STARTING/LOADING is sent `_rpc_load_match`. Verification: compile, unit `test_admission_rules`, ENet `session_ui`, `recovery` PASS.

**B06-S04** — Sessions · Medium · Resolved
- Repro: host kicks player P while P's reconnect handshake is pending.
- Expected: P stays excluded. Actual: the pending handshake completed and P was back in.
- Evidence: code trace. Root cause: exclusion checked only at hello time. Action: `_on_peer_connected` disconnects excluded identities and connections that arrive when no session runs. Verification: compile, ENet `admin` (kick + exclusion), `vote` PASS.

**B06-S05** — Sessions · Low · Resolved — packet-loss probe history kept across reconnect/host change, so F3 loss mixed two links. Root cause: `drop_link` did not reset `_loss`. Action: new `ProbeLoss` on drop. Verification: compile, unit `test_probe_loss`, ENet `recovery`, `migration` PASS.

**B06-S06** — Chat · Low · Resolved — U+2028/U+2029 survived `sanitize_chat` (not Cc/Cf, not `\s` in Godot's RegEx) and RichTextLabel broke lines there, so a client could forge a "system" line. Action: separators become spaces (`TextRules._separators`). Verification: unit `test_batch06_fixes` PASS.

**B06-S08** — Sessions · Low · Resolved — while the host was leaving or ending the session, a pending hello could still be admitted. Action: admission state "closed" ("The session is closing.") when `_ending` or not in a session. Verification: compile, unit `test_admission_rules`, ENet `host_leave`, `admin` (end session) PASS.

**B06-S09** — Diagnostics · Cosmetic · Resolved — clients showed the reservation time from the last session snapshot without counting down. Action: clients subtract the time since that snapshot arrived (`_replica_msec`). Verification: unit `test_batch06_fixes` PASS.

**B06-S10** — Sessions · Low · Resolved — code trace (Task 30): `Session.admission()` put the client's `hello.app_version` into the refusal text unfiltered; the host logs that text and sends it back. A modified client could forge log lines (newlines) or send a very long string; the lobby browser's compatibility text did the same with the lobby attribute. Action: both use `TextRules.sanitize_chat(…, VERSION_LABEL_MAX)` (control characters removed, 24 characters). Verification: unit `test_batch06_fixes` (forged version text), ENet `client_badproto` PASS. Commit: "MFT-06 Tasks 29-31 …".

**B06-S11** — Sessions · Cosmetic · Resolved — automated reproduction (Task 27, `host_group` with 4 and 8 instances): every disconnect announcement (`_broadcast_roster`/`_broadcast_chat` from `_on_peer_disconnected`) logged one engine ERROR per dead peer (22 in the eight-instance run): a broadcast also addresses ENet peers already torn down whose disconnect is not delivered yet. Nothing was lost (the peers were gone). Action: `Session._rpc_clients()` sends to each listed peer whose ENet link is connected. Verification: 4-instance `host_group` 6 errors → 0, PASS. Commit: "MFT-06 Tasks 27-28, 34 …".

**B06-S12** — Sessions · Medium · Resolved — automated reproduction (Task 28, `host_adverse:client_adverse` phase F, ENet): the host ends the session from inside the client's disconnect; the client's reconnection to the old host timed out and `_resolve_target` (no lobby service) then chose the client itself as successor, so it took over the ended session alone ("HOST_MIGRATION … 0 player(s) to return"). End Session must never be resurrected. EOS (code reading): a destroyed lobby arrives as member status Closed, `_on_lobby_lost` ends the session and aborts recovery; not reproduced with two EOS identities (HUMAN). Action: with no lobby service, a lobby whose record no longer exists (only End Session/close remove it; a crash or `dev_host_loss` keeps it) fails the recovery with "The host ended the session.". Verification: phase F PASS (FAILED after one 10 s attempt, never host); ENet `recovery`, `migration`, `host_crash`, `host_leave`, `host_group`, cycles PASS. Commit: "MFT-06 Tasks 27-28, 34 …".

**B06-S13** — Sessions · Low · Resolved — automated reproduction (Task 28 phase E, ENet): the host's main thread stalls 25 s; the client hears nothing for 12 s and takes over at epoch 1; the woken host stayed host of epoch 0 (alone) and its next lobby update rewrote the record to epoch 0, so new joiners would reach the stale host. With EOS the lobby service owns the lobby: the client keeps reconnecting to the owner until EOS promotes it, and a promotion makes the old owner step down (`_on_lobby_owner_changed`). Action: the ENet record now refuses a host update when it names another host with a newer epoch and emits `lobby_owner_changed`, so the stale host steps down through the existing split-brain path; ENet recovery also follows a newer host announced in the record. Verification: phase E PASS (the woken host stepped down and rejoined epoch 1 as a regular player: one host, 2 connected); ENet `recovery`, `migration`, `host_crash`, `host_leave`, `host_group`, cycles PASS. EOS stall behaviour: HUMAN. Commit: "MFT-06 Tasks 27-28, 34 …".

**B06-S14** — Sessions · Low · Resolved — automated reproduction (Task 55, disposable template copy with `product/max_players=4`, ENet pair `host_ext:client_ext`): `Session.host_lobby({capacity = 8})` created a lobby record with capacity 8 ("lobby capacity 8, product/max_players 4"). The Host Game screen limits its field to `Product.max_players()` and `EOSProvider.create_lobby` clamps, but `ENetProvider.create_lobby` stored the requested value, so a scripted or test host could advertise and admit more players than the game allows (the ENet server's peer limit still stopped at the product maximum). Action: the ENet provider clamps to 1..`Product.max_players()` like EOS. Verification: the same pair then logged "lobby capacity 4" and PASS; original MFT: compile 139, ENet `session_private` PASS. Commit: "MFT-06 Tasks 52-56 …".

### Recovery, state synchronization and administration
**B06-R01** — Recovery · Medium · Resolved
- Repro: voluntary transfer or leaving host; a client disconnects while the handover runs; the handover is then cancelled.
- Expected: that player is reserved (or released). Actual: disconnects are ignored during a handover, so the entry stayed connected with a dead peer id until the session ended.
- Evidence: code trace. Action: after a cancelled handover the host re-checks every roster peer against the live peers (`Session.recheck_peers`). Verification: compile, ENet `migration`, `host_leave` PASS; the cancel-with-drop interleaving is not automated.

**B06-R02** — Recovery · Medium · Resolved
- Repro: host crashes; the successor rebuilds reservations from the last session snapshot it received (possibly minutes old).
- Expected: remaining reservation time continues. Actual: each reservation got the snapshot's age added (up to minutes longer).
- Evidence: code trace. Action: StateSync records when the session snapshot arrived (`last_session_msec`); the restore subtracts its age (`received_msec` in the restore context). Verification: unit `test_batch06_fixes`, ENet `migration` PASS.

**B06-R03** — Recovery · Medium · Resolved — a transfer offer accepted after the host pressed Start ran the handover during STARTING/LOADING and left the new host in LOADING; also a lobby promotion during loading started recovery. Action: `_hand_over` refuses outside LOBBY/ACTIVE; the promotion path requires `Session._recoverable()`. Verification: compile, ENet `migration`, `devkeys` PASS.

**B06-R04** — Recovery · Medium · Resolved — after an unexpected host loss, EOS may promote a PC that then promotes the deterministic successor; it did not wait for that answer and could assume authority while the promotion still succeeded (two hosts until one stepped down). Action: `_repromote_target` awaits `promote_member`; only a failed promotion makes this PC take over. Verification: compile; EOS-only path, HUMAN (three-player crash migration, PLAYTEST.md).

**B06-R05** — State sync · Low · Resolved — a resend reused the old envelope; a client that had meanwhile received a newer snapshot refused it as stale, failing the transfer. Action: the host captures fresh content under a new sequence number for every resend. Verification: compile, unit `test_snapshot_transfer`, ENet `recovery`, `migration` PASS.

**B06-R06** — Administration · Low · Resolved — at a handover the old host kept `_vote` and its vote view; the cancelled vote set no cooldown. Action: when the host enters HOST_TRANSFER the vote is cancelled through `_host_cancel` (cooldown recorded before the state is handed on). A vote running when a host crashes is still lost without cooldown (documented, administration.md). Verification: compile, ENet `vote`, `migration` PASS.

**B06-R07** — State sync · Low (latent) · Resolved — entity states held back during a transfer were flushed only after late-join/reconnect snapshots (today's transfers are sent at once, so not reachable with the test map). Action: WorldSync flushes held states whenever no transfer is in progress. Verification: compile, ENet `recovery`, `objects` PASS.

**B06-R08** — Recovery · Low · Resolved — Leave during a Make Host transfer was ignored; the old host stayed as a regular player. Action: `Session.leave` waits for `SessionRecovery.handover_ended`, then leaves (or hands over again when the transfer was cancelled). Verification: compile, ENet `host_leave`, `migration` PASS.

**B06-R09** — Recovery · Low · Resolved — kicking a player the new host was waiting for did not end RESTORING early. Action: `remove_player` calls `on_player_released`. Verification: compile, ENet `migration` PASS.

### EOS
**B06-E01** — EOS · Medium · Resolved
- Repro: long session; the Connect token refresh's first attempt times out (the laptop's known pattern), a retry succeeds.
- Expected: still online. Actual: status stayed AUTHENTICATING: Host/Join disabled, Retry hidden, no further refreshes until restart.
- Evidence: code trace. Action: refresh runs `_device_login(quiet = true)` (no status changes). Verification: compile, `eos:` sign-in probes; the refresh itself needs a > 1 h EOS session (HUMAN, optional).

**B06-E02** — EOS · Low · Resolved — EOSG lobby-search callbacks carry no request tag; after a timeout or Cancel the old answer completed the next search (empty browser). Action: the next search first waits up to `STALE_SEARCH_WAIT_SEC` (5 s) for the abandoned answer. Verification: compile, `eos:` lobby browser probe.

**B06-E03** — EOS · Low · Resolved — a join answer arriving after its timeout left "its" lobby even when a retry had just joined that same lobby. Action: the late answer is kept when it names the current lobby. Verification: compile; EOS timing-dependent, not reproducible on demand.

**B06-E04** — EOS · Low · Resolved — after the last sign-in attempt timed out, a late success was logged but the sign-in still failed. Action: the last attempt waits `SIGN_IN_FINAL_GRACE_SEC` (5 s) for a late answer; earlier attempts use a late answer as soon as it arrives. Verification: compile, `eos:` sign-in probe (normal path).

**B06-E05** — EOS · Low · Resolved (message, docs) — the EOS platform is created once per process, so Retry keeps the credentials it started with; networking.md said Retry re-reads them. Recreating the platform at runtime is not supported safely by the SDK flow MFT uses. Action: the configuration error says to restart; networking.md corrected. Verification: compile.

**B06-E06** — EOS voice · Low · Resolved — after a certificate failure, a later successful voice room connection did not clear the flag, so the next ordinary interruption was reported as the certificate problem. Action: a connected room of the current lobby clears `rtc.failure` and the SDK-log voice classification. The broad classification itself is an observation (O-04). Verification: compile, unit `test_voice_failure_classification`.

**B06-E07** — EOS · Cosmetic · Resolved — kick and hard-mute results used untagged one-shot handlers. Action: `_log_call` matches each result to its request (`client_data`). Verification: compile; EOS host actions HUMAN.

**B06-E08** — EOS · Cosmetic · Resolved — quitting while signing in cancels the call; `_fail_auth` logged it as "ERROR Sign-in failed: Sign-in was cancelled." and set FAILED during shutdown. Repro: `online_probe -- --profile=dev1 --quit-after-ms=400`. Action: during shutdown it is logged as info ("Sign-in stopped: the application is closing."), status unchanged. Verification: same probe, real EOS: clean exit, info line. Commit: "MFT-06 Task 08 …".

**B06-E09** — EOS · Medium · Resolved — after any EOS call timed out, `_eos_call` kept its handler connected to the EOSG signal for `LATE_CALLBACK_WINDOW_SEC` (60 s) to catch a late answer (Batch 04 sign-in mitigation). Quitting inside that window left a lambda of the freed provider on the EOSG singleton and the engine segfaulted at teardown. Repro (real EOS): temporary `override.cfg` with `online/operation_timeout_sec=0.3`, `online_probe -- --profile=dev1`: sign-in times out, the late answer is used (READY), exit code 139 in 3 of 3 runs. Affects players whose sign-in (the laptop case), lobby creation or join timed out and who quit within a minute; settings are saved before, but the crash is a real instability. Root cause: listener lifetime not bound to the provider (window present since Batch 01, commit 4964c3a; reached by sign-in since Batch 04). Action: late listeners are tracked (`_late_listeners`) and disconnected in `shutdown()`. Verification: same repro 3 of 3 exit 0; normal sign-in 3 launches exit 0. The override file was removed after each run (never committed). Commit: "MFT-06 Task 08 …".

### Voice
**B06-V01** — Voice · Low · Resolved — the recording station recorded while the host had muted the player (local only, never sent), contradicting communication.md and the Batch 04 human result "global mute blocks the recording station". Action: `VoiceRecorder.start` refuses ("The host muted your voice.") and a running recording stops when the mute arrives. Verification: unit `test_voice_recorder`, ENet `voice` PASS.

**B06-V02** — Voice/admin · Medium · Resolved — a globally muted player who became host (transfer or migration) kept the roster mute; the host cannot be unmuted by anyone, so their voice was blocked for the session. Action: `become_host` clears the new host's own mute (roster, `admin_muted`, transport). Verification: compile, ENet `migration` PASS; EOS hard-mute removal on the new owner HUMAN.

**B06-V03** — Voice · Low · Resolved — speaking metadata was used for playback without an age check (e.g. after host loss a talker kept playing through an intercom route). Action: playback ignores metadata older than `speaker_timeout_ms × 3`. Verification: compile, ENet `voice` PASS.

**B06-V04** — Voice · Low · Resolved — the pre-roll buffer kept frames that were blocked (settings test, recording, mute) or already sent, and sent them at the next voice-activation start. Action: sent frames clear the pre-roll; blocked frames are never kept. Verification: unit `test_voice_capture_and_modes`, ENet `voice` PASS.

**B06-V05** — Voice · Low · Resolved — the chunk watchdog released push-to-talk on a ≥ 300 ms frame hitch; transmission stayed off until T was pressed again. Action: the watchdog only stops the current transmission. Verification: compile, ENet `voice` PASS.

**B06-V06** — Voice · Low · Resolved — the EOS voice self-test (synthetic tone) also sent the microphone in voice-activation mode. Action: `selftest` suppression for the run. Verification: compile; the self-test itself is EOS-only (`voice_solo_eos`).

**B06-V07** — Voice (ENet dev transport) · Low · Resolved — `_rpc_frames` relayed any client-supplied sample rate (0 or huge sizes every client's playback buffer). Action: only 8–96 kHz, non-empty, even-sized frames are relayed. Verification: compile, ENet `voice` PASS.

**B06-V08** — Voice/world · Low · Resolved — voice metadata and player-state packets carry `order & 0xFF`; after 256 admissions in one session two current players could share it. Action: new roster entries never get a byte already in use; WorldSync's order map is keyed by the byte (B06-W04). Verification: unit `test_batch06_fixes` PASS.

**B06-V09** — EOS voice · Low · Resolved — code trace (Task 34, from O-03): `EOSVoiceTransport._on_before_render` runs on the EOS audio thread and compared `_room` and `_local_user` (written by `start()`, `_resolve_room()` and `stop()` on the main thread) without `_mutex`; Godot strings are reference-counted, so a write during a read could corrupt memory (narrow window: joining or leaving a voice room while audio arrives). Action: the callback copies room, user and echo under `_mutex`; the three writers take it. Verification: compile; real EOS `voice_solo_probe -- --voice-echo` (own audio returned through the changed callback: 172 echo frames, 0 failures) and `voice_solo_eos` PASS. Commit: "MFT-06 Tasks 27-28, 34 …".

**B06-V10** — Voice/world · Low · Resolved — code trace (Task 34, from O-06): `VoiceDevice._host_hold_valid()` ignored a global mute, so a muted holder (who transmits nothing) kept the device busy until they let go, and `host_interact` accepted a muted player's hold request (only the local prompt hid it). Action: the host releases a muted holder's device and refuses new holds from muted players; the local hold ends too. Verification: compile, ENet `voice`, `admin` PASS (the mute-while-holding path itself: HUMAN, PLAYTEST.md). Commit: "MFT-06 Tasks 27-28, 34 …".

### World, player synchronization and interactions
**B06-W01** — Player sync · Medium · Resolved
- Repro: a client moving (e.g. sprinting) loses its connection.
- Expected: its reserved character stands still. Actual: extrapolation kept the last velocity: run animation, footstep sounds and host noise events for the whole reservation (3 min).
- Evidence: code trace; the Task-Manager tests missed it because the killed instance was not moving. Action: past `max_extrapolation_ms` the sampled velocity is zero. Verification: unit `test_snapshot_buffer` PASS.

**B06-W02** — Player sync · Medium · Resolved — the plausibility check took elapsed time from client timestamps (clamped to 2 s), so a modified client could move ~40× faster. Action: a per-player time credit: claimed time may not exceed host-measured time plus `CLOCK_ALLOWANCE_SEC` (0.25 s). Verification: compile, ENet `gameplay_ui`, `objects`, `migration` PASS (no false corrections).

**B06-W03** — Player sync · Medium · Resolved — client-claimed velocity (any finite half-float) drove the host proxy, throws, ball pushes and footsteps. Action: horizontal speed ≤ 1.5 × sprint speed, vertical between −`MAX_FALL_SPEED` and 1.5 × jump velocity, before validation and relay. Verification: compile, ENet `objects`, `gameplay_ui` PASS.

**B06-W04** — Player sync · Low · Resolved — see B06-V08 (order map keyed by the full order while packets carry one byte).

**B06-W05** — Interactions · Low · Resolved — `Door.apply_state` with the same open state but another swing side did not redraw (reconnect after the door was reopened from the other side). Action: a swing change redraws at once. Verification: unit `test_batch06_fixes` PASS.

**B06-W06** — Physics · Low · Resolved — on a new host the world restore unfroze props during RESTORING and the later unfreeze applied a stale buffered velocity. Action: while frozen, a restored prop stays still and keeps the restored velocity for the unfreeze. Verification: compile, ENet `migration`, `objects` PASS.

**B06-W07** — Interactions · Low · Resolved — two players pressing E on one intercom: the loser kept a local hold ("Transmitting (device)") while its voice went out as proximity voice. Action: an entity state naming another holder ends the local hold. Verification: compile, ENet `voice` PASS.

**B06-W08** — Player sync · Low · Resolved — the reconnect hello's yaw accepted NaN/INF. Action: non-finite yaw keeps the current rotation. Verification: compile, ENet `recovery` PASS.

**B06-W09** — Camera · Low · Resolved — repro: `map_probe` with Camera Height 0.8 m, Angle 25°, Distance 5 m (or Height −0.2, Angle −10°, Distance 1.5), right shoulder to a wall, looking down or turned toward it: the camera ended behind the wall (7 of 294 views; e.g. pivot 0.18 m from the wall, camera 0.5 m past it). Root cause: `clear_offset()` swept the probe sphere (radius 0.2 m) from the camera pivot, which sits `eye_offset` 0.12 m ahead of the body and can be 0.18 m from a wall; a sweep that starts in contact reports no hit, so the shoulder point (and the arm) went through. Action: the sweep starts on the body's axis at pivot height (kept clear by the 0.3 m capsule). Verification: `map_probe` new `_camera_extremes` 0 of 294 (old camera: 7 failing views with the arm-path criterion); the original 7 placements × 65 views at default settings still clear; rapid switching, FOV limits, crosshair at both presets PASS. Accepted remainder: outside a building at the maximum presets, the straight head→camera line can graze a roof edge (camera above the roof, character hidden for that view, nothing inside visible). Commit: "MFT-06 Task 14 …".

**B06-W10** — Player · Low · Resolved — repro: `map_probe` `_flashlight_at_wall`: facing the north wall or a closed door at contact distance, the light (fixed 0.62 m ahead of the head) was past the 0.3 m wall in 10 of 12 poses (first and third person, pitch −45/0/45°). Expected: the surface in front lit. Root cause: fixed offset with no collision. Action: `_place_flashlight()` pulls the light back along its offset to 0.08 m before the first surface each frame (one ray per lit flashlight). Verification: 0 of 12; unit (flashlight glare) and ENet `gameplay_ui`, `objects` PASS. Visual confirmation in a dark room: HUMAN. Commit: "MFT-06 Task 14 …".

**B06-W11** — World · Low · Resolved — code trace (Tasks 29–30, from O-08): `WorldSync` accepted any number of pickup/drop/throw/use requests per player per frame (each one re-validated and replicated by the host), and `request_release`/`_rpc_release` ran while recovery froze the world (other requests already checked `Session.is_frozen()`). Only a modified client can send such traffic; impact is host work and bandwidth, not authority. Action: per-player token bucket (`REQUEST_RATE` 10/s, `REQUEST_BURST` 10; reset on authority change) on interaction, device and release requests; releases refused while frozen. Normal play stays far below the limit. Verification: unit `test_batch06_fixes` (burst limited, refill), ENet `objects`, `gameplay_ui`, `admin` PASS. Commit: "MFT-06 Tasks 29-31 …".

### Settings, input and interface
**B06-U01** — Settings · Medium · Resolved — `_remove_obsolete` deleted, at every start, keys in MFT's sections that were not registered yet; games register their own settings later (documented extension path), so their saved values were lost. Action: unregistered keys are kept; MFT's own renamed keys are still converted by `_migrate`. Verification: unit settings tests, `settings_set`/`settings_check` PASS.

**B06-U02** — Input/UI · Medium · Resolved — with nothing focused, a controller press gave focus and the same press activated the newly focused control (Show Code revealed the code; Cancel on progress screens). Action: that press is consumed; Show Code is never the default focus (`no_default_focus`). Verification: compile, ENet `session_ui` PASS; controller HUMAN.

**B06-U03** — Input/UI · Medium · Resolved — dialogs, Settings, Player Management, readable and recorder panels closed on rebindable actions read in `_input`; binding Pause Menu to Left Mouse (or A) made every dialog answer Cancel. Action: `UIKit.menu_key` ignores mouse buttons and the accept input for those actions. Verification: unit `test_batch06_fixes` PASS; controller HUMAN.

**B06-U04** — Input · Medium · Resolved — on the Keybinds page every controller event was swallowed while capturing and the timeout applied only to the Controller page: a controller-only player was stuck. Action: a controller button cancels a keyboard capture. Verification: compile, unit `test_rebinding` PASS; controller HUMAN.

**B06-U05** — UI · Low · Resolved — the Escape menu stayed visible under Settings in the same overlay; focus navigation could move into it. Action: hidden while Settings is open. Verification: compile, ENet `gameplay_ui` PASS; controller HUMAN.

**B06-U07** — UI · Low · Resolved — host action menu and per-player volume had `FOCUS_NONE`. Action: focusable. Verification: compile; keyboard/controller HUMAN.

**B06-U08** — UI · Low · Resolved — "Leave lobby?"/"Leave match?" dialogs had no owner and stayed over the next screen (e.g. the match started meanwhile). Action: owned by their screen/menu. Verification: compile, unit `test_dialog_follows_owner` PASS.

**B06-U09** — Input · Low · Resolved — any focused LineEdit paused push-to-talk, including the read-only lobby-code field. Action: only editable fields. Verification: compile; HUMAN.

**B06-U10** — Input · Low · Resolved — invalid saved bindings (e.g. `key:0`, junk) became empty, leaving required actions unbound. Action: a damaged entry or a required action with no binding returns the defaults. Verification: unit `test_batch06_fixes` PASS.

**B06-U11** — Settings · Low · Resolved — a read error other than "not found" (e.g. a locked file) started from defaults and the startup save replaced the file. Action: the unreadable file is copied to `settings.cfg.unreadable` first. Verification: compile (error path not automated).

**B06-U12** — Settings · Low · Resolved — startup validated the sanitized name but kept the raw hand-edited one (used in the roster and EOS display name). Action: the sanitized name is stored. Verification: compile, `settings_check` PASS.

**B06-U13** — Settings UI · Cosmetic · Resolved — the page's section-group meta survived a rebuild, dropping the first heading. Action: cleared in `show_category`. Verification: compile, unit `test_settings_window` PASS.

**B06-U14** — UI · Low · Resolved — leave dialogs told the host that leaving ends the session, although Batch 04 hands it to another player when one is eligible. Action: `Session.host_leave_note()` states what will happen. Verification: compile, ENet `session_ui` PASS.

**B06-U15** — Display · Low · Resolved — `VideoSettings.screen_index()` clamped the saved index to the last connected monitor, while the code header and settings_ui.md promise the first. Only differs with three or more monitors (e.g. monitor 3 unplugged on a 2-monitor setup → monitor 2). Action: an index that is not connected uses `DisplayServer.get_primary_screen()`. Verification: `display_probe` "missing monitor falls back to the primary" PASS (one monitor; the multi-monitor case is HUMAN). Commit: "MFT-06 Task 21 …".

**B06-U16** — Input/UI · Low · Resolved — code trace (O-09): with nothing focused (e.g. after the mouse closed a dialog), keyboard arrows did nothing; only a controller got the `App.focus_default()` fallback. Action: `InputDevices._input` gives keyboard arrow keys the same fallback; that press only gives focus; Enter, Escape and Tab are left alone (Escape must still close menus, Tab opens Player Management). Verification: ENet `session_ui` (with the app) step "keyboard focus: an arrow key focuses the menu" and Escape leaving focus alone; unit 43 PASS. Keyboard-only navigation of every menu: HUMAN.

**B06-U17** — Display · Cosmetic · Resolved — code trace (O-09): `Settings.commit_pending()` stored the pending values through `set_setting()`, which saw them as changed and applied the display again, re-centring a window the player had moved during the 15 s confirmation. Action: `commit_pending()` stores the already-applied values without applying them again. Verification: unit `display_confirmation` (Keep applies 0 times) PASS; windowed `display_probe` new check "Keep Changes leaves a moved window where it is" PASS (0 failures).

### Resource lifecycle (Task 24)
**B06-L01** — Dev tools · Low · Resolved — `ui/dev_tools.gd` created its `PreviewTransport` (a Node) at load and never added or freed it. Repro: ENet `devkeys` pair, `--verbose`: every run reported 4 leaked ObjectDB instances and "Resource still in use: res://net/voice/voice_transport.gd"; `Node.print_orphan_nodes()` showed one unnamed stray `Node`. Root cause: orphan node owned by a script variable. Action: freed on the DevTools node's predelete. Verification: `devkeys` pair clean at exit (2 runs). Only with `--dev-tools`; exported builds unaffected. Commit: "MFT-06 Task 24 …".

**B06-L02** — Audio lifecycle · Low · Resolved — at exit, Godot reported AudioStreamWAV/Playback instances and "resources still in use" (`ui/select.wav` in `session_ui`, footstep streams in `test_map`), intermittently (about 1 run in 3). Root causes: (1) a focus "select" sound fired by the leave could start after `Audio.stop_all()`; (2) the exit paths quit two frames after stopping, and under `--fixed-fps` (and in a fast real frame) those frames pass before the audio thread releases stopped playbacks. Action: `stop_all()` is final (nothing starts afterwards); new `Audio.shutdown()` stops everything and waits `RELEASE_WAIT_MSEC` of real time; `App.quit_app` and every test exit path await it. Verification: compile; unit; `test_map` 6/6 clean (was 2 of 4 leaking); `session_ui` 4/4, `devkeys`, `host_crash`, `player_course`, `acoustics`, `voice_solo` clean. Not claimed beyond these runs (intermittent by nature). Commit: "MFT-06 Task 24 …".

## Unconfirmed observations
| ID | System | Observation | Evidence so far | Next step |
| --- | --- | --- | --- | --- |
| O-01 | Privacy/logs | Lobby codes and code-derived EOS lobby IDs appear in MFT's own log lines (documented as intended in settings_ui.md); release notes ask players to send logs. | Code read | Resolved (Task 31): MFT log lines use `LobbyCode.log_tag()` (a stable 6-character fingerprint, the same for the code and its lobby ID; unit `test_batch06_fixes`); SDK lines already showed `<lobby>`. ENet logs of `session_ui`, `admin`, `objects`, `gameplay_ui` contain no code. Local files that need the code keep it (RejoinRecord, ENet dev lobby records; settings_ui.md). |
| O-02 | EOS logs | `EOSSdkLog.sanitize` gaps: plain `key: value`, case variants, tokens in URL paths, compressed IPv6, version numbers matched as IPv4; `_sub` fails open. None of these formats seen in real SDK output. | Code read (EOS review) | Hardened (Task 31): `key: value` and `key = value` forms, URL path segments of 20+ characters, leading/embedded `::` IPv6 forms; a pattern that cannot be used drops the line (fails closed). Version numbers stay masked as `<ip>` (safe over-redaction). Unit `test_eos_log_redaction`, `test_voice_failure_classification` PASS. Not a confirmed leak. |
| O-03 | EOS voice | Audio-thread read of `_room`, `_local_user`, `echo` in `_on_before_render` without the mutex. | Code read; small window | Confirmed and fixed as B06-V09 (Task 34). |
| O-04 | EOS voice | Any SSL certificate line from RTC/WebSocket/Lobby categories counts as the voice certificate problem (could offer the voice repair for a lobby websocket failure). Kept: it matches the validated repair, and a lobby websocket failure fails the lobby itself. | Code read | Closed (Task 32): kept as designed; the repair is harmless and player-started. |
| O-05 | Voice | The session microphone stays open while the voice channel is FAILED (Windows mic indicator on, nothing sent). | Code read | Accepted (Task 34): a failed voice channel keeps retrying every second and resumes by itself when the room connects (`EOSVoiceTransport._process`); the microphone follows the player's chosen mode, nothing is sent, stored or logged; closing and reopening it would add device churn for no privacy gain. |
| O-06 | Voice | A player muted while holding an intercom keeps it busy (nothing transmitted). | Code read | Confirmed and fixed as B06-V10 (Task 34). |
| O-07 | Docs | communication.md "Reserved players are not speakers" and the tap bus order are inaccurate. | Code read | Task 60: both statements corrected to the code (Voice plays what arrives, EOS voice follows lobby membership; low-pass is effect 0, then the profile effects). |
| O-08 | World | No rate limit on interaction requests; release/device actions skip the freeze gate; a client may climb ~15 m/s within the per-packet rise limit; host step-down never calls `authority_changed(false)` (works by ordering). | Code read | Rate limit and freeze gate: B06-W11 (resolved). Climb rate: accepted limitation of player-hosted sessions (the host bounds each packet; MFT has no anti-cheat; a game adds stricter movement validation). Step-down: no observable effect (the next epoch's `authority_changed(true)` on the new host and the snapshot apply in order; `migration`, `host_crash`, Task 25 cycles PASS); left as is. |
| O-09 | UI | Keyboard-only players get no default focus after a dialog closes; `--reservation-sec`, `--provider=enet`, `--voice-echo`, `--smoke-exit` work without `--dev-tools`; Keep Changes re-applies the display (re-centres a moved window). | Code read | Focus and Keep Changes: confirmed and fixed as B06-U16 and B06-U17 (Task 35 follow-up). Developer flags (Task 46): `--provider` and `--reservation-sec` now need the developer configuration (`Product.developer_mode()`: editor/debug run or `-- --dev-tools`); `--voice-echo`/`--voice-selftest` are player-facing diagnostics and `--smoke-exit` only exits, so they stay. Closed. |
| O-10 | Settings | Reset Defaults (Video) returns the display to windowed defaults without the 15 s confirmation. Kept: the windowed default is the safe state the confirmation protects, and CLAUDE.md forbids unnecessary confirmations. | Code read | None (by design). |
| O-11 | State | `admin` section has no validator; StateRegistry header says missing dependencies skip a section (code only skips failed ones); a former host's kicks could be lost in a rare split-brain sequence. | Code read | Task 34: validator added (`Admin.validate_section`, unit `test_batch06_fixes`); header corrected to the code's behaviour. Lost kick: a change made less than one heartbeat (about 1 s) before an unexpected host loss is not in the successor's snapshot; accepted and disclosed as the recovery rollback window (recovery.md). Doc part of the O-07 sweep → Task 60. |
| O-12 | Lifecycle | Baseline: EOSG "Failed to add connection … callback" at release; ObjectDB leak warnings at exit in unit/player_course/some pairs; `-s` scripts start autoloads with the default profile and real EOS sign-in. | Exit leaks traced and fixed (B06-L01, B06-L02, Task 24). EOSG messages (Task 08): printed by the addon's P2P mediator only when the platform is released while a sign-in is still pending (quit within about a second of launch); no crash or leak; addon-internal, accepted. `-s` scripts: regression now runs them with `--profile=dev7 --provider=none` (no sign-in, no default profile). | Closed. |
| O-13 | Sessions | Joining or rejoining while the host takeover is still in progress fails with a connection timeout (ENet dev provider: the lobby record still names the old host); the player sees a "try again" error and a retry after the takeover succeeds. | Seen once in the Task 25 cycles (first rejoin after a host loss), retry passed. Not seen with EOS (untested timing). | Accepted (no state lost, clear retry); HUMAN: rejoin timing during EOS promotion (PLAYTEST.md). |
| O-14 | Security | An exported game honours an `override.cfg` placed beside the exe (Godot engine behaviour): a local user can change project settings, e.g. `online/provider` or `online/reservation_sec`, without `--dev-tools`. | Observed in Task 56 (used deliberately for the exported-copy probes) | Accepted (Task 64): only the person who controls that PC can do it, deliberately, to their own copy; the `--dev-tools` gate exists to prevent accidental use, and other players stay protected by host-side validation (a modified client gains no authority; a modified host only changes its own session, like any modified build). No credential or other player's data is reachable through it. |
| O-15 | Lifecycle | Windowed runs that enter a match print `WARNING: 7 RIDs of type "Texture" were leaked.` at exit (headless runs and the main menu/lobby do not). | Task 64: present unchanged since the Task 04 baseline; bisected to entering a match; reproduced in an empty Godot 4.7.2 project with one `ReflectionProbe` (no MFT code: 7 RIDs with the probe, none without), the test map's `InteriorZone`s are ReflectionProbes. Exit-time only: the count stays 7 regardless of session length (orphans 0, memory flat in the Task 26 endurance run). | Accepted (engine behaviour, reflection atlas released after the rendering device at exit; no runtime effect, no MFT workaround). |
