class_name BalanceIds
extends RefCounted
## Stable identifiers of balance entries (BALANCE.md; docs/features/progression.md "Balance
## configuration"). The numeric codes travel in network messages, snapshots and records: never
## renumber or reuse a code, only append new ones. Display text never identifies an entry.

## Purchasable upgrades and equipment (BALANCE.md §5, §6).
enum Upgrade {
	NONE = 0,
	MOVE_SPEED = 1,
	KNOCKBACK = 2,
	RESISTANCE = 3,
	JUMP_HEIGHT = 4,
	JUMP_CHARGES = 5,
	DODGE_CHARGES = 6,
	DODGE_DISTANCE = 7,
	DODGE_COOLDOWN = 8,
	AIR_CONTROL = 9,
	SLIDE_ACCELERATION = 10,
	RELOAD_SPEED = 11,
	MARKER_TIER = 20,
	HOPPER_CAPACITY = 21,
	ELECTRIC_FEED = 22,
	GAS_CAPACITY = 23,
	COMPRESSED_AIR = 24,
	BARREL_TIER = 25,
}

## Authoritative score events (BALANCE.md §7).
enum ScoreEvent {
	NONE = 0,
	HIT = 1,
	HEADSHOT_BONUS = 2,
	DOUBLE_HIT = 3,
	TRIPLE_HIT = 4,
	DOUBLE_HEADSHOT = 5,
	DIRECT_ELIMINATION = 6,
	ENVIRONMENTAL_ELIMINATION = 7,
	OBJECTIVE_REMOVAL = 8,
	DOUBLE_KILL = 9,
	TRIPLE_KILL = 10,
	SHUTDOWN = 11,
	OBJECTIVE_SECOND = 12,
}

## Money sources (BALANCE.md §10).
enum Reward {
	NONE = 0,
	PARTICIPATION = 1,
	WINNER = 2,
	FIGHTER = 3,
	LOOT_LOOSE = 4,
	LOOT_CHEST = 5,
	LOOT_STASH = 6,
	LOOT_TREASURE = 7,
}

## Aura tiers in ascending order (BALANCE.md §8; there is deliberately no Super Strong Man 2).
enum AuraTier {
	NORMAL = 0,
	IMPRESSIVE = 1,
	FANTASTIC = 2,
	MAJESTIC = 3,
	UNSTOPPABLE = 4,
	SUPER_STRONG_MAN = 5,
	SUPER_STRONG_MAN_3 = 6,
	SUPER_GOD_MAN = 7,
}

## Objective layouts chosen per arena (BALANCE.md §9).
enum ObjectiveMode {
	NONE = 0,
	SINGLE = 1,
	SEQUENTIAL = 2,
	MULTIPLE = 3,
}

## PBZ-077: arena size classes (PROCEDURAL_GENERATION.md §4.1, BALANCE.md §9). Generated
## definitions store the stable text ids of GenSelectionStage.SIZE_IDS, never these numbers.
enum SizeClass {
	SMALL = 0,
	MEDIUM = 1,
	LARGE = 2,
	HUGE = 3,
}

## PBZ-077: original arena biomes (GAME.md §9, PROCEDURAL_GENERATION.md §4.3): the visual and
## material profile, independent of topology (GenSelectionStage.BIOME_IDS).
enum Biome {
	GRASSLAND = 0,
	SNOW = 1,
	ROCKY = 2,
	ALIEN = 3,
	CLOUD = 4,
}

## PBZ-079: arena topology families (PROCEDURAL_GENERATION.md §4.2; GenTopologyStage.FAMILY_IDS).
## A family is selectable once its generation task implements it.
enum Topology {
	OPEN = 0,
	IRREGULAR = 1,
	DONUT = 2,
	ISLANDS = 3,
	SOFT_MOUNTAINS = 4,
	ROUGH_MOUNTAINS = 5,
	TEMPLE = 6,
	CITY = 7,
}

## Purchase refusal reasons (shop requests, EQ-11). Codes are stable; text comes from reason_text().
enum Refusal {
	OK = 0,
	UNKNOWN_UPGRADE = 1,
	INVALID_LEVEL = 2,
	MAXED = 3,
	UNREPRESENTABLE = 4,
	SATURATED = 5,
	UNAFFORDABLE = 6,
	NOT_NEXT_LEVEL = 7,  # PBZ-063: a request from another level than the buyer's (a skipped tier, a stale or repeated request)
	CLOSED = 8,  # PBZ-066: outside the shop phase of a live match, or a buyer not connected in the roster
}


static func reason_text(reason: Refusal) -> String:
	match reason:
		Refusal.OK: return ""
		Refusal.UNKNOWN_UPGRADE: return "Unknown upgrade."
		Refusal.INVALID_LEVEL: return "Invalid upgrade level."
		Refusal.MAXED: return "Already at the highest level."
		Refusal.UNREPRESENTABLE: return "This upgrade can no longer be priced."
		Refusal.SATURATED: return "This upgrade has reached its technical limit."
		Refusal.UNAFFORDABLE: return "Not enough money."
		Refusal.NOT_NEXT_LEVEL: return "That upgrade has changed. Check the shop again."
		Refusal.CLOSED: return "The shop is closed."
	return "Purchase refused."
