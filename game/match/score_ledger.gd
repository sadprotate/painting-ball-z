extends GameSystem
## ScoreLedger (autoload, PBZ-056; GAME.md §6, §15, BALANCE.md §7, SCORE-01, SES-02; match.md
## "Scoring ledgers"): the authoritative per-player and per-team score tables of the current round
## and of the current cycle, kept by the host from the score events (Combat.scored; PBZ-106: the
## objectives' through Combat.host_objective_event) and the gameplay deaths (Combat.eliminated), replicated to
## every client and recovered through reconnection, host transfer and host migration (StateSync
## section "score_ledger").
##
## Host rules:
##   - one score event counts once: events carry monotonic GameState event ids and the ledger
##     applies only ids above the last applied one (a duplicate or replayed event is refused);
##     deaths likewise by their elimination event id;
##   - an event counts for the round it was emitted in (`round`); the round rows are cleared when a
##     new round begins (its LOADING) and the cycle rows when a new cycle begins (GameState cycle:
##     a match restart; PBZ-069 continuation);
##   - points go to the actor's player rows and to the team the actor belongs to at that moment
##     (Groups.team_of; none in free-for-all): points already earned stay with that team when the
##     player later switches (GAME.md §14);
##   - statistics: points, enemy hits, headshots, direct eliminations ("kills"), credited ring-outs
##     (environmental eliminations), objective removals, deaths (every gameplay death, credited or
##     not), objective points, multi-kill bonuses, the best streak (eliminations within one life)
##     and the current life's streak; PBZ-058: the highest aura tier reached (Auras, host_note_aura).
##     Points are additive from the event's parts (BALANCE.md §7).
##   - a player who leaves the roster loses its rows (an away, reserved player keeps them); team
##     rows keep everything their members earned.
##
## PBZ-059 (GAME.md §3 step 7, §17 "Round/cycle ties", BALANCE.md §10.3, SES-03, CMB-19): the round's
## authoritative end (MatchPhases.round_ended) freezes its scores and settles it exactly once
## (`settled_round`): an event, a death or an aura note of that round arriving later is refused
## (`after_end`). The highest round score wins the map: a player in free-for-all (among the players
## in the roster, away and reserved ones included), a team in team play (among the teams with points
## or members; its members at the round's end receive the personal map win). An exact tie for the
## highest score (0 to 0 included) is a draw: no map win for anyone. No sudden death, no extra
## round. The cycle's winner (`cycle_winners`): most map wins, then most cycle points, an exact tie
## on both shared. A new host that finds a round ended (RESULTS or later) but not settled in its
## replica settles it from its replica; a settled round is never settled again.
## The cycle scoreboard is PBZ-068.
##
## Replication (GameSystem, reliable, at most every PUBLISH_INTERVAL_MS while events arrive, at once
## when a round is settled):
## {h PackedInt64Array [serial, round, cycle, applied, deaths, settled round, result],
##  u PackedStringArray users,
##  s PackedByteArray (unsigned LEB128: per user STATS round values then STATS cycle values),
##  t PackedInt32Array [team, round points, cycle points, cycle map wins]*}. Eight players with
## 32-character ids and ten teams fit one EOS packet (unit test). A new host keeps its own replica
## unless the capture is newer.

## Host, PBZ-060: round `round_id` was settled (its result and map wins are final): its rewards
## follow (Economy). PBZ-120: emitted after the settlement was sent.
signal round_settled(round_id: int)
## Host, PBZ-062: score event `event` was applied, its points credited to `team` (the actor's team at
## that moment, -1 none): the fighter income buckets of shared income (Economy).
signal event_recorded(event: Dictionary, team: int)

const SECTION := "score_ledger"
## PBZ-140: LOOT, the money value of the loot a player collected itself (its own pickups, before any
## shared-income split; Economy.host_claim_loot), for the final awards and the round results.
enum Stat { POINTS, HITS, HEADSHOTS, KILLS, RING_OUTS, REMOVALS, DEATHS, OBJECTIVE, MULTI_KILLS, BEST_STREAK, STREAK, BEST_AURA, MAP_WINS, LOOT }
const STAT_NAMES: Array[String] = ["points", "hits", "headshots", "kills", "ring-outs", "removals", "deaths", "objective points",
	"multi-kills", "best streak", "streak", "best aura", "map wins", "loot"]
