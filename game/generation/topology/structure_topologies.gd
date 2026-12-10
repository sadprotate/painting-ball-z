class_name StructureTopologies
extends RefCounted
## PBZ-082 (PROCEDURAL_GENERATION.md §4.2, GEN-06; generation.md "Topologies"): the temple and city
## families and the perforated open floor, built from StructureKit pieces on flat masked floors
## (top at y = 0, floating: their edges and holes are falls).
##   - temple: a square compound of modules around a central courtyard: open modules with cover,
##     pillared halls and walled chambers under a walkable roof (doorways on every inner wall, some
##     on outer ones), stairs of real steps up to the roof, and pits in the floor.
##   - city: a grid of blocks and streets around a central plaza: buildings of one to four floors
##     (some with a ground-floor passage through them, low ones with stairs to their roof), rooftop
##     bridges between equally high buildings across streets, parks, void blocks, sinkholes in the
##     streets, and cover (cars, crates, barriers) along the streets.
##   - perforated (a shape of the open family): a flat floor with distributed holes, the main area
##     kept whole; the open family also scatters optional cover.
## Floors stay one connected walkable region: every hole is cut only if it keeps it so.

const CELLS_PER_MODULE := 4
const TEMPLE_MODULE := Vector2(8.0, 11.0)
const TEMPLE_FILL := 0.85
const TEMPLE_MODULES := Vector2i(3, 13)
const TEMPLE_ROOF := Vector2(4.5, 5.5)
const ROOF_THICKNESS := 0.5
## Module kinds (not the courtyard or stairs): open floor, pillared hall, walled chamber, pit.
const TEMPLE_KINDS: Array[String] = ["open", "hall", "chamber", "pit"]
const TEMPLE_WEIGHTS: Array[float] = [3.0, 3.0, 2.5, 1.0]
## Layout letters per module, row by row: courtyard, open, hall, room (chamber), pit, stairs.
const TEMPLE_LETTERS := {"court": "c", "open": "o", "hall": "h", "chamber": "r", "pit": "p", "stairs": "s"}
const TEMPLE_STAIRS := Vector2i(1, 4)
const STAIR_WIDTH := Vector2(2.4, 3.2)
const OUTER_DOOR_CHANCE := 0.5
## Width of the walkway around the module grid, in cells.
const TERRACE_CELLS := 2
## How far walls reach into the pillars at their ends, and pillars and walls into the roof slab.
const WALL_INTO_PILLAR := 0.1
const MODULE_COVER := Vector2i(0, 2)

const CELLS_PER_STREET := 4
const CITY_STREET := Vector2(5.0, 8.0)
const CITY_BLOCK := Vector2(12.0, 20.0)
const CITY_FILL := 0.9
const CITY_BLOCKS := Vector2i(3, 9)
const CITY_MIN_STREET := 4.0
const CITY_MIN_BLOCK := 6.0
## Blocks smaller than this narrow the streets (down to CITY_MIN_STREET) before shrinking further.
const CITY_COMFORT_BLOCK := 10.0
const BLOCK_KINDS: Array[String] = ["buildings", "park", "void"]
const BLOCK_WEIGHTS: Array[float] = [6.0, 1.5, 0.6]
## Layout letters per block: buildings, park, void, central plaza.
const BLOCK_LETTERS := {"buildings": "b", "park": "k", "void": "v", "plaza": "c"}
const LOT_SPLITS: Array[int] = [1, 2, 4]
const LOT_WEIGHTS: Array[float] = [1.0, 2.0, 2.0]
## Blocks narrower than two lots of this size hold one building.
const LOT_MIN := 7.0
const SETBACK := Vector2(0.4, 1.0)
const FLOOR_HEIGHT := 3.5
const FLOORS := Vector2i(1, 4)
const PASSAGE_CHANCE := 0.3
const PASSAGE_WIDTH := 3.2
const PASSAGE_HEIGHT := 3.2
## Roof access: stairs or (one floor) a ramp along a street facade.
const ROOF_ACCESS_CHANCE := 0.5
const RAMP_CHANCE := 0.5
const ROOF_STAIR_WIDTH := 2.0
const ROOF_RAMP_WIDTH := 2.5
const FACADE_OVERLAP := 0.05
## Smallest building part beside a passage.
const PASSAGE_SIDE := 1.5
const BRIDGE_CHANCE := 0.4
const BRIDGE_WIDTH := Vector2(2.0, 3.0)
const SINKHOLES := Vector2i(0, 3)
const SINKHOLE_LENGTH := Vector2i(2, 4)
const STREET_COVER_CHANCE := 0.45
const CAR_SIZE := Vector3(1.9, 1.6, 4.2)
const CAR_CHANCE := 0.6
const AREA_COVER := Vector2i(1, 4)

const PERFORATED_CELL := Vector2(1.0, 2.5)
const PERFORATED_CELLS_PER_DIAMETER := 48.0
const HOLES_PER_15M := Vector2(1.0, 2.0)
const HOLES := Vector2i(2, 14)
const HOLE_RADIUS := Vector2(1.5, 4.5)
## Floor kept between a hole and the outline.
const HOLE_EDGE := 2.0
const MAIN_OFFSET := Vector2(0.37, 0.21)


