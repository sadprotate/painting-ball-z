class_name ArenaFacts
extends RefCounted
## PBZ-138 (GAME.md §9.5, GEN-13): what the round's cinematic says about a generated arena: a name
## derived from its seed and the facts players need before the round (biome, layout, size,
## gravity, objective, notable hazards, movement features, loot). Read from the arena definition,
## identical on every peer; text only. Loot is summarized by kind and hidden loot is never counted
## or located (GAME.md §9.5: do not expose every hidden treasure location).

## Display names of the biomes (GenSelectionStage.BIOME_IDS) and layouts (GenTopologyStage.FAMILY_IDS).
const BIOME_NAMES := {"grassland": "Grassland", "snow": "Snowfield", "rocky": "Rocky", "alien": "Alien", "cloud": "Cloud"}
const FAMILY_NAMES := {"open": "Open field", "irregular": "Broken ground", "donut": "Ring", "islands": "Islands",
	"soft_mountains": "Rolling hills", "rough_mountains": "Crags", "temple": "Temple", "city": "City blocks"}
## The arena's name: a word of its biome and a word of its layout, chosen by its seed.
const NAME_FIRST := {
	"grassland": ["Meadow", "Clover", "Sunny", "Verdant", "Breezy", "Wildflower"],
	"snow": ["Frostbite", "Glacier", "Snowdrift", "Icicle", "Blizzard", "Polar"],
	"rocky": ["Boulder", "Granite", "Canyon", "Rubble", "Flint", "Quarry"],
	"alien": ["Neon", "Nebula", "Crystal", "Xeno", "Plasma", "Starfall"],
	"cloud": ["Skyhigh", "Cumulus", "Thunder", "Nimbus", "Zephyr", "Stratos"],
}
const NAME_SECOND := {
	"open": ["Field", "Plains", "Commons", "Flats"],
	"irregular": ["Badlands", "Scramble", "Patchwork", "Rumble"],
	"donut": ["Ring", "Loop", "Crater", "Halo"],
	"islands": ["Isles", "Archipelago", "Atolls", "Reefs"],
	"soft_mountains": ["Hills", "Downs", "Knolls", "Rises"],
	"rough_mountains": ["Crags", "Peaks", "Spires", "Ridges"],
	"temple": ["Temple", "Sanctum", "Shrine", "Ziggurat"],
	"city": ["Blocks", "District", "Plaza", "Rooftops"],
}
## Hazards and movement features by record kind (HazardKit.KINDS, FeatureKit.KINDS), in display order.
const HAZARD_NAMES := {"lava": "Lava", "collapse": "Collapsing bridges", "wind": "Wind", "fan": "Fans", "ice": "Ice", "water": "Water"}
const MOVEMENT_NAMES := {"pad": "Launch pads", "platform": "Moving platforms", "portal": "Portals"}


## "Frostbite Isles" for a generated arena (its biome, layout and seed); a hand-made scene's file
## name in words ("Graybox arena") when there is no definition.
static func map_name(definition: Dictionary, seed_value: int, scene_path := "") -> String:
	var biome := str(definition.get("biome", ""))
	var family := str((definition.get("topology", {}) as Dictionary).get("family", "")) if definition.get("topology") is Dictionary else ""
	if not NAME_FIRST.has(biome) or not NAME_SECOND.has(family):
		var base := scene_path.get_file().get_basename().replace("_", " ").strip_edges()
		return base.capitalize() if base != "" else "Arena"
	var first: Array = NAME_FIRST[biome]
	var second: Array = NAME_SECOND[family]
	return "%s %s" % [first[posmod(seed_value, first.size())], second[posmod(seed_value / first.size(), second.size())]]


