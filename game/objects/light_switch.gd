class_name LightSwitch
extends Node3D
## Reusable wall switch (docs/features/interactions.md "Light switches"). Toggles any number of
## targets: nodes with set_light_on(bool) (LightFixture) or plain Light3D nodes (visibility).
## Place the node on a wall with local +Z facing out of the wall. State is host-authoritative and
## replicated reliably; every peer applies it to its own lights, so lighting and shadows match.

signal toggled(on: bool)

@export var net_id := ""
@export var targets: Array[NodePath] = []
@export var is_on := true
@export var prompt_on := "Turn the lights on"
@export var prompt_off := "Turn the lights off"

var net_index := -1
var _lever: MeshInstance3D


func _ready() -> void:
	add_to_group(&"net_entity")
	add_to_group(&"interactable")
	var body := StaticBody3D.new()
	body.name = "Plate"
	body.collision_layer = 8  # interactable only: rays find it, players do not bump into it
	body.collision_mask = 0
	body.set_meta(&"surface", &"metal")
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.12, 0.18, 0.06)
	shape.shape = box
	body.add_child(shape)
	var plate := MeshInstance3D.new()
	var plate_mesh := BoxMesh.new()
	plate_mesh.size = Vector3(0.1, 0.15, 0.015)
	plate.mesh = plate_mesh
	add_child(plate)
	_lever = MeshInstance3D.new()
	var lever_mesh := BoxMesh.new()
	lever_mesh.size = Vector3(0.03, 0.06, 0.03)
	_lever.mesh = lever_mesh
	_lever.position = Vector3(0, 0, 0.015)
	add_child(_lever)
	_apply()


func interaction_prompt(_player: PlayerCharacter) -> String:
	return prompt_off if is_on else prompt_on


func host_interact(_player: PlayerCharacter) -> void:
	is_on = not is_on
	_apply()
	_click()
	WorldSync.broadcast_entity(self)
	GameNoise.emit_noise(global_position, net_id, &"interaction", GameNoise.config.interaction * 0.3)


func get_state() -> Dictionary:
	return {on = is_on}


func apply_state(state: Dictionary, _event: StringName = &"") -> void:
	var value := bool(state.get("on", is_on))
	if value != is_on:
		is_on = value
		_apply()
		_click()


func _apply() -> void:
	_lever.rotation.x = deg_to_rad(-25.0 if is_on else 25.0)
	for path in targets:
		var node := get_node_or_null(path)
		if node == null:
			continue
		if node.has_method("set_light_on"):
			node.set_light_on(is_on)
		elif node is Light3D:
			(node as Light3D).visible = is_on
	toggled.emit(is_on)


func _click() -> void:
	Audio.play_at(&"switch_click", global_position, 0.0, 1.06 if is_on else 0.94, &"quiet")
