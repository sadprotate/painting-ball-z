class_name TerrainKit
extends RefCounted
## PBZ-078 (PROCEDURAL_GENERATION.md §2.2 and §4.2, GEN-06; generation.md "Modular terrain
## pieces"): the modular terrain vocabulary of arena definitions and its exact geometry. A terrain
## piece is plain data (signable, replicable) of one of four kinds:
##   - box: `size` (x, y, z) centred on `pos`;
##   - wedge: a ramp in a `size` box: bottom face at the bottom, the slope rising along local +Z
##     from the front bottom edge to the back top edge (slope angle atan(size.y / size.z));
##   - prism: a simple polygon `points` (local x, z; either orientation) extruded from `bottom` to
##     `top` (local y): irregular floors, island plates, ring segments, walls;
##   - heightfield: `nx` × `nz` cells of `cell` metres centred on `pos`, `heights` per grid point
##     (row-major, (nx + 1) × (nz + 1), local y) above a flat `base`: hills and mountains. An
##     optional `mask` (PBZ-081; row-major nx × nz bytes, 1 = cell present) cuts the grid to any
##     outline: absent cells have no surface, the present ones are closed by skirts and a base of
##     their own (cells may not touch only at a corner: the surface would not be a manifold).
## Every piece also has `yaw` (radians about +Y), `surface` (SurfaceLibrary id: footsteps, ice),
## `material` (visual key resolved by the biome profile, PBZ-083) and optionally `acoustic`. Constructors quantize every
## number to QUANTUM, so a piece keeps exactly the values its signature encodes.
## local_triangles() is the single geometry source: the render mesh and the collision of a piece
## are built from the same closed, outward-wound triangles (Godot front faces: outward normal =
## (c − a) × (b − a)), or from shapes with exactly the same surface (box, convex wedge and prism).

const KINDS: Array[String] = ["box", "wedge", "prism", "heightfield"]
const MAX_PIECES := 4096
const MAX_TRIANGLES := 400000
## Largest absolute coordinate of a piece position (m).
const MAX_EXTENT := 2000.0
const MIN_SIZE := 0.05
const MAX_SIZE := 1000.0
const MAX_POLYGON_POINTS := 64
const MAX_GRID := 128
const MIN_CELL := 0.25
const MAX_CELL := 64.0
const MAX_ID_LENGTH := 32
## Optional `acoustic` value: "wall" pieces block sound (inherited acoustics), "none" (default) not.
const ACOUSTIC: Array[String] = ["none", "wall"]
## Every number in a piece is a multiple of this (CanonicalWriter.POSITION_SCALE resolution).
const QUANTUM := 0.001


static func q(x: float) -> float:
	return snappedf(x, QUANTUM)


static func qv(v: Vector3) -> Vector3:
	return Vector3(q(v.x), q(v.y), q(v.z))


static func box(pos: Vector3, size: Vector3, yaw := 0.0, surface := "concrete", material := "ground") -> Dictionary:
	return {"kind": "box", "pos": qv(pos), "size": qv(size), "yaw": q(yaw), "surface": surface, "material": material}


static func wedge(pos: Vector3, size: Vector3, yaw := 0.0, surface := "concrete", material := "ground") -> Dictionary:
	return {"kind": "wedge", "pos": qv(pos), "size": qv(size), "yaw": q(yaw), "surface": surface, "material": material}


static func prism(pos: Vector3, points: Array, bottom: float, top: float, yaw := 0.0, surface := "concrete", material := "ground") -> Dictionary:
	var quantized: Array = []
	for p: Vector2 in points:
		quantized.append(Vector2(q(p.x), q(p.y)))
	return {"kind": "prism", "pos": qv(pos), "points": quantized, "bottom": q(bottom), "top": q(top), "yaw": q(yaw),
		"surface": surface, "material": material}


static func heightfield(pos: Vector3, nx: int, nz: int, cell: float, heights: PackedFloat64Array, base: float, yaw := 0.0,
		surface := "concrete", material := "ground", mask := PackedByteArray()) -> Dictionary:
	var quantized := PackedFloat64Array()
	for h in heights:
		quantized.append(q(h))
	var piece := {"kind": "heightfield", "pos": qv(pos), "nx": nx, "nz": nz, "cell": q(cell), "heights": quantized, "base": q(base),
		"yaw": q(yaw), "surface": surface, "material": material}
	if not mask.is_empty():
		piece["mask"] = mask
	return piece


