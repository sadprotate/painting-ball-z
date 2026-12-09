## PBZ-129 (GAME.md 8.3, ECO-08): the shop panel in a real match. Hosts alone over ENet
## (development solo start, short test timings), plays round 1 to its end and checks: no shop
## panel during combat or the results, the panel opens by itself with the shop phase, the wallet
## shown is the paid reward, selecting an upgrade spends nothing, Buy through the panel spends
## exactly the price and raises one level (host decision, purchase feedback), Tab opens and closes
## the scoreboard over the shop, Ready through the
## panel ends the shop at once (everyone ready) and the panel closes with the phase; the next
## round starts with the bought level. Headless:
##   godot --headless --path . res://tests/probes/shop_ui_probe.tscn -- --profile=dev7 --provider=enet
## ENet: never beside an e2e run (one port). Exit 0 = PASS.
extends Node

var _failures := PackedStringArray()


func _ready() -> void:
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 3.0, results = 1.0, shop = 60.0}
	add_child(load("res://ui/app.tscn").instantiate())
	await _wait(1.5)
	Session.host_lobby({name = "Shop probe", public = false, capacity = 2, late_join = false})
	await _until(func() -> bool: return Session.state == Session.State.LOBBY, 10.0)
	Session.set_ready(true)
	await _wait(0.3)
	MatchSetup.solo_cli = true  # PBZ-177: development-only solo start
	Session.start_match()
	await _until(func() -> bool: return Session.state == Session.State.ACTIVE and MatchPhases.controls_live(), 40.0)
	_check(MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not ShopPanel.is_open(), "round 1 in combat, no shop panel (%s)" % MatchPhases.describe())
	await _until(func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.RESULTS, 20.0)
	_check(not ShopPanel.is_open(), "no shop panel during the round results")
	await _until(func() -> bool: return ShopPanel.is_open(), 10.0)
	await _wait(0.6)
	var panel := ShopPanel.current()
	var me := Session.local_user_id()
	var wallet := Economy.money(me)
	_check(panel != null and MatchPhases.phase() == PhaseMachine.Phase.SHOP and not App.instance.gameplay_input_allowed(),
		"the shop panel opened with the shop phase; gameplay input blocked")
	if panel == null:
		_finish()
		return
	_check(wallet > 0 and panel._money.text == ShopOffers.money_text(wallet), "the panel shows the paid wallet (%s)" % panel._money.text)
	var balance := Balance.active()
	var choice := -1
	for spec: UpgradeSpec in balance.upgrades:
		if balance.purchase_refusal(spec.id, 0, wallet) == BalanceIds.Refusal.OK and (choice < 0 or balance.next_price(spec.id, 0) < balance.next_price(choice as BalanceIds.Upgrade, 0)):
			choice = int(spec.id)
	_check(choice >= 0, "something is affordable with %s" % ShopOffers.money_text(wallet))
	var category := -1
	for i in panel._categories.size():
		if choice in panel._categories[i].ids:
			category = i
	panel._tabs[category].pressed.emit()
	await _wait(0.2)
	panel.select(choice)
	await _wait(0.3)
	var price := balance.next_price(choice as BalanceIds.Upgrade, 0)
	_check(Economy.money(me) == wallet and Builds.level_of(me, choice as BalanceIds.Upgrade) == 0 and not panel._buy.disabled,
		"selecting %s spends nothing; Buy offered for %s" % [balance.spec(choice as BalanceIds.Upgrade).label, ShopOffers.money_text(price)])
	panel._buy.pressed.emit()
	await _wait(0.5)
	_check(Economy.money(me) == wallet - price and Builds.level_of(me, choice as BalanceIds.Upgrade) == 1 and panel._status.text.begins_with("Bought"),
		"Buy spent exactly %s and raised one level (%s)" % [ShopOffers.money_text(price), panel._status.text])
	_press(&"player_management")
	await _wait(0.3)
	var scoreboard := App.instance._player_panel
	_check(scoreboard != null and scoreboard.get_index() > panel.get_index() and ShopPanel.is_open(), "Tab opens the scoreboard over the shop")
	_press(&"player_management")
	await _wait(0.3)
	_check(App.instance._player_panel == null and ShopPanel.is_open() and panel._on_top(), "Tab closes the scoreboard; the shop stays open")
	panel._ready_button.pressed.emit()
	await _until(func() -> bool: return MatchPhases.phase() != PhaseMachine.Phase.SHOP, 10.0)
	await _wait(0.3)
	_check(MatchPhases.phase() != PhaseMachine.Phase.SHOP and MatchPhases.left_ms() >= 0.0, "Ready ended the shop at once (%s)" % MatchPhases.describe())
	_check(not ShopPanel.is_open(), "the shop panel closed with the shop phase")
	await _until(func() -> bool: return MatchPhases.controls_live(), 40.0)
	_check(MatchPhases.controls_live() and Builds.level_of(me, choice as BalanceIds.Upgrade) == 1 and App.instance.gameplay_input_allowed(),
		"round 2 plays with the bought level; gameplay input allowed again (%s)" % MatchPhases.describe())
	_finish()


func _finish() -> void:
	Session.leave()
	await _until(func() -> bool: return Session.state == Session.State.MAIN_MENU, 15.0)
	print("SHOP_UI %d failures %s" % [_failures.size(), _failures])
	get_tree().quit(0 if _failures.is_empty() else 1)


## A press and release of `action` through the input pipeline (_input handlers see it).
func _press(action: StringName) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		await get_tree().process_frame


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
