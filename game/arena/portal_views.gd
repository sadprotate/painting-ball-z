class_name PortalViews
extends Node3D
## PBZ-103 (GAME.md §9.2 "Players can see through portals", PROCEDURAL_GENERATION.md §7 "Render the
## destination with appropriately transformed camera orientation ... avoid rendering unlimited
## recursive views" and "Cap recursive render depth, visible portal camera count and render
## resolution through graphics settings", GEN-10, PERF-02; generation.md "Portal views"): the
## visible portal surfaces of a generated arena ("Portals" under GeneratedArena).
##
## Every portal's pocket is lined with an inward box ("Portal_<id>", portal_surface.gdshader). The
## local camera sees in it the view through the portal when the portal holds a view this frame,
## otherwise a surface in its group's colour. A view is a SubViewport whose camera stands at the eye
## carried through the link, facing out of the exit, with an off-axis frustum whose near plane is
## exactly the exit's opening (`window_view`): everything behind the exit is clipped, and the
## rendered image maps onto the opening one to one (the surface carries each view ray to the opening
## plane). While the eye is inside a pocket (the frame before the body passes), a pass-through view
## from the eye carried through the link fills the screen (`_pass`). Bounded:
##   - views never recurse: portal cameras lack LIVE_LAYER, so portals they see show their surface;
##   - at most GraphicsSettings.PORTAL_VIEWS[level].views views at once (plus the pass-through
##     view), chosen among the portals in front of the eye, in the camera frustum and at least
##     MIN_SCREEN_PX tall on screen, the largest on screen first (a portal holding a view keeps it
##     unless another is KEEP_BONUS × larger), skipping those hidden by world geometry (five probe
##     rays, cast only for the candidates examined until the budget is filled);
##   - render heights from HEIGHT_STEPS up to the level's cap, the smallest at least the opening's
##     height on screen × the level's scale (resized only when the step changes).
## Presentation only: nothing here touches gameplay, collision or the network; every peer draws its
## own views. Idle views do not render (UPDATE_DISABLED); a level of "off" frees them all.

const SHADER := preload("res://game/arena/portal_surface.gdshader")
## Camera layer flag of the local camera: surfaces show their live view only to cameras whose cull
## mask holds it (the player's camera, default mask); portal cameras lack it (one level of views).
## No mesh is on this layer.
const LIVE_LAYER := 1 << 16
## The lining's inset from the frame's inner faces (no z-fighting).
const INSET := 0.01
## Nearest near plane of a window view (m); a nearer eye moves the window plane by the difference.
const MIN_NEAR := 0.02
## Openings smaller than this on screen (px tall, at the viewport's height) keep their surface.
const MIN_SCREEN_PX := 24.0
## A portal holding a view keeps it unless another candidate is this much larger on screen.
const KEEP_BONUS := 1.25
## Render heights of views (px).
const HEIGHT_STEPS: Array[int] = [128, 192, 256, 384, 512, 768, 1080]
## Occlusion probes: points PROBE_FRONT in front of the opening (fractions of its width and height
## from the middle of the sill); a portal is hidden when every probe ray meets world geometry.
const PROBES: Array[Vector2] = [Vector2(0.0, 0.5), Vector2(-0.4, 0.1), Vector2(0.4, 0.1), Vector2(-0.4, 0.9), Vector2(0.4, 0.9)]
const PROBE_FRONT := 0.05
## Surface look: rim width (m) and share of the group's colour over a live view.
const RIM := 0.12
const TINT := 0.12
## After every camera update of the frame (PlayerCamera moves in the player's _process).
const PROCESS_PRIORITY := 1000

static var current: PortalViews

var network: PortalNetwork
## The level in use (a GraphicsSettings.PORTAL_VIEWS key).
var level := ""
var stats := {budget = 0, live = 0, visible = 0, occluded = 0, small = 0, passing = -1, height = 0, usec = 0}
var _surfaces: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
## Per surface: whether it shows a live view and the view texture it samples (set on change only).
var _live := PackedByteArray()
var _screen := PackedByteArray()
var _textures: Array[Texture2D] = []
var _windows := PackedVector2Array()
## Per portal, computed once: opening size, opening centre, front normal, half diagonal.
var _sizes := PackedVector3Array()
var _centres := PackedVector3Array()
var _normals := PackedVector3Array()
var _radii := PackedFloat32Array()
## Window views: {viewport: SubViewport, camera: Camera3D, portal: int (-1 idle)}.
var _slots: Array[Dictionary] = []
## The pass-through view (same keys), {} until needed.
var _pass := {}
var _views: Node
var _env: Environment
var _env_source: Environment


