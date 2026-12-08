# Match lifecycle

Actual implementation. Intended rules: GAME.md §3 (session flow) and §§4–6, BALANCE.md §2. The lobby's match configuration (PBZ-177) and the match phases (PBZ-051); respawn, the ten-map results, continuation/endless are added by their roadmap tasks (M04).

## Lobby match configuration (PBZ-177)

**Purpose:** the host chooses, per lobby, team or free-for-all play, optional shared team income and the map rotation (GAME.md §3 step 2). The choice is host-owned state, replicated to every client, carried through host transfer and migration, and locked while a match runs. Capacity is 2–8 and a match needs at least two connected players; a development-only solo override lets one developer test alone.

**Files:**
| File | Content |
| --- | --- |
| `game/match/match_options.gd` (`MatchOptions`, RefCounted) | Plain options: `mode` (`Mode.TEAMS` = 0, `Mode.FFA` = 1), `shared_income`, `rotation` (`Rotation.RANDOM` = 0), `dev_solo`; `normalized()`, `to_wire()` (`{m, si, ro, ds}`), static `validate()`/`from_wire()`, `equals()`, `describe()` |
| `game/match/match_setup.gd` (autoload `MatchSetup`, a `GameSystem`) | The lobby's current `options`; `host_set_options()`; start check; Team/FFA applied to Groups; section `match_setup` |

**Options and rules:**
- Defaults: Teams, individual income, random seeds, no solo start.
- `normalized()`: free-for-all has no teams and therefore no shared income (`shared_income` forced off). The host stores and replicates only normalized options; clients normalize again on receipt.
- Map rotation offers only "Random seeds" until the seed library adds custom and mixed rotations (PBZ-092 extends `Rotation`; values are appended, never renumbered).
- Shared income is stored and shown now; the wallets that apply it (BALANCE.md §10.2) come with M04 (PBZ-090) and read `MatchSetup.options.shared_income`.
- `host_set_options(options)` (host only): refused for clients ("Only the host can change the match options."), outside the lobby (`MatchSetup.LOCKED`: "Match options cannot change while a match is running."), and for missing or invalid options. A real change logs `[match] Match options: …`, unreadies every player (`Session.clear_ready`: nobody starts under rules they did not ready for), applies Team/FFA to Groups and publishes. Returning to the lobby (administration.md) makes the options editable again.
- **Team/FFA → Groups:** `GroupConfig.session_teams_enabled` (static, −1 = project setting `teams/enabled`, 0 = off, 1 = on) overrides the project setting for the current session; the host then calls `Groups.host_reapply_config()`, which rebuilds the configuration, places players again (a team for everyone without one when teams are on) and sends configuration and tables to every client. In FFA `Groups.team_of()` is −1 for everyone, team selection, team chat and team columns disappear and `Groups.start_problem()` needs no team. Team assignments made before switching to FFA are kept and come back when the host switches back to Teams.
- **Start minimum:** `MatchSetup.start_problem()` is registered in `Session.start_checks` (sessions.md "Ready and start"): with fewer than `BalanceConfig.min_players` (2) connected players (away/reserved players do not count) the start is refused: "At least 2 players are needed to start the match." The lobby shows it as the start hint.
- **Development-only solo start:** allowed only when `Product.developer_mode()` (editor/debug run or `--dev-tools`) on the host and either the lobby option "Solo start (developer)" (`dev_solo`) or the user argument `--solo-start` (`MatchSetup.solo_cli`; automated probes set it directly). In a release build without `--dev-tools` the option has no effect and is not shown. `MatchSetup.developer_mode_override` exists for unit tests only.
- **Capacity:** the Host screen offers 2–8 (`BalanceConfig.min_players` to `Product.max_players()`); `Session.host_lobby()` clamps the requested capacity to that range.

**Authority and replication:** host-authoritative; clients never send options (no request RPC exists: the lobby controls are host-only). `GameSystem.publish()` replicates `to_wire()` (reliable, < 100 bytes) to every client and to peers that join later; clients validate (`MatchOptions.validate`: integer enums in range, boolean switches) and ignore malformed data with a `[state]` warning. Every peer computes `start_problem()`, but only the host's answer starts the match.

**Recovery:** StateSync section `match_setup` (version 1, session scope, depends on `session` and `groups`). Host transfer and migration: the new host adopts the captured options, reapplies Team/FFA after the groups section is restored and replicates them; clients ignore snapshot copies. Session end (main menu) resets the options and the session override (`GroupConfig.session_teams_enabled = −1`), so a new lobby starts with Teams.

**Interface:** lobby row "Match" (settings_ui.md "Lobby"): host-only mode selector (Teams / Free-for-all), "Shared team income" (disabled in FFA), developer-only "Solo start (developer)", and the rotation ("Map rotation: Random seeds"); clients see the host's choice as text (`MatchSetup.describe()`, e.g. "Teams · shared team income · Random seeds"). Controls are disabled while the match runs. F3 shows "Match options: …" and "(solo start allowed)" when the override is in effect.