## Why `piece` is not a valid terrain piece ("" when it is).
static func piece_error(piece: Variant) -> String:
	if not (piece is Dictionary):
		return "piece is not a dictionary"
	var p: Dictionary = piece
	var kind := str(p.get("kind", ""))
	if kind not in KINDS:
		return "unknown piece kind '%s'" % kind.left(16)
	var pos: Variant = p.get("pos")
	if not (pos is Vector3) or not (pos as Vector3).is_finite() or absf(pos.x) > MAX_EXTENT or absf(pos.y) > MAX_EXTENT or absf(pos.z) > MAX_EXTENT:
		return "%s position missing or out of range" % kind
	if not _number(p.get("yaw", 0.0), -TAU * 4.0, TAU * 4.0):
		return "%s yaw not finite" % kind
	for key: String in ["surface", "material"]:
		if not _id_ok(p.get(key)):
			return "%s %s id invalid" % [kind, key]
	if p.has("acoustic") and str(p.acoustic) not in ACOUSTIC:
		return "%s acoustic must be none or wall" % kind
	match kind:
		"box", "wedge":
			var size: Variant = p.get("size")
			if not (size is Vector3) or not _size_ok(size):
				return "%s size out of range" % kind
		"prism":
			return _prism_error(p)
		"heightfield":
			return _heightfield_error(p)
	return ""


## Why `pieces` is not a valid terrain ("" when it is): count, every piece, triangle budget.
static func terrain_error(pieces: Array) -> String:
	if pieces.size() > MAX_PIECES:
		return "%d terrain pieces (at most %d)" % [pieces.size(), MAX_PIECES]
	var total := 0
	for i in pieces.size():
		var problem := piece_error(pieces[i])
		if problem != "":
			return "terrain piece %d: %s" % [i, problem]
		total += triangle_count(pieces[i])
	if total > MAX_TRIANGLES:
		return "%d terrain triangles (at most %d)" % [total, MAX_TRIANGLES]
	return ""


static func triangle_count(piece: Dictionary) -> int:
	match str(piece.kind):
		"box":
			return 12
		"wedge":
			return 8
		"prism":
			var n: int = (piece.points as Array).size()
			return 2 * (n - 2) + 2 * n
		"heightfield":
			var nx: int = piece.nx
			var nz: int = piece.nz
			if piece.has("mask"):
				var counts := _mask_counts(piece.mask, nx, nz)
				return 4 * counts.x + 2 * counts.y
			return 2 * nx * nz + 4 * (nx + nz) + 2 * (nx + nz)
	return 0


static func transform_of(piece: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, float(piece.get("yaw", 0.0))), piece.pos)


