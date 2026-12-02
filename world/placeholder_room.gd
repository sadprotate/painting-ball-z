extends Node3D
## Batch 01 placeholder match world: a plain room, eight spawn markers (Spawns/*), a camera at
## the local player's spawn with mouse look, and one plain avatar per other player that turns
## to show where that player looks (unreliable P2P messages through Session.send_look).
## Not a character controller and no nameplates; Batch 02 replaces this with the test map.

const LOOK_SEND_INTERVAL := 0.1
const MOUSE_SENSITIVITY := 0.0025
const EYE_HEIGHT := 1.6

var _camera: Camera3D
var _yaw := 0.0
var _pitch := 0.0
var _avatars: Dictionary = {}  # user_id -> Node3D
var _send_timer := 0.0
var _last_sent := Vector2(INF, INF)

@onready var _spawns: Node3D = $Spawns


func _ready() -> void:
	for marker in _spawns.get_children():
		var pad := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = 0.5
		disc.bottom_radius = 0.5
		disc.height = 0.02
		pad.mesh = disc
		marker.add_child(pad)
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.current = true
	var spawn := _spawn_marker(Session.local_user_id())
	_camera.position = spawn.position + Vector3.UP * EYE_HEIGHT
	_yaw = _facing_center(spawn.position)
	_apply_look()
	Session.roster_changed.connect(_sync_avatars)
	Session.look_received.connect(_on_look_received)
	_sync_avatars()


func _unhandled_input(event: InputEvent) -> void:
	# Look input only while the cursor is captured, i.e. no menu, dialog or chat has focus.
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * MOUSE_SENSITIVITY
		_pitch = clampf(_pitch - event.relative.y * MOUSE_SENSITIVITY, -1.4, 1.4)
		_apply_look()


func _process(delta: float) -> void:
	_send_timer += delta
	var look := Vector2(_yaw, _pitch)
	if _send_timer >= LOOK_SEND_INTERVAL and look.distance_to(_last_sent) > 0.001:
		_send_timer = 0.0
		_last_sent = look
		Session.send_look(_yaw, _pitch)


func _apply_look() -> void:
	_camera.rotation = Vector3(_pitch, _yaw, 0.0)


func _spawn_marker(user_id: String) -> Marker3D:
	var index := int(Session.roster.get(user_id, {}).get("spawn", 0))
	return _spawns.get_child(clampi(index, 0, _spawns.get_child_count() - 1)) as Marker3D


func _facing_center(from: Vector3) -> float:
	var dir := (Vector3.ZERO - from)
	return atan2(-dir.x, -dir.z)


func _sync_avatars() -> void:
	for user_id: String in _avatars.keys():
		if not Session.roster.has(user_id):
			_avatars[user_id].queue_free()
			_avatars.erase(user_id)
	for entry: Dictionary in Session.roster.values():
		if entry.user_id == Session.local_user_id() or _avatars.has(entry.user_id):
			continue
		var avatar := _make_avatar()
		var marker := _spawn_marker(entry.user_id)
		avatar.position = marker.position
		avatar.rotation.y = _facing_center(marker.position)
		add_child(avatar)
		_avatars[entry.user_id] = avatar


func _on_look_received(user_id: String, yaw: float, pitch: float) -> void:
	var avatar: Node3D = _avatars.get(user_id)
	if avatar:
		avatar.rotation.y = yaw
		avatar.get_node("Head").rotation.x = pitch


func _make_avatar() -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.35
	capsule.height = 1.7
	body.mesh = capsule
	body.position.y = 0.85
	root.add_child(body)
	var head := Node3D.new()
	head.name = "Head"
	head.position.y = EYE_HEIGHT
	root.add_child(head)
	var visor := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.4, 0.12, 0.3)
	visor.mesh = box
	visor.position = Vector3(0, 0, -0.3)
	head.add_child(visor)
	return root
