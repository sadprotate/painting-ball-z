extends Node
## Autoload "Admin": session moderation and host match controls (docs/features/administration.md).
## Host-only actions (kick, global mute, restart, return to lobby, end session) run locally on the
## host and delegate to Session; there is no client RPC for any of them. Vote kick: any player
## asks the host (any_peer RPC, sender identity from the transport), the host validates and runs
## the vote (VoteKick) and broadcasts its state (authority RPC, only peer 1 is accepted).
## Configuration: project settings administration/* (Product.administration()).

signal vote_changed

## PBZ-118 (NET-11): a player's vote requests (Session.requests); the start also has the vote cooldowns.
const VOTE_START_PER_SECOND := 1.0
const VOTE_START_BURST := 3.0
const VOTE_CAST_PER_SECOND := 2.0
const VOTE_CAST_BURST := 4.0

## Client-side view of the running vote ({} = none): id, target, target_name, initiator,
## initiator_name, required, yes, no, eligible (Array), voted (Array), ends_msec (local clock).
var vote: Dictionary = {}

var _vote: VoteKick  # host
var _next_vote_id := 1
var _initiator_last: Dictionary = {}  # host: user_id -> msec of their last vote start
var _target_last: Dictionary = {}  # host: user_id -> msec the last vote against them ended
var _my_choice: Dictionary = {}  # vote id -> bool (what the local player voted)


func _ready() -> void:
	Session.roster_changed.connect(_on_roster)
	Session.state_changed.connect(_on_state)
	Session.host_changed.connect(_on_host_changed)
	Session.recovery.phase_changed.connect(_on_recovery_phase)
	# Vote cooldowns survive a host change (recovery.md "Administration"); the running vote does not.
	StateSync.registry.register("admin", 1, _capture_section, _restore_section,
		{scope = StateRegistry.Scope.SESSION, depends_on = ["session"], validate = validate_section})
	var timer := Timer.new()
	timer.wait_time = 0.25
	timer.timeout.connect(_tick)
	add_child(timer)
	timer.start()


# --- Configuration ------------------------------------------------------------------------------

static func player_management_enabled() -> bool:
	return bool(Product.administration("player_management_enabled", true))


static func vote_kick_enabled() -> bool:
	return bool(Product.administration("vote_kick_enabled", true))


static func vote_threshold() -> float:
	return clampf(float(Product.administration("vote_kick_threshold", 0.5)), 0.01, 1.0)


static func vote_min_players() -> int:
	return maxi(2, int(Product.administration("vote_kick_min_players", 3)))


static func vote_duration_sec() -> float:
	return clampf(float(Product.administration("vote_kick_duration_sec", 30.0)), 5.0, 300.0)


static func vote_cooldown_sec() -> float:
	return clampf(float(Product.administration("vote_kick_cooldown_sec", 60.0)), 0.0, 3600.0)


# --- Queries (UI) -------------------------------------------------------------------------------

func vote_active() -> bool:
	return not vote.is_empty()


func vote_remaining_sec() -> float:
	return maxf(0.0, float(int(vote.get("ends_msec", 0)) - Time.get_ticks_msec()) / 1000.0)


## Whether the local player can still vote, and what they chose ("" = not voted).
func local_vote_state() -> String:
	if vote.is_empty():
		return "none"
	var me := Session.local_user_id()
	if (vote.voted as Array).has(me):
		var choice: Variant = _my_choice.get(int(vote.id))
		return "voted" if choice == null else ("yes" if choice else "no")
	if not (vote.eligible as Array).has(me):
		return "ineligible"
	return "open"


## Reason the local player cannot start a vote against target ("" = allowed as far as this peer
## knows; the host checks again, including cooldowns).
func vote_kick_problem(target: String) -> String:
	if not vote_kick_enabled():
		return "Vote kick is disabled."
	if not (Session.state in [Session.State.LOBBY, Session.State.ACTIVE]):
		return "Votes are available in the lobby and during a match."
	var entry: Dictionary = Session.roster.get(target, {})
	if entry.is_empty():
		return "That player is no longer in the session."
	if target == Session.local_user_id():
		return "You cannot start a vote against yourself."
	if entry.host:
		return "The host cannot be vote-kicked."
	if entry.get("away", false):
		return "That player is not connected right now."
	if Session.connected_count() < vote_min_players():
		return "Vote kick needs at least %d connected players." % vote_min_players()
	if vote_active():
		return "Another vote is already running."
	return ""


