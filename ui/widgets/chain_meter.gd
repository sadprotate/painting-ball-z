class_name ChainMeter
extends Control
## PBZ-131 (GAME.md §3 and §14, UI-05): the consecutive-accuracy chain under the crosshair as
## shapes: one slanted cell per hit of the elimination chain (BalanceConfig hits_to_eliminate) and
## one diamond per headshot of the headshot chain (headshots_to_eliminate). A filled cell is a hit
## landed, an empty one a hit still needed; the cell that just filled pops. Count and shape carry
## the meaning (the caption under it repeats the numbers); colours come from UIPalette.

const CELL := Vector2(14, 12)
const SLANT := 4.0
const GAP := 4.0
const DIAMOND := 7.0
const GROUP_GAP := 14.0
const POP_SEC := 0.16

var _hits := 0
var _hits_needed := 0
var _heads := 0
var _heads_needed := 0
var _pop_cell := -1  # 0.. hits cells, then head diamonds
var _pop_left := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## The chain now: `hits` of `hits_needed`, `heads` of `heads_needed`. A rise pops the new cell.
func set_chain(hits: int, hits_needed: int, heads: int, heads_needed: int) -> void:
	hits_needed = clampi(hits_needed, 0, 12)
	heads_needed = clampi(heads_needed, 0, 12)
	hits = clampi(hits, 0, hits_needed)
	heads = clampi(heads, 0, heads_needed)
	if hits == _hits and heads == _heads and hits_needed == _hits_needed and heads_needed == _heads_needed:
		return
	if heads > _heads and heads_needed == _heads_needed:
		_pop(hits_needed + heads - 1)
	elif hits > _hits and hits_needed == _hits_needed:
		_pop(hits - 1)
	_hits = hits
	_hits_needed = hits_needed
	_heads = heads
	_heads_needed = heads_needed
	var width := hits_needed * (CELL.x + GAP) + SLANT + (GROUP_GAP + heads_needed * (2.0 * DIAMOND + GAP) if heads_needed > 0 else 0.0)
	custom_minimum_size = Vector2(width, maxf(CELL.y, 2.0 * DIAMOND) + 4.0)
	queue_redraw()


func hits() -> int:
	return _hits


func heads() -> int:
	return _heads


func popping() -> bool:
	return _pop_left > 0.0


func _pop(cell: int) -> void:
	_pop_cell = cell
	_pop_left = POP_SEC
	set_process(true)


func _process(delta: float) -> void:
	_pop_left = maxf(0.0, _pop_left - delta)
	if _pop_left <= 0.0:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	var mid := size.y * 0.5
	var x := 0.0
	for i in _hits_needed:
		var grow := _grow(i)
		var h := CELL.y * grow
		var w := CELL.x * grow
		var left := x + (CELL.x - w) * 0.5
		var points := PackedVector2Array([Vector2(left + SLANT, mid - h * 0.5), Vector2(left + SLANT + w, mid - h * 0.5),
			Vector2(left + w, mid + h * 0.5), Vector2(left, mid + h * 0.5)])
		_shape(points, i < _hits, UIPalette.HIT_BODY)
		x += CELL.x + GAP
	if _heads_needed <= 0:
		return
	x += SLANT + GROUP_GAP - GAP
	for i in _heads_needed:
		var r := DIAMOND * _grow(_hits_needed + i)
		var c := Vector2(x + DIAMOND, mid)
		var points := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
		_shape(points, i < _heads, UIPalette.HIT_HEAD)
		x += 2.0 * DIAMOND + GAP


func _grow(cell: int) -> float:
	return 1.0 + 0.45 * (_pop_left / POP_SEC) if cell == _pop_cell and _pop_left > 0.0 else 1.0


## A filled shape in `color`, or an empty slot, both outlined in ink.
func _shape(points: PackedVector2Array, filled: bool, color: Color) -> void:
	var closed := points.duplicate()
	closed.append(points[0])
	if filled:
		draw_colored_polygon(points, color)
	else:
		draw_colored_polygon(points, Color(UIPalette.INK, 0.55))
	draw_polyline(closed, UIPalette.INK, 2.0, true)
	if not filled:
		draw_polyline(closed, Color(color, 0.55), 1.0, true)
