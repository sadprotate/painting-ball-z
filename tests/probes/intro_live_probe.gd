## GEN-13, GEN-17 (PBZ-138): the round's intro in a real match through the App. Hosts alone over
## ENet (development solo start) with short test timings (overview 4 s, countdown 1 s, round 3 s,
## results 1.5 s, shop 0.5 s, two maps) and checks:
##   - the overview opens by itself over the generated arena: the cinematic camera is the current
##     one, placed on its orbit for the overview's progress and turning; the card names the arena and
##     shows its seed; the status plates are hidden; gameplay input is off and nobody can move;
##   - at the countdown the overview closes, its camera is freed, the player's camera is current
##     again and the centre shows the count; live play shows "GO!" and gameplay input is back;
##   - between rounds the loading screen covers the view while the next arena loads;
##   - round 2's overview circles the new arena;
##   - PBZ-140: round 1's results show the settled round with every player's row; after round 2 the
##     final results show with the host's buttons and the cursor free; the host's Next Cycle opens the
##     continuation shop and closes them.
## Runs headless (no window needed):
##   godot --headless --path . res://tests/probes/intro_live_probe.tscn -- --profile=dev7 --provider=enet
## ENet: never beside an e2e run (one port). Exit 0 = PASS.
extends Node

var _failures := PackedStringArray()


