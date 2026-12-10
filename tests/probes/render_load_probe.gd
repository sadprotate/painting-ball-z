extends Node
## PBZ-159 (TESTING.md PERF-02 "Portal-heavy map, multiple visible surfaces: bounded render
## recursion/targets and traversal loops; GPU/CPU cost by quality" and PERF-03 "Dense maps,
## high-rate decals and aura effects: bounded pools, fade/eviction, no collision impact; frame-time
## and memory measurements"; generation.md "Portal views", presentation.md "Paint" and "Power
## auras"): headless profile of portal rendering and dense visual effects on generated arenas with
## portals forced, seen through a 1920 × 1080 view.
##   godot --headless --path . res://tests/probes/render_load_probe.tscn -- --profile=dev7 --provider=none [--arenas=<seed>:<players>[,…]]
## Portal views: at each `graphics/portal_views` level a camera visits every portal (four distances
## in front, then inside its pocket) and every spawn's countdown view. Checks: live views within the
## level's budget, render heights within its cap, at most one pass-through view, no view camera able
## to show a live view (no recursion), every view freed at "off".
## Dense effects, at each `graphics/effects` level with portal views high: eight characters at the
## highest aura tier with more hits than their paint keeps, the scenery splat pool filled to twice
## its budget at a high rate. Checks: pools at their budgets (oldest replaced), the fade empties
## them, no collider added, and removing it all returns the node count to its baseline.
## Headless: the CPU side only. Frames are timed by the wall clock with no frame limit while
## measuring: no max_fps, and no headless frame sleep (a process that cannot draw otherwise sleeps
## low_processor_usage_mode_sleep_usec, 6.9 ms, per frame). Headless frames draw nothing, so a frame
## then lasts as long as its CPU work. The engine's TIME_PROCESS monitor holds the worst frame of
## each second and is not used. The GPU cost of
## each view (a full scene pass) and of the particles is NOT measured here; the probe reports the
## render targets each level asks for instead. Exit 0 = all checks passed.

const DEFAULT_ARENAS := "4100:8"
## The screen the views are planned for (the owner's target resolution).
const SCREEN := Vector2i(1920, 1080)
const LEVELS: Array[String] = ["off", "low", "medium", "high"]
const EFFECT_LEVELS: Array[String] = ["low", "medium", "high"]
## Distances in front of each opening the camera looks from (m), then one inside its pocket.
const DISTANCES: Array[float] = [1.5, 4.0, 10.0, 25.0]
const POCKET_DEPTH := 0.3
## Frames held at each camera position (views are planned every frame).
const HOLD_FRAMES := 2
const CHARACTERS := 8
## Hits per character: more than CharacterPaint keeps.
const CHARACTER_HITS := CharacterPaint.MAX_SPLATS + 4
## Frames of the dense-effects run per level (60 FPS: 4 s); the splat pool is filled to twice its
## budget over them.
const EFFECT_FRAMES := 240
## Ground points found for the splats (rays cast down around the spawns, bounded attempts).
const GROUND_POINTS := 512
const GROUND_ATTEMPTS := 8192
## Nodes the effects run may leave behind besides what it freed (first-use pools are made by a
## warm-up before the baseline).
const NODE_ALLOWANCE := 0
## Seconds to wait before counting nodes: MovementEffects bursts (a character's landing dust, at
## most MAX_BURSTS) free themselves at most 1.4 + 0.25 s after they fire.
const BURST_SETTLE_SEC := 2.0

var failures: PackedStringArray = []
var _screen: SubViewport
var _camera: Camera3D


func _ready() -> void:
	Engine.max_fps = 60  # as a display would; headless frames are otherwise unbounded
	var arenas: Array[Vector2i] = []
	var arg_list := DEFAULT_ARENAS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--arenas="):
			arg_list = arg.trim_prefix("--arenas=")
	for item in arg_list.split(",", false):
		arenas.append(Vector2i(int(item.get_slice(":", 0)), int(item.get_slice(":", 1))))
	var saved_views: Variant = Settings.get_setting("graphics/portal_views")
	var saved_effects: Variant = Settings.get_setting("graphics/effects")
	var config := Balance.active()
	var saved_chance := config.portal_chance
	var saved_heavy := config.portal_heavy_chance
	config.portal_chance = 1.0
	config.portal_heavy_chance = 1.0
	_screen = SubViewport.new()
	_screen.size = SCREEN
	_screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_screen)
	_camera = Camera3D.new()
	_camera.far = 400.0
	_screen.add_child(_camera)
	_camera.current = true
	if not arenas.is_empty():
		await _presets(100, arenas[0].x, arenas[0].y)  # PBZ-163: what each preset leaves to draw
	for k in arenas.size():
		await _profile(k + 1, arenas[k].x, arenas[k].y)
	config.portal_chance = saved_chance
	config.portal_heavy_chance = saved_heavy
	Settings.set_setting("graphics/portal_views", saved_views)
	Settings.set_setting("graphics/effects", saved_effects)
	print("RENDER_LOAD %d arenas profiled, %d failures %s" % [arenas.size(), failures.size(), str(failures)])
	get_tree().quit(0 if failures.is_empty() else 1)


