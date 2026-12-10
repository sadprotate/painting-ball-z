class_name LootKit
extends RefCounted
## PBZ-109 (PROCEDURAL_GENERATION.md §3 step 7 and §11, GAME.md §10, BALANCE.md §10.1, GEN-11,
## ECO-02; generation.md "Loot"): the loot of an arena definition (`loot`), placed by GenLootStage
## and read by the arena (its pickups) and the pickup runtime (LootPickups). Plain data,
## seed-derived, no mutable state (what has been collected is Economy's claims bitset):
##   - `budget`: the money the generator aimed at (BalanceConfig.loot_budget's formula);
##   - `items`: [{`id` "loot<k>" (k: the item's index, its claim bit in Economy), `kind` (KINDS:
##     a loose money pickup, a visible chest or locker, a hidden stash, a parkour treasure),
##     `point` (the ground point it stands on), `value` (money, the profile's denomination of its
##     kind), `tag` (the route difficulty of its ground from the main region: GenReach.MODE_NAMES,
##     never "none")}], in placement order (treasures, stashes, chests and lockers, loose pickups).
## Walking over an item collects it: a player's feet within PICKUP_RADIUS of its point horizontally
## and from PICKUP_BELOW below to PICKUP_ABOVE above it (contains()); no interaction button.

const KINDS: Array[String] = ["loose", "chest", "locker", "stash", "treasure"]
## Bounds a definition from the wire must respect (loot_error); Economy.MAX_LOOT bounds the claims.
const MAX_ITEMS := 64
const MAX_VALUE := 100000
## The pickup volume around an item's point (m).
const PICKUP_RADIUS := 1.0
const PICKUP_BELOW := 0.5
const PICKUP_ABOVE := 1.6


## The record of an arena without loot.
static func none() -> Dictionary:
	return {"budget": 0, "items": []}


## An item record (its point quantized like terrain pieces).
static func item(index: int, kind: String, point: Vector3, value: int, tag: String) -> Dictionary:
	return {"id": "loot%d" % index, "kind": kind, "point": TerrainKit.qv(point), "value": value, "tag": tag}


## The reward category of `kind` (BalanceIds.Reward): a locker is a chest.
static func reward_of(kind: String) -> BalanceIds.Reward:
	match kind:
		"loose": return BalanceIds.Reward.LOOT_LOOSE
		"chest", "locker": return BalanceIds.Reward.LOOT_CHEST
		"stash": return BalanceIds.Reward.LOOT_STASH
		"treasure": return BalanceIds.Reward.LOOT_TREASURE
	return BalanceIds.Reward.NONE


## True when feet at `pos` are in `loot_item`'s pickup volume.
static func contains(loot_item: Dictionary, pos: Vector3) -> bool:
	var p: Vector3 = loot_item["point"]
	return (Vector2(pos.x - p.x, pos.z - p.z).length() <= PICKUP_RADIUS and pos.y >= p.y - PICKUP_BELOW
		and pos.y <= p.y + PICKUP_ABOVE)


## The money of every item of `loot`.
static func total(loot: Dictionary) -> int:
	var sum := 0
	for entry: Dictionary in loot.get("items", []):
		sum += int(entry["value"])
	return sum


## Items of `loot` per kind, KINDS order.
static func counts(loot: Dictionary) -> Array[int]:
	var out: Array[int] = [0, 0, 0, 0, 0]
	for entry: Dictionary in loot.get("items", []):
		var k := KINDS.find(str(entry["kind"]))
		if k >= 0:
			out[k] += 1
	return out


## "" for a valid loot record, otherwise the reason (definitions from the wire:
## GeneratedArena.definition_error).
static func loot_error(loot: Variant) -> String:
	if not loot is Dictionary:
		return "loot malformed"
	var l: Dictionary = loot
	var budget: Variant = l.get("budget")
	var items: Variant = l.get("items")
	if not budget is int or not items is Array:
		return "loot malformed"
	var listed: Array = items
	if int(budget) < 0 or int(budget) > MAX_VALUE or listed.size() > MAX_ITEMS:
		return "loot out of range"
	for k in listed.size():
		var problem := _item_error(listed[k], k)
		if problem != "":
			return problem
	return ""


static func _item_error(entry: Variant, index: int) -> String:
	if not entry is Dictionary:
		return "loot: item %d malformed" % index
	var record: Dictionary = entry
	if str(record.get("id", "")) != "loot%d" % index:
		return "loot: item %d id invalid" % index
	if str(record.get("kind", "")) not in KINDS:
		return "loot: item %d kind invalid" % index
	var point: Variant = record.get("point")
	if not point is Vector3 or not (point as Vector3).is_finite():
		return "loot: item %d point invalid" % index
	var p: Vector3 = point
	if maxf(absf(p.x), maxf(absf(p.y), absf(p.z))) > TerrainKit.MAX_EXTENT:
		return "loot: item %d point out of range" % index
	var value: Variant = record.get("value")
	if not value is int or int(value) < 0 or int(value) > MAX_VALUE:
		return "loot: item %d value invalid" % index
	var tag := str(record.get("tag", ""))
	if tag not in GenReach.MODE_NAMES or tag == GenReach.MODE_NAMES[GenReach.NONE]:
		return "loot: item %d tag invalid" % index
	return ""
