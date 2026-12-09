extends GameSystem
## Objectives (autoload, PBZ-106; GAME.md §10 and §17 "KOTH teammates", §11 spawn protection,
## BALANCE.md §7 and §9, OBJ-02, OBJ-03; objectives.md): the King of the Hill zones of the current
## arena (its generated objective record, ObjectiveKit; generation.md "Objective zones") in play:
## who occupies each zone, whether it is held or contested, and the occupancy points.
##
## Host, every physics frame of live play (MatchPhases: combat or endless, not paused) in the current
## arena (its own world holds it): a zone is active at the arena clock (ObjectiveKit.turn_at: a
## sequential hill's locations in turn; PBZ-107: a step that crosses a relocation is split at the
## boundary, the time before it counted at the old location and the rest at the new one, and a
## side's held time follows the hill to its new location, ZoneScoring.gather); its occupants are the eligible players whose feet are
## inside its cylinder (ObjectiveKit.contains): in the roster and connected, in play in the current
## arena, alive (not counting down a respawn) and not spawn-protected (GAME.md §11: a protected
## player neither scores nor contests; it may still collect loot). ZoneScoring decides each zone's
## status (empty, held by one side, contested by two or more sides) and the awards: one per second a
## side holds a zone, worth `score_objective_second` (BalanceConfig, 1) to one occupant of that side
## in turn, as an OBJECTIVE_SECOND score event (Combat.host_objective_event: one GameState event id,
## the ledger's "objective points", never money's fighter income nor aura, BALANCE.md §7 and §8).
## Nothing counts outside live play, during a recovery freeze, before the round starts or after its
## authoritative end (the arena clock holds; the ledger refuses later events).
## PBZ-108 (GAME.md §4.4, BALANCE.md §7.1, CMB-18): objective removals (RemovalTracker): an occupant
## knocked out of an active zone by an enemy's push is a removal for the pusher, an
## OBJECTIVE_REMOVAL score event (`score_objective_removal`) with its zone; transient host state,
## forgotten at the round's end, an arena change and a host change (it can only lose a removal).
## Every peer: zone markers (GeneratedArena.show_zone) show each zone while it is active at this
## peer's arena clock (the host's clock as estimated here), tinted by its status (the holder's team
## or player colour, red while contested, gold when empty); PBZ-107: a sequential hill's next
## location shows a pale preview during the last `relocation_warning_seconds` (BalanceConfig) before
## the move, and `relocated` fires when the hill moves during live play (the HUD's notice). The HUD
## line (`hud_text`, placeholder until PBZ-130) names each active zone's status from this player's
## point of view, a moving hill's time to its next move ("· moves in 12 s"), and says when spawn
## protection keeps this player from scoring.
##
## Wire form and recovery (section "objectives", after "session", "match_arena" and
## "match_phases"; GameSystem, reliable, one EOS packet): {n change serial, a arena serial,
## s PackedInt32Array per zone (status | (side code + 1) << 2, 0 without a holder),
## t PackedInt32Array per zone (award rotation), p PackedInt32Array held time entries
## (ms | zone << 10 | side code << 13, only non-zero ones), u PackedStringArray user sides}. A side
## code is a team index (< GroupConfig.MAX_TEAMS) or USER_CODE + an index into `u`. The host
## sends the state at once (publish_now) at every status change and award, before it emits the
## award's score event, so it reaches each client before the ledger's update of that event (reliable,
## ordered, whatever the ledger had queued): a new host after an unexpected loss never awards a
## second twice; it may lose the held time since the last publication (under one second per zone). A new host adopts the snapshot when it belongs to
## the current arena and is at least as new as its own replica; clients ignore messages of an older
## arena or an older change serial. An arena change starts empty.

const SECTION := "objectives"
const USER_CODE := 16
const MAX_SERIAL := 1 << 40
const MS_BITS := 10
const ZONE_BITS := 3
const CODE_BITS := 5
const MAX_PROGRESS := ObjectiveKit.MAX_ZONES * (GroupConfig.MAX_TEAMS + Product.HARD_MAX_PLAYERS)
## Marker tints (the empty one is the arena's own gold).
const CONTESTED_COLOUR := Color(1.0, 0.24, 0.2)

## Every peer, PBZ-107: the sequential hill moved to zone `index` (record order) during live play.
signal relocated(index: int)