static func temple(ctx: GenContext, diameter: float, surface: String) -> String:
	var choice := ctx.rng("topology")
	var detail := ctx.rng("terrain")
	var structure := GenTopologyStage.STRUCTURE_SURFACE
	# An odd number of modules plus the surrounding terrace about TEMPLE_FILL × diameter across, the
	# module size adapted to it.
	var across := diameter * TEMPLE_FILL
	var terrace_modules := 2.0 * TERRACE_CELLS / CELLS_PER_MODULE
	var counts: Array[int] = []
	for k in range(TEMPLE_MODULES.x, TEMPLE_MODULES.y + 1, 2):
		if across / (k + terrace_modules) >= TEMPLE_MODULE.x and across / (k + terrace_modules) <= TEMPLE_MODULE.y:
			counts.append(k)
	var count := counts[choice.range_int(0, counts.size() - 1)] if not counts.is_empty() 		else clampi(_nearest_odd(across / (TEMPLE_MODULE.x + TEMPLE_MODULE.y) * 2.0 - terrace_modules), TEMPLE_MODULES.x, TEMPLE_MODULES.y)
	var cell := TerrainKit.q(clampf(across / (count + terrace_modules), TEMPLE_MODULE.x, TEMPLE_MODULE.y) / CELLS_PER_MODULE)
	var module := cell * CELLS_PER_MODULE
	var roof := TerrainKit.q(choice.range_float(TEMPLE_ROOF.x, TEMPLE_ROOF.y))
	var roof_top := roof + ROOF_THICKNESS
	var half := count >> 1
	var court_reach := 0 if count < 9 else 1
	var x0 := -count * module * 0.5
	var kinds: Array[String] = []
	for mj in count:
		for mi in count:
			if maxi(absi(mi - half), absi(mj - half)) <= court_reach:
				kinds.append("court")
			else:
				kinds.append(TEMPLE_KINDS[detail.fork("module %d %d" % [mi, mj]).weighted_index(Array(TEMPLE_WEIGHTS))])
	var roofed := func(mi: int, mj: int) -> bool:
		return mi >= 0 and mj >= 0 and mi < count and mj < count and kinds[mj * count + mi] in ["hall", "chamber"]
	# Stairs: open modules next to a roofed one, climbing towards it.
	var options: Array = []
	for mj in count:
		for mi in count:
			if kinds[mj * count + mi] != "open":
				continue
			for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if roofed.call(mi + step.x, mj + step.y):
					options.append([mi, mj, step])
					break
	choice.shuffle(options)
	var stair_plans: Array = []
	var stair_target := clampi(count >> 1, TEMPLE_STAIRS.x, TEMPLE_STAIRS.y)
	for option: Array in options:
		if stair_plans.size() >= stair_target:
			break
		var index: int = option[1] * count + option[0]
		if kinds[index] != "open":
			continue
		kinds[index] = "stairs"
		stair_plans.append(option)
	# Floor (the module grid and the terrace around it) with pits (the middle cells of pit modules).
	var n := count * CELLS_PER_MODULE + 2 * TERRACE_CELLS
	var mask := PackedByteArray()
	mask.resize(n * n)
	mask.fill(1)
	var pits := 0
	for mj in count:
		for mi in count:
			if kinds[mj * count + mi] != "pit":
				continue
			var hole: Array[int] = []
			for cj in range(1, CELLS_PER_MODULE - 1):
				for ci in range(1, CELLS_PER_MODULE - 1):
					hole.append((TERRACE_CELLS + mj * CELLS_PER_MODULE + cj) * n + TERRACE_CELLS + mi * CELLS_PER_MODULE + ci)
			if StructureKit.try_remove(mask, n, hole):
				pits += 1
			else:
				kinds[mj * count + mi] = "open"
	var terrain: Array = ctx.definition["terrain"]
	terrain.append(StructureKit.flat_floor(n, cell, mask, 0.0, surface, "ground"))
	var corner := func(ci: int, cj: int) -> Vector2: return Vector2(x0 + ci * module, x0 + cj * module)
	# Pillars at every grid corner of a roofed module, up into the roof slab.
	var pillar := TerrainKit.q(choice.range_float(StructureKit.PILLAR_SIZE.x, StructureKit.PILLAR_SIZE.y))
	var inner_top := roof + ROOF_THICKNESS * 0.5
	var occupied: Array = []
	for cj in count + 1:
		for ci in count + 1:
			if roofed.call(ci - 1, cj - 1) or roofed.call(ci, cj - 1) or roofed.call(ci - 1, cj) or roofed.call(ci, cj):
				StructureKit.pillar(terrain, corner.call(ci, cj), pillar, -FlatTopologies.EMBED, inner_top, structure, "structure")
				occupied.append([corner.call(ci, cj), pillar])
	# Walls on every edge of a chamber, between the corner pillars: doorways on inner edges, on half
	# of the outer ones (onto the terrace), none where stairs climb against it.
	var stair_edges := {}
	for plan: Array in stair_plans:
		var step: Vector2i = plan[2]
		stair_edges[_edge_key(plan[0], plan[1], step)] = true
	var edges: Array = []  # [axis, a, b, solid]
	for axis in 2:
		for a in count + (1 if axis == 1 else 0):
			for b in count + (1 if axis == 0 else 0):
				# axis 0: edge along x at row line b between modules (a, b - 1) and (a, b);
				# axis 1: edge along z at column line a between modules (a - 1, b) and (a, b).
				var chamber := false
				var outer := false
				for m in _edge_modules(axis, a, b):
					if m.x < 0 or m.y < 0 or m.x >= count or m.y >= count:
						outer = true
					elif kinds[m.y * count + m.x] == "chamber":
						chamber = true
				if not chamber:
					continue
				var solid := stair_edges.has(_edge_key2(axis, a, b)) or (outer and not detail.fork("door %d %d %d" % [axis, a, b]).chance(OUTER_DOOR_CHANCE))
				edges.append([axis, a, b, solid])
	# Every module must be reachable from the courtyard through open edges (the terrace counts as
	# reachable from every outer doorway): open solid non-stair edges next to the reached region
	# until it covers everything.
	for attempt in count * count:
		var reached := _temple_reach(count, edges)
		if not reached.has(false):
			break
		var opened := false
		for edge: Array in edges:
			if opened or not edge[3] or stair_edges.has(_edge_key2(edge[0], edge[1], edge[2])):
				continue
			var states: Array[int] = []
			for m in _edge_modules(edge[0], edge[1], edge[2]):
				states.append(-1 if m.x < 0 or m.y < 0 or m.x >= count or m.y >= count else (1 if reached[m.y * count + m.x] else 0))
			if states.has(0) and (states.has(1) or states.has(-1)):
				edge[3] = false
				opened = true
		if not opened:
			return "a temple module is sealed off"
	var closed: Array = []
	var doors := 0
	for edge: Array in edges:
		var axis: int = edge[0]
		var a: int = edge[1]
		var b: int = edge[2]
		var start: Vector2 = corner.call(a, b)
		var finish: Vector2 = corner.call(a + 1, b) if axis == 0 else corner.call(a, b + 1)
		var dir := (finish - start).normalized()
		var r := detail.fork("wall %d %d %d" % [axis, a, b])
		var door := r.range_float(StructureKit.DOOR_WIDTH.x, StructureKit.DOOR_WIDTH.y)
		var at := r.range_float(0.35, 0.65)
		var inset := pillar * 0.5 - WALL_INTO_PILLAR
		StructureKit.wall(terrain, start + dir * inset, finish - dir * inset, -FlatTopologies.EMBED, inner_top, 0.0 if edge[3] else door, at, structure, "structure")
		if edge[3]:
			closed.append([axis, a, b])
		else:
			doors += 1
	# Roof slabs: one per run of roofed modules in a row.
	for mj in count:
		var mi := 0
		while mi < count:
			if not roofed.call(mi, mj):
				mi += 1
				continue
			var end := mi
			while roofed.call(end + 1, mj):
				end += 1
			var a: Vector2 = corner.call(mi, mj)
			var b: Vector2 = corner.call(end + 1, mj + 1)
			terrain.append(TerrainKit.box(Vector3((a.x + b.x) * 0.5, roof + ROOF_THICKNESS * 0.5, (a.y + b.y) * 0.5), Vector3(b.x - a.x, ROOF_THICKNESS, b.y - a.y), 0.0,
				structure, "structure"))
			mi = end + 1
	# Stairs, each ending at the edge of the roofed module it climbs to.
	var stair_records: Array = []
	var steps := StructureKit.step_count(roof_top)
	var run := StructureKit.tread(clampf((module - 1.5) / steps, StructureKit.STEP_RUN.x, StructureKit.STEP_RUN.y))
	for plan: Array in stair_plans:
		var step: Vector2i = plan[2]
		var dir := Vector2(step)
		var centre := Vector2(x0 + (int(plan[0]) + 0.5) * module, x0 + (int(plan[1]) + 0.5) * module)
		var edge := centre + dir * module * 0.5
		var width := detail.fork("stairs %d %d" % [plan[0], plan[1]]).range_float(STAIR_WIDTH.x, minf(STAIR_WIDTH.y, module - pillar - 1.0))
		var foot := edge - dir * run * steps
		StructureKit.stairs(terrain, foot, dir, width, 0.0, roof_top, run, structure, "structure")
		occupied.append([(foot + edge) * 0.5, run * steps * 0.5 + 0.5])
		stair_records.append({"foot": TerrainKit.qv(Vector3(foot.x, 0.0, foot.y)), "top": TerrainKit.qv(Vector3(edge.x - dir.x * run * 0.5, roof_top, edge.y - dir.y * run * 0.5)),
			"roof": TerrainKit.qv(Vector3(edge.x + dir.x * 0.8, roof_top, edge.y + dir.y * 0.8))})
	# Cover in the courtyard and open modules (clear of the main-area point).
	var main := Vector2(MAIN_OFFSET.x, MAIN_OFFSET.y) * cell
	occupied.append([main, 2.5])
	var covers := 0
	for mj in count:
		for mi in count:
			var kind := kinds[mj * count + mi]
			if kind != "open" and kind != "court":
				continue
			var r := detail.fork("cover %d %d" % [mi, mj])
			var low: Vector2 = corner.call(mi, mj)
			for k in r.range_int(MODULE_COVER.x, MODULE_COVER.y + (1 if kind == "court" else 0)):
				if not ctx.work(4):
					return "work budget exhausted"
				var pos := low + Vector2(r.range_float(1.5, module - 1.5), r.range_float(1.5, module - 1.5))
				if FlatTopologies.free_spot(occupied, pos, 1.6, StructureKit.COVER_CLEARANCE):
					occupied.append([pos, StructureKit.cover(terrain, r.fork("piece %d" % k), pos, 0.0, structure)])
					covers += 1
	var layout := ""
	for kind in kinds:
		layout += str(TEMPLE_LETTERS[kind])
	(ctx.definition["topology"] as Dictionary).merge({"modules": count, "module": TerrainKit.q(module), "roof": TerrainKit.q(roof_top), "layout": layout,
		"closed": closed, "doors": doors, "pits": pits, "stairs": stair_records, "cover": covers, "ramp_feet": []})
	ctx.definition["main_area"] = {"points": [TerrainKit.qv(Vector3(main.x, 0.0, main.y))], "radius": TerrainKit.q((court_reach + 0.5) * module)}
	return ""


