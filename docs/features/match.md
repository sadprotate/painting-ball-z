# Match lifecycle

Actual implementation. Intended rules: GAME.md §3 (session flow) and §§4–6, BALANCE.md §2. The lobby's match configuration (PBZ-177), the match phases (PBZ-051), the per-round arena lifecycle (PBZ-179), death and respawn (PBZ-053), the new life's refill and reset (PBZ-054), spawn protection (PBZ-055), the scoring ledgers (PBZ-056), the power aura and bounty (PBZ-058), the round settlement (PBZ-059), the cycle results (PBZ-068), continuation (PBZ-069), the endless arena (PBZ-070) and the return to the lobby with fresh matches (PBZ-072); team switching during a match: groups.md "Team switching in a match" (PBZ-073).

## Lobby match configuration (PBZ-177)

**Purpose:** the host chooses, per lobby, team or free-for-all play, optional shared team income and the map rotation (GAME.md §3 step 2). The choice is host-owned state, replicated to every client, carried through host transfer and migration, and locked while a match runs. Capacity is 2–8 and a match needs at least two connected players; a development-only solo override lets one developer test alone.

**Files:**
| File | Content |
| --- | --- |
| `game/match/match_options.gd` (`MatchOptions`, RefCounted) | Plain options: `mode` (`Mode.TEAMS` = 0, `Mode.FFA` = 1), `shared_income`, `rotation` (`Rotation.RANDOM` = 0, `Rotation.CUSTOM` = 1) with its `slots` (PBZ-092), `dev_solo`; `normalized()`, `set_rotation()`, `slot_for()`, `rotation_text()`, `to_wire()` (`{m, si, ro, ds, rs}`), static `validate()`/`from_wire()`, `equals()`, `describe()` |
| `game/match/match_setup.gd` (autoload `MatchSetup`, a `GameSystem`) | The lobby's current `options`; `host_set_options()`; start check; Team/FFA applied to Groups; section `match_setup` |

**Options and rules:**
- Defaults: Teams, individual income, random seeds, no solo start.
- `normalized()`: free-for-all has no teams and therefore no shared income (`shared_income` forced off). The host stores and replicates only normalized options; clients normalize again on receipt.
- Map rotation: random seeds, or a custom rotation of saved arenas whose empty slots are random maps (a mixed rotation; generation.md "Rotations (PBZ-092)"). A rotation without saved arenas normalizes to random. `Rotation` values are appended, never renumbered.
- Shared income is applied by `Economy` (PBZ-062, BALANCE.md §10.2; progression.md "Shared team income"), which reads `MatchSetup.options.shared_income`.
- `host_set_options(options)` (host only): refused for clients ("Only the host can change the match options."), outside the lobby (`MatchSetup.LOCKED`: "Match options cannot change while a match is running."), and for missing or invalid options. A real change logs `[match] Match options: …`, unreadies every player (`Session.clear_ready`: nobody starts under rules they did not ready for), applies Team/FFA to Groups and publishes. Returning to the lobby (administration.md) makes the options editable again.
- **Team/FFA → Groups:** `GroupConfig.session_teams_enabled` (static, −1 = project setting `teams/enabled`, 0 = off, 1 = on) overrides the project setting for the current session; the host then calls `Groups.host_reapply_config()`, which rebuilds the configuration, places players again (a team for everyone without one when teams are on) and sends configuration and tables to every client. In FFA `Groups.team_of()` is −1 for everyone, team selection, team chat and team columns disappear and `Groups.start_problem()` needs no team. Team assignments made before switching to FFA are kept and come back when the host switches back to Teams.
- **Start minimum:** `MatchSetup.start_problem()` is registered in `Session.start_checks` (sessions.md "Ready and start"): with fewer than `BalanceConfig.min_players` (2) connected players (away/reserved players do not count) the start is refused: "At least 2 players are needed to start the match." The lobby shows it as the start hint.
- **Development-only solo start:** allowed only when `Product.developer_mode()` (editor/debug run or `--dev-tools`) on the host and either the lobby option "Solo start (developer)" (`dev_solo`) or the user argument `--solo-start` (`MatchSetup.solo_cli`; automated probes set it directly). In a release build without `--dev-tools` the option has no effect and is not shown. `MatchSetup.developer_mode_override` exists for unit tests only.
- **Capacity:** the Host screen offers 2–8 (`BalanceConfig.min_players` to `Product.max_players()`); `Session.host_lobby()` clamps the requested capacity to that range.

**Authority and replication:** host-authoritative; clients never send options (no request RPC exists: the lobby controls are host-only). `GameSystem.publish()` replicates `to_wire()` (reliable; under 100 bytes without a rotation, 712 bytes with ten resolved arenas) to every client and to peers that join later; clients validate (`MatchOptions.validate`: integer enums in range, boolean switches, at most 10 rotation slots of valid descriptor bytes agreeing with the rotation kind) and ignore malformed data with a `[state]` warning. Every peer computes `start_problem()`, but only the host's answer starts the match.

**Recovery:** StateSync section `match_setup` (version 2 since PBZ-092 added the rotation slots, session scope, depends on `session` and `groups`). Host transfer and migration: the new host adopts the captured options, reapplies Team/FFA after the groups section is restored and replicates them; clients ignore snapshot copies. Session end (main menu) resets the options and the session override (`GroupConfig.session_teams_enabled = −1`), so a new lobby starts with Teams.

