class_name AcousticPortal
extends Node3D
## A sound connection between two zones (docs/features/audio.md "Acoustics"): a doorway, an
## opening or a corridor bend, at this node's position (centre of the opening). zone_a/zone_b are
## AcousticZone.zone_id values ("" = outside). With a door, transmission follows the door's
## synchronized state: open = this portal's transmission, closed = the door's acoustic material.

@export var zone_a: StringName = &""
@export var zone_b: StringName = &""
## Door node (game/objects/door.gd) in this opening, if any.
@export var door: NodePath
## Transmission of the open opening (1 = free).
@export_range(0.0, 1.0) var transmission := 1.0

var _door: Node


func _enter_tree() -> void:
	Acoustics.add_portal(self)


func _ready() -> void:
	_door = get_node_or_null(door) if not door.is_empty() else null


func _exit_tree() -> void:
	Acoustics.remove_portal(self)


## Current {gain, cutoff} of passing through (door state included).
func passage() -> Dictionary:
	if _door == null:
		return {gain = transmission, cutoff = Acoustics.CUTOFF_OPEN}
	return Acoustics.door_passage(_door, transmission)
