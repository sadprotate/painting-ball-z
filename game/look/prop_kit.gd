class_name PropKit
extends RefCounted
## PBZ-180 (ART_DIRECTION.md §6 "reusable stylized modular kits per approved biome: props and set
## dressing", GEN-06; presentation.md "Environment art"): the original low-poly prop meshes of the
## set dressing and the kit of every biome. A prop mesh is built once from primitive shapes with vertex
## colours (prop_toon.gdshader: toon light, foliage sway in the vertex alpha) and shared by every
## arena. Kits list:
##   - `scatter`: small props for walkable ground, none taller than SCATTER_MAX_HEIGHT so they never
##     hide a standing player (they have no collision; ArenaDressing);
##   - `backdrop`: large scenery placed only outside the playable bounds.
## Each entry: `kind` (mesh), `weight` (share of the kit), `scale` [min, max], and the material's
## `glow` and `sway`. Presentation only; nothing here enters the arena signature.

## The tallest a scatter prop may stand at its largest scale (m): about a stickman's hip, so a
## standing player is never hidden behind one.
const SCATTER_MAX_HEIGHT := 1.0

const GRASS := Color(0.38, 0.72, 0.26)
const GRASS_TIP := Color(0.62, 0.86, 0.36)
const LEAF := Color(0.3, 0.62, 0.24)
const TRUNK := Color(0.5, 0.33, 0.2)
const STONE := Color(0.62, 0.6, 0.58)
const SNOW := Color(0.95, 0.97, 1.0)
const PINE := Color(0.18, 0.48, 0.36)
const ICE := Color(0.62, 0.88, 1.0)
const DRY := Color(0.62, 0.46, 0.28)
const SAND := Color(0.86, 0.72, 0.5)
const CLOUD := Color(1.0, 1.0, 1.0)
const CLOUD_SHADE := Color(0.86, 0.9, 1.0)