**Interface:** lobby row "Match" (settings_ui.md "Lobby"): host-only mode selector (Teams / Free-for-all), "Shared team income" (disabled in FFA), developer-only "Solo start (developer)", and the rotation ("Map rotation: Random seeds" or the custom rotation's text; the rotation is built in the seed library screen, PBZ-141); clients see the host's choice as text (`MatchSetup.describe()`, e.g. "Teams · shared team income · Random seeds"). Controls are disabled while the match runs. F3 shows "Match options: …" and "(solo start allowed)" when the override is in effect.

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
| `game/match/phase_machine.gd` (`PhaseMachine`, RefCounted) | Pure phase state and transitions on host milliseconds: `Phase` (NONE, LOADING, OVERVIEW, COUNTDOWN, COMBAT, RESULTS, SHOP, CYCLE_RESULTS, ENDLESS; appended only), `following()`, `duration_of()`, `enter`, `due`, `pause`/`resume`, `left_ms`, `capture`/`validate`/`restore`; PBZ-097: `elapsed_ms` and the stopwatch of a phase without a deadline (`hold`/`release`, `base_ms`, `began_at`) |
| `game/match/match_phases.gd` (autoload `MatchPhases`, a `GameSystem` after `MatchSetup`) | The session's machine: host transitions and timers, replication, recovery, gates, HUD text, developer test timings; section `match_phases` |

**Sequence (host):**
- A match launch (Session STARTING: start or restart) returns every player to the starting build (PBZ-052, progression.md "Equal start"); hoppers and tanks are full (equipment.md). Everyone starts with the same basic equipment and movement, and nothing can be bought before round one (the shop exists only between rounds).
- A match load (Session LOADING: start or restart) begins a round: `GameState.host_begin_round()` (a restart, or a new match after a return to the lobby, begins a new cycle; the round serial stays monotonic for the session), phase LOADING.
- LOADING ends when the round's arena is ready (`MatchPhases.arena_ready` = `MatchArena.barrier_passed`): the match load through the inherited all-loaded barrier (Session ACTIVE), every later round when every connected player has loaded its new arena or after `arena_load_timeout_seconds` ("Arena lifecycle (PBZ-179)").
- OVERVIEW (`overview_seconds`, 20 s; its cinematic, facts and seed controls: presentation.md "Round intro", PBZ-138) → COUNTDOWN (`start_countdown_seconds`, 3 s) → COMBAT (`round_seconds`, 180 s) → RESULTS (`results_seconds`, 8 s; a new key, Initial value, BALANCE.md §2) → SHOP (`shop_max_seconds`, 90 s; purchases PBZ-066; ends early once every connected player is ready: `host_end_shop()`, PBZ-067, progression.md "Shop phase and ready-up") → LOADING of the next round.
- After the cycle's last map (`maps_per_cycle`, 10) RESULTS leads to CYCLE_RESULTS, which has no timer and waits for the host's choice: another cycle through a shop (`host_continue()`, PBZ-069, "Continuation"), the endless arena (`host_endless()`, PBZ-070, "Endless arena") or the lobby. An endless arena (PBZ-070, `PhaseMachine.endless`) runs its countdown into ENDLESS, also without a timer.
- Each timed phase's successor starts at its exact deadline (`ends_at`), so frame timing never stretches a round and a host hitch catches up (at most 16 transitions per frame, never an endless loop). A zero-length phase ends at once.
- Leaving COMBAT emits `round_ended(round_id)` (host): the round's authoritative end. Return to the lobby enters NONE.
- Ten maps from the configuration: 48 min 40 s with results (47 min 20 s without, as BALANCE.md §2 computes), nine shops, then the cycle results (unit test).

**Gates:**
- `MatchPhases.controls_live()` (every peer): COMBAT or ENDLESS, and always outside a session (offline tools). Otherwise the local character holds like the recovery freeze (`PlayerCharacter._physics_process`: no movement, firing, reload, gas refill or interaction; looking around stays free).
- Host: `fire_allowed(stamp)` refuses shots outside live play or stamped before it began: `ShotClock.Refusal.OUT_OF_ROUND` (code 12, "outside live play", equipment.md "Firing"); interaction requests are refused while the match holds.
- Host: remote players hold in place (`WorldSync.hold_problem`): during the first `HOLD_GRACE_MSEC` (1 s) of a hold the anchor follows their states (sent before they learnt of it), then a state more than `HOLD_TOLERANCE` (0.25 m) away is corrected back to the anchor itself (not to the last accepted state, which may lie within the tolerance: repeated forged moves cannot creep); a host teleport moves the anchor without a new grace.
- Combat ignores balls that resolve outside live play (`after_round`: no push, score or elimination) and, at `round_ended`, ends every chain, fall attribution and multi-kill run (combat.md).

**Authority and replication:** host-authoritative; clients send nothing. `publish()` replicates the wire form `{p phase, n serial, r round serial, m maps, x endless, d duration ms, s start and e end (host ms), l ms left, z paused, a held stopwatch ms and b stopwatch base ms (PBZ-097)}` (reliable, under 256 bytes: one unchunked message) at every change; clients validate it (`PhaseMachine.validate`: integer and boolean types, known phase, ranges, time left within the duration) and ignore older serials. The serial counts phase entries for the session (also across lobby returns). `phase_changed(phase, previous)` fires on every peer for each new phase. Clients show the timer through their host clock estimate (`left_ms()`; unknown until the first heartbeat ping).

**Recovery:** StateSync section `match_phases` (version 1, session scope, depends on `session` and `game_ids`).
- While a recovery freezes the session (host transfer, migration, restoring), the timer pauses on the host (`pause`/`resume`, published) and on each client, from that client's own estimate of the phase's end in its own clock (`_local_end`, kept while the host clock is known).
- A client that takes over (`_take_over`) continues the phase from its own estimate of the time left. It uses the captured value only if the capture is newer than its replica, and never an older capture. The timer stays paused until the freeze ends. A transfer or migration therefore neither restarts nor skips a phase; only the delay before the loss was detected counts against it (PBZ-115: locally about 9.5 s for a killed host; a phase shorter than that ends on the clients' estimates and the new host continues with the next one; recovery.md "Phase timers, shop ready state and results").
- The new host's own clock replaces the old host's (`_adopt_clock`); the next replication gives every client the new deadline.
- PBZ-097: a phase without a deadline (ENDLESS) holds its stopwatch instead (`hold`/`release`, published): `base_ms` is the time it had run when it (re)started at `started_at`, `held_ms` its value while held. A client tracks the stopwatch's start in its own clock (`_local_start`) and holds its own estimate while frozen. A new host continues it from its own hold, else the capture, as the base of a stopwatch started on its own clock, so a host whose process clock is younger than the phase continues it too (stamps never go below 0). Shots are compared with `began_at()` (the start less the base).
- Reconnecting clients receive the current phase with the other replicated state. Session end resets the machine.

**HUD and diagnostics:** `MatchPhases.hud_text()` (the former top-centre line; since PBZ-130 the HUD's clock plate shows round, clock and phase, presentation.md "Match HUD"): "Round 3 of 10 · starts in 0:17", "Round 3 of 10 · 2", "Round 3 of 10 · 2:41", "Round 3 of 10 · round over", "Shop · next round in 1:28", "Cycle complete". F3 "Match phase: combat #7 r3 · 141.2 s left · 10 maps" (and "test timings" when in effect). Log lines `[match] Round 1 of 10 begins (…)`, `Phase -> …`, `Round 1 ended (…)`.

**Arena clock (PBZ-097, GEN-09):** `MatchPhases.arena_ms()` is the clock moving platforms and collapse bridges follow (generation.md "Moving platforms", "Breaking and collapsing bridges": schedules and the host's trigger times), the same on every peer within its host clock estimate:
- COMBAT and ENDLESS: the time the live phase has run (`elapsed_ms()`: the round's length less its time left, or the endless stopwatch), so it holds while a recovery freezes the session and a new host continues it;
- COUNTDOWN and OVERVIEW count up to 0 at the live start (minus the time left; the overview also minus the countdown's length), continuous unless a phase is cut short;
- other phases keep the last value (nobody moves then);
- outside a session: `offline_arena_ms`, advanced with physics time (probes and tools).

Each peer computes it; nothing extra is sent. A rider's state carries the arena time it was simulated against (movement.md "Moving platforms").

**Developer test timings:** `MatchPhases.test_timings` = phase lengths in seconds by name (`overview`, `countdown`, `round`, `results`, `shop`) and `maps` per cycle, plus the arena load timeout `arena` (PBZ-179), from the user arguments `--phase-seconds=<overview>,<countdown>,<round>,<results>,<shop>` (empty = configured), `--cycle-maps=N` (1–100) and `--arena-timeout=S`, or set directly by probes and the e2e runner. Effective only in developer mode on the host (`MatchSetup.developer_mode()`), so a release build always runs the configured timings. Every automated match role except the phase duel starts playing at once (overview 0, countdown 0, an hour-long round).

**Tests:**
- Unit `test_match_phases`: transitions; lengths from BalanceConfig and overrides; the ten-map timeline; due/pause/resume/zero-length/no-timer; wire round trip and 14 malformed forms refused; test timings from arguments; the hold check; gates (no movement or fire before live play, shots stamped before it refused); a ball resolving after the round's end counts nothing and the end clears chains and multi-kill runs; a new host continues with its own estimate, its freeze value, a newer capture, never an older one, and resumes. PBZ-097: elapsed time; the stopwatch holds while frozen, replicates, continues (also on a host clock younger than the phase: 90 s continued on a clock at 1 s); 8 malformed stopwatch forms refused; the arena clock in overview (−23 s), countdown (−3 s), combat, frozen, results (kept) and endless (held); a new host continues the endless stopwatch from its own hold, else the capture, and runs it again.
- ENet duel `host_phases`/`client_phases` (regression `phases`, ENet only also `phases_impaired`), two maps with overview 3 s, countdown 1 s, round 4 s, results 1.5 s, shop 20 s (ended early by both players' ready, PBZ-067):
  - the order loading, overview, countdown, combat, results, shop, loading, …, cycle results, with no initial shop;
  - PBZ-052: upgrades granted to both players in the lobby are gone at the first overview: the starting build and a full hopper on host and client;
  - every timed phase except the shop (ended early) lasted exactly its length and was noticed within 0.1 s;
  - rounds 1 and 2 of cycle 0, and two authoritative ends;
  - the cycle results wait for the host's choice;
  - host and client cannot move or fire during the overview or after the round's end, and both move and fire in combat;
  - the client's forged move during the hold is corrected, and its forged shot in the countdown is refused (OUT_OF_ROUND);
  - the client saw the same phases with its timers within 0.3 s;
  - return to the lobby ends the match on both.
  Results: docs/run/STATUS.md "Focused tests".
- Recovery of a running phase across real host changes: ENet group `phaserec` (PBZ-115; recovery.md): transfers in the overview, combat, shop and cycle results and a host crash at round 1's settlement; every peer sees each phase once, in order, each timed phase within 0.75 s of its length (within 20 ms through transfers). With real players: HUMAN TEST REQUIRED.

**Decisions:** PBZ-097:
- The arena clock is derived from the phase machine instead of a new replicated clock: it inherits the freeze, takeover and HUD handling of PBZ-051.
- ENDLESS gets a stopwatch with a base rather than a negative start stamp: stamps on the wire stay non-negative, and a young host clock is no special case. A unit check found the first version (start clamped at 0) restarting the clock on such a host.

**Decisions:** PBZ-051:
- One host-owned `GameSystem` with a pure machine, so phases recover like every other section.
- Deadlines in host time, chained exactly; timers pause while a host change freezes the session.
- Results get their own 8 s phase (BALANCE.md had no value: Initial).
- LOADING waits on a replaceable readiness check (MatchArena since PBZ-179).
- Live-play gates on the owner and the host: the owner for responsiveness, the host so a modified client gains nothing.

## Arena lifecycle (PBZ-179)

**Purpose (GAME.md §3, PROCEDURAL_GENERATION.md pre-round loading policy, SES-02, GEN-15, GEN-17, NET-06):** every round is played in its own arena; between rounds every peer replaces its match world without leaving the match, behind a load barrier with a timeout. Since PBZ-088 each arena is a generated one (the match scene is `GeneratedArena.SCENE`): the host gives it a generation descriptor and every peer builds it (generation.md "Arena instantiation and teardown"); with a hand-made match scene (the graybox fixture) each arena is a fresh instance of that scene.

**Files:**
| File | Content |
| --- | --- |
| `game/match/match_arena.gd` (autoload `MatchArena`, a `GameSystem` after `MatchPhases`) | The current arena, its load barrier and timeout, late loaders, placement at the spawns; section `match_arena` |
| `ui/app.gd` (`_load_world`, `_on_arena_requested`), e2e harness (`_build_world_without_app`) | World loaders: drop the match world, build the new arena through `ArenaLoader` (PBZ-088; verified against the host's resolution, PBZ-089), `MatchArena.report_loaded(serial)` |
| `net/world_sync.gd` | `world_changed`, `arena_tag`, `map_identity()`, the teleport carry, the in-play gates on movement states |

**Sequence:**
- Host: every LOADING phase creates the next arena: `serial` (monotonic for the session), the round serial, the scene, the match (`Session.match_id`) and, for generated arenas, the generation request (PBZ-088): a new random seed (`GenDescriptor.random_seed`; developer `--arena-seed=<seed>` or `MatchArena.test_seed`: that seed for the session's first arena and the next seeds for the later ones) for the connected players who are not away (2–8). The match load builds the current match's record (`match_arena()`), waiting for it when the match scene is generated. The match's first round (Session LOADING: start or restart) is `initial`: the match load builds it, its barrier is the inherited all-loaded barrier (Session ACTIVE), and then every connected player counts as loaded.
- Later rounds: the host publishes the new arena. Every peer emits `arena_replaced`, which resets projectiles in flight, hoppers and gas (full again), accuracy chains and fall attribution, and gives every player a new life on the host (combat.md, equipment.md). It then emits `arena_requested`: the world loader drops the match world (`WorldSync.detach_world`), builds the new one and calls `report_loaded(serial)`. A client tells the host (`_rpc_loaded`: reliable, rate-limited, serial validated, identity from the sender).
- Barrier (`barrier_passed`, host; `MatchPhases.arena_ready`): the host's own world first (it simulates the round), then every connected player who is not away. Otherwise the timeout `arena_load_timeout_seconds` (45 s, BALANCE.md §2; developer `--arena-timeout=S`) releases the round: the players still loading are recorded as `late` (warning log), and the round starts without them.
- A player whose world does not hold the current arena is not in play (`in_play`): the host ignores its movement states, and Combat neither hits nor pushes it. Its own PC sends no states until its world holds the arena (`world_current`). When it reports, it joins the round (`late_loads`, log) like a returning participant, never as a late join.
- Placement: once the host's world holds the arena, each loaded client is teleported once to its fixed spawn (`MatchWorld.assigned_spawn`). The new teleport sequence continues from the previous world's records (`WorldSync.carry_teleports`), so states sent from the old arena carry an older sequence and are ignored. Nothing of an old arena moves anyone in the new one, and the match hold anchors at the spawn. The host spawns itself through its own world load.
- PBZ-089 (generation.md "Descriptor replication and signature verification"):
  - the host's own generation resolves each generated arena (`host_resolved`: the resolved descriptor replaces the request in the record; a fallback is announced to everyone);
  - a seed the host cannot generate gets a new random seed in place, at most `MAX_REGENERATIONS` (3) times, then everyone returns to the lobby;
  - clients build their own result only when it equals the resolution, else the host's layout (one transfer);
  - every peer reports its loading stage to the host (`report_progress`).
- A failed load (`load_failed`):
  - on the host: everyone returns to the lobby with the error;
  - on a client: a notice and a reconnection that keeps its place, or, the second time for the same arena or during the match load, leaving with the error;
  - a hand-made match scene that cannot be loaded leaves the match (inherited App behaviour).
- Return to the lobby or the end of the session clears the local arena and its tag.

**Arena identity:** `WorldSync.map_identity()` is the scene path plus `#a<serial>` of the arena this peer's world holds; snapshot envelopes carry it as `map`. A late-join or reconnection snapshot of another arena is applied with its session scope only: the world comes from the joiner's own load. A host takeover whose handover snapshot names another arena continues the world from its own replica (log "World continues from this PC's replica …").

**Authority and replication:** host-authoritative.
- Wire form `{a serial, r round serial, s scene, i initial, l loaded users, d released, t late users, g descriptor bytes, m match, p loading stages}`:
  - `g` and `m` since PBZ-088; `p` (user id → `ArenaLoader.Stage`, generating to failed) since PBZ-089, section version 3;
  - `g` holds the request until the host resolves it, then the resolved descriptor.
- Size: loaded players are neither late nor loading, so the largest record (eight players late and still loading, a resolved descriptor) is 1008 bytes, one reliable message.
- Validation (`MatchArena.validate`): ranges, a `res://….tscn` scene, booleans, at most 64 valid user ids per list and in `p` with known stages, an empty or decodable descriptor of at most 128 bytes, a match id. Older serials are ignored.
- Client requests (PBZ-089), each with the identity taken from the sender and a rate limit:
  - `_rpc_progress(serial, stage)`;
  - `_rpc_layout_request(serial)`, answered by paced `_rpc_layout_chunk` chunks or `_rpc_layout_refused(serial, reason)`.

**Recovery:** section `match_arena` (SESSION, after `match_phases`).
- A new host continues the same arena with its own timeout window, and the players the previous host had marked loaded keep their places.
- The new host counts itself loaded if its world holds the arena; otherwise it loads the arena itself.
- Clients report their loaded arena again to a new host (`re_reports`), so a migration during loading resumes the same arena. PBZ-089: a client promoted while it loads resolves an unresolved request itself (the same descriptor), keeps a resolved one when its result matches, and otherwise replaces it with a new arena; a pending layout request goes to the new host.
- A reconnecting PC tags its world with the current arena as soon as it holds both (its world and the arena state, in either order), so the world sections of its recovery snapshot apply; a player who was still loading when it dropped is placed at its spawn when it returns.

**Diagnostics:**
- F3: "Arena: arena 3 (round 3, seed 0000-0000-0080C, resolved) · this PC ready · loaded 2 · waiting for Bob (receiving the layout) · released · 1 late · built from the host's layout · map generated_arena.tscn#a3" (a hand-made scene shows its file name instead of the seed; the host adds "layouts sent N · new seeds N").
- HUD phase line: "Round 3 of 10 · preparing the arena · waiting for Bob (generating)". PBZ-138: the loading screen covers the view meanwhile with every player's state and the timeout's countdown (presentation.md "Round intro").
- Logs: `[match] Arena N for round serial R: …`, `Loading arena N …`, the timeout warning, and "… loaded arena N late and joins the round."
- PBZ-089 logs:
  - `Arena N resolved by the host: <summary>.`;
  - the new-seed warning, the mismatch warning with both identities, and layout request, send, receive and refusal lines;
  - "<name> could not load arena N." on the host, and the client's failure with its action (reconnect or leave).

**Tests:**
- Unit `test_match_arena` covers:
  - the wire form, with 29 malformed forms refused (descriptor, match and loading stages included) and the largest record fitting one message;
  - `--arena-timeout`;
  - the barrier: it waits for the host, then for every connected player except the away one, until the timeout; it then releases the round with the late player out of play, and a late load joins;
  - a stale report is ignored;
  - the match load passes with the session barrier and replaces nothing;
  - a client ignores an older arena and reloads for a newer one;
  - a new host keeps the placed players and waits for its own world;
  - the lobby clears the tag.
- ENet duel `host_arena`/`client_arena` (regression `arena`, ENet only also `arena_impaired`): three maps with overview 1 s, countdown 0.5 s, round 3 s, results and shop 0.5 s, and a 2 s arena timeout. The client loads arena 2 3 s late. Pass:
  - arena 1 is the match load;
  - round 2 begins at the timeout (2.0 s after the request), with the client late and out of play;
  - the client then loads, is placed at its spawn, and moves and fires normally; the host's view of it stays within 0.5 m;
  - round 3 begins as soon as both have loaded (about 55 ms, no timeout);
  - three distinct worlds with the identities `…#a1`, `#a2`, `#a3` on both peers;
  - a new life per round for the client, and its hopper full again in each new arena;
  - no hold correction from old-arena states;
  - the lobby clears the arena.

  The impairment (`--net-impair`) delays movement messages only, not the reliable load reports. Since PBZ-088 it plays the graybox fixture (`--match-scene` set by the harness); generated arenas per round: the `gen` pair (generation.md "Arena instantiation and teardown").
- PBZ-089: units `test_arena_resolution` and `test_arena_verification`, ENet pairs `mis_gen` and `fail_gen` (a reconnection in arena 2 after a failed load; generation.md "Descriptor replication and signature verification").
- Not covered here: a slow load through the real App loader (the App path runs only for the match load in `gameplay_ui`, whose rounds last an hour); host changes in a later arena (the migration groups play in the first arena; PBZ-114's `genrec` crashes the host as arena 2 begins loading; the M07 recovery tasks cover the phases); a slow client PC over real EOS: HUMAN TEST REQUIRED.

**Decisions:** PBZ-179:
- One host-owned `GameSystem` beside the phase machine; MatchPhases only asks it whether LOADING may end.
- After the timeout the round starts without the late loaders instead of failing the match (bounded waits, PROCEDURAL_GENERATION.md); they join when ready, like returning participants.
- The host always waits for its own world, because it simulates the round.
- States from an old arena are rejected through the teleport sequence rather than a new wire field, so the movement packet format is unchanged.
- Envelopes carry the arena identity, so world state of another arena is never applied.

## Death and respawn (PBZ-053)

**Purpose (GAME.md §11, BALANCE.md §2, SES-04):** a death never removes a player from the round: it waits at its fixed spawn for the respawn countdown, then plays on with a new life.

**Files:** `game/match/respawns.gd` (autoload `Respawns`, a `GameSystem` after `MatchArena`; section `respawns`); hooks in `Combat._on_player_eliminated`, `WorldSync.eliminate`, `PlayerCharacter.set_respawning`, `Projectiles._record_poses`, `Markers.host_fire`, `MatchHud`.

**Sequence (host):**
- Every gameplay death (a direct elimination by hits or headshots, or an environmental one: the void, hazards later) goes through `WorldSync.eliminate`. It teleports the player to its fixed assigned spawn (`MatchWorld.assigned_spawn`: never another spawn, unlike technical recovery) with the death's reason.
- Combat ends the life (credit, chains, attribution, multi-kill run) and starts the countdown (`Respawns.host_begin`): `respawn_seconds` (3 s, BalanceConfig; developer `--respawn-seconds=S`, 0 = at once).
- At its end the host begins the next life (`Combat.begin_life`). The life begins at the respawn, so balls fired during the countdown are stale. Every peer emits `respawned`, and spawn protection begins (PBZ-055, "Spawn protection" below). The death already refilled hopper and gas and reset the charges (PBZ-054, "New life" below).

**While respawning (every peer, `Respawns.is_respawning`):**
- No control: the owner holds like the match hold (no movement, fire, reload, refill or interaction; looking around stays free). The host anchors its states at the spawn (`WorldSync.hold_problem`), refuses its shots (`ShotClock.Refusal.RESPAWNING`, code 13, "counting down to a respawn") and its interactions.
- Not a target: Projectiles records no pose for it (balls pass through: no hit, no push), and Combat treats it as absent.
- Not an obstacle: `PlayerCharacter.set_respawning` clears its collision layer and the contact code skips it, so other characters walk through it; the world still holds it.
- Not a scoring participant (objectives check it from M06).
- It cannot die again: `WorldSync.eliminate` refuses (`stats.respawning_deaths`).
- Presentation (PBZ-134, presentation.md "Animation and movement effects"): other peers see a paint burst and the stickman popping away where it died (`PlayerCharacter.death_position`, not for the void); the owner's first-person marker stays lowered during the countdown and rises at the new life.
- Its character blinks (`BLINK_HZ`, 6 Hz).
- The owner sees its spawn from the spawn's respawn view with its own character blinking there, a draining ring around "3", "2", "1" and then "GO!" (PBZ-139, presentation.md "Respawn and protection cues"). It never shows 0: a client's clock may reach the end a moment before the host's respawn arrives. `Respawns.hud_text()` gives the same count in words ("Respawning in 3" … "GO"; the e2e duels read it).
- PBZ-139: when the owner's hold begins, its jumps are full again (`PlayerCharacter.set_respawning`). A physics tick between the death's teleport and the countdown message could otherwise show one jump charge too few until the player landed after the respawn.

**Ends without a respawn:** a new arena (everyone begins a new life there), a match launch or restart, a return to the lobby, a departure from the roster. A reserved (away) player's countdown runs on and it respawns while away.

**Away (PBZ-116, NET-04):** `Respawns._present` also applies the away state at every roster change: a reserved player's character, where it froze, is hidden, no obstacle and no target on every peer (never the local player's own character) until the player is back (recovery.md "Reservation expiry, the away body and kick exclusions").

**Authority and replication:** host-authoritative; `{n serial, u {user: ms left}}` (reliable, at every change; the serial is monotonic for the session, so a restart's clearing is never older than the previous match's messages). Clients keep each end in their own clock; older messages are ignored.

**Recovery:** section `respawns` (SESSION, after `match_arena`).
- A new host keeps its own estimate of every countdown it followed, and takes a capture's entries only when the capture is newer than its replica.
- Nobody respawns while the session is frozen (a host change); overdue respawns happen as the freeze ends.
- Returning players receive the current countdowns with the other replicated state. A reconnection during a countdown restores it, with no extra protection: protection (PBZ-055) begins only at the respawn.

**Diagnostics:** F3 "Respawns: respawning: Bob 2.1 s · 4 respawns"; logs `[match] Bob respawns in 3.0 s at the assigned spawn.`, `Bob respawned (life 4).`; the refusal log "counting down to a respawn".

**Tests:**
- Unit `test_respawns`:
  - the wire form, with 10 malformed forms refused, and `--respawn-seconds`;
  - a death counts down with the same life, and the next life begins at the respawn; a zero countdown respawns at once;
  - a match launch, a departure and a new arena end countdowns;
  - nobody respawns while frozen;
  - a client follows and ignores older messages;
  - a new host keeps its own estimate, and an older capture adds nothing.

  The combat unit tests whose deaths respawn at once use the developer timing `respawn = 0`.
- ENet duel `host_respawn`/`client_respawn` (regression `respawn`, ENet only also `respawn_impaired`): the client dies in the void (environmental), then by five hits (direct). Each time:
  - it waits 3.0 s (3001–3008 ms measured on the host) at its fixed spawn (0.00 m) with the same life;
  - it blinks, and two balls fired through it neither hit nor push it;
  - the host stands inside it (0.00 m: no obstacle);
  - a second void death meanwhile is refused;
  - the next life begins at the respawn, with collision and visibility back, and the respawned client is hit again.

  The client is held (0 m, no shot), its forged shot is refused (code 13), its HUD reads 3, 2, 1, GO, and it moves again. The first run found the HUD briefly showing "0" (fixed, see above).
- Every other automated match role respawns at once (developer timing `respawn = 0`), so the combat duels keep their targets in play.
- Not covered here: the countdown across a host change or reconnection (M07 recovery tasks; unit-tested), and the feel of the blinking and HUD with real players: HUMAN TEST REQUIRED.

**Decisions:** PBZ-053:
- A separate host-owned `GameSystem` instead of Combat state: Combat stays transient, and countdowns must survive host changes.
- The life begins at the respawn, not at the death, so nothing fired during the countdown can count against the next life.
- Deaths go to the fixed assigned spawn even if another player stands there. A team switch never changes it (GAME.md §14: the spawn is kept until the next arena; spawns are assigned by roster order, not by team): PBZ-121's `teamswitch` run respawns the client at its unchanged spawn after four switches. The respawning character is no obstacle, and at the respawn the inherited contact push separates them.
- Countdowns are not paused by the match phases (a death just before the round's end counts down during the results; everyone is held then anyway).

## New life: refill and reset (PBZ-054)

**Purpose (GAME.md §7.2, §11, EQ-10, SES-04):** a player comes back from every death with a full hopper and gas tank, full dodge and jump charges and nothing left over from the previous life, while everything it bought stays.

**When:** at the death, as `WorldSync.eliminate` places the player at its fixed spawn (both the countdown and the developer instant respawn). The player then waits there held (Death and respawn above), so nothing changes before the respawn and control returns with everything full. The respawn itself sends no resource message: a shot fired the moment control returns can never race a refill (its stamp is always after the refill cut).

**What is renewed:**
- Hopper and gas full, a running reload ended (host `Markers.host_refill` on `player_eliminated`, with the refill cut: events stamped before it are refused `BEFORE_REFILL`; the owner gets its acknowledgement flagged as a refill; equipment.md).
- Dodge and jump charges full (owner `PlayerCharacter.reset_life` with the death's teleport, `WorldSync._apply_teleport`; host mirror `WorldSync.reset_life_record`: dodge pool full, jump charges full, air time 0). Without the host's reset, a player who died with spent dodges and dodged at once after its respawn was corrected: the mirror recovers one charge per dodge cooldown only (2 s), less than the countdown restores on the owner.
- No slide or bunny-hop window, a fresh trigger schedule (the next press fires at once), no CO2 vapour in view, no pending input (owner, `reset_life`). Velocity, carrying, crouch and the knockback burst were already reset by the teleport.
- Accuracy chains, attribution and the multi-kill run end at the death (Combat); the next life begins at the respawn (PBZ-053). Aura and bounty reset with PBZ-058.

**What stays:** the purchased build (`Builds`: upgrades, so the capacities, charges and rates of the new life are the build's), and later the wallet and round statistics (M04 tasks).

**Authority:** the host owns the hopper, gas and its mirror of the charges; the owner resets its own charges from the death's teleport, which the host sends with the elimination reason. Snapshots: `capture_player` now reports a full mirror (a new record or a death) as the build's charges instead of the proxy's stale value.

**Tests:**
- Unit `test_life_reset`: a reset fills dodge and jump charges of the purchased build (2 and 3), clears slide, bunny-hop window, vapour and pending input, restarts the trigger schedule and keeps the build; the reset host mirror pays two dodges at once (unpaid before) and has three jumps; no record, no change; a refill fills hopper and gas and ends a reload.
- ENet duel `host_respawn`/`client_respawn` (regression `respawn`, `respawn_impaired`): the client gets a build (two dodge and two jump charges, 2 s reload, larger tank), fires, starts a reload and spends both dodges; the host sees hopper and gas spent, the reload running and its mirror at 0 charges. After the void death, on the host: hopper and gas full, no reload, mirror at 2, build kept; on the client at its spawn: the same, with 2 dodge and 2 jump charges. Right after its respawn the client dodges twice: both paid by the host (mirror at 0, no correction), build kept.
- Not covered: the reset across a host change during the countdown (the new host's records start full; M07 recovery tasks), and the feel: HUMAN TEST REQUIRED.

**Decisions:** PBZ-054:
- Refill and reset at the death placement rather than at the end of the countdown: identical for the player (held meanwhile, everything full when control returns), robust for the developer instant respawn, and no resource message races the first shot after the respawn.
- The owner resets its charges on the death's teleport (which it always receives, reliably and in order with the position) rather than on the replicated respawn message, which the instant respawn does not send.

## Spawn protection (PBZ-055)

**Purpose (GAME.md §11, BALANCE.md §2, §4, §10, SES-05, SES-06):** a player who just respawned cannot be shot down or knocked away by others at once, and gives that up by firing.

**Files:** `game/match/respawns.gd` (`Respawns`: state, timers, replication, HUD text); hooks in `Combat` (`Outcome.PROTECTED`, `_on_impact`, `_environmental_death`), `PlayerCharacter.set_protected` (shell), `MatchHud` (line), `MatchPhases` (`--protection-seconds`).

**Rules (host-authoritative):**
- Every respawn (end of the countdown, or the developer instant respawn) begins `protection_seconds` (3 s, BalanceConfig; developer `--protection-seconds=S`, 0 = none) of protection. None during the countdown (the respawning rules apply there) and none at a round's start or after a reconnection.
- It ends at its expiry, the moment the host accepts a shot of the player (`Markers.shot_fired`: host-confirmed fire; a shot still in flight to the host does not protect it from an impact the host resolves first), at any death, at a new arena, launch or return to the lobby, and when the player leaves.
- It blocks only other players' effects:
  - their hits are `Combat.Outcome.PROTECTED` (`stats.protected_hits`): never counted for a chain, score or elimination; like every other non-enemy outcome they interrupt the shooter's own chain (as switching to that target would). Enemy, friendly and stale hits alike;
  - their impacts never push it (`stats.protected_impacts`), friendly boosts included. The ball still stops on it (it is a target, unlike a respawning player).
- Its own effects still apply (a self-hit pushes it, though firing ended the protection anyway), and environmental hazards still kill it: such a death is uncredited (`Combat._environmental_death`), and blocked hits never attribute.
- Until it ends the player neither scores nor contests an objective zone (objectives ask `Respawns.is_protected`, M06) and may collect loot (owner decision, GAME.md §11).
- A frozen session ends no protection until the freeze ends.

**Presentation (PBZ-139, presentation.md "Respawn and protection cues"):** other players see a shield around the character (`PlayerCharacter.set_protected`, `ProtectionShell`, `protection_shield.gdshader`), flickering in its last second and popping in sparkles when it ends (not at a death). The owner sees a badge above the crosshair, "PROTECTED 3", 2, 1 with a draining bar and "Firing ends it", and the screen's edges glow cyan. It never shows 0 and hides at once when the owner fires (predicted from `Markers.local_shot`; the host's confirmation follows within the round trip). `Respawns.protection_text()` gives the same line in words ("Protected 3").

**Authority and replication:** in the `respawns` message and section, `p {user: ms left}` beside the countdowns; clients keep each end in their own clock and follow every publication (start, early end, expiry). A new host keeps its own estimate and takes a newer capture's protections only for players its replica did not have.

**Reconnection:** a reconnection never grants protection: it begins only at a respawn. An away player's countdown runs on; it respawns and its protection begins and expires while it is away.

**Diagnostics:** F3 "Respawns: … protected: Ann 1.4 s · 4 respawns (protection ended by fire 1, expired 2, death 0)" and Combat's "protected N (impacts N)"; logs "X's spawn protection expired.", "X fired: spawn protection ended.".

**Tests:**
- Unit `test_protection`:
  - `--protection-seconds`;
  - it begins at the respawn, not during the countdown, and the player's own accepted shot ends it (another's does not);
  - it expires after its time, never while frozen;
  - a death ends it; an instant respawn protects too, a zero time gives none; a new arena ends it;
  - `outcome_of` gives PROTECTED for enemy, friendly and stale hits on a protected player, with self, gone and misses unchanged; a protected hit never counts and interrupts the shooter's chain;
  - an environmental death while protected is uncredited (credited once unprotected);
  - clients follow and ignore older messages; a new host keeps its own estimate;
  - the owner's line "Protected 3" hides at its own shot.

  `test_respawns` covers the new wire form (15 malformed forms refused).
- ENet duel `host_protect`/`client_protect` (regression `protect`, ENet only also `protect_impaired`; 1 s countdown, 3 s protection), in which the client dies in the void four times:
  - after the first respawn, five hits of the host land on it: all blocked (no count, no chain, no push, no elimination; it never moved on either side);
  - the protection expires after 3 s, then one hit counts and pushes;
  - the next void death is credited to the host;
  - after the second respawn the client fires at once: its line hides at once and the protection ends early on the host; a hit lands again;
  - after the third respawn, two hits are blocked and a void death during the protection is uncredited and ends it.

  The client's line read "Protected 3", 2, 1.
- Not covered here: protection across a host change or reconnection (M07 recovery tasks; unit-tested), objectives and loot (M06), and the readability of the shell and line with real players: HUMAN TEST REQUIRED.

**Decisions:** PBZ-055:
- Protection lives in `Respawns` (one section with the countdowns), not a new system: it begins exactly at the respawn and shares its replication and recovery.
- A protected target still stops the ball (it is a target; the shell shows why nothing happens), unlike a respawning player.
- A hit on a protected player interrupts the shooter's chain like every other non-counting outcome.
- Firing ends protection at the host's acceptance (GAME.md: "protection ends on host-confirmed fire"); the owner's line hides at once by prediction.
- BALANCE.md §10's objective policy had said protected players could not collect loot. Reconciled to the confirmed owner decision of GAME.md §11 and BALANCE.md §4: they may.

## Scoring ledgers (PBZ-056)

**Purpose (GAME.md §6, §15, BALANCE.md §7, SCORE-01, SES-02):** the authoritative points and statistics of every player and team, for the current round (which decides the map winner, PBZ-059) and for the whole cycle (the cycle scoreboard and its tiebreaker, PBZ-068).

**Files:** `game/match/score_ledger.gd` (`ScoreLedger` autoload, a GameSystem after `Respawns`); placeholder HUD line in `MatchHud`; F3 line "Score:".

**Sources (host):**
- `Combat.scored` (PBZ-050): one score event per authoritative outcome (enemy hit, direct elimination, credited environmental elimination), carrying its parts and points; PBZ-106: objective events (occupied seconds; PBZ-108: removals) enter the same stream through `Combat.host_objective_event` (objectives.md).
- `Combat.eliminated`: every gameplay death, credited or not.

**Rules (host-authoritative):**
- Exactly once: score events carry monotonic GameState event ids; the ledger applies only ids above the last one it applied (a duplicate or older event is refused, `stats.duplicates`), deaths likewise by their elimination event id. A new host continues above both (GameState adds its takeover gap).
- An event counts only for the round it was emitted in (`round`; otherwise `stats.other_round`). A new round's LOADING clears the round values; the round rows stay readable through RESULTS and SHOP. A new cycle (GameState cycle: a restart; continuation, PBZ-069) clears every row.
- Points go to the actor's rows and to the team the actor belongs to at that moment (`Groups.team_of`; none in free-for-all). Points earned stay with that team after a switch (GAME.md §14; team switching itself is PBZ-073).
- Statistics per player, for the round and the cycle (`ScoreLedger.Stat`): points; enemy hits; headshots (hits with a headshot bonus); kills (direct eliminations); ring-outs (credited environmental eliminations); objective removals; deaths (every gameplay death); objective points; multi-kill bonuses (double or triple kill); best streak (most eliminations within one life) and the current life's streak (round only; a death or a new round ends it); PBZ-058: the best aura tier reached (`host_note_aura`, for the final awards).
- All values are non-negative and saturate at 2^31 - 1.
- A player who leaves the roster loses its rows (an away, reserved player keeps them); its team keeps the points.
- PBZ-059: the map wins of the cycle (`Stat.MAP_WINS`; the round value is 1 for the round's winners) and, per team, the cycle's map wins (below, "Round settlement and ties").
- Not here: rewards and money (PBZ-060 onwards), the cycle scoreboard (PBZ-068), aura (PBZ-058).

**Queries (every peer):** `stat(user, Stat, whole_cycle)`, `points(user, whole_cycle)`, `team_points(team, whole_cycle)`, `team_wins(team)`, `standings(whole_cycle)` (most points first; equal points by user id, a display order only), PBZ-059: `is_frozen()`, `round_winners()`, `cycle_winners()`, `result_text()`; `hud_text()`, `describe()`.

**Authority and replication:** GameSystem, reliable, at most every 250 ms while events arrive (`PUBLISH_INTERVAL_MS`), at once when a round is settled, also to returning players. Wire form: `{h PackedInt64Array [serial, round, cycle, last event, last death, settled round, result], u PackedStringArray users, s PackedByteArray (unsigned LEB128, per user the 14 round values then the 14 cycle values; PBZ-140: the loot statistic), t PackedInt32Array [team, round points, cycle points, cycle map wins]*}` (section version 4 since PBZ-140); eight players with 32-character ids and ten teams encode to 1088 bytes (under one EOS packet with the RPC header, 18 bytes to spare since PBZ-140's loot statistic: later tables, such as the extended-session totals of PBZ-069, belong in their own section). Validation refuses a wrong header, out-of-range values, duplicate or malformed ids, truncated, over-long or trailing varints and malformed team entries. Clients ignore an older publication and follow a new host from its first one.

**Recovery:** StateSync section `score_ledger` (SESSION, after `game_ids` and `match_phases`). A new host keeps its own replica (every publication carries the whole tables) unless the captured one is newer, and never re-applies an event or a death (it keeps the higher of both last ids). PBZ-059: it never settles a round twice, and settles a round its replica saw end (RESULTS or later) without the previous host's settlement (`stats.late_settlements`).

**Presentation (the former placeholder, replaced by the arcade HUD, PBZ-130, the scoreboard, PBZ-128, and the results screens, PBZ-140):** the owner's line at the top right, "Score 12 · Team 30" (team play) or "Score 12" (`ScoreLedger.hud_text()`), hidden outside a match; PBZ-059: once the round is settled a second line with its result ("Blue Team wins the map", "Ann wins the map", "Draw: no map winner").

**Diagnostics:** F3 "Score: round 3 (cycle 0, live) · Ann 42/97 (k 2, r 1, hs 3, d 1, w 1), … · teams 0: 42/97 w 1, … · events N, points N, duplicates N, other round N, after end N, deaths N" (round/cycle points, cycle map wins; "live" or the settled result).

**Tests:**
- Unit `test_score_ledger`: points and statistics from the events (hits, headshots, kills, ring-outs, multi-kills, streak, objective points and removals); team points from the actor's team at the event's time; an event and a death count once (older ids refused); another round's event and malformed events refused; standings; a new round clears the round values while the cycle keeps its totals, a new cycle everything; a departed player's rows go while its team keeps the points; capture validation (also after encoding), 15 malformed forms refused, varint codec bounds; 1056 bytes for eight players and ten teams (PBZ-059); a client follows and ignores older messages and follows a new host; a new host keeps its replica unless the capture is newer and never re-applies events; Combat's five-hit chain feeds it (points equal Combat's, one kill and one death).
- ENet chains duel (`host_chains`/`client_chains`, regression `chains`, ENet only also `chains_impaired`): at the end the host's ledger equals the points, hits, headshots, kills and deaths of all its score events and announced eliminations (host 120, client 102 points, in team play), and the client's replicated tables equal the host's.
- Not covered here: recovery of the ledger across a host change or reconnection in a live session (M07, PBZ-113; unit-tested), team play in an e2e session, and the readability of the line: HUMAN TEST REQUIRED.

**Decisions:** PBZ-056:
- One ledger for players and teams, with round and cycle values side by side: the round decides the map, the cycle the scoreboard and tiebreaker; nothing has to be summed again at the cycle's end.
- Team points are credited at the event's time rather than derived from current members, so a team switch never moves earned points (GAME.md §14).
- Compact varint rows keep the full tables in one EOS packet, so every publication is complete and a new host can always keep its own replica.
- Publication is limited to four per second while events arrive: the scoreboard and HUD need no per-hit update, and an eight-player firefight would otherwise send a full table per hit.
- A departed player's rows are dropped (bounded tables; its team keeps its points).

## Round settlement and ties (PBZ-059)

**Purpose (GAME.md §3 step 7, §17 "Round/cycle ties", BALANCE.md §10.3, SES-03, CMB-19):** the round's scores freeze at its authoritative end and decide the map once; the cycle's winner follows from the map wins, then the points. Exact ties are draws (rounds) or shared (cycles); no sudden death and no extra round.

**Files:** `game/match/score_ledger.gd` (`ScoreLedger.host_settle_round`, `leaders`, `cycle_winners`, `round_winners`, `result_text`).

**Rules (host):**
- `MatchPhases.round_ended` (the COMBAT timer, PBZ-051) settles the round exactly once (`settled_round`; a second settlement or another round's end is refused, `stats.duplicate_settlements`). From then on the round is frozen (`is_frozen()`): a score event, a death or an aura note of that round is refused (`stats.after_end`); Combat already ignores outcomes after the end.
- Free-for-all: the player with the single highest round score among the players in the roster (away, reserved players included; a missing row is 0) wins the map (`result == RESULT_PLAYER`; that player's `Stat.MAP_WINS` round value is 1, cycle value +1).
- Team play: the team with the single highest round team score among the teams with points or members wins the map (`result` = the team index; the team's map wins +1); its members at the round's end receive the personal map win (a player who switched to it during the round included, one who left it excluded; GAME.md §14). A winning team with no member left still counts its win.
- An exact tie for the highest score (0 to 0 included) is a draw (`RESULT_DRAW`): no map win for anyone; rewards then pay participation only (PBZ-060).
- PBZ-060: the settlement emits `round_settled(round_id)` (host), from which `Economy` pays the round's rewards once (progression.md "Wallets and round rewards").
- PBZ-062: every applied score event emits `event_recorded(event, team)` (host; the actor's team at that moment, -1 without one), from which `Economy` keeps fighter points per team for shared income (progression.md "Shared team income").
- Cycle (`cycle_winners()`): most map wins, then most cycle points; an exact tie on both is shared (`by` = "wins", "points" or "shared"; several teams or players). The cycle scoreboard presents it, finalized once after the last map ("Cycle results (PBZ-068)"); continuation (PBZ-069) keeps finalized cycles.
- `leaders(scores)` is the one comparison: score lists compared in order, every key equal at the top returned, sorted (deterministic).

**Authority and replication:** in the ledger's section (header: settled round and result; map wins in the player rows and team rows), published at once when settled. Clients only display it.

**Recovery:** a new host never settles a round twice; if its replica shows the round ended (RESULTS, SHOP or CYCLE_RESULTS of the ledger's round) but not settled (the previous host's settlement publication lost), it settles it from its replica (`stats.late_settlements`; PBZ-113: once the peer is the host, `GameSystem._after_takeover`); a host change during COMBAT lets the new host's own timer end and settle the round. PBZ-115 (`phaserec`): a host crash one frame after the settlement and payment leaves the round settled and paid once on the new host, and a transfer at the cycle results neither finalizes again nor blocks the continuation. PBZ-120: the settlement is sent at once, with every event recorded until then, before `round_settled` (the payment and CycleResults' finalization follow it on the same reliable channel), so a peer never holds a result without its settlement; a host killed in the settlement's frame leaves the round settled, paid and finalized once (recovery.md "Settlement, loot and deaths across host crashes").

**Presentation:** the round results screen during the results phase (PBZ-140, `RoundResultsPanel`, presentation.md "Results screens and final awards"); the second HUD line with `result_text()` while frozen; F3 "Score:" shows the result or "live" and the map wins.

**Tests:**
- Unit `test_round_settlement`: leaders compare in order, share exact ties, sorted; free-for-all winner; after the freeze a later event, death and aura note refused; settled once, another round's end refused; a new round is live again while the cycle keeps the map win; exact ties 4 to 4 and 0 to 0 to 0 are draws; cycle winner by points, then by wins, an exact cycle tie shared; team play: the higher team wins and its members at the end (a switched player too) get the map win; a team tie is a draw; cycle by team wins then points; `MatchPhases.round_ended` settles; the header replicates (8 malformed forms refused); a client follows; a new host settles a round its replica saw end unsettled, once.
- ENet phases duel (`host_phases`/`client_phases`, regression `phases` and `phases_impaired`): round 1 (a decisive test-fixture score for the client) goes to the client's side, round 2 (the same score for both) is a draw, each settled once at its end by the tie rule applied to the frozen scores, an event after the end refused, the cycle leader by map wins; the client receives each settlement as the host made it and its HUD shows the result.
- Not covered: free-for-all and team ties in a real session with real combat, and the readability of the result line: HUMAN TEST REQUIRED (results screens: presentation.md, PBZ-140).

**Decisions:** PBZ-059:
- The result lives in the ledger (the frozen round values are the evidence); no separate results system. Map wins are a ledger statistic so the scoreboard, rewards and awards read one table.
- A team's personal map wins go to its members at the round's end, as the winner bonus does (GAME.md §14); the team's own win counts even without members.
- Free-for-all candidates are the roster's players, so a player without points is part of a 0 to 0 draw.

## Cycle results (PBZ-068)

**Purpose (GAME.md §3 steps 9-10, §15 "Final scoreboard", §17 "Round/cycle ties", BALANCE.md §10.3, SES-07):** after the cycle's last map the cycle's result is finalized once and shown as the cycle scoreboard: placements by maps won with cumulative points as the tiebreaker, an exact tie on both shared, each player's statistics, and session totals kept separately for continued play.

**Files:** `game/match/cycle_results.gd` (autoload `CycleResults`, a `GameSystem` after `ScoreLedger`; section `cycle_results`).

**Rules (host):**
- Finalization: at the settlement of the cycle's last map (`ScoreLedger.round_settled` for the round whose `round_in_cycle` is the last of `MatchPhases.machine.maps`, `maps_per_cycle` from the configuration, never in endless play), once, keyed by that round's serial (`last_round`); a repeated settlement or check counts `stats.duplicates`.
- The record: every player in the roster (away, reserved ones included) and everyone with a ledger row, with its team at that moment and all `ScoreLedger.STATS` cycle values (points, hits, headshots, kills, ring-outs, removals, deaths, objective points, multi-kills, best streak, best aura, map wins); in team play each team's map wins and cycle points (teams with points or members); the winners and how they were decided from `ScoreLedger.cycle_winners()` (most map wins, then most cycle points, an exact tie on both shared: `by` 0 wins, 1 points, 2 shared). Each map was already won by its highest score, a draw by nobody (PBZ-059).
- Final: the record never changes afterwards; a player leaving during the cycle results keeps its line ("Departed player") and the winners stay. It stays until the next cycle is finalized (PBZ-069 continuation), so later play never alters a finalized cycle.
- Session totals: each finalized cycle adds, per player, cycles finalized, cycles won (alone, shared or as a member of a winning team at its end), map wins and points; per team, cycles won, map wins and points (saturating at 2^31 - 1). Shown separately from the cycle (after more than one cycle).
- A match launch (Session STARTING) clears the record and the totals: no results carried into a new match or outside the session.
- Order: `order()` / `team_order()` by map wins, then points (within an exact tie, by name for display); `placement()` / `team_placement()` share a placement on an exact tie.

**Authority and replication:** host-owned, published at once at finalization (`{h [serial, finalized, cycle, last round, by, team play, record teams, total teams], u users, r record indices, s LEB128 record rows, w winners, t LEB128 team rows, x LEB128 totals, y LEB128 team totals}`; validated: header consistency, unique plausible users at most `HARD_MAX_PLAYERS`, record indices, winners known, at most ten unique teams with non-negative values, team rows only in team play, value counts). 1004 bytes for eight players and ten teams with large values (988 before PBZ-140's loot statistic), inside the 1106-byte budget. Clients only display it.

**Recovery:** section `cycle_results` (session scope, after `session`, `game_ids`, `match_phases`, `score_ledger`). A new host keeps its replica unless the capture is newer; if the restored ledger holds the last map settled but this cycle is not finalized (the previous host's publication was lost), it finalizes it from the ledger, once (`stats.late`; PBZ-113: once the peer is the host, after the ledger's late settlement). Reconnecting clients receive it with the other sections.

**Presentation:** PBZ-140: the final results screen with the awards and the host's choice (`FinalResultsPanel`, `FinalAwards`, presentation.md "Results screens and final awards"). `hud_text()` keeps the same results in words: "Cycle 1 complete · Ann wins the cycle with 6 map wins", one line per placement ("1. Blue Team · 6 map wins · 340 points"), the local player's line (map wins, points, kills, headshots) and, after more than one cycle, "Session (2 cycles): …". F3 "Cycle results: cycles 1 · cycle 1 (round serial 10): … · late 0, duplicates 0". Log `[match] Cycle 1 finalized: …`. The awards are computed from the record on every peer (PBZ-140). PBZ-140: the record holds the ledger's loot statistic too (`RECORD` = 1 + 14 values; section version 2).

**Tests:**
- Unit `test_cycle_results`: a complete ten-map free-for-all cycle with mixed results (4, 4 and 1 map wins and a 0-0-0 draw): nothing finalized before the tenth settlement, then once; the record equals the ledger's cycle statistics; the tie on wins goes to the most cumulative points (placements 1, 2, 3, result text); a repeated settlement never finalizes again; totals added once; a departing player keeps its line; replication; a new host keeps the finalized cycle and one whose replica missed it finalizes it once; an exact tie on wins and points shared with a shared placement; team play over a two-map cycle (team order, placements, members as winners, team and player totals); a match launch clears everything; endless play never finalizes; 16 malformed forms refused; 988 bytes.
- ENet phases duel (regression `phases`, `phases_impaired`, two-map cycle): the host's and the client's finalized cycle agree with the ledger's cycle leader (round 1 to the client's side, round 2 a draw) and the client's scoreboard shows the result.
- A full ten-map cycle in real time, the scoreboard's readability and team ties with real players: HUMAN TEST REQUIRED (TESTING.md stage 2; the final ten-round regression runs at delivery).

**Decisions:** PBZ-068:
- A separate system holds finalized results: the ledger's cycle rows restart with the next cycle (continuation), while a finalized cycle must survive it unchanged.
- Only the last cycle's full record is kept, with cumulative session totals: one bounded message whatever the number of continuations.
- Names are not stored: a departed player shows as "Departed player" (identities stay stable ids on the wire).

## Continuation (PBZ-069)

**Purpose (GAME.md §3 step 10 and "Continuation", BALANCE.md §2, SES-08):** at the cycle results the host may continue with another cycle of the same length and the same players: upgrades and unspent money stay, earning and purchases resume, the finalized cycle stays, the new cycle's scores start at 0.

**Code:** `MatchPhases.host_continue()` (host; "" or why not), `continues_cycle()` (the current shop follows the cycle's last map), `stats.continuations`; the player panel's host button "Next Cycle" (enabled at the cycle results) and, since PBZ-140, the final results screen's Next Cycle.

**Rules (host):**
- Only the host, only in CYCLE_RESULTS of a scored cycle (never in endless play, never while a host change freezes the session).
- The choice opens an ordinary SHOP first (`shop_max_seconds`, purchases and ready-up exactly as between maps, PBZ-066/067), so the last map's reward is usable in the next round. The shop's end (timer or everyone ready) begins the next cycle's first map: `_host_begin_round(new_cycle)` with `new_cycle` from `continues_cycle()` (GameState cycle + 1, round in cycle 0, a new arena).
- ScoreLedger clears its cycle rows with the new cycle (PBZ-056); CycleResults keeps the finalized cycle until the next one is finalized and adds every finalized cycle to the session totals (PBZ-068); Economy wallets, purchase records and Builds are untouched (no match launch); round rewards and loot claims resume with the new rounds.
- Repeated continuation is unlimited: every cycle ends at its cycle results again.

**Authority and recovery:** host-only, local decision (no request message); everything it changes is the phase machine (SHOP, then LOADING of the new cycle) and the round identifiers, both replicated and recovered. A host change during the continuation shop resumes it (the new host's `continues_cycle()` follows from the replicated round index and maps); a host change during the cycle results leaves the choice to the new host.

**Presentation:** the final results screen offers the host's choice (PBZ-140); the cycle results line reads "Cycle complete · choose what follows in the player panel (Tab)" on the host and "Cycle complete · waiting for the host" elsewhere; the continuation shop reads "Shop · next cycle in 1:28"; the cycle scoreboard adds "Session (N cycles): …" from the second cycle on. Log `[match] The host continues with another cycle of 10 maps (cycle 2).`

**Tests:**
- Unit `test_continuation`: refused before the cycle's end, in endless play and from a client; a shop between maps does not end the cycle; the host's choice opens a shop with purchases and ready-up whose successor begins a new cycle; the new cycle starts its scores at 0 while wallets, builds, the finalized cycle and the totals stay; the second cycle is finalized on its own, the totals add both, earning resumed.
- ENet phases duel (regression `phases`, `phases_impaired`): after the first two-map cycle the host continues; in the continuation shop the client buys a jump charge and both ready; the next cycle's first map begins with both wallets and builds kept (the purchase charged once), the first cycle still finalized, the new cycle at 0; two more rounds are played and paid (four in all, equal to the expected rewards), the second cycle is finalized with the host's side as winner, the totals hold two cycles for each player, and the client shows them.
- A long session with several continuations over real EOS: HUMAN TEST REQUIRED (TESTING.md stage 3).

**Decisions:** PBZ-069:
- The continuation shop is the ordinary SHOP phase reached from the cycle results; the next round's cycle follows from the round index (`continues_cycle()`), so no extra flag is replicated or recovered.
- Host-local choice without a client request: only the host chooses (GAME.md §3), and the phase change itself is the replicated result.

## Endless arena (PBZ-070)

**Purpose (GAME.md §3 step 10 and "Endless", BALANCE.md §2, SES-09, ECO-12):** at the cycle results the host may open an endless arena: a sandbox to try the finished builds, without a timer, without earning or spending, never altering the finalized competition; it lasts until the host returns everyone to the lobby.

**Code:** `MatchPhases.host_endless()` (host; "" or why not), `PhaseMachine.endless`, `stats.endless`; `Economy.frozen()`; the player panel's host button "Endless Arena" (enabled at the cycle results) and, since PBZ-140, the final results screen's Endless Arena; since PBZ-141 both open the endless configuration (`EndlessConfigPanel`: random, saved or typed arena, then Start Endless Arena).

**Rules (host):**
- Only the host, only in CYCLE_RESULTS of a scored cycle, once (no continuation from endless play, no second endless).
- The choice begins a new round in a new cycle index (`_host_begin_round(true)`, a new arena): LOADING, OVERVIEW, COUNTDOWN, then ENDLESS (`PhaseMachine.following` with `endless`). ENDLESS has no timer and never ends a round: no settlement, no rewards, no cycle finalization (`CycleResults.is_last_map()` is false in endless play).
- Play goes on: movement, firing, combat, deaths, respawns, protection and auras work as in combat (`controls_live()`); scores count informally in the ledger's new cycle rows (the finalized cycle's rows and CycleResults are untouched).
- Frozen economy (`Economy.frozen()`: endless flag and a match phase): every money change is refused in `_transfer` (rewards, loot claims, shared income, purchases, any credit or debit; `stats.frozen`) and no fighter income is collected; the shop never opens (`Shop.is_open()` also checks the flag). Builds stay exactly as bought.
- The return to the lobby (Session LOBBY) clears the flag on every peer and unfreezes the economy; a match load always clears it (a new match never starts endless); the next match launch resets wallets and builds (PBZ-052, PBZ-060).
- The endless arena's seed and new endless arenas: "Endless regeneration (PBZ-071)" below.

**Authority and recovery:** host-only, local decision; the flag travels in the phase section (`x`) and recovers with it, so a new host keeps the endless arena running without a timer and with the economy frozen.

**Presentation (placeholder):** phase line "Endless arena · no timer · money and upgrades frozen"; money line "Money N (frozen)". Log `[match] The host starts the endless arena.`

**Tests:**
- Unit `test_endless`: refused outside the cycle results, from a client and a second time, no continuation from it; in ENDLESS play stays live and informal scores count while every credit, debit, transfer, loot claim, purchase and fighter income is refused (wallets, builds, records and the audit unchanged); even a settled round pays nothing and finalizes no cycle; the return to the lobby ends it and unfreezes the economy.
- ENet phases duel (regression `phases`, `phases_impaired`): after the second cycle the host opens the endless arena; on both peers ENDLESS without a timer, movement and fire, the host's informal score counted, its credit and loot claim refused, the client's purchase refused (CLOSED), wallets, builds, finalized results, settlements and payouts unchanged, the frozen money line shown; the return to the lobby ends it.
- Endless with real players for a long time (respawns, auras, stability): HUMAN TEST REQUIRED (TESTING.md stage 3).

**Decisions:** PBZ-070:
- The freeze is one check in the economy's single money path (`_transfer`), so no future income or spending path can bypass it.
- Endless play uses a new cycle index so informal scores never touch the finalized cycle's rows, and the ledger's existing reset rules apply.

### Endless regeneration (PBZ-071)

**Purpose (GAME.md §3 "Endless" and §17, PROCEDURAL_GENERATION.md §12, SES-10):** the host picks the endless arena's seed (random, saved or entered) and may load new arenas while endless play runs, without discarding builds or touching the finalized results.

**Code:** `MatchPhases.host_endless(arena = null)` and `host_endless_arena(arena = null)` (host; "" or why not; `arena` is a descriptor from the seed library or an entered seed, null is a random seed), `stats.endless_arenas`; `MatchArena.endless_choice` (host memory, consumed by the next arena) and `_planned_saved()`; the player panel's host button "New Endless Arena" (visible in endless play, enabled in ENDLESS), which since PBZ-141 opens the endless configuration: a random seed, an arena from the seed library or a typed seed, then Load New Arena (presentation.md "Seed library and endless configuration screens").

**Rules (host):**
- `host_endless(arena)` at the cycle results opens the endless arena with the chosen descriptor, or a random seed. Endless arenas never use the rotation.
- `host_endless_arena(arena)` only while ENDLESS is being played (not while one loads, not from a client). It announces "The host is loading a new endless arena (seed …)" to everyone. It begins a new round of the endless cycle (`_host_begin_round(false)`: LOADING behind the usual barrier, OVERVIEW, COUNTDOWN, ENDLESS without a timer), so the old arena, its objects and its physics are freed like any round's.
- A chosen descriptor follows the saved-arena rules (generation.md "Rotations (PBZ-092)"):
  - the exact request, with its original player count, when the generator version and profile match;
  - otherwise a new generation from the same seed, announced as not a reproduction;
  - too few spawns for the players present: the same seed regenerated for them, announced.
- An entered bare seed (`SeedLibrary.parse_import`) is a request with this version's settings.
- Nothing else changes: the endless flag and the frozen economy stay (`Economy.frozen()` holds in every match phase of endless play), money and builds stay exactly as they are, and the finalized results and totals are untouched (no settlement, no cycle result).

**Authority and recovery:** host-only, local decision. The new arena's descriptor is in the replicated arena record as soon as it begins, and the endless flag is in the phase section, so a new host continues the same arena. The host's memory of the chosen saved descriptor (`_endless_saved`) is not replicated: after a migration during that arena's load, a saved arena that generates differently is still kept, only without the "did not reproduce exactly" announcement. The lobby and session end clear the pending choice.

**Tests:**
- Unit `test_endless_arena`:
  - refused in combat, at the cycle results and while an endless arena loads, and from a client;
  - the saved arena chosen at the cycle results is its exact request;
  - a random new arena is a new round of the same endless cycle (never the rotation's slot), announced, with money, builds and results unchanged and the economy frozen;
  - another version's seed is a new generation, announced, and an entered seed is its request;
  - the lobby ends endless play and clears the pending choice.
- ENet e2e pair `endless_gen` (testing_diagnostics.md): after a three-map cycle, arena 4 (random), arena 5 (random) and arena 6 (the saved arena with its saved signature) on both PCs. Each change is a new endless round, with the old world freed and no stale collision; money (360 each) and builds are unchanged on both; no loot shows on either peer and the host standing on an item collects nothing (PBZ-110); the client was told twice.

**Decisions:** PBZ-071:
- **A new round of the endless cycle,** not a special transition: the same loading barrier, cleanup and recovery as every round, and endless play stays in its own cycle index.
- **One button now, choices later.** A random seed was one button at first; PBZ-141's endless configuration added seeds from the library or typed, through the same descriptor API.
- **No change while loading.** The host cannot change the arena while one is loading, so arena requests never overlap.

**Outstanding:**
- The endless configuration screen: done in PBZ-141 (unit `test_seed_screens`, `intro_live_probe`).
- Long endless sessions with real players: HUMAN TEST REQUIRED (TESTING.md stage 3). The builds in the e2e pair are the default ones; bought builds staying frozen is covered by `test_endless`.

## Return to the lobby and fresh matches (PBZ-072)

**Purpose (GAME.md §3 "Return to lobby", §16, SES-11, ECO-12):** a match never leaks into the lobby or into the next match. A return to the lobby stops everything that runs in a match; a new match launch, a restart or a new session starts from nothing earned or bought before.

**Code:** `game/match/match_cleanup.gd` (`MatchCleanup`, static): `lobby_residue()` and `fresh_match_residue()` list what is left (empty = clean); PBZ-122: `session_residue()` lists what an ended session still holds out of any session (the lobby residue plus wallets and accounts, builds, score ledger, cycle results, game ids, arena, ammunition and shot records, combat feedback, lives, objectives, collapses, lobby options, world); `describe()` for F3 ("Match cleanup: lobby: clean"; "out of a session: clean" in the main menu; "in a match" otherwise). The resets themselves stay in each system's own Session state handler.

**At the return to the lobby (Session LOBBY, every peer):**
- Phases: NONE, the round timer gone; the endless flag cleared even without a phase (PBZ-070), so the economy is no longer frozen.
- Shop: the ready set and its phase serial cleared (the phase change to NONE).
- Auras: every aura back to Normal: the host resets and publishes (`Auras._on_match_state`, also at a launch: a match's first arena is the match load, which emits no `arena_replaced`); a client clears its own copy at once instead of waiting for the host's empty section.
- Respawns: countdowns and protections dropped without a respawn (PBZ-053, PBZ-055).
- Combat and Projectiles: accuracy chains, attribution, multi-kill runs and balls in flight dropped (any state other than ACTIVE).
- Kept and readable in the lobby until the next launch: wallets, builds, the scores of the last cycle and finalized cycle results (players can still read them; nothing earns or spends in the lobby).

**At a match launch or restart (Session STARTING, host; the same path for both, `Session._launch_match`):** wallets, reward rows, purchase records and accounts (`Economy.host_reset_all`, PBZ-060), builds (`Builds.host_reset_all`, PBZ-052), cycle results and session totals (`CycleResults.host_reset`), auras and respawns reset; the match load begins the first map of a new cycle (`MatchPhases._on_match_state` LOADING: `GameState.host_begin_round`, a new cycle after any earlier match of the session), whose score rows start at 0. Clients receive every reset through the systems' sections.

**At the end of the session (leave, abandon, host closes, a cancel while loading, a kick, a failure):** every `GameSystem` resets on leaving the session (`_reset_state()`, architecture.md "GameSystem"), and Builds, Projectiles, Combat and CombatFeedback in their own Session state handlers; the world is freed at the end of that frame. The next session starts empty (PBZ-122: verified on both peers with `session_residue()`).
- A player who leaves mid-match (PBZ-116, PBZ-122): on the host it leaves the roster and the world; its ammunition, shot records and balls in the air are released without a result; the match runs on for the others.

**Tests:**
- Unit `test_lobby_reset`: a match in full swing (money, a purchase, a score, finalized results and totals, an aura, a respawn countdown and a protection, an accuracy chain, a ball in flight, a ready player in the shop, endless play) shows eight residue entries; after the return to the lobby none (wallets, builds and results still readable); a client clears its auras alone; after the launch resets and the match load nothing earned or bought remains and the round is the first of a new cycle.
- ENet phases duel (regression `phases`, `phases_impaired`): after the endless arena the host returns everyone to the lobby: no residue on host and client; both ready and the host launches a new match: at its overview no money, upgrade, score, result or aura on either peer, the client's money line "Money 0", a new cycle; then back to the lobby.
- PBZ-122 unit `test_session_residue`: from an ended session, state left in thirteen systems is named; the session's end, as every system receives it (`Session.state_changed` out of the session), leaves nothing.
- PBZ-122 ENet `abandon_gen` (regression; a generated arena with a hill, LAVA_TIMINGS): (A) a session in full swing (money, an upgrade, scores, a loot claim, the host counting down to a respawn); the client leaves mid-combat with a ball in the air: on the host it is gone from the roster and the world, its ammunition, shot records and balls released; the host then abandons too; both out of the session with `session_residue()` empty. (B) A new session of the same host: the client joins and cancels during LOADING: clean on the client, the match runs on without it on the host (no endless loading). (C) Back to the lobby, the client joins again: the next match starts fresh on both (`fresh_match_residue()` empty, money 0, no upgrade). Two clean runs.
- Restart through the Escape menu and abandon with real players: HUMAN TEST REQUIRED (TESTING.md stage 3; the restart shares the launch path checked above).

**Decisions:** PBZ-072:
- No central cleanup manager: each system already owns its reset on the Session states, so `MatchCleanup` only audits (tests and F3) and cannot drift from the real reset paths. Its only aura reads are whether any aura is left; `test_auras`' cosmetic-only scan admits exactly those reads besides Combat's bounty.
- Wallets, builds and results stay readable in the lobby until the next launch: the lobby is where players read the last match's outcome; the launch is the single point where progression resets (SES-11 "fresh-session reset").

**Decisions:** PBZ-122: `session_residue()` audits the real reset paths as `lobby_residue()` does (no new cleanup code was needed: every leave, abandon and cancel already ended clean). The world frees at the end of the frame of the state change, so checks wait (bounded) for it.

## Repeated cycles and endless regeneration (PBZ-160)

**Purpose (TESTING.md PERF-04 "Ten rounds plus continuation and repeated endless regeneration: node/resource/timer counts return toward expected baseline; no monotonically growing stale state"):** a long session must not accumulate anything: every arena, round and cycle leaves the process as it found it.

**Measurement (ENet pair `endure`, regression; testing_diagnostics.md "Repeated cycles and endless regeneration"):**

- *Run:* two players, short real phases. Ten maps, the host's continuation with ten more, then the endless arena and ten endless arena changes (eleven endless arenas), back to the lobby, then the main menu: 31 arenas in 3 min 41 s.
- *Arena:* every map and endless arena is the same full-feature arena: lava, a launch pad, a moving platform, a breaking bridge, portals, objectives and loot, forced on both peers through a one-slot rotation and the endless choice. Samples therefore compare like with like.
- *Activity:* both players fire through every round and for a second in every endless arena.
- *Samples, both peers, after every map's results and after every endless arena:*
  - engine nodes, objects, resources and orphans;
  - nodes outside the arena, Timer nodes and running tweens;
  - signal connections on the autoloads and the scene tree;
  - memory;
  - the size of every array, dictionary or packed array held by an autoload's script variables (179) or by a class's static variables (22, for example `StickmanHitboxes::_extents`, `MeshKit::_cache`, `MeteredPeer::all`).

**Results (2026-12-09, local ENet, one PC; PASS):**

- *Every map and every endless arena, both peers, after the first two:*
  - host 845 nodes (77 outside the arena), 4,256 objects (endless 4,258–4,260), 585 resources; the client 849 nodes, 4,257 objects, 585 resources;
  - 0 orphans, 5 Timer nodes, no running tween, 177 connections throughout;
  - memory +0.10 MB over 18 cycle maps, +0.05 MB over 9 endless arenas.
- *Containers:*
  - none grows from map to map;
  - `CycleResults` rows step from 0 to 2 once, when the first cycle is finalized, and are replaced (not appended) by the second;
  - `AppLog` history and `Session.chat_history` grow with each map's log line or system message up to their caps (`AppLog.MAX_HISTORY`, `Session.CHAT_HISTORY_LIMIT`, 100 each) and are checked against them.
- *Main menu before and after:* the same nodes plus the positional voice pool (32 `AudioStreamPlayer3D`, `Audio.POOL_SIZE`, made on first use), the same 139 connections, no orphan. Objects +254 and resources +9 are scripts, materials and the pool loaded on first use.

**Findings while measuring (test-side, no game change):**

- The first menu sample was taken before the autoloads' deferred connections (Combat, Projectiles and Markers connect a frame late): it now waits two frames.
- Samples that kept every container's name in a dictionary grew memory by about 40 kB per sample, which looked like a leak of 0.04 MB per map. They now pack the sizes against one key list, about 1 kB each.

**Not measured:**

- SceneTreeTimers (`create_timer`), which Godot does not count: each ends on its own, and none is held across arenas (Timer nodes and tweens are counted).
- Hours-long sessions and real EOS: HUMAN TEST REQUIRED (playtest stage 3).

**Decisions:** PBZ-160:

- Repeat one full-feature arena rather than a random rotation, so counts can be required equal, not merely similar.
- Judge growth by the late samples against the early ones after two warm-up samples.
- Accept bounded logs only up to their documented caps.

## Power aura and bounty (PBZ-058)

**Purpose (GAME.md §5, BALANCE.md §8, SCORE-02, SCORE-03, SCORE-04):** a cosmetic power streak of the current life that makes successful players conspicuous and worth a shutdown bounty, with no gameplay advantage.

**Files:** `game/match/auras.gd` (`Auras` autoload, a GameSystem after `CombatFeedback`); `game/player/aura_effect.gd` (`AuraEffect`, the world aura, PBZ-132; stages in `AuraLook`) through `PlayerCharacter.set_aura`; HUD in `HudStatus` (the streak bar, PBZ-131) and `HitFeedbackView` (tier announcements, first-person edge glow); Combat's `_kill_parts` (bounty); `ScoreLedger.host_note_aura` (best tier); sounds `aura_up`, `aura_major`. Values: BalanceConfig `aura_*` (BALANCE.md §8).

**Rules (host-authoritative):**
- Units come only from the actor's own valid combat achievements, read from its score events: enemy hit, headshot bonus, double and triple hit milestones, direct or environmental elimination, objective removal (PBZ-108), double and triple kill bonuses. Never from a shutdown bounty (no recursion), objective occupancy, loot, friendly boosts or the double headshot bonus (BALANCE.md §8 lists no aura for it). Each score event counts once (monotonic event ids). An actor counting down to its respawn gains nothing (a late ring-out credit after its own death).
- Tier = the highest threshold reached: Normal 0, Impressive! 5, Fantastic! 12, Majestic! 22, Unstoppable! 35, Super Strong Man! 50, Super Strong Man 3! 75, Super God Man! 110 (no Super Strong Man 2; nothing beyond Super God Man).
- Misses, being hit and leaving an objective change nothing. Any gameplay death resets the victim's aura; the round's end (`MatchPhases.round_ended`) and every new arena reset all; a departing player's aura goes.
- Shutdown: an opponent's credited elimination (direct or ring-out) of a player above Normal adds the victim's tier bounty (3, 6, 10, 15, 22, 32, 50) to that kill as the `SHUTDOWN` part, read before the death resets the aura (`Combat._kill_parts`, `Auras.bounty_of`); once per life (Combat's one death per life); uncredited deaths pay nothing. The ledger counts the points; the feedback stream shows "SHUTDOWN".
- Cosmetic contract: movement, equipment, knockback, resistance, firing and accuracy never read the aura. `test_auras` scans every script under `game/` and `net/`: only `combat.gd` mentions `Auras`, and only for `bounty_of`; `match_cleanup.gd` only asks whether any aura is left (PBZ-072 audit); `final_awards.gd` only names a stage (`Auras.tier_name`) in an award's text (PBZ-140; the test's list was brought up to date by PBZ-143, which found it failing on that file).

**Announcements (every peer, `Auras.tier_changed`):** a tier increase is announced to the player itself ("FANTASTIC!", sound `aura_up`), and from `aura_global_announcement_tier` (Super Strong Man!) to everyone ("ANN: SUPER STRONG MAN!", sound `aura_major`), as the most important lines of the announcer (priority above any kill). One change that crosses several thresholds announces only the highest. A client's first publication after joining or reconnecting restores silently.

**Presentation (sounds and announcer since PBZ-149, audio.md "Announcer" and "Match, interface and aura cues": the own tier's `aura_up` and call, everyone's major tier's `aura_major` and call, another player's ordinary tier's `aura_transform` at that player):**
- world (PBZ-132, presentation.md "Power auras"): other players' characters carry their stage's flames, glow, swirls, sparkles, lifted rocks, lightning and halo (`AuraEffect`), burning around the silhouette, never over it (team colours stay readable); a tier increase flares;
- first person: a subtle glow at the screen's edges (within 7 % of the screen, never near the crosshair) in the stage's colour, stronger with the tier, flaring at an increase, with sparkles inside the side bands from Fantastic!;
- HUD (PBZ-131): STREAK in the score plate with the tier, a bar toward the next tier and "14/22 TO MAJESTIC!" ("120 · TOP TIER").

**Authority and replication:** GameSystem, reliable: `{n serial, e last applied event, a {user: units}}` at once for a tier change, otherwise at most every 100 ms (`PUBLISH_INTERVAL_MS`). Validation refuses out-of-range headers, malformed ids and units outside 0..2^20. Clients ignore older publications and follow a new host from its first one.

**Recovery:** StateSync section `auras` (SESSION, after `game_ids` and `match_phases`): a reconnecting player keeps its aura (it did not die); a new host keeps its replica unless the capture is newer and never re-applies an event.

**Diagnostics:** F3 "Auras: Ann Fantastic! (14), … · gained N in N events · resets N (round N) · bounties N (+N)".

**Tests:**
- Unit `test_auras`: units per achievement (none from a bounty, objective seconds or the double headshot); eight ordered tiers, no Super Strong Man 2, Super God Man the highest; crossing Impressive! announces once; a duplicate event counts once; one event crossing two thresholds announces only the highest and the ledger keeps the best tier; misses and being hit change nothing; nothing while respawning; eliminating a Majestic! player pays its bounty once, adds no aura and resets the victim; an uncredited death resets without a bounty; the round's end resets every aura; a departed player's aura goes; the cosmetic contract (build and knockback unchanged at Super God Man; the source scan); state validation; a client restores silently first, then announces increases, ignoring older messages; a new host keeps its replica unless the capture is newer.
- ENet chains duel: every death reset the victim's aura, every kill's shutdown part equalled the victim's bounty at that moment (at least one paid), the client's aura units equal the host's, and the client was told of its own tier increases (at least one, never more than the host announced).
- Not covered: the look of the placeholder glows and lines and the sounds (HUMAN TEST REQUIRED; final effects PBZ-132), aura recovery across a live host change (M07, PBZ-113; unit-tested).

**Decisions:** PBZ-058:
- Aura units are read from the score events' parts, the same authoritative record as points, so aura, points and feedback can never disagree about an achievement.
- The bounty is added by Combat at the kill (reading the victim's aura before its death resets it) rather than by a later correction, so the kill is one event with one total.
- An actor counting down to its respawn earns no aura from a late credit: the aura belongs to a life.
- The double headshot milestone earns no aura (none configured in BALANCE.md §8); the table stays as approved.

## Developer phase and aura controls (PBZ-155)
In developer mode the F5 menu's "Match (shared)" section holds *End This Phase* (`MatchPhases._dev_end_phase`: a timed phase ends now through `_host_advance`; an ended round settles once with its scores so far) and *Replay Round on a New Arena* (`MatchPhases._dev_replay_round`: overview or countdown only, the round re-enters LOADING with the same round serial and a new arena), both confirmed first; *Force Aura Tier* (`Auras._dev_force_aura`, `Auras.parse_tier`) sets the requester's aura for its current life during a live round (bounty paid, awards' highest-aura record untouched). Host-validated, announced and counted by DevControl (testing_diagnostics.md "Test grants and phase controls"); the states they change are the ordinary recovered sections. Unit `test_dev_match_tools`; pair `devmatch`.