## The arena (MatchArena serial) the state belongs to.
var arena := 0
## Change serial (late messages).
var serial := 0
## Every peer: the zones' rules state (statuses replicated; held times and rotations for a new host).
var scoring := ZoneScoring.new()
var stats := {awards = 0, points = 0, changes = 0, takeovers = 0, adopted = 0, ignored = 0, pruned = 0, removals = 0}
## Host, PBZ-108: objective removals (not replicated).
var removals := RemovalTracker.new()
var _last_ms := -1  # host: the arena clock (ms) at the last live step; -1 none
var _presented: Array = []  # every peer: [world, active flags, preview index] last shown
var _turn_seen := -1  # every peer, PBZ-107: the sequential hill's order last shown (-1 none)


func _ready() -> void:
	super._ready()
	state_changed.connect(_present)
	Session.roster_changed.connect(_prune)
	Combat.knocked.connect(_on_knocked)
	MatchPhases.round_ended.connect(func(_round: int) -> void: removals.clear())
	WorldSync.player_removed.connect(func(user: String) -> void: removals.forget(user))
	WorldSync.player_teleported.connect(func(user: String) -> void: removals.forget(user))  # respawns, recoveries: no exit


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "match_arena", "match_phases"]


func _capture_state() -> Variant:
	return encode(arena, serial, scoring)


func _validate_state(data: Variant) -> String:
	return validate(data)


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	if as_host:
		# A new host keeps the newer of its own replica and the snapshot for the current arena.
		stats.takeovers += 1
		if int(d.a) == MatchArena.serial and (arena != MatchArena.serial or int(d.n) >= serial):
			_adopt(d)
		elif arena != MatchArena.serial:
			_clear(MatchArena.serial)
		serial = maxi(serial, int(d.n)) + 1
		_last_ms = -1
		publish()
		return
	if not adopting and (int(d.a) < arena or (int(d.a) == arena and int(d.n) < serial)):  # PBZ-117: never the first replication of a new host connection (GameSystem.adopting)
		stats.ignored += 1
		return  # an older arena or a late message
	_adopt(d)


func _adopt(d: Dictionary) -> void:
	arena = int(d.a)
	serial = int(d.n)
	scoring = decode(d)
	stats.adopted += 1


func _reset_state() -> void:
	arena = 0
	serial = 0
	scoring = ZoneScoring.new()
	_last_ms = -1
	_presented = []
	_turn_seen = -1
	removals.clear()


func _on_authority(_as_host: bool) -> void:
	_last_ms = -1
	removals.clear()


func _clear(arena_serial: int) -> void:
	arena = arena_serial
	scoring = ZoneScoring.new()
	serial += 1
	_last_ms = -1
	removals.clear()


# --- Wire form -----------------------------------------------------------------------------------

## The wire form of `s` (see the header) for arena `arena_serial`, change `change`.
static func encode(arena_serial: int, change: int, s: ZoneScoring) -> Dictionary:
	var users: Array[String] = []
	var statuses := PackedInt32Array()
	var turns := PackedInt32Array()
	for i in s.zone_count():
		var holder: Variant = s.holder_of(i)
		var code := _code_of(holder, users) if holder != null else -1
		statuses.append(int(s.status_of(i)) | ((code + 1 if code >= 0 else 0) << 2))
		turns.append(int(s.turns.get(i, 0)))
	var progress := PackedInt32Array()
	var zones := s.progress.keys()
	zones.sort()
	for zone: int in zones:
		var held: Dictionary = s.progress[zone]
		for side: Variant in held:
			var ms := int(held[side])
			if ms <= 0 or ms >= ZoneScoring.POINT_MS or zone >= s.zone_count():
				continue
			var code := _code_of(side, users)
			if code < 0:
				continue
			progress.append(ms | (zone << MS_BITS) | (code << (MS_BITS + ZONE_BITS)))
	return {n = change, a = arena_serial, s = statuses, t = turns, p = progress, u = PackedStringArray(users)}


