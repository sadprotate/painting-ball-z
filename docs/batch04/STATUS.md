# Batch 04 — Multiplayer Reliability & Recovery: status

Branch: `MFT-04-PG` (from `main` @ `62cbb88`). Developer: PG. Target version: 0.0.4.

**State: in progress.**

## Tasks
- [x] 01 — Project preparation and branch creation
- [x] 02 — Permanent clean interface design requirements
- [x] 03 — Preserve the master roadmap
- [x] 04 — Research the existing multiplayer architecture
- [x] 05 — Reusable multiplayer recovery state machine
- [x] 06 — Configurable late joining
- [x] 07 — Active lobby discovery and admission
- [x] 08 — Reusable world state registry
- [x] 09 — Authoritative world state snapshots
- [x] 10 — Snapshot distribution and consistency
- [x] 11 — Late-joining player synchronization
- [x] 12 — Late-joining spawn handling
- [x] 13 — Synchronization and recovery interface
- [x] 14 — Synchronized gameplay freeze
- [x] 15 — Unexpected player disconnection detection
- [x] 16 — Configurable reconnection reservations
- [x] 17 — Stable reconnecting player identity
- [x] 18 — Automatic reconnection
- [x] 19 — Reconnection after application restart
- [x] 20 — Reconnection state restoration
- [x] 21 — Session exclusion and reconnection security
- [x] 22 — Host candidate eligibility
- [x] 23 — Host connection quality assessment
- [x] 24 — Voluntary host transfer
- [x] 25 — Graceful host departure
- [x] 26 — Unexpected host loss detection
- [x] 27 — Automatic host migration
- [x] 28 — Prevent split-brain authority
- [x] 29 — Authoritative gameplay state restoration
- [x] 30 — Networked object ownership migration
- [x] 31 — Lobby continuity during host migration
- [x] 32 — Administrative state migration
- [x] 33 — Active vote handling during recovery
- [x] 34 — Voice communication during recovery
- [x] 35 — EOS RTC recovery limitations
- [x] 36 — Intercom and radio state recovery
- [x] 37 — Local preferences and transient state
- [x] 38 — Recovery cancellation and failure handling
- [x] 39 — Limited network reliability investigation
- [x] 40 — Resource cleanup and shutdown
- [x] 41 — Diagnostics and clean status presentation
- [x] 42 — Update Batch 03 human validation records
- [x] 43 — Testing environment and development test tools
- [x] 44 — Focused automated recovery tests
- [x] 45 — Final integration and regression testing
- [x] 46 — Categorized implementation documentation
- [x] 47 — Human playtest checklist
- [x] 48 — Windows export and automatic GitHub prerelease
- [x] 49 — Batch completion report

