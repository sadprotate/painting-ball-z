# Equipment

Actual implementation. Intended rules: GAME.md §7 (equipment and resource model) and BALANCE.md §5; acceptance EQ-01 to EQ-12 (TESTING.md). Upgrade levels are stored per player by `Builds` (progression.md "Player builds"); this document describes what the equipment derived from them does. Firing, feeding, reload, gas and propellant effects are added by PBZ-030 onwards.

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
