class_name VoiceActivity
extends RefCounted
## Voice activation detector (pure logic, unit-tested): decides per 10 ms frame whether speech is
## present. Effective threshold = max(player threshold, noise floor + margin): steady background
## noise raises it automatically. Opens after `activation_frames` frames above it, stays open for
## `hangover_ms` after the level drops (no flicker, no clipped endings). Pre-roll is handled by
## the caller (Voice keeps the last frames and sends them when activation opens).

var threshold_db := -46.0
var activation_frames := 2
var hangover_ms := 450.0
var noise_margin_db := 9.0
var noise_rise_db_per_sec := 1.5
var active := false
var noise_floor_db := -70.0

var _above := 0
var _hold_ms := 0.0


func configure(config: VoiceConfig, threshold: float) -> void:
	threshold_db = threshold
	activation_frames = maxi(1, config.activation_frames)
	hangover_ms = maxf(0.0, float(config.hangover_ms))
	noise_margin_db = config.noise_floor_margin_db
	noise_rise_db_per_sec = config.noise_floor_rise_db_per_sec


func effective_threshold() -> float:
	return maxf(threshold_db, noise_floor_db + noise_margin_db)


## Feeds one frame level (dBFS RMS) lasting frame_ms; returns whether speech is active.
func process(level_db: float, frame_ms: float = 10.0) -> bool:
	# Noise floor (minimum tracking): falls at once to quieter levels and rises slowly otherwise,
	# also while open, so steady noise above the threshold (fan, hum) closes the gate within
	# seconds, while the short dips between words keep pulling the floor back down during speech.
	if level_db < noise_floor_db:
		noise_floor_db = maxf(level_db, -90.0)
	else:
		noise_floor_db = minf(noise_floor_db + noise_rise_db_per_sec * frame_ms / 1000.0, -20.0)
	if level_db >= effective_threshold():
		_above += 1
		if _above >= activation_frames:
			active = true
			_hold_ms = hangover_ms
	else:
		_above = 0
		if active:
			_hold_ms -= frame_ms
			if _hold_ms <= 0.0:
				active = false
	return active


func reset() -> void:
	active = false
	_above = 0
	_hold_ms = 0.0
