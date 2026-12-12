extends Node
## Groups (autoload): lobby parties, teams and player skin colours (docs/features/groups.md).
##
## Host-authoritative like Session: clients send requests (_rpc_request, mapped to the sender's
## roster identity, never trusted for "who"), the host validates them with GroupRules and the
## configuration, changes the tables and sends the whole state to every client (_rpc_state, one
## compact packet well under the 1170-byte EOS limit). The host's configuration reaches each client
## once (_rpc_config). The "groups" section of the session snapshot carries the state through late
## joining, reconnection, host transfer and host migration (recovery.md "State registry").
##
## Tables are keyed by stable user_id; reserved (away) players keep their team, colour and party.
## Membership changes in the lobby (players are made unready by a team change). PBZ-073 (GAME.md
## §14, BALANCE.md §10.2): in a running match a player may switch its own team and the host may
## assign one (Tab panel); parties and colours stay lobby-only. A switch changes only the
## relationship: colour, nameplate, friendly fire, shared-income recipients and future scoring follow
## the new team at once; nothing else of the player changes (groups.md "Team switching in a
## match"). Late joiners get an automatic team. Voice never depends on these groups.
##
## Disable: teams/enabled, parties/enabled, appearance/color_mode (GroupConfig). Game code reads
## team_of(), party_of(), are_teammates(), skin_color() and listens to `changed`.

signal changed
## Host and clients: PBZ-073, a player's team changed in a running match (`previous` -1 = none).
signal team_switched(user_id: String, previous: int, team: int)

enum Op { SET_TEAM, SET_COLOR, CREATE_PARTY, INVITE, RESPOND, LEAVE_PARTY, REMOVE_MEMBER, ASSIGN_TEAM, BALANCE }

const SECTION_VERSION := 1
const MAX_INVITES := 16
const LOBBY_ONLY := "Teams, parties and colours can only change in the lobby."
## PBZ-073: in a running match only team changes; at most one per player per this many ms (a switch
## resets nothing, so the limit only bounds traffic and chat notices).
const MATCH_SWITCH_INTERVAL_MS := 1000
## PBZ-118 (NET-11): a player's team, colour and party requests (each accepted one is broadcast).
const REQUESTS_PER_SECOND := 4.0
const REQUEST_BURST := 8.0
const MATCH_PARTIES_ONLY_LOBBY := "Parties and colours can only change in the lobby."
const SWITCH_NOT_NOW := "Teams can change once the match is running."
const SWITCH_WAIT := "Wait a moment before switching teams again."

## Effective configuration: the host's once received, otherwise this build's (GroupConfig).
var config: GroupConfig = GroupConfig.from_project()
## user_id -> team index (-1 = none).
var teams: Dictionary = {}
## user_id -> chosen or assigned palette index (-1 = none).
var colors: Dictionary = {}
## party_id -> {leader: String, members: Array} (members in joining order).
var parties: Dictionary = {}
## Pending invitations: {party, target, from, expires_msec}.
var invites: Array[Dictionary] = []

var _known: Dictionary = {}  # host: user_id -> away flag last seen (reconciliation with the roster)
var _sent_peers: Dictionary = {}  # host: peer_id -> true once config and state were sent
var _flush_queued := false
var _preference_sent := false
## Host, PBZ-073: in-match switches accepted and refused (F3 "Teams:").
var stats := {match_switches = 0, switch_refused = 0}
var _last_switch: Dictionary = {}  # host: user_id -> ticks of its last accepted in-match switch
var _requested_color := -1  # colour asked for, saved as the preference once the host applied it  # client: the saved colour preference was requested this session


func _ready() -> void:
	Session.roster_changed.connect(_on_roster)
	Session.player_sync_requested.connect(_on_player_sync_requested)
	Session.state_changed.connect(_on_state)
	Session.host_changed.connect(_on_host_changed)
	StateSync.registry.register("groups", SECTION_VERSION, _capture_section, _restore_section,
		{scope = StateRegistry.Scope.SESSION, depends_on = ["session"], validate = validate_section})
	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.timeout.connect(_tick)
	add_child(timer)
	timer.start()


# --- Queries (every peer) -----------------------------------------------------------------------

## Present players (connected and reserved) in join order.
func players() -> Array:
	var out: Array = []
	for entry in Session.roster_list():
		out.append(str(entry.user_id))
	return out


func lobby_capacity() -> int:
	return clampi(int(Session.lobby.get("capacity", Product.max_players())), 1, Product.HARD_MAX_PLAYERS)


