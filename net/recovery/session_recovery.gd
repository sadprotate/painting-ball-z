class_name SessionRecovery
extends Node
## Session recovery procedures (docs/features/recovery.md). Child "Recovery" of the Session
## autoload, so its RPCs resolve on every peer at /root/Session/Recovery.
##
## Client: a lost host connection freezes local gameplay and runs one bounded loop that finds the
## current authority and reconnects to it (the same host after a network interruption, a new host
## after the old one left or was lost), or takes over when this peer is the arbiter's choice.
## Host: graceful handover (leaving, or a voluntary transfer the chosen player accepted) and
## stepping down when the arbiter names someone else. Every step has a deadline.
## Arbiter: the lobby service owner (EOS); without a lobby service (local ENet) the deterministic
## HostSelector rule over the last shared roster.

## A host offered this player the host role (UI shows Accept/Decline).
signal transfer_offered(host_name: String, timeout_sec: float)
## The offer to this player was withdrawn or timed out (UI closes its dialog).
signal transfer_offer_closed
## Host: the outcome of a voluntary transfer (UI feedback).
signal transfer_finished(ok: bool, text: String)
## Host: a handover attempt ended (completed or cancelled); Session.leave waits for it.
signal handover_ended

const BACKOFF_SEC: Array[float] = [1.0, 2.0, 4.0, 8.0, 15.0]
## Connection attempts to one candidate host before the next is tried (no lobby service).
const ATTEMPTS_PER_CANDIDATE := 3

var stats := {interruptions = 0, reconnects = 0, migrations = 0, handovers = 0, failures = 0}
## F3: why the last successor was chosen.
var last_choice := ""

var _loop := 0  # id of the running client recovery loop (0 = none)
var _loop_seq := 0
var _old_host := ""
var _failures: Dictionary = {}  # host user_id -> failed connection attempts in this loop
var _repromoted := false
var _handover: Dictionary = {}  # host: {successor, leaving, epoch}
var _offer_out: Dictionary = {}  # host: {user_id, expires_msec}
var _offer_in: Dictionary = {}  # client: {expires_msec}
var _migration_env: Dictionary = {}  # successor: the departing host's snapshot
var _expected: Dictionary = {}  # new host: user_id -> true until they return or time runs out
var _preferred: Dictionary = {}  # client following a handover: {host_id, epoch}


func _ready() -> void:
	Online.provider.lobby_owner_changed.connect(_on_lobby_owner_changed)


static func _cfg(key: String, default: float) -> float:
	return float(Product.online(key, default))


func _name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", "A player"))


## Stops every running procedure (Session.finish_leave).
func abort() -> void:
	_loop = 0
	_handover = {}
	_offer_out = {}
	if not _offer_in.is_empty():
		_offer_in = {}
		transfer_offer_closed.emit()
	_expected.clear()
	_preferred = {}
	_migration_env = {}


## Once per second (Session heartbeat): offer timeouts and phase deadlines.
func tick() -> void:
	var s := Session
	var rs := s.recovery
	var now := Time.get_ticks_msec()
	if not _offer_in.is_empty() and now > int(_offer_in.expires_msec):
		_offer_in = {}
		transfer_offer_closed.emit()
	if not _offer_out.is_empty() and now > int(_offer_out.expires_msec):
		var who := _name(str(_offer_out.user_id))
		_offer_out = {}
		transfer_finished.emit(false, "%s did not answer." % who)
	if not rs.is_active() or not rs.expired() or _loop != 0:
		return
	match rs.phase:
		RecoveryState.Phase.LATE_JOIN:
			_fail("The match could not be loaded in time.", "Unable to join")
		RecoveryState.Phase.SYNCING:
			_fail("The game state did not arrive in time.")
		RecoveryState.Phase.HOST_TRANSFER:
			if _handover.is_empty():
				rs.complete("host change did not happen")  # the old host gave up: play on
		RecoveryState.Phase.RESTORING:
			_finish_restoring()
		_:
			_fail("The connection to the host could not be restored.")


