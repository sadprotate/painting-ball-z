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
## Recovery: section "markers" = accepted shots per player (statistics); the cadence itself is not
## carried over: after a host change the new host starts every player's ShotClock afresh (the
## owners keep their sequence numbers, and no accepted shot is ever sent twice, so nothing repeats).

## Host: an accepted shot: {seq, time (host ms), origin, direction (unit), loadout (Loadout)}.
signal shot_fired(user_id: String, shot: Dictionary)
## Host: a refused shot (ShotClock.Refusal).
signal shot_refused(user_id: String, seq: int, reason: int)
## Owner: this peer's player fired (presentation: sound, animation; the host may still refuse it).
signal local_shot(seq: int)
## Owner: the host refused one of this peer's shots.
signal local_refused(seq: int, reason: int)

const SECTION_VERSION := 1
## Fire requests per second per player before the flood budget drops them (well above the fastest
## configured marker), and the burst a retransmission stall may deliver at once.
const FLOOD_PER_SECOND := 60.0
const FLOOD_BURST := 40.0
## Largest plausible shot origin and direction values on the wire.
const MAX_COORDINATE := 100000.0
const MIN_DIRECTION_LENGTH := 0.9
const MAX_DIRECTION_LENGTH := 1.1

## Accepted shots per player this session (host authoritative; statistics).
var shots: Dictionary = {}
## Owner: shots fired by this peer and refusals received.
var local_fired := 0
var local_refusals := 0
var last_refusal := -1

var _clocks: Dictionary = {}  # host: user_id -> ShotClock
var _clock_peers: Dictionary = {}  # host: user_id -> peer id the clock belongs to
var _seq := 0  # owner: sequence number of this peer's last shot
var _log_msec := -100000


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


func _on_authority(_as_host: bool) -> void:
	_clocks.clear()
	_clock_peers.clear()


# --- Owner -------------------------------------------------------------------------------------

## Owner: one shot of the local player, fired at host time stamp_msec (MarkerTrigger).
func fire_local(player: PlayerCharacter, stamp_msec: float) -> void:
	_seq += 1
	local_fired += 1
	var aim := player.aim_transform()
	var origin := aim.origin
	var direction := (-aim.basis.z).normalized()
	var seq := _seq
	var stamp := roundi(stamp_msec)
	local_shot.emit(seq)
	if Session.is_host:
		var reason := host_fire(player.user_id, Session.local_peer_id(), seq, stamp, origin, direction)
		if reason != ShotClock.Refusal.OK:
			_local_refusal(seq, reason)
		return
	WorldSync.send_gameplay(func() -> void: _rpc_fire.rpc_id(1, seq, stamp, origin, direction), true)


## Owner: firing is possible (a host clock to stamp with).
func can_stamp() -> bool:
	return Session.is_host or Session.host_clock.is_ready()


@rpc("authority", "call_remote", "reliable")
func _rpc_refused(seq: Variant, reason: Variant) -> void:
	if Session.is_host or not Wire.is_int_in(seq, 0, 1 << 40) or not Wire.is_int_in(reason, 0, ShotClock.Refusal.size() - 1):
		return
	_local_refusal(int(seq), int(reason))


func _local_refusal(seq: int, reason: int) -> void:
	local_refusals += 1
	last_refusal = reason
	local_refused.emit(seq, reason)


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
	var reason := host_fire(user, peer, int(seq), int(stamp), origin, direction)
	if reason != ShotClock.Refusal.OK and Session.link_up():
		_rpc_refused.rpc_id(peer, int(seq), reason)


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
		reason = clock.check(seq, float(stamp), now, loadout.shot_interval() * 1000.0, float(Product.online("shot_max_age_ms", 1000.0)),
			float(Product.online("shot_max_lead_ms", 150.0)))
	if reason == ShotClock.Refusal.OK:
		reason = _check_aim(player, origin, direction, maxf(0.0, now - float(stamp)) * 0.001)
	if reason != ShotClock.Refusal.OK:
		clock.refuse(seq)
		shot_refused.emit(user, seq, reason)
		_log_refusal(user, ShotClock.refusal_text(reason))
		return reason
	clock.accept(seq, float(stamp))
	shots[user] = int(shots.get(user, 0)) + 1
	shot_fired.emit(user, {seq = seq, time = stamp, origin = origin, direction = direction.normalized(), loadout = loadout})
	return ShotClock.Refusal.OK


## A unit direction, and an origin near where the host sees the player's eye (it may lag the
## owner by the network delay and interpolation: tolerance grows with speed and shot age).
func _check_aim(player: PlayerCharacter, origin: Vector3, direction: Vector3, age_sec: float) -> ShotClock.Refusal:
	var length := direction.length()
	if not direction.is_finite() or length < MIN_DIRECTION_LENGTH or length > MAX_DIRECTION_LENGTH:
		return ShotClock.Refusal.BAD_AIM
	var tolerance := float(Product.online("shot_origin_tolerance_m", 2.0)) + player.velocity.length() * (age_sec + 0.25)
	if not origin.is_finite() or origin.distance_to(player.aim_transform().origin) > tolerance:
		return ShotClock.Refusal.BAD_ORIGIN
	return ShotClock.Refusal.OK


## The player's ShotClock; a request from another connection (reconnection, a restarted game)
## starts a fresh one, since that connection numbers its shots from 1 again.
func _clock_for(user: String, peer: int) -> ShotClock:
	if not _clocks.has(user) or int(_clock_peers.get(user, 0)) != peer:
		_clocks[user] = ShotClock.new()
		_clock_peers[user] = peer
	return _clocks[user]


func clock_of(user: String) -> ShotClock:
	return _clocks.get(user)


func _log_refusal(user: String, text: String) -> void:
	var now := Time.get_ticks_msec()
	if now - _log_msec < 1000:
		return
	_log_msec = now
	AppLog.warn("combat", "Refused a shot from %s: %s." % [str((Session.roster.get(user, {}) as Dictionary).get("name", user)), text])


## F3: this peer's firing and the host clock (the host also shows its accepted shots).
func describe() -> String:
	var clock := "host" if Session.is_host else ("%+.0f ms" % Session.host_clock.offset() if Session.host_clock.is_ready() else "waiting")
	var accepted := 0
	for user: String in shots:
		accepted += int(shots[user])
	return "%d fired, %d refused%s · clock %s%s" % [local_fired, local_refusals,
		(" (last: %s)" % ShotClock.refusal_text(last_refusal)) if last_refusal >= 0 else "", clock,
		(" · accepted from everyone %d" % accepted) if Session.is_host else ""]
