class_name AnnouncerVoice
extends Node
## PBZ-149 (GAME.md §14, UI-05, UI-09; audio.md "Announcer"): the announcer's voice in a match, one
## line at a time, so overlapping calls never become unintelligible:
##   - a call waits while another line speaks; MAX_QUEUE calls wait at most (beyond that the least
##     important is dropped) and a call that waited MAX_WAIT_MS is stale and dropped (late praise
##     would describe another moment);
##   - a more important call does not cut the line speaking (a cut word is noise): it goes first in
##     the queue; only URGENT calls (the countdown, on the beat) cut and clear the queue;
##   - chatter (calls of CHATTER_PRIORITY and below: double and triple hits, headshots) is said at
##     most once every CHATTER_GAP_MS and only when nothing speaks or waits: automatic fire would
##     otherwise keep the announcer talking;
##   - a call already speaking or waiting is not added again (the banner counts the repeats).
## Ids are library ids (`call_*`, tools/audio/make_announcer.py); `say` takes the caller's
## priority (FeedbackAnnouncer's banner priorities, aura tiers above them). Who hears what is the
## caller's choice: the local player's own calls, aura calls from Super Strong Man up for anyone
## (HitFeedbackView), match phase calls on every peer (MatchHud). Local presentation only: nothing
## is sent or recovered.

## PBZ-150: its own bus, so Settings > Audio > Announcer Volume sets it apart from the effects.
const BUS := "Announcer"
const MAX_QUEUE := 2
const MAX_WAIT_MS := 1600
const CHATTER_PRIORITY := 2
const CHATTER_GAP_MS := 1500
## Silence after a line before the next one starts.
const GAP_MS := 60
const URGENT := 100
const PLAYED_KEEP := 24

## The id speaking (&"" for none) and its priority.
var speaking := &""
var priority := -1
## Waiting calls: {id, priority, at (ms)}.
var queue: Array[Dictionary] = []
## The last PLAYED_KEEP ids started (tests and F3).
var played: Array[StringName] = []
var stats := {said = 0, queued = 0, dropped = 0, stale = 0, cut = 0, chatter = 0, repeats = 0, missing = 0}
var _player: AudioStreamPlayer
var _until := 0
var _last_chatter := -1000000


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.name = "Voice"
	_player.bus = BUS
	add_child(_player)


func _process(_delta: float) -> void:
	update(Time.get_ticks_msec())


## Asks for line `id` at `priority`; `now` in ms (Time.get_ticks_msec by default).
func say(id: StringName, line_priority: int, now: int = -1) -> void:
	if now < 0:
		now = Time.get_ticks_msec()
	if id == &"":
		return
	var talking := speaking != &"" and now < _until
	if (talking and id == speaking) or queue.any(func(q: Dictionary) -> bool: return q.id == id):
		stats.repeats += 1
		return
	if line_priority >= URGENT:
		if talking:
			stats.cut += 1
		stats.dropped += queue.size()
		queue.clear()
		_start(id, line_priority, now)
		return
	if line_priority <= CHATTER_PRIORITY:
		if talking or not queue.is_empty() or now - _last_chatter < CHATTER_GAP_MS:
			stats.chatter += 1
			return
		_last_chatter = now
	if not talking and queue.is_empty():
		_start(id, line_priority, now)
		return
	stats.queued += 1
	queue.append({id = id, priority = line_priority, at = now})
	queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.priority) > int(b.priority) or (int(a.priority) == int(b.priority) and int(a.at) < int(b.at)))
	while queue.size() > MAX_QUEUE:
		queue.pop_back()  # the least important (the latest among equals)
		stats.dropped += 1


## Advances time: ends the line speaking, drops stale calls, starts the next one.
func update(now: int) -> void:
	if speaking != &"" and now >= _until:
		speaking = &""
		priority = -1
	for i in range(queue.size() - 1, -1, -1):
		if now - int(queue[i].at) > MAX_WAIT_MS:
			queue.remove_at(i)
			stats.stale += 1
	if speaking == &"" and not queue.is_empty():
		var next: Dictionary = queue.pop_front()
		_start(next.id, int(next.priority), now)


## Silences the voice and forgets every waiting call (a new arena, a host change, leaving).
func reset() -> void:
	queue.clear()
	speaking = &""
	priority = -1
	_until = 0
	if _player != null:
		_player.stop()


func is_speaking(now: int = -1) -> bool:
	return speaking != &"" and (now if now >= 0 else Time.get_ticks_msec()) < _until


func _start(id: StringName, line_priority: int, now: int) -> void:
	var stream: AudioStream = Audio.library.get_stream(id) if Audio.library != null else null
	if stream == null:
		stats.missing += 1
		return
	speaking = id
	priority = line_priority
	_until = now + int(length_of(stream) * 1000.0) + GAP_MS
	stats.said += 1
	played.append(id)
	if played.size() > PLAYED_KEEP:
		played.pop_front()
	if _player != null:
		_player.stream = stream
		_player.play()


## Seconds a line lasts (the longest take of a randomizer).
static func length_of(stream: AudioStream) -> float:
	var randomizer := stream as AudioStreamRandomizer
	if randomizer == null:
		return stream.get_length()
	var longest := 0.0
	for i in randomizer.streams_count:
		var take := randomizer.get_stream(i)
		if take != null:
			longest = maxf(longest, take.get_length())
	return longest
