class_name PlayerSounds
extends Node
## Movement sounds of one character: footsteps, jump and landing, chosen by the surface under the
## feet (SurfaceLibrary). Every peer plays them for every character it shows, driven by the
## character's own (local or interpolated) movement, so no sound messages exist and nothing plays
## twice. On the host it also emits the matching gameplay noise events (GameNoise): footsteps at
## crouch 20 % / walk 50 %, landings 80 % (NoiseConfig), times the surface's
## noise_multiplier. Volumes: docs/features/audio.md "Movement sounds".
## PBZ-147 (GAME.md §6, §9.2, §15, UI-09): the arcade movement's own sounds, made by
## tools/audio/make_sfx.py (groups "movement" and "environment"):
##   - a ground jump and a brighter jump in mid-air (a purchased charge: no ground just below);
##   - a dodge's whoosh (the owner's accepted dodge, another player's replicated one);
##   - a slide: its start, then a loop whose level follows the speed until it ends (the replicated
##     slide flag for other players);
##   - a hard landing's deep layer over the surface's own landing (each surface has its landing,
##     ice and crumbling stone their own steps: game/surfaces/*.tres);
##   - entering and leaving water (sampled at the feet like the movement does; not while
##     respawning or hidden: a respawn teleport is no splash);
##   - a launch pad firing: the owner's launch (PlayerCharacter.launched), another player reaching
##     a pad (its states arrive a few frames apart, so a pad within PAD_RADIUS counts);
##   - the owner passing through a portal.

const STEP_VOLUME_DB := {
	PlayerCharacter.Gait.CROUCH: -10.0,
	PlayerCharacter.Gait.WALK: -4.0,
}
const FLOOR_MASK := 1 | 4  # world, props
const JUMP := &"move_jump"
const AIR_JUMP := &"move_air_jump"
const DODGE := &"move_dodge"
const SLIDE_START := &"move_slide_start"
const SLIDE_LOOP := &"move_slide_loop"
const LAND_HEAVY := &"move_land_heavy"
const WATER_ENTER := &"move_water_enter"
const WATER_EXIT := &"move_water_exit"
const LAUNCH := &"env_launch_pad"
const PORTAL := &"env_portal_whoosh"
## A jump with ground at most this far below the feet is a ground jump (m), otherwise an air jump.
const GROUND_CHECK := 0.35
## Landing strength (0..1) from which the deep hard-landing layer plays.
const HEAVY_LANDING := 0.75
## Slide loop level (dB) from standing still (x) to SLIDE_FULL_SPEED and faster (y).
const SLIDE_DB := Vector2(-22.0, -7.0)
const SLIDE_FULL_SPEED := 12.0
## Other players: a launch pad this close to the feet (m) counts as reached.
const PAD_RADIUS := 0.6
## Sounds kept in `played` (diagnostics and tests).
const PLAYED_KEEP := 16

var player: PlayerCharacter
## The last sounds played, oldest first: {id, position, volume_db, profile} (diagnostics, tests).
var played: Array[Dictionary] = []
## The slide loop is wanted (it plays unless the audio driver is the headless dummy).
var slide_loop_on := false
var _slide_loop: AudioStreamPlayer3D
var _sliding := false
var _water := false
var _env_known := false
var _pad: LaunchPad = null


func _ready() -> void:
	player.footstep.connect(_on_footstep)
	player.jumped.connect(_on_jumped)
	player.landed.connect(_on_landed)
	player.dodged.connect(_on_dodged)
	player.launched.connect(_on_launched)
	player.traversed_portal.connect(_on_portal)
	_slide_loop = AudioStreamPlayer3D.new()
	_slide_loop.name = "SlideLoop"
	Audio.apply_profile(_slide_loop, &"footstep")
	var loop := Audio.library.get_stream(SLIDE_LOOP) as AudioStreamWAV
	if loop != null:
		loop = loop.duplicate() as AudioStreamWAV
		loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
		loop.loop_begin = 0
		loop.loop_end = int(loop.get_length() * loop.mix_rate)
		_slide_loop.stream = loop
	add_child(_slide_loop)


func _physics_process(_delta: float) -> void:
	poll()


