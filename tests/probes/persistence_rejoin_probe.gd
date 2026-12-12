extends "res://tests/e2e/session_e2e.gd"
## Batch 02: reuse the ENet harness, but restart the client process with its same profile.
## Seed retained per-peer initialization markers to exercise a reused transport handle.
## Two runs cover individual/shared income. No real EOS or independent-PC claim.

func _configure_persistence() -> void:
	Session.match_scene_override = GRAYBOX_MAP
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 6.0, results = 0.5,
		shop = 120.0, maps = 2, respawn = 0.0, protection = 0.0}

func _persistence_state(user: String) -> String:
	var e: Dictionary = Session.roster.get(user, {})
	return var_to_str([user, e.get("order"), e.get("spawn"), Groups.team_of(user), Groups.color_of(user),
		Economy.money(user), Builds.encode(Builds.levels_of(user)), ScoreLedger.points(user, true),
		GameState.round_id(), Economy.paid_round, Economy.money(Session.host_entry().get("user_id", ""))])

func _host_play() -> bool:
	_configure_persistence()
	_clear_marks()
	var options := MatchOptions.new()
	options.shared_income = _args.has("--e2e-shared")
	if not await _host_until_active(true, true, options): return false
	var user := _other_user()
	if not _inject_points(user, 12): return false
	if not await _step("persistence: shop", func() -> bool: return Shop.is_open(), 20): return false
	if not Economy.host_credit(user, 1000): return false
	_mark("buy_go")
	if await _mark_wait("bought", 20) != "OK": return false
	var expected := _persistence_state(user)
	var old_peer := Session.peer_for_user(user)
	var accepted := int(Shop.stats.accepted)
	_mark("expected", expected)
	_mark("old_peer", str(old_peer))
	_mark("crash_go")
	if not await _step("persistence: reserved", func() -> bool: return Session.is_away(user), 30): return false
	if _persistence_state(user) != expected: return false
	# A transport handle is not an identity. Model a retained marker for the incoming
	# connection; the fresh process has no replicas, even when a handle was sent before.
	multiplayer.peer_authenticating.connect(func(peer: int) -> void:
		Builds._sent_peers[peer] = true
		Groups._sent_peers[peer] = true
		for node in get_tree().root.get_children():
			if node is GameSystem:
				node._sent_peers[peer] = true
	)
	_mark("reserved")
	if await _mark_wait("returned", 70) != expected: return false
	if Session.peer_for_user(user) == old_peer or _persistence_state(user) != expected: return false
	# Retry the already-paid settlement: no credit or build change, in either income mode.
	if Economy.host_pay_round(Economy.paid_round): return false
	if await _mark_wait("replayed", 15) != "OK": return false
	await get_tree().create_timer(0.5).timeout
	if _persistence_state(user) != expected or int(Shop.stats.accepted) != accepted or not Economy.audit(): return false
	_mark("verified")
	if await _mark_wait("done", 10) != "OK": return false
	return Session.end_session() == ""

func _client_play() -> bool:
	_configure_persistence()
	if not _args.has("--e2e-return"):
		if not await _client_until_active(true): return false
		await _mark_wait("buy_go", 30)
		var answers: Array = []
		Shop.purchase_result.connect(func(id: int, level: int, code: int) -> void: answers.append([id, level, code]))
		for id in [BalanceIds.Upgrade.MARKER_TIER, BalanceIds.Upgrade.MOVE_SPEED, BalanceIds.Upgrade.HOPPER_CAPACITY]:
			if await _shoprec_buy(id, answers) != BalanceIds.Refusal.OK: return false
		_mark("bought", "OK")
		await _mark_wait("crash_go", 20)
		_log("PERSISTENCE initial client deliberately killed; reserved identity must survive")
		OS.kill(OS.get_process_id())
		return false
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 30): return false
	var code := await _read_code()
	if code == "" or Session.rejoin_last() != "": return false
	if not await _step("cold rejoin complete", func() -> bool:
			return Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and WorldSync.local_player() != null, 60): return false
	var expected := await _mark_wait("expected", 5)
	if not await _step("exact identity/slot/team/colour/wallet/build/scores restored", func() -> bool:
			return _persistence_state(Session.local_user_id()) == expected, 5): return false
	if multiplayer.get_unique_id() == int(await _mark_wait("old_peer", 5)): return false
	var me := WorldSync.local_player()
	if me.loadout.marker_tier != 1 or me.loadout.hopper_tier != 1 or me.stats.move_speed <= Balance.active().move_speed: return false
	_mark("returned", _persistence_state(Session.local_user_id()))
	# Replay an old purchase request, not a new purchase of the next level.
	Shop.rpc_id(1, "_rpc_buy", BalanceIds.Upgrade.MARKER_TIER, 0)
	_mark("replayed", "OK")
	await _mark_wait("verified", 15)
	_mark("done", "OK")
	return await _step("session ended", func() -> bool: return Session.state == Session.State.FAILED, 15)

