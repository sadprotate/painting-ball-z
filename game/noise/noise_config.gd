class_name NoiseConfig
extends Resource
## Gameplay noise tuning (game/noise/default_noise_config.tres, project setting game/noise_config).
## Intensity is 0..1 loudness relative to sprinting; radius = intensity * full_radius, multiplied
## by the surface's noise_multiplier. Independent of audio volume, mute and occlusion.

## Hearing radius (m) of an intensity 1.0 event (sprinting footstep).
@export var full_radius := 24.0
@export var crouch_step := 0.2
@export var walk_step := 0.5
@export var sprint_step := 1.0
@export var landing := 0.8
## Thrown or dropped objects: impact strength (0..1) times this.
@export var impact_scale := 1.0
## Doors, switches and other interactions.
@export var interaction := 0.35


## Footstep intensity for a PlayerCharacter.Gait value (0 for idle).
func step_intensity(gait: int) -> float:
	match gait:
		PlayerCharacter.Gait.CROUCH: return crouch_step
		PlayerCharacter.Gait.WALK: return walk_step
		PlayerCharacter.Gait.SPRINT: return sprint_step
	return 0.0


static func load_default() -> NoiseConfig:
	var config := load(str(ProjectSettings.get_setting("game/noise_config", "res://game/noise/default_noise_config.tres"))) as NoiseConfig
	return config if config else NoiseConfig.new()