**Tests:**
- Unit `test_match_options_wire` (defaults, FFA normalization, round trip, nine hostile wire forms refused, packet size, description) and `test_match_setup_host` (section order after groups; release build refuses one player even with the solo option; developer solo by option and by `--solo-start`; two players start; away players do not count; FFA unreadies everyone, turns teams off and needs no team; back to Teams places players again; locked during the match; snapshot restore only as host; malformed sections ignored; clients refused, replication applied, normalized and malformed data ignored; session end resets): PASS (PBZ-177, 62 unit tests, 0 failures).
- ENet e2e session pair (`run_pair.sh <godot> <dir> client --provider=enet`): lone host start refused; host sets FFA with shared income → normalized, teams off, host unreadied; client receives FFA and teams off, cannot change options; both ready and start in FFA; options locked on host and client during the match. Gameplay pair (`host_play:client_play --e2e-with-app`) and administration pair (return to lobby) re-run. Results: docs/run/STATUS.md "Focused tests".
- Automated solo probes (screenshot, input gate, performance, UI layout) start alone through `MatchSetup.solo_cli`.
- HUMAN TEST REQUIRED: lobby controls with mouse and controller; real EOS two-identity lobby with FFA.

**Decisions:** PBZ-177 — the options live in a `GameSystem` (one section, generic replication) instead of new session fields, so the session protocol is unchanged; FFA is a per-session override of the inherited Groups project setting rather than a second team system; any option change unreadies everyone; the solo override requires developer mode on the host, so a release build cannot start alone even if a modified client asks.

## Match phases (PBZ-051)

**Purpose (GAME.md §3, BALANCE.md §2, SES-01, SES-02):** the host runs every match through timed phases with round and cycle identities; every peer follows them, and players move, fire and score only in live play. There is no initial shop: a match starts straight into its first round.

**Files:**
| File | Content |
| --- | --- |
| `game/match/phase_machine.gd` (`PhaseMachine`, RefCounted) | Pure phase state and transitions on host milliseconds: `Phase` (NONE, LOADING, OVERVIEW, COUNTDOWN, COMBAT, RESULTS, SHOP, CYCLE_RESULTS, ENDLESS; appended only), `following()`, `duration_of()`, `enter`, `due`, `pause`/`resume`, `left_ms`, `capture`/`validate`/`restore` |
| `game/match/match_phases.gd` (autoload `MatchPhases`, a `GameSystem` after `MatchSetup`) | The session's machine: host transitions and timers, replication, recovery, gates, HUD text, developer test timings; section `match_phases` |

**Sequence (host):**
- A match load (Session LOADING: start or restart) begins a round: `GameState.host_begin_round()` (a restart, or a new match after a return to the lobby, begins a new cycle; the round serial stays monotonic for the session), phase LOADING.
- LOADING ends when the arena is ready on every peer (`MatchPhases.arena_ready`; for now Session ACTIVE, the inherited all-loaded barrier). PBZ-179 adds the per-round arena barrier and its timeout (`arena_load_timeout_seconds`).
- OVERVIEW (`overview_seconds`, 20 s; the cinematic itself is PBZ-052/M08) → COUNTDOWN (`start_countdown_seconds`, 3 s) → COMBAT (`round_seconds`, 180 s) → RESULTS (`results_seconds`, 8 s; a new key, Initial value, BALANCE.md §2) → SHOP (`shop_max_seconds`, 90 s; ready-up and purchases: PBZ-063 to PBZ-067) → LOADING of the next round.
- After the cycle's last map (`maps_per_cycle`, 10) RESULTS leads to CYCLE_RESULTS, which has no timer and waits for the host's choice (PBZ-068 to PBZ-070). An endless arena (PBZ-070, `PhaseMachine.endless`) runs its countdown into ENDLESS, also without a timer.
- Each timed phase's successor starts at its exact deadline (`ends_at`), so frame timing never stretches a round and a host hitch catches up (at most 16 transitions per frame, never an endless loop). A zero-length phase ends at once.
- Leaving COMBAT emits `round_ended(round_id)` (host): the round's authoritative end. Return to the lobby enters NONE.
- Ten maps from the configuration: 48 min 40 s with results (47 min 20 s without, as BALANCE.md §2 computes), nine shops, then the cycle results (unit test).

**Gates:**
- `MatchPhases.controls_live()` (every peer): COMBAT or ENDLESS, and always outside a session (offline tools). Otherwise the local character holds like the recovery freeze (`PlayerCharacter._physics_process`: no movement, firing, reload, gas refill or interaction; looking around stays free).
- Host: `fire_allowed(stamp)` refuses shots outside live play or stamped before it began: `ShotClock.Refusal.OUT_OF_ROUND` (code 12, "outside live play", equipment.md "Firing"); interaction requests are refused while the match holds.
- Host: remote players hold in place (`WorldSync.hold_problem`): during the first `HOLD_GRACE_MSEC` (1 s) of a hold the anchor follows their states (sent before they learnt of it), then a state more than `HOLD_TOLERANCE` (0.25 m) away is corrected back to the anchor itself (not to the last accepted state, which may lie within the tolerance: repeated forged moves cannot creep); a host teleport moves the anchor without a new grace.
- Combat ignores balls that resolve outside live play (`after_round`: no push, score or elimination) and, at `round_ended`, ends every chain, fall attribution and multi-kill run (combat.md).

