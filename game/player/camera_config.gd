class_name CameraConfig
extends Resource
## Local camera presentation defaults (res://game/player/default_camera_config.tres), developer
## controlled. fov, third_person_distance and third_person_offset.y are the defaults of the player
## settings camera/fov, camera/third_person_distance and camera/third_person_height
## (SettingsSchema); the effect switches stay developer options, the player scales them with
## gameplay/head_bob and gameplay/screen_shake. Nothing here affects other players.

@export_group("View")
@export_range(40.0, 120.0, 1.0, "suffix:°") var fov := 75.0
@export_range(0.01, 0.5, 0.01, "suffix:m") var near_clip := 0.05
## Eye position relative to the head pivot (forward is -Z), keeps the face out of the view.
@export var eye_offset := Vector3(0.0, 0.05, -0.12)

@export_group("Third person")
@export var start_in_third_person := false
@export_range(0.5, 10.0, 0.1, "suffix:m") var third_person_distance := 2.8
@export var third_person_offset := Vector3(0.4, 0.25, 0.0)
@export_range(1.0, 30.0, 0.5) var view_transition_speed := 7.0
## Radius of the collision probe that keeps the third-person camera out of walls.
@export_range(0.05, 0.5, 0.01, "suffix:m") var collision_radius := 0.2

@export_group("Effects")
@export var head_bob := true
@export_range(0.0, 0.2, 0.005, "suffix:m") var bob_walk := 0.03
@export_range(0.0, 0.2, 0.005, "suffix:m") var bob_sprint := 0.06
@export_range(0.0, 0.2, 0.005, "suffix:m") var bob_crouch := 0.015
@export var hand_sway := true
@export_range(0.0, 0.2, 0.005, "suffix:m") var sway_amount := 0.04
@export var breathing := true
@export_range(0.0, 0.05, 0.001, "suffix:m") var breathing_amount := 0.006
@export var landing_effect := true
@export_range(0.0, 0.5, 0.01, "suffix:m") var landing_amount := 0.12


## Value of a camera option: the registered player setting camera/<key> when there is one, else
## this resource's value.
func option(key: String) -> Variant:
	var id := "camera/" + key
	return Settings.get_setting(id) if Settings.has_setting(id) else get(key)


static func load_default() -> CameraConfig:
	var config := load("res://game/player/default_camera_config.tres") as CameraConfig
	return config if config else CameraConfig.new()
