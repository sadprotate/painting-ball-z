class_name RespawnCues
extends Control
## PBZ-139 (GAME.md §11, SES-04, SES-05): the owner's respawn countdown and spawn protection cues,
## part of the match HUD (presentation.md "Respawn and protection cues").
##   - Countdown: the view moves to the player's fixed spawn (RespawnCamera: the spawn's respawn
##     view, the player's own character blinking there; it glides back into the player's eyes at
##     the end). Above the crosshair a ring in the player's colour drains over the countdown around a
##     large "3", "2", "1" that pops at each second and blinks with the character, "RESPAWNING" under
##     it; the screen's edges darken. Then "GO!" pops in the ring's place (Respawns.go_shown).
##   - Protection: after GO, a badge in the same place: a shield, "PROTECTED 3" … 1, a bar draining
##     with the time left and "Firing ends it"; the screen's edges glow cyan. Badge and glow flicker in
##     the last second and vanish the moment the player fires (predicted, like Respawns.protection_text).
## Reads Respawns only (every peer keeps the countdowns and protections); sends nothing, recovers
## nothing. Other players see the blinking character and the protection shield in the world
## (Respawns._present, PlayerCharacter.set_protected).

## The ring's centre above the screen's centre, its radius and width.
const RING_Y := -95.0
const RING_RADIUS := 46.0
const RING_WIDTH := 6.0
const NUMBER_FONT := 64
const NUMBER_POP := 1.5
## Blinking number: its alpha while the character is hidden.
const BLINK_ALPHA := 0.5
## The badge's top above the screen's centre.
const BADGE_Y := -118.0
const BAR_SIZE := Vector2(150, 6)
## Edge bands: share of the shorter side, strengths.
const EDGE_SHARE := 0.1
const RESPAWN_EDGE_ALPHA := 0.5
const PROTECT_EDGE_ALPHA := 0.2
const PROTECT_COLOR := Color("3fe0ff")
## Flicker in the last second of protection (toggles per second / 2).
const FLICKER_HZ := 6.0
## PBZ-149: the cues' sounds (2D, Effects): a tick at 3, 2, 1, the return under the forming shield at
## GO!, and the shield's pop when the protection ends by time or the player's own shot (not at a
## death: the next countdown has begun by then).
const TICK_SOUND := &"respawn_tick"
const GO_SOUND := &"respawn_go"
const SHIELD_SOUND := &"shield_pop"

var camera: RespawnCamera
var _number: Label
var _caption: Label
var _badge: VBoxContainer
var _shield: Control
var _badge_text: Label
var _bar: ProgressBar
var _badge_hint: Label
var _shown_number := ""
## PBZ-149: the last sounds played (tests).
var sounds: Array[StringName] = []
var _badge_shown := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_number = UIKit.label("", &"Announce")
	_number.add_theme_font_size_override(&"font_size", NUMBER_FONT)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_number)
	_caption = UIKit.label("RESPAWNING", &"SectionLabel")
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_caption)
	_badge = UIKit.vbox(2)
	_badge.alignment = BoxContainer.ALIGNMENT_CENTER
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_badge)
	var head := UIKit.hbox(8)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.add_child(head)
	_shield = _Shield.new()
	head.add_child(_shield)
	_badge_text = UIKit.label("", &"HudValue")
	_badge_text.add_theme_color_override(&"font_color", PROTECT_COLOR)
	head.add_child(_badge_text)
	_bar = ProgressBar.new()
	_bar.theme_type_variation = &"HudBarGas"
	_bar.show_percentage = false
	_bar.custom_minimum_size = BAR_SIZE
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.max_value = 1.0
	_bar.step = 0.0
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.add_child(_bar)
	_badge_hint = UIKit.label("Firing ends it", &"HudCaption")
	_badge_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge.add_child(_badge_hint)
	_refresh()


func _exit_tree() -> void:
	release_view()


func _process(_delta: float) -> void:
	_refresh()


## The big number: "3", "2", "1" while the local player counts down, "GO!" just after, else "".
static func number_text() -> String:
	var seconds := Respawns.local_seconds()
	if seconds > 0:
		return str(seconds)
	return "GO!" if Respawns.go_shown() else ""


## The badge's line: "PROTECTED 3" … 1 (never 0) while the local player is protected and has not
## fired; "" otherwise or while "GO!" still shows.
static func badge_text() -> String:
	if Respawns.local_protection_share() <= 0.0 or number_text() != "":
		return ""
	var left := Respawns.protection_left_ms(Session.local_user_id())
	return "PROTECTED %d" % maxi(1, ceili(left / 1000.0))


## 0–1 of the local countdown run (the ring drains as it grows).
static func countdown_run() -> float:
	var me := Session.local_user_id()
	if not Respawns.is_respawning(me):
		return 1.0
	return clampf(1.0 - float(Respawns.left_ms(me)) / float(maxi(1, Respawns.countdown_ms())), 0.0, 1.0)


## True in the protection's last second, every other 1/12 s (the badge, glow and shield flicker).
static func flicker_dim() -> bool:
	var me := Session.local_user_id()
	if Respawns.protection_left_ms(me) >= 1000:
		return false
	return fmod(Time.get_ticks_msec() / 1000.0 * FLICKER_HZ, 1.0) >= 0.5


