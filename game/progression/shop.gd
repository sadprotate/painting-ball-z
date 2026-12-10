extends GameSystem
## Shop requests (autoload "Shop", PBZ-066; GAME.md §8, §8.3, BALANCE.md §6, ECO-07, ECO-10, EQ-11;
## progression.md "Purchases"): a player buys the next level of one upgrade and the host decides.
##   - The client sends only the upgrade id and the level it buys from (what its shop showed);
##     the buyer's identity comes from the transport (request_user), never from the message.
##     Requests are rate limited per player.
##   - The host accepts during the shop phase of a live match only (MatchPhases SHOP: between
##     rounds, so nothing before the first round's end, during a round or at the cycle's end), for a
##     connected roster player, when BalanceConfig.request_refusal accepts it against the buyer's
##     authoritative level and wallet. A repeated or stale message names a level the buyer no
##     longer has and is refused (NOT_NEXT_LEVEL): one message never buys twice.
##   - Atomic: Economy.host_purchase takes the price and records the purchase in the economy
##     section, published before the new build is sent (same reliable ordered channel); a new host
##     completes a recorded purchase its builds replica missed, so money and upgrade never part.
##   - No selling, refunds or respecs: no such request exists and levels only rise (a match launch
##     returns everyone to the starting build, PBZ-052).
## The result (BalanceIds.Refusal, OK = 0) goes back to the requester: `purchase_result` on its
## peer. Wallets and purchase records live in Economy, levels in Builds.
##
## Ready-up (PBZ-067, GAME.md §3 step 8, ECO-08): the shop lasts at most `shop_max_seconds` (the
## MatchPhases timer, 90 s); a player declares itself ready (or not ready again) with a request
## naming the shop phase it means (MatchPhases serial), so a late message from an earlier shop, or
## one arriving after this shop ended, readies nothing. Once every eligible participant (each
## connected roster player; reserved, away players never hold the shop) is ready, the host ends the
## shop at once (MatchPhases.host_end_shop); otherwise the timer ends it with whatever purchases
## were completed. The host checks this every frame, so a disconnect of the last player not ready,
## a host change or simultaneous requests all end the shop exactly once. Ready never locks
## purchases: a ready player may still buy until the shop ends. The ready set is the StateSync
## section "shop" (the shop phase's serial and the ready players), so a new host keeps it.

## Requesting peer: the host's answer (`code`: BalanceIds.Refusal) to a request for upgrade `id`
## from level `from_level`.
signal purchase_result(id: int, from_level: int, code: int)
## Host: `user_id` bought level `level` of upgrade `id` for `price`.
signal purchased(user_id: String, id: int, level: int, price: int)

const SECTION := "shop"
const REQUESTS_PER_SECOND := 8.0
const REQUEST_BURST := 8.0
const READY_PER_SECOND := 4.0
const READY_BURST := 4.0
const MAX_ID := 0xFFFF
const MAX_READY := 16

var stats := {requests = 0, accepted = 0, refused = 0, dropped = 0, spent = 0, readies = 0, ready_refused = 0}
## Requesting peer: the last answer per upgrade id (the shop panel shows it).
var last_results: Dictionary = {}
## Every peer, PBZ-067: the shop phase (MatchPhases serial) the ready set belongs to; 0 = none.
var ready_phase := 0
## Every peer, PBZ-067: user -> true for each player ready in that shop.
var ready_users: Dictionary = {}


func _ready() -> void:
	super._ready()
	MatchPhases.phase_changed.connect(_on_phase_changed)


func _section_key() -> String:
	return SECTION


## After the phase: the ready set belongs to the restored shop phase.
func _section_depends() -> Array:
	return ["session", "match_phases"]


## {p int (shop phase serial, 0 = none), r PackedStringArray (ready users)}.
func _capture_state() -> Variant:
	return {p = ready_phase, r = PackedStringArray(ready_users.keys())}


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if typeof(data) != TYPE_DICTIONARY:
		return "shop state is not a dictionary"
	var d: Dictionary = data
	if not Wire.is_int_in(d.get("p"), 0, PhaseMachine.MAX_SERIAL):
		return "shop phase malformed"
	if typeof(d.get("r")) != TYPE_PACKED_STRING_ARRAY or (d.r as PackedStringArray).size() > MAX_READY:
		return "shop ready set malformed"
	var seen := {}
	for user: String in d.r:
		if not Wire.is_user_id(user) or seen.has(user):
			return "shop ready user malformed"
		seen[user] = true
	if int(d.p) == 0 and not (d.r as PackedStringArray).is_empty():
		return "shop ready set without a shop"
	return ""


