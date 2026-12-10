class_name ForceVolume
extends Area3D
## Wind or fan airflow (PBZ-022; GAME.md §9.2): a constant acceleration along `direction` (local
## axes of this node) while a character's sample point is inside. The strength is clamped to
## BalanceConfig.fan_acceleration_range; `kind` only selects presentation. Applies to players, not
## paintballs (GAME.md: "directional force on players").

enum Kind { WIND, FAN }

@export var kind := Kind.WIND
## Direction of the airflow in this node's local space (normalized when used).
@export var direction := Vector3.FORWARD
## Acceleration in m/s² (clamped to the balance range).
@export var strength := 6.0


func _ready() -> void:
	MovementEnvironment.configure_area(self)


## World-space acceleration (m/s²); zero for an invalid direction.
func acceleration() -> Vector3:
	var range_ := Balance.active().fan_acceleration_range
	var dir := global_basis * direction
	if not dir.is_finite() or dir.length_squared() < 0.000001 or not is_finite(strength):
		return Vector3.ZERO
	return dir.normalized() * clampf(strength, range_.x, range_.y)
