class_name PlayerCharacter
extends CharacterBody3D
## Reusable networked first-person character (game/player/player.tscn).
##
## Local mode (is_local): reads PlayerInput, simulates movement with CharacterBody3D (walk, jump
## with coyote time and buffering, crouch with a standing-clearance check, slopes, step-up for
## stairs), owns the first-person camera rig and sends its state through WorldSync. Painting Ball Z
## (PBZ-010): no sprint, stamina or third-person view; the flashlight, carrying, throwing and
## dropping remain only for the demonstration test fixtures (scripted input, no binding).
## Remote mode: a proxy positioned from interpolated network states (WorldSync); it keeps its
## collision so players bump into each other, and animates/plays footsteps from that state.
##
## Visuals come from a replaceable CharacterRig (PlayerConfig.rig_scene). Gameplay parameters:
## PlayerConfig (game/player/default_player_config.tres). Camera preferences: CameraConfig and
## Settings. Skin colour: Groups (apply_appearance). Nameplate: Nameplate (other players only).
## See docs/features/player.md.

signal footstep(foot: int, gait: int)
signal jumped
signal landed(strength: float)
## PBZ-015: one dodge press with its world-space horizontal direction (unit length, from the
## movement input relative to the view yaw; forward when idle). PBZ-016 turns it into a dodge.
signal dodge_requested(direction: Vector3)
## PBZ-022: a launch pad replaced the local character's velocity (presentation hook).
signal launched(velocity: Vector3)
## PBZ-016: a dodge happened (local: accepted; remote proxies: replicated counter changed).
signal dodged(direction: Vector3)
## PBZ-024: an external impulse (knockback, boost) changed the local character's velocity by
## delta_v; clamped when the safety envelope limited it (presentation and diagnostics hook).
signal impulsed(delta_v: Vector3, clamped: bool)
## PBZ-036: this player's marker emitted a CO2 puff (presentation).
signal vapor_puff
## PBZ-136: a shot of this character was drawn on this peer (its own predicted shot, or another
## player's announced one): the marker kicks, CO2 puffs vapour, compressed air pops.
signal shot_drawn
## PBZ-146: the owner's trigger fired with nothing to shoot (MarkerAmmo.Lack: no paint, no gas).
signal dry_fired(lack: int)
## PBZ-146: a hopper reload is drawn: the owner's own (Markers.local_reload) or another player's
## replicated pod action (duration of the player's build).
signal reload_shown(duration_sec: float)
## PBZ-101: the local character passed through portal `index` (PortalNetwork; presentation hook).
signal traversed_portal(index: int)

enum Gait { IDLE, WALK, CROUCH }

const WORLD_LAYER := 1
## Flashlight position on the head: ahead of the first-person hands (no self-shadow). Pulled back
## toward the head when a surface is closer (_place_flashlight, B06-W10).
const FLASHLIGHT_OFFSET := Vector3(0.06, -0.08, -0.62)
const FLASHLIGHT_SURFACE_GAP := 0.08
## PBZ-055: the spawn protection shell (radius, extra height over the standing height, colour).
## PBZ-139: drawn by protection_shield.gdshader (rim, rising bands, flicker in its last second); a
## sparkle pop where it was when it ends.
const PROTECTION_SHELL_RADIUS := 0.75
const PROTECTION_SHELL_MARGIN := 0.4
const PROTECTION_SHELL_COLOR := Color(0.55, 0.88, 1.0, 0.22)
## PBZ-149: an ended shield's sound, where it was.
const SHIELD_POP_SOUND := &"shield_pop"
const PROTECTION_SHADER := preload("res://game/look/protection_shield.gdshader")
static var _shield_material: ShaderMaterial
const PLAYER_LAYER := 2
## PBZ-020: speed above the crouch gait (m/s) from which a held crouch keeps momentum instead of
## braking to the crouch gait (so ordinary crouch-walking keeps its responsive stop).
const SLIDE_SPEED_MARGIN := 0.25
## PBZ-023: every character (local and proxies) is in this group for player-contact checks.
const PLAYER_GROUP := &"player_characters"
## PBZ-134: how long a teleport's starting point counts as the place of an announced death (ms).
const DEPARTURE_MEMORY_MS := 1500
## PBZ-023: a carrier moving further than this in one physics frame (teleport, respawn) drops its rider.
const MAX_CARRY_STEP := 1.5
## PBZ-101: below this share of a step left after a portal traversal the move waits for the next step.
const MIN_PORTAL_SHARE := 0.05
## PBZ-023: flat head plate (share of the radius, thickness in metres).
const HEAD_PLATE_RADIUS := 0.9
const HEAD_PLATE_THICKNESS := 0.04

var config: PlayerConfig
## Movement values of this character (PBZ-014): BalanceConfig with this player's levels and the
## arena gravity (refresh_movement_stats). The host validates this player's states against them.
var stats := MovementStats.resolve(Balance.active())
var user_id := ""
var display_order := 0
var is_local := false
var input := PlayerInput.new()
## Local player only: crosshair interaction (game/interaction/player_interactor.gd).
var interactor: PlayerInteractor
var rig: CharacterRig
## PBZ-053 (Respawns): counting down to a respawn at the assigned spawn: held, not an obstacle for
## other characters (no collision layer, no contact push or carry); set on every peer.
var respawning := false
## PBZ-116 (Respawns, NET-04): another player's character while that player is reserved (away,
## disconnected): it stays where it froze (its return continues from there) but is out of play on
## every peer: hidden, no obstacle (as while respawning) and no target (Projectiles keeps no pose).
var away := false
## PBZ-055 (Respawns): spawn-protected, on every peer; another player's character shows the
## protection shield (PBZ-139, protection_shield.gdshader), the owner its badge and screen edges
## (RespawnCues) instead.
var spawn_protected := false
var _shell: MeshInstance3D
## PBZ-058: the aura tier shown (Auras); cosmetic only.
var aura_tier := 0
var _aura: AuraEffect
var camera_rig: PlayerCamera
## Name above the character (null when nameplates are disabled, player.md "Nameplates").
var nameplate: Nameplate

# Replicated movement state (owner-simulated, host-validated).
var pitch := 0.0
var crouched := false
## PBZ-029: marker, hopper, gas tank and barrel from this player's build (Builds).
var loadout: Loadout
## PBZ-030: automatic trigger of the local player (shots go to the host through Markers).
var trigger := MarkerTrigger.new()
## PBZ-036 (EQ-08): CO2 vapour of this player's marker (VaporCloud, presentation only; the aim never
## reads it). Fed by emit_vapor(): the local player's own shots now; shots of other players once
## they replicate (PBZ-178).
var vapor := VaporCloud.from_balance(Balance.active())
var grounded := true
var flashlight_on := false
## Event counters: a change tells remote peers that a jump/landing/action happened.
var jump_count := 0
var land_count := 0
var land_strength := 0.0
var action_seq := 0
var action_name := &""
## Dodges (PBZ-016, movement.md): charges available now (0..stats.dodge_charges); recovery is
## sequential, one charge per stats.dodge_cooldown, dodge_recharge = seconds toward the next one.
## Landing never refills them. dodge_count is the replicated event counter.
var dodge_charges := 1
var dodge_recharge := 0.0
var dodge_count := 0
## Jumps (PBZ-017, movement.md): the ground jump (from the floor or within coyote time) plus
## air_jumps_left (stats.jump_charges − 1), all restored while standing on valid ground (a floor,
## never a wall or ceiling). Leaving the ground without jumping loses the ground jump when coyote
## time ends, so a single-jump build never jumps in the air.
var air_jumps_left := 0
var _ground_jump_ready := true
## PBZ-019/PBZ-020 (GAME.md §6.2, MOV-07, MOV-08): true while crouched with crouch held on the
## ground and either faster than the crouch gait (acquired momentum, kept indefinitely: no slide
## friction) or on a downhill floor of at least the minimum slide slope and not climbing it. Input
## steers without braking (steer()), slope gravity accelerates downhill and decelerates uphill.
## Releasing crouch ends it: ordinary braking resumes. In the air air control keeps momentum.
var sliding := false
## PBZ-021 (GAME.md §6.1, BALANCE.md §3, MOV-09): after landing faster than the gait (outside the
## crouch rule), for stats.bunny_hop_window seconds braking waits and the horizontal speed is capped
## at stats.bunny_hop_retention × the landing speed; a jump in that window keeps it (an eligible
## hop), otherwise ordinary braking resumes. Each hop keeps 95 %: timing is rewarded, energy never
## grows (air control cannot raise speed above the gait).
var bunny_hop_left := 0.0
var _bunny_hop_speed := 0.0
## PBZ-022 (GAME.md §9.2, MOV-10): environment of the last simulated frame (local character):
## standing on a slippery surface (ice: ground acceleration and braking × ice_traction), inside
## water (gait, accelerations and braking × water_factor, drag above the water gait, limited sink
## speed, the ground jump works as a swim stroke). Wind/fan forces and launch pads act on velocity.
var on_ice := false
var in_water := false
var _pad_latch: LaunchPad = null
## PBZ-023 (GAME.md §5, MOV-11; local simulation only, others are proxies): the character whose
## head this one stands on; its motion (feet and current height: walking, jumping, standing up)
## carries this one. Characters resting on this one's head are collision exceptions (_passing),
## so it can jump or stand up under them while their own simulation rides along.
var riding: PlayerCharacter = null
var _ride_anchor := Vector3.ZERO
## PBZ-097 (GEN-09; local simulation): the moving platform this character stood on after its last
## move, or null. The platform carries it natively (CharacterBody3D platform velocity; jumping off
## keeps the platform's motion); its index and arena time ride in the network state, so every peer
## shows this character on its own copy of the platform.
var on_platform: MovingPlatform = null
## PBZ-101 (GEN-10; local simulation): portal traversals so far (mod 256), sent in every state
## (PlayerStateCodec byte 43): the host explains a jump across the arena by that many portals
## (WorldSync._validate) and proxies never slide across it (SnapshotBuffer).
var portal_hops := 0
var _head_plate: CollisionShape3D
var _passing: Array[PlayerCharacter] = []
## Global position the last reach action aimed at (local only).
var action_point := Vector3.ZERO