## The surfaces of `net`, each in `colours[i]` (its group's colour).
static func build(net: PortalNetwork, colours: Array[Color]) -> PortalViews:
	var views := PortalViews.new()
	views.name = "Portals"
	views.network = net
	views._views = Node.new()
	views._views.name = "Views"
	views.add_child(views._views)
	for i in net.size():
		var record: Dictionary = net.records[i]
		var size: Vector3 = record["size"]
		var surface := MeshInstance3D.new()
		surface.name = "Portal_%s" % str(record["id"])
		var box := BoxMesh.new()
		box.size = Vector3(size.x - 2.0 * INSET, size.y - 2.0 * INSET, size.z - INSET)
		box.flip_faces = true
		surface.mesh = box
		surface.transform = net.frames[i] * Transform3D(Basis.IDENTITY, Vector3(0.0, size.y * 0.5, -(size.z - INSET) * 0.5))
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		surface.set_meta(&"feature_id", str(record["id"]))
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter("to_local", net.inverse[i])
		material.set_shader_parameter("opening", Vector2(size.x, size.y))
		material.set_shader_parameter("window", Vector2(size.x, size.y))
		material.set_shader_parameter("colour", colours[i] if i < colours.size() else Color.WHITE)
		material.set_shader_parameter("rim", RIM)
		material.set_shader_parameter("tint", TINT)
		material.set_shader_parameter("live_layer", LIVE_LAYER)
		material.set_shader_parameter("live", false)
		surface.material_override = material
		views.add_child(surface)
		views._surfaces.append(surface)
		views._materials.append(material)
	views._live.resize(net.size())
	views._screen.resize(net.size())
	views._textures.resize(net.size())
	views._windows.resize(net.size())
	for i in net.size():
		var size: Vector3 = net.records[i]["size"]
		views._sizes.append(size)
		views._centres.append(net.frames[i] * Vector3(0.0, size.y * 0.5, 0.0))
		views._normals.append(net.frames[i].basis.z)
		views._radii.append(Vector2(size.x, size.y).length() * 0.5)
	return views


## The off-axis view through portal `index` for an eye at `eye` (world): {transform (the camera at
## the eye carried through the link, facing out of the exit), size (frustum height at the near
## plane), offset (frustum centre at the near plane), near, window (extent of the opening plane the
## image covers for a viewport of `aspect` = width / height, centred on the opening)}; {} when the
## eye is not in front of the opening.
static func window_view(net: PortalNetwork, index: int, eye: Vector3, aspect: float) -> Dictionary:
	var local := net.inverse[index] * eye
	if not local.z > 0.0:
		return {}
	var size: Vector3 = net.records[index]["size"]
	var k := maxf(local.z, MIN_NEAR) / local.z
	return {
		transform = Transform3D(net.frames[net.exits[index]].basis * PortalKit.HALF_TURN, net.transforms[index] * eye),
		size = size.y * k,
		offset = Vector2(-local.x, size.y * 0.5 - local.y) * k,
		near = local.z * k,
		window = Vector2(size.y * aspect, size.y),
	}


## Points `camera` along `view` (window_view) with an off-axis frustum reaching `far` (the frustum
## size is a height: the camera keeps its height, Camera3D's default).
static func apply_window(camera: Camera3D, view: Dictionary, far: float) -> void:
	camera.transform = view["transform"]
	camera.set_frustum(float(view["size"]), view["offset"], float(view["near"]), maxf(far, float(view["near"]) + 1.0))


