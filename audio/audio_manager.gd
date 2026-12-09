class_name AudioManager
extends Node
## Autoload "Audio": central playback, bus volumes and automatic interface sounds.
##
## Buses (default_bus_layout.tres): Master, Music, UI, Effects, Ambience, Voice; every category bus
## sends to Master, so Master scales everything (voices included) exactly once. Volumes are linear
## 0..1, registered settings "audio/<bus>_volume" (VOLUME_SETTINGS; games add buses with
## define_volume(), docs/features/audio.md "Volumes"). Mute When Unfocused mutes Master while the
## window has no focus (playback only; the microphone is untouched).
## Interface sounds are wired automatically for every BaseButton that enters the tree:
##   pressed -> "click" (override per button with meta "ui_sound" = &"confirm"/&"back"/&"none"),
##   hover/keyboard focus -> "select". The same sound never plays twice within MIN_REPEAT_MSEC.
## Music keeps playing across menu screens; play_music() with the current id is a no-op. PBZ-144:
## MusicDirector picks the track (menu, lobby, combat); a change crossfades between two players.

const BUSES: PackedStringArray = ["Master", "Music", "UI", "Effects", "Ambience", "Voice"]
const LIBRARY_PATH := "res://audio/audio_library.tres"
const MIN_REPEAT_MSEC := 60
const OUTPUT_DEFAULT := "Default"
## Source buses at or above this cutoff bypass their acoustic low-pass.
const CUTOFF_BYPASS_HZ := 19000.0
## PBZ-144: the level a fading track starts from and ends at.
const SILENT_DB := -40.0
const DEFAULT_VOLUMES := {Master = 0.8, Music = 0.5, UI = 0.8, Effects = 0.8, Ambience = 0.8, Voice = 0.8}
## Volume sliders in menu order: bus, label, settings category (incoming voice is on the Voice page).
const VOLUME_SETTINGS: Array[Dictionary] = [
	{bus = "Master", label = "Master Volume", category = "audio"},
	{bus = "Music", label = "Music Volume", category = "audio"},
	{bus = "Effects", label = "Sound Effects Volume", category = "audio"},
	{bus = "Ambience", label = "Ambient Volume", category = "audio"},
	{bus = "UI", label = "UI Volume", category = "audio"},
	{bus = "Voice", label = "Incoming Voice Volume", category = "voice"},
]

var library: AudioLibrary
var _music: AudioStreamPlayer
var _music_id := &""
var _music_tween: Tween
## PBZ-144: the player fading out during a crossfade (the two swap roles at each change).
var _music_old: AudioStreamPlayer
var _music_old_tween: Tween
var _players: Dictionary = {}  # sound id -> AudioStreamPlayer
var _last_played: Dictionary = {}  # sound id -> msec
var _pool: Array[AudioStreamPlayer3D] = []  # positional one-shots (play_at)
var _pool_next := 0
var _recent_positional: Dictionary = {}  # "id@cell" -> msec (duplicate guard)
var _free_buses: Array[String] = []
var _bus_serial := 0
var _output_preference := OUTPUT_DEFAULT
var _window_focused := true
var _stopped := false  # stop_all() ran (exit): nothing new starts
const POOL_SIZE := 24
const POSITIONAL_REPEAT_MSEC := 40
const RELEASE_WAIT_MSEC := 150  # shutdown(): audio-thread release time
## Spatial profiles for positional sounds (docs/features/audio.md "Positional audio"): bus,
## attenuation (inverse distance: unit_size = distance of full volume, silent beyond
## max_distance) and the distance low-pass cutoff.
const SPATIAL_PROFILES := {
	effect = {bus = "Effects", unit_size = 4.0, max_distance = 40.0, cutoff = 6000.0},
	footstep = {bus = "Effects", unit_size = 2.5, max_distance = 28.0, cutoff = 5000.0},
	quiet = {bus = "Effects", unit_size = 1.5, max_distance = 14.0, cutoff = 6000.0},
	ambience = {bus = "Ambience", unit_size = 3.0, max_distance = 30.0, cutoff = 4000.0},
}


