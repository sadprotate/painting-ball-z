class_name HitFeedbackView
extends Control
## PBZ-057 (GAME.md §15, UI-05; combat.md "Feedback stream", presentation.md "Combat feedback"): the
## local player's hit feedback. State and aggregation: FeedbackAnnouncer; input:
## CombatFeedback.feedback. One sound per frame, the strongest event's (Audio, Effects bus).
## PBZ-058: aura tiers: the local player's own increases ("FANTASTIC!") and, from Super Strong Man!,
## every player's ("ANN: SUPER STRONG MAN!") as the most important lines (only the highest newly
## reached tier of one change), with their sounds; a subtle glow at the screen's edges in first person
## while the local player has an aura (never near the crosshair); PBZ-132: in the stage's colour
## with a flare at a tier increase and sparkles inside the side bands.
## PBZ-149: the announcer's voice (`voice`, AnnouncerVoice) says the calls of the same events
## (FeedbackAnnouncer.calls_of, tier_call): the local player's own, and aura calls from Super Strong
## Man! for anyone, like the banner. Another player's rise to an ordinary tier is heard where that
## player is instead (`aura_transform`: a flare of air and a chime, beside AuraEffect's flare;
## announced increases only, so a restore stays silent).
## PBZ-131 (UI-05): the arcade presentation:
##   - hitmarkers that differ in shape as well as colour (UIPalette HIT_*): body short white ticks;
##     headshot longer gold ticks with cardinal marks; kill long red strokes in a ring with a burst of
##     rays; ring-out orange strokes in a dashed ring with a burst; removal cyan strokes in a square.
##     Each one punches in (larger for MARKER_PUNCH_MS) and fades;
##   - the announcement as a banner in the upper third: the line in the display face in its kind's
##     colour (Announce* theme variations), a paint stroke under it, the other player's name under
##     that; a new line punches in, a repeat ("HEADSHOT x3") pulses; a long line shrinks to stay
##     between the side plates (SIDE_CLEARANCE); the banner waits while the respawn countdown shows
##     (the announcer keeps time, so a line that outlasts the countdown appears after it);
##   - the points pop-up ("+7") beside the crosshair rises and fades with its window;
##   - the consecutive-accuracy chain under the crosshair as a ChainMeter (a cell per hit, a diamond
##     per headshot) with the numbers and the target's name under it; like the crosshair it hides
##     while a menu, dialog or the chat owns the input (set_aim_aids, MatchHud).
## Nothing here is sent or recovered: it only presents the host's feedback entries.

## PBZ-149: another player's ordinary tier transformation, heard where that player is.
const TRANSFORM_SOUND := &"aura_transform"
const TRANSFORM_DB := -3.0
const BODY_COLOR := UIPalette.HIT_BODY
const HEAD_COLOR := UIPalette.HIT_HEAD
const KILL_COLOR := UIPalette.HIT_KILL
const RING_OUT_COLOR := UIPalette.HIT_RING_OUT
const REMOVAL_COLOR := UIPalette.HIT_REMOVAL
const OUTLINE := Color(UIPalette.INK, 0.6)
## Banner centre above the crosshair (px); chain meter top below it; points beside it.
const BANNER_Y := -175.0
const CHAIN_Y := 40.0
const POINTS_OFFSET := Vector2(40, -14)
const POINTS_RISE := 18.0
const PUNCH_SCALE := 1.35
const REPEAT_SCALE := 1.15
const PUNCH_SEC := 0.18
const MARKER_PUNCH_MS := 90.0
const MARKER_PUNCH := 0.4
const BURST_RAYS := 8
const STRIPE_WIDTH := 260.0
## PBZ-058/132: the first-person aura bands' depth (share of the shorter side) and the flare of a
## tier increase.
const EDGE_SHARE := 0.07
const EDGE_BURST_SEC := 0.6
## PBZ-134 (GAME.md §13 "fast speed lines"): the local player's speed (m/s) where the first-person
## speed lines start (MovementEffects.FAST_SPEED) and reach full strength; the share of the screen's
## half-size (an ellipse around the crosshair) they never enter; how often they are redrawn (per s).
const SPEED_LINES_FROM := 13.0
const SPEED_LINES_FULL := 26.0
const SPEED_LINES_CLEAR := 0.62
const SPEED_LINES_HZ := 20.0
## Room left free on each side of the banner for HudStatus's plates (their width and margins).
const SIDE_CLEARANCE := 250.0
const MIN_TITLE_SIZE := 24
## Announcement kind → [label theme variation, stroke colour, accent colour].
const KINDS := {
	&"hit": [&"Announce", UIPalette.HIT_BODY, UIPalette.BLUE_EDGE],
	&"head": [&"AnnounceHead", UIPalette.HIT_HEAD, UIPalette.ORANGE],
	&"kill": [&"AnnounceKill", UIPalette.HIT_KILL, UIPalette.GOLD],
	&"ring_out": [&"AnnounceRingOut", UIPalette.HIT_RING_OUT, UIPalette.GOLD],
	&"removal": [&"AnnounceRemoval", UIPalette.HIT_REMOVAL, UIPalette.BLUE_EDGE],
	&"aura": [&"AnnounceAura", UIPalette.GOLD_LIGHT, UIPalette.ORANGE],
}

