extends GameSystem
## PBZ-030 (GAME.md §7, EQ-02): host-validated firing. Autoload "Markers".
##
## The local player's MarkerTrigger decides when the held trigger fires (owner side, immediate);
## each shot goes to the host as one reliable request: sequence number, host-clock stamp
## (Session.host_msec()), origin (the eye, PlayerCharacter.aim_transform()) and unit direction.
## The host accepts it only for a player in play, through the player's ShotClock (sequence, clock
## window, spacing of at least one shot interval of the player's current Loadout) and a plausible
## origin and direction; accepted shots are announced with shot_fired (projectiles, PBZ-038 and
## PBZ-178; hopper and gas accounting, PBZ-031/PBZ-032). Refusals go back to the shooter
## (local_refused) and are logged at most once per second. The host never trusts the shooter's
## identity (transport sender, GameSystem.request_user) and floods are dropped by a rate budget.
##
## PBZ-031/PBZ-032: ammunition (MarkerAmmo: hopper and gas tank) is accounted by the host and predicted by the
## owner. The owner applies its own shots at once and keeps them in a log until the host has
## processed them; the host sends the owner its authoritative ammunition with the sequence number
## of the last event it processed (`_rpc_ammo`: at once after a refusal or a refill, otherwise at
## most every ACK_INTERVAL_MSEC while the owner fires); the owner adopts it and replays the
## events the host has not processed yet. Prediction and host agree exactly while shots are
## accepted; any difference is corrected by the next acknowledgement. Refills: a full hopper at the
## first shot of a match, after a respawn (void elimination) and when the build changes.
## PBZ-033: reloading (GAME.md §7.1) is an event of the same log: the owner starts its predicted
## reload at once (reload_local, host-clock stamp) and sends `_rpc_reload`; the host checks it
## like a shot without the spacing rule (ShotClock.check_event) and starts the authoritative
## reload. Completion is never a message: both sides apply it lazily before every later event
## (MarkerAmmo.advance at the event's stamp), so the hopper refills exactly once, at the same point
## of the event sequence on both sides, and the owner's display uses local_now(). A reload press
## while reloading or with a full hopper changes nothing and sends nothing. The host does not let a
## reload start earlier than the sender's round trip (plus `reload_age_margin_ms`) before it
## arrives, so back-dated stamps cannot shorten it.
## PBZ-034 (EQ-04, EQ-05): every event is accounted by one function, apply_event, on the host
## (authority), on the owner (prediction) and in the replay after an acknowledgement, one event at a
## time in sequence order, so concurrent firing and reloading always give the same result on both
## sides. A refill (respawn, build change) is a cut in host time: events stamped before it are
## refused BEFORE_REFILL and left out of the owner's replay, so nothing in flight at a respawn
## spends from the new hopper or starts a reload there.
## PBZ-035 (GAME.md §7.2, EQ-07): touching the refill zone of the player's own spawn restores the
## gas tank to full at once, as a third event of the same log (EVENT_GAS): the owner sees its player
## inside the zone (MatchWorld.in_refill_zone, no key, no wait), predicts the refill and sends
## `_rpc_refill_gas`; the host checks it like a reload and against its own view of the player's
## position (the zone grown by the shot-origin tolerance), then applies it in sequence order, so
## shots before and after it spend gas from the right tank. Idempotent: a full tank sends nothing;
## while the player stays inside, at most one refill per GAS_REFILL_INTERVAL_MSEC tops it up. The
## hopper and a running reload are never touched by it.
## Recovery: section "markers" = accepted shots per player (statistics; replicated on host
## changes); section "marker_ammo" = every player's ammunition with the time left of a running
## reload (new host only; each owner then gets an acknowledgement). The cadence itself is not carried over: after a host change the new
## host starts every player's ShotClock afresh (the owners keep their sequence numbers, and no
## accepted shot is ever sent twice, so nothing repeats).

## Host: an accepted shot: {seq, time (host ms), origin, direction (unit), loadout (Loadout), velocity
## (launch velocity, PBZ-037)}.
signal shot_fired(user_id: String, shot: Dictionary)
## Host: a refused shot (ShotClock.Refusal).
signal shot_refused(user_id: String, seq: int, reason: int)
## Owner: this peer's player fired (presentation: sound, animation; the host may still refuse it).
## PBZ-038: shot = {stamp (host ms), origin, direction (unit), loadout}: what the owner sent.
signal local_shot(seq: int, shot: Dictionary)
## Owner: the host refused one of this peer's shots.
signal local_refused(seq: int, reason: int)
## Host: a player's reload started (completes at host msec end_msec unless refilled first).
signal reload_started(user_id: String, end_msec: int)
## Owner: this peer's player started a reload (presentation: pod animation, sound).
signal local_reload(seq: int, duration_sec: float)
## Host: a player's gas tank was refilled at its spawn refill zone.
signal gas_refilled(user_id: String)
## Owner: this peer's player refilled its gas (presentation: refill sound and effect).
signal local_gas_refill(seq: int)

