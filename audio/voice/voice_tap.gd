class_name VoiceTap
extends RefCounted
## One playback route of one speaker's voice (docs/features/communication.md "Playback"):
## a global 2D player (lobby), the direct 3D player at the speaker's head, or a remote device
## speaker (intercom/radio). Owns an AudioStreamGenerator fed with the speaker's PCM, a dedicated
## bus from Audio.acquire_bus() (effect 0 = acoustic low-pass, then the profile's effects) for
## the 3D routes, and a smoothed gain (no clicks or jumps). Audio is only pushed while the route
## is audible; buffered audio beyond the latency limit is dropped.

enum Kind { GLOBAL, DIRECT, DEVICE }

const BUFFER_SEC := 0.5

var kind: Kind
var player: Node  # AudioStreamPlayer (GLOBAL) or AudioStreamPlayer3D
var bus := ""
var profile: VoiceProfile
## Route key: "" for GLOBAL/DIRECT, device net_id for DEVICE.
var key := ""
## Acoustics.evaluate_cached key of this route (set by Voice on first use).
var acoustic_key := ""
var target_gain := 0.0
var gain := 0.0
var cutoff_hz := 20500.0
var _cutoff := 20500.0
var _playback: AudioStreamGeneratorPlayback
var _rate := 0
var _capacity := 0
## Diagnostics: frames handed to the audio stream, frames refused because its buffer was full,
## buffer resets because playback fell behind (latency limit), frames skipped while inaudible.
var pushed := 0
var refused := 0
var resets := 0
var skipped := 0


static func create(parent: Node, p_kind: Kind, p_profile: VoiceProfile, p_key: String = "") -> VoiceTap:
	var tap := VoiceTap.new()
	tap.kind = p_kind
	tap.profile = p_profile
	tap.key = p_key
	if p_kind == Kind.GLOBAL:
		var p := AudioStreamPlayer.new()
		p.bus = "Voice"
		tap.player = p
	else:
		var p3 := AudioStreamPlayer3D.new()
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED  # Voice computes the gain
		p3.attenuation_filter_cutoff_hz = 20500.0
		p3.max_distance = 0.0
		p3.panning_strength = 1.0
		var effects: Array[AudioEffect] = p_profile.create_effects() if p_profile != null else []
		tap.bus = Audio.acquire_bus("Voice", effects)
		p3.bus = tap.bus
		tap.player = p3
	tap.player.volume_db = -80.0
	parent.add_child(tap.player)
	return tap


## Converted speaker audio (stereo floats). Starts the stream at the first audible push.
func push(stereo: PackedVector2Array, rate: int, max_latency_sec: float) -> void:
	if target_gain < 0.0005 and gain < 0.0005:
		skipped += 1
		if _playback != null and player.playing:
			player.stop()
			_playback = null
		return
	if _playback == null or rate != _rate:
		_begin(rate)
	var filled := _capacity - _playback.get_frames_available()
	if filled > int(max_latency_sec * _rate):
		_playback.clear_buffer()
		resets += 1
	if _playback.can_push_buffer(stereo.size()):
		_playback.push_buffer(stereo)
		pushed += 1
	else:
		refused += 1


func is_playing() -> bool:
	return _playback != null and is_instance_valid(player) and player.playing


func kind_name() -> String:
	return ["global", "direct", "device"][kind]


func update(delta: float, smoothing_sec: float) -> void:
	gain = lerpf(gain, target_gain, 1.0 - exp(-delta / maxf(smoothing_sec, 0.001)))
	if absf(gain - target_gain) < 0.0005:
		gain = target_gain
	var extra := profile.volume_db if profile != null else 0.0
	player.volume_db = linear_to_db(gain) + extra if gain > 0.0005 else -80.0
	if bus != "":
		var k := 1.0 - exp(-delta / maxf(smoothing_sec, 0.001))
		_cutoff = exp(lerpf(log(_cutoff), log(clampf(cutoff_hz, 100.0, 20500.0)), k))
		Audio.set_bus_cutoff(bus, _cutoff)


func set_position(pos: Vector3) -> void:
	if player is AudioStreamPlayer3D and pos.is_finite():
		(player as AudioStreamPlayer3D).global_position = pos


func free_tap() -> void:
	if acoustic_key != "":
		Acoustics.forget(acoustic_key)
	if is_instance_valid(player):
		player.stop()
		player.queue_free()
	if bus != "":
		Audio.release_bus(bus)
		bus = ""
	_playback = null


func _begin(rate: int) -> void:
	_rate = rate
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = rate
	gen.buffer_length = BUFFER_SEC
	player.stream = gen
	player.play()
	_playback = player.get_stream_playback() as AudioStreamGeneratorPlayback
	_capacity = _playback.get_frames_available()
