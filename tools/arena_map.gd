extends SceneTree
## PBZ-079 development tool (generation.md "Topologies"): renders top-down height maps of generated
## arenas into one PNG contact sheet, headless (no window, no GPU): each tile shows the terrain
## height (dark low, bright high), voids in dark blue, the main area (red) and ramp feet (yellow).
## Usage:
##   godot --headless --path . -s res://tools/arena_map.gd -- --provider=none --profile=dev9
##       --out=<png path> [--families=open,irregular,donut] [--seeds=3] [--first-seed=1] [--players=4] [--px=160]
## Families listed are forced one at a time (topology weights); seeds are first-seed, first-seed+1, ….
## PBZ-083: `--look=auto` (the arena's biome) or `--look=<biome>` colours the tiles with the biome's
## toon materials instead: top and side colours, the three light bands with sun shadows, the ambient
## tint and outlines at height steps, over the biome's abyss colour. A palette and contrast preview
## from above, not the in-game render (the shaders run only on the GPU).
## PBZ-084: lava pools (HazardKit lethal surfaces) are drawn in orange in both modes, where the top
## surface lies in their lethal volume; `--lava-chance=<0..1>` overrides the profile's lava chance
## for the preview (the arenas then differ from the standard profile's).
## PBZ-085: spawn slots are drawn as cyan squares with a dark centre, in both modes.
## PBZ-086: `--reach=1` colours each top surface by its route tag instead (GenReach at the arena's
## gravity, `--gravity=<multiplier>` to override): main region grey, baseline green, skilled yellow,
## upgrade orange, unreached red; unusable surfaces (steep, no headroom, lethal) dark, regions under
## GenReach.MIN_CELLS dim.
## PBZ-104: with portals, the tags of the route stage's model (pockets closed, walking through
## portals).
## PBZ-105: objective zones are drawn as gold rings (their radius) in every mode; a sequential
## hill's later locations in a paler gold.

const BACKGROUND := Color(0.08, 0.1, 0.22)
const LAVA := Color(1.0, 0.42, 0.05)
const LAVA_CORE := Color(1.0, 0.82, 0.2)
const SPAWN := Color(0.15, 0.95, 1.0)
const SPAWN_CORE := Color(0.05, 0.1, 0.2)
const ZONE := Color(1.0, 0.8, 0.1)
const ZONE_LATER := Color(1.0, 0.92, 0.6)
const TAG_COLOURS: Array[Color] = [Color(0.6, 0.64, 0.7), Color(0.3, 0.85, 0.35), Color(0.97, 0.85, 0.2), Color(1.0, 0.5, 0.15), Color(0.92, 0.18, 0.3)]
const UNUSABLE := Color(0.22, 0.22, 0.28)
const SMALL_REGION := Color(0.4, 0.4, 0.46)


func _init() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			args[arg.get_slice("=", 0).trim_prefix("--")] = arg.get_slice("=", 1)
	var out := str(args.get("out", "user://arena_map.png"))
	var families := str(args.get("families", "open,irregular,donut")).split(",")
	var seeds := int(args.get("seeds", "3"))
	var first := int(args.get("first-seed", "1"))
	var players := int(args.get("players", "4"))
	var px := int(args.get("px", "160"))
	var look := str(args.get("look", ""))
	var cfg := Balance.active()
	var saved := cfg.topology_weights
	var saved_lava := cfg.lava_chance
	if args.has("lava-chance"):
		cfg.lava_chance = clampf(float(args["lava-chance"]), 0.0, 1.0)
	var sheet := Image.create(px * seeds, px * families.size(), false, Image.FORMAT_RGB8)
	sheet.fill(BACKGROUND)
	for row in families.size():
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		var index := GenTopologyStage.FAMILY_IDS.find(families[row])
		if index < 0:
			push_error("unknown family %s" % families[row])
			continue
		weights[index] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		for column in seeds:
			var result := gen.generate(GenDescriptor.create(first + column, players))
			if not result.ok():
				print("%s seed %d: %s" % [families[row], first + column, result.error])
				continue
			if args.has("reach"):
				var gravity := float(args["gravity"]) if args.has("gravity") else float(result.definition.get("gravity", 1.0))
				_draw_reach(sheet, result.definition, Vector2i(column * px, row * px), px, gravity)
			elif look == "":
				_draw(sheet, result.definition, Vector2i(column * px, row * px), px)
			else:
				_draw_look(sheet, result.definition, Vector2i(column * px, row * px), px, str(result.definition["biome"]) if look == "auto" else look)
			print("%s seed %d: %s" % [families[row], first + column, result.descriptor.describe()])
	cfg.topology_weights = saved
	cfg.lava_chance = saved_lava
	var error := sheet.save_png(out)
	print("arena map %s (%s)" % [out, error_string(error)])
	quit()


