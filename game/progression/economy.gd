extends GameSystem
## Economy (autoload, PBZ-060; GAME.md §3 steps 3 and 7, §13, BALANCE.md §10.1, ECO-01, ECO-02;
## progression.md "Wallets and round rewards"): every player's money for the match and the rewards of
## the last settled round, owned by the host, replicated to every peer and recovered through
## reconnection, host transfer and host migration (StateSync section "economy").
##
## Round rewards (host, once per settled round: ScoreLedger.round_settled, the round's authoritative
## end):
##   - participation (BalanceConfig participation_reward) to every eligible participant: the players
##     in the roster at the settlement, away players with a reserved slot included;
##   - winner (winner_reward) to the round's winners (ScoreLedger.round_winners: the free-for-all
##     winner, or the winning team's members at the round's end); nobody after a draw;
##   - fighter (BalanceConfig.fighter_reward: floor(eligible combat score / fighter_score_divisor),
##     at most fighter_reward_cap), the eligible combat score being the player's own round points
##     without objective occupancy points (individual combat events only; loot is money, never
##     points; friendly and self hits and uncredited deaths score nothing).
## Participation and winner rewards are always paid directly to each player, never shared; shared
## income (fighter reward and loot) is PBZ-062. No money before the first round's end (no initial
## shop) and none in endless (PBZ-070, no settlement). Each round pays once (`paid_round`); a new host
## pays a settled round its replica has not paid. A match launch starts everyone at 0; a player who
## leaves the roster (expired reservation, kick) loses its wallet. Wallets saturate at
## BalanceConfig.money_limit and never go negative.
##
## PBZ-061 (ECO-07): every money change is one atomic host transaction (`host_transfer`: all its
## entries or none; a debit beyond a wallet refuses the whole change, no wallet ever goes negative;
## credits saturate at the money limit), counted for a conservation audit (`audit`: the wallets hold
## exactly what was credited, minus what was spent and what left with departed players). Loot
## claims of the current arena live in this section beside the wallets (`host_claim_loot`), so a
## claim and its credit always replicate and recover together: the first claim of an item wins,
## any later one (a simultaneous second pickup, a repeated message, a new host replaying it) is
## refused. Loot is claimable only in live combat (not after the round's end, not in endless). The
## generated loot and its pickup detection are PBZ-109/PBZ-110; purchases use `host_spend` (PBZ-066).
##
## Replication (GameSystem, reliable, at once): {h PackedInt64Array [serial, paid round, loot arena,
## credited, spent, removed], u PackedStringArray users, m PackedInt64Array money, r
## PackedInt32Array (per user the PARTS rewards of the paid round), c PackedByteArray (the loot
## arena's claimed items, a bitset of MAX_LOOT bits)}. A new host keeps its own replica unless the
## capture is newer.

## Every peer: the rewards of round `round_id` arrived (host: were paid).
signal rewards_paid(round_id: int)

const SECTION := "economy"
enum Part { PARTICIPATION, WINNER, FIGHTER }
const PART_NAMES: Array[String] = ["participation", "winner", "fighter"]
const PARTS := 3
const MAX_SERIAL := 1 << 40
const MAX_MONEY := 1000000000000000  # BalanceConfig.money_limit's upper bound
const MAX_REWARD := 0x7FFFFFFF
const MAX_TRACKED := Product.HARD_MAX_PLAYERS
const MAX_LOOT := 256  # loot items per arena (claims bitset of 32 bytes)
const MAX_TOTAL := 1 << 62  # audit counters

## Every peer: user -> money (int, 0 to the money limit; absent = 0).
var wallets: Dictionary = {}
## Every peer: user -> PackedInt32Array(PARTS): what the paid round gave each player.
var rewards: Dictionary = {}
## Every peer: the last round paid (its round serial; 0 none).
var paid_round := 0
## Every peer, PBZ-061: the arena (MatchArena serial) whose loot `claimed` records, and the bitset of
## its claimed items.
var loot_arena := 0
var claimed := PackedByteArray()
## Every peer, PBZ-061: money credited, spent and taken away by departed players since the match
## launch (the audit: the wallets' sum is credited - spent - removed).
var credited := 0
var spent := 0
var removed := 0
## Host publication serial (clients: the last one received).
var serial := 0
var stats := {rounds = 0, duplicate = 0, paid = 0, participation = 0, winner = 0, fighter = 0, dropped = 0, resets = 0,
	takeovers = 0, late = 0, transfers = 0, refused = 0, saturated = 0, claims = 0, claims_refused = 0}