func _ready() -> void:
	library = load(LIBRARY_PATH) as AudioLibrary
	if library == null:
		AppLog.error("audio", "Audio library missing at %s; sounds disabled." % LIBRARY_PATH)
		library = AudioLibrary.new()
	for bus in BUSES:
		if AudioServer.get_bus_index(bus) == -1:
			AppLog.warn("audio", "Bus %s missing from the bus layout; adding it." % bus)
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
		_apply_volume(bus, get_volume(bus))
	var device := str(Settings.get_setting("audio/output_device"))
	if device != OUTPUT_DEFAULT:
		apply_output_device(device)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	_music.finished.connect(_on_music_finished)
	add_child(_music)
	_music_old = AudioStreamPlayer.new()
	_music_old.bus = "Music"
	add_child(_music_old)
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	stop_all()


## Stops every stream, then waits briefly in real time so the audio thread releases them (frames
## alone can pass in microseconds under --fixed-fps). Exit paths await this right before quit()
## (Batch 06 Task 24: streams still playing at shutdown are reported as leaked resources).
func shutdown() -> void:
	stop_all()
	var until := Time.get_ticks_msec() + RELEASE_WAIT_MSEC
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


## Stops and releases every stream and starts none afterwards. Called before quitting (a stream
## still playing during engine shutdown is reported as a leaked resource; Batch 06 Task 24: a
## focus sound fired while leaving could start after the stop).
func stop_all() -> void:
	_stopped = true
	_music_id = &""
	if _music_tween:
		_music_tween.kill()
	if _music_old_tween:
		_music_old_tween.kill()
	for music: AudioStreamPlayer in [_music, _music_old]:
		music.stop()
		music.stream = null
	for player: AudioStreamPlayer in _players.values():
		player.stop()
		player.stream = null
	for player in _pool:
		player.stop()
		player.stream = null


func get_volume(bus: String) -> float:
	var id := "audio/%s_volume" % bus.to_lower()
	if Settings.has_setting(id):
		return float(Settings.get_setting(id))
	return clampf(float(DEFAULT_VOLUMES.get(bus, 0.8)), 0.0, 1.0)


func set_volume(bus: String, linear: float) -> void:
	Settings.set_setting("audio/%s_volume" % bus.to_lower(), linear)


## Registers the volume setting of a bus (creating the bus, sending to Master, when the layout has
## none). Games add audio categories with one call, e.g. in an autoload's _ready():
##   AudioManager.define_volume(Settings, "Dialogue", "Dialogue Volume")
static func define_volume(settings: Node, bus: String, label: String, category: String = "audio", default: float = -1.0) -> void:
	if AudioServer.get_bus_index(bus) == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	settings.define({id = "audio/%s_volume" % bus.to_lower(), category = category, label = label,
		default = default if default >= 0.0 else float(DEFAULT_VOLUMES.get(bus, 0.8)),
		min = 0.0, max = 1.0, step = 0.01, display_scale = 100.0, format = "%d%%",
		apply = func(v: float) -> void: Audio._apply_volume(bus, v)})


## Plays an interface sound: &"click", &"select", &"confirm", &"back", &"notify", &"error".
func play_ui(id: StringName) -> void:
	_play("ui_" + id, "UI")


## Plays any library sound by id on the given bus (for future systems).
func play(id: StringName, bus: String = "Effects") -> void:
	_play(id, bus)


func has_sound(id: StringName) -> bool:
	return library.get_stream(id) != null