func _draw(sheet: Image, def: Dictionary, origin: Vector2i, px: int) -> void:
	var terrain: Array = def["terrain"]
	var geo := GenGeometry.of(terrain)
	var box := GenGeometry.terrain_aabb(terrain)
	var span := maxf(box.size.x, box.size.z) * 1.05
	var centre := box.get_center()
	var to_world := func(x: int, y: int) -> Vector2: return Vector2(centre.x + (x + 0.5 - px * 0.5) / px * span, centre.z + (y + 0.5 - px * 0.5) / px * span)
	# Colours span the heights of the visible top surfaces (not the undersides below them).
	var heights := {}
	var low := INF
	var high := -INF
	for y in px:
		for x in px:
			var w: Vector2 = to_world.call(x, y)
			var hit: Variant = geo.ground_at(w.x, w.y, box.end.y + 1.0, box.position.y - 1.0)
			if hit != null:
				heights[Vector2i(x, y)] = (hit as Vector3).y
				low = minf(low, (hit as Vector3).y)
				high = maxf(high, (hit as Vector3).y)
	high = maxf(high, low + 0.1)
	for cell: Vector2i in heights:
		var t := clampf((float(heights[cell]) - low) / (high - low), 0.0, 1.0)
		sheet.set_pixel(origin.x + cell.x, origin.y + cell.y, Color(0.2 + 0.75 * t, 0.3 + 0.65 * t, 0.2 + 0.55 * t))
	_draw_lava(sheet, def, origin, heights, to_world)
	var mark := func(p: Vector3, colour: Color, r: int) -> void:
		var cx := int((p.x - centre.x) / span * px + px * 0.5)
		var cy := int((p.z - centre.z) / span * px + px * 0.5)
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if cx + dx >= 0 and cx + dx < px and cy + dy >= 0 and cy + dy < px:
					sheet.set_pixel(origin.x + cx + dx, origin.y + cy + dy, colour)
	for p: Vector3 in def["main_area"]["points"]:
		mark.call(p, Color(0.9, 0.15, 0.15), 1)
	for p: Vector3 in def["topology"].get("ramp_feet", []):
		mark.call(p, Color(1.0, 0.85, 0.1), 1)
	_draw_spawns(sheet, def, origin, px, centre, span)


## The toon palette preview of one arena (see the header).
func _draw_look(sheet: Image, def: Dictionary, origin: Vector2i, px: int, biome: String) -> void:
	var terrain: Array = def["terrain"]
	var profile := BiomeLooks.profile(biome)
	var all := GenGeometry.of(terrain)
	var groups := {}
	for piece: Dictionary in terrain:
		if not groups.has(piece["material"]):
			groups[piece["material"]] = []
		(groups[piece["material"]] as Array).append(piece)
	var keys := groups.keys()
	keys.sort()
	var geos := {}
	for key: String in keys:
		geos[key] = GenGeometry.of(groups[key])
	var box := GenGeometry.terrain_aabb(terrain)
	var span := maxf(box.size.x, box.size.z) * 1.05
	var centre := box.get_center()
	var sun: Dictionary = profile["sun"]
	var to_sun := Basis.from_euler(Vector3(deg_to_rad(-float(sun["elevation"])), deg_to_rad(float(sun["azimuth"])), 0.0)).z
	var sun_light := (sun["color"] as Color).srgb_to_linear() * float(sun["energy"])
	var ambient := (profile["ambient"]["color"] as Color).srgb_to_linear() * float(profile["ambient"]["energy"])
	var abyss: Color = profile["sky"]["abyss"]
	var heights := {}
	for y in px:
		for x in px:
			var w := Vector2(centre.x + (x + 0.5 - px * 0.5) / px * span, centre.z + (y + 0.5 - px * 0.5) / px * span)
			var best := {}
			var best_key := ""
			for key: String in keys:
				var hit := (geos[key] as GenGeometry).segment_hit(Vector3(w.x, box.end.y + 1.0, w.y), Vector3(w.x, box.position.y - 1.0, w.y))
				if not hit.is_empty() and (best.is_empty() or (hit["position"] as Vector3).y > (best["position"] as Vector3).y):
					best = hit
					best_key = key
			var colour := abyss
			if not best.is_empty():
				var p: Vector3 = best["position"]
				var n: Vector3 = (best["normal"] as Vector3).normalized()
				if n.y < 0.0:
					n = -n
				heights[Vector2i(x, y)] = p.y
				var values := BiomeLooks.material_parameters(biome, best_key)
				var threshold := float(values.get("top_threshold", 0.6))
				var top := smoothstep(threshold - 0.06, threshold + 0.06, n.y)
				var base := (values["side_color"] as Color).lerp(values["top_color"], top).srgb_to_linear()
				var shadowed := not all.segment_hit(p + n * 0.05, p + to_sun * 300.0).is_empty()
				var lit := 0.0 if shadowed else clampf(n.dot(to_sun), 0.0, 1.0)
				var level := 0.6 * smoothstep(0.035, 0.085, lit) + 0.4 * smoothstep(0.425, 0.475, lit)
				colour = Color(base.r * (ambient.r + sun_light.r * level), base.g * (ambient.g + sun_light.g * level), base.b * (ambient.b + sun_light.b * level)).linear_to_srgb()
			sheet.set_pixel(origin.x + x, origin.y + y, colour)
	_draw_lava(sheet, def, origin, heights, func(x: int, y: int) -> Vector2:
		return Vector2(centre.x + (x + 0.5 - px * 0.5) / px * span, centre.z + (y + 0.5 - px * 0.5) / px * span))
	var outline: Color = profile["outline"]
	for cell: Vector2i in heights:
		for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			var other := cell + step
			if other.x < 0 or other.y < 0 or other.x >= px or other.y >= px:
				continue
			if not heights.has(other) or float(heights[other]) < float(heights[cell]) - 0.45:
				sheet.set_pixel(origin.x + cell.x, origin.y + cell.y, outline)
				break
	_draw_spawns(sheet, def, origin, px, centre, span)


