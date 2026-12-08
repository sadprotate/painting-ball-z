class_name RemovalTracker
extends RefCounted
## PBZ-108 (GAME.md §4.4, BALANCE.md §7.1, CMB-18; objectives.md "Removals"), host: objective
## removals. Knocking an enemy out of an active zone earns a removal even if the enemy survives;
## ordinary departures, relocation and death do not. Pure bookkeeping on the arena clock (whole
## milliseconds, MatchPhases.arena_ms), so it is tested without a match.
##
## An exit is a player who was an occupant of a zone (Objectives.occupants_in: eligible, feet inside
## the cylinder) at the previous step and is not at this one, while the zone stayed active (a
## relocation, a zone turning inactive, forgets its occupants without exits) and the player is still
## eligible (alive, in play, connected: a death, a departure or a technical recovery is no exit).
## The exit is a removal, credited to `attacker`, when all hold:
##   - the victim's last enemy push (Combat.knocked, `push`) is on its current life, landed while it
##     occupied the zone (ENTRY_SLACK_MS before its first step inside at the earliest) and within
##     `removal_hit_window` (BalanceConfig, 2 s) before the exit;
##   - the victim had occupied the zone for at least `removal_min_occupancy` (0.5 s) before the exit;
##   - the pusher is still an enemy of the victim and in the roster (`enemy`; a team change ends it);
##   - the push does not point into the zone: its angle to the exit's outward direction (out of the
##     side the victim left by, or up and down through the top and bottom) is at most
##     `removal_max_push_angle` (120°): a victim pushed inward that walks out left on its own;
##   - the same attacker, victim and zone have not scored a removal within `removal_debounce` (2 s).
## One exit gives at most one removal, to the last enemy pusher; a credited push is consumed, so
## walking back in and out again earns nothing without a new hit. A later ring-out is credited
## separately (Combat's own attribution). Occupancy is forgotten when the zone turns inactive, after
## an arena-clock gap longer than MAX_GAP_MS between two steps (a stall) and with clear() (round
## end, arena change, host change): forgetting can only lose a removal, never award one twice.

## Longest arena-clock gap (ms) between two steps that keeps occupancy.
const MAX_GAP_MS := 1000
## A push in the frame in which its victim entered still counts as landed inside (ms).
const ENTRY_SLACK_MS := 100

var hit_window_ms := 2000
var min_occupancy_ms := 500
var debounce_ms := 2000
## Cosine of the widest angle between a push and the exit's outward direction (120°: -0.5).
var min_push_cos := -0.5
var stats := {pushes = 0, exits = 0, removals = 0, ended = 0, no_hit = 0, short = 0, friendly = 0, inward = 0, debounced = 0}

var _pushes: Dictionary = {}  # victim -> {attacker, life, push (velocity change), at (arena ms)}
var _inside: Array = []  # per zone: user -> [first step inside, last step inside] (arena ms)
var _flags: Array = []  # zones active at the last step
var _last_ms := -1  # arena ms of the last step; -1 none
var _recent: Dictionary = {}  # "attacker|victim|zone" -> arena ms of its last removal


## Reads the windows from `b` (BalanceConfig).
func configure(b: BalanceConfig) -> void:
	hit_window_ms = roundi(b.removal_hit_window * 1000.0)
	min_occupancy_ms = roundi(b.removal_min_occupancy * 1000.0)
	debounce_ms = roundi(b.removal_debounce * 1000.0)
	min_push_cos = cos(deg_to_rad(b.removal_max_push_angle))


## An enemy push of `attacker` changed the velocity of life `life` of `victim` by `delta_v` at arena
## ms `at_ms`: it replaces the victim's last push.
func push(victim: String, attacker: String, life: int, delta_v: Vector3, at_ms: int) -> void:
	_pushes[victim] = {attacker = attacker, life = life, push = delta_v, at = at_ms}
	stats.pushes += 1


## Forgets `user`'s push and occupancy (its departure, or a host teleport: a respawn, a technical
## recovery, a fixture: no exit).
func forget(user: String) -> void:
	_pushes.erase(user)
	for zone: Dictionary in _inside:
		zone.erase(user)