func _ready() -> void:
	MatchPhases.test_timings = {overview = 4.0, countdown = 1.0, round = 3.0, results = 1.5, shop = 0.5, maps = 2}
	add_child(load("res://ui/app.tscn").instantiate())
	await _wait(1.5)
	Session.host_lobby({name = "Intro probe", public = false, capacity = 2, late_join = false})
	await _until(func() -> bool: return Session.state == Session.State.LOBBY, 10.0)
	Session.set_ready(true)
	await _wait(0.3)
	MatchSetup.solo_cli = true  # PBZ-177: development-only solo start
	Session.start_match()
	await _until(func() -> bool: return CinematicPanel.is_open(), 60.0)
	await _wait(0.5)
	var app := App.instance
	var hud := app.hud()
	var panel := CinematicPanel.current()
	var first_world := WorldSync.world
	_check(panel != null and MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, "the overview opened by itself (%s)" % MatchPhases.describe())
	if panel == null or hud == null:
		_finish()
		return
	var cam := panel.camera
	var at := CinematicPanel.progress()
	_check(is_instance_valid(cam) and get_viewport().get_camera_3d() == cam and cam.get_parent() == first_world and first_world is GeneratedArena,
		"the cinematic camera is current, in the generated arena")
	_check(is_instance_valid(cam) and cam.global_position.distance_to(ArenaCinematic.orbit(cam.frame, at[0]).origin) < 1.5,
		"the camera is on its orbit for the overview's progress (t %.2f)" % at[0])
	var seed_text := GenDescriptor.seed_text((first_world as GeneratedArena).descriptor.seed_value)
	_check(panel._name.text != "" and panel._seed.text == "SEED " + seed_text and panel.fact_count() == 8,
		"the card: %s, %s, 8 facts" % [panel._name.text, panel._seed.text])
	_check(not hud.status.visible and not app.gameplay_input_allowed() and not MatchPhases.controls_live(),
		"status plates hidden, gameplay input off, controls locked during the overview")
	var before := cam.global_position
	await _wait(1.0)
	var turned := 0.0
	if is_instance_valid(cam):
		var c: Vector3 = cam.frame.center
		turned = rad_to_deg(absf(Vector2(before.x - c.x, before.z - c.z).angle_to(Vector2(cam.global_position.x - c.x, cam.global_position.z - c.z))))
	_check(turned > 60.0 and turned < 120.0, "the camera turned %.0f degrees in 1 s of a 4 s overview" % turned)
	# The countdown.
	await _until(func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.COUNTDOWN, 10.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var own := CinematicPanel.player_camera()
	_check(not CinematicPanel.is_open() and not is_instance_valid(cam) and own != null and get_viewport().get_camera_3d() == own,
		"at the countdown the overview closed, its camera was freed and the player's camera is current")
	_check(hud._countdown.text == "1", "the centre counts down (%s)" % hud._countdown.text)
	var saw_go := false
	while MatchPhases.phase() != PhaseMachine.Phase.COMBAT and Session.state == Session.State.ACTIVE:
		await get_tree().process_frame
	for i in 10:
		saw_go = saw_go or hud._countdown.text == "GO!"
		await get_tree().process_frame
	_check(saw_go and app.gameplay_input_allowed() and MatchPhases.controls_live(), "live play: GO!, gameplay input back, controls live")
	# PBZ-140: the round's results once the settlement has arrived.
	await _until(func() -> bool: return RoundResultsPanel.is_open(), 20.0)
	var results := RoundResultsPanel.current()
	_check(results != null and MatchPhases.phase() == PhaseMachine.Phase.RESULTS and results.row_count() == 1 and results._outcome.text != ""
		and not hud.status.visible and results._next.text.begins_with("SHOP OPENS IN"),
		"round 1's results: %s, 1 row, %s" % [results._outcome.text if results else "?", results._next.text if results else "?"])
	# Between rounds: the loading screen.
	await _until(func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.LOADING, 20.0)
	_check(not RoundResultsPanel.is_open(), "the round's results closed with their phase")
	var shown_frames := 0
	var frames := 0
	while MatchPhases.phase() == PhaseMachine.Phase.LOADING and Session.state == Session.State.ACTIVE and frames < 2000:
		frames += 1
		hud = app.hud()
		if hud != null and hud.loading.visible and not hud.status.visible:
			shown_frames += 1
		await get_tree().process_frame
	_check(frames > 0 and shown_frames == frames, "the loading screen covered %d of the %d frames of the next arena's load" % [shown_frames, frames])
	# Round 2's overview over the new arena.
	await _until(func() -> bool: return CinematicPanel.is_open() and is_instance_valid(CinematicPanel.current().camera), 20.0)
	var second := CinematicPanel.current()
	_check(second != null and WorldSync.world != first_world and second.camera.get_parent() == WorldSync.world and second._round.text == "ROUND 2/2",
		"round 2's overview circles the new arena (%s, %s)" % [second._round.text if second else "?", second._name.text if second else "?"])
	# PBZ-140: after the cycle's last map, the final results and the host's choice.
	await _until(func() -> bool: return FinalResultsPanel.is_open(), 30.0)
	await _wait(0.3)
	var final := FinalResultsPanel.current()
	_check(final != null and MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS and final._host_box.visible and final.player_rows() == 1
		and final._result.text != "" and not app.gameplay_input_allowed() and get_viewport().gui_get_focus_owner() == final._next_cycle,
		"the final results: %s, the host's buttons with Next Cycle focused, the cursor free" % (final._result.text if final else "?"))
	if final != null:
		final._next_cycle.pressed.emit()
	await _until(func() -> bool: return ShopPanel.is_open(), 10.0)
	await get_tree().process_frame
	_check(MatchPhases.phase() == PhaseMachine.Phase.SHOP and MatchPhases.continues_cycle() and not FinalResultsPanel.is_open(),
		"the host's Next Cycle opened the continuation shop and closed the final results")
	_finish()


func _finish() -> void:
	Session.leave()
	await _until(func() -> bool: return Session.state == Session.State.MAIN_MENU, 15.0)
	print("INTRO_LIVE %d failures %s" % [_failures.size(), _failures])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failures.append(what)


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _until(condition: Callable, timeout: float) -> void:
	var start := Time.get_ticks_msec()
	while not condition.call() and Time.get_ticks_msec() - start < timeout * 1000.0:
		await get_tree().process_frame
