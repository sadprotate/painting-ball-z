class_name MeshKit
extends RefCounted
## PBZ-133 (ART_DIRECTION.md §4-§5): procedural meshes of the character and equipment models:
## rounded boxes (superellipsoids), lathed profiles (bottles, barrels, cuffs), pieces of a spherical
## shell fitted to the head (goggles, lens, strap, lower mask) and extruded outlines (marker body,
## grip, trigger guard, emblems). Each shape is built once and cached, so every character shares
## its meshes; no UVs (the cel material has no textures). Triangles take Godot's front-face winding
## from their vertex normals (checked per triangle), so builders never depend on vertex order.

static var _cache := {}


## Distinct meshes built so far (tests, diagnostics).
static func cached_count() -> int:
	return _cache.size()


## Superellipsoid of half extents `half`: `roundness` 1 = an ellipsoid, toward 0.1 = a box with
## rounded edges.
static func rounded_box(half: Vector3, roundness: float = 0.35, rings: int = 10, segments: int = 16) -> ArrayMesh:
	var key := "box:%s:%.3f:%d:%d" % [half, roundness, rings, segments]
	if not _cache.has(key):
		_cache[key] = _superellipsoid(half.abs().max(Vector3.ONE * 0.0005), clampf(roundness, 0.1, 1.0), maxi(rings, 2), maxi(segments, 3))
	return _cache[key]


## Surface of revolution about Y: `profile` points (radius, height) from bottom to top; a point at
## radius 0 closes that end. Smooth normals along the profile, or `hard`: every profile segment
## flat (crisp rims for barrels and fittings).
static func lathe(profile: PackedVector2Array, segments: int = 16, hard: bool = false) -> ArrayMesh:
	var key := "lathe:%s:%d:%s" % [profile, segments, hard]
	if not _cache.has(key):
		_cache[key] = _lathe(profile, maxi(segments, 3), hard)
	return _cache[key]


## Direction from a head's centre at latitude `lat` (radians, 0 = level, + up) and longitude `lon`
## (0 = facing -Z, + toward +X).
static func sphere_dir(lat: float, lon: float) -> Vector3:
	return Vector3(sin(lon) * cos(lat), sin(lat), -cos(lon) * cos(lat))


## A piece of a spherical shell around the origin between latitudes lat0..lat1 and longitudes
## lon0..lon1 (sphere_dir), from radius `inner` to `outer`: the outer surface and its four edge
## walls (the inner side rests inside the head and is never seen).
static func shell(inner: float, outer: float, lat0: float, lat1: float, lon0: float, lon1: float, rings: int = 6, segments: int = 12) -> ArrayMesh:
	var key := "shell:%.4f:%.4f:%.4f:%.4f:%.4f:%.4f:%d:%d" % [inner, outer, lat0, lat1, lon0, lon1, rings, segments]
	if not _cache.has(key):
		_cache[key] = _shell(inner, outer, lat0, lat1, lon0, lon1, maxi(rings, 1), maxi(segments, 1))
	return _cache[key]


## The flat outline `polygon` (x, y; a simple polygon, either orientation) extruded along Z from
## -depth/2 to +depth/2: both faces and crisp side walls. An outline that cannot be triangulated
## gives an empty mesh.
static func prism(polygon: PackedVector2Array, depth: float) -> ArrayMesh:
	var key := "prism:%s:%.4f" % [polygon, depth]
	if not _cache.has(key):
		_cache[key] = _prism(polygon, maxf(depth, 0.0005))
	return _cache[key]


## Outline of a paint splat of unit radius: `spikes` rounded points of varying length (`variant`
## varies them deterministically).
static func splat_outline(spikes: int = 7, variant: int = 1) -> PackedVector2Array:
	var points := PackedVector2Array()
	var count := maxi(spikes, 3) * 4
	for i in count:
		var a := TAU * float(i) / float(count)
		var spike := i % 4 == 0
		var h := fposmod(sin(float(floori(i / 4.0) + variant) * 12.9898) * 43758.5453, 1.0)
		var r := (0.72 + 0.28 * h) if spike else (0.5 if i % 4 == 2 else 0.58)
		points.append(Vector2(cos(a), sin(a)) * r)
	return points


## Outline of a lightning bolt, about 1 unit tall, pointing down.
static func bolt_outline() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0.12, 0.5), Vector2(-0.22, 0.02), Vector2(0.0, 0.02), Vector2(-0.14, -0.5),
		Vector2(0.24, 0.08), Vector2(0.02, 0.08), Vector2(0.2, 0.5)])


# --- Builders ------------------------------------------------------------------------------------

static func _spow(v: float, e: float) -> float:
	return signf(v) * pow(absf(v), e)


static func _superellipsoid(half: Vector3, e: float, rings: int, segments: int) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	for i in rings + 1:
		var u := -PI * 0.5 + PI * float(i) / float(rings)
		var c := _spow(cos(u), e)
		var cn := _spow(cos(u), 2.0 - e)
		for j in segments + 1:
			var v := TAU * float(j) / float(segments)
			points.append(Vector3(half.x * c * _spow(cos(v), e), half.y * _spow(sin(u), e), half.z * c * _spow(sin(v), e)))
			var n := Vector3(cn * _spow(cos(v), 2.0 - e) / half.x, _spow(sin(u), 2.0 - e) / half.y, cn * _spow(sin(v), 2.0 - e) / half.z)
			normals.append(n.normalized() if n.length_squared() > 1e-12 else Vector3(0.0, signf(sin(u)), 0.0))
	var indices := PackedInt32Array()
	_grid(points, normals, indices, 0, rings, segments)
	return _mesh(points, normals, indices)