## Client: the host's ready set. New host: the previous host's, if it belongs to the shop phase
## restored (a set from another phase is dropped).
func _restore_state(data: Variant, as_host: bool) -> void:
	var d: Dictionary = data
	ready_users.clear()
	ready_phase = int(d.p)
	if as_host and ready_phase != MatchPhases.machine.serial:
		ready_phase = MatchPhases.machine.serial if MatchPhases.phase() == PhaseMachine.Phase.SHOP else 0
		return
	for user: String in d.r:
		ready_users[user] = true


func _reset_state() -> void:
	last_results.clear()
	ready_users.clear()
	ready_phase = 0


## Every peer: a new phase drops the ready set; the host opens a new one for each shop.
func _on_phase_changed(next: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void:
	var serial := MatchPhases.machine.serial if next == PhaseMachine.Phase.SHOP else 0
	if serial == ready_phase:
		return
	ready_users.clear()
	ready_phase = serial
	publish()


## Host: the shop ends as soon as every eligible player is ready (checked every frame: requests,
## disconnects and host changes all lead here, and the phase ends once).
func _process(_delta: float) -> void:
	if Session.is_host and MatchPhases.phase() == PhaseMachine.Phase.SHOP and ready_phase == MatchPhases.machine.serial \
			and not ready_users.is_empty() and everyone_ready():
		MatchPhases.host_end_shop()


## Any peer in a match: asks for the next level of upgrade `id` (from the level this peer holds).
## Returns "" once sent (the answer arrives as purchase_result) or why nothing was sent.
func request_purchase(id: int) -> String:
	var me := Session.local_user_id()
	if me == "" or not Session.is_in_session():
		return "Not in a match."
	var from_level := Builds.level_of(me, id as BalanceIds.Upgrade)
	if Session.is_host:
		_answer(id, from_level, host_purchase(me, id, from_level))
		return ""
	if not Session.link_up():
		return "Not connected to the host."
	_rpc_buy.rpc_id(1, id, from_level)
	return ""


@rpc("any_peer", "call_remote", "reliable")
func _rpc_buy(id: Variant, from_level: Variant) -> void:
	var user := request_user()
	if user == "":
		return
	if not allow_request(user, "buy", REQUESTS_PER_SECOND, REQUEST_BURST) or not Wire.is_int_in(id, 0, MAX_ID) \
			or not Wire.is_int_in(from_level, 0, Builds.MAX_STORED_LEVEL):
		stats.dropped += 1
		return
	var code := host_purchase(user, int(id), int(from_level))
	_rpc_answer.rpc_id(multiplayer.get_remote_sender_id(), int(id), int(from_level), int(code))


## Any peer in the shop, PBZ-067: declares this player ready (or not ready again) for the shop
## phase it sees. Returns "" once sent (the result arrives with the ready set) or why nothing was sent.
func request_ready_state(on: bool) -> String:
	var me := Session.local_user_id()
	if me == "" or not Session.is_in_session():
		return "Not in a match."
	if Session.is_host:
		var code := host_ready(me, MatchPhases.machine.serial, on)
		return "" if code == BalanceIds.Refusal.OK else BalanceIds.reason_text(code)
	if not Session.link_up():
		return "Not connected to the host."
	_rpc_ready.rpc_id(1, MatchPhases.machine.serial, on)
	return ""


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ready(phase_serial: Variant, on: Variant) -> void:
	var user := request_user()
	if user == "":
		return
	if not allow_request(user, "ready", READY_PER_SECOND, READY_BURST) or not Wire.is_int_in(phase_serial, 0, PhaseMachine.MAX_SERIAL) \
			or typeof(on) != TYPE_BOOL:
		stats.dropped += 1
		return
	host_ready(user, int(phase_serial), bool(on))


@rpc("authority", "call_remote", "reliable")
func _rpc_answer(id: Variant, from_level: Variant, code: Variant) -> void:
	if Session.is_host or not Wire.is_int_in(id, 0, MAX_ID) or not Wire.is_int_in(from_level, 0, Builds.MAX_STORED_LEVEL) \
			or not Wire.is_int_in(code, 0, 255):
		return
	_answer(int(id), int(from_level), int(code))


func _answer(id: int, from_level: int, code: int) -> void:
	last_results[id] = code
	purchase_result.emit(id, from_level, code)


# --- Host ----------------------------------------------------------------------------------------

## The shop accepts purchases: the shop phase of a live, unfrozen match.
func is_open() -> bool:
	return (Session.state == Session.State.ACTIVE and not Session.is_frozen() and MatchPhases.phase() == PhaseMachine.Phase.SHOP
		and not MatchPhases.machine.endless)


## Host: `user` buys the next level of `id` from `from_level`. Returns BalanceIds.Refusal.OK, with
## the wallet, the purchase record and the build changed together, or why nothing changed.
func host_purchase(user: String, id: int, from_level: int) -> BalanceIds.Refusal:
	if not Session.is_host:
		return BalanceIds.Refusal.CLOSED
	stats.requests += 1
	var b := Balance.active()
	var reason := BalanceIds.Refusal.CLOSED
	if is_open() and Session.roster.has(user) and not Session.is_away(user):
		reason = b.request_refusal(id, Builds.level_of(user, id as BalanceIds.Upgrade), from_level, Economy.money(user))
	var price := b.next_price(id as BalanceIds.Upgrade, from_level) if reason == BalanceIds.Refusal.OK else -1
	if reason == BalanceIds.Refusal.OK and not Economy.host_purchase(user, id, from_level + 1, price):
		reason = BalanceIds.Refusal.UNAFFORDABLE
	if reason != BalanceIds.Refusal.OK:
		stats.refused += 1
		AppLog.info("shop", "%s: purchase of upgrade %d from level %d refused: %s" % [_name(user), id, from_level,
			BalanceIds.reason_text(reason)])
		return reason
	var levels := Builds.levels_of(user).duplicate()
	levels[id] = from_level + 1
	Builds.set_levels(user, levels)
	stats.accepted += 1
	stats.spent += price
	AppLog.info("shop", "%s bought %s level %d for %d." % [_name(user), b.spec(id as BalanceIds.Upgrade).key, from_level + 1, price])
	purchased.emit(user, id, from_level + 1, price)
	return BalanceIds.Refusal.OK


## Host, PBZ-067: `user` is ready (`on`) or not for the shop phase `phase_serial`. Refused (CLOSED,
## nothing changes) outside that shop phase of a live match or for a player not connected.
func host_ready(user: String, phase_serial: int, on: bool) -> BalanceIds.Refusal:
	if not Session.is_host:
		return BalanceIds.Refusal.CLOSED
	if not is_open() or phase_serial != MatchPhases.machine.serial or not Session.roster.has(user) or Session.is_away(user):
		stats.ready_refused += 1
		return BalanceIds.Refusal.CLOSED
	if ready_phase != phase_serial:  # a new host without this shop's set: start it
		ready_users.clear()
		ready_phase = phase_serial
	if ready_users.has(user) == on:
		return BalanceIds.Refusal.OK
	if on:
		ready_users[user] = true
	else:
		ready_users.erase(user)
	stats.readies += 1
	AppLog.info("shop", "%s is %s (%d of %d)." % [_name(user), "ready" if on else "not ready", ready_counts().x, ready_counts().y])
	publish()
	return BalanceIds.Refusal.OK


## Every eligible participant (each connected roster player) is ready; false without one.
func everyone_ready() -> bool:
	var counts := ready_counts()
	return counts.y > 0 and counts.x == counts.y


## (ready, eligible): connected roster players, and how many of them are ready.
func ready_counts() -> Vector2i:
	var counts := Vector2i.ZERO
	for user: String in Session.roster:
		if not Session.is_away(user):
			counts.y += 1
			if ready_users.has(user):
				counts.x += 1
	return counts


## This peer's player is ready in the current shop.
func is_ready() -> bool:
	return ready_users.has(Session.local_user_id())


## Compact HUD suffix during the shop (the shop panel, PBZ-129, shows the same): " · ready 1 of 3 · you are ready", "".
func ready_text() -> String:
	if MatchPhases.phase() != PhaseMachine.Phase.SHOP or not Session.is_in_session():
		return ""
	var counts := ready_counts()
	return " · ready %d of %d · %s" % [counts.x, counts.y, "you are ready" if is_ready() else "not ready"]


func _name(user: String) -> String:
	return str((Session.roster.get(user, {}) as Dictionary).get("name", user))


## "open · ready 1/3 · requests N, accepted N, refused N, dropped N, spent N" for F3.
func describe() -> String:
	var counts := ready_counts()
	return "%s · ready %d/%d (phase %d, %d changes, %d refused) · requests %d, accepted %d, refused %d, dropped %d, spent %d" % [
		"open" if is_open() else "closed", counts.x, counts.y, ready_phase, stats.readies, stats.ready_refused, stats.requests,
		stats.accepted, stats.refused, stats.dropped, stats.spent]
