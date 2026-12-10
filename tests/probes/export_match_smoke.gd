extends SceneTree
## PBZ-175 delivery check: starts a solo match from an exported pack and plays it into combat,
## headless, so the exported content (not the project folder) is shown to load a generated arena,
## spawn the player and run the phases. Not exported (tests/). Intended use, with the exported
## executable itself (NOT RUN in PBZ-175: hosting listens on UDP from the build's own path, which can
## raise a Windows Firewall prompt, so it waits for the owner):
##   PBZ.exe --headless -s <repo>/tests/probes/export_match_smoke.gd
##       -- --dev-tools --profile=dev7 --provider=enet --solo-start
## Failed approach (PBZ-175): the console engine with `--main-pack PBZ.pck` cannot load the exported
## EOS library (it looks for the editor variant inside the pack), so every script depending on it
## fails to compile and the arena never loads; that says nothing about the export.
## Autoloads are reached by node path: a -s script compiles before they are registered.
## Prints EXPORT_MATCH PASS or EXPORT_MATCH FAIL: <reason>; exit code 0 or 1.

const LOBBY := 4  # Session.State.LOBBY
const COMBAT := 4  # PhaseMachine.Phase.COMBAT
const PLAY_SEC := 5.0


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
	print("EXPORT_MATCH pack: %s" % ProjectSettings.get_setting("application/config/name"))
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
	if not await _wait(func() -> bool: return phases.machine.phase == COMBAT, 120):
		return "combat not reached (phase %d)" % phases.machine.phase
	print("EXPORT_MATCH combat after %.1f s (generation, overview and countdown)" % ((Time.get_ticks_msec() - started) / 1000.0))
	if not await _wait(func() -> bool: return world.local_player() != null, 5):
		return "no local player"
	var player: Node3D = world.local_player()
	var arena: Node = world.world  # WorldSync.world, the attached MatchWorld
	print("EXPORT_MATCH arena scene %s (%d nodes), player at %s" % [arena.scene_file_path if arena else "<none>", _count(arena), player.global_position])
	if arena == null or arena.scene_file_path != str(ProjectSettings.get_setting("game/match_scene")):
		return "the match scene is not the generated arena"
	await create_timer(PLAY_SEC).timeout
	if phases.machine.phase != COMBAT or world.local_player() == null or not player.global_position.is_finite():
		return "combat did not continue for %.0f s" % PLAY_SEC
	return ""


func _count(node: Node) -> int:
	if node == null:
		return 0
	var total := 1
	for child in node.get_children():
		total += _count(child)
	return total
