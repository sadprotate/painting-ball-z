@tool
class_name OpeningLight
extends SpotLight3D
## Outside daylight entering a room through an opening (doorway, window): playtest R04,
## docs/features/interactions.md "Daylight through openings".
##
## A real, always-on SpotLight3D on the OUTSIDE of the opening, aimed into the room, with shadows.
## Walls, the header and a closed door block it like any other light (a closed door leaves the room
## completely dark), an open or half-open door lets a doorway-shaped wedge of daylight in, and
## anyone standing in the doorway casts a shadow into the room. It is never switched on or off by
## the door and is not inside the room. It stands in for the sky and bounce light a real opening
## admits: the renderer has no dynamic global illumination, so an InteriorZone room (black ambient)
## would otherwise receive no outside light at all through an open door.
##
## Placement: centred in the opening, about 0.05 m outside the outer wall face, local -Z pointing
## into the room (tilt it slightly down). The light sits in the plane of the outer wall, so it does
## not light the outside wall around the opening, and it does not light door panels
## (Door.PANEL_RENDER_LAYER), which only cast its shadow. Interior lamps and flashlights are
## unaffected.
## Cost: one shadowed spot light per opening, culled beyond its range. Tune it with the ordinary
## SpotLight3D properties (energy, colour, range, angle); the defaults below suit a doorway.

## Pale sky colour, cooler than the warm interior lamps.
const DAYLIGHT := Color(0.84, 0.88, 0.95)


func _init() -> void:
	light_color = DAYLIGHT
	light_energy = 1.0
	spot_range = 14.0
	spot_angle = 70.0
	spot_attenuation = 0.5
	spot_angle_attenuation = 1.5
	shadow_enabled = true
	shadow_bias = 0.03
	# Door panels are not lit by it (no hot spot on a closed door's outer face) but still cast its
	# shadow, which is what blocks it while the door is closed.
	light_cull_mask = 0xFFFFF & ~Door.PANEL_RENDER_LAYER