## The render height (px) for an opening `screen_px` tall on screen at a level of `scale` and
## `cap` px: the smallest step at least that tall, at most the cap.
static func step_height(screen_px: float, scale: float, cap: int) -> int:
	var want := screen_px * scale
	var chosen := HEIGHT_STEPS[0]
	for h in HEIGHT_STEPS:
		if h > cap:
			break
		chosen = h
		if float(h) >= want:
			break
	return mini(chosen, maxi(cap, HEIGHT_STEPS[0]))


## Which portals get a view for `camera` this frame: {chosen (portal indices, largest on screen
## first, at most `budget`), screen (index → opening height on screen, px), passing (the portal
## whose pocket holds the eye, -1), visible, occluded (hidden among those examined), small}.
## `space` null skips occlusion.
func plan_views(camera: Camera3D, budget: int, space: PhysicsDirectSpaceState3D) -> Dictionary:
	var plan := {chosen = PackedInt32Array(), screen = {}, passing = -1, visible = 0, occluded = 0, small = 0}
	var eye := camera.get_camera_transform().origin
	var view_height := camera.get_viewport().get_visible_rect().size.y if camera.is_inside_tree() else 1080.0
	var focal := view_height * 0.5 / tan(deg_to_rad(camera.fov) * 0.5)
	var planes := camera.get_frustum()
	var owners := _slot_owners()
	var scores := PackedFloat64Array()
	var ids := PackedInt32Array()
	var heights := PackedFloat64Array()
	var visible := 0
	var small := 0
	for i in _centres.size():
		var size := _sizes[i]
		var centre := _centres[i]
		var front := (eye - centre).dot(_normals[i])
		if not front > 0.0:
			if front > -size.z:
				var local := network.inverse[i] * eye
				if absf(local.x) <= size.x * 0.5 and local.y >= 0.0 and local.y <= size.y:
					plan.passing = i
			continue
		if not _sphere_in_frustum(centre, _radii[i], planes):
			continue
		visible += 1
		var px := size.y * focal / maxf(eye.distance_to(centre), 0.1)
		if px < MIN_SCREEN_PX:
			small += 1
			continue
		scores.append(px * (KEEP_BONUS if owners[i] >= 0 else 1.0))
		ids.append(i)
		heights.append(px)
	plan.visible = visible
	plan.small = small
	# The best remaining candidate, one at a time (ties: the lower index, appended first), until the
	# budget is filled; hidden ones are skipped.
	var chosen := PackedInt32Array()
	var screen := {}
	while chosen.size() < budget:
		var best := -1
		for k in scores.size():
			if scores[k] > 0.0 and (best < 0 or scores[k] > scores[best]):
				best = k
		if best < 0:
			break
		scores[best] = -1.0
		var i := ids[best]
		if space != null and occluded(space, eye, network.frames[i], _sizes[i]):
			plan.occluded = int(plan.occluded) + 1
			continue
		chosen.append(i)
		screen[i] = heights[best]
	plan.chosen = chosen
	plan.screen = screen
	return plan


## True when every probe ray from `eye` to the opening of the portal at `frame` meets world geometry.
static func occluded(space: PhysicsDirectSpaceState3D, eye: Vector3, frame: Transform3D, size: Vector3) -> bool:
	for f in PROBES:
		var target := frame * Vector3(f.x * size.x, f.y * size.y, PROBE_FRONT)
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, target, PlayerCharacter.WORLD_LAYER)).is_empty():
			return false
	return true


## The opening's bounding sphere against the frustum planes (outward normals): conservative, so an
## opening just off screen may still count as visible (harmless: it only competes for a view).
static func _sphere_in_frustum(centre: Vector3, radius: float, planes: Array[Plane]) -> bool:
	for plane in planes:
		if plane.distance_to(centre) > radius:
			return false
	return true


func _ready() -> void:
	process_priority = PROCESS_PRIORITY
	current = self
	set_process(network != null and not network.is_empty())


func _exit_tree() -> void:
	if current == self:
		current = null


func _process(_delta: float) -> void:
	var started := Time.get_ticks_usec()
	update_views(get_viewport().get_camera_3d(), GraphicsSettings.portal_views())
	stats.usec = Time.get_ticks_usec() - started


