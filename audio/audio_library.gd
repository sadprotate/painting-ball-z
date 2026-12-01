class_name AudioLibrary
extends Resource
## Central, replaceable references to every sound (audio/audio_library.tres).
## Replace a sound by assigning another stream in the inspector, or by overwriting the file at
## the same path under assets/audio/. Any AudioStream type works (WAV, OGG, MP3).

@export_group("Interface")
@export var ui_click: AudioStream
@export var ui_select: AudioStream
@export var ui_confirm: AudioStream
@export var ui_back: AudioStream
@export var ui_notify: AudioStream
@export var ui_error: AudioStream

@export_group("Music")
@export var menu_music: AudioStream

@export_group("Other")
## Sounds for future systems (player, interactions, environment), looked up by id.
@export var extra: Dictionary[StringName, AudioStream] = {}


func get_stream(id: StringName) -> AudioStream:
	var value: Variant = get(id)
	if value is AudioStream:
		return value
	return extra.get(id)