func connected(user_id: String) -> bool:
	return Session.roster.has(user_id) and not Session.is_away(user_id)


func palette() -> SkinPalette:
	return SkinPalette.configured()


func team_of(user_id: String) -> int:
	return GroupRules.team_of(teams, user_id) if config.teams_enabled else -1


func team_name(team: int) -> String:
	return config.team_names[team] if team >= 0 and team < config.team_names.size() else "No team"


func team_members(team: int) -> Array:
	return players().filter(func(u: String) -> bool: return team_of(u) == team)


func team_capacity(team: int) -> int:
	return GroupRules.team_capacity(config, team, lobby_capacity())


## Both players are on the same team (false when teams are off or either has none).
func are_teammates(a: String, b: String) -> bool:
	var team := team_of(a)
	return team >= 0 and team == team_of(b)


func party_of(user_id: String) -> int:
	return GroupRules.party_of(parties, user_id) if config.parties_enabled else 0


func party_leader(party_id: int) -> String:
	return str(parties.get(party_id, {}).get("leader", ""))


func party_members(party_id: int) -> Array:
	return (parties.get(party_id, {}).get("members", []) as Array).duplicate()


func is_party_leader(user_id: String) -> bool:
	var party := party_of(user_id)
	return party > 0 and party_leader(party) == user_id


