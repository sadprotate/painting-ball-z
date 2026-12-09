class_name CharacterLook
extends RefCounted
## PBZ-133 (ART_DIRECTION.md §4-§5; concept_art/Character Sheet.png and Paintball Equipement.png):
## the colours and cel materials (toon_character.gdshader) of the stickman and its equipment. The
## fixed parts share one material per key; team-coloured parts (head, torso, gloves, boots, marker
## body, hopper lid) use one material per character (team()), recoloured through
## CharacterRig.tint_material like every skin colour.

const SHADER_PATH := "res://game/look/toon_character.gdshader"

## Key -> {color, gloss, gloss_strength, rim, glow, glow_strength}.
const KEYS := {
	"dark": {color = Color("1b1c22"), gloss = 0.3, gloss_strength = 0.35},  # stick limbs, frame, strap, grip, barrel
	"mask": {color = Color("33363f"), gloss = 0.15, gloss_strength = 0.3},  # lower mask, hopper bowl
	"vent": {color = Color("0b0c0f")},  # mask vents, slots
	"lens": {color = Color("3fb4f2"), gloss = 0.9, gloss_strength = 1.1, rim = 0.7},
	"white": {color = Color("f4f4ef")},  # soles, emblems, stripes
	"metal": {color = Color("a7afbb"), gloss = 0.7, gloss_strength = 0.8},  # shroud, regulator, ports
	"brass": {color = Color("d9a23c"), gloss = 0.6, gloss_strength = 0.8},  # CO2 valve
	"silver": {color = Color("dde2e8"), gloss = 0.55, gloss_strength = 0.7},  # CO2 bottle
	"carbon": {color = Color("2a2e38"), gloss = 0.45, gloss_strength = 0.6},  # compressed-air bottle, electric shell
	"gold": {color = Color("ffc21a"), gloss = 0.6, gloss_strength = 0.8, glow = Color("ffb000"), glow_strength = 0.3},
	"glow": {color = Color("9ff6ff"), glow = Color("3fe0ff"), glow_strength = 1.6},  # light strips
	"gauge": {color = Color("fbfbf4")},
	"pod": {color = Color("cfd8e2"), gloss = 0.75, gloss_strength = 0.9, rim = 0.5},  # PBZ-135: reload pod (smoky plastic)
}

static var _shared := {}


## The shared material of a fixed part (KEYS; an unknown key is "dark").
static func material(key: String) -> ShaderMaterial:
	if not _shared.has(key):
		_shared[key] = _make(KEYS.get(key, KEYS["dark"]))
	return _shared[key]


## A new team-coloured material for one character, `color` until recoloured.
static func team(color: Color = Color(0.85, 0.85, 0.85)) -> ShaderMaterial:
	return _make({color = color, gloss = 0.45, gloss_strength = 0.5})


static func _make(spec: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER_PATH) as Shader
	m.set_shader_parameter(&"skin_color", spec.get("color", Color.WHITE))
	m.set_shader_parameter(&"gloss", float(spec.get("gloss", 0.0)))
	m.set_shader_parameter(&"gloss_strength", float(spec.get("gloss_strength", 0.6)))
	m.set_shader_parameter(&"rim_strength", float(spec.get("rim", 0.25)))
	m.set_shader_parameter(&"emission_color", spec.get("glow", Color.BLACK))
	m.set_shader_parameter(&"emission_strength", float(spec.get("glow_strength", 0.0)))
	return m