const STATS := 14
## `result` of a round (PBZ-059): not settled yet, a draw, a free-for-all winner (the player whose
## round MAP_WINS is 1); a team index (>= 0) is the winning team.
const RESULT_PENDING := -3
const RESULT_PLAYER := -2
const RESULT_DRAW := -1
const TEAM_FIELDS := 4  # team, round points, cycle points, cycle map wins
const ROW := STATS * 2  # round values, then cycle values
const MAX_VALUE := 0x7FFFFFFF
const MAX_SERIAL := 1 << 40
const MAX_TRACKED := Product.HARD_MAX_PLAYERS
const PUBLISH_INTERVAL_MS := 250

## Every peer: user -> PackedInt32Array(ROW): Stat values of the round, then of the cycle.
var rows: Dictionary = {}
## Every peer: team -> PackedInt32Array [round points, cycle points, cycle map wins].
var teams: Dictionary = {}
## Every peer, PBZ-059: the last round settled (its round serial; 0 none) and its result (RESULT_*
## or the winning team). The current round is frozen when `settled_round == round_id`.
var settled_round := 0
var result := RESULT_PENDING
## Every peer: the GameState round serial and cycle the round and cycle rows belong to.
var round_id := 0
var cycle := -1
## Host: the last applied score event id and elimination event id (idempotency).
var applied := 0
var deaths_through := 0
## Host publication serial (clients: the last one received).
var serial := 0
var stats := {events = 0, points = 0, duplicates = 0, other_round = 0, refused = 0, deaths = 0, duplicate_deaths = 0,
	rounds = 0, cycles = 0, dropped = 0, takeovers = 0, after_end = 0, settled = 0, draws = 0, duplicate_settlements = 0,
	late_settlements = 0}
var _dirty := false
var _published_msec := -100000


func _ready() -> void:
	super._ready()
	Combat.scored.connect(func(event: Dictionary) -> void: host_record(event))
	Combat.eliminated.connect(_on_eliminated)
	MatchPhases.phase_changed.connect(func(_p: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void: _host_sync_round())
	Session.roster_changed.connect(_on_roster)
	Session.host_changed.connect(_on_new_host)
	MatchPhases.round_ended.connect(func(ended: int) -> void: host_settle_round(ended))


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "game_ids", "match_phases"]


func _section_version() -> int:
	return 4  # PBZ-058: the best aura tier; PBZ-059: map wins, team wins, the round's settlement; PBZ-140: loot