## Positional one-shot in the 3D world (players, objects, environment). volume_db and pitch
## scale the sound (e.g. by impact strength); profile selects bus and attenuation
## (SPATIAL_PROFILES). The same id at the same spot within 40 ms plays once. Missing sounds are
## silently skipped. Callers follow the one-trigger rule (architecture.md decision 5).
func play_at(id: StringName, position: Vector3, volume_db: float = 0.0, pitch: float = 1.0,
		profile: StringName = &"effect") -> void:
	if _stopped:
		return
	var stream := library.get_stream(id)
	if stream == null or not position.is_finite():
		return
	var now := Time.get_ticks_msec()
	var key := "%s@%d,%d,%d" % [id, roundi(position.x * 4.0), roundi(position.y * 4.0), roundi(position.z * 4.0)]
	if now - int(_recent_positional.get(key, -100000)) < POSITIONAL_REPEAT_MSEC:
		return
	if _recent_positional.size() > 256:
		_recent_positional.clear()
	_recent_positional[key] = now
	var spatial: Dictionary = SPATIAL_PROFILES.get(profile, SPATIAL_PROFILES.effect)
	# Distance culling (Task 38): beyond the profile's max_distance Godot plays it silently anyway;
	# skip it before the acoustic ray and without taking a pooled voice.
	var listener: Variant = Acoustics.listener_position()
	if listener is Vector3 and float(spatial.max_distance) > 0.0 and position.distance_to(listener) > float(spatial.max_distance):
		return
	# Acoustics (Batch 03): walls, doors and openings shape the sound once at its start; a
	# fully blocked sound is not played at all (no duplicate, no leak through walls).
	var bus: String = spatial.bus
	var shaped := Acoustics.shape_one_shot(position)
	if not shaped.is_empty():
		if float(shaped.gain) < 0.003:
			return
		position = shaped.position
		volume_db += linear_to_db(float(shaped.gain))
		bus = muffle_bus(bus, float(shaped.cutoff_hz))
	if _pool.is_empty():
		for i in POOL_SIZE:
			var p := AudioStreamPlayer3D.new()
			p.name = "Positional%d" % i
			p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			add_child(p)
			_pool.append(p)
	# Reuse a free voice, else the oldest one (round robin).
	var player: AudioStreamPlayer3D = null
	for i in POOL_SIZE:
		var candidate := _pool[(_pool_next + i) % POOL_SIZE]
		if not candidate.playing:
			player = candidate
			break
	if player == null:
		player = _pool[_pool_next]
	_pool_next = (_pool.find(player) + 1) % POOL_SIZE
	player.stop()
	player.stream = stream
	player.bus = bus
	player.global_position = position
	player.volume_db = volume_db
	player.pitch_scale = clampf(pitch, 0.25, 4.0)
	player.unit_size = spatial.unit_size
	player.max_distance = spatial.max_distance
	player.attenuation_filter_cutoff_hz = spatial.cutoff
	player.play()


## Applies a spatial profile to any AudioStreamPlayer3D (emitters).
static func apply_profile(player: AudioStreamPlayer3D, profile: StringName) -> void:
	var spatial: Dictionary = SPATIAL_PROFILES.get(profile, SPATIAL_PROFILES.effect)
	player.bus = spatial.bus
	player.unit_size = spatial.unit_size
	player.max_distance = spatial.max_distance
	player.attenuation_filter_cutoff_hz = spatial.cutoff
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE


