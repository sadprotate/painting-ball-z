class_name VaporOverlay
extends Control
## PBZ-136 (GAME.md §7 "CO2 vapor", EQ-08, UI-08; equipment.md "Propellant"): the local player's own
## CO2 vapour in first person, drawn over the view on the marker's side (lower right): a cel cloud of
## overlapping lobes, each with a soft shaded underside, a darker rim and a light top, rolling
## slowly upward. Its opacity and size follow the pooled vapour intensity
## (PlayerCharacter.vapor_intensity: one puff fades within co2_puff_seconds, rapid fire pools up
## to co2_cloud_max), so rapid CO2 fire obscures more of the view; compressed air never draws it.
## The lobes never reach the crosshair (CLEAR_SHARE around the centre stays free). Presentation
## only: the aim, shots and every authoritative value never read it. Mouse ignored.

## The cloud's centre (share of the view) and its largest lobe radius at full intensity (share of
## the view's height); the lobes' count and the free radius kept around the crosshair (share of the
## height).
const CENTRE := Vector2(0.76, 0.8)
const MAX_RADIUS := 0.36
const LOBES := 9
const CLEAR_SHARE := 0.1
const MAX_ALPHA := 0.85
const FILL := Color(0.95, 0.97, 1.0)
const SHADE := Color(0.74, 0.8, 0.9)
const RIM := Color(0.45, 0.52, 0.65)

var intensity := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_intensity(value: float) -> void:
	if not is_equal_approx(value, intensity):
		intensity = value
		queue_redraw()


func _process(_delta: float) -> void:
	if intensity > 0.001:
		queue_redraw()  # the lobes roll while the cloud lasts


func _draw() -> void:
	var lobes := cloud_lobes(size, intensity, Time.get_ticks_msec() * 0.001)
	for lobe: Array in lobes:  # rims and shaded undersides first, then the light tops
		var c: Vector2 = lobe[0]
		var r: float = lobe[1]
		var a: float = lobe[2]
		draw_circle(c, r * 1.04, Color(RIM, a * 0.35))
		draw_circle(c + Vector2(0, r * 0.12), r, Color(SHADE, a))
	for lobe: Array in lobes:
		var c: Vector2 = lobe[0]
		var r: float = lobe[1]
		var a: float = lobe[2]
		draw_circle(c - Vector2(r * 0.08, r * 0.12), r * 0.82, Color(FILL, a))


## The cloud's lobes on a `view` sized screen at `amount` (vapour intensity 0..1) and time `sec`:
## [centre, radius, alpha] each; empty without vapour. Larger and more opaque with the amount, rolling
## upward with time; each lobe ends at least CLEAR_SHARE of the height short of the crosshair.
static func cloud_lobes(view: Vector2, amount: float, sec: float) -> Array:
	var out := []
	var k := clampf(amount, 0.0, 1.0)
	if k <= 0.001 or view.x <= 0.0 or view.y <= 0.0:
		return out
	var centre := view * CENTRE
	var cross := view * 0.5
	var reach := view.y * MAX_RADIUS * lerpf(0.55, 1.0, k)
	for i in LOBES:
		var t := float(i) / LOBES
		var angle := TAU * fmod(t * 1.618 + 0.13, 1.0)
		var roll := fmod(sec * 0.35 + t, 1.0)  # each lobe rises and swells, then starts again low
		var at := centre + Vector2(cos(angle), sin(angle) * 0.6) * reach * (0.25 + 0.45 * t) + Vector2(0.0, -reach * 0.3 * roll)
		var r := reach * lerpf(0.42, 0.62, fmod(t * 2.39, 1.0)) * lerpf(0.85, 1.1, roll)
		# Keep the crosshair clear: shrink a lobe that would come too close.
		var room := at.distance_to(cross) - view.y * CLEAR_SHARE
		r = minf(r, maxf(0.0, room))
		if r < 2.0:
			continue
		var alpha := MAX_ALPHA * k * 0.55 * (1.0 - 0.5 * roll * roll)
		out.append([at, r, alpha])
	return out
