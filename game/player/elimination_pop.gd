class_name EliminationPop
extends Node3D
## PBZ-134 (GAME.md §13, presentation.md "Animation and movement effects"): the eliminated stickman
## popping away where it died, on every peer except the victim's own: a copy of its rig (the same
## proportions, colour and marker) knocked up and back, tumbling with flailing limbs and shrinking to
## nothing over LIFE_SEC, then a sparkle burst and gone. The real character has already been sent
## to its spawn (it blinks there while counting down). Purely visual: no collision, never sent.

const LIFE_SEC := 0.9
## Rise and backward drift over the lifetime (m) and the tumble (turns).
const RISE := 2.2
const DRIFT := 1.4
const SPIN_TURNS := 1.5
const TUMBLE_TURNS := 0.75

var rig: CharacterRig
var _t := 0.0
var _start: Transform3D


func setup(xform: Transform3D, color: Variant, loadout: Loadout, config: PlayerConfig) -> void:
	_start = xform
	global_transform = xform
	var scene := config.rig_scene if config != null and config.rig_scene else load("res://game/player/rig/procedural_humanoid_rig.tscn") as PackedScene
	rig = scene.instantiate() as CharacterRig
	rig.name = "Rig"
	if config != null:
		rig.proportions = config.stickman()
		rig.standing_height = config.standing_height
		rig.crouch_height = config.crouch_height
	add_child(rig)
	rig.set_equipment(loadout)
	rig.set_skin_color(color)
	rig.grounded = false
	rig.play_action(&"hit", xform.origin - xform.basis.z)  # thrown backwards: limbs out
	for mesh: GeometryInstance3D in rig.find_children("*", "GeometryInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(delta: float) -> void:
	_t += delta
	var k := clampf(_t / LIFE_SEC, 0.0, 1.0)
	if rig != null:
		rig.grounded = false
		rig.vertical_speed = lerpf(6.0, -2.0, k)
		rig.update_pose(delta)
	var rise := RISE * sin(k * PI * 0.5)
	var back := _start.basis.z.normalized() * DRIFT * k
	var spin := Basis(Vector3.UP, TAU * SPIN_TURNS * k) * Basis(Vector3.RIGHT, -TAU * TUMBLE_TURNS * k)
	var size := maxf(0.001, 1.0 - smoothstep(0.35, 1.0, k))
	# Tumble about the body's middle, not its feet.
	var middle := Vector3.UP * 0.9
	var pivot := Transform3D(_start.basis * spin * Basis.from_scale(Vector3.ONE * size), Vector3.ZERO)
	global_transform = Transform3D(Basis.IDENTITY, _start.origin + middle + Vector3.UP * rise + back) * pivot * Transform3D(Basis.IDENTITY, -middle)
	if _t >= LIFE_SEC:
		MovementEffects.burst(get_parent(), global_transform * middle, &"sparkle", Color(1.0, 0.9, 0.45), 1.0)
		queue_free()
		set_process(false)