## Plays music `id` from the library, looping, at `volume_db`. PBZ-144: with `fade_sec` > 0 and a
## track already playing, the new one fades in while the old one fades out (crossfade); the same id
## again is a no-op. Under --headless only the choice is recorded (the dummy audio driver never
## releases a playing stream: leak warning at exit).
func play_music(id: StringName = &"menu_music", fade_sec: float = 0.0, volume_db: float = 0.0) -> void:
	if _stopped:
		return
	if _music_id == id and (_music.playing or DisplayServer.get_name() == "headless"):
		return
	var stream := library.get_stream(id)
	if stream == null:
		return
	_music_id = id
	if DisplayServer.get_name() == "headless":
		return
	_set_looping(stream)
	if _music_tween:
		_music_tween.kill()
	if fade_sec > 0.0 and _music.playing:
		# The current player becomes the outgoing one; the other starts the new track.
		var outgoing := _music
		_music.finished.disconnect(_on_music_finished)
		_music = _music_old
		_music_old = outgoing
		_music.finished.connect(_on_music_finished)
		if _music_old_tween:
			_music_old_tween.kill()
		_music_old_tween = create_tween()
		_music_old_tween.tween_property(_music_old, "volume_db", SILENT_DB, fade_sec)
		_music_old_tween.tween_callback(_music_old.stop)
	_music.stream = stream
	_music.volume_db = SILENT_DB if fade_sec > 0.0 else volume_db
	_music.play()
	if fade_sec > 0.0:
		_music_tween = create_tween()
		_music_tween.tween_property(_music, "volume_db", volume_db, fade_sec)


func stop_music(fade_sec: float = 0.6) -> void:
	if _music_id == &"":
		return
	_music_id = &""
	if _music_tween:
		_music_tween.kill()
	if not _music.playing:
		return
	_music_tween = create_tween()
	_music_tween.tween_property(_music, "volume_db", SILENT_DB, fade_sec)
	_music_tween.tween_callback(_music.stop)


func current_music() -> StringName:
	return _music_id


