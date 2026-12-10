class_name MarkerModel
extends Node3D
## PBZ-133 (ART_DIRECTION.md §5, GAME.md §7/§13, UI-06; concept_art/Paintball Equipement.png): the
## paintball marker a character holds, assembled from its Loadout so every tier is recognizable:
## - marker tier: a longer body and, tier by tier, white side stripes, a top rail, vents and a gold
##   trigger, a metal front shroud, glowing side strips and a gold rear fin (each keeps the last's);
## - hopper: size by capacity; gravity feed = dark bowl under a team-coloured lid, electric = boxier
##   dark shell with a feed motor, a glowing light strip and gold lightning bolts;
## - gas tank behind the grip: length and girth by capacity; CO2 = silver bottle with a brass valve,
##   compressed air = dark bottle with a metal regulator and a pressure gauge;
## - barrel: length by tier, a team band, metal porting rings, a muzzle brake and a glowing ring.
## Frame: origin at the grip (the right hand), -Z forward along the barrel, Y up. Team-coloured
## parts use the character's own team material. Presentation only: never a hit volume
## (StickmanHitboxes), never read by gameplay.

## Marker tiers (Loadout.MARKER_NAMES): body front (m ahead of the grip), stripes and details.
const MARKER_TIERS: Array[Dictionary] = [
	{front = 0.24, stripes = 0},
	{front = 0.25, stripes = 1},
	{front = 0.26, stripes = 1, rail = true},
	{front = 0.27, stripes = 2, rail = true, vents = true, gold_trigger = true},
	{front = 0.28, stripes = 2, rail = true, vents = true, gold_trigger = true, shroud = true},
	{front = 0.29, stripes = 2, rail = true, vents = true, gold_trigger = true, shroud = true, strips = true},
	{front = 0.3, stripes = 3, rail = true, vents = true, gold_trigger = true, shroud = true, strips = true, fin = true},
]
## Barrel tiers (Loadout.BARREL_NAMES): length (m), porting rings, team band, brake, glowing ring.
const BARRELS: Array[Dictionary] = [
	{length = 0.2, rings = 0},
	{length = 0.27, rings = 0, band = true},
	{length = 0.35, rings = 2, band = true},
	{length = 0.44, rings = 3, band = true, brake = true},
	{length = 0.55, rings = 4, band = true, brake = true, glow = true},
]
## Hopper capacity tiers (BALANCE.md §5.2): size factor.
const HOPPER_SIZES: Array[float] = [1.0, 1.16, 1.32]
## Gas capacity tiers (BALANCE.md §5.3): bottle (length, radius) in metres.
const TANKS: Array[Vector2] = [Vector2(0.17, 0.036), Vector2(0.21, 0.04), Vector2(0.26, 0.045)]

## Where the leading hand supports the body (the grip, the other hand, is the origin).
const FORE := Vector3(-0.03, 0.06, -0.19)
const WIDTH := 0.052
const BODY_BOTTOM := 0.08
const BODY_TOP := 0.158
const BORE_Y := 0.118
const FEED_Z := -0.1
const HOPPER_BASE := 0.195
const TANK_Y := 0.03
const TANK_Z := 0.075
## PBZ-135: the reload pod (build_pod): origin at its closed bottom, mouth along +Y; the hand holds it
## at POD_HOLD.
const POD_RADIUS := 0.03
const POD_LENGTH := 0.15
const POD_MOUTH := Vector3(0.0, 0.178, 0.0)
const POD_HOLD := Vector3(0.0, 0.06, 0.0)

## The parts built (parts_of) and a description of every piece (tests: distinct per tier).
var parts := {}
var signature := ""
var _muzzle := Vector3(0.0, BORE_Y, -0.44)
var _hopper_top := Vector3(0.0, HOPPER_BASE + 0.124, FEED_Z)
var _team: Material
var _layers := 1
var _shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
var _names := PackedStringArray()


## The visible tiers of a loadout (null: the starting equipment).
static func parts_of(loadout: Loadout) -> Dictionary:
	if loadout == null:
		return {marker = 0, barrel = 0, hopper = 0, electric = false, gas = 0, air = false}
	return {marker = clampi(loadout.marker_tier, 0, MARKER_TIERS.size() - 1), barrel = clampi(loadout.barrel_tier, 0, BARRELS.size() - 1),
		hopper = clampi(loadout.hopper_tier, 0, HOPPER_SIZES.size() - 1), electric = loadout.electric_feed,
		gas = clampi(loadout.gas_tier, 0, TANKS.size() - 1), air = loadout.compressed_air}


