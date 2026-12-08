class_name GenSelectionStage
extends GenStage
## PBZ-077 (PROCEDURAL_GENERATION.md §3 step 1, §4.1 and §4.3, GAME.md §9, GEN-02, GEN-06;
## generation.md "Size and biome selection"): the first generation stage. Chooses the arena's size
## class from the player-count-weighted table (player count weights the probability, it never sets
## a minimum or maximum: rare extremes stay possible), a traversal diameter within that class, and
## an original biome independent of topology. Values come from the generation profile
## (ctx.values: BalanceConfig.generation_values()), streams "size" and "biome".
## The fallback takes the most likely size class for the player count, its middle diameter and the
## Earth-like grassland biome.
## Definition: size = {class (SIZE_IDS), diameter (metres)}, biome (BIOME_IDS).

## Stable text ids per BalanceIds.SizeClass and BalanceIds.Biome (stored in definitions).
const SIZE_IDS: Array[String] = ["small", "medium", "large", "huge"]
const BIOME_IDS: Array[String] = ["grassland", "snow", "rocky", "alien", "cloud"]
const FALLBACK_BIOME := BalanceIds.Biome.GRASSLAND
## Size table band per generation player count (index = players): 2, 3–4, 5–6, 7–8.
const BANDS: Array[int] = [0, 0, 0, 1, 1, 2, 2, 3, 3]


func _init() -> void:
	stage_name = "selection"


func run(ctx: GenContext) -> String:
	var weights := size_weights(ctx.values, ctx.descriptor.players)
	var bounds: PackedFloat64Array = ctx.values.get("size_diameters", PackedFloat64Array())
	var step := float(ctx.values.get("size_diameter_step", 0.5))
	if weights.size() != SIZE_IDS.size() or bounds.size() != SIZE_IDS.size() + 1:
		return "size configuration incomplete"
	var biome_weights: PackedFloat64Array = ctx.values.get("biome_weights", PackedFloat64Array())
	if biome_weights.size() != BIOME_IDS.size():
		return "biome configuration incomplete"
	var size_class: int
	var diameter: float
	var biome: int
	if ctx.fallback:
		size_class = most_likely(weights)
		diameter = (bounds[size_class] + bounds[size_class + 1]) * 0.5
		biome = FALLBACK_BIOME
	else:
		size_class = ctx.rng("size").weighted_index(Array(weights))
		if size_class < 0:
			return "no size class has a positive weight"
		diameter = ctx.rng("size").range_float(bounds[size_class], bounds[size_class + 1])
		biome = ctx.rng("biome").weighted_index(Array(biome_weights))
		if biome < 0:
			return "no biome has a positive weight"
	diameter = clampf(snappedf(diameter, step), bounds[size_class], bounds[size_class + 1])
	ctx.definition["size"] = {"class": SIZE_IDS[size_class], "diameter": diameter}
	ctx.definition["biome"] = BIOME_IDS[biome]
	ctx.note("size %s %.1f m · %s" % [SIZE_IDS[size_class], diameter, BIOME_IDS[biome]])
	return ""


## The player-count band of the size table: 2, 3–4, 5–6, 7–8 players.
static func size_band(players: int) -> int:
	return BANDS[clampi(players, 2, 8)]


static func size_weights(values: Dictionary, players: int) -> PackedFloat64Array:
	var tables: Array = values.get("size_weights", [])
	if tables.size() != 4:
		return PackedFloat64Array()
	return tables[size_band(players)]


## The index of the largest weight (the first on a tie).
static func most_likely(weights: PackedFloat64Array) -> int:
	var best := 0
	for i in weights.size():
		if weights[i] > weights[best]:
			best = i
	return best