func _capture_state() -> Variant:
	var users := PackedStringArray(rows.keys())
	var values := PackedInt32Array()
	for user in users:
		values.append_array(rows[user])
	var team_values := PackedInt32Array()
	for team: int in teams:
		team_values.append(team)
		team_values.append_array(teams[team])
	return {h = PackedInt64Array([serial, round_id, cycle, applied, deaths_through, settled_round, result]), u = users,
		s = pack_uints(values), t = team_values}


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "score state is not a dictionary"
	var d := data as Dictionary
	if typeof(d.get("h")) != TYPE_PACKED_INT64_ARRAY or (d.h as PackedInt64Array).size() != 7:
		return "score header malformed"
	var h: PackedInt64Array = d.h
	if h[0] < 0 or h[0] > MAX_SERIAL or h[1] < 0 or h[1] > GameIds.MAX_SERIAL or h[2] < -1 or h[2] > GameIds.MAX_SERIAL \
			or h[3] < 0 or h[3] > GameIds.MAX_SERIAL or h[4] < 0 or h[4] > GameIds.MAX_SERIAL or h[5] < 0 or h[5] > h[1] \
			or h[6] < RESULT_PENDING or h[6] >= GroupConfig.MAX_TEAMS or (h[5] == 0) != (h[6] == RESULT_PENDING):
		return "score header out of range"
	if typeof(d.get("u")) != TYPE_PACKED_STRING_ARRAY or (d.u as PackedStringArray).size() > MAX_TRACKED:
		return "score users malformed"
	var seen := {}
	for user in d.u as PackedStringArray:
		if not Wire.is_user_id(user) or seen.has(user):
			return "score user malformed"
		seen[user] = true
	if typeof(d.get("s")) != TYPE_PACKED_BYTE_ARRAY or unpack_uints(d.s, (d.u as PackedStringArray).size() * ROW) == null:
		return "score values malformed"
	if typeof(d.get("t")) != TYPE_PACKED_INT32_ARRAY:
		return "score teams malformed"
	var t: PackedInt32Array = d.t
	if t.size() % TEAM_FIELDS != 0 or t.size() > TEAM_FIELDS * GroupConfig.MAX_TEAMS:
		return "score teams malformed"
	var team_seen := {}
	for i in range(0, t.size(), TEAM_FIELDS):
		if t[i] < 0 or t[i] >= GroupConfig.MAX_TEAMS or team_seen.has(t[i]) or t[i + 1] < 0 or t[i + 2] < 0 or t[i + 3] < 0:
			return "score team entry malformed"
		team_seen[t[i]] = true
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	var h: PackedInt64Array = d.h
	if as_host:
		# A new host keeps its own replica (every publication carries the whole tables) unless the
		# capture is newer; either way it never applies an event or a death twice.
		stats.takeovers += 1
		if int(h[0]) > serial:
			_adopt(d)
		serial = maxi(serial, int(h[0])) + 1
		applied = maxi(applied, int(h[3]))
		deaths_through = maxi(deaths_through, int(h[4]))
		_complete_takeover()
		publish()
		return
	if int(h[0]) < serial and not adopting:  # PBZ-117: never the first replication of a new host connection (GameSystem.adopting)
		return  # a late message
	_adopt(d)


func _adopt(d: Dictionary) -> void:
	var h: PackedInt64Array = d.h
	serial = int(h[0])
	round_id = int(h[1])
	cycle = int(h[2])
	applied = maxi(applied, int(h[3]))
	deaths_through = maxi(deaths_through, int(h[4]))
	settled_round = int(h[5])
	result = int(h[6])
	var users: PackedStringArray = d.u
	var values: PackedInt32Array = unpack_uints(d.s, users.size() * ROW)
	rows.clear()
	for i in users.size():
		rows[users[i]] = values.slice(i * ROW, (i + 1) * ROW)
	teams.clear()
	var t: PackedInt32Array = d.t
	for i in range(0, t.size(), TEAM_FIELDS):
		teams[t[i]] = t.slice(i + 1, i + TEAM_FIELDS)


func _reset_state() -> void:
	rows.clear()
	teams.clear()
	round_id = 0
	cycle = -1
	applied = 0
	deaths_through = 0
	settled_round = 0
	result = RESULT_PENDING
	serial = 0  # the session ended: a new session starts from 0 on every peer
	_dirty = false


func _on_new_host(_user_id: String) -> void:
	if not Session.is_host:
		serial = 0  # follow the new host's publications from the first one


# --- Host --------------------------------------------------------------------------------------

