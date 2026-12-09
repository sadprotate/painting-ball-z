class_name AuraLook
extends RefCounted
## PBZ-132 (GAME.md §5, ART_DIRECTION.md §10, concept_art/Power-up.png; presentation.md "Power
## auras"): how each aura tier looks, one stage per BalanceIds.AuraTier, each more spectacular than
## the last:
##   0 Normal: nothing;
##   1 Impressive!: light-blue sparkles at the feet and a faint glow, no flames;
##   2 Fantastic!: cyan flames;
##   3 Majestic!: taller violet flames, an energy swirl;
##   4 Unstoppable!: gold flames that pulse hard, two swirls;
##   5 Super Strong Man!: large gold flames, lifted rocks;
##   6 Super Strong Man 3!: a pink-orange storm with lightning and rocks;
##   7 Super God Man!: the largest rainbow aura with a halo, lightning, rocks and three swirls.
## Fields: outer/inner colours (flames, swirls, sparks; the inner one is the bright rim), flame
## (height as a share of the character's height; 0 = none), width (m across), intensity, speed,
## pulse, rainbow, sparks (particles at the High effects level), glow (ground disc radius, m),
## swirls, rocks, lightning (bolts per second), halo. The character itself is never recoloured:
## team colours stay readable under every stage. Purely cosmetic: nothing gameplay reads this.

const STAGES: Array[Dictionary] = [
	{},
	{outer = Color("8fd8ff"), inner = Color("ffffff"), flame = 0.0, width = 1.0, intensity = 0.0, speed = 1.0, pulse = 0.0, rainbow = 0.0,
		sparks = 10, glow = 0.6, swirls = 0, rocks = 0, lightning = 0.0, halo = false},
	{outer = Color("2fc8ff"), inner = Color("e6fbff"), flame = 1.15, width = 1.0, intensity = 0.7, speed = 1.0, pulse = 0.0, rainbow = 0.0,
		sparks = 16, glow = 0.7, swirls = 0, rocks = 0, lightning = 0.0, halo = false},
	{outer = Color("a64dff"), inner = Color("f2dcff"), flame = 1.3, width = 1.1, intensity = 0.85, speed = 1.15, pulse = 0.2, rainbow = 0.0,
		sparks = 20, glow = 0.8, swirls = 1, rocks = 0, lightning = 0.0, halo = false},
	{outer = Color("ffb80f"), inner = Color("fff4b8"), flame = 1.45, width = 1.2, intensity = 0.95, speed = 1.3, pulse = 0.8, rainbow = 0.0,
		sparks = 26, glow = 0.9, swirls = 2, rocks = 0, lightning = 0.0, halo = false},
	{outer = Color("ffc21a"), inner = Color("fffbe6"), flame = 1.7, width = 1.4, intensity = 1.0, speed = 1.5, pulse = 0.5, rainbow = 0.0,
		sparks = 32, glow = 1.05, swirls = 2, rocks = 8, lightning = 0.0, halo = false},
	{outer = Color("ff3d9a"), inner = Color("ffb347"), flame = 1.85, width = 1.5, intensity = 1.0, speed = 1.7, pulse = 0.5, rainbow = 0.0,
		sparks = 40, glow = 1.15, swirls = 2, rocks = 10, lightning = 3.0, halo = false},
	{outer = Color("7a5cff"), inner = Color("ffffff"), flame = 2.05, width = 1.65, intensity = 1.0, speed = 1.8, pulse = 0.4, rainbow = 1.0,
		sparks = 48, glow = 1.3, swirls = 3, rocks = 12, lightning = 2.0, halo = true},
]
const ROCK_COLOR := Color("6b5d52")
const HALO_COLOR := Color("fff1b0")

static var _flames: Dictionary = {}  # tier -> ShaderMaterial (shared by every aura of the tier)
static var _rings: Dictionary = {}  # [tier, mode] -> ShaderMaterial


## The stage of `tier` (clamped; {} for Normal).
static func stage(tier: int) -> Dictionary:
	return STAGES[clampi(tier, 0, STAGES.size() - 1)]


## The first-person edge colour of `tier` at time `sec` (the rainbow stage cycles its hue).
static func edge_color(tier: int, sec: float) -> Color:
	var s := stage(tier)
	if s.is_empty():
		return Color(1, 1, 1, 0)
	if float(s.rainbow) > 0.0:
		return Color.from_hsv(fmod(sec * 0.25, 1.0), 0.6, 1.0)
	return s.outer


static func flame_material(tier: int) -> ShaderMaterial:
	if not _flames.has(tier):
		var s := stage(tier)
		var m := ShaderMaterial.new()
		m.shader = preload("res://game/player/aura_flame.gdshader")
		m.set_shader_parameter("color_outer", s.outer)
		m.set_shader_parameter("color_inner", s.inner)
		m.set_shader_parameter("intensity", s.intensity)
		m.set_shader_parameter("speed", s.speed)
		m.set_shader_parameter("tongues", 7.0 + 2.0 * floorf(tier / 2.0))
		m.set_shader_parameter("pulse", s.pulse)
		m.set_shader_parameter("rainbow", s.rainbow)
		_flames[tier] = m
	return _flames[tier]


## mode 0: the glow disc at the feet; mode 1: an energy swirl.
static func ring_material(tier: int, mode: int) -> ShaderMaterial:
	var key := tier * 2 + mode
	if not _rings.has(key):
		var s := stage(tier)
		var m := ShaderMaterial.new()
		m.shader = preload("res://game/player/aura_ring.gdshader")
		m.set_shader_parameter("color_outer", s.outer)
		m.set_shader_parameter("color_inner", s.inner)
		m.set_shader_parameter("intensity", 0.55 + 0.06 * tier if mode == 0 else 0.9)
		m.set_shader_parameter("mode", mode)
		m.set_shader_parameter("arcs", 2.0 + float(tier % 2))
		m.set_shader_parameter("spin", 0.8 + 0.15 * tier)
		m.set_shader_parameter("rainbow", s.rainbow)
		_rings[key] = m
	return _rings[key]


## The particle, rock and lightning budget of `tier` at the effects `budget` (GraphicsSettings.effects()).
static func budget_for(tier: int, budget: Dictionary) -> Dictionary:
	var s := stage(tier)
	if s.is_empty():
		return {sparks = 0, rocks = 0, lightning = 0.0}
	return {sparks = roundi(int(s.sparks) * float(budget.get("particles", 1.0))), rocks = roundi(int(s.rocks) * float(budget.get("rocks", 1.0))),
		lightning = float(s.lightning) * float(budget.get("lightning", 1.0))}