func _fail(text: String) -> void:
	failures.append(text)
	print("RENDER_LOAD FAIL %s" % text)


func _profile(serial: int, seed_value: int, players: int) -> void:
	# The densest arena: its scatter props are drawn at the effects level read when it is built.
	Settings.set_setting("graphics/effects", "high")
	var loader := ArenaLoader.new()
	var outcome := {done = false, world = null, error = ""}
	loader.finished.connect(func(w: MatchWorld, e: String) -> void:
		outcome.world = w
		outcome.error = e
		outcome.done = true)
	add_child(loader)
	loader.start({serial = serial, scene = GeneratedArena.SCENE, descriptor = GenDescriptor.create(seed_value, players).to_bytes()})
	var started := Time.get_ticks_msec()
	while not outcome.done and Time.get_ticks_msec() - started < 60000:
		await get_tree().process_frame
	var label := "seed %d (%d players)" % [seed_value, players]
	var world := outcome.world as GeneratedArena
	if world == null:
		_fail("%s: %s" % [label, str(outcome.error) if outcome.done else "timed out"])
		return
	_screen.add_child(world)
	var views := world.get_node("Portals") as PortalViews
	var net := world.portal_network()
	var stats: Dictionary = world.get_meta(&"arena_stats", {})
	print("RENDER_LOAD %s: %d portals, %d features, %d pieces · %s" % [label, net.size(), int(stats.get("features", 0)), int(stats.get("pieces", 0)),
		world.generation_summary])
	if net.size() < 2:
		_fail("%s: only %d portals" % [label, net.size()])
	else:
		await _portal_levels(label, world, views, net)
		await _dense_effects(label, world, views)
	world.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


## PBZ-163 (PERF-06): what each quality preset leaves to draw in the same generated arena, built
## once per preset (scatter props follow the effects level read when the arena is built): visible
## geometry instances, multimesh instances, shadow-casting instances, particle amounts and lights.
## Low must draw no more than Medium, Medium no more than High.
func _presets(serial: int, seed_value: int, players: int) -> void:
	var label := "seed %d (%d players)" % [seed_value, players]
	var saved: Variant = Settings.get_setting("graphics/preset")
	var counts := {}
	for preset: String in ["low", "medium", "high"]:
		Settings.set_setting("graphics/preset", preset)
		var world := await _load(serial, seed_value, players)
		if world == null:
			_fail("%s: the %s preset arena did not load" % [label, preset])
			break
		_screen.add_child(world)
		await get_tree().process_frame
		counts[preset] = _draw_load(world)
		counts[preset].splat_budget = int(Balance.active().decal_budgets[["low", "medium", "high"].find(preset)])
		print("RENDER_LOAD %s preset %s: %s" % [label, preset, str(counts[preset])])
		world.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	Settings.set_setting("graphics/preset", saved)
	if counts.size() == 3:
		var ordered := true
		for key: String in counts.low:
			ordered = ordered and int(counts.low[key]) <= int(counts.medium[key]) and int(counts.medium[key]) <= int(counts.high[key])
		var share := float(counts.low.multimesh_instances) / maxf(1.0, float(counts.high.multimesh_instances))
		print("RENDER_LOAD %s: Low draws %.0f %% of High's multimesh instances, %d of %d geometry instances, splat budget %d of %d" % [label,
			100.0 * share, int(counts.low.geometry), int(counts.high.geometry), int(counts.low.splat_budget), int(counts.high.splat_budget)])
		if not ordered:
			_fail("%s: a lower preset draws more: %s" % [label, str(counts)])