**Authority and replication:** host-authoritative; clients send nothing. `publish()` replicates the wire form `{p phase, n serial, r round serial, m maps, x endless, d duration ms, s start and e end (host ms), l ms left, z paused}` (reliable, about 210 bytes, under 256: one unchunked message) at every change; clients validate it (`PhaseMachine.validate`: integer and boolean types, known phase, ranges, time left within the duration) and ignore older serials. The serial counts phase entries for the session (also across lobby returns). `phase_changed(phase, previous)` fires on every peer for each new phase. Clients show the timer through their host clock estimate (`left_ms()`; unknown until the first heartbeat ping).

**Recovery:** StateSync section `match_phases` (version 1, session scope, depends on `session` and `game_ids`).
- While a recovery freezes the session (host transfer, migration, restoring), the timer pauses on the host (`pause`/`resume`, published) and on each client, from that client's own estimate of the phase's end in its own clock (`_local_end`, kept while the host clock is known).
- A client that takes over (`_take_over`) continues the phase from its own estimate of the time left. It uses the captured value only if the capture is newer than its replica, and never an older capture. The timer stays paused until the freeze ends. A transfer or migration therefore neither restarts nor skips a phase; only the delay before the loss was detected counts against it.
- The new host's own clock replaces the old host's (`_adopt_clock`); the next replication gives every client the new deadline.
- Reconnecting clients receive the current phase with the other replicated state. Session end resets the machine.

**HUD and diagnostics:** placeholder top-centre line (`MatchPhases.hud_text()`, until PBZ-148): "Round 3 of 10 · starts in 0:17", "Round 3 of 10 · 2", "Round 3 of 10 · 2:41", "Round 3 of 10 · round over", "Shop · next round in 1:28", "Cycle complete". F3 "Match phase: combat #7 r3 · 141.2 s left · 10 maps" (and "test timings" when in effect). Log lines `[match] Round 1 of 10 begins (…)`, `Phase -> …`, `Round 1 ended (…)`.

**Developer test timings:** `MatchPhases.test_timings` = phase lengths in seconds by name (`overview`, `countdown`, `round`, `results`, `shop`) and `maps` per cycle, from the user arguments `--phase-seconds=<overview>,<countdown>,<round>,<results>,<shop>` (empty = configured) and `--cycle-maps=N` (1–100), or set directly by probes and the e2e runner. Effective only in developer mode on the host (`MatchSetup.developer_mode()`), so a release build always runs the configured timings. Every automated match role except the phase duel starts playing at once (overview 0, countdown 0, an hour-long round).

**Tests:**
- Unit `test_match_phases`: transitions; lengths from BalanceConfig and overrides; the ten-map timeline; due/pause/resume/zero-length/no-timer; wire round trip and 14 malformed forms refused; test timings from arguments; the hold check; gates (no movement or fire before live play, shots stamped before it refused); a ball resolving after the round's end counts nothing and the end clears chains and multi-kill runs; a new host continues with its own estimate, its freeze value, a newer capture, never an older one, and resumes.
- ENet duel `host_phases`/`client_phases` (regression `phases`, ENet only also `phases_impaired`), two maps with overview 3 s, countdown 1 s, round 4 s, results 1.5 s, shop 2 s:
  - the order loading, overview, countdown, combat, results, shop, loading, …, cycle results, with no initial shop;
  - every timed phase lasted exactly its length and was noticed within 0.1 s;
  - rounds 1 and 2 of cycle 0, and two authoritative ends;
  - the cycle results wait for the host's choice;
  - host and client cannot move or fire during the overview or after the round's end, and both move and fire in combat;
  - the client's forged move during the hold is corrected, and its forged shot in the countdown is refused (OUT_OF_ROUND);
  - the client saw the same phases with its timers within 0.3 s;
  - return to the lobby ends the match on both.
  Results: docs/run/STATUS.md "Focused tests".
- Recovery of a running phase across a real host change: unit-tested here; the M07 recovery tasks verify it end to end (with real players: HUMAN TEST REQUIRED).

**Decisions:** PBZ-051:
- One host-owned `GameSystem` with a pure machine, so phases recover like every other section.
- Deadlines in host time, chained exactly; timers pause while a host change freezes the session.
- Results get their own 8 s phase (BALANCE.md had no value: Initial).
- LOADING waits on a replaceable readiness check that PBZ-179 fills.
- Live-play gates on the owner and the host: the owner for responsiveness, the host so a modified client gains nothing.
