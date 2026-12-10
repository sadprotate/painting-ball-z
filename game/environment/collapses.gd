extends GameSystem
## Collapses (autoload, PBZ-098; GAME.md §9.2 "Breaking/collapsing platforms", PROCEDURAL_GENERATION.md
## §6 and §15 "mutable collapse states", GEN-09; generation.md "Breaking and collapsing bridges"):
## the one piece of mutable state of collapse bridges, the trigger time of each tile of a breaking
## ("step") bridge. Scheduled ("timer") bridges have none: their state is a pure function of the
## arena clock (FeatureKit.collapse_state).
##
## Host: every physics frame of live play (MatchPhases: combat or endless, not paused) in the current
## arena, a step tile that is intact (never triggered, or its last trigger has run its course) and
## has a player standing on it (in play, alive, grounded, feet on the tile: CollapseBridge.stands_on)
## is triggered at the arena clock (ms). A trigger whose tile gave way and stood up again
## (FeatureKit.collapse_over) is forgotten; with reset 0 it stays. Each change is published to every
## client (GameSystem, reliable) and kept in the session envelope.
## Every peer: CollapseBridge reads trigger_seconds() for its tiles, only for the arena this peer
## holds (MatchArena.local_serial), so a trigger of another arena never breaks anything here.
##
## Wire form and recovery (section "collapses", after "session" and "match_arena"): {n change
## serial, a arena serial, k tile keys (bridge × MAX_COLLAPSE_TILES + tile), m trigger times (arena
## ms)}, at most MAX_TRIGGERS (GenCollapseStage.MAX_STEP_TILES: one packet). Trigger times are arena
## clock times, which continue across a recovery freeze and a host change, so a new host breaks and
## restores every tile at the same moment as before, and nothing is applied twice. A new host adopts
## the snapshot when it belongs to the current arena and is at least as new as its own replica;
## clients ignore messages of an older arena or an older change serial. An arena change starts empty.
## An arena clock beyond the 32-bit range (an endless arena played for 24 days) triggers nothing.

const SECTION := "collapses"
const MAX_TRIGGERS := GenCollapseStage.MAX_STEP_TILES
const KEY_LIMIT := FeatureKit.MAX_FEATURES * FeatureKit.MAX_COLLAPSE_TILES
const MAX_SERIAL := 1 << 40
const MAX_TRIGGER_MS := (1 << 31) - 1
## Standing on a tile (host): feet up to a body's radius over its side and STAND_RISE over its top.
const STAND_MARGIN := 0.3
const STAND_RISE := 0.3

## Host: a tile was triggered (bridge index, tile, arena ms).
signal triggered(bridge: int, tile: int, at_ms: int)

## The arena (MatchArena serial) the triggers belong to.
var arena := 0
## Trigger time (arena ms) per tile key.
var triggers: Dictionary = {}
## Change serial (late messages).
var serial := 0
var stats := {triggered = 0, forgotten = 0, takeovers = 0, adopted = 0, ignored = 0}


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "match_arena"]


static func key_of(bridge: int, tile: int) -> int:
	return bridge * FeatureKit.MAX_COLLAPSE_TILES + tile


func _capture_state() -> Variant:
	var keys := PackedInt32Array()
	var times := PackedInt32Array()
	for key: int in triggers:
		keys.append(key)
		times.append(int(triggers[key]))
	return {n = serial, a = arena, k = keys, m = times}


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "collapse state is not a dictionary"
	var d := data as Dictionary
	if not Wire.is_int_in(d.get("n"), 0, MAX_SERIAL) or not Wire.is_int_in(d.get("a"), 0, MAX_SERIAL):
		return "collapse serial out of range"
	if not d.get("k") is PackedInt32Array or not d.get("m") is PackedInt32Array:
		return "collapse triggers malformed"
	var keys: PackedInt32Array = d.k
	var times: PackedInt32Array = d.m
	if keys.size() != times.size() or keys.size() > MAX_TRIGGERS:
		return "collapse triggers malformed"
	var seen := {}
	for i in keys.size():
		if keys[i] < 0 or keys[i] >= KEY_LIMIT or seen.has(keys[i]):
			return "collapse tile key out of range"
		if times[i] < 0:
			return "collapse trigger time out of range"
		seen[keys[i]] = true
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	if as_host:
		# A new host keeps the newer of its own replica and the snapshot for the current arena.
		stats.takeovers += 1
		if int(d.a) == MatchArena.serial and (arena != MatchArena.serial or int(d.n) >= serial):
			_adopt(d)
		elif arena != MatchArena.serial:
			_clear(MatchArena.serial)
		serial = maxi(serial, int(d.n))
		publish()
		return
	if not adopting and (int(d.a) < arena or (int(d.a) == arena and int(d.n) < serial)):  # PBZ-117: never the first replication of a new host connection (GameSystem.adopting)
		stats.ignored += 1
		return  # an older arena or a late message
	_adopt(d)


