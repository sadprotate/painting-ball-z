class_name StickmanProportions
extends Resource
## PBZ-027: the one source of the Painting Ball Z stickman's shape (GAME.md §13, ART_DIRECTION.md §4,
## concept_art/Character Sheet.png): oversized round head with the full mask, thin stick torso and
## limbs, large gloves and boots. Hit volumes (StickmanHitboxes) and the visible character are both
## built from these values, so hitboxes follow the visible shapes and the head stays the largest
## target. Rig space: origin at the feet, facing -Z, Y up; heights are for the standing pose (the
## crouched pose is derived, StickmanHitboxes.pose). The marker is not a hit volume (movement.md
## "Stickman collision rig").

@export_group("Head")
## Radius of the head sphere, mask included (the largest hit volume).
@export_range(0.1, 0.5, 0.005, "suffix:m") var head_radius := 0.32
## The head sphere's top touches the standing height (PlayerConfig.standing_height).
@export_range(-0.2, 0.2, 0.005, "suffix:m") var head_forward := 0.0

@export_group("Torso")
@export_range(0.02, 0.2, 0.005, "suffix:m") var torso_radius := 0.07
## Pelvis (bottom of the torso stick) and shoulder heights, standing.
@export_range(0.3, 1.2, 0.01, "suffix:m") var pelvis_height := 0.76
@export_range(0.5, 1.6, 0.01, "suffix:m") var shoulder_height := 1.08
## Lowest pelvis height when crouched; the torso leans forward instead of sinking further.
@export_range(0.1, 1.0, 0.01, "suffix:m") var crouch_pelvis_min := 0.36

@export_group("Arms")
@export_range(0.01, 0.15, 0.005, "suffix:m") var arm_radius := 0.035
@export_range(0.03, 0.2, 0.005, "suffix:m") var glove_radius := 0.08
@export_range(0.0, 0.4, 0.005, "suffix:m") var shoulder_half_width := 0.12
## Holding pose relative to the shoulder pivot (between the shoulders), right side (x mirrored for
## the left): elbows out, the right hand on the grip, the left hand forward on the barrel. The arms
## rotate with the aim pitch about the shoulder line, up to arm_pitch_limit.
@export var right_elbow := Vector3(0.2, -0.16, -0.1)
@export var right_hand := Vector3(0.1, -0.1, -0.3)
@export var left_elbow := Vector3(-0.19, -0.14, -0.2)
@export var left_hand := Vector3(-0.05, -0.05, -0.46)
@export_range(0.0, 1.57, 0.01, "suffix:rad") var arm_pitch_limit := 1.2

@export_group("Legs")
@export_range(0.01, 0.15, 0.005, "suffix:m") var leg_radius := 0.035
@export_range(0.0, 0.3, 0.005, "suffix:m") var hip_half_width := 0.07
@export_range(0.02, 0.3, 0.005, "suffix:m") var ankle_height := 0.12
## Boot: a capsule from heel to toe resting on the ground.
@export_range(0.03, 0.2, 0.005, "suffix:m") var boot_radius := 0.09
@export_range(0.0, 0.3, 0.005, "suffix:m") var boot_heel := 0.05
@export_range(0.0, 0.4, 0.005, "suffix:m") var boot_toe := 0.12


## Standing head centre height for a body of `standing_height`.
func head_center_height(standing_height: float) -> float:
	return standing_height - head_radius


## One leg segment (thigh = shin), from the standing pelvis to the ankle.
func leg_segment() -> float:
	return maxf(0.01, (pelvis_height - ankle_height) * 0.5)


func torso_length() -> float:
	return maxf(0.01, shoulder_height - pelvis_height)


static func load_default() -> StickmanProportions:
	return load("res://game/player/default_stickman_proportions.tres") as StickmanProportions