const SECTION_VERSION := 1
const AMMO_SECTION_VERSION := 1
## Host: longest wait before an owner hears that its events were processed (prunes its log).
const ACK_INTERVAL_MSEC := 500
## Owner: unacknowledged events kept for replay (20 shots/s for 12 s).
const MAX_PENDING_EVENTS := 256
## Owner event kinds in the pending log.
const EVENT_SHOT := 0
const EVENT_RELOAD := 1
const EVENT_GAS := 2
## PBZ-035: while the player stays in its refill zone, the shortest time between two refills.
const GAS_REFILL_INTERVAL_MSEC := 100
## apply_event: the reload starts at the event's own stamp (the host may start it later).
const AT_STAMP := -(1 << 62)
## Fire requests per second per player before the flood budget drops them (well above the fastest
## configured marker), and the burst a retransmission stall may deliver at once.
const FLOOD_PER_SECOND := 60.0
const FLOOD_BURST := 40.0
## Reload requests: the owner sends one per reload started (at most about two per second).
const RELOAD_FLOOD_PER_SECOND := 10.0
const RELOAD_FLOOD_BURST := 10.0
## Gas refill requests (at most one per GAS_REFILL_INTERVAL_MSEC while firing inside the zone).
const GAS_FLOOD_PER_SECOND := 20.0
const GAS_FLOOD_BURST := 20.0
## Largest plausible shot origin and direction values on the wire.
const MAX_COORDINATE := 100000.0
const MIN_DIRECTION_LENGTH := 0.9
const MAX_DIRECTION_LENGTH := 1.1

## Accepted shots per player this session (host authoritative; statistics).
var shots: Dictionary = {}
## PBZ-158: host time spent judging clients' fire requests (microseconds, accepted shots' listeners
## included) and the requests judged; read by the load profile (deltas between two readings).
var fire_usec := 0
var fire_requests := 0
## PBZ-158: shots accepted from the owner's latest reported position although away from the host's
## copy of the player (_check_aim), and the distances of the latest origin refused (for its log).
var origin_from_report := 0
var _origin_detail := ""
## Owner: shots fired by this peer and refusals received.
var local_fired := 0
var local_refusals := 0
var last_refusal := -1

## Owner: predicted ammunition of the local player (null before its first use in a match).
var local_ammo: MarkerAmmo
## Owner: acknowledgements applied (corrections that changed the prediction are counted apart).
var local_acks := 0
var local_corrections := 0
## Owner: gas refills this peer's player made at its refill zone (PBZ-035).
var local_gas_refills := 0

var _clocks: Dictionary = {}  # host: user_id -> ShotClock
var _clock_peers: Dictionary = {}  # host: user_id -> peer id the clock belongs to
var _ammo: Dictionary = {}  # host: user_id -> MarkerAmmo (authoritative)
var _processed: Dictionary = {}  # host: user_id -> sequence number of the last event processed
var _ack_due: Dictionary = {}  # host: user_id -> ticks msec when an acknowledgement is due
var _ack_version: Dictionary = {}  # host: user_id -> last acknowledgement version sent
var _ack_peers: Dictionary = {}  # host, PBZ-112: user_id -> the connection its last acknowledgement went to
var _seq := 0  # owner: sequence number of this peer's last event
var _pending: Array = []  # owner: [seq, kind, stamp, reload msec] events not acknowledged yet, oldest first
var _applied_version := 0  # owner: last acknowledgement applied (this authority epoch)
var _applied_epoch := -1
var _log_msec := -100000
var _gas_due := 0  # owner: ticks msec before which no further refill is sent while inside the zone


func _ready() -> void:
	super()
	StateSync.registry.register("marker_ammo", AMMO_SECTION_VERSION, _capture_ammo, _restore_ammo,
		{scope = StateRegistry.Scope.SESSION, depends_on = ["session", "builds"], validate = validate_ammo})
	Builds.changed.connect(_on_build_changed)
	WorldSync.player_eliminated.connect(_on_eliminated)
	Session.state_changed.connect(_on_state)
	Session.roster_changed.connect(_send_to_returning)
	WorldSync.player_removed.connect(_forget)
	(func() -> void: MatchArena.arena_replaced.connect(func(_serial: int) -> void: _reset_ammo())).call_deferred()  # PBZ-179: full again


func _process(_delta: float) -> void:
	if not Session.is_host or _ack_due.is_empty():
		return
	var now := Time.get_ticks_msec()
	for user: String in _ack_due.keys():
		if now >= int(_ack_due[user]):
			_send_ammo(user)


func _section_key() -> String:
	return "markers"


func _section_version() -> int:
	return SECTION_VERSION


func _capture_state() -> Variant:
	return {shots = shots.duplicate()}


