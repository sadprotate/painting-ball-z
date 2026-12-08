class_name GenWalkGrid
extends RefCounted
## PBZ-085 (PROCEDURAL_GENERATION.md §8 and §10 "Build a graph or equivalent validation model
## representing usable surfaces and movement transitions", GEN-05; generation.md "Spawn slots and
## refill stations"): the arena's walking surfaces sampled on a square grid, and their basic-
## movement connectivity, headless from the terrain's exact triangles (GenGeometry), for spawn
## placement and later validation and placement stages.
## Each grid column holds its surface layers from the top down: the topmost surface, then any
## surface under it, such as a floor under a roof or a street under a bridge, each with its ceiling
## (the underside of what lies above; INF = open sky). The column is followed face by face: every
## piece kind is solid along a vertical line from its top surface down to its flat bottom, so a top
## face met inside (or touching) a solid only extends that solid, and a surface counts only where
## the column is outside every piece (no floor inside a wall or pillar under a roof). A layer is
## usable when it is walkable (outward normal within 45° of vertical), has HEADROOM to stand and
## lies outside every lethal volume (HazardKit). Usable layers of neighbouring columns
## (4-neighbourhood) are joined when their heights differ by at most RISE (one or two stair
## risers or a hop, which base movement manages both ways at every arena gravity: a jump at the
## strongest, 2.5×, still rises about 0.7 m) under a shared clearance of HEADROOM. Components are
## numbered in layer order (columns in row order, layers top down): deterministic, no
## dictionary iteration.
## PBZ-104: with portal records, the floor under each portal's lintel (its pocket and the lip in
## front of the opening) is not usable: walking into the opening leads through the portal, never
## onto that floor (GenReach adds the portal transitions).

## Cell size (m) and largest height difference between joined layers (m).
const CELL := 0.5
const RISE := 0.6
## Walkable: outward normal y at least this (45°).
const WALK_NORMAL_Y := 0.707
## Free height a layer needs to stand on (the player is 1.8 m tall).
const HEADROOM := 1.9
## Largest grid side in cells and surfaces taken per column.
const MAX_SIDE := 512
const MAX_HITS := 16
## Faces closer to vertical than this are edge grazes, not surfaces or undersides.
const FACE_Y := 0.05
const STEP_BELOW := 0.002
## Faces within this distance of a solid's bottom touch it (contact counts as inside).
const TOUCH := 0.001
## layer_edge bits.
const EDGE := 1
const VOID := 2

var origin := Vector2.ZERO  ## world x/z of cell (0, 0)'s centre
var nx := 0
var nz := 0
## Layers of cell i: cell_start[i] … cell_start[i + 1] − 1 (top down).
var cell_start := PackedInt32Array()
var layer_cell := PackedInt32Array()
var layer_height := PackedFloat32Array()
var layer_normal := PackedFloat32Array()
var layer_ceiling := PackedFloat32Array()
var usable := PackedByteArray()
var component := PackedInt32Array()
var component_sizes := PackedInt32Array()
## PBZ-086: per layer EDGE when a 4-neighbour column holds no layer joined to it (the layer borders
## a drop, a wall, a gap or the void) | VOID when a 4-neighbour column is empty or off the grid;
## per component the mean x/z of its layers.
var layer_edge := PackedByteArray()
var component_center := PackedVector2Array()
var geometry: GenGeometry