## One F3 overlay line: role, moderation counts and the running vote (names only, never codes).
func diagnostics_text() -> String:
	if not (Session.state in [Session.State.LOBBY, Session.State.STARTING, Session.State.LOADING, Session.State.ACTIVE]):
		return "Admin: -"
	var muted := 0
	for entry: Dictionary in Session.roster.values():
		if entry.get("muted", false):
			muted += 1
	var text := "Admin: %s · muted by host: %d" % ["host controls" if Session.is_host else "player", muted]
	if Session.is_host:
		text += " · excluded this session: %d" % Session.excluded.size()
	if vote_active():
		text += " · vote: %s: %d/%d Yes, %d No, %.0f s left" % [
			str(vote.target_name), int(vote.yes), int(vote.required), int(vote.no), vote_remaining_sec()]
	else:
		text += " · vote: none"
	return text


# --- Actions ------------------------------------------------------------------------------------

func kick(target: String) -> String:
	return Session.remove_player(target)


func set_global_mute(target: String, muted: bool) -> String:
	return Session.set_admin_muted(target, muted)


func restart_match() -> String:
	return Session.restart_match()


func return_to_lobby() -> String:
	return Session.return_to_lobby()


func end_session() -> String:
	return Session.end_session()


## Asks the host to start a vote against target. Returns a local refusal reason or "".
func start_vote_kick(target: String) -> String:
	var problem := vote_kick_problem(target)
	if problem != "":
		return problem
	if Session.is_host:
		_host_start_vote(Session.local_user_id(), target)
	else:
		_rpc_vote_start.rpc_id(1, target)
	return ""


func cast_vote(yes: bool) -> void:
	if local_vote_state() != "open":
		return
	var vote_id := int(vote.id)
	_my_choice[vote_id] = yes
	if Session.is_host:
		_host_cast(Session.local_user_id(), vote_id, yes)
	else:
		_rpc_vote_cast.rpc_id(1, vote_id, yes)


# --- Host: vote ---------------------------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _rpc_vote_start(target: Variant) -> void:
	if not Session.is_host or not (target is String or target is StringName):  # PBZ-118: types, then a rate
		return
	var initiator := Session.user_for_peer(multiplayer.get_remote_sender_id())
	if initiator != "" and Session.requests.allow(initiator, "vote_start", VOTE_START_PER_SECOND, VOTE_START_BURST):
		_host_start_vote(initiator, str(target))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_vote_cast(vote_id: Variant, yes: Variant) -> void:
	if not Session.is_host or typeof(vote_id) != TYPE_INT or typeof(yes) != TYPE_BOOL:
		return
	var voter := Session.user_for_peer(multiplayer.get_remote_sender_id())
	if voter != "" and Session.requests.allow(voter, "vote_cast", VOTE_CAST_PER_SECOND, VOTE_CAST_BURST):
		_host_cast(voter, int(vote_id), bool(yes))


func _host_vote_problem(initiator: String, target: String) -> String:
	if not vote_kick_enabled():
		return "Vote kick is disabled."
	if not (Session.state in [Session.State.LOBBY, Session.State.ACTIVE]):
		return "Votes are available in the lobby and during a match."
	if not Session.roster.has(initiator) or Session.is_away(initiator):
		return "You are not in this session."
	if Session.recovery.is_active():
		return "Votes are paused while the session recovers."
	var entry: Dictionary = Session.roster.get(target, {})
	if entry.is_empty():
		return "That player is no longer in the session."
	if target == initiator:
		return "You cannot start a vote against yourself."
	if entry.host:
		return "The host cannot be vote-kicked."
	if entry.get("away", false):
		return "That player is not connected right now."
	if Session.connected_count() < vote_min_players():
		return "Vote kick needs at least %d connected players." % vote_min_players()
	if _vote != null:
		return "Another vote is already running."
	var now := Time.get_ticks_msec()
	var cooldown := int(vote_cooldown_sec() * 1000.0)
	if _initiator_last.has(initiator) and now - int(_initiator_last[initiator]) < cooldown:
		return "You can start another vote in %d s." % ceili((cooldown - (now - int(_initiator_last[initiator]))) / 1000.0)
	if _target_last.has(target) and now - int(_target_last[target]) < cooldown:
		return "A vote about this player ended recently. Try again in %d s." % ceili((cooldown - (now - int(_target_last[target]))) / 1000.0)
	return ""