## A side's code (a team index, or USER_CODE + its index in `users`, added when new); -1 when no
## code is left (more user sides than players).
static func _code_of(side: Variant, users: Array[String]) -> int:
	if side is int:
		return int(side) if int(side) >= 0 and int(side) < GroupConfig.MAX_TEAMS else -1
	var at := users.find(str(side))
	if at < 0:
		if users.size() >= Product.HARD_MAX_PLAYERS:
			return -1
		users.append(str(side))
		at = users.size() - 1
	return USER_CODE + at


static func _side_of(code: int, users: PackedStringArray) -> Variant:
	return code if code < USER_CODE else users[code - USER_CODE]


static func _code_ok(code: int, user_count: int) -> bool:
	return (code >= 0 and code < GroupConfig.MAX_TEAMS) or (code >= USER_CODE and code - USER_CODE < user_count)


## The rules state of a validated wire form.
static func decode(d: Dictionary) -> ZoneScoring:
	var users: PackedStringArray = d.u
	var statuses: PackedInt32Array = d.s
	var turns: PackedInt32Array = d.t
	var s := ZoneScoring.new(statuses.size())
	for i in statuses.size():
		var code := (statuses[i] >> 2) - 1
		s.status[i] = [statuses[i] & 3, _side_of(code, users) if code >= 0 else null]
		if turns[i] > 0:
			s.turns[i] = turns[i]
	for entry in d.p as PackedInt32Array:
		var zone := (entry >> MS_BITS) & ((1 << ZONE_BITS) - 1)
		var held: Dictionary = s.progress.get(zone, {})
		held[_side_of(entry >> (MS_BITS + ZONE_BITS), users)] = entry & ((1 << MS_BITS) - 1)
		s.progress[zone] = held
	return s


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "objective state is not a dictionary"
	var d := data as Dictionary
	if not Wire.is_int_in(d.get("n"), 0, MAX_SERIAL) or not Wire.is_int_in(d.get("a"), 0, MAX_SERIAL):
		return "objective serial out of range"
	if not d.get("s") is PackedInt32Array or not d.get("t") is PackedInt32Array or not d.get("p") is PackedInt32Array \
			or not d.get("u") is PackedStringArray:
		return "objective state malformed"
	var statuses: PackedInt32Array = d.s
	var users: PackedStringArray = d.u
	if statuses.size() > ObjectiveKit.MAX_ZONES or (d.t as PackedInt32Array).size() != statuses.size() \
			or users.size() > Product.HARD_MAX_PLAYERS or (d.p as PackedInt32Array).size() > MAX_PROGRESS:
		return "objective state too large"
	var seen := {}
	for user in users:
		if not Wire.is_user_id(user) or seen.has(user):
			return "objective user malformed"
		seen[user] = true
	for entry in statuses:
		var code := (entry >> 2) - 1
		if entry < 0 or (entry >> 2) > USER_CODE + Product.HARD_MAX_PLAYERS:
			return "objective status out of range"
		if ((entry & 3) == ZoneScoring.Status.HELD) != (code >= 0) or (code >= 0 and not _code_ok(code, users.size())):
			return "objective holder malformed"
	for turn in d.t as PackedInt32Array:
		if turn < 0 or turn >= ZoneScoring.MAX_TURN:
			return "objective rotation out of range"
	var keys := {}
	for entry in d.p as PackedInt32Array:
		var ms := entry & ((1 << MS_BITS) - 1)
		var zone := (entry >> MS_BITS) & ((1 << ZONE_BITS) - 1)
		var code := entry >> (MS_BITS + ZONE_BITS)
		if entry < 0 or code >= (1 << CODE_BITS) or ms <= 0 or ms >= ZoneScoring.POINT_MS or zone >= statuses.size() \
				or not _code_ok(code, users.size()):
			return "objective held time out of range"
		var key := entry >> MS_BITS
		if keys.has(key):
			return "objective held time repeated"
		keys[key] = true
	return ""


# --- Host ----------------------------------------------------------------------------------------

## The side `user` plays for: its team in team play, itself otherwise (free-for-all, no team).
static func side_of(user: String) -> Variant:
	var team := Groups.team_of(user)
	return team if team >= 0 else user


## Host: `user` (body `body`) can occupy a zone now: connected roster player (outside a session: any
## body), in play in the current arena, alive and not spawn-protected (GAME.md §11).
static func eligible(user: String, body: PlayerCharacter) -> bool:
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return false
	if Session.is_in_session() and (not Session.roster.has(user) or Session.is_away(user)):
		return false
	return MatchArena.in_play(user) and Respawns.alive(user) and not Respawns.is_protected(user)


