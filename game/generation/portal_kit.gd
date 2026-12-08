class_name PortalKit
extends RefCounted
## PBZ-100 (PROCEDURAL_GENERATION.md §7, GAME.md §9.2 "Portals", GEN-10; generation.md "Portals"):
## the geometry and transform mathematics of portal records (FeatureKit kind "portal"). Pure
## functions of the records: every peer computes the same frames and transforms.
## A portal is an upright rectangular opening in a frame standing on the ground:
##   - frame(record): origin at the middle of the sill (the record's `center`, on the ground),
##     basis Basis(UP, yaw). Local +Z is the front: the side the opening faces and players enter
##     from; local -Z is the way in. The opening is the rectangle |x| <= width / 2,
##     0 <= y <= height of the plane z = 0 (`size`: width, height, pocket depth).
##   - Behind the opening a pocket `size.z` deep, closed by two posts, a lintel and a back slab
##     (frame_boxes), is reached only through the opening: a body or a ball crosses the plane
##     before it can touch the slab, and the back of a portal is a solid wall.
##   - One-sided: only a crossing from the front (local z > 0 before, z <= 0 after) through the
##     opening is a traversal.
##   - The link transform of an entry E to its exit X maps E's frame onto X's frame turned half a
##     turn about the vertical: T = frame(X) · HALF_TURN · frame(E)⁻¹. It is rigid (a turn about
##     +Y and a translation): speeds and the up direction are kept, so gravity pulls the same way
##     after the exit; points behind E's plane map in front of X's plane; a body moving into E
##     (E's local −Z) leaves X moving out of it (X's local +Z), and its own right stays its right.
## Portals are upright only (yaw about +Y): characters stay upright through every traversal.

## Half a turn about +Y: local (x, y, z) → (−x, y, −z).
const HALF_TURN := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))
## The opening (m): width, height and pocket depth of generated portals (GenPortalStage).
const WIDTH := 2.2
const HEIGHT := 3.0
const POCKET := 0.9
## Frame parts (m): post width, lintel height, back slab thickness, how far the frame stands out
## in front of the opening plane, and how far its parts sink into the ground.
const POST := 0.3
const LINTEL := 0.3
const SLAB := 0.3
const LIP := 0.1
const EMBED := 0.05
## Level ground kept free in front of the opening (m): the approach and the exit area.
const FRONT := 3.0
## PBZ-101: how far a body's lowest point may sit below the sill and still pass (m).
const SILL_SLACK := 0.1
## Record limits: opening width, height and pocket depth (m).
const WIDTH_RANGE := Vector2(1.0, 6.0)
const HEIGHT_RANGE := Vector2(2.0, 8.0)
const POCKET_RANGE := Vector2(0.5, 3.0)


## The portal's frame: origin at the middle of the sill, local +Z its front.
static func frame(record: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, float(record["yaw"])), record["center"])


## The link transform from `entry` to `exit` (rigid).
static func link_transform(entry: Dictionary, exit: Dictionary) -> Transform3D:
	return frame(exit) * Transform3D(HALF_TURN, Vector3.ZERO) * frame(entry).affine_inverse()


## A character's yaw after passing from `entry` to `exit` (its facing turned like its velocity).
static func map_yaw(entry: Dictionary, exit: Dictionary, yaw: float) -> float:
	return wrapf(yaw + float(exit["yaw"]) - float(entry["yaw"]) + PI, -PI, PI)


## True when the local point `local` (in the portal's frame) lies in the opening, widened by
## `margin` on every side (negative: narrowed).
static func in_opening(record: Dictionary, local: Vector3, margin := 0.0) -> bool:
	var s: Vector3 = record["size"]
	return absf(local.x) <= s.x * 0.5 + margin and local.y >= -margin and local.y <= s.y + margin


