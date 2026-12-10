extends GameSystem
## CycleResults (autoload, PBZ-068; GAME.md §3 steps 9-10, §15 "Final scoreboard", BALANCE.md
## §10.3, SES-07; match.md "Cycle results"): the finalized result of the last completed cycle and
## the session's extended totals, kept by the host, replicated to every client and recovered through
## reconnection, host transfer and host migration (StateSync section "cycle_results").
##
## Host: when the cycle's last map is settled (ScoreLedger.round_settled for the round whose
## round_in_cycle is the last of MatchPhases' maps, outside endless play), the cycle is finalized
## once, keyed by that round's serial:
##   - every player's cycle statistics (ScoreLedger.STATS cycle values) and team at that moment, for
##     the roster's players (away, reserved ones included) and everyone with a ledger row;
##   - in team play each team's map wins and cycle points (teams with points or members);
##   - the winners by ScoreLedger.cycle_winners: most map wins, then most cycle points, an exact tie
##     on both shared (no sudden death).
## The record never changes afterwards: a player leaving during the cycle results keeps its line and
## the winners stay; it remains until the next cycle is finalized (PBZ-069 continuation), so a
## finalized cycle is never altered by later play. The session totals add each finalized cycle
## (per player: cycles finalized, cycles won, map wins, points; per team: cycles won, map wins,
## points) and are shown separately from the cycle. A match launch resets both (no progression
## outside the active session). A new host whose replica holds the last map settled but not
## finalized finalizes it, once.
##
## Order (`order()`, `team_order()`): most map wins, then most points; an exact tie on both shares
## the placement (`placement()`, `team_placement()`); within a tie, by name (display only).
##
## Replication (GameSystem, reliable, at once): {h PackedInt64Array [serial, finalized cycles, cycle
## index, last round serial, by (-1 none, 0 wins, 1 points, 2 shared), team play 0/1, record teams,
## total teams], u PackedStringArray users, r PackedInt32Array (indices in u of the record's
## players), s PackedByteArray (LEB128 per record player: team + 1, then the ScoreLedger.STATS cycle
## values), w PackedInt32Array (winners: team ids in team play, user indices otherwise), t
## PackedByteArray (LEB128 [team, map wins, points] per record team; team play only), x
## PackedByteArray (LEB128 per user in u: cycles, cycles won, map wins, points), y PackedByteArray
## (LEB128 [team, cycles won, map wins, points] per team with totals)}. A new host keeps its own
## replica unless the capture is newer.

## Host: the cycle with index `cycle_index` was finalized.
signal cycle_finalized(cycle_index: int)

const SECTION := "cycle_results"
const MAX_TRACKED := Product.HARD_MAX_PLAYERS
const RECORD := 1 + ScoreLedger.STATS  # team + 1, then the cycle values
const TOTALS := 4  # cycles finalized, cycles won, map wins, points
const TEAM_TOTALS := 3  # cycles won, map wins, points
const BY_NAMES: Array[String] = ["wins", "points", "shared"]
const MAX_VALUE := ScoreLedger.MAX_VALUE
const MAX_SERIAL := 1 << 40
const DEPARTED := "Departed player"

var serial := 0
## Cycles finalized in this match.
var finalized := 0
## The last finalized cycle: its index (GameState cycle), its last round's serial, how the winners
## were decided (BY_NAMES index, -1 none) and whether it was a team match.
var cycle := -1
var last_round := 0
var by := -1
var team_play := false
## The last finalized cycle: user -> PackedInt32Array RECORD; team -> PackedInt32Array [map wins,
## points]; winners (team ids in team play, user ids otherwise, sorted).
var rows: Dictionary = {}
var teams: Dictionary = {}
var winners: Array = []
## The session's totals: user -> PackedInt32Array TOTALS; team -> PackedInt32Array TEAM_TOTALS.
var totals: Dictionary = {}
var team_totals: Dictionary = {}
var stats := {finalized = 0, duplicates = 0, late = 0, takeovers = 0}


func _ready() -> void:
	super._ready()
	ScoreLedger.round_settled.connect(func(_round_id: int) -> void: _finalize_if_due())
	Session.state_changed.connect(func(state: Session.State) -> void:
		if state == Session.State.STARTING and Session.is_host:
			host_reset()  # a match launch: no results carried into a new match
	)
	Session.host_changed.connect(func(_user_id: String) -> void:
		if not Session.is_host:
			serial = 0  # follow the new host's publications from the first one
	)


