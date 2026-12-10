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
## Participation and winner rewards are always paid directly to each player, never shared; the
## fighter reward and loot follow shared income (PBZ-062, below). No money before the first round's end (no initial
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
## PBZ-062 (BALANCE.md §10.2, ECO-03, ECO-04, ECO-05): shared team income, the lobby option
## (MatchSetup.options.shared_income, team play only). When on, loot and fighter income are divided
## equally among the earner's current teammates, the earner included (the roster's players on that
## team: away players with a reserved slot in, expired or kicked ones out): each receives the
## quotient, and the remainder goes one unit each to the next recipients in stable-id order from the
## team's rotating cursor (`cursors`, recovered with the wallets), so nobody is systematically
## favoured and no money is created or lost. Loot divides at the claim among the collector's team at
## that moment. Fighter income follows the team at event time: each player's combat points are kept
## per team it earned them for (`fighter_points`, from ScoreLedger.event_recorded); at the round's
## settlement its capped fighter reward is divided across those teams in proportion to the points
## (largest remainder, ties to the lower team), and each team's part among that team's members at
## the settlement (no member left: the earner keeps it). When off (or in free-for-all) the earner
## keeps everything. Participation and winner rewards are never divided; a team change only affects
## future earnings and never redistributes wallets.
##
## PBZ-066 (ECO-07, ECO-10): purchases (Shop) take their price here (`host_purchase`, one atomic
## debit) and record the purchase (`purchases`: each player's last [upgrade id, level]); the state is
## sent at once, before the new build goes out on the same reliable ordered channel. A new host whose
## builds miss a recorded purchase completes it (`stats.completed`), so a host lost between the two
## messages never leaves money charged without the upgrade; levels only rise, so a record never
## lowers a build. No refunds: nothing ever credits a purchase back.
##
## Replication (GameSystem, reliable, at once after money changes, at most every PUBLISH_INTERVAL_MS
## for fighter points): {h PackedInt64Array [serial, paid round, loot arena, credited, spent, removed,
## fighter round, fighter entries], u PackedStringArray users, m PackedInt64Array money, r
## PackedInt32Array (per user the PARTS rewards of the paid round), c PackedByteArray (the loot
## arena's claimed items, a bitset of MAX_LOOT bits), f PackedByteArray (LEB128 triples [user index,
## team + 1, combat points]), k PackedInt32Array [team, cursor]*, q PackedInt32Array [user index,
## upgrade id, level]* (PBZ-066)}. A new host keeps its own replica unless the capture is newer.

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
const MAX_BUCKETS := 4  # PBZ-062: teams per player and round kept apart (an older one merges into the newest)
const MAX_CURSOR := 0x7FFFFFFF
const PUBLISH_INTERVAL_MS := 250  # fighter point updates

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
## Every peer, PBZ-062: the round (ScoreLedger round serial) whose combat points `fighter_points`
## holds: user -> {team (-1 none): combat points earned while on that team}.
var fighter_round := 0
var fighter_points: Dictionary = {}
## Every peer, PBZ-062: team -> rotating remainder cursor of shared income.
var cursors: Dictionary = {}
## Every peer, PBZ-066: user -> PackedInt32Array [upgrade id, level] of the player's last purchase.
var purchases: Dictionary = {}
## Host publication serial (clients: the last one received).
var serial := 0
var stats := {rounds = 0, duplicate = 0, paid = 0, participation = 0, winner = 0, fighter = 0, dropped = 0, resets = 0,
	takeovers = 0, late = 0, transfers = 0, refused = 0, saturated = 0, claims = 0, claims_refused = 0, shared = 0, remainders = 0,
	purchases = 0, completed = 0, frozen = 0}
var _dirty := false
var _published_msec := -100000


func _ready() -> void:
	super._ready()
	ScoreLedger.round_settled.connect(func(round_id: int) -> void: host_pay_round(round_id))
	ScoreLedger.event_recorded.connect(_on_event_recorded)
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
	DevControl.register("grant_money", "Grant Money", _dev_grant, {section = DevControl.PLAYER_SECTION,
		help = "Credits this amount to your own wallet (an ordinary credit: the money limit and the frozen endless economy apply).",
		input = "amount"})


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "game_ids", "match_phases", "score_ledger", "builds"]  # builds first: completing purchases (PBZ-066)


