## PBZ-130 (UI-04): the arcade HUD in a real match. Hosts alone over ENet (development solo start)
## and checks the status plates against the game's own state while it changes: round and clock,
## score and money; hopper and gas after shots (predicted ammunition), the reload row while a
## reload runs and the full hopper after it; the empty-hopper warning; jump pips; a dodge spends
## a pip, shows the recovery time and the pip comes back. Headless:
##   godot --headless --path . res://tests/probes/hud_live_probe.tscn -- --profile=dev7 --provider=enet
## ENet: never beside an e2e run (one port). Exit 0 = PASS.
extends Node

var _failures := PackedStringArray()


func _ready() -> void:
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 3600.0}
	add_child(load("res://ui/app.tscn").instantiate())
	await _wait(1.5)
	Session.host_lobby({name = "HUD probe", public = false, capacity = 2, late_join = false})
	await _until(func() -> bool: return Session.state == Session.State.LOBBY, 10.0)
	Session.set_ready(true)
	await _wait(0.3)
	MatchSetup.solo_cli = true  # PBZ-177: development-only solo start
	Session.start_match()
	await _until(func() -> bool: return Session.state == Session.State.ACTIVE and MatchPhases.controls_live() and WorldSync.local_player() != null, 40.0)
	await _wait(1.0)
	var hud := App.instance.hud()
	var status: HudStatus = hud.status if hud else null
	var player := WorldSync.local_player()
	if status == null or player == null:
		_check(false, "a HUD and a local player")
		_finish()
		return
	var me := Session.local_user_id()
	var cap := Builds.loadout(me).hopper_capacity()
	var gas_cap := Builds.loadout(me).gas_capacity()
	_check(status.visible and status._gear_plate.visible and status._move_plate.visible and status._round.text == "ROUND 1/%d" % MatchPhases.machine.maps
		and status._clock.text.contains(":") and status._money.text == ShopOffers.money_text(Economy.money(me)) and status._score.text == str(ScoreLedger.points(me)),
		"plates shown: %s %s, score %s, money %s" % [status._round.text, status._clock.text, status._score.text, status._money.text])
	_check(status._paint.text == "%d/%d" % [cap, cap] and status._gas.text == "%d/%d" % [gas_cap, gas_cap] and status._gas_caption.text == "GAS · CO2"
		and not status._reload_row.visible and status.warning.text == "", "full hopper and tank: %s, %s (%s)" % [status._paint.text, status._gas.text, status._gas_caption.text])
	var interval := Builds.loadout(me).shot_interval()
	var fired := 0
	for i in 3:
		if Markers.fire_local(player, Session.host_msec()):
			fired += 1
		await _wait(interval + 0.1)
	await _wait(0.2)
	var ammo := Markers.local_now()
	_check(fired == 3 and ammo != null and ammo.paint == cap - 3 and status._paint.text == "%d/%d" % [ammo.paint, cap]
		and status._gas.text == "%d/%d" % [ammo.gas, gas_cap] and is_equal_approx(status._paint_bar.value, ammo.paint),
		"after %d shots the HUD shows %s and %s" % [fired, status._paint.text, status._gas.text])
	Markers.reload_local(player)
	await _wait(0.15)
	_check(status._reload_row.visible and status._reload.text.ends_with(" s") and status._reload_bar.value > 0.0 and status._reload_bar.value < 1.0,
		"reload row while reloading (%s, %.2f)" % [status._reload.text, status._reload_bar.value])
	await _wait(Builds.loadout(me).reload_seconds() + 0.3)
	_check(not status._reload_row.visible and status._paint.text == "%d/%d" % [cap, cap], "hopper full after the reload (%s)" % status._paint.text)
	_check(status._jumps.total() == player.stats.jump_charges and status._jumps.available() == player.jump_charges_left(),
		"jump pips %d of %d" % [status._jumps.available(), status._jumps.total()])
	var dodges := player.dodge_charges
	var dodged := player.try_dodge(-player.global_basis.z)
	await _wait(0.15)
	_check(dodged and status._dodges.available() == dodges - 1 and status._dodge_time.text.ends_with(" S"),
		"a dodge spends a pip (%d of %d, %s to recover)" % [status._dodges.available(), status._dodges.total(), status._dodge_time.text])
	await _wait(player.stats.dodge_cooldown + 0.3)
	_check(status._dodges.available() == status._dodges.total() and status._dodge_time.text == "", "the dodge pip came back")
	# Empty the hopper for real: the host gives this build the fastest marker and an electric hopper
	# (a test build; no purchase), then the probe fires until the prediction is empty.
	Builds.set_levels(me, {BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.ELECTRIC_FEED: 1})
	await _wait(0.3)
	var fast := Builds.loadout(me).shot_interval()
	var start := Time.get_ticks_msec()
	while Markers.local_now().paint > 0 and Time.get_ticks_msec() - start < 15000:
		Markers.fire_local(player, Session.host_msec())
		await _wait(fast + 0.01)
	await _wait(0.15)
	var empty := Markers.local_now()
	_check(empty.paint == 0 and status.warning.text != "" and status.warning.text == HudStatus.warning_text(empty)
		and (status.warning.text.begins_with("HOPPER EMPTY") or status.warning.text.begins_with("OUT OF GAS")) and status._paint.text == "0/%d" % cap,
		"empty hopper: %s, warning \"%s\"" % [status._paint.text, status.warning.text])
	Markers.reload_local(player)
	await _wait(Builds.loadout(me).reload_seconds() + 0.3)
	# The fast build may also have emptied the tank (gas use is per shot): then "OUT OF GAS" rightly stays.
	var after := Markers.local_now()
	_check(not status.warning.text.begins_with("HOPPER EMPTY") and status.warning.text == HudStatus.warning_text(after)
		and status._paint.text == "%d/%d" % [cap, cap] and status._gas.text == "%d/%d" % [after.gas, gas_cap],
		"reloaded: the hopper warning cleared (%s, gas %s, warning \"%s\")" % [status._paint.text, status._gas.text, status.warning.text])
	_finish()


func _finish() -> void:
	Session.leave()
	await _until(func() -> bool: return Session.state == Session.State.MAIN_MENU, 15.0)
	print("HUD_LIVE %d failures %s" % [_failures.size(), _failures])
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