## Forgets everything but the statistics.
func clear() -> void:
	_pushes.clear()
	_inside.clear()
	_flags.clear()
	_recent.clear()
	_last_ms = -1


## One host step at arena ms `now_ms`: `zones` the arena's zone records, `flags` whether each is
## active now (Objectives.active_flags), `inside` each zone's eligible occupants as [user, side]
## pairs (Objectives.occupants_in), `probe.call(user)` {} for a player no longer eligible or
## {position, life}, `enemy.call(attacker, victim)` whether the push still counts as an enemy's.
## Returns the removals, each {zone (index), attacker, victim, life}.
func step(zones: Array, flags: Array, inside: Array, probe: Callable, enemy: Callable, now_ms: int) -> Array[Dictionary]:
	var removals: Array[Dictionary] = []
	if _inside.size() != zones.size() or _last_ms < 0 or now_ms < _last_ms or now_ms - _last_ms > MAX_GAP_MS:
		_inside = []
		for zone: Dictionary in zones:
			_inside.append({})
		_flags = []
	for i in zones.size():
		var was: Dictionary = _inside[i]
		var on := i < flags.size() and bool(flags[i])
		if not on:
			was.clear()
			continue
		var now_in := {}
		for pair: Array in (inside[i] if i < inside.size() else []):
			now_in[str(pair[0])] = true
		if i < _flags.size() and bool(_flags[i]):
			for user: String in was.keys():
				if now_in.has(user):
					continue
				var since: Array = was[user]
				was.erase(user)
				var removal := _judge(zones[i], i, user, since, probe.call(user), enemy, now_ms)
				if not removal.is_empty():
					removals.append(removal)
		else:
			was.clear()  # the zone just became active: occupancy starts now
		for user: String in now_in:
			if was.has(user):
				(was[user] as Array)[1] = now_ms
			else:
				was[user] = [now_ms, now_ms]
	_flags = flags.duplicate()
	_last_ms = now_ms
	for key: String in _recent.keys():
		if now_ms - int(_recent[key]) >= debounce_ms:
			_recent.erase(key)
	return removals


## The outward direction of an exit from `zone` at `at`: out of the side (horizontal, away from the
## axis), up through the top or down through the bottom; zero while inside.
static func outward(zone: Dictionary, at: Vector3) -> Vector3:
	var c: Vector3 = zone["center"]
	var flat := Vector3(at.x - c.x, 0.0, at.z - c.z)
	if flat.length() > float(zone["radius"]):
		return flat.normalized()
	if at.y > float(zone["top"]):
		return Vector3.UP
	if at.y < float(zone["bottom"]):
		return Vector3.DOWN
	return Vector3.ZERO


func pending() -> int:
	return _pushes.size()


func _judge(zone: Dictionary, index: int, user: String, since: Array, where: Dictionary, enemy: Callable, now_ms: int) -> Dictionary:
	if where.is_empty():
		stats.ended += 1  # a death, a departure or a technical recovery: no exit
		return {}
	stats.exits += 1
	var hit: Dictionary = _pushes.get(user, {})
	if (hit.is_empty() or int(hit.life) != int(where.life) or int(hit.at) < int(since[0]) - ENTRY_SLACK_MS
			or now_ms - int(hit.at) > hit_window_ms):
		stats.no_hit += 1
		return {}
	if int(since[1]) - int(since[0]) < min_occupancy_ms:
		stats.short += 1
		return {}
	var attacker := str(hit.attacker)
	if not bool(enemy.call(attacker, user)):
		stats.friendly += 1
		return {}
	var out := outward(zone, where.position)
	var dv: Vector3 = hit.push
	if out != Vector3.ZERO and dv.length() > 0.001 and dv.normalized().dot(out) < min_push_cos:
		stats.inward += 1
		return {}
	var key := "%s|%s|%d" % [attacker, user, index]
	if _recent.has(key) and now_ms - int(_recent[key]) < debounce_ms:
		stats.debounced += 1
		return {}
	_recent[key] = now_ms
	_pushes.erase(user)
	stats.removals += 1
	return {zone = index, attacker = attacker, victim = user, life = int(where.life)}
