class_name HitFeedbackView
extends Control
## PBZ-057 (GAME.md §15, UI-05; combat.md "Feedback stream", settings_ui.md "Match HUD"): the local
## player's placeholder hit feedback until the arcade HUD (PBZ-148) and the audio production:
## hitmarkers around the crosshair that differ in shape as well as colour (body: short white ticks;
## headshot: longer gold ticks with cardinal marks; kill: long red strokes in a ring; ring-out:
## orange strokes in a dashed ring; removal: cyan strokes in a square), a "+N" pop-up beside it, the
## consecutive-hit counter under it ("Chain 3/5 · Heads 1/3 · Bob") while a chain lives, and the
## announcement line in the upper third ("DOUBLE HIT", "HEADSHOT KILL", "RING OUT + REVENGE" with the
## other player's name). One sound per frame, the strongest event's (Audio, Effects bus). State and
## aggregation: FeedbackAnnouncer; input: CombatFeedback.feedback.

const BODY_COLOR := Color(1.0, 1.0, 1.0)
const HEAD_COLOR := Color(1.0, 0.82, 0.2)
const KILL_COLOR := Color(1.0, 0.25, 0.2)
const RING_OUT_COLOR := Color(1.0, 0.55, 0.15)
const REMOVAL_COLOR := Color(0.35, 0.9, 1.0)
const OUTLINE := Color(0, 0, 0, 0.6)

var announcer := FeedbackAnnouncer.new()
var _pending: Array[Dictionary] = []
var _title: Label
var _sub: Label
var _chain: Label
var _points: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _label(&"TitleLabel", Vector2(0, -190))
	_sub = _label(&"HudLabel", Vector2(0, -150))
	_chain = _label(&"HudLabel", Vector2(0, 56))
	_points = _label(&"HudLabel", Vector2(64, -14))
	_points.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	CombatFeedback.feedback.connect(func(entry: Dictionary) -> void: _pending.append(entry))
	MatchArena.arena_replaced.connect(func(_arena: int) -> void: announcer.reset())
	Session.host_changed.connect(func(_user_id: String) -> void: announcer.reset())


func _label(variation: StringName, offset: Vector2) -> Label:
	var label := UIKit.label("", variation)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.position += offset
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	var sound := &""
	var strongest := -1
	for entry: Dictionary in _pending:
		var id := announcer.push(entry, now)
		var tier := int(FeedbackAnnouncer.marker_of(int(entry.type), int(entry.flags)))
		if id != &"" and tier > strongest:
			strongest = tier
			sound = id
	_pending.clear()
	if sound != &"":
		Audio.play(sound, "Effects")
	if not MatchPhases.controls_live() and announcer.chain_hits > 0:
		announcer.chain_hits = 0  # the round ended: no live chain
		announcer.chain_heads = 0
	announcer.update(now)
	_title.text = announcer.text()
	_sub.text = announcer.subtitle
	_points.text = "+%d" % announcer.points if announcer.points > 0 else ""
	_chain.text = chain_text()
	queue_redraw()


## "Chain 3/5 · Heads 1/3 · Bob" while the local player's chain lives, "" otherwise.
func chain_text() -> String:
	if announcer.chain_hits <= 0:
		return ""
	var b := Balance.active()
	var who := FeedbackAnnouncer.name_of(announcer.chain_target)
	return "Chain %d/%d · Heads %d/%d%s" % [announcer.chain_hits, b.hits_to_eliminate, announcer.chain_heads, b.headshots_to_eliminate,
		(" · " + who) if who != "" else ""]


func _draw() -> void:
	var left := announcer.marker_left(Time.get_ticks_msec())
	if left <= 0.0:
		return
	var c := size * 0.5
	var alpha := clampf(0.35 + left, 0.0, 1.0)
	match announcer.marker:
		FeedbackAnnouncer.Marker.BODY:
			_ticks(c, 7.0, 13.0, 2.0, BODY_COLOR, alpha)
		FeedbackAnnouncer.Marker.HEAD:
			_ticks(c, 7.0, 17.0, 2.5, HEAD_COLOR, alpha)
			for i in 4:
				var d := Vector2.from_angle(i * TAU / 4.0)
				_stroke(c + d * 20.0, c + d * 25.0, 2.5, HEAD_COLOR, alpha)
		FeedbackAnnouncer.Marker.KILL:
			_ticks(c, 6.0, 21.0, 3.5, KILL_COLOR, alpha)
			draw_arc(c, 25.0, 0.0, TAU, 32, Color(OUTLINE, OUTLINE.a * alpha), 5.0, true)
			draw_arc(c, 25.0, 0.0, TAU, 32, Color(KILL_COLOR, alpha), 2.5, true)
		FeedbackAnnouncer.Marker.RING_OUT:
			_ticks(c, 6.0, 21.0, 3.5, RING_OUT_COLOR, alpha)
			for i in 8:
				var a := i * TAU / 8.0
				draw_arc(c, 25.0, a, a + TAU / 16.0, 6, Color(RING_OUT_COLOR, alpha), 3.0, true)
		FeedbackAnnouncer.Marker.REMOVAL:
			_ticks(c, 7.0, 15.0, 2.5, REMOVAL_COLOR, alpha)
			draw_rect(Rect2(c - Vector2(20, 20), Vector2(40, 40)), Color(REMOVAL_COLOR, alpha), false, 2.5)


## Four diagonal strokes from radius `inner` to `outer`, outlined.
func _ticks(c: Vector2, inner: float, outer: float, width: float, color: Color, alpha: float) -> void:
	for i in 4:
		var d := Vector2.from_angle(TAU / 8.0 + i * TAU / 4.0)
		_stroke(c + d * inner, c + d * outer, width, color, alpha)


func _stroke(a: Vector2, b: Vector2, width: float, color: Color, alpha: float) -> void:
	draw_line(a, b, Color(OUTLINE, OUTLINE.a * alpha), width + 2.0, true)
	draw_line(a, b, Color(color, alpha), width, true)