func _capture_state() -> Variant:
	var users := PackedStringArray(wallets.keys())
	for table: Dictionary in [rewards, fighter_points, purchases]:
		for user: String in table:
			if not users.has(user):
				users.append(user)
	var money := PackedInt64Array()
	var parts := PackedInt32Array()
	var buckets := PackedInt32Array()
	for i in users.size():
		var user := users[i]
		money.append(int(wallets.get(user, 0)))
		parts.append_array(rewards.get(user, PackedInt32Array([0, 0, 0])))
		var own: Dictionary = fighter_points.get(user, {})
		for team: int in own:
			buckets.append_array(PackedInt32Array([i, team + 1, mini(int(own[team]), ScoreLedger.MAX_VALUE)]))
	var team_cursors := PackedInt32Array()
	for team: int in cursors:
		team_cursors.append_array(PackedInt32Array([team, int(cursors[team])]))
	var bought := PackedInt32Array()
	for user: String in purchases:
		var row: PackedInt32Array = purchases[user]
		bought.append_array(PackedInt32Array([users.find(user), row[0], row[1]]))
	return {h = PackedInt64Array([serial, paid_round, loot_arena, credited, spent, removed, fighter_round, buckets.size() / 3]), u = users,
		m = money, r = parts, c = claimed, f = ScoreLedger.pack_uints(buckets), k = team_cursors, q = bought}


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "economy state is not a dictionary"
	var d := data as Dictionary
	if typeof(d.get("h")) != TYPE_PACKED_INT64_ARRAY or (d.h as PackedInt64Array).size() != 8:
		return "economy header malformed"
	var h: PackedInt64Array = d.h
	if h[0] < 0 or h[0] > MAX_SERIAL or h[1] < 0 or h[1] > GameIds.MAX_SERIAL or h[2] < 0 or h[2] > GameIds.MAX_SERIAL \
			or h[3] < 0 or h[3] > MAX_TOTAL or h[4] < 0 or h[4] > h[3] or h[5] < 0 or h[5] > h[3] - h[4] or h[6] < 0 or h[6] > GameIds.MAX_SERIAL \
			or h[7] < 0 or h[7] > MAX_TRACKED * MAX_BUCKETS:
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
	if typeof(d.get("f")) != TYPE_PACKED_BYTE_ARRAY:
		return "economy fighter points malformed"
	var buckets: Variant = ScoreLedger.unpack_uints(d.f, int(h[7]) * 3)
	if buckets == null:
		return "economy fighter points malformed"
	var per_user := {}
	var seen_buckets := {}
	for i in range(0, (buckets as PackedInt32Array).size(), 3):
		var index: int = buckets[i]
		var team: int = buckets[i + 1] - 1
		if index >= users.size() or team >= GroupConfig.MAX_TEAMS or seen_buckets.has(Vector2i(index, team)):
			return "economy fighter entry malformed"
		seen_buckets[Vector2i(index, team)] = true
		per_user[index] = int(per_user.get(index, 0)) + 1
		if per_user[index] > MAX_BUCKETS:
			return "economy fighter entries beyond the bound"
	if typeof(d.get("k")) != TYPE_PACKED_INT32_ARRAY or (d.k as PackedInt32Array).size() % 2 != 0 \
			or (d.k as PackedInt32Array).size() > 2 * GroupConfig.MAX_TEAMS:
		return "economy cursors malformed"
	var k: PackedInt32Array = d.k
	var seen_teams := {}
	for i in range(0, k.size(), 2):
		if k[i] < 0 or k[i] >= GroupConfig.MAX_TEAMS or seen_teams.has(k[i]) or k[i + 1] < 0:
			return "economy cursor malformed"
		seen_teams[k[i]] = true
	if typeof(d.get("q")) != TYPE_PACKED_INT32_ARRAY or (d.q as PackedInt32Array).size() % 3 != 0 \
			or (d.q as PackedInt32Array).size() > 3 * users.size():
		return "economy purchases malformed"
	var q: PackedInt32Array = d.q
	var seen_buyers := {}
	for i in range(0, q.size(), 3):
		if q[i] < 0 or q[i] >= users.size() or seen_buyers.has(q[i]) or q[i + 1] == BalanceIds.Upgrade.NONE \
				or not BalanceIds.Upgrade.values().has(q[i + 1]) or q[i + 2] < 1:
			return "economy purchase malformed"
		seen_buyers[q[i]] = true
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
		_complete_takeover()
		publish()
		return
	if int(h[0]) < serial and not adopting:  # PBZ-117: never the first replication of a new host connection (GameSystem.adopting)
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
	fighter_round = int(h[6])
	var users: PackedStringArray = d.u
	var buckets: PackedInt32Array = ScoreLedger.unpack_uints(d.f, int(h[7]) * 3)
	fighter_points.clear()
	for i in range(0, buckets.size(), 3):
		var user := users[buckets[i]]
		var own: Dictionary = fighter_points.get(user, {})
		own[buckets[i + 1] - 1] = buckets[i + 2]
		fighter_points[user] = own
	cursors.clear()
	var k: PackedInt32Array = d.k
	for i in range(0, k.size(), 2):
		cursors[k[i]] = k[i + 1]
	purchases.clear()
	var q: PackedInt32Array = d.q
	for i in range(0, q.size(), 3):
		purchases[users[q[i]]] = PackedInt32Array([q[i + 1], q[i + 2]])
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
	fighter_round = 0
	fighter_points = {}
	cursors = {}
	purchases = {}
	_dirty = false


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
	var users: Array = Session.roster.keys()
	users.sort()
	var next_rewards := {}
	var deltas := {}
	for user: String in users:
		var row := round_rewards(b, winners.has(user), 0)
		next_rewards[user] = row
		deltas[user] = row[0] + row[1]
	var next_cursors := cursors.duplicate()
	var shared := shared_income()
	for user: String in users:
		var combat := ScoreLedger.points(user) - ScoreLedger.stat(user, ScoreLedger.Stat.OBJECTIVE)
		var fighter := b.fighter_reward(combat)
		if fighter <= 0:
			continue
		var buckets: Dictionary = fighter_points.get(user, {}) if fighter_round == round_id else {}
		if buckets.is_empty():
			buckets = {Groups.team_of(user): maxi(combat, 1)}
		var portions := bucket_shares(fighter, buckets) if shared else {-1: fighter}
		var teams: Array = portions.keys()
		teams.sort()
		for team: int in teams:
			var gains := _divide(user, team, int(portions[team]), next_cursors) if shared else {user: int(portions[team])}
			for recipient: String in gains:
				var row: PackedInt32Array = next_rewards[recipient]  # a copy: written back below
				row[Part.FIGHTER] = clampi(row[Part.FIGHTER] + int(gains[recipient]), 0, MAX_REWARD)
				next_rewards[recipient] = row
				deltas[recipient] = int(deltas[recipient]) + int(gains[recipient])
	if _transfer(deltas) != "":
		return false
	cursors = next_cursors
	rewards = next_rewards
	for user: String in rewards:
		var row: PackedInt32Array = rewards[user]
		stats.participation += row[Part.PARTICIPATION]
		stats.winner += row[Part.WINNER]
		stats.fighter += row[Part.FIGHTER]
		stats.paid += row[0] + row[1] + row[2]
	paid_round = round_id
	fighter_points = {}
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
	if frozen():
		stats.frozen += 1
		return "economy frozen (endless arena)"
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