func _fail(text: String, title: String = "Unable to recover session") -> void:
	_loop = 0
	stats.failures += 1
	var rs := Session.recovery
	rs.last_error = text
	AppLog.warn("recovery", "Recovery failed: %s" % text)
	if rs.can_enter(RecoveryState.Phase.FAILED):
		rs.enter(RecoveryState.Phase.FAILED, -1.0, text)
	Session.finish_leave(text, title)


# --- Client: lost host -----------------------------------------------------------------------

## The connection to the host is gone (closed, silent, or this PC lost the lobby). Freezes the
## local game and starts the recovery loop.
func host_link_lost(reason: String) -> void:
	var s := Session
	var rs := s.recovery
	if s.is_host or _loop != 0 or s.state == Session.State.LEAVING or not rs.can_enter(RecoveryState.Phase.INTERRUPTED):
		return
	_old_host = str(s.host_entry().get("user_id", s.lobby.get("host_id", "")))
	stats.interruptions += 1
	rs.enter(RecoveryState.Phase.INTERRUPTED, -1.0, reason)
	AppLog.warn("recovery", "Lost the host (%s); recovering." % reason)
	s.drop_link()
	_run_loop()


## EOS lobby connection lost ("disconnected"): a client rejoins it through the loop; a host can no
## longer be the authority (another member may already be promoted) and steps down.
func lobby_link_lost(reason: String) -> void:
	if Session.is_host:
		_step_down_and_rejoin("this PC lost the lobby connection")
	else:
		host_link_lost(reason)


func _on_lobby_owner_changed(owner: String) -> void:
	var s := Session
	if not s.is_in_session():
		return
	var me := s.local_user_id()
	if s.is_host and owner != me and _handover.is_empty():
		# Split-brain prevention: the arbiter named someone else; this PC stops hosting at once.
		AppLog.warn("recovery", "Lobby ownership moved to another player; this PC stops hosting.")
		_step_down_and_rejoin("another player became the host")
	elif not s.is_host and owner == me and _loop == 0 and _migration_env.is_empty() and s._recoverable():
		# Promoted while the host link still looks alive: the host is gone (EOS noticed first).
		# Not while a match is starting or loading (B06-R03): the host loss then ends the session.
		host_link_lost("this PC was promoted to lobby owner")


func _step_down_and_rejoin(reason: String) -> void:
	var s := Session
	var rs := s.recovery
	if not rs.can_enter(RecoveryState.Phase.INTERRUPTED):
		return
	rs.enter(RecoveryState.Phase.INTERRUPTED, -1.0, reason)
	_old_host = s.local_user_id()
	s.step_down()
	s.drop_link()  # clients lose this host and recover on their own
	_run_loop()


func _run_loop() -> void:
	_loop_seq += 1
	_loop = _loop_seq
	var my_loop := _loop
	_failures.clear()
	_repromoted = false
	var s := Session
	var rs := s.recovery
	var deadline := Time.get_ticks_msec() + int(_cfg("recovery_timeout_sec", 120.0) * 1000.0)
	var attempt := 0
	while _loop == my_loop:
		if Time.get_ticks_msec() >= deadline:
			_fail("The connection to the host could not be restored.")
			return
		attempt += 1
		rs.attempts = attempt
		var target: Dictionary = await _resolve_target(attempt)
		if _loop != my_loop:
			return
		if target.has("fail"):
			_fail(str(target.fail))
			return
		if target.get("assume", false):
			_loop = 0
			await _take_over(int(target.epoch), {}, _old_host, false, false)
			return
		if target.has("host_id"):
			if rs.phase != RecoveryState.Phase.RECONNECTING:
				rs.enter(RecoveryState.Phase.RECONNECTING, -1.0)
			rs.detail = "%s, attempt %d" % ["same host" if target.host_id == _old_host else "new host", attempt]
			var result: Dictionary = await s.reconnect_to(str(target.host_id), int(target.epoch))
			if _loop != my_loop:
				return
			if result.ok:
				_loop = 0
				_preferred = {}
				stats.reconnects += 1
				return
			if not result.get("retry", true):
				_fail(str(result.error))
				return
			_failures[str(target.host_id)] = int(_failures.get(str(target.host_id), 0)) + 1
			rs.last_error = str(result.error)
			AppLog.info("recovery", "Attempt %d failed: %s" % [attempt, result.error])
		await get_tree().create_timer(BACKOFF_SEC[mini(attempt - 1, BACKOFF_SEC.size() - 1)], true, false, true).timeout


