class_name PlayerOutline
extends RefCounted
## PBZ-143 (GAME.md §13 "Subtle colored outline/glow improves readability, without mandatory
## through-wall visibility", ART_DIRECTION.md §4, UI-06): a thin glow in the player's colour around
## other players' characters, so a far, thin stickman stays readable against any scenery and its
## team is recognizable under an aura.
## An inverted hull: `player_outline.gdshader` as the material overlay of every mesh of the
## character's own cel material (CharacterLook), its back faces pushed out by a constant number of
## screen pixels. It is depth-tested like the body: whatever hides the body hides the outline, so
## it never reveals a player behind a wall (visible silhouettes only, the GAME.md default). Not on
## the local character (first person), the view model or effects (aura, protection shell, paint).
## The Gameplay setting Player Outlines turns it off. Local presentation: nothing is replicated.

const SHADER_PATH := "res://game/look/player_outline.gdshader"
const SETTING := "gameplay/player_outlines"
## Band width in interface pixels at the 648-pixel base height: about 2.3 px at 1080p, 3.1 at 1440p.
const WIDTH_PX := 1.4
## Share of white mixed into the player's colour: a lighter glow of the same hue, legible on the
## dark parts (mask, limbs) and on dark scenery, like the nameplate's text (Nameplate.TEXT_LIGHTEN).
const LIGHTEN := 0.35
## The band of a neutral player (no team or own colour).
const NEUTRAL := Color(0.92, 0.92, 0.92)

static var _shader: Shader


## The player's choice (Gameplay > Player Outlines); on by default.
static func enabled() -> bool:
	if Engine.get_main_loop() != null and Settings.has_setting(SETTING):
		return bool(Settings.get_setting(SETTING))
	return true


## The band's colour for a character of colour `skin` (Groups.skin_color: a Color or null).
static func color_for(skin: Variant) -> Color:
	var base: Color = skin if skin is Color else NEUTRAL
	var color := base.lerp(Color.WHITE, LIGHTEN)
	color.a = 1.0
	return color


static func shader() -> Shader:
	if _shader == null:
		_shader = load(SHADER_PATH) as Shader
	return _shader


static func new_material(color: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader()
	material.set_shader_parameter(&"outline_color", color)
	material.set_shader_parameter(&"width_px", WIDTH_PX)
	return material


## A mesh of the character itself: its cel material (CharacterLook), outside the view model.
static func is_character_mesh(mesh: GeometryInstance3D) -> bool:
	var material := mesh.material_override as ShaderMaterial
	return (material != null and material.shader != null and material.shader.resource_path == CharacterLook.SHADER_PATH
		and mesh.layers != PlayerCamera.VIEW_MODEL_LAYER)


## Puts `overlay` (null: none) on every character mesh under `root`, except under `skip`. Returns
## how many meshes it set.
static func apply(root: Node, overlay: Material, skip: Node = null) -> int:
	var count := 0
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var mesh := node as GeometryInstance3D
		if skip != null and (skip == mesh or skip.is_ancestor_of(mesh)):
			continue
		if is_character_mesh(mesh):
			mesh.material_overlay = overlay
			count += 1
	return count
