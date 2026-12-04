class_name VoiceDevice
extends Node3D
## Remote voice routing endpoint (docs/features/communication.md "Remote voice routing"): a
## fixed communication device (wall intercom, radio station). Hold the interact key (E) while
## aiming at it to talk; every OTHER device on the same `channel` plays the voice through its own
## 3D speaker with this device's audio profile, distance and acoustics. Devices never re-transmit
## what they play (no feedback loops); the talker never hears themself.
##
## Authority: the host owns `holder` (one talker per device, validated reach, released when the
## talker leaves, walks away or the match ends) and replicates it (WorldSync entity state). Voice
## carries the route (this device's entity index) in its metadata; the host accepts it only while
## this device is held by that talker. Transmission is the hold itself: it ignores the push-to-talk
## key and voice activation, but respects "Microphone off", the microphone notice and host mute.
## No inventory, batteries, frequencies or progression.

@export var net_id := ""
## Devices with the same channel are paired (talk into one, hear it from the others).
@export var channel: StringName = &"intercom"
## VoiceConfig profile id: &"intercom", &"radio" or &"natural".
@export var profile_id: StringName = &"intercom"
@export var display_name := "Intercom"
## Playback gain of received voice (linear, before distance and acoustics).
@export_range(0.0, 2.0) var volume := 1.0
## Hearing range (m) of this speaker; 0 = the profile's hearing_range, else the talker's range.
@export var range_override := 0.0
## Floor-standing station (pedestal) instead of a wall-mounted panel.
@export var pedestal := false

var net_index := -1
## Host-replicated: user_id of the player holding this device ("" = nobody).
var holder := ""
var _local_holding := false
var _light: MeshInstance3D
var _light_material: StandardMaterial3D
var _speaker: Marker3D


func _ready() -> void:
	add_to_group(&"net_entity")
	add_to_group(&"interactable")
	_build()


# --- Voice routing contract (used by Voice) -----------------------------------------------------

func can_transmit() -> bool:
	return true


func is_held_by(user_id: String) -> bool:
	return holder != "" and holder == user_id


func receives_from(route_key: String) -> bool:
	if route_key == "" or route_key == net_id:
		return false
	for entity in WorldSync.entities:
		if is_instance_valid(entity) and str(entity.get("net_id")) == route_key:
			return entity is VoiceDevice and (entity as VoiceDevice).channel == channel
	return false


func speaker_position() -> Vector3:
	return _speaker.global_position if _speaker else global_position


func voice_profile() -> VoiceProfile:
	return Voice.config.profile(profile_id)


func hearing_range(voice_range: float) -> float:
	if range_override > 0.0:
		return range_override
	var profile := voice_profile()
	return profile.hearing_range if profile != null and profile.hearing_range > 0.0 else voice_range


# --- Interaction --------------------------------------------------------------------------------

func interaction_prompt(player: PlayerCharacter) -> String:
	if holder != "" and holder != player.user_id:
		return ""  # someone else is talking into it
	if _local_holding or holder == player.user_id:
		return "Transmitting (%s): release to stop" % display_name
	if not Voice.available():
		return "%s (voice unavailable)" % display_name
	if Voice.effective_mode() == Voice.Mode.OFF:
		return "%s (microphone off: Settings > Voice)" % display_name
	if Voice.is_admin_muted(player.user_id):
		return "%s (muted by the host)" % display_name
	return "Hold to talk (%s)" % display_name


## Press: start talking at once (local transmission + host request); release is watched in
## _process. Handled locally so the interactor sends no ordinary interaction.
func interact_locally(player: PlayerCharacter) -> bool:
	if interaction_prompt(player).begins_with("Hold"):
		begin_local_hold()
	return true


func begin_local_hold() -> void:
	if _local_holding:
		return
	_local_holding = true
	Voice.begin_device_hold(self)
	WorldSync.request_interact(self, interaction_point())
	_update_light()


func end_local_hold() -> void:
	if not _local_holding:
		return
	_local_holding = false
	Voice.end_device_hold(self)
	WorldSync.request_entity_action(self, &"release")
	_update_light()


func interaction_point() -> Vector3:
	return _light.global_position if _light else global_position


func host_interact(player: PlayerCharacter) -> void:
	if Voice.is_admin_muted(player.user_id):
		return  # B06-V10: a muted player cannot take a device (and block it for others)
	if holder == "" or holder == player.user_id:
		holder = player.user_id
		WorldSync.broadcast_entity(self)
		_update_light()


