extends GameSystem
## Respawns (autoload, PBZ-053; GAME.md §11, BALANCE.md §2, SES-04; match.md "Death and
## respawn"): the respawn countdown after every gameplay death, then (PBZ-055) spawn protection.
##
## Host: a death (Combat: direct elimination or environmental) puts the player at its fixed
## assigned spawn (WorldSync.eliminate) and starts its countdown (`respawn_seconds`, 3 s; developer
## `--respawn-seconds=S`, 0 = at once). While it counts down the player is respawning on every
## peer: no control (held like the match hold: no movement, firing, reload, refill or interaction;
## looking around stays free), not a target (Projectiles records no pose for it, Combat ignores it),
## not an obstacle (no collision or contact push with other characters) and not a scoring
## participant; its character blinks. A respawning player cannot die again. At the end the host
## begins the player's next life (Combat.begin_life: a life begins at the respawn, so shots fired
## during the countdown are stale) and control returns (`respawned`). PBZ-054: the death already
## refilled the hopper and gas and reset the dodge and jump charges (Markers,
## WorldSync.reset_life_record, PlayerCharacter.reset_life), so the player waits with full resources;
## purchased upgrades are never touched. A new arena ends every countdown (everyone begins a new
## life there); a player who leaves the roster drops its countdown; a reserved (away) player's
## countdown runs on.
##
## PBZ-116 (NET-04): a reserved (away) player's character is out of play on every peer while it is
## away (PlayerCharacter.set_away, applied here with the other out-of-play states at every roster
## change): hidden, no obstacle, no target (Projectiles, Combat), no bridge trigger (Collapses), no
## zone occupant or loot collector (Objectives, LootPickups), so its frozen body can neither be
## farmed for hits nor block anyone; it is back in play the moment the player is back.
##
## PBZ-055 (GAME.md §11, BALANCE.md §2, §4, SES-05, SES-06; match.md "Spawn protection"): every
## respawn begins `protection_seconds` (3 s; developer `--protection-seconds=S`, 0 = none) of spawn
## protection, which ends early the moment the host accepts a shot of the player (Markers.shot_fired:
## host-confirmed fire) and at any death. It blocks only other players' effects: their hits never
## count (Combat Outcome.PROTECTED: no chain, score or elimination) and their impacts never push it
## (friendly boosts included). Own effects still apply, and environmental hazards still kill (such a
## death is uncredited). Until it ends the player neither scores nor contests an objective zone
## (Objectives asks `is_protected`, PBZ-106) and may collect loot. Shown on every peer: a translucent
## shell on the character (PlayerCharacter.set_protected; not in the owner's own first-person view)
## and the owner's HUD line "Protected 3" … 1, hidden at once when the owner fires (predicted from
## Markers.local_shot). PBZ-139: the shield's look and its flicker in the last second (set here every
## frame), and the owner's respawn view, countdown ring and protection badge (RespawnCues).
##
## Replication (GameSystem, reliable): {n serial, u {user: ms left}, p {user: ms of protection left}}
## at every change; clients keep the ends in their own clock. Recovery: section "respawns" (after
## "match_arena"); a new host keeps its own estimate of each countdown and protection and takes the
## capture only when it is newer than its replica, for players its replica did not count. A frozen
## session neither respawns anybody nor ends a protection until the freeze ends. A reconnection never
## grants protection: it begins only at a respawn (an away player's countdown and protection run on).

## Every peer: a countdown began (the player died and waits at its spawn).
signal respawn_started(user_id: String)
## Every peer: the countdown ended; control returns (host: the new life began).
signal respawned(user_id: String)
## Every peer, PBZ-055: spawn protection began (on = true) or ended (on = false).
signal protection_changed(user_id: String, on: bool)

const SECTION := "respawns"
const MAX_LEFT_MS := 60000
const MAX_TRACKED := 64
const MAX_SERIAL := 1 << 40
## Blinking of a respawning character (toggles per second / 2).
const BLINK_HZ := 6.0
## "GO" after the local player's countdown (seconds).
const GO_SECONDS := 0.7

## Every peer: user -> this PC's Time.get_ticks_msec() at which the countdown ends.
var counting: Dictionary = {}
## Every peer, PBZ-055: user -> this PC's Time.get_ticks_msec() at which the spawn protection ends.
var protected_until: Dictionary = {}
## Host publication serial (clients: the last one received).
var serial := 0
var stats := {countdowns = 0, respawns = 0, instant = 0, cleared = 0, takeovers = 0, protections = 0, protection_fired = 0,
	protection_expired = 0, protection_died = 0}