## PBZ-163: the arena of `seed_value` built through the real loader, or null.
func _load(serial: int, seed_value: int, players: int) -> GeneratedArena:
	var loader := ArenaLoader.new()
	var outcome := {done = false, world = null, error = ""}
	loader.finished.connect(func(w: MatchWorld, e: String) -> void:
		outcome.world = w
		outcome.error = e
		outcome.done = true)
	add_child(loader)
	loader.start({serial = serial, scene = GeneratedArena.SCENE, descriptor = GenDescriptor.create(seed_value, players).to_bytes()})
	var started := Time.get_ticks_msec()
	while not outcome.done and Time.get_ticks_msec() - started < 60000:
		await get_tree().process_frame
	if is_instance_valid(loader):
		loader.queue_free()  # it frees itself once finished
	if outcome.world == null:
		print("RENDER_LOAD seed %d: %s" % [seed_value, str(outcome.error) if outcome.done else "timed out"])
	return outcome.world as GeneratedArena


## PBZ-163: visible geometry instances (multimesh instances counted separately), those casting
## shadows, particle amounts of emitting systems and lights (with shadows) under `root`.
static func _draw_load(root: Node) -> Dictionary:
	var out := {geometry = 0, multimesh_instances = 0, shadow_casters = 0, particles = 0, lights = 0, shadow_lights = 0}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		if node is Node3D and not (node as Node3D).is_visible_in_tree():
			continue
		if node is MultiMeshInstance3D:
			var mm := (node as MultiMeshInstance3D).multimesh
			if mm != null:
				out.multimesh_instances += mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		elif node is GPUParticles3D or node is CPUParticles3D:
			if node.get("emitting"):
				out.particles += int(node.get("amount"))
			continue
		if node is GeometryInstance3D:
			out.geometry += 1
			if (node as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				out.shadow_casters += 1
		elif node is Light3D:
			out.lights += 1
			out.shadow_lights += 1 if (node as Light3D).shadow_enabled else 0
	return out


## Camera positions: four distances before every opening looking into it, one inside every pocket
## (the pass-through view), and every spawn's countdown view.
func _poses(world: GeneratedArena, net: PortalNetwork) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	for i in net.size():
		var frame := net.frames[i]
		var size: Vector3 = net.records[i]["size"]
		var eye_y := minf(size.y * 0.5, 1.6)
		for d in DISTANCES:
			poses.append(Transform3D(frame.basis, frame * Vector3(0.0, eye_y, d)))
		poses.append(Transform3D(frame.basis, frame * Vector3(0.0, eye_y, -POCKET_DEPTH)))
	for k in world.spawn_points_count():
		poses.append(world.respawn_view(k))
	return poses


func _portal_levels(label: String, world: GeneratedArena, views: PortalViews, net: PortalNetwork) -> void:
	var poses := _poses(world, net)
	var screen_px := float(SCREEN.x * SCREEN.y)
	var widest := 0.0
	for i in net.size():
		var size: Vector3 = net.records[i]["size"]
		widest = maxf(widest, size.x / size.y)
	for level in LEVELS:
		Settings.set_setting("graphics/portal_views", level)
		var values: Dictionary = GraphicsSettings.PORTAL_VIEWS[level]
		var budget := int(values.views)
		var cap := int(values.height)
		var share := minf(float(values.scale), float(cap) / float(SCREEN.y)) if budget > 0 else 0.0
		var pass_cap := roundi(share * SCREEN.y)
		# The most this level can ask for: every view at the cap in the widest opening's shape, and
		# the pass-through view at its share of the screen.
		var bound := budget * cap * roundi(cap * widest) + roundi(SCREEN.x * share) * pass_cap
		var usec: Array[float] = []
		var most := {live = 0, passing = 0, viewports = 0, pixels = 0, height = 0, pass_height = 0}
		var with_live := 0
		var problems := PackedStringArray()
		for pose in poses:
			_camera.global_transform = pose
			for f in HOLD_FRAMES:
				await get_tree().process_frame
				usec.append(float(views.stats.usec))
				var live := 0
				var passing := 0
				var pixels := 0
				for viewport: SubViewport in views.find_children("*", "SubViewport", true, false):
					if viewport.is_queued_for_deletion() or viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
						continue
					var cam := viewport.get_camera_3d()
					if cam != null and cam.cull_mask & PortalViews.LIVE_LAYER != 0:
						problems.append("a view camera can show live views (%s)" % viewport.name)
					pixels += viewport.size.x * viewport.size.y
					if str(viewport.name) == "Pass":
						passing += 1
						most.pass_height = maxi(int(most.pass_height), viewport.size.y)
						if viewport.size.y > pass_cap:
							problems.append("pass-through view %d px tall (cap %d)" % [viewport.size.y, pass_cap])
					else:
						live += 1
						most.height = maxi(int(most.height), viewport.size.y)
						if viewport.size.y > cap:
							problems.append("view %d px tall (cap %d)" % [viewport.size.y, cap])
				if live > budget:
					problems.append("%d views live (budget %d)" % [live, budget])
				if passing > (1 if budget > 0 else 0):
					problems.append("%d pass-through views" % passing)
				if views.view_count() > budget + 1:
					problems.append("%d views exist (budget %d)" % [views.view_count(), budget])
				with_live += 1 if live + passing > 0 else 0
				most.live = maxi(int(most.live), live)
				most.passing = maxi(int(most.passing), passing)
				most.viewports = maxi(int(most.viewports), views.view_count())
				most.pixels = maxi(int(most.pixels), pixels)
		var s := _stats(usec)
		print("RENDER_LOAD %s portal views %s (%d views, cap %d px): %d frames over %d positions, %d with a live view; at most %d live + %d pass-through (%d viewports), tallest %d px, pass-through %d px, %.2f Mpx = %.0f %% of the screen's pixels in extra scene passes (bound %.2f Mpx = %.0f %%); planning %.3f ms mean, p95 %.3f, max %.3f" % [
			label, level, budget, cap, usec.size(), poses.size(), with_live, int(most.live), int(most.passing), int(most.viewports), int(most.height),
			int(most.pass_height), int(most.pixels) / 1e6, 100.0 * int(most.pixels) / screen_px, bound / 1e6, 100.0 * bound / screen_px, s.mean / 1000.0,
			s.p95 / 1000.0, s.max / 1000.0])
		if int(most.pixels) > bound:
			problems.append("%d px in views (bound %d)" % [int(most.pixels), bound])
		if not problems.is_empty():
			var unique := {}
			for p in problems:
				unique[p] = true
			_fail("%s portal views %s: %s" % [label, level, ", ".join(PackedStringArray(unique.keys()))])
		if budget > 0 and int(most.live) == 0:
			_fail("%s portal views %s: no live view at any position" % [label, level])
	Settings.set_setting("graphics/portal_views", "off")
	await get_tree().process_frame
	await get_tree().process_frame
	var left := views.find_children("*", "SubViewport", true, false).size()
	if views.view_count() != 0 or left != 0:
		_fail("%s: views left at off (%d, %d SubViewports)" % [label, views.view_count(), left])


func _dense_effects(label: String, world: GeneratedArena, views: PortalViews) -> void:
	Settings.set_setting("graphics/portal_views", "high")
	var poses: Array[Transform3D] = []
	for k in world.spawn_points_count():
		poses.append(world.respawn_view(k))
	var spawns: Array[Vector3] = []
	for marker: Node3D in world.get_node("SpawnPoints").get_children():
		spawns.append(marker.global_position)
	var space := world.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 159
	var ground: Array[Dictionary] = []
	for attempt in GROUND_ATTEMPTS:
		if ground.size() >= GROUND_POINTS:
			break
		var origin := spawns[rng.randi() % spawns.size()] + Vector3(rng.randf_range(-35.0, 35.0), 30.0, rng.randf_range(-35.0, 35.0))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + Vector3.DOWN * 80.0))
		if not hit.is_empty():
			ground.append({point = hit.position, normal = hit.normal})
	if ground.size() < 64:
		_fail("%s: only %d ground points for the splats" % [label, ground.size()])
		return
	var scene := load("res://game/player/player.tscn") as PackedScene
	# Warm-up: the first character, aura and splat make their shared first-use pools.
	var warm := scene.instantiate() as PlayerCharacter
	warm.setup("render-probe-warm", false)
	world.add_child(warm)
	warm.global_position = spawns[0]
	warm.set_aura(BalanceIds.AuraTier.SUPER_GOD_MAN)
	CharacterPaint.of(warm).add_hit(spawns[0] + Vector3(0.0, 1.2, 0.0), Color.RED)
	var warm_marks := PaintMarks.new()
	world.add_child(warm_marks)
	warm_marks.add_splat(ground[0].point, ground[0].normal, Color.RED)
	await get_tree().process_frame
	warm.queue_free()
	warm_marks.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	for level in EFFECT_LEVELS:
		Settings.set_setting("graphics/effects", level)
		await get_tree().process_frame
		# Without the effects first, along the same camera positions (portal views made meanwhile
		# belong to the baseline).
		var idle := await _frames(EFFECT_FRAMES, poses)
		await get_tree().create_timer(BURST_SETTLE_SEC).timeout
		var census_before := _census()
		var nodes_before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var orphans_before := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
		var memory_before := OS.get_static_memory_usage()
		var characters: Array[PlayerCharacter] = []
		for k in CHARACTERS:
			var character := scene.instantiate() as PlayerCharacter
			character.setup("render-probe-%d" % k, false)
			world.add_child(character)
			character.global_position = spawns[k % spawns.size()] + Vector3(0.0, 0.0, 2.0 * floorf(k / float(spawns.size())))
			characters.append(character)
		await get_tree().process_frame
		# The characters alone (rigs, animation, outlines), so the effects' own cost can be told apart.
		var bare := await _frames(EFFECT_FRAMES, poses)
		var colliders := world.find_children("*", "CollisionObject3D", true, false).size()
		var marks := PaintMarks.new()
		marks.configure(Balance.active(), level)
		world.add_child(marks)
		var paint_count := 0
		for character in characters:
			character.set_aura(BalanceIds.AuraTier.SUPER_GOD_MAN)
			var paint := CharacterPaint.of(character)
			for h in CHARACTER_HITS:
				var point := character.global_position + Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.2, 1.7), rng.randf_range(-0.3, 0.3))
				paint.add_hit(point, Color.from_hsv(rng.randf(), 0.9, 1.0), "", -1.0)
			paint_count = maxi(paint_count, paint.count())
		var per_frame := ceili(2.0 * marks.budget / EFFECT_FRAMES)
		var add_usec := 0
		var landed := 0
		var most_active := 0
		var frame_ms: Array[float] = []
		var view_usec: Array[float] = []
		_unlimited(true)
		var last := Time.get_ticks_usec()
		for f in EFFECT_FRAMES:
			var t0 := Time.get_ticks_usec()
			for n in per_frame:
				var g: Dictionary = ground[(landed * 7 + n) % ground.size()]
				marks.add_splat(g.point, g.normal, Color.from_hsv(rng.randf(), 0.9, 1.0))
				landed += 1
			add_usec += Time.get_ticks_usec() - t0
			_camera.global_transform = poses[(f / 20) % poses.size()]
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			frame_ms.append((now - last) / 1000.0)
			last = now
			view_usec.append(float(views.stats.usec))
			most_active = maxi(most_active, marks.active())
		_unlimited(false)
		var particles := 0
		var aura_nodes := 0
		var auras := 0
		for character in characters:
			var aura := character.get_node_or_null("Aura") as AuraEffect
			if aura != null and aura.tier == BalanceIds.AuraTier.SUPER_GOD_MAN:
				auras += 1
				aura_nodes += aura.find_children("*", "", true, false).size()
				for p: GPUParticles3D in aura.find_children("*", "GPUParticles3D", true, false):
					particles += p.amount
		var colliders_after := world.find_children("*", "CollisionObject3D", true, false).size()
		var nodes_full := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var memory_full := OS.get_static_memory_usage()
		var f_stats := _stats(frame_ms)
		var v_stats := _stats(view_usec)
		var seconds := 0.0
		for ms in frame_ms:
			seconds += ms / 1000.0
		print("RENDER_LOAD %s effects %s: %d characters with the top aura (%d nodes, %d particles), character splats %d each (limit %d); scenery splats %d added (%d per frame, %.0f/s), %d drawn (budget %d); uncapped frames %d: %.2f ms mean, p95 %.2f, max %.2f (the characters alone %.2f mean, p95 %.2f, max %.2f; the arena alone %.2f mean, p95 %.2f, max %.2f); portal planning %.3f ms mean, max %.3f; adding a splat %.1f us; nodes %d -> %d; memory %.1f -> %.1f MB; colliders %d -> %d" % [
			label, level, auras, aura_nodes, particles, paint_count, CharacterPaint.MAX_SPLATS, landed, per_frame, landed / maxf(seconds, 0.001), marks.active(),
			marks.budget, frame_ms.size(), f_stats.mean, f_stats.p95, f_stats.max, bare.mean, bare.p95, bare.max, idle.mean, idle.p95, idle.max, v_stats.mean / 1000.0,
			v_stats.max / 1000.0, float(add_usec) / maxf(1.0, landed), nodes_before, nodes_full, memory_before / 1e6, memory_full / 1e6, colliders, colliders_after])
		var problems := PackedStringArray()
		if auras != CHARACTERS:
			problems.append("%d of %d auras at the top tier" % [auras, CHARACTERS])
		if paint_count != CharacterPaint.MAX_SPLATS:
			problems.append("character splats %d (limit %d)" % [paint_count, CharacterPaint.MAX_SPLATS])
		if landed < 2 * marks.budget:
			problems.append("only %d splats added for a budget of %d" % [landed, marks.budget])
		if most_active > marks.budget or marks.active() != marks.budget:
			problems.append("scenery splats %d, at most %d (budget %d)" % [marks.active(), most_active, marks.budget])
		if colliders_after != colliders:
			problems.append("colliders %d -> %d" % [colliders, colliders_after])
		# Fade: past decal_fade_end_seconds every splat is gone.
		var later := PaintMarks._now() + marks.fade_end_sec + 1.0
		marks.update_fade(later)
		var faded_paint := 0
		for character in characters:
			var paint := CharacterPaint.of(character)
			paint.update_fade(later)
			faded_paint += paint.count()
		if marks.active() != 0 or faded_paint != 0:
			problems.append("after the fade %d scenery and %d character splats" % [marks.active(), faded_paint])
		# Reset (death, round end) and removal.
		for character in characters:
			character.set_aura(BalanceIds.AuraTier.NORMAL)
		await get_tree().process_frame
		for character in characters:
			if character.get_node_or_null("Aura") != null:
				problems.append("an aura stayed after the reset")
				break
		for character in characters:
			character.queue_free()
		marks.queue_free()
		await get_tree().create_timer(BURST_SETTLE_SEC).timeout
		var nodes_after := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var orphans_after := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
		print("RENDER_LOAD %s effects %s cleanup: nodes %d -> %d, orphans %d -> %d, memory %.1f MB" % [label, level, nodes_before, nodes_after,
			orphans_before, orphans_after, OS.get_static_memory_usage() / 1e6])
		if nodes_after > nodes_before + NODE_ALLOWANCE or orphans_after > orphans_before:
			problems.append("nodes %d -> %d, orphans %d -> %d after removal (added %s)" % [nodes_before, nodes_after, orphans_before, orphans_after,
				_census_change(census_before, _census())])
		if not problems.is_empty():
			_fail("%s effects %s: %s" % [label, level, ", ".join(problems)])


