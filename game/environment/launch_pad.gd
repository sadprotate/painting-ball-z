class_name LaunchPad
extends Area3D
## Launch pad (PBZ-022; GAME.md §9.2 "Launch pads: propel players"): a character entering the
## trigger area has its velocity replaced by launch_velocity(), once per entry (it must leave the
## area to be launched again). The directional speed is clamped to launch_pad_speed_range; runtime
## upward speed is at least sqrt(2 * normal gravity * launch_pad_vertical_rise). Environmental
## gravity still changes the flight. The trigger is the area's collision shape.

const MIN_LIFT := 0.25

## Launch direction in this node's local space (normalized when used).
@export var direction := Vector3.UP
## Launch speed in m/s (clamped to the balance range).
@export var speed := 16.0


func _ready() -> void:
	MovementEnvironment.configure_area(self)


## World-space launch velocity (m/s).
func launch_velocity() -> Vector3:
	var range_ := Balance.active().launch_pad_speed_range
	var dir := global_basis * direction
	if not dir.is_finite() or dir.length_squared() < 0.000001:
		dir = Vector3.UP
	dir = dir.normalized()
	if dir.y < MIN_LIFT:
		var flat := Vector3(dir.x, 0.0, dir.z)
		flat = flat.normalized() if flat.length_squared() > 0.000001 else Vector3.ZERO
		dir = (flat * sqrt(1.0 - MIN_LIFT * MIN_LIFT) + Vector3.UP * MIN_LIFT).normalized()
	var s := clampf(speed, range_.x, range_.y) if is_finite(speed) else range_.x
	var launch := dir * s
	var balance := Balance.active()
	launch.y = maxf(launch.y, sqrt(2.0 * balance.gravity * balance.launch_pad_vertical_rise))
	return launch