var _go_until := 0
var _blink_on := true
var _fired_local := false  # owner, PBZ-055: fired since its protection began (the HUD hides at once)


func _ready() -> void:
	super._ready()
	Session.state_changed.connect(_on_match_state)
	Session.roster_changed.connect(_on_roster)
	MatchArena.arena_replaced.connect(func(_arena: int) -> void: _clear_all())
	WorldSync.player_added.connect(func(player: PlayerCharacter) -> void: _present(player.user_id))
	Markers.shot_fired.connect(func(user: String, _shot: Dictionary) -> void: _on_shot_accepted(user))
	Markers.local_shot.connect(func(_seq: int, _shot: Dictionary) -> void: _on_local_shot())


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "game_ids", "match_phases", "match_arena"]


func _capture_state() -> Variant:
	var now := Time.get_ticks_msec()
	return {n = serial, u = _left_of(counting, now), p = _left_of(protected_until, now)}


static func _left_of(ends: Dictionary, now: int) -> Dictionary:
	var left := {}
	for user: String in ends:
		left[user] = clampi(int(ends[user]) - now, 0, MAX_LEFT_MS)
	return left


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "respawn state is not a dictionary"
	var d := data as Dictionary
	if not Wire.is_int_in(d.get("n"), 0, MAX_SERIAL):
		return "respawn serial out of range"
	for key: String in ["u", "p"]:
		if not d.get(key) is Dictionary or (d[key] as Dictionary).size() > MAX_TRACKED:
			return "respawn list malformed"
		for user: Variant in d[key]:
			if not Wire.is_user_id(user) or not Wire.is_int_in(d[key][user], 0, MAX_LEFT_MS):
				return "respawn entry malformed"
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	var now := Time.get_ticks_msec()
	var left: Dictionary = d.u
	var shields: Dictionary = d.p
	if as_host:
		# A new host keeps its own estimate of every countdown and protection it followed; a newer
		# capture adds the players its replica did not count (an older one changes nothing).
		stats.takeovers += 1
		if int(d.n) > serial:
			for user: String in left:
				if not counting.has(user):
					_start_local(user, now + int(left[user]))
			for user: String in shields:
				if not protected_until.has(user) and not counting.has(user):
					_protect_local(user, now + int(shields[user]))
		serial = maxi(serial, int(d.n))
		publish()
		return
	if int(d.n) < serial and not adopting:  # PBZ-117: never the first replication of a new host connection (GameSystem.adopting)
		return  # a late message
	serial = int(d.n)
	for user: String in counting.keys():
		if not left.has(user):
			_end_local(user)
	for user: String in left:
		if not counting.has(user):
			_start_local(user, now + int(left[user]))
	for user: String in protected_until.keys():
		if not shields.has(user):
			_unprotect_local(user)
	for user: String in shields:
		if not protected_until.has(user):
			_protect_local(user, now + int(shields[user]))


func _reset_state() -> void:
	for user: String in counting.keys():
		_end_local(user, false)
	for user: String in protected_until.keys():
		_unprotect_local(user)
	counting.clear()
	protected_until.clear()
	serial = 0  # the session ended: a new session starts from 0 on every peer
	_go_until = 0


# --- Queries (every peer) ----------------------------------------------------------------------

func is_respawning(user: String) -> bool:
	return counting.has(user)


## Not counting down (always true outside a match).
func alive(user: String) -> bool:
	return not counting.has(user)


## PBZ-055: `user` is spawn-protected (other players' hits and impacts do not affect it; it neither
## scores nor contests an objective zone).
func is_protected(user: String) -> bool:
	return protected_until.has(user)


## Milliseconds left of `user`'s countdown (0 when not counting down).
func left_ms(user: String) -> int:
	return maxi(0, int(counting.get(user, Time.get_ticks_msec())) - Time.get_ticks_msec())


## PBZ-055: milliseconds left of `user`'s protection (0 when not protected).
func protection_left_ms(user: String) -> int:
	return maxi(0, int(protected_until.get(user, Time.get_ticks_msec())) - Time.get_ticks_msec())


## PBZ-139: the local player's countdown in whole seconds (3, 2, 1; never 0: a client's clock may
## reach the end a moment before the host's respawn arrives), 0 when it is not counting down.
func local_seconds() -> int:
	var me := Session.local_user_id()
	return maxi(1, ceili(left_ms(me) / 1000.0)) if counting.has(me) else 0