## The facts shown in the cinematic, in order: [{label ("BIOME"), value ("Snowfield")}]. A hand-made
## scene has a single line.
## PBZ-164 (GAME.md §17 "Generation fallback ... announced clearly to every player"): `fallback`
## (the descriptor's flag, replicated to every peer) puts GenResult.FALLBACK_NOTICE first.
static func facts(definition: Dictionary, fallback := false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if fallback:
		out.append({label = "NOTE", value = GenResult.FALLBACK_NOTICE})
	if definition.is_empty() or not definition.has("biome"):
		out.append({label = "MAP", value = "Hand-made test arena"})
		return out
	var topology: Dictionary = definition.get("topology", {}) if definition.get("topology") is Dictionary else {}
	var size: Dictionary = definition.get("size", {}) if definition.get("size") is Dictionary else {}
	out.append({label = "BIOME", value = str(BIOME_NAMES.get(str(definition["biome"]), str(definition["biome"]).capitalize()))})
	out.append({label = "LAYOUT", value = str(FAMILY_NAMES.get(str(topology.get("family", "")), str(topology.get("family", "?")).capitalize()))})
	out.append({label = "SIZE", value = "%s · %d m" % [str(size.get("class", "?")).capitalize(), roundi(float(size.get("diameter", 0.0)))]})
	out.append({label = "GRAVITY", value = gravity_text(float(definition.get("gravity", 1.0)))})
	out.append({label = "OBJECTIVE", value = objective_text(definition.get("objectives", {}) if definition.get("objectives") is Dictionary else {})})
	var kinds := kind_counts(definition)
	out.append({label = "HAZARDS", value = _listed(kinds, HAZARD_NAMES)})
	out.append({label = "MOVEMENT", value = _listed(kinds, MOVEMENT_NAMES)})
	out.append({label = "LOOT", value = loot_text(definition.get("loot", {}) if definition.get("loot") is Dictionary else {})})
	return out


## "Normal", "Low · ×0.5", "High · ×1.5".
static func gravity_text(multiplier: float) -> String:
	if is_equal_approx(multiplier, 1.0):
		return "Normal"
	return "%s · ×%s" % ["Low" if multiplier < 1.0 else "High", GenSelectionStage.gravity_text(multiplier)]


## "Eliminations only", "One hill", "Moving hill · 4 spots", "3 hills" (ObjectiveKit modes).
static func objective_text(objectives: Dictionary) -> String:
	var n := (objectives.get("zones", []) as Array).size() if objectives.get("zones") is Array else 0
	match str(objectives.get("mode", "none")):
		"single":
			return "One hill · hold it to score"
		"sequential":
			return "Moving hill · %d spots" % n
		"multiple":
			return "%d hills · hold them to score" % n
	return "Eliminations only"


## Record counts by kind: the hazards' and the features' (each lava record, water basin, bridge…).
static func kind_counts(definition: Dictionary) -> Dictionary:
	var counts := {}
	for key: String in ["hazards", "features"]:
		var records: Variant = definition.get(key, [])
		if not records is Array:
			continue
		for record: Variant in records:
			if record is Dictionary:
				var kind := str((record as Dictionary).get("kind", ""))
				counts[kind] = int(counts.get(kind, 0)) + 1
	return counts


## "Money ×6 · Chests ×2 · Hidden loot to find": visible kinds counted, hidden ones (stashes and
## parkour treasures) only mentioned; "None" without loot.
static func loot_text(loot: Dictionary) -> String:
	var money := 0
	var chests := 0
	var hidden := false
	for item: Variant in (loot.get("items", []) if loot.get("items") is Array else []):
		match str((item as Dictionary).get("kind", "")) if item is Dictionary else "":
			"loose":
				money += 1
			"chest", "locker":
				chests += 1
			"stash", "treasure":
				hidden = true
	var parts := PackedStringArray()
	if money > 0:
		parts.append("Money ×%d" % money)
	if chests > 0:
		parts.append("Chests ×%d" % chests)
	if hidden:
		parts.append("Hidden loot to find")
	return " · ".join(parts) if not parts.is_empty() else "None"


static func _listed(counts: Dictionary, names: Dictionary) -> String:
	var parts := PackedStringArray()
	for kind: String in names:
		var n := int(counts.get(kind, 0))
		if n > 0:
			parts.append("%s ×%d" % [names[kind], n])
	return " · ".join(parts) if not parts.is_empty() else "None"
