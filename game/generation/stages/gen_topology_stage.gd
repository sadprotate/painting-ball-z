class_name GenTopologyStage
extends GenStage
## PBZ-079 (PROCEDURAL_GENERATION.md §3 steps 1–3 and §4.2, GEN-06; generation.md "Topologies"):
## chooses the arena's topology family by its configured weight among the implemented families
## (stream "topology") and builds its terrain from TerrainKit pieces, sized by the selection
## stage's diameter, with ground surfaces of the selected biome. Writes `topology` ({family, …
## family details}), `terrain` (pieces), `main_area` ({points, radius}: where the main fight is,
## for spawn routes and objectives) and `bounds` ({center, size}: playable space). The terrain is
## validated (TerrainKit.terrain_error) and the candidate rejected if a builder fails.
## The fallback builds the plain open family (a round flat floor).

const FAMILY_IDS: Array[String] = ["open", "irregular", "donut", "islands", "soft_mountains", "rough_mountains", "temple", "city"]
## Ground surface per biome (SurfaceLibrary ids; PBZ-164: each has its own footsteps and landing,
## game/surfaces/, test_surface_sounds).
const GROUND_SURFACE := {"grassland": "grass", "snow": "snow", "rocky": "rock", "alien": "alien", "cloud": "cloud"}
const STRUCTURE_SURFACE := "stone"
const FALLBACK_FAMILY := "open"
## PBZ-084: the built terrain's horizontal extent must lie within this range × the selected
## diameter (the size class contract); otherwise the candidate is rejected and the next attempt
## tried (an island cluster that lost its unbridgeable satellites can end up too small).
const EXTENT_RANGE := Vector2(0.75, 1.3)


func _init() -> void:
	stage_name = "topology"


## Families with a builder: id -> Callable(ctx: GenContext, diameter: float, surface: String) -> String.
static func builders() -> Dictionary:
	return {
		"open": FlatTopologies.open,
		"irregular": FlatTopologies.irregular,
		"donut": FlatTopologies.donut,
		"islands": IslandTopologies.islands,
		"soft_mountains": MountainTopologies.soft_mountains,
		"rough_mountains": MountainTopologies.rough_mountains,
		"temple": StructureTopologies.temple,
		"city": StructureTopologies.city,
	}


func run(ctx: GenContext) -> String:
	var size: Dictionary = ctx.definition.get("size", {})
	var biome := str(ctx.definition.get("biome", ""))
	if not size.has("diameter") or not GROUND_SURFACE.has(biome):
		return "selection missing"
	var available := builders()
	var family := FALLBACK_FAMILY
	if not ctx.fallback:
		var configured: PackedFloat64Array = ctx.values.get("topology_weights", PackedFloat64Array())
		if configured.size() != FAMILY_IDS.size():
			return "topology configuration incomplete"
		var weights: Array = []
		for i in FAMILY_IDS.size():
			weights.append(configured[i] if available.has(FAMILY_IDS[i]) else 0.0)
		var index := ctx.rng("topology").weighted_index(weights)
		if index < 0:
			return "no implemented topology has a positive weight"
		family = FAMILY_IDS[index]
	ctx.definition["topology"] = {"family": family}
	ctx.definition["terrain"] = []
	var problem := str((available[family] as Callable).call(ctx, float(size["diameter"]), str(GROUND_SURFACE[biome])))
	if problem != "":
		return "%s: %s" % [family, problem]
	var terrain: Array = ctx.definition["terrain"]
	if terrain.is_empty():
		return "%s built no terrain" % family
	var terrain_problem := TerrainKit.terrain_error(terrain)
	if terrain_problem != "":
		return terrain_problem
	var box := GenGeometry.terrain_aabb(terrain)
	var extent := maxf(box.size.x, box.size.z)
	var diameter := float(size["diameter"])
	if extent < diameter * EXTENT_RANGE.x or extent > diameter * EXTENT_RANGE.y:
		return "%s extent %.1f m for a %.1f m arena" % [family, extent, diameter]
	ctx.definition["bounds"] = GenGeometry.playable_bounds(terrain)
	ctx.note("topology %s · %d pieces" % [family, terrain.size()])
	return ""
