class_name FeedbackAnnouncer
extends RefCounted
## PBZ-057 (UI-05; combat.md "Feedback stream"): turns the local player's feedback entries
## (CombatFeedback.feedback) into bounded presentation state for HitFeedbackView, without scene
## access, so a burst of automatic fire stays readable:
##   - one hitmarker at a time: a stronger marker (body < headshot < removal < kill/ring-out) replaces
##     a weaker one, a weaker one never cuts a stronger one short;
##   - one announcement at a time: the same text again counts up ("HEADSHOT x3") instead of
##     repeating; a more important one replaces a lesser one at once; others wait in a queue of
##     MAX_QUEUE (the least important is dropped beyond it) and shorten the current one;
##   - points of close events add up in one pop-up ("+7");
##   - the consecutive-hit counter follows the host's chain (CHAIN_END clears it);
##   - at most one sound per frame: the strongest event's (sound_of).
## PBZ-131: every line has a kind (hit, head, kill, ring_out, removal, aura) for its colour on the
## banner (HitFeedbackView.KINDS).

enum Marker { NONE, BODY, HEAD, REMOVAL, KILL, RING_OUT }
const MARKER_MS: Array[int] = [0, 180, 260, 320, 480, 480]
const SHOW_MS := 900
const SHORT_MS := 420
const MAX_QUEUE := 2
const POINTS_WINDOW_MS := 700
## PBZ-149: the announcer's call per BalanceIds.AuraTier.
const TIER_CALLS: Array[StringName] = [&"", &"call_impressive", &"call_fantastic", &"call_majestic", &"call_unstoppable",
	&"call_super_strong_man", &"call_super_strong_man_3", &"call_super_god_man"]

var marker := Marker.NONE
var marker_since := 0
var marker_until := 0
## The announcement showing ("" for none), its second line (the other player's name) and repeats.
var announcement := ""
var subtitle := ""
## PBZ-131: the showing line's kind (&"" for none).
var kind := &""
var repeats := 1
var queue: Array[Dictionary] = []
var points := 0
var points_until := 0
var chain_hits := 0
var chain_heads := 0
var chain_target := ""
var stats := {entries = 0, shown = 0, merged = 0, replaced = 0, dropped = 0}
var _priority := -1
var _since := 0
var _until := 0


## Applies one entry at time `now` (ms) and returns the sound to play for it (&"" for none).
func push(entry: Dictionary, now: int) -> StringName:
	stats.entries += 1
	var type := int(entry.get("type", 0))
	var flags := int(entry.get("flags", 0))
	var tier := marker_of(type, flags)
	if tier != Marker.NONE and (marker == Marker.NONE or now >= marker_until or tier >= marker):
		marker = tier
		marker_since = now
		marker_until = now + MARKER_MS[tier]
	var gained := int(entry.get("points", 0))
	if gained > 0:
		points = (points if now < points_until else 0) + gained
		points_until = now + POINTS_WINDOW_MS
	if type == FeedbackCodec.Type.HIT:
		chain_hits = int(entry.get("hits", 0))
		chain_heads = int(entry.get("heads", 0))
		chain_target = str(entry.get("other", ""))
	elif type == FeedbackCodec.Type.CHAIN_END:
		chain_hits = 0
		chain_heads = 0
		chain_target = ""
	var said := announcement_of(entry)
	if not said.is_empty():
		_announce(said, now)
	return sound_of(type, flags)


## Advances time: ends expired markers, pop-ups and announcements, shows the next queued one.
func update(now: int) -> void:
	if marker != Marker.NONE and now >= marker_until:
		marker = Marker.NONE
	if points > 0 and now >= points_until:
		points = 0
	if announcement != "" and now >= _until:
		announcement = ""
		subtitle = ""
		kind = &""
		_priority = -1
		if not queue.is_empty():
			var best := 0
			for i in queue.size():
				if int(queue[i].priority) > int(queue[best].priority):
					best = i
			var next: Dictionary = queue.pop_at(best)
			_show(next, now)


## The announcement line with its repeat count ("HEADSHOT x3").
func text() -> String:
	return announcement + (" x%d" % repeats if repeats > 1 and announcement != "" else "")