const KITS := {
	"grassland": {
		"scatter": [
			{"kind": "tuft", "weight": 5.0, "scale": [0.8, 1.15], "glow": 0.0, "sway": 0.06},
			{"kind": "flowers", "weight": 2.0, "scale": [0.8, 1.1], "glow": 0.0, "sway": 0.05},
			{"kind": "bush", "weight": 1.2, "scale": [0.7, 1.1], "glow": 0.0, "sway": 0.02},
			{"kind": "pebbles", "weight": 1.0, "scale": [0.8, 1.15], "glow": 0.0, "sway": 0.0},
		],
		"backdrop": [
			{"kind": "hill", "weight": 3.0, "scale": [18.0, 34.0], "glow": 0.0, "sway": 0.0},
			{"kind": "tree", "weight": 3.0, "scale": [5.0, 9.0], "glow": 0.0, "sway": 0.06},
			{"kind": "float_isle", "weight": 1.0, "scale": [6.0, 12.0], "glow": 0.0, "sway": 0.0},
		],
	},
	"snow": {
		"scatter": [
			{"kind": "snow_mound", "weight": 3.0, "scale": [0.7, 1.15], "glow": 0.0, "sway": 0.0},
			{"kind": "pine_small", "weight": 2.0, "scale": [0.75, 1.1], "glow": 0.0, "sway": 0.02},
			{"kind": "ice_shards", "weight": 1.5, "scale": [0.7, 1.1], "glow": 0.25, "sway": 0.0},
			{"kind": "pebbles", "weight": 1.0, "scale": [0.8, 1.15], "glow": 0.0, "sway": 0.0},
		],
		"backdrop": [
			{"kind": "peak", "weight": 4.0, "scale": [30.0, 60.0], "glow": 0.0, "sway": 0.0},
			{"kind": "pine_tall", "weight": 3.0, "scale": [6.0, 11.0], "glow": 0.0, "sway": 0.04},
		],
	},
	"rocky": {
		"scatter": [
			{"kind": "pebbles", "weight": 4.0, "scale": [0.8, 1.15], "glow": 0.0, "sway": 0.0},
			{"kind": "rock", "weight": 2.0, "scale": [0.7, 1.1], "glow": 0.0, "sway": 0.0},
			{"kind": "dry_shrub", "weight": 2.0, "scale": [0.8, 1.1], "glow": 0.0, "sway": 0.04},
			{"kind": "tuft", "weight": 1.0, "scale": [0.6, 0.9], "glow": 0.0, "sway": 0.05},
		],
		"backdrop": [
			{"kind": "mesa", "weight": 3.0, "scale": [20.0, 40.0], "glow": 0.0, "sway": 0.0},
			{"kind": "spire", "weight": 3.0, "scale": [18.0, 40.0], "glow": 0.0, "sway": 0.0},
		],
	},
	"alien": {
		"scatter": [
			{"kind": "mushrooms", "weight": 3.0, "scale": [0.75, 1.1], "glow": 0.45, "sway": 0.02},
			{"kind": "crystals", "weight": 2.0, "scale": [0.7, 1.1], "glow": 0.6, "sway": 0.0},
			{"kind": "coral", "weight": 2.0, "scale": [0.8, 1.1], "glow": 0.2, "sway": 0.06},
			{"kind": "pebbles", "weight": 1.0, "scale": [0.8, 1.15], "glow": 0.0, "sway": 0.0},
		],
		"backdrop": [
			{"kind": "spire", "weight": 3.0, "scale": [20.0, 50.0], "glow": 0.0, "sway": 0.0},
			{"kind": "float_isle", "weight": 2.0, "scale": [6.0, 14.0], "glow": 0.0, "sway": 0.0},
			{"kind": "crystal_tower", "weight": 2.0, "scale": [10.0, 22.0], "glow": 0.5, "sway": 0.0},
		],
	},
	"cloud": {
		"scatter": [
			{"kind": "cloud_puff", "weight": 3.0, "scale": [0.7, 1.15], "glow": 0.1, "sway": 0.0},
			{"kind": "flowers", "weight": 2.0, "scale": [0.8, 1.1], "glow": 0.0, "sway": 0.05},
			{"kind": "crystals", "weight": 1.0, "scale": [0.6, 0.9], "glow": 0.5, "sway": 0.0},
			{"kind": "tuft", "weight": 1.5, "scale": [0.8, 1.1], "glow": 0.0, "sway": 0.06},
		],
		"backdrop": [
			{"kind": "cloud_bank", "weight": 4.0, "scale": [12.0, 26.0], "glow": 0.15, "sway": 0.0},
			{"kind": "float_isle", "weight": 3.0, "scale": [6.0, 14.0], "glow": 0.0, "sway": 0.0},
		],
	},
}

## Colour accents per biome for flowers, mushrooms, crystals and coral.
const ACCENTS := {
	"grassland": [Color(1.0, 0.86, 0.2), Color(1.0, 0.45, 0.6), Color(0.6, 0.55, 1.0)],
	"snow": [Color(0.7, 0.85, 1.0), Color(0.9, 0.95, 1.0)],
	"rocky": [Color(1.0, 0.7, 0.25), Color(0.9, 0.42, 0.28)],
	"alien": [Color(0.95, 0.3, 0.95), Color(0.25, 0.95, 0.85), Color(0.55, 1.0, 0.3)],
	"cloud": [Color(1.0, 0.72, 0.9), Color(0.7, 0.85, 1.0), Color(1.0, 0.92, 0.55)],
}

static var _meshes := {}
static var _materials := {}


## The kit of `biome` (grassland's for an unknown biome).
static func kit(biome: String) -> Dictionary:
	return KITS.get(biome, KITS["grassland"])


## The shared mesh of prop `kind` in `biome`'s accent colours (null for an unknown kind).
static func mesh(kind: String, biome: String) -> ArrayMesh:
	var key := "%s/%s" % [kind, biome]
	if not _meshes.has(key):
		var b := Builder.new()
		var accents: Array = ACCENTS.get(biome, ACCENTS["grassland"])
		if not _build(b, kind, biome, accents):
			return null
		_meshes[key] = b.commit()
	return _meshes[key]


## The shared prop material with `glow` and `sway` (prop_toon.gdshader).
static func material(glow: float, sway: float) -> ShaderMaterial:
	var key := "%.2f/%.2f" % [glow, sway]
	if not _materials.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://game/look/prop_toon.gdshader")
		m.set_shader_parameter("glow", glow)
		m.set_shader_parameter("sway", sway)
		_materials[key] = m
	return _materials[key]