## One frame: plan the views for `camera` at the level `values` (GraphicsSettings.portal_views()),
## point and size their cameras and switch the surfaces.
func update_views(camera: Camera3D, values: Dictionary) -> void:
	level = str(values.get("level", "off"))
	var budget := int(values.get("views", 0)) if camera != null else 0
	while _slots.size() > budget:
		_free_view(_slots.pop_back())
	if budget == 0 and not _pass.is_empty():
		_free_view(_pass)
		_pass = {}
	var plan := plan_views(camera, budget, get_world_3d().direct_space_state if is_inside_tree() else null) if budget > 0 else {}
	var chosen: PackedInt32Array = plan.get("chosen", PackedInt32Array())
	var passing := int(plan.get("passing", -1))
	for slot: Dictionary in _slots:
		if int(slot.portal) >= 0 and not chosen.has(int(slot.portal)):
			slot.portal = -1
			(slot.viewport as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := _portal_environment()
	var mask := ((camera.cull_mask & ~(LIVE_LAYER | PlayerCamera.VIEW_MODEL_LAYER)) | PlayerCamera.SELF_LAYER) if camera != null else 0
	var eye := camera.get_camera_transform() if camera != null else Transform3D.IDENTITY
	var height := 0
	for i in chosen:
		var slot := _slot_for(i)
		var size := _sizes[i]
		var h := step_height(float((plan.screen as Dictionary)[i]), float(values.get("scale", 1.0)), int(values.get("height", 0)))
		var w := maxi(1, roundi(h * size.x / size.y))
		var viewport: SubViewport = slot.viewport
		if viewport.size != Vector2i(w, h):
			viewport.size = Vector2i(w, h)
		var view := window_view(network, i, eye.origin, float(w) / float(h))
		var cam: Camera3D = slot.camera
		apply_window(cam, view, camera.far)
		_configure(cam, mask, env)
		if viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
			viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_show(i, viewport.get_texture(), false)
		var window: Vector2 = view["window"]
		if _windows[i] != window:
			_windows[i] = window
			_materials[i].set_shader_parameter(&"window", window)
		height = maxi(height, h)
	if passing >= 0:
		if _pass.is_empty():
			_pass = _new_view("Pass")
		var screen := camera.get_viewport().get_visible_rect().size if camera.is_inside_tree() else Vector2(1920, 1080)
		var share := minf(float(values.get("scale", 1.0)), float(values.get("height", 0)) / maxf(screen.y, 1.0))
		var pass_size := Vector2i(maxi(1, roundi(screen.x * share)), maxi(1, roundi(screen.y * share)))
		var viewport: SubViewport = _pass.viewport
		if viewport.size != pass_size:
			viewport.size = pass_size
		var cam: Camera3D = _pass.camera
		var lens_changed := cam.keep_aspect != camera.keep_aspect or cam.fov != camera.fov or cam.near != camera.near or cam.far != camera.far
		if cam.projection != Camera3D.PROJECTION_PERSPECTIVE or lens_changed:
			cam.keep_aspect = camera.keep_aspect
			cam.set_perspective(camera.fov, camera.near, camera.far)
		cam.transform = network.transforms[passing] * eye
		_configure(cam, mask, env)
		if viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
			viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_pass.portal = passing
		_show(passing, viewport.get_texture(), true)
	elif not _pass.is_empty():
		_pass.portal = -1
		(_pass.viewport as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	var owners := _slot_owners()
	for i in _materials.size():
		_set_live(i, i == passing or owners[i] >= 0)
	stats.budget = budget
	stats.live = chosen.size()
	stats.visible = int(plan.get("visible", 0))
	stats.occluded = int(plan.get("occluded", 0))
	stats.small = int(plan.get("small", 0))
	stats.passing = passing
	stats.height = height


## Whether portal `index` shows a live view to the local camera this frame.
func is_live(index: int) -> bool:
	return _live[index] != 0


## Whether portal `index` shows the pass-through view (screen mode).
func is_passing(index: int) -> bool:
	return _screen[index] != 0


static func _configure(cam: Camera3D, mask: int, env: Environment) -> void:
	if cam.cull_mask != mask:
		cam.cull_mask = mask
	if cam.environment != env:
		cam.environment = env


## Surface `index` samples `texture` in window or screen mode.
func _show(index: int, texture: Texture2D, screen_mode: bool) -> void:
	if _textures[index] != texture:
		_textures[index] = texture
		_materials[index].set_shader_parameter(&"view_texture", texture)
	if (_screen[index] != 0) != screen_mode:
		_screen[index] = 1 if screen_mode else 0
		_materials[index].set_shader_parameter(&"screen_mode", screen_mode)


func _set_live(index: int, live: bool) -> void:
	if (_live[index] != 0) != live:
		_live[index] = 1 if live else 0
		_materials[index].set_shader_parameter(&"live", live)


## The view camera of portal `index` this frame (window or pass-through), or null.
func view_camera(index: int) -> Camera3D:
	if not _pass.is_empty() and int(_pass.portal) == index:
		return _pass.camera
	var s := _slot_of(index)
	return _slots[s].camera if s >= 0 else null


## SubViewports in existence (window views and the pass-through view).
func view_count() -> int:
	return _slots.size() + (0 if _pass.is_empty() else 1)


func surface_count() -> int:
	return _surfaces.size()


func surface(index: int) -> MeshInstance3D:
	return _surfaces[index]


func describe() -> String:
	if network == null or network.is_empty():
		return "none"
	if level == "off" or level == "":
		return "%d portals, views off (surfaces only)" % network.size()
	return "%d portals · %s: %d/%d views live (%d px)%s · %d visible, %d hidden, %d small · %.2f ms" % [network.size(), level,
		int(stats.live), int(stats.budget), int(stats.height), (", passing %d" % int(stats.passing)) if int(stats.passing) >= 0 else "",
		int(stats.visible), int(stats.occluded), int(stats.small), float(stats.usec) / 1000.0]


## The active arena's portal views for F3, "-" without any.
static func describe_current() -> String:
	return current.describe() if is_instance_valid(current) else "-"


## Per portal, the index of the window view it holds, or -1.
func _slot_owners() -> PackedInt32Array:
	var owners := PackedInt32Array()
	owners.resize(_centres.size())
	owners.fill(-1)
	for s in _slots.size():
		var portal := int(_slots[s].portal)
		if portal >= 0:
			owners[portal] = s
	return owners


func _slot_of(index: int) -> int:
	for s in _slots.size():
		if int(_slots[s].portal) == index:
			return s
	return -1


func _slot_for(index: int) -> Dictionary:
	var s := _slot_of(index)
	if s >= 0:
		return _slots[s]
	for slot: Dictionary in _slots:
		if int(slot.portal) < 0:
			slot.portal = index
			return slot
	var made := _new_view("View%d" % _slots.size())
	made.portal = index
	_slots.append(made)
	return made


func _new_view(view_name: String) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.name = view_name
	viewport.size = Vector2i(HEIGHT_STEPS[0], HEIGHT_STEPS[0])
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.positional_shadow_atlas_size = 0
	viewport.gui_disable_input = true
	viewport.handle_input_locally = false
	var camera := Camera3D.new()
	camera.name = "Camera"
	viewport.add_child(camera)
	_views.add_child(viewport)
	camera.current = true
	return {viewport = viewport, camera = camera, portal = -1}


func _free_view(view: Dictionary) -> void:
	var portal := int(view.get("portal", -1))
	if portal >= 0:
		_set_live(portal, false)
		_textures[portal] = null
	(view.viewport as SubViewport).queue_free()


## The portal cameras' environment: the world's without the post effects the local view applies to
## the whole screen (glow, colour adjustment) and without screen-space AO/IL (cost), tone mapping
## linear at exposure 1 (the local view maps tones once).
func _portal_environment() -> Environment:
	var world := get_world_3d() if is_inside_tree() else null
	var source: Environment = world.environment if world != null else null
	if source == null and world != null:
		source = world.fallback_environment
	if source != _env_source:
		_env_source = source
		_env = source.duplicate() as Environment if source != null else null
		if _env != null:
			_env.glow_enabled = false
			_env.adjustment_enabled = false
			_env.ssao_enabled = false
			_env.ssil_enabled = false
			_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			_env.tonemap_exposure = 1.0
	return _env