static func city(ctx: GenContext, diameter: float, surface: String) -> String:
	var choice := ctx.rng("topology")
	var detail := ctx.rng("terrain")
	var structure := GenTopologyStage.STRUCTURE_SURFACE
	# An odd number of blocks about CITY_FILL × diameter across (streets included); the block size
	# adapts to it, and small cities narrow their streets and shrink blocks to single buildings; the
	# count drops while the floor grid would exceed TerrainKit.MAX_GRID cells.
	var across_city := diameter * CITY_FILL
	var street_size := choice.range_float(CITY_STREET.x, CITY_STREET.y)
	var preferred := choice.range_float(CITY_BLOCK.x, CITY_BLOCK.y)
	var count := clampi(_nearest_odd((across_city - street_size) / (preferred + street_size)), CITY_BLOCKS.x, CITY_BLOCKS.y)
	var cell := 0.0
	var block_cells := 0
	var n := TerrainKit.MAX_GRID + 1
	while n > TerrainKit.MAX_GRID:
		var block_size := (across_city - (count + 1) * street_size) / count
		if block_size < CITY_COMFORT_BLOCK:
			street_size = maxf(CITY_MIN_STREET, (across_city - count * CITY_COMFORT_BLOCK) / (count + 1))
			block_size = maxf(CITY_MIN_BLOCK, (across_city - (count + 1) * street_size) / count)
		cell = TerrainKit.q(street_size / CELLS_PER_STREET)
		block_cells = maxi(roundi(CITY_MIN_BLOCK / cell), roundi(block_size / cell))
		n = count * (block_cells + CELLS_PER_STREET) + CELLS_PER_STREET
		if n > TerrainKit.MAX_GRID:
			if count <= CITY_BLOCKS.x:
				return "city grid too large"
			count -= 2
	var street := cell * CELLS_PER_STREET
	var block := block_cells * cell
	var pitch := block_cells + CELLS_PER_STREET
	var x0 := -n * cell * 0.5
	var half := count >> 1
	var kinds: Array[String] = []
	for bj in count:
		for bi in count:
			kinds.append("plaza" if bi == half and bj == half else BLOCK_KINDS[detail.fork("block %d %d" % [bi, bj]).weighted_index(Array(BLOCK_WEIGHTS))])
	var block_low := func(bi: int, bj: int) -> Vector2: return Vector2(x0 + (CELLS_PER_STREET + bi * pitch) * cell, x0 + (CELLS_PER_STREET + bj * pitch) * cell)
	var mask := PackedByteArray()
	mask.resize(n * n)
	mask.fill(1)
	# Void blocks, then sinkholes in the streets: each only if the floor stays connected.
	for bj in count:
		for bi in count:
			if kinds[bj * count + bi] != "void":
				continue
			var hole: Array[int] = []
			for cj in block_cells:
				for ci in block_cells:
					hole.append((CELLS_PER_STREET + bj * pitch + cj) * n + CELLS_PER_STREET + bi * pitch + ci)
			if not StructureKit.try_remove(mask, n, hole):
				kinds[bj * count + bi] = "park"
	# Sinkholes on one side of a street segment: a lane always stays whole, so streets never break.
	var sinkholes: Array = []
	var holed := {}
	for s in choice.range_int(SINKHOLES.x, SINKHOLES.y):
		var r := detail.fork("sinkhole %d" % s)
		var along_x := r.chance(0.5)
		var line := r.range_int(0, count)
		var span := r.range_int(0, count - 1)
		if block_cells - 2 < SINKHOLE_LENGTH.x:
			break
		var length := r.range_int(SINKHOLE_LENGTH.x, mini(SINKHOLE_LENGTH.y, block_cells - 2))
		var offset := r.range_int(1, block_cells - length - 1)
		var across := r.range_int(2, CELLS_PER_STREET - 1)
		var shift := 0 if r.chance(0.5) else CELLS_PER_STREET - across
		var hole: Array[int] = []
		for u in length:
			for v in across:
				var along := CELLS_PER_STREET + span * pitch + offset + u
				var side := line * pitch + shift + v
				hole.append(side * n + along if along_x else along * n + side)
		if StructureKit.try_remove(mask, n, hole):
			holed["%d %d %s" % [line, span, along_x]] = true
			var c := Vector2(x0 + (CELLS_PER_STREET + span * pitch + offset + length * 0.5) * cell, x0 + (line * pitch + shift + across * 0.5) * cell)
			sinkholes.append(TerrainKit.qv(Vector3(c.x, 0.0, c.y) if along_x else Vector3(c.y, 0.0, c.x)))
	var terrain: Array = ctx.definition["terrain"]
	terrain.append(StructureKit.flat_floor(n, cell, mask, 0.0, surface, "ground"))
	var present := func(p: Vector2) -> bool:
		var ci := floori((p.x - x0) / cell)
		var cj := floori((p.y - x0) / cell)
		return ci >= 0 and cj >= 0 and ci < n and cj < n and mask[cj * n + ci] == 1
	# Buildings on their lots (one, two or four per block, set back from the lot edges).
	var buildings: Array = []  # {rect, lot, floors, top, block, passage, r}
	var by_block := {}
	for bj in count:
		for bi in count:
			if kinds[bj * count + bi] != "buildings":
				continue
			var r := detail.fork("lots %d %d" % [bi, bj])
			var split := LOT_SPLITS[r.weighted_index(Array(LOT_WEIGHTS))] if block >= 2.0 * LOT_MIN else 1
			var low: Vector2 = block_low.call(bi, bj)
			var lots: Array[Rect2] = []
			match split:
				1:
					lots.append(Rect2(low, Vector2(block, block)))
				2:
					if r.chance(0.5):
						lots.append_array([Rect2(low, Vector2(block * 0.5, block)), Rect2(low + Vector2(block * 0.5, 0.0), Vector2(block * 0.5, block))])
					else:
						lots.append_array([Rect2(low, Vector2(block, block * 0.5)), Rect2(low + Vector2(0.0, block * 0.5), Vector2(block, block * 0.5))])
				_:
					for k in 4:
						lots.append(Rect2(low + Vector2((k & 1) * block * 0.5, (k >> 1) * block * 0.5), Vector2(block * 0.5, block * 0.5)))
			by_block[Vector2i(bi, bj)] = []
			for k in lots.size():
				var lot_r := r.fork("lot %d" % k)
				var rect := lots[k].grow(-lot_r.range_float(SETBACK.x, SETBACK.y))
				var floors := lot_r.range_int(FLOORS.x, FLOORS.y)
				var top := floors * FLOOR_HEIGHT
				var passage := -1
				if floors >= 2 and minf(rect.size.x, rect.size.y) >= PASSAGE_WIDTH + 2.0 * PASSAGE_SIDE and lot_r.chance(PASSAGE_CHANCE):
					passage = lot_r.range_int(0, 1)
				_building(terrain, rect, top, passage, structure)
				(by_block[Vector2i(bi, bj)] as Array).append(buildings.size())
				buildings.append({"rect": rect, "lot": lots[k], "floors": floors, "top": top, "block": Vector2i(bi, bj), "passage": passage, "r": lot_r, "bridged": []})
	# Rooftop bridges between equally high buildings facing each other across a street.
	var bridge_records: Array = []
	for bj in count:
		for bi in count:
			for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				var here := Vector2i(bi, bj)
				if not by_block.has(here) or not by_block.has(here + step):
					continue
				var east := step.x == 1
				var low_a: Vector2 = block_low.call(bi, bj)
				var low_c: Vector2 = block_low.call(bi + step.x, bj + step.y)
				for ia: int in by_block[here]:
					for ic: int in by_block[here + step]:
						var b: Dictionary = buildings[ia]
						var c: Dictionary = buildings[ic]
						var la: Rect2 = b["lot"]
						var lc: Rect2 = c["lot"]
						var facing := (is_equal_approx(la.end.x, low_a.x + block) and is_equal_approx(lc.position.x, low_c.x)) if east \
							else (is_equal_approx(la.end.y, low_a.y + block) and is_equal_approx(lc.position.y, low_c.y))
						if b["floors"] != c["floors"] or not facing:
							continue
						var ra: Rect2 = b["rect"]
						var rc: Rect2 = c["rect"]
						var lo := maxf(ra.position.y, rc.position.y) if east else maxf(ra.position.x, rc.position.x)
						var hi := minf(ra.end.y, rc.end.y) if east else minf(ra.end.x, rc.end.x)
						var r := detail.fork("bridge %d %d" % [ia, ic])
						var width := r.range_float(BRIDGE_WIDTH.x, BRIDGE_WIDTH.y)
						if hi - lo < width + 1.0 or not r.chance(BRIDGE_CHANCE):
							continue
						var mid := r.range_float(lo + width * 0.5 + 0.5, hi - width * 0.5 - 0.5)
						var top: float = b["top"]
						var from := Vector2(ra.end.x, mid) if east else Vector2(mid, ra.end.y)
						var to := Vector2(rc.position.x, mid) if east else Vector2(mid, rc.position.y)
						var dir := (to - from).normalized()
						var s0 := from - dir * FlatTopologies.BRIDGE_OVERLAP
						var s1 := to + dir * FlatTopologies.BRIDGE_OVERLAP
						var deck := top - FlatTopologies.AUX_DROP
						terrain.append(TerrainKit.box(Vector3((s0.x + s1.x) * 0.5, deck - FlatTopologies.BRIDGE_THICKNESS * 0.5, (s0.y + s1.y) * 0.5),
							Vector3(width, FlatTopologies.BRIDGE_THICKNESS, s0.distance_to(s1)), atan2(dir.x, dir.y), structure, "structure"))
						(b["bridged"] as Array).append(Vector2.RIGHT if east else Vector2.DOWN)
						(c["bridged"] as Array).append(Vector2.LEFT if east else Vector2.UP)
						bridge_records.append({"from": TerrainKit.qv(Vector3(from.x, top, from.y)), "to": TerrainKit.qv(Vector3(to.x, top, to.y)), "deck": TerrainKit.q(deck),
							"width": TerrainKit.q(width)})
	# Roof access for some buildings: a ramp (one floor) or stairs along a facade on the block edge,
	# their inner side against the facade, over whole street floor.
	var occupied: Array = []
	var access_records: Array = []
	var run := StructureKit.tread(StructureKit.STEP_RUN.x)
	for b: Dictionary in buildings:
		var r: GenRandom = (b["r"] as GenRandom).fork("access")
		if not r.chance(ROOF_ACCESS_CHANCE):
			continue
		var rect: Rect2 = b["rect"]
		var lot: Rect2 = b["lot"]
		var bb: Vector2i = b["block"]
		var block_rect := Rect2(block_low.call(bb.x, bb.y), Vector2(block, block))
		var top: float = b["top"]
		var ramp := int(b["floors"]) == 1 and r.chance(RAMP_CHANCE)
		var length := FlatTopologies.ramp_run(top) if ramp else StructureKit.step_count(top) * run
		var width := ROOF_RAMP_WIDTH if ramp else ROOF_STAIR_WIDTH
		# Facades on the block's edge: [corner, along, outward, length].
		var facades: Array = []
		if is_equal_approx(lot.position.y, block_rect.position.y):
			facades.append([rect.position, Vector2.RIGHT, Vector2.UP, rect.size.x])
		if is_equal_approx(lot.end.y, block_rect.end.y):
			facades.append([Vector2(rect.position.x, rect.end.y), Vector2.RIGHT, Vector2.DOWN, rect.size.x])
		if is_equal_approx(lot.position.x, block_rect.position.x):
			facades.append([rect.position, Vector2.DOWN, Vector2.LEFT, rect.size.y])
		if is_equal_approx(lot.end.x, block_rect.end.x):
			facades.append([Vector2(rect.end.x, rect.position.y), Vector2.DOWN, Vector2.RIGHT, rect.size.y])
		# Not across a passage exit (a passage along x leaves through the facades along z), nor under a
		# bridge.
		var blocked := Vector2.ZERO if int(b["passage"]) < 0 else (Vector2.DOWN if int(b["passage"]) == 0 else Vector2.RIGHT)
		var bridged: Array = b["bridged"]
		var usable := facades.filter(func(f: Array) -> bool: return float(f[3]) >= length + 1.0 and f[1] != blocked and not bridged.has(f[2]))
		if usable.is_empty():
			continue
		var facade: Array = usable[r.range_int(0, usable.size() - 1)]
		var along: Vector2 = facade[1]
		var outward: Vector2 = facade[2]
		var start: Vector2 = (facade[0] as Vector2) + along * 0.5
		if r.chance(0.5):
			start = (facade[0] as Vector2) + along * (float(facade[3]) - 0.5)
			along = -along
		# The inner side reaches FACADE_OVERLAP into the building (no coplanar faces).
		var foot := start + outward * (width * 0.5 - FACADE_OVERLAP)
		foot = Vector2(TerrainKit.q(foot.x), TerrainKit.q(foot.y))
		var ground_ok := true
		for k in 9:
			for side: float in [0.1, width - 0.1]:
				ground_ok = ground_ok and bool(present.call(start + along * length * k / 8.0 + outward * side))
		if not ground_ok:
			continue
		var last := foot + along * length
		if ramp:
			FlatTopologies.ramp(terrain, foot + along * length, -along, top, 0.0, width, structure)
		else:
			StructureKit.stairs(terrain, foot, along, width, 0.0, top, run, structure, "structure")
			last = foot + along * run * (StructureKit.step_count(top) - 0.5)
		occupied.append([foot + along * length * 0.5, length * 0.5 + width])
		access_records.append({"kind": "ramp" if ramp else "stairs", "foot": TerrainKit.qv(Vector3(foot.x, 0.0, foot.y)),
			"top": TerrainKit.qv(Vector3(last.x, top, last.y)), "roof": TerrainKit.qv(Vector3(last.x - outward.x * (width * 0.5 + 0.8), top, last.y - outward.y * (width * 0.5 + 0.8)))})
	# Cover: cars, crates and barriers in one lane of some street segments (none beside a sinkhole),
	# pieces in the plaza and parks.
	var main: Vector2 = block_low.call(half, half) + Vector2(block, block) * 0.5 + Vector2(MAIN_OFFSET.x, MAIN_OFFSET.y) * cell
	occupied.append([main, 2.5])
	var covers := 0
	for line in count + 1:
		for span in count:
			for along_x: bool in [true, false]:
				var r := detail.fork("street %d %d %s" % [line, span, along_x])
				if holed.has("%d %d %s" % [line, span, along_x]) or not r.chance(STREET_COVER_CHANCE):
					continue
				var u := (CELLS_PER_STREET + span * pitch + r.range_float(1.5, block_cells - 1.5)) * cell + x0
				var v := (line * pitch + (1.0 if r.chance(0.5) else CELLS_PER_STREET - 1.0)) * cell + x0
				var pos := Vector2(u, v) if along_x else Vector2(v, u)
				var dir := Vector2.RIGHT if along_x else Vector2.DOWN
				if not FlatTopologies.free_spot(occupied, pos, CAR_SIZE.z * 0.5, 0.8):
					continue
				if r.chance(CAR_CHANCE):
					terrain.append(TerrainKit.box(Vector3(pos.x, (CAR_SIZE.y - FlatTopologies.EMBED) * 0.5, pos.y), CAR_SIZE + Vector3(0.0, FlatTopologies.EMBED, 0.0),
						atan2(dir.x, dir.y), structure, "accent"))
					occupied.append([pos, CAR_SIZE.z * 0.5])
				else:
					occupied.append([pos, StructureKit.cover(terrain, r, pos, 0.0, structure)])
				covers += 1
	for bj in count:
		for bi in count:
			var kind := kinds[bj * count + bi]
			if kind != "plaza" and kind != "park":
				continue
			var r := detail.fork("area cover %d %d" % [bi, bj])
			var low: Vector2 = block_low.call(bi, bj)
			for k in r.range_int(AREA_COVER.x, AREA_COVER.y):
				if not ctx.work(4):
					return "work budget exhausted"
				var pos := low + Vector2(r.range_float(2.0, block - 2.0), r.range_float(2.0, block - 2.0))
				if block > 4.0 and FlatTopologies.free_spot(occupied, pos, 1.6, StructureKit.COVER_CLEARANCE):
					occupied.append([pos, StructureKit.cover(terrain, r.fork("piece %d" % k), pos, 0.0, structure)])
					covers += 1
	var layout := ""
	for kind in kinds:
		layout += str(BLOCK_LETTERS[kind])
	var building_records: Array = []
	var passages: Array = []
	for b: Dictionary in buildings:
		var rect: Rect2 = b["rect"]
		var c := rect.get_center()
		building_records.append({"center": TerrainKit.qv(Vector3(c.x, float(b["top"]), c.y)), "size": TerrainKit.qv(Vector3(rect.size.x, float(b["top"]), rect.size.y))})
		if int(b["passage"]) >= 0:
			passages.append({"center": TerrainKit.qv(Vector3(c.x, 0.0, c.y)), "axis": int(b["passage"]), "length": TerrainKit.q(rect.size.x if int(b["passage"]) == 0 else rect.size.y)})
	(ctx.definition["topology"] as Dictionary).merge({"blocks": count, "block": TerrainKit.q(block), "street": TerrainKit.q(street), "layout": layout,
		"buildings": building_records, "passages": passages, "access": access_records, "bridges": bridge_records, "sinkholes": sinkholes, "cover": covers,
		"ramp_feet": []})
	ctx.definition["main_area"] = {"points": [TerrainKit.qv(Vector3(main.x, 0.0, main.y))], "radius": TerrainKit.q(block * 0.4)}
	return ""