func host_action(player: PlayerCharacter, action: StringName) -> void:
	if action == &"release" and holder == player.user_id:
		_host_release()


func get_state() -> Dictionary:
	return {holder = holder}


func apply_state(state: Dictionary, _event: StringName = &"") -> void:
	holder = str(state.get("holder", ""))
	if _local_holding and holder != "" and holder != Session.local_user_id():
		# B06-W07: another player won the device: end the local hold (no false "transmitting").
		_local_holding = false
		Voice.end_device_hold(self)
	_update_light()


func _host_release() -> void:
	holder = ""
	WorldSync.broadcast_entity(self)
	_update_light()


func _process(_delta: float) -> void:
	if _local_holding and not _local_hold_valid():
		end_local_hold()
	if Session.is_host and holder != "" and not _host_hold_valid():
		_host_release()
	_update_light()


## Local talker: still holding E with gameplay input, still in reach, still in the match.
func _local_hold_valid() -> bool:
	var me := WorldSync.local_player()
	if Session.state != Session.State.ACTIVE or me == null or Voice.is_admin_muted(Session.local_user_id()):
		return false
	if me.input.scripted:
		return true  # scripted test characters release explicitly
	if App.instance == null or not App.instance.gameplay_input_allowed() or not Input.is_action_pressed(&"interact"):
		return false
	return me.aim_transform().origin.distance_to(interaction_point()) <= me.config.interact_distance + WorldSync.REACH_TOLERANCE


func _host_hold_valid() -> bool:
	var talker: PlayerCharacter = WorldSync.players.get(holder)
	if talker == null or Session.state != Session.State.ACTIVE or Session.is_away(holder) or Session.is_frozen() \
			or Voice.is_admin_muted(holder):
		return false  # left, reserved (connection lost), frozen (host change) or muted by the host (B06-V10)
	return talker.aim_transform().origin.distance_to(interaction_point()) <= talker.config.interact_distance + WorldSync.REACH_TOLERANCE + 0.5


func _exit_tree() -> void:
	if _local_holding:
		_local_holding = false
		Voice.end_device_hold(self)


# --- Indicator and model ------------------------------------------------------------------------

## Light: white while this device transmits, light gray while a paired device transmits
## (receiving), dark when idle.
func _update_light() -> void:
	if _light_material == null:
		return
	var level := 0.08
	if holder != "" or _local_holding:
		level = 1.0
	elif _paired_active():
		level = 0.55
	var color := Color(level, level, level)
	if not _light_material.emission.is_equal_approx(color):
		_light_material.emission = color
		_light_material.albedo_color = color


func _paired_active() -> bool:
	for entity in WorldSync.entities:
		if entity != self and entity is VoiceDevice and (entity as VoiceDevice).channel == channel and (entity as VoiceDevice).holder != "":
			return true
	return false


func _build() -> void:
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1 | 8 if pedestal else 8
	body.collision_mask = 0
	body.set_meta(&"surface", &"metal")
	body.set_meta(&"acoustic_material", &"none")
	add_child(body)
	var panel_size := Vector3(0.28, 0.4, 0.08)
	var panel_center := Vector3(0, 0, 0.04)
	if pedestal:
		_mesh_box(body, Vector3(0.35, 1.0, 0.35), Vector3(0, 0.5, 0), Color(0.35, 0.35, 0.36), true)
		panel_size = Vector3(0.32, 0.22, 0.2)
		panel_center = Vector3(0, 1.11, 0)
	_mesh_box(body, panel_size, panel_center, Color(0.55, 0.55, 0.56), true)
	# Speaker grille and indicator light on the front (+Z).
	var front := panel_center.z + panel_size.z * 0.5
	_mesh_box(self, Vector3(panel_size.x * 0.7, panel_size.y * 0.35, 0.01), Vector3(0, panel_center.y - panel_size.y * 0.15, front + 0.005), Color(0.18, 0.18, 0.19), false)
	_light = _mesh_box(self, Vector3(0.05, 0.05, 0.02), Vector3(0, panel_center.y + panel_size.y * 0.3, front + 0.01), Color(0.1, 0.1, 0.1), false)
	_light_material = _light.material_override as StandardMaterial3D
	_light_material.emission_enabled = true
	_speaker = Marker3D.new()
	_speaker.name = "Speaker"
	_speaker.position = Vector3(0, panel_center.y, front + 0.05)
	add_child(_speaker)
	_update_light()


func _mesh_box(parent: Node, size: Vector3, center: Vector3, color: Color, with_shape: bool) -> MeshInstance3D:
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