## PBZ-144: music loops in the stream itself (no gap); the replay on `finished` stays as a fallback.
static func _set_looping(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV and (stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_DISABLED:
		pass  # WAV loops come from their import settings; replayed on `finished` otherwise


## Output device for all game audio, voices included ("Default" follows the system default).
## Registered setting "audio/output_device". A saved device that is not connected now is kept in the
## settings (it is used again when it comes back) and the system default plays meanwhile.
## Logged without the device name (names can contain a person's name); F3 shows the names.
func set_output_device(device: String) -> void:
	Settings.set_setting("audio/output_device", device)


func apply_output_device(device: String) -> void:
	var devices := AudioServer.get_output_device_list()
	if not (device in devices):
		if device != OUTPUT_DEFAULT:
			AppLog.info("audio", "Saved output device not available; using the system default.")
		device = OUTPUT_DEFAULT
	var changed := device != _output_preference
	_output_preference = device
	AudioServer.output_device = device
	if changed:
		AppLog.info("audio", "Output device: %s." % ("system default" if device == OUTPUT_DEFAULT
				else "selected device (%d of %d)" % [Array(devices).find(device) + 1, devices.size()]))


## The selected (saved) output device. Godot's AudioServer.output_device reports the device the
## audio thread has opened, which changes a moment after a selection (round 4).
func output_device() -> String:
	return _output_preference


## The output device the audio driver reports as open (diagnostics).
func active_output_device() -> String:
	return AudioServer.output_device


# --- Source buses (Batch 03) -----------------------------------------------------------------
# Long-lived positional sources (voice routes, emitters, recorder playback) get a dedicated bus:
# effect 0 is the acoustic low-pass (Acoustics sets its cutoff smoothly), then optional extra
# effects (communication profiles). Buses are reused and never removed, so indices stay stable.

func acquire_bus(send: String, extra_effects: Array[AudioEffect] = []) -> String:
	var bus_name: String
	if _free_buses.is_empty():
		_bus_serial += 1
		bus_name = "Source%d" % _bus_serial
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)
	else:
		bus_name = _free_buses.pop_back()
	var index := AudioServer.get_bus_index(bus_name)
	while AudioServer.get_bus_effect_count(index) > 0:
		AudioServer.remove_bus_effect(index, 0)
	var low_pass := AudioEffectLowPassFilter.new()
	low_pass.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(index, low_pass)
	AudioServer.set_bus_effect_enabled(index, 0, false)
	for effect in extra_effects:
		AudioServer.add_bus_effect(index, effect)
	AudioServer.set_bus_send(index, send)
	AudioServer.set_bus_volume_db(index, 0.0)
	AudioServer.set_bus_mute(index, false)
	return bus_name


## Shared low-pass bus for muffled one-shots: the nearest AcousticConfig.one_shot_cutoffs bucket
## ("<send>_LP<hz>", created on first use, sends to `send`); `send` itself when barely muffled.
func muffle_bus(send: String, cutoff_hz: float) -> String:
	var buckets := Acoustics.config.one_shot_cutoffs
	if cutoff_hz >= 12000.0 or buckets.is_empty():
		return send
	var best := buckets[0]
	for b in buckets:
		if absf(log(b) - log(cutoff_hz)) < absf(log(best) - log(cutoff_hz)):
			best = b
	var bus_name := "%s_LP%d" % [send, roundi(best)]
	if AudioServer.get_bus_index(bus_name) == -1:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
		var low_pass := AudioEffectLowPassFilter.new()
		low_pass.cutoff_hz = best
		AudioServer.add_bus_effect(index, low_pass)
		AudioServer.set_bus_send(index, send)
	return bus_name


func release_bus(bus_name: String) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1 or bus_name in _free_buses:
		return
	AudioServer.set_bus_mute(index, true)
	_free_buses.append(bus_name)


## Acoustic muffling of a source bus (Hz; >= CUTOFF_BYPASS_HZ disables the filter).
func set_bus_cutoff(bus_name: String, cutoff_hz: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1 or AudioServer.get_bus_effect_count(index) == 0:
		return
	var bypass := cutoff_hz >= CUTOFF_BYPASS_HZ
	if AudioServer.is_bus_effect_enabled(index, 0) == bypass:
		AudioServer.set_bus_effect_enabled(index, 0, not bypass)
	if not bypass:
		var low_pass := AudioServer.get_bus_effect(index, 0) as AudioEffectLowPassFilter
		if low_pass and absf(low_pass.cutoff_hz - cutoff_hz) > 1.0:
			low_pass.cutoff_hz = cutoff_hz


func _play(id: StringName, bus: String) -> void:
	if _stopped:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_played.get(id, -100000)) < MIN_REPEAT_MSEC:
		return
	var stream := library.get_stream(id)
	if stream == null:
		return
	_last_played[id] = now
	var player: AudioStreamPlayer = _players.get(id)
	if player == null:
		player = AudioStreamPlayer.new()
		player.bus = bus
		player.max_polyphony = 2
		add_child(player)
		_players[id] = player
	player.stream = stream
	player.play()


func _apply_volume(bus: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index == -1:
		return
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(index, linear <= 0.001 or (bus == "Master" and focus_muted()))


## True while Mute When Unfocused silences the game (window without focus).
func focus_muted() -> bool:
	return not _window_focused and Settings.has_setting("audio/mute_unfocused") and bool(Settings.get_setting("audio/mute_unfocused"))


func refresh_focus_mute() -> void:
	_apply_volume("Master", get_volume("Master"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = what == NOTIFICATION_APPLICATION_FOCUS_IN
		refresh_focus_mute()


func _on_music_finished() -> void:
	if _music_id != &"":
		_music.play()  # loops any stream format


func _on_node_added(node: Node) -> void:
	var button := node as BaseButton
	if button == null or button.has_meta("_ui_sounds_wired"):
		return
	button.set_meta("_ui_sounds_wired", true)
	button.pressed.connect(func() -> void:
		var sound: StringName = button.get_meta("ui_sound", &"click")
		if sound != &"none":
			play_ui(sound))
	var hover := func() -> void:
		if not button.disabled and button.get_meta("ui_sound", &"click") != &"none":
			play_ui(&"select")
	button.mouse_entered.connect(hover)
	button.focus_entered.connect(func() -> void:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			hover.call())  # keyboard/controller focus only; mouse already got its hover sound