## The fraction t in [0, 1] at which the segment from `a` to `b` (in the portal's local frame)
## crosses the opening from the front (z > 0 at `a`, z <= 0 at `b`) inside the opening widened by
## `margin`; NAN otherwise (from behind, beside it, along the plane, or starting on it).
static func local_crossing(record: Dictionary, a: Vector3, b: Vector3, margin := 0.0) -> float:
	if not (a.z > 0.0 and b.z <= 0.0):
		return NAN
	var t := a.z / (a.z - b.z)
	if not in_opening(record, a.lerp(b, t), margin):
		return NAN
	return t


## PBZ-101: whether an upright body (capsule of `radius`, `half_height` half its height) with its
## centre at `local` (the portal's frame, on the opening plane) passes the opening: its sides inside
## the posts, its feet at most SILL_SLACK below the sill and its top under the lintel.
static func body_fits(record: Dictionary, local: Vector3, radius: float, half_height: float) -> bool:
	var s: Vector3 = record["size"]
	return absf(local.x) <= s.x * 0.5 - radius + 0.01 and local.y - half_height >= -SILL_SLACK and local.y + half_height <= s.y + 0.01


## local_crossing for a segment in world coordinates.
static func crossing(record: Dictionary, a: Vector3, b: Vector3, margin := 0.0) -> float:
	var to_local := frame(record).affine_inverse()
	return local_crossing(record, to_local * a, to_local * b, margin)


## The frame's boxes in the portal's local frame: [centre, size] pairs of the two posts, the
## lintel between them and the back slab. Every part sinks EMBED into the ground. PBZ-104: the slab
## rises half the lintel's height into it, so no face of one box lies on a face of another across
## the frame (a downward scan such as the walk grid's would slip between coplanar faces).
static func frame_boxes(record: Dictionary) -> Array:
	var s: Vector3 = record["size"]
	var back := s.z + SLAB
	var depth := back + LIP
	var mid_z := (LIP - back) * 0.5
	var tall := s.y + LINTEL
	var boxes: Array = []
	for side: float in [-1.0, 1.0]:
		boxes.append([Vector3(side * (s.x + POST) * 0.5, (tall - EMBED) * 0.5, mid_z), Vector3(POST, tall + EMBED, depth)])
	boxes.append([Vector3(0.0, s.y + LINTEL * 0.5, mid_z), Vector3(s.x, LINTEL, depth)])
	var slab_top := s.y + LINTEL * 0.5
	boxes.append([Vector3(0.0, (slab_top - EMBED) * 0.5, -(s.z + SLAB * 0.5)), Vector3(s.x, slab_top + EMBED, SLAB)])
	return boxes


## The footprint the portal keeps for itself in its local frame (x, z ranges): the frame from the
## back of the slab to FRONT in front of the opening, between the outer faces of the posts.
static func footprint(record: Dictionary) -> Rect2:
	var s: Vector3 = record["size"]
	var half := s.x * 0.5 + POST
	var back := s.z + SLAB
	return Rect2(-half, -back, half * 2.0, back + FRONT)


## Largest horizontal distance from the portal's centre to its footprint.
static func reach(record: Dictionary) -> float:
	var f := footprint(record)
	return Vector2(f.end.x, maxf(-f.position.y, f.end.y)).length()


## The world point at the middle of the footprint (at sill height).
static func footprint_middle(record: Dictionary) -> Vector3:
	var f := footprint(record)
	return frame(record) * Vector3(0.0, 0.0, f.get_center().y)


## The portal groups of `records` (portal records): each a cycle of indices following the links
## from the lowest unvisited index (pairs have two, rings three or more). Assumes valid links
## (FeatureKit.features_error); a broken chain ends its group.
static func groups(records: Array) -> Array:
	var index_of := {}
	for i in records.size():
		index_of[str(records[i]["id"])] = i
	var seen := {}
	var out: Array = []
	for i in records.size():
		if seen.has(i):
			continue
		var cycle := PackedInt32Array()
		var k := i
		while k >= 0 and not seen.has(k):
			seen[k] = true
			cycle.append(k)
			k = int(index_of.get(str(records[k]["link"]), -1))
		out.append(cycle)
	return out
