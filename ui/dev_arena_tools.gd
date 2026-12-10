class_name DevArenaTools
extends RefCounted
## PBZ-154 (TESTING.md DEV-03, GEN-05; PROCEDURAL_GENERATION.md §15 "F5 developer menu";
## testing_diagnostics.md "Developer menu (F5) and inspection (F4)"): the developer menu's arena
## tools, read-only and local to this PC (the arena definition is identical on every peer):
##   - report(): the arena this PC plays: descriptor (seed token, generator version, players, profile,
##     candidate or fallback, signature), size, bounds, gravity, every spawn slot with its refill
##     station, the reach record (shares of the usable surface by the easiest movement that reaches
##     it, listed regions by tag), portals with their route tags, hazards and features by kind,
##     objectives, loot by kind (hidden loot counted: developer view only), generation summary
##     and the overview camera's circle against the playable bounds;
##   - the connectivity probe: rebuilds the arena's recorded candidate from its descriptor on a
##     worker thread (ArenaGenerator.reproduce: every validation stage again, spawn routes and
##     reachability included) and compares its signature with the one played, so a probe that
##     passes shows the arena reproduces here and every spawn keeps its baseline route to the main
##     area under the arena's gravity (GEN-05). It never touches the played world;
##   - the seed test: generates any seed (typed, or a random one) for the session's player count on
##     a worker thread and reports the generator's result: the accepted candidate or fallback, each
##     rejected candidate with its stage and reason, stage notes and work, reachability.
## One job at a time; the developer menu polls it (DevTools) and shows its lines.

## The worker job (-1 = none): its kind ("probe" or "test"), generator, input and output (the
## worker writes only `_made`).
var _task := -1
var _kind := ""
var _generator: ArenaGenerator
var _input: GenDescriptor
var _made: GenResult
var _started_usec := 0


func running() -> bool:
	return _task >= 0


## The connectivity probe of `world` on a worker thread. "" = started, else why not.
func start_probe(world: MatchWorld) -> String:
	var arena := world as GeneratedArena
	if arena == null or arena.descriptor == null:
		return "No generated arena on this PC (a hand-made map has no generation record)."
	if not arena.descriptor.is_resolved():
		return "This arena's descriptor has no recorded candidate."
	return _start("probe", arena.descriptor.copy())


## Generates seed `text` ("" = a random seed) for `players` (2–8) on a worker thread, without
## building or changing anything: the result, rejections and reachability are reported. "" =
## started, else why not.
func start_test(text: String, players: int) -> String:
	var seed_value := GenDescriptor.random_seed() if text.strip_edges() == "" else GenDescriptor.parse_seed(text)
	if seed_value < 0:
		return "Not a seed: a seed code, a number or a phrase of at most %d characters." % GenDescriptor.MAX_PHRASE
	return _start("test", GenDescriptor.create(seed_value, clampi(players, GenDescriptor.MIN_PLAYERS, GenDescriptor.MAX_PLAYERS)))


func _start(kind: String, input: GenDescriptor) -> String:
	if running():
		return "A generation check is already running."
	_kind = kind
	_input = input
	_made = null
	_generator = ArenaGenerator.standard()  # reads the active configuration on this thread
	_started_usec = Time.get_ticks_usec()
	_task = WorkerThreadPool.add_task(_work, false, "Painting Ball Z developer generation check")
	return ""


## Worker thread: the generator and its own data only.
func _work() -> void:
	_made = _generator.reproduce(_input) if _kind == "probe" else _generator.generate(_input)


## The job's report once it finished (then the job is over), else [] while it runs or none ran.
func poll() -> PackedStringArray:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return PackedStringArray()
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var elapsed_ms := (Time.get_ticks_usec() - _started_usec) / 1000
	return probe_lines(_made, _input, elapsed_ms) if _kind == "probe" else test_lines(_made, elapsed_ms)


## Waits for a running job (teardown: the worker must not outlive its owner).
func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


static func probe_lines(made: GenResult, expected: GenDescriptor, elapsed_ms: int) -> PackedStringArray:
	var lines := PackedStringArray()
	if made == null or not made.ok():
		lines.append("Connectivity probe FAILED after %d ms: %s" % [elapsed_ms, made.error if made != null else "no result"])
		if made != null:
			lines.append_array(made.rejection_lines())
		return lines
	lines.append("Connectivity probe PASSED in %d ms: seed %s reproduced on this PC, signature %s… matches the arena played." % [elapsed_ms,
		GenDescriptor.seed_text(expected.seed_value), expected.signature.slice(0, 4).hex_encode()])
	var spawns: Array = made.definition.get("spawns", [])
	lines.append("Spawns: %d slots, each with a validated baseline route to the main area at gravity ×%s." % [spawns.size(),
		GenSelectionStage.gravity_text(float(made.definition.get("gravity", 1.0)))])
	lines.append_array(reach_lines(made.definition))
	return lines


## A seed test: the generator's report (summary, every rejected candidate with its reason, stage
## notes, work) and, when an arena was accepted, its size, spawns and reachability.
static func test_lines(made: GenResult, elapsed_ms: int) -> PackedStringArray:
	if made == null:
		return PackedStringArray(["Seed test: no result after %d ms." % elapsed_ms])
	var lines := PackedStringArray(["Seed test (%d ms): %s" % [elapsed_ms, made.summary()]])
	var report := made.report()
	lines.append_array(report.slice(1))
	if made.ok():
		var d := made.definition
		lines.append("Accepted: %s · %d spawn slots · gravity ×%s" % [ArenaFacts.map_name(d, made.descriptor.seed_value),
			(d.get("spawns", []) as Array).size(), GenSelectionStage.gravity_text(float(d.get("gravity", 1.0)))])
		lines.append_array(reach_lines(d))
	return lines


