class_name VoiceSpeaker
extends Node
## Playback state of one remote speaker (stable user_id): its taps (global, direct, device
## routes), local preferences (volume, mute) and recent activity. Receives int16 frames from the
## transport, converts them once and feeds every audible tap. Created and removed by Voice.

var user_id := ""
var taps: Array[VoiceTap] = []
var last_audio_msec := 0
## Mean absolute amplitude of the latest frame (0..1), for speaking indicators.
var level := 0.0
var _stereo := PackedVector2Array()


func push(frames: PackedInt32Array, rate: int, max_latency_sec: float) -> void:
	var n := frames.size()
	if n == 0:
		return
	_stereo.resize(n)
	var k := 1.0 / 32768.0
	var energy := 0.0
	for i in n:
		var s := frames[i] * k
		_stereo[i] = Vector2(s, s)
		if i & 7 == 0:
			energy += absf(s)
	level = energy * 8.0 / n
	if level > 0.004:
		last_audio_msec = Time.get_ticks_msec()
	for tap in taps:
		tap.push(_stereo, rate, max_latency_sec)


func tap(kind: VoiceTap.Kind, key: String = "") -> VoiceTap:
	for t in taps:
		if t.kind == kind and t.key == key:
			return t
	return null


func ensure_tap(kind: VoiceTap.Kind, profile: VoiceProfile, key: String = "") -> VoiceTap:
	var existing := tap(kind, key)
	if existing != null:
		return existing
	var created := VoiceTap.create(self, kind, profile, key)
	taps.append(created)
	return created


func remove_tap(t: VoiceTap) -> void:
	t.free_tap()
	taps.erase(t)


func audio_active(now: int) -> bool:
	return now - last_audio_msec < 250


func _exit_tree() -> void:
	for t in taps:
		t.free_tap()
	taps.clear()
