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
## PBZ-089 (GEN-01, GEN-14, GEN-17; generation.md "Descriptor replication and signature
## verification"): an arena of the session (a MatchArena record: a serial and a match id, in a
## session) is decided by the host. Its `arbiter` (MatchArena) takes the host's result as the
## arena (`host_resolved`: the resolved descriptor is replicated; a failed generation gets a new
## seed, `retry`), and a client generates the same request meanwhile, then waits for the host's resolved descriptor and builds its own
## result only when the descriptors are identical (same candidate, fallback flag and signature).
## Otherwise (a mismatch, a local generation failure) it receives the host's layout once
## (ArenaLayout through MatchArena) and builds that; a refused, invalid or late transfer, or no
## resolution from the host in time, fails the load, and MatchArena reports it explicitly and
## reconnects this PC (MatchArena.load_failed). A client that becomes the host while it waits
## decides the arena itself. Each stage is reported to the host for the per-player status.
##
## cancel() (a newer arena, a teardown, leaving the match) discards the result: generation cannot
## be interrupted, so the loader stays until its task ends (bounded: at most `generation_attempts`
## + 1 candidates of `generation_work_budget` work units), waits for it and frees what it built.
## Leaving the tree (application exit) waits for a running task.

signal finished(world: MatchWorld, error: String)

## Loading stages; GENERATING, CHECKING, TRANSFERRING and FAILED are reported to the host
## (MatchArena per-player status).
enum Stage { IDLE, SCENE, GENERATING, CHECKING, TRANSFERRING, FAILED, DONE }

## Client: the longest wait for the host's resolved descriptor once this PC generated the arena.
const RESOLUTION_TIMEOUT_MSEC := 60000
## Client: the longest wait for the host's layout transfer.
const LAYOUT_TIMEOUT_MSEC := 20000
## Generation restarts allowed when the host's resolution names another request (the host gave a
## failed seed a new one, MatchArena.MAX_REGENERATIONS) before the load fails.
const MAX_RESTARTS := 4

## Developer test aids (e2e; never set by the game): arena serials whose client verification
## treats this PC's own result as a mismatch (a nondeterministic generator), and the number of the
## host's next generations that fail (an unbuildable seed).
static var test_mismatch: Array[int] = []
static var test_fail_generation := 0

## The record being loaded and its arena serial (0 = not an arena of the session).
var arena: Dictionary = {}
var serial := 0
## The request or descriptor generated last, and its result.
var descriptor: GenDescriptor
var result: GenResult
## PBZ-089: the host's resolved descriptor the built arena matches (clients), the authority
## (null = a standalone load: build what is generated) and the current stage.
var resolved: GenDescriptor
var arbiter: Arbiter
var stage := Stage.IDLE
## PBZ-089 diagnostics: built from the host's transferred layout (its size), why this PC's own
## generation was not used, how often the request changed.
var from_layout := false
var layout_bytes := 0
var mismatch := ""
var restarts := 0
## Wall time of generation (all runs), of the layout transfer and of building the nodes (ms).
var generate_ms := 0.0
var transfer_ms := 0.0
var build_ms := 0.0
var cancelled := false
## The client's waits (the constants; tests shorten them).
var resolution_timeout_msec := RESOLUTION_TIMEOUT_MSEC
var layout_timeout_msec := LAYOUT_TIMEOUT_MSEC

var _task := -1
var _scene_path := ""
var _generator: ArenaGenerator
var _started_usec := 0
var _deadline := 0
var _transfer_started := 0
var _done := false


## PBZ-089: the session's authority over the arena being loaded (MatchArena); tests substitute
## their own.
class Arbiter:
	extends RefCounted

	## This PC decides the arena (the host).
	func is_host() -> bool:
		return Session.is_host

	## Host: this PC generated `made` for arena `arena_serial`. {} = build it; {retry = descriptor
	## bytes} = generate that request instead; {error} = give up.
	func host_resolved(arena_serial: int, made: GenResult) -> Dictionary:
		return MatchArena.host_resolved(arena_serial, made)

	## The host's resolved descriptor bytes of arena `arena_serial` (empty until it is resolved).
	func resolution(arena_serial: int) -> PackedByteArray:
		return MatchArena.resolution(arena_serial)

	## Client: asks the host for its layout of arena `arena_serial`.
	func request_layout(arena_serial: int) -> void:
		MatchArena.request_layout(arena_serial)

	## Client: {} while the layout transfer runs, then {definition, bytes} or {error}.
	func layout(arena_serial: int) -> Dictionary:
		return MatchArena.layout(arena_serial)

	## This PC's loading stage (ArenaLoader.Stage), for the host's per-player status.
	func progress(arena_serial: int, loading_stage: int) -> void:
		MatchArena.report_progress(arena_serial, loading_stage)

	## The load failed: MatchArena reports it and recovers (after the loader has finished).
	func failed(arena_serial: int, error: String) -> void:
		MatchArena.load_failed.call_deferred(arena_serial, error)


