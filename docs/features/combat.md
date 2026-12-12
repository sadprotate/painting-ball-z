# Combat

Actual implementation. Intended rules: GAME.md §4 (projectiles, consecutive-hit elimination, knockback) and BALANCE.md; acceptance CMB-01 to CMB-16 (TESTING.md). Knockback delivery (`WorldSync.apply_impulse`, `BalanceConfig.impact_velocity`) is in movement.md PBZ-024, knockback from hits below (PBZ-045); void elimination in movement.md PBZ-025. Projectiles, ordered accuracy counters, attribution and scoring are added by M03 (PBZ-029 onwards); accuracy chains and eliminations from PBZ-041.

## Stickman hit volumes (PBZ-027)

**Shape (GAME.md §13, ART_DIRECTION.md §4, CMB-09, UI-06):** one resource, `StickmanProportions` (`game/player/stickman_proportions.gd`, default `game/player/default_stickman_proportions.tres`, referenced by `PlayerConfig.proportions`, read through `PlayerConfig.stickman()`), defines the stickman after `concept_art/Character Sheet.png`: an oversized head sphere with the mask (radius `head_radius` 0.32 m, its top at the standing height, so 0.64 m across on a 1.8 m body), a thin stick torso (`torso_radius` 0.07 m, pelvis 0.76 m, shoulders 1.08 m), thin arms and legs (0.035 m), large gloves (0.08 m) and capsule boots (0.09 m). The arms take a marker-holding pose (right hand on the grip, left hand forward on the barrel; points relative to the shoulder line) that turns with the aim pitch up to `arm_pitch_limit` (1.2 rad). Movement collision is unchanged (inherited capsule 0.3 × 1.8 m, crouched 1.15 m); these volumes only decide projectile hits.

**Batch 02:** invisible body radii are 1.25 × the visible proportions: torso 0.0875 m, limbs 0.04375 m, gloves 0.10 m, boots 0.1125 m. The 0.32 m head radius, first-hit ordering/head exact-tie priority, visible rig and physical movement capsule are unchanged.

**Volumes (`StickmanHitboxes`, `game/player/stickman_hitboxes.gd`):** `pose(proportions, feet transform, standing height, crouch height, crouch amount, pitch)` returns a `Pose` of 14 capsules in global space (a sphere when both ends meet): head, torso, upper arm/forearm/glove per side, thigh/shin/boot per side, with a bounding sphere. `Part.HEAD` is the head sphere only (index 0, which wins exact ties); everything else is `Part.BODY`. The marker is not a volume: a shot that only touches the marker hits nothing (decision below). `PlayerCharacter.hit_pose()` poses a player from its replicated state: transform (position and body yaw), `crouch_amount`, `pitch`. Crouching lowers the head and shoulders by the crouch drop (0.65 m); once the pelvis reaches `crouch_pelvis_min` (0.36 m) the torso leans forward (pelvis back) at its full length (`StickmanHitboxes.torso`), and the knees bend forward (equal thigh and shin).

**Swept test:** `intersect(pose, from, to, extra)` returns the first volume a sphere of radius `extra` (the paintball; 0 for a ray) touches along the segment: `{index, part, name, t (0..1), point, normal}` or `{}`; a start inside a volume hits at t = 0; nonfinite input hits nothing. Analytic segment-against-capsule (`capsule_entry`: cylinder side plus end spheres), so speed does not matter: a 1000 m/s projectile moving 16.7 m in one physics frame still hits a 3.5 cm shin. Projectile flight against world geometry: "Projectile simulation (PBZ-038)"; the same steps against these volumes: "Player hits (PBZ-039)".

**Same volumes on every peer:** the pose is a pure function of replicated state and the shared proportions, never of animation, so the host and every client compute the same volumes for the same state, and a past state can be posed again. The host decides projectile results (CLAUDE.md §4.2) from its own copies of the players.

**Visible shape and hit volumes:** `PlayerCharacter` passes the proportions and body heights to its `CharacterRig` (`proportions`, `standing_height`, `crouch_height`) before it enters the tree. The placeholder `ProceduralHumanoidRig` then builds the graybox stickman from them (head sphere with dark mask, light visor and strap, stick torso, limbs, neck, round gloves, capsule boots; head, torso, gloves and boots take the player's colour, limbs and mask stay dark), uses the same torso posture, keeps the neck upright so the head stays above the shoulders, and holds its arms in the same pose (two-bone IK to the volume's hand points; a small swing while moving). The walking stride still swings the visible legs up to about 0.3 m away from the neutral leg volumes; animation (PBZ-134) and the final model (PBZ-133) must keep to `StickmanProportions` and these postures (presentation.md when created). Without proportions (other games) the rig keeps its inherited humanoid build.

**Tests:** unit `test_stickman_hitboxes` (head is the largest volume, volumes span 0 to the standing height, head-sphere edge ±1 cm, hit point/normal/fraction, torso from behind, thin upper arm from the side with a paintball radius, hands in front of the torso first, 16.7 m step through a shin, miss between the legs and over the head, first volume along the path, start inside, crouch lowers the head by the drop and leans the torso at full length, arms follow the pitch up to the limit, yaw and position apply, same state → same pose, invalid input); `player_probe` "visible stickman matches its hit volumes" (head 0.003 m, hands 0.008 m, ankles 0.001 m standing; aiming up 0.8 rad raises the gloves 0.98 → 1.23 m with the visible hand 0.007 m away; crouched head 0.83 m, 0.004 m away); `character_shot.tscn --tp` capture reviewed (graybox stickman readable: large masked head, thin limbs, gloves and boots).

**Decisions:** PBZ-027 — head 0.64 m across rather than the character sheet's literal ~0.8 m (still clearly the largest target and the sheet's silhouette, while headshots stay a skill reward); analytic volumes posed from replicated state instead of physics areas on animated bones (deterministic on every peer, rewindable, no physics-server transform lag for proxies moved on render frames, no tunnelling); the marker is excluded from hit volumes so a barrel around a corner does not expose the player (FPS convention; GAME.md names no marker hits); the visible placeholder is built from the same proportions now instead of waiting for PBZ-133, so hitboxes follow the visible shapes throughout the run.

## Ballistic flight (PBZ-037)

**Model (GAME.md §4, BALANCE.md §5.4, EQ-09, CMB-08):** `Ballistics` (`game/combat/ballistics.gd`, static functions) is the paintball's flight for the host's authoritative simulation and every peer's visible projectile (PBZ-178/PBZ-038 build on it):
- `launch_velocity(direction, speed)`: the normalized aim direction times the barrel's launch speed; `Vector3.ZERO` for a zero or nonfinite direction or speed. Never perturbed: no spread, no recoil.
- `gravity(balance, arena_multiplier)`: `Vector3.DOWN × projectile_gravity` (12 m/s²) × the arena's gravity multiplier (`MatchWorld.gravity_multiplier_value()`; an invalid multiplier counts as 1).
- `position_at(origin, velocity, gravity, t)` = origin + v·t + ½·g·t² and `velocity_at(velocity, gravity, t)`: exact closed form, independent of the frame rate; no drag.
- `time_to_drop(velocity, gravity, drop)`: time until the ball is `drop` metres below its start on the way down (INF when it never gets there); `ground_range(velocity, gravity, drop, lifetime)`: horizontal distance flown until then or until the lifetime ends.
The flight ends after `projectile_lifetime` (8 s) as a miss ("Projectile simulation (PBZ-038)"). Equipment effects of the barrel: equipment.md "Barrel".

**Tests:** unit `test_ballistics` (equipment.md "Barrel": closed form against a numerical flight, BALANCE.md range examples, monotonic ranges per tier, lifetime bound, invalid input).

**Decisions:** PBZ-037 — closed-form constant-gravity flight without drag: deterministic on every peer, cheap to evaluate at any time (rewinding, late presentation) and exactly matching the documented ranges.

## Projectile simulation (PBZ-038)

**Aim (GAME.md §4.1, CMB-08):** `Markers.fire_local` sends the shot along the crosshair: origin and direction from `PlayerCharacter.crosshair_transform()` (the camera's view transform, the head's without a camera rig), so the ball's flight starts exactly on the line through the centre of the screen; the host accepts the origin within its eye tolerance (`ShotClock`, PBZ-030). No spread, no recoil: the host's launch velocity is `Ballistics.launch_velocity(direction, barrel speed)` unperturbed. `Markers.local_shot(seq, {stamp, origin, direction, loadout})` carries what the owner sent.

**Host flights (`ProjectileFlight`, `game/combat/projectile_flight.gd`):** `Projectiles._on_shot_fired` launches one flight per accepted shot at its `stamp` with the host-derived velocity and the arena's gravity (`Ballistics.gravity(balance, MatchWorld.gravity_multiplier_value())`); `Projectiles._physics_process` (host, ACTIVE, match world present) advances every flight to `Session.host_msec()`. `advance(space, to_ms, world)` walks the closed-form flight in steps of at most `MAX_STEP_MS` (1/60 s, independent of the host frame rate), each step one physics ray against `PlayerCharacter.WORLD_LAYER`, so a 60 m/s ball (1 m per step) cannot tunnel and a request that arrives late is caught up from `stamp` to the same result as frame-by-frame stepping. The first step also hits from inside geometry (an origin inside a wall ends there at `stamp`, never behind it). Terminal results, exactly one per flight: `WORLD` (first contact: point, normal, interpolated host time, collider), `OUT` (the step ends outside the arena: `MatchWorld.classify` not INSIDE, a miss), `EXPIRED` (`projectile_lifetime`, a miss; also unusable origin or velocity); `BODY`/`HEAD` on players ("Player hits (PBZ-039)"). `Projectiles.flight_ended(user, seq, result)` reports each end; at most `MAX_FLIGHTS` (2048 > 8 players × 20 shots/s × 8 s) at once, beyond which the oldest ends as expired (`flights_overflow`). Stats `flights_started`, `ended_world`, `ended_out`, `ended_expired`, `ended_players`; F3 `Shots:` line (in flight, ends by kind, balls drawn).

**Visible paintballs (every peer, `PaintballView`, `game/combat/paintball_view.gd`):** one `MultiMeshInstance3D` per match world (`Projectiles.view()`, child of `WorldSync.world`, freed with it) draws every ball as an unshaded sphere (`VISUAL_RADIUS` 0.025 m, a real paintball is 0.0086 m: enlarged to stay readable at range) in the shooter's paint colour (`Projectiles.paint_color`: `Groups.skin_color`, team colour or FFA player colour; `PAINT_DEFAULT` without one). Own shots are drawn at once from `Markers.local_shot`; other players' from `Projectiles.remote_shot` (the broadcast on clients, the accepted shot on the host), fast-forwarded by host time, so every peer shows a ball at the same host-time position. A ball starts at the marker's muzzle (PBZ-134: each drawn shot also plays the shooter's firing kick (`play_action(&"fire")`, every peer), and every `shot_result` hit makes its target's character flinch away from the impact (`&"hit"`; presentation.md "Animation and movement effects"). PBZ-133: the drawn barrel's tip, `CharacterRig.muzzle_position()`: the first-person view model's for one's own shots, the held marker's for others; without a marker model, own `LOCAL_MUZZLE` in camera space, right/down/forward of the eye, others just ahead of the shooter's leading glove, `StickmanHitboxes` glove_l) and the offset fades out over `CONVERGE_SEC` (0.1 s), after which it is exactly on the authoritative flight: what the crosshair covers is what the ball reaches. Balls end locally at world geometry (rays on physics frames, at most 1/30 s per step), outside the arena or at the lifetime; hits on players end them from the host's results (PBZ-040). Bounded to `MAX_BALLS` (768; the oldest is dropped). Presentation only; placeholder look until the effects pass (PBZ-135); splats PBZ-061.

