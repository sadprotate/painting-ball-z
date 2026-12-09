class_name ChargePips
extends Control
## PBZ-130 (UI-04): a row of charge pips for the HUD (jumps, dodges): an available charge is a
## filled disc, a spent one a hollow ring, and the next one to come back fills like a clock face
## with its recovery progress. Count and shape carry the meaning; the colour (UIPalette) only
## tells the rows apart. Redraws only when its state changes.

const RADIUS := 7.0
const GAP := 6.0
const OUTLINE := 1.5

var color: Color = UIPalette.GOLD
var _total := 0
var _available := 0
var _progress := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


## `total` charges, `available` of them ready, `progress` (0–1) toward the next one.
func set_state(total: int, available: int, progress: float) -> void:
	total = clampi(total, 0, 16)
	available = clampi(available, 0, total)
	progress = clampf(progress, 0.0, 1.0) if available < total else 0.0
	if total == _total and available == _available and absf(progress - _progress) < 0.02:
		return
	_total = total
	_available = available
	_progress = progress
	custom_minimum_size = Vector2(maxf(0.0, total * (2.0 * RADIUS + GAP) - GAP) + 2.0 * OUTLINE, 2.0 * (RADIUS + OUTLINE))
	queue_redraw()


func available() -> int:
	return _available


func total() -> int:
	return _total


func _draw() -> void:
	var y := RADIUS + OUTLINE
	for i in _total:
		var c := Vector2(OUTLINE + RADIUS + i * (2.0 * RADIUS + GAP), y)
		draw_circle(c, RADIUS + OUTLINE, UIPalette.INK)
		if i < _available:
			draw_circle(c, RADIUS, color)
			continue
		draw_arc(c, RADIUS - 1.0, 0.0, TAU, 24, UIPalette.TEXT_DIM, 2.0, true)
		if i == _available and _progress > 0.0:
			var points := PackedVector2Array([c])
			var steps := maxi(2, ceili(24.0 * _progress))
			for s in steps + 1:
				var angle := -PI * 0.5 + TAU * _progress * float(s) / float(steps)
				points.append(c + Vector2(cos(angle), sin(angle)) * (RADIUS - 2.0))
			draw_colored_polygon(points, Color(color, 0.75))