## The perforated open floor: a flat masked floor (top at y = 0) over the cells whose centre lies
## inside `outline` (plane points around the origin), with distributed round holes, none within
## `keep` of the centre (the main area); a hole is cut only if the floor stays one region. Appends
## the floor; returns the holes [{center (on the floor plane, at a removed cell), radius}].
static func perforated(ctx: GenContext, r: GenRandom, outline: Array, diameter: float, keep: float, surface: String) -> Array:
	var reach := 0.0
	for p: Vector2 in outline:
		reach = maxf(reach, p.length())
	var cell := TerrainKit.q(maxf(clampf(diameter / PERFORATED_CELLS_PER_DIAMETER, PERFORATED_CELL.x, PERFORATED_CELL.y), 2.0 * reach / (TerrainKit.MAX_GRID - 2)) + 0.0005)
	var n := ceili(2.0 * reach / cell) + 2
	n += n % 2
	var x0 := -n * cell * 0.5
	var centre_of := func(index: int) -> Vector2: return Vector2(x0 + (index % n + 0.5) * cell, x0 + (int(index / float(n)) + 0.5) * cell)
	var ring := PackedVector2Array(outline)
	var mask := PackedByteArray()
	mask.resize(n * n)
	for index in n * n:
		mask[index] = 1 if Geometry2D.is_point_in_polygon(centre_of.call(index), ring) else 0
	# Fill corner-only contacts along the outline (each fill adds floor, so this ends).
	while StructureKit.corner_contact(mask, n):
		if not ctx.work(n):
			return []
		for j in n - 1:
			for i in n - 1:
				var a := mask[j * n + i]
				var b := mask[j * n + i + 1]
				if a != b and mask[(j + 1) * n + i] == b and mask[(j + 1) * n + i + 1] == a:
					mask[j * n + i] = 1
					mask[j * n + i + 1] = 1
	var holes: Array = []
	var target := clampi(roundi(diameter / 15.0 * r.range_float(HOLES_PER_15M.x, HOLES_PER_15M.y)), HOLES.x, HOLES.y)
	var safe := FlatTopologies.inner_radius(outline)
	for k in target:
		var hr := r.fork("hole %d" % k)
		var radius := maxf(hr.range_float(HOLE_RADIUS.x, HOLE_RADIUS.y), cell * 1.2)
		for attempt in FlatTopologies.MAX_TRIES:
			if not ctx.work(16):
				return holes
			var centre := FlatTopologies.disc_point(hr, safe - radius - HOLE_EDGE)
			if centre.length() < keep + radius or safe - radius - HOLE_EDGE <= 0.0:
				continue
			var hole: Array[int] = []
			var nearest := -1
			for j in range(maxi(0, floori((centre.y - radius - x0) / cell)), mini(n, ceili((centre.y + radius - x0) / cell))):
				for i in range(maxi(0, floori((centre.x - radius - x0) / cell)), mini(n, ceili((centre.x + radius - x0) / cell))):
					var c: Vector2 = centre_of.call(j * n + i)
					if c.distance_to(centre) <= radius:
						hole.append(j * n + i)
						if nearest < 0 or c.distance_to(centre) < (centre_of.call(nearest) as Vector2).distance_to(centre):
							nearest = j * n + i
			if hole.size() >= 2 and StructureKit.try_remove(mask, n, hole):
				var at: Vector2 = centre_of.call(nearest)
				holes.append({"center": TerrainKit.qv(Vector3(at.x, 0.0, at.y)), "radius": TerrainKit.q(radius)})
				break
	(ctx.definition["terrain"] as Array).append(StructureKit.flat_floor(n, cell, mask, 0.0, surface, "ground"))
	return holes


