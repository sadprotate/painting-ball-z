class_name Spinner
extends Node3D
## PBZ-180 (presentation.md "Environment art"): turns its children about its local `axis` at `speed`
## radians per second (fan rotors, loose coins, beacon rings). Presentation only.

@export var axis := Vector3.UP
@export var speed := 1.0


func _process(delta: float) -> void:
	if speed != 0.0 and axis != Vector3.ZERO:
		rotate_object_local(axis.normalized(), speed * delta)
