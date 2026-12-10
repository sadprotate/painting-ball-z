class_name PaintStripe
extends Control
## A slanted brush stroke with a ragged end and a thinner second stroke under it (PBZ-126,
## ART_DIRECTION.md §7: paint-themed accents and animated transitions). Under screen titles it
## paints itself in from the left when it appears; with `loop` it sweeps across continuously as a
## busy indicator (progress screen). Drawn with a few polygons: no texture, any width.

const HEIGHT := 10.0
const PAINT_IN_SEC := 0.4
const LOOP_SEC := 1.3

var color := UIPalette.GOLD
var accent := UIPalette.ORANGE
var loop := false
## 0..1: how much of the stroke is painted (animated by the paint-in).
var progress := 0.0:
	set(value):
		progress = clampf(value, 0.0, 1.0)
		queue_redraw()

var _phase := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(96, HEIGHT + 5.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	set_process(loop)
	if loop:
		progress = 1.0
	else:
		create_tween().tween_property(self, "progress", 1.0, PAINT_IN_SEC).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_phase = fmod(_phase + delta / LOOP_SEC, 1.0)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	if loop:
		# A stroke a third of the width long travelling left to right, entering and leaving.
		var length := w * 0.34
		var head := lerpf(0.0, w + length, _phase)
		_stroke(maxf(0.0, head - length), minf(w, head), 0.0, HEIGHT, color)
		_stroke(maxf(0.0, head - length * 1.6), minf(w, head - length * 0.7), HEIGHT * 0.75, HEIGHT * 0.45, accent)
		return
	var end := w * progress
	_stroke(0.0, end, 0.0, HEIGHT, color)
	_stroke(HEIGHT * 0.8, end * 0.62, HEIGHT * 0.78, HEIGHT * 0.42, accent)
	if progress >= 1.0 and w > 60.0:
		# Two drops flicked off the end of the stroke.
		draw_circle(Vector2(end - HEIGHT * 0.2, HEIGHT * 1.15), HEIGHT * 0.22, color)
		draw_circle(Vector2(end + HEIGHT * 0.5, HEIGHT * 0.35), HEIGHT * 0.16, accent)


## Slanted stroke from x0 to x1 at height y with thickness h: the left end cut along the slant, the
## right end ragged like a brush lifting off.
func _stroke(x0: float, x1: float, y: float, h: float, c: Color) -> void:
	if x1 - x0 < h * 1.6:
		return
	var slant := h * 0.6
	var points := PackedVector2Array([
		Vector2(x0 + slant, y), Vector2(x1, y), Vector2(x1 - h * 0.3, y + h * 0.36),
		Vector2(x1 + h * 0.15, y + h * 0.62), Vector2(x1 - slant, y + h), Vector2(x0, y + h)])
	draw_colored_polygon(points, c)