## Cover pieces scattered over a floor at y = 0 within `limit` of the centre, clear of the
## `occupied` circles (holes and other pieces among them). Returns how many were placed.
static func scatter_cover(ctx: GenContext, r: GenRandom, count: int, limit: float, occupied: Array) -> int:
	var placed := 0
	for k in count:
		var pr := r.fork("cover %d" % k)
		for attempt in FlatTopologies.MAX_TRIES:
			if not ctx.work(4):
				return placed
			var pos := FlatTopologies.disc_point(pr, limit)
			if limit > 0.0 and FlatTopologies.free_spot(occupied, pos, 1.6, StructureKit.COVER_CLEARANCE):
				occupied.append([pos, StructureKit.cover(ctx.definition["terrain"], pr.fork("piece"), pos, 0.0, GenTopologyStage.STRUCTURE_SURFACE)])
				placed += 1
				break
	return placed


## A building box on `rect` up to `top`, or, with a passage (0: along x, 1: along z), two side
## blocks and the block above a PASSAGE_WIDTH × PASSAGE_HEIGHT tunnel through its middle.
static func _building(terrain: Array, rect: Rect2, top: float, passage: int, surface: String) -> void:
	var bottom := -FlatTopologies.EMBED
	if passage < 0:
		terrain.append(TerrainKit.box(Vector3(rect.get_center().x, (top + bottom) * 0.5, rect.get_center().y), Vector3(rect.size.x, top - bottom, rect.size.y), 0.0,
			surface, "structure"))
		return
	var c := rect.get_center()
	var w := PASSAGE_WIDTH * 0.5
	var parts: Array[Rect2] = []
	if passage == 0:
		parts = [Rect2(rect.position, Vector2(rect.size.x, c.y - w - rect.position.y)), Rect2(Vector2(rect.position.x, c.y + w), Vector2(rect.size.x, rect.end.y - c.y - w))]
	else:
		parts = [Rect2(rect.position, Vector2(c.x - w - rect.position.x, rect.size.y)), Rect2(Vector2(c.x + w, rect.position.y), Vector2(rect.end.x - c.x - w, rect.size.y))]
	for part in parts:
		terrain.append(TerrainKit.box(Vector3(part.get_center().x, (top + bottom) * 0.5, part.get_center().y), Vector3(part.size.x, top - bottom, part.size.y), 0.0,
			surface, "structure"))
	var lid := Rect2(Vector2(rect.position.x, c.y - w), Vector2(rect.size.x, PASSAGE_WIDTH)) if passage == 0 else Rect2(Vector2(c.x - w, rect.position.y), Vector2(PASSAGE_WIDTH, rect.size.y))
	terrain.append(TerrainKit.box(Vector3(lid.get_center().x, (top + PASSAGE_HEIGHT) * 0.5, lid.get_center().y), Vector3(lid.size.x, top - PASSAGE_HEIGHT, lid.size.y), 0.0,
		surface, "structure"))