var announcer := FeedbackAnnouncer.new()
var _pending: Array[Dictionary] = []
var _banner: VBoxContainer
var _title: Label
var _stripe: PaintStripe
var _sub: Label
var _chain_box: VBoxContainer
var _meter: ChainMeter
var _chain: Label
var _points: Label
var _tier_lines: Array[Dictionary] = []  # PBZ-058: {text, sub, priority, sound, call} waiting for the next frame
## PBZ-149: the announcer's voice (MatchHud's phase calls use it too).
var voice: AnnouncerVoice
## PBZ-149: where the last other players' tier transformations were heard (tests).
var transforms: Array[Vector3] = []
var _shown := ""  # the announcement on the banner, for the punch
var _shown_repeats := 1
var _aim_aids := true
var _edge_burst_until := 0.0  # PBZ-132: seconds (ticks) when the own tier-up flare ends
var _punch: Tween
var _speed_strength := 0.0  # PBZ-134: smoothed 0..1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner = UIKit.vbox(0)
	_banner.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _label(&"Announce")
	_banner.add_child(_title)
	_stripe = PaintStripe.new()
	_stripe.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stripe.custom_minimum_size.x = STRIPE_WIDTH
	_banner.add_child(_stripe)
	_sub = _label(&"HudValue")
	_banner.add_child(_sub)
	_banner.visible = false
	add_child(_banner)
	_chain_box = UIKit.vbox(2)
	_chain_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_chain_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter = ChainMeter.new()
	_meter.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_chain_box.add_child(_meter)
	_chain = _label(&"HudCaption")
	_chain_box.add_child(_chain)
	_chain_box.visible = false
	add_child(_chain_box)
	_points = _label(&"PointsLabel")
	_points.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(_points)
	voice = AnnouncerVoice.new()
	voice.name = "AnnouncerVoice"
	add_child(voice)
	CombatFeedback.feedback.connect(func(entry: Dictionary) -> void: _pending.append(entry))
	MatchArena.arena_replaced.connect(func(_arena: int) -> void:
		announcer.reset()
		voice.reset())
	Session.host_changed.connect(func(_user_id: String) -> void:
		announcer.reset()
		voice.reset())
	Auras.tier_changed.connect(_on_tier_changed)


## PBZ-058: an aura tier increase worth announcing here (own, or major for anyone).
func _on_tier_changed(user: String, tier: int, previous: int) -> void:
	if tier <= previous:
		return
	var title := Auras.tier_name(tier).to_upper()
	var major := Auras.is_global(tier)
	if user == Session.local_user_id():
		_edge_burst_until = Time.get_ticks_msec() * 0.001 + EDGE_BURST_SEC  # PBZ-132: the edges flare
		_tier_lines.append({text = title, sub = "", priority = 10 + tier, sound = &"aura_major" if major else &"aura_up",
			call = FeedbackAnnouncer.tier_call(tier)})
	elif major:
		_tier_lines.append({text = "%s: %s" % [FeedbackAnnouncer.name_of(user), title], sub = "", priority = 10 + tier, sound = &"aura_major",
			call = FeedbackAnnouncer.tier_call(tier)})
	else:
		var body := WorldSync.players.get(user) as PlayerCharacter
		if body != null and is_instance_valid(body) and body.is_inside_tree() and not body.respawning:
			var at := body.global_position + Vector3.UP
			Audio.play_at(TRANSFORM_SOUND, at, TRANSFORM_DB, 1.0, &"effect")
			transforms.append(at)
			if transforms.size() > 8:
				transforms.pop_front()