func _validate_state(data: Variant) -> String:
	if not data is Dictionary or not (data as Dictionary).get("shots") is Dictionary:
		return "markers: not a dictionary"
	var table := (data as Dictionary).shots as Dictionary
	if table.size() > Product.HARD_MAX_PLAYERS * 4:
		return "markers: too many players"
	for user: Variant in table:
		if not Wire.is_user_id(user) or not Wire.is_int_in(table[user], 0, 1 << 40):
			return "markers: invalid entry"
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	shots.clear()
	var table := (data as Dictionary).shots as Dictionary
	for user: Variant in table:
		shots[str(user)] = int(table[user])
	if as_host:
		_clocks.clear()
		_clock_peers.clear()


func _reset_state() -> void:
	shots.clear()
	_clocks.clear()
	_clock_peers.clear()
	_seq = 0
	local_fired = 0
	local_refusals = 0
	last_refusal = -1
	_reset_ammo()


func _on_authority(_as_host: bool) -> void:
	_clocks.clear()
	_clock_peers.clear()
	_processed.clear()
	_ack_peers.clear()


## Every hopper starts full again (new match world, a new round's arena (PBZ-179), session end).
func _reset_ammo() -> void:
	_ammo.clear()
	_processed.clear()
	_ack_due.clear()
	_ack_version.clear()
	_ack_peers.clear()
	local_ammo = null
	_pending.clear()
	_applied_version = 0
	_applied_epoch = -1
	local_acks = 0
	local_corrections = 0
	local_gas_refills = 0
	_gas_due = 0


func _on_state(state: Session.State) -> void:
	if state == Session.State.STARTING or state == Session.State.LOADING:
		_reset_ammo()


# --- Owner -------------------------------------------------------------------------------------

## Owner: one shot of the local player, fired at host time stamp_msec (MarkerTrigger). False (and
## nothing sent) when the predicted hopper is empty.
func fire_local(player: PlayerCharacter, stamp_msec: float) -> bool:
	if local_ammo == null:
		local_ammo = MarkerAmmo.full(player.loadout)
	var stamp := roundi(stamp_msec)
	var next := predict(local_ammo, EVENT_SHOT, stamp)
	if next == null:
		return false
	local_ammo = next
	_seq += 1
	local_fired += 1
	_log_event(_seq, EVENT_SHOT, stamp, 0)
	# PBZ-038 (CMB-08): along the crosshair: the camera's view axis from the camera (the eye's
	# aim without a camera); the host checks the origin against the eye with its tolerance.
	var aim := player.crosshair_transform()
	var origin := aim.origin
	var direction := (-aim.basis.z).normalized()
	var seq := _seq
	local_shot.emit(seq, {stamp = stamp, origin = origin, direction = direction, loadout = player.loadout})
	if Session.is_host:
		var reason := host_fire(player.user_id, Session.local_peer_id(), seq, stamp, origin, direction)
		if reason != ShotClock.Refusal.OK:
			_local_refusal(seq, reason)
		return true
	WorldSync.send_gameplay(func() -> void: _rpc_fire.rpc_id(1, seq, stamp, origin, direction), true)
	return true


## Owner: firing is possible (a host clock to stamp with).
func can_stamp() -> bool:
	return Session.is_host or Session.host_clock.is_ready()


## PBZ-033 (GAME.md §7.1, EQ-03, EQ-05): the local player's reload press, stamped now in host time.
## Starts the predicted reload (duration of the player's loadout) and tells the host. Ignored, with
## nothing sent, while a reload runs or with a full hopper: repeated presses never restart it,
## refill twice or touch the gas. Firing goes on meanwhile with what is left in the hopper.
func reload_local(player: PlayerCharacter) -> bool:
	if player.loadout == null or not can_stamp():
		return false
	if local_ammo == null:
		local_ammo = MarkerAmmo.full(player.loadout)
	var stamp := roundi(Session.host_msec())
	var duration := reload_msec(player.loadout)
	var next := predict(local_ammo, EVENT_RELOAD, stamp, duration)
	if next == null:
		return false
	local_ammo = next
	_seq += 1
	_log_event(_seq, EVENT_RELOAD, stamp, duration)
	var seq := _seq
	local_reload.emit(seq, duration * 0.001)
	if Session.is_host:
		host_reload(player.user_id, Session.local_peer_id(), seq, stamp)
		return true
	WorldSync.send_gameplay(func() -> void: _rpc_reload.rpc_id(1, seq, stamp), true)
	return true


## PBZ-034: one event applied to an ammunition state, identically on the host (authority) and the
## owner (prediction, replay). An event stamped before the last refill changes nothing
## (BEFORE_REFILL). Otherwise a reload that has completed by the event's stamp refills first; then a
## shot spends one paintball and one gas (EMPTY or NO_GAS, nothing spent, when it cannot) or a reload
## starts at `start` (OK also when ignored: one already runs or the hopper is full) or (PBZ-035)
## the gas tank is filled (OK also when full already).
static func apply_event(ammo: MarkerAmmo, kind: int, stamp: int, duration_msec: int = 0, start: int = AT_STAMP) -> ShotClock.Refusal:
	if ammo.before_fill(stamp):
		return ShotClock.Refusal.BEFORE_REFILL
	var at := stamp if start == AT_STAMP else start
	ammo.advance(at)
	if kind == EVENT_RELOAD:
		ammo.start_reload(at, duration_msec)
		return ShotClock.Refusal.OK
	if kind == EVENT_GAS:
		ammo.refill_gas()
		return ShotClock.Refusal.OK
	if not ammo.can_fire():
		return ShotClock.Refusal.EMPTY if ammo.lack() == MarkerAmmo.Lack.PAINT else ShotClock.Refusal.NO_GAS
	ammo.spend()
	return ShotClock.Refusal.OK