## Orange where a tile's top surface lies in a lava pool's lethal volume (a brighter core inside).
func _draw_lava(sheet: Image, def: Dictionary, origin: Vector2i, heights: Dictionary, to_world: Callable) -> void:
	var hazards: Array = def.get("hazards", [])
	if hazards.is_empty():
		return
	for cell: Vector2i in heights:
		var w: Vector2 = to_world.call(cell.x, cell.y)
		var pool := HazardKit.lethal_at(hazards, Vector3(w.x, float(heights[cell]), w.y))
		if not pool.is_empty():
			var inside := HazardKit.horizontal_distance(pool, w) < 0.001 and HazardKit.footprint(pool).size() > 0
			var c: Vector3 = pool["center"]
			var core := Vector2(c.x, c.z).distance_to(w) < HazardKit.radius(pool) * 0.45
			sheet.set_pixel(origin.x + cell.x, origin.y + cell.y, LAVA_CORE if core and inside else LAVA)


## Route tags of one arena's top surfaces (see the header).
func _draw_reach(sheet: Image, def: Dictionary, origin: Vector2i, px: int, gravity: float) -> void:
	var terrain: Array = def["terrain"]
	var portals := FeatureKit.of_kind(def.get("features", []), "portal")
	var grid := GenWalkGrid.build(terrain, def.get("hazards", []), null, portals)
	var reach := GenReach.analyze(grid, grid.main_component(def["main_area"]), Balance.active().reach_movement(), gravity, null, portals)
	var box := GenGeometry.terrain_aabb(terrain)
	var span := maxf(box.size.x, box.size.z) * 1.05
	var centre := box.get_center()
	var low := box.position.y
	var high := maxf(box.end.y, low + 0.1)
	for y in px:
		for x in px:
			var w := Vector2(centre.x + (x + 0.5 - px * 0.5) / px * span, centre.z + (y + 0.5 - px * 0.5) / px * span)
			var cell := grid.cell_at(w)
			var layer := grid.top_layer(cell) if cell >= 0 else -1
			if layer < 0:
				continue
			var colour := UNUSABLE
			if grid.usable[layer] == 1:
				var r := reach.region_of_layer(layer)
				colour = TAG_COLOURS[reach.tag(r)] if r >= 0 else SMALL_REGION
			var t := clampf((grid.layer_height[layer] - low) / (high - low), 0.0, 1.0)
			sheet.set_pixel(origin.x + x, origin.y + y, colour * (0.7 + 0.3 * t))
	_draw_spawns(sheet, def, origin, px, centre, span)


## Spawn slots: a cyan square (pad) with a dark centre at each slot's position; first (PBZ-105)
## the objective zones' rings.
func _draw_spawns(sheet: Image, def: Dictionary, origin: Vector2i, px: int, centre: Vector3, span: float) -> void:
	var record: Dictionary = def.get("objectives", ObjectiveKit.none())
	for zone: Dictionary in record.get("zones", []):
		var c: Vector3 = zone["center"]
		var r := float(zone["radius"]) / span * px
		var steps := maxi(24, ceili(TAU * r))
		var colour := ZONE if str(record["mode"]) != "sequential" or int(zone["order"]) == 0 else ZONE_LATER
		for k in steps:
			var angle := TAU * k / steps
			var x := int((c.x - centre.x) / span * px + px * 0.5 + cos(angle) * r)
			var y := int((c.z - centre.z) / span * px + px * 0.5 + sin(angle) * r)
			if x >= 0 and x < px and y >= 0 and y < px:
				sheet.set_pixel(origin.x + x, origin.y + y, colour)
	for spawn: Dictionary in def.get("spawns", []):
		var p: Vector3 = spawn["position"]
		var cx := int((p.x - centre.x) / span * px + px * 0.5)
		var cy := int((p.z - centre.z) / span * px + px * 0.5)
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if cx + dx >= 0 and cx + dx < px and cy + dy >= 0 and cy + dy < px:
					sheet.set_pixel(origin.x + cx + dx, origin.y + cy + dy, SPAWN_CORE if absi(dx) + absi(dy) <= 1 else SPAWN)