## Which temple modules are reachable from the courtyard (the centre module) through edges that
## are not solid walls; the terrace outside joins every outer edge without a solid wall.
static func _temple_reach(count: int, edges: Array) -> Array[bool]:
	var solid := {}
	for edge: Array in edges:
		if edge[3]:
			solid[_edge_key2(edge[0], edge[1], edge[2])] = true
	var reached: Array[bool] = []
	reached.resize(count * count)
	reached.fill(false)
	var start := (count >> 1) * count + (count >> 1)
	reached[start] = true
	var frontier: Array[int] = [start]
	var terrace := false
	while not frontier.is_empty():
		var at: int = frontier.pop_back()
		var mi := at % count
		var mj := int(at / float(count))
		# Edges of module (mi, mj): [axis, a, b, neighbour].
		for side: Array in [[0, mi, mj, Vector2i(mi, mj - 1)], [0, mi, mj + 1, Vector2i(mi, mj + 1)], [1, mi, mj, Vector2i(mi - 1, mj)],
				[1, mi + 1, mj, Vector2i(mi + 1, mj)]]:
			if solid.has(_edge_key2(side[0], side[1], side[2])):
				continue
			var m: Vector2i = side[3]
			if m.x < 0 or m.y < 0 or m.x >= count or m.y >= count:
				if not terrace:
					# Reaching the terrace reaches every outer edge without a solid wall.
					terrace = true
					for k in count:
						for outer: Array in [[0, k, 0, Vector2i(k, 0)], [0, k, count, Vector2i(k, count - 1)], [1, 0, k, Vector2i(0, k)], [1, count, k, Vector2i(count - 1, k)]]:
							var inside: Vector2i = outer[3]
							var index := inside.y * count + inside.x
							if not solid.has(_edge_key2(outer[0], outer[1], outer[2])) and not reached[index]:
								reached[index] = true
								frontier.append(index)
				continue
			var index := m.y * count + m.x
			if not reached[index]:
				reached[index] = true
				frontier.append(index)
	return reached


## The two modules on either side of an edge (axis 0: along x on row line b; axis 1: along z on
## column line a); either may lie outside the grid.
static func _edge_modules(axis: int, a: int, b: int) -> Array[Vector2i]:
	return [Vector2i(a, b - 1) if axis == 0 else Vector2i(a - 1, b), Vector2i(a, b)]


## The odd integer nearest to `x` (at least 1).
static func _nearest_odd(x: float) -> int:
	return maxi(1, 2 * roundi((x - 1.0) * 0.5) + 1)


## Key of the module edge a stair module (mi, mj) climbs across towards `step`.
static func _edge_key(mi: int, mj: int, step: Vector2i) -> String:
	if step.x != 0:
		return _edge_key2(1, mi + maxi(step.x, 0), mj)
	return _edge_key2(0, mi, mj + maxi(step.y, 0))


static func _edge_key2(axis: int, a: int, b: int) -> String:
	return "%d %d %d" % [axis, a, b]