## Host: applies one score event exactly once ({id, round, kind, actor, parts, points}, as
## Combat.scored emits it). False when refused (not host, duplicate or older id, another round,
## malformed).
func host_record(event: Dictionary) -> bool:
	if not Session.is_host:
		return false
	var id := int(event.get("id", 0))
	var actor := str(event.get("actor", ""))
	if id <= 0 or actor == "" or not event.get("parts", {}) is Dictionary:
		stats.refused += 1
		return false
	if id <= applied:
		stats.duplicates += 1
		return false
	_host_sync_round()
	if int(event.get("round", -1)) != round_id:
		stats.other_round += 1
		return false
	if is_frozen():
		stats.after_end += 1  # PBZ-059: the round's scores are final
		return false
	applied = id
	var parts: Dictionary = event.parts
	var points := clampi(int(event.get("points", 0)), 0, MAX_VALUE)
	var row := _row(actor)
	_add(row, Stat.POINTS, points)
	match int(event.get("kind", BalanceIds.ScoreEvent.NONE)):
		BalanceIds.ScoreEvent.HIT:
			_add(row, Stat.HITS, 1)
			if parts.has(BalanceIds.ScoreEvent.HEADSHOT_BONUS):
				_add(row, Stat.HEADSHOTS, 1)
		BalanceIds.ScoreEvent.DIRECT_ELIMINATION:
			_add(row, Stat.KILLS, 1)
			_streak(row)
		BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION:
			_add(row, Stat.RING_OUTS, 1)
			_streak(row)
		BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL:
			_add(row, Stat.REMOVALS, 1)
		BalanceIds.ScoreEvent.OBJECTIVE_SECOND:
			_add(row, Stat.OBJECTIVE, points)
	if parts.has(BalanceIds.ScoreEvent.DOUBLE_KILL) or parts.has(BalanceIds.ScoreEvent.TRIPLE_KILL):
		_add(row, Stat.MULTI_KILLS, 1)
	rows[actor] = row
	var team := Groups.team_of(actor)
	if team >= 0 and team < GroupConfig.MAX_TEAMS:
		var team_row := _team_row(team)
		team_row[0] = mini(team_row[0] + points, MAX_VALUE)
		team_row[1] = mini(team_row[1] + points, MAX_VALUE)
		teams[team] = team_row
	stats.events += 1
	stats.points += points
	_changed()
	event_recorded.emit(event, team if team >= 0 and team < GroupConfig.MAX_TEAMS else -1)
	return true


## Host, PBZ-058: `user` reached aura `tier` (Auras): the round's and the cycle's best tier.
func host_note_aura(user: String, tier: int) -> void:
	if not Session.is_host or tier <= 0 or not Session.roster.has(user):
		return
	_host_sync_round()
	if is_frozen():
		stats.after_end += 1
		return
	var row := _row(user)
	if row[Stat.BEST_AURA] >= tier and row[STATS + Stat.BEST_AURA] >= tier:
		return
	row[Stat.BEST_AURA] = maxi(row[Stat.BEST_AURA], tier)
	row[STATS + Stat.BEST_AURA] = maxi(row[STATS + Stat.BEST_AURA], tier)
	rows[user] = row
	_changed()


## Host, PBZ-140: `user` collected loot worth `value` (Economy.host_claim_loot, once per item, only in
## live combat): the round's and the cycle's loot value.
func host_note_loot(user: String, value: int) -> void:
	if not Session.is_host or value <= 0 or not Session.roster.has(user):
		return
	_host_sync_round()
	if is_frozen():
		stats.after_end += 1
		return
	var row := _row(user)
	_add(row, Stat.LOOT, value)
	rows[user] = row
	_changed()


## Host: a gameplay death (every peer emits Combat.eliminated; the host counts it once by its event
## id): the victim's deaths grow and its streak ends.
func _on_eliminated(victim: String, _attacker: String, _cause: StringName, event: int) -> void:
	if not Session.is_host:
		return
	if event <= deaths_through:
		stats.duplicate_deaths += 1
		return
	deaths_through = event
	_host_sync_round()
	if is_frozen():
		stats.after_end += 1  # PBZ-059: after the round's end
		return
	var row := _row(victim)
	_add(row, Stat.DEATHS, 1)
	row[Stat.STREAK] = 0
	rows[victim] = row
	stats.deaths += 1
	_changed()


## Host: follows GameState's round and cycle: a new cycle clears every row, a new round the round
## values (the round rows stay readable through RESULTS and SHOP until the next round loads).
func _host_sync_round() -> void:
	if not Session.is_host:
		return
	var new_cycle := GameState.ids.cycle
	var new_round := GameState.round_id()
	if new_round == round_id and new_cycle == cycle:
		return
	if new_cycle != cycle:
		rows.clear()
		teams.clear()
		stats.cycles += 1
	else:
		for user: String in rows:
			var row: PackedInt32Array = rows[user]
			for i in STATS:
				row[i] = 0
			rows[user] = row
		for team: int in teams:
			var team_row: PackedInt32Array = teams[team]
			team_row[0] = 0
			teams[team] = team_row
	stats.rounds += 1
	round_id = new_round
	cycle = new_cycle
	_changed()


# --- Round settlement (PBZ-059) ------------------------------------------------------------------