## The piece's closed surface in its local frame: triangles (3 vertices each), outward-wound.
static func local_triangles(piece: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	match str(piece.kind):
		"box":
			var h: Vector3 = (piece["size"] as Vector3) * 0.5
			var c := _box_corners(-h, h)
			_quad(out, c[0], c[1], c[3], c[2], Vector3.DOWN)
			_quad(out, c[4], c[5], c[7], c[6], Vector3.UP)
			_quad(out, c[0], c[1], c[5], c[4], Vector3.FORWARD)
			_quad(out, c[2], c[3], c[7], c[6], Vector3.BACK)
			_quad(out, c[0], c[2], c[6], c[4], Vector3.LEFT)
			_quad(out, c[1], c[3], c[7], c[5], Vector3.RIGHT)
		"wedge":
			var v := wedge_vertices(piece["size"])
			_quad(out, v[0], v[1], v[2], v[3], Vector3.DOWN)
			_quad(out, v[3], v[2], v[4], v[5], Vector3.BACK)
			var s: Vector3 = piece["size"]
			_quad(out, v[0], v[1], v[4], v[5], Vector3(0.0, s.z, -s.y))
			_tri(out, v[0], v[3], v[5], Vector3.LEFT)
			_tri(out, v[1], v[2], v[4], Vector3.RIGHT)
		"prism":
			var ring := _ccw(piece.points)
			var bottom: float = piece.bottom
			var top: float = piece.top
			var indices := Geometry2D.triangulate_polygon(ring)
			for t in range(0, indices.size(), 3):
				var a := ring[indices[t]]
				var b := ring[indices[t + 1]]
				var c := ring[indices[t + 2]]
				_tri(out, Vector3(a.x, top, a.y), Vector3(b.x, top, b.y), Vector3(c.x, top, c.y), Vector3.UP)
				_tri(out, Vector3(a.x, bottom, a.y), Vector3(b.x, bottom, b.y), Vector3(c.x, bottom, c.y), Vector3.DOWN)
			for i in ring.size():
				var p0 := ring[i]
				var p1 := ring[(i + 1) % ring.size()]
				var d := p1 - p0
				_quad(out, Vector3(p0.x, bottom, p0.y), Vector3(p1.x, bottom, p1.y), Vector3(p1.x, top, p1.y), Vector3(p0.x, top, p0.y),
					Vector3(d.y, 0.0, -d.x))
		"heightfield":
			_heightfield_triangles(out, piece)
	return out


## The piece's triangles in arena space.
static func triangles(piece: Dictionary) -> PackedVector3Array:
	var xf := transform_of(piece)
	var local := local_triangles(piece)
	var out := PackedVector3Array()
	out.resize(local.size())
	for i in local.size():
		out[i] = xf * local[i]
	return out


## The local vertices of a convex piece's hull (wedge, convex prism); empty when the piece is a box
## (exact box shape) or not convex (concave prism, heightfield: triangle collision).
static func convex_points(piece: Dictionary) -> PackedVector3Array:
	match str(piece.kind):
		"wedge":
			return wedge_vertices(piece["size"])
		"prism":
			var ring := _ccw(piece.points)
			if not is_convex(ring):
				return PackedVector3Array()
			var points := PackedVector3Array()
			for p in ring:
				points.append(Vector3(p.x, piece.bottom, p.y))
				points.append(Vector3(p.x, piece.top, p.y))
			return points
	return PackedVector3Array()


## The piece's bounds in arena space.
static func aabb(piece: Dictionary) -> AABB:
	var tris := triangles(piece)
	if tris.is_empty():
		return AABB(piece.pos, Vector3.ZERO)
	var box_bounds := AABB(tris[0], Vector3.ZERO)
	for v in tris:
		box_bounds = box_bounds.expand(v)
	return box_bounds


## Wedge vertices: 0–3 bottom (front left, front right, back right, back left), 4 back top right,
## 5 back top left.
static func wedge_vertices(size: Vector3) -> PackedVector3Array:
	var h := size * 0.5
	return PackedVector3Array([Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
		Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)])


## True when the counter-clockwise ring has no reflex vertex (collinear points allowed).
static func is_convex(ring: PackedVector2Array) -> bool:
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var c := ring[(i + 2) % ring.size()]
		if (b - a).cross(c - b) < -1e-9:
			return false
	return true


static func _prism_error(p: Dictionary) -> String:
	var points: Variant = p.get("points")
	if not (points is Array) or (points as Array).size() < 3 or (points as Array).size() > MAX_POLYGON_POINTS:
		return "prism needs 3–%d points" % MAX_POLYGON_POINTS
	var ring := PackedVector2Array()
	for point: Variant in points:
		if not (point is Vector2) or not (point as Vector2).is_finite() or absf(point.x) > MAX_SIZE or absf(point.y) > MAX_SIZE:
			return "prism point invalid"
		ring.append(point)
	if not _number(p.get("bottom"), -MAX_SIZE, MAX_SIZE) or not _number(p.get("top"), -MAX_SIZE, MAX_SIZE) \
			or float(p.top) - float(p.bottom) < MIN_SIZE:
		return "prism height out of range"
	for i in ring.size():
		if ring[i].distance_to(ring[(i + 1) % ring.size()]) < MIN_SIZE:
			return "prism has a degenerate edge"
	if absf(_area(ring)) < MIN_SIZE * MIN_SIZE:
		return "prism polygon has no area"
	for i in ring.size():
		for j in range(i + 2, ring.size()):
			if i == 0 and j == ring.size() - 1:
				continue
			if Geometry2D.segment_intersects_segment(ring[i], ring[(i + 1) % ring.size()], ring[j], ring[(j + 1) % ring.size()]) != null:
				return "prism polygon intersects itself"
	if Geometry2D.triangulate_polygon(_ccw(ring)).size() != 3 * (ring.size() - 2):
		return "prism polygon cannot be triangulated"
	return ""