## Task notes
- **01:** `main` clean and equal to `origin/main` @ `62cbb88` (Batch 03 merge, PR #5 merged; no open PRs, no merge/rebase in progress). Godot `4.7.2.stable.mono.official.ed1daf0bf`. Branch `MFT-04-PG` created from `main`; previous branches (`MFT-00..03-PG`) and all release tags preserved. EOS configuration and renderer untouched.
- **02:** CLAUDE.md §5 gains the permanent "Clean interface design" requirement (consistent dimensions/spacing/navigation, minimal information, technical details in F3/logs, concise errors, confirmations only for disruptive admin actions, no game identity).
- **03:** CLAUDE.md §10 roadmap: Batch 04 marked current; Batch 03 human results clarified by the owner recorded in the Batch 04 entry with the remaining carried checks. Batches 05/06 unchanged.
- **04:** Research recorded in recovery.md "Research summary": EOS lobby host migration and `promote_member` are bound (migration was disabled in Batch 01); gameplay authority must be rebuilt by MFT (new server/client peers); client↔client latency is not measurable in the star topology. Selected: EOS lobby owner = gameplay host (arbiter), authority epoch in the socket name, recovery state machine, state registry with chunked snapshots, reservations as `away` roster entries, one client recovery path for reconnect and migration.
- **05, 08–37 (core, one commit):** `RecoveryState` (phases, transition table, deadlines, tokens), `StateRegistry` + `StateSync` + `SnapshotTransfer` (sections session/admin/players/entities; versioned envelopes, SHA-256, ≤ 900-byte chunks, acks, ≤ 3 attempts, stale/epoch checks), `SessionRecovery` (client loop with backoff 1/2/4/8/15 s bounded by `online/recovery_timeout_sec`, takeover, handover, voluntary transfer offer, split-brain step-down), reservations as `away` roster entries (`online/reservation_sec`, dev `--reservation-sec`), `RejoinRecord` + main-menu Rejoin, `RecoveryOverlay`, freeze, admin/vote migration, voice and device handling. Details: recovery.md "Implementation".
  - Tests: unit 33/33 PASS (new: recovery state machine, registry incl. cross-scope restore, snapshot transfer, host selector, admission, reservations/session state, rejoin record). ENet e2e PASS: recovery group, migration group, `host_leave`/`host_crash` + `client_hostleft` (now takeover), admin pair, objects pair, vote group. ENet proves session logic only; EOS two-identity behaviour is HUMAN TEST REQUIRED.
  - Bugs found by e2e and fixed: old host reserved players during its own handover (now ignored while handing over); RESTORING waited for released players (released places now count as back); world sections of the handover snapshot were skipped because their dependency was restored in a separate pass (registry fixed, unit check added); a crashed host was waited for (now only reserved).
  - Changed expectations: `client_hostleft` takes over instead of failing; `host_vote` ends with End Session (Leave now hands over); `client_admin` accepts the late-join refusal for a kicked player when late joining is off (exclusion in a joinable match is covered by the recovery group).
- **06, 07, 24, 41, 43 (interface):** Host screen "Allow joining a match in progress" (on by default); lobby line states it; browser Players counts reserved places, Status Waiting / In progress / In progress (joinable), auto refresh and Refresh kept; admission messages are short (recovery.md). Player Stats & Management: host-only **Host** menu per row (Mute for All, Make Host, Kick) so rows fit 1152 px (two screenshots: before overflowed, after fits), "Reconnecting" rows, "N reconnecting" count, vote dialog counts connected players. F3: players with reserved times, recovery line, snapshot line, dev tools line (one screenshot). `DevTools` (`--dev-tools`: F8 interruption, F9 host crash) + `--reservation-sec`. Compile 133/133.
- **38, 40:** Reviewed every exit path (overlay Leave, Cancel while loading, Exit Game, deadlines). New e2e steps in `client_recover`: rejoin the running match, simulated interruption, Leave while reconnecting → main menu at once and still there 4 s later; lobby, world, snapshot queues, roster, epoch, voice transport and rejoin record all released. PASS (ENet). Documented in recovery.md "Cancellation, failure and cleanup".
- **39:** Limited to the application (no router/Wi-Fi/firewall/ISP work, per brief). Sign-in timeouts: automatic retries (`online/sign_in_attempts` 3, waits 2/5 s) and use of a late EOS answer, with timing logs (networking.md). Real EOS: normal sign-in PASS; forced 0.3 s timeout via a temporary `override.cfg` (removed) → late answer used, READY: PASS. Recovery reliability on lossy links: the client loop, snapshot resends and incomplete-transfer detection cover lost packets; ENet packet-throttle note in sessions.md stays. Laptop behaviour: HUMAN TEST REQUIRED.
- **42:** Batch 03 records updated with the owner's results from the Batch 04 brief (docs/batch03/PLAYTEST.md "Owner results reported in the Batch 04 brief", STATUS.md closure and check table). Outstanding checks moved into the Batch 04 PLAYTEST.md (Task 47); nothing marked passed that the owner did not report.
- **44:** Coverage map in recovery.md "Tests". Added: voice transport connected again after reconnect and after crash migration (e2e), recovery group lobby now public. **Real EOS** (one identity) `eos_lobby_probe` extended: owner = host, re-host on the epoch-1 socket, recovery attributes read back. Its first run FAILED: EOSG rejects `-` in socket names ("Socket id is not valid"), so every EOS host change would have failed to create the new host socket; ENet could not show this. Fixed (`"S" + code + "E" + epoch`); rerun PASS (public and private). ENet groups and pairs PASS. Two-identity EOS (promotion, P2P on the new epoch, RTC continuity): HUMAN TEST REQUIRED.
- **45:** Full ENet regression (`run_regression.sh`, now 27 entries): first run 24/27 — `eosg_smoke` and `core_config` segfaulted at exit (caused by Task 39: a sign-in cancelled by the quick shutdown of these `-s` scripts kept a late-answer listener connected while the EOS platform was released; confirmed by running the pre-Task-39 provider: exit 0) → listeners are no longer kept during shutdown; `migration` was reported FAIL only because its successor role ends by a deliberate process kill without a RESULT line → the role logs its PASS before the kill. Reruns after the fixes: smoke, core config, migration group, recovery group, host crash pair PASS; all other entries PASS in the first run. Real EOS (one identity): online, `eos_lobby_probe`, `eos_p2p_probe`, `browser_probe` (its Batch 01 expectation of a disabled late-join checkbox updated), `voice_solo_probe`, `voice_cert_probe`: PASS. Windowed `input_gate_probe`: 0 failures. Also fixed during the pass: a new host retries failed lobby attribute updates (D10); F9 keeps the rejoin record.
- **46:** Feature docs updated with each task: recovery.md (implementation, tests, limits), sessions.md, networking.md, administration.md, interactions.md, player.md, communication.md, settings_ui.md, testing_diagnostics.md (incl. Batch 04 results), architecture.md (autoloads, folders, `[online]` keys).
- **47:** `docs/batch04/PLAYTEST.md`: Part A (one PC, 6 checks incl. the carried F3 and voice-setup visual checks via F7), Part B (desktop + laptop, 18 checks incl. carried H3–H5, safe simulation with `--dev-tools` F8/F9, Wi-Fi toggle or Task Manager; no Windows setting changes), Part C (deferred to Batch 06, not marked passed).
- **48 (version):** product version 0.0.4, network protocol 4 (`project.godot`; the export script syncs the exe metadata).
- **48 (export, release):** `tools/export_windows.ps1`: export OK, metadata 0.0.4.0, Visual C++ runtime bundled, `check_dll_dependencies.py` "every dependency is available on clean Windows". `MFT.pck` holds addons, assets, audio, config (only the game-client credentials), core, game, net, ui, world; no tests/tools/docs/example credentials. Exported exe smoke test (`MFT.exe --headless -- --profile=dev8 --smoke-exit=8`): SDK initialized (MFT 0.0.4), signed in to EOS, exit 0 — PASS. ZIP: 8 files in `MFT-v0.0.4-Batch04-Windows/`, integrity OK, no standalone credential/config/key or recording files, 48.2 MB. Branch pushed; prerelease created and asset upload confirmed (size matches).
- **49:** Completion report below.

## Decisions
- D1 (Task 04, no owner guidance): host successor = EOS lobby owner; deterministic fallback by join order because client↔client latency cannot be measured in the star topology (CLAUDE.md §5 asks for best measured latency; documented deviation, recovery.md).
- D2 (Task 04): EOS lobbies are created with host migration enabled (Batch 01 disabled it); End Session still destroys the lobby.
- D3 (Task 16): reservations also apply in the lobby (a dropped player keeps its place there too); a host lost unexpectedly gets an ordinary reservation and the new host does not wait for it.
- D4 (Task 11): a late join freezes only the joiner; a host change freezes everyone (bounded by the phase deadlines).
- D5 (Task 25): a host's Leave/Exit hands the session to the next eligible player (no prompt); End Session never migrates.
- D6 (Task 29): after an unexpected host loss the new host continues from its own replica; returning players keep their own frozen positions (tolerance 3 m); rollback documented in recovery.md.
- D7 (Task 24): host-only row actions (Mute for All, Make Host, Kick) share one **Host** menu per player so the panel fits 1152 px; Make Host asks for confirmation (it pauses everyone briefly) and the chosen player must accept.
- D8 (Task 43): developer tools only behind `-- --dev-tools` (also in exported builds, for the human playtest); F7 previews the Batch 03 voice chat setup dialogs with a scripted result so the carried visual check is possible on a PC that already has the certificate.
- D9 (Task 39): sign-in retries only on timeouts (3 attempts), accepting a late success; other EOS errors are shown at once.
- D10 (Task 31): the new host retries failed lobby attribute updates every 3 s (EOS ownership may arrive after the migrate message).
- D11 (closure): the F8 report did not reproduce, so no implementation changed and v0.0.4 was not rebuilt or republished; only tests and documents changed.
- D12 (closure, owner): join-order host selection accepted for now; lowest average latency with connection reliability is the preferred final behaviour, carried to Batch 06 with join order as the fallback.

## Questions

## Issues
- I2 (Task 45, fixed): exit-time segfault of the `-s` EOS test scripts introduced by Task 39's late sign-in listener.
- I3 (closed by the owner's playtest, 2026-12-04): EOS promotion after a crash (Task Manager, about 10 s), P2P to the new host and voice continuity PASS with two real identities.
- I1 (Task 44, fixed): EOS epoch socket names with `-` were refused by EOSG; found by the real-EOS probe, not by ENet.

## Releases
| Tag | Commit | ZIP | SHA-256 |
| --- | --- | --- | --- |
| [`v0.0.4-batch04-playtest`](https://github.com/sadprotate/MFT/releases/tag/v0.0.4-batch04-playtest) (prerelease, "MFT v0.0.4 — Batch 04 Playtest") | `95cc7380a6d1a65bbd5e6a885c69c23677071d93` | `MFT-v0.0.4-Batch04-Windows.zip` (48.2 MB) | `39ff568e1c1852952592327372375cfb71829e7f621d200753109d531737fbaf` |

## Check
| Area | Automated (this desktop) | Result | Human |
| --- | --- | --- | --- |
| Unit (recovery state machine, registry, snapshots, host selection, admission, reservations, rejoin record + Batch 01–03) | `unit_tests` | PASS | — |
| Late join, reservation, reconnect, kick exclusion, intentional leave, cancel during recovery | ENet recovery group | PASS | PASS: B2, B3, B6, B7, B14. NOT RUN: B4, B5 → Batch 06 |
| Voluntary transfer, crash migration, reservation expiry, End Session without migration | ENet migration group | PASS | PASS: B8–B11, B15 |
| Host leaves / host crashes in the lobby → takeover | ENet `host_leave`, `host_crash` pairs | PASS | PASS in a match (B10, B11) |
| Batches 01–03 (sessions, gameplay, objects, voice, admin, vote, acoustics, settings, map, course) | ENet regression | PASS | Batch 03 approved; carried H3–H5 PASS (B13–B15) |
| EOS sign-in (incl. forced timeout → late answer), lobbies, epoch-1 socket, recovery attributes, P2P cleanup, browser, voice room, certificate check | real EOS, one identity | PASS | laptop sign-in B18 not reported |
| Two EOS identities: promotion after a crash, P2P on the new host socket, voice after recovery | — | NOT RUN (needs two identities) | PASS (owner, desktop + laptop; crash recovery about 10 s) |
| Input gating, menus | windowed `input_gate_probe` | PASS | Part A not reported |
| Player panel layout, F3 | screenshots (3) | checked | A3, A4 not reported (F3 → Batch 06) |
| Developer keys F8/F9 through the input path; none without `--dev-tools` (closure) | ENet `devkeys` pair; `session_ui`, `session_private` | PASS | F8 not activated by the owner (A5, B4 → Batch 06) |
| Three or more players | — | NOT RUN | Deferred to Batch 06 (Part C) |

## Completion report (before the human playtest; see Closure)
- **Done:** Tasks 01–49 on `MFT-04-PG`: late joining with authoritative state, 3-minute reservations and reconnection (also after a restart: Rejoin), kick exclusion, voluntary host transfer, graceful handover, automatic crash migration with authority epochs and split-brain step-down, state snapshots (players, ball, doors, lights, moderation, admin), browser/lobby/panel/F3 updates, developer test tools, sign-in timeout retries, Batch 03 records, docs, playtest checklist, version 0.0.4 / protocol 4, export and prerelease.
- **Automated:** unit 33/33; ENet regression 27/27 PASS (after the two fixes in Task 45); real EOS with one identity PASS (sign-in incl. forced timeout, lobby/epoch socket/attributes, P2P, browser, voice room, certificate check); windowed input checks 0 failures; exported exe EOS sign-in PASS.
- **Not tested (HUMAN TEST REQUIRED):** everything with two EOS identities — real late join, reconnect, host transfer and crash migration over EOS, P2P to the new host, voice after recovery, the laptop's sign-in behaviour, carried Batch 03 checks (PLAYTEST.md Parts A and B). Three or more players: deferred to Batch 06 (Part C).
- **Known limits:** successor by join order (EOS lobby owner), not measured latency (D1); host-loss detection up to ~12 s, crash migration ~22 s on ENet; after a crash, the old host's unsent changes are lost (D6).
- **Decisions without owner guidance:** D1–D10 above.
- **External setup:** none beyond Batch 03 (same EOS product; the restricted client values are packed in `MFT.pck`).
- Stopped at the batch boundary: no pull request, no merge, no Batch 05 branch.

## Closure (owner brief "Batch 04 Human Approval and Final Closure", 2026-12-04)
- [x] C01 — Human validation recorded: real EOS, desktop + laptop, two identities (PLAYTEST.md "Results"). Batch 04 approved; no confirmed gameplay bugs.
- [x] C02 — F8 developer key investigated: No reproducible defect. F8 is handled by `DevTools` (`ui/dev_tools.gd`), which exists only when the game starts with `-- --dev-tools` (the flag after `--`), and acts only on a **client** in a session that is not already recovering (on the host it shows "DEV: interruption needs a client in a session."). Automated checks (2026-12-04): new ENet pair `devkeys` (`host_devkeys` + `client_devkeys`, full app + `--dev-tools`) presses the real keys through `Input.parse_input_event`: client F8 → reconnecting → reconnected; host F8 → refused with the notice; host F9 → simulated crash, rejoin record kept, the client takes over at epoch 1: PASS. `session_ui` and `session_private` now also check that no developer keys exist without `--dev-tools`: PASS. Exported v0.0.4 exe started from Windows PowerShell 5.1 with `.\MFT.exe -- --dev-tools`: log "Development test tools enabled" (PowerShell passes `--` through unchanged); with the flag before `--` (`MFT.exe --dev-tools`) or from a double-click/shortcut the tools stay off. Likely causes (unconfirmed; the playtest setup is not observable here): the game was started without `-- --dev-tools`, F8 was pressed on the host, or the laptop's F8 is a hardware key (Fn+F8). How to confirm next time: F3 shows a `Dev tools: ON` line and the log contains `[dev] Development test tools enabled`.
- [x] C03 — Outstanding human checks carried to Batch 06, not marked human-tested: B4 (reconnection after a temporary interruption without restarting), B5 (reserved reconnection with late joining disabled), A5 (voice chat setup / certificate repair dialogs), A4 (F3), Part C (three or more players, group recovery).
- [x] C04 — Host selection: join order accepted (D12); connection-quality selection carried to Batch 06 (recovery.md "Host selection").
- [x] C05 — Held objects: current behaviour accepted; customization note for future games (recovery.md "Held objects in future games"). No inventory or equipment mechanics.
- [x] C06 — Technical limits accepted: about 20 s migration budget (human crash test about 10 s), synchronized freeze kept; no network, firewall, router or certificate changes.
- [x] C07 — Documents: this file, PLAYTEST.md, recovery.md, testing_diagnostics.md, administration.md, communication.md, networking.md, CLAUDE.md roadmap (Batch 04 completed and human-approved; Batch 06 carry-overs). `tests/run_regression.sh` gains the `devkeys` pair.
- [x] C08 — Tests run for the closure (only what changed): `devkeys` pair PASS; `session_ui` and `session_private` pairs PASS; exported exe dev-tools flag check PASS. No implementation change, so no full regression and no new export (release stays `v0.0.4-batch04-playtest`).
- [x] C09 — Pull request and merge: see the final closure report (the merge commit cannot be recorded on the branch before merging).

### Confirmed defects
None from the human playtest.

### Technical uncertainties (not defects; Batch 06)
- Why F8 could not be activated (C02): not reproduced; probable launch-option or keyboard cause.
- Laptop EOS sign-in timeouts: mitigated by automatic retries (Task 39); no laptop observation or log from this playtest; cause unconfirmed (networking.md).
- EOS host promotion and recovery time: one human measurement (about 10 s); behaviour with three or more players, consecutive migrations and reconnection during a migration unmeasured.
- Successor by join order instead of measured latency (D1, D12).
- The owner's Wi-Fi sometimes drops during ordinary gaming; not investigated (out of scope); recovery is designed for such interruptions.