## Surface under the character (short ray down from just above the feet); fallback if none.
func floor_surface() -> SurfaceDefinition:
	if not player.is_inside_tree():
		return SurfaceLibrary.get_default().fallback
	var from := player.global_position + Vector3.UP * 0.3
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.9, FLOOR_MASK, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return SurfaceLibrary.surface_of(hit.collider) if not hit.is_empty() else SurfaceLibrary.get_default().fallback


## Ground (world, props) at most `distance` below the feet.
func ground_below(distance: float) -> bool:
	if not player.is_inside_tree():
		return false
	var from := player.global_position + Vector3.UP * 0.3
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (0.3 + distance), FLOOR_MASK, [player.get_rid()])
	return not player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## PBZ-147: the states sounds follow (every physics frame): the slide and its loop, water, and
## for other players the launch pads they reach.
func poll() -> void:
	if player.sliding != _sliding:
		_sliding = player.sliding
		if _sliding:
			_play(SLIDE_START, player.global_position, -6.0, &"footstep")
		_set_slide_loop(_sliding)
	if slide_loop_on:
		var speed := Vector2(player.velocity.x, player.velocity.z).length()
		_slide_loop.volume_db = lerpf(SLIDE_DB.x, SLIDE_DB.y, clampf(speed / SLIDE_FULL_SPEED, 0.0, 1.0))
		_slide_loop.global_position = player.global_position
	if not player.is_inside_tree():
		return
	var space := player.get_world_3d().direct_space_state
	var feet := player.global_position
	var env := MovementEnvironment.sample(space, feet)
	var moved_away := player.respawning or not player.visible  # a respawn teleport is no splash or launch
	if _env_known and env.water != _water and not moved_away:
		_play(WATER_ENTER if env.water else WATER_EXIT, feet, -2.0 if env.water else -6.0, &"effect")
	_water = env.water
	_env_known = true
	if not player.is_local:  # the owner's launch is exact (launched)
		var pad := env.pad
		if pad == null:
			var near := MovementEnvironment.pads_near(space, feet, PAD_RADIUS)
			pad = near[0] if not near.is_empty() else null
		if pad != null and pad != _pad and not moved_away:
			_play(LAUNCH, pad.global_position, 0.0, &"effect")
		_pad = pad


func _set_slide_loop(on: bool) -> void:
	slide_loop_on = on
	if on:
		_slide_loop.volume_db = SLIDE_DB.x
		if DisplayServer.get_name() != "headless" and _slide_loop.stream != null:
			_slide_loop.play()
	else:
		_slide_loop.stop()


func _on_footstep(_foot: int, gait: int) -> void:
	if not STEP_VOLUME_DB.has(gait):
		return
	var surface := floor_surface()
	Audio.play_at(surface.footstep_sound, player.global_position, STEP_VOLUME_DB[gait] + surface.footstep_volume_db, 1.0, &"footstep")
	GameNoise.emit_noise(player.global_position, player.user_id, &"footstep", GameNoise.config.step_intensity(gait),
		surface.id, surface.noise_multiplier)


func _on_jumped() -> void:
	var grounded := ground_below(GROUND_CHECK)
	_play(JUMP if grounded else AIR_JUMP, player.global_position + Vector3.UP, -6.0 if grounded else -4.0, &"quiet")


func _on_landed(strength: float) -> void:
	if strength < 0.1:
		return
	var surface := floor_surface()
	_play(surface.landing_sound, player.global_position, lerpf(-14.0, 0.0, clampf(strength, 0.0, 1.0)), &"footstep")
	if strength >= HEAVY_LANDING:
		_play(LAND_HEAVY, player.global_position, -4.0, &"effect")
	GameNoise.emit_noise(player.global_position, player.user_id, &"landing",
		GameNoise.config.landing * clampf(0.5 + strength, 0.5, 1.0), surface.id, surface.noise_multiplier)


func _on_dodged(_direction: Vector3) -> void:
	_play(DODGE, player.global_position + Vector3.UP, -3.0, &"footstep")


func _on_launched(_velocity: Vector3) -> void:
	_play(LAUNCH, player.global_position, 0.0, &"effect")


func _on_portal(_index: int) -> void:
	_play(PORTAL, player.head.global_position, -4.0, &"quiet")


func _play(id: StringName, position: Vector3, volume_db: float, profile: StringName) -> void:
	played.append({id = id, position = position, volume_db = volume_db, profile = profile})
	if played.size() > PLAYED_KEEP:
		played.pop_front()
	Audio.play_at(id, position, volume_db, 1.0, profile)
