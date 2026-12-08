class_name ZoneScoring
extends RefCounted
## PBZ-106 (GAME.md §10 and §17 "KOTH teammates", BALANCE.md §9, OBJ-02, OBJ-03; match.md
## "Objective zones"): the occupancy, contest and scoring rules of objective zones (King of the
## Hill), pure so they are tested without a match. The host runs them every physics frame of live
## play through Objectives, which decides who is eligible and where everyone stands.
##   - A zone's occupants are the eligible players inside it. Each belongs to one side: its team in
##     team play, itself in free-for-all (and a player without a team).
##   - Status: INACTIVE (the zone is not active now), EMPTY (nobody eligible inside), HELD (every
##     occupant on one side) or CONTESTED (two or more sides: any opposing player stops the scoring
##     of everyone there, whatever the numbers; in free-for-all, two distinct players).
##   - A HELD zone adds the step's time to its holding side's held time, an integer count of ms per
##     zone and side kept through the arena: the time a side holds a zone always counts in full,
##     however often the hold is interrupted (contested, emptied, held by another side), and the
##     sides never share their fractions. Every POINT_MS of it is one award: one normal scoring rate
##     per side and zone, never multiplied by the number of teammates inside.
##   - An award goes to one occupant of the holding side, in turn (occupants sorted by id, one
##     rotation per zone), so a team's score grows by one rate while its members share the
##     individual statistics.
##   - A step counts at most MAX_STEP_MS: a hitch of the host (several physics steps caught up in
##     one frame, the first one carrying the whole gap) keeps its time, a longer stall loses the
##     excess, and no step ever makes more than one award per zone.

enum Status { INACTIVE, EMPTY, HELD, CONTESTED }
const STATUS_NAMES: Array[String] = ["inactive", "empty", "held", "contested"]
## Held time per award (ms): one award per second held.
const POINT_MS := 1000
## Longest step counted (ms): one award at most per zone and step.
const MAX_STEP_MS := 1000
## Rotation counters wrap here (wire limit; the order only needs to rotate).
const MAX_TURN := 1 << 30

## Zone index -> {side (int team or String user) -> held ms below POINT_MS}.
var progress: Dictionary = {}
## Zone index -> awards made so far (the rotation).
var turns: Dictionary = {}
## Zone index -> [Status, holding side or null].
var status: Array = []
## Zone index -> the eligible users inside at the last step, sorted.
var occupants: Array = []
## Whether the last step changed a zone's status or holder.
var changed := false


func _init(zone_count := 0) -> void:
	reset(zone_count)


## Forgets everything: `zone_count` zones, all inactive.
func reset(zone_count: int) -> void:
	progress.clear()
	turns.clear()
	status.clear()
	occupants.clear()
	for i in maxi(zone_count, 0):
		status.append([Status.INACTIVE, null])
		occupants.append([])


func zone_count() -> int:
	return status.size()


## The status of a zone from the sides of its occupants: [Status, holding side or null].
static func judge(sides: Array) -> Array:
	var distinct := {}
	for side: Variant in sides:
		distinct[side] = true
	if distinct.is_empty():
		return [Status.EMPTY, null]
	if distinct.size() == 1:
		return [Status.HELD, distinct.keys()[0]]
	return [Status.CONTESTED, null]


## One step of `dt_ms` (clamped to [0, MAX_STEP_MS]). `active[i]`: zone i is active now;
## `inside[i]`: its eligible occupants as [user, side] pairs. Returns the awards in zone order, each
## {zone (index), actor (user), side}, and updates every zone's status and occupants (`changed`).
func step(active: Array, inside: Array, dt_ms: int) -> Array[Dictionary]:
	var awards: Array[Dictionary] = []
	changed = false
	var dt := clampi(dt_ms, 0, MAX_STEP_MS)
	for i in status.size():
		var here: Array = inside[i] if i < inside.size() else []
		var on := i < active.size() and bool(active[i])
		var users: Array = []
		var sides: Array = []
		if on:
			for pair: Array in here:
				users.append(pair[0])
				sides.append(pair[1])
		users.sort()
		occupants[i] = users
		var judged := judge(sides) if on else [Status.INACTIVE, null]
		if judged[0] != status[i][0] or judged[1] != status[i][1]:
			changed = true
		status[i] = judged
		if judged[0] != Status.HELD or dt == 0:
			continue
		var side: Variant = judged[1]
		var held: Dictionary = progress.get(i, {})
		var ms := int(held.get(side, 0)) + dt
		while ms >= POINT_MS:
			ms -= POINT_MS
			var turn := int(turns.get(i, 0))  # HELD: every occupant is on `side`
			awards.append({zone = i, actor = users[turn % users.size()], side = side})
			turns[i] = (turn + 1) % MAX_TURN
		held[side] = ms
		progress[i] = held
	return awards


## PBZ-107: a sequential hill's held times follow its active location: every other zone's held
## times and award rotation move to zone `into` (the same side's times added, kept just under a
## point: the move itself never makes an award). Nothing for an index out of range.
func gather(into: int) -> void:
	if into < 0 or into >= status.size():
		return
	var target: Dictionary = progress.get(into, {})
	var turn := int(turns.get(into, 0))
	for zone: int in progress.keys():
		if zone == into:
			continue
		var held: Dictionary = progress[zone]
		for side: Variant in held:
			target[side] = mini(int(target.get(side, 0)) + int(held[side]), POINT_MS - 1)
		progress.erase(zone)
	for zone: int in turns.keys():
		if zone == into:
			continue
		turn = (turn + int(turns[zone])) % MAX_TURN
		turns.erase(zone)
	if not target.is_empty():
		progress[into] = target
	if turn > 0:
		turns[into] = turn


## The held ms (below POINT_MS) of `side` in zone `zone`.
func held_ms(zone: int, side: Variant) -> int:
	return int((progress.get(zone, {}) as Dictionary).get(side, 0))


func status_of(zone: int) -> Status:
	return status[zone][0] if zone >= 0 and zone < status.size() else Status.INACTIVE


func holder_of(zone: int) -> Variant:
	return status[zone][1] if zone >= 0 and zone < status.size() else null
