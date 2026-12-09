extends SceneTree
## PBZ-162 (BALANCE.md §12, ECO-01): the economy and combat pacing the active balance configuration
## gives, as evidence for tuning: catalogue prices and path totals, what the first round's
## guaranteed money buys, ten-round income for representative players at 2, 4 and 8 players (loot
## shared equally, its expected placement taken from the generation sweep), what a cycle's money
## buys, and per marker tier the effective fire rate, the shortest times to five hits and three
## headshots, a hopper's duration and flight times. Reads only BalanceConfig; changes nothing.
## Generation measures come from tools/gen_sweep.gd (GenSweep.play_report).
##
## <godot> --headless --path . -s res://tools/balance_report.gd -- --provider=none --profile=dev9 [--placed=0.97]

## Share of the loot budget the generator places (GenSweep: 97.0 % over seeds 1–1000, PBZ-162).
const DEFAULT_PLACED := 0.97
const PLAYER_COUNTS := [2, 4, 8]
const MAPS := 10
const DISTANCES := [10.0, 20.0, 40.0]


func _init() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			args[arg.get_slice("=", 0).trim_prefix("--")] = arg.get_slice("=", 1)
	var placed := float(args.get("placed", DEFAULT_PLACED))
	for line in report(Balance.active(), placed):
		print(line)
	quit(0)


## The report lines for `b`; `placed` = share of the loot budget actually placed.
static func report(b: BalanceConfig, placed: float) -> PackedStringArray:
	var lines: PackedStringArray = []
	lines.append("Balance %s" % b.fingerprint())
	# Catalogue: first price and the cost of the whole finite path (uncapped: the first six levels).
	var firsts: Array = []
	var finite_total := 0
	var equipment_total := 0
	var entries: PackedStringArray = []
	for s: UpgradeSpec in b.upgrades:
		var first := b.next_price(s.id, 0)
		var path := 0
		var levels := 6 if s.uncapped() else s.max_level
		for level in levels:
			path += maxi(0, b.next_price(s.id, level))
		if not s.uncapped():
			finite_total += path
			if int(s.id) >= int(BalanceIds.Upgrade.MARKER_TIER):
				equipment_total += path
		firsts.append(first)
		entries.append("%s %d (%s %d)" % [s.key, first, "6 levels" if s.uncapped() else "path", path])
	lines.append("catalogue (first price, path total): %s" % ", ".join(entries))
	lines.append("every finite path: %d; every equipment path: %d" % [finite_total, equipment_total])
	firsts.sort()
	# ECO-01: the first round's guaranteed money.
	var winner := b.participation_reward + b.winner_reward
	lines.append("round 1: participation %d buys %d of %d first purchases (cheapest %d); a winner (%d) buys %d"
		% [b.participation_reward, _affordable(firsts, b.participation_reward), firsts.size(), firsts[0], winner, _affordable(firsts, winner)])
	# Ten maps of income per representative player.
	for n: int in PLAYER_COUNTS:
		var loot := int(roundf(float(b.loot_budget(n, 0.5)) * placed / n))
		var least := MAPS * (b.participation_reward + loot)
		var half := least + MAPS / 2 * b.winner_reward + MAPS * b.fighter_reward_cap / 2
		var most := least + MAPS * (b.winner_reward + b.fighter_reward_cap)
		lines.append("%d players, ten maps (loot share %d per map): never winning %d (%d first purchases, cheapest first); winning half with half the fighter cap %d (%d); winning all at the cap %d (%d)"
			% [n, loot, least, _greedy(firsts, least), half, _greedy(firsts, half), most, _greedy(firsts, most)])
	# Combat pacing per marker tier on the starting and the electric feed.
	for tier in b.marker_rates.size():
		var parts: PackedStringArray = []
		for electric: bool in [false, true]:
			var rate := b.fire_rate(tier, electric)
			parts.append("%s %.0f/s: five hits %.2f s, three heads %.2f s, hopper %d lasts %.1f s" % ["electric" if electric else "gravity",
				rate, 4.0 / rate, 2.0 / rate, b.hopper_capacity_at(0), b.hopper_capacity_at(0) / rate])
		lines.append("marker tier %d (%.0f/s): %s" % [tier, b.marker_rate_at(tier), "; ".join(parts)])
	for tier in b.barrel_speeds.size():
		var speed := b.barrel_speed_at(tier)
		var times: PackedStringArray = []
		for d: float in DISTANCES:
			times.append("%.0f m %.2f s" % [d, d / speed])
		lines.append("barrel tier %d (%.0f m/s): %s" % [tier, speed, ", ".join(times)])
	return lines


## How many of the sorted prices `money` buys separately (one at a time).
static func _affordable(sorted_prices: Array, money: int) -> int:
	var n := 0
	for p: int in sorted_prices:
		n += 1 if p > 0 and p <= money else 0
	return n


## How many first purchases `money` pays together, cheapest first.
static func _greedy(sorted_prices: Array, money: int) -> int:
	var left := money
	var n := 0
	for p: int in sorted_prices:
		if p > 0 and p <= left:
			left -= p
			n += 1
	return n