func _label(variation: StringName) -> Label:
	var label := UIKit.label("", variation)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	var sound := &""
	var strongest := -1
	for entry: Dictionary in _pending:
		var id := announcer.push(entry, now)
		var tier := int(FeedbackAnnouncer.marker_of(int(entry.type), int(entry.flags)))
		if id != &"" and tier > strongest:
			strongest = tier
			sound = id
		for call: Dictionary in FeedbackAnnouncer.calls_of(entry):
			voice.say(call.id, int(call.priority), now)
	_pending.clear()
	for line: Dictionary in _tier_lines:
		announcer.push_line(str(line.text), str(line.sub), int(line.priority), now)
		sound = line.sound  # an aura tier outranks any hit sound of the frame
		voice.say(line.call, int(line.priority), now)
	_tier_lines.clear()
	if sound != &"":
		Audio.play(sound, "Effects")
	if not MatchPhases.controls_live() and announcer.chain_hits > 0:
		announcer.chain_hits = 0  # the round ended: no live chain
		announcer.chain_heads = 0
	announcer.update(now)
	_show_banner()
	_show_points(now)
	_show_chain()
	var me := WorldSync.local_player()
	var speed := me.velocity.length() if me != null and me.is_first_person() and not me.respawning else 0.0
	var goal := clampf((speed - SPEED_LINES_FROM) / (SPEED_LINES_FULL - SPEED_LINES_FROM), 0.0, 1.0)
	_speed_strength = move_toward(_speed_strength, goal, delta * 4.0)
	queue_redraw()


func _show_banner() -> void:
	var text := announcer.text()
	_banner.visible = text != "" and Respawns.hud_text() == ""
	if text == "":
		_shown = ""
		return
	var kind: Array = KINDS.get(announcer.kind, KINDS[&"hit"])
	if announcer.announcement != _shown:
		_title.theme_type_variation = kind[0]
		_stripe.color = kind[1]
		_stripe.accent = kind[2]
		_stripe.progress = 0.0
		_title.text = text
		_fit_title()
		_sub.text = announcer.subtitle
		_sub.visible = announcer.subtitle != ""
		_place_banner()
		_punch_banner(PUNCH_SCALE, true)
	elif announcer.repeats != _shown_repeats:
		_title.text = text
		_fit_title()
		_place_banner()
		_punch_banner(REPEAT_SCALE, false)
	else:
		_place_banner()  # follows a window resize
	_shown = announcer.announcement
	_shown_repeats = announcer.repeats


## A smaller size for a line too wide for the room between the side plates.
func _fit_title() -> void:
	_title.remove_theme_font_size_override(&"font_size")
	var base := _title.get_theme_font_size(&"font_size")
	var font := _title.get_theme_font(&"font")
	var wide := font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, base).x + 2.0 * _title.get_theme_constant(&"outline_size")
	var room := maxf(200.0, size.x - 2.0 * SIDE_CLEARANCE)
	if wide > room:
		_title.add_theme_font_size_override(&"font_size", maxi(MIN_TITLE_SIZE, floori(base * room / wide)))


func _place_banner() -> void:
	_banner.reset_size()
	_banner.size = _banner.get_combined_minimum_size()
	_banner.position = Vector2((size.x - _banner.size.x) * 0.5, size.y * 0.5 + BANNER_Y - _banner.size.y * 0.5)
	_banner.pivot_offset = _banner.size * 0.5


func _punch_banner(from: float, paint: bool) -> void:
	if _punch and _punch.is_valid():
		_punch.kill()
	_banner.scale = Vector2.ONE * from
	_punch = create_tween().set_parallel()
	_punch.tween_property(_banner, "scale", Vector2.ONE, PUNCH_SEC).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if paint:
		_punch.tween_property(_stripe, "progress", 1.0, PaintStripe.PAINT_IN_SEC).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## "+7" beside the crosshair: rises and fades over the points window.
func _show_points(now: int) -> void:
	_points.visible = announcer.points > 0
	if announcer.points <= 0:
		return
	_points.text = "+%d" % announcer.points
	var left := clampf(float(announcer.points_until - now) / float(FeedbackAnnouncer.POINTS_WINDOW_MS), 0.0, 1.0)
	_points.reset_size()
	_points.position = size * 0.5 + POINTS_OFFSET + Vector2(0, -POINTS_RISE * (1.0 - left) - _points.size.y * 0.5)
	_points.modulate.a = clampf(left * 3.0, 0.0, 1.0)