## Who is the authority now? {host_id, epoch} to connect, {assume, epoch} to take over, {fail},
## or {} (not decided yet: wait and ask again).
func _resolve_target(attempt: int) -> Dictionary:
	var s := Session
	var p := Online.provider
	var me := s.local_user_id()
	if not _preferred.is_empty() and int(_failures.get(str(_preferred.host_id), 0)) < ATTEMPTS_PER_CANDIDATE:
		return _preferred
	if p.has_lobby_service():
		if p.current_lobby_id() == "":
			var rejoined := await _rejoin_lobby()
			if not rejoined.ok:
				return {fail = rejoined.error} if rejoined.get("final", false) else {}
		var owner := p.lobby_owner_id()
		var lobby_epoch := int(p.current_lobby().get("epoch", s.epoch))
		if owner == "":
			return {}
		if owner == me:
			var successor: String = await _repromote_target()
			if successor != "":
				return {}  # promoted the deterministic choice; ask the lobby again
			return {assume = true, epoch = maxi(s.epoch, lobby_epoch) + 1}
		if owner == _old_host:
			return {host_id = owner, epoch = maxi(s.epoch, lobby_epoch)}
		return {host_id = owner, epoch = maxi(lobby_epoch, s.epoch + 1)}
	# No lobby service (local ENet): the same host once, then the deterministic successor. A lobby
	# that no longer exists was closed by its host (End Session, close): never take it over
	# (B06-S12; with EOS the lobby's "Closed" notice ends the session instead).
	var listed: Dictionary = await p.find_lobby_by_code(s.lobby_code())
	var record: Dictionary = listed.get("lobby", {}) if listed.get("ok", false) else {}
	if bool(record.get("partial", false)):
		return {fail = "The host ended the session."}
	# A newer host already announced itself in the local record (e.g. after this PC stalled as host).
	var announced := str(record.get("host_id", ""))
	if announced != "" and announced != me and int(record.get("epoch", -1)) > s.epoch \
			and int(_failures.get(announced, 0)) < ATTEMPTS_PER_CANDIDATE:
		return {host_id = announced, epoch = int(record.epoch)}
	if _old_host != me and not _failures.has(_old_host) and attempt == 1:
		return {host_id = _old_host, epoch = s.epoch}
	var exclude: Array = [_old_host]
	for host_id: String in _failures:
		if int(_failures[host_id]) >= ATTEMPTS_PER_CANDIDATE:
			exclude.append(host_id)
	var cands := HostSelector.candidates(s.roster, exclude, s.state == Session.State.ACTIVE)
	var successor := HostSelector.select(cands)
	last_choice = HostSelector.explain(cands)
	if successor == "":
		return {fail = "No player could take over the session."}
	if successor == me:
		return {assume = true, epoch = s.epoch + 1}
	return {host_id = successor, epoch = maxi(s.epoch + 1, int(p.current_lobby().get("epoch", 0)))}


## EOS chose this PC as owner after an unexpected loss. MFT's own rule (HostSelector) decides the
## successor among the eligible lobby members; when that is someone else this PC promotes them
## (once per recovery) and returns their ID, otherwise "".
func _repromote_target() -> String:
	if _repromoted:
		return ""
	var s := Session
	var p := Online.provider
	var exclude: Array = [_old_host]
	for user_id: String in s.roster:
		if user_id != s.local_user_id() and not p.is_lobby_member(user_id):
			exclude.append(user_id)
	var cands := HostSelector.candidates(s.roster, exclude, s.state == Session.State.ACTIVE)
	var successor := HostSelector.select(cands)
	last_choice = HostSelector.explain(cands)
	if successor == "" or successor == s.local_user_id():
		return ""
	_repromoted = true
	AppLog.info("recovery", "Lobby service promoted this PC; handing ownership to the selected successor %s (%s)." % [successor, last_choice])
	# B06-R04: wait for the outcome; assuming authority while the promotion is still pending
	# would make two hosts.
	var promoted: Dictionary = await p.promote_member(successor)
	if not promoted.ok:
		AppLog.warn("recovery", "Ownership could not be handed to %s (%s); this PC takes over." % [successor, promoted.error])
		return ""
	return successor