## PBZ-139: "GO" shows after the local player's respawn (GO_SECONDS).
func go_shown() -> bool:
	return Time.get_ticks_msec() < _go_until


## PBZ-139: the blink phase of respawning characters (true = shown), shared by the HUD's countdown.
func blink_on() -> bool:
	return _blink_on


## PBZ-139: the share (0–1) of the local player's protection left; 0 when it is not protected or
## has fired (predicted, like the HUD line).
func local_protection_share() -> float:
	var me := Session.local_user_id()
	if not protected_until.has(me) or _fired_local:
		return 0.0
	return clampf(float(protection_left_ms(me)) / float(maxi(1, protection_ms())), 0.0, 1.0)


## The configured countdown (ms; developer test timings may change it: "respawn").
func countdown_ms() -> int:
	return roundi(MatchPhases.timing("respawn", Balance.active().respawn_seconds) * 1000.0)


## PBZ-055: the configured protection (ms; developer test timing "protection").
func protection_ms() -> int:
	return roundi(MatchPhases.timing("protection", Balance.active().protection_seconds) * 1000.0)


## The local player's countdown line: "Respawning in 3" … "Respawning in 1", then "GO" briefly;
## "" otherwise (HudStatus and HitFeedbackView read it to know a countdown is showing).
func hud_text() -> String:
	var me := Session.local_user_id()
	if counting.has(me):
		# Never "0": a client's own clock may reach the end a moment before the host's respawn arrives.
		return "Respawning in %d" % maxi(1, ceili(left_ms(me) / 1000.0))
	if Time.get_ticks_msec() < _go_until:
		return "GO"
	return ""


## PBZ-055: the local player's protection line: "Protected 3" … "Protected 1" (never 0, as above);
## "" when not protected or once it fired (the host's confirmation follows).
func protection_text() -> String:
	var me := Session.local_user_id()
	if not protected_until.has(me) or _fired_local:
		return ""
	return "Protected %d" % maxi(1, ceili(protection_left_ms(me) / 1000.0))


## F3: "respawning: Bob 2.1 s · protected: Ann 1.4 s · 4 respawns".
func describe() -> String:
	var parts := PackedStringArray()
	for user: String in counting:
		parts.append("%s %.1f s" % [_name(user), left_ms(user) / 1000.0])
	var shields := PackedStringArray()
	for user: String in protected_until:
		shields.append("%s %.1f s" % [_name(user), protection_left_ms(user) / 1000.0])
	return "%s · %s · %d respawns (protection ended by fire %d, expired %d, death %d)" % [
		"respawning: " + ", ".join(parts) if not parts.is_empty() else "nobody respawning",
		"protected: " + ", ".join(shields) if not shields.is_empty() else "nobody protected",
		int(stats.respawns), int(stats.protection_fired), int(stats.protection_expired), int(stats.protection_died)]


# --- Host --------------------------------------------------------------------------------------

## Host: `user` died (Combat, after the death was credited and its chains ended). Ends its
## protection and starts its countdown; with a zero countdown the next life begins at once. A
## respawning player cannot die again (WorldSync refuses its eliminations).
func host_begin(user: String) -> void:
	if not Session.is_host or counting.has(user):
		return
	var was_protected := protected_until.has(user)
	if was_protected:
		stats.protection_died += 1
		_unprotect_local(user)
	var ms := countdown_ms()
	if ms <= 0:
		stats.instant += 1
		Combat.begin_life(user)
		respawned.emit(user)
		if _host_protect(user) or was_protected:
			_publish_change()
		return
	stats.countdowns += 1
	AppLog.info("match", "%s respawns in %.1f s at the assigned spawn." % [_name(user), ms / 1000.0])
	_start_local(user, Time.get_ticks_msec() + ms)
	_publish_change()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if Session.is_host and not Session.is_frozen():
		var due: Array[String] = []
		for user: String in counting:
			if now >= int(counting[user]):
				due.append(user)
		for user: String in due:
			_respawn(user)
		var expired: Array[String] = []
		for user: String in protected_until:
			if now >= int(protected_until[user]):
				expired.append(user)
		for user: String in expired:
			stats.protection_expired += 1
			AppLog.info("match", "%s's spawn protection expired." % _name(user))
			_unprotect_local(user)
		if not expired.is_empty():
			_publish_change()
	var blink := fmod(now / 1000.0 * BLINK_HZ, 1.0) < 0.5
	if blink != _blink_on:
		_blink_on = blink
		for user: String in counting:
			var player := WorldSync.players.get(user) as PlayerCharacter
			if player != null and player.rig != null:
				player.rig.visible = blink
	for user: String in protected_until:  # PBZ-139: the shield flickers in its last second
		var shielded := WorldSync.players.get(user) as PlayerCharacter
		if shielded != null:
			shielded.set_protection_left(protection_left_ms(user) / 1000.0)


