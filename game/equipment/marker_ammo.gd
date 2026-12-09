class_name MarkerAmmo
extends RefCounted
## PBZ-031/PBZ-032/PBZ-033 (GAME.md §7, §7.1, BALANCE.md §5.2–§5.3, EQ-02, EQ-03, EQ-05, EQ-06):
## one player's ammunition: the paintballs in the hopper, the shots left in the gas tank and a
## running hopper reload. The same rules run on the host (authoritative accounting, Markers) and
## on the owner (prediction, replayed after every host acknowledgement), so both always agree when
## every request is accepted.
##   - Each shot needs one paintball and one unit of gas; without either the marker cannot fire.
##     Capacities come from the build (Loadout: 50/100/200 each); a fill sets both to full and
##     cancels a reload (spawn, respawn, round start). PBZ-065: a build change only adapts the
##     capacities (adapt): no upgrade restores ammunition (BALANCE.md §6; the next round starts full).
##   - PBZ-034: a refill is a cut in host time (filled_at): an event stamped before it belongs to
##     the hopper the refill replaced and changes nothing (Markers.apply_event), so events still in
##     flight at a respawn never spend from the new hopper or restart a reload there.
##   - Reload (unlimited reserve): starts at a host-clock time and refills the hopper to capacity
##     when its duration (Loadout.reload_seconds()) has passed; firing continues meanwhile with
##     what is left. Only one reload at a time: a press while reloading changes nothing (no reset,
##     no second refill); a press with a full hopper is ignored. The tank is never refilled by a
##     reload. Completion is applied lazily: advance(time) before every event at that time, so the
##     result never depends on when a message arrived.

## Why a shot cannot be fired.
enum Lack { NONE, PAINT, GAS }

const MAX_CAPACITY := 100000
## Longest reload time left a recovery section may carry (msec).
const MAX_RELOAD_MSEC := 60000
## reload_end when no reload is running.
const NO_RELOAD := -1
## filled_at before any refill cut (a hopper full since the match began): no event is before it.
const NO_FILL := -(1 << 50)

var paint := 0
var capacity := 0
var gas := 0
var gas_capacity := 0
## Host-clock msec at which the running reload completes (NO_RELOAD: none).
var reload_end: int = NO_RELOAD
## Reloads completed (statistics and tests; not replicated).
var reloads_done := 0
## PBZ-034: host-clock msec of the last refill (NO_FILL: none); earlier events are discarded.
var filled_at: int = NO_FILL


static func full(loadout: Loadout) -> MarkerAmmo:
	var ammo := MarkerAmmo.new()
	ammo.fill(loadout)
	return ammo


## Full hopper and tank for this loadout, no reload (spawn, respawn, round start); `at` = the host
## time of the refill (PBZ-034: events stamped earlier no longer count).
func fill(loadout: Loadout, at: int = NO_FILL) -> void:
	capacity = loadout.hopper_capacity()
	paint = capacity
	gas_capacity = loadout.gas_capacity()
	gas = gas_capacity
	reload_end = NO_RELOAD
	filled_at = at


## PBZ-065: a purchased (or reset) build: the capacities follow `loadout`; the paintballs, the gas,
## a running reload and the refill cut are kept, clamped only when a capacity shrinks (a reset to
## the starting build). A reload running across a hopper upgrade fills the new capacity. True when
## anything changed.
func adapt(loadout: Loadout) -> bool:
	var next_capacity := loadout.hopper_capacity()
	var next_gas_capacity := loadout.gas_capacity()
	if next_capacity == capacity and next_gas_capacity == gas_capacity:
		return false
	capacity = next_capacity
	paint = mini(paint, capacity)
	gas_capacity = next_gas_capacity
	gas = mini(gas, gas_capacity)
	return true


## PBZ-034: an event stamped at `stamp` happened before the last refill.
func before_fill(stamp: int) -> bool:
	return stamp < filled_at


## What is missing for one more shot (the hopper is checked first).
func lack() -> Lack:
	if paint <= 0:
		return Lack.PAINT
	if gas <= 0:
		return Lack.GAS
	return Lack.NONE


