class_name PlayerSounds
extends Node
## Movement sounds of one character: footsteps, jump and landing, chosen by the surface under the
## feet (SurfaceLibrary). Every peer plays them for every character it shows, driven by the
## character's own (local or interpolated) movement, so no sound messages exist and nothing plays
## twice. On the host it also emits the matching gameplay noise events (GameNoise): footsteps at
## crouch 20 % / walk 50 % / sprint 100 %, landings 80 % (NoiseConfig), times the surface's
## noise_multiplier. Volumes: docs/features/audio.md "Movement sounds".

const STEP_VOLUME_DB := {
	PlayerCharacter.Gait.CROUCH: -10.0,
	PlayerCharacter.Gait.WALK: -4.0,
	PlayerCharacter.Gait.SPRINT: 0.0,
}
const FLOOR_MASK := 1 | 4  # world, props

var player: PlayerCharacter


func _ready() -> void:
	player.footstep.connect(_on_footstep)
	player.jumped.connect(_on_jumped)
	player.landed.connect(_on_landed)


## Surface under the character (short ray down from just above the feet); fallback if none.
func floor_surface() -> SurfaceDefinition:
	if not player.is_inside_tree():
		return SurfaceLibrary.get_default().fallback
	var from := player.global_position + Vector3.UP * 0.3
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.9, FLOOR_MASK, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return SurfaceLibrary.surface_of(hit.collider) if not hit.is_empty() else SurfaceLibrary.get_default().fallback


func _on_footstep(_foot: int, gait: int) -> void:
	if not STEP_VOLUME_DB.has(gait):
		return
	var surface := floor_surface()
	Audio.play_at(surface.footstep_sound, player.global_position, STEP_VOLUME_DB[gait] + surface.footstep_volume_db, 1.0, &"footstep")
	GameNoise.emit_noise(player.global_position, player.user_id, &"footstep", GameNoise.config.step_intensity(gait),
		surface.id, surface.noise_multiplier)


func _on_jumped() -> void:
	Audio.play_at(&"jump", player.global_position + Vector3.UP, -8.0, 1.0, &"quiet")


func _on_landed(strength: float) -> void:
	if strength < 0.1:
		return
	var surface := floor_surface()
	Audio.play_at(surface.landing_sound, player.global_position, lerpf(-14.0, 0.0, clampf(strength, 0.0, 1.0)), 1.0, &"footstep")
	GameNoise.emit_noise(player.global_position, player.user_id, &"landing",
		GameNoise.config.landing * clampf(0.5 + strength, 0.5, 1.0), surface.id, surface.noise_multiplier)