func _section_key() -> String:
	return SECTION


## After the ledger: a new host finalizes from the restored, settled ledger.
func _section_depends() -> Array:
	return ["session", "game_ids", "match_phases", "score_ledger"]


func _section_version() -> int:
	return 2  # PBZ-140: the record holds the ledger's loot statistic too (RECORD)


func _capture_state() -> Variant:
	var users := PackedStringArray(rows.keys())
	for user: String in totals:
		if not users.has(user):
			users.append(user)
	var record := PackedInt32Array()
	var values := PackedInt32Array()
	for user: String in rows:
		record.append(users.find(user))
		values.append_array(rows[user])
	var won := PackedInt32Array()
	for winner: Variant in winners:
		won.append(int(winner) if team_play else users.find(str(winner)))
	var team_values := PackedInt32Array()
	for team: int in teams:
		team_values.append(team)
		team_values.append_array(teams[team])
	var sums := PackedInt32Array()
	for user in users:
		sums.append_array(totals.get(user, PackedInt32Array([0, 0, 0, 0])))
	var team_sums := PackedInt32Array()
	for team: int in team_totals:
		team_sums.append(team)
		team_sums.append_array(team_totals[team])
	return {h = PackedInt64Array([serial, finalized, cycle, last_round, by, 1 if team_play else 0, teams.size(), team_totals.size()]), u = users,
		r = record, s = ScoreLedger.pack_uints(values), w = won, t = ScoreLedger.pack_uints(team_values), x = ScoreLedger.pack_uints(sums),
		y = ScoreLedger.pack_uints(team_sums)}


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "cycle results state is not a dictionary"
	var d := data as Dictionary
	if typeof(d.get("h")) != TYPE_PACKED_INT64_ARRAY or (d.h as PackedInt64Array).size() != 8:
		return "cycle results header malformed"
	var h: PackedInt64Array = d.h
	if h[0] < 0 or h[0] > MAX_SERIAL or h[1] < 0 or h[1] > GameIds.MAX_SERIAL or h[2] < -1 or h[2] > GameIds.MAX_SERIAL \
			or h[3] < 0 or h[3] > GameIds.MAX_SERIAL or h[4] < -1 or h[4] >= BY_NAMES.size() or h[5] < 0 or h[5] > 1 \
			or (h[1] == 0) != (h[3] == 0) or (h[1] == 0) != (h[4] == -1) or (h[1] == 0) != (h[2] == -1) \
			or h[6] < 0 or h[6] > GroupConfig.MAX_TEAMS or h[7] < 0 or h[7] > GroupConfig.MAX_TEAMS or (h[5] == 0 and h[6] != 0):
		return "cycle results header out of range"
	if typeof(d.get("u")) != TYPE_PACKED_STRING_ARRAY or (d.u as PackedStringArray).size() > MAX_TRACKED:
		return "cycle results users malformed"
	var users: PackedStringArray = d.u
	var seen := {}
	for user in users:
		if not Wire.is_user_id(user) or seen.has(user):
			return "cycle results user malformed"
		seen[user] = true
	if typeof(d.get("r")) != TYPE_PACKED_INT32_ARRAY or (d.r as PackedInt32Array).size() > users.size() \
			or (h[1] == 0 and not (d.r as PackedInt32Array).is_empty()):
		return "cycle results record malformed"
	var record_seen := {}
	for i: int in d.r as PackedInt32Array:
		if i < 0 or i >= users.size() or record_seen.has(i):
			return "cycle results record entry malformed"
		record_seen[i] = true
	if typeof(d.get("s")) != TYPE_PACKED_BYTE_ARRAY or ScoreLedger.unpack_uints(d.s, (d.r as PackedInt32Array).size() * RECORD) == null:
		return "cycle results values malformed"
	var team_play := h[5] == 1
	if typeof(d.get("w")) != TYPE_PACKED_INT32_ARRAY or (d.w as PackedInt32Array).size() > maxi(users.size(), GroupConfig.MAX_TEAMS):
		return "cycle results winners malformed"
	var winner_seen := {}
	for w: int in d.w as PackedInt32Array:
		var bad := (w < 0 or w >= GroupConfig.MAX_TEAMS) if team_play else not record_seen.has(w)
		if bad or winner_seen.has(w):
			return "cycle results winner malformed"
		winner_seen[w] = true
	for key: String in ["t", "y"]:
		var fields := 3 if key == "t" else 4
		if typeof(d.get(key)) != TYPE_PACKED_BYTE_ARRAY:
			return "cycle results teams malformed"
		var unpacked: Variant = ScoreLedger.unpack_uints(d[key], fields * int(h[6] if key == "t" else h[7]))
		if unpacked == null:
			return "cycle results teams malformed"
		var arr: PackedInt32Array = unpacked
		var team_seen := {}
		for i in range(0, arr.size(), fields):
			if arr[i] >= GroupConfig.MAX_TEAMS or team_seen.has(arr[i]):
				return "cycle results team entry malformed"
			team_seen[arr[i]] = true
	if typeof(d.get("x")) != TYPE_PACKED_BYTE_ARRAY or ScoreLedger.unpack_uints(d.x, users.size() * TOTALS) == null:
		return "cycle results totals malformed"
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	var h: PackedInt64Array = d.h
	if as_host:
		stats.takeovers += 1
		if int(h[0]) > serial:
			_adopt(d)
		serial = maxi(serial, int(h[0])) + 1
		_complete_takeover()
		return
	if int(h[0]) < serial and not adopting:  # PBZ-117: never the first replication of a new host connection (GameSystem.adopting)
		return  # a late message
	_adopt(d)


