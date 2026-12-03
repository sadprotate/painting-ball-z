@tool
class_name AcousticZone
extends Node3D
## An acoustic room (docs/features/audio.md "Acoustics"): a box (size, centred on this node,
## rotation honoured) whose walls separate it from other zones. Sound reaches another zone only
## through AcousticPortals (doorways, openings, corridor bends) or through partition materials.
## Points outside every zone belong to the implicit "outside" zone. Inside one zone an obstructed
## direct path is assumed to go around the obstacle (around_gain). Nested zones: the smallest wins.

@export var zone_id: StringName = &""
@export var size := Vector3(4, 4, 4)
## Gain of sound going around an obstacle inside this zone; -1 = AcousticConfig.around_gain.
@export var around_gain := -1.0


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		Acoustics.add_zone(self)


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		Acoustics.remove_zone(self)


func contains(point: Vector3) -> bool:
	var local := global_transform.affine_inverse() * point
	var half := size * 0.5
	return absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z


func volume() -> float:
	return size.x * size.y * size.z