## Builds the marker of `loadout` with `team` on its team-coloured parts; nothing is rebuilt when
## neither changed.
func build(loadout: Loadout, team: Material) -> void:
	var wanted := parts_of(loadout)
	if wanted == parts and team == _team and get_child_count() > 0:
		return
	parts = wanted
	_team = team
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_names.clear()
	var tier: Dictionary = MARKER_TIERS[int(parts.marker)]
	var front := float(tier.front)
	_build_body(tier, front)
	_build_hopper(HOPPER_SIZES[int(parts.hopper)], bool(parts.electric))
	_build_tank(TANKS[int(parts.gas)], bool(parts.air))
	_build_barrel(BARRELS[int(parts.barrel)], front)
	signature = ",".join(_names)
	_apply_view()


## The muzzle (the barrel's tip) in this node's frame.
func muzzle() -> Vector3:
	return _muzzle


## PBZ-135: the centre of the hopper's lid (where a reload pours), in the marker's frame.
func hopper_top() -> Vector3:
	return _hopper_top


## PBZ-135: a reload pod: a smoky plastic tube with a team-coloured cap at its mouth (+Y), origin at
## its closed bottom. `team`: the character's team material.
static func build_pod(team: Material) -> Node3D:
	var pod := Node3D.new()
	pod.name = "Pod"
	var r := POD_RADIUS
	var body := MeshInstance3D.new()
	body.name = "pod_body"
	body.mesh = MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(r * 0.8, 0.0), Vector2(r, r * 0.35),
		Vector2(r, POD_LENGTH), Vector2(r * 0.86, POD_LENGTH + 0.004), Vector2(0.0, POD_LENGTH + 0.004)]), 16)
	body.material_override = CharacterLook.material("pod")
	pod.add_child(body)
	var cap := MeshInstance3D.new()
	cap.name = "pod_cap"
	cap.mesh = MeshKit.lathe(PackedVector2Array([Vector2(r * 0.7, 0.0), Vector2(r * 1.12, 0.0), Vector2(r * 1.12, 0.022),
		Vector2(r * 0.7, 0.026)]), 16, true)
	cap.material_override = team
	cap.position = Vector3(0.0, POD_LENGTH - 0.006, 0.0)
	pod.add_child(cap)
	for i in 3:  # paintballs seen through the plastic: a ring of team-coloured bumps near the cap
		var ball := MeshInstance3D.new()
		ball.name = "pod_ball"
		ball.mesh = MeshKit.rounded_box(Vector3.ONE * r * 0.36, 1.0, 6, 8)
		ball.material_override = team
		var a := TAU * i / 3.0
		ball.position = Vector3(cos(a) * r * 0.72, POD_LENGTH * 0.62 + 0.01 * i, sin(a) * r * 0.72)
		pod.add_child(ball)
	return pod


## Render layers and shadow casting of every piece (first person: the view-model layer, no shadow).
func set_view(layers: int, shadow: GeometryInstance3D.ShadowCastingSetting) -> void:
	_layers = layers
	_shadow = shadow
	_apply_view()


func _apply_view() -> void:
	for child in get_children():
		if child is GeometryInstance3D:
			(child as GeometryInstance3D).layers = _layers
			(child as GeometryInstance3D).cast_shadow = _shadow


