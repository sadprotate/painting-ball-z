class_name SoundEmitter
extends AudioStreamPlayer3D
## Positional looping environment sound (test emitter, machinery, ambience). Every peer plays its
## own copy; it carries no network state. The stream comes from the audio library by id, so it is
## replaced centrally; WAV streams are looped from start to end automatically. Registered with
## Acoustics: it plays from its apparent position through a pooled low-pass bus (its node moves;
## an anchor keeps the original spot).

@export var sound_id: StringName = &"emitter_hum"
## Audio.SPATIAL_PROFILES key (bus and attenuation).
@export var profile: StringName = &"ambience"
@export var start_playing := true


func _ready() -> void:
	Audio.apply_profile(self, profile)
	var source := Audio.library.get_stream(sound_id)
	if source == null:
		push_warning("SoundEmitter: no sound '%s' in the audio library." % sound_id)
		return
	if source is AudioStreamWAV:
		var wav := (source as AudioStreamWAV).duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
		stream = wav
	else:
		stream = source
		if "loop" in stream:
			stream.set("loop", true)
	if start_playing:
		play()
	Acoustics.register_source(self)  # walls, doors and openings shape it (audio.md "Acoustics")
