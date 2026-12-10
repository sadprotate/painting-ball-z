extends SceneTree
## PBZ-175 delivery check: starts a solo match from an exported pack and plays it into combat,
## headless, so the exported content (not the project folder) is shown to load a generated arena,
## spawn the player and run the phases. Not exported (tests/). Usage: copy the project's debug EOS
## library and its dependencies (addons/epic-online-services-godot/bin/windows/
## libeosg.windows.template_debug.dev.x86_64.dll, EOSSDK-Win64-Shipping.dll, x64/xaudio2_9redist.dll)
## beside the console engine of the same Godot version (Godot on Windows looks for an extension
## library beside the executable when its listed path is missing; remove them afterwards), then:
##   <godot> --headless --main-pack <build>/PBZ.pck -s <repo>/tests/probes/export_match_smoke.gd
##       -- --profile=dev7 --provider=enet --solo-start
## The pack's scripts, scenes and resources are the exported ones; the engine binary and the EOS
## library variant are not (PBZ.exe itself is smoke-tested separately, PBZ-172).
## Failed approaches (PBZ-175): without those libraries every script depending on the EOS classes
## fails to compile; the exported PBZ.exe ignores `-s` (a release template runs the game itself).
## Autoloads are reached by node path: a -s script compiles before they are registered. Without
## App, nothing builds the match world, so this script does it the way the e2e harness does
## (`session_e2e.gd` `_build_world_without_app`): ArenaLoader from the match's arena record, then
## Session.report_loaded.
## Prints EXPORT_MATCH PASS or EXPORT_MATCH FAIL: <reason>; exit code 0 or 1.

const LOBBY := 4  # Session.State.LOBBY
const LOADING := 6  # Session.State.LOADING
const COMBAT := 4  # PhaseMachine.Phase.COMBAT
const PLAY_SEC := 5.0
const ARENA_LOADER := "res://game/arena/arena_loader.gd"

var _holder := Node.new()
var _loader: Node = null
var _built: Node = null
var _load_error := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var reason: String = await _check()
	print("EXPORT_MATCH %s" % ("PASS" if reason == "" else "FAIL: " + reason))
	quit(0 if reason == "" else 1)


func _wait(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await process_frame
	return bool(condition.call())


func _check() -> String:
	var online = root.get_node("Online")
	var session = root.get_node("Session")
	var phases = root.get_node("MatchPhases")
	var world = root.get_node("WorldSync")
	var arenas = root.get_node("MatchArena")
	print("EXPORT_MATCH pack: %s" % ProjectSettings.get_setting("application/config/name"))
	_holder.name = "ExportSmokeWorld"
	root.add_child(_holder)
	session.state_changed.connect(func(_state: int) -> void: _build_world.call_deferred())
	arenas.arena_changed.connect(func() -> void: _build_world.call_deferred())
	if not await _wait(func() -> bool: return online.is_ready(), 30):
		return "provider not ready"
	session.host_lobby({name = "Export smoke", public = false, capacity = 2, late_join = false})
	if not await _wait(func() -> bool: return session.state == LOBBY, 20):
		return "no lobby (state %d)" % session.state
	session.set_ready(true)
	var refusal: String = session.start_match()
	if refusal != "":
		return "start refused: " + refusal
	var started := Time.get_ticks_msec()
	if not await _wait(func() -> bool: return phases.machine.phase == COMBAT or _load_error != "", 120):
		return "combat not reached (phase %d)" % phases.machine.phase
	if _load_error != "":
		return "the match world could not be built: " + _load_error
	print("EXPORT_MATCH combat after %.1f s (generation, overview and countdown)" % ((Time.get_ticks_msec() - started) / 1000.0))
	if not await _wait(func() -> bool: return world.local_player() != null, 5):
		return "no local player"
	var player: Node3D = world.local_player()
	var arena: Node = world.world  # WorldSync.world, the attached MatchWorld
	if arena == null or arena != _built:
		return "the built arena is not the attached match world"
	print("EXPORT_MATCH arena %s (%d nodes), player at %s" % [arena.describe() if arena.has_method("describe") else arena.name, _count(arena), player.global_position])
	await create_timer(PLAY_SEC).timeout
	if phases.machine.phase != COMBAT or world.local_player() == null or not player.global_position.is_finite():
		return "combat did not continue for %.0f s" % PLAY_SEC
	return ""


## Builds the match load's arena once the session is loading and its record is known.
func _build_world() -> void:
	var session = root.get_node("Session")
	var record: Dictionary = root.get_node("MatchArena").match_arena()
	if _loader != null or _built != null or session.state != LOADING or record.is_empty():
		return
	_loader = (load(ARENA_LOADER) as GDScript).new()
	_loader.finished.connect(func(built: Node, error: String) -> void:
		_loader = null
		if built == null:
			_load_error = error
			return
		_built = built
		_holder.add_child(built)
		session.report_loaded.call_deferred())
	_holder.add_child(_loader)
	_loader.start(record)


func _count(node: Node) -> int:
	if node == null:
		return 0
	var total := 1
	for child in node.get_children():
		total += _count(child)
	return total
