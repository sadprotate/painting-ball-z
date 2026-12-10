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
## PBZ-150: an Announcer bus with its own volume (AnnouncerVoice), and positional voices limited
## per category (VOICE_CATEGORIES, play_at) so sustained fire never silences rarer sounds.

const BUSES: PackedStringArray = ["Master", "Music", "UI", "Effects", "Ambience", "Voice", "Announcer"]
const LIBRARY_PATH := "res://audio/audio_library.tres"
const MIN_REPEAT_MSEC := 60
const OUTPUT_DEFAULT := "Default"
## Source buses at or above this cutoff bypass their acoustic low-pass.
const CUTOFF_BYPASS_HZ := 19000.0
## PBZ-144: the level a fading track starts from and ends at.
const SILENT_DB := -40.0
const DEFAULT_VOLUMES := {Master = 0.8, Music = 0.5, UI = 0.8, Effects = 0.8, Ambience = 0.8, Voice = 0.8, Announcer = 0.8}
## Volume sliders in menu order: bus, label, settings category (incoming voice is on the Voice page).
const VOLUME_SETTINGS: Array[Dictionary] = [
	{bus = "Master", label = "Master Volume", category = "audio"},
	{bus = "Music", label = "Music Volume", category = "audio"},
	{bus = "Effects", label = "Sound Effects Volume", category = "audio"},
	{bus = "Announcer", label = "Announcer Volume", category = "audio"},  # PBZ-150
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
## PBZ-150: per pooled voice: busy until (ms), category, start (ms) and source position.
var _voice_until := PackedInt64Array()
var _voice_category: Array[StringName] = []
var _voice_started := PackedInt64Array()
var _voice_position := PackedVector3Array()
## PBZ-150: per category {played, replaced, stolen, dropped} (F3, tests).
var voice_stats: Dictionary = {}
var _recent_positional: Dictionary = {}  # "id@cell" -> msec (duplicate guard)
var _free_buses: Array[String] = []
var _bus_serial := 0
var _output_preference := OUTPUT_DEFAULT
var _window_focused := true
var _stopped := false  # stop_all() ran (exit): nothing new starts
const POOL_SIZE := 32
const POSITIONAL_REPEAT_MSEC := 40
## PBZ-150 (UI-09): positional voices by category, so sustained fire from eight markers never takes
## the voices of rarer, more important sounds:
##   - each category has a voice limit (VOICE_LIMITS); at its limit a new sound replaces the
##     category's farthest voice unless it is farther still, then it is dropped (equally far: the
##     oldest, so one's own rapid fire keeps sounding; without a listener: the oldest);
##   - when every pooled voice is busy, a sound takes the farthest voice of the least important
##     category below its own (VOICE_RANK), never one of an equal or more important category; with
##     none it is dropped;
##   - a voice is busy until its stream's length (over the pitch) has passed, so the limits hold the
##     same way under the dummy audio driver as on a sound card.
## The category is the first VOICE_CATEGORIES prefix the id starts with; everything else is an
## "event" (eliminations, loot, removals, aura and shield sounds, reloads, doors, tiles...).
## Splats are "impact", paint hits on players "hit".
const VOICE_CATEGORIES: Array[Array] = [
	["marker_fire", &"shot"],
	["paint_splat", &"impact"], ["ball_impact", &"impact"], ["impact_", &"impact"],
	["paint_hit", &"hit"], ["paint_headshot", &"hit"],
	["step_", &"step"], ["move_step", &"step"], ["land_", &"step"], ["move_land", &"step"],
	["env_tile", &"event"],
	["move_", &"movement"], ["env_", &"movement"], ["jump", &"movement"],
]
const VOICE_LIMITS: Dictionary[StringName, int] = {&"shot": 10, &"impact": 8, &"hit": 6, &"step": 6, &"movement": 6, &"event": 10}
## Higher outranks lower when the pool is full: splats are the most numerous and least telling;
## a hit on a player says more than a shot, an elimination or a pickup most.
const VOICE_RANK: Dictionary[StringName, int] = {&"impact": 0, &"step": 1, &"movement": 2, &"shot": 3, &"hit": 4, &"event": 5}
## Squared distances closer than this count as equally far (m²).
const SAME_DISTANCE := 0.0001
## Busy time of a voice whose stream reports no length.
const UNKNOWN_LENGTH_MS := 1000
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
	_voice_until.fill(0)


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
	# PBZ-150: the voice first (a dropped sound costs no acoustic ray).
	_ensure_pool()
	var category := voice_category(id)
	var index := pick_voice(category, position, listener, now)
	if index < 0:
		return
	# Acoustics (Batch 03): walls, doors and openings shape the sound once at its start; a
	# fully blocked sound is not played at all (no duplicate, no leak through walls).
	var source := position
	var bus: String = spatial.bus
	var shaped := Acoustics.shape_one_shot(position)
	if not shaped.is_empty():
		if float(shaped.gain) < 0.003:
			return
		position = shaped.position
		volume_db += linear_to_db(float(shaped.gain))
		bus = muffle_bus(bus, float(shaped.cutoff_hz))
	var pitch_scale := clampf(pitch, 0.25, 4.0)
	_claim_voice(index, category, source, now, stream, pitch_scale)
	var player := _pool[index]
	player.stop()
	player.stream = stream
	player.bus = bus
	player.global_position = position
	player.volume_db = volume_db
	player.pitch_scale = pitch_scale
	player.unit_size = spatial.unit_size
	player.max_distance = spatial.max_distance
	player.attenuation_filter_cutoff_hz = spatial.cutoff
	player.play()


## PBZ-150: the voice category of a positional sound id (VOICE_CATEGORIES; "event" otherwise).
static func voice_category(id: StringName) -> StringName:
	var text := String(id)
	for entry: Array in VOICE_CATEGORIES:
		if text.begins_with(entry[0]):
			return entry[1]
	return &"event"


## PBZ-150: the pooled voice a new `category` sound at `position` takes at `now` (ms), -1 to drop
## it (the rules at VOICE_CATEGORIES). `listener` is the listener's position or null. No side
## effects besides the counters.
func pick_voice(category: StringName, position: Vector3, listener: Variant, now: int) -> int:
	_ensure_pool()
	var stats: Dictionary = voice_stats.get(category, {})
	if stats.is_empty():
		stats = {played = 0, replaced = 0, stolen = 0, dropped = 0}
		voice_stats[category] = stats
	var same: Array[int] = []
	var free := -1
	for i in POOL_SIZE:
		if _voice_until[i] <= now:
			if free < 0:
				free = i
		elif _voice_category[i] == category:
			same.append(i)
	if same.size() >= VOICE_LIMITS.get(category, VOICE_LIMITS[&"event"]):
		var victim := _least_needed(same, listener)
		if listener is Vector3 and position.distance_squared_to(listener) > _voice_position[victim].distance_squared_to(listener) + SAME_DISTANCE:
			stats.dropped += 1
			return -1
		stats.replaced += 1
		return victim
	if free >= 0:
		return free
	var rank: int = VOICE_RANK.get(category, VOICE_RANK[&"event"])
	var lowest := rank
	var candidates: Array[int] = []
	for i in POOL_SIZE:
		var r: int = VOICE_RANK.get(_voice_category[i], VOICE_RANK[&"event"])
		if r < lowest:
			lowest = r
			candidates.clear()
		if r == lowest and r < rank:
			candidates.append(i)
	if candidates.is_empty():
		stats.dropped += 1
		return -1
	stats.stolen += 1
	return _least_needed(candidates, listener)


## PBZ-150: voices busy at `now` (ms), of `category` or all.
func voices_busy(category: StringName = &"", now: int = -1) -> int:
	if now < 0:
		now = Time.get_ticks_msec()
	var count := 0
	for i in _voice_until.size():
		if _voice_until[i] > now and (category == &"" or _voice_category[i] == category):
			count += 1
	return count


## PBZ-150: seconds a stream lasts (the longest take of a randomizer; 0 when unknown).
static func stream_length(stream: AudioStream) -> float:
	var randomizer := stream as AudioStreamRandomizer
	if randomizer == null:
		return stream.get_length() if stream != null else 0.0
	var longest := 0.0
	for i in randomizer.streams_count:
		var take := randomizer.get_stream(i)
		if take != null:
			longest = maxf(longest, take.get_length())
	return longest


func _ensure_pool() -> void:
	if not _pool.is_empty():
		return
	for i in POOL_SIZE:
		var p := AudioStreamPlayer3D.new()
		p.name = "Positional%d" % i
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_pool.append(p)
	_voice_until.resize(POOL_SIZE)
	_voice_until.fill(0)
	_voice_started.resize(POOL_SIZE)
	_voice_started.fill(0)
	_voice_position.resize(POOL_SIZE)
	_voice_category.resize(POOL_SIZE)
	_voice_category.fill(&"")


## The voice among `indices` least worth keeping: the farthest from the listener (the oldest of
## equally far ones), the oldest without a listener.
func _least_needed(indices: Array[int], listener: Variant) -> int:
	var best := indices[0]
	for i in indices:
		var older := _voice_started[i] < _voice_started[best]
		if listener is Vector3:
			var far := _voice_position[i].distance_squared_to(listener)
			var best_far := _voice_position[best].distance_squared_to(listener)
			if far > best_far + SAME_DISTANCE or (absf(far - best_far) <= SAME_DISTANCE and older):
				best = i
		elif older:
			best = i
	return best


func _claim_voice(index: int, category: StringName, source: Vector3, now: int, stream: AudioStream, pitch_scale: float) -> void:
	var length := stream_length(stream)
	_voice_until[index] = now + (int(length / pitch_scale * 1000.0) + 20 if length > 0.0 else UNKNOWN_LENGTH_MS)
	_voice_category[index] = category
	_voice_started[index] = now
	_voice_position[index] = source
	voice_stats[category].played += 1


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