## PBZ-070 (ECO-12, SES-09): the economy is frozen in the endless arena (from the host's choice to
## the return to the lobby): every money change is refused (`_transfer`: no reward, loot, shared
## income, purchase or other credit or debit; `stats.frozen`) and no fighter income is collected.
## Wallets, purchase records and the audit stay exactly as they were.
func frozen() -> bool:
	return MatchPhases.machine.endless and MatchPhases.phase() != PhaseMachine.Phase.NONE


## Host, developer action "grant_money" (PBZ-155, DEV-03; DevControl checked the host's developer
## mode and the requester): `{text}` is a whole amount from 1 to the money limit, credited to the
## requester's own wallet through the ordinary atomic transfer (saturating at the limit; refused while
## the endless economy is frozen). Announced with the amount by DevControl.
func _dev_grant(user: String, args: Dictionary) -> String:
	var text: Variant = DevControl.text_arg(args)
	var limit := Balance.active().money_limit
	if text == null or not str(text).is_valid_int() or str(text).length() > 18 or int(str(text)) < 1 or int(str(text)) > limit:
		return "The amount must be a whole number from 1 to %d." % limit
	var refusal := host_transfer({user: int(str(text))})
	if refusal != "":
		return "Refused: %s." % refusal
	DevControl.note("+%d, wallet %d" % [int(str(text)), money(user)])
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
	var next_cursors := cursors.duplicate()
	var gains := _divide(user, Groups.team_of(user), value, next_cursors) if shared_income() else {user: value}
	if _transfer(gains) != "":
		stats.claims_refused += 1
		return false
	cursors = next_cursors
	if claimed.size() <= index / 8:
		claimed.resize(index / 8 + 1)
	claimed[index / 8] = claimed[index / 8] | (1 << (index % 8))
	stats.claims += 1
	_publish_now()
	ScoreLedger.host_note_loot(user, value)  # PBZ-140: the collector's loot statistic (awards, results)
	return true


