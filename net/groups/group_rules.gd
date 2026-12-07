class_name GroupRules
extends RefCounted
## Pure team, party and colour rules on plain data (docs/features/groups.md "Rules"; unit test
## test_group_rules). The host (Groups) applies them; clients use them only to pre-check requests.
##
## Data shapes:
##   players: Array[String] of user ids present in the session (connected or reserved), join order
##   teams:   user_id -> team index (-1 or missing = no team)
##   colors:  user_id -> palette index (-1 or missing = none)
##   parties: party_id (int) -> {leader: String, members: Array[String]} (members in joining order)


# --- Teams --------------------------------------------------------------------------------------

static func team_of(teams: Dictionary, user_id: String) -> int:
	return int(teams.get(user_id, -1))


static func team_size(teams: Dictionary, players: Array, team: int) -> int:
	var n := 0
	for user_id: String in players:
		if team_of(teams, user_id) == team:
			n += 1
	return n


## Places on a team: its configured capacity (0 = none) never above the lobby capacity.
static func team_capacity(cfg: GroupConfig, team: int, lobby_capacity: int) -> int:
	if team < 0 or team >= cfg.team_count:
		return 0
	var cap := cfg.team_capacities[team] if team < cfg.team_capacities.size() else 0
	return mini(cap, lobby_capacity) if cap > 0 else lobby_capacity


static func team_has_space(cfg: GroupConfig, teams: Dictionary, players: Array, team: int, lobby_capacity: int, except_user := "") -> bool:
	var n := team_size(teams, players, team)
	if except_user != "" and team_of(teams, except_user) == team:
		n -= 1
	return n < team_capacity(cfg, team, lobby_capacity)


## Team sizes after moving user_id to target (-1 = no team).
static func sizes_after(cfg: GroupConfig, teams: Dictionary, players: Array, user_id: String, target: int) -> PackedInt32Array:
	var sizes := PackedInt32Array()
	sizes.resize(cfg.team_count)
	for other: String in players:
		var t := target if other == user_id else team_of(teams, other)
		if t >= 0 and t < cfg.team_count:
			sizes[t] += 1
	return sizes


static func spread(sizes: PackedInt32Array) -> int:
	if sizes.is_empty():
		return 0
	var lo := sizes[0]
	var hi := sizes[0]
	for n in sizes:
		lo = mini(lo, n)
		hi = maxi(hi, n)
	return hi - lo


## With balancing on, a move is allowed when the team sizes then differ by at most one, or when it
## does not make them less even.
static func move_keeps_balance(cfg: GroupConfig, teams: Dictionary, players: Array, user_id: String, target: int) -> bool:
	if not cfg.auto_balance or cfg.team_count < 2:
		return true
	var after := spread(sizes_after(cfg, teams, players, user_id, target))
	return after <= 1 or after <= spread(sizes_after(cfg, teams, players, user_id, team_of(teams, user_id)))


## Problem text for user_id joining target, "" when allowed (capacity and balance).
static func team_change_problem(cfg: GroupConfig, teams: Dictionary, players: Array, user_id: String, target: int, lobby_capacity: int) -> String:
	if not cfg.teams_enabled:
		return "Teams are not used in this game."
	if target < -1 or target >= cfg.team_count:
		return "That team does not exist."
	if target == team_of(teams, user_id):
		return ""
	if target >= 0 and not team_has_space(cfg, teams, players, target, lobby_capacity, user_id):
		return "%s is full." % cfg.team_names[target]
	if target >= 0 and not move_keeps_balance(cfg, teams, players, user_id, target):
		return "Teams must stay balanced; %s has more players." % cfg.team_names[target]
	return ""


## The team most of user_id's party is on, when it has room for user_id and balance allows it;
## -1 otherwise (no party, no team-mates on a team, or no room).
static func party_team(cfg: GroupConfig, teams: Dictionary, players: Array, parties: Dictionary, user_id: String, lobby_capacity: int) -> int:
	var party := party_of(parties, user_id)
	if party == 0 or not cfg.teams_enabled:
		return -1
	var counts := {}
	for mate: String in parties[party].members:
		var t := team_of(teams, mate)
		if mate != user_id and t >= 0 and t < cfg.team_count:
			counts[t] = int(counts.get(t, 0)) + 1
	var best := -1
	for t: int in counts:
		if best < 0 or counts[t] > counts[best] or (counts[t] == counts[best] and t < best):
			best = t
	if best >= 0 and team_has_space(cfg, teams, players, best, lobby_capacity, user_id) and move_keeps_balance(cfg, teams, players, user_id, best):
		return best
	return -1


## Automatic team for user_id: its party's team (party_team), otherwise the smallest team with
## room (lowest index first). -1 when no team has room.
static func auto_team(cfg: GroupConfig, teams: Dictionary, players: Array, parties: Dictionary, user_id: String, lobby_capacity: int) -> int:
	if not cfg.teams_enabled:
		return -1
	var with_party := party_team(cfg, teams, players, parties, user_id, lobby_capacity)
	if with_party >= 0:
		return with_party
	var choice := -1
	for t in cfg.team_count:
		if not team_has_space(cfg, teams, players, t, lobby_capacity, user_id):
			continue
		if choice < 0 or team_size(teams, players, t) < team_size(teams, players, choice):
			choice = t
	return choice