## Marker strength 0..1 left (1 at the event, 0 at its end).
func marker_left(now: int) -> float:
	if marker == Marker.NONE or marker_until <= marker_since:
		return 0.0
	return clampf(float(marker_until - now) / float(marker_until - marker_since), 0.0, 1.0)


## PBZ-058: a line from outside the feedback stream (aura tiers), with its priority.
func push_line(line: String, sub: String, priority: int, now: int, line_kind: StringName = &"aura") -> void:
	_announce({text = line, sub = sub, priority = priority, kind = line_kind}, now)


func reset() -> void:
	marker = Marker.NONE
	announcement = ""
	subtitle = ""
	kind = &""
	repeats = 1
	queue.clear()
	points = 0
	chain_hits = 0
	chain_heads = 0
	chain_target = ""
	_priority = -1


static func marker_of(type: int, flags: int) -> Marker:
	match type:
		FeedbackCodec.Type.HIT:
			return Marker.HEAD if flags & FeedbackCodec.FLAG_HEAD else Marker.BODY
		FeedbackCodec.Type.KILL:
			return Marker.KILL
		FeedbackCodec.Type.RING_OUT:
			return Marker.RING_OUT
		FeedbackCodec.Type.REMOVAL:
			return Marker.REMOVAL
	return Marker.NONE


static func sound_of(type: int, flags: int) -> StringName:
	match type:
		FeedbackCodec.Type.HIT:
			return &"hit_head" if flags & FeedbackCodec.FLAG_HEAD else &"hit_body"
		FeedbackCodec.Type.KILL:
			return &"hit_kill"
		FeedbackCodec.Type.RING_OUT:
			return &"hit_ringout"
		FeedbackCodec.Type.REMOVAL:
			return &"hit_removal"
	return &""


## {text, sub, priority, kind} for an entry worth announcing, {} otherwise (plain body hits, chain ends).
static func announcement_of(entry: Dictionary) -> Dictionary:
	var type := int(entry.get("type", 0))
	var flags := int(entry.get("flags", 0))
	var other := str(entry.get("other", ""))
	match type:
		FeedbackCodec.Type.HIT:
			var head := " + HEADSHOT" if flags & FeedbackCodec.FLAG_HEAD else ""
			var hit_kind := &"head" if flags & FeedbackCodec.FLAG_HEAD else &"hit"
			if flags & FeedbackCodec.FLAG_DOUBLE_HEADSHOT:
				return {text = "DOUBLE HEADSHOT", sub = "", priority = 3, kind = &"head"}
			if flags & FeedbackCodec.FLAG_TRIPLE_HIT:
				return {text = "TRIPLE HIT" + head, sub = "", priority = 2, kind = hit_kind}
			if flags & FeedbackCodec.FLAG_DOUBLE_HIT:
				return {text = "DOUBLE HIT" + head, sub = "", priority = 1, kind = hit_kind}
			if flags & FeedbackCodec.FLAG_HEAD:
				return {text = "HEADSHOT", sub = "", priority = 1, kind = &"head"}
		FeedbackCodec.Type.KILL, FeedbackCodec.Type.RING_OUT:
			var words := PackedStringArray()
			var priority := 6
			if flags & FeedbackCodec.FLAG_TRIPLE_KILL:
				words.append("TRIPLE KILL")
				priority = 9
			elif flags & FeedbackCodec.FLAG_DOUBLE_KILL:
				words.append("DOUBLE KILL")
				priority = 8
			if type == FeedbackCodec.Type.RING_OUT:
				words.append("RING OUT")
			elif words.is_empty():
				words.append("HEADSHOT KILL" if flags & FeedbackCodec.FLAG_HEAD else "KILL")
			if flags & FeedbackCodec.FLAG_SHUTDOWN:
				words.append("SHUTDOWN")
				priority = maxi(priority, 7)
			if flags & FeedbackCodec.FLAG_REVENGE:
				words.append("REVENGE")
			return {text = " + ".join(words), sub = name_of(other), priority = priority, kind = &"ring_out" if type == FeedbackCodec.Type.RING_OUT else &"kill"}
		FeedbackCodec.Type.REMOVAL:
			var count := int(entry.get("count", 1))
			if count >= 3:
				return {text = "TRIPLE REMOVAL", sub = name_of(other), priority = 5, kind = &"removal"}
			if count == 2:
				return {text = "DOUBLE REMOVAL", sub = name_of(other), priority = 5, kind = &"removal"}
			return {text = "REMOVAL", sub = name_of(other), priority = 4, kind = &"removal"}
	return {}


