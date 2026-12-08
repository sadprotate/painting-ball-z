class_name OutlinePass
extends MeshInstance3D
## PBZ-083 (ART_DIRECTION.md §3 "outline approach, with a cost per quality level"; presentation.md
## "Rendering foundation"; settings_ui.md "Graphics"): the full-screen quad drawing the stylized
## outlines (outline.gdshader) of everything opaque the camera sees. Its level follows the graphics
## setting `graphics/outlines` live: off (hidden, no cost), low (depth edges, one offset sample
## ring) or high (depth edges and normal creases, slightly thicker lines).

const SHADER := preload("res://game/look/outline.gdshader")
const SETTING := "graphics/outlines"
## Shader values per level; "off" hides the pass.
const LEVELS := {
	"low": {"thickness": 1.0, "use_normals": false},
	"high": {"thickness": 1.4, "use_normals": true},
}
## Drawn before other transparent effects (paint, particles), which then cover the lines.
const RENDER_PRIORITY := -64

var outline_color := Color(0.1, 0.1, 0.15):
	set(value):
		outline_color = value
		if _material:
			_material.set_shader_parameter("outline_color", value)

var level := ""
var _material: ShaderMaterial


func _init() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	mesh = quad
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.render_priority = RENDER_PRIORITY
	_material.set_shader_parameter("outline_color", outline_color)
	material_override = _material
	extra_cull_margin = 16384.0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ignore_occlusion_culling = true
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED


func _ready() -> void:
	apply_level(str(Settings.get_setting(SETTING)))
	Settings.setting_changed.connect(_on_setting_changed)


## Shows the pass at `value` (a LEVELS key) or hides it ("off" or unknown).
func apply_level(value: String) -> void:
	level = value if LEVELS.has(value) else "off"
	visible = level != "off"
	if visible:
		var values: Dictionary = LEVELS[level]
		_material.set_shader_parameter("thickness", values["thickness"])
		_material.set_shader_parameter("use_normals", values["use_normals"])


func shader_material() -> ShaderMaterial:
	return _material


func _on_setting_changed(id: String, value: Variant) -> void:
	if id == SETTING:
		apply_level(str(value))