## True when `scene_path` is the generated arena (the descriptor decides its content).
static func is_generated(scene_path: String) -> bool:
	return scene_path == GeneratedArena.SCENE


func _init() -> void:
	name = "ArenaLoader"
	set_process(false)


## Starts loading `arena_record` (call once, after adding the loader to the tree or before). An
## arena of the session (a MatchArena record: a serial and a match id, in a session) gets
## MatchArena as its arbiter unless one was set; any other record is a standalone load.
func start(arena_record: Dictionary) -> void:
	arena = arena_record
	serial = int(arena.get("serial", 0))
	_scene_path = str(arena.get("scene", ""))
	var bytes: Variant = arena.get("descriptor", PackedByteArray())
	if bytes is PackedByteArray and not (bytes as PackedByteArray).is_empty():
		var problem := GenDescriptor.decode_error(bytes)
		if problem != "":
			_finish.call_deferred(null, "The arena descriptor is invalid (%s)." % problem)
			return
		if not is_generated(_scene_path):
			_scene_path = GeneratedArena.SCENE
		if arbiter == null and serial > 0 and int(arena.get("match", 0)) > 0 and Session.is_in_session():
			arbiter = Arbiter.new()
		_generator = ArenaGenerator.standard()  # reads the active configuration on this thread
		_generate_from(GenDescriptor.from_bytes(bytes))
	elif is_generated(_scene_path):
		_finish.call_deferred(null, "The generated arena has no descriptor.")
		return
	else:
		var problem := ResourceLoader.load_threaded_request(_scene_path)
		if problem != OK:
			_finish.call_deferred(null, "The match scene '%s' could not be loaded (error %d)." % [_scene_path, problem])
			return
		stage = Stage.SCENE
	set_process(true)


## Discards the result; the loader frees itself once its task has ended.
func cancel() -> void:
	cancelled = true
	for connection: Dictionary in finished.get_connections():
		finished.disconnect(connection.callable)
	if _task < 0 and not is_queued_for_deletion():
		set_process(false)
		queue_free()


## "generating", "checking", "receiving the layout" (F3 and logs).
static func stage_text(loading_stage: int) -> String:
	match loading_stage:
		Stage.GENERATING:
			return "generating"
		Stage.CHECKING:
			return "checking"
		Stage.TRANSFERRING:
			return "receiving the layout"
		Stage.FAILED:
			return "failed"
	return "loading"


func _generate_from(request: GenDescriptor) -> void:
	descriptor = request
	result = null
	_set_stage(Stage.GENERATING)
	_started_usec = Time.get_ticks_usec()
	_task = WorkerThreadPool.add_task(_generate, false, "Painting Ball Z arena generation")


## Worker thread: only the generator and its own data (no nodes, no engine state).
func _generate() -> void:
	var started := Time.get_ticks_usec()
	var made := _generator.reproduce(descriptor) if descriptor.is_resolved() else _generator.generate(descriptor)
	made.elapsed_usec = Time.get_ticks_usec() - started  # the generator reads no clock itself
	result = made


func _process(_delta: float) -> void:
	if _done:
		return
	match stage:
		Stage.GENERATING:
			if not WorkerThreadPool.is_task_completed(_task):
				return
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1
			generate_ms += (Time.get_ticks_usec() - _started_usec) / 1000.0
			if cancelled:
				_finish(null, "cancelled")
				return
			_after_generation()
		Stage.CHECKING:
			_check()
		Stage.TRANSFERRING:
			_poll_layout()
		Stage.SCENE:
			_poll_scene()