## Owner: `ammo` after one more event of this player, or null when that event would be refused
## or ignored, so it is not sent. The prediction then stays unchanged (fuzzing found that applying
## a reload completion for an event never sent made the owner run ahead of the host's state).
static func predict(ammo: MarkerAmmo, kind: int, stamp: int, duration_msec: int = 0) -> MarkerAmmo:
	var next := ammo.copy()
	if kind == EVENT_RELOAD:
		return next if _starts_reload(next, stamp, duration_msec) else null
	if kind == EVENT_GAS:
		var before := next.gas
		return next if apply_event(next, EVENT_GAS, stamp) == ShotClock.Refusal.OK and next.gas > before else null
	return next if apply_event(next, EVENT_SHOT, stamp) == ShotClock.Refusal.OK else null


## A reload event that starts a new reload (not one ignored as pointless or stale).
static func _starts_reload(ammo: MarkerAmmo, stamp: int, duration_msec: int, start: int = AT_STAMP) -> bool:
	var before := ammo.reload_end
	return apply_event(ammo, EVENT_RELOAD, stamp, duration_msec, start) == ShotClock.Refusal.OK and ammo.reloading() \
		and ammo.reload_end != before


## PBZ-035 (GAME.md §7.2, EQ-07): the local player touching its own spawn's refill zone with less
## than a full tank refills it at once (no key, no wait): predicted now and sent to the host. A full
## tank sends nothing; staying inside tops it up at most every GAS_REFILL_INTERVAL_MSEC; entering
## again after leaving refills immediately.
func touch_refill(player: PlayerCharacter) -> void:
	var world := WorldSync.world
	if local_ammo == null or world == null or not can_stamp() \
			or not world.in_refill_zone(world.assigned_spawn(player.user_id), MatchWorld.refill_point(player)):
		_gas_due = 0
		return
	var ticks := Time.get_ticks_msec()
	if ticks < _gas_due:
		return
	var stamp := roundi(Session.host_msec())
	var next := predict(local_ammo, EVENT_GAS, stamp)
	if next == null:
		return
	_gas_due = ticks + GAS_REFILL_INTERVAL_MSEC
	local_ammo = next
	_seq += 1
	local_gas_refills += 1
	_log_event(_seq, EVENT_GAS, stamp, 0)
	var seq := _seq
	local_gas_refill.emit(seq)
	if Session.is_host:
		host_refill_gas(player.user_id, Session.local_peer_id(), seq, stamp)
		return
	WorldSync.send_gameplay(func() -> void: _rpc_refill_gas.rpc_id(1, seq, stamp), true)


## Reload duration of a loadout in whole milliseconds (the same on the owner and the host).
static func reload_msec(loadout: Loadout) -> int:
	return roundi(loadout.reload_seconds() * 1000.0)


## Owner: the predicted ammunition as it stands now (a reload completed by now applied), for the
## HUD and diagnostics; null before the first use in a match. The prediction itself only changes
## at events, exactly as the host's.
func local_now() -> MarkerAmmo:
	if local_ammo == null:
		return null
	var view := local_ammo.copy()
	view.advance(Session.host_msec())
	return view


func _log_event(seq: int, kind: int, stamp: int, duration: int) -> void:
	_pending.append([seq, kind, stamp, duration])
	if _pending.size() > MAX_PENDING_EVENTS:
		_pending.pop_front()


@rpc("authority", "call_remote", "reliable")
func _rpc_refused(seq: Variant, reason: Variant) -> void:
	if Session.is_host or not Wire.is_int_in(seq, 0, 1 << 40) or not Wire.is_int_in(reason, 0, ShotClock.Refusal.size() - 1):
		return
	_local_refusal(int(seq), int(reason))


func _local_refusal(seq: int, reason: int) -> void:
	local_refusals += 1
	last_refusal = reason
	local_refused.emit(seq, reason)


## Owner: the host's ammunition after processing this peer's events up to `ack_seq`; `refill` =
## the host changed it on its own (respawn, build change, new host), so a difference is expected.
@rpc("authority", "call_remote", "reliable")
func _rpc_ammo(version: Variant, ack_seq: Variant, data: Variant, refill: Variant) -> void:
	if Session.is_host or not Wire.is_int_in(version, 1, 1 << 40) or not Wire.is_int_in(ack_seq, 0, 1 << 40) or not refill is bool:
		return
	apply_ammo(int(version), int(ack_seq), data, bool(refill))


