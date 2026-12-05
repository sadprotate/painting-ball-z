class_name VoiceRecorder
extends RefCounted
## Local, temporary microphone recording (communication.md "Recording station"). Records only the
## local player's microphone (post-gain, as others would hear it), only after an explicit start,
## up to VoiceConfig.recorder_max_seconds, in memory only: never sent, saved or logged. While it
## records, every voice transmission is blocked (Voice "recording" suppression). Requires the
## microphone notice, a mode other than "Microphone off" and no host global mute (which also stops a
## running recording). clear() frees the audio.

signal changed

var recording := false
var level_db := -96.0
var _data := PackedByteArray()
var _rate := 48000


func start() -> String:
	if Voice.consent() != "granted" or Voice.mode() == Voice.Mode.OFF:
		return "The microphone is off. Enable it in Settings > Voice."
	if Voice.is_admin_muted(Session.local_user_id()):
		return "The host muted your voice."  # B06-V01: global mute covers the station too
	if recording:
		return ""
	clear()
	_rate = Voice.mic.sample_rate
	Voice.mic.chunk_captured.connect(_on_chunk)
	Voice.set_suppressed(&"recording", true)
	Voice.mic.request(&"recorder", true)
	_rate = Voice.mic.sample_rate  # set by the capture start
	recording = true
	changed.emit()
	return ""


func stop() -> void:
	if not recording:
		return
	recording = false
	if Voice.mic.chunk_captured.is_connected(_on_chunk):
		Voice.mic.chunk_captured.disconnect(_on_chunk)
	Voice.mic.request(&"recorder", false)
	Voice.set_suppressed(&"recording", false)
	level_db = -96.0
	changed.emit()


func clear() -> void:
	stop()
	_data = PackedByteArray()
	changed.emit()


func seconds() -> float:
	return float(_data.size() / 2) / float(maxi(_rate, 1))


func max_seconds() -> float:
	return Voice.config.recorder_max_seconds


func has_recording() -> bool:
	return not recording and _data.size() > 0


## Playable copy of the recording (16-bit mono PCM).
func make_stream(loop: bool) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = _rate
	wav.stereo = false
	wav.data = _data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = _data.size() / 2
	return wav


func _on_chunk(frames: PackedInt32Array, _raw: PackedVector2Array, level: float) -> void:
	if Voice.is_admin_muted(Session.local_user_id()):
		stop()
		return
	level_db = level
	var at := _data.size()
	_data.resize(at + frames.size() * 2)
	for i in frames.size():
		_data.encode_s16(at + i * 2, frames[i])
	if seconds() >= max_seconds():
		stop()