## Host: the eligible occupants of each zone of `zones` as [user, side] pairs (users in id order).
static func occupants_in(zones: Array, players: Dictionary) -> Array:
	var inside: Array = []
	for zone: Dictionary in zones:
		inside.append([])
	var users := players.keys()
	users.sort()
	for user: String in users:
		var body := players[user] as PlayerCharacter
		if not eligible(user, body):
			continue
		var at := body.global_position
		for i in zones.size():
			if ObjectiveKit.contains(zones[i], at):
				(inside[i] as Array).append([user, side_of(user)])
	return inside


func _physics_process(_delta: float) -> void:
	if not (Session.is_host and Session.is_in_session()):
		return
	if arena != MatchArena.serial:
		_clear(MatchArena.serial)
		publish()
	var world := WorldSync.world
	if world == null or not MatchArena.world_current():
		return
	var record := world.objective_record()
	var zones: Array = record.get("zones", [])
	if zones.is_empty():
		return
	if scoring.zone_count() != zones.size():
		scoring.reset(zones.size())
	if not MatchPhases.machine.is_live() or MatchPhases.machine.is_paused():
		_last_ms = -1
		return
	var now := MatchPhases.arena_ms()
	if not is_finite(now) or now < 0.0:
		return
	var now_ms := floori(now)
	var inside := occupants_in(zones, WorldSync.players)
	var awards := advance(scoring, record, _last_ms, now_ms, inside)
	_last_ms = now_ms
	if scoring.changed or not awards.is_empty():
		if scoring.changed:
			stats.changes += 1
		serial += 1
		publish_now()  # on the wire before the awards' score events reach the ledger (see the header)
		_present()
		var points := Balance.active().score_for(BalanceIds.ScoreEvent.OBJECTIVE_SECOND)
		for award in awards:
			stats.awards += 1
			if points <= 0:
				continue
			var event := Combat.host_objective_event(BalanceIds.ScoreEvent.OBJECTIVE_SECOND, str(award.actor), "", 0,
				{BalanceIds.ScoreEvent.OBJECTIVE_SECOND: points}, str(zones[int(award.zone)]["id"]))
			if not event.is_empty():
				stats.points += points
	# PBZ-108: removals, judged on the same occupants and the zones active at the end of the step.
	removals.configure(Balance.active())
	var removed := removals.step(zones, active_flags(record, now_ms), inside, _removal_probe,
		func(attacker: String, victim: String) -> bool: return Combat.is_enemy(attacker, victim) and Session.roster.has(attacker), now_ms)
	for removal in removed:
		var worth := Balance.active().score_for(BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL)
		if not Combat.host_objective_event(BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL, str(removal.attacker), str(removal.victim),
				int(removal.life), {BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL: worth}, str(zones[int(removal.zone)]["id"])).is_empty():
			stats.removals += 1


## Host, PBZ-108: an enemy's push during live play is its victim's last push (RemovalTracker).
func _on_knocked(attacker: String, target: String, delta_v: Vector3) -> void:
	if Session.is_host and MatchPhases.machine.is_live() and Combat.is_enemy(attacker, target):
		removals.push(target, attacker, GameState.life_of(target), delta_v, floori(MatchPhases.arena_ms()))


## Host, PBZ-108: {} for a player no longer eligible, else its position and life.
func _removal_probe(user: String) -> Dictionary:
	var body := WorldSync.players.get(user) as PlayerCharacter
	if not eligible(user, body):
		return {}
	return {position = body.global_position, life = GameState.life_of(user)}


## PBZ-107: whether each zone of `record` is active at arena clock `ms` (record order).
static func active_flags(record: Dictionary, ms: float) -> Array:
	var turn := ObjectiveKit.turn_at(record, ms)
	return (record.get("zones", []) as Array).map(func(zone: Dictionary) -> bool: return turn < 0 or int(zone["order"]) == turn)