## Owner: adopts the host's ammunition at `ack_seq` and replays the later events of this peer
## (prediction). Older versions of the same authority epoch are ignored.
func apply_ammo(version: int, ack_seq: int, data: Variant, refill: bool = false) -> void:
	var authoritative := MarkerAmmo.from_wire(data)
	if authoritative == null:
		AppLog.warn("combat", "Ignored malformed ammunition from the host.")
		return
	if _applied_epoch == Session.epoch and version <= _applied_version:
		return
	_applied_epoch = Session.epoch
	_applied_version = version
	while not _pending.is_empty() and int(_pending[0][0]) <= ack_seq:
		_pending.pop_front()
	var predicted := authoritative.copy()
	for event: Array in _pending:
		apply_event(predicted, int(event[1]), int(event[2]), int(event[3]))
	local_acks += 1
	if local_ammo != null and not refill and not local_ammo.equals(predicted):
		local_corrections += 1
	local_ammo = predicted


# --- Host --------------------------------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _rpc_fire(seq: Variant, stamp: Variant, origin: Variant, direction: Variant) -> void:
	var user := request_user()
	if user == "" or not allow_request(user, "fire", FLOOD_PER_SECOND, FLOOD_BURST):
		return
	if not Wire.is_int_in(seq, 1, 1 << 40) or not Wire.is_int_in(stamp, -(1 << 40), 1 << 40) \
			or not Wire.is_vector3(origin, MAX_COORDINATE) or not Wire.is_vector3(direction, MAX_DIRECTION_LENGTH):
		_log_refusal(user, "malformed fire request")
		return
	var peer := multiplayer.get_remote_sender_id()
	var t0 := Time.get_ticks_usec()
	var reason := host_fire(user, peer, int(seq), int(stamp), origin, direction)
	fire_usec += Time.get_ticks_usec() - t0  # PBZ-158
	fire_requests += 1
	if reason != ShotClock.Refusal.OK and Session.link_up():
		var refused_seq := int(seq)
		WorldSync.send_gameplay(func() -> void: _rpc_refused.rpc_id(peer, refused_seq, reason), true)


## Host: judges one shot of `user` (sent by `peer`); emits shot_fired when accepted.
func host_fire(user: String, peer: int, seq: int, stamp: int, origin: Vector3, direction: Vector3) -> ShotClock.Refusal:
	if not Session.is_host:
		return ShotClock.Refusal.NOT_PLAYING
	var clock := _clock_for(user, peer)
	var player: PlayerCharacter = WorldSync.players.get(user)
	var now := Session.host_msec()
	var loadout := Builds.loadout(user)
	var reason := ShotClock.Refusal.NOT_PLAYING
	if player != null and Session.state == Session.State.ACTIVE and not Session.is_frozen() and not Session.is_away(user):
		if not MatchPhases.fire_allowed(float(stamp)):
			reason = ShotClock.Refusal.OUT_OF_ROUND  # PBZ-051: before the start, after the round's end, between rounds
		elif Respawns.is_respawning(user):
			reason = ShotClock.Refusal.RESPAWNING  # PBZ-053: no control during the countdown
		else:
			reason = clock.check(seq, float(stamp), now, loadout.shot_interval() * 1000.0, float(Product.online("shot_max_age_ms", 1000.0)),
				float(Product.online("shot_max_lead_ms", 150.0)))
	if reason == ShotClock.Refusal.OK:
		reason = _check_aim(player, origin, direction, maxf(0.0, now - float(stamp)) * 0.001)
	var ammo := ammo_of(user)
	if reason == ShotClock.Refusal.OK:
		reason = apply_event(ammo, EVENT_SHOT, stamp)  # PBZ-034: the one accounting step (spends when OK)
	if seq > int(_processed.get(user, 0)):
		_processed[user] = seq
	if reason != ShotClock.Refusal.OK:
		clock.refuse(seq)
		shot_refused.emit(user, seq, reason)
		_log_refusal(user, ShotClock.refusal_text(reason) + (" (%s)" % _origin_detail if reason == ShotClock.Refusal.BAD_ORIGIN else ""))
		_send_ammo(user)  # the owner predicted this shot: correct it now
		return reason
	if not _ack_due.has(user):
		_ack_due[user] = Time.get_ticks_msec() + ACK_INTERVAL_MSEC
	clock.accept(seq, float(stamp))
	shots[user] = int(shots.get(user, 0)) + 1
	# PBZ-037: the launch velocity comes from the host's copy of the build (the barrel's speed along
	# the exact aim); the request carries no speed.
	shot_fired.emit(user, {seq = seq, time = stamp, origin = origin, direction = direction.normalized(), loadout = loadout,
		velocity = Ballistics.launch_velocity(direction, loadout.launch_speed())})
	return ShotClock.Refusal.OK