func _show_chain() -> void:
	var b := Balance.active()
	_chain_box.visible = announcer.chain_hits > 0 and _aim_aids
	_meter.set_chain(announcer.chain_hits, b.hits_to_eliminate, announcer.chain_heads, b.headshots_to_eliminate)
	if not _chain_box.visible:
		return
	_chain.text = chain_text()
	_chain_box.reset_size()
	_chain_box.size = _chain_box.get_combined_minimum_size()
	_chain_box.position = Vector2((size.x - _chain_box.size.x) * 0.5, size.y * 0.5 + CHAIN_Y)


## PBZ-131: whether the aiming aids under the crosshair show (false while a menu, dialog or the chat
## owns the input; MatchHud, like the crosshair).
func set_aim_aids(on: bool) -> void:
	_aim_aids = on
	_chain_box.visible = on and announcer.chain_hits > 0


## "Chain 3/5 · Heads 1/3 · Bob" while the local player's chain lives, "" otherwise.
func chain_text() -> String:
	if announcer.chain_hits <= 0:
		return ""
	var b := Balance.active()
	var who := FeedbackAnnouncer.name_of(announcer.chain_target)
	return "Chain %d/%d · Heads %d/%d%s" % [announcer.chain_hits, b.hits_to_eliminate, announcer.chain_heads, b.headshots_to_eliminate,
		(" · " + who) if who != "" else ""]


## The banner and chain rectangles (layout checks).
func feedback_rects() -> Dictionary:
	return {banner = _banner.get_global_rect(), chain = _chain_box.get_global_rect()}


func _draw() -> void:
	_draw_speed_lines()
	_draw_aura_edges()
	var now := Time.get_ticks_msec()
	var left := announcer.marker_left(now)
	if left <= 0.0:
		return
	var c := size * 0.5
	var alpha := clampf(0.35 + left, 0.0, 1.0)
	var k := 1.0 + MARKER_PUNCH * clampf(1.0 - float(now - announcer.marker_since) / MARKER_PUNCH_MS, 0.0, 1.0)
	match announcer.marker:
		FeedbackAnnouncer.Marker.BODY:
			_ticks(c, 7.0 * k, 13.0 * k, 2.0, BODY_COLOR, alpha)
		FeedbackAnnouncer.Marker.HEAD:
			_ticks(c, 7.0 * k, 17.0 * k, 2.5, HEAD_COLOR, alpha)
			for i in 4:
				var d := Vector2.from_angle(i * TAU / 4.0)
				_stroke(c + d * 20.0 * k, c + d * 25.0 * k, 2.5, HEAD_COLOR, alpha)
		FeedbackAnnouncer.Marker.KILL:
			_ticks(c, 6.0 * k, 21.0 * k, 3.5, KILL_COLOR, alpha)
			draw_arc(c, 25.0 * k, 0.0, TAU, 32, Color(OUTLINE, OUTLINE.a * alpha), 5.0, true)
			draw_arc(c, 25.0 * k, 0.0, TAU, 32, Color(KILL_COLOR, alpha), 2.5, true)
			_burst(c, left, KILL_COLOR)
		FeedbackAnnouncer.Marker.RING_OUT:
			_ticks(c, 6.0 * k, 21.0 * k, 3.5, RING_OUT_COLOR, alpha)
			for i in 8:
				var a := i * TAU / 8.0
				draw_arc(c, 25.0 * k, a, a + TAU / 16.0, 6, Color(RING_OUT_COLOR, alpha), 3.0, true)
			_burst(c, left, RING_OUT_COLOR)
		FeedbackAnnouncer.Marker.REMOVAL:
			_ticks(c, 7.0 * k, 15.0 * k, 2.5, REMOVAL_COLOR, alpha)
			var half := Vector2(20, 20) * k
			draw_rect(Rect2(c - half, half * 2.0), Color(REMOVAL_COLOR, alpha), false, 2.5)


## PBZ-131: kill and ring-out bursts: short rays flying outward from the ring as the marker fades.
func _burst(c: Vector2, left: float, color: Color) -> void:
	var travel := 1.0 - left
	for i in BURST_RAYS:
		var d := Vector2.from_angle(TAU / 16.0 + i * TAU / BURST_RAYS)
		_stroke(c + d * (30.0 + 16.0 * travel), c + d * (36.0 + 22.0 * travel), 2.0, color, left)


