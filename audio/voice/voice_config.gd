class_name VoiceConfig
extends Resource
## Voice communication parameters (docs/features/communication.md "Configuration"). The active
## resource comes from project setting communication/voice_config
## (default res://audio/voice/default_voice_config.tres). Everyone in a session should use the
## same values (they ship with the game); the host still bounds remote input.

@export_group("Capture")
@export var default_gain_db := 0.0
@export var gain_min_db := -12.0
@export var gain_max_db := 18.0

@export_group("Voice activation")
## Default activation threshold (dBFS RMS of a 10 ms frame); players adjust it in Settings.
@export var default_threshold_db := -46.0
@export var threshold_min_db := -70.0
@export var threshold_max_db := -15.0
## Consecutive 10 ms frames above the threshold needed to open (rejects clicks).
@export var activation_frames := 2
## Speech hold: transmission stays open this long after the level drops (no flicker, no clipped endings).
@export var hangover_ms := 450
## Audio from just before activation that is sent first (no clipped word starts).
@export var preroll_ms := 150
## The effective threshold never sits closer than this to the measured background noise floor.
@export var noise_floor_margin_db := 9.0
## How fast the noise floor estimate may rise (it falls immediately).
@export var noise_floor_rise_db_per_sec := 1.5

@export_group("Speaking intensity")
## Calibrated speech levels (dBFS RMS) that map to intensity 0 (whisper), 0.5 (normal) and 1 (shout).
@export var whisper_level_db := -44.0
@export var normal_level_db := -28.0
@export var shout_level_db := -12.0
## Hearing ranges (m) at intensity 0, 0.5 and 1, linear in between; always clamped to min/max.
@export var whisper_range := 5.0
@export var normal_range := 15.0
@export var shout_range := 30.0
@export var min_range := 3.0
@export var max_range := 35.0
## Smoothing: intensity rises within attack, falls within release (stable transitions).
@export var intensity_attack_sec := 0.15
@export var intensity_release_sec := 0.9
## Calibration may move the level mapping by at most this much (dB) in either direction.
@export var calibration_limit_db := 12.0

@export_group("Proximity playback")
## Full volume up to this distance (m); beyond, the gain falls to 0 at the speaker's hearing range.
@export var full_volume_distance := 1.5
## gain = (1 - t) ^ rolloff_exponent with t = normalized distance between full volume and range.
@export var rolloff_exponent := 1.4
## Optional custom propagation curve (x: 0..1 normalized distance, y: gain); overrides the exponent.
@export var rolloff_curve: Curve
## Seconds over which the playback gain follows changes (movement, intensity, obstruction).
@export var gain_smoothing_sec := 0.15

@export_group("Network")
## Speaking-intensity/route updates per second while transmitting (P2P, a few bytes each).
@export var metadata_rate_hz := 10.0
## A speaker without metadata or audio for this long counts as silent.
@export var speaker_timeout_ms := 600
## Received audio buffered beyond this is dropped to keep latency bounded.
@export var playback_max_latency_ms := 220

@export_group("Profiles")
@export var natural_profile: VoiceProfile
@export var intercom_profile: VoiceProfile
@export var radio_profile: VoiceProfile

@export_group("Recorder")
@export var recorder_max_seconds := 30.0


static func load_default() -> VoiceConfig:
	var path := str(ProjectSettings.get_setting("communication/voice_config", "res://audio/voice/default_voice_config.tres"))
	var config := load(path) as VoiceConfig
	if config == null:
		push_warning("VoiceConfig: %s missing; using built-in defaults." % path)
		config = VoiceConfig.new()
	return config


## Profile by id (&"natural", &"intercom", &"radio"); null = natural (no processing).
func profile(id: StringName) -> VoiceProfile:
	match id:
		&"intercom":
			return intercom_profile
		&"radio":
			return radio_profile
	return natural_profile