## PBZ-062: `amount` divided equally among `recipients` (sorted stable ids): the quotient to each,
## and the remainder one unit each to the recipients from position `cursor` on, rotating. Returns
## {user: share}; the shares add up to `amount`.
static func split(amount: int, recipients: Array, cursor: int) -> Dictionary:
	var out := {}
	var count := recipients.size()
	if count == 0 or amount < 0:
		return out
	for recipient: Variant in recipients:
		out[recipient] = amount / count
	for k in amount % count:
		var recipient: Variant = recipients[(cursor + k) % count]
		out[recipient] = int(out[recipient]) + 1
	return out


## PBZ-062: a player's `fighter` money divided across the teams it earned its combat points for,
## in proportion to `buckets` {team: points} (largest remainder, ties to the lower team). Returns
## {team: money}; the parts add up to `fighter`.
static func bucket_shares(fighter: int, buckets: Dictionary) -> Dictionary:
	var total := 0
	for team: Variant in buckets:
		total += maxi(int(buckets[team]), 0)
	var out := {}
	if total <= 0 or fighter <= 0:
		return out
	var given := 0
	var remainders: Array = []
	for team: Variant in buckets:
		var exact := fighter * maxi(int(buckets[team]), 0)
		out[team] = exact / total
		given += exact / total
		remainders.append([exact % total, int(team)])
	remainders.sort_custom(func(a: Array, c: Array) -> bool: return int(a[0]) > int(c[0]) or (int(a[0]) == int(c[0]) and int(a[1]) < int(c[1])))
	for i in fighter - given:
		var team: int = remainders[i][1]
		out[team] = int(out[team]) + 1
	return out


## PBZ-062: shared income is on (the lobby option, team play).
func shared_income() -> bool:
	return MatchSetup.options.shared_income and MatchSetup.options.teams() and Groups.config.teams_enabled


## PBZ-062: the players who share `team`'s income now: the roster's players on it (away players with
## a reserved slot included), sorted by stable id.
func team_recipients(team: int) -> Array:
	var out: Array = []
	if team < 0:
		return out
	for user: String in Session.roster:
		if Groups.team_of(user) == team:
			out.append(user)
	out.sort()
	return out


## Host, PBZ-062: `amount` earned by `earner` for `team`, divided among the team's members (advancing
## the team's cursor in `next_cursors`); no team or no member: all to the earner.
func _divide(earner: String, team: int, amount: int, next_cursors: Dictionary) -> Dictionary:
	var recipients := team_recipients(team)
	if recipients.is_empty() or amount <= 0:
		return {earner: amount}
	var cursor := int(next_cursors.get(team, 0))
	var shares := split(amount, recipients, cursor)
	var remainder := amount % recipients.size()
	if remainder > 0:
		next_cursors[team] = (cursor + remainder) % MAX_CURSOR
		stats.remainders += remainder
	stats.shared += 1
	return shares


