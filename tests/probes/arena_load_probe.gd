extends Node
## PBZ-157 (TESTING.md PERF-07 "worst accepted candidate ... no unresponsive loading"; generation.md
## "Representative and adversarial seed sweep"): loads generated arenas through the real ArenaLoader,
## headless, and measures what a player's machine does meanwhile: generation on the worker thread
## while frames keep running, the longest frame of the whole load (node building runs on the main
## thread) and the time to build the nodes. Meant for the slowest seeds a sweep reports
## (tools/gen_sweep.gd), not a gameplay test.
##   godot --headless --path . res://tests/probes/arena_load_probe.tscn -- --profile=dev8 --provider=none --arenas=<seed>:<players>[,<seed>:<players>…]
## A check fails when loading fails, when generation took longer than a few frames but no frame ran
## meanwhile, or when one frame took MAX_FRAME_MS or more. Exit 0 = all checks passed.

## A frame that long would show as a frozen loading screen; Windows calls a window unresponsive
## after 5 s. Measured frames are tens of milliseconds (generation.md).
const MAX_FRAME_MS := 500.0
const LOAD_TIMEOUT_MS := 60000

var failures: PackedStringArray = []


func _ready() -> void:
	var arenas: Array[Vector2i] = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--arenas="):
			for item in arg.trim_prefix("--arenas=").split(",", false):
				arenas.append(Vector2i(int(item.get_slice(":", 0)), int(item.get_slice(":", 1))))
	if arenas.is_empty():
		print("ARENA_LOAD no arenas given (--arenas=<seed>:<players>,…)")
		get_tree().quit(2)
		return
	for k in arenas.size():
		await _load(k + 1, arenas[k].x, arenas[k].y)
	print("ARENA_LOAD %d arenas loaded, %d failures %s" % [arenas.size(), failures.size(), str(failures)])
	get_tree().quit(0 if failures.is_empty() else 1)


func _load(serial: int, seed_value: int, players: int) -> void:
	var loader := ArenaLoader.new()
	var outcome := {done = false, world = null, error = "", generate_ms = 0.0, build_ms = 0.0}
	# The loader frees itself right after `finished`: its timings are read in the handler.
	loader.finished.connect(func(w: MatchWorld, e: String) -> void:
		outcome.world = w
		outcome.error = e
		outcome.generate_ms = loader.generate_ms
		outcome.build_ms = loader.build_ms
		outcome.done = true)
	add_child(loader)
	var request := GenDescriptor.create(seed_value, players)
	var started := Time.get_ticks_usec()
	loader.start({serial = serial, scene = GeneratedArena.SCENE, descriptor = request.to_bytes()})
	var frames := 0
	var longest_ms := 0.0
	var last := started
	while not outcome.done and Time.get_ticks_usec() - started < LOAD_TIMEOUT_MS * 1000:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		longest_ms = maxf(longest_ms, (now - last) / 1000.0)
		last = now
		frames += 1
	var generate_ms := float(outcome.generate_ms)
	var build_ms := float(outcome.build_ms)
	var world := outcome.world as GeneratedArena
	var label := "seed %d (%d players)" % [seed_value, players]
	var summary := world.generation_summary if world != null else str(outcome.error if outcome.done else "timed out")
	print("ARENA_LOAD %s: generation %.0f ms on a worker over %d frames, nodes %.0f ms, longest frame %.0f ms, total %.0f ms · %s" % [label,
		generate_ms, frames, build_ms, longest_ms, (Time.get_ticks_usec() - started) / 1000.0, summary])
	if world == null:
		failures.append("%s: %s" % [label, summary])
	elif generate_ms > 100.0 and frames < 3:
		failures.append("%s: no frames ran during %.0f ms of generation" % [label, generate_ms])
	elif longest_ms >= MAX_FRAME_MS:
		failures.append("%s: a frame took %.0f ms" % [label, longest_ms])
	if world != null:
		world.free()
	if is_instance_valid(loader):
		loader.queue_free()
	await get_tree().process_frame