## Samples `terrain` (with its `hazards`) over its bounds; spends work through `ctx` (when
## given): one unit per column and per labelled layer. Null if the work budget runs out.
static func build(terrain: Array, hazards: Array, ctx: GenContext = null, portals: Array = []) -> GenWalkGrid:
	var grid := GenWalkGrid.new()
	var box := GenGeometry.terrain_aabb(terrain)
	var geo := GenGeometry.of(terrain)
	grid.geometry = geo
	grid.nx = mini(ceili(box.size.x / CELL), MAX_SIDE)
	grid.nz = mini(ceili(box.size.z / CELL), MAX_SIDE)
	grid.origin = Vector2(box.position.x + CELL * 0.5, box.position.z + CELL * 0.5)
	# Per face: its outward normal's y and the bottom of its piece (lookups in the hot loop).
	var face_up := PackedFloat32Array()
	var face_bottom := PackedFloat32Array()
	face_up.resize(geo.triangle_total)
	face_bottom.resize(geo.triangle_total)
	var faces := geo.faces
	for piece_index in terrain.size():
		var piece_bottom := TerrainKit.aabb(terrain[piece_index]).position.y
		var first := geo.face_starts[piece_index]
		var last := geo.face_starts[piece_index + 1] if piece_index + 1 < terrain.size() else geo.triangle_total
		for f in range(first, last):
			var a := faces[f * 3]
			face_up[f] = (faces[f * 3 + 2] - a).cross(faces[f * 3 + 1] - a).normalized().y
			face_bottom[f] = piece_bottom
	var lowest := geo.lowest_walkable_y()
	var top := box.end.y + 1.0
	var bottom := box.position.y - 1.0
	var mesh := geo.mesh
	# Lethal volumes, prepared once: centre, reach, level, depth and footprint per hazard.
	var lethal: Array = []
	for hazard: Dictionary in hazards:
		var c: Vector3 = hazard["center"]
		lethal.append([Vector2(c.x, c.z), HazardKit.radius(hazard) + 0.001, c.y, float(hazard["depth"]), HazardKit.footprint(hazard)])
	var starts := PackedInt32Array()
	var cells := PackedInt32Array()
	var heights := PackedFloat32Array()
	var normals := PackedFloat32Array()
	var ceilings := PackedFloat32Array()
	var usable_flags := PackedByteArray()
	for iz in grid.nz:
		if ctx != null and not ctx.work(grid.nx):
			return null
		for ix in grid.nx:
			starts.append(cells.size())
			if geo.triangle_total == 0:
				continue
			var px := grid.origin.x + ix * CELL
			var pz := grid.origin.y + iz * CELL
			var from := top
			var ceiling := INF
			var solid_bottom := INF  # lowest bottom of the pieces this column is inside (INF: outside)
			for k in MAX_HITS:
				var hit: Dictionary = mesh.intersect_segment(Vector3(px, from, pz), Vector3(px, bottom, pz))
				if hit.is_empty():
					break
				var face: int = hit["face_index"]
				var y: float = (hit["position"] as Vector3).y
				var outward_y := face_up[face]
				from = y - STEP_BELOW
				if outward_y > FACE_Y:
					var piece_bottom := face_bottom[face]
					if solid_bottom < INF and y >= solid_bottom - TOUCH:
						solid_bottom = minf(solid_bottom, piece_bottom)  # a top inside (or on) a solid
						continue
					cells.append(iz * grid.nx + ix)
					heights.append(y)
					normals.append(outward_y)
					ceilings.append(ceiling)
					var ok := outward_y >= WALK_NORMAL_Y and ceiling - y >= HEADROOM
					if ok:
						for volume: Array in lethal:
							if y <= float(volume[2]) + HazardKit.LETHAL_HEIGHT and y >= float(volume[2]) - float(volume[3]) 									and (volume[0] as Vector2).distance_to(Vector2(px, pz)) <= float(volume[1]) 									and Geometry2D.is_point_in_polygon(Vector2(px, pz), volume[4]):
								ok = false
								break
					usable_flags.append(1 if ok else 0)
					solid_bottom = piece_bottom
					if piece_bottom < lowest - 0.01:
						break  # nothing walkable lies below this solid
				elif outward_y < -FACE_Y:
					if solid_bottom == INF or y <= solid_bottom + TOUCH:
						solid_bottom = INF
						ceiling = y
				if from < lowest - 0.01:
					break
	starts.append(cells.size())
	grid.cell_start = starts
	grid.layer_cell = cells
	grid.layer_height = heights
	grid.layer_normal = normals
	grid.layer_ceiling = ceilings
	grid.usable = usable_flags
	grid._close_pockets(portals)
	grid.component.resize(cells.size())
	grid.component.fill(-1)
	if not grid._label_components(ctx):
		return null
	return grid


## PBZ-104: marks the floor layers under every portal's lintel unusable: cell centres within the
## opening's width from the back of the pocket to the frame's front (PortalKit.LIP), below the
## lintel.
func _close_pockets(portals: Array) -> void:
	for record: Dictionary in portals:
		var frame := PortalKit.frame(record)
		var inverse := frame.affine_inverse()
		var size: Vector3 = record["size"]
		var sill := (record["center"] as Vector3).y
		var middle := frame * Vector3(0.0, 0.0, -size.z * 0.5)
		for i in cells_within(Vector2(middle.x, middle.z), Vector2(size.x, size.z).length() * 0.5 + CELL):
			var c := center(i)
			var local := inverse * Vector3(c.x, sill, c.y)
			if absf(local.x) > size.x * 0.5 or local.z > PortalKit.LIP or local.z < -size.z:
				continue
			for layer in range(cell_start[i], cell_start[i + 1]):
				if layer_height[layer] < sill + size.y:
					usable[layer] = 0


## Row (z index) of cell `i`.
func row_of(i: int) -> int:
	return int(float(i) / nx)


## World x/z of cell `i`'s centre.
func center(i: int) -> Vector2:
	return origin + Vector2(i % nx, row_of(i)) * CELL