@rpc("any_peer", "call_remote", "reliable")
func _rpc_reload(seq: Variant, stamp: Variant) -> void:
	var user := request_user()
	if user == "" or not allow_request(user, "reload", RELOAD_FLOOD_PER_SECOND, RELOAD_FLOOD_BURST):
		return
	if not Wire.is_int_in(seq, 1, 1 << 40) or not Wire.is_int_in(stamp, -(1 << 40), 1 << 40):
		_log_refusal(user, "malformed request", "a reload")
		return
	host_reload(user, multiplayer.get_remote_sender_id(), int(seq), int(stamp))


## Host: judges one reload request of `user` (sent by `peer`); true when a reload started. The
## request is checked like a shot without the spacing rule (in play, sequence, clock window). Its
## start is never earlier than the sender's round trip plus `reload_age_margin_ms` before now (a
## back-dated stamp cannot shorten the reload). A press the host finds pointless (reloading
## already, full hopper) and a refused request start nothing; the owner, which predicted a start,
## is corrected at once.
func host_reload(user: String, peer: int, seq: int, stamp: int) -> bool:
	if not Session.is_host:
		return false
	var clock := _clock_for(user, peer)
	var now := Session.host_msec()
	var reason := ShotClock.Refusal.NOT_PLAYING
	if WorldSync.players.has(user) and Session.state == Session.State.ACTIVE and not Session.is_frozen() and not Session.is_away(user):
		reason = clock.check_event(seq, float(stamp), now, float(Product.online("shot_max_age_ms", 1000.0)),
			float(Product.online("shot_max_lead_ms", 150.0)))
	clock.note_event(seq)
	if seq > int(_processed.get(user, 0)):
		_processed[user] = seq
	var ammo := ammo_of(user)
	var started := false
	if reason == ShotClock.Refusal.OK and ammo.before_fill(stamp):
		reason = ShotClock.Refusal.BEFORE_REFILL
	if reason == ShotClock.Refusal.OK:
		var earliest := roundi(now - float(Session.pings.get(user, 0)) - float(Product.online("reload_age_margin_ms", 250.0)))
		started = _starts_reload(ammo, stamp, reload_msec(Builds.loadout(user)), maxi(stamp, earliest))
	else:
		_log_refusal(user, ShotClock.refusal_text(reason), "a reload")
	if not started or _start_differs(ammo, stamp, user):
		_send_ammo(user)  # the owner predicted another start: correct it now
	elif not _ack_due.has(user):
		_ack_due[user] = Time.get_ticks_msec() + ACK_INTERVAL_MSEC
	if started:
		Session.mark_session_dirty()  # a running reload survives a host change
		reload_started.emit(user, ammo.reload_end)
	return started


@rpc("any_peer", "call_remote", "reliable")
func _rpc_refill_gas(seq: Variant, stamp: Variant) -> void:
	var user := request_user()
	if user == "" or not allow_request(user, "gas", GAS_FLOOD_PER_SECOND, GAS_FLOOD_BURST):
		return
	if not Wire.is_int_in(seq, 1, 1 << 40) or not Wire.is_int_in(stamp, -(1 << 40), 1 << 40):
		_log_refusal(user, "malformed request", "a gas refill")
		return
	host_refill_gas(user, multiplayer.get_remote_sender_id(), int(seq), int(stamp))


## Host: judges one gas refill of `user` (sent by `peer`): in play, sequence and clock window
## (ShotClock.check_event), and the host's view of the player inside the refill zone of its own
## assigned spawn, grown by the shot-origin tolerance for a position seen late. Applied in sequence
## order (apply_event); a refused refill is corrected at once by an acknowledgement.
func host_refill_gas(user: String, peer: int, seq: int, stamp: int) -> ShotClock.Refusal:
	if not Session.is_host:
		return ShotClock.Refusal.NOT_PLAYING
	var clock := _clock_for(user, peer)
	var player: PlayerCharacter = WorldSync.players.get(user)
	var now := Session.host_msec()
	var reason := ShotClock.Refusal.NOT_PLAYING
	if player != null and Session.state == Session.State.ACTIVE and not Session.is_frozen() and not Session.is_away(user):
		reason = clock.check_event(seq, float(stamp), now, float(Product.online("shot_max_age_ms", 1000.0)),
			float(Product.online("shot_max_lead_ms", 150.0)))
	clock.note_event(seq)
	if seq > int(_processed.get(user, 0)):
		_processed[user] = seq
	if reason == ShotClock.Refusal.OK:
		var world := WorldSync.world
		var age := maxf(0.0, now - float(stamp)) * 0.001
		var margin := float(Product.online("shot_origin_tolerance_m", 2.0)) + player.velocity.length() * (age + 0.25)
		if world == null or not world.in_refill_zone(world.assigned_spawn(user), MatchWorld.refill_point(player), margin):
			reason = ShotClock.Refusal.NOT_IN_ZONE
	if reason == ShotClock.Refusal.OK:
		reason = apply_event(ammo_of(user), EVENT_GAS, stamp)
	if reason != ShotClock.Refusal.OK:
		_log_refusal(user, ShotClock.refusal_text(reason), "a gas refill")
		_send_ammo(user)  # the owner predicted a full tank: correct it now
		return reason
	if not _ack_due.has(user):
		_ack_due[user] = Time.get_ticks_msec() + ACK_INTERVAL_MSEC
	gas_refilled.emit(user)
	return ShotClock.Refusal.OK


