# Movement

Actual implementation. Intended rules: GAME.md §6 and BALANCE.md §3; acceptance MOV-01 to MOV-14 (TESTING.md). The inherited character (scene, capsule, cameras, step-up/step-down, crouch capsule, coyote time, jump buffer, owner-simulated sync) is described in player.md; this document covers what Painting Ball Z changes. Dodges, jump charges, aerial control, sliding, bunny hopping, gravity/surface interfaces, collisions, impulses and the extended host check are added by PBZ-015 to PBZ-026.

## Movement values (PBZ-014)

**Single source:** every gameplay movement number comes from `BalanceConfig` (progression.md "Balance configuration"); `MovementStats` (`game/player/movement_stats.gd`) resolves it for one character: `MovementStats.resolve(balance, levels, gravity_multiplier)` with the player's purchased levels (`BalanceIds.Upgrade` code → level) and the arena's gravity multiplier. `PlayerCharacter.stats` holds the current values; `refresh_movement_stats(levels, gravity_multiplier)` replaces them (the progression and arena tasks call it on the owner and on the host). `PlayerConfig` keeps only character-controller technicalities (capsule and eye heights, crouch transition, coyote time 0.12 s, jump buffer 0.12 s, max floor angle 46°, step height 0.35 m, floor snap, look limits, footstep lengths) and no longer defines walk/crouch speed, accelerations, gravity or jump speed.

| Value (BALANCE.md §3) | `MovementStats` | Source |
| --- | --- | --- |
| Normal horizontal speed 8 m/s | `move_speed` | `move_speed_at(MOVE_SPEED level)` (+8 % per level, uncapped) |
| Crouch speed 5 m/s | `crouch_speed` | `crouch_speed` × speed factor |
| Ground acceleration 55 m/s², braking 65 m/s² | `ground_acceleration`, `ground_braking` | × speed factor |
| Air acceleration 18 m/s² | `air_acceleration` | `air_acceleration_at(AIR_CONTROL level)` |
| Gravity 18 m/s² | `gravity` | `gravity` × arena multiplier (invalid multiplier → 1.0) |
| Jump launch 8 m/s (≈ 1.78 m) | `jump_speed` | `jump_speed_at(JUMP_HEIGHT level)` |

Speed factor = `move_speed / BalanceConfig.move_speed`: a movement-speed upgrade scales the whole ground gait, so a faster build reaches full speed and stops in the same time as the base build (0.145 s to 8 m/s). Levels that are not non-negative integers are ignored (a client never supplies them: the host's progression state does).

**Simulation (owner):** `PlayerCharacter._move` — wish direction from `PlayerInput.move` (analog magnitude kept; keyboard and stick diagonals never longer than 1, so a diagonal is not faster), rotated by the view yaw; ground acceleration with input, braking without; air acceleration in the air; jump with `jump_speed`, gravity `stats.gravity`. Look: mouse and right stick through one sensitivity and one inversion (controls.md), pitch limited to ±85°. Footstep lengths 2.4 m (walk) and 1.4 m (crouch) keep about 3.3–3.6 steps per second at the new speeds.

**Host check:** `WorldSync` limits the claimed velocity and the per-state movement budget with the validated character's own `stats` (`move_speed`, `jump_speed`) instead of the inherited walk speed; step height from `PlayerConfig`. PBZ-026 extends the budget for dodges, jump charges, impulses, pads, portals and gravity.

**Authority and replication:** unchanged owner-simulated model (player.md); the values themselves are not replicated: every peer computes them from the same build's balance configuration (handshake fingerprint) and the replicated levels/arena (later tasks).

**Tests:** `tests/probes/player_probe.tscn` (headless, `--fixed-fps 60`): walk 8.00 m/s, diagonal 8.00 m/s, half stick 4.00 m/s, full speed after 0.150 s (expected 0.145 s), footsteps about 6.7 in 2 s, stop without footsteps, jump height 1.85 m (expected 1.78 m within the probe's tolerance of discrete steps), single jump only, crouch 5.00 m/s, low ceiling, stairs, 30° slope walkable, 60° not, wall; course walks are distance-based (`_walk_until`) so they do not depend on the configured speed. Unit `test_movement_stats` (balance equality, BALANCE.md values, levels, speed factor, gravity multiplier and invalid multipliers, hostile levels, extreme levels finite, refresh, retired PlayerConfig fields). Look sensitivity and inversion: unit `test_controller_defaults` / `test_rebinding` (controls.md). ENet gameplay pair: movement sync and the host's speed-hack correction at the new speed.

## Dodge input (PBZ-015)

`dodge` action: Shift (either side) and LB by default, rebindable on the Keybinds/Controller pages (controls.md). `PlayerInput` records one activation per press (key echoes ignored; nothing while gameplay input is blocked: menus, chat, dialogs, unfocused window). Direction: `PlayerInput.dodge_direction()` = the normalized movement input in the character frame (keyboard gives the eight directions, a diagonal is not longer than a straight dodge; a stick keeps its exact angle at any deflection above 0.1), forward when no direction is held (owner decision, 2026-12-07). `PlayerCharacter._move` consumes the press and emits `dodge_requested(direction)` with the world-space horizontal unit direction (`PlayerCharacter.dodge_world_direction(yaw basis, local direction)`; view pitch never tilts a dodge). PBZ-016 applies the impulse, charges and recharge.

Tests: unit `test_dodge_input` (default bindings and no conflicts, eight directions, stick angle, idle forward, one activation per press, blocked input ignored, world direction under yaw); player probe "dodge request" checks the signal from the simulated character.

**Decisions:** PBZ-014 — movement numbers moved from `PlayerConfig` into `BalanceConfig`/`MovementStats` (CLAUDE.md §4.2 one source of gameplay numbers); speed upgrades scale crouch speed, acceleration and braking proportionally (responsiveness constant across builds; air control has its own upgrade). PBZ-015 — LB as the controller dodge (L3 conflicts with steering the left stick); the direction is horizontal in the view-yaw frame, so looking up or down never changes a dodge.
