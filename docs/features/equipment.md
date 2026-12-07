# Equipment

Actual implementation. Intended rules: GAME.md §7 (equipment and resource model) and BALANCE.md §5; acceptance EQ-01 to EQ-12 (TESTING.md). Upgrade levels are stored per player by `Builds` (progression.md "Player builds"); this document describes what the equipment derived from them does. Feeding limits, reload, gas and propellant effects are added by PBZ-031 onwards; projectiles by PBZ-178/PBZ-038 (combat.md).

## Loadout (PBZ-029)

**Purpose (EQ-01):** every player starts with the same basic marker and upgrades its components; there are no weapon classes. `Loadout` (`game/equipment/loadout.gd`, `RefCounted`) is one player's marker, hopper, gas tank and barrel, derived from that player's upgrade levels and the active `BalanceConfig`. It is purely derived data: the levels are the replicated state, so every peer derives the same loadout and nothing in it is sent separately.

**Starting loadout** (`Loadout.starting()`, the loadout of an empty build): tier 0 marker (`marker_rates[0]`, 1 shot/s), gravity-fed hopper (`gravity_feed_rate`, 5/s) holding `hopper_capacities[0]` (50), CO2 tank `gas_capacities[0]` (50 shots), stock barrel `barrel_speeds[0]` (24 m/s), reload `hopper_reload_seconds[0]` (1 s). Values come only from BalanceConfig; the numbers here are today's defaults.

**Components** (`Loadout.from_levels(levels, balance = Balance.active())`; levels are `BalanceIds.Upgrade` → level, as stored by `Builds`):
| Field | Upgrade | Range | Derived values |
| --- | --- | --- | --- |
| `marker_tier` | `MARKER_TIER` | 0 … `marker_rates.size() - 1` (6) | `marker_rate()`, `marker_name()` |
| `hopper_tier` | `HOPPER_CAPACITY` | 0 … 2 | `hopper_capacity()` 50/100/200, base reload 1/1.5/2 s |
| `electric_feed` | `ELECTRIC_FEED` | 0/1 | `feed_rate()` gravity 5/s or electric (`electric_feed_rate`), `feed_name()` |
| `gas_tier` | `GAS_CAPACITY` | 0 … 2 | `gas_capacity()` 50/100/200 shots |
| `compressed_air` | `COMPRESSED_AIR` | 0/1 | `makes_vapor()` (CO2 makes the vapour puff, compressed air does not), `propellant_name()` |
| `barrel_tier` | `BARREL_TIER` | 0 … 4 | `launch_speed()` m/s, `barrel_name()` |
| `reload_level` | `RELOAD_SPEED` | 0 … the entry's maximum (4) | `reload_seconds()` = `reload_seconds_at(hopper tier, level)` |

**Effective rate (BALANCE.md §5.1, EQ-02):** `fire_rate()` = `BalanceConfig.fire_rate(marker tier, electric)` = the slower of marker and feed; `shot_interval()` = 1 / rate; `feed_limited()` is true when the hopper is the bottleneck (the shop shows it, GAME.md §7). Example: a 20/s marker on the gravity hopper fires 5/s.

**Robustness:** each tier is clamped to its table, so a level above the table (for example a corrupted value) gives the top tier and negative, nonfinite or non-numeric levels count as 0. `Builds.sanitize` already enforces the same limits before levels are stored or replicated, so this is a second line of defence for direct callers.

**Text:** `describe()` gives one line for diagnostics ("Starter marker 1/s, Gravity-fed hopper 50 (5/s), CO2 50, Stock barrel 24 m/s"); the presentation names (`MARKER_NAMES`, `BARREL_NAMES`, `FEED_NAMES`, `PROPELLANT_NAMES`) are display text for the shop and HUD, never identifiers. `to_levels()` reproduces the levels (round trip for tests and the developer menu).

**Player:** `PlayerCharacter.loadout` is refreshed with the movement statistics by `refresh_build()` whenever `Builds.changed` names the player (on every peer), so equipment and movement always follow the same build.

**Authority and replication:** none of its own (derived). Host validation of firing uses the host's copy of the same build (PBZ-030).

**Tests:** unit `test_loadout` (starting loadout values and names, bottleneck at the gravity feed, fully upgraded loadout, effective rate = min(marker, feed) at several tiers, invalid levels, levels round trip): PASS (PBZ-029). Replication to peers: see progression.md "Player builds".

