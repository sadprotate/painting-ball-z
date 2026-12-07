class_name MarkerAmmo
extends RefCounted
## PBZ-031 (GAME.md §7, BALANCE.md §5.2, EQ-02, EQ-03): one player's ammunition: the paintballs in
## the hopper. The same rules run on the host (authoritative accounting, Markers) and on the
## owner (prediction, replayed after every host acknowledgement), so both always agree when every
## shot is accepted. Each shot needs one paintball; an empty hopper cannot fire. Capacity comes
## from the build (Loadout.hopper_capacity(): 50/100/200); a fill sets the hopper to it.
## Later tasks add the gas tank (PBZ-032) and reloading (PBZ-033).

var paint := 0
var capacity := 0


static func full(loadout: Loadout) -> MarkerAmmo:
	var ammo := MarkerAmmo.new()
	ammo.fill(loadout)
	return ammo


## Full hopper for this loadout (spawn, respawn, build change).
func fill(loadout: Loadout) -> void:
	capacity = loadout.hopper_capacity()
	paint = capacity


func can_fire() -> bool:
	return paint > 0


## One shot: one paintball. False (nothing spent) when the hopper is empty.
func spend() -> bool:
	if not can_fire():
		return false
	paint -= 1
	return true


func copy() -> MarkerAmmo:
	return from_wire(to_wire())


func equals(other: MarkerAmmo) -> bool:
	return other != null and to_wire() == other.to_wire()


## [paint, capacity]
func to_wire() -> PackedInt32Array:
	return PackedInt32Array([paint, capacity])


## null when malformed (wrong size, negative values, more paint than capacity, absurd capacity).
static func from_wire(data: Variant) -> MarkerAmmo:
	if not data is PackedInt32Array or (data as PackedInt32Array).size() != 2:
		return null
	var packed := data as PackedInt32Array
	if packed[1] < 0 or packed[1] > 100000 or packed[0] < 0 or packed[0] > packed[1]:
		return null
	var ammo := MarkerAmmo.new()
	ammo.paint = packed[0]
	ammo.capacity = packed[1]
	return ammo


func describe() -> String:
	return "hopper %d/%d" % [paint, capacity]