## Host: the round `ended` reached its authoritative end (MatchPhases.round_ended): its scores freeze
## and its result is decided once. False when refused (not host, another round, already settled).
func host_settle_round(ended: int) -> bool:
	if not Session.is_host:
		return false
	_host_sync_round()
	if ended != round_id or round_id <= 0:
		stats.duplicate_settlements += 1
		return false
	if settled_round == round_id:
		stats.duplicate_settlements += 1
		return false
	var winners: Array[String] = []
	if Groups.config.teams_enabled:
		var scores := {}
		for team: int in teams:
			scores[team] = [team_points(team)]
		for user: String in Session.roster:
			var team := Groups.team_of(user)
			if team >= 0 and team < GroupConfig.MAX_TEAMS and not scores.has(team):
				scores[team] = [0]
		var top := leaders(scores)
		result = int(top[0]) if top.size() == 1 else RESULT_DRAW
		if result >= 0:
			var team_row := _team_row(result)
			team_row[2] = mini(team_row[2] + 1, MAX_VALUE)
			teams[result] = team_row
			for user: String in Session.roster:
				if Groups.team_of(user) == result:
					winners.append(user)
	else:
		var scores := {}
		for user: String in Session.roster:
			scores[user] = [points(user)]
		var top := leaders(scores)
		result = RESULT_PLAYER if top.size() == 1 else RESULT_DRAW
		if top.size() == 1:
			winners.append(str(top[0]))
	for user in winners:
		var row := _row(user)
		_add(row, Stat.MAP_WINS, 1)
		rows[user] = row
	settled_round = round_id
	stats.settled += 1
	stats.draws += 1 if result == RESULT_DRAW else 0
	AppLog.info("match", "Round serial %d settled: %s." % [round_id, result_text()])
	# PBZ-120: the settlement, with every event recorded until now (a publication may otherwise wait
	# up to PUBLISH_INTERVAL_MS), is on the wire before anything derived from it: the payment and
	# CycleResults' finalization (sent at once) follow it on the same reliable channel. A peer that
	# holds a result therefore holds its settlement, and a new host never settles the round otherwise.
	_dirty = false
	_published_msec = Time.get_ticks_msec()
	serial = mini(serial + 1, MAX_SERIAL)
	state_changed.emit()
	publish_now()
	round_settled.emit(round_id)
	return true


## Host (a new host's restore): a round that ended (RESULTS or later) but is not settled in this
## replica (the previous host's settlement never arrived) is settled now, from the replica.
## New host (PBZ-113: once it is the host): the current round, and a round that ended without its
## settlement arriving.
func _after_takeover() -> void:
	_host_sync_round()
	_settle_if_ended()


func _settle_if_ended() -> void:
	var phase := MatchPhases.phase()
	if (phase == PhaseMachine.Phase.RESULTS or phase == PhaseMachine.Phase.SHOP or phase == PhaseMachine.Phase.CYCLE_RESULTS) \
			and MatchPhases.machine.round_id == round_id and settled_round != round_id:
		stats.late_settlements += 1
		host_settle_round(round_id)


## The keys with the highest score lists (compared in order: points; or map wins, then points):
## one key is a single winner, several share an exact tie. Every key's list has the same length.
## Deterministic: the returned keys are sorted.
static func leaders(scores: Dictionary) -> Array:
	var best: Array = []
	var top: Array = []
	for key: Variant in scores:
		var value: Array = scores[key]
		if top.is_empty() or _greater(value, best):
			best = value
			top = [key]
		elif value == best:
			top.append(key)
	top.sort()
	return top


static func _greater(a: Array, b: Array) -> bool:
	for i in a.size():
		if int(a[i]) != int(b[i]):
			return int(a[i]) > int(b[i])
	return false


func _on_roster() -> void:
	if not Session.is_host:
		return
	var gone := false
	for user: String in rows.keys():
		if not Session.roster.has(user):
			rows.erase(user)
			stats.dropped += 1
			gone = true
	if gone:
		_changed()


func _row(user: String) -> PackedInt32Array:
	if rows.has(user):
		return rows[user]
	var row := PackedInt32Array()
	row.resize(ROW)
	return row