static func _heightfield_error(p: Dictionary) -> String:
	var nx: Variant = p.get("nx")
	var nz: Variant = p.get("nz")
	if not (nx is int) or not (nz is int) or nx < 1 or nz < 1 or nx > MAX_GRID or nz > MAX_GRID:
		return "heightfield grid must be 1–%d cells per side" % MAX_GRID
	if not _number(p.get("cell"), MIN_CELL, MAX_CELL) or float(p.cell) * maxi(nx, nz) > MAX_SIZE:
		return "heightfield cell size out of range"
	var heights: Variant = p.get("heights")
	if not (heights is PackedFloat64Array) or (heights as PackedFloat64Array).size() != (nx + 1) * (nz + 1):
		return "heightfield needs (nx + 1) × (nz + 1) heights"
	var lowest := INF
	for h: float in heights:
		if not is_finite(h) or absf(h) > MAX_SIZE:
			return "heightfield height invalid"
		lowest = minf(lowest, h)
	if not _number(p.get("base"), -MAX_SIZE, MAX_SIZE) or float(p.base) > lowest - MIN_SIZE:
		return "heightfield base must lie below every height"
	if p.has("mask"):
		var mask: Variant = p.mask
		if not (mask is PackedByteArray) or (mask as PackedByteArray).size() != nx * nz:
			return "heightfield mask needs nx × nz cells"
		var cells: PackedByteArray = mask
		var present := 0
		for value in cells:
			if value > 1:
				return "heightfield mask values must be 0 or 1"
			present += value
		if present == 0:
			return "heightfield mask has no cell"
		for j in int(nz) - 1:
			for i in int(nx) - 1:
				var a := cells[j * nx + i]
				var b := cells[j * nx + i + 1]
				if a != b and cells[(j + 1) * nx + i] == b and cells[(j + 1) * nx + i + 1] == a:
					return "heightfield mask cells touch only at a corner"
	return ""


## Masked heightfield: Vector2i(present cells, boundary cell edges).
static func _mask_counts(mask: PackedByteArray, nx: int, nz: int) -> Vector2i:
	var present := 0
	var edges := 0
	for j in nz:
		for i in nx:
			if mask[j * nx + i] == 0:
				continue
			present += 1
			edges += int(j == 0 or mask[(j - 1) * nx + i] == 0) + int(j == nz - 1 or mask[(j + 1) * nx + i] == 0) \
				+ int(i == 0 or mask[j * nx + i - 1] == 0) + int(i == nx - 1 or mask[j * nx + i + 1] == 0)
	return Vector2i(present, edges)


static func _heightfield_triangles(out: PackedVector3Array, piece: Dictionary) -> void:
	if piece.has("mask"):
		_masked_heightfield_triangles(out, piece)
		return
	var nx: int = piece.nx
	var nz: int = piece.nz
	var cell: float = piece.cell
	var heights: PackedFloat64Array = piece.heights
	var base: float = piece.base
	var x0 := -nx * cell * 0.5
	var z0 := -nz * cell * 0.5
	var point := func(i: int, j: int) -> Vector3: return Vector3(x0 + i * cell, heights[j * (nx + 1) + i], z0 + j * cell)
	var low := func(i: int, j: int) -> Vector3: return Vector3(x0 + i * cell, base, z0 + j * cell)
	for j in nz:
		for i in nx:
			var v00: Vector3 = point.call(i, j)
			var v10: Vector3 = point.call(i + 1, j)
			var v01: Vector3 = point.call(i, j + 1)
			var v11: Vector3 = point.call(i + 1, j + 1)
			_tri(out, v00, v10, v11, Vector3.UP)
			_tri(out, v00, v11, v01, Vector3.UP)
	# Skirts down to the base along the four borders, then the base as a fan from its centre over
	# the same border points (no T-junctions: the surface stays closed).
	var border: Array[Vector2i] = []
	for i in nx:
		border.append(Vector2i(i, 0))
	for j in nz:
		border.append(Vector2i(nx, j))
	for i in range(nx, 0, -1):
		border.append(Vector2i(i, nz))
	for j in range(nz, 0, -1):
		border.append(Vector2i(0, j))
	var centre := Vector3(0.0, base, 0.0)
	for k in border.size():
		var a := border[k]
		var b := border[(k + 1) % border.size()]
		var top_a: Vector3 = point.call(a.x, a.y)
		var top_b: Vector3 = point.call(b.x, b.y)
		var low_a: Vector3 = low.call(a.x, a.y)
		var low_b: Vector3 = low.call(b.x, b.y)
		var edge := low_b - low_a
		_quad(out, low_a, low_b, top_b, top_a, Vector3(edge.z, 0.0, -edge.x))
		_tri(out, centre, low_a, low_b, Vector3.DOWN)


