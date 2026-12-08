class_name GenGeometry
extends RefCounted
## PBZ-079 (PROCEDURAL_GENERATION.md §3: generator logic testable without rendering; generation.md
## "Topologies"): headless geometric queries over an arena definition's terrain pieces, for the
## generator's own placement and validation stages and for tests. Uses the pieces' exact triangles
## (TerrainKit), never a scene or the physics server.

## Bounds margins: horizontal room around the terrain (knockback flights), headroom above the
## highest piece (jumps, launches) and depth below the lowest (falls before elimination).
const BOUNDS_MARGIN := 25.0
const BOUNDS_HEADROOM := 40.0
const BOUNDS_DEPTH := 15.0

var mesh: TriangleMesh
var triangle_total := 0


## A query object over every triangle of `pieces` (valid pieces only; see TerrainKit).
static func of(pieces: Array) -> GenGeometry:
	var g := GenGeometry.new()
	var faces := PackedVector3Array()
	for piece: Dictionary in pieces:
		faces.append_array(TerrainKit.triangles(piece))
	g.triangle_total = int(faces.size() / 3.0)
	g.mesh = TriangleMesh.new()
	if not faces.is_empty():
		g.mesh.create_from_faces(faces)
	return g


## The first surface point below (x, z) between heights `top` and `bottom`, or null.
func ground_at(x: float, z: float, top := 500.0, bottom := -500.0) -> Variant:
	if triangle_total == 0:
		return null
	var hit: Dictionary = mesh.intersect_segment(Vector3(x, top, z), Vector3(x, bottom, z))
	return hit.position if not hit.is_empty() else null


## The first hit of the segment `from` → `to`: {position, normal} or an empty dictionary.
func segment_hit(from: Vector3, to: Vector3) -> Dictionary:
	if triangle_total == 0:
		return {}
	return mesh.intersect_segment(from, to)


## Union of the pieces' bounds.
static func terrain_aabb(pieces: Array) -> AABB:
	var bounds := AABB()
	var first := true
	for piece: Dictionary in pieces:
		var b := TerrainKit.aabb(piece)
		bounds = b if first else bounds.merge(b)
		first = false
	return bounds


## Playable bounds of a terrain: its union widened by the margins ({center, size}, quantized).
static func playable_bounds(pieces: Array) -> Dictionary:
	var t := terrain_aabb(pieces)
	var low := t.position - Vector3(BOUNDS_MARGIN, BOUNDS_DEPTH, BOUNDS_MARGIN)
	var high := t.end + Vector3(BOUNDS_MARGIN, BOUNDS_HEADROOM, BOUNDS_MARGIN)
	return {"center": TerrainKit.qv((low + high) * 0.5), "size": TerrainKit.qv(high - low)}