## PBZ-107: the parts of a host step from arena ms `last_ms` (-1: the first step, which counts
## nothing) to `now_ms`, each [active flags, ms]: one part, or two when a sequential hill's
## relocation falls inside the step (the time up to the boundary with the old location active,
## the rest with the new one).
static func step_plan(record: Dictionary, last_ms: int, now_ms: int) -> Array:
	if last_ms < 0 or now_ms <= last_ms:
		return [[active_flags(record, now_ms), 0]]
	var period := ObjectiveKit.period_ms(record)
	if period > 0:
		var boundary := floori(float(now_ms) / float(period)) * period
		if boundary > last_ms:
			return [[active_flags(record, boundary - 1), boundary - last_ms], [active_flags(record, now_ms), now_ms - boundary]]
	return [[active_flags(record, now_ms), now_ms - last_ms]]


## Host (and tests): advances `s` over the step from `last_ms` to `now_ms` with the occupants
## `inside` (occupants_in); a sequential hill's held times follow its active location before each
## part (ZoneScoring.gather). The awards in order; `s.changed` covers every part.
static func advance(s: ZoneScoring, record: Dictionary, last_ms: int, now_ms: int, inside: Array) -> Array[Dictionary]:
	var awards: Array[Dictionary] = []
	var changed := false
	var moving := ObjectiveKit.period_ms(record) > 0
	for part: Array in step_plan(record, last_ms, now_ms):
		var flags: Array = part[0]
		if moving:
			s.gather(flags.find(true))
		awards.append_array(s.step(flags, inside, int(part[1])))
		changed = changed or s.changed
	s.changed = changed
	return awards


## Host: a player who left the roster takes its free-for-all held times with it.
func _prune() -> void:
	if not Session.is_host:
		return
	for zone: int in scoring.progress:
		var held: Dictionary = scoring.progress[zone]
		for side: Variant in held.keys():
			if side is String and not Session.roster.has(side):
				held.erase(side)
				stats.pruned += 1


# --- Every peer ----------------------------------------------------------------------------------

func status_of(zone: int) -> ZoneScoring.Status:
	return scoring.status_of(zone) if arena == MatchArena.local_serial else ZoneScoring.Status.INACTIVE


func holder_of(zone: int) -> Variant:
	return scoring.holder_of(zone) if arena == MatchArena.local_serial else null


## The record of the arena this peer holds (none without one).
func _record() -> Dictionary:
	var world := WorldSync.world
	return world.objective_record() if world != null else ObjectiveKit.none()


func _process(_delta: float) -> void:
	var world := WorldSync.world
	if world == null:
		_presented = []
		return
	var record := world.objective_record()
	if (record.get("zones", []) as Array).is_empty():
		return
	var ms := MatchPhases.arena_ms()
	if (_presented.size() != 3 or _presented[0] != world or _presented[1] != active_flags(record, ms)
			or _presented[2] != preview_index(record, ms, Balance.active().relocation_warning_seconds)):
		_present()


## PBZ-107: the zone index of a sequential hill's next location while its move is at most
## `warning_s` away at arena clock `ms`, else -1.
static func preview_index(record: Dictionary, ms: float, warning_s: float) -> int:
	var turn := ObjectiveKit.turn_at(record, ms)
	if turn < 0 or not is_finite(warning_s) or warning_s <= 0.0:
		return -1
	var at := maxf(ms, 0.0) if is_finite(ms) else 0.0
	if ObjectiveKit.next_move_ms(record, at) - at > warning_s * 1000.0:
		return -1
	return ObjectiveKit.index_of_order(record, (turn + 1) % (record.get("zones", []) as Array).size())


## PBZ-107: " · moves in 12 s" for a sequential hill at arena clock `ms` (whole seconds, rounded
## up), "" for the other modes.
static func timing_text(record: Dictionary, ms: float) -> String:
	var at := maxf(ms, 0.0) if is_finite(ms) else 0.0
	var next := ObjectiveKit.next_move_ms(record, at)
	if not is_finite(next):
		return ""
	return " · moves in %d s" % maxi(1, ceili((next - at) / 1000.0))


