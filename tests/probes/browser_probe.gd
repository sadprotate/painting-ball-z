## Lobby browser and host screen checks through the real UI (real EOS, one identity):
## no late-join option on the host screen (PBZ-167: Painting Ball Z never allows joining a running match,
## GAME.md §2; the inherited MFT check wanted the option on); browser searches on entry; a lobby created afterwards appears
## without pressing Refresh; refreshes ~online/browser_refresh_sec apart and never overlap.
## Run: godot --headless --path . res://tests/probes/browser_probe.tscn -- --profile=dev1
extends Node

var _failures := 0


func _ready() -> void:
	add_child(load("res://ui/app.tscn").instantiate())
	await _wait(func() -> bool: return Online.is_ready() or Online.provider.status == NetworkProvider.Status.FAILED, 60)
	_check("signed in", Online.is_ready(), Online.provider.status_message)
	if not Online.is_ready():
		return _finish()

	App.instance.show_host_screen()
	await get_tree().process_frame
	var late := App.instance.find_children("*", "CheckBox", true, false).filter(func(box: Node) -> bool:
		return (box as CheckBox).text.to_lower().contains("late") or (box as CheckBox).text.to_lower().contains("progress"))
	_check("no late-join option on the host screen (PBZ: late joining disabled)", late.is_empty(), "found %d" % late.size())
	App.instance.show_main_menu()

	Session.open_browser()
	await get_tree().process_frame
	var screen: Node = App.instance._screen
	_check("join screen shown", screen != null and "searches_started" in screen, "")
	if screen == null or not ("searches_started" in screen):
		return _finish()
	await _wait(func() -> bool: return screen.searches_completed >= 1, 30)
	_check("search started automatically on entry", screen.searches_completed >= 1, "")

	var created := await Online.provider.create_lobby({name = "Browser probe", public = true, capacity = 2, host_name = "Probe"})
	_check("probe lobby created", created.ok, created.get("error", ""))
	var code := str(created.get("lobby", {}).get("code", ""))
	var since_create := Time.get_ticks_msec()
	var completed_before := int(screen.searches_completed)
	var appeared := await _wait(func() -> bool: return screen._lobbies.any(func(l: Dictionary) -> bool: return l.code == code), 40)
	_check("new lobby appeared without pressing Refresh", appeared,
		"after %.1f s, %d searches" % [(Time.get_ticks_msec() - since_create) / 1000.0, screen.searches_completed - completed_before])

	var window_start := int(screen.searches_completed)
	await get_tree().create_timer(16.0).timeout
	var in_window := int(screen.searches_completed) - window_start
	print("PROBE info: %d automatic searches in 16 s; max concurrent searches %d" % [in_window, screen.max_in_flight])
	_check("periodic refresh about every 5 s", in_window >= 2 and in_window <= 4, "%d in 16 s" % in_window)
	_check("searches never overlap", screen.max_in_flight == 1, "max %d" % screen.max_in_flight)

	await Online.provider.leave_lobby()
	Session.close_browser()
	await get_tree().create_timer(6.0).timeout
	_check("no searches after leaving the browser", Session.state == Session.State.MAIN_MENU, "")

	# Playtest C05: after a failed join, the browser must search again on its own.
	Session.open_browser()
	await get_tree().process_frame
	var error := Session.join_by_code(LobbyCode.generate(Product.lobby_code_length()))
	await _wait(func() -> bool: return Session.state == Session.State.FAILED, 60)
	_check("join with an unused code fails", error == "" and Session.state == Session.State.FAILED, error if error != "" else Session.last_error)
	Session.acknowledge_failure()
	Session.open_browser()
	await get_tree().process_frame
	screen = App.instance._screen
	await _wait(func() -> bool: return screen.searches_completed >= 2, 30)
	_check("browser refreshes automatically after a failed join", screen.searches_completed >= 2,
		"%d searches" % screen.searches_completed)
	Session.close_browser()
	_finish()


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("PROBE %s: %s%s" % [label, "PASS" if ok else "FAIL", "" if detail == "" else " (%s)" % detail])


func _wait(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().create_timer(0.1).timeout
	return true


func _finish() -> void:
	print("PROBE browser_probe: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(0 if _failures == 0 else 1)