## PBZ-149: the announcer's calls for an entry, [{id, priority}] in speaking order (AnnouncerVoice):
## the banner's main word and, when the kill also ended a streak or avenged, that word after it (a
## plain kill that did gives only that word: the kill confirmation already says "kill"). At most two.
static func calls_of(entry: Dictionary) -> Array[Dictionary]:
	var type := int(entry.get("type", 0))
	var flags := int(entry.get("flags", 0))
	var said := announcement_of(entry)
	var calls: Array[Dictionary] = []
	if said.is_empty():
		return calls
	var priority := int(said.priority)
	match type:
		FeedbackCodec.Type.HIT:
			if flags & FeedbackCodec.FLAG_DOUBLE_HEADSHOT:
				calls.append({id = &"call_double_headshot", priority = priority})
			elif flags & FeedbackCodec.FLAG_TRIPLE_HIT:
				calls.append({id = &"call_triple_hit", priority = priority})
			elif flags & FeedbackCodec.FLAG_DOUBLE_HIT:
				calls.append({id = &"call_double_hit", priority = priority})
			elif flags & FeedbackCodec.FLAG_HEAD:
				calls.append({id = &"call_headshot", priority = priority})
		FeedbackCodec.Type.KILL, FeedbackCodec.Type.RING_OUT:
			var main := &"call_kill"
			if flags & FeedbackCodec.FLAG_TRIPLE_KILL:
				main = &"call_triple_kill"
			elif flags & FeedbackCodec.FLAG_DOUBLE_KILL:
				main = &"call_double_kill"
			elif type == FeedbackCodec.Type.RING_OUT:
				main = &"call_ring_out"
			elif flags & FeedbackCodec.FLAG_HEAD:
				main = &"call_headshot_kill"
			var extra := &"call_shutdown" if flags & FeedbackCodec.FLAG_SHUTDOWN else (&"call_revenge" if flags & FeedbackCodec.FLAG_REVENGE else &"")
			if extra != &"" and main == &"call_kill":
				calls.append({id = extra, priority = priority})
			else:
				calls.append({id = main, priority = priority})
				if extra != &"":
					calls.append({id = extra, priority = priority - 1})
		FeedbackCodec.Type.REMOVAL:
			var count := int(entry.get("count", 1))
			calls.append({id = &"call_triple_removal" if count >= 3 else (&"call_double_removal" if count == 2 else &"call_removal"), priority = priority})
	return calls


## PBZ-149: the announcer's call for reaching aura `tier` (&"" for Normal).
static func tier_call(tier: int) -> StringName:
	return TIER_CALLS[clampi(tier, 0, TIER_CALLS.size() - 1)]


static func name_of(user_id: String) -> String:
	if user_id == "":
		return ""
	return str(Session.roster.get(user_id, {}).get("name", ""))


func _announce(said: Dictionary, now: int) -> void:
	if announcement != "" and now < _until and str(said.text) == announcement:
		repeats += 1  # the same again: count it on the line showing
		stats.merged += 1
		_until = now + (SHORT_MS if not queue.is_empty() else SHOW_MS)
		return
	if announcement == "" or now >= _until:
		_show(said, now)
		return
	if int(said.priority) > _priority:
		stats.replaced += 1  # more important: at once (the lesser one was seen)
		_show(said, now)
		return
	for waiting: Dictionary in queue:
		if str(waiting.text) == str(said.text):
			stats.merged += 1
			return
	queue.append(said)
	if queue.size() > MAX_QUEUE:
		var worst := 0
		for i in queue.size():
			if int(queue[i].priority) < int(queue[worst].priority):
				worst = i
		queue.remove_at(worst)
		stats.dropped += 1
	_until = mini(_until, maxi(now, _since + SHORT_MS))


func _show(said: Dictionary, now: int) -> void:
	announcement = str(said.text)
	subtitle = str(said.get("sub", ""))
	kind = StringName(said.get("kind", &"hit"))
	_priority = int(said.priority)
	repeats = 1
	_since = now
	_until = now + (SHORT_MS if not queue.is_empty() else SHOW_MS)
	stats.shown += 1