## Every kind any kit uses (tests).
static func kinds() -> Array[String]:
	var out: Array[String] = []
	for biome: String in KITS:
		for group: String in ["scatter", "backdrop"]:
			for entry: Dictionary in KITS[biome][group]:
				if not str(entry["kind"]) in out:
					out.append(str(entry["kind"]))
	return out


static func _build(b: Builder, kind: String, biome: String, accents: Array) -> bool:
	match kind:
		"tuft":
			for i in 7:
				var turn := TAU * float(i) / 7.0
				var lean := 0.22 + 0.08 * float(i % 3)
				var height := 0.38 + 0.07 * float((i * 5) % 4)
				b.blade(Vector3(cos(turn), 0, sin(turn)) * 0.05, turn, lean, 0.07, height, GRASS, GRASS_TIP)
		"flowers":
			for i in 4:
				var at := Vector3(cos(i * 2.1) * 0.16, 0, sin(i * 2.1) * 0.16)
				var height := 0.32 + 0.08 * float(i % 3)
				b.cylinder(at + Vector3(0, height * 0.5, 0), 0.012, 0.012, height, 5, LEAF, true)
				var petal: Color = accents[i % accents.size()]
				for k in 5:
					var a := TAU * float(k) / 5.0
					b.sphere(at + Vector3(cos(a) * 0.045, height, sin(a) * 0.045), Vector3(0.04, 0.016, 0.04), petal, 6, 3, 0.3)
				b.sphere(at + Vector3(0, height + 0.01, 0), Vector3(0.025, 0.02, 0.025), Color(1.0, 0.9, 0.3), 6, 3, 0.3)
			for i in 3:
				b.blade(Vector3(0.03 * i, 0, -0.04), 1.3 * i, 0.25, 0.06, 0.25, GRASS, GRASS_TIP)
		"bush":
			b.sphere(Vector3(0, 0.26, 0), Vector3(0.32, 0.26, 0.3), LEAF, 8, 5, 0.8)
			b.sphere(Vector3(0.2, 0.22, 0.1), Vector3(0.22, 0.2, 0.22), LEAF.lightened(0.12), 8, 4, 0.8)
			b.sphere(Vector3(-0.18, 0.2, -0.08), Vector3(0.2, 0.18, 0.2), LEAF.darkened(0.08), 8, 4, 0.8)
			var berry: Color = accents[0]
			for k in 4:
				b.sphere(Vector3(cos(k * 1.7) * 0.26, 0.32 + 0.05 * (k % 2), sin(k * 1.7) * 0.24), Vector3(0.035, 0.035, 0.035), berry, 5, 3, 1.0)
		"pebbles":
			var stone := SAND.lerp(STONE, 0.7) if biome == "rocky" else STONE
			b.sphere(Vector3(0, 0.05, 0), Vector3(0.12, 0.07, 0.1), stone, 6, 3, 1.0)
			b.sphere(Vector3(0.16, 0.035, 0.06), Vector3(0.07, 0.045, 0.06), stone.lightened(0.1), 6, 3, 1.0)
			b.sphere(Vector3(-0.1, 0.03, 0.12), Vector3(0.06, 0.035, 0.05), stone.darkened(0.08), 5, 3, 1.0)
		"rock":
			b.sphere(Vector3(0, 0.2, 0), Vector3(0.42, 0.28, 0.36), STONE, 7, 4, 1.0)
			b.sphere(Vector3(0.28, 0.12, 0.18), Vector3(0.2, 0.15, 0.18), STONE.darkened(0.1), 6, 3, 1.0)
		"dry_shrub":
			for i in 6:
				var a := TAU * float(i) / 6.0
				var dir := Vector3(cos(a) * 0.5, 1.0, sin(a) * 0.5).normalized()
				b.stick(Vector3.ZERO, dir, 0.5 + 0.08 * float(i % 3), 0.018, DRY)
		"snow_mound":
			b.sphere(Vector3(0, 0.1, 0), Vector3(0.45, 0.2, 0.38), SNOW, 9, 4, 1.0)
			b.sphere(Vector3(0.25, 0.08, 0.15), Vector3(0.22, 0.14, 0.2), SNOW.darkened(0.04), 7, 3, 1.0)
		"pine_small":
			b.cylinder(Vector3(0, 0.1, 0), 0.04, 0.05, 0.2, 6, TRUNK, false)
			for k in 3:
				var radius := 0.32 - 0.08 * k
				b.cone(Vector3(0, 0.2 + 0.18 * k, 0), radius, 0.28, 7, PINE.lightened(0.05 * k), 1.0 - 0.15 * k)
				b.cone(Vector3(0, 0.26 + 0.18 * k, 0), radius * 0.55, 0.12, 7, SNOW, 1.0 - 0.15 * k)
		"ice_shards":
			b.shard(Vector3(0, 0, 0), Vector3(0.1, 1.0, 0.05).normalized(), 0.7, 0.09, ICE)
			b.shard(Vector3(0.14, 0, 0.06), Vector3(0.5, 1.0, 0.2).normalized(), 0.45, 0.07, ICE.lightened(0.15))
			b.shard(Vector3(-0.12, 0, 0.08), Vector3(-0.45, 1.0, 0.25).normalized(), 0.4, 0.06, ICE.darkened(0.05))
		"mushrooms":
			for i in 3:
				var at := Vector3(cos(i * 2.3) * 0.18 * float(i > 0), 0, sin(i * 2.3) * 0.18 * float(i > 0))
				var height := 0.55 - 0.15 * i
				var cap: Color = accents[i % accents.size()]
				b.cylinder(at + Vector3(0, height * 0.5, 0), 0.04, 0.05, height, 7, Color(0.92, 0.9, 0.82), false)
				b.sphere(at + Vector3(0, height, 0), Vector3(0.2, 0.11, 0.2) * (1.0 - 0.2 * i), cap, 9, 4, 1.0)
				for k in 3:
					b.sphere(at + Vector3(cos(k * 2.1) * 0.1, height + 0.08, sin(k * 2.1) * 0.1) * Vector3(1.0 - 0.2 * i, 1, 1.0 - 0.2 * i),
						Vector3(0.025, 0.02, 0.025), Color(1, 1, 1), 5, 3, 1.0)
		"crystals":
			var hue: Color = accents[1 % accents.size()]
			b.shard(Vector3.ZERO, Vector3(0.05, 1.0, 0.0).normalized(), 0.75, 0.1, hue)
			b.shard(Vector3(0.12, 0, 0.04), Vector3(0.6, 1.0, 0.1).normalized(), 0.45, 0.07, hue.lightened(0.2))
			b.shard(Vector3(-0.1, 0, -0.05), Vector3(-0.5, 1.0, -0.3).normalized(), 0.5, 0.075, (accents[0] as Color))
		"coral":
			var tint: Color = accents[2 % accents.size()]
			for i in 5:
				var a := TAU * float(i) / 5.0 + 0.4
				b.stick(Vector3(cos(a) * 0.05, 0, sin(a) * 0.05), Vector3(cos(a) * 0.35, 1.0, sin(a) * 0.35).normalized(), 0.45 + 0.1 * float(i % 2), 0.035, tint, true)
				b.sphere(Vector3(cos(a) * 0.2, 0.5 + 0.08 * float(i % 2), sin(a) * 0.2), Vector3(0.05, 0.05, 0.05), tint.lightened(0.3), 6, 3, 0.4)
		"cloud_puff":
			b.sphere(Vector3(0, 0.22, 0), Vector3(0.34, 0.22, 0.3), CLOUD, 9, 5, 1.0)
			b.sphere(Vector3(0.24, 0.16, 0.08), Vector3(0.22, 0.16, 0.2), CLOUD_SHADE, 8, 4, 1.0)
			b.sphere(Vector3(-0.22, 0.15, -0.06), Vector3(0.2, 0.15, 0.18), CLOUD, 8, 4, 1.0)
			b.sphere(Vector3(0.02, 0.36, -0.04), Vector3(0.16, 0.13, 0.15), CLOUD, 8, 4, 1.0)
		# Backdrop (unit sizes, scaled by the kit).
		"hill":
			b.sphere(Vector3(0, 0, 0), Vector3(1.0, 0.45, 1.0), GRASS, 12, 6, 1.0)
			b.sphere(Vector3(0.5, 0, 0.3), Vector3(0.6, 0.32, 0.6), GRASS.darkened(0.06), 10, 5, 1.0)
		"tree":
			b.cylinder(Vector3(0, 0.25, 0), 0.06, 0.09, 0.5, 7, TRUNK, false)
			b.sphere(Vector3(0, 0.65, 0), Vector3(0.36, 0.3, 0.36), LEAF, 9, 5, 0.6)
			b.sphere(Vector3(0.18, 0.55, 0.1), Vector3(0.24, 0.2, 0.24), LEAF.lightened(0.1), 8, 4, 0.6)
			b.sphere(Vector3(-0.15, 0.8, -0.05), Vector3(0.22, 0.2, 0.22), LEAF.lightened(0.05), 8, 4, 0.6)
		"float_isle":
			var top := SNOW if biome == "snow" else (CLOUD if biome == "cloud" else GRASS)
			b.cone(Vector3(0, -0.9, 0), 0.6, 0.9, 9, STONE.darkened(0.1), 1.0, true)
			b.cylinder(Vector3(0, 0.04, 0), 0.62, 0.6, 0.12, 10, top, false)
			b.sphere(Vector3(0.2, 0.25, 0.1), Vector3(0.14, 0.16, 0.14), LEAF if biome != "cloud" else CLOUD_SHADE, 7, 4, 1.0)
		"peak":
			b.cone(Vector3(0, 0, 0), 0.55, 1.0, 9, STONE.darkened(0.15), 1.0)
			b.cone(Vector3(0, 0.62, 0), 0.22, 0.38, 9, SNOW, 1.0)
		"pine_tall":
			b.cylinder(Vector3(0, 0.08, 0), 0.03, 0.04, 0.16, 6, TRUNK, false)
			for k in 4:
				b.cone(Vector3(0, 0.14 + 0.19 * k, 0), 0.26 - 0.05 * k, 0.3, 8, PINE.lightened(0.04 * k), 1.0 - 0.15 * k)
				b.cone(Vector3(0, 0.22 + 0.19 * k, 0), (0.26 - 0.05 * k) * 0.5, 0.12, 8, SNOW, 1.0 - 0.15 * k)
		"mesa":
			b.cylinder(Vector3(0, 0.25, 0), 0.78, 1.0, 0.5, 10, SAND.darkened(0.1), false)
			b.cylinder(Vector3(0, 0.56, 0), 0.7, 0.76, 0.12, 10, SAND, false)
			b.cylinder(Vector3(0, 0.66, 0), 0.62, 0.68, 0.08, 10, Color(0.86, 0.5, 0.3), false)
		"spire":
			var rock := Color(0.5, 0.4, 0.55) if biome == "alien" else SAND.darkened(0.25)
			b.cone(Vector3(0, 0, 0), 0.16, 1.0, 6, rock, 1.0)
			b.cone(Vector3(0.12, 0, 0.05), 0.1, 0.55, 6, rock.lightened(0.1), 1.0)
		"crystal_tower":
			var hue: Color = accents[0]
			b.shard(Vector3.ZERO, Vector3.UP, 1.0, 0.16, hue)
			b.shard(Vector3(0.12, 0, 0.05), Vector3(0.3, 1.0, 0.1).normalized(), 0.6, 0.1, (accents[1 % accents.size()] as Color))
		"cloud_bank":
			for k in 6:
				var a := TAU * float(k) / 6.0
				b.sphere(Vector3(cos(a) * 0.55, 0.1 * float(k % 2), sin(a) * 0.3), Vector3(0.45, 0.3, 0.4), CLOUD if k % 2 == 0 else CLOUD_SHADE, 9, 5, 1.0)
			b.sphere(Vector3(0, 0.25, 0), Vector3(0.6, 0.38, 0.45), CLOUD, 10, 5, 1.0)
		_:
			return false
	return true


