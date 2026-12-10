extends Node
## CombatFeedback (autoload, PBZ-057; GAME.md §6, §15, BALANCE.md §7, SCORE-01, UI-05; combat.md
## "Feedback stream"): the host's stream of hit and achievement feedback to the player it concerns,
## the input of hitmarkers, the consecutive-hit counter, point pop-ups, announcements and their
## sounds (HitFeedbackView; final art and announcer voices come with the HUD and audio tasks).
##
## Host: every score event (Combat.scored) becomes one record for its actor:
##   - HIT: the shooter's chain after the hit (hits, headshots) and its milestones (headshot, double
##     and triple hit, double headshot);
##   - KILL (direct elimination, FLAG_HEAD when by consecutive headshots) and RING_OUT (credited
##     environmental elimination) with double and triple kill, shutdown (PBZ-058's bounty part) and
##     revenge (the victim was the last opponent to eliminate the actor in this arena);
##   - REMOVAL (objective removals, PBZ-108) with the actor's successive removals within the multi-kill
##     window.
## and every chain that ends (a miss, friendly or self-hit interrupting it, an elimination of its
## target or of its owner, a departure) becomes CHAIN_END for its owner, so the counter never shows a
## dead chain. Records follow the authoritative order (score events in firing order); the host's own
## records are delivered at once, the others batched per frame to their player (FeedbackCodec,
## reliable). Each score event reaches its player once: clients drop a repeated event id.
## Presentation only: no recoverable state; a host change or a new arena clears the host's chain
## and revenge memory (Combat clears its chains there too). Ordinary announcements are local; major
## aura announcements to everyone are PBZ-058.

## The local player's feedback: {type (FeedbackCodec.Type), flags, other (user id or ""), hits, heads,
## count, points, event}.
signal feedback(entry: Dictionary)

const MAX_SEEN := 256
const MAX_LOG := 128

var stats := {sent = 0, packets = 0, local = 0, received = 0, duplicates = 0, bad = 0, unknown = 0, revenges = 0, chain_ends = 0}
## Host, diagnostics and tests: user -> the last MAX_LOG records sent to it (describe_record text).
var sent_log: Dictionary = {}
var _chains: Dictionary = {}  # host: attacker -> its last chain (Combat.chain_changed)
var _killed_by: Dictionary = {}  # host: user -> the opponent that last eliminated it in this arena
var _removal_runs: Dictionary = {}  # host: actor -> [last host ms, successive removals]
var _out: Dictionary = {}  # host: user -> PackedByteArray of records queued this frame
var _flush_queued := false
var _seen: Dictionary = {}  # every peer: delivered event ids (duplicate filter), oldest first


func _ready() -> void:
	Combat.scored.connect(_on_scored)
	Combat.chain_changed.connect(_on_chain)
	Combat.eliminated.connect(_on_eliminated)
	MatchArena.arena_replaced.connect(func(_arena: int) -> void: _forget())
	Session.host_changed.connect(func(_user_id: String) -> void: _forget())
	Session.roster_changed.connect(_on_roster)
	Session.state_changed.connect(_on_session_state)


func _on_session_state(_state: Session.State) -> void:
	if not Session.is_in_session():
		_forget()
		_seen.clear()
		sent_log.clear()
		_out.clear()


func _forget() -> void:
	_chains.clear()
	_killed_by.clear()
	_removal_runs.clear()


# --- Host --------------------------------------------------------------------------------------