## Balanced team assignment: unassigned players are placed first (auto_team), then players move
## from the largest to the smallest team until sizes differ by at most one. Whole parties move
## when that helps; a party is split only when nothing else can even the teams. Earlier joiners
## keep their team (the latest joiner moves first). Returns a new user_id -> team dictionary.
static func balanced(cfg: GroupConfig, teams: Dictionary, players: Array, parties: Dictionary, lobby_capacity: int) -> Dictionary:
	var result := teams.duplicate()
	if not cfg.teams_enabled:
		return result
	for user_id: String in players:
		if team_of(result, user_id) < 0:
			result[user_id] = auto_team(cfg, result, players, parties, user_id, lobby_capacity)
	if cfg.team_count < 2:
		return result
	for guard in 32:
		var sizes := sizes_after(cfg, result, players, "", -1)
		var big := 0
		var small := -1
		for t in cfg.team_count:
			if sizes[t] > sizes[big]:
				big = t
		for t in cfg.team_count:
			if t != big and team_has_space(cfg, result, players, t, lobby_capacity) and (small < 0 or sizes[t] < sizes[small]):
				small = t
		if small < 0 or sizes[big] - sizes[small] <= 1:
			break
		var gap := sizes[big] - sizes[small]
		var room := team_capacity(cfg, small, lobby_capacity) - sizes[small]
		var unit := _unit_to_move(result, players, parties, big, gap, room)
		if unit.is_empty():
			break
		for user_id: String in unit:
			result[user_id] = small
	return result


## Players to move from team `from`: a solo player, else a whole party smaller than the gap that
## fits, else the latest member of a party (split). Latest joiners first.
static func _unit_to_move(teams: Dictionary, players: Array, parties: Dictionary, from: int, gap: int, room: int) -> Array:
	var on_team: Array = []
	for user_id: String in players:
		if team_of(teams, user_id) == from:
			on_team.append(user_id)
	on_team.reverse()
	for user_id: String in on_team:
		if party_of(parties, user_id) == 0 or _party_mates_on(teams, parties, user_id, from).is_empty():
			return [user_id]
	for user_id: String in on_team:
		var unit: Array = [user_id]
		unit.append_array(_party_mates_on(teams, parties, user_id, from))
		if unit.size() < gap and unit.size() <= room:
			return unit
	return [on_team[0]] if not on_team.is_empty() else []


static func _party_mates_on(teams: Dictionary, parties: Dictionary, user_id: String, team: int) -> Array:
	var mates: Array = []
	var party := party_of(parties, user_id)
	if party > 0:
		for mate: String in parties[party].members:
			if mate != user_id and team_of(teams, mate) == team:
				mates.append(mate)
	return mates


# --- Parties ------------------------------------------------------------------------------------

static func party_of(parties: Dictionary, user_id: String) -> int:
	for id: int in parties:
		if (parties[id].members as Array).has(user_id):
			return id
	return 0


## Lowest unused party id (1..255).
static func free_party_id(parties: Dictionary) -> int:
	for id in range(1, 256):
		if not parties.has(id):
			return id
	return 0


## Next leader after `leaving` (the earliest remaining member that is connected, else the
## earliest remaining member); "" when nobody remains.
static func next_leader(members: Array, leaving: String, connected: Callable) -> String:
	var fallback := ""
	for user_id: String in members:
		if user_id == leaving:
			continue
		if connected.call(user_id):
			return user_id
		if fallback == "":
			fallback = user_id
	return fallback


# --- Colours ------------------------------------------------------------------------------------

## Colour for a player: the preferred one when allowed, else the first colour nobody else uses,
## else (more players than colours) a repeat by join position. -1 without a palette.
static func free_color(cfg: GroupConfig, colors: Dictionary, players: Array, user_id: String, palette_size: int, preferred := -1) -> int:
	if palette_size <= 0:
		return -1
	if preferred >= 0 and color_problem(cfg, colors, players, user_id, preferred, palette_size) == "":
		return preferred
	var used := {}
	for other: String in players:
		if other != user_id:
			used[int(colors.get(other, -1))] = true
	for i in palette_size:
		if not used.has(i):
			return i
	return posmod(maxi(0, players.find(user_id)), palette_size)


static func color_problem(cfg: GroupConfig, colors: Dictionary, players: Array, user_id: String, index: int, palette_size: int) -> String:
	if index < 0 or index >= palette_size:
		return "That colour does not exist."
	if not cfg.allow_duplicate_colors:
		for other: String in players:
			if other != user_id and int(colors.get(other, -1)) == index:
				return "Another player already uses that colour."
	return ""


## Palette index shown on the character: the team colour when team colours apply and the player
## has a team, else the player's own colour in selectable/automatic mode, else -1 (neutral look).
static func effective_color(cfg: GroupConfig, teams: Dictionary, colors: Dictionary, user_id: String) -> int:
	var team := team_of(teams, user_id)
	if cfg.team_colors_apply() and team >= 0 and team < cfg.team_colors.size():
		return cfg.team_colors[team]
	if cfg.individual_colors():
		return int(colors.get(user_id, -1))
	return -1
