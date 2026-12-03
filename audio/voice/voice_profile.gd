class_name VoiceProfile
extends Resource
## Communication audio profile (docs/features/communication.md "Audio profiles"): lightweight bus
## effects applied to one playback route (natural voice, intercom speaker, walkie-talkie). Only
## band limiting and mild distortion: no pitch change, no voice transformation. Replace or edit
## the .tres files; an empty profile (all zero) plays the voice unprocessed.

@export var id: StringName = &"natural"
@export var display_name := "Natural"
## Extra gain of the route (dB).
@export var volume_db := 0.0
## Band limits in Hz; 0 disables the filter.
@export var highpass_hz := 0.0
@export var lowpass_hz := 0.0
## AudioEffectDistortion drive 0..1 (0 = off). Mode below: 0 clip, 1 atan, 2 lofi (bit crush), 3 overdrive, 4 waveshape.
@export_range(0.0, 1.0) var distortion := 0.0
@export var distortion_mode := 2
## Hearing range (m) of a device speaker playing this profile; 0 = use the voice intensity range.
@export var hearing_range := 0.0


## Fresh effect instances for one bus (filters first, then distortion).
func create_effects() -> Array[AudioEffect]:
	var effects: Array[AudioEffect] = []
	if highpass_hz > 0.0:
		var hp := AudioEffectHighPassFilter.new()
		hp.cutoff_hz = highpass_hz
		effects.append(hp)
	if lowpass_hz > 0.0:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = lowpass_hz
		effects.append(lp)
	if distortion > 0.0:
		var d := AudioEffectDistortion.new()
		d.mode = distortion_mode
		d.drive = distortion
		d.pre_gain = 0.0
		d.post_gain = -2.0
		effects.append(d)
	return effects
