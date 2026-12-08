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
## PBZ-058: aura tiers: the local player's own increases ("FANTASTIC!") and, from Super Strong Man!,
## every player's ("ANN: SUPER STRONG MAN!") as the most important lines (only the highest newly
## reached tier of one change), with their sounds; a subtle glow at the screen's edges in first person
## while the local player has an aura (never near the crosshair).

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
var _tier_lines: Array[Dictionary] = []  # PBZ-058: {text, sub, priority, sound} waiting for the next frame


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
	Auras.tier_changed.connect(_on_tier_changed)


## PBZ-058: an aura tier increase worth announcing here (own, or major for anyone).
func _on_tier_changed(user: String, tier: int, previous: int) -> void:
	if tier <= previous:
		return
	var title := Auras.tier_name(tier).to_upper()
	var major := Auras.is_global(tier)
	if user == Session.local_user_id():
		_tier_lines.append({text = title, sub = "", priority = 10 + tier, sound = &"aura_major" if major else &"aura_up"})
	elif major:
		_tier_lines.append({text = "%s: %s" % [FeedbackAnnouncer.name_of(user), title], sub = "", priority = 10 + tier, sound = &"aura_major"})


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
	for line: Dictionary in _tier_lines:
		announcer.push_line(str(line.text), str(line.sub), int(line.priority), now)
		sound = line.sound  # an aura tier outranks any hit sound of the frame
	_tier_lines.clear()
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
	_draw_aura_edges()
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


## PBZ-058: the first-person aura: soft bands at the screen's edges in the aura's colour, stronger
## with the tier and slowly pulsing; they fade to nothing within 7 % of the screen from each edge.
func _draw_aura_edges() -> void:
	var me := Session.local_user_id()
	var tier := Auras.tier_of(me) if me != "" else 0
	if tier <= 0:
		return
	var t := float(tier)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.001 * TAU * (0.5 + 0.15 * t))
	var skin: Variant = Groups.skin_color(me)
	var color := (skin as Color if skin is Color else Color(1, 1, 1)).lerp(AuraGlow.GOLD, clampf(t / 7.0, 0.0, 0.85))
	var outer := Color(color, (0.04 + 0.018 * t) * (0.75 + 0.25 * pulse))
	var inner := Color(color, 0.0)
	var band := minf(size.x, size.y) * 0.07
	var w := size.x
	var h := size.y
	for quad: Array in [[Vector2(0, 0), Vector2(w, 0), Vector2(w - band, band), Vector2(band, band)],
			[Vector2(0, h), Vector2(band, h - band), Vector2(w - band, h - band), Vector2(w, h)],
			[Vector2(0, 0), Vector2(band, band), Vector2(band, h - band), Vector2(0, h)],
			[Vector2(w, 0), Vector2(w, h), Vector2(w - band, h - band), Vector2(w - band, band)]]:
		var points := PackedVector2Array(quad)
		var colors := PackedColorArray()
		for p in points:
			var at_edge := p.x == 0.0 or p.y == 0.0 or p.x == w or p.y == h
			colors.append(outer if at_edge else inner)
		draw_polygon(points, colors)


## Four diagonal strokes from radius `inner` to `outer`, outlined.
func _ticks(c: Vector2, inner: float, outer: float, width: float, color: Color, alpha: float) -> void:
	for i in 4:
		var d := Vector2.from_angle(TAU / 8.0 + i * TAU / 4.0)
		_stroke(c + d * inner, c + d * outer, width, color, alpha)


func _stroke(a: Vector2, b: Vector2, width: float, color: Color, alpha: float) -> void:
	draw_line(a, b, Color(OUTLINE, OUTLINE.a * alpha), width + 2.0, true)
	draw_line(a, b, Color(color, alpha), width, true)