## EOS: this PC lost the lobby itself; joins it again by its code. {ok, error, final}.
func _rejoin_lobby() -> Dictionary:
	var s := Session
	var p := Online.provider
	var code := s.lobby_code()
	if code == "":
		return {ok = false, error = "The lobby is unknown.", final = true}
	var found := await p.find_lobby_by_code(code)
	if not found.ok:
		return {ok = false, error = str(found.error)}
	var joined := await p.join_lobby(found.lobby)
	if not joined.ok:
		var final := p.lobby_lost_kind == "kicked" or str(joined.error).contains("cannot be joined")
		return {ok = false, error = str(joined.error), final = final}
	var info: Dictionary = joined.lobby
	info.late_join = s.lobby.get("late_join", info.get("late_join", false))
	s.lobby.merge(info, true)
	AppLog.info("recovery", "Rejoined the lobby.")
	Voice.restart_transport()
	return {ok = true}


# --- Taking over (new host) --------------------------------------------------------------------

## This PC becomes the authority at new_epoch. env: the departing host's snapshot (graceful
## handover) or {} (unexpected loss: this PC's own replica plus the last session state the old
## host distributed; changes the old host never sent are lost, recovery.md "Rollback").
## graceful: the old host handed over (it returns as a regular player unless it leaves); after an
## unexpected loss it only gets the normal reservation, nobody waits for it.
func _take_over(new_epoch: int, env: Dictionary, departed: String, departed_leaves: bool, graceful := true) -> void:
	var s := Session
	var rs := s.recovery
	var me := s.local_user_id()
	if not rs.enter(RecoveryState.Phase.HOST_MIGRATION, -1.0, "taking over as host"):
		_fail("The host change could not start.")
		return
	stats.migrations += 1
	var ctx := {reason = "migration", as_host = true, local_user_id = me, epoch = new_epoch,
		received_msec = Time.get_ticks_msec() if not env.is_empty() else StateSync.last_session_msec}
	var session_env: Dictionary = env if not env.is_empty() else StateSync.last_session_envelope
	if not session_env.is_empty():
		StateSync.registry.restore(session_env.sections, ctx, [StateRegistry.Scope.SESSION])
	var expected: Variant = s.become_host(new_epoch, departed, departed_leaves, graceful and not departed_leaves)
	if expected == null:
		_fail("This PC could not start hosting.")
		return
	StateSync.registry.authority_changed(true)
	if not env.is_empty() and WorldSync.world != null and str(env.get("map", "")) != WorldSync.map_identity():
		# PBZ-179: the handover snapshot holds another arena than this PC's world (a migration
		# during an arena change): MatchArena continues the arena; this replica's world stays.
		AppLog.info("recovery", "World continues from this PC's replica (the handover snapshot is of arena '%s')." % env.get("map", ""))
	elif not env.is_empty() and WorldSync.world != null:
		var restored := StateSync.registry.restore(env.sections, ctx, [StateRegistry.Scope.WORLD])
		AppLog.info("recovery", "World restored from the handover snapshot: %s." % ", ".join(restored.restored))
	elif env.is_empty() and WorldSync.world != null:
		AppLog.info("recovery", "World continues from this PC's replica (no handover snapshot).")
	WorldSync.release_objects_of(departed)
	for user_id: String in s.roster:
		if s.is_away(user_id) and not (user_id in expected):
			WorldSync.release_objects_of(user_id)
	s.mark_session_dirty()
	Online.provider.update_lobby({epoch = new_epoch, players = s.connected_count(), reserved = s.reserved_count()})
	_expected.clear()
	for user_id: String in expected:
		_expected[user_id] = true
	s.local_notice("You are now the host.")
	rs.enter(RecoveryState.Phase.RESTORING, _cfg("migration_rejoin_sec", 20.0), "%d player(s) to return" % _expected.size())
	if _expected.is_empty():
		_finish_restoring()