func _adopt(d: Dictionary) -> void:
	var h: PackedInt64Array = d.h
	serial = int(h[0])
	finalized = int(h[1])
	cycle = int(h[2])
	last_round = int(h[3])
	by = int(h[4])
	team_play = h[5] == 1
	var users: PackedStringArray = d.u
	var record: PackedInt32Array = d.r
	var values: PackedInt32Array = ScoreLedger.unpack_uints(d.s, record.size() * RECORD)
	rows.clear()
	for i in record.size():
		rows[users[record[i]]] = values.slice(i * RECORD, (i + 1) * RECORD)
	winners.clear()
	for w: int in d.w as PackedInt32Array:
		winners.append(w if team_play else users[w])
	teams.clear()
	var t: PackedInt32Array = ScoreLedger.unpack_uints(d.t, 3 * int(h[6]))
	for i in range(0, t.size(), 3):
		teams[t[i]] = t.slice(i + 1, i + 3)
	totals.clear()
	var sums: PackedInt32Array = ScoreLedger.unpack_uints(d.x, users.size() * TOTALS)
	for i in users.size():
		var row := sums.slice(i * TOTALS, (i + 1) * TOTALS)
		if row[0] > 0:
			totals[users[i]] = row
	team_totals.clear()
	var y: PackedInt32Array = ScoreLedger.unpack_uints(d.y, 4 * int(h[7]))
	for i in range(0, y.size(), 4):
		team_totals[y[i]] = y.slice(i + 1, i + 4)


func _reset_state() -> void:
	serial = 0
	_clear()


func _clear() -> void:
	finalized = 0
	cycle = -1
	last_round = 0
	by = -1
	team_play = false
	rows.clear()
	teams.clear()
	winners.clear()
	totals.clear()
	team_totals.clear()


# --- Host --------------------------------------------------------------------------------------

## Host: no finalized cycle and no totals (a match launch).
func host_reset() -> void:
	if not Session.is_host or (finalized == 0 and totals.is_empty()):
		return
	_clear()
	_changed()


## The settled round is the current cycle's last map (outside endless play).
func is_last_map() -> bool:
	return not MatchPhases.machine.endless and GameState.ids.round_in_cycle >= MatchPhases.machine.maps - 1


## Host: finalizes the cycle once its last map is settled (a settlement, or a new host's restore).
## True when it finalized now.
## New host (PBZ-113: once it is the host, after ScoreLedger's late settlement).
func _after_takeover() -> void:
	if _finalize_if_due():
		stats.late += 1  # the previous host settled the last map but its finalization never arrived
		publish()


func _finalize_if_due() -> bool:
	if not Session.is_host or not Session.is_in_session():
		return false
	if not ScoreLedger.is_frozen() or ScoreLedger.round_id != GameState.round_id() or ScoreLedger.cycle != GameState.ids.cycle \
			or not is_last_map():
		return false
	if last_round == ScoreLedger.round_id:
		stats.duplicates += 1
		return false
	host_finalize()
	return true


