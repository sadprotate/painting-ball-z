class_name Nameplate
extends Label3D
## The player's name above its character (docs/features/player.md "Nameplates"). Created by
## PlayerCharacter for other players (never the local player: Painting Ball Z is first-person only).
## Everything is evaluated locally from existing state (roster name, Groups teams, the active
## camera, physics): no network traffic. Text in the player's colour (PBZ-028: the team colour in
## team play, the player's own colour in free-for-all; white when neutral) with a dark outline, camera-facing,
## constant on-screen size (optionally smaller and fading with distance), hidden behind walls and
## closed doors, beyond the maximum distance, for away (reserved) players and by visibility mode.

const FONT_SIZE := 64
## Seconds between occlusion checks (each nameplate starts at a random offset).
const CHECK_INTERVAL := 0.1
## Opacity change per second when a nameplate appears or disappears.
const FADE_RATE := 8.0
## Height smoothing (absorbs the walking bob and landing dips; still follows crouching).
const HEIGHT_RATE := 12.0
const OUTLINE_ALPHA := 0.85
## PBZ-028: share of white mixed into the player's colour, so dark colours stay legible on the outline.
const TEXT_LIGHTEN := 0.35
## Occlusion: walls, closed doors and other world geometry (player.gd WORLD_LAYER).
const OCCLUSION_MASK := 1

var player: PlayerCharacter
var settings: NameplateConfig
var _shown := 0.0
var _occluded := false
var _check_left := 0.0
var _height := NAN


func _ready() -> void:
	if settings == null:
		settings = NameplateConfig.current()
	top_level = true
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	fixed_size = true
	font_size = FONT_SIZE
	outline_size = 14
	modulate = Color(1, 1, 1, 0)
	outline_modulate = Color(0, 0, 0, 0)
	shaded = false
	double_sided = true
	no_depth_test = not settings.occlusion
	render_priority = 10
	outline_render_priority = 9
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	visible = false
	_check_left = randf() * CHECK_INTERVAL
	refresh_name()
	refresh_color()
	Session.roster_changed.connect(refresh_name)
	Groups.changed.connect(refresh_color)


## The roster name (TextRules already limits it), cut with "…" as a safety for long names.
func refresh_name() -> void:
	if player:
		text = short_name(Groups.display_name(player.user_id))


## PBZ-028: text colour = the player's effective colour (Groups.skin_color) lightened; white when
## neutral. Opacity stays with update().
func refresh_color() -> void:
	if player == null:
		return
	var alpha := modulate.a
	modulate = text_color(Groups.skin_color(player.user_id))
	modulate.a = alpha


static func text_color(skin: Variant) -> Color:
	return (skin as Color).lerp(Color.WHITE, TEXT_LIGHTEN) if skin is Color else Color.WHITE


static func short_name(name: String) -> String:
	return name if name.length() <= TextRules.NAME_MAX_LENGTH else name.left(TextRules.NAME_MAX_LENGTH - 1) + "…"


func _process(delta: float) -> void:
	update(delta)


## Recomputes placement and visibility; immediate = no fading or smoothing (tests).
func update(delta: float, immediate := false) -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if player == null or player.rig == null or camera == null:
		visible = false
		return
	var anchor := player.rig.nameplate_anchor()
	_height = anchor.y if is_nan(_height) or immediate else lerpf(_height, anchor.y, 1.0 - exp(-HEIGHT_RATE * delta))
	global_position = Vector3(anchor.x, _height + settings.vertical_offset, anchor.z)
	var look := settings.distance_look(camera.global_position.distance_to(global_position))
	var wanted := float(look.alpha) > 0.0 and should_show()
	if wanted and settings.occlusion:
		_check_left -= delta
		if _check_left <= 0.0 or immediate:
			_check_left = CHECK_INTERVAL
			_occluded = is_occluded(camera.global_position, anchor)
		wanted = not _occluded
	_shown = (1.0 if wanted else 0.0) if immediate else move_toward(_shown, 1.0 if wanted else 0.0, FADE_RATE * delta)
	var alpha := _shown * float(look.alpha)
	visible = alpha > 0.01
	if visible:
		modulate.a = alpha
		outline_modulate.a = alpha * OUTLINE_ALPHA
		pixel_size = pixel_size_for(settings.text_size * float(look.scale), camera.fov, get_viewport().get_visible_rect().size.y)


## Visibility mode, away players, hidden characters and the local first-person view.
func should_show() -> bool:
	if not settings.active() or not player.visible or Session.is_away(player.user_id):
		return false
	if player.is_local:
		return false
	var me := Session.local_user_id()
	return NameplateConfig.mode_allows(settings.visibility, Groups.config.teams_enabled, Groups.are_teammates(me, player.user_id))


## True when world geometry (walls, closed doors) hides both the head and the nameplate point.
func is_occluded(from: Vector3, anchor: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	for point: Vector3 in [anchor + Vector3.DOWN * 0.15, global_position]:
		var query := PhysicsRayQueryParameters3D.create(from, point, OCCLUSION_MASK)
		if space.intersect_ray(query).is_empty():
			return false
	return true


## Label3D pixel size giving `height` interface pixels on screen at any distance (fixed_size),
## window size and shape: the window shows the interface canvas (canvas_height: 648 at 16:9 and
## wider, more on narrower windows; the viewport's visible rect) scaled to its own height, and a
## fixed-size label's height is font_size × pixel_size / tan(fov / 2) of half the screen height.
## So nameplates keep the same size relative to menu text on every window.
static func pixel_size_for(height: float, fov_degrees: float, canvas_height := 0.0) -> float:
	if canvas_height <= 0.0:
		canvas_height = float(ProjectSettings.get_setting("display/window/size/viewport_height", 648))
	return height * 2.0 * tan(deg_to_rad(fov_degrees) * 0.5) / (canvas_height * FONT_SIZE)
