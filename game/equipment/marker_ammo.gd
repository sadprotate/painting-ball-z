class_name MarkerAmmo
extends RefCounted
## PBZ-031/PBZ-032 (GAME.md §7, BALANCE.md §5.2–§5.3, EQ-02, EQ-03, EQ-06): one player's
## ammunition: the paintballs in the hopper and the shots left in the gas tank. The same rules run
## on the host (authoritative accounting, Markers) and on the owner (prediction, replayed after
## every host acknowledgement), so both always agree when every shot is accepted. Each shot needs
## one paintball and one unit of gas; without either the marker cannot fire. Capacities come from
## the build (Loadout.hopper_capacity(), Loadout.gas_capacity(): 50/100/200 each); a fill sets both
## to full (spawn, respawn, round start). Later tasks add reloading (PBZ-033) and the gas refill
## zone (PBZ-035).

## Why a shot cannot be fired (codes match ShotClock.Refusal where they travel).
enum Lack { NONE, PAINT, GAS }

const MAX_CAPACITY := 100000

var paint := 0
var capacity := 0
var gas := 0
var gas_capacity := 0


static func full(loadout: Loadout) -> MarkerAmmo:
	var ammo := MarkerAmmo.new()
	ammo.fill(loadout)
	return ammo


## Full hopper and tank for this loadout (spawn, respawn, build change).
func fill(loadout: Loadout) -> void:
	capacity = loadout.hopper_capacity()
	paint = capacity
	gas_capacity = loadout.gas_capacity()
	gas = gas_capacity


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


func copy() -> MarkerAmmo:
	return from_wire(to_wire())


func equals(other: MarkerAmmo) -> bool:
	return other != null and to_wire() == other.to_wire()


## [paint, capacity, gas, gas capacity]
func to_wire() -> PackedInt32Array:
	return PackedInt32Array([paint, capacity, gas, gas_capacity])


## null when malformed (wrong size, negative values, more than the capacity, absurd capacity).
static func from_wire(data: Variant) -> MarkerAmmo:
	if not data is PackedInt32Array or (data as PackedInt32Array).size() != 4:
		return null
	var p := data as PackedInt32Array
	for pair: Array in [[p[0], p[1]], [p[2], p[3]]]:
		if int(pair[1]) < 0 or int(pair[1]) > MAX_CAPACITY or int(pair[0]) < 0 or int(pair[0]) > int(pair[1]):
			return null
	var ammo := MarkerAmmo.new()
	ammo.paint = p[0]
	ammo.capacity = p[1]
	ammo.gas = p[2]
	ammo.gas_capacity = p[3]
	return ammo


func describe() -> String:
	return "hopper %d/%d, gas %d/%d" % [paint, capacity, gas, gas_capacity]
