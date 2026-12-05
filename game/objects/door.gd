@tool
class_name Door
extends Node3D
## Reusable hinged door (docs/features/interactions.md "Doors"). Builds its panel from the
## exported size; place the node at the bottom centre of the doorway, panel along local X,
## doorway normal along local Z. Open/closed is host-authoritative (interaction → host →
## reliable broadcast); every peer animates the panel itself from that state.
## The door swings away from the player who opens it. It never traps anyone: the host refuses to
## close while a player stands in the closing sweep and reopens if someone steps in while it
## closes. Batch 03 occlusion reads is_open, get_open_amount() and get_obstruction().
## No locks or keys (game-specific).

signal state_changed(open: bool)

## Render layer of the panel and handles (layer 20). Every light illuminates it except OpeningLight
## daylight, which sits just outside a doorway and would put a hot spot on the closed door's outer
## face; the panel still casts that light's shadow, so a closed door blocks the daylight (R04).
const PANEL_RENDER_LAYER := 1 << 19

@export var net_id := ""
@export var width := 1.0:
	set(v): width = v; _rebuild()
@export var height := 2.1:
	set(v): height = v; _rebuild()
@export var thickness := 0.06:
	set(v): thickness = v; _rebuild()
## The visible panel overlaps the frame by this much (sides, top, floor) so a closed door leaves no
## see-through slot and blocks light completely (playtest R04); the overlap is hidden inside the
## wall while closed. The collision panel keeps its clearance (1 cm at the sides) for swinging.
@export var seal := 0.02:
	set(v): seal = v; _rebuild()
@export var open_angle := 100.0
## Seconds for a full open or close.
@export var open_time := 0.55
@export var start_open := false
@export var material: Material:
	set(v): material = v; _rebuild()
@export var prompt_open := "Open door"
@export var prompt_close := "Close door"
## How much a fully closed door blocks sound for Batch 03 occlusion (0..1).
@export_range(0.0, 1.0) var obstruction := 1.0
@export var surface: StringName = &"metal"
## Sound through the closed door (Batch 03 acoustics); null = AcousticConfig.door_material.
## Use a material with transmission 0 for a fully sound-blocking door.
@export var acoustic_material: AcousticMaterial

var net_index := -1
var is_open := false
## +1 swings toward local -Z, -1 toward +Z.
var swing := 1.0
var open_amount := 0.0

var _panel: AnimatableBody3D


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return
	add_to_group(&"net_entity")
	add_to_group(&"interactable")
	is_open = start_open
	open_amount = 1.0 if is_open else 0.0
	_apply_pose()


func interaction_prompt(_player: PlayerCharacter) -> String:
	return prompt_close if is_open else prompt_open


func host_interact(player: PlayerCharacter) -> void:
	if is_open:
		if _sweep_blocked():
			return
		is_open = false
	else:
		swing = 1.0 if to_local(player.global_position).z >= 0.0 else -1.0
		is_open = true
	_changed()
	WorldSync.broadcast_entity(self)
	GameNoise.emit_noise(global_position, net_id, &"interaction", GameNoise.config.interaction, surface)


func get_state() -> Dictionary:
	return {open = is_open, swing = swing}


func apply_state(state: Dictionary, _event: StringName = &"") -> void:
	var was_open := is_open
	var was_swing := swing
	is_open = bool(state.get("open", is_open))
	swing = 1.0 if float(state.get("swing", swing)) >= 0.0 else -1.0
	if is_open != was_open:
		_changed()
	elif swing != was_swing:
		_apply_pose()  # B06-W05: same open state, other side: redraw now (no animation runs)


## 0 closed .. 1 fully open (animated).
func get_open_amount() -> float:
	return open_amount


## How much the door currently blocks sound (Batch 03): obstruction when closed, 0 when open.
func get_obstruction() -> float:
	return obstruction * (1.0 - clampf(open_amount * 3.0, 0.0, 1.0))


func panel_body() -> AnimatableBody3D:
	return _panel


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var target := 1.0 if is_open else 0.0
	if open_amount == target:
		return
	if Session.is_host and not is_open and _sweep_blocked():
		is_open = true  # someone stepped into the closing door: open again
		_changed()
		WorldSync.broadcast_entity(self)
		return
	open_amount = move_toward(open_amount, target, delta / maxf(0.05, open_time))
	_apply_pose()
	if open_amount == 0.0:
		Audio.play_at(&"door_close", _panel.global_position)


func _changed() -> void:
	if is_open:
		Audio.play_at(&"door_open", _panel.global_position)
	state_changed.emit(is_open)


## Moves the panel body itself around the hinge (an AnimatableBody3D only syncs its physics
## body when its own transform changes, not when a parent node rotates).
func _apply_pose() -> void:
	var t := open_amount * open_amount * (3.0 - 2.0 * open_amount)
	var turn := Basis(Vector3.UP, swing * deg_to_rad(open_angle) * t)
	var hinge := Vector3(-width * 0.5, 0.0, 0.0)
	_panel.transform = Transform3D(turn, hinge + turn * Vector3(width * 0.5, height * 0.5, 0.0))


## Host: is any player inside the area the panel sweeps while closing?
func _sweep_blocked() -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(width, height - 0.1, width + 0.2)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = 2  # players
	query.transform = global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, height * 0.5, -swing * (width * 0.5 - 0.1)))
	return not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _panel:
		_panel.free()
	_panel = AnimatableBody3D.new()
	_panel.name = "Panel"
	_panel.sync_to_physics = true
	_panel.collision_layer = 1 | 8  # world (blocks players and props) + interactable
	_panel.collision_mask = 0
	_panel.set_meta(&"surface", surface)
	add_child(_panel)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width - 0.02, height - 0.01, thickness)
	shape.shape = box
	_panel.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = box.size + Vector3(seal, seal, 0.0) * 2.0
	mesh.mesh = box_mesh
	mesh.material_override = material
	mesh.layers = PANEL_RENDER_LAYER
	_panel.add_child(mesh)
	for side in [-1.0, 1.0]:
		var handle := MeshInstance3D.new()
		var handle_mesh := BoxMesh.new()
		handle_mesh.size = Vector3(0.12, 0.03, 0.04)
		handle.mesh = handle_mesh
		handle.layers = PANEL_RENDER_LAYER
		handle.position = Vector3(width * 0.5 - 0.12, -0.05, side * (thickness * 0.5 + 0.03))
		_panel.add_child(handle)
	_apply_pose()