## A masked heightfield: per present cell its two top triangles (same diagonal as the full grid),
## two base triangles and a skirt on every side whose neighbour is absent: a closed surface.
static func _masked_heightfield_triangles(out: PackedVector3Array, piece: Dictionary) -> void:
	var nx: int = piece.nx
	var nz: int = piece.nz
	var cell: float = piece.cell
	var heights: PackedFloat64Array = piece.heights
	var base: float = piece.base
	var mask: PackedByteArray = piece.mask
	var x0 := -nx * cell * 0.5
	var z0 := -nz * cell * 0.5
	for j in nz:
		for i in nx:
			if mask[j * nx + i] == 0:
				continue
			var xa := x0 + i * cell
			var xb := xa + cell
			var za := z0 + j * cell
			var zb := za + cell
			var row := j * (nx + 1) + i
			var v00 := Vector3(xa, heights[row], za)
			var v10 := Vector3(xb, heights[row + 1], za)
			var v01 := Vector3(xa, heights[row + nx + 1], zb)
			var v11 := Vector3(xb, heights[row + nx + 2], zb)
			var b00 := Vector3(xa, base, za)
			var b10 := Vector3(xb, base, za)
			var b01 := Vector3(xa, base, zb)
			var b11 := Vector3(xb, base, zb)
			_tri(out, v00, v10, v11, Vector3.UP)
			_tri(out, v00, v11, v01, Vector3.UP)
			_tri(out, b00, b11, b10, Vector3.DOWN)
			_tri(out, b00, b01, b11, Vector3.DOWN)
			if j == 0 or mask[(j - 1) * nx + i] == 0:
				_quad(out, b00, b10, v10, v00, Vector3.FORWARD)
			if j == nz - 1 or mask[(j + 1) * nx + i] == 0:
				_quad(out, b01, b11, v11, v01, Vector3.BACK)
			if i == 0 or mask[j * nx + i - 1] == 0:
				_quad(out, b00, b01, v01, v00, Vector3.LEFT)
			if i == nx - 1 or mask[j * nx + i + 1] == 0:
				_quad(out, b10, b11, v11, v10, Vector3.RIGHT)


static func _box_corners(lo: Vector3, hi: Vector3) -> PackedVector3Array:
	# Index bits: x = 1, z = 2, y = 4.
	var c := PackedVector3Array()
	for k in 8:
		c.append(Vector3(hi.x if k & 1 else lo.x, hi.y if k & 4 else lo.y, hi.z if k & 2 else lo.z))
	return c


## Two triangles of the quad a-b-c-d (perimeter order), wound so their normal faces `outward`.
static func _quad(out: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	_tri(out, a, b, c, outward)
	_tri(out, a, c, d, outward)


static func _tri(out: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	out.append(a)
	if (c - a).cross(b - a).dot(outward) < 0.0:
		out.append(c)
		out.append(b)
	else:
		out.append(b)
		out.append(c)


static func _ccw(points: Variant) -> PackedVector2Array:
	var ring := PackedVector2Array(points)
	if _area(ring) < 0.0:
		ring.reverse()
	return ring


## Signed area (positive counter-clockwise in x, z with z drawn upwards).
static func _area(ring: PackedVector2Array) -> float:
	var sum := 0.0
	for i in ring.size():
		sum += ring[i].cross(ring[(i + 1) % ring.size()])
	return sum * 0.5


static func _number(value: Variant, low: float, high: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and float(value) >= low and float(value) <= high


static func _size_ok(size: Vector3) -> bool:
	return size.is_finite() and size.x >= MIN_SIZE and size.y >= MIN_SIZE and size.z >= MIN_SIZE \
		and size.x <= MAX_SIZE and size.y <= MAX_SIZE and size.z <= MAX_SIZE


static func _id_ok(value: Variant) -> bool:
	if not (value is String or value is StringName):
		return false
	var text := str(value)
	if text.is_empty() or text.length() > MAX_ID_LENGTH:
		return false
	for ch in text:
		if not ((ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_"):
			return false
	return true
