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
## peer. The shop panel itself is PBZ-067 and PBZ-149. No state of its own (no StateSync section):
## wallets and records live in Economy, levels in Builds.

## Requesting peer: the host's answer (`code`: BalanceIds.Refusal) to a request for upgrade `id`
## from level `from_level`.
signal purchase_result(id: int, from_level: int, code: int)
## Host: `user_id` bought level `level` of upgrade `id` for `price`.
signal purchased(user_id: String, id: int, level: int, price: int)

const REQUESTS_PER_SECOND := 8.0
const REQUEST_BURST := 8.0
const MAX_ID := 0xFFFF

var stats := {requests = 0, accepted = 0, refused = 0, dropped = 0, spent = 0}
## Requesting peer: the last answer per upgrade id (the shop panel shows it).
var last_results: Dictionary = {}


func _reset_state() -> void:
	last_results.clear()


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
	return Session.state == Session.State.ACTIVE and not Session.is_frozen() and MatchPhases.phase() == PhaseMachine.Phase.SHOP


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


func _name(user: String) -> String:
	return str((Session.roster.get(user, {}) as Dictionary).get("name", user))


## "open · requests N, accepted N, refused N, dropped N, spent N" for F3.
func describe() -> String:
	return "%s · requests %d, accepted %d, refused %d, dropped %d, spent %d" % ["open" if is_open() else "closed", stats.requests,
		stats.accepted, stats.refused, stats.dropped, stats.spent]