## Host: records the current cycle's final result and adds it to the session totals.
func host_finalize() -> void:
	var lead := ScoreLedger.cycle_winners()
	team_play = Groups.config.teams_enabled
	rows.clear()
	teams.clear()
	var users: Array[String] = []
	users.assign(ScoreLedger.rows.keys())
	for user: String in Session.roster:
		if not users.has(user):
			users.append(user)
	for user in users:
		var row := PackedInt32Array()
		row.resize(RECORD)
		row[0] = Groups.team_of(user) + 1 if team_play else 0
		for i in ScoreLedger.STATS:
			row[1 + i] = ScoreLedger.stat(user, i as ScoreLedger.Stat, true)
		rows[user] = row
	if team_play:
		for team: int in ScoreLedger.teams:
			teams[team] = PackedInt32Array([ScoreLedger.team_wins(team), ScoreLedger.team_points(team, true)])
		for user: String in Session.roster:
			var team := Groups.team_of(user)
			if team >= 0 and team < GroupConfig.MAX_TEAMS and not teams.has(team):
				teams[team] = PackedInt32Array([0, 0])
	winners = (lead.teams if team_play else lead.users).duplicate()
	by = BY_NAMES.find(str(lead.by))
	cycle = GameState.ids.cycle
	last_round = ScoreLedger.round_id
	finalized += 1
	for user: String in rows:
		var row: PackedInt32Array = rows[user]
		var sum: PackedInt32Array = totals.get(user, PackedInt32Array([0, 0, 0, 0]))
		sum[0] = mini(sum[0] + 1, MAX_VALUE)
		sum[1] = mini(sum[1] + (1 if is_winner(user) else 0), MAX_VALUE)
		sum[2] = mini(sum[2] + row[1 + ScoreLedger.Stat.MAP_WINS], MAX_VALUE)
		sum[3] = mini(sum[3] + row[1 + ScoreLedger.Stat.POINTS], MAX_VALUE)
		totals[user] = sum
	for team: int in teams:
		var team_row: PackedInt32Array = teams[team]
		var sum: PackedInt32Array = team_totals.get(team, PackedInt32Array([0, 0, 0]))
		sum[0] = mini(sum[0] + (1 if winners.has(team) else 0), MAX_VALUE)
		sum[1] = mini(sum[1] + team_row[0], MAX_VALUE)
		sum[2] = mini(sum[2] + team_row[1], MAX_VALUE)
		team_totals[team] = sum
	stats.finalized += 1
	AppLog.info("match", "Cycle %d finalized: %s." % [cycle + 1, result_text()])
	_changed()
	cycle_finalized.emit(cycle)


func _changed() -> void:
	serial = mini(serial + 1, MAX_SERIAL)
	state_changed.emit()
	Session.mark_session_dirty()
	_flush()


# --- Queries (every peer) ----------------------------------------------------------------------

## A cycle was finalized in this match.
func has_result() -> bool:
	return finalized > 0


## The current cycle's result is final (its last map settled): the cycle results.
func is_current() -> bool:
	return has_result() and cycle == GameState.ids.cycle


## A player's value in the finalized cycle (ScoreLedger.Stat), 0 when unknown.
func value(user: String, which: ScoreLedger.Stat) -> int:
	return int((rows[user] as PackedInt32Array)[1 + which]) if rows.has(user) else 0


## A player's team in the finalized cycle (-1: none, free-for-all).
func team_at_end(user: String) -> int:
	return int((rows[user] as PackedInt32Array)[0]) - 1 if rows.has(user) else -1


## A player won the finalized cycle (alone, shared, or as a member of a winning team at its end).
func is_winner(user: String) -> bool:
	return winners.has(team_at_end(user)) if team_play else winners.has(user)


## The finalized cycle's players, best first: most map wins, then most points (by name within an
## exact tie, which shares the placement).
func order() -> Array[String]:
	var users: Array[String] = []
	users.assign(rows.keys())
	users.sort_custom(func(a: String, b: String) -> bool:
		var ka := _key(a)
		var kb := _key(b)
		return ka[0] > kb[0] or (ka[0] == kb[0] and (ka[1] > kb[1] or (ka[1] == kb[1] and name_of(a) < name_of(b))))
	)
	return users


func team_order() -> Array[int]:
	var out: Array[int] = []
	out.assign(teams.keys())
	out.sort_custom(func(a: int, b: int) -> bool:
		var ra: PackedInt32Array = teams[a]
		var rb: PackedInt32Array = teams[b]
		return ra[0] > rb[0] or (ra[0] == rb[0] and (ra[1] > rb[1] or (ra[1] == rb[1] and a < b)))
	)
	return out