func _build_body(tier: Dictionary, front: float) -> void:
	var team := _team
	var dark := CharacterLook.material("dark")
	_side("body", [Vector2(-0.12, 0.085), Vector2(front, BODY_BOTTOM), Vector2(front, 0.128), Vector2(front - 0.045, BODY_TOP),
		Vector2(-0.085, BODY_TOP), Vector2(-0.12, 0.135)], WIDTH, team)
	_side("grip", [Vector2(0.03, 0.085), Vector2(-0.035, 0.085), Vector2(-0.06, -0.07), Vector2(-0.045, -0.085), Vector2(0.005, -0.085),
		Vector2(0.015, -0.065)], 0.04, dark)
	_side("guard", [Vector2(0.03, 0.082), Vector2(0.03, 0.012), Vector2(0.088, 0.012), Vector2(0.1, 0.03), Vector2(0.1, 0.082),
		Vector2(0.089, 0.082), Vector2(0.089, 0.034), Vector2(0.08, 0.024), Vector2(0.041, 0.024), Vector2(0.041, 0.082)], 0.018, dark)
	_side("trigger_gold" if tier.get("gold_trigger", false) else "trigger", [Vector2(0.052, 0.08), Vector2(0.06, 0.08), Vector2(0.066, 0.045),
		Vector2(0.056, 0.04)], 0.012, CharacterLook.material("gold") if tier.get("gold_trigger", false) else dark)
	_piece("feed", MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.15), Vector2(0.018, 0.15), Vector2(0.018, 0.2), Vector2(0.0, 0.2)]), 12, true),
		dark, Vector3(0.0, 0.0, FEED_Z))
	for side: float in [-1.0, 1.0]:
		var x := side * (WIDTH * 0.5 + 0.001)
		for k in int(tier.get("stripes", 0)):
			_piece("stripe", MeshKit.rounded_box(Vector3(0.002, 0.034, 0.008), 0.4), CharacterLook.material("white"), Vector3(x, 0.119, -(0.015 + 0.03 * k)))
		if tier.get("vents", false):
			for k in 3:
				_piece("vent", MeshKit.rounded_box(Vector3(0.002, 0.008, 0.014), 0.4), CharacterLook.material("vent"), Vector3(x, 0.124, -(front - 0.075 - 0.022 * k)))
		if tier.get("strips", false):
			var length := front - 0.1
			_piece("strip", MeshKit.rounded_box(Vector3(0.0015, 0.004, length * 0.5), 0.5), CharacterLook.material("glow"), Vector3(x, 0.092, -(0.05 + length * 0.5)))
	if tier.get("rail", false):
		_side("rail", [Vector2(-0.075, BODY_TOP - 0.002), Vector2(0.065, BODY_TOP - 0.002), Vector2(0.065, BODY_TOP + 0.014), Vector2(0.055, BODY_TOP + 0.02),
			Vector2(-0.065, BODY_TOP + 0.02), Vector2(-0.075, BODY_TOP + 0.014)], 0.026, dark)
	if tier.get("shroud", false):
		_piece("shroud", MeshKit.rounded_box(Vector3(WIDTH * 0.5 + 0.006, 0.042, 0.03), 0.35), CharacterLook.material("metal"), Vector3(0.0, 0.119, -(front - 0.025)))
	if tier.get("fin", false):
		_side("fin", [Vector2(-0.12, 0.135), Vector2(-0.085, BODY_TOP), Vector2(-0.05, BODY_TOP), Vector2(-0.1, BODY_TOP + 0.04)], 0.01, CharacterLook.material("gold"))


func _build_hopper(s: float, electric: bool) -> void:
	if electric:
		var z := FEED_Z - 0.005
		_piece("hopper_electric", MeshKit.rounded_box(Vector3(0.07, 0.06, 0.108) * s, 0.42), CharacterLook.material("carbon"), Vector3(0.0, HOPPER_BASE + 0.055 * s, z))
		_piece("lid", MeshKit.rounded_box(Vector3(0.073, 0.024, 0.112) * s, 0.4), _team, Vector3(0.0, HOPPER_BASE + 0.108 * s, z))
		_piece("motor", MeshKit.rounded_box(Vector3(0.05, 0.03, 0.04) * s, 0.4), CharacterLook.material("dark"), Vector3(0.0, HOPPER_BASE + 0.012 * s, z + 0.07 * s))
		_piece("light", MeshKit.rounded_box(Vector3(0.05, 0.007, 0.006) * s, 0.5), CharacterLook.material("glow"), Vector3(0.0, HOPPER_BASE + 0.045 * s, z - 0.104 * s))
		for side: float in [-1.0, 1.0]:
			var bolt := _piece("bolt", MeshKit.prism(_scaled(MeshKit.bolt_outline(), 0.06 * s), 0.006), CharacterLook.material("gold"),
				Vector3(side * (0.07 * s + 0.002), HOPPER_BASE + 0.055 * s, z))
			bolt.rotation.y = side * PI * 0.5
		_hopper_top = Vector3(0.0, HOPPER_BASE + 0.132 * s, z)
	else:
		_hopper_top = Vector3(0.0, HOPPER_BASE + 0.124 * s, FEED_Z)
		_piece("hopper_bowl", MeshKit.rounded_box(Vector3(0.068, 0.055, 0.095) * s, 0.8), CharacterLook.material("mask"), Vector3(0.0, HOPPER_BASE + 0.05 * s, FEED_Z))
		_piece("lid", MeshKit.rounded_box(Vector3(0.071, 0.026, 0.099) * s, 0.5), _team, Vector3(0.0, HOPPER_BASE + 0.098 * s, FEED_Z))