static func _lathe(profile: PackedVector2Array, segments: int, hard: bool) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var count := profile.size()
	if count < 2:
		return _mesh(points, normals, indices)
	var seg_normals: Array[Vector2] = []
	for k in count - 1:
		var d := profile[k + 1] - profile[k]
		seg_normals.append(Vector2(d.y, -d.x).normalized() if d.length_squared() > 1e-12 else Vector2.RIGHT)
	if hard:
		for k in count - 1:
			var base := points.size()
			for row: int in [k, k + 1]:
				_ring(points, normals, profile[row], seg_normals[k], segments)
			_grid(points, normals, indices, base, 1, segments)
	else:
		for k in count:
			var n := Vector2.ZERO
			if k > 0:
				n += seg_normals[k - 1]
			if k < count - 1:
				n += seg_normals[k]
			_ring(points, normals, profile[k], n.normalized() if n.length_squared() > 1e-12 else Vector2.RIGHT, segments)
		_grid(points, normals, indices, 0, count - 1, segments)
	return _mesh(points, normals, indices)


static func _ring(points: PackedVector3Array, normals: PackedVector3Array, p: Vector2, n: Vector2, segments: int) -> void:
	for j in segments + 1:
		var v := TAU * float(j) / float(segments)
		points.append(Vector3(p.x * cos(v), p.y, p.x * sin(v)))
		normals.append(Vector3(n.x * cos(v), n.y, n.x * sin(v)).normalized())


static func _shell(inner: float, outer: float, lat0: float, lat1: float, lon0: float, lon1: float, rings: int, segments: int) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in rings + 1:
		var lat := lerpf(lat0, lat1, float(i) / float(rings))
		for j in segments + 1:
			var dir := sphere_dir(lat, lerpf(lon0, lon1, float(j) / float(segments)))
			points.append(dir * outer)
			normals.append(dir)
	_grid(points, normals, indices, 0, rings, segments)
	# Edge walls from the inner to the outer radius, facing away from the piece.
	for edge in 4:
		var base := points.size()
		var along_lat := edge >= 2  # walls at lon0 / lon1 run along the latitudes
		var steps := rings if along_lat else segments
		for radius: float in [inner, outer]:
			for s in steps + 1:
				var f := float(s) / float(steps)
				var lat := lerpf(lat0, lat1, f) if along_lat else (lat0 if edge == 0 else lat1)
				var lon := (lon0 if edge == 2 else lon1) if along_lat else lerpf(lon0, lon1, f)
				var dir := sphere_dir(lat, lon)
				points.append(dir * radius)
				var n: Vector3
				if along_lat:
					n = Vector3(cos(lon), 0.0, sin(lon)) * (-1.0 if edge == 2 else 1.0)
				else:
					n = Vector3(-sin(lon) * sin(lat), cos(lat), cos(lon) * sin(lat)) * (-1.0 if edge == 0 else 1.0)
				normals.append(n.normalized())
		_grid(points, normals, indices, base, 1, steps)
	return _mesh(points, normals, indices)


static func _prism(polygon: PackedVector2Array, depth: float) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var tris := Geometry2D.triangulate_polygon(polygon)
	if polygon.size() < 3 or tris.is_empty():
		return _mesh(points, normals, indices)
	var half := depth * 0.5
	for face: float in [1.0, -1.0]:
		var base := points.size()
		for p in polygon:
			points.append(Vector3(p.x, p.y, half * face))
			normals.append(Vector3(0.0, 0.0, face))
		for t in range(0, tris.size(), 3):
			_tri(points, normals, indices, base + tris[t], base + tris[t + 1], base + tris[t + 2])
	var area := 0.0
	for i in polygon.size():
		area += polygon[i].cross(polygon[(i + 1) % polygon.size()])
	var outward := 1.0 if area > 0.0 else -1.0
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var d := b - a
		if d.length_squared() < 1e-12:
			continue
		var n2 := Vector2(d.y, -d.x).normalized() * outward
		var n := Vector3(n2.x, n2.y, 0.0)
		var base := points.size()
		for p: Vector2 in [a, b]:
			for z: float in [-half, half]:
				points.append(Vector3(p.x, p.y, z))
				normals.append(n)
		_tri(points, normals, indices, base, base + 1, base + 3)
		_tri(points, normals, indices, base, base + 3, base + 2)
	return _mesh(points, normals, indices)


## Triangles of a grid of (rows + 1) × (cols + 1) vertices starting at `base`.
static func _grid(points: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array, base: int, rows: int, cols: int) -> void:
	for i in rows:
		for j in cols:
			var a := base + i * (cols + 1) + j
			var b := a + cols + 1
			_tri(points, normals, indices, a, b, b + 1)
			_tri(points, normals, indices, a, b + 1, a + 1)


## Adds a triangle facing along its vertex normals (Godot's clockwise front faces); degenerate
## triangles (poles, closed ends) are skipped.
static func _tri(points: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array, a: int, b: int, c: int) -> void:
	var cross := (points[b] - points[a]).cross(points[c] - points[a])
	if cross.length_squared() < 1e-16:
		return
	if cross.dot(normals[a] + normals[b] + normals[c]) > 0.0:
		var swap := b
		b = c
		c = swap
	indices.append(a)
	indices.append(b)
	indices.append(c)


static func _mesh(points: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if indices.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