## Host: the reload just started does not end where the owner's prediction (from `stamp`) does.
func _start_differs(ammo: MarkerAmmo, stamp: int, user: String) -> bool:
	return ammo.reload_end != stamp + reload_msec(Builds.loadout(user))


## A unit direction, and an origin near where the host sees the player's eye (it may lag the
## owner by the network delay and interpolation: tolerance grows with speed and shot age).
## PBZ-158: or near the eye where the owner's latest accepted state puts it (WorldSync.reported_motion):
## the host's copy of a remote player trails that state by the interpolation delay, so right after a
## knockback, a dodge or a portal the owner fires from beyond the copy's tolerance. That state passed
## the host's movement checks, so accepting it admits no position the host did not already accept.
func _check_aim(player: PlayerCharacter, origin: Vector3, direction: Vector3, age_sec: float) -> ShotClock.Refusal:
	var length := direction.length()
	if not direction.is_finite() or length < MIN_DIRECTION_LENGTH or length > MAX_DIRECTION_LENGTH:
		return ShotClock.Refusal.BAD_AIM
	if not origin.is_finite():
		_origin_detail = "not a position"
		return ShotClock.Refusal.BAD_ORIGIN
	var base := float(Product.online("shot_origin_tolerance_m", 2.0))
	var eye := player.aim_transform().origin
	var tolerance := base + player.velocity.length() * (age_sec + 0.25)
	if origin.distance_to(eye) <= tolerance:
		return ShotClock.Refusal.OK
	var reported := WorldSync.reported_motion(player.user_id)
	var reported_text := "no reported state"
	if not reported.is_empty():
		var reported_eye: Vector3 = (reported.pos as Vector3) + (eye - player.global_position)
		var reported_tolerance := base + (reported.vel as Vector3).length() * (age_sec + 0.25)
		if origin.distance_to(reported_eye) <= reported_tolerance:
			origin_from_report += 1
			return ShotClock.Refusal.OK
		reported_text = "%.1f m from its latest state, tolerance %.1f m" % [origin.distance_to(reported_eye), reported_tolerance]
	_origin_detail = "%.1f m from the host's copy, tolerance %.1f m; %s; shot %.0f ms old" % [origin.distance_to(eye), tolerance, reported_text,
		age_sec * 1000.0]
	return ShotClock.Refusal.BAD_ORIGIN


## Host, PBZ-116 (NET-04): a player who left the roster (left, reservation expired, kicked): its
## ammunition and shot clock go (it can only come back as a new player of a new match).
func _forget(user: String) -> void:
	_ammo.erase(user)
	_clocks.erase(user)
	_clock_peers.erase(user)
	_processed.erase(user)
	_ack_due.erase(user)
	_ack_peers.erase(user)


## The player's ShotClock; a request from another connection (reconnection, a restarted game)
## starts a fresh one, since that connection numbers its shots from 1 again.
func _clock_for(user: String, peer: int) -> ShotClock:
	if not _clocks.has(user) or int(_clock_peers.get(user, 0)) != peer:
		_clocks[user] = ShotClock.new()
		_clock_peers[user] = peer
		_processed.erase(user)
	return _clocks[user]


func clock_of(user: String) -> ShotClock:
	return _clocks.get(user)


## Host: the player's authoritative ammunition (a full hopper the first time in a match).
func ammo_of(user: String) -> MarkerAmmo:
	if not _ammo.has(user):
		_ammo[user] = MarkerAmmo.full(Builds.loadout(user))
	return _ammo[user]


## Host: full hopper for the player's current build (respawn, build change), told to the owner.
func host_refill(user: String) -> void:
	if not Session.is_host or user == "":
		return
	ammo_of(user).fill(Builds.loadout(user), roundi(Session.host_msec()))  # PBZ-034: a cut in host time
	Session.mark_session_dirty()
	_send_ammo(user, true)


## Host: tells the owner its authoritative ammunition and the last event processed (`refill`: the
## host changed it on its own).
func _send_ammo(user: String, refill: bool = false) -> void:
	_ack_due.erase(user)
	if not Session.is_host or not _ammo.has(user):
		return
	var version := int(_ack_version.get(user, 0)) + 1
	_ack_version[user] = version
	var ack := int(_processed.get(user, 0))
	var data := (_ammo[user] as MarkerAmmo).to_wire()
	if user == Session.local_user_id():
		apply_ammo(version, ack, data, refill)
		return
	var peer := int((Session.roster.get(user, {}) as Dictionary).get("peer_id", 0))
	if peer > 1 and Session.link_up() and multiplayer.get_peers().has(peer):
		_ack_peers[user] = peer
		WorldSync.send_gameplay(func() -> void: _rpc_ammo.rpc_id(peer, version, ack, data, refill), true)


