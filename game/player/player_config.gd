class_name PlayerConfig
extends Resource
## Gameplay parameters of the player character (authoritative values: the host validates
## movement against the same resource). Default: res://game/player/default_player_config.tres,
## chosen by project setting game/player_config. Edit it in the inspector; no code changes needed.
## Local presentation preferences (camera effects, FOV, sensitivity) live in CameraConfig and
## Settings instead, because they never affect other players.

@export_group("Movement")
@export_range(0.5, 20.0, 0.1, "suffix:m/s") var walk_speed := 3.5
@export_range(0.5, 20.0, 0.1, "suffix:m/s") var sprint_speed := 6.0
@export_range(0.2, 10.0, 0.1, "suffix:m/s") var crouch_speed := 1.5
@export_range(1.0, 200.0, 0.5, "suffix:m/s²") var ground_acceleration := 30.0
@export_range(1.0, 200.0, 0.5, "suffix:m/s²") var ground_deceleration := 40.0
@export_range(0.0, 100.0, 0.5, "suffix:m/s²") var air_acceleration := 6.0
@export_range(1.0, 60.0, 0.1, "suffix:m/s²") var gravity := 18.0
@export_range(0.0, 20.0, 0.1, "suffix:m/s") var jump_velocity := 5.6
## Grace period after leaving a ledge during which a jump still counts as grounded.
@export_range(0.0, 0.5, 0.01, "suffix:s") var coyote_time := 0.12
## A jump pressed this long before landing is performed on landing.
@export_range(0.0, 0.5, 0.01, "suffix:s") var jump_buffer_time := 0.12
@export_range(10.0, 80.0, 1.0, "suffix:°") var max_floor_angle := 46.0
## Highest step (stairs, kerbs) climbed without jumping.
@export_range(0.0, 0.6, 0.01, "suffix:m") var step_height := 0.35
@export_range(0.0, 1.0, 0.01, "suffix:m") var floor_snap := 0.35

@export_group("Body")
@export_range(0.1, 1.0, 0.01, "suffix:m") var radius := 0.3
@export_range(1.0, 2.5, 0.01, "suffix:m") var standing_height := 1.8
@export_range(0.6, 2.0, 0.01, "suffix:m") var crouch_height := 1.15
@export_range(0.5, 2.4, 0.01, "suffix:m") var eye_height := 1.65
@export_range(0.3, 1.9, 0.01, "suffix:m") var crouch_eye_height := 1.0
## Speed of the visual crouch transition (camera height, rig), in full transitions per second.
@export_range(0.5, 30.0, 0.1) var crouch_transition_speed := 7.0
## Replaceable character visuals: any scene whose root extends CharacterRig.
@export var rig_scene: PackedScene

@export_group("Look")
## Radians per pixel of mouse motion. Players override it in Settings [controls].
@export_range(0.0001, 0.02, 0.0001) var mouse_sensitivity := 0.0025
## Controller camera speed at full right-stick deflection (degrees/s, horizontal and vertical),
## before the Controller sensitivity multipliers.
@export var stick_look_speed := Vector2(180.0, 120.0)
@export_range(-89.0, 0.0, 1.0, "suffix:°") var pitch_min := -85.0
@export_range(0.0, 89.0, 1.0, "suffix:°") var pitch_max := 85.0

@export_group("Stamina")
@export_range(1.0, 1000.0, 1.0) var stamina_max := 100.0
@export_range(0.0, 200.0, 0.5, "suffix:/s") var stamina_sprint_cost := 15.0
@export_range(0.0, 200.0, 0.5, "suffix:/s") var stamina_regen := 12.0
@export_range(0.0, 10.0, 0.1, "suffix:s") var stamina_regen_delay := 1.0
## After exhaustion, sprinting resumes only once stamina is back to this value.
@export_range(0.0, 1000.0, 1.0) var stamina_resume_threshold := 25.0
## Stamina used per jump (0 disables jump stamina).
@export_range(0.0, 100.0, 0.5) var stamina_jump_cost := 5.0