## World point of layer `layer`.
func point(layer: int) -> Vector3:
	var c := center(layer_cell[layer])
	return Vector3(c.x, layer_height[layer], c.y)


## The topmost layer of cell `i`, or -1 (void).
func top_layer(i: int) -> int:
	return cell_start[i] if cell_start[i + 1] > cell_start[i] else -1


## True when nothing lies above layer `layer` (open sky).
func open_sky(layer: int) -> bool:
	return is_inf(layer_ceiling[layer])


## Cell containing world x/z `p`, or -1 outside the grid.
func cell_at(p: Vector2) -> int:
	var ix := roundi((p.x - origin.x) / CELL)
	var iz := roundi((p.y - origin.y) / CELL)
	if ix < 0 or iz < 0 or ix >= nx or iz >= nz:
		return -1
	return iz * nx + ix


## Cells whose centres lie within `radius` of world x/z `p`, in row order.
func cells_within(p: Vector2, radius: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var reach := ceili(radius / CELL)
	var cx := roundi((p.x - origin.x) / CELL)
	var cz := roundi((p.y - origin.y) / CELL)
	for iz in range(maxi(cz - reach, 0), mini(cz + reach, nz - 1) + 1):
		for ix in range(maxi(cx - reach, 0), mini(cx + reach, nx - 1) + 1):
			var i := iz * nx + ix
			if center(i).distance_to(p) <= radius:
				out.append(i)
	return out


## Whether layers `a` and `b` (of neighbouring cells) are joined.
func joined(a: int, b: int) -> bool:
	if usable[a] == 0 or usable[b] == 0:
		return false
	var ha := layer_height[a]
	var hb := layer_height[b]
	return absf(ha - hb) <= RISE and minf(layer_ceiling[a], layer_ceiling[b]) - maxf(ha, hb) >= HEADROOM


## The component holding the most usable layers within the main area (points and radius); ties
## go to the lower component number. -1 when no usable layer lies in it.
func main_component(main_area: Dictionary) -> int:
	var counts := PackedInt32Array()
	counts.resize(component_sizes.size())
	var radius := float(main_area.get("radius", 0.0))
	for p: Vector3 in main_area.get("points", []):
		for i in cells_within(Vector2(p.x, p.z), maxf(radius, CELL)):
			for layer in range(cell_start[i], cell_start[i + 1]):
				if component[layer] >= 0:
					counts[component[layer]] += 1
	var best := -1
	var best_count := 0
	for c in counts.size():
		if counts[c] > best_count:
			best = c
			best_count = counts[c]
	return best


## Breadth-first labelling of usable layers joined through their columns' 4-neighbourhood, with
## each usable layer's edge bits and each component's mean x/z (joined() inlined: this is the
## grid's hot loop).
func _label_components(ctx: GenContext) -> bool:
	var queue := PackedInt32Array()
	var labels := component
	var starts := cell_start
	var cells := layer_cell
	var heights := layer_height
	var ceilings := layer_ceiling
	var flags := usable
	var edges := PackedByteArray()
	edges.resize(flags.size())
	edges.fill(0)
	var sizes := PackedInt32Array()
	var centers := PackedVector2Array()
	var total := nx * nz
	for start in flags.size():
		if flags[start] == 0 or labels[start] >= 0:
			continue
		var label := sizes.size()
		queue.clear()
		queue.append(start)
		labels[start] = label
		var head := 0
		var sum_x := 0
		var sum_z := 0
		while head < queue.size():
			var a := queue[head]
			head += 1
			if ctx != null and head % 256 == 0 and not ctx.work(256):
				return false
			var cell := cells[a]
			var iz := int(float(cell) / nx)
			var ix := cell - iz * nx
			sum_x += ix
			sum_z += iz
			var ha := heights[a]
			var ca := ceilings[a]
			var bits := 0
			for n in 4:
				var j := cell + 1 if n == 0 else (cell - 1 if n == 1 else (cell + nx if n == 2 else cell - nx))
				if (n == 0 and ix == nx - 1) or (n == 1 and ix == 0) or j < 0 or j >= total or starts[j + 1] == starts[j]:
					bits |= EDGE | VOID
					continue
				var linked := false
				for b in range(starts[j], starts[j + 1]):
					if flags[b] == 0:
						continue
					var hb := heights[b]
					if absf(ha - hb) <= RISE and minf(ca, ceilings[b]) - maxf(ha, hb) >= HEADROOM:
						linked = true
						if labels[b] < 0:
							labels[b] = label
							queue.append(b)
				if not linked:
					bits |= EDGE
			edges[a] = bits
		sizes.append(queue.size())
		centers.append(origin + Vector2(float(sum_x), float(sum_z)) * CELL / float(queue.size()))
	component = labels
	component_sizes = sizes
	component_center = centers
	layer_edge = edges
	return true