func _host_start_vote(initiator: String, target: String) -> void:
	var problem := _host_vote_problem(initiator, target)
	if problem != "":
		Session.notice(initiator, problem)
		return
	var now := Time.get_ticks_msec()
	_vote = VoteKick.create(_next_vote_id, initiator, target, Session.connected_roster(), vote_threshold(), vote_duration_sec(), now)
	_next_vote_id += 1
	_initiator_last[initiator] = now
	Session.mark_session_dirty()
	if initiator == Session.local_user_id():
		_my_choice[_vote.id] = true
	AppLog.info("admin", "Vote %d to remove %s started by %s (%d of %d Yes needed)." % [_vote.id, target, initiator, _vote.required, _vote.eligible.size()])
	Session.system_message("%s started a vote to remove %s: %d of %d players must vote Yes within %d s." % [
		_vote.initiator_name, _vote.target_name, _vote.required, _vote.eligible.size(), roundi(vote_duration_sec())])
	_host_update()


func _host_cast(voter: String, vote_id: int, yes: bool) -> void:
	if _vote == null or vote_id != _vote.id:
		Session.notice(voter, "That vote is over.")
		return
	var problem := _vote.cast(voter, yes)
	if problem != "":
		Session.notice(voter, problem)
		return
	_host_update()


## Broadcasts the vote and resolves it when decided.
func _host_update() -> void:
	if _vote == null:
		return
	var result := _vote.evaluate(Time.get_ticks_msec())
	if result == VoteKick.Result.PENDING:
		_broadcast(_vote.to_packet(Time.get_ticks_msec()))
		return
	var ended := _vote
	_end_vote()
	if result == VoteKick.Result.PASSED:
		AppLog.info("admin", "Vote %d passed (%d Yes, %d No)." % [ended.id, ended.yes_count(), ended.no_count()])
		Session.system_message("Vote passed (%d Yes, %d No): %s will be removed." % [ended.yes_count(), ended.no_count(), ended.target_name])
		Session.remove_player(ended.target, true)
	else:
		AppLog.info("admin", "Vote %d failed (%d Yes, %d No, %d needed)." % [ended.id, ended.yes_count(), ended.no_count(), ended.required])
		Session.system_message("Vote failed (%d Yes, %d No, %d Yes needed): %s stays." % [ended.yes_count(), ended.no_count(), ended.required, ended.target_name])


func _host_cancel(reason: String) -> void:
	if _vote == null:
		return
	AppLog.info("admin", "Vote %d cancelled: %s" % [_vote.id, reason])
	_end_vote()
	Session.system_message("Vote cancelled: %s" % reason)


func _end_vote() -> void:
	_target_last[_vote.target] = Time.get_ticks_msec()
	Session.mark_session_dirty()
	_vote = null
	_broadcast({})


func _broadcast(packet: Dictionary) -> void:
	if Session.is_in_session() and not multiplayer.get_peers().is_empty():
		_rpc_vote_state.rpc(packet)
	_apply_vote(packet)


@rpc("authority", "call_remote", "reliable")
func _rpc_vote_state(packet: Dictionary) -> void:
	_apply_vote(packet)


func _apply_vote(packet: Dictionary) -> void:
	if packet.is_empty():
		vote = {}
	else:
		var eligible: Array = []
		for item: Variant in packet.get("eligible", []):
			eligible.append(str(item))
		var voted: Array = []
		for item: Variant in packet.get("voted", []):
			voted.append(str(item))
		vote = {
			id = int(packet.get("id", 0)), target = str(packet.get("target", "")),
			target_name = TextRules.sanitize_player_name(str(packet.get("target_name", ""))),
			initiator = str(packet.get("initiator", "")),
			initiator_name = TextRules.sanitize_player_name(str(packet.get("initiator_name", ""))),
			required = int(packet.get("required", 1)), yes = int(packet.get("yes", 0)), no = int(packet.get("no", 0)),
			eligible = eligible.slice(0, 8), voted = voted.slice(0, 8),
			ends_msec = Time.get_ticks_msec() + clampi(int(packet.get("remaining_ms", 0)), 0, 300000),
		}
		if vote.initiator == Session.local_user_id():
			_my_choice[vote.id] = true  # the initiator's Yes is automatic
	vote_changed.emit()


