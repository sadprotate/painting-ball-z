class_name StickmanModel
extends RefCounted
## PBZ-133 (ART_DIRECTION.md §4, GAME.md §13, UI-06; concept_art/Character Sheet.png): the parts
## of the stickman that ProceduralHumanoidRig hangs on its joints. The oversized team-coloured head
## wears a full paintball mask: dark goggle frame around a glossy blue lens, a strap with a buckle
## at the back, a dark lower mask with vents and a white paint splat on each side. Team-coloured
## gloves (mitten, thumb, cuff) and boots (white sole, cuff). Sizes come from StickmanProportions,
## so the visible shapes stay on the hit volumes (StickmanHitboxes): mask, frame, vents and buckle
## stand at most 7 % of the head radius proud of the head sphere, gloves within the glove volume.

## Outer radius of the goggle frame, lens and lower mask (share of the head radius).
const FRAME_OUT := 1.05
const LENS_OUT := 1.035
const MASK_OUT := 1.06
const INNER := 0.96


## Builds the head on `head` (its origin at the sphere's centre, facing -Z) and returns its meshes.
static func build_head(head: Node3D, r: float, team: Material) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	var skull := SphereMesh.new()
	skull.radius = r
	skull.height = r * 2.0
	skull.radial_segments = 32
	skull.rings = 16
	out.append(add(head, skull, team))
	var dark := CharacterLook.material("dark")
	var inner := r * INNER
	# Goggles: the frame's four bars around the recessed lens.
	var frame := [[-12.0, -5.0, -64.0, 64.0], [33.0, 41.0, -64.0, 64.0], [-5.0, 33.0, -64.0, -55.0], [-5.0, 33.0, 55.0, 64.0]]
	for bar: Array in frame:
		out.append(add(head, MeshKit.shell(inner, r * FRAME_OUT, deg_to_rad(bar[0]), deg_to_rad(bar[1]), deg_to_rad(bar[2]), deg_to_rad(bar[3]), 3, 10), dark))
	out.append(add(head, MeshKit.shell(inner, r * LENS_OUT, deg_to_rad(-5.0), deg_to_rad(33.0), deg_to_rad(-55.0), deg_to_rad(55.0), 8, 16),
		CharacterLook.material("lens")))
	# Strap round the back of the head with its buckle.
	out.append(add(head, MeshKit.shell(inner, r * 1.025, deg_to_rad(4.0), deg_to_rad(20.0), deg_to_rad(64.0), deg_to_rad(296.0), 2, 24), dark))
	var buckle := add(head, MeshKit.rounded_box(Vector3(0.1, 0.08, 0.03) * r, 0.3), CharacterLook.material("mask"))
	_on_surface(buckle, deg_to_rad(12.0), PI, r * 1.02)
	out.append(buckle)
	# Lower mask with vertical vents.
	out.append(add(head, MeshKit.shell(inner, r * MASK_OUT, deg_to_rad(-76.0), deg_to_rad(-12.0), deg_to_rad(-52.0), deg_to_rad(52.0), 8, 14),
		CharacterLook.material("mask")))
	for k in range(-2, 3):
		var vent := add(head, MeshKit.rounded_box(Vector3(0.028, 0.11, 0.02) * r, 0.4), CharacterLook.material("vent"))
		_on_surface(vent, deg_to_rad(-44.0), deg_to_rad(12.0 * k), r * (MASK_OUT - 0.015))
		out.append(vent)
	# A white paint splat on each side of the head.
	for side: float in [-1.0, 1.0]:
		var splat := add(head, MeshKit.prism(_scaled(MeshKit.splat_outline(7, 3), r * 0.3), 0.008), CharacterLook.material("white"))
		_on_surface(splat, deg_to_rad(-18.0), side * deg_to_rad(112.0), r + 0.002)
		out.append(splat)
	return out


## A team-coloured glove on `hand` (origin at the glove's centre, fingers toward -Z); `side` +1 right.
static func build_glove(hand: Node3D, radius: float, side: int, team: Material) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	out.append(add(hand, MeshKit.rounded_box(Vector3(0.74, 0.56, 0.9) * radius, 0.55), team, Vector3(0.0, 0.0, -radius * 0.05)))
	var thumb := add(hand, MeshKit.rounded_box(Vector3(0.2, 0.2, 0.42) * radius, 0.8), team, Vector3(-side * radius * 0.6, radius * 0.22, -radius * 0.28))
	thumb.rotation.y = -side * 0.45
	out.append(thumb)
	var cuff := add(hand, MeshKit.lathe(_scaled(PackedVector2Array([Vector2(0.46, -0.12), Vector2(0.62, -0.12), Vector2(0.66, 0.0), Vector2(0.62, 0.14),
		Vector2(0.46, 0.14)]), radius), 14, true), team, Vector3(0.0, 0.0, radius * 0.62))
	cuff.rotation.x = PI * 0.5
	out.append(cuff)
	return out


## A team-coloured boot with a white sole on `ankle` (origin at the ankle `ankle_height` above the
## ground, toes toward -Z).
static func build_boot(ankle: Node3D, p: StickmanProportions, ankle_height: float, team: Material) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	var r := p.boot_radius
	var half_len := (p.boot_heel + p.boot_toe) * 0.5 + r
	var cz := (p.boot_heel - p.boot_toe) * 0.5
	var sole := r * 0.24
	out.append(add(ankle, MeshKit.rounded_box(Vector3(r * 1.0, sole * 0.5, half_len * 1.02), 0.3), CharacterLook.material("white"),
		Vector3(0.0, -ankle_height + sole * 0.5, cz)))
	var foot_half := Vector3(r * 0.94, r * 0.7, half_len)
	out.append(add(ankle, MeshKit.rounded_box(foot_half, 0.5), team, Vector3(0.0, -ankle_height + sole * 0.7 + foot_half.y, cz)))
	var top := r * 0.75
	out.append(add(ankle, MeshKit.lathe(_scaled(PackedVector2Array([Vector2(0.0, -0.05), Vector2(0.78, -0.05), Vector2(0.78, top / r - 0.12),
		Vector2(0.9, top / r - 0.1), Vector2(0.9, top / r), Vector2(0.0, top / r)]), r), 16, true), team))
	return out


static func add(parent: Node3D, mesh: Mesh, material: Material, position: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	parent.add_child(instance)
	return instance


## Places a part on the head's surface at latitude/longitude (MeshKit.sphere_dir), its local Z
## along the surface normal and its local Y up the meridian.
static func _on_surface(part: Node3D, lat: float, lon: float, radius: float) -> void:
	var dir := MeshKit.sphere_dir(lat, lon)
	var up := (Vector3.UP - dir * dir.y).normalized()
	part.transform = Transform3D(Basis(up.cross(dir), up, dir), dir * radius)


static func _scaled(points: PackedVector2Array, size: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points:
		out.append(p * size)
	return out