# Presentation (derived locally on every peer).
var crouch_amount := 0.0
var gait := Gait.IDLE
var gait_phase := 0.0
var yaw_rate := 0.0
## Global centre of the held object, or null.
var hold_point: Variant = null
## Local player only: prompt of the interactable under the crosshair ("" = none), for the HUD.
var interaction_prompt := ""

var _coyote := 0.0
var _jump_buffer := 0.0
var _prev_yaw := 0.0
var _look_sensitivity := Vector2.ONE  # radians per pixel (mouse), from the Controls settings
var _shape: CapsuleShape3D
var _stand_query: PhysicsShapeQueryParameters3D
var _flashlight: SpotLight3D
## Remote proxies only: interpolation of received states.
var net_buffer: SnapshotBuffer
var _net_tp := -1
var _net_jump := -1
var _net_land := -1
var _net_action := -1
var _net_dodge := -1
var _dodge_gap := 0.0  # seconds left of the minimum interval between dodges
var _dodge_burst := 0.0  # seconds left during which ordinary braking leaves the burst alone
## PBZ-024 (GAME.md §4.3, MOV-12): host impulse sequence last applied (player-state byte 37, the
## host's credit acknowledgement; 0 after a teleport). safety_clamps counts velocities the safety
## envelope limited in this character's own simulation (diagnostics).
var impulse_ack := 0
var safety_clamps := 0
var _impulse_burst := 0.0  # seconds left of the knockback ground-braking pause
var _clamp_logged_msec := -100000
# PBZ-134: where the character was before its last teleport and when (ticks ms): the elimination
# effect shows where a player died, not the spawn the death sent it to.
var _departure := Vector3.ZERO
var _departure_msec := -100000
# PBZ-135: another player's reload as this peer saw it start (ticks ms) and its duration (s, from the
# replicated build); 0 = none.
var _reload_since := 0
var _reload_len := 0.0

@onready var head: Node3D = $Head
@onready var _collision: CollisionShape3D = $Collision


## Call before adding to the tree.
func setup(p_user_id: String, p_is_local: bool, p_config: PlayerConfig = null) -> void:
	user_id = p_user_id
	is_local = p_is_local
	config = p_config


