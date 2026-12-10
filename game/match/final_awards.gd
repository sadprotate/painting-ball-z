class_name FinalAwards
extends RefCounted
## PBZ-140 (GAME.md §15 "Final scoreboard" and §17 "Final awards", UI-11): the lightweight awards
## section of the final scoreboard. Recognition only: never a victory rule, no achievements
## framework, nothing kept after the session.
##
## Computed from the finalized cycle's record (CycleResults.rows: the host's authoritative cycle
## statistics, frozen at the cycle's last settlement, replicated to every peer and recovered after a
## host change). A pure function of that record, so every client and a new host show exactly the
## same awards without sending anything else. Each award goes to every player with the highest value
## (ties shared); an award whose highest value is 0 is not given. Departed players keep their
## awards (shown as CycleResults.DEPARTED).

## In display order: id, title, what it is for, the statistic (ScoreLedger.Stat), the value's unit
## (singular, plural; "aura" and "money" are written specially).
const AWARDS: Array[Dictionary] = [
	{id = "eliminator", title = "Top Eliminator", what = "Most eliminations", stat = ScoreLedger.Stat.KILLS, unit = ["elimination", "eliminations"]},
	{id = "sharpshooter", title = "Sharpshooter", what = "Most headshots", stat = ScoreLedger.Stat.HEADSHOTS, unit = ["headshot", "headshots"]},
	{id = "ring_out", title = "Ring-Out Master", what = "Most ring-outs", stat = ScoreLedger.Stat.RING_OUTS, unit = ["ring-out", "ring-outs"]},
	{id = "zone_breaker", title = "Zone Breaker", what = "Most objective removals", stat = ScoreLedger.Stat.REMOVALS, unit = ["removal", "removals"]},
	{id = "zone_holder", title = "Zone Holder", what = "Most objective points", stat = ScoreLedger.Stat.OBJECTIVE, unit = ["point", "points"]},
	{id = "unstoppable", title = "Unstoppable", what = "Longest elimination streak", stat = ScoreLedger.Stat.BEST_STREAK, unit = ["in a row", "in a row"]},
	{id = "power_peak", title = "Power Peak", what = "Highest aura reached", stat = ScoreLedger.Stat.BEST_AURA, unit = ["aura", "aura"]},
	{id = "treasure", title = "Treasure Hunter", what = "Most loot collected", stat = ScoreLedger.Stat.LOOT, unit = ["money", "money"]},
]


## The awards given for `rows` (user -> CycleResults record: team + 1, then the cycle values), in
## display order: [{id, title, what, stat, value, winners (user ids, sorted)}]. Ties shared; none
## for a highest value of 0.
static func compute(rows: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for award: Dictionary in AWARDS:
		var index := 1 + int(award.stat)
		var best := 0
		var winners: Array[String] = []
		for user: String in rows:
			var record: PackedInt32Array = rows[user]
			if index >= record.size():
				continue
			var value := int(record[index])
			if value > best:
				best = value
				winners = [user]
			elif value == best and value > 0:
				winners.append(user)
		if best <= 0:
			continue
		winners.sort()
		out.append({id = award.id, title = award.title, what = award.what, stat = award.stat, value = best, winners = winners})
	return out


## The finalized cycle's awards (every peer).
static func current() -> Array[Dictionary]:
	return compute(CycleResults.rows) if CycleResults.has_result() else ([] as Array[Dictionary])


## "12 eliminations", "1 headshot", "7 in a row", "Super God Man" (aura), "$240" (loot).
static func value_text(award: Dictionary) -> String:
	var value := int(award.value)
	var spec := _spec(str(award.id))
	var unit: Array = spec.get("unit", ["", ""])
	match str(unit[0]):
		"aura":
			return Auras.tier_name(value)
		"money":
			return ShopOffers.money_text(value)
	return "%d %s" % [value, unit[0] if value == 1 else unit[1]]


## "Ann", "Ann and Bob", "Ann, Bob and Cleo" (CycleResults names: departed players included).
static func winners_text(award: Dictionary) -> String:
	var names := PackedStringArray()
	for user: String in award.winners:
		names.append(CycleResults.name_of(user))
	if names.size() <= 1:
		return "".join(names)
	return ", ".join(names.slice(0, names.size() - 1)) + " and " + names[names.size() - 1]


static func _spec(id: String) -> Dictionary:
	for award: Dictionary in AWARDS:
		if award.id == id:
			return award
	return {}
