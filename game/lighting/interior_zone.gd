@tool
class_name InteriorZone
extends ReflectionProbe
## Enclosed space lit only by real Light3D sources (docs/features/interactions.md "Interior
## darkness"). Inside the box the sky's ambient light and reflections are replaced by `ambient`
## (black by default): with every lamp and flashlight off the room is completely dark, and lamps,
## spotlights and flashlights light it directly with their shadows. Outside the box the normal
## environment applies. No edge blending, so no sky light leaks onto walls or doors.
##
## Fit the box to the room: include the inner wall faces, the floor, the ceiling underside and the
## room-side face of each closed door (box edge on the door's centre plane), but not the outer wall
## faces. Generic: any map can drop one into each room that must be able to go dark.

## Ambient light inside the zone (black = only lamps and flashlights illuminate).
@export var ambient := Color.BLACK:
	set(v):
		ambient = v
		_apply()


func _init() -> void:
	_apply()


## Box from two opposite corners (local space of the parent).
func fit(min_corner: Vector3, max_corner: Vector3) -> void:
	position = (min_corner + max_corner) * 0.5
	size = (max_corner - min_corner).abs()


func _apply() -> void:
	interior = true  # no sky contribution
	ambient_mode = ReflectionProbe.AMBIENT_COLOR
	ambient_color = ambient
	ambient_color_energy = 1.0
	blend_distance = 0.0  # hard edge: no sky ambient blended in along the walls
	intensity = 0.0  # no reflections (a capture taken while lamps were on would keep glowing)
	update_mode = ReflectionProbe.UPDATE_ONCE
