class_name AuraGlow
extends Node3D
## PBZ-058 (GAME.md §5, BALANCE.md §8; match.md "Power aura and bounty"): the placeholder world aura
## around another player's character until the aura effects of PBZ-132. Additive and unshaded, so the
## team colours under it stay readable: a soft shell in the player's colour drifting to gold with the
## tier, larger, brighter and pulsing faster at each tier; from Super Strong Man! a second outer
## shell; from Super Strong Man 3! brief bright flickers (lightning); at Super God Man! a white core
## glow. No collision, no shadow, nothing gameplay reads.

const BASE_RADIUS := 0.5
const RADIUS_PER_TIER := 0.06
const GOLD := Color(1.0, 0.85, 0.3)

var tier := 0
var base_color := Color(1, 1, 1)
var _shells: Array[MeshInstance3D] = []
var _materials: Array[StandardMaterial3D] = []
var _time := 0.0
var _flash := 0.0
var _rng := RandomNumberGenerator.new()


func setup(new_tier: int, color: Color, height: float) -> void:
	tier = new_tier
	base_color = color
	for shell in _shells:
		shell.queue_free()
	_shells.clear()
	_materials.clear()
	var layers := 1 + (1 if tier >= BalanceIds.AuraTier.SUPER_STRONG_MAN else 0) + (1 if tier >= BalanceIds.AuraTier.SUPER_GOD_MAN else 0)
	for i in layers:
		var radius := BASE_RADIUS + RADIUS_PER_TIER * tier + 0.18 * i
		if i == 2:
			radius = BASE_RADIUS * 0.75  # the white core
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = height + radius
		mesh.radial_segments = 24
		mesh.rings = 12
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.cull_mode = BaseMaterial3D.CULL_FRONT if i < 2 else BaseMaterial3D.CULL_BACK
		material.no_depth_test = false
		mesh.material = material
		var shell := MeshInstance3D.new()
		shell.name = "AuraShell%d" % i
		shell.mesh = mesh
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.position.y = height * 0.5
		add_child(shell)
		_shells.append(shell)
		_materials.append(material)
	_process(0.0)


func _process(delta: float) -> void:
	_time += delta
	var t := float(tier)
	var color := base_color.lerp(GOLD, clampf(t / 7.0, 0.0, 0.85))
	var pulse := 0.5 + 0.5 * sin(_time * TAU * (0.6 + 0.25 * t))
	if tier >= BalanceIds.AuraTier.SUPER_STRONG_MAN_3:
		_flash = maxf(0.0, _flash - delta * 6.0)
		if _rng.randf() < delta * (1.5 + t * 0.3):
			_flash = 1.0  # a lightning flicker
	for i in _materials.size():
		var alpha := (0.05 + 0.025 * t) * (0.7 + 0.3 * pulse) + 0.25 * _flash
		if i == 1:
			alpha *= 0.6
		var c := color if i < 2 else Color(1, 1, 1)
		_materials[i].albedo_color = Color(c, clampf(alpha, 0.0, 0.6))