## Host, PBZ-112 (NET-03, NET-06): a player synchronized on a new connection (a reconnection, a
## restarted game, every follower after a host migration) hears its authoritative ammunition at
## once, as a host refill: its hopper, tank and running reload, never the full hopper its owner
## assumes before its first acknowledgement. Players whose ammunition was never touched are full on
## both sides and get nothing.
func _send_to_returning() -> void:
	if not Session.is_host:
		return
	for user: String in _ammo:
		var entry: Dictionary = Session.roster.get(user, {})
		if entry.is_empty() or user == Session.local_user_id() or bool(entry.get("away", false)) or not bool(entry.get("loaded", false)):
			continue
		var peer := int(entry.get("peer_id", 0))
		if peer > 1 and int(_ack_peers.get(user, 0)) != peer and multiplayer.get_peers().has(peer):
			_send_ammo(user, true)


## PBZ-065 (EQ-10): a purchase that changes the hopper or tank capacity adapts the capacities and
## keeps the current paintballs, gas and reload (MarkerAmmo.adapt): no upgrade restores ammunition
## (BALANCE.md §6); spawning, respawning and the next round's start refill everything. Other
## upgrades (marker tier, feed, propellant, barrel, reload speed) change nothing here: firing reads
## the loadout at each shot.
func _on_build_changed(user: String) -> void:
	if not Session.is_host or not _ammo.has(user):
		return
	if (_ammo[user] as MarkerAmmo).adapt(Builds.loadout(user)):
		Session.mark_session_dirty()
		_send_ammo(user, true)


func _on_eliminated(user: String, _cause: StringName) -> void:
	if Session.is_host:
		# GAME.md §7.2, §11: respawning restores the hopper and the gas (and ends a reload). PBZ-054:
		# done as the death places the player at its spawn, so it waits there with full resources and
		# the respawn itself carries no ammunition message (a shot right after it never races a refill).
		host_refill(user)


# --- Ammunition section (new host only) ------------------------------------------------------------

func _capture_ammo(_ctx: Dictionary) -> Variant:
	if not Session.is_host:
		return null
	var out := {}
	var now := Session.host_msec()
	for user: String in _ammo:
		out[user] = (_ammo[user] as MarkerAmmo).to_section(now)
	return out


func _restore_ammo(data: Variant, ctx: Dictionary) -> void:
	if not ctx.get("as_host", false) or validate_ammo(data) != "":
		return
	_ammo.clear()
	_processed.clear()
	# PBZ-112: the new host's own clock is the host time from now on. A takeover restores before this
	# peer is the host, while its estimate of the lost host's clock is reset (host_msec() NAN), which
	# would turn every running reload and refill cut into an absurd time.
	var now := float(Time.get_ticks_msec())
	for user: Variant in data:
		_ammo[str(user)] = MarkerAmmo.from_section((data as Dictionary)[user], now)
	for user: String in _ammo:
		_send_ammo(user, true)


static func validate_ammo(data: Variant) -> String:
	if data == null:
		return ""
	if not data is Dictionary or (data as Dictionary).size() > Product.HARD_MAX_PLAYERS * 4:
		return "marker_ammo: not a dictionary"
	for user: Variant in data:
		var ammo := MarkerAmmo.from_wire((data as Dictionary)[user])
		if not Wire.is_user_id(user) or ammo == null or ammo.reload_end > MarkerAmmo.MAX_RELOAD_MSEC or ammo.filled_at > 1 << 40:
			return "marker_ammo: invalid entry"
	return ""


func _log_refusal(user: String, text: String, what: String = "a shot") -> void:
	var now := Time.get_ticks_msec()
	if now - _log_msec < 1000:
		return
	_log_msec = now
	AppLog.warn("combat", "Refused %s from %s: %s." % [what, str((Session.roster.get(user, {}) as Dictionary).get("name", user)), text])


## F3: this peer's firing, ammunition and the host clock (the host also shows its accepted shots).
func describe() -> String:
	var clock := "host" if Session.is_host else ("%+.0f ms" % Session.host_clock.offset() if Session.host_clock.is_ready() else "waiting")
	var accepted := 0
	for user: String in shots:
		accepted += int(shots[user])
	var player := WorldSync.local_player()
	var propellant := ""
	if player != null and player.loadout != null:
		propellant = " · %s, vapour %.2f" % [player.loadout.propellant_name(), player.vapor_intensity()]
	return "%s%s · %d fired, %d refused%s · %d pending, %d corrections · clock %s%s" % [
		local_now().describe(Session.host_msec()) if local_ammo != null else "hopper full", propellant, local_fired, local_refusals,
		(" (last: %s)" % ShotClock.refusal_text(last_refusal)) if last_refusal >= 0 else "", _pending.size(), local_corrections, clock,
		(" · accepted from everyone %d" % accepted) if Session.is_host else ""]
