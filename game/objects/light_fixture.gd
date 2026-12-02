class_name LightFixture
extends Node3D
## A lamp: every Light3D child plus an emissive "Lamp" mesh child, switched together by
## set_light_on() (LightSwitch target). Light colour, energy, range and shadows are set on the
## Light3D child itself; shadows follow GraphicsSettings (docs/features/interactions.md).

@export var is_on := true

var _lamp_material: StandardMaterial3D


func _ready() -> void:
	var lamp := get_node_or_null("Lamp") as MeshInstance3D
	if lamp:
		var source := lamp.material_override as StandardMaterial3D
		_lamp_material = source.duplicate() if source else StandardMaterial3D.new()
		_lamp_material.emission_enabled = true
		_lamp_material.emission = Color(1.0, 0.97, 0.9)
		lamp.material_override = _lamp_material
	set_light_on(is_on)


func set_light_on(on: bool) -> void:
	is_on = on
	for child in get_children():
		if child is Light3D:
			(child as Light3D).visible = on
	if _lamp_material:
		_lamp_material.emission_energy_multiplier = 2.5 if on else 0.0
		_lamp_material.albedo_color = Color(0.95, 0.95, 0.92) if on else Color(0.35, 0.35, 0.35)
