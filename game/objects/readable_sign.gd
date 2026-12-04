@tool
class_name ReadableSign
extends Node3D
## Readable sign (docs/features/interactions.md "Signs"): a board (on a post unless wall_mounted)
## showing its title in the world; interacting (E) opens the full text in a panel on the reading
## player's screen only (no network state, the world keeps running). Text may contain action
## placeholders such as {interact} or {jump}; they show the current key binding.

@export var title := "Sign":
	set(v): title = v; _rebuild()
@export_multiline var text := ""
@export var wall_mounted := false:
	set(v): wall_mounted = v; _rebuild()
@export var board_size := Vector2(1.1, 0.7):
	set(v): board_size = v; _rebuild()
## Height of the board centre above the node origin (floor).
@export var board_height := 1.5:
	set(v): board_height = v; _rebuild()
@export var prompt := "Read sign"

var _built: Node3D


func _ready() -> void:
	_rebuild()
	if not Engine.is_editor_hint():
		add_to_group(&"interactable")
		InputDevices.prompts_changed.connect(_rebuild)  # "Read: <key>" follows bindings and device


func interaction_prompt(_player: PlayerCharacter) -> String:
	return prompt


## Reading is local: opens the panel and needs no host.
func interact_locally(_player: PlayerCharacter) -> bool:
	if App.instance:
		ReadablePanel.open(title, expand_placeholders(text))
	return true


func host_interact(_player: PlayerCharacter) -> void:
	pass


## Replaces {action} with the action's current key label (PlayerInput.action_label).
static func expand_placeholders(source: String) -> String:
	var result := source
	for action in InputMap.get_actions():
		var token := "{%s}" % action
		if result.contains(token):
			result = result.replace(token, PlayerInput.action_label(action))
	return result


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _built:
		_built.free()
	_built = Node3D.new()
	_built.name = "Built"
	add_child(_built)
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 8  # world + interactable
	body.set_meta(&"acoustic_material", &"none")  # sound passes around signs
	body.collision_mask = 0
	body.set_meta(&"surface", &"concrete")
	_built.add_child(body)
	var board_depth := 0.05
	_box(body, Vector3(board_size.x, board_size.y, board_depth), Vector3(0, board_height, 0), Color(0.82, 0.82, 0.8))
	if not wall_mounted:
		_box(body, Vector3(0.08, board_height - board_size.y * 0.5, 0.08), Vector3(0, (board_height - board_size.y * 0.5) * 0.5, -0.04), Color(0.4, 0.4, 0.4))
	var label := Label3D.new()
	label.text = title
	label.font_size = 48
	label.pixel_size = 0.004
	label.modulate = Color(0.12, 0.12, 0.12)
	label.outline_size = 0
	label.width = board_size.x / label.pixel_size * 0.92
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.position = Vector3(0, board_height + 0.06, board_depth * 0.5 + 0.004)
	label.double_sided = false
	_built.add_child(label)
	var hint := Label3D.new()
	hint.text = "Read: %s" % PlayerInput.action_label(&"interact") if not Engine.is_editor_hint() else "Read: E"
	hint.font_size = 32
	hint.pixel_size = 0.004
	hint.modulate = Color(0.3, 0.3, 0.3)
	hint.outline_size = 0
	hint.position = Vector3(0, board_height - board_size.y * 0.5 + 0.08, board_depth * 0.5 + 0.004)
	hint.double_sided = false
	_built.add_child(hint)


func _box(body: StaticBody3D, size: Vector3, center: Vector3, color: Color) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = center
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh.mesh = box_mesh
	mesh.position = center
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mesh.material_override = mat
	body.add_child(mesh)