## The arena this PC plays, as report lines.
static func report(world: MatchWorld) -> PackedStringArray:
	if world == null:
		return PackedStringArray(["No arena loaded on this PC."])
	var lines := PackedStringArray()
	var box := world.playable_bounds
	var arena := world as GeneratedArena
	if arena == null or arena.definition.is_empty():
		lines.append("Hand-made map %s: no generation record." % WorldSync.map_identity().get_file())
		lines.append("Playable bounds: %s" % _box_text(box))
		lines.append(camera_line(world))
		return lines
	var d := arena.definition
	lines.append("Arena: %s" % arena.describe())
	lines.append("Descriptor: %s" % (arena.descriptor.describe() if arena.descriptor != null else "none"))
	lines.append("Playable bounds: %s · gravity ×%s · built in %d ms%s" % [_box_text(box), GenSelectionStage.gravity_text(float(d.get("gravity", 1.0))),
		arena.build_usec / 1000, " · from the host's layout" if arena.from_layout else ""])
	lines.append(camera_line(arena))
	var spawns: Array = d.get("spawns", [])
	var slots := PackedStringArray()
	for spawn: Variant in spawns:
		if spawn is Dictionary:
			var p: Variant = (spawn as Dictionary).get("position")
			slots.append("%d at %s" % [int((spawn as Dictionary).get("slot", -1)), _vec_text(p) if p is Vector3 else "?"])
	lines.append("Spawns (%d, each with a gas refill station): %s" % [spawns.size(), ", ".join(slots)])
	lines.append_array(reach_lines(d))
	var counts := ArenaFacts.kind_counts(d)
	var kinds := PackedStringArray()
	var names: Array = counts.keys()
	names.sort()
	for kind: Variant in names:
		kinds.append("%s %d" % [kind, int(counts[kind])])
	lines.append("Hazards and features: %s" % (", ".join(kinds) if not kinds.is_empty() else "none"))
	lines.append("Objectives: %s" % ArenaFacts.objective_text(arena.objectives))
	lines.append("Loot (developer view, hidden kinds included): %s" % loot_counts(arena.loot))
	if arena.generation_summary != "":
		lines.append("Generation: %s" % arena.generation_summary)
	return lines


## The overview camera's circle (ArenaCinematic): its distance and heights, and whether every point
## of it stays inside the playable bounds and above the terrain.
static func camera_line(world: MatchWorld) -> String:
	var f := ArenaCinematic.frame_of(world)
	var low := INF
	var high := -INF
	var inside := true
	for k in 17:
		var eye := ArenaCinematic.orbit(f, k / 16.0).origin
		low = minf(low, eye.y)
		high = maxf(high, eye.y)
		inside = inside and world.playable_bounds.has_point(eye)
	return "Overview camera: circle of %.0f m around %s at %.0f–%.0f m (terrain top %.0f m) · %s the playable bounds" % [float(f.distance),
		_vec_text(f.center), low, high, float(f.top), "inside" if inside else "OUTSIDE"]


## "Reach: main 0.82, baseline 0.95, skilled 0.98, upgrade 1.00 of the usable surface · regions listed:
## walk 1, baseline 3" and the portals' route tags.
static func reach_lines(d: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	for key: String in ["reach", "routes"]:
		var record: Variant = d.get(key)
		if not record is Dictionary:
			continue
		var shares: Dictionary = (record as Dictionary).get("shares", {})
		var share_parts := PackedStringArray()
		for mode: String in ["main", "baseline", "skilled", "upgrade"]:
			if shares.has(mode):
				share_parts.append("%s %.2f" % [mode, float(shares[mode])])
		var tags := {}
		for region: Variant in (record as Dictionary).get("regions", []):
			if region is Dictionary:
				var tag := str((region as Dictionary).get("tag", "?"))
				tags[tag] = int(tags.get(tag, 0)) + 1
		var tag_parts := PackedStringArray()
		for tag: String in tags:
			tag_parts.append("%s %d" % [tag, int(tags[tag])])
		lines.append("%s: %s of the usable surface · regions listed: %s" % ["Reach" if key == "reach" else "Routes with portals",
			", ".join(share_parts) if not share_parts.is_empty() else "?", ", ".join(tag_parts) if not tag_parts.is_empty() else "none"])
		var portals: Variant = (record as Dictionary).get("portals")
		if portals is Array and not (portals as Array).is_empty():
			var portal_parts := PackedStringArray()
			for p: Variant in portals:
				if p is Dictionary:
					portal_parts.append("%s %s" % [str((p as Dictionary).get("id", "?")), str((p as Dictionary).get("tag", "?"))])
			lines.append("Portals: %s" % ", ".join(portal_parts))
	if lines.is_empty():
		lines.append("Reach: no record")
	return lines


## "loose 6, chest 2, stash 1" (every kind, hidden ones too: developer view).
static func loot_counts(loot: Dictionary) -> String:
	var counts := {}
	for item: Variant in (loot.get("items", []) if loot.get("items") is Array else []):
		if item is Dictionary:
			var kind := str((item as Dictionary).get("kind", "?"))
			counts[kind] = int(counts.get(kind, 0)) + 1
	var parts := PackedStringArray()
	for kind: String in LootKit.KINDS:
		if counts.has(kind):
			parts.append("%s %d" % [kind, int(counts[kind])])
	return ", ".join(parts) if not parts.is_empty() else "none"


static func _box_text(box: AABB) -> String:
	return "%.0f × %.0f × %.0f m around %s" % [box.size.x, box.size.y, box.size.z, _vec_text(box.get_center())]


static func _vec_text(v: Vector3) -> String:
	return "(%.1f, %.1f, %.1f)" % [v.x, v.y, v.z]