func _ready() -> void:
	super._ready()
	ScoreLedger.round_settled.connect(func(round_id: int) -> void: host_pay_round(round_id))
	Session.roster_changed.connect(_on_roster)
	Session.state_changed.connect(func(state: Session.State) -> void:
		if state == Session.State.STARTING and Session.is_host:
			host_reset_all()  # a match launch starts everyone at 0 (no initial money)
	)
	Session.host_changed.connect(func(_user_id: String) -> void:
		if not Session.is_host:
			serial = 0  # follow the new host's publications from the first one
	)
	MatchArena.arena_changed.connect(func() -> void: host_begin_loot(MatchArena.serial))  # every arena, the match load's too


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "game_ids", "match_phases", "score_ledger"]


func _capture_state() -> Variant:
	var users := PackedStringArray(wallets.keys())
	for user: String in rewards:
		if not wallets.has(user):
			users.append(user)
	var money := PackedInt64Array()
	var parts := PackedInt32Array()
	for user in users:
		money.append(int(wallets.get(user, 0)))
		parts.append_array(rewards.get(user, PackedInt32Array([0, 0, 0])))
	return {h = PackedInt64Array([serial, paid_round, loot_arena, credited, spent, removed]), u = users, m = money, r = parts,
		c = claimed}


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "economy state is not a dictionary"
	var d := data as Dictionary
	if typeof(d.get("h")) != TYPE_PACKED_INT64_ARRAY or (d.h as PackedInt64Array).size() != 6:
		return "economy header malformed"
	var h: PackedInt64Array = d.h
	if h[0] < 0 or h[0] > MAX_SERIAL or h[1] < 0 or h[1] > GameIds.MAX_SERIAL or h[2] < 0 or h[2] > GameIds.MAX_SERIAL \
			or h[3] < 0 or h[3] > MAX_TOTAL or h[4] < 0 or h[4] > h[3] or h[5] < 0 or h[5] > h[3] - h[4]:
		return "economy header out of range"
	if typeof(d.get("c")) != TYPE_PACKED_BYTE_ARRAY or (d.c as PackedByteArray).size() > MAX_LOOT / 8:
		return "economy loot claims malformed"
	if typeof(d.get("u")) != TYPE_PACKED_STRING_ARRAY or (d.u as PackedStringArray).size() > MAX_TRACKED:
		return "economy users malformed"
	var users: PackedStringArray = d.u
	var seen := {}
	for user in users:
		if not Wire.is_user_id(user) or seen.has(user):
			return "economy user malformed"
		seen[user] = true
	if typeof(d.get("m")) != TYPE_PACKED_INT64_ARRAY or (d.m as PackedInt64Array).size() != users.size():
		return "economy wallets malformed"
	for value in d.m as PackedInt64Array:
		if value < 0 or value > MAX_MONEY:
			return "economy wallet out of range"
	if typeof(d.get("r")) != TYPE_PACKED_INT32_ARRAY or (d.r as PackedInt32Array).size() != users.size() * PARTS:
		return "economy rewards malformed"
	for value in d.r as PackedInt32Array:
		if value < 0:
			return "economy reward out of range"
	var total := 0
	for value in d.m as PackedInt64Array:
		total += value
	if total != h[3] - h[4] - h[5]:
		return "economy wallets do not add up"
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	var h: PackedInt64Array = d.h
	if as_host:
		# A new host keeps its own replica (every publication carries everything) unless the capture
		# is newer; then it pays a settled round its state has not paid (never twice).
		stats.takeovers += 1
		if int(h[0]) > serial:
			_adopt(d)
		serial = maxi(serial, int(h[0])) + 1
		if ScoreLedger.is_frozen() and paid_round != ScoreLedger.round_id:
			stats.late += 1
			host_pay_round(ScoreLedger.round_id)
		publish()
		return
	if int(h[0]) < serial:
		return  # a late message
	var before := paid_round
	_adopt(d)
	if paid_round != before and paid_round > 0:
		rewards_paid.emit(paid_round)


func _adopt(d: Dictionary) -> void:
	var h: PackedInt64Array = d.h
	serial = int(h[0])
	paid_round = int(h[1])
	loot_arena = int(h[2])
	credited = int(h[3])
	spent = int(h[4])
	removed = int(h[5])
	claimed = (d.c as PackedByteArray).duplicate()
	var users: PackedStringArray = d.u
	var money: PackedInt64Array = d.m
	var parts: PackedInt32Array = d.r
	wallets.clear()
	rewards.clear()
	for i in users.size():
		if money[i] > 0:
			wallets[users[i]] = int(money[i])
		var row := parts.slice(i * PARTS, (i + 1) * PARTS)
		if row != PackedInt32Array([0, 0, 0]):
			rewards[users[i]] = row