## 1-based placement in the finalized cycle; an exact tie on map wins and points shares it; 0 unknown.
func placement(user: String) -> int:
	if not rows.has(user):
		return 0
	var mine := _key(user)
	var better := 0
	for other: String in rows:
		var theirs := _key(other)
		if theirs[0] > mine[0] or (theirs[0] == mine[0] and theirs[1] > mine[1]):
			better += 1
	return better + 1


func team_placement(team: int) -> int:
	if not teams.has(team):
		return 0
	var mine: PackedInt32Array = teams[team]
	var better := 0
	for other: int in teams:
		var theirs: PackedInt32Array = teams[other]
		if theirs[0] > mine[0] or (theirs[0] == mine[0] and theirs[1] > mine[1]):
			better += 1
	return better + 1


func _key(user: String) -> Array:
	return [value(user, ScoreLedger.Stat.MAP_WINS), value(user, ScoreLedger.Stat.POINTS)]


## The roster name, or DEPARTED for a player who has left.
func name_of(user: String) -> String:
	return str(Session.roster[user].get("name", user)) if Session.roster.has(user) else DEPARTED


## "Blue Team wins the cycle with 6 map wins", "Ann wins the cycle on points (4 map wins, 120
## points)", "Shared victory: Ann and Bob (4 map wins, 120 points)", "" before a finalized cycle.
func result_text() -> String:
	if not has_result() or winners.is_empty():
		return "" if not has_result() else "No cycle winner"
	var names := PackedStringArray()
	var wins := 0
	var points := 0
	for winner: Variant in winners:
		if team_play:
			names.append(Groups.team_name(int(winner)))
			var team_row: PackedInt32Array = teams.get(int(winner), PackedInt32Array([0, 0]))
			wins = team_row[0]
			points = team_row[1]
		else:
			names.append(name_of(str(winner)))
			wins = value(str(winner), ScoreLedger.Stat.MAP_WINS)
			points = value(str(winner), ScoreLedger.Stat.POINTS)
	var who := " and ".join(names)
	match by:
		0:
			return "%s wins the cycle with %d map win%s" % [who, wins, "" if wins == 1 else "s"]
		1:
			return "%s wins the cycle on points (%s, %d points)" % [who, map_wins_text(wins), points]
	return "Shared victory: %s (%s, %d points)" % [who, map_wins_text(wins), points]


## The cycle standings text during the cycle results (HudStatus; the final results screen,
## PBZ-140, shows the full record), "" otherwise: the result,
## up to eight placements, this player's line and, after more than one cycle, the session totals.
func hud_text() -> String:
	if MatchPhases.phase() != PhaseMachine.Phase.CYCLE_RESULTS or not is_current():
		return ""
	var lines := PackedStringArray(["Cycle %d complete · %s" % [cycle + 1, result_text()]])
	if team_play:
		for team in team_order():
			var team_row: PackedInt32Array = teams[team]
			lines.append("%d. %s · %s · %d points" % [team_placement(team), Groups.team_name(team), map_wins_text(team_row[0]), team_row[1]])
	else:
		for user in order():
			lines.append("%d. %s · %s · %d points" % [placement(user), name_of(user), map_wins_text(value(user, ScoreLedger.Stat.MAP_WINS)),
				value(user, ScoreLedger.Stat.POINTS)])
	var me := Session.local_user_id()
	if rows.has(me):
		lines.append("You: %s · %d points · %d kills · %d headshots" % [map_wins_text(value(me, ScoreLedger.Stat.MAP_WINS)),
			value(me, ScoreLedger.Stat.POINTS), value(me, ScoreLedger.Stat.KILLS), value(me, ScoreLedger.Stat.HEADSHOTS)])
	if finalized > 1 and totals.has(me):
		var sum: PackedInt32Array = totals[me]
		lines.append("Session (%d cycles): %d won · %s · %d points" % [finalized, sum[1], map_wins_text(sum[2]), sum[3]])
	return "\n".join(lines)


## "1 map win", "4 map wins".
static func map_wins_text(count: int) -> String:
	return "%d map win%s" % [count, "" if count == 1 else "s"]


## "cycles 1 · cycle 1: Ann wins the cycle … · by wins · 3 players" for F3.
func describe() -> String:
	if not has_result():
		return "no finalized cycle"
	return "cycles %d · cycle %d (round serial %d): %s · %d players%s · late %d, duplicates %d" % [finalized, cycle + 1, last_round,
		result_text(), rows.size(), ", %d teams" % teams.size() if team_play else "", stats.late, stats.duplicates]