## New host: a player is back (lobby) or synchronized (match).
func on_player_connected(user_id: String) -> void:
	if Session.state != Session.State.ACTIVE:
		_player_back(user_id)


func on_player_synced(user_id: String) -> void:
	_player_back(user_id)


## New host: an expected player's place was released (left on purpose, kicked or expired).
func on_player_released(user_id: String) -> void:
	_player_back(user_id)


func _player_back(user_id: String) -> void:
	if _expected.erase(user_id) and _expected.is_empty() and Session.recovery.phase == RecoveryState.Phase.RESTORING:
		_finish_restoring()


func _finish_restoring() -> void:
	var s := Session
	for user_id: String in _expected:
		if s.is_away(user_id):
			WorldSync.release_objects_of(user_id)  # not back in time: the normal reservation continues
	_expected.clear()
	if s.recovery.phase == RecoveryState.Phase.RESTORING:
		s.recovery.complete("session recovered")
	s.system_message("%s is now the host." % _name(s.local_user_id()))


# --- Host: graceful handover --------------------------------------------------------------------

func handing_over() -> bool:
	return not _handover.is_empty()


## True when a host leaving on purpose can hand the session to another connected player.
func wants_handover() -> bool:
	var s := Session
	return s.is_host and Session.reconnect_enabled() and s.state in [Session.State.LOBBY, Session.State.ACTIVE] \
			and s.link_up() and not s.recovery.is_active() and pick_successor() != ""


## The deterministic successor among connected, synchronized players (HostSelector).
func pick_successor(exclude: Array = []) -> String:
	var s := Session
	var cands := HostSelector.candidates(s.roster, [s.local_user_id()] + exclude, s.state == Session.State.ACTIVE)
	last_choice = HostSelector.explain(cands)
	return HostSelector.select(cands)


## Host leaves on purpose: hands over first. True when the session continues with a new host
## (this PC has then left); false when nothing was handed over (the caller just leaves).
func hand_over_and_leave() -> bool:
	return await _hand_over(pick_successor(), true)


## Freeze everyone, give the successor the authoritative snapshot, make it the lobby owner, then
## tell everyone to follow it. Any failure cancels the handover and unfreezes (no half-state).
func _hand_over(successor: String, leaving: bool) -> bool:
	var s := Session
	var rs := s.recovery
	var entry: Dictionary = s.roster.get(successor, {})
	if successor == "" or entry.is_empty() or s.is_away(successor) or not _handover.is_empty() or not s.is_host:
		return false
	if not (s.state in [Session.State.LOBBY, Session.State.ACTIVE]):
		return false  # B06-R03: never during match start/loading (a late reply to an offer)
	if not rs.enter(RecoveryState.Phase.HOST_TRANSFER, _cfg("handover_timeout_sec", 12.0) + 10.0, "to " + str(entry.name)):
		return false
	var new_epoch := s.epoch + 1
	_handover = {successor = successor, leaving = leaving, epoch = new_epoch}
	stats.handovers += 1
	AppLog.info("recovery", "Handing the session to %s (%s; epoch %d, %s)." % [successor,
		"host leaves" if leaving else "transfer", new_epoch, last_choice])
	_rpc_freeze.rpc(s.epoch, true)
	var peer := int(entry.peer_id)
	var error := ""
	var id := StateSync.send_to([peer], StateSync.capture("migration"))
	if id == 0 or not await _wait_ack(peer, _cfg("handover_timeout_sec", 12.0)):
		error = "the new host did not confirm the game state"
	if error == "" and s.is_host:
		var promoted := await Online.provider.promote_member(successor)
		if not promoted.ok:
			error = "lobby ownership could not be transferred (%s)" % promoted.error
	if error == "" and (not s.is_host or not s.link_up() or s.is_away(successor) or not s.roster.has(successor)):
		error = "the session changed during the handover"
	if error != "":
		AppLog.warn("recovery", "Handover to %s cancelled: %s." % [successor, error])
		_handover = {}
		if s.is_host and s.link_up():
			_rpc_freeze.rpc(s.epoch, false)
			s.recheck_peers()
		if rs.phase == RecoveryState.Phase.HOST_TRANSFER:
			rs.complete("handover cancelled")
		handover_ended.emit()
		return false
	_rpc_migrate.rpc(s.epoch, successor, new_epoch, leaving)
	await get_tree().create_timer(0.4, true, false, true).timeout
	_handover = {}
	if leaving:
		await s.finish_leave("", Session.DEFAULT_ERROR_TITLE, "", true)
	else:
		_old_host = s.local_user_id()
		s.step_down()
		_preferred = {host_id = successor, epoch = new_epoch}
		rs.enter(RecoveryState.Phase.RECONNECTING, -1.0, "joining the new host")
		s.drop_link()
		_run_loop()
	handover_ended.emit()
	return true


