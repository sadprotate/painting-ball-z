class_name ShopOffers
extends RefCounted
## PBZ-129 (GAME.md §8.3, ECO-08): what the shop shows for one player's build: the upgrade
## categories, each upgrade's level, current and next value, price and whether it can be bought,
## and the component notes (the marker and hopper bottleneck, what a conversion keeps). Pure
## functions of the balance catalogue (BalanceConfig), the player's levels (Builds) and wallet
## (Economy): the shop panel and the tests share them. The host still decides every purchase
## (Shop.host_purchase); nothing here changes any state.

## Display categories in order: [title, upgrade ids]. A catalogue entry not listed here is shown
## under "Other", so a new upgrade never disappears from the shop.
const CATEGORIES: Array = [
	["Marker", [BalanceIds.Upgrade.MARKER_TIER, BalanceIds.Upgrade.HOPPER_CAPACITY, BalanceIds.Upgrade.ELECTRIC_FEED,
		BalanceIds.Upgrade.GAS_CAPACITY, BalanceIds.Upgrade.COMPRESSED_AIR, BalanceIds.Upgrade.BARREL_TIER, BalanceIds.Upgrade.RELOAD_SPEED]],
	["Movement", [BalanceIds.Upgrade.MOVE_SPEED, BalanceIds.Upgrade.JUMP_HEIGHT, BalanceIds.Upgrade.JUMP_CHARGES,
		BalanceIds.Upgrade.AIR_CONTROL, BalanceIds.Upgrade.SLIDE_ACCELERATION]],
	["Dodge", [BalanceIds.Upgrade.DODGE_CHARGES, BalanceIds.Upgrade.DODGE_DISTANCE, BalanceIds.Upgrade.DODGE_COOLDOWN]],
	["Knockback", [BalanceIds.Upgrade.KNOCKBACK, BalanceIds.Upgrade.RESISTANCE]],
]

## Offer states.
enum State { BUY, POOR, MAX, LIMIT }


