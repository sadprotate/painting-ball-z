class_name AcousticMaterial
extends Resource
## How much sound passes through a surface (docs/features/audio.md "Acoustics"). Assign to a
## StaticBody3D with meta `acoustic_material` (this resource, or the id of one listed in
## AcousticConfig.materials), or to a Door's `acoustic_material`. transmission 0 blocks fully.

@export var id: StringName = &"solid"
## Linear gain of sound passing through (0 = blocks, 1 = transparent). Several surfaces multiply.
@export_range(0.0, 1.0) var transmission := 0.0
## Low-pass cutoff (Hz) for sound passing through (muffling); 20500 = none.
@export var cutoff_hz := 20500.0