func _wait_ack(peer: int, timeout_sec: float) -> bool:
	var result: Array = [null]
	var on_ack := func(p: int, _id: int, ok: bool, _e: String, reason: String) -> void:
		if p == peer and reason == "migration" and ok:
			result[0] = true
	var on_fail := func(p: int, _id: int, _e: String, reason: String) -> void:
		if p == peer and reason == "migration":
			result[0] = false
	StateSync.snapshot_acked.connect(on_ack)
	StateSync.snapshot_failed.connect(on_fail)
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while result[0] == null and Time.get_ticks_msec() < deadline and Session.is_host:
		await get_tree().process_frame
	StateSync.snapshot_acked.disconnect(on_ack)
	StateSync.snapshot_failed.disconnect(on_fail)
	return result[0] == true


## Host -> clients: freeze (a host change is being prepared) or unfreeze (it was cancelled).
@rpc("authority", "call_remote", "reliable")
func _rpc_freeze(ep: int, on: bool) -> void:
	var s := Session
	if s.is_host or ep != s.epoch:
		return
	var rs := s.recovery
	if on:
		if not rs.is_active():
			rs.enter(RecoveryState.Phase.HOST_TRANSFER, _cfg("freeze_timeout_sec", 30.0), "host change")
	elif rs.phase == RecoveryState.Phase.HOST_TRANSFER:
		_migration_env = {}
		rs.complete("host change cancelled")


## Successor: the departing host's snapshot (kept until _rpc_migrate; acknowledged at once).
func on_migration_snapshot(env: Dictionary, id: int) -> void:
	_migration_env = env
	StateSync.acknowledge(id, true)


## Host -> clients: successor takes over at new_epoch. The successor becomes host; everyone else
## connects to it (their places are kept by the new host meanwhile).
@rpc("authority", "call_remote", "reliable")
func _rpc_migrate(ep: int, successor: String, new_epoch: int, leaving: bool) -> void:
	var s := Session
	if s.is_host or ep != s.epoch or new_epoch != ep + 1:
		return
	var old_host := str(s.host_entry().get("user_id", ""))
	_old_host = old_host
	AppLog.info("recovery", "Host change: %s takes over (epoch %d)." % [successor, new_epoch])
	s.drop_link()
	if successor == s.local_user_id():
		var env := _migration_env
		_migration_env = {}
		await _take_over(new_epoch, env, old_host, leaving)
		return
	_preferred = {host_id = successor, epoch = new_epoch}
	var rs := s.recovery
	if rs.can_enter(RecoveryState.Phase.RECONNECTING):
		rs.enter(RecoveryState.Phase.RECONNECTING, -1.0, "joining the new host")
	elif rs.can_enter(RecoveryState.Phase.INTERRUPTED):
		rs.enter(RecoveryState.Phase.INTERRUPTED, -1.0, "host change")
	_run_loop()


# --- Voluntary host transfer (Player Stats & Management) -----------------------------------------