## [{title, ids: Array[int]}] in display order, with only the catalogue's upgrades; "Other" last
## when the catalogue has entries no category names.
static func categories(balance: BalanceConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var listed := {}
	for category: Array in CATEGORIES:
		var ids: Array[int] = []
		for id: int in category[1]:
			listed[id] = true
			if balance.spec(id as BalanceIds.Upgrade) != null:
				ids.append(id)
		if not ids.is_empty():
			out.append({title = category[0], ids = ids})
	var other: Array[int] = []
	for spec: UpgradeSpec in balance.upgrades:
		if spec.id != BalanceIds.Upgrade.NONE and not listed.has(int(spec.id)):
			other.append(int(spec.id))
	if not other.is_empty():
		out.append({title = "Other", ids = other})
	return out


## Everything the shop shows for upgrade `id` of a build (`levels`: id -> level) with `wallet`:
## {id, label, level, max_level (-1 = no limit), level_text, price (-1 = none), price_text,
## current, next ("" at the top), state (State), reason ("" when it can be bought), note}.
static func offer(id: int, levels: Dictionary, wallet: int, balance: BalanceConfig) -> Dictionary:
	var spec := balance.spec(id as BalanceIds.Upgrade)
	var level := int(levels.get(id, 0))
	var out := {id = id, label = spec.label if spec else "Unknown", level = level, max_level = spec.max_level if spec else 0,
		level_text = "", price = -1, price_text = "", current = value_text(id, levels, balance), next = "", state = State.MAX,
		reason = "", note = note(id, levels, balance)}
	if spec == null:
		out.reason = BalanceIds.reason_text(BalanceIds.Refusal.UNKNOWN_UPGRADE)
		return out
	out.level_text = ("Level %d" % level) if spec.uncapped() else ("Level %d of %d" % [level, spec.max_level])
	var code := balance.purchase_refusal(id, level, wallet)
	match code:
		BalanceIds.Refusal.OK:
			out.state = State.BUY
		BalanceIds.Refusal.UNAFFORDABLE:
			out.state = State.POOR
		BalanceIds.Refusal.MAXED:
			out.state = State.MAX
		_:
			out.state = State.LIMIT
	if out.state == State.BUY or out.state == State.POOR:
		var next_levels := levels.duplicate()
		next_levels[id] = level + 1
		out.next = value_text(id, next_levels, balance)
		out.price = balance.next_price(id as BalanceIds.Upgrade, level)
		out.price_text = money_text(out.price)
	if out.state == State.POOR:
		out.reason = "Not enough money: %s more needed." % money_text(out.price - wallet)
	elif out.state == State.MAX:
		out.reason = "Highest level reached."
	elif out.state == State.LIMIT:
		out.reason = BalanceIds.reason_text(code)
	return out


## The player-facing value of upgrade `id` in a build, e.g. "Pro marker · 8/s".
static func value_text(id: int, levels: Dictionary, balance: BalanceConfig) -> String:
	var b := balance
	var l := int(levels.get(id, 0))
	var gear := Loadout.from_levels(levels, b)
	match id:
		BalanceIds.Upgrade.MOVE_SPEED:
			return "%s m/s running speed" % number(b.move_speed_at(l), 1)
		BalanceIds.Upgrade.KNOCKBACK:
			return "%d%% knockback dealt" % roundi(b.outgoing_factor(l) * 100.0)
		BalanceIds.Upgrade.RESISTANCE:
			return "%d%% knockback taken" % roundi(b.resistance_factor(l) * 100.0)
		BalanceIds.Upgrade.JUMP_HEIGHT:
			return "%d%% jump height" % roundi(pow(b.jump_speed_at(l) / b.jump_speed, 2.0) * 100.0)
		BalanceIds.Upgrade.JUMP_CHARGES:
			var jumps := b.jump_charges_at(l)
			return "%d jump%s before landing" % [jumps, "" if jumps == 1 else "s"]
		BalanceIds.Upgrade.DODGE_CHARGES:
			var dodges := b.dodge_charges_at(l)
			return "%d dodge%s" % [dodges, "" if dodges == 1 else "s"]
		BalanceIds.Upgrade.DODGE_DISTANCE:
			return "%d%% dodge distance" % roundi(b.dodge_impulse_at(l) / b.dodge_impulse * 100.0)
		BalanceIds.Upgrade.DODGE_COOLDOWN:
			return "%s s per dodge charge" % number(b.dodge_cooldown_at(l), 2)
		BalanceIds.Upgrade.AIR_CONTROL:
			return "%d%% air control" % roundi(b.air_acceleration_at(l) / b.air_acceleration * 100.0)
		BalanceIds.Upgrade.SLIDE_ACCELERATION:
			return "%d%% slide acceleration" % roundi(b.slope_factor_at(l) / b.slope_acceleration_factor * 100.0)
		BalanceIds.Upgrade.RELOAD_SPEED:
			return "%s s reload (%d balls)" % [number(gear.reload_seconds(), 2), gear.hopper_capacity()]
		BalanceIds.Upgrade.MARKER_TIER:
			return "%s marker · %s/s" % [gear.marker_name(), number(gear.marker_rate(), 1)]
		BalanceIds.Upgrade.HOPPER_CAPACITY:
			return "%d balls" % gear.hopper_capacity()
		BalanceIds.Upgrade.ELECTRIC_FEED:
			return "%s hopper · feeds %s/s" % [gear.feed_name(), number(gear.feed_rate(), 1)]
		BalanceIds.Upgrade.GAS_CAPACITY:
			return "%d shots of %s" % [gear.gas_capacity(), gear.propellant_name()]
		BalanceIds.Upgrade.COMPRESSED_AIR:
			return "%s · %s" % [gear.propellant_name(), "vapor clouds your view" if gear.makes_vapor() else "no vapor"]
		BalanceIds.Upgrade.BARREL_TIER:
			return "%s barrel · %s m/s · %d m range" % [gear.barrel_name(), number(gear.launch_speed(), 1), roundi(gear.effective_range())]
	return "Level %d" % l


## Component compatibility and limits of upgrade `id` for this build ("" when there is nothing to
## say): the marker and hopper bottleneck (GAME.md §7: the shop must show it), what a capacity or
## conversion keeps, sequential charges, no limit on repeatable statistics.
static func note(id: int, levels: Dictionary, balance: BalanceConfig) -> String:
	var b := balance
	var gear := Loadout.from_levels(levels, b)
	var spec := b.spec(id as BalanceIds.Upgrade)
	match id:
		BalanceIds.Upgrade.MARKER_TIER:
			var next := levels.duplicate()
			next[id] = int(levels.get(id, 0)) + 1
			var after := Loadout.from_levels(next, b)
			if gear.feed_limited():
				return "Limited: your %s hopper feeds only %s/s, so you fire %s/s, not %s/s. The Electric Hopper removes the limit." % [
					gear.feed_name().to_lower(), number(gear.feed_rate(), 1), number(gear.fire_rate(), 1), number(gear.marker_rate(), 1)]
			if spec and not spec.uncapped() and int(levels.get(id, 0)) < spec.max_level and after.feed_limited():
				return "Needs the Electric Hopper to fire faster than %s/s: the %s hopper feeds at most %s/s." % [
					number(after.feed_rate(), 1), gear.feed_name().to_lower(), number(after.feed_rate(), 1)]
			return "Hold fire for automatic shots. Each shot uses one ball and one unit of gas."
		BalanceIds.Upgrade.ELECTRIC_FEED:
			if gear.electric_feed:
				return "Feeds up to %s/s: no marker is held back." % number(gear.feed_rate(), 1)
			if gear.feed_limited():
				return "Your %s/s marker fires only %s/s now: this lifts the limit to %s/s. Keeps your hopper capacity." % [
					number(gear.marker_rate(), 1), number(gear.fire_rate(), 1), number(b.electric_feed_rate, 1)]
			return "Feeds up to %s/s instead of %s/s: worth it once your marker fires faster than %s/s. Keeps your hopper capacity." % [
				number(b.electric_feed_rate, 1), number(b.gravity_feed_rate, 1), number(b.gravity_feed_rate, 1)]
		BalanceIds.Upgrade.HOPPER_CAPACITY:
			var next := levels.duplicate()
			next[id] = int(levels.get(id, 0)) + 1
			var after := Loadout.from_levels(next, b)
			if after.hopper_capacity() != gear.hopper_capacity():
				return "Keeps the feed type. A bigger hopper reloads slower: %s s now, %s s after." % [number(gear.reload_seconds(), 2), number(after.reload_seconds(), 2)]
			return "Keeps the feed type. Reload: %s s." % number(gear.reload_seconds(), 2)
		BalanceIds.Upgrade.RELOAD_SPEED:
			return "Reload time also grows with hopper capacity. You can fire while reloading."
		BalanceIds.Upgrade.GAS_CAPACITY:
			return "Keeps the propellant. Gas refills instantly at your spawn's refill zone."
		BalanceIds.Upgrade.COMPRESSED_AIR:
			return "Keeps the tank size. Compressed air leaves no vapor cloud in front of you." if gear.makes_vapor() else "No vapor cloud in front of you."
		BalanceIds.Upgrade.BARREL_TIER:
			return "Faster balls and longer range. No upgrade changes accuracy."
		BalanceIds.Upgrade.JUMP_CHARGES, BalanceIds.Upgrade.DODGE_CHARGES:
			return "Bought one after another, at most %d in all." % (b.jump_charges_at(spec.max_level) if id == BalanceIds.Upgrade.JUMP_CHARGES else b.dodge_charges_at(spec.max_level)) if spec else ""
		BalanceIds.Upgrade.RESISTANCE:
			return "No level limit; every level costs more. Never full immunity."
		BalanceIds.Upgrade.DODGE_COOLDOWN:
			return "Recovery time of one dodge charge."
	if spec and spec.uncapped():
		return "No level limit; every level costs more."
	return ""


## The marker line of the shop: "Fires 5/s · Pro marker 8/s · Gravity-fed hopper 5/s (limits the rate)".
static func fire_summary(levels: Dictionary, balance: BalanceConfig) -> String:
	var gear := Loadout.from_levels(levels, balance)
	return "Fires %s/s · %s marker %s/s · %s hopper %s/s%s" % [number(gear.fire_rate(), 1), gear.marker_name(), number(gear.marker_rate(), 1),
		gear.feed_name(), number(gear.feed_rate(), 1), " (limits the rate)" if gear.feed_limited() else ""]


## True when the wallet buys at least one upgrade.
static func anything_affordable(levels: Dictionary, wallet: int, balance: BalanceConfig) -> bool:
	for spec: UpgradeSpec in balance.upgrades:
		if spec.id != BalanceIds.Upgrade.NONE and balance.purchase_refusal(spec.id, int(levels.get(int(spec.id), 0)), wallet) == BalanceIds.Refusal.OK:
			return true
	return false


## "$1,240".
static func money_text(amount: int) -> String:
	var digits := str(absi(amount))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return "%s$%s%s" % ["-" if amount < 0 else "", digits, out]


## A number with at most `decimals` decimals, without trailing zeros ("8", "1.5", "0.85"); the HUD uses it too.
static func number(value: float, decimals: int) -> String:
	var text := String.num(value, decimals)
	return text.rstrip("0").rstrip(".") if "." in text else text