**Decisions:** PBZ-029 — the loadout is derived, not stored: one source of truth (the build's levels) for movement, equipment, shop and recovery, and nothing extra to replicate or recover.

## Firing (PBZ-030)

**Purpose (GAME.md §7, EQ-02):** hold fire for automatic shots at the loadout's effective rate (`Loadout.fire_rate()`: the slower of marker and hopper feed); the host validates the timing of every shot, so no client can fire faster than its build allows and network jitter never refuses legitimate fire.

**Input:** action `fire` (left mouse button, right trigger; group Combat; held) through the inherited registry (rebindable, controls.md). `PlayerInput.fire` is read every frame; while gameplay input is blocked it is false, and a fire input still held when gameplay resumes waits for a release (`RESUME_HELD_ACTIONS`), so the click that captures the mouse or a trigger held while a menu closes never fires.

**Trigger (owner, `MarkerTrigger`, `game/equipment/marker_trigger.gd`):** `PlayerCharacter._update_trigger()` runs every physics frame of the local player (after movement; nothing while the session is frozen). Times are host-clock milliseconds (`Session.host_msec()`, sessions.md "Host clock"); nothing fires before the host clock is known (`Markers.can_stamp()`). While held, shots follow one another exactly one shot interval apart; the first press fires at once when the previous shot is at least one interval old, otherwise as soon as it is; tapping is never faster than holding. Several shots may fall in one frame (low frame rates, fast markers), each stamped at its own scheduled time, so the stamps are exact at any frame rate. After a hitch at most `CATCH_UP_MS` (100 ms) of missed shots are fired; a schedule left in the future by a clock change (new host) is pulled back to at most one interval.

**Request (owner → host):** `Markers.fire_local(player, stamp)`: sequence number (per peer, increasing for the whole session), stamp (whole host ms), origin = the eye (`aim_transform().origin`, the same on every peer for the same state) and unit direction; one reliable `_rpc_fire` per shot through `WorldSync.send_gameplay` (the development impairment applies, NET-12). The host's own shots take the same validation directly. `local_shot(seq)` fires at once on the owner for presentation (sound, animation: later tasks); the host may still refuse the shot.

**Host validation (`Markers.host_fire`, `ShotClock`):** identity from the transport sender (`request_user`), a flood budget (60 requests/s, burst 40) and type/range checks (`Wire`) first. Then the shot must come from a player in play (character present, session ACTIVE and not frozen, not away; respawn and phase rules join later), and per player (`ShotClock`, `game/equipment/shot_clock.gd`): sequence number newer than every earlier one (REPEATED); stamp no more than `online/shot_max_lead_ms` (150) ahead of the host clock (AHEAD) and no older than `online/shot_max_age_ms` (1000; TOO_OLD); at least one shot interval of the player's current build after the previous accepted shot, 1 ms rounding tolerance (TOO_FAST); a unit direction (BAD_AIM) and an origin within `online/shot_origin_tolerance_m` (2 m) + speed × (age + 0.25 s) of where the host sees the player's eye (BAD_ORIGIN; the host's view lags the owner by delay and interpolation). Spacing is judged on stamps, not arrival times: over any stretch of accepted shots, count ≤ duration / interval + 1, whatever the network does; shots delayed to be released together are placed at their stamps (the projectile simulation starts each at its own time, PBZ-178), so the clock window only bounds how far a shot can be back-dated. A refused shot still uses its sequence number. A request from another connection of the same player (reconnection, restarted game) starts a fresh `ShotClock`, since that connection numbers its shots from 1 again.

**Results:** accepted → `Markers.shot_fired(user, {seq, time, origin, direction, loadout})` (host; consumers: hopper and gas accounting PBZ-031/PBZ-032, projectiles PBZ-038), `Markers.shots[user]` += 1. Refused → `shot_refused(user, seq, reason)` on the host, `_rpc_refused(seq, reason)` to the shooter (`local_refused`), a `[combat]` warning at most once per second ("Refused a shot from <name>: faster than the marker allows."). Reconciliation of predicted ammunition after a refusal comes with PBZ-031–PBZ-034.

**Authority, replication and recovery:** `Markers` is a `GameSystem`; section `markers` v1 (SESSION) = accepted shots per player (statistics), replicated to clients on host changes only (never per shot). The cadence is not recovered: after a transfer or migration the new host starts every `ShotClock` afresh (`_on_authority`); owners keep their sequence numbers and no accepted shot is ever sent again, so nothing repeats; at most one shot can come early right after a host change. Leaving the session resets everything.

**Diagnostics:** F3 `Firing:` line (testing_diagnostics.md).

**Configuration:** fire rates from BalanceConfig through `Loadout`; network tolerances in project.godot `[online]` (`shot_max_age_ms`, `shot_max_lead_ms`, `shot_origin_tolerance_m`, read through `Product.online`); host-only decisions, so peers need not agree on them.

**Tests:** unit `test_fire_input` (bindings, group, no conflicts, release after resume, blocked input), `test_host_clock` (estimate exact from the fastest ping and half the smallest round trip, invalid samples, window follows drift, reset), `test_marker_trigger` (exact spacing and counts at 1, 3, 5, 8 and 20 shots/s at 15–144 frames/s, tapping, hitch catch-up, clock moved back, released/no clock/no interval), `test_shot_clock` (accept, rounding tolerance, repeated, ahead, too old, refused numbers used, jitter and a 600 ms stall never refuse legitimate fire, 100 back-dated requests stay within the rate bound), `test_markers_host` (player not in play, connection change, section validation and restore, reset): PASS, unit 87/0. ENet pair `host_fire:client_fire` (testing_diagnostics.md): every shot accepted and exactly spaced for host and client at 1, 5 (gravity-limited 20/s marker) and 20 shots/s, tapping not faster, nine forged requests refused and reported, two valid ones accepted: PASS, also with 80 ± 30 ms latency and 5 % loss (`--net-impair`). ENet `host_play:client_play --e2e-with-app` PASS.

**Decisions:** PBZ-030 — shots are stamped in host time (a client estimate of the host clock from the existing heartbeat) and judged on stamp spacing, so legitimate automatic fire survives jitter and retransmission stalls (a token bucket on arrival times would refuse those or allow bursts) and PBZ-178 can place every shot at its own time; the owner fires immediately (responsive) and the host refuses rather than corrects; the cadence is not recovered across host changes (documented reconciliation instead of a per-shot envelope).
