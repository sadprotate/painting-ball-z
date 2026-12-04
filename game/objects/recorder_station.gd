class_name RecorderStation
extends Node3D
## Solo audio recording station (communication.md "Recording station"): record your own
## microphone (local, temporary, ≤ 30 s), then play it back through this station's 3D speaker,
## optionally looped, and walk away to hear distance, doors, corners and walls. Playback goes
## through the universal acoustics (Acoustics.register_source) like any positional sound.
## Local only: other players never hear it, nothing is sent or saved; the recording is cleared
## when the match ends, the player leaves or the game closes. It validates capture, playback and
## acoustics, not network voice transmission.

## Looped playback stops by itself after this long (no unintended endless playback).
@export var max_loop_seconds := 300.0
@export var prompt := "Use recording station"

var recorder := VoiceRecorder.new()
var looping := false
var player: AudioStreamPlayer3D
var _light_material: StandardMaterial3D
var _playing_for := 0.0


func _ready() -> void:
	add_to_group(&"interactable")
	_build()
	recorder.changed.connect(_update_light)
	Session.state_changed.connect(func(state: Session.State) -> void:
		if state != Session.State.ACTIVE:
			stop_all())


func interaction_prompt(_player: PlayerCharacter) -> String:
	return prompt


func interact_locally(_player: PlayerCharacter) -> bool:
	if App.instance:
		RecorderPanel.open(self)
	return true


func host_interact(_player: PlayerCharacter) -> void:
	pass


func start_recording() -> String:
	stop_playback()
	return recorder.start()


func play(loop: bool) -> void:
	if not recorder.has_recording():
		return
	looping = loop
	player.stream = recorder.make_stream(loop)
	player.play()
	_playing_for = 0.0
	_update_light()


func stop_playback() -> void:
	if player and player.playing:
		player.stop()
	_update_light()


func stop_all() -> void:
	recorder.stop()
	stop_playback()


func clear() -> void:
	stop_playback()
	if player:
		player.stream = null
	recorder.clear()


func is_playing() -> bool:
	return player != null and player.playing


func _process(delta: float) -> void:
	if is_playing():
		_playing_for += delta
		if looping and _playing_for >= max_loop_seconds:
			stop_playback()


func _exit_tree() -> void:
	recorder.clear()  # never outlives the match


func _update_light() -> void:
	var level := 1.0 if recorder.recording else (0.55 if is_playing() else 0.08)
	_light_material.emission = Color(level, level, level)
	_light_material.albedo_color = Color(level, level, level)


func _build() -> void:
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1 | 8
	body.collision_mask = 0
	body.set_meta(&"surface", &"metal")
	body.set_meta(&"acoustic_material", &"none")
	add_child(body)
	_box(body, Vector3(0.6, 0.9, 0.45), Vector3(0, 0.45, 0), Color(0.35, 0.35, 0.36), true)
	_box(body, Vector3(0.56, 0.08, 0.4), Vector3(0, 0.94, 0), Color(0.55, 0.55, 0.56), true)
	_box(self, Vector3(0.3, 0.2, 0.02), Vector3(0, 0.55, 0.235), Color(0.18, 0.18, 0.19), false)  # speaker grille
	var light := _box(self, Vector3(0.06, 0.03, 0.06), Vector3(0.2, 1.0, 0.1), Color(0.1, 0.1, 0.1), false)
	_light_material = light.material_override as StandardMaterial3D
	_light_material.emission_enabled = true
	player = AudioStreamPlayer3D.new()
	player.name = "Playback"
	player.position = Vector3(0, 0.6, 0.3)
	player.bus = "Voice"
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.unit_size = 2.5
	player.max_distance = 35.0
	player.attenuation_filter_cutoff_hz = 20500.0
	add_child(player)
	Acoustics.register_source(player)
	_update_light()


func _box(parent: Node, size: Vector3, center: Vector3, color: Color, with_shape: bool) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.7
	mesh.material_override = material
	mesh.position = center
	parent.add_child(mesh)
	if with_shape:
		var shape := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		box_shape.size = size
		shape.shape = box_shape
		shape.position = center
		parent.add_child(shape)
	return mesh