func _reset_state() -> void:
	wallets.clear()
	rewards.clear()
	paid_round = 0
	_clear_accounts()
	serial = 0  # the session ended: a new session starts from 0 on every peer


func _clear_accounts() -> void:
	loot_arena = 0
	claimed = PackedByteArray()
	credited = 0
	spent = 0
	removed = 0


# --- Host --------------------------------------------------------------------------------------

## Host: pays the rewards of the settled round `round_id` once. False when refused (not host, not the
## ledger's settled round, already paid).
func host_pay_round(round_id: int) -> bool:
	if not Session.is_host:
		return false
	if round_id <= 0 or round_id != ScoreLedger.round_id or not ScoreLedger.is_frozen() or round_id == paid_round:
		stats.duplicate += 1
		return false
	var b := Balance.active()
	var winners := ScoreLedger.round_winners()
	var next_rewards := {}
	var deltas := {}
	for user: String in Session.roster:
		var row := round_rewards(b, winners.has(user),
			ScoreLedger.points(user) - ScoreLedger.stat(user, ScoreLedger.Stat.OBJECTIVE))
		next_rewards[user] = row
		deltas[user] = row[0] + row[1] + row[2]
	if _transfer(deltas) != "":
		return false
	rewards = next_rewards
	for user: String in rewards:
		var row: PackedInt32Array = rewards[user]
		stats.participation += row[Part.PARTICIPATION]
		stats.winner += row[Part.WINNER]
		stats.fighter += row[Part.FIGHTER]
		stats.paid += row[0] + row[1] + row[2]
	paid_round = round_id
	stats.rounds += 1
	AppLog.info("match", "Round serial %d rewards paid to %d player%s." % [round_id, rewards.size(), "" if rewards.size() == 1 else "s"])
	_publish_now()
	rewards_paid.emit(round_id)
	return true


## One player's rewards of a round (BALANCE.md §10.1): [participation, winner, fighter].
static func round_rewards(b: BalanceConfig, winner: bool, combat_points: int) -> PackedInt32Array:
	return PackedInt32Array([clampi(b.participation_reward, 0, MAX_REWARD), clampi(b.winner_reward, 0, MAX_REWARD) if winner else 0,
		clampi(b.fighter_reward(combat_points), 0, MAX_REWARD)])


## Host, PBZ-061: one atomic money change. `deltas` = {user: amount} (credits positive, debits
## negative); every player must be in the roster. All entries apply or none: a debit beyond a wallet
## refuses the whole change, so no wallet ever goes negative. Credits saturate at the money limit
## (the excess is never credited, `stats.saturated`). Returns "" or the refusal; publishes at once.
func host_transfer(deltas: Dictionary) -> String:
	if not Session.is_host:
		return "not the host"
	var refusal := _transfer(deltas)
	if refusal == "":
		_publish_now()
	return refusal


func _transfer(deltas: Dictionary) -> String:
	var limit := Balance.active().money_limit
	var next := {}
	for user: Variant in deltas:
		var amount: Variant = deltas[user]
		if not user is String or not Session.roster.has(user) or typeof(amount) != TYPE_INT or absi(amount) > MAX_MONEY:
			stats.refused += 1
			return "malformed transfer"
		var balance := int(wallets.get(user, 0)) + int(amount)
		if balance < 0:
			stats.refused += 1
			return "insufficient money"
		next[user] = balance
	for user: String in next:
		var amount := int(deltas[user])
		var balance: int = next[user]
		if balance > limit:
			stats.saturated += balance - limit
			amount -= balance - limit
			balance = limit
		if amount > 0:
			credited = mini(credited + amount, MAX_TOTAL)
		elif amount < 0:
			spent -= amount
		wallets[user] = balance
	stats.transfers += 1
	return ""


## Host, PBZ-061: credits `amount` (>= 0) to `user` atomically. False when refused.
func host_credit(user: String, amount: int) -> bool:
	return amount >= 0 and host_transfer({user: amount}) == ""


## Host, PBZ-061: takes `amount` (>= 0) from `user` atomically; refused (nothing taken) when the wallet
## holds less. For the shop (PBZ-066).
func host_spend(user: String, amount: int) -> bool:
	return amount >= 0 and host_transfer({user: -amount}) == ""