## Invitations to user_id: [{party, from, remaining_sec}].
func invites_for(user_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var now := Time.get_ticks_msec()
	for inv in invites:
		if inv.target == user_id:
			out.append({party = inv.party, from = inv.from, remaining_sec = maxf(0.0, (int(inv.expires_msec) - now) / 1000.0)})
	return out


## Users invited to party_id and not answered yet.
func invited_to(party_id: int) -> Array:
	var out: Array = []
	for inv in invites:
		if inv.party == party_id:
			out.append(inv.target)
	return out


## The player's own colour (chosen or assigned), -1 when none.
func color_of(user_id: String) -> int:
	return int(colors.get(user_id, -1))


## Palette index shown on the character (team colour when it applies), -1 = neutral appearance.
func skin_color_index(user_id: String) -> int:
	return GroupRules.effective_color(config, teams if config.teams_enabled else {}, colors, user_id)


## Colour of the character model, or null for the neutral appearance (GroupConfig.color_mode).
func skin_color(user_id: String) -> Variant:
	var index := skin_color_index(user_id)
	return palette().color_at(index) if palette().is_valid_index(index) else null


## Grayscale text for the interface, e.g. "Blue" or "Red (team colour)"; "" without colours.
func color_label(user_id: String) -> String:
	var index := skin_color_index(user_id)
	if not palette().is_valid_index(index):
		return ""
	var by_team := config.team_colors_apply() and team_of(user_id) >= 0
	return palette().color_name(index) + (" (team colour)" if by_team else "")


func display_name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", "A player"))


## Why the player cannot be ready ("" = can): with teams, a player needs a team first.
func ready_problem(user_id: String) -> String:
	if config.teams_enabled and team_of(user_id) < 0:
		return "Choose a team before you are ready."
	return ""


## Why the match cannot start ("" = it can): every connected player needs a team (unless
## balancing will place them) and no team may be above its capacity.
func start_problem() -> String:
	if not config.teams_enabled:
		return ""
	var list := players()
	for user_id: String in list:
		if connected(user_id) and team_of(user_id) < 0 and not config.auto_balance:
			return "Everyone needs a team."
	for t in config.team_count:
		if GroupRules.team_size(teams, list, t) > team_capacity(t):
			return "%s has more players than places." % team_name(t)
	return ""


## A team the local player may pick now (UI pre-check; the host decides).
func team_problem_for(user_id: String, team: int) -> String:
	return GroupRules.team_change_problem(config, teams, players(), user_id, team, lobby_capacity())


func color_problem_for(user_id: String, index: int) -> String:
	return GroupRules.color_problem(config, colors, players(), user_id, index, palette().size())


# --- Chat channels (Session asks; text only, voice is never affected) ---------------------------

## Text channels this player can use now: always "global", plus "team" and "party" when enabled
## and the player has a team/party.
func chat_channels(user_id: String) -> Array[String]:
	var out: Array[String] = ["global"]
	if chat_problem(user_id, "team") == "":
		out.append("team")
	if chat_problem(user_id, "party") == "":
		out.append("party")
	return out


func chat_problem(user_id: String, channel: String) -> String:
	match channel:
		"global":
			return ""
		"team":
			if not config.teams_enabled or not config.team_chat:
				return "Team chat is not available."
			return "" if team_of(user_id) >= 0 else "You are not on a team."
		"party":
			if not config.parties_enabled or not config.party_chat:
				return "Party chat is not available."
			return "" if party_of(user_id) > 0 else "You are not in a party."
	return "Unknown chat channel."


## Connected players who receive a message of user_id on channel (the sender included).
func chat_recipients(user_id: String, channel: String) -> Array[String]:
	var out: Array[String] = []
	for other: String in players():
		if not connected(other):
			continue
		match channel:
			"team":
				if are_teammates(user_id, other):
					out.append(other)
			"party":
				if party_of(user_id) > 0 and party_of(other) == party_of(user_id):
					out.append(other)
			_:
				out.append(other)
	return out


# --- Requests (local player; the host validates) ------------------------------------------------

func request_team(team: int) -> String:
	return _send(Op.SET_TEAM, team, null)


## The chosen colour becomes the saved preference once the host has applied it (at once on the
## host; on a client when the host's state shows it, so a refused colour is never saved).
func request_color(index: int) -> String:
	var problem := _send(Op.SET_COLOR, index, null)
	if problem == "" and palette().is_valid_index(index):
		_requested_color = index
		_save_confirmed_color()
	return problem


func _save_confirmed_color() -> void:
	if _requested_color >= 0 and color_of(Session.local_user_id()) == _requested_color:
		Settings.set_value("player", "skin_color", palette().color_name(_requested_color))
		_requested_color = -1


func create_party() -> String:
	return _send(Op.CREATE_PARTY, null, null)


func invite(target: String) -> String:
	return _send(Op.INVITE, target, null)


func respond_invite(party_id: int, accept: bool) -> String:
	return _send(Op.RESPOND, party_id, accept)


func leave_party() -> String:
	return _send(Op.LEAVE_PARTY, null, null)


func remove_from_party(target: String) -> String:
	return _send(Op.REMOVE_MEMBER, target, null)


## Host only: put a player on a team (team capacity applies, balancing does not).
func assign_team(target: String, team: int) -> String:
	if not Session.is_host:
		return "Only the host can assign teams."
	return _send(Op.ASSIGN_TEAM, target, team)


## Host only: even out the teams now (parties stay together where possible).
func balance_teams() -> String:
	if not Session.is_host:
		return "Only the host can balance teams."
	return _send(Op.BALANCE, null, null)


## Host: returns the refusal text; client: "" once sent (a refusal arrives as a chat notice).
func _send(op: Op, a: Variant, b: Variant) -> String:
	if not Session.is_in_session():
		return "Not in a session."
	if Session.is_host:
		return _host_request(Session.local_user_id(), op, a, b)
	if not Session.link_up():
		return "Not connected to the host."
	_rpc_request.rpc_id(1, op, a, b)
	return ""


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request(op: Variant, a: Variant, b: Variant) -> void:
	if not Session.is_host:
		return
	var user_id := Session.user_for_peer(multiplayer.get_remote_sender_id())
	if user_id == "" or typeof(op) != TYPE_INT or not Session.requests.allow(user_id, "groups", REQUESTS_PER_SECOND, REQUEST_BURST):
		return
	var problem := _host_request(user_id, int(op), a, b)
	if problem != "":
		Session.notice(user_id, problem)


# --- Host rules -----------------------------------------------------------------------------------

static func _int(v: Variant) -> int:
	return int(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else -999


static func _str(v: Variant) -> String:
	return str(v) if typeof(v) in [TYPE_STRING, TYPE_STRING_NAME] else ""


## Applies one request of user_id on the host. Returns the refusal text, "" when accepted.
func _host_request(user_id: String, op: int, a: Variant, b: Variant) -> String:
	if not Session.is_host or not connected(user_id):
		return ""
	if Session.state != Session.State.LOBBY:
		# PBZ-073: in a match only team changes, through the same rules as in the lobby.
		var team_op := op == Op.SET_TEAM or op == Op.ASSIGN_TEAM
		var problem := _match_problem(op, user_id if op == Op.SET_TEAM else _str(a))
		if problem == "" and team_op:
			problem = _host_set_team(user_id, _int(a)) if op == Op.SET_TEAM else _host_assign(user_id, _str(a), _int(b))
			if problem == "":
				return ""
		if team_op:
			stats.switch_refused += 1
		return problem
	match op:
		Op.SET_TEAM:
			return _host_set_team(user_id, _int(a))
		Op.SET_COLOR:
			return _host_set_color(user_id, _int(a))
		Op.CREATE_PARTY:
			return _host_create_party(user_id)
		Op.INVITE:
			return _host_invite(user_id, _str(a))
		Op.RESPOND:
			return _host_respond(user_id, _int(a), b == true)
		Op.LEAVE_PARTY:
			return _host_leave_party(user_id)
		Op.REMOVE_MEMBER:
			return _host_remove_member(user_id, _str(a))
		Op.ASSIGN_TEAM:
			return _host_assign(user_id, _str(a), _int(b))
		Op.BALANCE:
			return _host_balance(user_id)
	return "Unknown request."


## PBZ-073: whether `op` (moving `mover`) may run in a match: team changes only, while the match
## runs (not while it starts, loads or a recovery holds it), one per player per interval.
func _match_problem(op: int, mover: String) -> String:
	if op != Op.SET_TEAM and op != Op.ASSIGN_TEAM:
		return MATCH_PARTIES_ONLY_LOBBY if Session.state == Session.State.ACTIVE else LOBBY_ONLY
	if Session.state != Session.State.ACTIVE or Session.is_frozen():
		return SWITCH_NOT_NOW
	if _last_switch.has(mover) and Time.get_ticks_msec() - int(_last_switch[mover]) < MATCH_SWITCH_INTERVAL_MS:
		return SWITCH_WAIT
	return ""


func _host_set_team(user_id: String, team: int) -> String:
	if not config.teams_enabled:
		return "Teams are not used in this game."
	if not config.manual_selection:
		return "Teams are assigned for you."
	if team < 0:
		return "Choose a team."
	var problem := GroupRules.team_change_problem(config, teams, players(), user_id, team, lobby_capacity())
	if problem != "":
		return problem
	_move_to_team(user_id, team)
	return ""


func _move_to_team(user_id: String, team: int) -> void:
	var previous := GroupRules.team_of(teams, user_id)
	if previous == team:
		return
	teams[user_id] = team
	if Session.state == Session.State.LOBBY:
		Session.clear_ready(user_id)  # a team change makes the player unready
	elif Session.state == Session.State.ACTIVE and previous >= 0:
		# PBZ-073: a switch in the running match: only the relationship changes (no unready, no
		# respawn, refill or teleport); relationships update with `changed` below.
		_last_switch[user_id] = Time.get_ticks_msec()
		stats.match_switches += 1
		AppLog.info("groups", "A player switches from %s to %s during the match." % [team_name(previous), team_name(team)])
		Session.system_announce("%s switched to %s." % [display_name(user_id), team_name(team)])
		team_switched.emit(user_id, previous, team)
	_changed()


func _host_set_color(user_id: String, index: int) -> String:
	if not config.colors_selectable():
		return "Colours are assigned for you." if config.individual_colors() else "Colours are not used in this game."
	if config.team_colors_apply() and team_of(user_id) >= 0:
		return "Your team decides your colour."
	var problem := color_problem_for(user_id, index)
	if problem != "":
		return problem
	if color_of(user_id) != index:
		colors[user_id] = index
		_changed()
	return ""


func _host_create_party(user_id: String) -> String:
	if not config.parties_enabled:
		return "Parties are not used in this game."
	if party_of(user_id) > 0:
		return "Leave your party first."
	var id := GroupRules.free_party_id(parties)
	if id == 0:
		return "No more parties can be created."
	parties[id] = {leader = user_id, members = [user_id]}
	_changed()
	return ""


func _host_invite(user_id: String, target: String) -> String:
	if not config.parties_enabled:
		return "Parties are not used in this game."
	if target == user_id or not connected(target):
		return "That player cannot be invited."
	var id := party_of(user_id)
	if id > 0:
		if party_leader(id) != user_id:
			return "Only the party leader can invite players."
		if party_of(target) == id:
			return "%s is already in your party." % display_name(target)
		if invited_to(id).has(target):
			return "%s already has your invitation." % display_name(target)
		if party_members(id).size() + invited_to(id).size() >= config.party_max_size:
			return "Your party is full (%d players)." % config.party_max_size
	if invites.size() >= MAX_INVITES:
		return "Too many open invitations. Try again shortly."
	if id == 0:  # inviting without a party creates one (only once nothing else refuses)
		var problem := _host_create_party(user_id)
		if problem != "":
			return problem
		id = party_of(user_id)
	invites.append({party = id, target = target, from = user_id, expires_msec = Time.get_ticks_msec() + int(config.invite_timeout_sec * 1000.0)})
	Session.info(target, "%s invited you to a party." % display_name(user_id))
	_changed()
	return ""


func _host_respond(user_id: String, party_id: int, accept: bool) -> String:
	var index := -1
	for i in invites.size():
		if invites[i].party == party_id and invites[i].target == user_id:
			index = i
	if index < 0:
		return "That invitation is no longer valid."
	var inv: Dictionary = invites[index]
	invites.remove_at(index)
	if not accept:
		Session.info(str(inv.from), "%s declined your party invitation." % display_name(user_id))
		_changed()
		return ""
	if not parties.has(party_id):
		_changed()
		return "That party no longer exists."
	if party_members(party_id).size() >= config.party_max_size:
		_changed()
		return "That party is full."
	var old := party_of(user_id)
	if old > 0:
		_remove_from_party(user_id, old)
	(parties[party_id].members as Array).append(user_id)
	# Keep the party together: with automatic assignment, join the party's team when it has room.
	if config.teams_enabled and config.auto_assign:
		var team := GroupRules.party_team(config, teams, players(), parties, user_id, lobby_capacity())
		if team >= 0:
			_move_to_team(user_id, team)
	Session.info(party_leader(party_id), "%s joined your party." % display_name(user_id))
	_changed()
	return ""


func _host_leave_party(user_id: String) -> String:
	var id := party_of(user_id)
	if id == 0:
		return "You are not in a party."
	_remove_from_party(user_id, id)
	_changed()
	return ""


func _host_remove_member(user_id: String, target: String) -> String:
	var id := party_of(user_id)
	if id == 0 or party_leader(id) != user_id:
		return "Only the party leader can remove members."
	if target == user_id or party_of(target) != id:
		return "That player is not in your party."
	_remove_from_party(target, id)
	Session.info(target, "You were removed from the party.")
	_changed()
	return ""


func _host_assign(user_id: String, target: String, team: int) -> String:
	if user_id != Session.local_user_id():
		return "Only the host can assign teams."
	if not config.teams_enabled or not config.host_assignment:
		return "The host does not assign teams in this game."
	if not Session.roster.has(target):
		return "That player is not in the session."
	if team < 0 or team >= config.team_count:
		return "That team does not exist."
	if not GroupRules.team_has_space(config, teams, players(), team, lobby_capacity(), target):
		return "%s is full." % team_name(team)
	_move_to_team(target, team)
	return ""


func _host_balance(user_id: String) -> String:
	if user_id != Session.local_user_id():
		return "Only the host can balance teams."
	if not config.teams_enabled or not (config.host_assignment or config.auto_balance):
		return "The host does not balance teams in this game."
	_apply_balance()
	return ""


func _apply_balance() -> void:
	var balanced_config := config
	if not config.auto_balance:
		balanced_config = GroupConfig.from_wire(config.to_wire())
		balanced_config.auto_balance = true
	var result := GroupRules.balanced(balanced_config, teams, players(), parties, lobby_capacity())
	for user_id: String in result:
		if int(result[user_id]) != GroupRules.team_of(teams, user_id):
			_move_to_team(user_id, int(result[user_id]))


## Host, right before the match starts: automatic balancing (when enabled) places and evens out.
func prepare_start() -> void:
	if Session.is_host and config.teams_enabled and config.auto_balance:
		var result := GroupRules.balanced(config, teams, players(), parties, lobby_capacity())
		for user_id: String in result:
			if int(result[user_id]) != GroupRules.team_of(teams, user_id):
				teams[user_id] = int(result[user_id])  # no unready: the start is already decided
				_changed()


## Removes user_id from party_id; the leader role passes on, an empty party ends.
func _remove_from_party(user_id: String, party_id: int) -> void:
	if not parties.has(party_id):
		return
	var members: Array = parties[party_id].members
	members.erase(user_id)
	# Invitations this member sent end with its membership (groups.md "Rules").
	_cancel_invites(func(inv: Dictionary) -> bool: return inv.party == party_id and inv.from == user_id)
	if members.is_empty():
		parties.erase(party_id)
		_cancel_invites(func(inv: Dictionary) -> bool: return inv.party == party_id)
	elif parties[party_id].leader == user_id:
		_promote(party_id, user_id)


## The leader role passes to the earliest connected member (else the earliest member).
func _promote(party_id: int, leaving: String) -> void:
	var members: Array = parties[party_id].members
	var next := GroupRules.next_leader(members, leaving, connected)
	if next != "" and next != parties[party_id].leader:
		parties[party_id].leader = next
		Session.info(next, "You are now the party leader.")


func _cancel_invites(rule: Callable) -> void:
	var kept: Array[Dictionary] = []
	for inv in invites:
		if not rule.call(inv):
			kept.append(inv)
	invites = kept


func _changed() -> void:
	if Session.is_host:
		Session.mark_session_dirty()
		if not _flush_queued:
			_flush_queued = true
			_flush.call_deferred()
	changed.emit()


func _flush() -> void:
	_flush_queued = false
	if Session.is_host and Session.is_in_session() and Session.link_up():
		Session._rpc_clients(_rpc_state, encode_state())


# --- Roster and lifecycle -----------------------------------------------------------------------

func _on_roster() -> void:
	if not Session.is_in_session():
		return
	if Session.is_host:
		_host_reconcile()
	else:
		_send_preference()
	changed.emit()


## Host: brings the tables in line with the roster (new players get a colour and, when automatic,
## a team; reserved players hand on party leadership; departed players are removed) and sends the
## configuration and state to clients that have not received them yet.
func _host_reconcile() -> void:
	var present := players()
	var any := false
	for user_id: String in present:
		var away := Session.is_away(user_id)
		if not _known.has(user_id):
			_host_add_player(user_id)
			any = true
			if away:
				_host_player_away(user_id)
		elif away and not bool(_known[user_id]):
			_host_player_away(user_id)
			any = true
		_known[user_id] = away
	for user_id: String in _table_users():
		if not present.has(user_id):
			_host_remove_player(user_id)
			_known.erase(user_id)
			any = true
	_send_to_new_peers()
	if any:
		_changed()


## Every user named anywhere in the tables (also after a restore, before _known is rebuilt).
func _table_users() -> Array:
	var out: Array = _known.keys()
	for table: Dictionary in [teams, colors]:
		for user_id: String in table:
			if not out.has(user_id):
				out.append(user_id)
	for id: int in parties:
		for user_id: String in parties[id].members:
			if not out.has(user_id):
				out.append(user_id)
	for inv in invites:
		for user_id: String in [inv.target, inv.from]:
			if not out.has(user_id):
				out.append(user_id)
	return out


func _host_add_player(user_id: String) -> void:
	if config.individual_colors() and color_of(user_id) < 0:
		var preferred := _saved_color() if user_id == Session.local_user_id() else -1
		colors[user_id] = GroupRules.free_color(config, colors, players(), user_id, palette().size(), preferred)
	if config.teams_enabled and GroupRules.team_of(teams, user_id) < 0 and (config.auto_assign or Session.state != Session.State.LOBBY):
		teams[user_id] = GroupRules.auto_team(config, teams, players(), parties, user_id, lobby_capacity())
		if teams[user_id] < 0 and Session.state != Session.State.LOBBY:
			AppLog.warn("groups", "No team has room for a player joining the running match; the player has no team.")


func _host_player_away(user_id: String) -> void:
	_cancel_invites(func(inv: Dictionary) -> bool: return inv.target == user_id or inv.from == user_id)
	var id := GroupRules.party_of(parties, user_id)
	if id > 0 and parties[id].leader == user_id:
		_promote(id, user_id)


func _host_remove_player(user_id: String) -> void:
	teams.erase(user_id)
	colors.erase(user_id)
	_cancel_invites(func(inv: Dictionary) -> bool: return inv.target == user_id or inv.from == user_id)
	var id := GroupRules.party_of(parties, user_id)
	if id > 0:
		_remove_from_party(user_id, id)


func _on_player_sync_requested(peer_id: int) -> void:
	if Session.is_host:
		_sent_peers.erase(peer_id)
		_send_to_new_peers()


func _send_to_new_peers() -> void:
	var peers := multiplayer.get_peers() if Session.link_up() else PackedInt32Array()
	for peer_id: int in _sent_peers.keys():
		if not peers.has(peer_id):
			_sent_peers.erase(peer_id)
	var packet := {}
	for entry: Dictionary in Session.roster.values():
		var peer_id := int(entry.peer_id)
		if peer_id > 1 and peers.has(peer_id) and not _sent_peers.has(peer_id):
			if packet.is_empty():
				packet = encode_state()
			_rpc_config.rpc_id(peer_id, config.to_wire())
			_rpc_state.rpc_id(peer_id, packet)
			_sent_peers[peer_id] = true


func _tick() -> void:
	if not Session.is_host or invites.is_empty():
		return
	var now := Time.get_ticks_msec()
	var before := invites.size()
	_cancel_invites(func(inv: Dictionary) -> bool: return now >= int(inv.expires_msec))
	if invites.size() != before:
		_changed()


func _on_state(_state: Session.State) -> void:
	if not Session.is_in_session():
		_reset()


func _on_host_changed(_user_id: String) -> void:
	_known.clear()
	_sent_peers.clear()
	if Session.is_host:
		config = GroupConfig.from_project()
		_host_reconcile()
		_changed()


## Host: rebuilds the configuration (e.g. after the lobby switched between teams and free-for-all,
## PBZ-177), places players under the new rules and sends configuration and state to every client.
func host_reapply_config() -> void:
	if not Session.is_host:
		return
	config = GroupConfig.from_project()
	_known.clear()  # every player is placed again under the new rules (a team when teams are on)
	_host_reconcile()
	if Session.is_in_session() and Session.link_up():
		Session._rpc_clients(_rpc_config, config.to_wire())
	_changed()


func _reset() -> void:
	var had := not (teams.is_empty() and colors.is_empty() and parties.is_empty() and invites.is_empty())
	teams.clear()
	colors.clear()
	parties.clear()
	invites.clear()
	_known.clear()
	_sent_peers.clear()
	_preference_sent = false
	_requested_color = -1
	config = GroupConfig.from_project()
	if had:
		changed.emit()


## Client: once per session, ask for the colour chosen last time (selectable colours only).
func _send_preference() -> void:
	if _preference_sent or Session.state != Session.State.LOBBY or not Session.roster.has(Session.local_user_id()):
		return
	_preference_sent = true
	var preferred := _saved_color()
	if config.colors_selectable() and preferred >= 0 and preferred != color_of(Session.local_user_id()) \
			and color_problem_for(Session.local_user_id(), preferred) == "":
		_send(Op.SET_COLOR, preferred, null)


func _saved_color() -> int:
	return palette().index_of(str(Settings.get_value("player", "skin_color", "")))


# --- Wire format --------------------------------------------------------------------------------

## Whole state for clients: user ids once (join order), then per player team/colour/party packed
## in one int, parties as [id, leader index] bytes, invitations as [target index, party id,
## inviter index, seconds left] bytes. Eight players, four parties and 16 invitations stay below
## 600 bytes (unit test test_group_packets).
func encode_state() -> Dictionary:
	var ids := players()
	var packed := PackedInt32Array()
	for user_id: String in ids:
		var team := GroupRules.team_of(teams, user_id)
		packed.append(((team + 1) & 0xF) | (((color_of(user_id) + 1) & 0xF) << 4) | ((GroupRules.party_of(parties, user_id) & 0xFF) << 8))
	var groups := PackedByteArray()
	for id: int in parties:
		var leader := ids.find(parties[id].leader)
		if leader >= 0:
			groups.append_array([id, leader])
	var pending := PackedByteArray()
	var now := Time.get_ticks_msec()
	for inv in invites:
		var target := ids.find(inv.target)
		var from := ids.find(inv.from)
		if target >= 0 and from >= 0:
			pending.append_array([target, int(inv.party), from, clampi(ceili((int(inv.expires_msec) - now) / 1000.0), 0, 255)])
	return {u = ids, p = packed, g = groups, i = pending}


## Validated tables from a state packet ({} when malformed).
static func decode_state(packet: Variant) -> Dictionary:
	if not packet is Dictionary:
		return {}
	var ids: Variant = packet.get("u")
	var packed: Variant = packet.get("p")
	var groups: Variant = packet.get("g")
	var pending: Variant = packet.get("i")
	if not ids is Array or not packed is PackedInt32Array or not groups is PackedByteArray or not pending is PackedByteArray:
		return {}
	if (ids as Array).size() != (packed as PackedInt32Array).size() or (ids as Array).size() > 16 \
			or (groups as PackedByteArray).size() % 2 != 0 or (pending as PackedByteArray).size() % 4 != 0:
		return {}
	var users: Array = []
	for id: Variant in ids:
		if typeof(id) != TYPE_STRING or str(id) == "" or users.has(str(id)):
			return {}
		users.append(str(id))
	var out_teams := {}
	var out_colors := {}
	var party_of_user := {}
	for i in users.size():
		var v: int = packed[i]
		out_teams[users[i]] = clampi((v & 0xF) - 1, -1, GroupConfig.MAX_TEAMS - 1)
		out_colors[users[i]] = clampi(((v >> 4) & 0xF) - 1, -1, SkinPalette.MAX_COLORS - 1)
		party_of_user[users[i]] = (v >> 8) & 0xFF
	var out_parties := {}
	for i in range(0, (groups as PackedByteArray).size(), 2):
		var id: int = groups[i]
		var leader: int = groups[i + 1]
		if id == 0 or leader >= users.size() or int(party_of_user[users[leader]]) != id:
			continue
		var members: Array = []
		for user_id: String in users:
			if int(party_of_user[user_id]) == id:
				members.append(user_id)
		members.erase(users[leader])
		members.push_front(users[leader])
		out_parties[id] = {leader = users[leader], members = members}
	var out_invites: Array[Dictionary] = []
	var now := Time.get_ticks_msec()
	for i in range(0, (pending as PackedByteArray).size(), 4):
		var target: int = pending[i]
		var from: int = pending[i + 2]
		if target < users.size() and from < users.size() and out_parties.has(int(pending[i + 1])):
			out_invites.append({party = int(pending[i + 1]), target = users[target], from = users[from], expires_msec = now + int(pending[i + 3]) * 1000})
	return {teams = out_teams, colors = out_colors, parties = out_parties, invites = out_invites}


@rpc("authority", "call_remote", "reliable")
func _rpc_config(wire: Variant) -> void:
	var received := GroupConfig.from_wire(wire)
	if received != null:
		config = received
		changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_state(packet: Variant) -> void:
	var st := decode_state(packet)
	if st.is_empty():
		AppLog.warn("groups", "Ignored a malformed groups state from the host.")
		return
	var before := teams
	teams = st.teams
	colors = st.colors
	parties = st.parties
	invites = st.invites
	_save_confirmed_color()
	changed.emit()
	if Session.state == Session.State.ACTIVE:
		for user: String in teams:
			var previous := GroupRules.team_of(before, user)
			if before.has(user) and previous != GroupRules.team_of(teams, user):
				team_switched.emit(user, previous, GroupRules.team_of(teams, user))  # PBZ-073


# --- Snapshot section ("groups", session scope) -------------------------------------------------

func _capture_section(_ctx: Dictionary) -> Variant:
	if not Session.is_host:
		return null
	var now := Time.get_ticks_msec()
	var party_list: Array = []
	for id: int in parties:
		party_list.append({id = id, leader = parties[id].leader, members = (parties[id].members as Array).duplicate()})
	var pending: Array = []
	for inv in invites:
		pending.append({party = inv.party, target = inv.target, from = inv.from, ms = maxi(0, int(inv.expires_msec) - now)})
	return {teams = teams.duplicate(), colors = colors.duplicate(), parties = party_list, invites = pending}


static func validate_section(data: Variant) -> String:
	if not data is Dictionary:
		return "groups section is not a dictionary"
	var d := data as Dictionary
	if not d.get("teams", null) is Dictionary or not d.get("colors", null) is Dictionary \
			or not d.get("parties", null) is Array or not d.get("invites", null) is Array:
		return "groups tables are malformed"
	return ""


## New host only (migration, transfer): adopt the previous host's tables. Clients get the state by
## _rpc_state, which is always newer than a session snapshot.
func _restore_section(data: Variant, ctx: Dictionary) -> void:
	if not ctx.get("as_host", false) or validate_section(data) != "":
		return
	teams.clear()
	colors.clear()
	parties.clear()
	invites.clear()
	for user_id: Variant in data.teams:
		teams[str(user_id)] = clampi(_int(data.teams[user_id]), -1, GroupConfig.MAX_TEAMS - 1)
	for user_id: Variant in data.colors:
		colors[str(user_id)] = clampi(_int(data.colors[user_id]), -1, SkinPalette.MAX_COLORS - 1)
	for p: Variant in data.parties:
		if not p is Dictionary or not p.get("members", null) is Array:
			continue
		var id := _int(p.get("id"))
		var members: Array = []
		for m: Variant in p.members:
			if typeof(m) == TYPE_STRING and not members.has(m) and GroupRules.party_of(parties, m) == 0:
				members.append(str(m))
		if id < 1 or id > 255 or members.is_empty() or parties.has(id):
			continue
		var leader := _str(p.get("leader"))
		parties[id] = {leader = leader if members.has(leader) else str(members[0]), members = members}
	var now := Time.get_ticks_msec()
	for inv: Variant in data.invites:
		if inv is Dictionary and parties.has(_int(inv.get("party"))) and _str(inv.get("target")) != "" and _str(inv.get("from")) != "":
			invites.append({party = _int(inv.party), target = _str(inv.target), from = _str(inv.from), expires_msec = now + clampi(_int(inv.get("ms")), 0, 255000)})
	_known.clear()