**Recovery and reset:** nothing recoverable: flights and balls are transient, cleared with the match state, every host change and every new arena (`Projectiles._reset`; PBZ-179 `MatchArena.arena_replaced`); in-flight projectiles at a host migration are voided (PBZ-178 §6).

**Tests:** arena probe (8 checks: a clear lane to the east wall; a level 24 m/s shot from 10 m hits the wall on the gravity arc, within 1 cm and 1 ms of the closed form, normal facing back; level shots from 1.5 m land 12.000 m (stock) and 30.000 m (extreme range) away; a 60 m/s ball stops at the wall face; a shot over the wall leaves the arena as OUT; a vertical shot expires at exactly the lifetime; an origin inside a wall ends there at `stamp`; a late request caught up at once ends within 1 mm and 0.1 ms of the stepped result). Unit `test_paintball_view` (muzzle start, half the offset at 50 ms, on the flight at 100 ms and later; unusable balls refused and implausible offsets ignored; bounded with the oldest dropped; lifetime expiry; instances follow the balls; clear; default colour). E2E `host_fire` + `client_fire` (every phase): every accepted shot started one flight and ended exactly once, no overflow, all flights over within the lifetime, the host's and the client's balls (own and remote) drawn and gone; local ENet: 1496 accepted, 1496 flights, all ended on world geometry; the client drew 1494 balls (767 own, 727 the host's), all ended on the world. Screenshot review (`--shot-match --shot-fire=air`, 20 shots/s): a stream leaving the lower-right muzzle, on the crosshair line within a few metres, arcing down to the floor; the newest ball was an oversized blob at 0.45 m with a 0.035 m radius, reduced to 0.025 m. Look and feel of the projectiles: HUMAN TEST REQUIRED.

**Decisions:** PBZ-038 — the shot leaves the eye along the crosshair and the visual ball converges from the muzzle over 0.1 s (exact aim with a believable launch point) rather than flying from the muzzle (parallax: shots would miss what the crosshair covers at short range); host steps of at most 1/60 s regardless of frame rate (results independent of host performance; late requests caught up exactly); visual steps of 1/30 s (cosmetic, cheaper); one MultiMesh for all balls (one draw call for up to 768 balls).

## Portals (PBZ-102)

**Rule (GAME.md §9.2 "shoot through them, and even hit themselves after a projectile traverses a connection", GEN-10, CMB-14):** a paintball passes portals like a player (movement.md "Portal traversal"): through the front of an opening it leaves the exit with its position and velocity carried by the link transform (generation.md "Portals"). Portals stand upright and gravity keeps its direction, so the leg after the exit is exactly the link's image of the flight that would have continued: aiming through a portal at what is seen through it is aiming at its unfolded place.

**Host (`ProjectileFlight.advance`):**
- Each step's chord (at most `MAX_STEP_MS`) is tested against the arena's portal openings (`PortalNetwork.first_crossing`; the network is `MatchWorld.portal_network()`, or the flight's `portals` override in tests) besides the world ray and the player sweeps.
- A crossing earlier than any world contact carries the ball through: the leg is re-based at the crossing (`origin` = link × crossing point, `velocity` = link basis × velocity there, `stamp` = crossing time) and the step continues from there on the new leg. A player contact earlier than the crossing still wins (`body.t < min(wall, gate)`); a wall in front of the opening wins over the opening.
- A traversal arms the ball against its shooter (`self_armed`): it has left the shooter's place, so it can come back through a partner and hit it (SELF outcome, "Self-hits").
- Bounds: at most `PortalNetwork.MAX_HOPS` (4) traversals in a row, each restarting the step at its exit without a step finishing between them (only a very fast ball between facing portals does that), and `MAX_FLIGHT_HOPS` (32) in one flight. The next crossing ends the flight at that opening as `EXPIRED` (a miss). So no portal arrangement can loop a ball without end or make one step unbounded work.
- The lifetime and result times count from the launch (`fired`), not from the current leg; `Projectiles` reports `result.fired` from it.

**Every peer (`PaintballView.step`):** the same rule on each visible ball (its own `_stamp` re-based leg, `_fired` launch time and `_hops`; the same two bounds; `portals` override for tests): a ball crosses an opening before any world contact on the local ray and continues from the exit, its muzzle convergence offset dropped (it is on the authoritative flight by then or at once). Results from the host still end it (hits) wherever it is drawn.

**Replication:** nothing new on the wire. Every peer has the same portal network from the same arena descriptor (PBZ-089) and draws a ball from the same shot record, so the visible ball follows the host's leg; a hit through a portal reaches peers as an ordinary result. Lag compensation already holds poses across cuts (PBZ-101).

**Recovery and reset:** flights and balls stay transient (voided at a host migration, cleared with every arena); no new state.

**Tests:**
- Unit `test_portal_paintballs`: a ball through a pair follows the link's image of its flight (position and velocity within 1 mm), its lifetime counted from the launch; a ball beside the opening or into the back of a portal passes nothing; facing portals 4 m apart loop a 90 m/s ball exactly 32 times, then end it as a miss at the 33rd crossing; at 2000 m/s (four traversals in a row) it ends after 4 within the first step; a shooter between facing portals 8 m apart fires ahead and is hit in the back (SELF, after one traversal); a peer's view follows the same leg and ends at the lifetime. `test_paintball_results`, `test_paintball_view`, `test_projectile_hits`, `test_self_hits`, `test_shot_ledger` unchanged and passing.
- E2E `host_portal_gen` + `client_portal_gen` part (C) (testing_diagnostics.md): the host, 6 m in front of a portal, aims at the client's torso unfolded through it (the client stands 4 m in front of the exit) and fires once: local ENet one hit, the push horizontally along the exit's front 1.000, clean and under 80 ± 30 ms lag and 5 % loss ×2.
- Real EOS and the look of balls leaving an exit: HUMAN TEST REQUIRED (the surfaces are drawn by PBZ-103).

**Decisions:** PBZ-102 — the flight is re-based per leg (closed form stays exact, no accumulated integration error) rather than tracing the whole remaining flight through portals each step; the per-row bound counts traversals without a free step between them, so an ordinary ball between facing portals loops until the flight bound while one step's work stays bounded; a traversal arms self-hits at once (the ball can only come back after leaving through an opening, which the shooter's body cannot be in).

## Player hits (PBZ-039)

**Swept player collision (GAME.md §4.1, BALANCE.md §5.4, CMB-09):** every `ProjectileFlight` step also sweeps the ball, a sphere of `projectile_radius` (BalanceConfig, 0.0086 m: the 0.68 in calibre), through every other player's stickman volumes (`PoseHistory.sweep` → `StickmanHitboxes.intersect`, analytic, so no speed tunnels through a 3.5 cm shin), each target posed `rewind_ms` before the middle of the step from `Projectiles.histories` (lag compensation, PBZ-178 §3). Along the step the earlier contact wins; on a tie the world wins, so a ball never reaches a player through a wall (world geometry is tested with the ball's centre, players with its radius). Classification: the head sphere (mask) is `HEAD`, any other volume (torso, arms, gloves, legs, boots) `BODY`; the marker is no volume (PBZ-027). PBZ-158: a player the step cannot reach in any recorded pose is not posed at all (`PoseHistory.may_touch`: the box of its recorded feet positions grown by `StickmanHitboxes.extent` and the ball's radius); the results are those of posing everyone ("Maximum fire-rate load"). The result adds `target` (user id), `part` (volume name) and `index`. Teammates are targets (friendly impacts: rules in PBZ-040 onwards). Other players are tested with lag compensation; the shooter only on its own ball's time once the ball is armed (PBZ-048, "Self-hits"). The flight's `rewind_ms` and `radius` are fixed at launch (`ProjectileFlight.launch(…, rewind, ball_radius)`), so a late request is caught up with the same view delay. Stats `ended_body`, `ended_head`, `muzzle_blocked`; F3 `Shots:` line.

**Muzzle guard (BALANCE.md §5.4 "prevent wall bypass"):** a request's origin may lie up to `shot_origin_tolerance_m` from where the host sees the eye (PBZ-030), which could put it behind a thin wall. `ProjectileFlight.muzzle_blocked(space, eyes, origin)` requires the origin to be visible (world ray) from at least one of the shooter's recent eye positions: the host's copy now, the eye at its owner's latest accepted state (PBZ-158, `WorldSync.reported_motion`) and the pose history (`PoseHistory.eye`: feet + eye height for the crouch amount) from the stamp back by `lag_comp_max_ms` in 50 ms steps, since the host's copy lags the owner. Otherwise the flight ends at once at the wall contact as `WORLD` with `muzzle = true` (the broadcast ball may still be drawn beyond it on clients; cosmetic, only for forged or extremely late requests).

**View delay (deviation from PBZ-178 §3, recorded):** `rewind_ms(shooter)` = `interpolation_delay_ms` + `one_way_ms(shooter)` for clients (capped by `lag_comp_max_ms`), the host's own shots only the interpolation delay. `one_way_ms` is the smallest (host receipt − stamp) of the client's fire requests received in the last `FIRE_DELAY_WINDOW_MS` (3 s, at most 32 samples, `Projectiles.fire_delays`), falling back to half its round trip (`Session.pings`) without recent requests. Reason: a client's interpolation buffers show other players the smallest recent transit delay late (`SnapshotBuffer` minimum offset), and the fire requests measure exactly that path in host time (including the client's clock estimate, which its stamps carry too); the session ping is a different, unimpaired message path in development tests and an instantaneous sample on real networks. Found by the impaired duel: with the round trip from the ping (6 ms under `--net-impair`), every steady client shot missed and would have hit with a 130–200 ms rewind; with the fire-request delay (74 ms one-way, 174 ms rewind) every steady shot hit. PBZ-119 (observed limitation): at 150 ± 60 ms lag and 10 % loss the client's leading shots at a moving target hit 10 of 13 steady shots (the jitter moves what the client saw around the smallest transit; one miss needed more than the 250 ms cap); shots at a standing target and the host's own all hit (networking.md "Packet budgets, ordering, latency and bounded queues").

**Recovery and reset:** histories, fire delays and flights are transient (`Projectiles._reset` on match state and host changes); nothing recoverable.

