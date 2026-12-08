class_name SurfaceDefinition
extends Resource
## One physical surface type (docs/features/interactions.md "Surfaces"). Add a surface by
## creating another .tres with this script and listing it in the SurfaceLibrary resource; tag
## colliders with meta "surface" = id. Sound ids refer to audio/audio_library.tres entries.

@export var id: StringName = &"concrete"
@export var display_name := "Concrete"
@export_group("Sounds")
@export var footstep_sound: StringName = &"step_concrete"
@export var landing_sound: StringName = &"land_concrete"
## Played when an object hits this surface (volume and pitch scaled by impact strength).
@export var impact_sound: StringName = &"impact_concrete"
@export var footstep_volume_db := 0.0
@export_group("Gameplay")
## Multiplies gameplay noise loudness for movement on this surface (GameNoise).
@export var noise_multiplier := 1.0
@export_group("Movement")
## PBZ-022 (GAME.md §9.2 "Ice: reduced friction"): ground acceleration and braking on this surface
## use BalanceConfig.ice_friction_factor (the factor itself is a balance value, not stored here).
@export var slippery := false
## PBZ-049 (BALANCE.md §7.1): standing on it continuously for `stable_ground_seconds` clears fall
## attribution (moving platforms included). False for collapsing and hazard surfaces (M06).
@export var stable := true