func _adopt(d: Dictionary) -> void:
	arena = int(d.a)
	serial = int(d.n)
	triggers.clear()
	var keys: PackedInt32Array = d.k
	var times: PackedInt32Array = d.m
	for i in keys.size():
		triggers[keys[i]] = times[i]
	stats.adopted += 1


func _reset_state() -> void:
	arena = 0
	serial = 0
	triggers.clear()


func _clear(arena_serial: int) -> void:
	arena = arena_serial
	triggers.clear()
	serial += 1


## Every peer: the trigger time (s) of a step tile in the arena this peer holds, or NAN.
func trigger_seconds(bridge: int, tile: int) -> float:
	if arena != MatchArena.local_serial:
		return NAN
	var key := key_of(bridge, tile)
	return float(triggers[key]) / 1000.0 if triggers.has(key) else NAN


## Host (and tests offline): one detection pass over `bridges` at arena ms `now`: forgets triggers
## that ran their course and triggers every intact step tile one of `feet` (the feet of grounded
## players in play) stands on. True when the triggers changed.
func detect(bridges: Array[CollapseBridge], feet: PackedVector3Array, now: float) -> bool:
	if not is_finite(now) or now < 0.0 or now > float(MAX_TRIGGER_MS):
		return false
	var changed := false
	var t := now / 1000.0
	for bridge in bridges:
		if not bridge.step_triggered():
			continue
		for tile in bridge.tiles.size():
			var key := key_of(bridge.index, tile)
			if triggers.has(key):
				if not FeatureKit.collapse_over(bridge.record, t, float(triggers[key]) / 1000.0):
					continue
				triggers.erase(key)
				stats.forgotten += 1
				changed = true
			if triggers.size() >= MAX_TRIGGERS:
				continue
			for at in feet:
				if bridge.stands_on(tile, at):
					triggers[key] = int(now)
					stats.triggered += 1
					triggered.emit(bridge.index, tile, int(now))
					changed = true
					break
	if changed:
		serial += 1
	return changed


## Host: the feet that can trigger a tile: players in play in the current arena, alive, not away
## (PBZ-116) and grounded (a remote player's reported flag, PlayerStateCodec).
static func _standing_feet() -> PackedVector3Array:
	var out := PackedVector3Array()
	for user: String in WorldSync.players:
		var body: PlayerCharacter = WorldSync.players[user]
		if is_instance_valid(body) and body.is_inside_tree() and body.grounded and MatchArena.in_play(user) and Respawns.alive(user) \
				and not Session.is_away(user):
			out.append(body.global_position)
	return out


func _physics_process(_delta: float) -> void:
	if not (Session.is_host and Session.is_in_session()):
		return
	if arena != MatchArena.serial:
		_clear(MatchArena.serial)
		publish()
	var world := WorldSync.world
	if world == null or not MatchArena.world_current() or not MatchPhases.machine.is_live() or MatchPhases.machine.is_paused():
		return
	var bridges := world.collapse_bridges()
	if bridges.is_empty():
		return
	if detect(bridges, _standing_feet(), MatchPhases.arena_ms()):
		publish()


func describe() -> String:
	return "arena %d, %d triggered tiles (change %d) · host: %d triggered, %d stood up again · %d takeovers, %d adopted, %d ignored" % [
		arena, triggers.size(), serial, stats.triggered, stats.forgotten, stats.takeovers, stats.adopted, stats.ignored]