## Accumulates primitive shapes with vertex colours into one mesh. Vertex alpha: 1 rigid; a shape
## built with `sway_top` < 1 gets alpha falling to that value at its top (prop_toon.gdshader sway).
class Builder:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func add(arrays: Array, xf: Transform3D, color: Color, sway_top: float = 1.0, color_top: Variant = null) -> void:
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var low := INF
		var high := -INF
		for v in verts:
			low = minf(low, v.y)
			high = maxf(high, v.y)
		var base := vertices.size()
		var normal_basis := xf.basis.inverse().transposed()
		for i in verts.size():
			var t := clampf((verts[i].y - low) / maxf(high - low, 1e-4), 0.0, 1.0)
			vertices.append(xf * verts[i])
			normals.append((normal_basis * norms[i]).normalized())
			var c: Color = color.lerp(color_top, t) if color_top is Color else color
			c.a = lerpf(1.0, sway_top, t)
			colors.append(c)
		for i in idx:
			indices.append(base + i)

	func sphere(at: Vector3, radius: Vector3, color: Color, segments: int, rings: int, sway_top: float) -> void:
		var m := SphereMesh.new()
		m.radius = 1.0
		m.height = 2.0
		m.radial_segments = segments
		m.rings = rings
		add(m.get_mesh_arrays(), Transform3D(Basis.from_scale(radius), at), color, sway_top)

	func cylinder(at: Vector3, top: float, bottom: float, height: float, segments: int, color: Color, sways: bool) -> void:
		var m := CylinderMesh.new()
		m.top_radius = top
		m.bottom_radius = bottom
		m.height = height
		m.radial_segments = segments
		m.rings = 1
		add(m.get_mesh_arrays(), Transform3D(Basis(), at), color, 0.3 if sways else 1.0)

	## A cone standing on `at` (its base) of `radius` and `height`; `down` points it downward.
	func cone(at: Vector3, radius: float, height: float, segments: int, color: Color, sway_top: float, down := false) -> void:
		var m := CylinderMesh.new()
		m.top_radius = 0.0
		m.bottom_radius = radius
		m.height = height
		m.radial_segments = segments
		m.rings = 1
		var xf := Transform3D(Basis(), at + Vector3(0, height * 0.5, 0))
		if down:
			xf = Transform3D(Basis(Vector3.RIGHT, PI), at + Vector3(0, -height * 0.5 + height, 0))
		add(m.get_mesh_arrays(), xf, color, sway_top)

	## A grass blade: a thin triangle from `at` leaning by `lean` radians toward `turn`, darker at the
	## base and lighter at its swaying tip.
	func blade(at: Vector3, turn: float, lean: float, width: float, height: float, color: Color, tip: Color) -> void:
		var m := PrismMesh.new()
		m.size = Vector3(width, height, 0.004)
		var basis := Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, lean)
		add(m.get_mesh_arrays(), Transform3D(basis, at + basis * Vector3(0, height * 0.5, 0)), color, 0.0, tip)

	## A thin tapered stick from `at` along `dir` (unit) of `length`.
	func stick(at: Vector3, dir: Vector3, length: float, radius: float, color: Color, sways := false) -> void:
		var m := CylinderMesh.new()
		m.top_radius = radius * 0.4
		m.bottom_radius = radius
		m.height = length
		m.radial_segments = 5
		m.rings = 1
		var axis := Vector3.UP.cross(dir)
		var basis := Basis(axis.normalized(), Vector3.UP.angle_to(dir)) if axis.length() > 1e-4 else Basis()
		add(m.get_mesh_arrays(), Transform3D(basis, at + dir * length * 0.5), color, 0.2 if sways else 1.0)

	## A hexagonal crystal shard: a short prism capped by a point, along `dir` (unit).
	func shard(at: Vector3, dir: Vector3, length: float, radius: float, color: Color) -> void:
		var axis := Vector3.UP.cross(dir)
		var basis := Basis(axis.normalized(), Vector3.UP.angle_to(dir)) if axis.length() > 1e-4 else Basis()
		var body := CylinderMesh.new()
		body.top_radius = radius
		body.bottom_radius = radius * 0.8
		body.height = length * 0.7
		body.radial_segments = 6
		body.rings = 1
		add(body.get_mesh_arrays(), Transform3D(basis, at + dir * length * 0.35), color, 1.0)
		var point := CylinderMesh.new()
		point.top_radius = 0.0
		point.bottom_radius = radius
		point.height = length * 0.3
		point.radial_segments = 6
		point.rings = 1
		add(point.get_mesh_arrays(), Transform3D(basis, at + dir * length * 0.85), color.lightened(0.25), 1.0)

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh
