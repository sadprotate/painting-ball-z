class_name WaterVolume
extends Area3D
## Water (PBZ-022; GAME.md §9.2 "Water: alters movement"): while a character's sample point is
## inside, its gait, accelerations and braking use BalanceConfig.water_movement_factor, speed above
## the water gait decays (water_drag), falls are limited to water_sink_speed and the ground jump is
## available (a swim stroke, so deep water never traps anyone). No drowning or damage. The volume
## is the area's collision shape; presentation is the arena's business.


func _ready() -> void:
	MovementEnvironment.configure_area(self)