**Tests:** arena probe (5 checks: head shot `HEAD` and torso shot `BODY` on a standing target, a 60 m/s ball 0.3 m above the floor hits a shin; the ball touches the head sphere at radius + ball radius (0.1 mm); the wall shields a target behind it while a target in front of it is hit; the nearer of two targets in line; the shooter is never its own target; the muzzle guard blocks an origin behind the wall at its face, passes a visible one, also with lagged and unusable eyes). Unit `test_projectile_hits` (a target crossing at 8 m/s led as the shooter's screen showed it: head and torso hits through `ProjectileFlight.advance` with the 150 ms rewind, misses without; result point on the flight at the result time; one-way delay = the smallest recent fire-request delay, a stamp ahead counts as 0, old samples fall back to half the round trip, rewind capped at 250 ms; invalid `projectile_radius` refused). E2E `host_hits` + `client_hits` (testing_diagnostics.md "Player hits"): local ENet: standing targets 9/9 head, 9/9 body, 9/9 head from the client; strafing targets (1.2 s each way, 10 m, 60 m/s) the host's leads 19/29 on target, steady 19/19, the client's 21/29, steady 18/18 (rewind 103 ms); under 80 ± 30 ms lag and 5 % loss: standing 9/9 each, the host's leads steady 16/16, the client's steady 18/18 (rewind 174 ms); every miss was a reversal during the flight; no stray results, one result per shot. Real EOS and human-perceived fairness: HUMAN TEST REQUIRED.

**Decisions:** PBZ-039 — world ties win (no hits through walls), players tested with the real ball radius, world with its centre (8.6 mm, imperceptible); rewind fixed at launch; muzzle guard against any recent eye rather than the host's current copy only (no lost shots when strafing around a corner); the view delay from the minimum fire-request delay instead of half the ping round trip (matches what the client's buffers show; measured on the shots' own path); a strafing duel judged on "steady" shots (target kept its seen velocity during the flight) because no lead can predict a reversal mid-flight.

## Shot results (PBZ-040)

**One terminal result per shot (GAME.md §4.2, CMB-06, CMB-20):** every accepted shot ends exactly once in `Projectiles._finish(user, seq, result)`: its flight's result (world, body, head, out, expired), a muzzle-guard stop, a forced miss when its shooter's ledger overflows (its flight is voided), or the oldest flight dropped beyond `MAX_FLIGHTS`. There it is counted, reported as `flight_ended` (arrival order), entered in the shooter's ledger, queued for the peers and shown on the host.

**Firing-order ledger (`ShotLedger`, `game/combat/shot_ledger.gd`, host):** one per shooter (`Projectiles._ledgers`, created at its first accepted shot). Shots enter in acceptance order, which is firing order: one reliable, ordered request stream per shooter, sequence numbers checked by `ShotClock`. `resolve(seq, result)` stores the result and releases every resolved shot at the front, in order: a later close hit waits for an earlier long shot. `Projectiles.shot_resolved(user, seq, result)` announces them, each exactly once, and is the input of the accuracy chains (PBZ-041). Unknown or already resolved numbers release nothing, so duplicates cannot count twice. Bounded by `ShotLedger.CAPACITY` (192 held per shooter, above the 160 a 20 shots/s marker keeps in flight over the 8 s lifetime). When a shot would exceed it, the oldest one, always unresolved, resolves at once as a forced miss (`forced = true`, its flight voided, `ledger_overflow`). `pending_shots(user)` gives the held count. Cleared with flights and histories in `_reset` (match state and host changes): results of a voided round are never released. With the round lifecycle (PBZ-051) the reset point becomes the round end, and results carry the round identity if clients need it then. Today clients use results for presentation only.

**Result records (`ResultCodec`, `game/combat/result_codec.gd`):** 18 bytes. Fields: shooter roster order (u8); kind (bits 0–3) with `FLAG_FORCED` and `FLAG_MUZZLE` (u8); sequence (low 16 bits); target roster order and hit volume index (u8 each, 255 without a player); contact point (3 × f32). The host batches each physics frame's results into `_rpc_results(packet)` (reliable, through `WorldSync.send_gameplay`, at most 60 records = 1080 bytes per packet, below the EOS limit). Each client gets every hit and its own misses only. Clients refuse malformed or inconsistent records (`bad_results`): a player hit without a player, a miss naming one, an unknown kind or an unusable point. Records naming players they don't know count as `unknown_shooter`. Every peer announces results with `shot_result(user, seq16, {kind, target, index, point, forced, muzzle})`; the host does so for every result as it happens.

**Presentation:** `shot_result` ends the shot's ball (`PaintballView.end_ball("user/seq16")`, `ended_by_result`). The view remembers the last `MAX_ENDED_KEYS` (512) ended keys and never draws them again, because a reliable result can overtake the unreliable 30 Hz shot broadcast: for example a muzzle-guard stop, or a hit at point-blank range. PBZ-137: a world result that ends a ball still drawn here leaves its splat at the host's contact point, and a hit leaves a splat on the character (presentation.md "Paint trails and splats"). Hit feedback (markers, sounds, splats) builds on `shot_result` later (PBZ-057, PBZ-061, PBZ-135).

**No-clock guard (found by the duel):** a client that has just joined has no host clock yet. `Session.host_msec()` is NaN, and an unwrapped broadcast stamp became about −9.2e18 ms, where a 33 ms step no longer changes the value, so the ball's step loop never finished and froze the client. Now `_rpc_shots` drops broadcasts until the clock is known (`no_clock`, cosmetic only). `PaintballView.add_ball` refuses stamps beyond `MAX_STAMP` (1e12 ms). The view and `ProjectileFlight.advance` also end a ball or flight whose step cannot advance, instead of looping.

**Tests:** unit `test_shot_ledger`: a close hit waits for the earlier long shot; duplicates and unknown shots release nothing; 50 randomized arrival orders release every shot once in firing order; bounded, with the oldest named for a forced miss; repeated numbers ignored; cleared. Unit `test_result_codec`: hits and misses round-trip with flags; 60 records = 1080 bytes (RPC argument within the EOS limit); oversized and partial packets refused; inconsistent records refused. Unit `test_paintball_results`: a result ends its ball; a late broadcast of an ended shot is not drawn; remembered keys bounded; huge unusable times refused or ended, never looped. The E2E duel (`host_hits`/`client_hits`, PBZ-040 parts) passed on local ENet:
- Firing order: a lob over the client and then a direct head shot ended [direct, lob] but were released [lob, direct].
- Ledger: all 87 results released once in firing order; ledgers ended empty, without overflow.
- Client deliveries: 38/38 own results (31 hits, 7 misses), 38/38 hits on it, no other player's misses, no ball left.

Real EOS delivery: HUMAN TEST REQUIRED.

**Decisions:** PBZ-040:
- A per-shooter ledger released in acceptance order (= firing order on one ordered stream) rather than sorting by stamps.
- Overflow resolves the oldest as a forced miss and voids its flight, so there is still exactly one result.
- Results are batched per physics frame and reliable (small, and they matter), instead of piggybacking on the unreliable broadcast.
- Misses go only to the shooter (others end those balls at world geometry themselves).
- No round identity until rounds exist (PBZ-051): host-side resets already discard voided rounds.

## Accuracy chains and eliminations (PBZ-041 to PBZ-044)

**Rule (GAME.md §4.2, BALANCE.md §7, CMB-01 to CMB-05, CMB-07):** five consecutive enemy hits on one target eliminate it, and so do three consecutive headshots. Configuration: `BalanceConfig.hits_to_eliminate` (5) and `headshots_to_eliminate` (3), both fixed rules.

**Headshot counter (PBZ-042):**
- A chain counts hits and consecutive headshots.
- A head hit advances both counters. A body hit advances the hit counter and resets the headshot counter. A headshot counts as one hit, never two.
- Reaching `headshots_to_eliminate` eliminates with cause &"headshots"; reaching `hits_to_eliminate` eliminates with cause &"hits". When one hit reaches both limits (for example body, body, head, head, head), the cause is &"headshots".
- Worked examples (unit test): head, head, body, head gives hits 4 and heads 1; adding a body hit is a five-hit elimination. Head, head, head is a headshot elimination. Head, head, body, head, head is a five-hit elimination with heads 2.
- Headshot points and bonuses are scoring (PBZ-050).

**Interruptions (PBZ-043, CMB-04, CMB-05; owner policy of 2026-12-07):**
- Only an enemy hit continues a chain. `Combat.outcome_of(user, result, present, teammates)` sorts each resolved shot:
  - MISS: a world contact, leaving the arena, expiry, a forced miss (ledger overflow) or a muzzle-blocked shot (it ends on the wall);
  - SELF: the shooter's own volumes (a ball that comes back to it: fired upwards and falling, or through portals, PBZ-102; PBZ-048);
  - GONE: a player no longer in the match world, still loading the arena, counting down to a respawn or away (PBZ-116: a reserved player's frozen body; `Combat.target_present`), though Projectiles keeps no pose of the last three, so balls pass through them;
  - FRIENDLY: a teammate;
  - ENEMY_HIT: anyone else.
- Every outcome other than ENEMY_HIT interrupts the shooter's chain completely (`AccuracyChains.interrupt`, both counters to nothing) and is counted (`stats.misses`, `friendly_hits`, `self_hits`, `gone_hits`, `interrupted`). PBZ-055: another player's hit on a spawn-protected player is PROTECTED (`stats.protected_hits`; before the friendly and stale rules), never counted, and its impact never pushes (`stats.protected_impacts`; match.md "Spawn protection"). A chain that existed reports `chain_changed` with zero counts and the outcome.
- Friendly and self-hits never count as enemy hits, so they can never build a chain or eliminate. Their knockback: "Knockback from hits" (PBZ-047, PBZ-048).
- Target change: a hit on another enemy starts a new chain on it at one; the previous target's chain is gone and does not resume.
- An interruption touches only the shooter's own chain, never another attacker's.
- `Combat.apply(user, outcome, target, head)` (host) applies one outcome in firing order; the unit test drives it directly.

**Lives and unique deaths (PBZ-044, CMB-07):**
- Every death is bound to one life (`GameState` lives, architecture.md "Authoritative identifiers"). The host begins a player's first life when it first enters the match world (`WorldSync.player_added`, life 0) and the next one at the respawn after every death, combat or void (`_on_player_eliminated` starts the countdown, `Respawns` begins the life when it ends; PBZ-053, match.md "Death and respawn"; developer timing `respawn = 0`: at once). A returning player keeps its life. `Combat.begin_life(user)` records the host time it began (`_life_since`).
- Chains are bound to one life of their target (`AccuracyChains` chain `{target, life, hits, heads}`); a hit on another life starts a new chain.
- Flight results carry `fired` (the shot's stamp). An enemy hit from a shot fired before the target's current life began is STALE: counted (`stats.stale_hits`), it interrupts like a hit on another target and never counts. Balls in flight at a death therefore cannot touch the next life, and a later attacker's final shot at a dying target gives no second death.
- A life dies at most once: `_dead` remembers eliminated lives (`GameIds.life_key`; `MAX_DEAD_LIVES` 1024, oldest forgotten), and `_eliminate` refuses an elimination of a dead or non-current life (`stats.duplicate_deaths`). One death, one credit.
- Duplicated impacts cannot arise. Clients send only fire requests; the host computes every impact. `ShotClock` refuses repeated or replayed requests (REPEATED, E2E "fire": forged requests refused). `ShotLedger` releases each accepted shot exactly once (unit `test_shot_ledger`).
- Projectiles forgets a player's pose history at every host teleport (`WorldSync.player_teleported`: elimination, recovery, placement). No hit can land on a pose from before the jump, and no pose is interpolated across it. Rewound times before the first new sample use the new position.
- Recovery: lives are recovered with GameState. `_life_since` and `_dead` are transient like the chains: after a host change every new shot postdates the voided flights.

**Combat (autoload, `game/combat/combat.gd`, host):**
- It takes every resolved shot from `Projectiles.shot_resolved`, so shots count in firing order per shooter, never in arrival order.
- A body or head hit counts as an enemy hit when the target is a world player, the shooter is still in the roster, and the target is neither the shooter nor its teammate (`Combat.is_enemy`; FFA: everyone else).
- Each enemy hit goes to `AccuracyChains.enemy_hit(attacker, target, head)` (`game/combat/accuracy_chains.gd`, plain data). A hit on the chain's target continues the chain; a hit on another enemy starts a new chain at one. `chain_changed(attacker, {target, hits, heads, eliminated, cause})` reports each change.
- The eliminating hit closes the chain, so the shooter's next shot starts from nothing. The elimination:
  - takes one `GameState.host_next_event()` id;
  - calls `WorldSync.eliminate(victim, cause)`: counted in `stats.hit_eliminations`, teleport reason "hits" or "headshots", `player_eliminated(victim, cause)` on the host and on the victim's machine; the victim goes to its fixed assigned spawn and counts down to its respawn there, as after void falls (PBZ-053);
  - is announced to every client with `_rpc_eliminated(event, victim, attacker, cause)` (reliable). Clients check the ids and the cause.
- Every peer emits `eliminated(victim, attacker, cause, event)`. The victim's HUD shows a notice ("Eliminated by …"); every peer's kill feed lists the elimination with its cause (PBZ-148, presentation.md "Kill feed"); the eliminator's banner and confirmation are HitFeedbackView's (PBZ-131, PBZ-148).
- Any elimination of a player (hits or void) and its departure (`WorldSync.player_removed`) end the chains aimed at it and its own (`AccuracyChains.end_player`). A second attacker's unfinished chain therefore cannot carry into the next life.
- `WorldSync.eliminate_void` now goes through the same `eliminate(user, cause)` path (`ELIMINATION_REASONS`: "void", "hits", "headshots").

**Recovery:** chains are transient, like the projectiles they count. They reset with the match world, when a session ends, at any host change and with every new arena (PBZ-179: `arena_replaced` resets chains, attribution and multi-kill runs, and the host begins a new life for every player). Shots in flight are voided at a host change, so a chain could not continue consistently. A reset can only lose progress toward an elimination, never create one. Elimination event ids come from GameState, which is recovered (architecture.md "Authoritative identifiers").

**Diagnostics:** F3 "Combat: chains · enemy hits, misses, friendly, self · interrupted · eliminations (announced, received, refused)" (`Combat.describe()`). `Combat.enabled = false` (host) ignores resolved shots. Only tests set it (the PBZ-039 duel keeps its targets on the lane); the F5 developer menu (PBZ-153) may expose it.

**Tests:**
- Unit `test_accuracy_chains`: four hits do not eliminate; the fifth eliminates once and closes the chain, and a later hit starts at one; a hit on another enemy starts a new chain at one; a death ends the chains aimed at the player and its own while other chains continue; enemy relation.
- Unit `test_chain_interruptions` (PBZ-043): outcome classification of every result kind; four hits, a miss, then a hit gives 1, 2, 3, 4, 0, 1, with another shooter's chain untouched (CMB-04); head, head, then a miss, friendly, self or departed hit resets both counters every time; another enemy starts a new chain and the old one does not resume; friendly hits never build a chain or eliminate (CMB-05).
- Unit `test_life_bound_deaths` (PBZ-044): a shot fired before the current life began is stale (friendly stays friendly); a chain belongs to one life; two attackers with four hits each, the first one's fifth kills and the second's later shot, fired at the dead life, is stale: one death; a second elimination of the same life refused; remembered lives bounded.
- Unit `test_headshot_chains` (PBZ-042): head ×3 counts 1/1, 2/2, 3/3 and eliminates on the third; head, head, body, head, body counts hits 1-5 and heads 1, 2, 0, 1, 0, eliminated at the fifth (cause hits); head, head, body, head, head is a five-hit elimination; both limits at once count as headshots; headshots on another enemy start a new chain.
- ENet duel `host_chains`/`client_chains` (regression `chains`, ENet only also `chains_impaired`). Each phase places both players on the lane; the shooter fires single shots at the standing target, each after the previous one resolved. The host checks the chain after every hit, that the target stands until the last shot, and one elimination with the expected cause (chain closed, target at its spawn):
  - host, five body shots: 1/0 … 5/0, cause hits (the client confirms: told by the host, back at its spawn);
  - client, five body shots across the network: the same, the host eliminated;
  - host, head ×3: 1/1, 2/2, 3/3, cause headshots (CMB-02);
  - client, head, head, body, head, body: 1/1, 2/2, 3/0, 4/1, 5/0, cause hits (CMB-03);
  - host, four body hits, a miss 2.5 m beside the client, five body hits: 1/0 … 4/0, 0/0, 1/0 … 5/0, cause hits, the client standing until the last shot (CMB-04);
  - client, head, head, miss, head, head, head: 1/1, 2/2, 0/0, 1/1, 2/2, 3/3, cause headshots.
  - The client was told of all six eliminations exactly as the host announced them.
  - Friendly hits and target switches need teams or a third player: covered by the unit tests here; the E2E checks come with friendly knockback (PBZ-047).
  - PBZ-044 burst (`_chains_burst`, CMB-07): 10 shots at 20 shots/s at the client's torso (about three balls in the air). At the elimination the test puts the new life straight back on the lane, so the balls fired at the dead life hit it. Measured: chain 1/0 … 5/0 eliminated, then 3 stale hits and a fresh chain 1/0, 2/0 from the shots fired after the death; one elimination, the client's life +1, no duplicate death.

Real EOS: HUMAN TEST REQUIRED.

## Knockback from hits (PBZ-045 to PBZ-048)

**Rule (GAME.md §4.3, BALANCE.md §4, CMB-10, CMB-11):**
- Every enemy impact pushes the target along the ball's actual incoming direction in three dimensions, including its arc: never the shooter's facing, never horizontal only.
- The push is constant: the base impact (`BalanceConfig.base_impact_delta_v`, 5 m/s). It never grows with later hits of a chain, headshots or the aura.
- Delivery: PBZ-024's `WorldSync.apply_impulse` (movement.md "External impulses"). The owner applies the push in its own simulation, the host credits it to its movement check, and player input stays available.

**Implementation (host):**
- `ProjectileFlight.velocity_at(ms)` gives the ball's velocity; `Projectiles._end_flight` adds it to every flight result as `velocity` (with `fired`, PBZ-044).
- `Combat._on_impact` takes `Projectiles.flight_ended` (arrival order). The push happens when the ball arrives, not at the firing-order release of the chains; BALANCE.md §7: "Host applies physical impact immediately when valid".
- For a body or head hit on a world player (`Combat.pushes`: an enemy, a teammate or the shooter itself), it calls `Combat.knock(attacker, target, incoming)` = `WorldSync.apply_impulse(target, Combat.impact_for(attacker, target, incoming))`, counts `stats.knockbacks` and emits `knocked(attacker, target, delta_v)`.

**Purchased force and resistance (PBZ-046, BALANCE.md §4, CMB-12):**
- `Combat.impact_for(attacker, target, incoming)` passes the attacker's Knockback level and the target's Resistance level (`Builds.level_of`, host-authoritative builds) to `BalanceConfig.impact_velocity`: base × `outgoing_factor(A)` × `resistance_factor(R)`, with configuration keys `base_impact_delta_v`, the KNOCKBACK and RESISTANCE upgrade effects (0.25 per level) and `max_impact_delta_v` (progression.md "Balance configuration").
- Each Resistance level reduces less than the one before, and resistance never reaches immunity; equal levels cancel, so an attacker with more Knockback always counters a defender's Resistance. No purchase ceiling.
- A formula value beyond `max_impact_delta_v` (60 m/s) is limited to it and counted (`stats.knockback_clamps`, a warning at most once a second, F3 "knockbacks (clamped)"). The safety envelope of movement.md then holds.
- Purchases that the envelope could no longer represent are refused by the shop (SATURATED, progression.md).

**Friendly knockback (PBZ-047, GAME.md §4.3, CMB-13):**
- A teammate's impact pushes with the same formula: the shooter's Knockback level, the struck teammate's Resistance level. Friendly boosting, upwards included, is intended (`stats.friendly_knockbacks`, F3 "knockbacks (friendly)").
- It is physical only. The firing-order release classifies the shot as FRIENDLY (`Combat.outcome_of`), which never counts and interrupts the shooter's chain (PBZ-043). Teammates therefore can never eliminate each other, however many hits or headshots land.
- It earns no score, money or aura: those come only from enemy outcomes and credited eliminations (scoring events, PBZ-050).
- The relationship is decided at the impact (knockback) and at the release (chain). A team switch while a ball flies counts as of that moment (GAME.md §12). PBZ-073: a switch also ends every accuracy chain between players who became teammates, both ways (`AccuracyChains.forget_where`, `stats.chains_invalidated`); chains on players who stay opponents are kept (groups.md "Team switching in a match"). PBZ-121 verified both directions with balls in the air at the switch (ENet `teamswitch`): fired at an opponent made a teammate, a friendly hit; fired at a teammate made an opponent, a hit that starts a chain at one and scores.
- A friendly push that sends a player into a fall or a hazard gives the teammate no credit (environmental attribution, PBZ-049).

**Self-hits (PBZ-048, GAME.md §4.3, BALANCE.md §4 and §7, CMB-14):**
- A ball can come back to its shooter: fired upwards and falling back, or through a portal ("Portals (PBZ-102)": a traversal arms it at once, since it has left the shooter).
- Detection (`ProjectileFlight._self_contact`, host): the shooter is not tested with the rewind used for other players. Its `PoseHistory` is stamped on the same host-mapped clock as the ball's own time and is held at the newest state, so the shooter is tested where the host last knew it, at most its one-way delay behind.
- Arming: a ball can hit its shooter only after one whole step stayed clear of it: no contact with its volumes, and the step's end farther from its eye than its standing height (every volume, arms included, lies within that reach). The eye lies inside the head sphere, so its own body never stops a shot it fires: not downwards, not through its own arms, not while backing away. A shooter that overtakes its own ball (for example knocked forward faster than a slow barrel's ball) does run into it, as it physically would.
- The result is one terminal result per ball (one impact). `Combat.pushes` also accepts the shooter: the push uses the same formula with the shooter's own Knockback and Resistance levels (`stats.self_knockbacks`, F3 "knockbacks (self)").
- The firing-order release gives a SELF outcome, like a friendly hit: it interrupts the shooter's chain, never eliminates (any number of self-hits) and earns no score, money or aura.
- A self-push into a fall or a hazard is credited only under the last-opponent policy (PBZ-049).
- Stale impacts (shots fired at an earlier life, PBZ-044) push too: the ball physically hit the player; they still never count for chains.
- When the hit also eliminates, the push is sent first and the elimination teleport follows on the same ordered channel. The teleport resets the motion.
- `Combat.knockback_enabled = false` (host; tests and developer tools only) keeps impacts from pushing. The chain duel uses it to keep its targets on the lane. `Combat.enabled = false` (player-hits duel) turns off pushes too.

**Tests:**
- Unit `test_impact_direction`: the ball's velocity follows its arc; the push is the base impact along it, independent of the ball's speed; only the host pushes, and only players in the world.
- Unit `test_self_hits` (PBZ-048): a ball fired straight up falls back on its shooter's head after about 4 s; fired downwards, through its own arms, ahead (it hits the target in front) or while backing away at 10 m/s it never hits its shooter; the ball arms only beyond the shooter's reach (not at 40 ms, armed at 120 ms); fired at 85°, the ball comes down on its shooter waiting 4 m away (history restarting there); a self-hit pushes with the shooter's own levels along the falling ball and is a SELF outcome; it interrupts a chain of two headshots and six self-hits never eliminate.
- Unit `test_friendly_knockback` (PBZ-047): body and head impacts push teammates and enemies alike, never departed players or misses; a teammate's hit is FRIENDLY; the shared formula with the shooter's Knockback and the teammate's Resistance, upward included; six friendly hits and four friendly headshots build no chain and eliminate no one; a friendly hit interrupts the shooter's chain on an enemy.
- Unit `test_knockback_levels` (PBZ-046): through Builds levels, the BALANCE.md §4 table (100, 200, 50, 100, 150 %); Resistance 0-20 each level reduces less than the one before, never immune at 2·10⁹; equal high levels give the base and one more Knockback level exceeds it; direction unchanged; Knockback 1000 limited to 60 m/s with a counted diagnostic.
- ENet duel `host_knock`/`client_knock` (regression `knock`, ENet only also `knock_impaired`). The client is re-placed on the lane before each single shot, and the host's chain is cleared so the five-hit rule never eliminates it. Measured, all at exactly 5.000 m/s along the ball's velocity at the contact:
  - three sideways torso hits from the lane: push (4.979, −0.454, 0) each, the same every time (CMB-10);
  - from 6 m above while falling: (4.268, −2.605, 0);
  - crouched 2 m below the head: (4.878, +1.099, 0);
  - PBZ-046, sideways with the host's Knockback and the client's Resistance levels: 4/0 pushed 10.000 m/s, 0/4 2.500, 4/4 5.000, 8/4 7.500 (CMB-12).
  - The client applied exactly the nine pushes the host sent. After the sideways pushes it slid to rest 1.48 m further, and its own position and the host's view agreed within 0.1 mm, with no movement correction.

- ENet duel `host_friendly`/`client_friendly` (PBZ-047, regression `friendly`, ENet only also `friendly_impaired`). The host places the client on its own team in the lobby, then fires single shots at it on the lane, without clearing its chain. Measured, plain and with 80 ± 30 ms lag and 5 % loss:
  - six body hits: (4.979, −0.454, 0), 5.000 m/s each;
  - four headshots: (4.996, −0.189, 0), 5.000 m/s each;
  - an upward boost from 2 m below the head: (4.873, +1.118, 0);
  - with the host's Knockback 4: 10.000 m/s.
  - All twelve were friendly hits: the host held no chain, nobody was eliminated, the client kept its life and saw no elimination, and it applied exactly the twelve pushes the host sent (CMB-13).
- ENet duel `host_self`/`client_self` (PBZ-048, regression `self`, ENet only also `self_impaired`). First the host, then the client: two hits on the other player (a chain of two), then one ball at 85° with the starting barrel (24 m/s); the host moves the shooter under its descent. Measured, plain and with 80 ± 30 ms lag and 5 % loss:
  - both balls came back on their shooter's head after about 4 s, 8.4 m away;
  - each pushed its shooter by exactly 5.000 m/s along the falling ball, (0.437, −4.981, 0);
  - each was one SELF outcome: the chain of two was interrupted, nobody was eliminated, the shooter kept its life;
  - the client applied exactly the push its own ball gave it (CMB-14).

Real EOS and how knockback feels: HUMAN TEST REQUIRED.

## Environmental attribution (PBZ-049)

**Rule (GAME.md §4.4, BALANCE.md §7.1, CMB-15 to CMB-17; owner policy of 2026-12-07):**
- A fall out of the arena or contact with a lethal hazard (lava, PBZ-099: "Lethal hazards" below) is a gameplay death of one life. It is credited to the last opposing player whose impact pushed that life, however long the fall takes: there is no short timeout.
- The attribution is kept until:
  - the victim dies (any cause) or leaves the match world;
  - the victim is technically recovered (`WorldSync.player_recovered`, not a death);
  - a team change makes the attacker the victim's teammate;
  - the victim has stood continuously for `stable_ground_seconds` (BalanceConfig, 3 s) on stable ground.
- A fall, portal traversal or further knockback never clears it; one airborne frame restarts the stable time.
- Only enemy impacts from balls fired during the victim's current life attribute (`Combat.record_impact`). Friendly and self impacts never replace the last opponent, so a friendly or self push alone gives no credit; a stale ball pushes but does not attribute.
- Death without an eligible opponent is uncredited: no attribution, or the attacker is no longer an opponent or has left the session. No negative score.

**Implementation (host):**
- `FallAttribution` (`game/combat/fall_attribution.gd`): victim → {attacker, life, at, stable_since}. Pure bookkeeping on host milliseconds: `hit`, `ground(victim, stable, now)`, `attacker_of(victim, life)`, `forget`, `forget_where`.
- `Combat._on_impact` calls `record_impact` after every push.
- `Combat._physics_process` feeds `ground` for each attributed victim from `Combat.on_stable_ground(player)`: the player is grounded (the host's own simulation, or a remote player's reported `FLAG_GROUNDED`) and the surface under its feet is `SurfaceDefinition.stable`. That field is true by default (moving platforms count). The crumbling stone of collapse bridges sets it false (surface `crumble`, PBZ-098: a tile can give way under a victim pushed onto it; generation.md "Breaking and collapsing bridges"); walkable hazard surfaces will too (M06).
- `Groups.changed` → `_on_relationships` clears attributions whose attacker is no longer an opponent.
- `WorldSync.player_eliminated` with an environmental cause (`Combat.ENVIRONMENTAL_CAUSES` = [&"void", &"lava"] since PBZ-099) → `_environmental_death(victim, cause)`, before the chains and the life end:
  - a life that already died is refused (`duplicate_deaths`, one death per life);
  - the attacker is credited if still an opponent and in the session (`Session.roster`, reserved players included);
  - one `GameState` event per death; announced to every peer by `_rpc_eliminated` (the attacker may be "" for an environmental cause); `eliminated(victim, attacker, cause, event)` on every peer.
- Stats: `attributed`, `attributions_cleared`, `environmental`, `environmental_credited`; F3 "environmental (credited)", "attributions (cleared)".
- HUD: the victim's notice "X knocked you into the void." / "You fell into the void." (PBZ-099: "the lava" for lava); PBZ-148: every peer's kill feed "X RING OUT · VOID Y" / "Y FELL INTO THE VOID", a star flash where the player fell out (ImpactEffects). The former owner-side void notice from `WorldSync.player_eliminated` is gone, so each death gives one notice.
- Attribution is transient like the chains: reset with the match world and at a host change. A fall in progress during a migration then becomes uncredited, never wrongly credited (documented safe reconciliation; the recovery tasks, M07, verify it).
- A respawning player (PBZ-053) is neither hit nor pushed. Spawn protection (PBZ-055, match.md "Spawn protection") blocks other players' pushes, so a protected player cannot be attributed, and a hazard death during protection is uncredited (`_environmental_death`).

**Tests:**
- Unit `test_fall_attribution`:
  - a 30 s fall keeps the last opponent, and another life has none;
  - 2.8 s on the ground, a jump and 2.8 s again: still attributed; cleared after 3 s continuously;
  - the latest opponent replaces the previous, and a relationship change clears it;
  - through Combat: an enemy impact attributes, while a later friendly or self impact and a stale ball do not;
  - a knock-off credited to the opponent, a lone fall (only a teammate pushed) uncredited, unique events, a new life without attribution;
  - a dead life is not announced twice;
  - cleared when the attacker becomes a teammate; uncredited when the attacker left.
- ENet duel `host_falls`/`client_falls` (regression `falls`, ENet only also `falls_impaired`). The client stands on top of the 8 m east perimeter wall (graybox x 48–49), with the void beyond:
  - knocked off by the host's ball (Knockback 4, fired in the air beside the wall): credited;
  - pushed along the wall top, then dropped outside 1 s later: still credited;
  - pushed along the wall top, attribution cleared after 3.01 s standing there, then dropped outside: uncredited.
  - Each was one void death of one life with its own event; the client received the same three announcements. PASS plain and with 80 ± 30 ms lag and 5 % loss.

Long real falls through generated arenas, hazards and portals: M05/M06 tasks (lava: PBZ-099 below; portals: PBZ-100 onward). Human-perceived fairness: HUMAN TEST REQUIRED.

## Lethal hazards (PBZ-099)

**Rule (GAME.md §4.4 and §9.2 "Lava and other lethal surfaces: environmental elimination with attacker attribution", PROCEDURAL_GENERATION.md §6, CMB-15, GEN-08):** contact with lava eliminates the player. It is a gameplay death of one life, credited exactly like a fall to the last opposing hitter of that life (environmental attribution above): without a timeout, cleared only by its usual rules. A lone walk into lava is uncredited. There is no damage over time and no other damage system.

**Resolution (host-authoritative):**
- `WorldSync._check_position` runs on every accepted player state (the host's own character at its send rate; each client's state as it arrives). After the void and invalid checks it asks `MatchWorld.lethal_hazard(pos)` for the hazard record whose lethal volume holds the feet. A hand-made map has none; `GeneratedArena` answers from its hazard records (`HazardKit.lethal_at`).
- **Lethal volume (lava).** The footprint prism from the pool's floor (surface − depth) to 0.3 m over its surface (`HazardKit.LETHAL_HEIGHT`; generation.md "Hazards and the void boundary"). Feet on the ground inside the footprint die. A jump whose feet stay more than 0.3 m over the surface crosses safely; the walkable ring around the pool is safe.
- **Elimination.** `WorldSync.eliminate_hazard(user, hazard)` → `eliminate(user, kind)`, with the hazard's kind (&"lava") as the cause and teleport reason. The kinds are `WorldSync.HAZARD_REASONS` (= `HazardKit.KINDS`), part of `ELIMINATION_REASONS`, so the owner treats the teleport as a death (new life, `player_eliminated`).
- **One death per contact.** The teleport to the spawn makes the dying body's later states stale (old teleport sequence), and a respawning player cannot die again.
- **Credit.** `Combat._on_player_eliminated` gives every cause in `ENVIRONMENTAL_CAUSES` (&"void", &"lava") to `_environmental_death`. It credits the attribution if the attacker is still an opponent in the session and the victim was not protected, and records one ENVIRONMENTAL_ELIMINATION score event ("RING OUT" in the feedback stream, a ring-out in the ledger). One event is announced to every peer; `Combat.CAUSES` accepts &"lava" in announcements.
- **Notice.** The victim's HUD notice: "You fell into the lava." / "X knocked you into the lava." (`MatchHud.HAZARD_PLACES`); PBZ-148: the kill feed's "RING OUT · LAVA" / "FELL INTO THE LAVA", and steam, embers and a sizzle where the player fell in (ImpactEffects).
- **Diagnostics.** `WorldSync.stats.hazard_eliminations`, apart from `void_eliminations` and `hit_eliminations`; the log names the pool ("fell into lava (lava0)").
- Nothing new is replicated or recovered: the pools are part of the arena's definition. Death, attribution and respawn use the existing sections and their documented host-change behaviour.

**Tests:**
- Unit `test_lethal_hazards`:
  - every hazard kind is an elimination reason, an environmental cause, an announcement cause and has a death notice;
  - an open arena with lava forced (the first with lava of seeds 99000 + 7k): lethal on the ground at the centre and at 80 % of the way to every footprint point; not lethal just above `LETHAL_HEIGHT` or 0.5 m beyond each point; a hand-made map has none;
  - through Combat: a lava death 12 s after an enemy hit, never 3 s of stable ground in a row (2.5 and 2.9 s), is credited to the hitter with one environmental elimination event. A lone lava death is uncredited and scores nothing; each death has its own event; the new life has no attribution.
- ENet pair `host_lava_gen`/`client_lava_gen` (regression `lava_gen`; ENet only also `lava_gen_impaired`). Lava is forced on both peers; the test uses the first seed from 4100 with a pool of at least 3 m at ×1 gravity: seed 4106, a 4.8 m pool (PBZ-104: seed 4107, a 4.6 m pool near the arena's edge, since the new profile keys re-roll every seed). The host places players on the pool's level ring, confirmed by the client's own states after the teleport. Then:
  - (A) the client walks into the lava alone: one uncredited lava death, a new life, nothing more during the next 1.5 s;
  - (B) the host hits the client across the pool; the client jumps every 0.7 s for 11 s and stays attributed. PBZ-104: the client stands on the side of the ring whose ground continues level for 5 m beyond it (the first of eight directions, the host opposite), so the hit never pushes it off the arena; at seed 4107 the old fixed side pushed it into the void (a correctly credited void death, but not the case under test); placed again, it walks into the lava: one death credited to the host 12.3–12.7 s after the hit, one 20-point environmental elimination event;
  - (C) the host walks into the lava: one uncredited death;
  - the client received the same three announcements (victim, attacker, cause, event);
  - PBZ-105 (OBJ-01): objective weights are forced to none on both peers; the arena has no objective zone or marker, and the host's hits and credited lava death score so that the host leads the round (seed 4106: host 21 points, client 0; PASS).

  3 runs, 1 of them under 80 ± 30 ms lag and 5 % loss: all PASS after the fix below, 0 duplicate deaths. The first impaired run failed because the host's proxy jumped to the placement before the client had received its teleport. The client then walked from its spawn; placements now wait for the client's own post-teleport states.
- The `falls` and `protect` pairs (void deaths, protected deaths uncredited) still PASS.

**Decisions:** PBZ-099:
- **Feet in the volume, on the host.** Lava resolution is a position class of the states the host already validates, like the void: no physics area, no client report to trust, and the same plausibility checks apply. At 20 states per second a walking player is caught within 0.4 m of the edge, inside every pool (at least 2.5 m radius). A long fast leap that crosses a pool between two states is treated as a jump over it.
- **Point tests, not swept segments.** A straight segment between two states would cut under a jump's arc and could kill a player who jumped over the edge.
- **The hazard kind is the cause.** Later lethal surfaces need only a `HazardKit` kind, an entry in `HAZARD_REASONS`, `ENVIRONMENTAL_CAUSES` and `CAUSES`, and a notice place. The unit test checks that they stay in step.
- **"RING OUT" for every credited environmental kill** in the feedback stream and ledger. The kill feed names the cause (PBZ-148: RING OUT · VOID, RING OUT · LAVA).

**Outstanding:** the fairness of the 0.3 m lethal height in play: HUMAN TEST REQUIRED; real EOS: HUMAN TEST REQUIRED.

## Score events (PBZ-050)

**Rule (BALANCE.md §7, CMB-19, SCORE-01):** the host records one score event per authoritative outcome, tied to the stable actor, the victim's life, the shot or death event and the round. Points are separate from money and aura. PBZ-056: `ScoreLedger` sums them, exactly once by event id, into the per-player and per-team round and cycle tables (match.md "Scoring ledgers").

**Interface (host):** `Combat.scored(event)`, with event = {`id`, `round`, `kind`, `actor`, `victim`, `life`, `shot`, `cause`, `parts`, `points`, `at`}:
- `id`: a unique `GameState` event id;
- `round`: `GameState.round_id()`;
- `kind`: `BalanceIds.ScoreEvent` HIT, DIRECT_ELIMINATION or ENVIRONMENTAL_ELIMINATION;
- `actor`: the stable user id;
- `life`: the victim's life;
- `shot`: the actor's shot sequence, 0 for a ring-out;
- `parts`: `BalanceIds.ScoreEvent` → points; `points` is their sum;
- `at`: host ms.

The per-player and team ledgers (PBZ-056), the feedback stream (PBZ-057) and the aura (PBZ-058) consume it. PBZ-058: a credited elimination of a player with an aura above Normal carries the victim's tier bounty as the `SHUTDOWN` part (`_kill_parts`, match.md "Power aura and bounty"). PBZ-106: objective events enter the same stream through `Combat.host_objective_event` (cause `&"zone"`, with the zone's `id`; only in live play; objectives.md): occupation gives `OBJECTIVE_SECOND` events; removals come with PBZ-108.

**Points** (`CombatScoring`, `game/combat/combat_scoring.gd`; values from `BalanceConfig.score_for`, the `score_*` keys):
- Every enemy hit, in firing order (`Combat.apply` → `_score`): HIT 1, plus:
  - HEADSHOT_BONUS 2 for a head hit;
  - DOUBLE_HIT 2 when its chain reaches 2 hits, TRIPLE_HIT 3 at 3 (once per chain: the counter only grows);
  - DOUBLE_HEADSHOT 3 whenever its consecutive headshots reach 2.
  - Five body hits: 1, 3, 4, 1, 1. Three headshots: 3, 8, 6.
- Every credited elimination: DIRECT_ELIMINATION 15 (five hits or three headshots, `_eliminate`) or ENVIRONMENTAL_ELIMINATION 20 (ring-out credited to the last opponent, `_environmental_death`). A life dies once, so it is never both.
  - The elimination's score event carries the same id as the announced death (`eliminated`), so one death gives exactly one score event.
  - Multi-kill: DOUBLE_KILL 5 for the actor's second credited elimination within `multi_kill_window` (5 s) of its previous one, TRIPLE_KILL 10 for the third; later ones earn no further bonus. The run ends after the window without a credited elimination, at the actor's death (`scoring.end_actor`) and at the round's end (`Combat._reset`; the phase machine, PBZ-051, ends rounds).
- Misses, friendly, self, departed-target and stale shots and uncredited deaths record nothing.
- Simultaneous outcomes resolve deterministically: per shooter in firing order, and one death per life (later final hits are duplicates without score).
- Stats `score_events`, `points` (F3 "score events, points").
- Clients receive no score events yet: the ledgers replicate totals (PBZ-056).

**Tests:**
- Unit `test_score_events`:
  - hit parts from BalanceConfig;
  - multi-kill: 15, 20, 25, then 15 for the fourth within the window, 15 after a gap, and 20 for a ring-out after the actor's death;
  - through Combat: five body hits 1, 3, 4, 1, 1 and an elimination of 15 sharing the death's id, with life, shot and round; three headshots 3, 8, 6 and a second kill 15 + 5;
  - misses, friendly, self, departed and stale shots record nothing; a ring-out gives 20 to the last opponent; an uncredited fall nothing;
  - eleven events with unique ids, 82 points.
- ENet chains duel (`host_chains`/`client_chains`, plain and impaired): 46 score events, one per enemy hit (39) and per elimination (7). Unique ids, every part at its configured value, and the elimination ids equal the announced death ids. Totals host 120, client 102, matching the chains played by hand count.

## Feedback stream (PBZ-057)

**Purpose (GAME.md §6, §15, BALANCE.md §7, SCORE-01, UI-05):** every player sees and hears its own hits, kills, ring-outs and removals at once, with distinct markers and sounds, its consecutive-hit counter and its achievements, readable under sustained automatic fire.

**Files:** `game/combat/combat_feedback.gd` (`CombatFeedback` autoload, after `ScoreLedger`), `game/combat/feedback_codec.gd` (`FeedbackCodec`), `ui/hud/feedback_announcer.gd` (`FeedbackAnnouncer`, presentation state), `ui/hud/hit_feedback_view.gd` (`HitFeedbackView`, in `MatchHud`); sounds `hit_body`, `hit_head`, `hit_kill`, `hit_ringout`, `hit_removal` (audio.md).

**Host stream:** one record per score event (`Combat.scored`) to its actor, in the authoritative order:
- HIT: the shooter's chain after the hit (hits and headshots, from `Combat.chain_changed`) and its milestones (headshot, double hit, triple hit, double headshot), from the event's parts;
- KILL (direct elimination; "head" when by consecutive headshots) and RING_OUT (credited environmental elimination), with double and triple kill, shutdown (the bounty part of PBZ-058) and revenge;
- REMOVAL (objective removals, PBZ-108: objectives.md "Removals") with the actor's successive removals within the multi-kill window.

Objective seconds send nothing. Every chain that ends sends CHAIN_END to its owner: an interruption (a miss, friendly, self or protected hit), an elimination of its target or of its owner, a departure. **Revenge:** a kill or ring-out of the last opponent who eliminated the actor in this arena; taken once. Announcements only: revenge, and every other announcement, adds no points (BALANCE.md §7).

**Delivery:** the host's own records at once; the others batched per frame to their player (`_rpc_feedback`, reliable, 10-byte `FeedbackCodec` records, at most 100 per packet = 1008 bytes encoded). Clients deliver each score event once (a repeated event id is dropped, `stats.duplicates`); chain ends always. Unknown players and malformed batches are refused (`stats.unknown`, `stats.bad`). `CombatFeedback.feedback(entry)` gives the local presentation {type, flags, other (user id), hits, heads, count, points, event}.

**Presentation (PBZ-131 arcade presentation, presentation.md "Combat feedback"; final sounds PBZ-148 (the confirmations and ImpactEffects), the announcer's calls PBZ-149, audio.md "Announcer"):**
- hitmarkers around the crosshair, distinct in shape and colour (GAME.md §15: white body, gold headshot, red elimination, never colour alone; `UIPalette.HIT_*`): body short white ticks (180 ms); headshot longer gold ticks with cardinal marks (260 ms); kill long red strokes in a ring with a burst of rays (480 ms); ring-out orange strokes in a dashed ring with a burst; removal cyan strokes in a square; each punches in larger for 90 ms;
- a "+N" pop-up beside the crosshair that rises and fades (points of events within 700 ms add up);
- the consecutive-hit counter under the crosshair while a chain lives: a `ChainMeter` (a cell per hit, a diamond per headshot; limits from BalanceConfig) over "Chain 3/5 · Heads 1/3 · Bob"; hidden with the crosshair while a menu, dialog or the chat owns the input;
- the announcement banner in the upper third (every line has a kind: hit, head, kill, ring_out, removal, aura, for its colour) with the other player's name under it: "HEADSHOT", "DOUBLE HIT", "TRIPLE HIT", "DOUBLE HEADSHOT", "KILL", "HEADSHOT KILL", "RING OUT", "DOUBLE KILL", "TRIPLE KILL", "SHUTDOWN", "REVENGE" (combined with " + "), "REMOVAL", "DOUBLE REMOVAL", "TRIPLE REMOVAL". Plain body hits are not announced;
- one sound per frame, the strongest event's (`Audio.play`, Effects bus).

**Bounded at a high rate (`FeedbackAnnouncer`):** one marker at a time (a stronger one replaces a weaker one, never the reverse); one announcement at a time: the same text again counts up ("HEADSHOT x3"), a more important one replaces a lesser one at once, others wait in a queue of two (the least important dropped beyond it) and shorten the current one to 420 ms (900 ms otherwise). The local player's own eliminations are no longer repeated as a notice (`MatchHud` keeps the notices of its own deaths).

**Authority and recovery:** presentation only, no StateSync section: nothing here changes the game. A host change or a new arena clears the host's chain and revenge memory (Combat clears its chains there too) and the view's state; the stream continues with the new host's events.

**Diagnostics:** F3 "Feedback: sent N (packets N), own N, received N, duplicates N, bad N, unknown N · chain ends N, revenges N"; `CombatFeedback.sent_log` (host: the last 128 records per player, `describe_record` text such as "hit 2/0 double-hit +3 #17 @1").

**Tests:**
- Unit `test_combat_feedback`: codec round trip (points saturate, event low 32 bits), a full batch in one EOS packet, malformed batches refused; from Combat's outcomes the shooter's records carry the chain and its milestones, the kill its points, then the chain ends; revenge; a miss ends the counter; a credited environmental death is a ring-out; successive removals count up, objective seconds send nothing; a client delivers each event once, chain ends always, unknown players and malformed batches refused; the announcer: 20 body hits at 20/s give no announcement, one marker and one "+20", repeated headshots count up, a kill replaces a lesser line and keeps its marker, the queue stays bounded and the most important waiting line comes next; kill, ring-out and removal lines; five distinct sounds present in the library; the view shows the line, the name, the points and the counter.
- ENet chains duel (`host_chains`/`client_chains`): everything the host sent the client arrived once and in the same order (hits with their chains, kills, chain ends), the hit and kill records of each player equal its hit and elimination events, the host's own records too, and no duplicate or malformed batch on either side.
- Not covered: how the markers, lines, counter and sounds look and sound in play, and their readability under fire: HUMAN TEST REQUIRED (no screenshot was taken: a window would disturb the owner's other use of the PC; the arcade HUD replaces this presentation).

**Decisions:** PBZ-057:
- The stream is built from the authoritative score events and chain changes, not from raw shot results, so feedback never shows an outcome the host did not count (a protected or friendly hit gives no marker) and follows the firing order.
- Chain ends are explicit records, so the counter never shows a chain the host has already closed.
- Revenge is an announcement without points (BALANCE.md §7 lists no revenge points; announcements never imply points).
- Aggregation lives in a scene-free announcer, so its bounds are unit-tested.

## Networked projectile model (PBZ-178)

**Decision (GAME.md §4.1, CMB-06, CMB-20, NET-12):** paintballs are host-authoritative projectiles with owner-predicted visuals and bounded, shooter-favoured lag compensation. PBZ-038 to PBZ-040 implement it on the prototype below; deviations must be recorded here.

1. **Fire request (owner → host, PBZ-030):** `Markers._rpc_fire(seq, stamp, origin, direction)`, reliable, one per shot: sequence number, shot time in host milliseconds (`Session.host_msec()` of the owner), eye origin and aim direction. No speed, target or hit claim. The host validates the player, cadence and clock window (`ShotClock`), origin and aim plausibility and ammunition (`Markers.apply_event`); identity comes from the transport sender.
2. **Authoritative simulation (host, PBZ-038/PBZ-039):** an accepted shot is a projectile launched at `stamp` from `origin` with `Ballistics.launch_velocity(direction, launch speed of the host's copy of the build)` (`shot_fired.velocity`). The host advances every projectile on its physics frame along the closed-form flight (`Ballistics.position_at`) from its last evaluated time to the current host time; a request that arrives late is first caught up from `stamp` (bounded by `shot_max_age_ms`, 1 s). Each step is one swept segment: world geometry by a physics ray query (current world: static, or moving parts deterministic from shared time), players by the analytic stickman volumes (`StickmanHitboxes`) posed from the pose history. First contact ends the projectile: one terminal result per shot. `projectile_lifetime` (8 s) or leaving the arena ends it as a miss.
3. **Lag compensation (host):** `Projectiles` records every player's hit-pose inputs (feet position, yaw, crouch amount, pitch) each host physics frame in a `PoseHistory` (90 samples, 1.5 s; PBZ-101: never interpolated across a cut, two consecutive samples further apart than 1.5 × max_safe_speed over their time + 0.5 m, such as a portal traversal or a teleport: the nearer sample holds): remote players as the host's proxy shows them, stamped `game/interpolation_delay_ms` (100) earlier, which is the host-mapped time of the state every client's proxy shows (same `SnapshotBuffer` mapping and delay); the host's own player at the current time. A step covering host times [t0, t1] tests each target posed at (t0 + t1)/2 − `rewind` (`PoseHistory.sweep`), where `Projectiles.rewind_ms(shooter)` = interpolation delay + the shooter's one-way delay, capped by `[online] lag_comp_max_ms` (250 ms). Decided here as half the measured round trip (`Session.pings`); PBZ-039 measures it from the shooter's fire requests instead ("Player hits (PBZ-039)", "View delay"). A lead that hits on the shooter's screen hits; beyond the cap shooters lead more. A target can occasionally be hit just after reaching cover in its own view (the accepted trade-off, bounded by the cap). The shooter is never its own target through the rewound history; self-hits are tested on the ball's own time (PBZ-048, "Self-hits"; through portals, PBZ-102).
4. **Visual projectiles (every peer, PBZ-038):** the owner draws its own paintball at once from its prediction (same origin, velocity, `Ballistics`). Every accepted shot is broadcast (below); other peers draw it fast-forwarded by `host_msec() − stamp`, so everyone sees the ball at the same host-time position. Visual balls end at world geometry locally for splats; player hits are shown only from the host's results. A lost broadcast packet loses only cosmetic balls.
5. **Terminal results (host → peers, implemented by PBZ-040, "Shot results"):** one per shot, reliable: shooter, sequence, kind (world, body, head, out, expired), target, point; the round identity joins with the round lifecycle (PBZ-051). Hits go to everyone; misses and expiries only to the shooter. Accuracy chains are updated in firing order per shooter through a bounded pending-shot ledger (a later close shot waits for an earlier long one, CMB-06): at most rate × lifetime = 160 in flight per shooter (cap 192; overflow resolves the oldest as a miss). Results of a finished round are discarded.
6. **Recovery:** projectiles in flight at a host migration or round reset are voided (no hit, no miss, no chain change), never replayed; histories and broadcast buffers are transient and reset with the match state and every host change, like the accuracy chains and attribution ("Recovery" under the chains above; PBZ-117). No StateSync section for this prototype: it holds nothing recoverable.

**Shot broadcast (prototype, `game/combat/projectiles.gd` autoload `Projectiles`, `ShotCodec`):** the host encodes each accepted shot (`Markers.shot_fired`) as a 24-byte record: roster order (u8), barrel tier (u8), sequence (u16), stamp (low 32 bits of host ms; `ShotCodec.unwrap` restores it), origin (3 × f32), direction (octahedral 2 × s16, worst error 0.0037° over 100 000 random directions). Records are batched `game/shot_send_rate` (30) times a second into `_rpc_shots(packet)` (authority → all clients, unreliable, through `WorldSync.send_gameplay` so `--net-impair` applies), at most `ShotCodec.MAX_PER_PACKET` (45) records = 1080 bytes (1088 bytes as an RPC argument, below the 1170-byte EOS limit). Clients refuse malformed packets (`bad_packets`), skip their own shots, restore the stamp and derive the velocity from the recorded barrel tier, and emit `remote_shot(user, {seq, stamp, origin, direction, barrel, velocity})`; the host emits it for other players' accepted shots too. F3 `Shots:` line (`Projectiles.describe()`).

**Bandwidth budget (eight players, all firing 20 shots/s = 160 shots/s):**
| Traffic | Size | Rate | Budget |
| --- | --- | --- | --- |
| Fire requests, client → host | one reliable RPC (~60 B + transport) | 20/s | ~1.5–2 kB/s up per client |
| Shot broadcast, host → each client | 24 B per record, ≤ 45 per packet | 160 records/s in 30 packets/s | ~4 kB/s per client, ~30 kB/s host upload |
| Hit results, host → all (PBZ-040) | 18 B (ResultCodec) | ≤ 160/s, misses only to the shooter; batched per physics frame | ≤ 20 kB/s host upload |
| Player states (inherited) | 43 B × players (38 B when measured below; PBZ-097 added the ride bytes) | 20/s (`game/player_send_rate`) | ~38 kB/s host upload with eight players (measured idle below) |
Worst case about 90–110 kB/s host upload (~0.9 Mbit/s) and 2–3 kB/s client upload; well within ordinary broadband, but real EOS relay throughput is HUMAN TEST REQUIRED.

**Measured (local ENet, one PC, 8 headless instances; not EOS evidence):** Eight players holding fire at 20 shots/s for 8 s (extreme-range barrel): 1280 shots accepted, none refused; 1280 records broadcast in 243 packets (largest 192 B = 8 records); every client received 1120 of 1120 other players' shots, delivery delay (stamp to client receipt, through the fire request and the broadcast) mean 34-36 ms, max 67 ms; host traffic 41.2 kB/s sent idle (eight player states) -> 72.0 kB/s firing, received 6.6 -> 15.2 kB/s; each client sent 2.1 kB/s and received 10.0 kB/s. An earlier run lost one whole packet at one client (1117 of 1122, 99.6 %) without impairment: unreliable datagrams on a loaded PC; hence the 99 % threshold. Four players under 80 ± 30 ms lag and 5 % loss on every peer: 640 shots accepted, none refused; clients received 94.6-95.2 % of the others' shots (26 of 518 host messages dropped by the impairment), delivery delay mean 183-186 ms, max 291 ms (two impaired hops plus batching); host 6.6 -> 14.7 kB/s sent.

**Rerun (2026-12-09, PBZ-158; local ENet, the same PC, `E2E_MAX_FPS=60`):**

- *Before the hit-test fix* ("Maximum fire-rate load"), the eight-player soak failed: the host could not keep up. Delivery delay was about 965 ms, and 435–438 of about 1300 shots were refused as too old.
- *After it:* 1283 shots accepted, none refused. Delivery delay mean 49–56 ms, max 166–237 ms; the host sent 45.4 → 78.6 kB/s.
- *Receipt still failed once:* one client drew 636 of the others' 1123 balls (56.6 %), another 98.9 %, the others 100 %. The first received 8.0 kB/s against 11.8 kB/s for the others, with no malformed or unknown records: unreliable datagrams to one peer were lost on the overloaded PC. Cause not established. A suspect is ENet's default packet throttle, which drops unreliable packets to a peer whose round trip jumps (STATUS issue).
- *Scope:* this is the cosmetic channel only; every shot and result travels reliably and is decided by the host. ENet is development-only; real EOS throughput is HUMAN TEST REQUIRED.
- *Regression:* the four-player impaired `shots` entry passes (95.4–96.3 %, delivery 181–185 ms).

**Tests:** unit `test_shot_codec` (1000 records round trip, stamps unwrap including the 32-bit boundary, direction error < 0.01°, zero direction straight ahead, unusable records refused, 45 records within the EOS limit, oversized/partial packets refused, a bad record skipped), `test_lag_compensation` (pose history bounded, interpolated, clamped, unusable and stale samples ignored, restart on a new clock; target crossing at 8 m/s 20 m away, shooter with 100 ms round trip leading the target as drawn on its screen: torso and head hits with the 150 ms rewind, misses without; the shooter never its own target; rewind 150 ms at 100 ms ping, capped at 250 ms). E2E `host_shots` + N `client_shots` (testing_diagnostics.md).

**Decisions:** PBZ-178 — host-authoritative projectiles (the host already owns shots, ammunition and results; one result per shot is simple to make exactly-once) rather than shooter-decided hits (would need trusting clients); lag compensation by rewinding targets to the shooter's view delay, capped at 250 ms, rather than none (clients at 100 ms would have to lead by an extra 150–250 ms) or uncapped (a high-ping shooter could hit players long behind cover); visual records unreliable at 30 Hz (a lost cosmetic ball is better than head-of-line delay; 30 Hz halves the packet overhead of per-frame sending for at most 33 ms extra delay, which the fast-forward hides); speed derived from the barrel tier (not sent); in-flight projectiles voided at migration rather than replayed (no duplicate or ghost hits; at most one lifetime of shots lost, once).

## Maximum fire-rate load (PBZ-158)

**Measurement (TESTING.md PERF-01, EQ-12, GEN-16; e2e `host_load`/`client_load`, testing_diagnostics.md "Maximum fire-rate load"):** eight players, the host and seven automated clients, each a separate headless process with its own profile over local ENet, capped at 60 frames per second (`E2E_MAX_FPS=60`). They play a generated portal-heavy arena (portals forced on every peer; seed 0000-0000-00808 from developer seed 4100, 8 players, 8 portals). Everyone holds fire at the highest rate: marker tier 6 with the electric feed (20 shots/s), 200 hopper and gas, extreme-range barrel (60 m/s). There are two bursts of 9.5 s with a host refill between. Each shooter aims in turn at a portal opening, at another player's chest and in a sweep. Eliminations, respawns and protection run as in play.

**PC and conditions:** Intel Core i5-7600K (4 cores, 4 threads), Windows 10, all eight processes and the owner's other programs on one PC. Headless, so no GPU work: frame times are the CPU side only, an upper envelope for a PC that runs one process. Not EOS, not eight PCs.

**Results (2026-12-09, final run; PASS):**

| | Host | Clients (7) |
| --- | --- | --- |
| Shots | 1971 accepted. 19 refused, all `RESPAWNING`: shots fired after the shooter's own elimination, before it learned of it (21 eliminations). 1971 results, none lost or duplicated: world 1165, head 169, body 58, out 579; 280 flights passed portals | every shot judged (fired = accepted + refused); one result per accepted shot |
| In flight | at most 186 flights (`Projectiles.MAX_FLIGHTS` 2048); no flight or ledger overflow | at most 181 balls drawn (`PaintballView.MAX_BALLS` 768) |
| Frames while firing | mean 17.7 ms, p50 16.7, p95 24.1, p99 46.6, max 190.8; physics 59.9 ticks/s | p99 20.5–23.6 ms, max 31–49 ms; physics 60 ticks/s |
| Projectile steps (`Projectiles.timing`) | host step 6.28 ms mean (flights 6.10, poses 0.07, sending 0.12; worst 34.6); drawn balls 0.81 ms; fire requests 0.25 ms each | drawn balls 0.64–0.77 ms per step (worst 2.3–11.1) |
| Network | sent 51.4 → 132.4 kB/s, received 8.2 → 15.2 kB/s; 1971 shot records in 543 packets (largest 312 B); 3151 results in 2604 packets | — |
| Memory | 158.9 MB idle, 160.4 MB peak, 160.3 MB after | +0.7 to +1.9 MB |
| Paint | 1164 balls on scenery, 512 drawn (the medium budget, oldest replaced); at most 6 splats on a character | 512 drawn of 1108–1157 landed |
| 62 s after the last ball | 0 splats on scenery and characters; no new orphan; +44 nodes | the same; +41 to +43 nodes |

**Final regression (PBZ-165, PBZ-169; current code):** on a quiet PC the run passed again: 2008 shots accepted, 13 refused (all fired while their shooter was counting down to a respawn), 23 eliminations, 2008 results without a duplicate, at most 182 in flight, 293 through portals; physics 60.0 ticks/s while firing, frames p95 26.4 ms, p99 68.5 ms, max 120.7 ms; memory 159.6 → 161.3 MB peak. Beside the owner's game using about 2.3 of the 4 cores (PBZ-165) it failed: physics fell to 18.4 ticks/s and 749 requests arrived too old. On one PC the eight processes need the whole CPU; this says nothing about a real eight-PC session.

The nodes left are pools made on first use, logged by a census (parent/class) and bounded:

- the positional voice pool (32, `Audio.POOL_SIZE`) and one or two other voices;
- one paint container per character;
- a portal view;
- in another run, the aura of a player on a streak.

**Finding (CMB-09) and fix:** the first runs could not sustain the load.

- *Symptom:* the host's projectile step took 27.2 ms on average (flights 27.05 ms) with at most 116 balls, the worst step 831 ms. Physics fell to 16.5–29.5 ticks/s and frame p99 to 1.1–1.7 s. Fire requests arrived late and were refused as `TOO_OLD`.
- *Not only this arena:* the PBZ-178 eight-player shot soak on the test map, which passed on the prototype, failed the same way (delivery about 965 ms, a third of the shots refused).
- *Not contention:* capped at 60 FPS, the busiest process (the host) used 0.90–0.98 of a core while firing, with the PC 60–70 % busy: bound by its own main thread.
- *Cause:* `PoseHistory.sweep` built every other player's full rewound pose (14 volumes) for every ball on every 1/60 s step, and the shooter's own for the self-hit check. Only then did `StickmanHitboxes.intersect` reject the distant ones.
- *Fix:* `PoseHistory.may_touch` first tests the step against a box and poses only the players it may touch. The box holds the target's recorded feet positions (every pose `sample` gives stands on or between them). It is grown by `StickmanHitboxes.extent` (the farthest any pose's volumes reach from the feet, sampled over crouch and pitch, plus 0.25 m) and by the ball's radius.
- *Same results:* unit `test_pose_culling` checks 20 000 random poses within the extent. 20 000 steps around wandering players with cuts (6758 of them hits) give results identical to posing everyone, with 65 % of the player tests skipped.
- *Effect:* one step of 120 balls against seven spread players takes 1.44 ms instead of 26.07 ms (unit, this PC). The host step fell from 27.2 to 6.3 ms and physics is back at 60 ticks/s.

The shot soak passes again (combat.md "Networked projectile model", measured line).

**Headless frame rate:** eight uncapped headless processes kept the four cores 90–100 % busy before anyone fired. Headless instances have no vsync and run frames as fast as they can, so the group runner's `E2E_MAX_FPS` caps them as a display would. The eight-player measurements use 60, the owner's target.

**Shot origin (CMB-08, equipment.md "Host validation"):**

- *Finding:* one run refused two shots as `BAD_ORIGIN` amid knockback and portals. The host's copy of a remote player trails the owner's latest state by the interpolation delay, and until the copy shows a push, its speed widens nothing.
- *Change:* `Markers._check_aim` also accepts an origin within the same tolerance, with the reported speed, of the eye at the owner's latest accepted state (`WorldSync.reported_motion`). That state passed the movement checks, so no new position is admitted. The muzzle guard also looks from that eye.
- *Test:* the pair `pushfire` reproduces it. Pushed straight up at 40 m/s while holding fire, 2 of 35 shots were accepted only near the latest state (refused before), and all 35 resolved once. At 20 m/s no shot needed it: the copy's lag stays just inside the 2 m tolerance.
- *Still refused:* a forged origin 60 m away; the refusal log now gives both distances.
- *Later runs:* no shot was refused for its origin, and none needed the latest state.

**Bounds verified:**

- host flights within `MAX_FLIGHTS` (2048; 8 × 20 × 8 s = 1280 possible), at most 186 seen;
- the ledger without overflow;
- drawn balls within 768 (181 seen);
- scenery splats at the effects level's budget (256/512/1024, oldest replaced): eviction is cosmetic, with no collision or gameplay state;
- character splats within `CharacterPaint.MAX_SPLATS` (6);
- splats faded to zero by `decal_fade_end_seconds` (60 s);
- no node growing with shots, hits or eliminations.

**Diagnostics:** the step times (`Projectiles.timing`: host step with poses, flights and sending; drawn balls step; each a mean and worst) appear in `Projectiles.describe()`, on the F3 `Shots:` line and in the F5 Projectile Report. `Markers.fire_usec`, `fire_requests` and `origin_from_report` count the host's judging of fire requests.

**Decisions:** PBZ-158:

- Cull players with a conservative box before posing (same results, cheaper), rather than lowering the hit-test rate or coarsening volumes, which would change hits.
- Accept origins near the owner's latest accepted state, rather than widening the base tolerance, which would admit forged origins anywhere near.
- Measure eight processes capped at 60 FPS: uncapped headless processes spend the CPU on frames no display shows.
- Keep the timing counters for diagnostics.

**Outstanding checks:**

- HUMAN TEST REQUIRED (playtest stage 4): eight players on eight PCs over EOS at maximum fire rate (frame times on each PC, real relay throughput).
- NOT RUN (headless only; PBZ-159 measured the CPU side of portal views and dense effects, generation.md "Portal views", presentation.md "Dense effects profile"): GPU frame time with full pools, trails and portals at 1920 × 1080, HUMAN TEST REQUIRED.
- Not measured separately: a crowded close-range melee. The host's step grows with balls in flight times the players near them.

## Developer diagnostics (PBZ-156)
The F5 menu's hitbox and shot-path overlay draws the volumes above as each PC poses them and traces the aim with `ProjectileFlight` itself (`DevOverlay.trace`), so it shows what the host computes; showing it is announced to every player. The physics and projectile reports read the same functions (Ballistics, `BalanceConfig.impact_delta_v`, `Projectiles`). Test targets carry these volumes for `ShootingRange`. testing_diagnostics.md "Physics, hitbox and projectile diagnostics" and "Automated clients and targets".
