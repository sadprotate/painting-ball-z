class_name SpeakingIntensity
extends RefCounted
## Speaking intensity from the measured microphone level (pure logic, unit-tested). Measures
## loudness only: it never infers emotion or any other state. Intensity 0 = whisper, 0.5 = normal
## speech, 1 = shouting, from the calibrated level mapping in VoiceConfig; smoothed with a fast
## attack and a slow release. range_for() turns intensity into a hearing distance clamped to
## [min_range, max_range], so microphone sensitivity can never produce unlimited ranges.

var config: VoiceConfig
## Player calibration (dB added to the measured level), clamped to ±config.calibration_limit_db.
var calibration_db := 0.0
var value := 0.0


func _init(p_config: VoiceConfig = null) -> void:
	config = p_config if p_config != null else VoiceConfig.new()


## Instant intensity of one level (dBFS RMS) after calibration.
func level_to_intensity(level_db: float) -> float:
	var limit := config.calibration_limit_db
	var level := level_db + clampf(calibration_db, -limit, limit)
	if level <= config.whisper_level_db:
		return 0.0
	if level <= config.normal_level_db:
		return 0.5 * inverse_lerp(config.whisper_level_db, config.normal_level_db, level)
	if level <= config.shout_level_db:
		return 0.5 + 0.5 * inverse_lerp(config.normal_level_db, config.shout_level_db, level)
	return 1.0


## Feeds one frame; while speech is inactive the intensity decays. Returns the smoothed value.
func update(level_db: float, speaking: bool, dt: float) -> float:
	var target := level_to_intensity(level_db) if speaking else 0.0
	var tau := config.intensity_attack_sec if target > value else config.intensity_release_sec
	value = lerpf(value, target, 1.0 - exp(-dt / maxf(tau, 0.001)))
	value = clampf(value, 0.0, 1.0)
	return value


## Hearing distance (m) for an intensity; always within [min_range, max_range].
static func range_for(intensity: float, cfg: VoiceConfig) -> float:
	intensity = clampf(intensity, 0.0, 1.0) if is_finite(intensity) else 0.5
	var r := lerpf(cfg.whisper_range, cfg.normal_range, intensity * 2.0) if intensity <= 0.5 \
			else lerpf(cfg.normal_range, cfg.shout_range, (intensity - 0.5) * 2.0)
	return clampf(r, cfg.min_range, cfg.max_range)


## Playback gain 0..1 at a (propagation) distance for a hearing range (VoiceConfig curve).
static func distance_gain(distance: float, hearing_range: float, cfg: VoiceConfig) -> float:
	var near := cfg.full_volume_distance
	if distance <= near:
		return 1.0
	if distance >= hearing_range:
		return 0.0
	var t := clampf((distance - near) / maxf(hearing_range - near, 0.01), 0.0, 1.0)
	if cfg.rolloff_curve != null:
		return clampf(cfg.rolloff_curve.sample(t), 0.0, 1.0)
	return pow(1.0 - t, cfg.rolloff_exponent)


## Calibration offset that makes `measured_normal_db` (the player's ordinary speech) map to
## normal speech, within the configured limit.
static func calibration_for(measured_normal_db: float, cfg: VoiceConfig) -> float:
	return clampf(cfg.normal_level_db - measured_normal_db, -cfg.calibration_limit_db, cfg.calibration_limit_db)