func _on_scored(event: Dictionary) -> void:
	if not Session.is_host:
		return
	var actor := str(event.get("actor", ""))
	var victim := str(event.get("victim", ""))
	var parts: Dictionary = event.get("parts", {})
	var record := {type = FeedbackCodec.Type.NONE, flags = 0, other = _order_of(victim), count = 0, points = int(event.get("points", 0)),
		event = int(event.get("id", 0))}
	match int(event.get("kind", BalanceIds.ScoreEvent.NONE)):
		BalanceIds.ScoreEvent.HIT:
			var chain: Dictionary = _chains.get(actor, {})
			record.type = FeedbackCodec.Type.HIT
			record.count = FeedbackCodec.pack_chain(int(chain.get("hits", 0)), int(chain.get("heads", 0)))
			record.flags = _flag(parts, BalanceIds.ScoreEvent.HEADSHOT_BONUS, FeedbackCodec.FLAG_HEAD) \
				| _flag(parts, BalanceIds.ScoreEvent.DOUBLE_HIT, FeedbackCodec.FLAG_DOUBLE_HIT) \
				| _flag(parts, BalanceIds.ScoreEvent.TRIPLE_HIT, FeedbackCodec.FLAG_TRIPLE_HIT) \
				| _flag(parts, BalanceIds.ScoreEvent.DOUBLE_HEADSHOT, FeedbackCodec.FLAG_DOUBLE_HEADSHOT)
		BalanceIds.ScoreEvent.DIRECT_ELIMINATION, BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION:
			var direct := int(event.kind) == BalanceIds.ScoreEvent.DIRECT_ELIMINATION
			record.type = FeedbackCodec.Type.KILL if direct else FeedbackCodec.Type.RING_OUT
			record.flags = (FeedbackCodec.FLAG_HEAD if direct and StringName(event.get("cause", &"")) == AccuracyChains.CAUSE_HEADSHOTS else 0) \
				| _flag(parts, BalanceIds.ScoreEvent.DOUBLE_KILL, FeedbackCodec.FLAG_DOUBLE_KILL) \
				| _flag(parts, BalanceIds.ScoreEvent.TRIPLE_KILL, FeedbackCodec.FLAG_TRIPLE_KILL) \
				| _flag(parts, BalanceIds.ScoreEvent.SHUTDOWN, FeedbackCodec.FLAG_SHUTDOWN)
			if victim != "" and str(_killed_by.get(actor, "")) == victim:
				record.flags |= FeedbackCodec.FLAG_REVENGE
				_killed_by.erase(actor)  # revenge is taken once
				stats.revenges += 1
		BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL:
			var now := Session.host_msec()
			var run: Array = _removal_runs.get(actor, [-INF, 0])
			var count := int(run[1]) + 1 if now - float(run[0]) <= Combat.scoring.window_ms else 1
			_removal_runs[actor] = [now, count]
			record.type = FeedbackCodec.Type.REMOVAL
			record.count = count
		_:
			return  # objective seconds and others: no per-event feedback
	send(actor, record)


static func _flag(parts: Dictionary, kind: BalanceIds.ScoreEvent, flag: int) -> int:
	return flag if parts.has(kind) else 0


func _on_chain(attacker: String, chain: Dictionary) -> void:
	if not Session.is_host:
		return
	if str(chain.get("target", "")) == "":
		_end_chain(attacker)  # interrupted: a miss, friendly or self-hit
	else:
		_chains[attacker] = chain


## Every peer emits Combat.eliminated; the host remembers who eliminated whom (revenge) and ends
## the chains aimed at the victim and the victim's own.
func _on_eliminated(victim: String, attacker: String, _cause: StringName, _event: int) -> void:
	if not Session.is_host:
		return
	if attacker != "":
		_killed_by[victim] = attacker
	for holder: String in _chains.keys():
		if holder == victim or str((_chains[holder] as Dictionary).get("target", "")) == victim:
			_end_chain(holder)


func _on_roster() -> void:
	if not Session.is_host:
		return
	for holder: String in _chains.keys():
		if not Session.roster.has(holder) or not Session.roster.has(str((_chains[holder] as Dictionary).get("target", ""))):
			_end_chain(holder)
	for user: String in _killed_by.keys():
		if not Session.roster.has(user):
			_killed_by.erase(user)


func _end_chain(holder: String) -> void:
	_chains.erase(holder)
	stats.chain_ends += 1
	send(holder, {type = FeedbackCodec.Type.CHAIN_END, flags = 0, other = -1, count = 0, points = 0, event = 0})


## Host: one record for `user` (its own at once, the others batched per frame).
func send(user: String, record: Dictionary) -> void:
	if not Session.is_host or not Session.roster.has(user):
		return
	var lines: PackedStringArray = sent_log.get(user, PackedStringArray())
	lines.append(describe_record(record))
	if lines.size() > MAX_LOG:
		lines = lines.slice(lines.size() - MAX_LOG)
	sent_log[user] = lines
	if user == Session.local_user_id():
		stats.local += 1
		_deliver(record)
		return
	if Session.is_away(user):
		return
	var queued: PackedByteArray = _out.get(user, PackedByteArray())  # a copy: stored back below
	queued.append_array(FeedbackCodec.encode(record))
	_out[user] = queued
	if not _flush_queued:
		_flush_queued = true
		_flush.call_deferred()