## Every peer: each zone marker shown while its zone is active, tinted by its status; PBZ-107: a
## moving hill's next location as a preview shortly before the move; `relocated` when it moves.
func _present() -> void:
	var world := WorldSync.world
	if world == null:
		return
	var record := world.objective_record()
	var ms := MatchPhases.arena_ms()
	var flags := active_flags(record, ms)
	var preview := preview_index(record, ms, Balance.active().relocation_warning_seconds)
	if _presented.is_empty() or _presented[0] != world:
		_turn_seen = -1
	_presented = [world, flags, preview]
	var gold := tint_of(ZoneScoring.Status.EMPTY, null)
	for i in flags.size():
		if flags[i]:
			world.show_zone(i, true, tint_of(status_of(i), holder_of(i)))
		else:
			world.show_zone(i, i == preview, gold, i == preview)
	var turn := ObjectiveKit.turn_at(record, ms)
	if turn >= 0 and _turn_seen >= 0 and turn != _turn_seen and Session.is_in_session() and MatchPhases.machine.is_live():
		relocated.emit(flags.find(true))
	_turn_seen = turn


## A marker's colour for a zone of status `status` held by `holder`.
static func tint_of(status: ZoneScoring.Status, holder: Variant) -> Color:
	var gold := Color(GeneratedArena.ZONE_RING_COLOUR, 1.0)
	match status:
		ZoneScoring.Status.CONTESTED:
			return CONTESTED_COLOUR
		ZoneScoring.Status.HELD:
			if holder is int:
				var cfg := Groups.config
				var index := cfg.team_colors[int(holder)] if int(holder) >= 0 and int(holder) < cfg.team_colors.size() else -1
				return Groups.palette().color_at(index) if Groups.palette().is_valid_index(index) else Color.WHITE
			var colour: Variant = Groups.skin_color(str(holder))
			return colour if colour is Color else Color.WHITE
	return gold


## The placeholder HUD lines (until PBZ-130): each active zone's status for this player, e.g.
## "Hill: your team" or "Hill 2: contested", and a reminder while protection keeps it from scoring.
func hud_text() -> String:
	if not Session.is_in_session() or MatchPhases.phase() == PhaseMachine.Phase.NONE:
		return ""
	var record := _record()
	var zones: Array = record.get("zones", [])
	if zones.is_empty():
		return ""
	var ms := MatchPhases.arena_ms()
	var flags := active_flags(record, ms)
	var lines := PackedStringArray()
	for i in zones.size():
		if not flags[i]:
			continue
		var label := "Hill" if zones.size() == 1 or str(record.get("mode")) == "sequential" else "Hill %d" % (i + 1)
		lines.append("%s: %s%s" % [label, status_text(status_of(i), holder_of(i), Session.local_user_id()), timing_text(record, ms)])
	if not lines.is_empty() and Respawns.is_protected(Session.local_user_id()):
		lines.append("Protected: not scoring")
	return "\n".join(lines)


## A zone's status as seen by `me`: "empty", "contested", "you", "your team", a team or a name.
static func status_text(status: ZoneScoring.Status, holder: Variant, me: String) -> String:
	match status:
		ZoneScoring.Status.CONTESTED:
			return "contested"
		ZoneScoring.Status.HELD:
			if holder is int:
				return "your team" if Groups.team_of(me) == int(holder) else Groups.team_name(int(holder))
			if str(holder) == me:
				return "you"
			return str(Session.roster.get(str(holder), {}).get("name", "another player"))
	return "empty"


## "arena 3 (change 41) · zones: held (team 0), contested · host: 25 awards (25 points), 9 changes
## · 0 takeovers, 3 adopted, 0 ignored, 0 pruned" for F3.
func describe() -> String:
	var parts := PackedStringArray()
	for i in scoring.zone_count():
		var holder: Variant = scoring.holder_of(i)
		parts.append(ZoneScoring.STATUS_NAMES[scoring.status_of(i)] + (" (%s)" % (("team %d" % holder) if holder is int else
			str(Session.roster.get(str(holder), {}).get("name", holder))) if holder != null else ""))
	var r := removals.stats
	return ("arena %d (change %d) · zones: %s · host: %d awards (%d points), %d changes · %d takeovers, %d adopted, %d ignored, %d pruned"
		+ " · removals %d (%d pushes, %d exits: %d no hit, %d short, %d inward, %d friendly, %d debounced; %d ended)") % [
		arena, serial, ", ".join(parts) if not parts.is_empty() else "-", stats.awards, stats.points, stats.changes, stats.takeovers,
		stats.adopted, stats.ignored, stats.pruned, stats.removals, r.pushes, r.exits, r.no_hit, r.short, r.inward, r.friendly, r.debounced, r.ended]