func _ready() -> void:
	if config == null:
		config = PlayerConfig.load_default()
	add_to_group(PLAYER_GROUP)
	reset_dodges()
	_shape = (_collision.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
	_collision.shape = _shape
	_shape.radius = config.radius
	# PBZ-023: a flat plate at the top of the head (inside the capsule's radius, flush with its top)
	# so a rider stands on a flat floor: on the round capsule top, a proxy's shape trailing its node
	# by a physics step turned the floor snap and depenetration into a sideways push off the head.
	_head_plate = CollisionShape3D.new()
	_head_plate.name = "HeadPlate"
	var plate := CylinderShape3D.new()
	plate.radius = config.radius * HEAD_PLATE_RADIUS
	plate.height = HEAD_PLATE_THICKNESS
	_head_plate.shape = plate
	add_child(_head_plate)
	_set_crouched(false)
	collision_layer = PLAYER_LAYER
	collision_mask = WORLD_LAYER | PLAYER_LAYER
	# PBZ-023: other characters are carried explicitly (_update_player_contacts), not as native
	# moving platforms (their proxy transforms change on render frames, not physics steps).
	platform_floor_layers = WORLD_LAYER
	floor_max_angle = deg_to_rad(config.max_floor_angle)
	floor_snap_length = config.floor_snap
	floor_stop_on_slope = true
	floor_constant_speed = true
	floor_block_on_wall = true
	head.position.y = config.eye_height
	var scene := config.rig_scene if config.rig_scene else load("res://game/player/rig/procedural_humanoid_rig.tscn") as PackedScene
	rig = scene.instantiate() as CharacterRig
	rig.name = "Rig"
	refresh_build()  # PBZ-029: movement values and equipment from this player's build
	Builds.changed.connect(_on_build_changed)
	rig.proportions = config.stickman()  # PBZ-027: the visible stickman matches the hit volumes
	rig.standing_height = config.standing_height
	rig.crouch_height = config.crouch_height
	add_child(rig)
	rig.set_equipment(loadout)  # PBZ-133: the marker of this player's build
	apply_appearance()
	Groups.changed.connect(apply_appearance)
	var plates := NameplateConfig.current()
	# PBZ-028: created whenever the game has nameplates, so a player switching them on in the
	# settings sees them at once (the visibility mode hides them otherwise).
	if plates.enabled and not is_local:
		nameplate = Nameplate.new()
		nameplate.name = "Nameplate"
		nameplate.player = self
		add_child(nameplate)
	var sounds := PlayerSounds.new()
	sounds.name = "Sounds"
	sounds.player = self
	add_child(sounds)
	var marker_sounds := MarkerSounds.new()  # PBZ-146
	marker_sounds.name = "MarkerSounds"
	marker_sounds.player = self
	add_child(marker_sounds)
	var effects := MovementEffects.new()  # PBZ-134: dust, streaks and the elimination effect
	effects.name = "MovementEffects"
	effects.player = self
	add_child(effects)
	_prev_yaw = rotation.y
	if is_local:
		refresh_look_settings()
		Settings.setting_changed.connect(_on_setting_changed)
		camera_rig = PlayerCamera.new()
		camera_rig.name = "CameraRig"
		camera_rig.player = self
		add_child(camera_rig)
		rig.set_view_mode(true)
		interactor = PlayerInteractor.new(self)
		var listener := AudioListener3D.new()  # hear from the head
		listener.name = "Listener"
		head.add_child(listener)
		listener.make_current()
		if config.flashlight_glare_enabled:
			var glare := FlashlightGlare.from_config(config)
			glare.exclude = [get_rid()]
			add_child(glare)
		Markers.local_reload.connect(_on_local_reload)
	else:
		rig.set_view_mode(false)
		Settings.setting_changed.connect(_on_outline_setting)


## PBZ-135: this peer's player started a reload: replicated as an action so other peers draw it.
func _on_local_reload(_seq: int, duration_sec: float) -> void:
	start_action(&"reload")
	reload_shown.emit(duration_sec)  # PBZ-146


## Skin colour from Groups (the team's or the player's own colour, groups.md), or the neutral
## look: shades by join order (original MFT) or one shade for everyone ("uniform").
func apply_appearance() -> void:
	if rig == null:
		return
	var color: Variant = Groups.skin_color(user_id)
	rig.set_skin_color(color)
	if color == null:
		rig.set_tint(0 if Groups.config.color_mode == "uniform" else display_order)
	refresh_outline()


## PBZ-143: other players' characters carry a thin glow in their colour (PlayerOutline: depth-tested,
## never through walls); never the local one (first person). Gameplay > Player Outlines turns it off.
func refresh_outline() -> void:
	if rig == null or is_local:
		return
	rig.set_outline(PlayerOutline.color_for(Groups.skin_color(user_id)) if PlayerOutline.enabled() else null)


func _on_outline_setting(id: String, _value: Variant) -> void:
	if id == PlayerOutline.SETTING:
		refresh_outline()


func _unhandled_input(event: InputEvent) -> void:
	if is_local:
		input.handle_event(event)


func _process(delta: float) -> void:
	if is_local:
		_apply_look(delta)
		camera_rig.update_camera(delta)
	else:
		_remote_update(delta)
	yaw_rate = lerpf(yaw_rate, wrapf(rotation.y - _prev_yaw, -PI, PI) / maxf(delta, 0.0001), 1.0 - exp(-10.0 * delta))
	_prev_yaw = rotation.y
	head.position.y = lerpf(config.eye_height, config.crouch_eye_height, crouch_amount)
	head.rotation.x = pitch
	_place_flashlight()
	_update_rig(delta)


func _physics_process(delta: float) -> void:
	if not is_local:
		return
	if Session.is_frozen() or not MatchPhases.controls_live() or respawning:
		# Session freeze (late join, reconnection, host change; recovery.md "Freeze"): no
		# movement or interaction until the authoritative state is back. PBZ-051: likewise before
		# the round starts and after it ends (MatchPhases: overview, countdown, results, shop).
		# PBZ-053: and while counting down to a respawn. Looking around stays free (_process).
		velocity = Vector3.ZERO
		input.clear()
		return
	input.poll()
	_update_crouch(delta, input.crouch)
	_move(delta)
	_update_trigger()
	if input.consume("flashlight"):  # test fixtures only (scripted input; no binding since PBZ-010)
		set_flashlight(not flashlight_on)
	interactor.update()


## PBZ-030 (GAME.md §7, EQ-02): fire held = automatic shots at the loadout's effective rate, stamped
## in host time (MarkerTrigger); nothing fires before the host clock is known or (PBZ-031) while
## the predicted hopper is empty. PBZ-033: a reload press after this frame's shots (one per press;
## firing continues during the reload). PBZ-035: then the spawn refill zone (gas).
func _update_trigger() -> void:
	var held := input.fire and loadout != null and Markers.can_stamp()
	var interval := loadout.shot_interval() * 1000.0 if loadout != null else 0.0
	for stamp: float in trigger.update(Session.host_msec() if held else NAN, held, interval):
		if not Markers.fire_local(self, stamp):
			# PBZ-031: the hopper (or, PBZ-032, the gas tank) is empty; PBZ-146: the dry-fire sound.
			dry_fired.emit(int(Markers.local_ammo.lack()) if Markers.local_ammo != null else int(MarkerAmmo.Lack.NONE))
			break
		emit_vapor()
	if input.consume("reload"):
		Markers.reload_local(self)
	Markers.touch_refill(self)  # PBZ-035: the spawn refill zone restores the gas tank


## PBZ-036 (GAME.md §7, EQ-08): one shot's propellant effect: a CO2 marker emits a vapour puff
## (VaporCloud pools and bounds them), compressed air nothing. Presentation only.
func emit_vapor() -> void:
	if loadout != null and loadout.makes_vapor():
		vapor.emit(Time.get_ticks_msec() * 0.001)
		vapor_puff.emit()


## PBZ-134/PBZ-136: presentation of one drawn shot (Projectiles, every peer): the marker's kick, and
## for another player's shot its CO2 vapour (the owner's own vapour is emitted when its trigger
## fires, _update_trigger).
func draw_shot() -> void:
	if rig != null:
		rig.play_action(&"fire")
	if not is_local:
		emit_vapor()
	shot_drawn.emit()


## PBZ-036: the current vapour intensity (0 = clear view, up to co2_cloud_max).
func vapor_intensity() -> float:
	return vapor.intensity(Time.get_ticks_msec() * 0.001)


# --- Queries --------------------------------------------------------------------------------

## Eye position and aim (global), identical on every peer for the same state.
func aim_transform() -> Transform3D:
	return head.global_transform


func aim_forward() -> Vector3:
	return -head.global_basis.z


## The crosshair's ray (global): the camera's view axis through the screen centre when this player
## has a camera (including head bob), otherwise the eye's aim. Local
## targeting uses it so the target is what the crosshair covers (playtest R01); reach and line of
## sight are still measured from the eye (aim_transform), as the host validates them.
func crosshair_transform() -> Transform3D:
	return camera_rig.view_transform() if camera_rig != null else head.global_transform


## Where a held object floats (global). With object_radius > 0 the point is pulled back toward
## the eye when a wall is closer, so carried objects do not sink into geometry.
func get_hold_point(object_radius: float = 0.0) -> Vector3:
	var eye := head.global_position
	var target := eye + aim_forward() * config.hold_distance + Vector3.DOWN * config.hold_drop
	if object_radius <= 0.0 or not is_inside_tree():
		return target
	var query := PhysicsRayQueryParameters3D.create(eye, target, WORLD_LAYER, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return target
	var allowed := maxf(0.05, eye.distance_to(hit.position) - object_radius)
	return eye + (target - eye).normalized() * minf(allowed, eye.distance_to(target))


## PBZ-029: movement values and equipment (Loadout) from this player's build (Builds), keeping the
## arena gravity. Called at spawn and whenever the host changes the build.
func refresh_build() -> void:
	refresh_movement_stats(Builds.levels_of(user_id))
	loadout = Builds.loadout(user_id)
	if rig != null and rig.is_inside_tree():
		rig.set_equipment(loadout)  # PBZ-133: the held marker shows the new equipment


func _on_build_changed(changed_user: String) -> void:
	if changed_user == user_id:
		refresh_build()


## Applies new movement values (purchased levels, arena gravity multiplier; PBZ-014). The host
## calls it for every character it validates; owners for their own simulation.
## An omitted (NAN) gravity_multiplier keeps the current arena gravity (PBZ-022: MatchWorld sets it).
func refresh_movement_stats(levels: Dictionary = {}, gravity_multiplier: float = NAN) -> void:
	var gravity_mult := gravity_multiplier if not is_nan(gravity_multiplier) else stats.gravity_multiplier
	stats = MovementStats.resolve(Balance.active(), levels, gravity_mult)
	dodge_charges = mini(dodge_charges, stats.dodge_charges)  # a new round refills (reset_dodges)


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## PBZ-054 (GAME.md §11, EQ-10): the owner's movement and trigger state for a new life, set when a
## gameplay death places the character at its spawn (WorldSync._apply_teleport), so it waits there
## and respawns with full dodge and jump charges, no slide or bunny-hop window, a fresh trigger
## schedule and no CO2 vapour in view. Purchased upgrades (stats, loadout) are unchanged. The host
## refills the hopper and gas (Markers) and resets its mirror of the charges
## (WorldSync.reset_life_record) at the same death.
func reset_life() -> void:
	reset_dodges()
	air_jumps_left = stats.jump_charges - 1
	_ground_jump_ready = true
	sliding = false
	bunny_hop_left = 0.0
	_bunny_hop_speed = 0.0
	trigger.reset()
	vapor.clear()
	input.clear()


## PBZ-055: spawn protection (Respawns) on every peer: a shield around another player's character
## (not in the owner's own first-person view, which has the HUD badge and edge glow, PBZ-139).
## PBZ-139: the shield's look (protection_shield.gdshader, one shared material, the time left per
## character: set_protection_left) and a sparkle pop where it was when it ends.
func set_protected(on: bool) -> void:
	spawn_protected = on
	if is_local:
		return
	if on and _shell == null:
		var height := config.standing_height if config != null else 1.8
		_shell = MeshInstance3D.new()
		_shell.name = "ProtectionShell"
		var mesh := SphereMesh.new()
		mesh.radius = PROTECTION_SHELL_RADIUS
		mesh.height = height + PROTECTION_SHELL_MARGIN
		mesh.material = shield_material()
		_shell.mesh = mesh
		_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shell.position.y = height * 0.5
		add_child(_shell)
	elif not on and _shell != null:
		if _shell.is_inside_tree():
			_pop_shield.call_deferred(_shell.global_position)
		_shell.queue_free()
		_shell = null


## PBZ-139: the sparkle pop of an ended shield, decided at the end of the frame: none when the
## protection ended with a death (the countdown has begun by then on every peer) or out of view.
## PBZ-149: with its sound where it was (`shield_pop`).
func _pop_shield(at: Vector3) -> void:
	if is_inside_tree() and get_parent() != null and visible and not respawning and not spawn_protected:
		MovementEffects.burst(get_parent(), at, &"sparkle", Color(PROTECTION_SHELL_COLOR, 1.0), 0.8)
		Audio.play_at(SHIELD_POP_SOUND, at, -4.0, 1.0, &"effect")


## PBZ-139: the shared shield material.
static func shield_material() -> ShaderMaterial:
	if _shield_material == null:
		_shield_material = ShaderMaterial.new()
		_shield_material.shader = PROTECTION_SHADER
		_shield_material.set_shader_parameter(&"tint", Color(PROTECTION_SHELL_COLOR, 1.0))
	return _shield_material


## PBZ-139: seconds of protection left, for the shield's flicker in its last second (Respawns).
func set_protection_left(seconds: float) -> void:
	if _shell != null:
		_shell.set_instance_shader_parameter(&"left", seconds)


## PBZ-058: the power aura's tier (Auras, every peer); PBZ-132: the aura effect around other players'
## characters (AuraEffect, AuraLook; the owner sees its own aura as the HUD's edge glow). Cosmetic
## only: the character's own colours are never changed.
func set_aura(tier: int) -> void:
	aura_tier = tier
	if is_local:
		return
	if tier <= 0:
		if _aura != null:
			_aura.queue_free()
			_aura = null
		return
	if _aura == null:
		_aura = AuraEffect.new()
		_aura.name = "Aura"
		add_child(_aura)
	_aura.setup(tier, config.standing_height if config != null else 1.8)


## PBZ-053: respawning (Respawns) on every peer: no collision with other characters, which pass
## through; the world still holds it (its own mask is unchanged).
## PBZ-139: when the owner's hold begins its jumps are full again, with coyote time for the drop onto
## the pad at the respawn. The death's teleport (which resets the life, reset_life) and the countdown
## are separate messages; a physics tick between them, above the spawn pad, let coyote time run out
## and showed one jump charge too few for the whole countdown (an intermittent e2e failure).
func set_respawning(on: bool) -> void:
	var began := on and not respawning
	respawning = on
	collision_layer = PLAYER_LAYER if is_obstacle() else 0
	if on:
		riding = null
		velocity = Vector3.ZERO
	if began and is_local and stats != null and config != null:
		_ground_jump_ready = true
		air_jumps_left = stats.jump_charges - 1
		_coyote = config.coyote_time


## PBZ-116: away (reserved) on every peer: hidden and no obstacle until the player is back.
func set_away(on: bool) -> void:
	if away == on:
		return
	away = on
	visible = not on
	collision_layer = PLAYER_LAYER if is_obstacle() else 0
	if on:
		riding = null


## Other characters collide with this one, push it and can stand on it (PBZ-053, PBZ-116).
func is_obstacle() -> bool:
	return not respawning and not away


func is_first_person() -> bool:
	return is_local and camera_rig != null


## Starts a one-shot body animation that other players see (reach, throw, drop).
func start_action(action: StringName, point: Vector3 = Vector3.ZERO) -> void:
	action_seq = (action_seq + 1) % 256
	action_name = action
	action_point = point
	rig.play_action(action, point)


func _on_setting_changed(id: String, _value: Variant) -> void:
	if id.begins_with("controls/"):
		refresh_look_settings()


## Mouse sensitivity (Controls: multiplier of PlayerConfig.mouse_sensitivity per axis). Inversion
## is not part of it: PlayerInput.look_inversion() applies to mouse and stick together.
func refresh_look_settings() -> void:
	var base := config.mouse_sensitivity
	_look_sensitivity = Vector2(base * float(Settings.get_setting("controls/mouse_sensitivity_x")),
		base * float(Settings.get_setting("controls/mouse_sensitivity_y")))


# --- Local simulation ------------------------------------------------------------------------

## One camera input transformation for mouse and controller (Batch 05 Task 29): both become a
## turn in radians (x = right, y = down), then the shared inversion applies exactly once. Movement
## directions are never inverted.
func _apply_look(delta: float) -> void:
	var delta_px := input.consume_look()
	var turn := delta_px * _look_sensitivity + input.look_stick(delta, config.stick_look_speed)
	turn *= PlayerInput.look_inversion()
	if camera_rig:
		camera_rig.add_look_motion(turn / maxf(config.mouse_sensitivity, 0.00001))
	if turn == Vector2.ZERO:
		return
	rotation.y = wrapf(rotation.y - turn.x, -PI, PI)
	var limits := config.pitch_limits()
	pitch = clampf(pitch - turn.y, limits.x, limits.y)


func _update_crouch(delta: float, want_crouch: bool) -> void:
	if want_crouch and not crouched:
		_set_crouched(true)
	elif not want_crouch and crouched and can_stand():
		_set_crouched(false)
	crouch_amount = move_toward(crouch_amount, 1.0 if crouched else 0.0, delta * config.crouch_transition_speed)


func _set_crouched(value: bool) -> void:
	crouched = value
	var height := config.crouch_height if value else config.standing_height
	_shape.height = height
	_collision.position.y = height * 0.5
	if _head_plate != null:
		_head_plate.position.y = height - HEAD_PLATE_THICKNESS * 0.5


## True when nothing blocks the standing capsule above a crouched character.
func can_stand() -> bool:
	if not crouched or not is_inside_tree():
		return true
	if _stand_query == null:
		var probe := CapsuleShape3D.new()
		probe.radius = config.radius * 0.9
		probe.height = config.standing_height - 0.08
		_stand_query = PhysicsShapeQueryParameters3D.new()
		_stand_query.shape = probe
		# PBZ-023: only the world blocks standing up; a character resting on this one's head is
		# lifted by its own riding simulation.
		_stand_query.collision_mask = WORLD_LAYER
		_stand_query.exclude = [get_rid()]
	var height := (_stand_query.shape as CapsuleShape3D).height
	_stand_query.transform = Transform3D(Basis(), global_position + Vector3.UP * (0.1 + height * 0.5))
	return get_world_3d().direct_space_state.intersect_shape(_stand_query, 1).is_empty()


## Height of the current capsule (feet to top of the head): standing or crouched.
## PBZ-027 (CMB-09): this player's hit volumes now (StickmanHitboxes): feet transform with the body
## yaw, crouch amount and aim pitch, so every peer poses the same volumes for the same state.
func hit_pose() -> StickmanHitboxes.Pose:
	return StickmanHitboxes.pose(config.stickman(), global_transform, config.standing_height, config.crouch_height, crouch_amount, pitch)


func body_height() -> float:
	return _shape.height if _shape != null else config.standing_height


## PBZ-023 (MOV-11): contacts with the other characters before this frame's movement. Applies the
## carrier's motion since the last frame to a rider (move_and_collide, so walls still stop it),
## chooses the carrier for the next frame, keeps characters resting on this head as collision
## exceptions, and pushes this character out of any character it overlaps (away from it; for
## identical positions in a direction fixed by the user ids, so the two separate oppositely).
func _update_player_contacts(delta: float) -> void:
	if riding != null and is_instance_valid(riding) and riding.is_inside_tree():
		var carry := riding.global_position + Vector3.UP * riding.body_height() - _ride_anchor
		if carry.is_finite() and carry.length() < MAX_CARRY_STEP:
			# The carrier itself never blocks its own carry (it may have grown into the rider).
			var excepted := _passing.has(riding)
			if not excepted:
				add_collision_exception_with(riding)
			move_and_collide(carry)
			if not excepted:
				remove_collision_exception_with(riding)
	riding = null
	for i in range(_passing.size() - 1, -1, -1):
		if not is_instance_valid(_passing[i]):
			_passing.remove_at(i)
	var reach := config.radius * 2.0
	var feet := global_position.y
	var top := feet + body_height()
	var best := INF
	for node in get_tree().get_nodes_in_group(PLAYER_GROUP):
		var other := node as PlayerCharacter
		if other == null or other == self or not other.is_obstacle():
			continue  # PBZ-053, PBZ-116: a respawning or away character is no obstacle
		var offset := other.global_position - global_position
		var flat := Vector2(offset.x, offset.z).length()
		var other_top := other.global_position.y + other.body_height()
		var resting_above := other.global_position.y >= top - 0.25 and flat < reach + 0.1
		if resting_above and not _passing.has(other):
			add_collision_exception_with(other)
			_passing.append(other)
		elif not resting_above and _passing.has(other):
			remove_collision_exception_with(other)
			_passing.erase(other)
		if is_on_floor() and flat < reach and feet >= other_top - 0.25 and feet <= other_top + 0.1 and flat < best:
			riding = other
			best = flat
		elif not resting_above and flat < reach - 0.02 and other.global_position.y < top - 0.1 and feet < other_top - 0.1:
			var away := Vector2(-offset.x, -offset.z)
			if away.length() < 0.01:
				away = Vector2(1.0 if user_id < other.user_id else -1.0, 0.0)
			away = away.normalized() * minf(config.player_separation_speed * delta, reach - flat)
			move_and_collide(Vector3(away.x, 0.0, away.y))
	if riding != null:
		_ride_anchor = riding.global_position + Vector3.UP * riding.body_height()


func _move(delta: float) -> void:
	_update_player_contacts(delta)
	var wish := Vector3(input.move.x, 0.0, -input.move.y)
	if wish.length() > 1.0:
		wish = wish.normalized()  # diagonal movement is never faster
	wish = global_basis * wish
	wish.y = 0.0
	var moving_input := wish.length() > 0.1
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	# PBZ-022: surface traction (ice) and water scale the gait and the ground/air control.
	var space := get_world_3d().direct_space_state
	var env := MovementEnvironment.sample(space, global_position)
	in_water = env.water
	on_ice = is_on_floor() and MovementEnvironment.surface_below(space, global_position, WORLD_LAYER, [get_rid()]).slippery
	var medium := stats.water_factor if in_water else 1.0
	var traction := (stats.ice_traction if on_ice else 1.0) * medium
	var speed := stats.gait_speed(crouched) * medium
	var downhill := Vector3.ZERO
	var crouch_held := crouched and input.crouch
	if is_on_floor() and crouch_held:
		downhill = stats.slope_acceleration(get_floor_normal())
	# The threshold is the current crouch gait (PBZ-022: in water 65 % of it).
	sliding = is_on_floor() and crouch_held and (horizontal.length() > speed + SLIDE_SPEED_MARGIN
		or downhill != Vector3.ZERO and horizontal.dot(downhill) >= -0.01)
	if sliding:
		horizontal = steer(horizontal, wish, speed, stats.ground_acceleration * traction, delta) + downhill * delta
	elif is_on_floor() and bunny_hop_left > 0.0:
		horizontal = steer(horizontal, wish, speed, stats.ground_acceleration * traction, delta).limit_length(maxf(_bunny_hop_speed, speed))
	elif is_on_floor() and _dodge_burst <= 0.0 and _impulse_burst <= 0.0:
		var accel := stats.ground_acceleration if moving_input else stats.ground_braking
		horizontal = horizontal.move_toward(wish * speed, accel * traction * delta)
	else:
		# PBZ-018: in the air (and during a dodge or knockback burst on the ground) input steers
		# without braking or creating speed: momentum is kept, opposing input slows it (recovery).
		var steer_accel := stats.air_acceleration * medium if not is_on_floor() else stats.ground_acceleration * traction
		horizontal = steer(horizontal, wish, speed, steer_accel, delta)
	if in_water:
		# PBZ-022: speed above the water gait fades (water drag), whatever produced it.
		var excess := horizontal.length() - speed
		if excess > 0.0:
			horizontal = horizontal.limit_length(speed + excess * exp(-stats.water_drag * delta))
	# PBZ-022: wind and fans push horizontally everywhere (ground control brakes it back).
	horizontal += Vector3(env.force.x, 0.0, env.force.z) * delta
	_dodge_burst = maxf(0.0, _dodge_burst - delta)
	_impulse_burst = maxf(0.0, _impulse_burst - delta)
	bunny_hop_left = maxf(0.0, bunny_hop_left - delta) if is_on_floor() else 0.0
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if is_on_floor() or in_water:  # PBZ-022: water supports a jump (swim stroke), so it never traps
		_coyote = config.coyote_time
		_ground_jump_ready = true
		air_jumps_left = stats.jump_charges - 1
	else:
		_coyote -= delta
		if _coyote <= 0.0:
			_ground_jump_ready = false
	_update_dodge_recovery(delta)
	if input.consume("dodge"):
		var dodge_dir := dodge_world_direction(global_basis, input.dodge_direction())
		dodge_requested.emit(dodge_dir)
		try_dodge(dodge_dir)
	if input.consume("jump"):
		_jump_buffer = config.jump_buffer_time
	else:
		_jump_buffer -= delta
	var jumped_now := false
	if _jump_buffer > 0.0 and _coyote > 0.0 and _ground_jump_ready and can_stand():
		# PBZ-020: the jump stands up for the launch but keeps a held or toggled crouch, which
		# re-crouches in the air, so slide-jump-land chains keep their momentum.
		if crouched:
			_set_crouched(false)
		# PBZ-024: like an air jump, never slows a faster rise (knockback upward within coyote time).
		velocity.y = maxf(velocity.y, stats.jump_speed)
		_ground_jump_ready = false
		jumped_now = true
	elif _jump_buffer > 0.0 and _coyote <= 0.0 and air_jumps_left > 0:
		# PBZ-017: an air jump launches with the purchased jump speed (never slows a faster rise)
		# and keeps the crouch, so crouch-momentum chains survive it.
		velocity.y = maxf(velocity.y, stats.jump_speed)
		air_jumps_left -= 1
		jumped_now = true
	if jumped_now and riding != null and is_instance_valid(riding):
		# PBZ-023: jumping off a moving carrier keeps its horizontal motion.
		velocity += Vector3(riding.velocity.x, 0.0, riding.velocity.z)
	if jumped_now:
		_jump_buffer = 0.0
		_coyote = 0.0
		jump_count = (jump_count + 1) % 256
		rig.play_action(&"jump")
		jumped.emit()
	if not is_on_floor() and not jumped_now:
		velocity.y -= stats.gravity * delta
	# PBZ-022: vertical airflow acts in the air, or lifts off the ground when stronger than gravity.
	if env.force.y != 0.0 and (not is_on_floor() or env.force.y > stats.gravity):
		velocity.y += env.force.y * delta
	if in_water:
		velocity.y = maxf(velocity.y, -stats.water_sink_speed)
	# PBZ-022: a launch pad replaces the velocity once per entry (no ground jump after it).
	if env.pad != null and env.pad != _pad_latch:
		velocity = env.pad.launch_velocity()
		_coyote = 0.0
		_ground_jump_ready = false
		_jump_buffer = 0.0
		bunny_hop_left = 0.0
		launched.emit(velocity)
	_pad_latch = env.pad
	_enforce_safety_envelope()
	# PBZ-101: portals first; after a traversal the rest of the step moves on from the last exit.
	var share := _traverse_portals(delta)
	var hopped := not is_nan(share)

	var fall_speed := -velocity.y
	var was_on_floor := is_on_floor()
	var stepped_up := false
	if was_on_floor and not jumped_now and not hopped:
		stepped_up = _try_step_up(delta)
	if not hopped:
		move_and_slide()
	elif share >= MIN_PORTAL_SHARE:
		velocity *= share
		move_and_slide()
		velocity /= share
	if was_on_floor and not jumped_now and not stepped_up and not hopped and not is_on_floor() and velocity.y <= 0.0:
		_try_step_down()
	grounded = is_on_floor()
	on_platform = _floor_platform(space) if grounded else null
	if grounded and not was_on_floor:
		var landing_speed := horizontal_speed()
		if landing_speed > stats.move_speed and not (crouched and input.crouch):
			bunny_hop_left = stats.bunny_hop_window
			_bunny_hop_speed = landing_speed * stats.bunny_hop_retention
	if grounded and not was_on_floor and fall_speed > 1.5:
		var strength := clampf((fall_speed - 1.5) / 10.0, 0.05, 1.0)
		register_landing(strength)
	update_gait(delta, horizontal_speed())


## PBZ-101 (GAME.md §9.2, PROCEDURAL_GENERATION.md §7, GEN-10; movement.md "Portals"): the portal
## traversals of this physics step, made before it moves. The body centre's straight motion over
## the step (velocity × delta) is traced through the arena's portals (PortalNetwork.trace, at most
## MAX_HOPS); a crossing counts only when the body fits the opening (PortalKit.body_fits) and
## reaches it unobstructed (test_move from where it starts or left the previous exit), else the
## traversal ends before it. Through them the body is placed where its motion leaves the last
## exit, its velocity and facing turned by the links (speed, height over the sill and the direction
## of gravity kept), and a ride on another character ends. Returns the share of the step still to
## move from there (0 when the motion stopped at a further opening or a crossing was refused), or
## NAN when it passed no portal.
func _traverse_portals(delta: float) -> float:
	var net := WorldSync.portal_network()
	if net == null or net.is_empty():
		return NAN
	var half := body_height() * 0.5
	var a := global_position + Vector3.UP * half
	var b := a + velocity * delta
	if net.first_crossing(a, b).is_empty():
		return NAN
	var traced := net.trace(a, b)
	var hops: PackedInt32Array = traced["hops"]
	var points: PackedVector3Array = traced["points"]
	var start := a
	var passed := 0
	for k in hops.size():
		var i := hops[k]
		if not PortalKit.body_fits(net.records[i], net.inverse[i] * points[k], config.radius, half):
			break
		if test_move(Transform3D(global_basis, start - Vector3.UP * half), points[k] - start):
			break
		start = net.link(i) * points[k]
		passed += 1
	if passed == 0:
		return NAN
	var turn := Transform3D.IDENTITY
	for k in passed:
		var i := hops[k]
		turn = net.link(i) * turn
		var yaw := net.map_yaw(i, rotation.y)
		_prev_yaw = wrapf(_prev_yaw + angle_difference(rotation.y, yaw), -PI, PI)
		rotation.y = yaw
		portal_hops = (portal_hops + 1) % 256
		traversed_portal.emit(i)
	global_position = start - Vector3.UP * half
	velocity = turn.basis * velocity
	riding = null
	var length := a.distance_to(b)
	if passed < hops.size() or bool(traced["stopped"]) or length <= 0.0:
		return 0.0
	return clampf(start.distance_to(traced["end"]) / length, 0.0, 1.0)


## PBZ-097: the moving platform under this character after its move: a floor collision of the
## move, else the body straight below the feet; null when it stands on anything else.
func _floor_platform(space: PhysicsDirectSpaceState3D) -> MovingPlatform:
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		if hit.get_normal().y > 0.7 and hit.get_collider() is MovingPlatform:
			return hit.get_collider() as MovingPlatform
	var below := {}
	MovementEnvironment.surface_below(space, global_position, WORLD_LAYER, [get_rid()], below)
	return below.get("collider") as MovingPlatform


## PBZ-016 (GAME.md §6.1): spends one charge and adds the dodge impulse in direction (horizontal);
## velocity against the direction is cancelled first, so a dodge always moves the way it points,
## while momentum along or across it is kept. Refused without a charge or within the minimum
## interval. Works on the ground and in the air.
func try_dodge(direction: Vector3) -> bool:
	if dodge_charges <= 0 or _dodge_gap > 0.0:
		return false
	var dir := Vector3(direction.x, 0.0, direction.z)
	if not dir.is_finite() or dir.length_squared() < 0.000001:
		return false
	dir = dir.normalized()
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var along := horizontal.dot(dir)
	if along < 0.0:
		horizontal -= dir * along
	horizontal += dir * stats.dodge_impulse
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if dodge_charges >= stats.dodge_charges:
		dodge_recharge = 0.0
	dodge_charges -= 1
	_dodge_gap = stats.dodge_min_interval
	_dodge_burst = stats.dodge_burst_seconds
	dodge_count = (dodge_count + 1) % 256
	rig.play_action(&"dodge")
	dodged.emit(dir)
	return true


## PBZ-024 (GAME.md §4.3, BALANCE.md §4, MOV-12): an external velocity change (knockback, boosts)
## added to the current velocity. delta_v is limited to max_impact_delta_v and the result to the
## safety envelope (diagnostic when either clamps); a nonfinite delta_v is ignored. A horizontal
## push pauses ground braking for knockback_burst_seconds (input still steers, so the player keeps
## agency); an upward one lifts off the ground. Returns the velocity change actually applied.
func apply_impulse(delta_v: Vector3) -> Vector3:
	if not delta_v.is_finite():
		AppLog.warn("movement", "Ignored a nonfinite impulse.")
		return Vector3.ZERO
	var b := Balance.active()
	var dv := delta_v.limit_length(b.max_impact_delta_v)
	var wanted := velocity + dv
	var before := velocity
	velocity = b.safe_velocity(wanted)
	var clamped := not dv.is_equal_approx(delta_v) or not velocity.is_equal_approx(wanted)
	if clamped:
		safety_clamps += 1
		var now := Time.get_ticks_msec()
		if now - _clamp_logged_msec > 1000:  # PBZ-161: a flood of limited impulses logs once a second
			_clamp_logged_msec = now
			AppLog.warn("movement", "Impulse limited by the safety envelope (%.1f m/s requested, speed %.1f m/s)." % [delta_v.length(), velocity.length()])
	if Vector2(dv.x, dv.z).length() > 0.01:
		_impulse_burst = stats.knockback_burst_seconds
		bunny_hop_left = 0.0  # the knockback burst governs the ground speed now
	impulsed.emit(velocity - before, clamped)
	return velocity - before


## PBZ-024: the owner simulation never moves faster than BalanceConfig.max_safe_speed (falls
## included) and never with a nonfinite velocity; a clamp is counted and logged at most once a second.
func _enforce_safety_envelope() -> void:
	var safe := Balance.active().safe_velocity(velocity)
	if safe == velocity:
		return
	velocity = safe
	safety_clamps += 1
	var now := Time.get_ticks_msec()
	if now - _clamp_logged_msec > 1000:
		_clamp_logged_msec = now
		AppLog.warn("movement", "Velocity limited to the safety envelope (%.1f m/s)." % safe.length())


## Sequential recovery: one charge per cooldown until full (progress kept across charges).
func _update_dodge_recovery(delta: float) -> void:
	_dodge_gap = maxf(0.0, _dodge_gap - delta)
	var cap := stats.dodge_charges
	if dodge_charges >= cap:
		dodge_charges = cap
		dodge_recharge = 0.0
		return
	dodge_recharge += delta
	while dodge_recharge >= stats.dodge_cooldown and dodge_charges < cap:
		dodge_recharge -= stats.dodge_cooldown
		dodge_charges += 1
	if dodge_charges >= cap:
		dodge_recharge = 0.0


## PBZ-018 (GAME.md §6.1, MOV-06): aerial steering. Accelerates along the wish direction (length
## = analog magnitude) until the velocity's component along it reaches the gait speed (Quake-style
## projection), never above the larger of the previous horizontal speed and that target: input
## turns and slows momentum but never creates speed above the gait. No input keeps the velocity.
static func steer(horizontal: Vector3, wish: Vector3, speed: float, accel: float, delta: float) -> Vector3:
	var wish_len := wish.length()
	if wish_len < 0.001:
		return horizontal
	var dir := wish / wish_len
	var target := speed * minf(wish_len, 1.0)
	var add := minf(accel * delta, target - horizontal.dot(dir))
	if add <= 0.0:
		return horizontal
	return (horizontal + dir * add).limit_length(maxf(horizontal.length(), target))


## Jumps available before touching ground again (HUD, tests): the ground jump if still usable
## plus the remaining air jumps.
func jump_charges_left() -> int:
	return (1 if _ground_jump_ready else 0) + air_jumps_left


## Progress toward the next dodge charge for the HUD: 1.0 when every charge is available.
func dodge_recharge_fraction() -> float:
	if dodge_charges >= stats.dodge_charges:
		return 1.0
	return clampf(dodge_recharge / stats.dodge_cooldown, 0.0, 1.0)


## Full dodge charges and no pending burst (spawn, respawn, new round).
func reset_dodges() -> void:
	dodge_charges = stats.dodge_charges
	dodge_recharge = 0.0
	_dodge_gap = 0.0
	_dodge_burst = 0.0


## Reconnect: the host's record of this character's charges (clamped to the purchased maximum).
func restore_dodges(charges: int, recharge: float) -> void:
	dodge_charges = clampi(charges, 0, stats.dodge_charges)
	dodge_recharge = clampf(recharge, 0.0, stats.dodge_cooldown) if is_finite(recharge) else 0.0
	if dodge_charges >= stats.dodge_charges:
		dodge_recharge = 0.0


## World-space horizontal unit direction of a dodge given in the character's frame (x = right,
## y = forward) under the character's yaw basis (pure, for tests).
static func dodge_world_direction(yaw_basis: Basis, local_dir: Vector2) -> Vector3:
	var dir := yaw_basis * Vector3(local_dir.x, 0.0, -local_dir.y)
	dir.y = 0.0
	if dir.length_squared() < 0.000001:
		dir = -yaw_basis.z
		dir.y = 0.0
	return dir.normalized() if dir.length_squared() > 0.000001 else Vector3.FORWARD


## Climbs a step (stairs, kerbs) up to step_height: when a wall-like obstacle blocks the motion
## and walkable ground exists just beyond it, lift the body onto it before sliding. Returns true
## when it lifted the body.
func _try_step_up(delta: float) -> bool:
	var motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if motion.length() < 0.0005:
		return false
	var collision := KinematicCollision3D.new()
	var from := global_transform
	if not test_move(from, motion, collision):
		return false
	if collision.get_normal().angle_to(Vector3.UP) <= floor_max_angle:
		return false  # a walkable slope, not a step
	var up := Vector3.UP * config.step_height
	if test_move(from, up):
		return false  # no headroom
	var raised := from.translated(up)
	# Move ahead at the raised height, up to radius + 0.12 m or the next riser of a staircase.
	var forward := motion.normalized() * (config.radius + 0.12)
	if test_move(raised, forward, collision):
		forward = collision.get_travel()
		if forward.length() < config.radius * 0.5:
			return false  # still blocked: a wall, not a step
	# Look for walkable ground below, at the full distance and then half of it (on short treads
	# the full distance lands on the next riser's edge, which reports a steep normal).
	for fraction: float in [1.0, 0.5]:
		var ahead := raised.translated(forward * fraction)
		if not test_move(ahead, Vector3.DOWN * (config.step_height + 0.05), collision):
			return false  # nothing to stand on
		if collision.get_normal().angle_to(Vector3.UP) > floor_max_angle:
			continue
		var rise := config.step_height - collision.get_travel().length()
		if rise <= 0.01:
			return false
		global_position.y += rise + 0.005
		if camera_rig:
			camera_rig.absorb_vertical_jump(rise)
		return true
	return false


## Walking down stairs or off a kerb: the capsule's round bottom rolls over the step edge, the
## contact turns steep and the built-in floor snap gives up, so the body would fall (and land)
## on every step. When walkable ground lies within step_height below, slide the body down onto
## it in the same frame (around the edge if needed). Larger drops fall normally.
func _try_step_down() -> void:
	var start := global_transform
	var xform := start
	var remaining := Vector3.DOWN * (config.step_height + 0.05)
	var collision := KinematicCollision3D.new()
	for i in 4:
		if not test_move(xform, remaining, collision):
			return  # no ground within reach: a real drop
		xform.origin += collision.get_travel()
		var normal := collision.get_normal()
		if normal.angle_to(Vector3.UP) <= floor_max_angle:
			if start.origin.y - xform.origin.y > config.step_height + 0.05:
				return
			global_position = xform.origin
			velocity.y = 0.0
			apply_floor_snap()
			return
		remaining = collision.get_remainder().slide(normal)  # around the edge
		var horizontal := Vector2(velocity.x, velocity.z)
		if remaining.y > -0.001 or Vector2(remaining.x, remaining.z).dot(horizontal) < 0.0:
			return  # would move against the direction of travel: not a step down


## Shared by local landings and remote state changes.
func register_landing(strength: float) -> void:
	land_count = (land_count + 1) % 256
	land_strength = strength
	rig.play_action(&"land", Vector3.ZERO, strength)
	landed.emit(strength)


## Advances the locomotion cycle and emits footstep(foot, gait) at each foot plant. Runs for
## local and remote characters alike, so footsteps follow the visible movement on every peer
## and a character standing still never produces footsteps.
func update_gait(delta: float, speed: float) -> void:
	if grounded and speed > config.min_step_speed:
		gait = Gait.CROUCH if crouched else Gait.WALK
	else:
		gait = Gait.IDLE
		return
	var before := floori(gait_phase / PI)
	gait_phase += speed / config.step_length(gait) * PI * delta
	var after := floori(gait_phase / PI)
	if after != before:
		footstep.emit(posmod(after, 2), gait)
	if gait_phase > TAU * 1000.0:
		gait_phase -= TAU * 1000.0


# --- Network (WorldSync) ----------------------------------------------------------------------

## Remote proxies: queue a received state (PlayerStateCodec dictionary) for interpolation.
func push_net_state(s: Dictionary) -> void:
	if is_local:
		return
	if net_buffer == null:
		net_buffer = SnapshotBuffer.new()
		net_buffer.delay_ms = float(ProjectSettings.get_setting("game/interpolation_delay_ms", 100))
	if int(s.tp) != _net_tp:
		if _net_tp != -1:
			_note_departure()
			net_buffer.clear()  # teleported: snap instead of sliding across the map
		_net_tp = int(s.tp)
	# PBZ-097: a rider's offset from its platform at the arena time the owner simulated it.
	var platform := WorldSync.moving_platform(int(s.get("ride", 0)) - 1)
	if platform != null:
		s.local = (s.pos as Vector3) - platform.top_at(float(s.rt) / 1000.0)
	net_buffer.push(int(s.t), s, Time.get_ticks_msec())


## Host view of a remote player after a correction: snap and wait for fresh states.
func reset_net_state(pos: Vector3, yaw: float) -> void:
	_note_departure()
	if net_buffer:
		net_buffer.clear()
	_net_tp = -2
	global_position = pos
	rotation.y = yaw
	velocity = Vector3.ZERO


## Remote proxies: the state from a reconnect or migration snapshot, so players that send no
## updates (reserved players) still show where they are, facing, crouch and flashlight.
func restore_remote(state: Dictionary) -> void:
	var pos: Variant = state.get("pos")
	if is_local or not pos is Vector3 or not (pos as Vector3).is_finite():
		return
	reset_net_state(pos, float(state.get("yaw", rotation.y)))
	pitch = float(state.get("pitch", 0.0))
	if bool(state.get("crouched", false)) != crouched:
		_set_crouched(bool(state.get("crouched", false)))
	crouch_amount = 1.0 if crouched else 0.0
	set_flashlight(bool(state.get("flashlight", false)))


## Local player: applies a host correction or recovery (position, facing, zero velocity).
## PBZ-134: the place of a death announced now: where the character stood before a teleport within
## DEPARTURE_MEMORY_MS (the death's teleport, which may arrive before or after the announcement),
## else where it stands.
func death_position() -> Vector3:
	return _departure if Time.get_ticks_msec() - _departure_msec <= DEPARTURE_MEMORY_MS else global_position


## PBZ-135: progress 0..1 of this character's running hopper reload as drawn, -1 when none. The
## owner reads its predicted ammunition (Markers.local_ammo: exact start and end, ends early at a
## refill); other peers time the replicated reload action with the reload duration of the player's
## replicated build (end_reload_view stops it at a death).
func reload_progress() -> float:
	if is_local:
		var ammo := Markers.local_ammo
		if ammo == null or loadout == null or not ammo.reloading():
			return -1.0
		var total := float(Markers.reload_msec(loadout))
		var left := float(ammo.reload_end) - Session.host_msec()
		return clampf(1.0 - left / total, 0.0, 1.0) if total > 0.0 and left > 0.0 else -1.0
	if _reload_len <= 0.0:
		return -1.0
	var p := float(Time.get_ticks_msec() - _reload_since) / 1000.0 / _reload_len
	if p >= 1.0:
		_reload_len = 0.0
		return -1.0
	return maxf(p, 0.0)


## PBZ-135: another player's drawn reload ends (its death refilled the hopper).
func end_reload_view() -> void:
	_reload_len = 0.0


func _note_departure() -> void:
	if is_inside_tree() and global_position.is_finite():
		_departure = global_position
		_departure_msec = Time.get_ticks_msec()


func teleport(pos: Vector3, yaw: float) -> void:
	_note_departure()
	riding = null
	on_platform = null
	global_position = pos
	rotation.y = yaw
	_prev_yaw = yaw
	velocity = Vector3.ZERO
	impulse_ack = 0  # PBZ-024: the host restarts its impulse sequence with every teleport
	_impulse_burst = 0.0
	_coyote = 0.0
	_jump_buffer = 0.0
	if crouched and can_stand():
		_set_crouched(false)
	input.clear()


func _remote_update(delta: float) -> void:
	if net_buffer == null or net_buffer.is_empty():
		return
	var s := net_buffer.sample(Time.get_ticks_msec())
	var pos: Vector3 = s.pos
	if s.has("local"):
		# PBZ-097: on this peer's own copy of the platform, so it never trails or sinks into it.
		var platform := WorldSync.moving_platform(int(s.get("ride", 0)) - 1)
		if platform != null:
			pos = platform.global_position + (s.local as Vector3)
	global_position = pos
	rotation.y = float(s.yaw)
	pitch = float(s.pitch)
	velocity = s.vel
	var flags := int(s.flags)
	var crouch_flag := flags & PlayerStateCodec.FLAG_CROUCH != 0
	if crouch_flag != crouched:
		_set_crouched(crouch_flag)
	grounded = flags & PlayerStateCodec.FLAG_GROUNDED != 0
	sliding = flags & PlayerStateCodec.FLAG_SLIDE != 0  # PBZ-026: replicated for presentation
	set_flashlight(flags & PlayerStateCodec.FLAG_FLASHLIGHT != 0)
	if _net_jump == -1:
		_net_jump = int(s.jump)
		_net_land = int(s.land)
		_net_action = int(s.action_seq)
	if int(s.jump) != _net_jump:
		_net_jump = int(s.jump)
		jump_count = _net_jump
		rig.play_action(&"jump")
		jumped.emit()
	if int(s.land) != _net_land:
		_net_land = int(s.land)
		register_landing(float(s.land_strength))
		land_count = _net_land
	if _net_dodge == -1:
		_net_dodge = int(s.get("dodge", 0))
	if int(s.get("dodge", 0)) != _net_dodge:
		_net_dodge = int(s.get("dodge", 0))
		dodge_count = _net_dodge
		var seen := Vector3(velocity.x, 0.0, velocity.z)
		rig.play_action(&"dodge")
		dodged.emit(seen.normalized() if seen.length_squared() > 0.01 else -global_basis.z)
	if int(s.action_seq) != _net_action:
		_net_action = int(s.action_seq)
		action_seq = _net_action
		action_name = s.action
		if action_name == &"reload":
			_reload_since = Time.get_ticks_msec()  # PBZ-135: another player's pod reload
			_reload_len = loadout.reload_seconds() if loadout != null else 0.0
			reload_shown.emit(_reload_len)  # PBZ-146
		elif action_name != &"":
			rig.play_action(action_name, head.global_position + aim_forward() * 0.6)
	crouch_amount = move_toward(crouch_amount, 1.0 if crouched else 0.0, delta * config.crouch_transition_speed)
	update_gait(delta, Vector2(velocity.x, velocity.z).length())


## Other players' flashlights: a small bright lens at the light (visible source) and membership in
## FlashlightGlare.GROUP, so the viewer's FlashlightGlare reacts when the beam points at them.
func _add_flashlight_lens() -> void:
	_flashlight.add_to_group(FlashlightGlare.GROUP)
	if config.flashlight_lens_radius <= 0.0:
		return
	var lens := MeshInstance3D.new()
	lens.name = "Lens"
	var sphere := SphereMesh.new()
	sphere.radius = config.flashlight_lens_radius
	sphere.height = config.flashlight_lens_radius * 2.0
	sphere.radial_segments = 12
	sphere.rings = 6
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = config.flashlight_color
	sphere.material = material
	lens.mesh = sphere
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flashlight.add_child(lens)


## Flashlight on/off: a SpotLight3D under the head (follows look pitch). The local player toggles
## it (action flashlight); remote peers follow the replicated flag. Shadows: local
## flashlight_shadows_local, others flashlight_shadows_remote (PlayerConfig). No battery.
func set_flashlight(on: bool) -> void:
	if on == flashlight_on:
		return
	flashlight_on = on
	if on and _flashlight == null:
		_flashlight = SpotLight3D.new()
		_flashlight.name = "Flashlight"
		_flashlight.position = FLASHLIGHT_OFFSET
		_flashlight.light_color = config.flashlight_color
		_flashlight.light_energy = config.flashlight_energy
		_flashlight.spot_range = config.flashlight_range
		_flashlight.spot_angle = config.flashlight_angle
		_flashlight.spot_angle_attenuation = 0.8
		_flashlight.shadow_enabled = config.flashlight_shadows_local if is_local else config.flashlight_shadows_remote
		_flashlight.shadow_bias = 0.03
		head.add_child(_flashlight)
		if not is_local:
			_add_flashlight_lens()
	if _flashlight:
		_flashlight.visible = on
	Audio.play_at(&"flashlight_click", head.global_position, -3.0 if is_local else -6.0, 1.05 if on else 0.95, &"quiet")


## B06-W10: facing a wall or closed door at arm's length, the fixed offset put the light behind the
## surface (lighting the far side, leaving the surface in front dark). The light moves back along
## its offset to just before the first surface between the head and its usual place.
func _place_flashlight() -> void:
	if _flashlight == null or not flashlight_on or not is_inside_tree():
		return
	var origin := head.global_position
	var target := head.to_global(FLASHLIGHT_OFFSET * ((FLASHLIGHT_OFFSET.length() + FLASHLIGHT_SURFACE_GAP) / FLASHLIGHT_OFFSET.length()))
	var hit := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(origin, target, PlayerInteractor.RAY_MASK, [get_rid()]))
	var fraction := 1.0
	if not hit.is_empty():
		var reach := maxf(0.0, origin.distance_to(hit.position) - FLASHLIGHT_SURFACE_GAP)
		fraction = clampf(reach / FLASHLIGHT_OFFSET.length(), 0.05, 1.0)
	_flashlight.position = FLASHLIGHT_OFFSET * fraction


func _update_rig(delta: float) -> void:
	rig.velocity_local = global_basis.inverse() * Vector3(velocity.x, 0.0, velocity.z)
	rig.gait = gait
	rig.gait_phase = gait_phase
	rig.crouch_amount = crouch_amount
	rig.grounded = grounded
	rig.vertical_speed = velocity.y
	rig.look_pitch = pitch
	rig.yaw_rate = yaw_rate
	rig.hold_point = hold_point
	rig.sliding = sliding  # PBZ-134
	rig.lowered = respawning
	rig.reload_progress = reload_progress()  # PBZ-135
	if camera_rig and is_first_person():
		rig.view_transform = camera_rig.view_transform()
		rig.fp_hand_offset = camera_rig.hand_offset
	else:
		rig.view_transform = head.global_transform
		rig.fp_hand_offset = Vector3.ZERO
	rig.update_pose(delta)