## PBZ-058: the first-person aura: soft bands at the screen's edges, stronger with the tier and
## slowly pulsing; they fade to nothing within EDGE_SHARE of the screen from each edge. PBZ-132: in the
## stage's colour (AuraLook; the rainbow stage cycles), flaring for EDGE_BURST_SEC when the local
## player reaches a higher tier, with sparkles rising inside the side bands from Fantastic! (count
## from the Effects level). Nothing is drawn nearer the centre than the bands: aiming stays clear.
func _draw_aura_edges() -> void:
	var me := Session.local_user_id()
	var tier := Auras.tier_of(me) if me != "" else 0
	if tier <= 0:
		return
	var sec := Time.get_ticks_msec() * 0.001
	var t := float(tier)
	var pulse := 0.5 + 0.5 * sin(sec * TAU * (0.5 + 0.15 * t))
	var color := AuraLook.edge_color(tier, sec)
	var burst := clampf(_edge_burst_until - sec, 0.0, EDGE_BURST_SEC) / EDGE_BURST_SEC
	var outer := Color(color, minf(0.5, (0.04 + 0.018 * t) * (0.75 + 0.25 * pulse) + 0.3 * burst))
	var inner := Color(color, 0.0)
	var band := minf(size.x, size.y) * EDGE_SHARE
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
	if tier < BalanceIds.AuraTier.FANTASTIC:
		return
	var sparkle := Color(AuraLook.stage(tier).inner, 0.0)
	for p in edge_sparkles(size, sec, int(GraphicsSettings.effects().screen_sparkles)):
		var fade := 1.0 - absf(p.y / h * 2.0 - 1.0)  # brightest halfway up
		draw_circle(p, 2.0, Color(sparkle, 0.55 * fade))


## PBZ-134: anime speed lines radiating toward the screen's edges while the local player moves very
## fast (knocked flight, launch pads, long bunny hops), thicker and reaching further in with speed;
## never inside the clear ellipse around the crosshair. Count from the Effects level.
func _draw_speed_lines() -> void:
	if _speed_strength <= 0.01:
		return
	var sec := Time.get_ticks_msec() * 0.001
	for line in speed_lines(size, sec, int(GraphicsSettings.effects().get("speed_lines", 0)), _speed_strength):
		draw_line(line[0], line[1], Color(1, 1, 1, 0.12 + 0.28 * _speed_strength), 1.0 + 2.0 * _speed_strength * line[2], true)


## PBZ-134: `count` speed lines on a `view` sized screen at time `sec` and `strength` 0..1: [from,
## to, weight 0..1] each, from inside the edge (at least SPEED_LINES_CLEAR of the half-size ellipse
## from the centre) out past the edge. They change SPEED_LINES_HZ times a second.
static func speed_lines(view: Vector2, sec: float, count: int, strength: float) -> Array:
	var out := []
	if strength <= 0.0 or count <= 0:
		return out
	var c := view * 0.5
	var step := floori(sec * SPEED_LINES_HZ)
	for i in count:
		var h := absi(hash(Vector2i(step, i)))
		var angle := TAU * (float(i) + fmod(float(h % 1000) / 1000.0, 1.0)) / count
		var weight := float(floori(h / 1000.0) % 1000) / 1000.0
		var start := SPEED_LINES_CLEAR + (1.0 - SPEED_LINES_CLEAR) * (1.0 - strength) * 0.7 + 0.1 * weight
		var dir := Vector2(cos(angle) * c.x, sin(angle) * c.y)
		out.append([c + dir * start, c + dir * 1.15, weight])
	return out


## PBZ-132: sparkle positions inside the left and right edge bands of a `view` sized screen at
## time `sec` (rising, looping), `count` of them.
static func edge_sparkles(view: Vector2, sec: float, count: int) -> PackedVector2Array:
	var band := minf(view.x, view.y) * EDGE_SHARE
	var out := PackedVector2Array()
	for i in count:
		var across := band * (0.15 + 0.6 * fmod(i * 0.618, 1.0))
		var x := across if i % 2 == 0 else view.x - across
		var y := view.y * (1.0 - fmod(sec * (0.18 + 0.04 * (i % 3)) + i * 0.173, 1.0))
		out.append(Vector2(x, y))
	return out


## Four diagonal strokes from radius `inner` to `outer`, outlined.
func _ticks(c: Vector2, inner: float, outer: float, width: float, color: Color, alpha: float) -> void:
	for i in 4:
		var d := Vector2.from_angle(TAU / 8.0 + i * TAU / 4.0)
		_stroke(c + d * inner, c + d * outer, width, color, alpha)


func _stroke(a: Vector2, b: Vector2, width: float, color: Color, alpha: float) -> void:
	draw_line(a, b, Color(OUTLINE, OUTLINE.a * alpha), width + 2.0, true)
	draw_line(a, b, Color(color, alpha), width, true)