# --- Lifecycle ----------------------------------------------------------------------------------

func _tick() -> void:
	if Session.is_host and _vote != null:
		_host_update_if_due()


func _host_update_if_due() -> void:
	if _vote.evaluate(Time.get_ticks_msec()) != VoteKick.Result.PENDING:
		_host_update()


func _on_roster() -> void:
	if not Session.is_host or _vote == null:
		return
	if not Session.roster.has(_vote.target) or Session.is_away(_vote.target):
		_host_cancel("%s left the session." % _vote.target_name)
		return
	if not Session.roster.has(_vote.initiator) or Session.is_away(_vote.initiator):
		_host_cancel("%s, who started it, left the session." % _vote.initiator_name)
		return
	var changed := false
	for user_id: String in _vote.eligible.keys():
		if not Session.roster.has(user_id) or Session.is_away(user_id):
			_vote.forget(user_id)
			changed = true
	if changed:
		_host_update()


## New host (transfer or migration): the running vote belonged to the previous host and ends
## here; cooldowns came with the session state, the 50% rule and its settings are unchanged.
func _on_host_changed(_user_id: String) -> void:
	var had_vote := _vote != null or not vote.is_empty()
	_vote = null
	if had_vote:
		vote = {}
		vote_changed.emit()
		Session.local_notice("The vote was cancelled because the host changed.")


## Clients: a lost or changing host ends the vote view (the host forgets disconnected voters).
func _on_recovery_phase(phase: RecoveryState.Phase, _previous: RecoveryState.Phase) -> void:
	if Session.is_host:
		# A handover starts: the vote ends here, with its cooldown, before the state is handed on
		# (otherwise the old host kept it and the target had no cooldown; B06-R06).
		if _vote != null and phase == RecoveryState.Phase.HOST_TRANSFER:
			_host_cancel("the host is changing.")
		return
	if vote.is_empty():
		return
	if phase in [RecoveryState.Phase.INTERRUPTED, RecoveryState.Phase.HOST_TRANSFER, RecoveryState.Phase.HOST_MIGRATION]:
		vote = {}
		vote_changed.emit()
		Session.local_notice("The vote was cancelled because the connection to the host changed.")


func _capture_section(_ctx: Dictionary) -> Variant:
	if not Session.is_host:
		return null
	var now := Time.get_ticks_msec()
	var since := func(table: Dictionary) -> Dictionary:
		var out := {}
		for user_id: String in table:
			out[user_id] = now - int(table[user_id])
		return out
	return {initiator_ago = since.call(_initiator_last), target_ago = since.call(_target_last), next_vote_id = _next_vote_id}


## Snapshot check of the "admin" section (B06 O-11): cooldown tables are dictionaries.
static func validate_section(data: Variant) -> String:
	if not data is Dictionary:
		return "admin section is not a dictionary"
	if not (data as Dictionary).get("initiator_ago", {}) is Dictionary or not (data as Dictionary).get("target_ago", {}) is Dictionary:
		return "admin cooldown tables are malformed"
	return ""


func _restore_section(data: Variant, ctx: Dictionary) -> void:
	if not ctx.get("as_host", false) or not data is Dictionary:
		return
	var now := Time.get_ticks_msec()
	_initiator_last.clear()
	_target_last.clear()
	for user_id: Variant in data.get("initiator_ago", {}):
		_initiator_last[str(user_id)] = now - int(data.initiator_ago[user_id])
	for user_id: Variant in data.get("target_ago", {}):
		_target_last[str(user_id)] = now - int(data.target_ago[user_id])
	_next_vote_id = maxi(_next_vote_id, int(data.get("next_vote_id", 1)))


func _on_state(state: Session.State) -> void:
	if not Session.is_in_session():
		_vote = null
		vote = {}
		_initiator_last.clear()
		_target_last.clear()
		_my_choice.clear()
		vote_changed.emit()
	elif Session.is_host and _vote != null and not (state in [Session.State.LOBBY, Session.State.ACTIVE]):
		_host_cancel("the match is restarting or loading.")
	elif not Session.is_host and state in [Session.State.STARTING, Session.State.LOADING]:
		vote = {}
		vote_changed.emit()