func _poll_scene() -> void:
	var status := ResourceLoader.load_threaded_get_status(_scene_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		_finish(null, "The match scene '%s' could not be loaded (status %d)." % [_scene_path, status])
		return
	var scene := ResourceLoader.load_threaded_get(_scene_path) as PackedScene
	var world := scene.instantiate() as MatchWorld if scene != null else null
	_finish(world, "" if world != null else "The match scene '%s' is not a match world." % _scene_path)


func _after_generation() -> void:
	if arbiter == null:
		if not result.ok():
			_fail("%s (%s)" % [GenResult.FAILURE_NOTICE, result.error])
			return
		_build(result.descriptor, result.definition, result.summary())
	elif arbiter.is_host():
		_host_decide()
	else:
		_set_stage(Stage.CHECKING)
		_deadline = Time.get_ticks_msec() + resolution_timeout_msec
		_check()


## Host: MatchArena takes this PC's result as the arena (or replaces a failed seed).
func _host_decide() -> void:
	if test_fail_generation > 0:
		test_fail_generation -= 1
		var simulated := GenResult.new()
		simulated.descriptor = descriptor
		simulated.error = "simulated generation failure (test)"
		result = simulated
	var answer := arbiter.host_resolved(serial, result)
	if cancelled:
		_finish(null, "cancelled")  # the host replaced the arena meanwhile
		return
	if answer.has("retry"):
		_restart(answer.retry)
	elif answer.has("error"):
		_fail(str(answer.error))
	elif not result.ok():
		_fail("%s (%s)" % [GenResult.FAILURE_NOTICE, result.error])
	else:
		resolved = result.descriptor
		_build(result.descriptor, result.definition, result.summary())


func _restart(bytes: Variant) -> void:
	restarts += 1
	if restarts > MAX_RESTARTS or not bytes is PackedByteArray or GenDescriptor.decode_error(bytes) != "":
		_fail("the arena request changed too often")
		return
	_generate_from(GenDescriptor.from_bytes(bytes))


## Client: compares this PC's result with the host's resolved descriptor once it is known.
func _check() -> void:
	if arbiter.is_host():
		_host_decide()  # this PC became the host while it waited: it decides the arena now
		return
	var bytes := arbiter.resolution(serial)
	if bytes.is_empty():
		if Time.get_ticks_msec() > _deadline:
			_fail("the host did not confirm the arena within %.1f s" % (resolution_timeout_msec / 1000.0))
		return
	var host_view := GenDescriptor.from_bytes(bytes)
	if host_view == null:
		_fail("the host's arena descriptor is invalid")
		return
	if host_view.request_bytes() != descriptor.request_bytes():
		_restart(bytes)  # the host gave the arena another seed, or this PC had another request: reproduce it
		return
	resolved = host_view
	var own := result.ok() and result.descriptor.to_bytes() == bytes
	if own and test_mismatch.has(serial):
		test_mismatch.erase(serial)
		own = false
		mismatch = "simulated mismatch (test)"
	if own:
		_build(resolved, result.definition, result.summary())
		return
	if mismatch == "":
		mismatch = result.error if not result.ok() else "candidate %d%s, signature %s; the host's candidate %d%s, signature %s" % [
			result.descriptor.attempt, " (fallback)" if result.descriptor.fallback else "", result.descriptor.signature.hex_encode(),
			host_view.attempt, " (fallback)" if host_view.fallback else "", host_view.signature.hex_encode()]
	AppLog.warn("arena", "Arena %d: this PC did not reproduce the host's arena (%s); requesting the host's layout." % [serial, mismatch])
	_set_stage(Stage.TRANSFERRING)
	_transfer_started = Time.get_ticks_msec()
	_deadline = _transfer_started + layout_timeout_msec
	arbiter.request_layout(serial)


## Client: the host's layout transfer (one per load).
func _poll_layout() -> void:
	if arbiter.is_host():
		_host_decide()  # promoted while receiving: nobody to receive from; the host decides
		return
	var got := arbiter.layout(serial)
	if got.has("definition"):
		from_layout = true
		layout_bytes = int(got.get("bytes", 0))
		transfer_ms = float(Time.get_ticks_msec() - _transfer_started)
		_build(resolved, got.definition, "seed %s · %d players · layout received from the host (%.1f KB, %.0f ms) after %s" % [
			GenDescriptor.seed_text(resolved.seed_value), resolved.players, layout_bytes / 1024.0, transfer_ms, mismatch])
	elif got.has("error"):
		_fail("the host's layout could not be used (%s)" % got.error)
	elif Time.get_ticks_msec() > _deadline:
		_fail("the host's layout did not arrive within %.1f s" % (layout_timeout_msec / 1000.0))


func _build(arena_descriptor: GenDescriptor, definition: Dictionary, summary: String) -> void:
	var started := Time.get_ticks_usec()
	var scene := load(GeneratedArena.SCENE) as PackedScene
	var world := scene.instantiate() as GeneratedArena if scene != null else null
	if world == null:
		_fail("The generated arena scene could not be loaded.")
		return
	var problem := world.setup(arena_descriptor, definition, summary)
	build_ms = (Time.get_ticks_usec() - started) / 1000.0
	if problem != "":
		world.free()
		_fail("%s (%s)" % [GenResult.FAILURE_NOTICE, problem])
		return
	world.from_layout = from_layout
	stage = Stage.DONE
	_finish(world, "")


func _set_stage(next: Stage) -> void:
	stage = next
	if arbiter != null and next in [Stage.GENERATING, Stage.CHECKING, Stage.TRANSFERRING]:
		arbiter.progress(serial, next)


func _fail(error: String) -> void:
	stage = Stage.FAILED
	if arbiter != null and not cancelled:
		arbiter.failed(serial, error)
	_finish(null, error)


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
