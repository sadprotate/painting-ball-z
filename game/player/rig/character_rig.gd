class_name CharacterRig
extends Node3D
## Replaceable character visuals. PlayerCharacter instantiates PlayerConfig.rig_scene (whose root
## must extend this class), writes the animation inputs below every frame and calls update_pose().
## The rig is purely visual: it never moves the body, and gameplay never reads it.
##
## To replace the placeholder: create a scene with your model (e.g. an imported glTF with a
## Skeleton3D and AnimationTree), give its root a script that extends CharacterRig, map the inputs
## to your animation parameters in update_pose(), implement set_view_mode() (hide the head for the
## local first-person view, keep its shadow) and play_action(), then assign the scene to
## PlayerConfig.rig_scene. See docs/features/player.md, "Replacing the character".
##
## Rig space: origin at the character's feet, facing -Z, Y up.

## Horizontal velocity in rig space (m/s).
var velocity_local := Vector3.ZERO
## PlayerCharacter.Gait (IDLE, WALK, SPRINT, CROUCH).
var gait := 0
## Locomotion cycle in radians; a foot is planted at every multiple of PI (left at even, right at odd).
var gait_phase := 0.0
## 0 = standing, 1 = fully crouched (smoothed).
var crouch_amount := 0.0
var grounded := true
var vertical_speed := 0.0
## Aim pitch in radians (positive = up).
var look_pitch := 0.0
## Body turn rate in radians per second (for turning in place).
var yaw_rate := 0.0
## Global transform of the eyes/camera (aim): used for first-person hands and held objects.
var view_transform := Transform3D()
## Global position of a held object's centre, or null when the hands are empty.
var hold_point: Variant = null
var hold_radius := 0.25
## Camera-space offset added to first-person hands (sway and bob).
var fp_hand_offset := Vector3.ZERO
## True for the locally controlled character in first-person view.
var first_person := false
## PBZ-134: sliding (crouch-held momentum, PlayerCharacter.sliding) and lowered (respawning: the
## first-person marker stays down until the new life).
var sliding := false
var lowered := false
## PBZ-135: progress 0..1 of a running hopper reload (the one-handed pod pour), -1 when none.
var reload_progress := -1.0
## PBZ-027: the stickman's shape and the body heights it is posed for, set by PlayerCharacter before
## the rig enters the tree. The hit volumes use the same values (StickmanHitboxes), so a rig built
## from them shows where the player can be hit. Null: the rig keeps its own proportions.
var proportions: StickmanProportions
var standing_height := 1.8
var crouch_height := 1.15
## PBZ-143: the outline's colour (null: none) and this rig's own outline material.
var _outline_color: Variant = null
var _outline_material: ShaderMaterial


## Local first-person view on/off: hide the head (keep its shadow), switch to view-space hands.
func set_view_mode(local_first_person: bool) -> void:
	first_person = local_first_person


## One-shot animation: &"reach" (point = global target), &"throw", &"drop", &"jump",
## &"land" (strength 0..1); PBZ-134: &"dodge", &"fire", &"hit" (point = global impact point),
## &"equip" (new equipment shown off) and &"raise" (the first-person marker comes up at a new life).
func play_action(_action: StringName, _point: Vector3 = Vector3.ZERO, _strength: float = 1.0) -> void:
	pass


## Apply the inputs above. Called every rendered frame.
func update_pose(_delta: float) -> void:
	pass


## PBZ-133: the equipment this character holds (Loadout; null = the starting set). Rigs without
## held equipment ignore it.
func set_equipment(_loadout: Loadout) -> void:
	pass


## PBZ-133: global position of the held marker's muzzle as drawn (the first-person view model for the
## local first-person character), or null when this rig shows no marker.
func muzzle_position() -> Variant:
	return null


## Cosmetic per-player variation for the neutral appearance (e.g. clothing shade by roster order;
## used when no skin colour applies, groups.md "Colours").
func set_tint(_index: int) -> void:
	pass


## Skin colour of this character (v1.1.0, groups.md): a Color (the player's or team's colour) or
## null for the neutral appearance. Change only this instance's own material copies, so one
## player's colour never reaches another character, and keep textures, shading and animation
## (tint_material multiplies the albedo).
func set_skin_color(_color: Variant) -> void:
	pass


## PBZ-143: the outline around this character (PlayerOutline): its colour, or null for none. Kept,
## so parts rebuilt later (a new marker) get it too (refresh_outline).
func set_outline(color: Variant) -> void:
	_outline_color = color
	if color is Color:
		if _outline_material == null:
			_outline_material = PlayerOutline.new_material(color)
		else:
			_outline_material.set_shader_parameter(&"outline_color", color)
	refresh_outline()


## The outline colour set (null: none).
func outline_color() -> Variant:
	return _outline_color


## Puts the outline on every character mesh (or takes it off); rigs call it after rebuilding parts.
func refresh_outline() -> void:
	PlayerOutline.apply(self, _outline_material if _outline_color is Color else null, _outline_skip())


## Parts never outlined (the first-person view model); null for none.
func _outline_skip() -> Node:
	return null


## Global position just above the head, following posture (nameplates, player.md "Nameplates").
## Default: a standing head height that lowers while crouched; rigs with a head bone override it.
func nameplate_anchor() -> Vector3:
	return global_position + Vector3.UP * lerpf(1.85, 1.3, crouch_amount)


## Sets the colour of a material: albedo of a BaseMaterial3D (multiplies its texture) or the
## "skin_color" uniform of a ShaderMaterial (custom shaders declare it to support skin colours).
static func tint_material(material: Material, color: Color) -> void:
	if material is BaseMaterial3D:
		(material as BaseMaterial3D).albedo_color = color
	elif material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter(&"skin_color", color)


static func material_color(material: Material) -> Color:
	if material is BaseMaterial3D:
		return (material as BaseMaterial3D).albedo_color
	if material is ShaderMaterial:
		var v: Variant = (material as ShaderMaterial).get_shader_parameter(&"skin_color")
		return v if v is Color else Color.WHITE
	return Color.WHITE