func _team_row(team: int) -> PackedInt32Array:
	return teams.get(team, PackedInt32Array([0, 0, 0]))


## Adds `amount` to a round value and its cycle value (saturating).
static func _add(row: PackedInt32Array, stat: Stat, amount: int) -> void:
	row[stat] = mini(row[stat] + amount, MAX_VALUE)
	row[STATS + stat] = mini(row[STATS + stat] + amount, MAX_VALUE)


## One more elimination in the actor's current life: its streak and best streaks.
static func _streak(row: PackedInt32Array) -> void:
	row[Stat.STREAK] = mini(row[Stat.STREAK] + 1, MAX_VALUE)
	row[Stat.BEST_STREAK] = maxi(row[Stat.BEST_STREAK], row[Stat.STREAK])
	row[STATS + Stat.BEST_STREAK] = maxi(row[STATS + Stat.BEST_STREAK], row[Stat.STREAK])


func _changed() -> void:
	_dirty = true
	state_changed.emit()


func _process(_delta: float) -> void:
	if not _dirty or not Session.is_host:
		return
	var now := Time.get_ticks_msec()
	if now - _published_msec < PUBLISH_INTERVAL_MS:
		return
	_dirty = false
	_published_msec = now
	serial = mini(serial + 1, MAX_SERIAL)
	publish()


# --- Queries (every peer) ----------------------------------------------------------------------

## A player's statistic in the current round (or, `whole_cycle`, the cycle so far); 0 when unknown.
## Stat.STREAK exists only for the round.
func stat(user: String, which: Stat, whole_cycle := false) -> int:
	if not rows.has(user):
		return 0
	return int((rows[user] as PackedInt32Array)[(STATS if whole_cycle else 0) + which])


func points(user: String, whole_cycle := false) -> int:
	return stat(user, Stat.POINTS, whole_cycle)


## A team's points in the current round (or the cycle so far); 0 when unknown.
func team_points(team: int, whole_cycle := false) -> int:
	if not teams.has(team):
		return 0
	return int((teams[team] as PackedInt32Array)[1 if whole_cycle else 0])


## PBZ-059: a team's map wins in the cycle so far.
func team_wins(team: int) -> int:
	return int((teams[team] as PackedInt32Array)[2]) if teams.has(team) else 0


## PBZ-059: the current round's scores are final (its authoritative end settled it).
func is_frozen() -> bool:
	return round_id > 0 and settled_round == round_id


## PBZ-059: the players who won the current round (free-for-all: the winner; team play: the
## winning team's members at the round's end); empty before the settlement and after a draw.
func round_winners() -> Array[String]:
	var out: Array[String] = []
	if not is_frozen():
		return out
	for user: String in rows:
		if int((rows[user] as PackedInt32Array)[Stat.MAP_WINS]) > 0:
			out.append(user)
	out.sort()
	return out


## PBZ-059: the cycle's leaders so far (the cycle winners once its last round is settled): most map
## wins, then most cycle points, an exact tie on both shared. {teams: Array (team play), users:
## Array (free-for-all), by: "wins" | "points" | "shared"} (sorted).
func cycle_winners() -> Dictionary:
	var scores := {}
	if Groups.config.teams_enabled:
		for team: int in teams:
			scores[team] = [team_wins(team), team_points(team, true)]
		for user: String in Session.roster:
			var team := Groups.team_of(user)
			if team >= 0 and team < GroupConfig.MAX_TEAMS and not scores.has(team):
				scores[team] = [0, 0]
	else:
		for user: String in Session.roster:
			scores[user] = [stat(user, Stat.MAP_WINS, true), points(user, true)]
	var top := leaders(scores)
	var by := "shared"
	if top.size() == 1:
		var wins_only := {}
		for key: Variant in scores:
			wins_only[key] = [(scores[key] as Array)[0]]
		by = "wins" if leaders(wins_only).size() == 1 else "points"
	return {teams = top if Groups.config.teams_enabled else [], users = [] if Groups.config.teams_enabled else top, by = by}


