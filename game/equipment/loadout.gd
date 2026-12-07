class_name Loadout
extends RefCounted
## PBZ-029 (GAME.md §7, BALANCE.md §5, EQ-01): one player's marker, hopper, gas tank and barrel,
## derived from the player's upgrade levels (Builds) and the active balance configuration. Every
## player starts with the same basic marker: tier 0 marker (1 shot/s), gravity-fed 50-paintball
## hopper, 50-shot CO2 tank, stock barrel. Purely derived data: the levels are the replicated state,
## so every peer derives the same loadout and nothing here is sent on its own.

## Presentation names (shop, HUD, diagnostics); numbers come from BalanceConfig.
const MARKER_NAMES: Array[String] = ["Starter", "Rapid", "Sport", "Pro", "Elite", "Turbo", "Hyper"]
const BARREL_NAMES: Array[String] = ["Stock", "Extended", "Long", "Advanced", "Extreme-range"]
const FEED_NAMES: Array[String] = ["Gravity-fed", "Electric"]
const PROPELLANT_NAMES: Array[String] = ["CO2", "Compressed air"]

var marker_tier := 0
var hopper_tier := 0
var electric_feed := false
var gas_tier := 0
var compressed_air := false
var barrel_tier := 0
var reload_level := 0
var _balance: BalanceConfig


## The starting loadout (no upgrades).
static func starting(balance: BalanceConfig = null) -> Loadout:
	return from_levels({}, balance)


## Loadout of a set of upgrade levels (BalanceIds.Upgrade -> level); tiers are limited to the
## configured tables, unknown or negative levels count as 0.
static func from_levels(levels: Dictionary, balance: BalanceConfig = null) -> Loadout:
	var b := balance if balance else Balance.active()
	var l := Loadout.new()
	l._balance = b
	l.marker_tier = _tier(levels, BalanceIds.Upgrade.MARKER_TIER, b.marker_rates.size() - 1)
	l.hopper_tier = _tier(levels, BalanceIds.Upgrade.HOPPER_CAPACITY, b.hopper_capacities.size() - 1)
	l.electric_feed = _tier(levels, BalanceIds.Upgrade.ELECTRIC_FEED, 1) > 0
	l.gas_tier = _tier(levels, BalanceIds.Upgrade.GAS_CAPACITY, b.gas_capacities.size() - 1)
	l.compressed_air = _tier(levels, BalanceIds.Upgrade.COMPRESSED_AIR, 1) > 0
	l.barrel_tier = _tier(levels, BalanceIds.Upgrade.BARREL_TIER, b.barrel_speeds.size() - 1)
	var reload_spec := b.spec(BalanceIds.Upgrade.RELOAD_SPEED)
	l.reload_level = _tier(levels, BalanceIds.Upgrade.RELOAD_SPEED, reload_spec.max_level if reload_spec and reload_spec.max_level > 0 else 0)
	return l


static func _tier(levels: Dictionary, id: BalanceIds.Upgrade, top: int) -> int:
	var v: Variant = levels.get(id, levels.get(int(id), 0))
	var n := int(v) if v is int or v is float else 0
	return clampi(n, 0, maxi(0, top))


## Shots per second the marker can fire.
func marker_rate() -> float:
	return _balance.marker_rate_at(marker_tier)


## Paintballs per second the hopper can feed.
func feed_rate() -> float:
	return _balance.electric_feed_rate if electric_feed else _balance.gravity_feed_rate


## Effective shots per second: the slower of marker and hopper (BALANCE.md §5.1).
func fire_rate() -> float:
	return _balance.fire_rate(marker_tier, electric_feed)


## Seconds between shots at the effective rate.
func shot_interval() -> float:
	return 1.0 / maxf(0.001, fire_rate())


## The hopper limits the marker (the shop shows this bottleneck, GAME.md §7).
func feed_limited() -> bool:
	return feed_rate() < marker_rate()


func hopper_capacity() -> int:
	return _balance.hopper_capacity_at(hopper_tier)


func gas_capacity() -> int:
	return _balance.gas_capacity_at(gas_tier)


## Reload duration of this hopper at the purchased reload speed.
func reload_seconds() -> float:
	return _balance.reload_seconds_at(hopper_tier, reload_level)


## Projectile launch speed of this barrel (m/s).
func launch_speed() -> float:
	return _balance.barrel_speed_at(barrel_tier)


## PBZ-037 (EQ-09): effective range of this barrel (m): how far a level shot from
## `range_reference_height` flies over level ground in an arena with this gravity multiplier
## (Ballistics; bounded by the projectile lifetime). Longer barrels reach farther.
func effective_range(arena_multiplier: float = 1.0) -> float:
	return Ballistics.ground_range(Ballistics.launch_velocity(Vector3.FORWARD, launch_speed()), Ballistics.gravity(_balance, arena_multiplier),
		_balance.range_reference_height, _balance.projectile_lifetime)


## CO2 makes the vapour puff that obscures the shooter's view; compressed air does not.
func makes_vapor() -> bool:
	return not compressed_air


func marker_name() -> String:
	return MARKER_NAMES[clampi(marker_tier, 0, MARKER_NAMES.size() - 1)]


func barrel_name() -> String:
	return BARREL_NAMES[clampi(barrel_tier, 0, BARREL_NAMES.size() - 1)]


func feed_name() -> String:
	return FEED_NAMES[1 if electric_feed else 0]


func propellant_name() -> String:
	return PROPELLANT_NAMES[1 if compressed_air else 0]


## One line for diagnostics, e.g. "Starter marker 1/s, Gravity-fed hopper 50 (5/s), CO2 50, Stock barrel 24 m/s (12 m range)".
func describe() -> String:
	return "%s marker %s/s, %s hopper %d (%s/s), %s %d, %s barrel %s m/s (%d m range)" % [marker_name(), str(marker_rate()), feed_name(),
		hopper_capacity(), str(feed_rate()), propellant_name(), gas_capacity(), barrel_name(), str(launch_speed()), roundi(effective_range())]


## Levels that reproduce this loadout (round trip for tests and the developer menu).
func to_levels() -> Dictionary:
	var out := {}
	for entry: Array in [[BalanceIds.Upgrade.MARKER_TIER, marker_tier], [BalanceIds.Upgrade.HOPPER_CAPACITY, hopper_tier],
			[BalanceIds.Upgrade.ELECTRIC_FEED, 1 if electric_feed else 0], [BalanceIds.Upgrade.GAS_CAPACITY, gas_tier],
			[BalanceIds.Upgrade.COMPRESSED_AIR, 1 if compressed_air else 0], [BalanceIds.Upgrade.BARREL_TIER, barrel_tier],
			[BalanceIds.Upgrade.RELOAD_SPEED, reload_level]]:
		if int(entry[1]) > 0:
			out[int(entry[0])] = int(entry[1])
	return out
