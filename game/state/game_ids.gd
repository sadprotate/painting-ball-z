class_name GameIds
extends RefCounted
## Authoritative identifiers of one session (docs/features/architecture.md "Authoritative
## identifiers"). Plain data owned by the host (GameState), replicated to clients and carried
## through reconnection and host migration by the "game_ids" StateSync section.
##
## Identity layers: players by stable provider user_id (Session roster; never peer IDs or names);
## the session by Session.match_id/epoch; rounds by round_serial (monotonic for the whole session,
## across cycles, continuation and endless); a player's life by (user_id, life), where life grows
## at every spawn and is never reused in the session; authoritative events (score, rewards,
## eliminations) by event_serial. Composite keys (life_key, reward_key) are what later systems use
## to deduplicate outcomes exactly once.

const MAX_SERIAL := 1 << 40  # far beyond any session; rejects corrupt or hostile snapshots
const MAX_PLAYERS_TRACKED := 64  # roster plus departed players whose lives are remembered

## Cycle index (0-based; continuation starts the next cycle).
var cycle := 0
## Map index inside the cycle (0-based; -1 before the first round).
var round_in_cycle := -1
## Rounds started in this session (0 = none yet); the id of the current round.
var round_serial := 0
## user_id -> current life number (0 = never spawned this session).
var lives: Dictionary = {}
## Authoritative events issued in this session; the last id handed out.
var event_serial := 0


## Host: a new round. `new_cycle` starts the next cycle at map 0.
func begin_round(new_cycle := false) -> int:
	if new_cycle:
		cycle += 1
		round_in_cycle = 0
	else:
		round_in_cycle += 1
	round_serial = mini(round_serial + 1, MAX_SERIAL)
	return round_serial


## Host: a new life for a player (spawn or respawn). Returns the new life number.
func begin_life(user_id: String) -> int:
	var life := mini(life_of(user_id) + 1, MAX_SERIAL)
	lives[user_id] = life
	return life


func life_of(user_id: String) -> int:
	return int(lives.get(user_id, 0))


## True when (user_id, life) is the player's current life: stale outcomes aimed at an earlier
## life never touch the new one (BALANCE.md §7: no retroactive kills of a new life).
func is_current_life(user_id: String, life: int) -> bool:
	return life > 0 and life == life_of(user_id)


## Host: the next authoritative event id.
func next_event() -> int:
	event_serial = mini(event_serial + 1, MAX_SERIAL)
	return event_serial


static func life_key(user_id: String, life: int) -> String:
	return "%s#%d" % [user_id, life]


## Idempotency key of one reward (economy settlement): round, source and recipient.
static func reward_key(round_id: int, source: int, recipient: String) -> String:
	return "r%d/s%d/%s" % [round_id, source, recipient]


func capture() -> Dictionary:
	return {cycle = cycle, round = round_in_cycle, serial = round_serial, lives = lives.duplicate(), events = event_serial}


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "identifiers are not a dictionary"
	var d := data as Dictionary
	for key: String in ["cycle", "round", "serial", "events"]:
		if typeof(d.get(key)) != TYPE_INT:
			return "identifier '%s' missing or not an integer" % key
	if int(d.cycle) < 0 or int(d.cycle) > MAX_SERIAL or int(d.round) < -1 or int(d.round) > MAX_SERIAL \
			or int(d.serial) < 0 or int(d.serial) > MAX_SERIAL or int(d.events) < 0 or int(d.events) > MAX_SERIAL:
		return "identifier out of range"
	if not d.get("lives") is Dictionary or (d.lives as Dictionary).size() > MAX_PLAYERS_TRACKED:
		return "lives table malformed"
	for user_id: Variant in d.lives:
		if not Wire.is_user_id(user_id) or typeof(d.lives[user_id]) != TYPE_INT \
				or int(d.lives[user_id]) < 0 or int(d.lives[user_id]) > MAX_SERIAL:
			return "life entry malformed"
	return ""


## Replaces everything with validated data; false (unchanged) when it is invalid.
func restore(data: Variant) -> bool:
	if validate(data) != "":
		return false
	cycle = int(data.cycle)
	round_in_cycle = int(data.round)
	round_serial = int(data.serial)
	event_serial = int(data.events)
	lives.clear()
	for user_id: Variant in data.lives:
		lives[str(user_id)] = int(data.lives[user_id])
	return true


func reset() -> void:
	cycle = 0
	round_in_cycle = -1
	round_serial = 0
	lives.clear()
	event_serial = 0


## Order-independent text of the whole state (tests, diagnostics); without the event serial when
## `include_events` is false (a new host adds a gap to it).
func signature(include_events := true) -> String:
	var users: Array = lives.keys()
	users.sort()
	var parts := PackedStringArray()
	for u: String in users:
		parts.append("%s=%d" % [u, lives[u]])
	var events := " e%d" % event_serial if include_events else ""
	return "c%d r%d s%d%s [%s]" % [cycle, round_in_cycle, round_serial, events, ",".join(parts)]