func _refresh() -> void:
	var c := size * 0.5
	var text := number_text()
	if text != _shown_number:
		_shown_number = text
		_number.text = text
		if text != "":
			_cue(GO_SOUND if text == "GO!" else TICK_SOUND)
			_number.reset_size()
			_number.pivot_offset = _number.size * 0.5
			_number.scale = Vector2.ONE * NUMBER_POP
			var tween := _number.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tween.tween_property(_number, "scale", Vector2.ONE, 0.25)
	_number.visible = text != ""
	if _number.visible:
		_number.reset_size()
		_number.position = Vector2(c.x, c.y + RING_Y) - _number.size * 0.5
		_number.pivot_offset = _number.size * 0.5
		var counting := Respawns.local_seconds() > 0
		_number.modulate.a = BLINK_ALPHA if counting and not Respawns.blink_on() else 1.0
		_number.add_theme_color_override(&"font_color", UIPalette.GOLD if not counting else UIPalette.TEXT)
	_caption.visible = Respawns.local_seconds() > 0
	if _caption.visible:
		_caption.reset_size()
		_caption.position = Vector2(c.x - _caption.size.x * 0.5, c.y + RING_Y + RING_RADIUS + 6.0)
	var badge := badge_text()
	_badge.visible = badge != ""
	if _badge_shown and not _badge.visible and not Respawns.is_respawning(Session.local_user_id()):
		_cue(SHIELD_SOUND)
	_badge_shown = _badge.visible
	if _badge.visible:
		_badge_text.text = badge
		_bar.value = Respawns.local_protection_share()
		_badge.reset_size()
		_badge.position = Vector2(c.x - _badge.size.x * 0.5, c.y + BADGE_Y)
		_badge.modulate.a = 0.45 if flicker_dim() else 1.0
	_update_view()
	queue_redraw()


func _cue(id: StringName) -> void:
	Audio.play(id, "Effects")
	sounds.append(id)
	if sounds.size() > 8:
		sounds.pop_front()


func _draw() -> void:
	var me := Session.local_user_id()
	if Respawns.is_respawning(me):
		_draw_edges(Color(UIPalette.INK, RESPAWN_EDGE_ALPHA))
		var center := size * 0.5 + Vector2(0, RING_Y)
		draw_circle(center, RING_RADIUS + RING_WIDTH, Color(UIPalette.INK, 0.45))
		var color := own_color()
		var left := 1.0 - countdown_run()
		draw_arc(center, RING_RADIUS, 0.0, TAU, 48, Color(color, 0.25), RING_WIDTH, true)
		if left > 0.0:
			draw_arc(center, RING_RADIUS, -PI * 0.5, -PI * 0.5 + TAU * left, 48, color, RING_WIDTH, true)
	elif Respawns.local_protection_share() > 0.0:
		var pulse := 0.85 + 0.15 * sin(Time.get_ticks_msec() / 1000.0 * TAU * 1.4)
		var alpha := PROTECT_EDGE_ALPHA * pulse * (0.4 if flicker_dim() else 1.0)
		_draw_edges(Color(PROTECT_COLOR, alpha))


## The ring's area with its backing disc, in global coordinates (layout checks).
func ring_rect() -> Rect2:
	var center := get_global_rect().get_center() + Vector2(0, RING_Y)
	var reach := RING_RADIUS + RING_WIDTH
	return Rect2(center - Vector2(reach, reach), Vector2(reach, reach) * 2.0)


## The local player's colour (team or player colour), gold without one.
static func own_color() -> Color:
	var skin: Variant = Groups.skin_color(Session.local_user_id())
	return skin if skin is Color else UIPalette.GOLD


## Soft bands at the screen's edges, `color` at the edge fading to nothing inward (the aiming area
## stays clear).
func _draw_edges(color: Color) -> void:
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
			colors.append(color if (p.x == 0.0 or p.y == 0.0 or p.x == w or p.y == h) else inner)
		draw_polygon(points, colors)


# --- The respawn view ---------------------------------------------------------------------------

## The local player's camera (null without a local character in the world).
static func player_camera() -> Camera3D:
	var player := WorldSync.local_player()
	if player == null or player.camera_rig == null or not player.is_inside_tree():
		return null
	return player.camera_rig.camera


## True while the local player counts down in a built world: the respawn view shows.
static func view_wanted() -> bool:
	return Session.state == Session.State.ACTIVE and Respawns.is_respawning(Session.local_user_id()) \
		and WorldSync.world != null and WorldSync.world.is_inside_tree() and player_camera() != null


func _update_view() -> void:
	if not view_wanted():
		release_view()
		return
	var world := WorldSync.world
	if camera == null or not is_instance_valid(camera) or camera.get_parent() != world:
		release_view()
		camera = RespawnCamera.new()
		world.add_child(camera)
	var eye := player_camera()
	var index := world.assigned_spawn(Session.local_user_id())
	camera.place(world.respawn_view(index), RespawnCamera.target_of(world, index), eye.global_transform, eye.fov,
		float(Respawns.left_ms(Session.local_user_id())), float(Respawns.countdown_ms()))
	if not camera.current:
		camera.make_current()


## Gives the view back to the player's camera and frees the respawn view.
func release_view() -> void:
	if camera == null:
		return
	if is_instance_valid(camera):
		var eye := player_camera()
		if camera.current and eye != null:
			eye.make_current()
		camera.queue_free()
	camera = null


## A small shield (the protection badge's icon).
class _Shield extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(22, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var outline := PackedVector2Array([Vector2(w * 0.5, 0), Vector2(w, h * 0.18), Vector2(w * 0.92, h * 0.62),
			Vector2(w * 0.5, h), Vector2(w * 0.08, h * 0.62), Vector2(0, h * 0.18)])
		draw_colored_polygon(outline, Color(RespawnCues.PROTECT_COLOR, 0.85))
		var inner := PackedVector2Array()
		for p in outline:
			inner.append(p.lerp(Vector2(w * 0.5, h * 0.45), 0.35))
		draw_colored_polygon(inner, Color(UIPalette.INK, 0.55))
		outline.append(outline[0])
		draw_polyline(outline, UIPalette.INK, 2.0, true)