@export_group("Footsteps")
## Distance covered per footstep for each gait.
@export_range(0.2, 4.0, 0.05, "suffix:m") var step_length_walk := 1.5
@export_range(0.2, 4.0, 0.05, "suffix:m") var step_length_sprint := 1.85
@export_range(0.2, 4.0, 0.05, "suffix:m") var step_length_crouch := 0.85
## Below this horizontal speed the character counts as standing still (no footsteps).
@export_range(0.0, 2.0, 0.05, "suffix:m/s") var min_step_speed := 0.4

@export_group("Interaction")
@export_range(0.5, 10.0, 0.1, "suffix:m") var interact_distance := 2.5
## Held objects float this far in front of the eyes...
@export_range(0.2, 3.0, 0.05, "suffix:m") var hold_distance := 0.6
## ...and this far below the line of sight.
@export_range(-1.0, 1.0, 0.01, "suffix:m") var hold_drop := 0.22
@export_range(0.0, 40.0, 0.5, "suffix:m/s") var throw_speed := 9.0
@export_range(0.0, 10.0, 0.1, "suffix:m/s") var drop_speed := 0.6

@export_group("Flashlight")
@export var flashlight_color := Color(1.0, 0.97, 0.9)
@export_range(0.0, 16.0, 0.1) var flashlight_energy := 3.0
@export_range(1.0, 100.0, 0.5, "suffix:m") var flashlight_range := 20.0
@export_range(1.0, 89.0, 0.5, "suffix:°") var flashlight_angle := 26.0
## Shadows from the local player's flashlight.
@export var flashlight_shadows_local := true
## Shadows from other players' flashlights (each costs a shadow map; off for low-spec PCs).
@export var flashlight_shadows_remote := false

@export_group("Flashlight glare")
## Screen glare when another player's flashlight points at this player's view (FlashlightGlare,
## visual only). false disables it (e.g. to replace it with another effect).
@export var flashlight_glare_enabled := true
## Peak strength of one flare (0..1).
@export_range(0.0, 1.0, 0.01) var flashlight_glare_intensity := 0.8
## No glare beyond this distance (also never beyond the light's own range).
@export_range(1.0, 60.0, 0.5, "suffix:m") var flashlight_glare_range := 14.0
## The flare fades out when the source is this far from the centre of the view.
@export_range(5.0, 90.0, 1.0, "suffix:°") var flashlight_glare_view_angle := 50.0
## Flare radius at full strength, as a share of the screen height.
@export_range(0.05, 1.0, 0.01) var flashlight_glare_size := 0.35
## Whole-screen haze at full glare (0 = none).
@export_range(0.0, 1.0, 0.01) var flashlight_glare_veil := 0.3
## Cap for the combined glare of several sources.
@export_range(0.1, 1.0, 0.01) var flashlight_glare_max_total := 0.85
## Smoothing time constants for the glare to rise and to fade (90 % after ~2.3 × the value; no
## flashing, fast flashlight toggling is damped).
@export_range(0.05, 2.0, 0.01, "suffix:s") var flashlight_glare_fade_in := 0.25
@export_range(0.05, 2.0, 0.01, "suffix:s") var flashlight_glare_fade_out := 0.4
## Radius of the bright lens drawn at other players' flashlights.
@export_range(0.0, 0.2, 0.005, "suffix:m") var flashlight_lens_radius := 0.035


func pitch_limits() -> Vector2:
	return Vector2(deg_to_rad(pitch_min), deg_to_rad(pitch_max))


func step_length(gait: int) -> float:
	match gait:
		PlayerCharacter.Gait.SPRINT: return step_length_sprint
		PlayerCharacter.Gait.CROUCH: return step_length_crouch
	return step_length_walk


static func load_default() -> PlayerConfig:
	var path := str(ProjectSettings.get_setting("game/player_config", "res://game/player/default_player_config.tres"))
	var config := load(path) as PlayerConfig
	if config == null:
		push_warning("Player config missing at %s; using built-in defaults." % path)
		config = PlayerConfig.new()
	return config