func can_fire() -> bool:
	return lack() == Lack.NONE


## One shot: one paintball and one unit of gas. False (nothing spent) when either is missing.
func spend() -> bool:
	if not can_fire():
		return false
	paint -= 1
	gas -= 1
	return true


## PBZ-035: the gas tank to full (the spawn refill zone); the hopper and a running reload are
## untouched. False (nothing changes) when the tank is full already.
func refill_gas() -> bool:
	if gas >= gas_capacity:
		return false
	gas = gas_capacity
	return true


func reloading() -> bool:
	return reload_end != NO_RELOAD


## Starts a reload at host time `at` lasting `duration_msec`. False (nothing changes) while a
## reload runs or with a full hopper.
func start_reload(at: int, duration_msec: int) -> bool:
	if reloading() or paint >= capacity:
		return false
	reload_end = at + maxi(0, duration_msec)
	return true


## Applies a reload that has completed by host time `now`: hopper to capacity. True when it did.
func advance(now: float) -> bool:
	# PBZ-112: an unknown time (a client before its first ping from a new host: host_msec() NAN)
	# completes nothing; `NAN < reload_end` alone is false and would end every running reload.
	if not reloading() or not is_finite(now) or now < float(reload_end):
		return false
	paint = capacity
	reload_end = NO_RELOAD
	reloads_done += 1
	return true


## Seconds left of the running reload at host time `now` (0 when none).
func reload_left(now: float) -> float:
	return maxf(0.0, (float(reload_end) - now) * 0.001) if reloading() else 0.0


func copy() -> MarkerAmmo:
	var other := from_wire(to_wire())
	other.reloads_done = reloads_done
	return other


func equals(other: MarkerAmmo) -> bool:
	return other != null and to_wire() == other.to_wire()


## [paint, capacity, gas, gas capacity, reload end (host msec, NO_RELOAD = none), last refill (host
## msec, NO_FILL = none)]: acknowledgements to the owner, who shares the host clock.
func to_wire() -> PackedInt64Array:
	return PackedInt64Array([paint, capacity, gas, gas_capacity, reload_end, filled_at])


## null when malformed (wrong size or type, negative values, more than a capacity, absurd capacity).
static func from_wire(data: Variant) -> MarkerAmmo:
	if not data is PackedInt64Array or (data as PackedInt64Array).size() != 6:
		return null
	var p := data as PackedInt64Array
	for pair: Array in [[p[0], p[1]], [p[2], p[3]]]:
		if int(pair[1]) < 0 or int(pair[1]) > MAX_CAPACITY or int(pair[0]) < 0 or int(pair[0]) > int(pair[1]):
			return null
	if p[4] < NO_RELOAD or p[5] < NO_FILL:
		return null
	var ammo := MarkerAmmo.new()
	ammo.paint = p[0]
	ammo.capacity = p[1]
	ammo.gas = p[2]
	ammo.gas_capacity = p[3]
	ammo.reload_end = p[4]
	ammo.filled_at = p[5]
	return ammo


## Recovery form: the reload as milliseconds left and the last refill as milliseconds ago (-1: none)
## at host time `now` (another host has another clock).
func to_section(now: float) -> PackedInt64Array:
	var out := to_wire()
	out[4] = maxi(0, reload_end - roundi(now)) if reloading() else NO_RELOAD
	out[5] = maxi(0, roundi(now) - filled_at) if filled_at != NO_FILL else -1
	return out


static func from_section(data: Variant, now: float) -> MarkerAmmo:
	var ammo := from_wire(data)
	if ammo == null:
		return null
	if ammo.reloading():
		ammo.reload_end = roundi(now) + ammo.reload_end
	ammo.filled_at = roundi(now) - ammo.filled_at if ammo.filled_at >= 0 else NO_FILL
	return ammo


func describe(now: float = NAN) -> String:
	var text := "hopper %d/%d, gas %d/%d" % [paint, capacity, gas, gas_capacity]
	if reloading():
		text += ", reloading" + (" %.1f s" % reload_left(now) if is_finite(now) else "")
	return text