## Host: asks a connected, synchronized player to become host. "" when the offer was sent.
func offer_transfer(user_id: String) -> String:
	var s := Session
	if not s.is_host:
		return "Only the host can transfer the host role."
	if not (s.state in [Session.State.LOBBY, Session.State.ACTIVE]) or s.recovery.is_active():
		return "The host role cannot be transferred right now."
	var entry: Dictionary = s.roster.get(user_id, {})
	if entry.is_empty() or user_id == s.local_user_id():
		return "That player is no longer in the session."
	if entry.get("away", false) or (s.state == Session.State.ACTIVE and not entry.get("loaded", false)):
		return "%s is not connected right now." % entry.name
	if not _offer_out.is_empty():
		return "Waiting for %s to answer." % _name(str(_offer_out.user_id))
	var sec := _cfg("host_transfer_reply_sec", 20.0)
	_offer_out = {user_id = user_id, expires_msec = Time.get_ticks_msec() + int(sec * 1000.0)}
	_rpc_transfer_offer.rpc_id(int(entry.peer_id), s.epoch, sec)
	AppLog.info("recovery", "Offered the host role to %s." % user_id)
	return ""


func pending_offer_to() -> String:
	return str(_offer_out.get("user_id", ""))


@rpc("authority", "call_remote", "reliable")
func _rpc_transfer_offer(ep: int, sec: float) -> void:
	if ep != Session.epoch or Session.is_host:
		return
	_offer_in = {expires_msec = Time.get_ticks_msec() + int(clampf(sec, 5.0, 60.0) * 1000.0)}
	transfer_offered.emit(str(Session.host_entry().get("name", "The host")), clampf(sec, 5.0, 60.0))


## Client: answers the host's offer.
func answer_transfer(accept: bool) -> void:
	if _offer_in.is_empty():
		return
	_offer_in = {}
	if Session.link_up():
		_rpc_transfer_reply.rpc_id(1, Session.epoch, accept)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_transfer_reply(ep: Variant, accept: Variant) -> void:
	var s := Session
	if not s.is_host or typeof(ep) != TYPE_INT or typeof(accept) != TYPE_BOOL or int(ep) != s.epoch or _offer_out.is_empty():
		return  # PBZ-118: wrong types are refused, never converted
	var user_id := s.user_for_peer(multiplayer.get_remote_sender_id())
	if user_id != str(_offer_out.user_id):
		return
	_offer_out = {}
	var who := _name(user_id)
	if not bool(accept):
		transfer_finished.emit(false, "%s declined." % who)
		return
	var ok := await _hand_over(user_id, false)
	transfer_finished.emit(ok, ("%s is now the host." if ok else "The host role could not be transferred to %s.") % who)


# --- Developer test aids (testing_diagnostics.md; F5 developer menu in developer mode only, PBZ-153) 

## Client: drops the host connection without telling anyone (as a network interruption would).
func dev_interrupt() -> void:
	if not Session.is_host and Session.is_in_session():
		AppLog.info("recovery", "DEV: simulated network interruption.")
		host_link_lost("simulated interruption")


## Host: stops hosting without a handover or notice (as a crash would); the lobby stays open so
## the lobby service can promote another member. This PC returns to the main menu.
func dev_host_loss() -> void:
	if Session.is_host and Session.is_in_session():
		AppLog.info("recovery", "DEV: simulated host loss.")
		var lobby: Dictionary = Session.lobby.duplicate()
		Session.drop_link()
		await Session.finish_leave("", Session.DEFAULT_ERROR_TITLE, "", true)
		RejoinRecord.save(lobby)  # as after a real crash: this PC can rejoin as a regular player


func diagnostics_text() -> String:
	var rs := Session.recovery
	var lines: PackedStringArray = ["Recovery: %s · epoch %d · %d interruptions, %d reconnects, %d host changes, %d handovers, %d failures" % [
		rs.summary(), Session.epoch, stats.interruptions, stats.reconnects, stats.migrations, stats.handovers, stats.failures]]
	if rs.last_error != "":
		lines.append("Last recovery error: %s" % rs.last_error)
	if last_choice != "":
		lines.append("Successor rule: %s" % last_choice)
	return "\n".join(lines)