## Host, PBZ-062: a score event's combat points for its actor's team at that moment (objective
## occupancy points are not combat).
func _on_event_recorded(event: Dictionary, team: int) -> void:
	if not Session.is_host or frozen():
		return
	var points := int(event.get("points", 0))
	var actor := str(event.get("actor", ""))
	if points <= 0 or actor == "" or int(event.get("kind", 0)) == BalanceIds.ScoreEvent.OBJECTIVE_SECOND:
		return
	var round_id := int(event.get("round", 0))
	if round_id != fighter_round:
		fighter_points = {}
		fighter_round = round_id
	var own: Dictionary = fighter_points.get(actor, {})
	if not own.has(team) and own.size() >= MAX_BUCKETS:
		var oldest: int = own.keys()[0]
		points += int(own[oldest])
		own.erase(oldest)
	own[team] = mini(int(own.get(team, 0)) + points, ScoreLedger.MAX_VALUE)
	fighter_points[actor] = own
	_dirty = true


func _process(_delta: float) -> void:
	if not _dirty or not Session.is_host:
		return
	var now := Time.get_ticks_msec()
	if now - _published_msec < PUBLISH_INTERVAL_MS:
		return
	_published_msec = now
	_publish_now()


## Host, PBZ-066: the money side of one accepted purchase (Shop): `price` leaves `user`'s wallet
## atomically (refused, nothing taken, when it holds less) and the purchase of `level` of upgrade
## `id` is recorded; the state is sent at once, so it precedes the build change on the wire.
func host_purchase(user: String, id: int, level: int, price: int) -> bool:
	if not Session.is_host or price < 0 or level < 1 or not BalanceIds.Upgrade.values().has(id) or id == BalanceIds.Upgrade.NONE:
		return false
	if _transfer({user: -price}) != "":
		return false
	purchases[user] = PackedInt32Array([id, level])
	stats.purchases += 1
	_dirty = false
	serial = mini(serial + 1, MAX_SERIAL)
	state_changed.emit()
	Session.mark_session_dirty()
	_flush()  # now, not deferred: the build change follows
	return true


## New host (PBZ-113: once it is the host, after ScoreLedger's own takeover steps): completes the
## purchases its builds missed and pays a settled round its state has not paid (never twice).
func _after_takeover() -> void:
	_complete_purchases()
	if ScoreLedger.is_frozen() and paid_round != ScoreLedger.round_id:
		stats.late += 1
		host_pay_round(ScoreLedger.round_id)


## New host, PBZ-066: a recorded purchase whose level the builds lack was charged by the previous
## host but its build message never arrived: complete it (never charged again).
func _complete_purchases() -> void:
	for user: String in purchases:
		var row: PackedInt32Array = purchases[user]
		var id := row[0] as BalanceIds.Upgrade
		if Session.roster.has(user) and Builds.level_of(user, id) < row[1]:
			var levels := Builds.levels_of(user).duplicate()
			levels[int(id)] = row[1]
			if not Builds.set_levels(user, levels):
				continue
			stats.completed += 1
			AppLog.warn("shop", "Completed a purchase the previous host had charged: %s, upgrade %d level %d." % [user, int(id), row[1]])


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
	for table: Dictionary in [rewards, fighter_points, purchases]:
		for user: String in table.keys():
			if not Session.roster.has(user):
				table.erase(user)
				gone = true
	if gone:
		stats.dropped += 1
		_publish_now()


func _publish_now() -> void:
	_dirty = false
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


## The owner's money line ("Money 320", "Money 320 (+200)" while the paid round's results show),
## "" outside a match (diagnostics and tests; the arcade HUD draws the wallet itself, PBZ-130).
func hud_text() -> String:
	var me := Session.local_user_id()
	if me == "" or MatchPhases.phase() == PhaseMachine.Phase.NONE:
		return ""
	if frozen():
		return "Money %d (frozen)" % money(me)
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
		credited, spent, removed, "" if audit() else " AUDIT FAILED", stats.claims, loot_arena] + (" · shared income, cursors %s" % str(cursors)
		if shared_income() else "") + (" · purchases %d (completed %d)" % [stats.purchases, stats.completed] if stats.purchases > 0 else "")