## PBZ-059: the settled round's outcome in words ("" before the settlement): "Blue Team wins the
## map" (team play, its configured name), "Ann wins the map", "Draw: no map winner".
func result_text() -> String:
	if settled_round == 0 or result == RESULT_PENDING:
		return ""
	if result == RESULT_DRAW:
		return "Draw: no map winner"
	if result >= 0:
		return "%s wins the map" % Groups.team_name(result)
	var winners := round_winners()
	return "%s wins the map" % _name(winners[0]) if not winners.is_empty() else "A departed player won the map"


## Players with rows, most points first (equal points: by user id, a stable display order only; the
## round and cycle results follow the tie rules of `host_settle_round` and `cycle_winners`).
func standings(whole_cycle := false) -> Array[String]:
	var users: Array[String] = []
	users.assign(rows.keys())
	var offset := STATS if whole_cycle else 0
	users.sort_custom(func(a: String, b: String) -> bool:
		var pa := int((rows[a] as PackedInt32Array)[offset])
		var pb := int((rows[b] as PackedInt32Array)[offset])
		return pa > pb or (pa == pb and a < b)
	)
	return users


## The owner's score line ("Score 12 · Team 30"), "" outside a match (diagnostics and tests; the
## arcade HUD draws the scores itself, PBZ-130).
func hud_text() -> String:
	if MatchPhases.phase() == PhaseMachine.Phase.NONE or Session.local_user_id() == "":
		return ""
	var me := Session.local_user_id()
	var team := Groups.team_of(me)
	var line := "Score %d · Team %d" % [points(me), team_points(team)] if team >= 0 else "Score %d" % points(me)
	return line + ("\n" + result_text() if is_frozen() else "")


## "round 3 (cycle 0) · Ann 42 (k 2, r 1, h 1) · teams 0: 42 · events 18, duplicates 0" for F3.
func describe() -> String:
	var parts := PackedStringArray()
	for user in standings():
		var row: PackedInt32Array = rows[user]
		parts.append("%s %d/%d (k %d, r %d, hs %d, d %d, w %d)" % [_name(user), row[Stat.POINTS], row[STATS + Stat.POINTS], row[Stat.KILLS],
			row[Stat.RING_OUTS], row[Stat.HEADSHOTS], row[Stat.DEATHS], row[STATS + Stat.MAP_WINS]])
	var team_parts := PackedStringArray()
	for team: int in teams:
		var team_row: PackedInt32Array = teams[team]
		team_parts.append("%d: %d/%d w %d" % [team, team_row[0], team_row[1], team_row[2]])
	var settlement := result_text() if is_frozen() else "live"
	return "round %d (cycle %d, %s) · %s · teams %s · events %d, points %d, duplicates %d, other round %d, after end %d, deaths %d" % [
		round_id, cycle, settlement, ", ".join(parts) if not parts.is_empty() else "-",
		", ".join(team_parts) if not team_parts.is_empty() else "-", stats.events, stats.points, stats.duplicates, stats.other_round,
		stats.after_end, stats.deaths]


func _name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", user_id))


# --- Codec -------------------------------------------------------------------------------------

## Unsigned LEB128 of non-negative 31-bit values (negative values encode as 0).
static func pack_uints(values: PackedInt32Array) -> PackedByteArray:
	var out := PackedByteArray()
	for v in values:
		var x := maxi(v, 0)
		while x >= 0x80:
			out.append((x & 0x7F) | 0x80)
			x >>= 7
		out.append(x)
	return out


## Exactly `count` values from `bytes` (nothing left over), or null when malformed (truncated, too
## long, a value beyond 31 bits, trailing bytes).
static func unpack_uints(bytes: PackedByteArray, count: int) -> Variant:
	if count < 0 or bytes.size() > count * 5:
		return null
	var out := PackedInt32Array()
	out.resize(count)
	var i := 0
	for n in count:
		var x := 0
		var shift := 0
		while true:
			if i >= bytes.size() or shift > 28:
				return null
			var b: int = bytes[i]
			i += 1
			x |= (b & 0x7F) << shift
			if b < 0x80:
				break
			shift += 7
		if x > MAX_VALUE:
			return null
		out[n] = x
	return out if i == bytes.size() else null
