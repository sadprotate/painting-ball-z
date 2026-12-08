class_name ArenaLoader
extends Node
## PBZ-088 (PROCEDURAL_GENERATION.md §15 "Generation runs in the loading phase", GEN-15, GEN-17;
## generation.md "Arena instantiation and teardown"): builds one match world without blocking
## frames, for the world loaders (App, e2e harness). An arena record (MatchArena.current_arena():
## {serial, round, scene, descriptor, match}) names either a scene (a hand-made map: threaded
## resource load) or, with `descriptor` (GenDescriptor bytes), a generated arena: the generator
## runs on a WorkerThreadPool task (a resolved descriptor is reproduced, an unresolved request
## generated), then GeneratedArena.setup builds its nodes on the main thread. `finished` delivers
## the world (not yet in the tree) or an error; the loader then frees itself.
##
## cancel() (a newer arena, a teardown, leaving the match) discards the result: generation cannot
## be interrupted, so the loader stays until its task ends (bounded: at most `generation_attempts`
## + 1 candidates of `generation_work_budget` work units), waits for it and frees what it built.
## Leaving the tree (application exit) waits for a running task.

signal finished(world: MatchWorld, error: String)

## The record being loaded, its descriptor (generated arenas) and the generation result.
var arena: Dictionary = {}
var descriptor: GenDescriptor
var result: GenResult
## Wall time of the generation task and of building the nodes (ms).
var generate_ms := 0.0
var build_ms := 0.0
var cancelled := false

var _task := -1
var _scene_path := ""
var _generator: ArenaGenerator
var _started_usec := 0
var _done := false


## True when `scene_path` is the generated arena (the descriptor decides its content).
static func is_generated(scene_path: String) -> bool:
	return scene_path == GeneratedArena.SCENE


func _init() -> void:
	name = "ArenaLoader"
	set_process(false)


## Starts loading `arena_record` (call once, after adding the loader to the tree or before).
func start(arena_record: Dictionary) -> void:
	arena = arena_record
	_scene_path = str(arena.get("scene", ""))
	var bytes: Variant = arena.get("descriptor", PackedByteArray())
	if bytes is PackedByteArray and not (bytes as PackedByteArray).is_empty():
		var problem := GenDescriptor.decode_error(bytes)
		if problem != "":
			_finish.call_deferred(null, "The arena descriptor is invalid (%s)." % problem)
			return
		descriptor = GenDescriptor.from_bytes(bytes)
		if not is_generated(_scene_path):
			_scene_path = GeneratedArena.SCENE
		_generator = ArenaGenerator.standard()  # reads the active configuration on this thread
		_started_usec = Time.get_ticks_usec()
		_task = WorkerThreadPool.add_task(_generate, false, "Painting Ball Z arena generation")
	elif is_generated(_scene_path):
		_finish.call_deferred(null, "The generated arena has no descriptor.")
		return
	else:
		var problem := ResourceLoader.load_threaded_request(_scene_path)
		if problem != OK:
			_finish.call_deferred(null, "The match scene '%s' could not be loaded (error %d)." % [_scene_path, problem])
			return
	set_process(true)


## Discards the result; the loader frees itself once its task has ended.
func cancel() -> void:
	cancelled = true
	for connection: Dictionary in finished.get_connections():
		finished.disconnect(connection.callable)
	if _task < 0 and not is_queued_for_deletion():
		set_process(false)
		queue_free()


## Worker thread: only the generator and its own data (no nodes, no engine state).
func _generate() -> void:
	var started := Time.get_ticks_usec()
	var made := _generator.reproduce(descriptor) if descriptor.is_resolved() else _generator.generate(descriptor)
	made.elapsed_usec = Time.get_ticks_usec() - started  # the generator reads no clock itself
	result = made


func _process(_delta: float) -> void:
	if _done:
		return
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		generate_ms = (Time.get_ticks_usec() - _started_usec) / 1000.0
		if cancelled:
			_finish(null, "cancelled")
			return
		_build_generated()
		return
	var status := ResourceLoader.load_threaded_get_status(_scene_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		_finish(null, "The match scene '%s' could not be loaded (status %d)." % [_scene_path, status])
		return
	var scene := ResourceLoader.load_threaded_get(_scene_path) as PackedScene
	var world := scene.instantiate() as MatchWorld if scene != null else null
	_finish(world, "" if world != null else "The match scene '%s' is not a match world." % _scene_path)


func _build_generated() -> void:
	if not result.ok():
		_finish(null, "%s (%s)" % [GenResult.FAILURE_NOTICE, result.error])
		return
	var started := Time.get_ticks_usec()
	var scene := load(GeneratedArena.SCENE) as PackedScene
	var world := scene.instantiate() as GeneratedArena if scene != null else null
	if world == null:
		_finish(null, "The generated arena scene could not be loaded.")
		return
	var problem := world.setup(result.descriptor, result.definition, result.summary())
	build_ms = (Time.get_ticks_usec() - started) / 1000.0
	if problem != "":
		world.free()
		_finish(null, "%s (%s)" % [GenResult.FAILURE_NOTICE, problem])
		return
	_finish(world, "")


func _finish(world: MatchWorld, error: String) -> void:
	if _done:
		return
	_done = true
	set_process(false)
	if cancelled:
		if world != null:
			world.free()
	else:
		finished.emit(world, error)
	if is_inside_tree():
		queue_free()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)  # bounded generation; never leak the task
		_task = -1