func _respawn(user: String) -> void:
	stats.respawns += 1
	Combat.begin_life(user)
	AppLog.info("match", "%s respawned (life %d)." % [_name(user), GameState.life_of(user)])
	_end_local(user)
	_host_protect(user)
	_publish_change()


## Host, PBZ-055: `user` begins its spawn protection (none with a zero protection time). Returns
## whether it is protected.
func _host_protect(user: String) -> bool:
	var ms := protection_ms()
	if ms <= 0:
		return false
	stats.protections += 1
	_protect_local(user, Time.get_ticks_msec() + ms)
	return true


## Host, PBZ-055: an accepted shot (host-confirmed fire) ends the shooter's protection at once.
func _on_shot_accepted(user: String) -> void:
	if not Session.is_host or not protected_until.has(user):
		return
	stats.protection_fired += 1
	AppLog.info("match", "%s fired: spawn protection ended." % _name(user))
	_unprotect_local(user)
	_publish_change()


## Owner, PBZ-055: its own shot hides its protection line at once (the host's confirmation follows).
func _on_local_shot() -> void:
	_fired_local = true


func _publish_change() -> void:
	serial = mini(serial + 1, MAX_SERIAL)
	publish()


func _on_roster() -> void:
	for user: String in WorldSync.players:
		_present(user)  # PBZ-116: away or back
	var changed := false
	for user: String in counting.keys():
		if not Session.roster.has(user):
			_end_local(user, false)
			changed = true
	for user: String in protected_until.keys():
		if not Session.roster.has(user):
			_unprotect_local(user)
			changed = true
	if changed and Session.is_host:
		_publish_change()


## A new arena or a new match: everyone begins a new life there (Combat), so every countdown ends
## without a respawn, and every protection ends; the host publishes it (the serial stays monotonic
## for the session).
func _clear_all() -> void:
	if counting.is_empty() and protected_until.is_empty():
		return
	stats.cleared += counting.size()
	for user: String in counting.keys():
		_end_local(user, false)
	for user: String in protected_until.keys():
		_unprotect_local(user)
	if Session.is_host:
		_publish_change()


func _on_match_state(state: Session.State) -> void:
	if state == Session.State.LOBBY or state == Session.State.STARTING:
		_clear_all()  # a return to the lobby, a match launch (host) or a restart


# --- Every peer: state and presentation ----------------------------------------------------------

func _start_local(user: String, end_ticks: int) -> void:
	counting[user] = end_ticks
	_present(user)
	respawn_started.emit(user)


## `announce`: emit `respawned` (false when the countdown is dropped without a respawn: a new
## arena, a departure, the end of the match).
func _end_local(user: String, announce := true) -> void:
	counting.erase(user)
	_present(user)
	if user == Session.local_user_id() and announce:
		_go_until = Time.get_ticks_msec() + roundi(GO_SECONDS * 1000.0)
	if announce:
		respawned.emit(user)


func _protect_local(user: String, end_ticks: int) -> void:
	protected_until[user] = end_ticks
	if user == Session.local_user_id():
		_fired_local = false
	_present(user)
	protection_changed.emit(user, true)


func _unprotect_local(user: String) -> void:
	if not protected_until.has(user):
		return
	protected_until.erase(user)
	_present(user)
	protection_changed.emit(user, false)


## The character of `user` (if present) as its state says: not an obstacle and blinking while
## respawning; a protection shell while protected (PBZ-055).
func _present(user: String) -> void:
	var player := WorldSync.players.get(user) as PlayerCharacter
	if player == null:
		return
	player.set_respawning(counting.has(user))
	player.set_away(user != Session.local_user_id() and Session.is_in_session() and Session.is_away(user))  # PBZ-116
	player.set_protected(protected_until.has(user))
	if player.rig != null:
		player.rig.visible = not counting.has(user) or _blink_on


func _name(user: String) -> String:
	return str(Session.roster.get(user, {}).get("name", "a player"))
