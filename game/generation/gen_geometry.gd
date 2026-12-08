class_name GenGeometry
extends RefCounted
## PBZ-079 (PROCEDURAL_GENERATION.md §3: generator logic testable without rendering; generation.md
## "Topologies"): headless geometric queries over an arena definition's terrain pieces, for the
## generator's own placement and validation stages and for tests. Uses the pieces' exact triangles
## (TerrainKit), never a scene or the physics server.
## PBZ-084: the playable bounds are the arena's environmental death boundary (generation.md
## "Hazards and the void boundary"): below their floor or beside them is the void (a gameplay
## elimination, MatchWorld.classify), above them is open sky.

## Bounds margins: horizontal room around the terrain (knockback flights) and headroom above the
## highest piece (jumps, launches).
const BOUNDS_MARGIN := 25.0
const BOUNDS_HEADROOM := 40.0
## PBZ-084: the void floor lies this far below the lowest walkable surface: every fall off the
## arena lasts at least this drop before the elimination, whatever hangs below the islands.
const VOID_DEPTH := 15.0
## Surfaces whose outward normal has at least this upward component count as walkable (about 45°).
const WALKABLE_NORMAL_Y := 0.7

var mesh: TriangleMesh
var triangle_total := 0
## First face index of each piece (in the pieces' order): piece_of_face().
var face_starts := PackedInt32Array()
## Every triangle's vertices (three per face, TerrainKit winding): outward_normal().
var faces := PackedVector3Array()


## A query object over every triangle of `pieces` (valid pieces only; see TerrainKit).
static func of(pieces: Array) -> GenGeometry:
	var g := GenGeometry.new()
	for piece: Dictionary in pieces:
		g.face_starts.append(int(g.faces.size() / 3.0))
		g.faces.append_array(TerrainKit.triangles(piece))
	g.triangle_total = int(g.faces.size() / 3.0)
	g.mesh = TriangleMesh.new()
	if not g.faces.is_empty():
		g.mesh.create_from_faces(g.faces)
	return g


## The first surface point below (x, z) between heights `top` and `bottom`, or null.
func ground_at(x: float, z: float, top := 500.0, bottom := -500.0) -> Variant:
	if triangle_total == 0:
		return null
	var hit: Dictionary = mesh.intersect_segment(Vector3(x, top, z), Vector3(x, bottom, z))
	return hit.position if not hit.is_empty() else null


## The first hit of the segment `from` → `to`: {position, normal, face_index} or an empty
## dictionary. TriangleMesh turns the normal towards the segment's start: use outward_normal()
## for the face's own orientation.
func segment_hit(from: Vector3, to: Vector3) -> Dictionary:
	if triangle_total == 0:
		return {}
	return mesh.intersect_segment(from, to)


## Height of the lowest walkable face of this geometry (see lowest_walkable()).
func lowest_walkable_y() -> float:
	var lowest := INF
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var outward := (faces[i + 2] - a).cross(faces[i + 1] - a)
		var length := outward.length()
		if length > 0.000001 and outward.y >= WALKABLE_NORMAL_Y * length:
			lowest = minf(lowest, minf(a.y, minf(faces[i + 1].y, faces[i + 2].y)))
	return lowest


## Unit outward normal of face `face` (TerrainKit: (c − a) × (b − a)).
func outward_normal(face: int) -> Vector3:
	var a := faces[face * 3]
	return (faces[face * 3 + 2] - a).cross(faces[face * 3 + 1] - a).normalized()


## Index (in the pieces given to of()) of the piece a hit's `face_index` belongs to.
func piece_of_face(face: int) -> int:
	return face_starts.bsearch(face, false) - 1


## Union of the pieces' bounds.
static func terrain_aabb(pieces: Array) -> AABB:
	var bounds := AABB()
	var first := true
	for piece: Dictionary in pieces:
		var b := TerrainKit.aabb(piece)
		bounds = b if first else bounds.merge(b)
		first = false
	return bounds


## Height of the lowest walkable surface: the lowest point of any face whose outward normal is
## at most about 45° from vertical (WALKABLE_NORMAL_Y); the terrain's bottom if there is none.
static func lowest_walkable(pieces: Array) -> float:
	var lowest := INF
	for piece: Dictionary in pieces:
		var tris := TerrainKit.triangles(piece)
		for i in range(0, tris.size(), 3):
			var a := tris[i]
			var b := tris[i + 1]
			var c := tris[i + 2]
			var outward := (c - a).cross(b - a)
			var length := outward.length()
			if length > 0.000001 and outward.y >= WALKABLE_NORMAL_Y * length:
				lowest = minf(lowest, minf(a.y, minf(b.y, c.y)))
	return lowest if lowest < INF else terrain_aabb(pieces).position.y


## Playable bounds of a terrain ({center, size}, quantized), the environmental death boundary:
## the terrain's union widened by BOUNDS_MARGIN sideways and BOUNDS_HEADROOM above, with its floor
## VOID_DEPTH below the lowest walkable surface (island undersides may reach below it).
static func playable_bounds(pieces: Array) -> Dictionary:
	var t := terrain_aabb(pieces)
	var low := Vector3(t.position.x - BOUNDS_MARGIN, lowest_walkable(pieces) - VOID_DEPTH, t.position.z - BOUNDS_MARGIN)
	var high := t.end + Vector3(BOUNDS_MARGIN, BOUNDS_HEADROOM, BOUNDS_MARGIN)
	return {"center": TerrainKit.qv((low + high) * 0.5), "size": TerrainKit.qv(high - low)}


## The AABB of a definition's `bounds` record.
static func bounds_aabb(bounds: Dictionary) -> AABB:
	var size: Vector3 = bounds["size"]
	return AABB((bounds["center"] as Vector3) - size * 0.5, size)