## Host, PBZ-061: the loot claims now belong to arena `arena_serial` (a new arena: nothing claimed;
## MatchArena.arena_changed, the match load's arena included).
func host_begin_loot(arena_serial: int) -> void:
	if not Session.is_host or arena_serial == loot_arena:
		return
	loot_arena = arena_serial
	claimed = PackedByteArray()
	_publish_now()


## Host, PBZ-061: `user` collects loot item `index` of arena `arena_serial`, worth `value`: the claim
## and the credit apply together, once. Refused (nothing credited): another arena, an index out of
## range, an item already claimed (a simultaneous second pickup or a repeated message), outside live
## combat (before the start, after the round's end, endless), a player outside the roster.
func host_claim_loot(user: String, arena_serial: int, index: int, value: int) -> bool:
	if not Session.is_host:
		return false
	if arena_serial != loot_arena or arena_serial <= 0 or index < 0 or index >= MAX_LOOT or value < 0 or not Session.roster.has(user) \
			or MatchPhases.phase() != PhaseMachine.Phase.COMBAT or ScoreLedger.is_frozen() or is_claimed(index):
		stats.claims_refused += 1
		return false
	if _transfer({user: value}) != "":
		stats.claims_refused += 1
		return false
	if claimed.size() <= index / 8:
		claimed.resize(index / 8 + 1)
	claimed[index / 8] = claimed[index / 8] | (1 << (index % 8))
	stats.claims += 1
	_publish_now()
	return true


## Host: everyone back to 0 (a match launch).
func host_reset_all() -> void:
	if not Session.is_host:
		return
	stats.resets += 1
	wallets.clear()
	rewards.clear()
	paid_round = 0
	_clear_accounts()
	loot_arena = MatchArena.serial
	_publish_now()


func _on_roster() -> void:
	if not Session.is_host:
		return
	var gone := false
	for user: String in wallets.keys():
		if not Session.roster.has(user):
			removed += int(wallets[user])
			wallets.erase(user)
			gone = true
	for user: String in rewards.keys():
		if not Session.roster.has(user):
			rewards.erase(user)
			gone = true
	if gone:
		stats.dropped += 1
		_publish_now()


func _publish_now() -> void:
	serial = mini(serial + 1, MAX_SERIAL)
	state_changed.emit()
	publish()


# --- Queries (every peer) ----------------------------------------------------------------------

func money(user: String) -> int:
	return int(wallets.get(user, 0))


## PBZ-061: item `index` of the loot arena is claimed.
func is_claimed(index: int) -> bool:
	return index >= 0 and index / 8 < claimed.size() and (claimed[index / 8] & (1 << (index % 8))) != 0


## PBZ-061: the conservation audit: the wallets hold exactly what was credited, minus what was spent
## and what left with departed players.
func audit() -> bool:
	var total := 0
	for user: String in wallets:
		total += int(wallets[user])
	return total == credited - spent - removed


## What the paid round gave `user` (one part, or all with `part` < 0).
func reward(user: String, part := -1) -> int:
	var row: PackedInt32Array = rewards.get(user, PackedInt32Array([0, 0, 0]))
	if part >= 0:
		return row[part] if part < PARTS else 0
	return row[0] + row[1] + row[2]


## The owner's placeholder HUD line ("Money 320", "Money 320 (+200)" while the paid round's results
## show), "" outside a match. PBZ-148 replaces it.
func hud_text() -> String:
	var me := Session.local_user_id()
	if me == "" or MatchPhases.phase() == PhaseMachine.Phase.NONE:
		return ""
	if ScoreLedger.is_frozen() and paid_round == ScoreLedger.round_id and reward(me) > 0:
		return "Money %d (+%d)" % [money(me), reward(me)]
	return "Money %d" % money(me)


## "paid round 3 · Ann 320 (+200: 120/80/0), … · paid N, participation N, winner N, fighter N" for F3.
func describe() -> String:
	var parts := PackedStringArray()
	var users: Array = Session.roster.keys()
	users.sort()
	for user: String in users:
		parts.append("%s %d (+%d: %d/%d/%d)" % [str(Session.roster[user].get("name", user)), money(user), reward(user),
			reward(user, Part.PARTICIPATION), reward(user, Part.WINNER), reward(user, Part.FIGHTER)])
	return "paid round %d · %s · paid %d, participation %d, winner %d, fighter %d · credited %d, spent %d, removed %d%s · loot %d claimed (arena %d)" % [
		paid_round, ", ".join(parts) if not parts.is_empty() else "-", stats.paid, stats.participation, stats.winner, stats.fighter,
		credited, spent, removed, "" if audit() else " AUDIT FAILED", stats.claims, loot_arena]