func _flush() -> void:
	_flush_queued = false
	if not Session.is_host or _out.is_empty():
		_out.clear()
		return
	var peers := multiplayer.get_peers()
	var chunk := FeedbackCodec.RECORD_SIZE * FeedbackCodec.MAX_PER_PACKET
	for user: String in _out:
		var peer := Session.peer_for_user(user)
		if peer <= 1 or not peers.has(peer):
			continue
		var data: PackedByteArray = _out[user]
		for at in range(0, data.size(), chunk):
			var packet := data.slice(at, mini(at + chunk, data.size()))
			stats.sent += packet.size() / FeedbackCodec.RECORD_SIZE
			stats.packets += 1
			WorldSync.send_gameplay(func() -> void: _rpc_feedback.rpc_id(peer, packet), true)
	_out.clear()


# --- Clients -----------------------------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _rpc_feedback(packet: Variant) -> void:
	if Session.is_host or Session.state != Session.State.ACTIVE:
		return
	if not packet is PackedByteArray:
		stats.bad += 1
		return
	var records := FeedbackCodec.decode_batch(packet)
	if records.is_empty():
		stats.bad += 1
		return
	for record: Dictionary in records:
		stats.received += 1
		if int(record.other) >= 0 and _user_for_order(int(record.other)) == "":
			stats.unknown += 1
			continue
		_deliver(record)


## Every peer: hands one record of the local player to the presentation, once per event id.
func _deliver(record: Dictionary) -> void:
	var event := int(record.get("event", 0))
	if event != 0:
		if _seen.has(event):
			stats.duplicates += 1
			return
		_seen[event] = true
		while _seen.size() > MAX_SEEN:
			_seen.erase(_seen.keys()[0])
	var count := int(record.get("count", 0))
	var other := int(record.get("other", -1))
	feedback.emit({type = int(record.type), flags = int(record.get("flags", 0)), other = _user_for_order(other) if other >= 0 else "",
		count = count, hits = FeedbackCodec.chain_hits(count), heads = FeedbackCodec.chain_heads(count), points = int(record.get("points", 0)),
		event = event})


func _order_of(user: String) -> int:
	if user == "" or not Session.roster.has(user):
		return -1
	return int(Session.roster[user].get("order", 0)) & 0xFF


func _user_for_order(order: int) -> String:
	for entry: Dictionary in Session.roster.values():
		if int(entry.get("order", -1)) & 0xFF == order:
			return str(entry.get("user_id", ""))
	return ""


# --- Diagnostics -------------------------------------------------------------------------------

## "hit 2/1 head double-hit +3 #17 @3" (type, chain or count, flags, points, event, other's order).
static func describe_record(record: Dictionary) -> String:
	var type := int(record.get("type", 0))
	var flags := int(record.get("flags", 0))
	var text := FeedbackCodec.TYPE_NAMES[clampi(type, 0, FeedbackCodec.TYPE_NAMES.size() - 1)]
	var count := int(record.get("count", 0))
	if type == FeedbackCodec.Type.HIT:
		text += " %d/%d" % [FeedbackCodec.chain_hits(count), FeedbackCodec.chain_heads(count)]
	elif type == FeedbackCodec.Type.REMOVAL:
		text += " x%d" % count
	var names := ["head", "double-hit", "triple-hit", "double-headshot", "double-kill", "triple-kill", "shutdown", "revenge"]
	for i in names.size():
		if flags & (1 << i):
			text += " " + str(names[i])
	if int(record.get("points", 0)) > 0:
		text += " +%d" % int(record.points)
	if int(record.get("event", 0)) != 0:
		text += " #%d" % int(record.event)
	if int(record.get("other", -1)) >= 0:
		text += " @%d" % int(record.other)
	return text


func describe() -> String:
	return "sent %d (packets %d), own %d, received %d, duplicates %d, bad %d, unknown %d · chain ends %d, revenges %d" % [stats.sent,
		stats.packets, stats.local, stats.received, stats.duplicates, stats.bad, stats.unknown, stats.chain_ends, stats.revenges]
