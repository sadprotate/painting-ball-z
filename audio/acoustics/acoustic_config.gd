class_name AcousticConfig
extends Resource
## Acoustic propagation parameters (docs/features/audio.md "Acoustics"). Default resource:
## res://audio/acoustics/default_acoustic_config.tres (project setting audio/acoustic_config).

## Master switch: false = every positional sound uses distance only (Batch 02 behaviour).
@export var enabled := true
## Physics layers that carry acoustic surfaces (1 = world; doors are on it too).
@export_flags_3d_physics var ray_mask := 1
## Material of world bodies without meta `acoustic_material`: solid walls block by default.
@export var default_material: StringName = &"solid"
## Materials addressable by id from meta `acoustic_material` (the id &"none" means transparent).
@export var materials: Array[AcousticMaterial] = []
## Closed-door transmission for doors without their own acoustic_material.
@export var door_material: AcousticMaterial

@export_group("Indirect paths")
## Gain and cutoff factor applied at every portal on an indirect path (bends lose energy and
## high frequencies); more portals = quieter and duller.
@export_range(0.0, 1.0) var portal_gain := 0.8
@export_range(0.05, 1.0) var portal_cutoff_factor := 0.6
## Most portals on one path (zone chains are precomputed up to this depth).
@export var max_portals := 4
## Same zone, direct path obstructed (pillar, building, free-standing wall): sound goes around.
@export_range(0.0, 1.0) var around_gain := 0.35
@export var around_cutoff_hz := 1800.0
@export var around_distance_factor := 1.2

@export_group("Evaluation")
## Raised source point for rays (floor-level sources such as footsteps must not hit the floor).
@export var source_lift := 0.3
@export var max_ray_hits := 6
## Cached results (voices, emitters) are recomputed at this interval or after moving this far.
@export var update_interval_sec := 0.1
@export var update_distance := 0.5
## Smoothing of gain, cutoff and apparent position of continuous sources (no clicks or jumps).
@export var smoothing_sec := 0.15
## One-shot low-pass buckets (Hz); a muffled one-shot plays on the nearest shared bucket bus.
@export var one_shot_cutoffs: PackedFloat32Array = [6000.0, 3000.0, 1500.0, 800.0, 400.0]


static func load_default() -> AcousticConfig:
	var path := str(ProjectSettings.get_setting("audio/acoustic_config", "res://audio/acoustics/default_acoustic_config.tres"))
	var config := load(path) as AcousticConfig
	if config == null:
		push_warning("AcousticConfig: %s missing; using built-in defaults." % path)
		config = AcousticConfig.new()
	return config


func material(id: StringName) -> AcousticMaterial:
	for m in materials:
		if m != null and m.id == id:
			return m
	return null