func _build_tank(size: Vector2, air: bool) -> void:
	var length := size.x
	var r := size.y
	var valve := _piece("regulator" if air else "valve", MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.022, 0.0), Vector2(0.022, 0.03),
		Vector2(0.0, 0.03)]), 12, true), CharacterLook.material("metal" if air else "brass"), Vector3(0.0, TANK_Y, TANK_Z + 0.03))
	valve.rotation.x = -PI * 0.5
	var at := Vector3(0.0, TANK_Y, TANK_Z + 0.03 + length)
	var bottle := _piece("bottle_air" if air else "bottle_co2", MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(r * 0.7, 0.0), Vector2(r * 0.97, r * 0.25),
		Vector2(r, r * 0.6), Vector2(r, length - r * 0.9), Vector2(r * 0.75, length - r * 0.35), Vector2(r * 0.35, length - r * 0.05),
		Vector2(r * 0.3, length), Vector2(0.0, length)]), 16), CharacterLook.material("carbon" if air else "silver"), at)
	bottle.rotation.x = -PI * 0.5
	var band := _piece("tank_band", MeshKit.lathe(PackedVector2Array([Vector2(r * 0.99, length * 0.4), Vector2(r * 1.05, length * 0.42), Vector2(r * 1.05, length * 0.6),
		Vector2(r * 0.99, length * 0.62)]), 16, true), _team, at)
	band.rotation.x = -PI * 0.5
	if air:
		var gauge_at := Vector3(-0.022, TANK_Y, TANK_Z + 0.015)
		var body := _piece("gauge", MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.017, 0.0), Vector2(0.017, 0.012), Vector2(0.0, 0.012)]), 14, true),
			CharacterLook.material("metal"), gauge_at)
		body.rotation.z = PI * 0.5
		var face := _piece("gauge_face", MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.014, 0.0), Vector2(0.014, 0.002), Vector2(0.0, 0.002)]), 14, true),
			CharacterLook.material("gauge"), gauge_at + Vector3(-0.012, 0.0, 0.0))
		face.rotation.z = PI * 0.5
		var needle := _piece("needle", MeshKit.prism(PackedVector2Array([Vector2(-0.002, 0.0), Vector2(0.002, 0.0), Vector2(0.0, 0.011)]), 0.002),
			CharacterLook.material("dark"), gauge_at + Vector3(-0.0152, 0.0, 0.0))
		needle.rotation = Vector3(0.5, -PI * 0.5, 0.0)


func _build_barrel(barrel: Dictionary, front: float) -> void:
	var length := float(barrel.length)
	var at := Vector3(0.0, BORE_Y, -front)
	_tube("barrel", PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.021, 0.0), Vector2(0.021, 0.035), Vector2(0.016, 0.042), Vector2(0.016, length - 0.012),
		Vector2(0.018, length - 0.008), Vector2(0.018, length), Vector2(0.009, length), Vector2(0.009, length - 0.03), Vector2(0.0, length - 0.03)]),
		CharacterLook.material("dark"), at)
	if barrel.get("band", false):
		_tube("barrel_band", PackedVector2Array([Vector2(0.0215, 0.004), Vector2(0.0228, 0.007), Vector2(0.0228, 0.028), Vector2(0.0215, 0.031)]), _team, at)
	for k in int(barrel.get("rings", 0)):
		var y := length - 0.04 - k * 0.035
		_tube("port", PackedVector2Array([Vector2(0.0158, y - 0.006), Vector2(0.019, y - 0.004), Vector2(0.019, y + 0.004), Vector2(0.0158, y + 0.006)]),
			CharacterLook.material("metal"), at)
	if barrel.get("brake", false):
		_tube("brake", PackedVector2Array([Vector2(0.017, length - 0.055), Vector2(0.023, length - 0.05), Vector2(0.023, length - 0.006), Vector2(0.019, length - 0.002)]),
			CharacterLook.material("metal"), at)
	if barrel.get("glow", false):
		var y := length - 0.065
		_tube("glow_ring", PackedVector2Array([Vector2(0.0158, y - 0.005), Vector2(0.0205, y - 0.004), Vector2(0.0205, y + 0.004), Vector2(0.0158, y + 0.005)]),
			CharacterLook.material("glow"), at)
	_muzzle = at + Vector3(0.0, 0.0, -length)


## A lathed part along the barrel axis (+Y of the profile toward -Z).
func _tube(part: String, profile: PackedVector2Array, material: Material, at: Vector3) -> MeshInstance3D:
	var tube := _piece(part, MeshKit.lathe(profile, 14, true), material, at)
	tube.rotation.x = -PI * 0.5
	return tube


## An extruded side outline: points (distance ahead of the grip, height), `depth` across.
func _side(part: String, points: Array, depth: float, material: Material) -> MeshInstance3D:
	var outline := PackedVector2Array()
	for p: Vector2 in points:
		outline.append(p)
	var piece := _piece(part, MeshKit.prism(outline, depth), material, Vector3.ZERO)
	piece.rotation.y = PI * 0.5  # outline x -> -Z (forward), extrusion -> X
	return piece


func _piece(part: String, mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var piece := StickmanModel.add(self, mesh, material, at)
	piece.name = "%s_%d" % [part, _names.size()]
	_names.append("%s@%.3f,%.3f,%.3f" % [part, at.x, at.y, at.z])
	return piece


static func _scaled(points: PackedVector2Array, size: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points:
		out.append(p * size)
	return out
