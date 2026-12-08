class_name PortalNetwork
extends RefCounted
## PBZ-100 (PROCEDURAL_GENERATION.md §7, GEN-10; generation.md "Portals"): the portals of one
## arena with their frames and link transforms computed once (PortalKit), and the bounded tracing
## of straight segments through them that player (PBZ-101) and paintball (PBZ-102) traversal use.
## Topology: every portal leads to exactly one other and is the exit of exactly one
## (FeatureKit.features_error), so the network is a set of disjoint cycles: pairs and rings.
## Seed-derived and immutable: built from the definition's records on every peer, never networked.

## Portal crossings one traced segment may make (trace's default `max_hops`): a step of motion
## that would enter more portals than this stops at the next opening (`stopped`); the caller
## decides what that means (a body stays at the opening, a paintball ends as a miss: PBZ-101/102).
const MAX_HOPS := 4

var records: Array = []
var index_of := {}
var frames: Array[Transform3D] = []
var inverse: Array[Transform3D] = []
## Index of each portal's exit and the link transform from it to that exit.
var exits := PackedInt32Array()
var transforms: Array[Transform3D] = []


## The network of the portal records among `features` (FeatureKit records, already validated).
static func of(features: Array) -> PortalNetwork:
	var net := PortalNetwork.new()
	net.records = FeatureKit.of_kind(features, "portal")
	for i in net.records.size():
		net.index_of[str(net.records[i]["id"])] = i
	for i in net.records.size():
		var record: Dictionary = net.records[i]
		var f := PortalKit.frame(record)
		net.frames.append(f)
		net.inverse.append(f.affine_inverse())
		var exit := int(net.index_of.get(str(record["link"]), -1))
		net.exits.append(exit)
		net.transforms.append(PortalKit.link_transform(record, net.records[exit]) if exit >= 0 else Transform3D.IDENTITY)
	return net


func size() -> int:
	return records.size()


func is_empty() -> bool:
	return records.is_empty()


## The earliest portal crossing of the segment from `a` to `b`: {index, t} (t in [0, 1]), or {}
## when it crosses none. Ties go to the lower index.
func first_crossing(a: Vector3, b: Vector3, margin := 0.0) -> Dictionary:
	var best := -1
	var best_t := INF
	for i in records.size():
		if exits[i] < 0:
			continue
		var t := PortalKit.local_crossing(records[i], inverse[i] * a, inverse[i] * b, margin)
		if not is_nan(t) and t < best_t:
			best = i
			best_t = t
	if best < 0:
		return {}
	return {index = best, t = best_t}


## Follows the straight segment from `a` to `b` through the portals it crosses, at most `max_hops`
## of them. Returns:
##   - `end`: where the motion ends: `b` carried through every portal crossed, or, when a further
##     crossing exceeds `max_hops`, the point on that portal's opening (`stopped` true);
##   - `hops`: the indices of the portals entered, in order;
##   - `transform`: the product of their link transforms (apply its basis to velocities and its
##     yaw turn to facings);
##   - `points`: the entry points on each opening (world, before the hop), in order.
## After a hop the motion starts on the exit's plane moving out of it, so it never re-enters the
## exit it just left unless it turns back.
func trace(a: Vector3, b: Vector3, max_hops := MAX_HOPS, margin := 0.0) -> Dictionary:
	var start := a
	var end := b
	var total := Transform3D.IDENTITY
	var hops := PackedInt32Array()
	var points := PackedVector3Array()
	while true:
		var hit := first_crossing(start, end, margin)
		if hit.is_empty():
			return {end = end, hops = hops, transform = total, points = points, stopped = false}
		var at := start.lerp(end, float(hit["t"]))
		if hops.size() >= max_hops:
			return {end = at, hops = hops, transform = total, points = points, stopped = true}
		var i := int(hit["index"])
		var link := transforms[i]
		hops.append(i)
		points.append(at)
		start = link * at
		end = link * end
		total = link * total
	return {}


## The link transform from portal `index` to its exit.
func link(index: int) -> Transform3D:
	return transforms[index]


## A facing yaw after passing through portal `index`.
func map_yaw(index: int, yaw: float) -> float:
	return PortalKit.map_yaw(records[index], records[exits[index]], yaw)
