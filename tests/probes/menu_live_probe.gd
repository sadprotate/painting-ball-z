## SES-12 (PBZ-127): menus never pause the live match. Hosts alone over ENet (development solo
## start), plays at once, then opens the in-match menu and the settings window on top of it and
## checks, while they are open: the scene tree is not paused and the time scale is 1, the round
## timer keeps counting down at real speed, physics keeps stepping, the session stays ACTIVE and
## gameplay input is blocked (App.gameplay_input_allowed); after closing both, input is allowed
## again. Runs headless (no window, no mouse capture needed):
##   godot --headless --path . res://tests/probes/menu_live_probe.tscn -- --profile=dev7 --provider=enet
## ENet: never beside an e2e run (one port). Exit 0 = PASS.
extends Node

const OPEN_SEC := 3.0

var _failures := PackedStringArray()
var _physics_steps := 0


func _physics_process(_delta: float) -> void:
	_physics_steps += 1


func _ready() -> void:
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 3600.0}  # PBZ-051: play at once (developer test timings)
	add_child(load("res://ui/app.tscn").instantiate())
	await _wait(1.5)
	Session.host_lobby({name = "Menu probe", public = false, capacity = 2, late_join = false})
	await _until(func() -> bool: return Session.state == Session.State.LOBBY, 10.0)
	Session.set_ready(true)
	await _wait(0.3)
	MatchSetup.solo_cli = true  # PBZ-177: development-only solo start
	Session.start_match()
	await _until(func() -> bool: return Session.state == Session.State.ACTIVE and MatchPhases.controls_live(), 40.0)
	await _wait(1.0)
	_check(Session.state == Session.State.ACTIVE and MatchPhases.controls_live(), "the match is live (%s)" % MatchPhases.describe())
	_check(App.instance.gameplay_input_allowed(), "gameplay input allowed before any menu")
	var app := App.instance
	app._open_escape_menu()
	app.open_settings()
	await _wait(0.2)
	var left_before := MatchPhases.left_ms()
	var steps_before := _physics_steps
	var started := Time.get_ticks_msec()
	await _wait(OPEN_SEC)
	var wall := float(Time.get_ticks_msec() - started)
	var counted := left_before - MatchPhases.left_ms()
	_check(app._escape_menu != null and app._settings != null, "the in-match menu and the settings window are open")
	_check(not get_tree().paused and is_equal_approx(Engine.time_scale, 1.0), "tree not paused, time scale 1")
	_check(absf(counted - wall) < 400.0, "the round timer counted %.0f ms during %.0f ms with the menus open" % [counted, wall])
	var expected_steps := wall / 1000.0 * Engine.physics_ticks_per_second
	_check(_physics_steps - steps_before > expected_steps * 0.7, "physics kept stepping (%d steps, about %.0f expected)" % [_physics_steps - steps_before, expected_steps])
	_check(Session.state == Session.State.ACTIVE and MatchPhases.controls_live(), "the match stays live (%s)" % MatchPhases.describe())
	_check(not app.gameplay_input_allowed(), "gameplay input blocked while a menu is open")
	(app._settings as SettingsPanel)._close()
	await _wait(0.3)
	_check(not app.gameplay_input_allowed(), "gameplay input still blocked under the in-match menu")
	app._close_escape_menu()
	await _wait(0.3)
	_check(app.gameplay_input_allowed(), "gameplay input allowed again after closing both")
	Session.leave()
	await _until(func() -> bool: return Session.state == Session.State.MAIN_MENU, 15.0)
	print("MENU_LIVE %d failures %s" % [_failures.size(), _failures])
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