## Uncapped frame durations (wall clock, ms) over `count` frames while the camera cycles through `poses`.
func _frames(count: int, poses: Array[Transform3D]) -> Dictionary:
	var times: Array[float] = []
	_unlimited(true)
	var last := Time.get_ticks_usec()
	for f in count:
		_camera.global_transform = poses[(f / 20) % poses.size()]
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	_unlimited(false)
	return _stats(times)


## No frame limit while measuring (see the header), or back to 60 FPS with the headless sleep.
func _unlimited(on: bool) -> void:
	Engine.max_fps = 0 if on else 60
	OS.low_processor_usage_mode_sleep_usec = 0 if on else 6900


## Nodes in the tree by parent name and class.
func _census() -> Dictionary:
	var counts := {}
	for node in get_tree().root.find_children("*", "", true, false):
		var key := "%s/%s" % [node.get_parent().name, node.get_class()]
		counts[key] = int(counts.get(key, 0)) + 1
	return counts


static func _census_change(before: Dictionary, after: Dictionary) -> String:
	var change := {}
	for key: String in after:
		var d := int(after[key]) - int(before.get(key, 0))
		if d != 0:
			change[key] = d
	for key: String in before:
		if not after.has(key):
			change[key] = -int(before[key])
	return str(change)


static func _stats(values: Array[float]) -> Dictionary:
	if values.is_empty():
		return {mean = 0.0, p95 = 0.0, max = 0.0}
	var sorted := values.duplicate()
	sorted.sort()
	var total := 0.0
	for v in values:
		total += v
	return {mean = total / values.size(), p95 = sorted[mini(sorted.size() - 1, int(sorted.size() * 0.95))], max = sorted[-1]}
