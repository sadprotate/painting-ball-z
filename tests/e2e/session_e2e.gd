## Two-instance session test driver (host + client), headless.
## Host:   godot --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev1 --e2e-role=host --e2e-dir=<dir> [--provider=enet] [--e2e-private]
## Client: godot --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev2 --e2e-role=client --e2e-dir=<dir> [--provider=enet]
## Extra client roles: client_badcode (invalid code), client_badproto (protocol mismatch).
## Gameplay pair (Batch 02): host_play + client_play load the match world (without the UI unless
## --e2e-with-app) and check movement sync, crouch, host speed correction, out-of-bounds
## recovery and character cleanup on leave. They hand positions over through files in --e2e-dir.
## Objects pair (Batch 02): host_objects + client_objects check ball pickup, a refused competing
## pickup, throw with snapshot convergence and impact sounds/noise, door reach validation and
## sync, light switch, flashlight replication and release of a held ball when its holder leaves.
## Recovery group (Batch 04; Painting Ball Z PBZ-009 for PBZ-008): host_recover + client_recover +
## client_cancel_recover check an unexpected disconnect with reservation and reconnection, Leave
## during a reconnection (main menu at once, resources released; without a rejoin record the player
## is a new joiner and is refused), an intentional leave that releases the place at once, and that
## nobody can join the running match (no late joining).
## Groups (v1.1.0): host_groups + client_party_groups + client_solo_groups check automatic teams,
## a full team refused, colours (a used colour refused by the host, a free one applied everywhere),
## a party invitation and acceptance moving the member to the party's team, a non-leader invite
## refused, team/party chat delivered only to members, teams, party and colours kept in the match
## and shown on the character models, leadership passing on when the leader crashes, and all of
## it kept through a voluntary host transfer.
## Migration group (Batch 04): host_migrate + client_succ_migrate + client_follow_migrate check a
## voluntary host transfer, the new host crashing (deterministic successor, epoch 2), object and
## door state through both changes, reservation expiry (run with --reservation-sec=8) and End
## Session without migration. Over --provider=enet these prove session logic only, not EOS.
## --e2e-with-app also runs the real UI (ui/app.tscn) so screens and world loading are exercised.
## Exit 0 = every step passed; 1 = a step failed (the failing step is printed).
extends Node

## The inherited demonstration map (test fixture since PBZ-010), for roles that use its entities.
const TEST_MAP := "res://tests/fixtures/test_map/test_map.tscn"
## PBZ-088: generated arenas are the match scene; the map-agnostic gameplay roles keep the static
## graybox arena, whose measured layout their checks rely on.
const GRAYBOX_MAP := "res://world/graybox/graybox_arena.tscn"

var _args := {}
var _chat: Array[String] = []
var _world: Node
## PBZ-179: arena serial -> seconds this test instance waits before loading that arena (a slow PC).
var _arena_delays: Dictionary = {}
## PBZ-088: the world being built (ArenaLoader), and a generated match load waiting for its arena.
var _loader: ArenaLoader
var _awaiting_arena := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--e2e-"):
			_args[arg.get_slice("=", 0)] = arg.get_slice("=", 1) if arg.contains("=") else "true"
	Session.chat_received.connect(func(e: Dictionary) -> void: _chat.append(str(e.text)))
	get_tree().process_frame.connect(_sample_music)  # PBZ-151: the presentation audit
	# PBZ-176: the graybox arena is the match scene. The map-agnostic gameplay, automation and
	# movement soak roles use it; every other role keeps the inherited test map, whose doors, props and voice devices
	# it exercises (development-only override, the same on every instance of a run). PBZ-178: the
	# shot soak (`_shots`) and PBZ-039 duel (`_hits`) too; PBZ-041: the chain duel (`_chains`); PBZ-045: knockback (`_knock`);
	# PBZ-047: friendly knockback (`_friendly`); PBZ-048: self-hits (`_self`); PBZ-049: environmental attribution (`_falls`);
	# PBZ-051: match phases (`_phases`); PBZ-179: the arena lifecycle (`_arena`); PBZ-053: respawns (`_respawn`);
	# PBZ-097: moving platforms across two peers (`_plat_gen`, a generated arena like every `_gen` role);
	# PBZ-098: breaking bridges across two peers (`_bridge_gen`, the same timings);
	# PBZ-099: lava deaths and their attribution across two peers (`_lava_gen`, LAVA_TIMINGS);
	# PBZ-101: portal traversal across two peers (`_portal_gen`, the platform timings);
	# PBZ-106: objective zones across two peers (`_hill_gen`, LAVA_TIMINGS);
	# PBZ-107: a moving hill across two peers (`_relocate_gen`, LAVA_TIMINGS);
	# PBZ-108: objective removals across two peers (`_removal_gen`, LAVA_TIMINGS);
	# PBZ-109: loot pickups across two peers (`_loot_gen`, LAVA_TIMINGS);
	# PBZ-110: once-per-round loot through a reconnection and a second round (`_loot_rounds_gen`, LOOT_ROUND_TIMINGS);
	# PBZ-111: the full generated arena lifecycle (`_full_gen`, FULL_TIMINGS);
	# PBZ-055: spawn protection (`_protect`); PBZ-073: team switching (`_teamswitch`).
	var role_name := str(_args.get("--e2e-role", ""))
	# PBZ-051: every role but the phase and arena duels starts playing at once (developer test
	# timings: no overview or countdown, an hour-long round); those two run short real phases.
	# PBZ-053: and respawns at once, so the combat duels keep their targets in play; the respawn
	# duel uses the configured countdown. PBZ-055: and without spawn protection, except in the
	# protection duel.
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 3600.0, respawn = 0.0, protection = 0.0}
	if role_name.ends_with("_phases"):
		MatchPhases.test_timings = PHASES_TIMINGS.duplicate()
	elif role_name.ends_with("_arena"):
		MatchPhases.test_timings = ARENA_TIMINGS.duplicate()
	elif role_name.ends_with("_respawn"):
		MatchPhases.test_timings = RESPAWN_TIMINGS.duplicate()
	elif role_name.ends_with("_protect"):
		MatchPhases.test_timings = PROTECT_TIMINGS.duplicate()
	elif role_name.ends_with("_gameauthz"):
		MatchPhases.test_timings = GAMEAUTHZ_TIMINGS.duplicate()  # PBZ-118: a 14 s round, then the shop
	elif role_name.ends_with("_stalehost"):
		MatchPhases.test_timings = STALEHOST_TIMINGS.duplicate()  # PBZ-117: a 40 s round, long results
	elif role_name.ends_with("_reserve"):
		MatchPhases.test_timings = RESPAWN_TIMINGS.duplicate()  # PBZ-116: playing at once, an hour-long round
	elif role_name.ends_with("_phaserec"):
		MatchPhases.test_timings = PHASEREC_TIMINGS.duplicate()  # PBZ-115: two maps of short real phases, a long shop
	elif role_name.ends_with("_settlerec"):
		MatchPhases.test_timings = SETTLEREC_TIMINGS.duplicate()  # PBZ-120: one map, a 45 s round, quick respawns
	elif role_name.ends_with("_shoprec"):
		MatchPhases.test_timings = SHOPREC_TIMINGS.duplicate()  # PBZ-113: one short round, then a long shop
	elif role_name.ends_with("_liferec"):
		# PBZ-112 (NET-03, NET-06): the configured countdown and protection; 6 s reloads on every
		# peer, so a reload started before the successor's crash outlives it.
		MatchPhases.test_timings = LIFEREC_TIMINGS.duplicate()
		var reloads := PackedFloat64Array()
		for _i in Balance.active().hopper_reload_seconds.size():
			reloads.append(LIFEREC_RELOAD_SECONDS)
		Balance.active().hopper_reload_seconds = reloads
	if not (role_name.ends_with("_play") or role_name.ends_with("_auto") or role_name.ends_with("_move") or role_name.ends_with("_fire") or role_name.ends_with("_shots")
			or role_name.ends_with("_hits") or role_name.ends_with("_chains") or role_name.ends_with("_knock") or role_name.ends_with("_pushfire")
			or role_name.ends_with("_friendly")
			or role_name.ends_with("_self") or role_name.ends_with("_falls") or role_name.ends_with("_phases") or role_name.ends_with("_arena")
			or role_name.ends_with("_respawn") or role_name.ends_with("_protect") or role_name.ends_with("_teamswitch") or role_name.ends_with("_gen")
			or role_name.ends_with("_liferec") or role_name.ends_with("_shoprec") or role_name.ends_with("_genrec")
			or role_name.ends_with("_phaserec") or role_name.ends_with("_reserve") or role_name.ends_with("_stalehost")
			or role_name.ends_with("_gameauthz") or role_name.ends_with("_settlerec") or role_name.ends_with("_devmatch")
			or role_name.ends_with("_load") or role_name.ends_with("_endure") or role_name.ends_with("_extreme")):
		Session.match_scene_override = TEST_MAP
	elif role_name.ends_with("_genrec"):
		# PBZ-114 (GEN-14, NET-06): every feature on every peer (whichever hosts generates the same
		# arenas), a hill, triggered tiles down 120 s; the first seed whose three-player arena holds
		# everything the test uses.
		MatchPhases.test_timings = GENREC_TIMINGS.duplicate()
		for knob in ["lava_chance", "pad_chance", "platform_chance", "collapse_chance", "portal_chance"]:
			Balance.active().set(knob, 1.0)
		Balance.active().collapse_timer_share = 0.0
		Balance.active().collapse_reset_seconds = 120.0
		Balance.active().objective_mode_weights = PackedFloat64Array([0.0, 1.0, 0.0, 0.0])
		MatchArena.test_seed = _genrec_seed()
	elif role_name.ends_with("_gen"):
		MatchPhases.test_timings = (PLAT_TIMINGS if role_name.ends_with("_plat_gen") or role_name.ends_with("_bridge_gen")
			or role_name.ends_with("_portal_gen") else GEN_TIMINGS).duplicate()
		if role_name.ends_with("_lava_gen"):
			MatchPhases.test_timings = LAVA_TIMINGS.duplicate()
			Balance.active().lava_chance = 1.0  # PBZ-099: on both peers
			# PBZ-105 (OBJ-01): a combat-only arena (no objective zones), on both peers.
			Balance.active().objective_mode_weights = PackedFloat64Array([1.0, 0.0, 0.0, 0.0])
		if role_name.ends_with("_hill_gen") or role_name.ends_with("_removal_gen") or role_name.ends_with("_abandon_gen"):
			# PBZ-106 (OBJ-02, OBJ-03), PBZ-108 (CMB-18): one hill, on both peers; the lava duel's long round.
			MatchPhases.test_timings = LAVA_TIMINGS.duplicate()
			Balance.active().objective_mode_weights = PackedFloat64Array([0.0, 1.0, 0.0, 0.0])
		if role_name.ends_with("_loot_rounds_gen"):
			# PBZ-110 (ECO-07, GEN-11): loot without objectives on both peers; two long rounds.
			MatchPhases.test_timings = LOOT_ROUND_TIMINGS.duplicate()
			Balance.active().objective_mode_weights = PackedFloat64Array([1.0, 0.0, 0.0, 0.0])
		if role_name.ends_with("_loot_gen"):
			# PBZ-109 (GEN-11, ECO-02): loot without objectives, on both peers; the lava duel's long round.
			MatchPhases.test_timings = LAVA_TIMINGS.duplicate()
			Balance.active().objective_mode_weights = PackedFloat64Array([1.0, 0.0, 0.0, 0.0])
		if role_name.ends_with("_relocate_gen"):
			# PBZ-107 (OBJ-04): a moving hill of short turns with a short preview, on both peers.
			MatchPhases.test_timings = LAVA_TIMINGS.duplicate()
			Balance.active().objective_mode_weights = PackedFloat64Array([0.0, 0.0, 1.0, 0.0])
			Balance.active().sequential_zone_seconds = RELOCATE_PERIOD
			Balance.active().relocation_warning_seconds = RELOCATE_WARNING
		MatchArena.test_seed = GEN_SEED
		if role_name.ends_with("_plat_gen"):
			Balance.active().platform_chance = 1.0  # PBZ-097: on both peers, so their generation profiles agree
		if role_name.ends_with("_portal_gen"):
			Balance.active().portal_chance = 1.0  # PBZ-101: on both peers
		if role_name.ends_with("_bridge_gen"):
			Balance.active().collapse_chance = 1.0  # PBZ-098: breaking bridges, on both peers
			Balance.active().collapse_timer_share = 0.0
		if role_name.ends_with("_full_gen"):
			# PBZ-111 (GEN-14, GEN-15): every feature, on both peers; a hill; triggered tiles stay down
			# 60 s so the trigger outlives the client's reconnection.
			MatchPhases.test_timings = FULL_TIMINGS.duplicate()
			for knob in ["lava_chance", "pad_chance", "platform_chance", "collapse_chance", "portal_chance"]:
				Balance.active().set(knob, 1.0)
			Balance.active().collapse_timer_share = 0.0
			Balance.active().collapse_reset_seconds = 60.0
			Balance.active().objective_mode_weights = PackedFloat64Array([0.0, 1.0, 0.0, 0.0])
	elif role_name.ends_with("_devmatch"):
		# PBZ-155: generated arenas (the replay makes a new one) and long phases, which only the
		# developer actions end; the developer seed sequence keeps the arenas reproducible.
		MatchPhases.test_timings = DEVMATCH_TIMINGS.duplicate()
		MatchArena.test_seed = GEN_SEED
	elif role_name.ends_with("_endure"):
		# PBZ-160: every feature forced on every peer (the full-feature arena is the same on both),
		# short real phases, ten maps a cycle.
		MatchPhases.test_timings = ENDURE_TIMINGS.duplicate()
		for knob in ["lava_chance", "pad_chance", "platform_chance", "collapse_chance", "portal_chance"]:
			Balance.active().set(knob, 1.0)
		Balance.active().collapse_timer_share = 0.0
	elif role_name.ends_with("_load"):
		# PBZ-158: a generated portal-heavy arena (portals forced on every peer, so their generation
		# profiles agree) and a long round.
		MatchPhases.test_timings = LOAD_TIMINGS.duplicate()
		Balance.active().portal_chance = 1.0
		Balance.active().portal_heavy_chance = 1.0
		MatchArena.test_seed = GEN_SEED
	else:
		Session.match_scene_override = GRAYBOX_MAP
	if _args.has("--e2e-with-app"):
		# Full UI and real world loading (App calls Session.report_loaded itself).
		add_child(load("res://ui/app.tscn").instantiate())
	elif str(_args.get("--e2e-role", "")).ends_with("_play") or str(_args.get("--e2e-role", "")).ends_with("_objects") \
			or str(_args.get("--e2e-role", "")).ends_with("_voice") or str(_args.get("--e2e-role", "")).ends_with("_admin") \
			or str(_args.get("--e2e-role", "")).ends_with("_recover") or str(_args.get("--e2e-role", "")).ends_with("_migrate") \
			or str(_args.get("--e2e-role", "")).ends_with("_cycles") or str(_args.get("--e2e-role", "")).ends_with("_authz") or str(_args.get("--e2e-role", "")).ends_with("_group") or str(_args.get("--e2e-role", "")).ends_with("_adverse") \
			or str(_args.get("--e2e-role", "")).ends_with("_groups") or str(_args.get("--e2e-role", "")).ends_with("_auto") \
			or role_name.ends_with("_move") or role_name.ends_with("_fire") or role_name.ends_with("_shots") or role_name.ends_with("_hits") \
			or role_name.ends_with("_chains") or role_name.ends_with("_knock") or role_name.ends_with("_pushfire") or role_name.ends_with("_friendly") \
			or role_name.ends_with("_self") \
			or role_name.ends_with("_falls") or role_name.ends_with("_phases") or role_name.ends_with("_arena") or role_name.ends_with("_respawn") \
			or role_name.ends_with("_protect") or role_name.ends_with("_teamswitch") or role_name.ends_with("_gen") \
			or role_name.ends_with("_liferec") or role_name.ends_with("_shoprec") or role_name.ends_with("_genrec") \
			or role_name.ends_with("_phaserec") or role_name.ends_with("_reserve") or role_name.ends_with("_stalehost") \
			or role_name.ends_with("_gameauthz") or role_name.ends_with("_settlerec") or role_name.ends_with("_devmatch") \
			or role_name.ends_with("_load") or role_name.ends_with("_endure") or role_name.ends_with("_extreme"):
		Session.state_changed.connect(_load_world_without_app)
		MatchArena.arena_requested.connect(_load_arena_without_app)  # PBZ-179: a new round's arena
		MatchArena.arena_changed.connect(_on_arena_known)  # PBZ-088: a generated match load's arena
	else:
		Session.state_changed.connect(func(s: Session.State) -> void:
			if s == Session.State.LOADING:
				Session.report_loaded.call_deferred())
	var role := str(_args.get("--e2e-role", ""))
	var ok := false
	match role:
		"host": ok = await _host()
		"host_leave", "host_crash": ok = await _host_early_exit(role == "host_crash")
		"client": ok = await _client()
		"client_hostleft": ok = await _client_hostleft()
		"client_cancel": ok = await _client_cancel()
		"client_badcode": ok = await _client_badcode()
		"client_badproto": ok = await _client_badproto()
		"offline_guard": ok = await _offline_guard()
		"host_play": ok = await _host_play()
		"client_play": ok = await _client_play()
		"host_objects": ok = await _host_objects()
		"client_objects": ok = await _client_objects()
		"host_voice": ok = await _host_voice()
		"client_voice": ok = await _client_voice()
		"host_admin": ok = await _host_admin()
		"client_admin": ok = await _client_admin()
		"host_vote": ok = await _host_vote()
		"client_vote": ok = await _client_vote()
		"client_target": ok = await _client_target()
		"host_recover": ok = await _host_recover()
		"client_recover": ok = await _client_recover()
		"client_cancel_recover": ok = await _client_cancel_recover()
		"host_migrate": ok = await _host_migrate()
		"client_succ_migrate": ok = await _client_succ_migrate()
		"client_follow_migrate": ok = await _client_follow_migrate()
		"host_devkeys": ok = await _host_devkeys()
		"client_devkeys": ok = await _client_devkeys()
		"host_devmatch": ok = await _host_devmatch()
		"client_devmatch": ok = await _client_devmatch()
		"host_cycles": ok = await _cycles(true)
		"client_cycles": ok = await _cycles(false)
		"host_authz": ok = await _host_authz()
		"host_group": ok = await _host_group()
		"client_group": ok = await _client_group()
		"client_full": ok = await _client_full()
		"host_adverse": ok = await _host_adverse()
		"client_adverse": ok = await _client_adverse()
		"client_authz": ok = await _client_authz()
		"host_groups": ok = await _host_groups()
		"client_party_groups": ok = await _client_party_groups()
		"client_solo_groups": ok = await _client_solo_groups()
		"host_auto": ok = await _host_auto()
		"host_move": ok = await _host_move()
		"client_move": ok = await _client_move()
		"client_auto": ok = await _client_auto()
		"host_fire": ok = await _host_fire()
		"client_fire": ok = await _client_fire()
		"host_hits": ok = await _host_hits()
		"client_hits": ok = await _client_hits()
		"host_chains": ok = await _host_chains()
		"client_chains": ok = await _client_chains()
		"host_knock": ok = await _host_knock()
		"client_knock": ok = await _client_knock()
		"host_pushfire": ok = await _host_pushfire()
		"client_pushfire": ok = await _client_pushfire()
		"host_endure": ok = await _host_endure()
		"client_endure": ok = await _client_endure()
		"host_extreme": ok = await _host_extreme()
		"client_extreme": ok = await _client_extreme()
		"host_friendly": ok = await _host_friendly()
		"client_friendly": ok = await _client_friendly()
		"host_self": ok = await _host_self()
		"client_self": ok = await _client_self()
		"host_falls": ok = await _host_falls()
		"client_falls": ok = await _client_falls()
		"host_phases": ok = await _host_phases()
		"client_phases": ok = await _client_phases()
		"host_teamswitch": ok = await _host_teamswitch()
		"client_teamswitch": ok = await _client_teamswitch()
		"host_arena": ok = await _host_arena()
		"client_arena": ok = await _client_arena()
		"host_gen": ok = await _host_gen()
		"client_gen": ok = await _client_gen()
		"host_mis_gen": ok = await _host_mis_gen()
		"client_mis_gen": ok = await _client_mis_gen()
		"host_fail_gen": ok = await _host_fail_gen()
		"client_fail_gen": ok = await _client_fail_gen()
		"host_rot_gen": ok = await _host_rot_gen()
		"client_rot_gen": ok = await _client_rot_gen()
		"host_endless_gen": ok = await _host_endless_gen()
		"client_endless_gen": ok = await _client_endless_gen()
		"host_plat_gen": ok = await _host_plat_gen()
		"client_plat_gen": ok = await _client_plat_gen()
		"host_bridge_gen": ok = await _host_bridge_gen()
		"client_bridge_gen": ok = await _client_bridge_gen()
		"host_lava_gen": ok = await _host_lava_gen()
		"client_lava_gen": ok = await _client_lava_gen()
		"host_portal_gen": ok = await _host_portal_gen()
		"host_hill_gen": ok = await _host_hill_gen()
		"host_relocate_gen": ok = await _host_relocate_gen()
		"host_removal_gen": ok = await _host_removal_gen()
		"host_loot_gen": ok = await _host_loot_gen()
		"host_loot_rounds_gen": ok = await _host_loot_round()
		"host_full_gen": ok = await _host_full_gen()
		"client_full_gen": ok = await _client_full_gen()
		"host_liferec": ok = await _host_liferec()
		"client_succ_liferec": ok = await _client_succ_liferec()
		"client_follow_liferec": ok = await _client_follow_liferec()
		"host_shoprec": ok = await _host_shoprec()
		"client_succ_shoprec": ok = await _client_succ_shoprec()
		"client_follow_shoprec": ok = await _client_follow_shoprec()
		"host_genrec": ok = await _host_genrec()
		"host_phaserec": ok = await _host_phaserec()
		"host_reserve": ok = await _host_reserve()
		"host_stalehost": ok = await _host_stalehost()
		"host_gameauthz": ok = await _host_gameauthz()
		"client_gameauthz": ok = await _client_gameauthz()
		"client_stalehost": ok = await _client_stalehost()
		"client_reserve": ok = await _client_reserve()
		"client_succ_phaserec": ok = await _client_succ_phaserec()
		"client_follow_phaserec": ok = await _client_follow_phaserec()
		"client_succ_genrec": ok = await _client_succ_genrec()
		"client_follow_genrec": ok = await _client_follow_genrec()
		"client_loot_rounds_gen": ok = await _client_loot_round()
		"client_loot_gen": ok = await _client_loot_gen()
		"client_removal_gen": ok = await _client_removal_gen()
		"client_relocate_gen": ok = await _client_relocate_gen()
		"client_hill_gen": ok = await _client_hill_gen()
		"host_abandon_gen": ok = await _host_abandon_gen()
		"client_abandon_gen": ok = await _client_abandon_gen()
		"client_portal_gen": ok = await _client_portal_gen()
		"host_respawn": ok = await _host_respawn()
		"client_respawn": ok = await _client_respawn()
		"host_protect": ok = await _host_protect()
		"client_protect": ok = await _client_protect()
		"host_shots": ok = await _host_shots()
		"client_shots": ok = await _client_shots()
		"host_load": ok = await _host_load()
		"client_load": ok = await _client_load()
		"host_settlerec": ok = await _host_settlerec()
		"client_a_settlerec": ok = await _client_settlerec("a")
		"client_b_settlerec": ok = await _client_settlerec("b")
		"client_c_settlerec": ok = await _client_settlerec("c")
	if MeteredPeer.requested():
		# PBZ-119 (NET-12): every packet this process sent, measured; none may exceed the EOS budget.
		var meter := MeteredPeer.summary()
		for connection in MeteredPeer.all:
			_log("net meter: connection: %s" % connection.describe())
		_log("net meter: %d packets over %d connections, largest %d B; above %d B: %d; above %d B: %d" % [int(meter.sent), MeteredPeer.all.size(),
			int(meter.largest), MeteredPeer.BUDGET, int(meter.over_budget), MeteredPeer.EOS_PACKET_LIMIT, int(meter.over_limit)])
		ok = ok and int(meter.over_budget) == 0
	ok = _presentation_audit() and ok  # PBZ-151 (UI-10, NET-06): every role
	_log("RESULT %s %s" % [role, "PASS" if ok else "FAIL"])
	# Exit like the application does (App.quit_app): leave any session first (bounded), so the
	# peer, lobby and voice resources are released before the tree goes away (Batch 06 Task 24).
	if Session.is_in_session() or Session.state == Session.State.LEAVING:
		var left := [false]
		(func() -> void:
			await Session.leave()
			left[0] = true).call()
		var until := Time.get_ticks_msec() + 3000
		while not left[0] and Time.get_ticks_msec() < until:
			await get_tree().process_frame
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit(0 if ok else 1)


## PBZ-151: a track left and taken up again within this time, during a recovery or with the phase
## serial stepping back, is a flicker (a state or phase that bounced). Deliberate quick changes (a
## match started and ended at once by a test) move the serial forward and are not.
const MUSIC_FLICKER_MS := 3000
## PBZ-151: this process's music choices, a change each: {track, at (ms), frozen (recovering),
## serial (the phase machine's); PBZ-167: phase, session state and whether this PC hosted}.
var _music_changes: Array[Dictionary] = []
## PBZ-167: the phase serial of the stale host step the `stalehost` role forces on purpose (a woken
## former host ends its round before it learns of the new host, PBZ-117); -1 otherwise. That step's
## music, replaced when this PC follows the new host, is the scenario under test, not a flicker;
## every other change of the role is audited as usual.
var _forced_stale_serial := -1


func _sample_music() -> void:
	if not _args.has("--e2e-with-app"):
		MusicDirector.update()  # what App does every frame (headless: the choice is recorded, nothing plays)
	var track := Audio.current_music()
	if _music_changes.is_empty() or _music_changes[-1].track != track:
		_music_changes.append({track = track, at = Time.get_ticks_msec(), frozen = Session.is_frozen(), serial = MatchPhases.machine.serial,
			phase = PhaseMachine.name_of(MatchPhases.phase()), state = Session.State.keys()[Session.state], host = Session.is_host})


## PBZ-151 (UI-10, NET-06): what this peer heard, for every role and its recoveries: no phase call
## twice in one round (MatchHud.phase_call_log by the machine's round id; the HUD exists only with
## --e2e-with-app) and no music flicker (MUSIC_FLICKER_MS; without the app this process runs
## MusicDirector.update itself).
func _presentation_audit() -> bool:
	var seen := {}
	var repeated: Array[String] = []
	var calls: Array[String] = []
	for call: Dictionary in MatchHud.phase_call_log:
		var key := "%s@%d" % [call.id, int(call.round)]
		calls.append(key)
		if seen.has(key):
			repeated.append(key)
		seen[key] = true
	var flickers: Array[String] = []
	for i in range(2, _music_changes.size()):
		var before: Dictionary = _music_changes[i - 2]
		var between: Dictionary = _music_changes[i - 1]
		var after: Dictionary = _music_changes[i]
		var bounced: bool = between.frozen or after.frozen or int(between.serial) < int(before.serial) or int(after.serial) < int(between.serial)
		var forced_stale: bool = int(between.serial) == _forced_stale_serial and between.host and not after.host
		if forced_stale:
			_log("presentation audit: the forced stale host step's %s (%d ms) replaced on following the new host (expected)" % [between.track,
				int(after.at) - int(between.at)])
		if before.track == after.track and int(after.at) - int(between.at) < MUSIC_FLICKER_MS and bounced and not forced_stale:
			flickers.append("%s -> %s for %d ms%s (phase/serial/state/host: %s)" % [before.track, between.track, int(after.at) - int(between.at),
				" (recovering)" if between.frozen else "", ", ".join([before, between, after].map(func(c: Dictionary) -> String:
					return "%s #%d %s %s" % [c.phase, int(c.serial), c.state, "host" if c.host else "client"]))])
	var tracks: Array[String] = []
	for change: Dictionary in _music_changes:
		tracks.append("%s%s" % [change.track, "*" if change.frozen else ""])
	var brief := 0
	for i in range(1, _music_changes.size()):
		brief += int(int(_music_changes[i].at) - int(_music_changes[i - 1].at) < MUSIC_FLICKER_MS)
	_log("presentation audit: phase calls %s; music %s (* recovering; %d changes within %d ms of the last); repeated calls %s; music flickers %s"
		% [calls, tracks, brief, MUSIC_FLICKER_MS, repeated, flickers])
	return repeated.is_empty() and flickers.is_empty()


func _host() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E lobby", public = not _args.has("--e2e-private"), capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()
	_log("code %s" % Session.lobby_code())
	# Streamer safety (playtest C06): the creation message is neutral and never contains the code.
	var expected := "%s lobby created." % ("Private" if _args.has("--e2e-private") else "Public")
	if not await _step("neutral creation message without code", func() -> bool:
			return Session.chat_history.any(func(e: Dictionary) -> bool: return e.text == expected) \
					and not Session.chat_history.any(func(e: Dictionary) -> bool: return Session.lobby_code() in str(e.text)), 5): return false
	# PBZ-177: a lone host cannot start (two-player minimum; no solo override in this run).
	Session.set_ready(true)
	if not await _step("lone host start refused", func() -> bool: return Session.start_match().contains("players are needed"), 5): return false
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	# PBZ-177: the host switches the lobby to free-for-all; teams disappear for everyone.
	var ffa := MatchOptions.new()
	ffa.mode = MatchOptions.Mode.FFA
	ffa.shared_income = true
	if MatchSetup.host_set_options(ffa) != "": return false
	if not await _step("FFA set, teams off, shared income normalized", func() -> bool:
			return not MatchSetup.options.teams() and not MatchSetup.options.shared_income and not Groups.config.teams_enabled and not Session.roster[Session.local_user_id()].ready, 5): return false
	if not await _step("chat from client", func() -> bool: return "hello from client" in _chat, 20): return false
	Session.send_chat("hello from host")
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "":
		_log("start_match refused")
		return false
	if not await _step("match active", func() -> bool: return _match_live(), 30): return false
	if not await _step("match options locked during the match", func() -> bool:
			return MatchSetup.host_set_options(MatchOptions.new()) == MatchSetup.LOCKED and not MatchSetup.options.teams(), 1): return false
	if not await _step("ping measured", func() -> bool: return not Session.pings.is_empty(), 10): return false
	_log("pings %s" % str(Session.pings))
	# Round 6: packet loss of the heartbeat probes and the F3 top line (round trip, host side). Only the
	# format and range are checked: right after a match start ENet can drop unreliable packets (logged).
	var other: String = Session.roster.keys().filter(func(id: String) -> bool: return id != Session.local_user_id())[0]
	if not await _step("packet loss measured", func() -> bool: return Session.packet_loss(other) >= 0.0, 15): return false
	var line := DiagnosticsOverlay.metrics_line()
	_log("F3 %s (loss %.3f)" % [line, Session.packet_loss(other)])
	if not await _step("F3 top line: FPS, ping in ms, packet loss in %", func() -> bool: return (line.begins_with("FPS: ")
			and line.contains(" | Ping: ") and line.contains(" ms | Packet loss: ") and line.ends_with("%") and Session.packet_loss(other) >= 0.0 and Session.packet_loss(other) <= 1.0), 1): return false
	if not await _step("client left", func() -> bool: return Session.roster.size() == 1, 30): return false
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	if App.instance and not await _keyboard_focus_fallback(): return false
	var code := await _read_code()
	if code == "": return false
	var error := Session.join_by_code(code)
	if error != "":
		_log("join_by_code refused: %s" % error)
		return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	if not await _step("roster received", func() -> bool: return Session.roster.size() == 2, 10): return false
	Session.send_chat("hello from client")
	if not await _step("chat from host", func() -> bool: return "hello from host" in _chat, 20): return false
	for i in 7:
		Session.send_chat("burst %d" % i)
	if not await _step("chat burst limited", func() -> bool: return _chat.any(func(t: String) -> bool: return t.contains("too quickly")), 10): return false
	if Session.start_match() == "":
		_log("client was allowed to start the match")
		return false
	# PBZ-177: the host's free-for-all choice reaches the client; the client cannot change it.
	if not await _step("FFA options replicated, teams off", func() -> bool:
			return not MatchSetup.options.teams() and not MatchSetup.options.shared_income and not Groups.config.teams_enabled, 20): return false
	if not await _step("client cannot change match options", func() -> bool: return MatchSetup.host_set_options(MatchOptions.new()).contains("host"), 1): return false
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live(), 40): return false
	if not await _step("client sees the options locked", func() -> bool: return MatchSetup.locked() and not MatchSetup.options.teams(), 1): return false
	if not await _step("developer tools only in developer mode", func() -> bool: return App.instance == null or DevTools.enabled() == (_dev_tools_node() != null), 1): return false
	# Round 6: host → client probe loss and the F3 top line (client side).
	if not await _step("packet loss measured", func() -> bool: return Session.packet_loss() >= 0.0, 10): return false
	if not await _step("ping received from host", func() -> bool: return Session.pings.has(Session.local_user_id()), 5): return false
	var line := DiagnosticsOverlay.metrics_line()
	_log("F3 %s (loss %.3f)" % [line, Session.packet_loss()])
	if not await _step("F3 top line: FPS, ping in ms, packet loss in %", func() -> bool: return (line.begins_with("FPS: ")
			and line.contains(" | Ping: ") and line.contains(" ms | Packet loss: ") and line.ends_with("%") and Session.packet_loss() >= 0.0 and Session.packet_loss() <= 1.0), 1): return false
	await get_tree().create_timer(6.0).timeout  # let the host measure pings and loss (unreliable)
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _host_early_exit(crash: bool) -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E lobby", public = true, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	await get_tree().create_timer(1.0).timeout
	if crash:
		_log("simulating host crash (process kill)")
		OS.kill(OS.get_process_id())
	await Session.leave()
	return Session.state == Session.State.MAIN_MENU


## Batch 04: when the host leaves (handover) or crashes (no notice), the only other player takes
## over the lobby as host (with reconnection disabled it would fail to the main menu instead).
func _client_hostleft() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	if not await _step("host gone detected", func() -> bool: return Session.recovery.is_active() or Session.is_host, 40): return false
	if not await _step("took over as host", func() -> bool: return Session.is_host and Session.state == Session.State.LOBBY \
			and not Session.recovery.is_active() and Session.epoch == 1 and Session.connected_count() == 1, 60): return false
	# Left on purpose: gone at once. Crashed: its place is reserved like any lost player.
	_log("former host %s" % ("reserved" if Session.roster.size() == 2 and Session.reserved_count() == 1 else "released"))
	_log("host change -> epoch %d, %s" % [Session.epoch, Session.recovery_node.last_choice])
	await Session.leave()
	return Session.state == Session.State.MAIN_MENU and Online.provider.current_lobby_id() == ""


func _client_cancel() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.join_by_code("ZZZZZZ")
	await get_tree().create_timer(1.5).timeout
	if Session.state != Session.State.JOINING:
		_log("expected JOINING, got %s" % Session.State.keys()[Session.state])
		return false
	await Session.leave()
	if not await _step("cancel returns to menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 5): return false
	_log("waiting past the connect timeout for late callbacks...")
	await get_tree().create_timer(float(Product.online("p2p_connect_timeout_sec", 20.0)) + 5.0).timeout
	_log("state after wait: %s, error '%s'" % [Session.State.keys()[Session.state], Session.last_error])
	return Session.state == Session.State.MAIN_MENU and Session.last_error == ""


## Run with --provider=none (or a build whose EOS library is missing): no network action may
## enter CREATING/JOINING; each attempt must fail at once with a readable reason.
func _offline_guard() -> bool:
	if not await _step("provider reports failure", func() -> bool: return Online.provider.status == NetworkProvider.Status.FAILED, 10): return false
	var entered := [false]
	Session.state_changed.connect(func(s: Session.State) -> void:
		if s == Session.State.CREATING or s == Session.State.JOINING:
			entered[0] = true)
	Session.host_lobby({name = "x", public = true, capacity = 2, late_join = false})
	_log("host -> %s: %s" % [Session.State.keys()[Session.state], Session.last_error])
	var ok := Session.state == Session.State.FAILED and Session.last_error.begins_with("Cannot create a lobby")
	Session.acknowledge_failure()
	var code_error := Session.join_by_code("7K2QP9")
	_log("join by code -> %s" % code_error)
	ok = ok and code_error.begins_with("Cannot join") and Session.state == Session.State.MAIN_MENU
	Session.join_lobby({code = "7K2QP9", id = "x"})
	_log("join -> %s: %s" % [Session.State.keys()[Session.state], Session.last_error])
	ok = ok and Session.state == Session.State.FAILED and Session.last_error.begins_with("Cannot join a lobby")
	Session.acknowledge_failure()
	_log("provider name '%s', entered CREATING/JOINING: %s" % [Online.provider.get_provider_name(), entered[0]])
	return ok and not entered[0] and Session.state == Session.State.MAIN_MENU


func _client_badcode() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var format_error := Session.join_by_code("AB")
	_log("short code -> %s" % format_error)
	if format_error == "": return false
	Session.join_by_code("ZZZZZZ")
	if not await _step("unknown code fails", func() -> bool: return Session.state == Session.State.FAILED, 60): return false
	_log("unknown code -> %s" % Session.last_error)
	Session.acknowledge_failure()
	return Session.state == Session.State.MAIN_MENU


func _client_badproto() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	ProjectSettings.set_setting("product/network_protocol_version", 999)
	var code := await _read_code()
	if code == "": return false
	Session.join_by_code(code)
	if not await _step("incompatible join fails", func() -> bool: return Session.state == Session.State.FAILED, 60): return false
	_log("protocol mismatch -> %s" % Session.last_error)
	return Session.last_error.contains("Incompatible")


# --- Gameplay pair ------------------------------------------------------------------------

func _load_world_without_app(state: Session.State) -> void:
	if state == Session.State.LOADING and _world != null:
		_world.queue_free()  # host restart: fresh world after the old one is gone
		_world = null
		await get_tree().process_frame
	if state == Session.State.LOADING and _world == null and _loader == null and Session.state == Session.State.LOADING:
		_build_world_without_app(MatchArena.match_arena(), 0)
	elif state in [Session.State.LOBBY, Session.State.MAIN_MENU, Session.State.FAILED]:
		_drop_world_without_app()


## PBZ-088: builds `record` (MatchArena.current_arena(); {} for the match load: the current match's
## arena, or the match scene when it is not generated) through ArenaLoader, like App; reports
## arena `serial` (0: the match load).
func _build_world_without_app(record: Dictionary, serial: int) -> void:
	if record.is_empty():
		if ArenaLoader.is_generated(Session.world_scene()):
			_awaiting_arena = true
			return
		record = {scene = Session.world_scene()}
	_awaiting_arena = false
	var generated := not (record.get("descriptor", PackedByteArray()) as PackedByteArray).is_empty()
	if serial > 0:
		_log("loading arena %d (%s)" % [serial, MatchArena.arena_name() if generated else str(record.get("scene", ""))])
	else:
		_log("loading match scene %s" % (MatchArena.arena_name() if generated else str(record.get("scene", ""))))
	var loader := ArenaLoader.new()
	_loader = loader
	loader.finished.connect(func(world: MatchWorld, error: String) -> void:
			_loader = null
			if world == null:
				_log("the match world could not be built: %s" % error)
				return
			if world is GeneratedArena:
				_log("built %s in %.0f ms (generation) + %.0f ms (layout) + %.0f ms (nodes): %s" % [(world as GeneratedArena).describe(),
					loader.generate_ms, loader.transfer_ms, loader.build_ms, (world as GeneratedArena).generation_summary])
			_world = world
			add_child(_world)
			if serial > 0:
				MatchArena.report_loaded.call_deferred(serial)
			else:
				Session.report_loaded.call_deferred()
	)
	add_child(loader)
	loader.start(record)


func _drop_world_without_app() -> void:
	_awaiting_arena = false
	if _loader != null:
		_loader.cancel()
		_loader = null
	if _world != null:
		_world.queue_free()
		_world = null


func _on_arena_known() -> void:
	if _awaiting_arena and Session.state == Session.State.LOADING and _loader == null and _world == null \
			and not MatchArena.match_arena().is_empty():
		_build_world_without_app(MatchArena.match_arena(), 0)


## PBZ-179: a new round's arena replaces the world (after `_arena_delays` seconds for that arena).
func _load_arena_without_app(arena: Dictionary) -> void:
	var serial := int(arena.get("serial", 0))
	_drop_world_without_app()
	await get_tree().process_frame
	var delay := float(_arena_delays.get(serial, 0.0))
	if delay > 0.0:
		_log("arena %d: loading it %.1f s late" % [serial, delay])
		await get_tree().create_timer(delay).timeout
	if MatchArena.serial != serial or _world != null or _loader != null or Session.state != Session.State.ACTIVE:
		return  # another arena, or the match ended meanwhile
	_build_world_without_app(arena, serial)


func _host_play() -> bool:
	for file in DirAccess.get_files_at(_dir()):
		if file.begins_with("mark_"):
			DirAccess.remove_absolute(_dir().path_join(file))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E play", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "":
		return false
	if not await _step("match active", func() -> bool: return _match_live(), 30): return false
	if not await _step("both characters spawned", func() -> bool: return WorldSync.players.size() == 2 and WorldSync.local_player() != null, 10): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var proxy: PlayerCharacter = null
	for p: PlayerCharacter in WorldSync.players.values():
		if not p.is_local:
			proxy = p
	var spawn := proxy.global_position
	# 1. Client movement arrives and settles where the client stopped.
	var stopped: Vector3 = str_to_var(await _wait_mark("client_stopped"))
	if not await _step("client proxy matches client position", func() -> bool: return proxy.global_position.distance_to(stopped) < 0.05, 5): return false
	_log("client moved %.2f m, proxy error %.3f m" % [spawn.distance_to(stopped), proxy.global_position.distance_to(stopped)])
	if spawn.distance_to(stopped) < 2.0: return false
	var steps := GameNoise.recent.filter(func(e: Dictionary) -> bool: return e.category == &"footstep" and e.source_id == proxy.user_id)
	_log("client footstep noise events on the host: %d (intensity %s)" % [steps.size(), steps[0].intensity if not steps.is_empty() else "-"])
	if steps.is_empty() or absf(float(steps[0].intensity) - 0.5) > 0.001: return false
	# 2. Crouch state replicates.
	await _wait_mark("client_crouched")
	if not await _step("client proxy crouched", func() -> bool: return proxy.crouched, 3): return false
	# 3. Host movement reaches the client.
	me.input.move = Vector2(1, 0)
	await get_tree().create_timer(1.0).timeout
	me.input.move = Vector2.ZERO
	await get_tree().create_timer(0.8).timeout
	_mark("host_stopped", var_to_str(me.global_position))
	# PBZ-022: the client's launch-pad flight is accepted by the host's environment allowance.
	var launched_at: Vector3 = str_to_var(await _wait_mark("client_launched"))
	if not await _step("client pad launch accepted without correction", func() -> bool:
		return WorldSync.stats.corrections == 0 and proxy.global_position.distance_to(launched_at) < 0.1, 5): return false
	# 4. PBZ-016: a dodge paid by the host's mirror of the charges is accepted and replicated;
	# dodges beyond the purchased charges (forced on the client) are corrected.
	var proxy_dodges := proxy.dodge_count
	var dodged_at: Vector3 = str_to_var(await _wait_mark("client_dodged"))
	if not await _step("client dodge replicated without correction", func() -> bool:
		return proxy.dodge_count == (proxy_dodges + 2) % 256 and proxy.global_position.distance_to(dodged_at) < 0.1 \
				and WorldSync.stats.corrections == 0, 5): return false
	await _wait_mark("client_dodge_cheated")
	if not await _step("host corrected dodges without charges", func() -> bool: return WorldSync.stats.corrections >= 1, 5): return false
	# 5. Impossible client movement is corrected by the host.
	await _wait_mark("client_cheated")
	if not await _step("host corrected speed hack", func() -> bool: return WorldSync.stats.corrections >= 2, 5): return false
	# PBZ-026: air jumps beyond the purchased charges (forced on the client) are not paid: corrected.
	await _wait_mark("client_fly_cheated")
	if not await _step("host corrected air jumps beyond charges", func() -> bool: return WorldSync.stats.corrections >= 3, 5): return false
	# PBZ-023: the host places the client on its head and walks; the client rides along in its own
	# simulation and the host's carrier allowance accepts the carried states (no correction).
	await _wait_mark("client_ride_ready")
	var corrections_before: int = WorldSync.stats.corrections
	WorldSync.teleport_player(proxy.user_id, me.global_position + Vector3.UP * (me.body_height() + 0.1), proxy.rotation.y)
	await get_tree().create_timer(1.5).timeout
	me.input.move = Vector2(0, 1)
	await get_tree().create_timer(0.8).timeout
	me.reset_dodges()
	me.input.press("dodge")  # carried above the gait speed
	await get_tree().create_timer(0.7).timeout
	me.input.move = Vector2.ZERO
	await get_tree().create_timer(1.0).timeout
	_log("carry: host %s, client proxy %s, corrections %d -> %d" % [str(me.global_position), str(proxy.global_position), corrections_before, WorldSync.stats.corrections])
	if not await _step("client rode on the host's head without correction", func() -> bool:
		var off := proxy.global_position - me.global_position
		return Vector2(off.x, off.z).length() < 0.7 and absf(off.y - me.body_height()) < 0.2 and WorldSync.stats.corrections == corrections_before, 3): return false
	_log("rider offset %s after a walk with a dodge" % str(proxy.global_position - me.global_position))
	_mark("host_carried")
	# PBZ-024: knockback through the host's impulse interface: the owner applies each impulse and
	# acknowledges its sequence, the host credits it (no correction), also at 20 impulses per second.
	await _wait_mark("client_knock_ready")
	var knock_corrections: int = WorldSync.stats.corrections
	var impulses_before: int = WorldSync.stats.impulses
	WorldSync.teleport_player(proxy.user_id, spawn, proxy.rotation.y)
	await get_tree().create_timer(1.0).timeout
	var knock_from := proxy.global_position
	var knock_peak := knock_from.y
	WorldSync.apply_impulse(proxy.user_id, Vector3(4, 7, 0))
	for i in 10:
		await get_tree().create_timer(0.05).timeout
		WorldSync.apply_impulse(proxy.user_id, Vector3(0, 0, 5.0 if i % 2 == 0 else -5.0))
		knock_peak = maxf(knock_peak, proxy.global_position.y)
	for i in int(2.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		knock_peak = maxf(knock_peak, proxy.global_position.y)
	var knock_rec: Dictionary = WorldSync._records.get(proxy.user_id, {})
	_log("knockback: rose %.2f m, moved %.2f m, impulses %d, pending %d, corrections %d -> %d" % [knock_peak - knock_from.y,
		Vector2(proxy.global_position.x - knock_from.x, proxy.global_position.z - knock_from.z).length(), WorldSync.stats.impulses - impulses_before,
		(knock_rec.get("impulses", []) as Array).size(), knock_corrections, WorldSync.stats.corrections])
	if not await _step("client knocked back without correction", func() -> bool:
		return WorldSync.stats.corrections == knock_corrections and WorldSync.stats.impulses - impulses_before == 11 			and (knock_rec.get("impulses", [1]) as Array).is_empty() and knock_peak - knock_from.y > 1.0 			and Vector2(proxy.global_position.x - knock_from.x, proxy.global_position.z - knock_from.z).length() > 1.5, 3): return false
	_mark("host_knocked")
	# 6. PBZ-025: technical recovery is not a death. The host sees the client's body inside world
	# geometry (a block only the host has, where the client stood earlier) for STUCK_RECOVERY_SEC
	# and returns it to a spawn point.
	await _wait_mark("client_stuck_ready")
	var recoveries_before: int = WorldSync.stats.recoveries
	var voids_before: int = WorldSync.stats.void_eliminations
	var block := StaticBody3D.new()
	var block_shape := CollisionShape3D.new()
	var block_box := BoxShape3D.new()
	block_box.size = Vector3(2, 3, 2)
	block_shape.shape = block_box
	block.add_child(block_shape)
	WorldSync.world.add_child(block)
	block.global_position = stopped + Vector3.UP * 1.5
	_log("stuck test at %s, host %.1f m away" % [str(stopped), me.global_position.distance_to(stopped)])
	WorldSync.teleport_player(proxy.user_id, stopped, proxy.rotation.y)
	if not await _step("embedded client recovered to its spawn (technical)", func() -> bool:
		return WorldSync.stats.recoveries == recoveries_before + 1 and WorldSync.stats.void_eliminations == voids_before 			and proxy.global_position.distance_to(spawn) < 0.3 and bool(WorldSync._records.get(proxy.user_id, {}).get("has_seq", false)), 6): return false
	block.queue_free()
	_mark("host_unstuck")
	# 7. PBZ-025: falling out of the arena is a gameplay elimination (void), not a recovery.
	await _wait_mark("client_fell")
	if not await _step("host eliminated client in the void", func() -> bool:
		return WorldSync.stats.void_eliminations == voids_before + 1 and WorldSync.stats.recoveries == recoveries_before + 1, 5): return false
	if not await _step("client proxy back at spawn", func() -> bool: return proxy.global_position.distance_to(spawn) < 0.3, 5): return false
	# 8. The client's character disappears when it leaves.
	var proxy_ref: WeakRef = weakref(proxy)
	if not await _step("client character removed", func() -> bool: return WorldSync.players.size() == 1 and proxy_ref.get_ref() == null, 30): return false
	_log("sync stats %s" % str(WorldSync.stats))
	await Session.leave()
	if not await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	return await _step("world released", func() -> bool: return WorldSync.world == null and WorldSync.players.is_empty(), 5)


func _client_play() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live(), 40): return false
	if not await _step("both characters spawned", func() -> bool: return WorldSync.players.size() == 2 and WorldSync.local_player() != null, 10): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var host_proxy: PlayerCharacter = null
	for p: PlayerCharacter in WorldSync.players.values():
		if not p.is_local:
			host_proxy = p
	var spawn := me.global_position
	# Batch 05 Task 47: local settings changed with the settings window open never pause, restart
	# or disturb the session (the movement checks below then run on the same session).
	if App.instance:
		App.instance.open_settings()
		await get_tree().create_timer(0.3).timeout
	Settings.set_setting("camera/fov", 90)
	Settings.set_setting("graphics/preset", "low")
	Settings.set_setting("gameplay/crouch_mode", "toggle")
	Settings.set_setting("audio/music_volume", 0.2)
	Settings.set_setting("video/render_scale", 0.75)
	Settings.save_now()
	await get_tree().create_timer(1.0).timeout
	if not await _step("settings changed mid-match without disturbing the session", func() -> bool:
		return Session.state == Session.State.ACTIVE and not Session.is_host and Session.roster_list().size() == 2 \
				and WorldSync.players.size() == 2 and not Session.is_frozen() and get_tree().paused == false, 3): return false
	if App.instance and is_instance_valid(App.instance._settings):
		App.instance._settings._close()
	for category in ["camera", "graphics", "gameplay", "audio", "video"]:
		Settings.reset_category(category)
	await get_tree().create_timer(1.0).timeout
	me.input.move = Vector2(0, 1)
	await get_tree().create_timer(1.5).timeout
	me.input.move = Vector2.ZERO
	await get_tree().create_timer(0.6).timeout
	_mark("client_stopped", var_to_str(me.global_position))
	me.input.crouch = true
	await get_tree().create_timer(0.3).timeout
	_mark("client_crouched")
	var host_stopped: Vector3 = str_to_var(await _wait_mark("host_stopped"))
	if not await _step("host proxy matches host position", func() -> bool: return host_proxy.global_position.distance_to(host_stopped) < 0.05, 5): return false
	me.input.crouch = false
	await get_tree().create_timer(0.5).timeout
	# PBZ-022: walk onto the graybox launch pad; the host must accept the flight (no correction).
	var pad: LaunchPad = null
	for node in get_tree().get_nodes_in_group(&"movement_environment"):
		if node is LaunchPad:
			pad = node
	if pad == null: return false
	var pad_tp := WorldSync._local_tp
	var to_pad := pad.global_position - me.global_position
	me.rotation.y = atan2(-to_pad.x, -to_pad.z)
	var launches := [0]
	me.launched.connect(func(_v: Vector3) -> void: launches[0] += 1)
	me.input.move = Vector2(0, 1)
	if not await _step("walked onto the launch pad", func() -> bool: return launches[0] > 0, 15): return false
	me.input.move = Vector2.ZERO
	var peak := [me.global_position.y]
	if not await _step("pad flight landed", func() -> bool:
		peak[0] = maxf(peak[0], me.global_position.y)
		return me.grounded and me.velocity.y <= 0.0 and peak[0] > 4.0, 5): return false
	await get_tree().create_timer(0.6).timeout
	if not await _step("pad flight not corrected (peak %.1f m)" % peak[0], func() -> bool: return WorldSync._local_tp == pad_tp and launches[0] == 1, 2): return false
	_mark("client_launched", var_to_str(me.global_position))
	# PBZ-018: an air dodge keeps its momentum until landing (no air braking); the host's speed
	# envelope accepts it. Then the charge recovers on both sides.
	var tp_before := WorldSync._local_tp
	var air_from := me.global_position
	me.input.press("jump")
	await get_tree().create_timer(0.1).timeout
	me.input.press("dodge")
	await get_tree().create_timer(1.4).timeout
	if not await _step("air dodge accepted by the host (%.2f m)" % me.global_position.distance_to(air_from), func() -> bool:
		return WorldSync._local_tp == tp_before and me.global_position.distance_to(air_from) > 6.0 and me.grounded, 2): return false
	await get_tree().create_timer(me.stats.dodge_cooldown + 0.4).timeout
	# PBZ-016: one legitimate dodge (forward), then three dodges forced past the single charge.
	var dodge_from := me.global_position
	me.input.press("dodge")
	await get_tree().create_timer(1.0).timeout
	if not await _step("dodge accepted by the host (%.2f m)" % me.global_position.distance_to(dodge_from), func() -> bool:
		return WorldSync._local_tp == tp_before and me.global_position.distance_to(dodge_from) > 2.0 and me.dodge_charges == 0, 2): return false
	_mark("client_dodged", var_to_str(me.global_position))
	for i in 3:
		me.dodge_charges = 3  # cheat: charges the host never granted
		me.input.press("dodge")
		await get_tree().create_timer(0.15).timeout
	_mark("client_dodge_cheated")
	if not await _step("forced dodges corrected", func() -> bool: return WorldSync._local_tp != tp_before, 5): return false
	me.reset_dodges()
	await get_tree().create_timer(0.5).timeout
	var before := me.global_position
	me.global_position += Vector3(8, 0, 0)
	_mark("client_cheated")
	if not await _step("speed hack corrected", func() -> bool: return me.global_position.distance_to(before) < 0.5, 5): return false
	await get_tree().create_timer(0.5).timeout
	# PBZ-026: six air jumps forced past the single jump charge (a fly hack) are corrected.
	var fly_tp := WorldSync._local_tp
	me.input.press("jump")
	await get_tree().create_timer(0.2).timeout
	for i in 6:
		me.air_jumps_left = 5
		me.input.press("jump")
		await get_tree().create_timer(0.2).timeout
	_mark("client_fly_cheated")
	if not await _step("forced air jumps corrected", func() -> bool: return WorldSync._local_tp != fly_tp, 5): return false
	await _step("landed after the correction", func() -> bool: return me.grounded, 5)
	await get_tree().create_timer(0.5).timeout
	# PBZ-023: ride on the host's head while it walks (the host places this character there).
	var ride_tp := WorldSync._local_tp
	_mark("client_ride_ready")
	if not await _step("placed on the host's head", func() -> bool: return WorldSync._local_tp != ride_tp and me.riding == host_proxy, 5): return false
	var placed_tp := WorldSync._local_tp
	await _wait_mark("host_carried")
	if not await _step("rode along without correction", func() -> bool:
		var off := me.global_position - host_proxy.global_position
		return WorldSync._local_tp == placed_tp and me.riding == host_proxy and Vector2(off.x, off.z).length() < 0.7, 3): return false
	# PBZ-024: the host moves this character to its spawn and knocks it back eleven times.
	var knocks := [0]
	me.impulsed.connect(func(_dv: Vector3, _clamped: bool) -> void: knocks[0] += 1)
	var knock_tp := WorldSync._local_tp
	_mark("client_knock_ready")
	if not await _step("moved for the knockback test", func() -> bool: return WorldSync._local_tp != knock_tp, 5): return false
	var knocked_tp := WorldSync._local_tp
	await _wait_mark("host_knocked")
	if not await _step("knocked back without correction", func() -> bool:
		return knocks[0] == 11 and me.impulse_ack == 11 and WorldSync._local_tp == knocked_tp, 3): return false
	# PBZ-025: the host finds this character inside geometry (a block only the host has) and
	# recovers it (technical, reason given); then a fall into the void is an elimination instead.
	var recovered: Array[String] = []
	var eliminated: Array[StringName] = []
	WorldSync.player_recovered.connect(func(uid: String, reason: String) -> void:
		if uid == me.user_id:
			recovered.append(reason))
	WorldSync.player_eliminated.connect(func(uid: String, cause: StringName) -> void:
		if uid == me.user_id:
			eliminated.append(cause))
	_mark("client_stuck_ready")
	if not await _step("recovered from being stuck (technical, not a death)", func() -> bool:
		return recovered.size() == 1 and recovered[0] == "stuck in geometry" and eliminated.is_empty() and me.global_position.distance_to(spawn) < 0.3, 10): return false
	await _wait_mark("host_unstuck")
	me.global_position = Vector3(me.global_position.x, -20.0, me.global_position.z)
	_mark("client_fell")
	if not await _step("fell into the void: eliminated, back at spawn", func() -> bool:
		return eliminated.size() == 1 and eliminated[0] == &"void" and recovered.size() == 1 and me.global_position.distance_to(spawn) < 0.3 and me.velocity.length() < 0.5, 5): return false
	await get_tree().create_timer(1.0).timeout
	await Session.leave()
	if not await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	return await _step("world released", func() -> bool: return WorldSync.world == null and WorldSync.players.is_empty(), 5)


func _host_objects() -> bool:
	for file in DirAccess.get_files_at(_dir()):
		if file.begins_with("mark_"):
			DirAccess.remove_absolute(_dir().path_join(file))
	if not await _host_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var client: PlayerCharacter = null
	for p: PlayerCharacter in WorldSync.players.values():
		if not p.is_local:
			client = p
	var ball := _entity("BeachBall") as NetProp
	var door := _entity("Interaction/DoorWallDoor") as Door
	var switch := _entity("Interaction/DoorLampSwitch") as LightSwitch
	if ball == null or door == null or switch == null:
		_log("entities missing: %s" % str(WorldSync.entities.map(func(e: Node) -> String: return str(e.get("net_id")))))
		return false
	# 1. Client picks the ball up; the host's own competing request is refused.
	if not await _step("client holds ball", func() -> bool: return ball.holder == client.user_id, 20): return false
	WorldSync.teleport_player(me.user_id, ball.global_position + Vector3(1.2, -ball.global_position.y + 0.05, 0), 0.0)
	await get_tree().create_timer(0.3).timeout
	var refused := int(WorldSync.stats.refused)
	WorldSync.request_interact(ball, ball.global_position)
	if not await _step("competing pickup refused", func() -> bool: return int(WorldSync.stats.refused) > refused and ball.holder == client.user_id, 3): return false
	_mark("host_tried")
	# 2. Throw: the ball flies, bounces (impact + gameplay noise) and comes to rest.
	if not await _step("ball thrown", func() -> bool: return ball.holder == "" and ball.linear_velocity.length() > 3.0, 10): return false
	if not await _step("ball impact", func() -> bool: return ball._impact_seq > 0, 10): return false
	if not await _step("impact noise event", func() -> bool: return GameNoise.recent.any(func(e: Dictionary) -> bool: return e.category == &"impact"), 3): return false
	if not await _step("ball at rest", func() -> bool: return ball.sleeping, 25): return false
	await get_tree().create_timer(0.3).timeout
	_mark("ball_rest", var_to_str([ball.global_position, ball._impact_seq]))
	# 3. Door: the host opens it; a far client request is refused; a near one closes it.
	WorldSync.teleport_player(me.user_id, Vector3(-0.4, 0.05, -22.6), 0.0)
	await get_tree().create_timer(0.4).timeout
	_aim_at(me, door.panel_body().global_position)
	await get_tree().create_timer(0.1).timeout
	me.input.press("interact")
	if not await _step("host opened door", func() -> bool: return door.is_open, 3): return false
	_aim_at(me, switch.global_position)
	await get_tree().create_timer(0.1).timeout
	me.input.press("interact")
	if not await _step("host switched lamp on", func() -> bool: return switch.is_on, 3): return false
	_mark("door_open")
	await _wait_mark("far_request")
	await get_tree().create_timer(1.0).timeout
	if not door.is_open or int(WorldSync.stats.refused) < 2:
		_log("far door request was not refused (open %s, refused %d)" % [door.is_open, WorldSync.stats.refused])
		return false
	_log("far door request refused")
	WorldSync.teleport_player(client.user_id, Vector3(0.9, 0.05, -23.0), 0.0)
	if not await _step("client closed door", func() -> bool: return not door.is_open, 15): return false
	# 4. Flashlight replication.
	if not await _step("client flashlight visible", func() -> bool: return client.flashlight_on and client._flashlight != null and client._flashlight.visible, 15): return false
	# 5. The holder leaves while carrying the ball: it drops.
	await _wait_mark("client_holding_again")
	if not await _step("client holds ball again", func() -> bool: return ball.holder == client.user_id, 5): return false
	if not await _step("ball released on leave", func() -> bool: return ball.holder == "" and not ball.freeze, 30): return false
	_log("sync stats %s" % str(WorldSync.stats))
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_objects() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var ball := _entity("BeachBall") as NetProp
	var door := _entity("Interaction/DoorWallDoor") as Door
	var switch := _entity("Interaction/DoorLampSwitch") as LightSwitch
	var lamp := switch.get_node(switch.targets[0]) as LightFixture
	await get_tree().create_timer(1.0).timeout
	if not await _walk_to(me, ball.global_position, 1.3): return false
	_aim_at(me, ball.global_position)
	await get_tree().create_timer(0.15).timeout
	me.input.press("interact")
	if not await _step("holding ball", func() -> bool: return ball.holder == me.user_id, 5): return false
	if not await _step("ball in hand", func() -> bool: return ball.global_position.distance_to(me.get_hold_point(ball.radius)) < 0.05 and me.hold_point != null, 3): return false
	await _wait_mark("host_tried")
	if ball.holder != me.user_id: return false
	me.pitch = 0.35
	await get_tree().create_timer(0.15).timeout
	me.input.press("throw")
	if not await _step("ball released", func() -> bool: return ball.holder == "" and me.hold_point == null, 5): return false
	var rest: Array = str_to_var(await _wait_mark("ball_rest"))
	if not await _step("ball converged", func() -> bool: return ball.global_position.distance_to(rest[0]) < 0.05, 5): return false
	_log("ball error %.4f m, impacts seen %d of %d" % [ball.global_position.distance_to(rest[0]), ball._seen_impact, rest[1]])
	if ball._seen_impact != int(rest[1]): return false
	await _wait_mark("door_open")
	if not await _step("door open here", func() -> bool: return door.is_open and door.get_open_amount() > 0.99, 3): return false
	if not await _step("lamp on here", func() -> bool: return switch.is_on and lamp.is_on and lamp.get_node("Light").visible, 3): return false
	WorldSync.request_interact(door, door.panel_body().global_position)  # from far away
	_mark("far_request")
	if not await _step("moved to the door by the host", func() -> bool: return me.global_position.distance_to(Vector3(0.9, 0.05, -23.0)) < 0.3, 15): return false
	await get_tree().create_timer(0.3).timeout
	_aim_at(me, door.panel_body().global_position)
	await get_tree().create_timer(0.15).timeout
	me.input.press("interact")
	if not await _step("door closed here", func() -> bool: return not door.is_open and door.get_open_amount() < 0.01, 5): return false
	me.input.press("flashlight")
	await get_tree().create_timer(0.5).timeout
	if not await _walk_to(me, Vector3(0, 0, -12), 1.0): return false  # through the arena opening
	if not await _walk_to(me, ball.global_position, 1.3): return false
	_aim_at(me, ball.global_position)
	await get_tree().create_timer(0.15).timeout
	me.input.press("interact")
	if not await _step("holding ball again", func() -> bool: return ball.holder == me.user_id, 5): return false
	_mark("client_holding_again")
	await get_tree().create_timer(1.0).timeout
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


## Batch 03 voice pair (local ENet transport, synthetic microphone; not EOS evidence): lobby
## voice is global, match voice is spatial with distance and speaking intensity, metadata is
## validated and bounded by the host, voice noise events, local mute, cleanup on leave.
func _host_voice() -> bool:
	for file in DirAccess.get_files_at(_dir()):
		if file.begins_with("mark_"):
			DirAccess.remove_absolute(_dir().path_join(file))
	_prepare_voice()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E voice", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	if not await _step("voice channel connected", func() -> bool: return Voice.transport.is_connected_to_channel(), 10): return false
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	var client := ""
	for user_id: String in Session.roster:
		if user_id != Session.local_user_id():
			client = user_id
	# 1. Lobby: client voice arrives and plays globally (no spatial route).
	await _wait_mark("client_lobby_speaking")
	if not await _step("client voice received", func() -> bool: return Voice.speakers.has(client) and Voice.transport.stats.frames_received > 20, 5): return false
	if not await _step("client speaking indicator", func() -> bool: return Voice.is_speaking(client), 3): return false
	var speaker: VoiceSpeaker = Voice.speakers[client]
	if not await _step("lobby voice is global", func() -> bool:
			return speaker.tap(VoiceTap.Kind.GLOBAL) != null and speaker.tap(VoiceTap.Kind.GLOBAL).target_gain > 0.9 and speaker.tap(VoiceTap.Kind.DIRECT) == null, 3): return false
	await _speak(1.0, 0.0563)
	_mark("host_lobby_spoke")
	await _wait_mark("client_heard_host")
	# 2. Match: spatial voice with distance and speaking intensity.
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live(), 30): return false
	if not await _step("both characters spawned", func() -> bool: return WorldSync.players.size() == 2 and WorldSync.local_player() != null, 10): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var y := me.global_position.y
	WorldSync.teleport_player(Session.local_user_id(), Vector3(-12, y, 44), 0.0, "test")
	WorldSync.teleport_player(client, Vector3(-8, y, 44), 0.0, "test")
	await get_tree().create_timer(0.6).timeout
	_mark("placed_near")
	await _wait_mark("client_speaking_normal")
	var direct := speaker.tap(VoiceTap.Kind.DIRECT)
	if not await _step("spatial route at 4 m", func() -> bool:
			return speaker.tap(VoiceTap.Kind.DIRECT) != null and speaker.tap(VoiceTap.Kind.DIRECT).target_gain > 0.3 and speaker.tap(VoiceTap.Kind.GLOBAL).target_gain == 0.0, 3): return false
	direct = speaker.tap(VoiceTap.Kind.DIRECT)
	var normal_intensity := float(Voice.remote.get(client, {}).get("intensity", -1.0))
	var events := GameNoise.recent.filter(func(e: Dictionary) -> bool: return e.category == &"voice" and e.source_id == client)
	_log("normal: intensity %.2f, gain %.2f, voice noise events %d (radius %s)" % [normal_intensity, direct.target_gain, events.size(), events[-1].radius if not events.is_empty() else "-"])
	if events.is_empty() or absf(normal_intensity - 0.5) > 0.2: return false
	if absf(float(events[-1].radius) - SpeakingIntensity.range_for(float(events[-1].intensity), Voice.config)) > 0.01: return false
	await _wait_mark("client_spoke_normal")
	WorldSync.teleport_player(client, Vector3(13, y, 44), 0.0, "test")  # 25 m
	await get_tree().create_timer(0.6).timeout
	_mark("placed_far")
	await _wait_mark("client_speaking_far_normal")
	_log("normal at 25 m: gain %.3f" % direct.target_gain)
	if direct.target_gain > 0.0001: return false
	await _wait_mark("client_shouting")
	if not await _step("shout audible at 25 m", func() -> bool: return direct.target_gain > 0.01, 3): return false
	_log("shout at 25 m: intensity %.2f, gain %.3f" % [float(Voice.remote.get(client, {}).get("intensity", -1.0)), direct.target_gain])
	await _wait_mark("client_shouted")
	if not await _step("speaking ended", func() -> bool: return not Voice.remote.has(client), 3): return false
	# 3. Hostile metadata is bounded; invalid device routes are rejected.
	await _wait_mark("client_sent_bad_meta")
	await get_tree().create_timer(0.3).timeout
	var meta: Dictionary = Voice.remote.get(client, {})
	_log("hostile metadata -> %s" % str(meta))
	if meta.is_empty() or float(meta.intensity) > 1.0 or str(meta.route) != "": return false
	# 4. Local mute stops reception; unmute resumes it.
	var pref_before: Dictionary = Voice.player_prefs(client).duplicate()
	Voice.set_player_muted(client, true)
	_mark("host_muted")
	await _wait_mark("client_spoke_muted")
	var muted_frames := int(Voice.transport.stats.frames_received)
	await get_tree().create_timer(0.5).timeout
	if Voice.transport.stats.frames_received != muted_frames: return false
	Voice.set_player_muted(client, false)
	Voice.set_player_volume(client, float(pref_before.volume))
	_mark("host_unmuted")
	await _wait_mark("client_spoke_unmuted")
	if not await _step("unmuted voice received", func() -> bool: return Voice.transport.stats.frames_received > muted_frames + 20, 3): return false
	# 5. Acoustics: speaker inside the closed hum room, listener outside its west wall; then the
	# door opens (the sound goes around the corner through the doorway).
	WorldSync.teleport_player(Session.local_user_id(), Vector3(-14, y, 24), 0.0, "test")
	WorldSync.teleport_player(client, Vector3(-8, y, 24), 0.0, "test")
	await get_tree().create_timer(0.6).timeout
	_mark("placed_room")
	await _wait_mark("client_speaking_room")
	await get_tree().create_timer(0.4).timeout
	var closed_gain := direct.target_gain
	var closed_cutoff := direct.cutoff_hz
	var door := _entity("Sound/HumRoomNorthDoor")
	if door == null:
		for entity in WorldSync.entities:
			if str(entity.name) == "HumRoomNorthDoor":
				door = entity
	door.apply_state({open = true})
	WorldSync.broadcast_entity(door)
	await get_tree().create_timer(1.0).timeout
	var open_gain := direct.target_gain
	_log("voice through the closed room: gain %.4f cutoff %d Hz; door open: gain %.4f cutoff %d Hz" % [closed_gain, closed_cutoff, open_gain, direct.cutoff_hz])
	if not (closed_gain > 0.0 and closed_gain < 0.03 and closed_cutoff < 800.0 and open_gain > 0.1 and direct.cutoff_hz > 5000.0): return false
	_mark("room_checked")
	# 6. Remote voice routing: the client holds Intercom A (room A); the host stands in room B next
	# to Intercom B. The voice plays only from Intercom B's speaker (intercom profile), never
	# twice; walking out of reach releases the device on the host.
	var intercom_a := _entity_named("IntercomRoomAIntercom") as VoiceDevice
	var intercom_b := _entity_named("IntercomRoomBIntercom") as VoiceDevice
	var radio := _entity_named("RadioSouth") as VoiceDevice
	if intercom_a == null or intercom_b == null or radio == null: return false
	if not (intercom_b.receives_from(intercom_a.net_id) and not intercom_a.receives_from(intercom_a.net_id) and not radio.receives_from(intercom_a.net_id)):
		_log("pairing wrong")
		return false
	WorldSync.teleport_player(Session.local_user_id(), Vector3(25, y, 24.0), PI, "test")
	WorldSync.teleport_player(client, Vector3(17, y, 24.6), PI, "test")
	await get_tree().create_timer(0.6).timeout
	_mark("placed_intercom")
	if not await _step("client holds intercom A", func() -> bool: return intercom_a.is_held_by(client), 5): return false
	await _wait_mark("client_speaking_intercom")
	if not await _step("routed voice from intercom B", func() -> bool:
			var tap := speaker.tap(VoiceTap.Kind.DEVICE, intercom_b.net_id)
			return tap != null and tap.target_gain > 0.5 and speaker.tap(VoiceTap.Kind.DIRECT).target_gain == 0.0, 3): return false
	var device_tap := speaker.tap(VoiceTap.Kind.DEVICE, intercom_b.net_id)
	var routed := GameNoise.recent.filter(func(e: Dictionary) -> bool: return e.category == &"voice_device" and e.source_id == client)
	var bus_effects := AudioServer.get_bus_effect_count(AudioServer.get_bus_index(device_tap.bus))
	_log("intercom: device gain %.2f, direct %.2f, route %s, device noise events %d, bus effects %d" % [
		device_tap.target_gain, speaker.tap(VoiceTap.Kind.DIRECT).target_gain, Voice.remote.get(client, {}).get("route", "?"), routed.size(), bus_effects])
	if routed.is_empty() or str(Voice.remote.get(client, {}).get("route", "")) != intercom_a.net_id or bus_effects < 3: return false
	WorldSync.teleport_player(client, Vector3(17, y, 21.0), PI, "test")  # out of reach, still talking
	if not await _step("host released the device", func() -> bool: return not intercom_a.is_held_by(client), 3): return false
	if not await _step("route rejected after release", func() -> bool: return str(Voice.remote.get(client, {}).get("route", "")) == "" and device_tap.target_gain == 0.0, 3): return false
	_mark("intercom_checked")
	# 7. Leaving removes the speaker.
	if not await _step("client speaker removed", func() -> bool: return not Voice.speakers.has(client), 30): return false
	_log("voice stats %s transport %s" % [str(Voice.stats), str(Voice.transport.stats)])
	await Session.leave()
	if not await _step("voice channel closed", func() -> bool: return Voice.transport.state == VoiceTransport.State.OFF and not Voice.mic.is_requested(&"session"), 10): return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_voice() -> bool:
	_prepare_voice()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	if not await _step("voice channel connected", func() -> bool: return Voice.transport.is_connected_to_channel(), 10): return false
	if not await _step("session microphone requested", func() -> bool: return Voice.mic.is_requested(&"session"), 3): return false
	await _speak(0.3, 0.0563)
	_mark("client_lobby_speaking")
	await _speak(1.0, 0.0563)
	await _wait_mark("host_lobby_spoke")
	var host := Session.host_entry().user_id as String
	if not await _step("host voice received (global)", func() -> bool:
			return Voice.speakers.has(host) and Voice.speakers[host].tap(VoiceTap.Kind.GLOBAL) != null, 3): return false
	_mark("client_heard_host")
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live(), 40): return false
	if not await _step("both characters spawned", func() -> bool: return WorldSync.players.size() == 2 and WorldSync.local_player() != null, 10): return false
	WorldSync.local_player().input.scripted = true
	await _wait_mark("placed_near")
	await _speak(0.8, 0.0563)  # normal speech (-28 dB)
	_mark("client_speaking_normal")
	await _speak(1.2, 0.0563)
	_mark("client_spoke_normal")
	await _wait_mark("placed_far")
	await _speak(0.8, 0.0563)
	_mark("client_speaking_far_normal")
	await _speak(0.8, 0.0563)
	await _speak(0.4, 0.355)  # shouting (-12 dB)
	_mark("client_shouting")
	await _speak(1.2, 0.355)
	_mark("client_shouted")
	await get_tree().create_timer(1.0).timeout  # transmission ended (watchdog/hangover)
	Voice._rpc_meta.rpc_id(1, 9999, 65535)  # hostile: out-of-range intensity, unknown route
	_mark("client_sent_bad_meta")
	await _wait_mark("host_muted")
	await _speak(1.0, 0.0563)
	_mark("client_spoke_muted")
	await _wait_mark("host_unmuted")
	await _speak(1.0, 0.0563)
	_mark("client_spoke_unmuted")
	await _wait_mark("placed_room")
	await _speak(0.6, 0.0563)
	_mark("client_speaking_room")
	await _speak(2.2, 0.0563)
	await _wait_mark("room_checked")
	await _wait_mark("placed_intercom")
	var intercom := _entity_named("IntercomRoomAIntercom") as VoiceDevice
	intercom.begin_local_hold()
	await _speak(0.6, 0.0563)
	_mark("client_speaking_intercom")
	var talk_until := Time.get_ticks_msec() + 15000
	while not FileAccess.file_exists(_dir().path_join("mark_intercom_checked.txt")) and Time.get_ticks_msec() < talk_until:
		await _speak(0.3, 0.0563)
	if is_instance_valid(intercom):
		intercom.end_local_hold()
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


## Headless instances have no microphone: accept the notice, use voice activation, and stop the
## real capture loop so only the synthetic chunks from _speak() reach Voice.
# --- Administration pair (Batch 03 Tasks 25-35) --------------------------------------------------

func _host_admin() -> bool:
	_prepare_voice()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E admin", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var code := Session.lobby_code()
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(code)
	file.close()
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	var client := _other_user()
	# 1. The client tries host powers (refused locally; no RPC exists) and a vote against the host.
	await _wait_mark("client_tried_host_actions")
	if not await _step("host unaffected by client attempts", func() -> bool:
			return Session.state == Session.State.LOBBY and Session.roster.size() == 2 and not Admin.vote_active() and not Session.roster[client].muted, 3): return false
	# 2. Global mute in the lobby: the muted client's voice is not played; unmute restores it.
	# Painting Ball Z (PBZ-009): voice is retired, so the voice moderation steps run only with
	# communication/voice_enabled on; kick, restart, return to lobby and end session always run.
	var voice := Product.voice_enabled()
	if voice:
		if Admin.set_global_mute(client, true) != "": return false
		_mark("muted")
		await _wait_mark("client_spoke_muted")
		if not await _step("muted client not heard", func() -> bool: return not Voice.is_speaking(client) and not Voice.speakers.has(client), 2): return false
		if Admin.set_global_mute(client, false) != "": return false
		_mark("unmuted")
		await _wait_mark("client_speaking_unmuted")
		if not await _step("unmuted client heard", func() -> bool: return Voice.speakers.has(client) and Voice.is_speaking(client), 3): return false
		await _wait_mark("client_spoke_unmuted")
		Admin.set_global_mute(client, true)  # must survive restart and return to lobby
	# 3. Match, then a full restart.
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live(), 30): return false
	if not await _step("both characters spawned", func() -> bool: return WorldSync.players.size() == 2 and WorldSync.local_player() != null, 10): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var door := _first_door()
	var ball := _entity_named("BeachBall") as Node3D
	var ball_start := ball.global_position
	door.host_interact(me)
	ball.global_position = ball_start + Vector3(4, 1, 3)
	WorldSync.teleport_player(Session.local_user_id(), me.global_position + Vector3(6, 0, 6), 0.0, "test")
	await get_tree().create_timer(0.5).timeout
	if not await _step("world changed before restart", func() -> bool: return door.is_open and ball.global_position.distance_to(ball_start) > 2.0, 3): return false
	var door_name := door.name
	var old_match := Session.match_id
	await _wait_mark("client_ready_for_restart")
	if Admin.restart_match() != "": return false
	if not await _step("match restarted", func() -> bool:
			return Session.state == Session.State.ACTIVE and Session.match_id != old_match and WorldSync.players.size() == 2 and WorldSync.local_player() != null, 40): return false
	await get_tree().create_timer(0.5).timeout
	me = WorldSync.local_player()
	var spawn := WorldSync.world.spawn_transform(WorldSync.world.assigned_spawn(Session.local_user_id())).origin
	door = _entity_named(door_name) as Door
	ball = _entity_named("BeachBall") as Node3D
	if not await _step("fresh world after restart", func() -> bool:
			return not door.is_open and ball.global_position.distance_to(ball_start) < 0.5 and Vector2(me.global_position.x - spawn.x, me.global_position.z - spawn.z).length() < 1.0, 5): return false
	if voice and not await _step("mute and voice channel kept", func() -> bool: return Session.roster[client].muted and Voice.transport.is_connected_to_channel(), 3): return false
	_mark("restarted")
	await _wait_mark("client_checked_restart")
	# 4. Return everyone to the lobby, then play again.
	if Admin.return_to_lobby() != "": return false
	if not await _step("back in the lobby", func() -> bool:
			return Session.state == Session.State.LOBBY and WorldSync.world == null and not Session.all_ready() and Session.lobby_code() == code, 5): return false
	if voice and not await _step("mute kept in the lobby", func() -> bool: return Session.roster[client].muted and Voice.transport.is_connected_to_channel(), 3): return false
	await _wait_mark("client_checked_lobby")
	Session.set_ready(true)
	if not await _step("all ready again", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "": return false
	if not await _step("second match active", func() -> bool: return Session.state == Session.State.ACTIVE and WorldSync.players.size() == 2, 40): return false
	await _wait_mark("client_in_second_match")
	# 5. Kick: removal, cleanup, exclusion.
	if Admin.kick(client) != "": return false
	if not await _step("client removed", func() -> bool:
			return Session.roster.size() == 1 and WorldSync.players.size() == 1 and Session.excluded.has(client) and not (voice and Voice.speakers.has(client)), 5): return false
	if not await _step("removal message", func() -> bool: return _chat.any(func(t: String) -> bool: return t.contains("was removed by the host")), 3): return false
	_mark("kicked")
	await _wait_mark("client_rejoin_refused")
	if not await _step("excluded player not readmitted", func() -> bool: return Session.roster.size() == 1, 3): return false
	# 6. End the session; a new session admits the player again (no permanent ban); end it too.
	if Admin.end_session() != "": return false
	if not await _step("session ended", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	Session.host_lobby({name = "E2E admin 2", public = false, capacity = 4, late_join = false})
	if not await _step("second lobby created", func() -> bool: return Session.state == Session.State.LOBBY and Session.excluded.is_empty(), 40): return false
	_mark("new_code", Session.lobby_code())
	if not await _step("client joined the new session", func() -> bool: return Session.roster.size() == 2 and not Session.roster[_other_user()].muted, 90): return false
	await _wait_mark("client_in_new_session")
	if Admin.end_session() != "": return false
	return await _step("ended for everyone", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_admin() -> bool:
	_prepare_voice()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	var voice := Product.voice_enabled()  # PBZ-009: voice steps only with voice enabled
	if voice and not await _step("voice channel connected", func() -> bool: return Voice.transport.is_connected_to_channel(), 10): return false
	var host := str(Session.host_entry().user_id)
	var refusals := [Admin.kick(host), Admin.set_global_mute(host, true), Admin.restart_match(), Admin.return_to_lobby(),
		Admin.end_session(), Admin.start_vote_kick(host)]
	_log("client refusals: %s" % str(refusals))
	if refusals.has(""): return false
	Admin._rpc_vote_start.rpc_id(1, host)  # bypasses the local check: the host must refuse it
	if not await _step("host refuses a vote against the host", func() -> bool: return _chat.any(func(t: String) -> bool: return t.contains("The host cannot be vote-kicked")), 5): return false
	_mark("client_tried_host_actions")
	if voice:
		await _wait_mark("muted")
		if not await _step("told it is muted", func() -> bool:
				return Voice.local_status() == "Muted by the host" and not Voice.mic.is_requested(&"session") and _chat.any(func(t: String) -> bool: return t.contains("The host muted your voice")), 5): return false
		await _speak(0.6, 0.0563)
		if Voice.transmitting: return false
		_mark("client_spoke_muted")
		await _wait_mark("unmuted")
		if not await _step("unmuted", func() -> bool: return Voice.local_status() != "Muted by the host" and Voice.mic.is_requested(&"session"), 5): return false
		await _speak(0.5, 0.0563)
		_mark("client_speaking_unmuted")
		await _speak(1.0, 0.0563)
		_mark("client_spoke_unmuted")
	elif not await _step("no microphone without voice", func() -> bool: return Voice.transport == null and not Voice.mic.is_requested(&"session"), 3): return false
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live(), 40): return false
	if not await _step("both characters spawned", func() -> bool: return WorldSync.players.size() == 2 and WorldSync.local_player() != null, 10): return false
	var old_match := Session.match_id
	var door_name := _first_door().name
	if not await _step("door opened by the host", func() -> bool: return _first_door().is_open, 10): return false
	_mark("client_ready_for_restart")
	if not await _step("match restarted", func() -> bool:
			return Session.state == Session.State.ACTIVE and Session.match_id != old_match and WorldSync.players.size() == 2 and WorldSync.local_player() != null, 40): return false
	await get_tree().create_timer(0.5).timeout
	if not await _step("fresh world on the client", func() -> bool:
			return not (_entity_named(door_name) as Door).is_open and (not voice or (Voice.local_status() == "Muted by the host" and Voice.transport.is_connected_to_channel())), 5): return false
	_mark("client_checked_restart")
	if not await _step("returned to the lobby", func() -> bool:
			return Session.state == Session.State.LOBBY and WorldSync.world == null and WorldSync.local_player() == null \
				and not bool(Session.roster[Session.local_user_id()].ready) and Session.lobby_code() == code, 20): return false
	Session.set_ready(true)
	_mark("client_checked_lobby")
	if not await _step("second match active", func() -> bool: return Session.state == Session.State.ACTIVE and WorldSync.players.size() == 2, 40): return false
	_mark("client_in_second_match")
	if not await _step("removed by the host", func() -> bool:
			return Session.state == Session.State.FAILED and Session.last_error_title == "Removed from session" and Session.last_error.contains("by the host"), 20): return false
	if not await _step("voice and microphone released", func() -> bool: return (not voice or Voice.transport.state == VoiceTransport.State.OFF) and not Voice.mic.is_requested(&"session") and WorldSync.world == null, 5): return false
	Session.acknowledge_failure()
	await _wait_mark("kicked")
	if Session.join_by_code(code) != "": return false
	# Late joining is off (PBZ-008), so the lobby check already refuses; the host's exclusion check
	# itself is covered by the admission unit tests (test_admission_rules).
	if not await _step("rejoin refused", func() -> bool: return Session.state == Session.State.FAILED \
			and (Session.last_error.contains("cannot rejoin") or Session.last_error.contains("late joining")), 60): return false
	Session.acknowledge_failure()
	_mark("client_rejoin_refused")
	var new_code := (await _wait_mark("new_code")).strip_edges()
	if Session.join_by_code(new_code) != "": return false
	if not await _step("joined the new session", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	_mark("client_in_new_session")
	if not await _step("session ended by the host", func() -> bool:
			return Session.state == Session.State.FAILED and Session.last_error_title == "Session ended" and Session.last_error == "The host ended the session.", 40): return false
	Session.acknowledge_failure()
	return Session.state == Session.State.MAIN_MENU


# --- Vote kick group (three instances: tests/e2e/run_group.sh) ------------------------------------

func _host_vote() -> bool:
	ProjectSettings.set_setting("administration/vote_kick_cooldown_sec", 3.0)
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E vote", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()
	if not await _step("three players", func() -> bool: return Session.roster.size() == 3, 120): return false
	var target := (await _wait_mark("id_client_target")).strip_edges()
	# 1. Initiator Yes, target No, host No: 1 of 2 needed -> fails at once.
	if not await _step("vote 1 running", func() -> bool:
			return Admin.vote_active() and int(Admin.vote.required) == 2 and (Admin.vote.eligible as Array).size() == 3 and int(Admin.vote.yes) == 1, 20): return false
	if not await _step("target voted No", func() -> bool: return int(Admin.vote.get("no", 0)) == 1, 10): return false
	Admin.cast_vote(false)
	if not await _step("vote 1 failed", func() -> bool:
			return not Admin.vote_active() and _chat.any(func(t: String) -> bool: return t.begins_with("Vote failed")) and Session.roster.size() == 3, 5): return false
	_mark("vote1_done")
	# 2. Target leaves during a vote -> cancelled; the target may come back (not removed).
	if not await _step("vote 2 running", func() -> bool: return Admin.vote_active(), 20): return false
	_mark("vote2_running")
	if not await _step("vote 2 cancelled", func() -> bool:
			return not Admin.vote_active() and _chat.any(func(t: String) -> bool: return t.begins_with("Vote cancelled") and t.contains("left the session")), 15): return false
	if not await _step("target back", func() -> bool: return Session.roster.size() == 3 and Session.roster.has(target), 60): return false
	_mark("target_back")
	# 3. Host votes Yes: 2 of 2 -> passes, target removed and excluded.
	if not await _step("vote 3 running", func() -> bool: return Admin.vote_active(), 25): return false
	Admin.cast_vote(true)
	if not await _step("vote 3 passed", func() -> bool:
			return Session.roster.size() == 2 and not Session.roster.has(target) and Session.excluded.has(target) \
				and _chat.any(func(t: String) -> bool: return t.contains("removed by a player vote")), 10): return false
	await _wait_mark("target_rejoin_refused")
	if not await _step("target not readmitted", func() -> bool: return Session.roster.size() == 2, 3): return false
	_mark("host_done")
	await get_tree().create_timer(1.0).timeout
	# End Session (Batch 04: Leave would hand the session to the other player instead).
	if Session.end_session() != "": return false
	return await _step("session ended", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_vote() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	if not await _step("three players", func() -> bool: return Session.roster.size() == 3, 60): return false
	var target := (await _wait_mark("id_client_target")).strip_edges()
	var host := str(Session.host_entry().user_id)
	if Admin.start_vote_kick(host) == "": return false
	if Admin.start_vote_kick(target) != "": return false
	if not await _step("vote 1 started with my Yes", func() -> bool: return Admin.vote_active() and Admin.local_vote_state() == "yes", 5): return false
	Admin._rpc_vote_cast.rpc_id(1, int(Admin.vote.id), true)  # duplicate vote
	if not await _step("duplicate vote refused", func() -> bool: return _chat.any(func(t: String) -> bool: return t.contains("You already voted")), 5): return false
	await _wait_mark("vote1_done")
	if Admin.start_vote_kick(target) != "": return false  # the cooldown is only known to the host
	if not await _step("cooldown refused", func() -> bool:
			return _chat.any(func(t: String) -> bool: return t.contains("You can start another vote in")) and not Admin.vote_active(), 5): return false
	await get_tree().create_timer(3.3).timeout
	if Admin.start_vote_kick(target) != "": return false
	if not await _step("vote 2 cancelled when the target left", func() -> bool:
			return _chat.any(func(t: String) -> bool: return t.begins_with("Vote cancelled")) and not Admin.vote_active(), 20): return false
	await _wait_mark("target_back")
	await get_tree().create_timer(3.3).timeout
	if Admin.start_vote_kick(target) != "": return false
	if not await _step("vote 3 passed", func() -> bool:
			return _chat.any(func(t: String) -> bool: return t.begins_with("Vote passed")) and Session.roster.size() == 2, 25): return false
	await _wait_mark("host_done")
	return await _step("session closed by the host", func() -> bool: return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU], 20)


func _client_target() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	_mark("id_client_target", Session.local_user_id())
	if not await _step("vote against me", func() -> bool: return Admin.vote_active() and str(Admin.vote.target) == Session.local_user_id(), 30): return false
	Admin._rpc_vote_cast.rpc_id(1, int(Admin.vote.id), true)
	if not await _step("own Yes refused", func() -> bool: return _chat.any(func(t: String) -> bool: return t.contains("You cannot vote to remove yourself")), 5): return false
	Admin.cast_vote(false)
	await _wait_mark("vote1_done")
	if not await _step("vote 2 against me", func() -> bool: return Admin.vote_active(), 30): return false
	await _wait_mark("vote2_running")
	await Session.leave()
	if not await _step("left", func() -> bool: return Session.state == Session.State.MAIN_MENU and not Admin.vote_active(), 20): return false
	if Session.join_by_code(code) != "": return false
	if not await _step("rejoined (not removed)", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	if not await _step("removed by vote", func() -> bool:
			return Session.state == Session.State.FAILED and Session.last_error_title == "Removed from session" and Session.last_error.contains("player vote"), 40): return false
	Session.acknowledge_failure()
	if Session.join_by_code(code) != "": return false
	if not await _step("rejoin refused", func() -> bool: return Session.state == Session.State.FAILED and Session.last_error.contains("cannot rejoin"), 60): return false
	Session.acknowledge_failure()
	_mark("target_rejoin_refused")
	return true


# --- PBZ-013: automated clients and test targets (test fixtures, not bots) ------------------------

## Host: N automated clients (own profiles and identities, --e2e-clients=N) join and ready; the host
## starts, every client drives its own character (AutoDriver through the scripted input path) and
## the host must see each client's character travel through the ordinary validated movement sync.
## Two TestTargets (strafing, static) float above the arena: deterministic motion, head and body
## shapes found by rays. Then the clients leave.
func _host_auto() -> bool:
	_clear_marks()
	var n := int(_args.get("--e2e-clients", "2"))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E automation", public = false, capacity = 8, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_write_code()
	if not await _step("%d automated clients in the lobby" % n, func() -> bool: return Session.roster.size() == n + 1, 120): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 60): return false
	if Session.start_match() != "": return false
	if not await _step("match active, every character spawned", func() -> bool: return Session.state == Session.State.ACTIVE 			and WorldSync.players.size() == n + 1, 60): return false
	var me := Session.local_user_id()
	var last := {}
	var travelled := {}
	for u: String in WorldSync.players:
		if u != me:
			last[u] = (WorldSync.players[u] as PlayerCharacter).global_position
			travelled[u] = 0.0
	_mark("drive")
	var above := (WorldSync.players[me] as PlayerCharacter).global_position + Vector3(0, 30, 0)
	var mover := TestTarget.spawn(WorldSync.world, above + Vector3(0, 0, -6), TestTarget.Pattern.STRAFE, 1.5, 3.0)
	var still := TestTarget.spawn(WorldSync.world, above + Vector3(8, 0, -6))
	if mover == null or still == null: return false
	if not await _step("every automated client's character travelled 3 m (host view)", func() -> bool:
			for u: String in last:
				var p := (WorldSync.players[u] as PlayerCharacter).global_position if WorldSync.players.has(u) else last[u] as Vector3
				travelled[u] = float(travelled[u]) + Vector2(p.x - last[u].x, p.z - last[u].z).length()
				last[u] = p
			return travelled.values().all(func(d: float) -> bool: return d >= 3.0), 40): return false
	_log("travelled %s" % str(travelled))
	if not await _step("target follows its deterministic pattern", func() -> bool:
			return mover.time > 0.5 and mover.position.distance_to(mover.position_at(mover.time)) < 0.001 				and mover.position.distance_to(mover.origin) > 0.05, 5):
		_log("target time %.3f at %s expected %s origin %s in tree %s physics %s" % [mover.time, mover.position, mover.position_at(mover.time),
			mover.origin, mover.is_inside_tree(), mover.is_physics_processing()])
		return false
	await get_tree().physics_frame
	var space := still.get_world_3d().direct_space_state
	var base := still.global_position
	var parts := []
	for height: float in [0.8, 1.65]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(base + Vector3(0, height, 3), base + Vector3(0, height, -3), 2))
		parts.append(still.part_of_shape(int(hit.shape)) if not hit.is_empty() and hit.collider == still else "")
	if not await _step("rays find the target's body and head", func() -> bool: return parts == ["body", "head"], 1): return false
	_mark("auto_done")
	if not await _step("automated clients left", func() -> bool: return Session.roster.size() == 1, 60): return false
	mover.queue_free()
	still.queue_free()
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


## Automated client: joins and readies like a player, then drives its own character with an
## AutoDriver pattern (--e2e-auto=<pattern>, default chosen from the identity) until the host is done.
func _client_auto() -> bool:
	if not await _join_and_ready("id_client_auto"): return false
	await _mark_wait("drive", 60)
	var seed := hash(Session.local_user_id()) & 0xffff
	var pattern := str(_args.get("--e2e-auto", AutoDriver.PATTERNS[1 + seed % (AutoDriver.PATTERNS.size() - 1)]))
	var driver := AutoDriver.attach(WorldSync.local_player(), pattern, seed)
	if driver == null: return false
	_log("driving pattern %s seed %d" % [pattern, seed])
	await _mark_wait("auto_done", 90)
	var moved := driver.distance
	driver.stop()
	if not await _step("own character moved by automated driving (%.1f m)" % moved, func() -> bool: return moved >= 3.0, 1): return false
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


# --- Batch 04: recovery and migration groups ----------------------------------------------------

func _mark_wait(mark_name: String, timeout_sec: float) -> String:
	var path := _dir().path_join("mark_%s.txt" % mark_name)
	if not await _step("mark " + mark_name, func() -> bool: return FileAccess.file_exists(path), timeout_sec):
		return "null"
	return FileAccess.get_file_as_string(path)


func _clear_marks() -> void:
	for file in DirAccess.get_files_at(_dir()):
		if file.begins_with("mark_"):
			DirAccess.remove_absolute(_dir().path_join(file))


func _write_code() -> void:
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()


func _toggle_first_door() -> bool:
	var door := _first_door()
	var st := door.get_state()
	st.open = not bool(st.open)
	door.apply_state(st)
	WorldSync.broadcast_entity(door)
	return bool(door.get_state().open)


func _first_prop() -> NetProp:
	for entity in WorldSync.entities:
		if entity is NetProp:
			return entity
	return null


func _join_and_ready(id_mark: String) -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	_mark(id_mark, Session.local_user_id())
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live(), 60): return false
	return await _step("character spawned", func() -> bool: return WorldSync.local_player() != null, 10)


func _host_recover() -> bool:
	_clear_marks()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E recovery", public = true, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_write_code()
	var early := (await _mark_wait("id_client_recover", 90)).strip_edges()
	var second := (await _mark_wait("id_client_cancel_recover", 90)).strip_edges()
	if not await _step("both clients in roster", func() -> bool: return Session.roster.has(early) and Session.roster.has(second), 60): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live() and WorldSync.players.size() == 3, 30): return false
	var seen := {reserved = false, second_reserved = false}
	Session.roster_changed.connect(func() -> void:
		if Session.is_away(early) and Session.reservation_left(early) > 0.0 and WorldSync.players.has(early):
			seen.reserved = true
		if Session.is_away(second) and Session.reservation_left(second) > 0.0 and WorldSync.players.has(second):
			seen.second_reserved = true)
	var early_groups := [Groups.team_of(early), Groups.color_of(early)]
	_mark("match_started")
	if not await _step("early client reserved after its connection dropped (character kept)", func() -> bool: return seen.reserved, 40): return false
	if Session.is_away(early) and not _nameplates_ok():  # checked only while it is still away
		_log("away player's nameplate shown or missing")
		return false
	if not await _step("reservation announced", func() -> bool: return _chat.any(func(t: String) -> bool: return t.contains("lost connection")), 5): return false
	if not await _step("early client back and synchronized", func() -> bool: return Session.roster.has(early) and not Session.is_away(early) \
			and Session.roster[early].loaded, 40): return false
	if not await _step("nameplates after reconnection", _nameplates_ok, 5): return false
	if not await _step("team and colour kept through the reconnection", func() -> bool: return [Groups.team_of(early), Groups.color_of(early)] == early_groups \
			and early_groups[0] >= 0, 5): return false
	# Leave while reconnecting (second client): the host only sees the lost connection, so the place
	# stays reserved until it expires; the player, now a new joiner, is refused (no late joining).
	_mark("cancel_test")
	if not await _step("place reserved after Leave during the reconnection", func() -> bool: return seen.second_reserved, 40): return false
	await _mark_wait("cancel_done", 120)
	if not await _step("refused player not readmitted", func() -> bool: return Session.is_away(second) and WorldSync.players.size() == 3, 2): return false
	_mark("early_leave")
	if not await _step("intentional leave releases the place at once", func() -> bool: return not Session.roster.has(early) \
			and not WorldSync.players.has(early) and _chat.any(func(t: String) -> bool: return t.ends_with(" left.")), 20): return false
	await _mark_wait("left_rejoin_refused", 90)
	if not await _step("player who left not readmitted to the running match", func() -> bool: return not Session.roster.has(early) \
			and not WorldSync.players.has(early), 2): return false
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_recover() -> bool:
	if not await _join_and_ready("id_client_recover"): return false
	var code := await _read_code()
	await _mark_wait("match_started", 150)
	var before := WorldSync.local_player().global_position
	var frozen := [false]
	Session.recovery.phase_changed.connect(func(_p: RecoveryState.Phase, _q: RecoveryState.Phase) -> void:
		if Session.is_frozen():
			frozen[0] = true)
	Session.recovery_node.dev_interrupt()
	if not await _step("recovering", func() -> bool: return Session.recovery.is_active(), 5): return false
	if not await _step("reconnected and synchronized", func() -> bool: return not Session.recovery.is_active() \
			and Session.state == Session.State.ACTIVE and Session.link_up() and WorldSync.local_player() != null, 40): return false
	var after := WorldSync.local_player().global_position
	_log("position before %s after %s, frozen %s" % [before, after, frozen[0]])
	if not await _step("nameplates after reconnection", _nameplates_ok, 5): return false
	if Product.voice_enabled() and not await _step("voice channel connected again", func() -> bool: return Voice.transport != null \
			and Voice.transport.state == VoiceTransport.State.CONNECTED, 15): return false  # PBZ-009: voice retired
	if not await _step("position kept, gameplay was frozen", func() -> bool: return before.distance_to(after) < 0.5 and frozen[0], 1): return false
	await _mark_wait("early_leave", 150)
	await Session.leave()
	if not await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	# PBZ-008: after an intentional leave the place is released; joining the running match again is
	# a new late join and is refused.
	if Session.join_by_code(code) != "": return false
	if not await _step("rejoin after leaving refused", func() -> bool: return Session.state == Session.State.FAILED \
			and Session.last_error.contains("late joining"), 60): return false
	Session.acknowledge_failure()
	_mark("left_rejoin_refused")
	return Session.state == Session.State.MAIN_MENU


## PBZ-155: phases long enough that only the client's developer actions end them.
const DEVMATCH_TIMINGS := {overview = 120.0, countdown = 120.0, round = 600.0, results = 120.0, shop = 90.0, maps = 3, arena = 60.0,
	respawn = 0.0, protection = 0.0}
## PBZ-154: what the devkeys client types into the developer menu as the next arena's seed.
const E2E_DEV_SEED := "e2e dev seed"


## Batch 04 closure, PBZ-153: the developer tools through the real input path (app, developer
## mode). Host: a client's shared request runs once for the client's transport identity and is
## announced; F5 opens the developer menu, where a network interruption is refused on the host and a
## host crash, once confirmed, stops hosting.
func _host_devkeys() -> bool:
	_clear_marks()
	if not await _step("dev tools present", func() -> bool: return DevTools.enabled() and _dev_tools_node() != null, 10): return false
	var probe_users: Array[String] = []
	DevControl.register("e2e_probe", "E2E Probe", func(user: String, _args: Dictionary) -> String:
		probe_users.append(user)
		return "")
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E dev keys", public = true, capacity = 4, late_join = true})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_write_code()
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live(), 40): return false
	var client := ""
	for user: String in Session.roster:
		if user != Session.local_user_id():
			client = user
	if not await _step("shared developer action from the client: once, for its transport identity, announced", func() -> bool:
			return (probe_users.size() == 1 and probe_users[0] == client and DevControl.used >= 1
				and _chat.any(func(t: String) -> bool: return t.begins_with("DEV: ") and t.ends_with(" used E2E Probe."))), 60): return false
	# PBZ-154: the client's next-arena seed, typed into the menu's field.
	if not await _step("the client's next arena seed held by the host and announced", func() -> bool:
			return (DevControl.next_seed == GenDescriptor.parse_seed(E2E_DEV_SEED) and DevControl.used == 2
				and _chat.any(func(t: String) -> bool: return t.ends_with(" used Next Arena Seed (seed %s for the next arena)." % GenDescriptor.seed_text(DevControl.next_seed)))), 30): return false
	await _mark_wait("f8_done", 120)
	await _press_key(DevTools.MENU_KEY)
	if not await _step("F5 opens the developer menu", func() -> bool: return DevMenu.is_open(), 5): return false
	var menu := DevMenu.current()
	if not await _step("menu: interruption refused on the host", func() -> bool: return menu.activate("interrupt").contains("Needs a client") 			and not Session.recovery.is_active() and Session.state == Session.State.ACTIVE, 5): return false
	menu.activate("host_crash")
	if not await _step("menu: a host crash asks first", func() -> bool: return _open_dialog() != null and Session.state == Session.State.ACTIVE, 5): return false
	_open_dialog()._choose("Simulate a Host Crash")
	if not await _step("host crash confirmed: back to the main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	var rejoin := not RejoinRecord.load_valid().is_empty()
	RejoinRecord.clear()  # keep the dev1 profile clean for later tests
	DevControl.unregister("e2e_probe")
	return await _step("rejoin record kept", func() -> bool: return rejoin, 1)


## Client, PBZ-153: F5 opens the developer menu; a shared action is answered by the host and its
## count replicated; the menu's network interruption reconnects; after the host's crash this PC
## takes over with the count carried over and its own permission. PBZ-154: the next arena's seed
## typed into the menu's field reaches the host and survives the migration.
func _client_devkeys() -> bool:
	DevControl.register("e2e_probe", "E2E Probe", func(_user: String, _args: Dictionary) -> String: return "")
	if not await _join_and_ready("id_client_devkeys"): return false
	await _press_key(DevTools.MENU_KEY)
	if not await _step("F5 opens the developer menu", func() -> bool: return DevMenu.is_open(), 5): return false
	var menu := DevMenu.current()
	if not await _step("shared actions offered (the host is in developer mode)", func() -> bool: return DevControl.host_accepts(), 10): return false
	menu.activate("e2e_probe")
	if not await _step("shared action answered, counted and announced", func() -> bool:
			return (menu.status == "E2E Probe: done (announced to everyone)." and DevControl.used == 1
				and _chat.any(func(t: String) -> bool: return t.ends_with(" used E2E Probe."))), 20): return false
	menu.set_input("arena_seed", E2E_DEV_SEED)
	menu.activate("arena_seed")
	if not await _step("next arena seed from the menu field: accepted and replicated", func() -> bool:
			return (menu.status == "Next Arena Seed: done (announced to everyone)." and DevControl.used == 2
				and DevControl.next_seed == GenDescriptor.parse_seed(E2E_DEV_SEED)), 20): return false
	menu.activate("interrupt")
	if not await _step("menu interruption: reconnecting", func() -> bool: return Session.recovery.is_active(), 5): return false
	if not await _step("menu interruption: reconnected", func() -> bool: return not Session.recovery.is_active() and Session.state == Session.State.ACTIVE 			and Session.link_up() and WorldSync.local_player() != null, 40): return false
	await _press_key(DevTools.MENU_KEY)
	if not await _step("F5 closes the menu", func() -> bool: return not DevMenu.is_open(), 5): return false
	# A migration restores the last session state the host published (at most once per heartbeat):
	# the crash waits until the one carrying the count has arrived.
	if not await _step("session state with the developer count received", func() -> bool:
			var section := _session_section("dev_control")
			return int(section.get("used", -1)) == 2 and int(section.get("seed", -1)) == GenDescriptor.parse_seed(E2E_DEV_SEED), 10): return false
	_mark("f8_done")
	if not await _step("host crash: took over as host", func() -> bool: return Session.is_host and Session.state == Session.State.ACTIVE 			and not Session.recovery.is_active() and Session.epoch == 1, 60): return false
	if not await _step("developer count and next arena seed carried over; the new host's own permission", func() -> bool:
			return (DevControl.used == 2 and DevControl.next_seed == GenDescriptor.parse_seed(E2E_DEV_SEED)
				and DevControl.host_accepts() == DevTools.enabled()), 5): return false
	await Session.leave()
	DevControl.unregister("e2e_probe")
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


## PBZ-155 (DEV-03): the test grants and phase controls of a client through DevControl in a real
## round. Host: watches the client's requests take effect: a replayed round on a new arena (same
## round, next arena), the phases it ends, its aura, money and upgrade, the round it ends settled
## once, the next round; every accepted action announced and counted.
func _host_devmatch() -> bool:
	if not await _host_until_active(false, false): return false
	var client := ""
	for user: String in Session.roster:
		if user != Session.local_user_id():
			client = user
	var first_round := GameState.round_id()
	var settled: int = ScoreLedger.stats.settled
	var replay_line := func() -> String:
		for t: String in _chat:
			if t.begins_with("DEV: ") and t.contains(" used Replay Round on a New Arena (arena "):
				return t
		return ""
	if not await _step("devmatch: the round replayed on a new arena (same round)", func() -> bool:
			var line: String = replay_line.call()
			return (line != "" and MatchArena.serial == line.get_slice("(arena ", 1).to_int() and GameState.round_id() == first_round
				and MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW), 60): return false
	var replayed_arena := MatchArena.serial
	if not await _step("devmatch: overview and countdown ended early: combat", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.COMBAT, 40): return false
	if not await _step("devmatch: the client's aura, money and upgrade", func() -> bool:
			return (Auras.tier_of(client) == 5 and Economy.money(client) >= 500
				and Builds.level_of(client, BalanceIds.Upgrade.GAS_CAPACITY) == 2), 40): return false
	if not await _step("devmatch: the round ended early, settled once; results, shop, the next round", func() -> bool:
			return (GameState.round_id() > first_round and MatchArena.serial == replayed_arena + 1
				and ScoreLedger.stats.settled == settled + 1 and Auras.tier_of(client) == 0), 60): return false
	_log("devmatch: chat %s" % [_chat.filter(func(t: String) -> bool: return t.begins_with("DEV: "))])
	if not await _step("devmatch: every accepted action announced and counted; no request dropped (%s)" % DevControl.stats, func() -> bool:
			return (DevControl.used == 11 and _chat.filter(func(t: String) -> bool: return t.begins_with("DEV: ")).size() == 11
				and _chat.any(func(t: String) -> bool: return t.ends_with(" used Show Overlay (hitboxes)."))
				and _chat.any(func(t: String) -> bool: return t.ends_with(" used Show Overlay (shot paths)."))
				and DevControl.stats.dropped == 0), 10): return false
	await _mark_wait("devmatch_done", 60)
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


## Client, PBZ-155: sends each developer action and checks its effect on this peer.
func _client_devmatch() -> bool:
	var answers := {}
	DevControl.answered.connect(func(id: String, result: String) -> void: answers[id] = result)
	# Paced like a person in the menu (DevControl.REQUESTS_PER_SECOND); a dropped request would end
	# in DevControl's own "No answer" after ANSWER_TIMEOUT_MS.
	var ask := func(id: String, text: String) -> String:
		await get_tree().create_timer(0.6).timeout
		answers.erase(id)
		var sent := DevControl.request(id, {text = text} if text != "" else {})
		if sent != "":
			return sent
		var deadline := Time.get_ticks_msec() + DevControl.ANSWER_TIMEOUT_MS + 3000
		while not answers.has(id) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		return str(answers.get(id, "no answer"))
	if not await _client_until_active(false, false): return false
	var me := Session.local_user_id()
	if not await _step("devmatch: overview", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, 30): return false
	var early_aura: String = await ask.call("force_aura", "5")
	var first_arena := MatchArena.serial
	var replayed: String = await ask.call("replay_round", "")
	if not await _step("devmatch: replay accepted; this PC loaded the new arena; aura refused before combat (%s)" % early_aura, func() -> bool:
			return (replayed == "" and early_aura.contains("live round") and MatchArena.serial == first_arena + 1
				and MatchArena.local_serial == MatchArena.serial and MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW), 60): return false
	var ended_overview: String = await ask.call("end_phase", "")
	if not await _step("devmatch: overview ended (%s)" % ended_overview, func() -> bool:
			return ended_overview == "" and MatchPhases.phase() == PhaseMachine.Phase.COUNTDOWN, 10): return false
	var ended_countdown: String = await ask.call("end_phase", "")
	if not await _step("devmatch: countdown ended: combat (%s)" % ended_countdown, func() -> bool:
			return ended_countdown == "" and MatchPhases.phase() == PhaseMachine.Phase.COMBAT and MatchPhases.controls_live(), 10): return false
	var money_before := Economy.money(me)
	var aura: String = await ask.call("force_aura", "5")
	var grant: String = await ask.call("grant_money", "500")
	var upgrade: String = await ask.call("set_upgrade", "Gas Tank 2")
	var late_replay: String = await ask.call("replay_round", "")
	if not await _step("devmatch: aura, money and upgrade on this PC; no replay in combat (%s; %s; %s; %s)" % [aura, grant, upgrade, late_replay], func() -> bool:
			return (aura == "" and grant == "" and upgrade == "" and late_replay.begins_with("Only before the round's combat")
				and Auras.tier_of(me) == 5 and Economy.money(me) == money_before + 500
				and Builds.level_of(me, BalanceIds.Upgrade.GAS_CAPACITY) == 2 and WorldSync.local_player() != null
				and WorldSync.local_player().loadout.describe() == Builds.loadout(me).describe()), 20): return false
	# A burst beyond this PC's budget is refused here at once; the host answers every request that
	# was sent (a refusal: no such tier) and drops none (host step: DevControl.stats.dropped == 0).
	await get_tree().create_timer(3.0).timeout  # a full budget again
	var burst_answers: Array[String] = []
	var on_burst := func(id: String, result: String) -> void:
		if id == "force_aura":
			burst_answers.append(result)
	DevControl.answered.connect(on_burst)
	var burst_sent := 0
	var too_fast := 0
	for i in 8:
		var r := DevControl.request("force_aura", {text = "no such tier"})
		if r == "":
			burst_sent += 1
		elif r == DevControl.TOO_FAST:
			too_fast += 1
	if not await _step("devmatch: a burst paced on this PC (%d sent, %d refused here), every sent one answered" % [burst_sent, too_fast], func() -> bool:
			return (too_fast >= 1 and burst_sent >= 1 and burst_sent + too_fast == 8 and burst_answers.size() == burst_sent
				and burst_answers.all(func(t: String) -> bool: return t.begins_with("Type a tier"))), 10): return false
	DevControl.answered.disconnect(on_burst)
	await get_tree().create_timer(3.0).timeout
	# PBZ-156: the hitbox and shot-path overlay, shown only through the host (announced): both
	# characters drawn, the aim traced in this arena, a real shot recorded with this PC's prediction
	# and the host's result; the reports from this PC.
	var overlay := DevOverlay.current(true)
	var shown_hitboxes := overlay.ask(DevControl.OVERLAY_HITBOXES)
	if not await _step("devmatch: hitbox overlay shown after the host's answer (%s)" % shown_hitboxes, func() -> bool:
			return shown_hitboxes == "" and overlay.show_hitboxes and overlay.asked == "", 10): return false
	await get_tree().create_timer(0.6).timeout
	var shown_shots := overlay.ask(DevControl.OVERLAY_SHOTS)
	if not await _step("devmatch: shot paths shown; both characters drawn, the aim traced in this arena (%s)" % shown_shots, func() -> bool:
			return (shown_shots == "" and overlay.show_shots and overlay.poses_now().size() == 2 and overlay.segments_drawn > 0
				and not overlay.aim.is_empty()), 10): return false
	var shooter := WorldSync.local_player()
	var results_seen: Array[String] = []
	var on_result := func(user: String, seq: int, result: Dictionary) -> void:
		results_seen.append("%s#%d:%d" % [user.left(16), seq, int(result.get("kind", -1))])
	Projectiles.shot_result.connect(on_result)
	var refusals: Array[int] = []
	var on_refused := func(_seq: int, reason: int) -> void: refusals.append(reason)
	Markers.local_refused.connect(on_refused)
	# The shot's own sequence (Markers._seq also counts later marker events such as a gas refill).
	var shot_seqs: Array[int] = []
	var on_shot := func(seq: int, _shot: Dictionary) -> void: shot_seqs.append(seq)
	Markers.local_shot.connect(on_shot)
	shooter.input.scripted = true  # the test drives the trigger (no device input overwrites it)
	await _fire_once(shooter, func() -> void: pass)
	shooter.input.scripted = false
	Markers.local_shot.disconnect(on_shot)
	var fired: int = shot_seqs[0] if shot_seqs.size() == 1 else -1
	var shot_ok := await _step("devmatch: own shot #%d recorded with this PC's prediction and the host's result" % fired, func() -> bool:
			var shot: Dictionary = overlay.shots[-1] if not overlay.shots.is_empty() else {}
			return (fired >= 0 and int(shot.get("seq", -1)) == (fired & 0xFFFF) and not (shot.get("predicted", {}) as Dictionary).is_empty()
				and not (shot.get("result", {}) as Dictionary).is_empty()), 15)
	Projectiles.shot_result.disconnect(on_result)
	Markers.local_refused.disconnect(on_refused)
	if not shot_ok:
		_log("devmatch: shots %s; results here %s; refused %s; me %s; fired %d" % [overlay.shots.map(func(e: Dictionary) -> String:
			return "#%d predicted %s result %s" % [int(e.seq), str((e.predicted as Dictionary).get("kind", "-")), str(e.result)]),
			results_seen, refusals, Session.local_user_id(), Markers.local_fired])
		return false
	var projectile_report := DevPhysicsTools.projectile_lines(shooter, overlay)
	var physics_report := DevPhysicsTools.physics_lines(shooter)
	_log("devmatch: %s" % "
".join(projectile_report))
	_log("devmatch: %s" % "
".join(physics_report))
	if not await _step("devmatch: physics and projectile reports of this PC", func() -> bool:
			return ("
".join(physics_report).contains(shooter.stats.describe()) and "
".join(projectile_report).contains("live on the host")
				and "
".join(projectile_report).contains("Shot #%d: " % (fired & 0xFFFF))), 1): return false
	overlay.set_shown(DevControl.OVERLAY_HITBOXES, false)
	overlay.set_shown(DevControl.OVERLAY_SHOTS, false)
	await get_tree().create_timer(1.0).timeout
	var round_before := GameState.round_id()
	for phase_name: String in ["combat", "results", "shop"]:
		var ended: String = await ask.call("end_phase", "")
		if not await _step("devmatch: %s ended (%s)" % [phase_name, ended], func() -> bool:
				return ended == "" and PhaseMachine.name_of(MatchPhases.phase()) != phase_name, 20): return false
	if not await _step("devmatch: the next round; the aura reset at the round's end", func() -> bool:
			return GameState.round_id() > round_before and Auras.tier_of(me) == 0, 30): return false
	_mark("devmatch_done")
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


# --- Batch 06 Task 25: repeated operations -------------------------------------------------------
# Pair host_cycles:client_cycles (ENet). Counts: --e2e-cycles=lobby,match,transfer,loss (default
# 20,20,10,10). Phase 1: lobby create/end cycles; the client joins each, leaves and rejoins every
# other one and changes its voice mode each time; the host runs settings operations (5 per cycle,
# first 10 cycles). Phase 2: match restarts, every fifth a return to the lobby and a new start.
# Phase 3: voluntary host transfers back and forth. Phase 4: simulated host losses (dev_host_loss);
# the lost host rejoins as a regular player. METRIC lines record memory and object counts.

## Batch 06 Tasks 26-27, group scenario host (`--e2e-clients=N`, clients `client_group` on profiles
## dev2.., `--e2e-soak-sec`, `--e2e-walk-sec`): rounds in which the clients walk at random, then the
## host changes the door, lamp, ball and a global mute and every client checks it sees the same
## state; every 3rd round returns to the lobby and starts again, every 4th interrupts a client's
## connection. Then: a simultaneous pickup by every client, several reserved places at once, a vote
## kick, a host loss with automatic takeover and the former host's rejoin, End Session by the new
## host. `--e2e-full`: one more instance (`client_full`) must be refused by the full lobby.
func _host_group() -> bool:
	_clear_marks()
	var n := int(_args.get("--e2e-clients", "3"))
	var soak_ms := int(float(_args.get("--e2e-soak-sec", "120")) * 1000.0)
	var walk_sec := float(_args.get("--e2e-walk-sec", "12"))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	# Late joining on: an excluded player then reaches the host's own exclusion check.
	Session.host_lobby({name = "E2E group", public = false, capacity = mini(n + 1, 8), late_join = true})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_write_code()
	var opened := Time.get_ticks_msec()
	if not await _step("%d clients joined" % n, func() -> bool: return Session.roster.size() == n + 1, 180): return false
	_log("%d clients joined within %.1f s of the lobby opening" % [n, (Time.get_ticks_msec() - opened) / 1000.0])
	if _args.has("--e2e-full"):
		_mark("lobby_full")
		if (await _mark_wait("full_refused", 120)) == "null": return false
		if not await _step("full lobby unchanged", func() -> bool: return Session.roster.size() == n + 1, 3): return false
	var users := {}
	for k in range(1, n + 1):
		users[k] = (await _mark_wait("id_%d" % k, 30)).strip_edges()
	Session.set_ready(true)
	if not await _group_start(n + 1): return false
	var expected_away := {}
	var away_now := {}
	var unexpected := [0]
	var peak := [0]  # most reserved places at once (local reconnections take milliseconds)
	Session.roster_changed.connect(func() -> void:
		peak[0] = maxi(peak[0], Session.reserved_count())
		for u: String in Session.roster:
			if Session.is_away(u) and not away_now.has(u):
				away_now[u] = true
				if not expected_away.has(u):
					unexpected[0] += 1
					_log("UNEXPECTED disconnection of %s" % u.left(8))
			elif not Session.is_away(u):
				away_now.erase(u))
	# Soak rounds.
	var started := Time.get_ticks_msec()
	var first := {}
	var last := {}
	var r := 0
	var mismatches := 0
	_net_bytes()
	var mute := false
	while Time.get_ticks_msec() - started < soak_ms:
		r += 1
		var round_start := Time.get_ticks_msec()
		if r % 3 == 0:
			if Admin.return_to_lobby() != "": return false
			if not await _step("round %d: everyone back in the lobby" % r, func() -> bool:
					return Session.state == Session.State.LOBBY and Session.connected_count() == n + 1, 40): return false
			Session.set_ready(true)
			if not await _group_start(n + 1): return false
		var interrupt: Array = []
		if r % 4 == 0:
			interrupt = [1 + (r / 4 - 1) % n]
			expected_away[users[interrupt[0]]] = true
		var walk := walk_sec
		if _args.has("--e2e-profile") and r == 2:
			walk = 30.0  # Task 37: long enough for _profile_systems() while the clients walk
		_mark("round%d" % r, var_to_str({walk = walk, interrupt = interrupt}))
		var walk_end := Time.get_ticks_msec() + int((walk + 1.0) * 1000.0)
		if walk > walk_sec:
			await get_tree().create_timer(1.0).timeout
			await _profile_systems()
		while Time.get_ticks_msec() < walk_end:
			await get_tree().create_timer(0.1).timeout
		if not await _step("round %d: every player connected and loaded" % r, func() -> bool: return _stable(n + 1), 60): return false
		expected_away.clear()
		var door := _entity("Interaction/DoorWallDoor") as Door
		var lamp := _entity("Interaction/DoorLampSwitch") as LightSwitch
		var ball := _entity("BeachBall") as NetProp
		var ds := door.get_state()
		ds.open = not bool(ds.open)
		door.apply_state(ds)
		WorldSync.broadcast_entity(door)
		var ls := lamp.get_state()
		ls.on = not bool(ls.on)
		lamp.apply_state(ls)
		WorldSync.broadcast_entity(lamp)
		var me := WorldSync.local_player()
		me.input.scripted = true
		WorldSync.teleport_player(me.user_id, Vector3(ball.global_position.x + 1.1, 0.05, ball.global_position.z), 0.0)
		await get_tree().create_timer(0.4).timeout
		_aim_at(me, ball.global_position)
		WorldSync.request_interact(ball, ball.global_position)
		if await _step("round %d: host holds the ball" % r, func() -> bool: return ball.holder == me.user_id, 5):
			await get_tree().create_timer(0.5).timeout
			WorldSync.request_release(ball, false)
		if not await _step("round %d: ball at rest" % r, func() -> bool: return ball.holder == "" and ball.sleeping, 25): return false
		mute = not mute
		if Admin.set_global_mute(users[1], mute) != "": return false
		await get_tree().create_timer(0.3).timeout
		_mark("state%d" % r, var_to_str({door = door.is_open, lamp = lamp.is_on, ball = ball.global_position, muted_user = users[1], muted = mute}))
		for k in range(1, n + 1):
			if (await _mark_wait("ok%d_%d" % [r, k], 90)) != "1":
				mismatches += 1
				_log("round %d: client %d saw a different state" % [r, k])
		var bytes := _net_bytes()
		var seconds := (Time.get_ticks_msec() - round_start) / 1000.0
		last = _metric("round %d (active, %d players)" % [r, n + 1])
		_log("round %d: %.0f s, sent %.1f kB/s, received %.1f kB/s, fps %.0f, process %.2f ms, physics %.2f ms, states %d/%d, refused %d" % [r, seconds,
			bytes.x / 1024.0 / seconds, bytes.y / 1024.0 / seconds, Performance.get_monitor(Performance.TIME_FPS),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			WorldSync.stats.states_sent, WorldSync.stats.states_received, WorldSync.stats.refused])
		if r == 1:
			first = last
	_log("step ok: soak done: %d rounds in %.0f s, %d state mismatches, %d unexpected disconnections" % [r,
		(Time.get_ticks_msec() - started) / 1000.0, mismatches, unexpected[0]])
	if mismatches > 0 or unexpected[0] > 0: return false
	if r > 1 and not _growth_ok("soak growth", first, last, 10, 600): return false
	if mute and Admin.set_global_mute(users[1], false) != "": return false
	_mark("endphase")
	# Simultaneous pickup: every client next to the ball asks for it at the same moment.
	var ball2 := _entity("BeachBall") as NetProp
	var center := ball2.global_position
	for k in range(1, n + 1):
		var angle := TAU * k / n
		var pos := Vector3(center.x + cos(angle) * 1.3, 0.05, center.z + sin(angle) * 1.3)
		WorldSync.teleport_player(users[k], pos, atan2(pos.x - center.x, pos.z - center.z))
	var me2 := WorldSync.local_player()
	WorldSync.teleport_player(me2.user_id, center + Vector3(0, -center.y + 0.05, 6.0), 0.0)
	await get_tree().create_timer(1.5).timeout
	var refused_before := int(WorldSync.stats.refused)
	_mark("grab", var_to_str([center, Time.get_unix_time_from_system() + 1.5]))
	if not await _step("simultaneous pickup: one holder", func() -> bool: return ball2.holder != "", 10): return false
	await get_tree().create_timer(3.0).timeout
	var holder := ball2.holder
	if not users.values().has(holder): return false
	for k in range(1, n + 1):
		if (await _mark_wait("grabbed_%d" % k, 30)).strip_edges() != holder:
			_log("STEP FAIL client %d sees another holder" % k)
			return false
	_log("step ok: simultaneous pickup: client %s holds the ball, %d competing requests refused, every client agrees" % [
		users.find_key(holder), int(WorldSync.stats.refused) - refused_before])
	_mark("drop", holder)
	if not await _step("ball released", func() -> bool: return ball2.holder == "", 10): return false
	# Several reserved places at once.
	var multi: Array = []
	for k in range(1, mini(3, n) + 1):
		multi.append(k)
		expected_away[users[k]] = true
	peak[0] = 0
	_mark("multi", var_to_str(multi))
	if not await _step("interrupted players reserved", func() -> bool: return peak[0] >= 1, 30): return false
	if not await _step("every reserved player back", func() -> bool: return _stable(n + 1), 120): return false
	_log("%s reserved places: %d at most at once (of %d interrupted), all %d players back" % [
		"step ok:" if peak[0] >= mini(2, multi.size()) else "STEP FAIL", peak[0], multi.size(), n + 1])
	if peak[0] < mini(2, multi.size()): return false
	expected_away.clear()
	if unexpected[0] > 0: return false
	if n < 2:
		_metric("end")
		return Session.end_session() == ""
	# Vote kick of the last client, started by client 1.
	var target: String = users[n]
	_mark("vote_start", target)
	if not await _step("vote running", func() -> bool: return Admin.vote_active(), 20): return false
	var required := int(Admin.vote.required)
	var voters: Array = range(2, n)
	voters.append(0)  # the host votes last, only if needed
	voters = voters.slice(0, required - 1)
	_log("vote: %d of %d players needed; voters %s" % [required, n + 1, voters])
	_mark("voters", var_to_str(voters))
	if voters.has(0):
		Admin.cast_vote(true)
	if not await _step("vote passed: target removed and excluded", func() -> bool:
			return not Session.roster.has(target) and Session.excluded.has(target) and not Admin.vote_active(), 40): return false
	if (await _mark_wait("target_done", 120)) == "null": return false
	if not await _step("excluded player not readmitted", func() -> bool: return not Session.roster.has(target) and Session.roster.size() == n, 3): return false
	# Host loss: the remaining clients take over; the former host rejoins as a regular player.
	await get_tree().create_timer(1.0).timeout
	var old_epoch := Session.epoch
	var door_open := (_entity("Interaction/DoorWallDoor") as Door).is_open
	_mark("loss", var_to_str([old_epoch, door_open]))
	await get_tree().create_timer(1.0).timeout
	Session.recovery_node.dev_host_loss()
	if not await _step("host loss: back in the menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	var newhost: Array = str_to_var(await _mark_wait("newhost", 120))
	_log("successor: client %s at epoch %d" % [users.find_key(str(newhost[1])), int(newhost[0])])
	if Session.rejoin_last() != "": return false
	if not await _step("rejoin settled", func() -> bool: return Session.state == Session.State.FAILED \
			or (Session.state == Session.State.ACTIVE and Session.link_up() and not Session.recovery.is_active()), 90): return false
	if Session.state == Session.State.FAILED:
		_log("rejoin during the takeover failed (%s); retrying (O-13)" % Session.last_error.left(60))
		Session.acknowledge_failure()
		if Session.rejoin_last() != "": return false
	if not await _step("former host rejoined as a regular player", func() -> bool: return Session.state == Session.State.ACTIVE \
			and not Session.is_host and Session.epoch > old_epoch and Session.link_up() and not Session.recovery.is_active(), 90): return false
	var hosts := 0
	for k in range(1, n):
		var view: Array = str_to_var(await _mark_wait("after_%d" % k, 60))
		if int(view[0]) != int(newhost[0]) or str(view[1]) != str(newhost[1]) or bool(view[3]) != door_open:
			_log("STEP FAIL client %d disagrees after the takeover: %s" % [k, view])
			return false
		hosts += 1 if bool(view[2]) else 0
	if not await _step("one host, same epoch and world everywhere", func() -> bool: return hosts == 1 and str(Session.host_entry().user_id) == str(newhost[1]) \
			and Session.epoch == int(newhost[0]) and (_entity("Interaction/DoorWallDoor") as Door).is_open == door_open, 10): return false
	_mark("rejoined")
	if not await _step("session ended by the new host", func() -> bool: return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU], 90): return false
	Session.acknowledge_failure()
	RejoinRecord.clear()
	_metric("end")
	return true


func _client_group() -> bool:
	var idx := _profile_index() - 1
	var saved_mode := int(Settings.get_setting("voice/mode"))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 90): return false
	_mark("id_%d" % idx, Session.local_user_id())
	Session.set_ready(true)
	var r := 0
	while true:
		var next := ""
		var deadline := Time.get_ticks_msec() + 300000
		while next == "":
			if FileAccess.file_exists(_dir().path_join("mark_endphase.txt")):
				next = "end"
			elif FileAccess.file_exists(_dir().path_join("mark_round%d.txt" % (r + 1))):
				next = "round"
			elif Time.get_ticks_msec() > deadline:
				_log("STEP FAIL waiting for round %d (state %s)" % [r + 1, Session.State.keys()[Session.state]])
				return false
			elif Session.state == Session.State.LOBBY and not bool(Session.roster.get(Session.local_user_id(), {}).get("ready", false)):
				Session.set_ready(true)
			await get_tree().create_timer(0.1).timeout
		if next == "end":
			break
		r += 1
		var info: Dictionary = str_to_var(FileAccess.get_file_as_string(_dir().path_join("mark_round%d.txt" % r)))
		if not await _step("round %d: match running" % r, func() -> bool: return _stable_client(), 60): return false
		Voice.set_mode(r % 3 as Voice.Mode)
		if (info.interrupt as Array).has(idx):
			Session.recovery_node.dev_interrupt()
			if not await _step("round %d: reconnecting" % r, func() -> bool: return Session.recovery.is_active(), 5): return false
			if not await _step("round %d: reconnected" % r, func() -> bool: return _stable_client(), 60): return false
		await _walk_randomly(float(info.walk))
		var st: Dictionary = str_to_var(await _mark_wait("state%d" % r, 120))
		var same := await _step("round %d: same state as the host" % r, func() -> bool: return _group_state_matches(st), 15)
		_mark("ok%d_%d" % [r, idx], "1" if same else "0")
		if r % 5 == 1:
			_metric("round %d" % r)
	Settings.set_setting("voice/mode", saved_mode)
	Voice.apply_mode_setting()
	# Simultaneous pickup.
	var grab: Array = str_to_var(await _mark_wait("grab", 120))
	var ball := _entity("BeachBall") as NetProp
	var me := WorldSync.local_player()
	me.input.scripted = true
	me.input.move = Vector2.ZERO
	while Time.get_unix_time_from_system() < float(grab[1]):
		_aim_at(me, ball.global_position)
		await get_tree().process_frame
	WorldSync.request_interact(ball, ball.global_position)
	await get_tree().create_timer(2.5).timeout
	_mark("grabbed_%d" % idx, ball.holder)
	await _mark_wait("drop", 60)
	if ball.holder == Session.local_user_id():
		WorldSync.request_release(ball, false)
	# Several reserved places at once.
	var multi: Array = str_to_var(await _mark_wait("multi", 60))
	if multi.has(idx):
		Session.recovery_node.dev_interrupt()
		if not await _step("reserved place: reconnecting", func() -> bool: return Session.recovery.is_active(), 5): return false
		if not await _step("reserved place: reconnected", func() -> bool: return _stable_client(), 90): return false
	var n := int(_args.get("--e2e-clients", "3"))
	if n < 2:
		return await _step("session ended", func() -> bool: return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU], 60)
	# Vote kick.
	var target := (await _mark_wait("vote_start", 120)).strip_edges()
	if idx == 1 and Admin.start_vote_kick(target) != "": return false
	if target == Session.local_user_id():
		if not await _step("removed by the vote", func() -> bool: return Session.state == Session.State.FAILED \
				and Session.last_error_title == "Removed from session", 60): return false
		Session.acknowledge_failure()
		# Wait for the host's next heartbeat to publish the lower player count; an instant retry into
		# a lobby that was full is refused by the client-side capacity check first ("The lobby is full").
		await get_tree().create_timer(3.0).timeout
		if Session.join_by_code(code) != "": return false
		# PBZ-008: no late joining, so the lobby check refuses first; otherwise the host's exclusion.
		if not await _step("rejoin refused", func() -> bool: return Session.state == Session.State.FAILED 				and (Session.last_error.contains("cannot rejoin") or Session.last_error.contains("late joining")), 60): return false
		Session.acknowledge_failure()
		RejoinRecord.clear()
		_mark("target_done")
		return true
	var voters: Array = str_to_var(await _mark_wait("voters", 30))
	if voters.has(idx):
		if not await _step("vote to cast", func() -> bool: return Admin.vote_active(), 10): return false
		Admin.cast_vote(true)
	# Host loss.
	var loss: Array = str_to_var(await _mark_wait("loss", 120))
	if not await _step("took over or followed the new host", func() -> bool: return Session.epoch > int(loss[0]) and Session.state == Session.State.ACTIVE \
			and not Session.recovery.is_active() and Session.link_up(), 120): return false
	if Session.is_host:
		_mark("newhost", var_to_str([Session.epoch, Session.local_user_id()]))
	_mark("after_%d" % idx, var_to_str([Session.epoch, str(Session.host_entry().user_id), Session.is_host, (_entity("Interaction/DoorWallDoor") as Door).is_open]))
	if Session.is_host:
		await _mark_wait("rejoined", 180)
		if not await _step("former host back", func() -> bool: return _stable(n), 30): return false
		await get_tree().create_timer(1.0).timeout
		if Session.end_session() != "": return false
	if not await _step("session ended", func() -> bool: return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU], 90): return false
	Session.acknowledge_failure()
	RejoinRecord.clear()
	_metric("end")
	return true


## One more instance trying to join the full lobby (Task 27 capacity check).
func _client_full() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or (await _mark_wait("lobby_full", 240)) == "null": return false
	var error := Session.join_by_code(code)
	var ok := error.contains("full")
	if error == "":
		ok = await _step("refused by the full lobby", func() -> bool: return Session.state == Session.State.FAILED and Session.last_error.contains("full"), 60)
	_log("full lobby answer: %s" % (error if error != "" else Session.last_error))
	Session.acknowledge_failure()
	_mark("full_refused")
	return ok


func _profile_index() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--profile=dev"):
			return int(arg.trim_prefix("--profile=dev"))
	return 0


## Client: in the running match, connected, loaded, no recovery.
func _stable_client() -> bool:
	return Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
		and WorldSync.local_player() != null and bool(Session.roster.get(Session.local_user_id(), {}).get("loaded", false))


func _group_state_matches(st: Dictionary) -> bool:
	var door := _entity("Interaction/DoorWallDoor") as Door
	var lamp := _entity("Interaction/DoorLampSwitch") as LightSwitch
	var ball := _entity("BeachBall") as NetProp
	if door == null or lamp == null or ball == null:
		return false
	return door.is_open == bool(st.door) and lamp.is_on == bool(st.lamp) and ball.holder == "" \
		and ball.global_position.distance_to(st.ball) < 0.1 and bool(Session.roster.get(st.muted_user, {}).get("muted", false)) == bool(st.muted)


## Scripted random walk around the starting point (turns every 1-2.5 s, heads back beyond 8 m).
func _walk_randomly(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	var turn_at := 0
	var home := Vector3.INF
	while Time.get_ticks_msec() < until:
		var me := WorldSync.local_player()
		if me == null or Session.state != Session.State.ACTIVE or Session.is_frozen():
			await get_tree().create_timer(0.2).timeout
			continue
		me.input.scripted = true
		if home == Vector3.INF:
			home = me.global_position
		if Time.get_ticks_msec() >= turn_at:
			turn_at = Time.get_ticks_msec() + randi_range(1000, 2500)
			var away := home - me.global_position
			me.rotation.y = atan2(-away.x, -away.z) if Vector2(away.x, away.z).length() > 8.0 else randf() * TAU
			me.input.move = Vector2(0, 1)
			if randf() < 0.25:
				me.input.press("jump")
		await get_tree().create_timer(0.1).timeout
	var stopped := WorldSync.local_player()
	if stopped != null:
		stopped.input.move = Vector2.ZERO
	await get_tree().create_timer(1.0).timeout  # come to rest before the host's changes


func _group_start(players: int) -> bool:
	if not await _step("all ready", func() -> bool: return Session.all_ready() and Session.connected_count() == players, 60): return false
	if Session.start_match() != "": return false
	return await _step("match running with %d players" % players, func() -> bool: return _stable(players) and WorldSync.players.size() == players, 60)


## ENet bytes sent and received since the last call (the host's whole connection), or -1.
func _net_bytes() -> Vector2:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null or peer.host == null:
		return Vector2(-1, -1)
	return Vector2(peer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA), peer.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))


## PBZ-026 (NET-10, NET-12): movement soak. N clients (`--e2e-clients=N`, up to seven: eight
## players) run every Painting Ball Z movement mechanic at random for `--e2e-soak-sec` (walk, jump
## and air jumps, dodges, crouch slides, bunny hops) with purchased levels set identically on every
## peer (Move Speed 3, Extra Jump 2, Dodge Charges 2), while the host knocks random clients back
## twice a second. Optional `--net-impair=` on the command line impairs every peer. Pass: no
## correction and no technical recovery, every impulse acknowledged, and after everyone comes to
## rest each peer's view of every other player within 0.15 m of that player's own position.
const MOVE_LEVELS := {BalanceIds.Upgrade.MOVE_SPEED: 3, BalanceIds.Upgrade.JUMP_CHARGES: 2, BalanceIds.Upgrade.DODGE_CHARGES: 2}


func _host_move() -> bool:
	_clear_marks()
	var n := int(_args.get("--e2e-clients", "7"))
	var soak := float(_args.get("--e2e-soak-sec", "60"))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E move", public = false, capacity = mini(n + 1, 8)})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_write_code()
	if not await _step("%d clients joined" % n, func() -> bool: return Session.roster.size() == n + 1, 180): return false
	var users: Array[String] = []
	for k in range(1, n + 1):
		users.append((await _mark_wait("id_%d" % k, 30)).strip_edges())
	Session.set_ready(true)
	if not await _group_start(n + 1): return false
	# PBZ-029: the levels travel through the replicated build store (host only), like purchases.
	for u: String in users + [Session.local_user_id()]:
		Builds.set_levels(u, MOVE_LEVELS)
	if not await _step("builds applied on the host", func() -> bool: return WorldSync.players.values().all(_move_build_ok), 5): return false
	var corrections: int = WorldSync.stats.corrections
	var recoveries: int = WorldSync.stats.recoveries
	var voids: int = WorldSync.stats.void_eliminations
	_metric("move start")
	_mark("move_go", str(soak))
	var until := Time.get_ticks_msec() + int(soak * 1000.0)
	var knocks := 0
	while Time.get_ticks_msec() < until:
		await get_tree().create_timer(0.5).timeout
		var target := users[randi() % users.size()]
		var dir := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) + Vector3.UP * randf_range(-0.2, 0.8)
		if WorldSync.apply_impulse(target, Balance.active().impact_velocity(dir, 0, 0)) != Vector3.ZERO:
			knocks += 1
	_mark("move_stop")
	# Barrier: every client finishes its current action and stands still, then all report together.
	for k in range(1, n + 1):
		if (await _mark_wait("rested_%d" % k, 60)) == "null": return false
	await get_tree().create_timer(2.5).timeout
	_mark("move_settle")
	var finals := {}
	for k in range(1, n + 1):
		finals[k] = str_to_var(await _mark_wait("moved_%d" % k, 60))
	await get_tree().create_timer(0.5).timeout
	var pending := 0
	for u in users:
		pending += (WorldSync._records.get(u, {}).get("impulses", []) as Array).size()
	var me := WorldSync.local_player()
	var worst := 0.0
	var worst_pair := ""
	var compared := 0
	for k in range(1, n + 1):
		var report: Dictionary = finals[k]
		var own: Vector3 = report.me
		var err := (WorldSync.players[users[k - 1]] as PlayerCharacter).global_position.distance_to(own)
		compared += 1
		if err > worst:
			worst = err
			worst_pair = "host's view of client %d at %s" % [k, str(own)]
		for other: String in report.others:
			var truth: Vector3 = me.global_position if other == Session.local_user_id() else (finals[users.find(other) + 1].me as Vector3)
			err = (report.others[other] as Vector3).distance_to(truth)
			compared += 1
			if err > worst:
				worst = err
				worst_pair = "client %d's view of %s at %s" % [k, other.left(8), str(truth)]
	_metric("move end")
	_log("move soak: %d players, %.0f s, %d knockbacks, corrections %d, recoveries %d, void falls %d, pending impulses %d, worst view error %.3f m over %d views (%s)" % [n + 1, soak,
		knocks, WorldSync.stats.corrections - corrections, WorldSync.stats.recoveries - recoveries, WorldSync.stats.void_eliminations - voids, pending, worst, compared, worst_pair])
	if impairment_note() != "":
		_log("impairment: %s" % impairment_note())
	var ok := await _step("movement soak consistent", func() -> bool:
		return WorldSync.stats.corrections == corrections and WorldSync.stats.recoveries == recoveries and pending == 0 and worst < 0.15 and compared == n * (n + 1) and knocks > 0, 2)
	_mark("move_done")
	return ok


## Waits (physics frames) until `done` or `timeout_sec`, without logging.
## PBZ-029: a character carries MOVE_LEVELS from the build store and the starting equipment.
func _move_build_ok(p: PlayerCharacter) -> bool:
	return (p.stats.jump_charges == 3 and p.stats.dodge_charges == 3 and Builds.level_of(p.user_id, BalanceIds.Upgrade.MOVE_SPEED) == 3
		and p.loadout.fire_rate() == 1.0 and p.loadout.hopper_capacity() == 50 and p.loadout.gas_capacity() == 50)


func _step_quiet(done: Callable, timeout_sec: float) -> void:
	var until := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not done.call() and Time.get_ticks_msec() < until:
		await get_tree().physics_frame


func impairment_note() -> String:
	var imp := WorldSync.impairment
	return "" if imp == null else "%s, %d sent, %d dropped" % [imp.describe(), imp.sent, imp.dropped]


func _client_move() -> bool:
	var idx := _profile_index() - 1
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 90): return false
	_mark("id_%d" % idx, Session.local_user_id())
	Session.set_ready(true)
	if not await _step("match running", func() -> bool: return _stable_client(), 90): return false
	await _mark_wait("move_go", 120)
	# PBZ-029 (EQ-01): every peer derives the same build: replicated levels, starting equipment.
	if not await _step("builds replicated", func() -> bool:
			return WorldSync.players.size() == Session.roster.size() and WorldSync.players.values().all(_move_build_ok), 10): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var home := me.global_position
	var actions := {}
	var stop_file := _dir().path_join("mark_move_stop.txt")
	while not FileAccess.file_exists(stop_file):
		if Session.state != Session.State.ACTIVE:
			return false
		var away := home - me.global_position
		if Vector2(away.x, away.z).length() > 10.0:
			me.rotation.y = atan2(-away.x, -away.z)
		elif randf() < 0.4:
			me.rotation.y = randf() * TAU
		var action: String = ["walk", "jump", "double", "dodge", "slide", "hop", "stop"][randi() % 7]
		actions[action] = int(actions.get(action, 0)) + 1
		match action:
			"walk":
				me.input.move = Vector2(randf_range(-1, 1), 1).normalized()
			"jump":
				me.input.press("jump")
			"double":
				me.input.press("jump")
				await get_tree().create_timer(0.25).timeout
				me.input.press("jump")
			"dodge":
				me.input.move = Vector2(randf_range(-1, 1), randf_range(-1, 1))
				me.input.press("dodge")
			"slide":
				me.input.move = Vector2(0, 1)
				me.input.crouch = true
				await get_tree().create_timer(0.6).timeout
				me.input.crouch = false
			"hop":  # bunny hops: jump again on each landing
				me.input.move = Vector2(0, 1)
				for i in 4:
					me.input.press("jump")
					await _step_quiet(func() -> bool: return not me.grounded, 0.5)
					await _step_quiet(func() -> bool: return me.grounded, 1.5)
			"stop":
				me.input.move = Vector2.ZERO
		await get_tree().create_timer(randf_range(0.3, 1.0)).timeout
	me.input.move = Vector2.ZERO
	me.input.crouch = false
	_mark("rested_%d" % idx)
	if (await _mark_wait("move_settle", 120)) == "null": return false
	var others := {}
	for u: String in WorldSync.players:
		if u != Session.local_user_id():
			others[u] = (WorldSync.players[u] as PlayerCharacter).global_position
	_log("actions %s, corrections seen (teleports) %d" % [str(actions), WorldSync._local_tp])
	_mark("moved_%d" % idx, var_to_str({me = me.global_position, others = others}))
	await _mark_wait("move_done", 120)
	return true


## Batch 06 Task 28: controlled adverse conditions over the local ENet transport only (no system,
## firewall or network setting is touched). A main-thread stall in the test role (OS.delay_msec)
## stands for delayed messages and a silent peer; the host cuts a client during its resynchronization
## (interrupted synchronization); a recovery that cannot succeed (the host ends the session while
## the client reconnects); a host that stalls past the silence timeout and wakes after the takeover.
func _host_adverse() -> bool:
	_clear_marks()
	if not await _host_until_active(): return false
	var client := _other_user()
	var reserved := [0]
	var was_away := [false]
	Session.roster_changed.connect(func() -> void:
		var now_away := Session.is_away(client)
		if now_away and not was_away[0]:
			reserved[0] += 1
		was_away[0] = now_away)
	# A. The client stalls 4 s (its messages arrive late).
	_mark("a_go")
	if (await _mark_wait("a_done", 60)) == "null": return false
	if not await _step("A: client stall absorbed", func() -> bool: return _stable(2), 30): return false
	if not await _adverse_check("a"): return false
	_log("A: reserved %d time(s) during a 4 s client stall" % reserved[0])
	# B. The host stalls 4 s.
	reserved[0] = 0
	OS.delay_msec(4000)
	_mark("b_done")
	if not await _step("B: host stall absorbed", func() -> bool: return _stable(2), 30): return false
	if not await _adverse_check("b"): return false
	# C. The client's connection drops; the host cuts it again during its resynchronization.
	# Local reconnections take milliseconds: watched every frame, not with the 0.1 s step polling.
	reserved[0] = 0
	_mark("c_go")
	var cut := false
	var cut_deadline := Time.get_ticks_msec() + 40000
	while not cut and Time.get_ticks_msec() < cut_deadline:
		await get_tree().process_frame  # every frame: the snapshot is acknowledged within a few
		var peer := Session.peer_for_user(client)
		if peer > 0 and Session._syncing.has(peer):
			multiplayer.multiplayer_peer.disconnect_peer(peer)
			cut = true
	if not cut:
		_log("STEP FAIL C: resynchronization never seen")
		return false
	_log("step ok: C: cut the client during its reconnect snapshot (reserved %d time(s) so far)" % reserved[0])
	if not await _step("C: client back after the interrupted synchronization", func() -> bool: return _stable(2), 120): return false
	if not await _adverse_check("c"): return false
	# D. The client stalls 20 s (silent peer).
	reserved[0] = 0
	_mark("d_go")
	if (await _mark_wait("d_done", 90)) == "null": return false
	if not await _step("D: client back after a 20 s stall", func() -> bool: return _stable(2), 120): return false
	_log("D: reserved %d time(s) during a 20 s client stall" % reserved[0])
	if not await _adverse_check("d"): return false
	# F. Failed recovery: the client reconnects while the host ends the session.
	# The host ends the session from inside the client's disconnect, so its reconnection cannot succeed.
	var ended := [false]
	var end_on_loss := func() -> void:
		if Session.is_away(client) and not ended[0]:
			ended[0] = true
			Session.end_session.call_deferred()
	Session.roster_changed.connect(end_on_loss)
	_mark("f_go")
	var f_ok := await _step("F: session ended while the client reconnected", func() -> bool: return ended[0] and Session.state == Session.State.MAIN_MENU, 30)
	Session.roster_changed.disconnect(end_on_loss)
	if not f_ok: return false
	if (await _mark_wait("f_done", 200)) != "1": return false
	# E. A new session; the host stalls past the silence timeout and wakes after the takeover.
	_clear_marks()
	if not await _host_until_active(): return false
	var old_epoch := Session.epoch
	_mark("e_go")
	await get_tree().create_timer(0.5).timeout
	_log("E: stalling 25 s")
	OS.delay_msec(25000)
	var woke := Time.get_ticks_msec()
	var newhost := (await _mark_wait("e_newhost", 60)).strip_edges()
	await get_tree().create_timer(15.0).timeout
	_log("E: 15 s after waking: state %s, host %s, epoch %d (was %d), recovering %s, connected %d" % [Session.State.keys()[Session.state],
		Session.is_host, Session.epoch, old_epoch, Session.recovery.is_active(), Session.connected_count()])
	var found: Dictionary = await Online.provider.find_lobby_by_code(Session.lobby_code()) if Session.lobby_code() != "" else {}
	var record: Dictionary = found.get("lobby", {})
	_log("E: lobby record after waking: host %s, epoch %s (new host %s)" % [str(record.get("host_id", "?")).left(8),
		str(record.get("epoch", "?")), newhost.left(8)])
	_mark("e_report", var_to_str([Session.is_host, Session.epoch, Session.State.keys()[Session.state]]))
	if (await _mark_wait("e_done", 120)) == "null": return false
	var stale_host := Session.is_host and Session.state == Session.State.ACTIVE and Session.epoch <= old_epoch
	_log("%s E: the woken host %s" % ["STEP FAIL" if stale_host else "step ok:", "still hosts its old epoch" if stale_host else "no longer hosts the old epoch"])
	if Session.is_in_session():
		await Session.leave()
	return not stale_host


func _client_adverse() -> bool:
	if not await _client_until_active(): return false
	var recoveries := [0]
	Session.recovery.phase_changed.connect(func(_p: RecoveryState.Phase, q: RecoveryState.Phase) -> void:
		if q == RecoveryState.Phase.INTERRUPTED:
			recoveries[0] += 1)
	await _mark_wait("a_go", 60)
	OS.delay_msec(4000)
	_mark("a_done")
	if not await _adverse_verify("a"): return false
	await _mark_wait("b_done", 60)
	if not await _adverse_verify("b"): return false
	_log("A-B: recovery started %d time(s) after 4 s stalls" % recoveries[0])
	await _mark_wait("c_go", 60)
	Session.recovery_node.dev_interrupt()
	if not await _adverse_verify("c"): return false
	_log("C: recovery started %d time(s) in total" % recoveries[0])
	await _mark_wait("d_go", 60)
	OS.delay_msec(20000)
	_mark("d_done")
	if not await _adverse_verify("d"): return false
	_log("D: recovery started %d time(s) in total" % recoveries[0])
	var code := Session.lobby_code()
	await _mark_wait("f_go", 60)
	Session.recovery_node.dev_interrupt()
	var settled := await _step("F: recovery after End Session ends cleanly", func() -> bool:
		return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU] and not Session.recovery.is_active(), 180)
	var alone := Session.is_host and Session.state == Session.State.ACTIVE
	_log("F: state %s, error '%s', alone as host %s" % [Session.State.keys()[Session.state], Session.last_error, alone])
	Session.acknowledge_failure()
	RejoinRecord.clear()
	_mark("f_done", "1" if settled and not alone else "0")
	if not settled: return false
	# E: the host stalls; this client takes over.
	if not await _client_until_active_new(code): return false
	await _mark_wait("e_go", 120)
	var old_epoch := Session.epoch
	if not await _step("E: took over after the host went silent", func() -> bool:
			return Session.is_host and Session.epoch > old_epoch and Session.state == Session.State.ACTIVE and not Session.recovery.is_active(), 90): return false
	_mark("e_newhost", Session.local_user_id())
	var report := await _mark_wait("e_report", 90)
	_log("E: woken host reports %s; here: host %s, epoch %d, connected %d" % [report, Session.is_host, Session.epoch, Session.connected_count()])
	_mark("e_done")
	await get_tree().create_timer(2.0).timeout
	if Session.is_in_session():
		await Session.leave()
	return true


## Client of phase E: joins the host's new lobby (a new code) and plays until the match runs.
func _client_until_active_new(old_code: String) -> bool:
	if not await _step("new lobby code", func() -> bool:
			return FileAccess.file_exists(_dir().path_join("code.txt")) and FileAccess.get_file_as_string(_dir().path_join("code.txt")).strip_edges() != old_code, 60): return false
	if Session.join_by_code(FileAccess.get_file_as_string(_dir().path_join("code.txt")).strip_edges()) != "": return false
	if not await _step("joined the new lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	Session.set_ready(true)
	return await _step("new match running", func() -> bool: return _stable_client(), 60)


## Host: toggles the door and tells the client what it must see.
func _adverse_check(tag: String) -> bool:
	var door := _toggle_first_door()
	_mark("chk_%s" % tag, "1" if door else "0")
	return (await _mark_wait("ver_%s" % tag, 60)) == "1"


func _adverse_verify(tag: String) -> bool:
	var want := (await _mark_wait("chk_%s" % tag, 180)) == "1"
	var same := await _step("%s: same door state as the host" % tag.to_upper(), func() -> bool:
		return _stable_client() and _first_door() != null and _first_door().is_open == want, 15)
	_mark("ver_%s" % tag, "1" if same else "0")
	return same


## Batch 06 Task 29: a client sends forged host-only messages and hostile requests; the host checks
## that none of them changed authority, the match, moderation or the world.
func _host_authz() -> bool:
	_clear_marks()
	if not await _host_until_active(): return false
	var client := _other_user()
	var ball := _entity("BeachBall") as NetProp
	var door := _entity("Interaction/DoorWallDoor") as Door
	var before := {match_id = Session.match_id, epoch = Session.epoch, door = door.is_open, refused = int(WorldSync.stats.refused)}
	_mark("host_ready", var_to_str([WorldSync.entities.find(ball), WorldSync.entities.find(door), door.panel_body().global_position]))
	if (await _wait_mark("forged")) == "null": return false
	await get_tree().create_timer(3.0).timeout
	var checks := {
		"still the host, same epoch": Session.is_host and Session.epoch == before.epoch and not Session.is_frozen(),
		"match not restarted or ended": Session.state == Session.State.ACTIVE and Session.match_id == before.match_id,
		"roster intact, nobody muted": Session.roster.size() == 2 and Session.roster.has(client)
				and not Session.roster[client].muted and not Session.roster[Session.local_user_id()].muted,
		"no vote started": not Admin.vote_active(),
		"ball not taken": ball.holder == "",
		"door unchanged": door.is_open == before.door,
		"hostile requests refused": int(WorldSync.stats.refused) > int(before.refused),
		"host character not moved": WorldSync.local_player() != null and WorldSync.local_player().global_position.y < 20.0,
	}
	var ok := true
	for label: String in checks:
		_log("authz %s: %s" % [label, "ok" if checks[label] else "FAILED"])
		ok = ok and bool(checks[label])
	_log("authz refused %d requests" % (int(WorldSync.stats.refused) - int(before.refused)))
	_mark("host_checked", "1" if ok else "0")
	if not await _step("client left", func() -> bool: return Session.roster.size() == 1, 30): return false
	await Session.leave()
	return ok


func _client_authz() -> bool:
	if not await _client_until_active(): return false
	var ready := await _wait_mark("host_ready")
	if ready == "null": return false
	var ids: Array = str_to_var(ready)
	var ball_index := int(ids[0])
	var door_index := int(ids[1])
	var host_user := _other_user()
	var epoch := Session.epoch
	var recovery: Node = Session.recovery_node
	# 1. Host-only (authority) messages: the engine refuses them from a client.
	Session.rpc_id(1, "_rpc_session_closed", "forged")
	Session.rpc_id(1, "_rpc_removed", Session.Removal.KICKED)
	Session.rpc_id(1, "_rpc_load_match", Session.match_id + 1)
	Session.rpc_id(1, "_rpc_return_to_lobby")
	Session.rpc_id(1, "_rpc_roster", [])
	Session.rpc_id(1, "_rpc_chat", {name = "Host", text = "forged"})
	recovery.rpc_id(1, "_rpc_freeze", epoch, true)
	recovery.rpc_id(1, "_rpc_migrate", epoch, Session.local_user_id(), epoch + 1, true)
	recovery.rpc_id(1, "_rpc_transfer_offer", epoch, 5.0)
	WorldSync.rpc_id(1, "_rpc_teleport", 1, Vector3(0, 100, 0), 0.0, 100.0, "forged")
	WorldSync.rpc_id(1, "_rpc_props", PackedByteArray([1, 2, 3]))
	Admin.rpc_id(1, "_rpc_vote_state", {})
	StateSync.rpc_id(1, "_rpc_chunk", PackedByteArray([0, 0, 0]))
	# 2. Allowed client requests with wrong, hostile or unauthorized values.
	Session.rpc_id(1, "_rpc_set_ready", "yes")
	Session.rpc_id(1, "_rpc_loaded", "bogus")
	Session.rpc_id(1, "_rpc_pong", "x")
	Session.rpc_id(1, "_rpc_chat_request", "x".repeat(70000), "global")
	Admin.rpc_id(1, "_rpc_vote_start", host_user)  # the host can never be vote-kicked
	Admin.rpc_id(1, "_rpc_vote_cast", "bogus", true)
	recovery.rpc_id(1, "_rpc_transfer_reply", epoch, true)  # no transfer was offered
	StateSync.rpc_id(1, "_rpc_ack", "bogus", true, "")
	WorldSync.rpc_id(1, "_rpc_state", PackedByteArray([255, 255, 255]))
	WorldSync.rpc_id(1, "_rpc_interact", 9999, Vector3.ZERO)
	WorldSync.rpc_id(1, "_rpc_interact", ball_index, Vector3(NAN, NAN, NAN))
	for i in 40:
		WorldSync.rpc_id(1, "_rpc_interact", door_index, ids[2])  # out of reach, and a flood
	WorldSync.rpc_id(1, "_rpc_entity_action", door_index, &"forged")
	WorldSync.rpc_id(1, "_rpc_release", ball_index, true, Vector3.ZERO, Vector3.UP)  # not the holder
	Voice.rpc_id(1, "_rpc_meta", 255, "forged")
	_mark("forged")
	var verdict := await _wait_mark("host_checked")
	var still := Session.state == Session.State.ACTIVE and Session.roster.size() == 2 and not Session.is_host
	_log("authz client still in the match: %s" % still)
	await Session.leave()
	return verdict == "1" and still


func _cycles(first_host: bool) -> bool:
	if first_host:
		_clear_marks()
	_prepare_voice()
	var counts := str(_args.get("--e2e-cycles", "20,20,10,10")).split(",")
	var n_lobby := int(counts[0])
	var n_match := int(counts[1])
	var n_transfer := int(counts[2])
	var n_loss := int(counts[3])
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var started := Time.get_ticks_msec()
	# Phase 1: lobbies.
	var base := {}
	for i in n_lobby:
		if first_host:
			Session.host_lobby({name = "E2E cycles", public = false, capacity = 4, late_join = true})
			if not await _step("lobby %d created" % i, func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
			_mark("l%d" % i, Session.lobby_code())
			if not await _step("lobby %d: client joined" % i, func() -> bool: return Session.roster.size() == 2, 60): return false
			if i % 2 == 1:
				await _mark_wait("b_left%d" % i, 30)
				if not await _step("lobby %d: client left" % i, func() -> bool: return Session.roster.size() == 1, 10): return false
				_mark("a_saw_left%d" % i)
				if not await _step("lobby %d: client rejoined" % i, func() -> bool: return Session.roster.size() == 2, 60): return false
			if i < 10:
				if not _settings_ops(i): return false
			await _mark_wait("b_ready%d" % i, 30)
			if Session.end_session() != "": return false
			if not await _step("lobby %d ended" % i, func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
			await _mark_wait("b_menu%d" % i, 30)
		else:
			var code := (await _mark_wait("l%d" % i, 90)).strip_edges()
			if Session.join_by_code(code) != "": return false
			if not await _step("lobby %d joined" % i, func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
			if i % 2 == 1:
				await Session.leave()
				if not await _step("lobby %d left" % i, func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
				_mark("b_left%d" % i)
				await _mark_wait("a_saw_left%d" % i, 30)
				if Session.join_by_code(code) != "": return false
				if not await _step("lobby %d rejoined" % i, func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
			var mode: Voice.Mode = [Voice.Mode.PUSH_TO_TALK, Voice.Mode.OFF, Voice.Mode.VOICE_ACTIVATION][i % 3]
			Voice.set_mode(mode)
			if Product.voice_enabled() and not await _step("lobby %d: voice mode %s, channel kept" % [i, Voice.Mode.keys()[mode]], func() -> bool:
					return Voice.effective_mode() == mode and Voice.transport.is_connected_to_channel() \
						and Voice.mic.is_requested(&"session") == (mode != Voice.Mode.OFF), 10): return false
			_mark("b_ready%d" % i)
			if not await _step("lobby %d ended by the host" % i, func() -> bool: return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU], 30): return false
			Session.acknowledge_failure()
			if not await _step("lobby %d: voice released" % i, func() -> bool: return (Voice.transport == null or Voice.transport.state == VoiceTransport.State.OFF) \
					and not Voice.mic.is_requested(&"session"), 10): return false
			_mark("b_menu%d" % i)
		await get_tree().create_timer(0.3).timeout
		var m := _metric("lobby %d (menu)" % i)
		if i == 1:
			base = m
		if i == n_lobby - 1 and n_lobby > 2 and not _growth_ok("lobby cycles", base, m, 15, 400): return false
	Voice.set_mode(Voice.Mode.VOICE_ACTIVATION)
	# Phase 2: match restarts and returns to the lobby.
	if first_host:
		Session.host_lobby({name = "E2E cycles match", public = false, capacity = 4, late_join = true})
		if not await _step("match lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
		_mark("m_code", Session.lobby_code())
		if not await _step("client in the match lobby", func() -> bool: return Session.roster.size() == 2, 60): return false
		Session.set_ready(true)
		if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
		if Session.start_match() != "": return false
		if not await _step("match active", func() -> bool: return _match_live() and WorldSync.players.size() == 2, 40): return false
		var mbase := {}
		for i in n_match:
			_toggle_first_door()
			if i % 5 == 4:
				if Admin.return_to_lobby() != "": return false
				if not await _step("match %d: back in the lobby" % i, func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 20): return false
				Session.set_ready(true)
				if not await _step("match %d: all ready" % i, func() -> bool: return Session.all_ready(), 30): return false
				if Session.start_match() != "": return false
			else:
				var old_match := Session.match_id
				if Admin.restart_match() != "": return false
				if not await _step("match %d: restarted" % i, func() -> bool: return Session.match_id != old_match, 20): return false
			if not await _step("match %d active with both players" % i, func() -> bool: return Session.state == Session.State.ACTIVE \
					and WorldSync.players.size() == 2 and WorldSync.local_player() != null and Session.roster.values().all(func(e: Dictionary) -> bool: return e.loaded), 40): return false
			await get_tree().create_timer(0.5).timeout
			var m := _metric("match %d (active)" % i)
			if i == 0:
				mbase = m
			if i == n_match - 1 and n_match > 2 and not _growth_ok("match cycles", mbase, m, 30, 600): return false
		_mark("m_done")
	else:
		var code := (await _mark_wait("m_code", 120)).strip_edges()
		if Session.join_by_code(code) != "": return false
		if not await _step("match lobby joined", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
		var done := _dir().path_join("mark_m_done.txt")
		var deadline := Time.get_ticks_msec() + 60000 + n_match * 30000
		while not FileAccess.file_exists(done):
			if Time.get_ticks_msec() > deadline or Session.state in [Session.State.FAILED, Session.State.MAIN_MENU]:
				_log("STEP FAIL match cycles on the client (state %s, error '%s')" % [Session.State.keys()[Session.state], Session.last_error])
				return false
			if Session.state == Session.State.LOBBY and not bool(Session.roster.get(Session.local_user_id(), {}).get("ready", true)):
				Session.set_ready(true)
			await get_tree().create_timer(0.1).timeout
		_metric("match cycles done (client)")
	if not await _step("both in the match", func() -> bool: return Session.state == Session.State.ACTIVE and Session.connected_count() == 2, 30): return false
	# Phase 3: voluntary transfers back and forth.
	var target := Session.epoch + n_transfer
	var deadline3 := Time.get_ticks_msec() + n_transfer * 30000 + 30000
	var transfers := 0
	while Session.epoch < target or Session.recovery.is_active() or not Session.link_up():
		if Time.get_ticks_msec() > deadline3:
			_log("STEP FAIL transfers: epoch %d of %d, recovery %s" % [Session.epoch, target, Session.recovery.summary()])
			return false
		if Session.epoch < target and Session.is_host and _stable(2):
			await get_tree().create_timer(1.0).timeout
			if Session.is_host and _stable(2):
				var door_open := _toggle_first_door()
				_mark("t%d" % Session.epoch, "1" if door_open else "0")
				var offer := Session.recovery_node.offer_transfer(_other_user())
				if offer != "":
					_log("STEP FAIL transfer offer refused: %s" % offer)
					return false
				transfers += 1
				var epoch := Session.epoch
				if not await _step("transfer %d handed over" % transfers, func() -> bool: return Session.epoch > epoch and not Session.is_host, 30): return false
		elif Session.is_host and Session.epoch > 0 and FileAccess.file_exists(_dir().path_join("mark_t%d.txt" % (Session.epoch - 1))) \
				and not FileAccess.file_exists(_dir().path_join("mark_checked%d.txt" % Session.epoch)) and _stable(2):
			var expected := FileAccess.get_file_as_string(_dir().path_join("mark_t%d.txt" % (Session.epoch - 1))) == "1"
			if bool(_first_door().get_state().open) != expected:
				_log("STEP FAIL door state lost in transfer to epoch %d" % Session.epoch)
				return false
			_mark("checked%d" % Session.epoch)
		await get_tree().create_timer(0.1).timeout
	_log("step ok: transfers done (epoch %d, %d offered here)" % [Session.epoch, transfers])
	_metric("after transfers")
	_mark("p3_%s" % ("a" if first_host else "b"))
	await _mark_wait("p3_%s" % ("b" if first_host else "a"), 60)
	# Phase 4: simulated host losses; the lost host rejoins as a regular player.
	var loss_target := Session.epoch + n_loss
	var deadline4 := Time.get_ticks_msec() + n_loss * 90000 + 30000
	var losses := 0
	while not (Session.is_in_session() and Session.epoch >= loss_target and not Session.recovery.is_active() and _stable(2)):
		if Time.get_ticks_msec() > deadline4:
			_log("STEP FAIL host losses: epoch %d of %d, state %s" % [Session.epoch, loss_target, Session.State.keys()[Session.state]])
			return false
		if Session.epoch < loss_target and Session.is_host and _stable(2):
			await get_tree().create_timer(1.5).timeout
			if Session.is_host and _stable(2):
				losses += 1
				var lost_epoch := Session.epoch
				_log("simulated host loss %d at epoch %d" % [losses, lost_epoch])
				Session.recovery_node.dev_host_loss()
				if not await _step("loss %d: back in the menu" % losses, func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
				await get_tree().create_timer(0.5).timeout
				if losses > 1:
					await _mark_wait("host_e%d" % (lost_epoch + 1), 60)  # the other player took over
				if Session.rejoin_last() != "": return false
				if losses == 1:
					# Rejoining while the takeover is still running: the lobby still names the old
					# server, so the join may time out; the retry after the takeover must work.
					if not await _step("loss 1: immediate rejoin settled", func() -> bool: return Session.state == Session.State.FAILED \
							or (Session.state == Session.State.ACTIVE and Session.link_up() and not Session.recovery.is_active()), 90): return false
					if Session.state == Session.State.FAILED:
						_log("loss 1: rejoin during the takeover failed as observed before (%s); retrying" % Session.last_error.left(60))
						Session.acknowledge_failure()
						await _mark_wait("host_e%d" % (lost_epoch + 1), 60)
						if Session.rejoin_last() != "": return false
				if not await _step("loss %d: rejoined the new host" % losses, func() -> bool: return Session.state == Session.State.ACTIVE \
						and not Session.is_host and Session.epoch > lost_epoch and Session.link_up() and not Session.recovery.is_active(), 90): return false
				_metric("after loss %d (rejoined)" % losses)
		elif Session.is_host and Session.state == Session.State.ACTIVE and not Session.recovery.is_active() \
				and not FileAccess.file_exists(_dir().path_join("mark_host_e%d.txt" % Session.epoch)):
			_mark("host_e%d" % Session.epoch)
		await get_tree().create_timer(0.1).timeout
	_log("step ok: host losses done (epoch %d, %d lost here)" % [Session.epoch, losses])
	if not await _step("door, roster and characters consistent", func() -> bool: return WorldSync.players.size() == 2 \
			and Session.roster.size() == 2 and WorldSync.local_player() != null, 10): return false
	_mark("p4_%s" % ("a" if first_host else "b"))
	await _mark_wait("p4_%s" % ("b" if first_host else "a"), 120)
	await get_tree().create_timer(0.5).timeout
	if Session.is_host:
		if Session.end_session() != "": return false
	if not await _step("session ended", func() -> bool: return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU], 30): return false
	Session.acknowledge_failure()
	RejoinRecord.clear()
	Settings.reset_category("camera")
	Settings.reset_category("gameplay")
	Settings.reset_category("graphics")
	Settings.save_now()
	_metric("end")
	_log("cycles done in %.0f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	return true


## Both players connected, loaded and synchronized, no recovery running.
func _stable(players: int) -> bool:
	return Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
		and Session.connected_count() == players and Session.roster.values().all(func(e: Dictionary) -> bool: return e.loaded)


## Five representative settings operations per call (camera, gameplay, graphics, persistence).
func _settings_ops(i: int) -> bool:
	Settings.set_setting("camera/fov", 60 + i * 3)
	Settings.set_setting("gameplay/crouch_mode", "toggle" if i % 2 == 0 else "hold")
	Settings.set_setting("graphics/preset", ["low", "medium", "high", "ultra"][i % 4])
	if not Settings.save_now():
		_log("STEP FAIL settings save %d" % i)
		return false
	Settings.reset_category("camera")
	var ok: bool = int(Settings.get_setting("camera/fov")) == int(Settings._resolve_default(Settings._defs["camera/fov"])) \
		and Settings.get_setting("graphics/preset") == ["low", "medium", "high", "ultra"][i % 4]
	if not ok:
		_log("STEP FAIL settings operations %d" % i)
	return ok


func _metric(tag: String) -> Dictionary:
	var m := {mem = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, objects = int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		nodes = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), orphans = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		resources = int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))}
	_log("METRIC %s mem=%.1fMB objects=%d nodes=%d orphans=%d resources=%d" % [tag, m.mem, m.objects, m.nodes, m.orphans, m.resources])
	return m


## B06-U16: on the main menu with nothing focused, an arrow key focuses the first control and does
## nothing else (no screen change); Escape with nothing focused is left alone.
func _keyboard_focus_fallback() -> bool:
	if not await _step("main menu shown", func() -> bool: return App.instance._screen_kind == "main", 20): return false
	await get_tree().process_frame
	var owner := get_viewport().gui_get_focus_owner()
	if owner:
		owner.release_focus()
	var press := func(keycode: Key) -> void:
		for pressed in [true, false]:
			var key := InputEventKey.new()
			key.keycode = keycode
			key.physical_keycode = keycode
			key.pressed = pressed
			Input.parse_input_event(key)
	press.call(KEY_ESCAPE)
	await get_tree().process_frame
	await get_tree().process_frame
	if get_viewport().gui_get_focus_owner() != null:
		_log("STEP FAIL keyboard focus: Escape took the focus")
		return false
	press.call(KEY_DOWN)
	return await _step("keyboard focus: an arrow key focuses the menu", func() -> bool:
		return get_viewport().gui_get_focus_owner() is Button and App.instance._screen_kind == "main", 3)


## Task 37 (`--e2e-profile`, measurement only): frame cost per system on the host while the clients
## walk. Average process and physics time over 1.5 s with everything running, then over 1.5 s with
## one system's processing disabled (the node and its children); the difference is its cost.
func _profile_systems() -> void:
	var me := WorldSync.local_player()
	var systems := {
		Acoustics = [Acoustics], Voice = [Voice], WorldSync = [WorldSync], StateSync = [StateSync], Audio = [Audio],
		remote_players = WorldSync.players.values().filter(func(p: Node) -> bool: return p != me),
		local_player = [me],
		world_entities = WorldSync.entities.filter(func(e: Node) -> bool: return is_instance_valid(e)),
	}
	for key: String in systems:
		var nodes: Array = systems[key]
		var on := await _frame_cost(1.5)
		var modes: Array = nodes.map(func(node: Node) -> int: return node.process_mode)
		for node: Node in nodes:
			node.process_mode = Node.PROCESS_MODE_DISABLED
		var off := await _frame_cost(1.5)
		for i in nodes.size():
			if is_instance_valid(nodes[i]):
				(nodes[i] as Node).process_mode = modes[i]
		_log("PROFILE %s (%d nodes): process %.3f ms (%.3f without), physics %.3f ms (%.3f without), %d frames" % [
			key, nodes.size(), on.x, off.x, on.y, off.y, int(on.z)])


## Average TIME_PROCESS and TIME_PHYSICS_PROCESS (ms) over the given time, and the frame count.
func _frame_cost(seconds: float) -> Vector3:
	var sum := Vector2.ZERO
	var frames := 0
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		sum += Vector2(Performance.get_monitor(Performance.TIME_PROCESS), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
		frames += 1
	return Vector3(sum.x / maxi(1, frames), sum.y / maxi(1, frames), frames)


## Node and object counts in the same state must not grow with the cycles; no orphan nodes.
func _growth_ok(label: String, first: Dictionary, last: Dictionary, max_nodes: int, max_objects: int) -> bool:
	var ok: bool = int(last.nodes) - int(first.nodes) <= max_nodes and int(last.objects) - int(first.objects) <= max_objects and int(last.orphans) == 0
	_log("%s %s: nodes %d -> %d, objects %d -> %d, orphans %d, memory %.1f -> %.1f MB" % ["step ok:" if ok else "STEP FAIL", label,
		first.nodes, last.nodes, first.objects, last.objects, last.orphans, first.mem, last.mem])
	return ok


## The data of section `key` in the last session state received from the host ({} when absent).
func _session_section(key: String) -> Dictionary:
	var sections: Variant = StateSync.last_session_envelope.get("sections", {})
	if not sections is Dictionary or not (sections as Dictionary).has(key):
		return {}
	var entry: Variant = (sections as Dictionary)[key]
	return (entry as Dictionary).get("d", {}) as Dictionary if entry is Dictionary else {}


## The newest dialog of the app's dialog layer, or null (PBZ-153: the developer menu's confirmation).
func _open_dialog() -> ModalDialog:
	var found: ModalDialog = null
	if App.instance != null:
		for child in App.instance.dialog_layer().get_children():
			if child is ModalDialog and not child.is_queued_for_deletion():
				found = child as ModalDialog
	return found


func _dev_tools_node() -> Node:
	if App.instance == null:
		return null
	for child in App.instance.get_children():
		if child is DevTools:
			return child
	return null


func _press_key(keycode: Key) -> void:
	var down := InputEventKey.new()
	down.keycode = keycode
	down.physical_keycode = keycode
	down.pressed = true
	Input.parse_input_event(down)
	await get_tree().process_frame
	var up := down.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await get_tree().process_frame


## Tasks 38/40: Leave while reconnecting ends at the main menu at once, stays there, cleans up.
func _client_cancel_recover() -> bool:
	if not await _join_and_ready("id_client_cancel_recover"): return false
	var code := await _read_code()
	await _mark_wait("cancel_test", 150)
	Session.recovery_node.dev_interrupt()
	if not await _step("reconnecting", func() -> bool: return Session.recovery.is_active(), 5): return false
	Session.leave()
	if not await _step("Leave during recovery returns to the main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 10): return false
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < 4000:
		await get_tree().process_frame
		if Session.state != Session.State.MAIN_MENU or Session.recovery.is_active():
			_log("state changed after cancelling: %s" % Session.State.keys()[Session.state])
			return false
	if not await _step("resources released", func() -> bool: return Online.provider.current_lobby_id() == "" and WorldSync.world == null \
			and StateSync.pending_count() == 0 and not StateSync.receiving() and Session.roster.is_empty() and Session.epoch == 0 \
			and (Voice.transport == null or Voice.transport.state == VoiceTransport.State.OFF) and RejoinRecord.load_valid().is_empty() \
			and _nameplate_count() == 0, 5): return false
	# Leave cleared the rejoin record: joining again is a new late join, refused (PBZ-008).
	if Session.join_by_code(code) != "": return false
	if not await _step("join after Leave refused (no late joining)", func() -> bool: return Session.state == Session.State.FAILED \
			and Session.last_error.contains("does not allow late joining") and WorldSync.world == null, 60): return false
	Session.acknowledge_failure()
	_mark("cancel_done")
	return Session.state == Session.State.MAIN_MENU


func _host_migrate() -> bool:
	_clear_marks()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E migration", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	# PBZ-177: the lobby's match options travel through the transfer and the migration.
	var shared := MatchOptions.new()
	shared.shared_income = true
	if MatchSetup.host_set_options(shared) != "": return false
	_mark("id_host", Session.local_user_id())
	_write_code()
	var succ := (await _mark_wait("id_client_succ_migrate", 90)).strip_edges()
	var follow := (await _mark_wait("id_client_follow_migrate", 90)).strip_edges()
	if not await _step("three players", func() -> bool: return Session.roster.has(succ) and Session.roster.has(follow), 60): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live() and WorldSync.players.size() == 3, 40): return false
	var door_open := _toggle_first_door()
	var ball := _first_prop()
	ball.host_interact(WorldSync.players[follow])
	# PBZ-012: authoritative identifiers travel through the transfer and the migration (NET-05).
	GameState.host_begin_round()
	for u: String in [Session.local_user_id(), succ, follow, follow]:
		GameState.host_begin_life(u)
	var event := GameState.host_next_event()
	# PBZ-029: builds travel through the transfer and the migration.
	Builds.set_levels(follow, {BalanceIds.Upgrade.MARKER_TIER: 3})
	# PBZ-031: so does ammunition (17 paintballs left, as if 33 shots were fired).
	_set_paint(follow, 17)
	# PBZ-061: so do wallets and loot claims (a test-fixture credit and claim through the host entries);
	# PBZ-062: shared income is on, so the claim is divided among the follower's team, and so do the
	# shared-income cursors.
	var economy_ok := Economy.host_credit(follow, MIGRATE_CREDITS[0]) and _claim_shared(follow, 5, MIGRATE_CREDITS[1])
	_log("economy before the transfer: %s" % Economy.describe())
	if not await _step("wallet credit and shared loot claim before the transfer", func() -> bool: return economy_ok and Economy.audit(), 1): return false
	_mark("wallets1", _economy_mark())
	_mark("ids", "%s|%d" % [GameState.ids.signature(false), event])
	_mark("state_ready", "%s|%s" % ["1" if door_open else "0", ball.net_id])
	await get_tree().create_timer(1.0).timeout
	var offer := Session.recovery_node.offer_transfer(succ)
	if offer != "":
		_log("offer refused: %s" % offer)
		return false
	if not await _step("regular player of the new host", func() -> bool: return not Session.is_host and Session.epoch == 1 \
			and Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
			and str(Session.host_entry().get("user_id", "")) == succ, 60): return false
	var seen := {reserved = false}
	Session.roster_changed.connect(func() -> void:
		if Session.is_host and Session.is_away(succ) and Session.reservation_left(succ) > 0.0:
			seen.reserved = true)
	_mark("transfer_done")
	if not await _step("took over after the new host was lost", func() -> bool: return Session.is_host and Session.epoch == 2 \
			and not Session.recovery.is_active(), 120): return false
	_log("successor rule: %s" % Session.recovery_node.last_choice)
	if not await _step("follower back", func() -> bool: return Session.roster.has(follow) and not Session.is_away(follow) \
			and Session.roster[follow].loaded, 40): return false
	var ids2 := (await _mark_wait("ids2", 5)).strip_edges()
	if not await _step("identifiers kept through the migration (round begun by the lost host)", func() -> bool:
			return GameState.ids.signature(false) == ids2 and GameState.ids.event_serial > GameState.EVENT_GAP_AFTER_TAKEOVER, 5): return false
	if not await _step("match options kept through the migration", func() -> bool:
			return MatchSetup.options.shared_income and MatchSetup.options.teams() and Groups.config.teams_enabled and MatchSetup.locked(), 5): return false
	if not await _step("builds kept through the migration (changed by the lost host)", func() -> bool: return _migrated_build_ok(follow), 5): return false
	_log("economy after the migration: %s" % Economy.describe())
	var wallets2 := (await _mark_wait("wallets2", 5)).strip_edges()
	var me := Session.local_user_id()
	if not await _step("wallets, shared-income cursors and loot claims kept through the migration (changed by the lost host); a repeated claim refused", func() -> bool:
			return (Economy.money(follow) == _marked_money(wallets2, follow) and Economy.money(me) == _marked_money(wallets2, me)
				and _marked_money(wallets2, follow) >= int(MIGRATE_CREDITS[0]) + int(MIGRATE_CREDITS[2])
				and _economy_mark().get_slice("|", 1) == wallets2.get_slice("|", 1) and Economy.is_claimed(5) and Economy.is_claimed(6) and Economy.audit()
				and not Economy.host_claim_loot(follow, MatchArena.serial, 6, MIGRATE_CREDITS[3]) and Economy.money(follow) == _marked_money(wallets2, follow)), 5): return false
	if not await _step("ammunition kept through the migration", func() -> bool: return Markers.ammo_of(follow).paint == 23, 5): return false
	if not await _step("ball still held by the follower", func() -> bool: return ball.holder == follow, 5): return false
	if not await _step("door state kept", func() -> bool: return bool(_first_door().get_state().open) == door_open, 5): return false
	if not await _step("crashed host was reserved", func() -> bool: return seen.reserved, 5): return false
	if not await _step("reservation expired", func() -> bool: return not Session.roster.has(succ), 40): return false
	_mark("ending")
	await get_tree().create_timer(0.5).timeout
	if Session.end_session() != "": return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_succ_migrate() -> bool:
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _join_and_ready("id_client_succ_migrate"): return false
	var state_mark := (await _mark_wait("state_ready", 60)).split("|")
	var follow := (await _mark_wait("id_client_follow_migrate", 5)).strip_edges()
	if not await _step("became host", func() -> bool: return Session.is_host and Session.epoch == 1 and not Session.recovery.is_active(), 60): return false
	if not await _step("everyone back", func() -> bool: return Session.connected_count() == 3 \
			and Session.roster.values().all(func(e: Dictionary) -> bool: return e.loaded), 40): return false
	if not await _step("door and ball carried over", func() -> bool: return bool(_first_door().get_state().open) == (state_mark[0] == "1") \
			and _first_prop().holder == follow, 5): return false
	var ids := (await _mark_wait("ids", 5)).split("|")
	if not await _step("identifiers carried over by the transfer", func() -> bool: return GameState.ids.signature(false) == ids[0] \
			and GameState.ids.event_serial > int(ids[1]), 5): return false
	if not await _step("match options carried over by the transfer", func() -> bool:
			return MatchSetup.options.shared_income and MatchSetup.options.teams() and Groups.config.teams_enabled, 5): return false
	if not await _step("builds carried over by the transfer", func() -> bool: return Builds.level_of(follow, BalanceIds.Upgrade.MARKER_TIER) == 3 \
			and WorldSync.players[follow].loadout.marker_tier == 3, 5): return false
	var wallets1 := (await _mark_wait("wallets1", 5)).strip_edges()
	if not await _step("wallets, shared-income cursors and loot claims carried over by the transfer; a repeated claim refused", func() -> bool:
			return (_economy_mark() == wallets1 and Economy.is_claimed(5) and Economy.audit()
				and not Economy.host_claim_loot(follow, MatchArena.serial, 5, MIGRATE_CREDITS[1]) and _economy_mark() == wallets1), 5): return false
	if not await _step("ammunition carried over by the transfer", func() -> bool: return Markers.ammo_of(follow).paint == 17, 5): return false
	await _mark_wait("follow_ids_ok", 30)  # the follower checks the transferred identifiers first
	GameState.host_begin_round()
	Builds.set_levels(follow, {BalanceIds.Upgrade.MARKER_TIER: 4, BalanceIds.Upgrade.GAS_CAPACITY: 1})
	_set_paint(follow, 23)
	if not (Economy.host_credit(follow, MIGRATE_CREDITS[2]) and _claim_shared(follow, 6, MIGRATE_CREDITS[3])):
		_log("economy change before the crash refused or misdivided: %s" % Economy.describe())
		return false
	_mark("wallets2", _economy_mark())
	_mark("ids2", GameState.ids.signature(false))
	await _mark_wait("transfer_done", 60)
	await get_tree().create_timer(2.5).timeout  # the session envelope (1 s heartbeat) carries the new round
	_log("simulating new host crash (process kill)")
	# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
	_log("RESULT client_succ_migrate PASS (ends by a deliberate process kill)")
	OS.kill(OS.get_process_id())
	return true


func _client_follow_migrate() -> bool:
	if not await _join_and_ready("id_client_follow_migrate"): return false
	var original := (await _mark_wait("id_host", 5)).strip_edges()
	var succ := (await _mark_wait("id_client_succ_migrate", 5)).strip_edges()
	await _mark_wait("state_ready", 60)
	var me := Session.local_user_id()
	if not await _step("following the new host", func() -> bool: return Session.epoch == 1 and str(Session.host_entry().get("user_id", "")) == succ \
			and not Session.recovery.is_active() and Session.link_up(), 60): return false
	var ids := (await _mark_wait("ids", 5)).split("|")
	if not await _step("identifiers replicated by the new host", func() -> bool: return GameState.ids.signature(false) == ids[0], 5): return false
	if not await _step("own build after the host transfer", func() -> bool: return WorldSync.players[me].loadout.marker_tier == 3, 5): return false
	if not await _step("own ammunition after the host transfer", func() -> bool: return Markers.local_ammo != null and Markers.local_ammo.paint == 17, 5): return false
	var wallets1 := (await _mark_wait("wallets1", 5)).strip_edges()
	if not await _step("own wallet after the host transfer", func() -> bool: return Economy.money(me) == _marked_money(wallets1, me) and Economy.audit(), 5): return false
	_mark("follow_ids_ok")
	if not await _step("ball still in hand", func() -> bool: return _first_prop().holder == me, 5): return false
	if not await _step("nameplates after the host transfer", _nameplates_ok, 5): return false
	if not await _step("with the original host after the crash", func() -> bool: return Session.epoch == 2 \
			and str(Session.host_entry().get("user_id", "")) == original and not Session.recovery.is_active() and Session.link_up(), 120): return false
	var ids2 := (await _mark_wait("ids2", 5)).strip_edges()
	if not await _step("identifiers after the migration", func() -> bool: return GameState.ids.signature(false) == ids2, 10): return false
	if not await _step("match options after the migration", func() -> bool: return MatchSetup.options.shared_income and MatchSetup.options.teams(), 5): return false
	if not await _step("own build after the migration", func() -> bool: return _migrated_build_ok(me), 10): return false
	if not await _step("own ammunition after the migration", func() -> bool: return Markers.local_ammo != null and Markers.local_ammo.paint == 23, 10): return false
	var wallets2 := (await _mark_wait("wallets2", 5)).strip_edges()
	if not await _step("own wallet after the migration", func() -> bool: return Economy.money(me) == _marked_money(wallets2, me) and Economy.audit(), 10): return false
	if not await _step("nameplates after migration (crashed host's hidden while reserved)", func() -> bool: return _nameplates_ok() \
			and (not WorldSync.players.has(succ) or not Session.is_away(succ) or not WorldSync.players[succ].nameplate.should_show()), 10): return false
	if Product.voice_enabled() and not await _step("voice channel connected to the new host", func() -> bool: return Voice.transport != null \
			and Voice.transport.state == VoiceTransport.State.CONNECTED, 15): return false
	await _mark_wait("ending", 90)
	if not await _step("session ended by the host (no migration)", func() -> bool: return Session.state == Session.State.FAILED \
			and Session.last_error.contains("ended"), 60): return false
	if Session.is_host:
		return false
	Session.acknowledge_failure()
	return true


## PBZ-031 (test fixture): the host sets a player's paintballs as if shots had been fired.
func _set_paint(user_id: String, paint: int) -> void:
	Markers.ammo_of(user_id).paint = paint
	Session.mark_session_dirty()
	Markers._send_ammo(user_id, true)


## PBZ-061: credits given to the follower in the migration group: the original host's credit and
## loot claim (item 5), then the successor's credit and claim (item 6) before it crashes. PBZ-062:
## the claims are divided among the follower's team (shared income is on in that lobby).
const MIGRATE_CREDITS := [77, 40, 50, 15]


## PBZ-062 (host): `user` claims loot item `index` worth `value`; with shared income on, every member
## of the user's team gains exactly Economy.split from the team's cursor (the user included).
func _claim_shared(user: String, index: int, value: int) -> bool:
	var team := Groups.team_of(user)
	var recipients := Economy.team_recipients(team)
	var expected := Economy.split(value, recipients, int(Economy.cursors.get(team, 0)))
	var before := {}
	for member: String in recipients:
		before[member] = Economy.money(member)
	if not Economy.shared_income() or not recipients.has(user) or not Economy.host_claim_loot(user, MatchArena.serial, index, value):
		return false
	_log("loot %d worth %d divided among team %d (%d member%s): %s" % [index, value, team, recipients.size(),
		"" if recipients.size() == 1 else "s", str(expected)])
	for member: String in recipients:
		if Economy.money(member) - int(before[member]) != int(expected[member]):
			return false
	return true


## PBZ-062: the host's wallets and shared-income cursors ("user:money;…|team:cursor,…").
func _economy_mark() -> String:
	var teams: Array = Economy.cursors.keys()
	teams.sort()
	var cursors := PackedStringArray(teams.map(func(team: int) -> String: return "%d:%d" % [team, int(Economy.cursors[team])]))
	return "%s|%s" % [_wallet_signature(), ",".join(cursors)]


## PBZ-062: `user`'s money in an _economy_mark (-1 when absent).
func _marked_money(mark: String, user: String) -> int:
	for entry in mark.get_slice("|", 0).split(";"):
		if entry.begins_with(user + ":"):
			return int(entry.substr(user.length() + 1))
	return -1


## PBZ-029: the build the successor gave the follower before it crashed (marker tier 4, gas tier 1).
func _migrated_build_ok(user_id: String) -> bool:
	var player: PlayerCharacter = WorldSync.players.get(user_id)
	return (Builds.level_of(user_id, BalanceIds.Upgrade.MARKER_TIER) == 4 and Builds.level_of(user_id, BalanceIds.Upgrade.GAS_CAPACITY) == 1
		and player != null and player.loadout.marker_tier == 4 and player.loadout.gas_capacity() == 100)


# --- v1.1.0: parties, teams, colours, group chat -------------------------------------------------

## True when the user's character model shows the user's effective skin colour (Groups).
func _model_color_ok(user_id: String) -> bool:
	var player: PlayerCharacter = WorldSync.players.get(user_id)
	var expected: Variant = Groups.skin_color(user_id)
	return player != null and player.rig is ProceduralHumanoidRig and expected != null \
		and CharacterRig.material_color((player.rig as ProceduralHumanoidRig)._top) == expected


## v1.1.0: one nameplate per remote character carrying its roster name, none on the own character,
## none left over from removed characters; away (reserved) players' plates stay hidden.
func _nameplates_ok() -> bool:
	var me := Session.local_user_id()
	for id: String in WorldSync.players:
		var plate: Nameplate = WorldSync.players[id].nameplate
		if id == me:
			if plate != null:
				return false
		elif plate == null or plate.text != Nameplate.short_name(Groups.display_name(id)) \
				or (Session.is_away(id) and plate.should_show()):
			return false
	return _nameplate_count() == WorldSync.players.size() - (1 if WorldSync.players.has(me) else 0)


func _nameplate_count() -> int:
	return get_tree().root.find_children("Nameplate", "Label3D", true, false).size()


func _groups_kept(host_id: String, b: String, a: String, b_color: int) -> bool:
	var party := Groups.party_of(b)
	return Groups.team_of(host_id) == 0 and Groups.team_of(b) == 1 and Groups.color_of(b) == b_color \
		and party > 0 and Groups.party_leader(party) == b and Groups.party_members(party).has(a)


func _host_groups() -> bool:
	_clear_marks()
	ProjectSettings.set_setting("teams/capacities", PackedInt32Array([2, 2]))  # this host's rules
	# PBZ-028: Painting Ball Z shows team colours in team play (teams/color_override); this role
	# checks the own-colour rules (choice, refusal, preference), which free-for-all still uses.
	ProjectSettings.set_setting("teams/color_override", false)
	Groups.config = GroupConfig.from_project()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E groups", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var me := Session.local_user_id()
	_mark("id_host", me)
	_write_code()
	var a := (await _mark_wait("id_client_party_groups", 90)).strip_edges()
	var b := (await _mark_wait("id_client_solo_groups", 90)).strip_edges()
	if not await _step("three players", func() -> bool: return Session.roster.has(a) and Session.roster.has(b), 60): return false
	if not await _step("automatic teams (host 1, A 2, B 1)", func() -> bool:
			return Groups.team_of(me) == 0 and Groups.team_of(a) == 1 and Groups.team_of(b) == 0, 10): return false
	if not await _step("distinct colours", func() -> bool:
			return Groups.color_of(me) >= 0 and Groups.color_of(a) >= 0 and Groups.color_of(b) >= 0 and Groups.color_of(me) != Groups.color_of(a) \
				and Groups.color_of(a) != Groups.color_of(b) and Groups.color_of(me) != Groups.color_of(b), 10): return false
	_mark("teams_ready")
	var b_color := int((await _mark_wait("b_colour", 60)).strip_edges())
	if not await _step("B's colour applied on the host", func() -> bool: return Groups.color_of(b) == b_color, 10): return false
	if not await _step("A leads a party with B, B moved to team 2", func() -> bool:
			var p := Groups.party_of(a)
			return p > 0 and Groups.party_of(b) == p and Groups.party_leader(p) == a and Groups.team_of(b) == 1 and Groups.team_of(a) == 1, 60): return false
	if not await _step("global line from B", func() -> bool: return _chat.has("global from B"), 40): return false
	await get_tree().create_timer(0.5).timeout
	if _chat.has("party from A") or _chat.has("team from A"):
		_log("STEP FAIL the host received a party or team line of another team")
		return false
	_log("step ok: party and team lines not delivered to the host")
	_mark("chat_checked")
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 40): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live() and WorldSync.players.size() == 3, 40): return false
	if not await _step("teams, party and colours kept in the match", func() -> bool:
			return Groups.team_of(me) == 0 and Groups.team_of(a) == 1 and Groups.team_of(b) == 1 and Groups.color_of(b) == b_color \
				and Groups.party_leader(Groups.party_of(b)) == a, 5): return false
	if not await _step("colours on the character models (host view)", func() -> bool:
			return _model_color_ok(me) and _model_color_ok(a) and _model_color_ok(b), 10): return false
	if not await _step("nameplates with roster names", func() -> bool:
			return WorldSync.players[a].nameplate != null and WorldSync.players[a].nameplate.text == Groups.display_name(a) \
				and WorldSync.players[me].nameplate == null, 5): return false
	if not await _step("A reserved after its crash, B leads the party", func() -> bool:
			var p := Groups.party_of(b)
			return Session.is_away(a) and p > 0 and Groups.party_leader(p) == b and Groups.party_members(p).has(a), 60): return false
	var offer := Session.recovery_node.offer_transfer(b)
	if offer != "":
		_log("offer refused: %s" % offer)
		return false
	if not await _step("B is the host", func() -> bool: return not Session.is_host and str(Session.host_entry().get("user_id", "")) == b \
			and not Session.recovery.is_active() and Session.link_up(), 60): return false
	if not await _step("groups kept after the transfer (old host's view)", func() -> bool: return _groups_kept(me, b, a, b_color), 20): return false
	_mark("transfer_checked")
	await _mark_wait("ending", 60)
	if not await _step("session ended by the new host", func() -> bool: return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU], 40): return false
	if Session.state == Session.State.FAILED:
		Session.acknowledge_failure()
	return true


func _client_party_groups() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	var me := Session.local_user_id()
	_mark("id_client_party_groups", me)
	var host_id := (await _mark_wait("id_host", 5)).strip_edges()
	var b := (await _mark_wait("id_client_solo_groups", 90)).strip_edges()
	await _mark_wait("teams_ready", 60)
	if not await _step("host's rules and teams seen", func() -> bool:
			return Groups.config.team_capacities == PackedInt32Array([2, 2]) and Groups.team_of(me) == 1 and Groups.team_of(b) == 0, 10): return false
	if Groups.request_team(0) != "": return false
	if not await _step("full team refused by the host", func() -> bool:
			return _chat.any(func(t: String) -> bool: return t.ends_with("is full.")) and Groups.team_of(me) == 1, 10): return false
	await _mark_wait("b_colour", 60)
	if Groups.invite(b) != "": return false
	if not await _step("B joined my party and team", func() -> bool:
			var p := Groups.party_of(me)
			return p > 0 and Groups.party_of(b) == p and Groups.party_leader(p) == me and Groups.team_of(b) == 1, 30): return false
	_mark("party_ready")
	await _mark_wait("b_refused", 30)
	Session.send_chat("party from A", "party")
	Session.send_chat("team from A", "team")
	if not await _step("own party and team lines delivered", func() -> bool: return _chat.has("party from A") and _chat.has("team from A"), 10): return false
	_mark("a_chat_sent")
	if not await _step("global line from B", func() -> bool: return _chat.has("global from B"), 30): return false
	await _mark_wait("chat_checked", 30)
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live() and WorldSync.players.size() == 3, 60): return false
	if not await _step("colours on the character models (A's view)", func() -> bool:
			return _model_color_ok(host_id) and _model_color_ok(b) and _model_color_ok(me), 10): return false
	_mark("a_match_checked")
	await get_tree().create_timer(1.0).timeout
	_log("simulating the party leader's crash (process kill)")
	# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
	_log("RESULT client_party_groups PASS (ends by a deliberate process kill)")
	OS.kill(OS.get_process_id())
	return true


func _client_solo_groups() -> bool:
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	await _mark_wait("id_client_party_groups", 90)  # join after A: deterministic automatic teams
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	var me := Session.local_user_id()
	_mark("id_client_solo_groups", me)
	var host_id := (await _mark_wait("id_host", 5)).strip_edges()
	var a := (await _mark_wait("id_client_party_groups", 5)).strip_edges()
	await _mark_wait("teams_ready", 60)
	var a_color := Groups.color_of(a)
	if Groups.color_problem_for(me, a_color) == "": return false  # the lobby offers it as "(taken)"
	Settings.set_value("player", "skin_color", "")
	Groups.request_color(a_color)  # sent anyway: the host decides
	if not await _step("used colour refused by the host, not saved as my preference", func() -> bool:
			return _chat.has("Another player already uses that colour.") and Groups.color_of(me) != a_color 				and str(Settings.get_value("player", "skin_color", "")) == "", 10): return false
	var free := -1
	for i in Groups.palette().size():
		if Groups.color_problem_for(me, i) == "" and i != Groups.color_of(me):
			free = i
			break
	if free < 0 or Groups.request_color(free) != "": return false
	if not await _step("free colour applied and saved as my preference", func() -> bool:
			return Groups.color_of(me) == free and str(Settings.get_value("player", "skin_color", "")) == Groups.palette().color_name(free), 10): return false
	_mark("b_colour", str(free))
	if not await _step("invitation from A", func() -> bool:
			return Groups.invites_for(me).size() == 1 and str(Groups.invites_for(me)[0].from) == a, 30): return false
	if Groups.respond_invite(int(Groups.invites_for(me)[0].party), true) != "": return false
	await _mark_wait("party_ready", 30)
	if not await _step("in A's party, moved to its team", func() -> bool:
			return Groups.party_of(me) == Groups.party_of(a) and Groups.team_of(me) == 1, 10): return false
	Groups._rpc_request.rpc_id(1, Groups.Op.INVITE, host_id, null)
	if not await _step("non-leader invite refused", func() -> bool: return _chat.has("Only the party leader can invite players."), 10): return false
	_mark("b_refused")
	await _mark_wait("a_chat_sent", 30)
	if not await _step("A's party and team lines received", func() -> bool: return _chat.has("party from A") and _chat.has("team from A"), 10): return false
	Session.send_chat("global from B")
	await _mark_wait("chat_checked", 40)
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live() and WorldSync.players.size() == 3, 60): return false
	if not await _step("colours on the character models (B's view)", func() -> bool:
			return _model_color_ok(host_id) and _model_color_ok(a) and _model_color_ok(me), 10): return false
	if not await _step("leadership passed to me when A crashed", func() -> bool:
			var p := Groups.party_of(me)
			return Session.is_away(a) and p > 0 and Groups.party_leader(p) == me and _chat.has("You are now the party leader."), 60): return false
	if not await _step("became host", func() -> bool: return Session.is_host and not Session.recovery.is_active(), 60): return false
	if not await _step("groups restored on the new host", func() -> bool:
			return _groups_kept(host_id, me, a, free) and Groups.colors.has(host_id) and Groups.teams.has(a), 10): return false
	await _mark_wait("transfer_checked", 40)
	_mark("ending")
	await get_tree().create_timer(0.5).timeout
	if Session.end_session() != "": return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _other_user() -> String:
	for user_id: String in Session.roster:
		if user_id != Session.local_user_id():
			return user_id
	return ""


func _first_door() -> Door:
	for entity in WorldSync.entities:
		if entity is Door:
			return entity
	return null


func _prepare_voice() -> void:
	Settings.set_value("voice", "consent", "granted")
	Settings.set_value("voice", "mode", Voice.Mode.VOICE_ACTIVATION)
	Settings.set_value("voice", "gain_db", 0.0)
	Voice.mic.gain_db = 0.0
	Voice.mic.set_process(false)


## Feeds a 220 Hz sine of the given peak amplitude as real-time 10 ms microphone chunks.
func _speak(seconds: float, amplitude: float) -> void:
	var rate := Voice.mic.sample_rate
	var n := Voice.mic.chunk_frames
	var start := Time.get_ticks_msec()
	var sent := 0
	var phase := 0
	while Time.get_ticks_msec() - start < int(seconds * 1000.0):
		var due := (Time.get_ticks_msec() - start) / 10
		while sent < due:
			var raw := PackedVector2Array()
			raw.resize(n)
			for i in n:
				var v := amplitude * sin(TAU * 220.0 * float(phase + i) / rate)
				raw[i] = Vector2(v, v)
			phase += n
			Voice.mic._process_chunk(raw)
			sent += 1
		await get_tree().process_frame


## `same_team` (PBZ-047): the host places the client on its own team in the lobby (the client
## waits for that before it readies: a team change unreadies).
func _host_until_active(same_team := false, wait_live := true, options: MatchOptions = null) -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E objects", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	if options != null and MatchSetup.host_set_options(options) != "":  # PBZ-110: e.g. shared income
		return false
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	if same_team:
		var mine := Session.local_user_id()
		var other := ""
		for user: String in Session.roster:
			if user != mine:
				other = user
		var refusal := Groups.assign_team(other, Groups.team_of(mine))
		if not await _step("client placed on the host's team", func() -> bool:
				return refusal == "" and Groups.are_teammates(mine, other), 10): return false
		_mark("team_set")
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live() if wait_live else Session.state == Session.State.ACTIVE, 30): return false
	return await _step("both characters spawned", func() -> bool: return WorldSync.players.size() == 2 and WorldSync.local_player() != null, 10)


func _client_until_active(same_team := false, wait_live := true) -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	if same_team:
		await _mark_wait("team_set", 60)
		if not await _step("on the host's team", func() -> bool:
				var host_user := ""
				for user: String in Session.roster:
					if user != Session.local_user_id():
						host_user = user
				return Groups.are_teammates(Session.local_user_id(), host_user), 10): return false
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live() if wait_live else Session.state == Session.State.ACTIVE, 40): return false
	return await _step("both characters spawned", func() -> bool: return WorldSync.players.size() == 2 and WorldSync.local_player() != null, 10)


# --- PBZ-030: firing cadence (EQ-02) --------------------------------------------------------------

## [name, build levels, seconds of fire, tapping instead of holding, exact shots (0 = as the
## window allows: the hopper outlasts it)]; both players fire in each, from a full hopper.
func _fire_phases() -> Array:
	var fast := {BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.ELECTRIC_FEED: 1}
	return [
		["start", {}, 3.0, false, 0],
		["gravity", {BalanceIds.Upgrade.MARKER_TIER: 6}, 2.0, false, 0],
		["electric", fast, 2.0, false, 0],
		# PBZ-036 (EQ-08): the same marker on compressed air: no vapour.
		["air", fast.merged({BalanceIds.Upgrade.COMPRESSED_AIR: 1}), 2.0, false, 0],
		# PBZ-037 (EQ-09): the extreme-range barrel: every shot launched at its speed (60 m/s).
		["barrel", fast.merged({BalanceIds.Upgrade.BARREL_TIER: 4}), 1.0, false, 0],
		["tap", {}, 2.6, true, 0],
		# PBZ-031 (EQ-03): holding longer than the hopper lasts fires exactly its capacity (with a
		# tank at least as large).
		["hopper50", fast, 3.0, false, 50],
		["hopper100", fast.merged({BalanceIds.Upgrade.HOPPER_CAPACITY: 1, BalanceIds.Upgrade.GAS_CAPACITY: 1}), 5.6, false, 100],
		["hopper200", fast.merged({BalanceIds.Upgrade.HOPPER_CAPACITY: 2, BalanceIds.Upgrade.GAS_CAPACITY: 2}), 10.6, false, 200],
		# PBZ-032 (EQ-06): with a 200 hopper the tank decides: exactly 50 and 100 shots.
		["gas50", fast.merged({BalanceIds.Upgrade.HOPPER_CAPACITY: 2}), 3.0, false, 50],
		["gas100", fast.merged({BalanceIds.Upgrade.HOPPER_CAPACITY: 2, BalanceIds.Upgrade.GAS_CAPACITY: 1}), 5.6, false, 100],
	]


## M03 checkpoint: the longest frame of this process while firing (ms) and how many frames were
## longer than MarkerTrigger.CATCH_UP_MS (after such a stall the trigger fires only that much of
## the missed time, so the next stamp is legitimately later than one interval).
var _longest_frame_ms := 0.0
var _stalls := 0


## Holds (or taps) fire for `seconds` after the previous shot is at least `rest` seconds old;
## returns "<shots fired>|<window in host ms>|<peak CO2 vapour intensity>|<longest frame ms>|<frames
## beyond the trigger's catch-up>" (PBZ-036; the frame fields: M03 checkpoint).
func _fire_for(me: PlayerCharacter, seconds: float, tap: bool) -> String:
	me.input.scripted = true
	await get_tree().create_timer(1.1).timeout  # previous shot at least one interval old (1 s at the slowest)
	var before := Markers.local_fired
	_longest_frame_ms = 0.0
	_stalls = 0
	var t0 := Session.host_msec()
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	var peak := 0.0
	if tap:
		while Time.get_ticks_msec() < until:
			me.input.fire = true
			var held := await _vapor_peak(me, 0.1)
			me.input.fire = false
			var rest := await _vapor_peak(me, 0.15)
			peak = maxf(peak, maxf(held, rest))
	else:
		me.input.fire = true
		peak = await _vapor_peak(me, seconds)
	me.input.fire = false
	return "%d|%d|%.3f|%d|%d" % [Markers.local_fired - before, roundi(Session.host_msec() - t0), peak, roundi(_longest_frame_ms), _stalls]


## PBZ-036: waits `seconds` and returns the highest vapour intensity seen meanwhile (every frame).
func _vapor_peak(me: PlayerCharacter, seconds: float) -> float:
	var peak := 0.0
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	var last := Time.get_ticks_msec()
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		var frame := float(Time.get_ticks_msec() - last)
		last = Time.get_ticks_msec()
		_longest_frame_ms = maxf(_longest_frame_ms, frame)
		if frame > MarkerTrigger.CATCH_UP_MS:
			_stalls += 1
		peak = maxf(peak, me.vapor_intensity())
	return peak


## PBZ-031 to PBZ-033: [paint, capacity, gas, gas capacity, no reload] after firing a phase's exact
## count from full.
func _ammo_left(phase: Array) -> PackedInt64Array:
	var l := Loadout.from_levels(phase[1])
	var shots := int(phase[4])
	return PackedInt64Array([l.hopper_capacity() - shots, l.hopper_capacity(), l.gas_capacity() - shots, l.gas_capacity(), MarkerAmmo.NO_RELOAD])


## PBZ-033: the build of the reload phase: 20 shots/s, 50 hopper (1 s reload), 200 tank.
func _reload_levels() -> Dictionary:
	return {BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.ELECTRIC_FEED: 1, BalanceIds.Upgrade.GAS_CAPACITY: 2}


## PBZ-033 (EQ-03, EQ-04, EQ-05), run by both players at once from a full hopper of the reload build:
##   1. hold fire 3 s: exactly 50 shots, then the empty hopper stops the marker;
##   2. still holding fire, press reload, then three more presses within 0.4 s: one reload, ending
##      1 s after the press; nothing fires while the hopper is empty;
##   3. release; the hopper is full again 1 s after the press, not earlier;
##   4. fire 0.5 s, press reload while holding fire 0.5 s more (shots continue from what is left)
##      and, PBZ-034 (EQ-04), walk forward, dodge and jump meanwhile (no movement restriction),
##      release, wait for the refill, fire 0.25 s.
## Returns "<shots>|<first reload end>|<second reload end>|<ammunition wire>" ("" on a failed step).
func _reload_script(me: PlayerCharacter) -> String:
	me.input.scripted = true
	await get_tree().create_timer(1.1).timeout
	var fired0 := Markers.local_fired
	me.input.fire = true
	await get_tree().create_timer(3.0).timeout
	if not await _step("reload: 50 shots empty the hopper", func() -> bool: return Markers.local_fired - fired0 == 50 and Markers.local_ammo.paint == 0, 1):
		return ""
	var t_press := Session.host_msec()
	me.input.press("reload")
	await _step_quiet(func() -> bool: return Markers.local_ammo.reloading(), 1)
	var end1 := Markers.local_ammo.reload_end
	for k in 3:
		await get_tree().create_timer(0.1).timeout
		me.input.press("reload")
	await get_tree().create_timer(0.1).timeout
	if not await _step("reload: one reload ending %.0f ms after the press; repeated presses ignored; nothing fired while empty" % (end1 - t_press),
			func() -> bool:
				return Markers.local_ammo.reloading() and Markers.local_ammo.reload_end == end1 and float(end1) - t_press >= 1000.0 \
				and float(end1) - t_press < 1100.0 and Markers.local_fired - fired0 == 50 and Markers.local_ammo.paint == 0, 1):
		return ""
	me.input.fire = false
	await _step_quiet(func() -> bool: return Markers.local_now().paint == 50, 2)
	var refilled := Session.host_msec() - t_press
	if not await _step("reload: hopper full %.0f ms after the press, gas untouched" % refilled, func() -> bool:
			return refilled >= 1000.0 and refilled < 1150.0 and Markers.local_now().gas == 150 and Markers.local_fired - fired0 == 50, 1):
		return ""
	me.input.fire = true
	await get_tree().create_timer(0.5).timeout
	var before_press := Markers.local_fired
	var from := me.global_position
	var jumps := me.jump_count
	var dodges := me.dodge_count
	me.input.press("reload")
	me.input.move = Vector2(0, 1)
	await _step_quiet(func() -> bool: return Markers.local_ammo.reloading(), 1)
	var end2 := Markers.local_ammo.reload_end
	me.input.press("dodge")
	await get_tree().create_timer(0.25).timeout
	me.input.press("jump")
	await get_tree().create_timer(0.25).timeout
	me.input.fire = false
	me.input.move = Vector2.ZERO
	var moved := me.global_position.distance_to(from)
	var label := "reload: firing continued during the reload (%d shots) while moving %.1f m, dodging and jumping" % [
		Markers.local_fired - before_press, moved]
	if not await _step(label, func() -> bool:
			return Markers.local_fired - before_press >= 5 and Markers.local_ammo.reload_end == end2 and moved > 2.0 \
			and me.jump_count > jumps and me.dodge_count > dodges, 1):
		return ""
	await _step_quiet(func() -> bool: return Markers.local_now().paint == 50, 2)
	me.input.fire = true
	await get_tree().create_timer(0.25).timeout
	me.input.fire = false
	await get_tree().create_timer(1.0).timeout  # the host's acknowledgements arrive
	var wire := PackedStringArray()
	for v: int in Markers.local_ammo.to_wire():
		wire.append(str(v))
	return "%d|%d|%d|%s" % [Markers.local_fired - fired0, end1, end2, ",".join(wire)]


## Host: one player's reload phase as the host saw it, against the player's report: every shot
## accepted, exactly two reloads ending where the owner predicted, no shot during the first
## (empty) reload, shots during the second, the hopper refilled once per reload (paint = 50 minus
## the shots after the second refill), gas spent by every shot only, the same ammunition as the owner.
func _reload_ok(label: String, user: String, stamps: Array, ends: Array, report: String) -> bool:
	var parts := report.split("|")
	if parts.size() != 4:
		_log("%s: no report (%s)" % [label, report])
		return false
	var shots := int(parts[0])
	var end1 := int(parts[1])
	var end2 := int(parts[2])
	var reported := PackedInt64Array(Array(parts[3].split(",")).map(func(v: String) -> int: return int(v)))
	var before1 := 0
	var during1 := 0
	var during2 := 0
	var after2 := 0
	for stamp: int in stamps:
		if stamp < end1 - 1000:
			before1 += 1
		elif stamp < end1:
			during1 += 1
		elif stamp >= end2 - 1000 and stamp < end2:
			during2 += 1
		elif stamp >= end2:
			after2 += 1
	var host_wire := Markers.ammo_of(user).to_wire()
	_log("%s: %d shots (%d before, %d during the empty reload, %d during the second, %d after it), reload ends %s, host %s, owner %s" % [
		label, stamps.size(), before1, during1, during2, after2, str(ends), str(host_wire), str(reported)])
	return stamps.size() == shots and ends == [end1, end2] and before1 == 50 and during1 == 0 and during2 > 0 and after2 > 0 \
		and host_wire == reported and host_wire.slice(0, 5) == PackedInt64Array([50 - after2, 50, 200 - shots, 200, MarkerAmmo.NO_RELOAD])


func _host_reload(me: PlayerCharacter, mine: String, client: String, stamps: Dictionary, refused: Dictionary) -> bool:
	Builds.set_levels(client, _reload_levels())
	Builds.set_levels(mine, _reload_levels())
	Markers.host_refill(client)
	Markers.host_refill(mine)
	stamps.clear()
	refused.clear()
	var ends := {}
	var on_reload := func(user: String, end_msec: int) -> void:
		if not ends.has(user):
			ends[user] = []
		(ends[user] as Array).append(end_msec)
	Markers.reload_started.connect(on_reload)
	# PBZ-135: the client's reloads drawn on its character on this peer (the pod in its hand), and the
	# host's own pod in its first-person view.
	var proxy := WorldSync.players[client] as PlayerCharacter
	var drawn := {starts = 0, was = false, pod = false, own_pod = false}
	var watch := func() -> void:
		var on := proxy.reload_progress() >= 0.0
		if on and not bool(drawn.was):
			drawn.starts += 1
		drawn.was = on
		drawn.pod = bool(drawn.pod) or (proxy.rig as ProceduralHumanoidRig)._pod.visible
		var own_rig := me.rig as ProceduralHumanoidRig
		drawn.own_pod = bool(drawn.own_pod) or (own_rig._fp_pod != null and own_rig._fp_pod.visible)
	get_tree().process_frame.connect(watch)
	_mark("fire_reload")
	var own := await _reload_script(me)
	var report := (await _mark_wait("fired_reload", 60)).strip_edges()
	await get_tree().create_timer(0.5).timeout
	Markers.reload_started.disconnect(on_reload)
	get_tree().process_frame.disconnect(watch)
	if not await _step("reload: the client's two reloads drawn on its character here (%d, pod shown %s); my own pod in first person (%s)"
			% [drawn.starts, drawn.pod, drawn.own_pod], func() -> bool:
			return int(drawn.starts) == 2 and bool(drawn.pod) and bool(drawn.own_pod), 1): return false
	if not await _step("reload: no refusal", func() -> bool: return refused.is_empty(), 1): return false
	if not _reload_ok("reload client", client, stamps.get(client, []), ends.get(client, []), report): return false
	if not _reload_ok("reload host", mine, stamps.get(mine, []), ends.get(mine, []), own): return false
	return await _step("reload: the host's own prediction matches", func() -> bool: return Markers.local_ammo.equals(Markers.ammo_of(mine)), 1)


## PBZ-035: every player starts inside its spawn's refill zone, which tops the tank up while it
## fires there; the firing phases happen after walking forward out of it.
func _leave_refill_zone(me: PlayerCharacter) -> bool:
	me.input.scripted = true
	me.input.move = Vector2(0, 1)
	await get_tree().create_timer(1.0).timeout
	me.input.move = Vector2.ZERO
	var world := WorldSync.world
	return await _step("left the spawn refill zone", func() -> bool:
			return not world.in_refill_zone(world.assigned_spawn(me.user_id), MatchWorld.refill_point(me)) and me.velocity.length() < 0.5, 3)


## PBZ-035 (GAME.md §7.2, EQ-07), both players, from 3.5 m in front of their own spawn facing it
## (outside its refill zone; the host placed them) with a full 50 hopper and 200 tank:
##   1. fire outside until the tank holds 180;
##   2. walk into the zone: the tank is full at once (one refill), the hopper unchanged;
##   3. walk out and back in twice with the full tank: no further refill (idempotent);
##   4. fire 0.5 s inside: the tank is topped up again to full, paint keeps falling;
##   5. walk out and fire 0.25 s: the tank falls again.
## Returns "<refills>|<ammunition wire>" ("" on a failed step).
func _gas_zone_script(me: PlayerCharacter) -> String:
	me.input.scripted = true
	var world := WorldSync.world
	var spawn := world.assigned_spawn(me.user_id)
	var inside := func() -> bool: return world.in_refill_zone(spawn, MatchWorld.refill_point(me))
	await get_tree().create_timer(0.6).timeout  # the host's placement arrives
	if not await _step("gas zone: placed outside the refill zone, hopper and tank full", func() -> bool:
			return not inside.call() and Markers.local_ammo.to_wire().slice(0, 5) == PackedInt64Array([50, 50, 200, 200, MarkerAmmo.NO_RELOAD]), 5):
		return ""
	var refills0 := Markers.local_gas_refills
	await get_tree().create_timer(1.1).timeout
	me.input.fire = true
	await _step_quiet(func() -> bool: return Markers.local_ammo.gas <= 180, 3)
	me.input.fire = false
	var paint := Markers.local_ammo.paint
	me.input.move = Vector2(0, 1)
	await _step_quiet(func() -> bool: return inside.call(), 3)
	me.input.move = Vector2.ZERO
	if not await _step("gas zone: entering refills the tank at once (gas %d), hopper unchanged (%d)" % [Markers.local_ammo.gas, paint], func() -> bool:
			return Markers.local_ammo.gas == 200 and Markers.local_ammo.paint == paint and Markers.local_gas_refills - refills0 == 1, 1):
		return ""
	for k in 2:
		me.input.move = Vector2(0, -1)
		await _step_quiet(func() -> bool: return not inside.call(), 3)
		await get_tree().create_timer(0.2).timeout
		me.input.move = Vector2(0, 1)
		await _step_quiet(func() -> bool: return inside.call(), 3)
		await get_tree().create_timer(0.2).timeout
	me.input.move = Vector2.ZERO
	await get_tree().create_timer(0.3).timeout
	if not await _step("gas zone: leaving and entering again with a full tank refills nothing", func() -> bool:
			return inside.call() and Markers.local_gas_refills - refills0 == 1 and Markers.local_ammo.gas == 200, 1):
		return ""
	me.input.fire = true
	await get_tree().create_timer(0.5).timeout
	me.input.fire = false
	await get_tree().create_timer(0.3).timeout
	if not await _step("gas zone: firing inside keeps the tank topped up (%d refills), paint %d" % [Markers.local_gas_refills - refills0, Markers.local_ammo.paint],
			func() -> bool:
				return Markers.local_ammo.gas == 200 and Markers.local_ammo.paint < paint and Markers.local_gas_refills - refills0 > 1, 1):
		return ""
	me.input.move = Vector2(0, -1)
	await _step_quiet(func() -> bool: return not inside.call(), 3)
	await get_tree().create_timer(0.3).timeout
	me.input.move = Vector2.ZERO
	await get_tree().create_timer(0.3).timeout
	me.input.fire = true
	await get_tree().create_timer(0.25).timeout
	me.input.fire = false
	await get_tree().create_timer(1.0).timeout  # the host's acknowledgements arrive
	if not await _step("gas zone: outside again the tank falls (gas %d)" % Markers.local_ammo.gas, func() -> bool:
			return not inside.call() and Markers.local_ammo.gas < 200, 1):
		return ""
	var wire := PackedStringArray()
	for v: int in Markers.local_ammo.to_wire():
		wire.append(str(v))
	return "%d|%s" % [Markers.local_gas_refills - refills0, ",".join(wire)]


## PBZ-035, host: places both players 3.5 m in front of their own spawn facing it, runs the gas
## zone script with the client and checks for each player: no refusal, as many refills accepted
## as the owner made, and the same ammunition on host and owner.
## PBZ-136: this peer's match HUD status plates (null when no match HUD is shown).
func _find_hud_status() -> HudStatus:
	var hud: MatchHud = App.instance.hud() if App.instance != null else null
	return hud.status if hud != null else null


func _host_gas_zone(me: PlayerCharacter, mine: String, client: String, refused: Dictionary) -> bool:
	Builds.set_levels(client, _reload_levels())
	Builds.set_levels(mine, _reload_levels())
	Markers.host_refill(client)
	Markers.host_refill(mine)
	refused.clear()
	var world := WorldSync.world
	for user: String in [client, mine]:
		var spawn := world.spawn_transform(world.assigned_spawn(user))
		WorldSync.teleport_player(user, spawn.origin - spawn.basis.z * 3.5, spawn.basis.get_euler().y + PI, "e2e gas zone")
	var refills := {}
	var on_refill := func(user: String) -> void: refills[user] = int(refills.get(user, 0)) + 1
	Markers.gas_refilled.connect(on_refill)
	# PBZ-136: the client's spawn pad glows here while it stands in its zone; my HUD flashes my refills.
	var pad := world.get_node_or_null("SpawnPads/Pad%d" % (world._spawn_key(world.assigned_spawn(client)) + 1)) as Decal
	var seen := {glow = false, flash = false, inside = false}
	var proxy_fx := WorldSync.players[client].get_node("MovementEffects") as MovementEffects
	var status := _find_hud_status()
	var watch := func() -> void:
		seen.inside = bool(seen.inside) or proxy_fx.in_refill
		seen.glow = bool(seen.glow) or (pad != null and pad.modulate.g > GeneratedArena.PAD_COLOUR.g + 0.3)
		seen.flash = bool(seen.flash) or (status != null and status.refill_flash > 0.0)
	get_tree().process_frame.connect(watch)
	_mark("fire_gas")
	var own := await _gas_zone_script(me)
	var report := (await _mark_wait("fired_gas", 60)).strip_edges()
	await get_tree().create_timer(0.5).timeout
	Markers.gas_refilled.disconnect(on_refill)
	get_tree().process_frame.disconnect(watch)
	# The graybox world of this pair has no pads and runs without the UI: then only the zone test
	# of the client's character is checked here (the pad glow and the flash: unit test_vapor_and_refill).
	if not await _step("gas zone: the client's character stood in its zone as drawn here (%s); its pad glowed (%s); my HUD flashed my refills (%s)"
			% [seen.inside, seen.glow if pad != null else "no pads in this world", seen.flash if status != null else "no HUD in this run"], func() -> bool:
			return bool(seen.inside) and (pad == null or bool(seen.glow)) and (status == null or bool(seen.flash)), 1): return false
	for entry: Array in [["client", client, report], ["host", mine, own]]:
		var parts := str(entry[2]).split("|")
		var host_wire := Markers.ammo_of(str(entry[1])).to_wire()
		var text := str(host_wire).replace(" ", "").trim_prefix("[").trim_suffix("]")
		_log("gas zone %s: %d refills accepted, owner reported %s; host %s" % [entry[0], int(refills.get(entry[1], 0)), str(entry[2]), text])
		if parts.size() != 2 or int(parts[0]) != int(refills.get(entry[1], 0)) or parts[1] != text or int(parts[0]) < 2:
			return false
	return await _step("gas zone: no refusal", func() -> bool: return refused.is_empty(), 1)


## PBZ-034 (EQ-04, EQ-05), client: from a full hopper of the reload build, fire 0.5 s, press reload
## and keep firing 1.5 s while the host refills (a respawn) in the middle. Returns
## "<shots>|<refusals>|<corrections>|<ammunition wire>" ("" on a failed step).
func _client_refill_race(me: PlayerCharacter, refusals: Array) -> String:
	await _mark_wait("fire_refill", 60)
	if not await _step("refill race: hopper and tank full", func() -> bool:
			return Markers.local_ammo.to_wire().slice(0, 5) == PackedInt64Array([50, 50, 200, 200, MarkerAmmo.NO_RELOAD]), 10):
		return ""
	refusals.clear()
	var corrections := Markers.local_corrections
	await get_tree().create_timer(1.1).timeout
	var fired0 := Markers.local_fired
	me.input.fire = true
	await get_tree().create_timer(0.5).timeout
	me.input.press("reload")
	_mark("refill_firing")
	await get_tree().create_timer(1.5).timeout
	me.input.fire = false
	await get_tree().create_timer(1.0).timeout  # refusals and acknowledgements arrive
	var wire := PackedStringArray()
	for v: int in Markers.local_ammo.to_wire():
		wire.append(str(v))
	var refused := PackedStringArray()
	for reason: int in refusals:
		refused.append(str(reason))
	var report := "%d|%s|%d|%s" % [Markers.local_fired - fired0, ",".join(refused), Markers.local_corrections - corrections, ",".join(wire)]
	refusals.clear()
	return report


## PBZ-034, host: refills the client 0.4 s after it started reloading while firing (a respawn: a
## cut in host time). Pass: every shot is either accepted or refused BEFORE_REFILL (stamped before
## the refill, still in flight), the same refusals reached the client, the client's prediction was
## never corrected, the refill cancelled the reload, and host and client hold the same ammunition:
## a full hopper and tank minus the shots accepted after the refill.
func _host_refill_race(mine: String, client: String, stamps: Dictionary, refused: Dictionary) -> bool:
	Builds.set_levels(client, _reload_levels())
	Markers.host_refill(client)
	stamps.clear()
	refused.clear()
	_mark("fire_refill")
	await _mark_wait("refill_firing", 60)
	await get_tree().create_timer(0.4).timeout
	var cut := (stamps.get(client, []) as Array).size()
	var cut_time := roundi(Session.host_msec())
	Markers.host_refill(client)
	var report := (await _mark_wait("raced_refill", 60)).strip_edges()
	var parts := report.split("|")
	if parts.size() != 4:
		_log("refill race: no report (%s)" % report)
		return false
	var accepted := stamps.get(client, []) as Array
	var after := accepted.size() - cut
	var stale := refused.get(client, []) as Array
	var client_refusals := Array(parts[1].split(",", false)).map(func(v: String) -> int: return int(v))
	var host_wire := Markers.ammo_of(client).to_wire()
	_log("refill race: %d shots fired, %d accepted (%d after the refill at %d), refused %s, client refusals %s, %s corrections, host %s, client %s" % [
		int(parts[0]), accepted.size(), after, cut_time, str(stale), str(client_refusals), parts[2], str(host_wire), parts[3]])
	var only_stale := stale.all(func(r: int) -> bool: return r == ShotClock.Refusal.BEFORE_REFILL)
	return accepted.size() + stale.size() == int(parts[0]) and only_stale and client_refusals == stale and int(parts[2]) == 0 \
		and after > 0 and str(host_wire).replace(" ", "").trim_prefix("[").trim_suffix("]") == parts[3] \
		and host_wire.slice(0, 5) == PackedInt64Array([50 - after, 50, 200 - after, 200, MarkerAmmo.NO_RELOAD]) and not refused.has(mine)


## PBZ-036 (EQ-08): the peak CO2 vapour of one phase's report ("fired|window|peak"): none on
## compressed air, the bound reached when holding 20 shots/s on CO2, one puff at most at 1 shot/s.
func _vapor_ok(label: String, phase: Array, report: String) -> bool:
	var parts := report.split("|")
	var peak := float(parts[2]) if parts.size() > 2 else -1.0
	var l := Loadout.from_levels(phase[1])
	var b := Balance.active()
	var ok := peak > 0.0
	if not l.makes_vapor():
		ok = peak == 0.0
	elif l.fire_rate() >= 20.0 and not bool(phase[3]):
		ok = peak >= b.co2_cloud_max - 0.01
	elif l.fire_rate() <= 1.0:
		ok = peak > 0.0 and peak <= b.co2_puff_intensity + 0.001
	_log("%s: %s, vapour peak %.3f %s" % [label, l.propellant_name(), peak, "ok" if ok else "WRONG"])
	return ok


## PBZ-036 (EQ-08), PBZ-037 (EQ-09): no spread: a player standing still with an unchanged aim fires
## every shot of a phase with exactly the same launch velocity (the vapour never alters the aim), at
## the speed of the player's barrel on the host.
func _no_spread(label: String, velocities: Array, speed: float) -> bool:
	var ok := not velocities.is_empty() and is_equal_approx((velocities[0] as Vector3).length(), speed)
	for v: Vector3 in velocities:
		ok = ok and v.is_equal_approx(velocities[0] as Vector3)
	if not ok:
		_log("%s: launch velocities differ or not %.1f m/s %s" % [label, speed, str(velocities.slice(0, 5))])
	return ok


## Host: the accepted stamps of one player in one phase match what the player fired: every shot
## accepted, consecutive stamps exactly one interval apart (holding) or at least one (tapping), and
## no more shots than holding allows in the window. Never closer than one interval. M03 checkpoint:
## a holding gap may be longer only after a frame stall of the player's process beyond
## MarkerTrigger.CATCH_UP_MS (documented trigger behaviour: only that much missed time is fired),
## one such gap per stall, each longer by less than the longest frame.
func _fire_ok(label: String, stamps: Array, report: String, interval: float, tap: bool, exact: int = 0) -> bool:
	var parts := report.split("|")
	var fired := int(parts[0])
	var window := float(parts[1]) if parts.size() > 1 else 0.0
	var longest := float(parts[3]) if parts.size() > 4 else 0.0
	var stalls := int(parts[4]) if parts.size() > 4 else 0
	var spacing_ok := true
	var stalled_gaps := 0
	for i in range(1, stamps.size()):
		var gap := float(int(stamps[i]) - int(stamps[i - 1]))
		if tap:
			spacing_ok = spacing_ok and gap >= interval - 1.0
		elif absf(gap - interval) > 1.0:
			if stalls > 0 and gap > interval and gap < interval + longest:
				stalled_gaps += 1
			else:
				spacing_ok = false
	spacing_ok = spacing_ok and stalled_gaps <= stalls
	var most := floori(window / interval) + 1
	var lost := ceili(maxf(0.0, longest - MarkerTrigger.CATCH_UP_MS) / interval) * stalls
	var count_ok := stamps.size() <= most + 1 and (tap or stamps.size() >= most - 1 - lost)
	if exact > 0:
		count_ok = stamps.size() == exact
	_log("%s: fired %d, accepted %d, window %d ms, interval %.1f ms, holding allows %d, longest frame %d ms (%d beyond %d ms), spacing %s%s" % [
		label, fired, stamps.size(), roundi(window), interval, most, roundi(longest), stalls, roundi(MarkerTrigger.CATCH_UP_MS),
		"ok" if spacing_ok else "WRONG %s" % str(stamps), (" (%d gap(s) after a stall)" % stalled_gaps) if stalled_gaps > 0 else ""])
	return fired > 0 and stamps.size() == fired and spacing_ok and count_ok


func _host_fire() -> bool:
	if not await _host_until_active(): return false
	var me := WorldSync.local_player()
	if not await _leave_refill_zone(me): return false
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var stamps := {}
	var refused := {}
	var dirs := {}  # PBZ-036/PBZ-037: user -> launch velocities of the phase's accepted shots
	# PBZ-038: every accepted shot flies as one host projectile with exactly one terminal result.
	var accepted := [0]
	var ended := {}  # "user/seq" -> results
	var started_before := int(Projectiles.stats.flights_started)
	Projectiles.flight_ended.connect(func(user: String, seq: int, result: Dictionary) -> void:
		var key := "%s/%d" % [user, seq]
		ended[key] = int(ended.get(key, 0)) + 1
		var kind := int(result.kind)
		ended[ProjectileFlight.KIND_NAMES[kind]] = int(ended.get(ProjectileFlight.KIND_NAMES[kind], 0)) + 1)
	Markers.shot_fired.connect(func(user: String, shot: Dictionary) -> void:
		accepted[0] += 1
		if not stamps.has(user):
			stamps[user] = []
		(stamps[user] as Array).append(int(shot.time))
		if not dirs.has(user):
			dirs[user] = []
		(dirs[user] as Array).append(shot.velocity))
	Markers.shot_refused.connect(func(user: String, _seq: int, reason: int) -> void:
		if not refused.has(user):
			refused[user] = []
		(refused[user] as Array).append(reason))
	for phase: Array in _fire_phases():
		var name := str(phase[0])
		var exact := int(phase[4])
		Builds.set_levels(client, phase[1])
		Builds.set_levels(mine, phase[1])
		Markers.host_refill(client)
		Markers.host_refill(mine)
		stamps.clear()
		refused.clear()
		dirs.clear()
		# PBZ-136: the client's shots as drawn here: vapour from its barrel on CO2, rings on air.
		var drawn := {vapor = false, rings = false}
		var proxy_fx := WorldSync.players[client].get_node("MovementEffects") as MovementEffects
		var watch := func() -> void:
			drawn.vapor = bool(drawn.vapor) or proxy_fx.vapor_cloud.emitting
			drawn.rings = bool(drawn.rings) or proxy_fx.air_rings.emitting
		get_tree().process_frame.connect(watch)
		_mark("fire_" + name)
		var own := await _fire_for(me, float(phase[2]), bool(phase[3]))
		var report := (await _mark_wait("fired_" + name, 40)).strip_edges()
		await get_tree().create_timer(0.3).timeout
		get_tree().process_frame.disconnect(watch)
		if name in ["electric", "air"]:
			var co2 := name == "electric"
			var own_fx := me.get_node("MovementEffects") as MovementEffects
			if not await _step("%s: the client's shots drawn here with %s (vapour %s, rings %s); my own vapour in first person only (%s)"
					% [name, "vapour" if co2 else "air rings and no vapour", drawn.vapor, drawn.rings, own_fx.vapor_cloud == null], func() -> bool:
					return bool(drawn.vapor) == co2 and bool(drawn.rings) == not co2 and own_fx.vapor_cloud == null, 1): return false
		var interval := Builds.loadout(client).shot_interval() * 1000.0
		await get_tree().create_timer(1.0).timeout  # the client's last shots arrive
		# PBZ-031/PBZ-032: after emptying the hopper (gas) the client forges one more shot: refused,
		# nothing spent.
		var expected_refusals := ([ShotClock.Refusal.EMPTY] if name == "hopper50" else [ShotClock.Refusal.NO_GAS]) if name in ["hopper50", "gas50"] else []
		if not await _step("%s: refusals %s" % [name, str(expected_refusals)], func() -> bool: return refused.get(client, []) == expected_refusals \
				and not refused.has(mine), 3): return false
		if not _fire_ok("%s client" % name, stamps.get(client, []), report, interval, bool(phase[3]), exact): return false
		if not _fire_ok("%s host" % name, stamps.get(mine, []), own, interval, bool(phase[3]), exact): return false
		if not _vapor_ok("%s client" % name, phase, report) or not _vapor_ok("%s host" % name, phase, own): return false
		var speed := Loadout.from_levels(phase[1]).launch_speed()
		if not _no_spread("%s client" % name, dirs.get(client, []), speed) or not _no_spread("%s host" % name, dirs.get(mine, []), speed): return false
		_log("%s: launch speed %.1f m/s, effective range %.1f m" % [name, speed, Loadout.from_levels(phase[1]).effective_range()])
		var left := _ammo_left(phase)
		if exact > 0 and not await _step("%s: %s left on the host" % [name, str(left)], func() -> bool:
				return Markers.ammo_of(client).to_wire().slice(0, 5) == left and Markers.ammo_of(mine).to_wire().slice(0, 5) == left and Markers.local_ammo.to_wire().slice(0, 5) == left, 2): return false
	# PBZ-137 (GEN-16): the balls that ended on the scenery here left splats, never more than the budget.
	var marks := Projectiles.marks()
	var world_hits := int(ended.get("world", 0))
	if not await _step("paint: %d host results on the scenery; %d splats left here, %d drawn now (budget %d)"
			% [world_hits, marks.added if marks != null else -1, marks.active() if marks != null else -1, marks.budget if marks != null else -1], func() -> bool:
			return marks != null and (world_hits == 0 or marks.added > 0) and marks.active() <= marks.budget, 1): return false
	# PBZ-033: reloading (both players at once).
	if not await _host_reload(me, mine, client, stamps, refused): return false
	# PBZ-034: a respawn refill while the client fires and reloads.
	if not await _host_refill_race(mine, client, stamps, refused): return false
	# PBZ-035: the spawn refill zone (both players).
	if not await _host_gas_zone(me, mine, client, refused): return false
	# Forged requests (a modified client): faster than the marker, ahead of the clock, repeated,
	# too old, implausible origin, no direction. One shot of the burst and the final valid shot pass.
	Builds.set_levels(client, {BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.ELECTRIC_FEED: 1})
	Markers.host_refill(client)
	stamps.clear()
	refused.clear()
	_mark("fire_cheat")
	await _mark_wait("cheat_sent", 30)
	var expected := [ShotClock.Refusal.TOO_FAST, ShotClock.Refusal.TOO_FAST, ShotClock.Refusal.TOO_FAST, ShotClock.Refusal.TOO_FAST,
		ShotClock.Refusal.AHEAD, ShotClock.Refusal.REPEATED, ShotClock.Refusal.TOO_OLD, ShotClock.Refusal.BAD_ORIGIN, ShotClock.Refusal.BAD_AIM]
	if not await _step("forged shots refused, valid ones accepted", func() -> bool: return refused.get(client, []) == expected \
			and (stamps.get(client, []) as Array).size() == 2, 10):
		_log("refused %s, accepted %s" % [str(refused.get(client, [])), str(stamps.get(client, []))])
		return false
	# PBZ-038: all projectiles land within the lifetime; one result per accepted shot, never two.
	if not await _step("projectiles: every flight ended", func() -> bool: return Projectiles.flights_in_air() == 0, Balance.active().projectile_lifetime + 2.0): return false
	var once := true
	var results := 0
	for key: String in ended:
		if "/" in key:
			results += 1
			once = once and int(ended[key]) == 1
	_log("projectiles: %d accepted, %d started, ended %s; %s" % [accepted[0], int(Projectiles.stats.flights_started) - started_before,
		str(ended.keys().filter(func(k: String) -> bool: return not "/" in k).map(func(k: String) -> String: return "%s %d" % [k, ended[k]])), Projectiles.describe()])
	if not await _step("projectiles: one flight and one terminal result per accepted shot", func() -> bool:
			return accepted[0] > 0 and int(Projectiles.stats.flights_started) - started_before == accepted[0] and results == accepted[0] and once \
			and int(Projectiles.stats.flights_overflow) == 0 and int(Projectiles.stats.muzzle_blocked) == 0 and int(ended.get("world", 0)) > 0, 1): return false
	if not await _step("projectiles: the host's balls drawn and gone", func() -> bool:
			return Projectiles.view() != null and Projectiles.view().added >= accepted[0] and Projectiles.visual_count() == 0, 3): return false
	_mark("fire_done")
	var landed := (await _mark_wait("client_fire_done", 30)).strip_edges()
	_log("client balls: %s" % landed)
	return await _step("accepted shots counted", func() -> bool: return int(Markers.shots.get(client, 0)) > 0 and int(Markers.shots.get(mine, 0)) > 0, 2)


func _client_fire() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	if not await _step("host clock known", func() -> bool: return Session.host_clock.is_ready(), 10): return false
	_log("host clock offset %.1f ms" % Session.host_clock.offset())
	if not await _leave_refill_zone(me): return false
	var refusals: Array = []
	Markers.local_refused.connect(func(_seq: int, reason: int) -> void: refusals.append(reason))
	var drawn := [0, 0]  # PBZ-038: own shots, other players' shots
	Markers.local_shot.connect(func(_seq: int, _shot: Dictionary) -> void: drawn[0] += 1)
	Projectiles.remote_shot.connect(func(_user: String, _shot: Dictionary) -> void: drawn[1] += 1)
	for phase: Array in _fire_phases():
		var name := str(phase[0])
		await _mark_wait("fire_" + name, 60)
		var rate := Loadout.from_levels(phase[1]).fire_rate()
		var capacity := Loadout.from_levels(phase[1]).hopper_capacity()
		if not await _step("%s: build replicated (%.0f shots/s), hopper refilled" % [name, rate], func() -> bool:
				return is_equal_approx(me.loadout.fire_rate(), rate) and Markers.local_ammo != null and Markers.local_ammo.paint == capacity \
				and Markers.local_ammo.capacity == capacity and Markers.local_ammo.gas == Loadout.from_levels(phase[1]).gas_capacity(), 10): return false
		var report := await _fire_for(me, float(phase[2]), bool(phase[3]))
		if int(phase[4]) > 0:
			var left := _ammo_left(phase)
			if not await _step("%s: predicted %s left, no correction" % [name, str(left)], func() -> bool:
					return Markers.local_ammo.to_wire().slice(0, 5) == left and Markers.local_corrections == 0, 2): return false
		if name in ["hopper50", "gas50"]:
			var reason := ShotClock.Refusal.EMPTY if name == "hopper50" else ShotClock.Refusal.NO_GAS
			Markers._seq += 1
			Markers._rpc_fire.rpc_id(1, Markers._seq, roundi(Session.host_msec()), me.aim_transform().origin, me.aim_forward())
			if not await _step("%s: forged shot refused (%s)" % [name, ShotClock.refusal_text(reason)], func() -> bool:
					return refusals == [reason] and Markers.local_ammo.to_wire().slice(0, 5) == _ammo_left(phase), 5): return false
			refusals.clear()
		_mark("fired_" + name, report)
	# PBZ-033: reloading.
	await _mark_wait("fire_reload", 60)
	if not await _step("reload: build replicated, hopper and tank full", func() -> bool:
			return Markers.local_ammo != null and Markers.local_ammo.to_wire().slice(0, 5) == PackedInt64Array([50, 50, 200, 200, MarkerAmmo.NO_RELOAD]) \
			and is_equal_approx(me.loadout.fire_rate(), 20.0), 10): return false
	var reload_report := await _reload_script(me)
	if reload_report == "" or not await _step("reload: no refusal, no correction", func() -> bool:
			return refusals.is_empty() and Markers.local_corrections == 0, 1): return false
	_mark("fired_reload", reload_report)
	# PBZ-034: the host refills the hopper while this player fires and reloads.
	var race_report := await _client_refill_race(me, refusals)
	if race_report == "": return false
	_mark("raced_refill", race_report)
	# PBZ-035: the spawn refill zone.
	await _mark_wait("fire_gas", 60)
	var gas_report := await _gas_zone_script(me)
	if gas_report == "" or not await _step("gas zone: no refusal, no correction", func() -> bool:
			return refusals.is_empty() and Markers.local_corrections == 0, 1): return false
	_mark("fired_gas", gas_report)
	await _mark_wait("fire_cheat", 60)
	if not await _step("cheat build replicated", func() -> bool: return is_equal_approx(me.loadout.fire_rate(), 20.0), 10): return false
	if not await _step("legitimate fire never refused", func() -> bool: return refusals.is_empty() and Markers.local_corrections == 0, 1): return false
	await get_tree().create_timer(0.3).timeout
	var now := roundi(Session.host_msec())
	var eye := me.aim_transform().origin
	var forward := me.aim_forward()
	var seq := Markers._seq
	for k in 5:  # 10 ms apart at 20 shots/s (50 ms): the first passes, four are too fast
		Markers._rpc_fire.rpc_id(1, seq + 1 + k, now + 10 * k, eye, forward)
	Markers._rpc_fire.rpc_id(1, seq + 6, now + 3000, eye, forward)  # ahead of the host clock
	Markers._rpc_fire.rpc_id(1, seq + 6, now + 60, eye, forward)  # a sequence number used already
	Markers._rpc_fire.rpc_id(1, seq + 7, now - 5000, eye, forward)  # five seconds old
	Markers._rpc_fire.rpc_id(1, seq + 8, now + 80, eye + Vector3(0, 0, 60), forward)  # 60 m away
	Markers._rpc_fire.rpc_id(1, seq + 9, now + 100, eye, Vector3.ZERO)  # no direction
	Markers._rpc_fire.rpc_id(1, seq + 10, now + 120, eye, forward)  # valid
	Markers._seq = seq + 10
	_mark("cheat_sent")
	if not await _step("refusals reported to the shooter", func() -> bool: return refusals.size() == 9, 10): return false
	await _mark_wait("fire_done", 30)
	# PBZ-038: this client drew its own balls and the host's (from the shot broadcast), and every
	# ball ended (world, arena bounds or lifetime).
	var view := Projectiles.view()
	if not await _step("projectiles: own and remote balls drawn and gone", func() -> bool:
			return view != null and drawn[0] > 0 and drawn[1] > 0 and view.added == drawn[0] + drawn[1] \
			and view.ended_on_world > 0 and Projectiles.visual_count() == 0, Balance.active().projectile_lifetime + 2.0): return false
	_mark("client_fire_done", "%d drawn (%d own, %d remote), %d ended on the world" % [view.added, drawn[0], drawn[1], view.ended_on_world])
	return true


func _entity_named(node_name: String) -> Node:
	for entity in WorldSync.entities:
		if is_instance_valid(entity) and str(entity.name) == node_name:
			return entity
	return null


func _entity(net_id: String) -> Node:
	for entity in WorldSync.entities:
		if str(entity.get("net_id")) == net_id:
			return entity
	return null


func _aim_at(me: PlayerCharacter, point: Vector3) -> void:
	var dir := point - me.aim_transform().origin
	me.rotation.y = atan2(-dir.x, -dir.z)
	me.pitch = atan2(dir.y, Vector2(dir.x, dir.z).length())


## Scripted walk toward a point until within stop_distance (horizontal).
func _walk_to(me: PlayerCharacter, point: Vector3, stop_distance: float) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while Vector2(point.x - me.global_position.x, point.z - me.global_position.z).length() > stop_distance:
		if Time.get_ticks_msec() > deadline:
			me.input.move = Vector2.ZERO
			_log("STEP FAIL walk to %s (at %s)" % [point, me.global_position])
			return false
		var dir := point - me.global_position
		me.rotation.y = atan2(-dir.x, -dir.z)
		me.input.move = Vector2(0, 1)
		await get_tree().physics_frame
	me.input.move = Vector2.ZERO
	await get_tree().create_timer(0.3).timeout
	return true


func _mark(mark_name: String, content: String = "1") -> void:
	var file := FileAccess.open(_dir().path_join("mark_%s.txt" % mark_name), FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _wait_mark(mark_name: String) -> String:
	if not await _step("mark " + mark_name, func() -> bool: return FileAccess.file_exists(_dir().path_join("mark_%s.txt" % mark_name)), 30):
		return "null"
	return FileAccess.get_file_as_string(_dir().path_join("mark_%s.txt" % mark_name))


func _read_code() -> String:
	var path := _dir().path_join("code.txt")
	if not await _step("code file", func() -> bool: return FileAccess.file_exists(path), 90):
		return ""
	return FileAccess.get_file_as_string(path).strip_edges()


func _dir() -> String:
	return str(_args.get("--e2e-dir", OS.get_user_data_dir()))


func _step(label: String, condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			_log("STEP FAIL %s (state %s, error '%s')" % [label, Session.State.keys()[Session.state], Session.last_error])
			return false
		await get_tree().create_timer(0.1).timeout
	_log("step ok: %s" % label)
	return true


func _log(text: String) -> void:
	print("E2E[%s] %s" % [_args.get("--e2e-role", "?"), text])


# --- PBZ-178: shot broadcast bandwidth (NET-12, CMB-20) -------------------------------------------

## PBZ-178: everyone at 20 shots/s with a 200 hopper and 200 tank (10 s of fire), extreme-range barrel.
const SHOT_SOAK_LEVELS := {BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.ELECTRIC_FEED: 1,
	BalanceIds.Upgrade.HOPPER_CAPACITY: 2, BalanceIds.Upgrade.GAS_CAPACITY: 2, BalanceIds.Upgrade.BARREL_TIER: 4}


## PBZ-178 (NET-12, CMB-20): shot broadcast soak. N clients (`--e2e-clients=N`, up to seven: eight
## players) and the host hold fire at 20 shots/s for `--e2e-soak-sec` (default 8, at most 9.5: one
## 200 hopper). The host measures its traffic idle and while everyone fires, and counts accepted
## shots per player; every client counts the other players' shots it received (Projectiles.remote_shot)
## and their delivery delay. Pass: every shot accepted; no packet over ShotCodec.MAX_PER_PACKET
## records; every client received at least 99 % of the others' shots (90 % when `--net-impair` drops
## packets: the broadcast is unreliable, a lost packet loses only cosmetic balls), no packet refused;
## records carry the shooter's barrel speed.
func _host_shots() -> bool:
	_clear_marks()
	var n := int(_args.get("--e2e-clients", "7"))
	var soak := minf(9.5, float(_args.get("--e2e-soak-sec", "8")))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E shots", public = false, capacity = mini(n + 1, 8)})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_write_code()
	if not await _step("%d clients joined" % n, func() -> bool: return Session.roster.size() == n + 1, 180): return false
	var users: Array[String] = []
	for k in range(1, n + 1):
		users.append((await _mark_wait("id_%d" % k, 30)).strip_edges())
	Session.set_ready(true)
	if not await _group_start(n + 1): return false
	for u: String in users + [Session.local_user_id()]:
		Builds.set_levels(u, SHOT_SOAK_LEVELS)
		Markers.host_refill(u)
	if not await _step("builds applied on the host", func() -> bool:
			return WorldSync.players.values().all(func(p: PlayerCharacter) -> bool: return is_equal_approx(p.loadout.fire_rate(), 20.0)), 5): return false
	var accepted := {}
	var refused := [0]
	Markers.shot_fired.connect(func(user: String, _shot: Dictionary) -> void: accepted[user] = int(accepted.get(user, 0)) + 1)
	Markers.shot_refused.connect(func(_user: String, _seq: int, _reason: int) -> void: refused[0] += 1)
	await get_tree().create_timer(1.0).timeout
	_net_bytes()  # resets the counters
	var t_idle := Time.get_ticks_msec()
	await get_tree().create_timer(3.0).timeout
	var idle := _net_bytes() / ((Time.get_ticks_msec() - t_idle) / 1000.0)
	var before: Dictionary = Projectiles.stats.duplicate()
	_mark("shots_go", str(soak))
	var me := WorldSync.local_player()
	me.input.scripted = true
	var t_fire := Time.get_ticks_msec()
	me.input.fire = true
	await get_tree().create_timer(soak).timeout
	me.input.fire = false
	await get_tree().create_timer(0.5).timeout  # the clients' last requests and the last broadcasts
	var firing := _net_bytes() / ((Time.get_ticks_msec() - t_fire) / 1000.0)
	var sent := {}
	for key: String in Projectiles.stats:
		sent[key] = int(Projectiles.stats[key]) - int(before.get(key, 0))
	_mark("shots_stop")
	var total := 0
	for u: String in accepted:
		total += int(accepted[u])
	var ok: bool = refused[0] == 0 and accepted.size() == n + 1 and int(sent.records_sent) == total and int(Projectiles.stats.largest_packet) <= ShotCodec.RECORD_SIZE * ShotCodec.MAX_PER_PACKET
	var impaired := impairment_note() != ""
	var worst_share := 1.0
	for k in range(1, n + 1):
		var report: Dictionary = str_to_var(await _mark_wait("shots_%d" % k, 60))
		var expected := total - int(accepted.get(users[k - 1], 0))
		var share := float(report.received) / maxf(1.0, float(expected))
		worst_share = minf(worst_share, share)
		_log("client %d: fired %d, accepted %d, received %d of %d others' shots (%.1f %%), delivery delay mean %.0f ms max %.0f ms, speeds %s, sent %.1f kB/s, received %.1f kB/s" % [k,
			int(report.fired), int(accepted.get(users[k - 1], 0)), int(report.received), expected, share * 100.0, float(report.delay_mean),
			float(report.delay_max), str(report.speeds), float(report.up) / 1024.0, float(report.down) / 1024.0])
		ok = ok and int(report.received) <= expected and share >= (0.9 if impaired else 0.99) and report.speeds == [60.0] and int(report.unknown) == 0 \
			and int(report.bad) == 0
	_log("shot soak: %d players, %.1f s at 20/s: %d shots accepted (%d refused), broadcast %d records in %d packets (%d B, largest %d B), host sent %.1f kB/s idle -> %.1f kB/s firing, received %.1f -> %.1f kB/s, worst delivery %.1f %%" % [
		n + 1, soak, total, refused[0], int(sent.records_sent), int(sent.packets_sent), int(sent.bytes_sent), int(Projectiles.stats.largest_packet),
		idle.x / 1024.0, firing.x / 1024.0, idle.y / 1024.0, firing.y / 1024.0, worst_share * 100.0])
	if impaired:
		_log("impairment: %s" % impairment_note())
	_metric("shots end")
	_mark("shots_done")
	return await _step("shot broadcast complete and bounded", func() -> bool: return ok, 1)


func _client_shots() -> bool:
	var idx := _profile_index() - 1
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 90): return false
	_mark("id_%d" % idx, Session.local_user_id())
	Session.set_ready(true)
	if not await _step("match running", func() -> bool: return _stable_client(), 90): return false
	var received := [0]
	var delays: Array[float] = []
	var speeds := {}
	Projectiles.remote_shot.connect(func(_user: String, shot: Dictionary) -> void:
		received[0] += 1
		delays.append(Session.host_msec() - float(shot.stamp))
		speeds[snappedf((shot.velocity as Vector3).length(), 0.1)] = true)
	var soak := float(await _mark_wait("shots_go", 120))
	if not await _step("soak build replicated", func() -> bool: return is_equal_approx(WorldSync.local_player().loadout.fire_rate(), 20.0), 10): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	_net_bytes()
	var t_fire := Time.get_ticks_msec()
	var fired := Markers.local_fired
	me.input.fire = true
	await get_tree().create_timer(soak).timeout
	me.input.fire = false
	fired = Markers.local_fired - fired
	await _mark_wait("shots_stop", 60)
	await get_tree().create_timer(0.5).timeout
	var bytes := _net_bytes() / ((Time.get_ticks_msec() - t_fire) / 1000.0)
	var mean := 0.0
	for d in delays:
		mean += d
	mean /= maxf(1.0, delays.size())
	_mark("shots_%d" % idx, var_to_str({fired = fired, received = received[0], delay_mean = mean, delay_max = delays.max() if not delays.is_empty() else 0.0,
		speeds = speeds.keys(), unknown = int(Projectiles.stats.unknown_shooter), bad = int(Projectiles.stats.bad_packets), up = bytes.x, down = bytes.y}))
	await _mark_wait("shots_done", 120)
	return true


# --- PBZ-160: repeated cycles and endless regeneration (PERF-04) ------------------------------------

## PBZ-160: short real phases; ten maps a cycle.
const ENDURE_TIMINGS := {overview = 1.0, countdown = 0.5, round = 3.0, results = 0.8, shop = 0.5, maps = 10, arena = 30.0}
## PBZ-160: endless arenas loaded after the first one (the same arena each time).
const ENDURE_ENDLESS := 10
## PBZ-160: samples left out at the start of each segment (shared pools are made on first use).
const ENDURE_WARMUP := 2
## PBZ-160: samples compared at each end of a segment.
const ENDURE_WINDOW := 3
## PBZ-160: memory a segment may gain (MB): allocator noise and the samples this test keeps
## (about 1 kB each: container sizes are packed against one key list).
const ENDURE_MEM_ALLOWANCE_MB := 0.25

## PBZ-160: the container names, in the order of every sample's packed sizes.
var _endure_keys := PackedStringArray()
var _endure_index := {}


## PBZ-160: the arena of every map and every endless round: the full-feature arena (every feature
## forced on every peer, see the role setup), so samples compare like with like.
func _endure_arena() -> GenDescriptor:
	return ArenaGenerator.standard().generate(GenDescriptor.create(_full_seed(), 2)).descriptor


## PBZ-160: holds the trigger of this peer's character (scripted), or releases it.
func _endure_fire(on: bool) -> void:
	var me := WorldSync.local_player()
	if me != null:
		me.input.scripted = true
		me.input.fire = on


## PBZ-160: what this peer holds now. Engine counts; nodes outside the arena; Timer nodes; running
## tweens; signal connections on the autoloads and the scene tree; the size of every array,
## dictionary or packed array held by an autoload's script variables and by any class's static
## variables (stale state shows as one that keeps growing). With `census`, nodes by parent and class.
func _endure_sample(tag: String, segment: String, census := false) -> Dictionary:
	var world_nodes := 0
	if is_instance_valid(WorldSync.world):
		world_nodes = WorldSync.world.find_children("*", "", true, false).size() + 1
	var all := get_tree().root.find_children("*", "", true, false)
	var timers := 0
	var counts := {}
	for node in all:
		if node is Timer:
			timers += 1
		if census:
			var key := "%s/%s" % [node.get_parent().name, node.get_class()]
			counts[key] = int(counts.get(key, 0)) + 1
	var connections := 0
	var by_signal := {}
	for sig in get_tree().get_signal_list():
		var n := get_tree().get_signal_connection_list(StringName(sig.name)).size()
		connections += n
		if n > 0:
			by_signal["SceneTree.%s" % sig.name] = n
	var state := PackedInt32Array()
	state.resize(_endure_keys.size())
	state.fill(-1)
	for node in get_tree().root.get_children():
		if node == self or node == get_tree().current_scene:
			continue
		for sig in node.get_signal_list():
			var n := node.get_signal_connection_list(StringName(sig.name)).size()
			connections += n
			if n > 0:
				by_signal["%s.%s" % [node.name, sig.name]] = n
		if node.get_script() == null:
			continue
		for prop in node.get_property_list():
			if int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
				var n := _endure_size(node.get(prop.name))
				if n >= 0:
					state = _endure_put(state, "%s.%s" % [node.name, prop.name], n)
	for entry in ProjectSettings.get_global_class_list():
		var path := str(entry.path)
		if not path.begins_with("res://game/") and not path.begins_with("res://net/") and not path.begins_with("res://core/") \
				and not path.begins_with("res://ui/") and not path.begins_with("res://audio/"):
			continue
		var script := load(path) as Script
		if script == null:
			continue
		for prop in script.get_property_list():
			if int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
				var n := _endure_size(script.get(prop.name))
				if n >= 0:
					state = _endure_put(state, "%s::%s" % [entry["class"], prop.name], n)
	var m := _metric("endure %s" % tag)
	m.tag = tag
	m.segment = segment
	m.outside = int(m.nodes) - world_nodes
	m.timers = timers
	m.tweens = get_tree().get_processed_tweens().size()
	m.connections = connections
	m.state = state
	if census:
		m.census = counts
		m.signals = by_signal
	_log("ENDURE %s: outside the arena %d nodes, %d timers, %d tweens, %d connections, %d containers" % [tag, int(m.outside), timers,
		int(m.tweens), connections, state.size()])
	return m


## PBZ-160: `state` with the size `n` of container `key` (a new key extends the shared key list).
func _endure_put(state: PackedInt32Array, key: String, n: int) -> PackedInt32Array:
	var i := int(_endure_index.get(key, -1))
	if i < 0:
		i = _endure_keys.size()
		_endure_keys.append(key)
		_endure_index[key] = i
	if state.size() <= i:
		var old := state.size()
		state.resize(i + 1)
		for k in range(old, i + 1):
			state[k] = -1
	state[i] = n
	return state


static func _endure_size(value: Variant) -> int:
	match typeof(value):
		TYPE_ARRAY, TYPE_DICTIONARY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
				TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, \
				TYPE_PACKED_VECTOR4_ARRAY:
			return value.size()
	return -1


## PBZ-160: what kept growing in `segment` of `samples` (after ENDURE_WARMUP): each count compared
## between the first and the last ENDURE_WINDOW samples (growth = the smallest late value minus the
## largest early one) against `allowance`; every container that grew at ENDURE_WINDOW or more steps
## and ended above its early values (a one-time step, such as finalized cycle results, is not
## growth); the bounded logs against their caps. Returns the problems; logs the
## series.
func _endure_growth(who: String, samples: Array, keys: PackedStringArray, segment: String, allowance: Dictionary) -> PackedStringArray:
	var series: Array = samples.filter(func(m: Dictionary) -> bool: return str(m.segment) == segment)
	var problems := PackedStringArray()
	if series.size() < ENDURE_WARMUP + 2 * ENDURE_WINDOW:
		problems.append("%s %s: only %d samples" % [who, segment, series.size()])
		return problems
	series = series.slice(ENDURE_WARMUP)
	var lines := PackedStringArray()
	for key: String in ["nodes", "outside", "objects", "resources", "orphans", "timers", "tweens", "connections", "mem"]:
		var values: Array = series.map(func(m: Dictionary) -> float: return float(m[key]))
		var early: float = values.slice(0, ENDURE_WINDOW).max()
		var late: float = values.slice(values.size() - ENDURE_WINDOW).min()
		var growth := late - early
		lines.append("%s %s (growth %s)" % [key, str(values.map(func(v: float) -> String: return ("%.1f" % v) if key == "mem" else str(int(v)))),
			("%.1f" % growth) if key == "mem" else str(int(growth))])
		if allowance.has(key) and growth > float(allowance[key]):
			problems.append("%s %s: %s grew by %s (allowed %s)" % [who, segment, key, ("%.1f" % growth) if key == "mem" else str(int(growth)), str(allowance[key])])
	var mem_gain := float(series[-1].mem) - float(series[0].mem)
	lines.append("memory %+.2f MB over %d samples" % [mem_gain, series.size()])
	if mem_gain > ENDURE_MEM_ALLOWANCE_MB:
		problems.append("%s %s: memory grew %.2f MB (allowed %.2f)" % [who, segment, mem_gain, ENDURE_MEM_ALLOWANCE_MB])
	# Bounded logs by design: they grow with every map or message up to their cap.
	var caps := {"AppLog::_history": AppLog.MAX_HISTORY, "Session.chat_history": Session.CHAT_HISTORY_LIMIT}
	for i in keys.size():
		var key := keys[i]
		var values: Array = series.map(func(m: Dictionary) -> int:
			var sizes: PackedInt32Array = m.state
			return (maxi(0, sizes[i]) if i < sizes.size() else 0))
		if caps.has(key):
			if values.max() > int(caps[key]):
				problems.append("%s %s: %s over its cap %d: %s" % [who, segment, key, int(caps[key]), str(values)])
			continue
		var rises := 0
		for j in range(1, values.size()):
			rises += 1 if values[j] > values[j - 1] else 0
		if rises >= ENDURE_WINDOW and int(values.slice(values.size() - ENDURE_WINDOW).min()) > int(values.slice(0, ENDURE_WINDOW).max()):
			problems.append("%s %s: %s kept growing %s" % [who, segment, key, str(values)])
	_log("endure %s %s: %s" % [who, segment, "; ".join(lines)])
	return problems


## PBZ-160 (PERF-04): ten maps, the host's continuation with ten more, the endless arena and ten
## endless arena changes, then the lobby and the main menu; the same full-feature arena every time,
## both players firing in every round. Both peers sample after every map and arena; the host checks
## both: no count grows across a cycle or the endless regenerations, no container keeps growing,
## and the main menu afterwards holds what it held before plus the pools made on first use.
func _host_endure() -> bool:
	var arena := _endure_arena()
	var options := MatchSetup.options.duplicate_options()
	if options.set_rotation([arena.to_bytes()] as Array[PackedByteArray]) != "": return false
	var maps := int(ENDURE_TIMINGS.maps)
	# After the autoloads' deferred connections (Combat, Projectiles, Markers connect a frame late).
	await get_tree().process_frame
	await get_tree().process_frame
	var samples: Array = [_endure_sample("menu before", "menu", true)]
	if not await _host_until_active(false, false, options): return false
	for k in range(1, 2 * maps + 1):
		if not await _step("endure: map %d live" % k, func() -> bool:
				return MatchArena.local_serial == k and MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.local_player() != null, 60): return false
		_endure_fire(true)
		if not await _step("endure: map %d results" % k, func() -> bool:
				return MatchPhases.phase() in [PhaseMachine.Phase.RESULTS, PhaseMachine.Phase.CYCLE_RESULTS], 30): return false
		_endure_fire(false)
		await get_tree().create_timer(0.3).timeout
		samples.append(_endure_sample("map %d" % k, "cycle"))
		if k == maps:
			if not await _step("endure: cycle 1 results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 20): return false
			if not await _step("endure: the host continues with another cycle", func() -> bool: return MatchPhases.host_continue() == "", 1): return false
	if not await _step("endure: cycle 2 results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 20): return false
	if not await _step("endure: the host opens the endless arena", func() -> bool: return MatchPhases.host_endless(arena) == "", 1): return false
	for e in ENDURE_ENDLESS + 1:
		var serial := 2 * maps + 1 + e
		if e > 0:
			await _mark_wait("endure_play_%d" % (serial - 1), 60)  # the client plays the current arena
			var answer := MatchPhases.host_endless_arena(arena)
			if answer != "":
				_log("STEP FAIL endure: endless arena %d refused: %s" % [serial, answer])
				return false
		if not await _step("endure: endless arena %d played" % serial, func() -> bool:
				return MatchArena.local_serial == serial and MatchPhases.phase() == PhaseMachine.Phase.ENDLESS and WorldSync.local_player() != null, 60): return false
		_endure_fire(true)
		await get_tree().create_timer(1.0).timeout
		_endure_fire(false)
		await get_tree().create_timer(0.3).timeout
		samples.append(_endure_sample("endless %d" % serial, "endless"))
	Session.return_to_lobby()
	if not await _step("endure: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 30): return false
	await get_tree().create_timer(1.0).timeout
	samples.append(_endure_sample("lobby", "lobby", true))
	var client_report: Variant = str_to_var(await _mark_wait("endure_client", 120))
	var client_samples: Variant = (client_report as Dictionary).get("samples") if client_report is Dictionary else null
	if not client_samples is Array:
		_log("STEP FAIL endure: no samples from the client")
		return false
	_mark("endure_done")
	if Session.end_session() != "": return false
	if not await _step("endure: back in the main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 30): return false
	await get_tree().create_timer(1.5).timeout
	samples.append(_endure_sample("menu after", "menu", true))
	var client_menu: Variant = str_to_var(await _mark_wait("endure_client_menu", 60))
	var problems := PackedStringArray()
	var allowance := {outside = 0, orphans = 0, timers = 0, tweens = 0, connections = 0}
	for pair: Array in [["host", samples, _endure_keys],
			["client", (client_samples as Array) + ([client_menu] if client_menu is Dictionary else []), PackedStringArray((client_report as Dictionary).get("keys", []))]]:
		var who: String = pair[0]
		var list: Array = pair[1]
		var keys: PackedStringArray = pair[2]
		problems.append_array(_endure_growth(who, list, keys, "cycle", allowance))
		problems.append_array(_endure_growth(who, list, keys, "endless", allowance))
		var menus: Array = list.filter(func(m: Dictionary) -> bool: return str(m.segment) == "menu")
		if menus.size() == 2:
			var before: Dictionary = menus[0]
			var after: Dictionary = menus[1]
			var added := _census_change(before.census, after.census)
			_log("endure %s menu: nodes %d -> %d, objects %d -> %d, resources %d -> %d, orphans %d -> %d, connections %d -> %d, memory %.1f -> %.1f MB; nodes added %s; connections changed %s" % [who,
				int(before.nodes), int(after.nodes), int(before.objects), int(after.objects), int(before.resources), int(after.resources),
				int(before.orphans), int(after.orphans), int(before.connections), int(after.connections), float(before.mem), float(after.mem), added,
				_census_change(before.signals, after.signals)])
			if int(after.orphans) > int(before.orphans):
				problems.append("%s menu: orphans %d -> %d" % [who, int(before.orphans), int(after.orphans)])
			if int(after.connections) != int(before.connections):
				problems.append("%s menu: connections %d -> %d" % [who, int(before.connections), int(after.connections)])
			if not (added.is_empty() or added == {"Audio/AudioStreamPlayer3D": Audio.POOL_SIZE}):
				problems.append("%s menu: nodes left besides the positional voice pool: %s" % [who, added])
		else:
			problems.append("%s: %d main-menu samples" % [who, menus.size()])
	for p in problems:
		_log("endure problem: %s" % p)
	return await _step("endure: no count grew across two cycles and the endless regenerations, no container kept growing, no orphan left (%d problems)" % problems.size(),
			func() -> bool: return problems.is_empty(), 1)


func _client_endure() -> bool:
	var maps := int(ENDURE_TIMINGS.maps)
	await get_tree().process_frame
	await get_tree().process_frame
	var samples: Array = [_endure_sample("menu before", "menu", true)]
	if not await _client_until_active(false, false): return false
	for k in range(1, 2 * maps + 1):
		if not await _step("endure: map %d live" % k, func() -> bool:
				return MatchArena.local_serial == k and MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.local_player() != null, 60): return false
		_endure_fire(true)
		if not await _step("endure: map %d results" % k, func() -> bool:
				return MatchPhases.phase() in [PhaseMachine.Phase.RESULTS, PhaseMachine.Phase.CYCLE_RESULTS], 30): return false
		_endure_fire(false)
		await get_tree().create_timer(0.3).timeout
		samples.append(_endure_sample("map %d" % k, "cycle"))
	for e in ENDURE_ENDLESS + 1:
		var serial := 2 * maps + 1 + e
		if not await _step("endure: endless arena %d played" % serial, func() -> bool:
				return MatchArena.local_serial == serial and MatchPhases.phase() == PhaseMachine.Phase.ENDLESS and WorldSync.local_player() != null, 90): return false
		_endure_fire(true)
		await get_tree().create_timer(1.0).timeout
		_endure_fire(false)
		await get_tree().create_timer(0.3).timeout
		samples.append(_endure_sample("endless %d" % serial, "endless"))
		_mark("endure_play_%d" % serial)
	if not await _step("endure: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	await get_tree().create_timer(1.0).timeout
	samples.append(_endure_sample("lobby", "lobby", true))
	_mark("endure_client", var_to_str({keys = _endure_keys, samples = samples}))
	await _mark_wait("endure_done", 60)
	if not await _step("endure: back in the main menu", func() -> bool: return Session.state in [Session.State.MAIN_MENU, Session.State.FAILED], 60): return false
	Session.acknowledge_failure()
	await get_tree().create_timer(1.5).timeout
	_mark("endure_client_menu", var_to_str(_endure_sample("menu after", "menu", true)))
	return true


# --- PBZ-161: extreme force, speed and gravity across the network (PERF-05, MOV-12) ---------------

## PBZ-161: impulses the host sends to the client in one frame (more than MAX_PENDING_IMPULSES).
const EXTREME_FLOOD := 100
## PBZ-161: the client's place on the bunny-hop lane before each phase, and the host's, 35 m west.
const EXTREME_CLIENT_POS := Vector3(5, 0, 36)
const EXTREME_HOST_POS := Vector3(-30, 0, 36)
## PBZ-161: the phases run at each arena gravity, in order (the client reports its position after each).
const EXTREME_PHASES := ["flood", "launch", "wall", "force", "resist", "walk"]


## PBZ-161: this peer's arena gravity multiplier for every character and paintball (fixture: in a
## match it is the generated arena's, the same on every peer).
func _extreme_gravity(g: float) -> void:
	WorldSync.world.gravity_multiplier = g
	for user: String in WorldSync.players:
		(WorldSync.players[user] as PlayerCharacter).refresh_movement_stats(Builds.levels_of(user), WorldSync.world.gravity_multiplier_value())


## PBZ-161 (PERF-05, MOV-12): at the highest and the lowest arena gravity of the table the host
## drives the client to the limits, from rest on the bunny-hop lane each time:
## - flood: 100 impulses in one frame, ±60 m/s in pairs on two axes (every tenth requested at 10^9
##   m/s and limited), then nonfinite ones (refused);
## - launch: 120 m/s up (the client limits it to the 100 m/s envelope), a second later 180 m/s down;
## - wall: 120 m/s east into the perimeter wall;
## - force: a real shot at the largest storable Knockback level against Resistance 0;
## - resist: a real shot against the largest storable Resistance level (a negligible push);
## - walk: the client walks east at the largest storable Movement speed level.
## Pass: every change sent finite and within max_impact_delta_v, the pending list at the cap and
## never above it, the host's rise envelope within the safety envelope after the flood; after each
## phase the client at rest inside the arena, its own position and the host's view equal (10 cm),
## never eliminated, no correction; the client applied exactly what the host sent and every velocity
## it simulated stayed finite and within max_safe_speed.
func _host_extreme() -> bool:
	if not await _host_until_active(): return false
	var b := Balance.active()
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	var sent: Array = []  # every velocity change sent to the client, in order
	var knocks: Array = []
	var hits := {count = 0}
	Combat.knocked.connect(func(attacker: String, target: String, dv: Vector3) -> void:
		if attacker == mine and target == client:
			knocks.append(dv)
			sent.append(dv))
	Projectiles.flight_ended.connect(func(user: String, _seq: int, result: Dictionary) -> void:
		if user == mine and str(result.get("target", "")) == client:
			hits.count = int(hits.count) + 1)
	var watch := {respawning = false, finite = true, top = 0.0}
	var watcher := func() -> void:
		watch.respawning = bool(watch.respawning) or Respawns.is_respawning(client)
		watch.finite = bool(watch.finite) and proxy.global_position.is_finite()
		watch.top = maxf(float(watch.top), proxy.global_position.y)
	get_tree().physics_frame.connect(watcher)
	var corrections := int(WorldSync.stats.corrections)
	var clamps := int(WorldSync.stats.impulse_clamps)
	var knock_clamps := int(Combat.stats.knockback_clamps)
	var g_low := b.gravity_multipliers[0]
	var g_high := b.gravity_multipliers[0]
	for m in b.gravity_multipliers:
		g_low = minf(g_low, m)
		g_high = maxf(g_high, m)
	var pending_peak := 0
	var vcap_peak := 0.0
	var ok := true
	for gi in 2:
		var g: float = [g_high, g_low][gi]
		_extreme_gravity(g)
		_mark("extreme_g%d" % gi, str(g))
		await _mark_wait("extreme_g%d_set" % gi, 30)
		for phase: String in EXTREME_PHASES:
			var tag := "%d_%s" % [gi, phase]
			var label := "extreme x%s %s" % [g, phase]
			Combat.chains.interrupt(mine)  # fixture: the five-hit rule must not eliminate the target here
			var host_levels := HITS_LEVELS.duplicate()
			if phase == "force":
				host_levels[BalanceIds.Upgrade.KNOCKBACK] = Builds.MAX_STORED_LEVEL
			Builds.set_levels(mine, host_levels)
			var client_levels := {}
			if phase == "resist":
				client_levels[BalanceIds.Upgrade.RESISTANCE] = Builds.MAX_STORED_LEVEL
			elif phase == "walk":
				client_levels[BalanceIds.Upgrade.MOVE_SPEED] = Builds.MAX_STORED_LEVEL
			Builds.set_levels(client, client_levels)
			Markers.host_refill(mine)
			WorldSync.teleport_player(mine, EXTREME_HOST_POS, -PI / 2.0)
			WorldSync.teleport_player(client, EXTREME_CLIENT_POS, -PI / 2.0 if phase == "walk" else PI / 2.0)
			if not await _step("%s: client at rest on the lane" % label, func() -> bool:
					return proxy.global_position.distance_to(EXTREME_CLIENT_POS) < 0.1 and proxy.velocity.length() < 0.05, 5): return false
			await get_tree().create_timer(0.3).timeout  # the new builds reach the client
			match phase:
				"flood":
					for i in EXTREME_FLOOD:
						var axis := Vector3.RIGHT if (i / 2) % 2 == 0 else Vector3.UP
						var size := 1.0e9 if i % 10 == 9 else b.max_impact_delta_v
						var dv := WorldSync.apply_impulse(client, axis * size * (1.0 if i % 2 == 0 else -1.0))
						if dv != Vector3.ZERO:
							sent.append(dv)
						pending_peak = maxi(pending_peak, (WorldSync._records[client].impulses as Array).size())
					var refused := WorldSync.apply_impulse(client, Vector3(NAN, 0, 0)) == Vector3.ZERO \
						and WorldSync.apply_impulse(client, Vector3(0, INF, 0)) == Vector3.ZERO
					ok = await _step("%s: nonfinite impulses refused" % label, func() -> bool: return refused, 1) and ok
					if not await _step("%s: every impulse acknowledged" % label, func() -> bool:
							return (WorldSync._records[client].impulses as Array).is_empty(), 5): return false
					vcap_peak = maxf(vcap_peak, float(WorldSync._records[client].get("vcap", 0.0)))
				"launch":
					for i in 2:
						sent.append(WorldSync.apply_impulse(client, Vector3(0, b.max_impact_delta_v, 0)))
					await get_tree().create_timer(1.0).timeout
					for i in 3:
						sent.append(WorldSync.apply_impulse(client, Vector3(0, -b.max_impact_delta_v, 0)))
				"wall":
					for i in 2:
						sent.append(WorldSync.apply_impulse(client, Vector3(b.max_impact_delta_v, 0, 0)))
				"force", "resist":
					var before_hits := int(hits.count)
					var before_knocks := knocks.size()
					var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO))
					if not await _step("%s: the shot hit the client" % label, func() -> bool: return seq >= 0 and int(hits.count) > before_hits, 4): return false
					await get_tree().create_timer(0.2).timeout
					if phase == "force":
						var dv: Vector3 = knocks[-1] if knocks.size() > before_knocks else Vector3.ZERO
						_log("%s: pushed %s (%.3f m/s)" % [label, str(dv), dv.length()])
						ok = await _step("%s: the impact limited to max_impact_delta_v" % label, func() -> bool:
								return knocks.size() == before_knocks + 1 and dv.is_finite() and absf(dv.length() - b.max_impact_delta_v) < 0.001, 1) and ok
					else:
						var raw := b.impact_delta_v(0, Builds.MAX_STORED_LEVEL)
						_log("%s: impact %s m/s, nothing sent" % [label, str(raw)])
						ok = await _step("%s: a negligible push, positive, never sent" % label, func() -> bool:
								return knocks.size() == before_knocks and raw > 0.0 and is_finite(raw), 1) and ok
				"walk":
					_mark("extreme_walk_%d" % gi)
					await _mark_wait("extreme_walked_%d" % gi, 30)
			if not await _step("%s: the client comes to rest on the floor" % label, func() -> bool:
					return proxy.velocity.length() < 0.05 and absf(proxy.global_position.y) < 0.3, 20): return false
			await get_tree().create_timer(0.5).timeout
			_mark("extreme_where_%s" % tag)
			var where := (await _mark_wait("extreme_here_%s" % tag, 30)).split(",")
			var own := Vector3(float(where[0]), float(where[1]), float(where[2])) if where.size() == 3 else Vector3.INF
			_log("%s: client at %s by its own simulation, %s in the host's view; highest %.1f m so far" % [label, str(own), str(proxy.global_position), float(watch.top)])
			ok = await _step("%s: the client's own position and the host's view agree, inside the arena" % label, func() -> bool:
					return own.distance_to(proxy.global_position) < 0.1 and WorldSync.world.classify(own) == MatchWorld.Zone.INSIDE, 1) and ok
	get_tree().physics_frame.disconnect(watcher)
	_mark("extreme_done")
	var report: Variant = str_to_var(await _mark_wait("extreme_report", 30))
	if not report is Dictionary:
		return await _step("extreme: the client's report", func() -> bool: return false, 1)
	var applied: PackedStringArray = (report as Dictionary).get("applied", PackedStringArray())
	# An impulse the envelope limited changes the velocity less than it asked (the change applied is
	# reported); every other one exactly as sent.
	var applied_ok := applied.size() == sent.size()
	var sent_ok := true
	var limited := 0
	for i in sent.size():
		var dv: Vector3 = sent[i]
		sent_ok = sent_ok and dv.is_finite() and dv.length() <= b.max_impact_delta_v + 0.001 and dv != Vector3.ZERO
		if i < applied.size():
			var parts := applied[i].split(",")
			var got := Vector3(float(parts[0]), float(parts[1]), float(parts[2])) if parts.size() == 4 else Vector3.INF
			var was_limited := parts.size() == 4 and parts[3] == "1"
			limited += 1 if was_limited else 0
			var same := got.distance_to(dv) < 0.001 if not was_limited else (got.is_finite() and got.length() <= dv.length() + 0.001)
			if not same:
				_log("extreme: change %d sent %s, applied %s" % [i, str(dv), applied[i]])
			applied_ok = applied_ok and same
	_log("extreme: sent %d changes, client applied %d (%d limited by the envelope); pending peak %d (cap %d); rise envelope after the floods %.2f m/s (limit %.2f); impulse clamps +%d, knockback clamps +%d; client report %s; corrections %d -> %d; highest %.1f m"
		% [sent.size(), applied.size(), limited, pending_peak, WorldSync.MAX_PENDING_IMPULSES, vcap_peak, WorldSync.rise_limit(), int(WorldSync.stats.impulse_clamps) - clamps,
		int(Combat.stats.knockback_clamps) - knock_clamps, str({top = report.get("top"), high = report.get("high"), nonfinite = report.get("nonfinite"), clamps = report.get("clamps")}),
		corrections, int(WorldSync.stats.corrections), float(watch.top)])
	ok = await _step("extreme: every change finite and within max_impact_delta_v; the client applied exactly them", func() -> bool:
			return sent_ok and applied_ok, 1) and ok
	ok = await _step("extreme: the pending list reached its cap and never more; the rise envelope within the safety envelope", func() -> bool:
			return pending_peak == WorldSync.MAX_PENDING_IMPULSES and vcap_peak <= WorldSync.rise_limit() + 0.001, 1) and ok
	ok = await _step("extreme: the requested 10^9 m/s impulses limited (20) and both extreme Knockback hits clamped", func() -> bool:
			return int(WorldSync.stats.impulse_clamps) - clamps == 20 and int(Combat.stats.knockback_clamps) - knock_clamps >= 2, 1) and ok
	ok = await _step("extreme: the client's simulation finite and within max_safe_speed; never eliminated; no correction", func() -> bool:
			return (int(report.get("nonfinite", 1)) == 0 and float(report.get("top", INF)) <= b.max_safe_speed + 0.001 and bool(watch.finite)
				and not bool(watch.respawning) and int(WorldSync.stats.corrections) == corrections), 1) and ok
	return ok


func _client_extreme() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var applied := PackedStringArray()  # the change each impulse made and whether the envelope limited it
	me.impulsed.connect(func(dv: Vector3, clamped: bool) -> void: applied.append("%.5f,%.5f,%.5f,%d" % [dv.x, dv.y, dv.z, int(clamped)]))
	var watch := {top = 0.0, high = 0.0, nonfinite = 0}
	var watcher := func() -> void:
		watch.top = maxf(float(watch.top), me.velocity.length())
		watch.high = maxf(float(watch.high), me.global_position.y)
		if not (me.velocity.is_finite() and me.global_position.is_finite()):
			watch.nonfinite = int(watch.nonfinite) + 1
	get_tree().physics_frame.connect(watcher)
	var clamps := me.safety_clamps
	for gi in 2:
		var g := float(await _mark_wait("extreme_g%d" % gi, 120))
		_extreme_gravity(g)
		_mark("extreme_g%d_set" % gi)
		for phase: String in EXTREME_PHASES:
			if phase == "walk":
				await _mark_wait("extreme_walk_%d" % gi, 120)
				me.input.move = Vector2(0, 1)
				await get_tree().create_timer(0.3).timeout
				me.input.move = Vector2.ZERO
				_mark("extreme_walked_%d" % gi)
			await _mark_wait("extreme_where_%d_%s" % [gi, phase], 120)
			var at := me.global_position
			_mark("extreme_here_%d_%s" % [gi, phase], "%.4f,%.4f,%.4f" % [at.x, at.y, at.z])
	await _mark_wait("extreme_done", 120)
	await get_tree().create_timer(0.5).timeout
	get_tree().physics_frame.disconnect(watcher)
	_mark("extreme_report", var_to_str({applied = applied, top = watch.top, high = watch.high, nonfinite = watch.nonfinite,
		clamps = me.safety_clamps - clamps}))
	return true


# --- PBZ-158: maximum fire-rate load (PERF-01, EQ-12, GEN-16) --------------------------------------

## PBZ-158: a long round on a generated portal-heavy arena (portals forced on every peer, so their
## generation profiles agree), with the real respawn and protection times.
const LOAD_TIMINGS := {overview = 2.0, countdown = 1.0, round = 600.0, results = 60.0, shop = 60.0, maps = 3, arena = 90.0}
## PBZ-158: two bursts of one 200 hopper each at 20 shots/s (SHOT_SOAK_LEVELS), everyone refilled by
## the host between them.
const LOAD_BURSTS := 2
const LOAD_BURST_SEC := 9.5
## PBZ-158: splats fade out by decal_fade_end_seconds (60 s): checked this long after the last flight.
const LOAD_FADE_WAIT_SEC := 62.0
## PBZ-158: nodes a load may leave behind for good, besides the positional voice pool (Audio.POOL_SIZE)
## and one paint container per character (CharacterPaint), all made on first use: a streak's aura,
## portal views and non-positional voices (the census in the log names them). A leak of one node per
## shot, hit or elimination exceeds the total.
const LOAD_NODE_ALLOWANCE := 16
## PBZ-158: each shooter's aim changes every LOAD_AIM_SEC: a portal opening, another player's chest,
## then a sweep (in turn, each shooter starting on its own portal and player).
const LOAD_AIM_SEC := 1.2

## PBZ-158: this process's frame durations (ms), physics ticks and recorded wall time while
## recording, and the peaks seen meanwhile (host flights in flight, balls drawn here).
var _load_frames := PackedFloat64Array()
var _load_ticks := 0
var _load_wall_usec := 0
var _load_last_usec := 0
var _load_recording := false
var _load_peak := {flights = 0, balls = 0}
var _load_portal_flights := {}  # host: flights (instance ids) seen after a portal pass
## PBZ-158: the engine's own time per frame while recording (seconds summed, worst frame).
var _load_cost := {physics = 0.0, process = 0.0, physics_max = 0.0, process_max = 0.0}


## PBZ-158 (PERF-01, EQ-12, GEN-16): maximum fire-rate load. N clients (`--e2e-clients=N`, seven for
## eight players) and the host hold fire at 20 shots/s with the extreme-range barrel on a generated
## portal-heavy arena, in two bursts of one 200 hopper (the host refills everyone between them),
## aiming in turn at portal openings, at other players (ballistic aim) and sweeping, so balls land
## on the scenery, pass portals, leave the arena, expire and hit players; eliminations, respawns and
## protection run as in play. Every process measures its frame durations, physics ticks, engine
## physics and process time, the projectile steps (Projectiles.timing), memory and nodes while
## firing. The host checks: no shot refused except a shooter's shots after its own elimination
## (RESPAWNING: it learns one round trip later), every accepted shot resolved exactly once, no
## flight or ledger overflow, flights in flight within MAX_FLIGHTS, the splat pool within its
## budget (full and recycling when more balls landed), character splats within MAX_SPLATS; every
## client's shots all judged with one result per accepted shot, its drawn balls within
## PaintballView.MAX_BALLS and splats within budget; then, LOAD_FADE_WAIT_SEC after the last
## flight, no splat left on any peer, no new orphan, and nodes back within the voice pool, one paint
## container per character and LOAD_NODE_ALLOWANCE of the idle count (census logged). Run with
## E2E_MAX_FPS=60. Times are this PC's, eight headless processes on one machine: a synthetic load,
## not eight players' computers.
func _host_load() -> bool:
	_clear_marks()
	var n := int(_args.get("--e2e-clients", "7"))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E load", public = false, capacity = mini(n + 1, 8)})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_write_code()
	if not await _step("%d clients joined" % n, func() -> bool: return Session.roster.size() == n + 1, 180): return false
	Session.set_ready(true)
	if not await _group_start(n + 1): return false
	if not await _step("combat on a generated arena with portals", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.world is GeneratedArena
				and (WorldSync.world as GeneratedArena).portal_network().size() >= 2), 90): return false
	var arena := WorldSync.world as GeneratedArena
	_log("arena: %s · %d portals" % [arena.generation_summary, arena.portal_network().size()])
	var users: Array[String] = []
	users.assign(WorldSync.players.keys())
	for u in users:
		Builds.set_levels(u, SHOT_SOAK_LEVELS)
		Markers.host_refill(u)
	if not await _step("builds applied on the host", func() -> bool:
			return WorldSync.players.values().all(func(p: PlayerCharacter) -> bool: return is_equal_approx(p.loadout.fire_rate(), 20.0)), 5): return false
	_mark("load_ready")
	for k in range(1, n + 1):
		if (await _mark_wait("load_ready_%d" % k, 60)) == "null": return false
	var accepted := {}
	var refused := {}  # user -> refused shots
	var resolved := {}  # "user/seq" -> results
	var reasons := {}  # refusal text -> count
	var unexpected := [0]  # refusals other than RESPAWNING
	var eliminations := [0]
	var kinds := {}
	Markers.shot_fired.connect(func(user: String, _shot: Dictionary) -> void: accepted[user] = int(accepted.get(user, 0)) + 1)
	# A shooter eliminated while holding fire learns it one round trip later: the shots it fired
	# meanwhile are refused as RESPAWNING (expected); any other refusal fails the load.
	Markers.shot_refused.connect(func(user: String, _seq: int, reason: int) -> void:
		refused[user] = int(refused.get(user, 0)) + 1
		var text := ShotClock.refusal_text(reason)
		reasons[text] = int(reasons.get(text, 0)) + 1
		if reason != ShotClock.Refusal.RESPAWNING:
			unexpected[0] += 1)
	Combat.eliminated.connect(func(_victim: String, _attacker: String, _cause: StringName, _event: int) -> void: eliminations[0] += 1)
	var from_report := Markers.origin_from_report
	Projectiles.shot_resolved.connect(func(user: String, seq: int, result: Dictionary) -> void:
		var key := "%s/%d" % [user, seq]
		resolved[key] = int(resolved.get(key, 0)) + 1
		var kind := ProjectileFlight.KIND_NAMES[int(result.kind)] if int(result.kind) < ProjectileFlight.KIND_NAMES.size() else "?"
		if bool(result.get("forced", false)):
			kind = "forced"
		elif bool(result.get("muzzle", false)):
			kind = "muzzle"
		kinds[kind] = int(kinds.get(kind, 0)) + 1)
	Projectiles.view()  # the paintball view and splat pool are made on first use: before the idle baseline
	var marks := Projectiles.marks()
	if not await _step("splat pool ready", func() -> bool: return marks != null, 1): return false
	var added_before := marks.added
	var before: Dictionary = Projectiles.stats.duplicate()
	# Idle baseline: everyone standing, nobody firing.
	await get_tree().create_timer(1.0).timeout
	var idle_metric := _metric("load idle")
	var idle_census := _node_census()
	_net_bytes()
	var t_idle := Time.get_ticks_msec()
	_load_record(true)
	await get_tree().create_timer(3.0).timeout
	_load_record(false)
	var idle_net := _net_bytes() / ((Time.get_ticks_msec() - t_idle) / 1000.0)
	var idle_frames := _load_stats(_load_frames)
	var idle_ticks := _load_ticks / maxf(0.001, _load_wall_usec / 1.0e6)
	var idle_cost := _load_cost_text(_load_cost, idle_frames)
	_load_frames.clear()
	_load_ticks = 0
	_load_wall_usec = 0
	_load_cost = {physics = 0.0, process = 0.0, physics_max = 0.0, process_max = 0.0}
	var timing_before: Dictionary = Projectiles.timing.duplicate()
	var fire_before := Vector2i(Markers.fire_usec, Markers.fire_requests)
	# Firing: two bursts, everyone refilled between them, until every ball has ended.
	var yaw := WorldSync.local_player().rotation.y
	var peak_mem := float(idle_metric.mem)
	var t_fire := Time.get_ticks_msec()
	_load_record(true)
	for burst in LOAD_BURSTS:
		if burst > 0:
			for u in users:
				Markers.host_refill(u)
			await get_tree().create_timer(1.0).timeout
		_mark("load_go_%d" % burst)
		await _load_burst(yaw, 0, LOAD_BURST_SEC)
		peak_mem = maxf(peak_mem, float(_metric("load burst %d" % burst).mem))
		for k in range(1, n + 1):
			if (await _mark_wait("load_stopped_%d_%d" % [burst, k], 30)) == "null": return false
	if not await _step("every flight ended", func() -> bool: return Projectiles._flights.is_empty(), 15): return false
	_load_record(false)
	var fire_net := _net_bytes() / ((Time.get_ticks_msec() - t_fire) / 1000.0)
	var frames := _load_stats(_load_frames)
	var ticks := _load_ticks / maxf(0.001, _load_wall_usec / 1.0e6)
	var ended_metric := _metric("load flights ended")
	_log("load host cost: idle %s · firing %s; %s" % [idle_cost, _load_cost_text(_load_cost, frames),
		_load_timing_text(timing_before, fire_before)])
	var sent := {}
	for key: String in Projectiles.stats:
		sent[key] = int(Projectiles.stats[key]) - int(before.get(key, 0))
	var total := 0
	for u: String in accepted:
		total += int(accepted[u])
	var duplicated := resolved.values().filter(func(c: int) -> bool: return c > 1).size()
	var splat_counts := _character_splats()
	var landed := marks.added - added_before
	_log("load: %d players, %d bursts of %.1f s at 20/s: %d shots accepted %s, refused %s with %d eliminations, %d accepted from the owner's latest state; results %d (%d duplicated) %s; flights started %d, in flight at most %d (limit %d), %d through portals, overflow %d, ledger overflow %d" % [
		n + 1, LOAD_BURSTS, LOAD_BURST_SEC, total, str(accepted.values()), str(reasons), eliminations[0], Markers.origin_from_report - from_report, resolved.size(),
		duplicated, str(kinds), int(sent.flights_started), int(_load_peak.flights), Projectiles.MAX_FLIGHTS, _load_portal_flights.size(), int(sent.flights_overflow),
		int(sent.ledger_overflow)])
	_log("load host: frames idle %s · firing %s; physics %.1f ticks/s idle, %.1f firing; memory %.1f MB idle, %.1f MB peak, %.1f MB after; nodes %d idle, %d after; sent %.1f kB/s idle, %.1f kB/s firing; received %.1f -> %.1f kB/s; shot records %d in %d packets (largest %d B), results %d in %d packets" % [
		_load_text(idle_frames), _load_text(frames), idle_ticks, ticks, float(idle_metric.mem), peak_mem, float(ended_metric.mem), int(idle_metric.nodes),
		int(ended_metric.nodes), idle_net.x / 1024.0, fire_net.x / 1024.0, idle_net.y / 1024.0, fire_net.y / 1024.0, int(sent.records_sent), int(sent.packets_sent),
		int(Projectiles.stats.largest_packet), int(sent.results_sent), int(sent.result_packets)])
	_log("load splats (host): %d balls landed on scenery, %d drawn (budget %d); character splats %d, at most %d on one (limit %d); balls drawn at most %d (limit %d)" % [
		landed, marks.active(), marks.budget, splat_counts.x, splat_counts.y, CharacterPaint.MAX_SPLATS, int(_load_peak.balls), PaintballView.MAX_BALLS])
	var ok: bool = int(unexpected[0]) == 0 and accepted.size() == n + 1 and resolved.size() == total and duplicated == 0 \
		and int(sent.flights_overflow) == 0 and int(sent.ledger_overflow) == 0 and int(_load_peak.flights) <= Projectiles.MAX_FLIGHTS \
		and marks.active() <= marks.budget and (landed <= marks.budget or marks.active() == marks.budget) and splat_counts.y <= CharacterPaint.MAX_SPLATS
	if not await _step("host: no shot refused but after an elimination; every accepted shot resolved once; flights, ledger and pools bounded", func() -> bool: return ok, 1): return false
	_mark("load_report")
	for k in range(1, n + 1):
		var got: Variant = str_to_var(await _mark_wait("load_%d" % k, 60))
		if not got is Dictionary: return false
		var report: Dictionary = got
		var user := str(report.user)
		_log("load client %d: fired %d, accepted %d, own results %d (%d duplicated), refused %d; frames %s; physics %.1f ticks/s; balls drawn at most %d; splats %d drawn (%d landed, budget %d); memory %.1f -> %.1f MB; unknown shooters %d, bad packets %d" % [
			k, int(report.fired), int(accepted.get(user, 0)), int(report.own), int(report.dup), int(report.refused), _load_text(report.frames), float(report.ticks),
			int(report.balls), int(report.splats), int(report.added), int(report.budget), float(report.mem_idle), float(report.mem), int(report.unknown), int(report.bad)])
		_log("load client %d cost: %s; %s" % [k, str(report.cost), str(report.timing)])
		var client_ok := int(report.fired) == int(accepted.get(user, 0)) + int(refused.get(user, 0)) and int(report.own) == int(accepted.get(user, 0)) \
			and int(report.dup) == 0 and int(report.refused) == int(refused.get(user, 0)) and int(report.balls) <= PaintballView.MAX_BALLS and int(report.splats) <= int(report.budget) and int(report.unknown) == 0 \
			and int(report.bad) == 0
		if not await _step("client %d: every own shot judged, one result per accepted shot; balls and splats bounded" % k, func() -> bool: return client_ok, 1): return false
	# GEN-16: every splat faded out; nothing left behind.
	_mark("load_fade")
	await get_tree().create_timer(LOAD_FADE_WAIT_SEC).timeout
	var faded := _metric("load faded")
	var faded_splats := _character_splats()
	_log("load faded (host): %d splats drawn, %d character splats; nodes %d (idle %d), orphans %d (idle %d); nodes added %s" % [marks.active(), faded_splats.x,
		int(faded.nodes), int(idle_metric.nodes), int(faded.orphans), int(idle_metric.orphans), str(_census_change(idle_census, _node_census()))])
	var allowance := Audio.POOL_SIZE + n + 1 + LOAD_NODE_ALLOWANCE
	var fade_ok := marks.active() == 0 and faded_splats.x == 0 and int(faded.nodes) - int(idle_metric.nodes) <= allowance \
		and int(faded.orphans) <= int(idle_metric.orphans)
	for k in range(1, n + 1):
		var got: Variant = str_to_var(await _mark_wait("load_faded_%d" % k, 60))
		if not got is Dictionary: return false
		var report: Dictionary = got
		_log("load faded (client %d): %d splats drawn, %d character splats; nodes %+d, orphans %+d; nodes added %s" % [k, int(report.splats), int(report.characters),
			int(report.nodes), int(report.orphans), str(report.get("added", {}))])
		fade_ok = fade_ok and int(report.splats) == 0 and int(report.characters) == 0 and int(report.nodes) <= allowance and int(report.orphans) <= 0
	if not await _step("every splat faded on every peer; no new orphan; nodes left within %d (pools made on first use)" % allowance,
			func() -> bool: return fade_ok, 1): return false
	_mark("load_done")
	if not await _step("clients left", func() -> bool: return Session.roster.size() == 1, 60): return false
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_load() -> bool:
	var idx := _profile_index() - 1
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 90): return false
	Session.set_ready(true)
	if not await _step("match running", func() -> bool: return _stable_client(), 180): return false
	var mine := Session.local_user_id()
	var own := {}  # seq (16 bits) -> results of this peer's own shots
	Projectiles.shot_result.connect(func(user: String, seq: int, _result: Dictionary) -> void:
		if user == mine:
			own[seq] = int(own.get(seq, 0)) + 1)
	var refused := [0]
	Markers.local_refused.connect(func(_seq: int, _reason: int) -> void: refused[0] += 1)
	if (await _mark_wait("load_ready", 180)) == "null": return false
	if not await _step("load build replicated", func() -> bool:
			return WorldSync.local_player() != null and is_equal_approx(WorldSync.local_player().loadout.fire_rate(), 20.0), 15): return false
	var yaw := WorldSync.local_player().rotation.y
	Projectiles.view()  # made on first use: before the idle baseline
	var marks := Projectiles.marks()
	if not await _step("splat pool ready", func() -> bool: return marks != null, 1): return false
	_mark("load_ready_%d" % idx)
	var idle_metric := _metric("load idle")
	var idle_census := _node_census()
	var fired_before := Markers.local_fired
	var timing_before: Dictionary = Projectiles.timing.duplicate()
	for burst in LOAD_BURSTS:
		if (await _mark_wait("load_go_%d" % burst, 60)) == "null": return false
		if burst == 0:
			_load_record(true)
		await _load_burst(yaw, idx, LOAD_BURST_SEC)
		_mark("load_stopped_%d_%d" % [burst, idx])
	var fired := Markers.local_fired - fired_before
	if (await _mark_wait("load_report", 90)) == "null": return false
	_load_record(false)
	var after := _metric("load flights ended")
	_mark("load_%d" % idx, var_to_str({user = mine, fired = fired, own = own.size(), dup = own.values().filter(func(c: int) -> bool: return c > 1).size(),
		refused = refused[0], frames = _load_stats(_load_frames), ticks = _load_ticks / maxf(0.001, _load_wall_usec / 1.0e6), balls = int(_load_peak.balls),
		splats = marks.active(), added = marks.added, budget = marks.budget, mem_idle = float(idle_metric.mem), mem = float(after.mem),
		unknown = int(Projectiles.stats.unknown_shooter), bad = int(Projectiles.stats.bad_packets) + int(Projectiles.stats.bad_results),
		cost = _load_cost_text(_load_cost, _load_stats(_load_frames)), timing = _load_timing_text(timing_before, Vector2i.ZERO)}))
	if (await _mark_wait("load_fade", 120)) == "null": return false
	await get_tree().create_timer(LOAD_FADE_WAIT_SEC).timeout
	var faded := _metric("load faded")
	_mark("load_faded_%d" % idx, var_to_str({splats = marks.active(), characters = _character_splats().x, nodes = int(faded.nodes) - int(idle_metric.nodes),
		orphans = int(faded.orphans) - int(idle_metric.orphans), added = _census_change(idle_census, _node_census())}))
	if (await _mark_wait("load_done", 120)) == "null": return false
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


## PBZ-158: holds fire for `seconds`, aiming in turn (LOAD_AIM_SEC each) at a portal opening, at
## another player's chest (ballistic aim) and sweeping around `yaw`; shooter `idx` starts on its own
## portal and player. The local player is fetched every tick (it stays the same node through
## deaths, but this does not rely on it).
func _load_burst(yaw: float, idx: int, seconds: float) -> void:
	var phase := 0.9 * idx
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		var me := WorldSync.local_player()
		if me != null:
			var t := (Time.get_ticks_msec() - t0) / 1000.0
			me.input.scripted = true
			me.input.fire = true
			var target: Variant = _load_target(me, idx, int(t / LOAD_AIM_SEC))
			if target is Vector3:
				_aim_ballistic(me, target)
			else:
				me.rotation.y = yaw + deg_to_rad(60.0) * sin(t * 0.9 + phase)
				me.pitch = deg_to_rad(8.0 + 12.0 * sin(t * 1.7 + phase * 2.0))
		await get_tree().physics_frame
	var me := WorldSync.local_player()
	if me != null:
		me.input.fire = false


## PBZ-158: what shooter `idx` aims at in aiming period `cycle`: the middle of a portal opening, another
## player's chest, or null (sweep).
func _load_target(me: PlayerCharacter, idx: int, cycle: int) -> Variant:
	match cycle % 3:
		0:
			var net := (WorldSync.world as GeneratedArena).portal_network() if WorldSync.world is GeneratedArena else null
			if net != null and net.size() > 0:
				var i := (idx + cycle) % net.size()
				var size: Vector3 = net.records[i]["size"]
				return net.frames[i] * Vector3(0.0, size.y * 0.5, 0.0)
		1:
			var others: Array = WorldSync.players.values().filter(func(p: PlayerCharacter) -> bool: return p != me)
			if not others.is_empty():
				var other: PlayerCharacter = others[(idx + cycle) % others.size()]
				return other.global_position + Vector3(0.0, 1.2, 0.0)
	return null


## PBZ-158: the engine's time per frame while recording: physics and process (mean and worst, ms).
## The engine's TIME_PHYSICS_PROCESS and TIME_PROCESS monitors hold the worst frame of the last second
## (refreshed once a second), not each frame's time: sampled every frame, averaged and maximised.
static func _load_cost_text(cost: Dictionary, frames: Dictionary) -> String:
	var n := maxi(1, int(frames.n))
	return "engine monitors (worst frame of each second): physics %.2f ms on average (max %.1f), process %.2f ms (max %.1f)" % [float(cost.physics) * 1000.0 / n,
		float(cost.physics_max) * 1000.0, float(cost.process) * 1000.0 / n, float(cost.process_max) * 1000.0]


## PBZ-158: the projectile steps' time since `before` (Projectiles.timing) and the host's fire requests
## since `fire_before` (Markers.fire_usec, fire_requests).
static func _load_timing_text(before: Dictionary, fire_before: Vector2i) -> String:
	var t := Projectiles.timing
	var host_steps := int(t.host_steps) - int(before.host_steps)
	var view_steps := int(t.view_steps) - int(before.view_steps)
	var out := "ball view %.3f ms per step over %d steps (worst %.1f)" % [(int(t.view_usec) - int(before.view_usec)) / 1000.0 / maxi(1, view_steps),
		view_steps, int(t.view_max_usec) / 1000.0]
	if host_steps > 0:
		out += "; host projectile step %.3f ms over %d steps (poses %.3f, flights %.3f, sending %.3f; worst %.1f)" % [
			(int(t.poses_usec) + int(t.advance_usec) + int(t.send_usec) - int(before.poses_usec) - int(before.advance_usec) - int(before.send_usec)) / 1000.0 / host_steps,
			host_steps, (int(t.poses_usec) - int(before.poses_usec)) / 1000.0 / host_steps, (int(t.advance_usec) - int(before.advance_usec)) / 1000.0 / host_steps,
			(int(t.send_usec) - int(before.send_usec)) / 1000.0 / host_steps, int(t.host_max_usec) / 1000.0]
	var requests := Markers.fire_requests - fire_before.y
	if requests > 0:
		out += "; %d fire requests judged, %.3f ms each" % [requests, (Markers.fire_usec - fire_before.x) / 1000.0 / requests]
	return out


## PBZ-158: starts or stops recording frame durations, physics ticks and peaks in this process.
func _load_record(on: bool) -> void:
	if on and not get_tree().process_frame.is_connected(_load_on_frame):
		get_tree().process_frame.connect(_load_on_frame)
		get_tree().physics_frame.connect(_load_on_tick)
	var now := Time.get_ticks_usec()
	if _load_recording and not on:
		_load_wall_usec += now - _load_last_usec
	_load_recording = on
	_load_last_usec = now


func _load_on_frame() -> void:
	if not _load_recording:
		return
	var now := Time.get_ticks_usec()
	_load_frames.append((now - _load_last_usec) / 1000.0)
	_load_wall_usec += now - _load_last_usec
	_load_last_usec = now
	var physics := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
	var process := Performance.get_monitor(Performance.TIME_PROCESS)
	_load_cost.physics += physics
	_load_cost.process += process
	_load_cost.physics_max = maxf(float(_load_cost.physics_max), physics)
	_load_cost.process_max = maxf(float(_load_cost.process_max), process)
	var view := Projectiles.view()
	if view != null:
		_load_peak.balls = maxi(int(_load_peak.balls), view.count())
	if Session.is_host:
		_load_peak.flights = maxi(int(_load_peak.flights), Projectiles._flights.size())
		for flight in Projectiles._flights:
			if flight.hops > 0:
				_load_portal_flights[flight.get_instance_id()] = true


func _load_on_tick() -> void:
	if _load_recording:
		_load_ticks += 1


## PBZ-158: {n, mean, p50, p95, p99, max} of frame durations (ms).
static func _load_stats(values: PackedFloat64Array) -> Dictionary:
	if values.is_empty():
		return {n = 0, mean = 0.0, p50 = 0.0, p95 = 0.0, p99 = 0.0, max = 0.0}
	var sorted := values.duplicate()
	sorted.sort()
	var total := 0.0
	for v in sorted:
		total += v
	var at := func(q: float) -> float: return sorted[mini(int(sorted.size() * q), sorted.size() - 1)]
	return {n = sorted.size(), mean = total / sorted.size(), p50 = at.call(0.5), p95 = at.call(0.95), p99 = at.call(0.99), max = sorted[-1]}


static func _load_text(s: Dictionary) -> String:
	return "%d frames, mean %.2f ms, p50 %.2f, p95 %.2f, p99 %.2f, max %.1f" % [int(s.n), float(s.mean), float(s.p50), float(s.p95), float(s.p99), float(s.max)]


## PBZ-158: the nodes in the tree counted by parent name and class ("Parent/Class").
func _node_census() -> Dictionary:
	var out := {}
	for node: Node in get_tree().root.find_children("*", "", true, false):
		var key := "%s/%s" % [node.get_parent().name if node.get_parent() != null else "", node.get_class()]
		out[key] = int(out.get(key, 0)) + 1
	return out


## PBZ-158: the census entries that changed from `before` to `after` (count differences).
static func _census_change(before: Dictionary, after: Dictionary) -> Dictionary:
	var out := {}
	for key: String in after:
		var d := int(after[key]) - int(before.get(key, 0))
		if d != 0:
			out[key] = d
	for key: String in before:
		if not after.has(key):
			out[key] = -int(before[key])
	return out


## PBZ-158: character splats here: (all, most on one character).
func _character_splats() -> Vector2i:
	var out := Vector2i.ZERO
	for p: PlayerCharacter in WorldSync.players.values():
		var paint := p.get_node_or_null("CharacterPaint") as CharacterPaint
		if paint != null:
			out.x += paint.count()
			out.y = maxi(out.y, paint.count())
	return out


# --- PBZ-039: player hits (CMB-09) -----------------------------------------------------------------

## PBZ-039: 5 shots/s (gravity hopper), 200 hopper and tank, extreme-range barrel (60 m/s).
const HITS_LEVELS := {BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.HOPPER_CAPACITY: 2, BalanceIds.Upgrade.GAS_CAPACITY: 2,
	BalanceIds.Upgrade.BARREL_TIER: 4}
## Duel positions on the open bunny-hop lane (generation.md), 10 m apart, facing each other.
const HITS_HOST_POS := Vector3(-5, 0, 36)
const HITS_CLIENT_POS := Vector3(5, 0, 36)


## PBZ-039 (CMB-09): host and client duel on the graybox arena's open lane and the host checks every
## result (ProjectileFlight through the lag-compensation rewind):
##   1. the host shoots the standing client's head for 2 s: every shot HEAD on the client;
##   2. its torso: every shot BODY on the client;
##   3. the client shoots the standing host's head: every shot HEAD on the host;
##   4. the client strafes (1.2 s each way) while the host leads its proxy (aim at the displayed head
##      plus the displayed velocity × flight time);
##   5. the host strafes while the client leads the host as its screen shows it (the rewind brings
##      the host back to where the client saw it).
## Moving phases: a shot is "steady" when the target kept the velocity the shooter saw for the whole
## flight (host pose history, as the rewind poses it: within 0.15 m of the straight prediction);
## leads can only work on those, reversals during the flight miss by design. Pass: at least 10
## steady shots and 90 % of them on target (`--e2e-steady-min`, default 0.9), 50 % of all shots.
## No other outcome than a world contact or a hit on the intended target; one result per shot.
## PBZ-040 (CMB-06, CMB-20): before the phases the host fires a lob over the client, then a direct
## head shot: the head shot's flight ends first, but the ledger releases the lob first. Throughout,
## every shooter's results are released once each in firing order and the ledger ends empty without
## overflow; the client reports the results it received: every own result (hits and misses), every
## hit on it, no other player's misses, every ball ended. Eliminations are off (Combat.enabled) so
## the targets stay on the lane; the chain duel (`_host_chains`) covers them.
func _host_hits() -> bool:
	if not await _host_until_active(): return false
	Combat.enabled = false  # PBZ-041: the targets must stay on the lane, not be eliminated
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var results := {}  # shooter -> [kind name + " " + target]
	var steady := {}  # shooter -> [true when the target kept its seen velocity during the flight]
	var seen := {}
	var fired := {}  # "user/seq" -> {stamp, origin}
	var duplicates := [0]
	var totals := {client_shots = 0, client_hits = 0, hits_on_client = 0}
	var released := {}  # shooter -> sequence numbers in release order
	Projectiles.shot_resolved.connect(func(user: String, seq: int, _result: Dictionary) -> void:
		if not released.has(user):
			released[user] = []
		(released[user] as Array).append(seq))
	Markers.shot_fired.connect(func(user: String, shot: Dictionary) -> void:
		fired["%s/%d" % [user, int(shot.seq)]] = {stamp = float(shot.time), origin = shot.origin, velocity = shot.velocity})
	var rewinds := {}  # shooter -> rewinds (ms) that would have hit the steady misses (diagnostics)
	Projectiles.flight_ended.connect(func(user: String, seq: int, result: Dictionary) -> void:
		var key := "%s/%d" % [user, seq]
		if seen.has(key):
			duplicates[0] += 1
		seen[key] = true
		if user == client:
			totals.client_shots += 1
			totals.client_hits += 1 if result.has("target") else 0
		elif str(result.get("target", "")) == client:
			totals.hits_on_client += 1
		if not results.has(user):
			results[user] = []
			steady[user] = []
		(results[user] as Array).append("%s %s" % [ProjectileFlight.KIND_NAMES[int(result.kind)], str(result.get("target", ""))])
		var calm := _steady_target(user, client if user == mine else mine, fired.get(key, {}))
		(steady[user] as Array).append(calm)
		if calm and not result.has("target"):
			if not rewinds.has(user):
				rewinds[user] = []
			(rewinds[user] as Array).append(_hitting_rewind(user, client if user == mine else mine, fired.get(key, {}))))
	for u: String in [mine, client]:
		Builds.set_levels(u, HITS_LEVELS)
		Markers.host_refill(u)
	WorldSync.teleport_player(mine, HITS_HOST_POS, -PI / 2.0)  # facing east
	WorldSync.teleport_player(client, HITS_CLIENT_POS, PI / 2.0)  # facing west
	var proxy := WorldSync.players[client] as PlayerCharacter
	if not await _step("hits: both placed on the lane", func() -> bool:
			return me.global_position.distance_to(HITS_HOST_POS) < 0.3 and proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.3 \
			and proxy.velocity.length() < 0.1, 5): return false
	var config := PlayerConfig.load_default()
	var head := config.standing_height - config.stickman().head_radius
	var space := WorldSync.world.get_world_3d().direct_space_state
	if not await _step("hits: a clear line between the heads", func() -> bool: return space.intersect_ray(PhysicsRayQueryParameters3D.create(
			HITS_HOST_POS + Vector3.UP * head, HITS_CLIENT_POS + Vector3.UP * head, PlayerCharacter.WORLD_LAYER)).is_empty(), 1): return false
	_mark("hits_placed")
	await _mark_wait("hits_ready", 20)
	if not await _hits_order(me, proxy, head): return false
	var phases := [["host head", mine, head, false], ["host torso", mine, 0.95, false], ["client head", client, 0.0, false],
		["host leads", mine, head, true], ["client leads", client, 0.0, true]]
	for phase: Array in phases:
		var name := str(phase[0])
		var shooter := str(phase[1])
		var moving := bool(phase[3])
		Markers.host_refill(mine)
		Markers.host_refill(client)
		results.clear()
		steady.clear()
		rewinds.clear()
		if shooter == mine:
			if moving:
				_mark("hits_strafe")
			await get_tree().create_timer(0.5 if not moving else 0.8).timeout
			await _duel_fire(me, proxy, float(phase[2]), 6.0 if moving else 2.0)
			if moving:
				await _mark_wait("hits_strafed", 15)
		else:
			_mark("hits_fire_" + name.replace(" ", "_"), "1" if moving else "0")
			if moving:
				await _duel_strafe(me, 6.8)
			await _mark_wait("hits_fired_" + name.replace(" ", "_"), 20)
		await get_tree().create_timer(1.0).timeout  # the last balls land
		var target := client if shooter == mine else mine
		var shots: Array = results.get(shooter, [])
		var expect := ("body " if name == "host torso" else "head ") + target
		var on_target := shots.filter(func(r: String) -> bool: return r.ends_with(" " + target)).size()
		var heads := shots.filter(func(r: String) -> bool: return r == "head " + target).size()
		var strays := shots.filter(func(r: String) -> bool: return not r.ends_with(" " + target) and not r.begins_with("world")).size()
		var calm: Array = steady.get(shooter, [])
		var calm_shots := 0
		var calm_hits := 0
		for i in mini(shots.size(), calm.size()):
			if bool(calm[i]):
				calm_shots += 1
				calm_hits += 1 if str(shots[i]).ends_with(" " + target) else 0
		var steady_min := float(_args.get("--e2e-steady-min", "0.9"))
		_log("hits %s: %d shots, %d on target (%d head), %d stray; steady %d/%d on target; %s" % [name, shots.size(), on_target, heads, strays,
			calm_hits, calm_shots, Projectiles.describe()])
		if moving:
			_log("hits %s: rewind %.0f ms (one-way %.0f ms, ping %s); steady misses would have hit with %s" % [name, Projectiles.rewind_ms(shooter),
				Projectiles.one_way_ms(shooter) if shooter != mine else 0.0, str(Session.pings.get(shooter, "-")), str(rewinds.get(shooter, []))])
		var ok := shots.size() >= (25 if moving else 8) and strays == 0
		if moving:
			ok = ok and calm_shots >= 10 and calm_hits >= ceili(calm_shots * steady_min) and on_target >= ceili(shots.size() * 0.5)
		else:
			ok = ok and shots.all(func(r: String) -> bool: return r == expect)
		if not await _step("hits %s: %s" % [name, ("%d %% of the steady shots on target" % roundi(steady_min * 100.0) if moving else "every shot " + expect.get_slice(" ", 0))],
				func() -> bool: return ok, 1):
			_log("steady %s" % str(calm))
			_log("results %s" % str(shots))
			return false
	_mark("hits_done")
	if not await _step("hits: one result per shot", func() -> bool: return duplicates[0] == 0 and Projectiles.flights_in_air() == 0, 2): return false
	var in_order := true
	for user: String in released:
		var seqs: Array = released[user]
		for i in range(1, seqs.size()):
			in_order = in_order and int(seqs[i]) > int(seqs[i - 1])
	var all_released: bool = released.get(mine, []).size() + released.get(client, []).size() == seen.size()
	_log("hits: released in firing order %s, %d of %d results, pending %d/%d, overflow %d" % [str(in_order), released.get(mine, []).size()
		+ released.get(client, []).size(), seen.size(), Projectiles.pending_shots(mine), Projectiles.pending_shots(client), Projectiles.stats.ledger_overflow])
	if not await _step("hits: every result released once, in firing order; ledgers empty", func() -> bool:
			return in_order and all_released and Projectiles.pending_shots(mine) == 0 and Projectiles.pending_shots(client) == 0 \
			and int(Projectiles.stats.ledger_overflow) == 0, 1): return false
	var report := (await _mark_wait("hits_results", 20)).strip_edges().split("|")
	var expected := [totals.client_shots, totals.client_hits, totals.hits_on_client, 0, 0]
	_log("hits: client received %s (own results, own hits, hits on it, others' misses, balls left), expected %s" % [str(report), str(expected)])
	return await _step("hits: the client received its own results, every hit on it and no other misses; balls ended", func() -> bool:
			return report.size() == 6 and int(report[0]) == expected[0] and int(report[1]) == expected[1] and int(report[2]) == expected[2] \
			and int(report[3]) == 0 and int(report[5]) == 0, 1)


## PBZ-040 (CMB-06): a lob over the client (30 degrees up, out of the arena after about 1 s), then a
## direct head shot: the head shot's flight ends first, the ledger releases the lob first.
func _hits_order(me: PlayerCharacter, proxy: PlayerCharacter, head: float) -> bool:
	var ends: Array[int] = []
	var releases: Array[int] = []
	var on_end := func(user: String, seq: int, _result: Dictionary) -> void:
		if user == me.user_id:
			ends.append(seq)
	var on_release := func(user: String, seq: int, _result: Dictionary) -> void:
		if user == me.user_id:
			releases.append(seq)
	Projectiles.flight_ended.connect(on_end)
	Projectiles.shot_resolved.connect(on_release)
	var lob := await _fire_once(me, func() -> void:
		me.rotation.y = -PI / 2.0
		me.pitch = deg_to_rad(30.0))
	var direct := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * head))
	var done := await _step("hits order: both shots ended and released", func() -> bool:
			return ends.has(lob) and ends.has(direct) and releases.has(lob) and releases.has(direct), 4)
	Projectiles.flight_ended.disconnect(on_end)
	Projectiles.shot_resolved.disconnect(on_release)
	_log("hits order: lob %d, direct %d; flights ended %s, released %s" % [lob, direct, str(ends), str(releases)])
	return done and await _step("hits order: the direct hit ended first, the lob released first", func() -> bool:
			return ends.find(direct) < ends.find(lob) and releases.find(lob) < releases.find(direct), 1)


## Aims for 0.25 s with `aim` (called every physics frame), then fires exactly one shot; returns its
## sequence number (-1 when none was fired within 1 s).
func _fire_once(me: PlayerCharacter, aim: Callable) -> int:
	var until := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < until:
		aim.call()
		await get_tree().physics_frame
	var before := Markers.local_fired
	var deadline := Time.get_ticks_msec() + 1000
	me.input.fire = true
	while Markers.local_fired == before and Time.get_ticks_msec() < deadline:
		aim.call()
		await get_tree().physics_frame
	me.input.fire = false
	return Markers._seq if Markers.local_fired > before else -1


## Points the crosshair so a ball at the loadout's speed (closed form, arena gravity) passes
## through `point` (the low arc); returns the flight time in seconds.
func _aim_ballistic(me: PlayerCharacter, point: Vector3) -> float:
	var speed := me.loadout.launch_speed()
	var g := Ballistics.gravity(Balance.active(), WorldSync.world.gravity_multiplier_value()).length()
	var d := point - me.crosshair_transform().origin
	var x := Vector2(d.x, d.z).length()
	var disc := speed * speed * speed * speed - g * (g * x * x + 2.0 * d.y * speed * speed)
	var angle := atan2(speed * speed - sqrt(maxf(0.0, disc)), g * x)
	me.rotation.y = atan2(-d.x, -d.z)
	me.pitch = angle
	return x / (speed * cos(angle))


func _client_hits() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	await _mark_wait("hits_placed", 60)
	var host := ""
	for user: String in WorldSync.players:
		if user != Session.local_user_id():
			host = user
	var proxy := WorldSync.players[host] as PlayerCharacter
	var mine := Session.local_user_id()
	var got := {own = 0, own_hits = 0, on_me = 0, others_misses = 0}
	Projectiles.shot_result.connect(func(user: String, _seq: int, result: Dictionary) -> void:
		if user == mine:
			got.own += 1
			got.own_hits += 1 if str(result.target) != "" else 0
		elif str(result.target) == mine:
			got.on_me += 1
		elif str(result.target) == "":
			got.others_misses += 1)
	if not await _step("hits: placed, host seen, build replicated", func() -> bool:
			return me.global_position.distance_to(HITS_CLIENT_POS) < 0.3 and proxy.global_position.distance_to(HITS_HOST_POS) < 0.3 \
			and is_equal_approx(me.loadout.launch_speed(), 60.0) and is_equal_approx(me.loadout.fire_rate(), 5.0), 10): return false
	_mark("hits_ready")
	var config := PlayerConfig.load_default()
	var head := config.standing_height - config.stickman().head_radius
	await _mark_wait("hits_fire_client_head", 60)
	await get_tree().create_timer(0.5).timeout
	await _duel_fire(me, proxy, head, 2.0)
	_mark("hits_fired_client_head")
	await _mark_wait("hits_strafe", 60)
	await _duel_strafe(me, 6.8)
	_mark("hits_strafed")
	await _mark_wait("hits_fire_client_leads", 60)
	await get_tree().create_timer(0.8).timeout
	await _duel_fire(me, proxy, head, 6.0)
	_mark("hits_fired_client_leads")
	await _mark_wait("hits_done", 60)
	await get_tree().create_timer(1.5).timeout  # the last reliable results arrive
	_mark("hits_results", "%d|%d|%d|%d|%d|%d" % [got.own, got.own_hits, got.on_me, got.others_misses, Projectiles.view().ended_by_result
		if Projectiles.view() != null else 0, Projectiles.visual_count()])
	return true


## PBZ-039: whether `target` kept the velocity the shooter saw during the shot's flight. The host's
## pose history holds the target as the rewind poses it: seen at stamp − rewind (velocity over the
## preceding 50 ms), reached about distance / speed later; steady when the target is then within
## 0.15 m (horizontally) of the straight-line prediction.
func _steady_target(shooter: String, target: String, shot: Dictionary) -> bool:
	var history := Projectiles.histories.get(target) as PoseHistory
	if history == null or shot.is_empty():
		return false
	var seen_t := float(shot.stamp) - Projectiles.rewind_ms(shooter)
	var p0 := history.sample(seen_t).pos as Vector3
	var velocity := (p0 - (history.sample(seen_t - 50.0).pos as Vector3)) / 0.05
	velocity.y = 0.0
	var flight_ms := 1000.0 * Vector2(p0.x - (shot.origin as Vector3).x, p0.z - (shot.origin as Vector3).z).length() / 60.0
	var p1 := history.sample(seen_t + flight_ms).pos as Vector3
	var predicted := p0 + velocity * flight_ms * 0.001
	return Vector2(p1.x - predicted.x, p1.z - predicted.z).length() < 0.15


## Diagnostics: the rewinds (0-400 ms, 10 ms steps) with which the shot would have hit `target`.
func _hitting_rewind(shooter: String, target: String, shot: Dictionary) -> String:
	if shot.is_empty():
		return "?"
	var hits: Array[int] = []
	var g := Ballistics.gravity(Balance.active(), WorldSync.world.gravity_multiplier_value())
	for r in range(0, 410, 10):
		var flight := ProjectileFlight.launch(shooter, 0, float(shot.stamp), shot.origin, shot.velocity, g, 1.0, float(r), Balance.active().projectile_radius)
		var now := float(shot.stamp)
		var result := {}
		while result.is_empty() and now < float(shot.stamp) + 600.0:
			now += 1000.0 / 60.0
			result = flight.advance(null, now, null, {target: Projectiles.histories[target]}, PlayerConfig.load_default())
		if result.has("target"):
			hits.append(r)
	return "%d-%d" % [hits[0], hits[-1]] if not hits.is_empty() else "none"


## Holds fire for `seconds`, aiming every physics frame so a 60 m/s ball meets `target`'s point
## `height` above its feet as this peer shows it, led by its shown velocity × the flight time.
func _duel_fire(me: PlayerCharacter, target: PlayerCharacter, height: float, seconds: float) -> void:
	var speed := me.loadout.launch_speed()
	var g := Ballistics.gravity(Balance.active(), WorldSync.world.gravity_multiplier_value()).length()
	var start := Time.get_ticks_msec()
	var until := start + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		var eye := me.crosshair_transform().origin
		var point := target.global_position + Vector3.UP * height
		var flight := 0.0
		for i in 3:
			var d := point + Vector3(target.velocity.x, 0, target.velocity.z) * flight - eye
			var x := Vector2(d.x, d.z).length()
			var disc := speed * speed * speed * speed - g * (g * x * x + 2.0 * d.y * speed * speed)
			var angle := atan2(speed * speed - sqrt(maxf(0.0, disc)), g * x)
			flight = x / (speed * cos(angle))
			me.rotation.y = atan2(-d.x, -d.z)
			me.pitch = angle
		me.input.fire = Time.get_ticks_msec() > start + 200  # the view settles on the aim first
		await get_tree().physics_frame
	me.input.fire = false


## Strafes right and left (1.2 s each) for `seconds`, keeping the facing.
func _duel_strafe(me: PlayerCharacter, seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	var side := 1.0
	while Time.get_ticks_msec() < until:
		me.input.move = Vector2(side, 0)
		await get_tree().create_timer(minf(1.2, (until - Time.get_ticks_msec()) / 1000.0)).timeout
		side = -side
	me.input.move = Vector2.ZERO


# --- PBZ-041 to PBZ-044: accuracy chains and eliminations (CMB-01 to CMB-04, CMB-07) --------------

## Torso height aimed at in the chain duels (m above the feet).
const CHAINS_TORSO := 0.95
## [shooter ("host"/"client"), shots (b = body, h = head, x = a miss beside the target), chain after
## each change (hits/heads, ! = eliminated, 0/0 = interrupted), elimination cause].
const CHAINS_PHASES := [
	["host", "bbbbb", "1/0,2/0,3/0,4/0,5/0!", "hits"],  # PBZ-041, CMB-01
	["client", "bbbbb", "1/0,2/0,3/0,4/0,5/0!", "hits"],
	["host", "hhh", "1/1,2/2,3/3!", "headshots"],  # PBZ-042, CMB-02
	["client", "hhbhb", "1/1,2/2,3/0,4/1,5/0!", "hits"],  # CMB-03
	["host", "bbbbxbbbbb", "1/0,2/0,3/0,4/0,0/0,1/0,2/0,3/0,4/0,5/0!", "hits"],  # PBZ-043, CMB-04
	["client", "hhxhhh", "1/1,2/2,0/0,1/1,2/2,3/3!", "headshots"],
]


## PBZ-041 (CMB-01), PBZ-042 (CMB-02, CMB-03), PBZ-043 (CMB-04): on the duel lane (HITS_* positions
## and build) each phase of CHAINS_PHASES places both players, then the shooter fires single shots at
## the standing target's torso (b) or head (h), or 2.5 m beside it (x, a miss that resets the chain),
## each after the previous one resolved (a client's shots cross the network). The host checks the shooter's chain after every hit and that the target stays on the
## lane until the last shot, which eliminates it exactly once with the phase's cause (one Combat
## event; the chain closed; the target at its spawn). After the first phase the client confirms its
## own elimination (told by the host, back at its spawn); at the end it reports every elimination it
## was told of, which must equal the host's. PBZ-044 (CMB-07): then `_chains_burst`.
func _host_chains() -> bool:
	if not await _host_until_active(): return false
	Combat.knockback_enabled = false  # PBZ-045: targets stay on the lane; the knockback duel covers pushes
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var kills: Array = []
	var deaths: Array = []
	var chain_log := {}  # attacker -> ["hits/heads", ..., last with "!"]
	var resolved := {}  # shooter -> resolved shots
	Combat.eliminated.connect(func(victim: String, attacker: String, cause: StringName, event: int) -> void:
		kills.append("%s>%s:%s#%d" % [attacker, victim, cause, event]))
	WorldSync.player_eliminated.connect(func(user: String, cause: StringName) -> void: deaths.append("%s:%s" % [user, cause]))
	Combat.chain_changed.connect(func(attacker: String, chain: Dictionary) -> void:
		if not chain_log.has(attacker):
			chain_log[attacker] = []
		(chain_log[attacker] as Array).append("%d/%d%s" % [int(chain.hits), int(chain.heads), "!" if bool(chain.eliminated) else ""]))
	Projectiles.shot_resolved.connect(func(user: String, _seq: int, _result: Dictionary) -> void:
		resolved[user] = int(resolved.get(user, 0)) + 1)
	var scores: Array = []  # PBZ-050: every score event; PBZ-058: with the victim's bounty at that moment
	Combat.scored.connect(func(event: Dictionary) -> void:
		scores.append(event.merged({victim_bounty = Balance.active().bounty_for(Auras.tier_of(str(event.victim)))}, true)))
	var aura_resets := [0, 0]  # PBZ-058: [deaths, deaths after which the victim's aura was Normal]
	Combat.eliminated.connect(func(victim: String, _attacker: String, _cause: StringName, _event: int) -> void:
		aura_resets[0] += 1
		aura_resets[1] += 1 if Auras.units_of(victim) == 0 else 0)
	var host_tier_ups := {}  # PBZ-058: user -> tier increases the host announced
	Auras.tier_changed.connect(func(user: String, tier: int, previous: int) -> void:
		host_tier_ups[user] = int(host_tier_ups.get(user, 0)) + (1 if tier > previous else 0))
	var hits_before := int(Combat.stats.enemy_hits)
	# PBZ-134: on this peer the client's character kicks its marker with its shots and flinches at
	# hits; its elimination pops where it died.
	var anim := {kick = 0, flinch = 0}
	var pops: Array = []
	Projectiles.remote_shot.connect(func(user: String, _shot: Dictionary) -> void:
		var shooter := WorldSync.players.get(user) as PlayerCharacter
		anim.kick += 1 if shooter != null and (shooter.rig as ProceduralHumanoidRig)._fire_t == 0.0 else 0)
	Projectiles.shot_result.connect(func(_user: String, _seq: int, result: Dictionary) -> void:
		var hit := WorldSync.players.get(str(result.get("target", ""))) as PlayerCharacter
		anim.flinch += 1 if hit != null and hit.user_id == client and (hit.rig as ProceduralHumanoidRig)._hit_t == 0.0 else 0)
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is EliminationPop:
			var note := func() -> void:
				if is_instance_valid(node):
					pops.append((node as EliminationPop)._start.origin)
			note.call_deferred())
	for u: String in [mine, client]:
		Builds.set_levels(u, HITS_LEVELS)
	var proxy := WorldSync.players[client] as PlayerCharacter
	var config := PlayerConfig.load_default()
	var head := config.standing_height - config.stickman().head_radius
	for n in CHAINS_PHASES.size():
		var phase: Array = CHAINS_PHASES[n]
		var shooter := mine if phase[0] == "host" else client
		var target := client if shooter == mine else mine
		var target_body := proxy if target == client else me
		var series := str(phase[1])
		chain_log.erase(shooter)
		var kills_before := kills.size()
		Markers.host_refill(mine)
		Markers.host_refill(client)
		WorldSync.teleport_player(mine, HITS_HOST_POS, -PI / 2.0)  # facing east
		WorldSync.teleport_player(client, HITS_CLIENT_POS, PI / 2.0)  # facing west
		if not await _step("chains %d: both placed on the lane" % (n + 1), func() -> bool:
				return me.global_position.distance_to(HITS_HOST_POS) < 0.3 and proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.3 \
				and proxy.velocity.length() < 0.1, 5): return false
		if n == 0:
			_mark("chains_placed")
			await _mark_wait("chains_ready", 20)
		var target_pos := HITS_CLIENT_POS if target == client else HITS_HOST_POS
		if shooter == mine:
			await get_tree().create_timer(0.5).timeout
			for i in series.length():
				var before := int(resolved.get(mine, 0))
				var shot := series[i]
				var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, _chains_point(proxy, shot, head)))
				if not await _step("chains %d: host shot %d resolved" % [n + 1, i + 1], func() -> bool:
						return seq >= 0 and int(resolved.get(mine, 0)) > before, 3): return false
				if i == series.length() - 2 and not await _step("chains %d: the client still stands before the last shot" % (n + 1), func() -> bool:
						return kills.size() == kills_before and proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.3, 1): return false
		else:
			_mark("chains_fire_%d" % (n + 1), series)
			if (await _mark_wait("chains_fired_%d" % (n + 1), 30)) == "null": return false
			await get_tree().create_timer(0.5).timeout
		var spawn := WorldSync.world.recovery_spawn(target).origin
		var expect := str(phase[2]).split(",")
		_log("chains %d: %s %s -> chain %s; eliminations %s" % [n + 1, phase[0], series, str(chain_log.get(shooter, [])), str(kills.slice(kills_before))])
		if not await _step("chains %d: %s %s: chain %s, one elimination (%s) at the last hit; chain closed; target at its spawn" % [n + 1,
				phase[0], series, phase[2], phase[3]], func() -> bool:
				return kills.size() == kills_before + 1 and str(kills[-1]).begins_with("%s>%s:%s#" % [shooter, target, phase[3]]) \
				and Array(expect) == chain_log.get(shooter, []) and Combat.chains.chain_of(shooter).is_empty() \
				and deaths.size() == kills.size() and deaths[-1] == "%s:%s" % [target, phase[3]] \
				and target_body.global_position.distance_to(spawn) < 1.0 and target_body.global_position.distance_to(target_pos) > 3.0, 3):
			_log("chains: deaths %s, target at %s (spawn %s)" % [str(deaths), str(target_body.global_position), str(spawn)])
			return false
		if n == 0 and not await _step("chains 1: the client's character popped away where it died, not at its spawn (%s)" % str(pops), func() -> bool:
				return pops.size() == 1 and (pops[0] as Vector3).distance_to(HITS_CLIENT_POS) < 1.0, 2): return false
		if n == 0:
			_mark("chains_host_done")
			await _mark_wait("chains_seen", 20)
	if not await _chains_burst(me, proxy, client, kills, deaths, chain_log, resolved): return false
	if not await _step("chains: the client's character kicked its marker with its shots (%d) and flinched at hits (%d)" % [anim.kick, anim.flinch],
			func() -> bool: return int(anim.kick) >= 3 and int(anim.flinch) >= 3, 1): return false
	_log("chains: %s" % Combat.describe())
	# PBZ-050 (CMB-19, SCORE-01): one score event per enemy hit and per elimination, unique ids, the
	# elimination's score event under the announced death's id, every part the configured value.
	var ids := {}
	var kill_ids := PackedStringArray()
	var parts_ok := true
	var totals := {}
	var hit_events := 0
	var shutdowns := 0
	for e: Dictionary in scores:
		ids[int(e.id)] = true
		totals[e.actor] = int(totals.get(e.actor, 0)) + int(e.points)
		var sum := 0
		for kind: Variant in e.parts:
			sum += int(e.parts[kind])
			var expect := Balance.active().score_for(kind)
			if int(kind) == BalanceIds.ScoreEvent.SHUTDOWN:
				expect = int(e.victim_bounty)  # PBZ-058: the victim's tier bounty
			parts_ok = parts_ok and int(e.parts[kind]) == expect
		if int(e.kind) != BalanceIds.ScoreEvent.HIT:
			parts_ok = parts_ok and int((e.parts as Dictionary).get(BalanceIds.ScoreEvent.SHUTDOWN, 0)) == int(e.victim_bounty)
			if int(e.victim_bounty) > 0:
				shutdowns += 1
		parts_ok = parts_ok and sum == int(e.points) and int(e.round) == GameState.round_id() and int(e.life) > 0
		if int(e.kind) == BalanceIds.ScoreEvent.DIRECT_ELIMINATION:
			kill_ids.append("#%d" % int(e.id))
		elif int(e.kind) == BalanceIds.ScoreEvent.HIT:
			hit_events += 1
			parts_ok = parts_ok and int(e.shot) > 0
	var announced_ids := PackedStringArray()
	for k: String in kills:
		announced_ids.append("#" + k.get_slice("#", 1))
	_log("chains: %d score events (%d hits), points %s; elimination ids %s, announced %s" % [scores.size(), hit_events, str(totals),
		",".join(kill_ids), ",".join(announced_ids)])
	if not await _step("chains: one score event per enemy hit and per elimination, unique ids, configured parts", func() -> bool:
			return (parts_ok and ids.size() == scores.size() and hit_events == int(Combat.stats.enemy_hits) - hits_before
				and kill_ids == announced_ids), 1): return false
	# PBZ-056: the host's ledger holds exactly these events and deaths.
	var expected := _ledger_expectation(scores, kills)
	_log("chains: ledger %s, expected %s" % [_ledger_signature(), str(expected)])
	if not await _step("chains: the score ledger counts every event once (points, hits, headshots, kills, deaths)", func() -> bool:
			return _ledger_matches(expected), 1): return false
	var signature := _ledger_signature()
	var aura_signature := _aura_signature()
	_log("chains: auras %s, shutdowns %d, deaths %d (aura Normal after %d), tier increases %s" % [aura_signature, shutdowns, aura_resets[0],
		aura_resets[1], str(host_tier_ups)])
	if not await _step("chains: auras: every death reset the victim's aura, a shutdown paid the victim's bounty", func() -> bool:
			return aura_resets[0] > 0 and aura_resets[1] == aura_resets[0] and shutdowns > 0, 1): return false
	_mark("chains_done", signature + "&" + aura_signature)
	var report := (await _mark_wait("chains_report", 20)).split("|")
	_log("chains: client told of %s" % str(report))
	if not await _step("chains: the client was told of every elimination, as the host announced them, and shows the host's ledger", func() -> bool:
			return report.size() == 8 and report[0] == ",".join(PackedStringArray(kills)) and report[2] == "0" and report[3] == signature, 1): return false
	if not await _step("chains: the client's auras equal the host's and it was told of its own tier increases", func() -> bool:
			return report[6] == aura_signature and int(report[7]) >= 1 and int(report[7]) <= int(host_tier_ups.get(client, 0)), 1): return false
	# PBZ-057: the feedback stream: one record per score event of its actor and every chain end, in order, exactly once.
	var sent: PackedStringArray = CombatFeedback.sent_log.get(client, PackedStringArray())
	var own: PackedStringArray = CombatFeedback.sent_log.get(mine, PackedStringArray())
	var expect_client := _feedback_counts(scores, client)
	var expect_host := _feedback_counts(scores, mine)
	_log("chains: feedback to the client %d (%s), host's own %d, counts client %s/%s host %s/%s; client got %d, %s" % [sent.size(),
		",".join(sent.slice(0, 8)), own.size(), str(_line_counts(sent)), str(expect_client), str(_line_counts(own)), str(expect_host),
		report[4].split(",", false).size(), report[5]])
	return await _step("chains: hit feedback: every hit, kill and chain end of each player reached it once, in order", func() -> bool:
			return (report[4] == ",".join(sent) and report[5] == "0/0" and _line_counts(sent) == expect_client and _line_counts(own) == expect_host
				and int(CombatFeedback.stats.duplicates) == 0), 1)


## PBZ-059 (test fixture): `amount` points for `user` through the ledger's host entry, as objective
## seconds will arrive (M06); false when refused.
func _inject_points(user: String, amount: int) -> bool:
	return ScoreLedger.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = BalanceIds.ScoreEvent.OBJECTIVE_SECOND,
		actor = user, victim = "", parts = {BalanceIds.ScoreEvent.OBJECTIVE_SECOND: amount}, points = amount})


## PBZ-059: the current round's settlement as every peer sees it ("r<round>:<result>:<winners>:<text>").
func _settlement_signature() -> String:
	return "r%d:%d:%s:%s" % [ScoreLedger.round_id, ScoreLedger.result, "+".join(PackedStringArray(ScoreLedger.round_winners())),
		ScoreLedger.result_text()]


## PBZ-060: every player's money ("user:money;..."), equal on every peer once replicated.
func _wallet_signature() -> String:
	var users: Array = Session.roster.keys()
	users.sort()
	return ";".join(PackedStringArray(users.map(func(user: String) -> String: return "%s:%d" % [user, Economy.money(user)])))


## PBZ-059: notes the current round's settlement once (a client following the host's publications).
func _note_settlement(seen: Array) -> void:
	var signature := _settlement_signature() if ScoreLedger.is_frozen() else ""
	if signature != "" and not signature in seen:
		seen.append(signature)


## PBZ-059: the result the tie rule gives for the current round scores (teams or players).
func _expected_result() -> int:
	var scores := {}
	if Groups.config.teams_enabled:
		for team: int in ScoreLedger.teams:
			scores[team] = [ScoreLedger.team_points(team)]
		for user: String in Session.roster:
			if Groups.team_of(user) >= 0 and not scores.has(Groups.team_of(user)):
				scores[Groups.team_of(user)] = [0]
	else:
		for user: String in Session.roster:
			scores[user] = [ScoreLedger.points(user)]
	var top := ScoreLedger.leaders(scores)
	if top.size() != 1:
		return ScoreLedger.RESULT_DRAW
	return int(top[0]) if Groups.config.teams_enabled else ScoreLedger.RESULT_PLAYER


## PBZ-058: every player's aura units ("user:units;..."), equal on every peer once replicated.
func _aura_signature() -> String:
	var users: Array = Session.roster.keys()
	users.sort()
	var parts := PackedStringArray()
	for user: String in users:
		parts.append("%s:%d" % [user, Auras.units_of(user)])
	return ";".join(parts)


## PBZ-057: [hits, kills] among the score events of `actor`.
func _feedback_counts(scores: Array, actor: String) -> Array:
	var counts := [0, 0]
	for e: Dictionary in scores:
		if str(e.actor) == actor:
			if int(e.kind) == BalanceIds.ScoreEvent.HIT:
				counts[0] += 1
			elif int(e.kind) == BalanceIds.ScoreEvent.DIRECT_ELIMINATION:
				counts[1] += 1
	return counts


## PBZ-057: [hit lines, kill lines] of a feedback log (CombatFeedback.describe_record text).
func _line_counts(lines: PackedStringArray) -> Array:
	var counts := [0, 0]
	for line in lines:
		if line.begins_with("hit "):
			counts[0] += 1
		elif line.begins_with("kill"):
			counts[1] += 1
	return counts


## PBZ-056: per player [points, hits, headshots, kills, deaths] from the score events and the
## announced eliminations ("attacker>victim:cause#event").
func _ledger_expectation(scores: Array, kills: Array) -> Dictionary:
	var expected := {}
	for e: Dictionary in scores:
		var row: Array = expected.get(e.actor, [0, 0, 0, 0, 0])
		row[0] += int(e.points)
		if int(e.kind) == BalanceIds.ScoreEvent.HIT:
			row[1] += 1
			if (e.parts as Dictionary).has(BalanceIds.ScoreEvent.HEADSHOT_BONUS):
				row[2] += 1
		elif int(e.kind) == BalanceIds.ScoreEvent.DIRECT_ELIMINATION:
			row[3] += 1
		expected[e.actor] = row
	for k: String in kills:
		var victim := k.get_slice(">", 1).get_slice(":", 0)
		var row: Array = expected.get(victim, [0, 0, 0, 0, 0])
		row[4] += 1
		expected[victim] = row
	return expected


func _ledger_matches(expected: Dictionary) -> bool:
	var S := ScoreLedger.Stat
	for user: String in expected:
		var row: Array = expected[user]
		if ScoreLedger.points(user) != int(row[0]) or ScoreLedger.stat(user, S.HITS) != int(row[1]) or ScoreLedger.stat(user, S.HEADSHOTS) != int(row[2]) \
				or ScoreLedger.stat(user, S.KILLS) != int(row[3]) or ScoreLedger.stat(user, S.DEATHS) != int(row[4]):
			return false
	return ScoreLedger.rows.size() == expected.size()


## PBZ-056: the ledger's tables as text ("user:round points/hits/headshots/kills/ring-outs/deaths/best streak/cycle points;...
## teams team:round/cycle"), equal on every peer once replicated.
func _ledger_signature() -> String:
	var S := ScoreLedger.Stat
	var parts := PackedStringArray()
	var users: Array = ScoreLedger.rows.keys()
	users.sort()
	for user: String in users:
		parts.append("%s:%d/%d/%d/%d/%d/%d/%d/%d" % [user, ScoreLedger.points(user), ScoreLedger.stat(user, S.HITS), ScoreLedger.stat(user, S.HEADSHOTS),
			ScoreLedger.stat(user, S.KILLS), ScoreLedger.stat(user, S.RING_OUTS), ScoreLedger.stat(user, S.DEATHS),
			ScoreLedger.stat(user, S.BEST_STREAK), ScoreLedger.points(user, true)])
	var teams: Array = ScoreLedger.teams.keys()
	teams.sort()
	for team: int in teams:
		parts.append("t%d:%d/%d" % [team, ScoreLedger.team_points(team), ScoreLedger.team_points(team, true)])
	return "r%d;%s" % [ScoreLedger.round_id, ";".join(parts)]


func _client_chains() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var kills: Array = []
	var deaths: Array = []
	var own := [0]
	Combat.eliminated.connect(func(victim: String, attacker: String, cause: StringName, event: int) -> void:
		kills.append("%s>%s:%s#%d" % [attacker, victim, cause, event]))
	WorldSync.player_eliminated.connect(func(user: String, cause: StringName) -> void: deaths.append("%s:%s" % [user, cause]))
	var my_tier_ups := [0]  # PBZ-058: this player's own aura tier increases (announced to it)
	Auras.tier_changed.connect(func(user: String, tier: int, previous: int) -> void:
		my_tier_ups[0] += 1 if user == mine and tier > previous else 0)
	var feedback_lines: Array = []  # PBZ-057: the feedback that reached this player, as the host describes its records
	CombatFeedback.feedback.connect(func(entry: Dictionary) -> void:
		var other := str(entry.other)
		feedback_lines.append(CombatFeedback.describe_record({type = entry.type, flags = entry.flags, count = entry.count, points = entry.points,
			event = entry.event, other = (int(Session.roster[other].get("order", 0)) & 0xFF) if other != "" else -1})))
	Projectiles.shot_result.connect(func(user: String, _seq: int, _result: Dictionary) -> void:
		if user == mine:
			own[0] += 1)
	# PBZ-134: on this peer the host's character kicks its marker with its shots; mine flinches at
	# hits (the respawn duel covers the lowered first-person marker: respawns here are instant).
	var anim := {kick = 0, flinch = 0}
	Projectiles.remote_shot.connect(func(user: String, _shot: Dictionary) -> void:
		var shooter := WorldSync.players.get(user) as PlayerCharacter
		anim.kick += 1 if shooter != null and (shooter.rig as ProceduralHumanoidRig)._fire_t == 0.0 else 0)
	Projectiles.shot_result.connect(func(_user: String, _seq: int, result: Dictionary) -> void:
		anim.flinch += 1 if str(result.get("target", "")) == mine and (me.rig as ProceduralHumanoidRig)._hit_t == 0.0 else 0)
	await _mark_wait("chains_placed", 60)
	var host := ""
	for user: String in WorldSync.players:
		if user != mine:
			host = user
	var proxy := WorldSync.players[host] as PlayerCharacter
	if not await _step("chains: placed, host seen, build replicated", func() -> bool:
			return me.global_position.distance_to(HITS_CLIENT_POS) < 0.3 and proxy.global_position.distance_to(HITS_HOST_POS) < 0.3 \
			and is_equal_approx(me.loadout.launch_speed(), 60.0), 10): return false
	_mark("chains_ready")
	await _mark_wait("chains_host_done", 60)
	if not await _step("chains: told of my elimination by the host; back at my spawn", func() -> bool:
			return kills.size() == 1 and str(kills[0]).begins_with("%s>%s:hits#" % [host, mine]) and deaths == ["%s:hits" % mine] \
			and me.global_position.distance_to(WorldSync.world.recovery_spawn(mine).origin) < 1.0, 5):
		_log("chains: kills %s, deaths %s, at %s" % [str(kills), str(deaths), str(me.global_position)])
		return false
	_mark("chains_seen")
	var config := PlayerConfig.load_default()
	var head := config.standing_height - config.stickman().head_radius
	for n in CHAINS_PHASES.size():
		if CHAINS_PHASES[n][0] != "client":
			continue
		var series := await _mark_wait("chains_fire_%d" % (n + 1), 60)
		if not await _step("chains %d: back on the lane, host seen there" % (n + 1), func() -> bool:
				return me.global_position.distance_to(HITS_CLIENT_POS) < 0.3 and proxy.global_position.distance_to(HITS_HOST_POS) < 0.3, 5): return false
		await get_tree().create_timer(0.3).timeout
		for i in series.length():
			var before: int = own[0]
			var shot := series[i]
			var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, _chains_point(proxy, shot, head)))
			if not await _step("chains %d: my shot %d resolved" % [n + 1, i + 1], func() -> bool: return seq >= 0 and own[0] > before, 3): return false
		_mark("chains_fired_%d" % (n + 1))
	var done := (await _mark_wait("chains_done", 60)).split("&")
	var signature := done[0]
	var aura_signature := done[1] if done.size() > 1 else ""
	await get_tree().create_timer(0.5).timeout
	# PBZ-056: the replicated ledger reaches the host's tables (published at most every 250 ms); PBZ-058: the auras too.
	var deadline := Time.get_ticks_msec() + 3000
	while (_ledger_signature() != signature or _aura_signature() != aura_signature) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_log("chains: my ledger %s" % _ledger_signature())
	# PBZ-132 (UI-07): the host's character on this peer shows the host's replicated aura tier.
	if not await _step("chains: the host's character shows its aura tier (%d)" % Auras.tier_of(host), func() -> bool:
			var effect := proxy.get_node_or_null("Aura") as AuraEffect
			var shown := effect.tier if effect != null and not effect.is_queued_for_deletion() else 0
			return shown == Auras.tier_of(host) and proxy.aura_tier == Auras.tier_of(host), 5): return false
	if not await _step("chains: the host's marker kicked with its shots (%d); mine flinched at hits (%d)" % [anim.kick, anim.flinch],
			func() -> bool: return int(anim.kick) >= 3 and int(anim.flinch) >= 3, 1): return false
	_mark("chains_report", "%s|%s|%d|%s|%s|%d/%d|%s|%d" % [",".join(PackedStringArray(kills)), ",".join(PackedStringArray(deaths)), int(Combat.stats.bad_announcements),
		_ledger_signature(), ",".join(PackedStringArray(feedback_lines)), int(CombatFeedback.stats.duplicates), int(CombatFeedback.stats.bad), _aura_signature(),
		my_tier_ups[0]])
	return true


## The aim point of one chain-duel shot: the target's head (h) or torso (b), or 2.5 m beside its
## torso along the lane's side axis (x, a miss).
func _chains_point(target: PlayerCharacter, shot: String, head: float) -> Vector3:
	var height := head if shot == "h" else CHAINS_TORSO
	return target.global_position + Vector3.UP * height + (Vector3(0, 0, 2.5) if shot == "x" else Vector3.ZERO)


## PBZ-044 (CMB-07): the host fires a burst of 10 at 20 shots/s (SHOT_SOAK_LEVELS) at the client's
## torso, about three balls in the air at once. The fifth hit eliminates it; at that moment the test
## puts the new life straight back on the lane, so the balls already in flight (fired at the dead
## life) hit it. They must be stale (never counted), the client's life grows by exactly one, the burst
## eliminates once and any later hit starts a new chain at one.
func _chains_burst(me: PlayerCharacter, proxy: PlayerCharacter, client: String, kills: Array, deaths: Array, chain_log: Dictionary,
		resolved: Dictionary) -> bool:
	var mine := me.user_id
	Builds.set_levels(mine, SHOT_SOAK_LEVELS)
	Markers.host_refill(mine)
	WorldSync.teleport_player(mine, HITS_HOST_POS, -PI / 2.0)
	WorldSync.teleport_player(client, HITS_CLIENT_POS, PI / 2.0)
	if not await _step("chains burst: both placed, 20 shots/s", func() -> bool:
			return me.global_position.distance_to(HITS_HOST_POS) < 0.3 and proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.3 \
			and is_equal_approx(me.loadout.fire_rate(), 20.0), 5): return false
	await get_tree().create_timer(0.5).timeout
	chain_log.erase(mine)
	var kills_before := kills.size()
	var life_before := GameState.life_of(client)
	var stale_before := int(Combat.stats.stale_hits)
	var hits_before := int(Combat.stats.enemy_hits)
	var resolved_before := int(resolved.get(mine, 0))
	var replace := func(victim: String, _attacker: String, _cause: StringName, _event: int) -> void:
		if victim == client:
			WorldSync.teleport_player(client, HITS_CLIENT_POS, PI / 2.0)  # the next life, straight back in the line of fire
	Combat.eliminated.connect(replace)
	var fired_before := Markers.local_fired
	var start := Time.get_ticks_msec()
	while Markers.local_fired - fired_before < 10 and Time.get_ticks_msec() < start + 3000:
		_aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO)
		me.input.fire = Time.get_ticks_msec() > start + 200
		await get_tree().physics_frame
	me.input.fire = false
	var fired := Markers.local_fired - fired_before
	var all_resolved := await _step("chains burst: every shot resolved", func() -> bool:
			return int(resolved.get(mine, 0)) - resolved_before >= fired, 4)
	Combat.eliminated.disconnect(replace)
	var trail: Array = chain_log.get(mine, [])
	var stale := int(Combat.stats.stale_hits) - stale_before
	var hits := int(Combat.stats.enemy_hits) - hits_before
	_log("chains burst: %d shots; chain %s; %d enemy hits, %d stale; eliminations %s; client life %d -> %d" % [fired, str(trail), hits, stale,
		str(kills.slice(kills_before)), life_before, GameState.life_of(client)])
	var fresh := trail.slice(5)
	var fresh_ok := true
	for i in fresh.size():
		fresh_ok = fresh_ok and fresh[i] == "%d/0" % (i + 1)
	return all_resolved and await _step("chains burst: one elimination at the fifth hit; balls fired at the dead life stale; later hits a new chain", func() -> bool:
			return fired == 10 and kills.size() == kills_before + 1 and str(kills[-1]).begins_with("%s>%s:hits#" % [mine, client]) \
			and trail.slice(0, 5) == ["1/0", "2/0", "3/0", "4/0", "5/0!"] and fresh_ok and stale >= 1 and hits + stale == fired \
			and GameState.life_of(client) == life_before + 1 and int(Combat.stats.duplicate_deaths) == 0 and deaths.size() == kills.size(), 1)


# --- PBZ-045/046: knockback from hits (CMB-10 to CMB-12) --------------------------------------------

## [name, host position, shots, host Knockback level, client Resistance level]: sideways from the
## lane; downward from 6 m above the host's lane spot (fired while falling); upward crouched 2 m
## from the client, aiming at its head; PBZ-046: sideways with purchased levels (BALANCE.md §4 table:
## 200, 50, 100 and 150 % of the base).
const KNOCK_PHASES := [["sideways", Vector3(-5, 0, 36), 3, 0, 0], ["downward", Vector3(-5, 6, 36), 1, 0, 0], ["upward", Vector3(3, 0, 36), 1, 0, 0],
	["force 4", Vector3(-5, 0, 36), 1, 4, 0], ["resistance 4", Vector3(-5, 0, 36), 1, 0, 4], ["force 4 resistance 4", Vector3(-5, 0, 36), 1, 4, 4],
	["force 8 resistance 4", Vector3(-5, 0, 36), 1, 8, 4]]


## PBZ-045 (CMB-10, CMB-11): the host fires single shots at the standing client (re-placed on the
## lane before each, its chain cleared so the five-hit rule never eliminates it). Every impact
## pushes the client by exactly the impact for the phase's levels (the base 5 m/s without levels,
## the same for every hit; PBZ-046, CMB-12: scaled by the host's Knockback and the client's
## Resistance level) along the ball's velocity at the contact: sideways mostly +x, downward with a clear negative and upward with a
## positive vertical part. The client applies exactly the changes the host sent; after the last
## sideways push its own resting position and the host's view of it agree, without corrections.
func _host_knock() -> bool:
	if not await _host_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	var velocities: Array = []  # ball velocity at each contact with the client
	var sent: Array = []  # velocity changes the host sent to the client
	Projectiles.flight_ended.connect(func(user: String, _seq: int, result: Dictionary) -> void:
		if user == mine and str(result.get("target", "")) == client:
			velocities.append(result.get("velocity", Vector3.ZERO)))
	Combat.knocked.connect(func(attacker: String, target: String, dv: Vector3) -> void:
		if attacker == mine and target == client:
			sent.append(dv))
	Builds.set_levels(mine, HITS_LEVELS)
	Markers.host_refill(mine)
	var corrections := int(WorldSync.stats.corrections)
	var config := PlayerConfig.load_default()
	var head := config.standing_height - config.stickman().head_radius
	var ok := true
	for phase: Array in KNOCK_PHASES:
		var base := Balance.active().safe_impact_delta_v(int(phase[3]), int(phase[4]))
		var host_levels := HITS_LEVELS.duplicate()
		if int(phase[3]) > 0:
			host_levels[BalanceIds.Upgrade.KNOCKBACK] = int(phase[3])
		Builds.set_levels(mine, host_levels)
		Builds.set_levels(client, {BalanceIds.Upgrade.RESISTANCE: int(phase[4])} if int(phase[4]) > 0 else {})
		for k in int(phase[2]):
			Combat.chains.interrupt(mine)  # fixture: the five-hit rule must not eliminate the target here
			WorldSync.teleport_player(client, HITS_CLIENT_POS, PI / 2.0)
			WorldSync.teleport_player(mine, phase[1], -PI / 2.0)
			me.input.crouch = phase[0] == "upward"  # after the teleport, which releases a held crouch
			if not await _step("knock %s %d: client at rest on the lane" % [phase[0], k + 1], func() -> bool:
					return proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.1 and proxy.velocity.length() < 0.05, 5): return false
			if phase[0] == "sideways" and k == 0:
				_mark("knock_ready")
			await get_tree().create_timer(0.4 if phase[0] == "upward" else 0.1).timeout  # crouched before the upward shot
			var before := sent.size()
			var height := head if phase[0] == "upward" else CHAINS_TORSO
			var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * height))
			if not await _step("knock %s %d: the hit pushed the client" % [phase[0], k + 1], func() -> bool:
					return seq >= 0 and sent.size() > before and velocities.size() == sent.size(), 3): return false
			var dv: Vector3 = sent[-1]
			var expect: Vector3 = (velocities[-1] as Vector3).normalized() * base
			var aligned := dv.distance_to(expect) < 0.001 and absf(dv.length() - base) < 0.001
			var direction_ok := false
			match str(phase[0]):
				"downward": direction_ok = dv.y < -0.3 * base and dv.x > 0.0
				"upward": direction_ok = dv.y > 0.1 * base and dv.x > 0.0
				_: direction_ok = dv.x > 0.95 * base and absf(dv.z) < 0.05 * base  # sideways, with or without levels
			_log("knock %s %d: ball %s at the contact, pushed %s (%.3f m/s); shooter feet %s, eye %s, crouch %.2f" % [phase[0], k + 1,
				str(velocities[-1]), str(dv), dv.length(), str(me.global_position), str(me.crosshair_transform().origin), me.crouch_amount])
			ok = await _step("knock %s %d: the impact for the levels (%.2f m/s) along the ball's incoming direction" % [phase[0], k + 1, base], func() -> bool:
					return aligned and direction_ok, 1) and ok
			if phase[0] == "sideways" and k == int(phase[2]) - 1:
				if not await _step("knock: the client slides to rest after the push", func() -> bool:
						return proxy.global_position.x > HITS_CLIENT_POS.x + 0.5 and proxy.velocity.length() < 0.05, 4): return false
				await get_tree().create_timer(0.5).timeout
				_mark("knock_where")
				var where := (await _mark_wait("knock_here", 20)).split(",")
				var own := Vector3(float(where[0]), float(where[1]), float(where[2])) if where.size() == 3 else Vector3.INF
				_log("knock: client at %s by its own simulation, %s in the host's view" % [str(own), str(proxy.global_position)])
				ok = await _step("knock: the client's own position and the host's view agree", func() -> bool:
						return own.distance_to(proxy.global_position) < 0.1, 1) and ok
	me.input.crouch = false
	_mark("knock_done")
	var report := (await _mark_wait("knock_applied", 20)).split(";", false)
	var applied_ok := report.size() == sent.size()
	for i in mini(report.size(), sent.size()):
		var parts := report[i].split(",")
		applied_ok = applied_ok and parts.size() == 3 and Vector3(float(parts[0]), float(parts[1]), float(parts[2])).distance_to(sent[i]) < 0.001
	_log("knock: client applied %s; host sent %s; corrections %d -> %d; %s" % [str(report), str(sent), corrections, WorldSync.stats.corrections, Combat.describe()])
	return ok and await _step("knock: the client applied exactly the pushes the host sent; no correction", func() -> bool:
			return applied_ok and sent.size() == 9 and int(WorldSync.stats.corrections) == corrections, 1)


func _client_knock() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var applied := PackedStringArray()
	me.impulsed.connect(func(dv: Vector3, _clamped: bool) -> void: applied.append("%.5f,%.5f,%.5f" % [dv.x, dv.y, dv.z]))
	await _mark_wait("knock_ready", 60)
	await _mark_wait("knock_where", 60)
	var at := me.global_position
	_mark("knock_here", "%.4f,%.4f,%.4f" % [at.x, at.y, at.z])
	await _mark_wait("knock_done", 60)
	await get_tree().create_timer(0.5).timeout
	_mark("knock_applied", ";".join(applied))
	return true


# --- PBZ-158: firing while pushed (shot origin, CMB-08, NET-12) -------------------------------------

## PBZ-158: pushes straight up (m/s, under max_impact_delta_v; the host returns the client to the lane
## before the next one) and how long the client holds fire after receiving each one. At 20 m/s the
## copy's lag stays just inside the 2 m tolerance (measured: no shot needed the latest state).
const PUSHFIRE_DV := Vector3(0.0, 40.0, 0.0)
const PUSHFIRE_PUSHES := 4
const PUSHFIRE_HOLD_MSEC := 500


## PBZ-158: a pushed shooter's owner is ahead of the host's copy for the interpolation delay, and
## until the copy shows the push its speed widens nothing: at 40 m/s some origins lie more than the
## 2 m tolerance from the copy. The host pushes the resting client straight up four times; the
## client holds fire at 20 shots/s for half a second after receiving each push. Pass: every shot
## accepted (none refused), at least one of them only through the owner's latest accepted state
## (Markers.origin_from_report: without it, refused as implausible), every accepted shot resolved
## once; and a forged request 60 m from the client still refused as BAD_ORIGIN.
func _host_pushfire() -> bool:
	if not await _host_until_active(): return false
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	Builds.set_levels(client, SHOT_SOAK_LEVELS)
	Markers.host_refill(client)
	var accepted := [0]
	var refused: Array[String] = []
	var resolved := {}
	Markers.shot_fired.connect(func(user: String, _shot: Dictionary) -> void:
		if user == client:
			accepted[0] += 1)
	Markers.shot_refused.connect(func(user: String, _seq: int, reason: int) -> void:
		if user == client:
			refused.append(ShotClock.refusal_text(reason)))
	Projectiles.shot_resolved.connect(func(user: String, seq: int, _result: Dictionary) -> void:
		if user == client:
			resolved[seq] = int(resolved.get(seq, 0)) + 1)
	var from_report := Markers.origin_from_report
	_mark("pushfire_ready")
	if (await _mark_wait("pushfire_armed", 60)) == "null": return false
	for k in PUSHFIRE_PUSHES:
		WorldSync.teleport_player(client, HITS_CLIENT_POS, PI / 2.0)
		if not await _step("push %d: client at rest on the lane" % (k + 1), func() -> bool:
				return proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.1 and proxy.velocity.length() < 0.05, 5): return false
		await get_tree().create_timer(0.3).timeout
		if not await _step("push %d sent" % (k + 1), func() -> bool: return WorldSync.apply_impulse(client, PUSHFIRE_DV) != Vector3.ZERO, 1): return false
		await get_tree().create_timer(1.2).timeout
	_mark("pushfire_stop")
	var fired := int(await _mark_wait("pushfire_fired", 30))
	if not await _step("every flight ended", func() -> bool: return Projectiles._flights.is_empty(), 15): return false
	var via_report := Markers.origin_from_report - from_report
	_log("pushfire: %d pushes of %s m/s; client fired %d, accepted %d (%d only near its latest state), refused %s; results %d (%d duplicated)" % [
		PUSHFIRE_PUSHES, str(PUSHFIRE_DV), fired, accepted[0], via_report, str(refused), resolved.size(), resolved.values().filter(func(c: int) -> bool: return c > 1).size()])
	if not await _step("pushed shooter: every shot accepted, some only near its latest state, each resolved once", func() -> bool:
			return (refused.is_empty() and fired > 0 and accepted[0] == fired and via_report > 0 and resolved.size() == fired
				and resolved.values().all(func(c: int) -> bool: return c == 1)), 1): return false
	# The forged origin is still refused.
	_mark("pushfire_forge")
	if not await _step("forged origin 60 m away refused", func() -> bool: return refused.has(ShotClock.refusal_text(ShotClock.Refusal.BAD_ORIGIN)), 10): return false
	_mark("pushfire_done")
	return await _step("client left", func() -> bool: return Session.roster.size() == 1, 30)


func _client_pushfire() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var hold_until := [0]
	me.impulsed.connect(func(_dv: Vector3, _clamped: bool) -> void: hold_until[0] = Time.get_ticks_msec() + PUSHFIRE_HOLD_MSEC)
	if (await _mark_wait("pushfire_ready", 60)) == "null": return false
	if not await _step("build replicated", func() -> bool: return is_equal_approx(me.loadout.fire_rate(), 20.0), 10): return false
	var before := Markers.local_fired
	var stop := _dir().path_join("mark_pushfire_stop.txt")
	_mark("pushfire_armed")
	while not FileAccess.file_exists(stop):
		me.input.fire = Time.get_ticks_msec() < int(hold_until[0])
		me.pitch = 0.0
		await get_tree().physics_frame
	me.input.fire = false
	_mark("pushfire_fired", str(Markers.local_fired - before))
	if (await _mark_wait("pushfire_forge", 30)) == "null": return false
	var eye := me.aim_transform().origin
	Markers._rpc_fire.rpc_id(1, Markers._seq + 10, roundi(Session.host_msec()), eye + Vector3(0, 0, 60), -me.global_transform.basis.z)
	if (await _mark_wait("pushfire_done", 30)) == "null": return false
	await Session.leave()
	return true


# --- PBZ-047: friendly knockback (CMB-13) ------------------------------------------------------------

## [name, host position, shots, aim at the head, host crouched, host Knockback level]: more body hits
## than the five-hit rule and more headshots than the three-headshot rule, an upward boost from 2 m
## below the head, and a boost with purchased force (200 % of the base).
const FRIENDLY_PHASES := [["body", Vector3(-5, 0, 36), 6, false, false, 0], ["head", Vector3(-5, 0, 36), 4, true, false, 0],
	["boost", Vector3(3, 0, 36), 1, true, true, 0], ["force 4", Vector3(-5, 0, 36), 1, false, false, 4]]


## PBZ-047 (GAME.md §4.3, CMB-13): host and client are teammates. The host fires single shots at
## the standing client (re-placed on the lane before each; its chain is never cleared here). Every
## impact pushes the client by exactly the shared formula along the ball's velocity at the contact
## (the boost upwards), and none counts: after six body hits and four headshots the host holds no
## chain, nobody is eliminated, the client keeps its life and receives no elimination; every hit is
## a friendly hit. The client applies exactly the pushes the host sent.
func _host_friendly() -> bool:
	if not await _host_until_active(true): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	var kinds: Array = []  # result kind of each contact with the client
	var velocities: Array = []
	var sent: Array = []
	var announced: Array = []
	Projectiles.flight_ended.connect(func(user: String, _seq: int, result: Dictionary) -> void:
		if user == mine and str(result.get("target", "")) == client:
			kinds.append(int(result.get("kind", -1)))
			velocities.append(result.get("velocity", Vector3.ZERO)))
	Combat.knocked.connect(func(attacker: String, target: String, dv: Vector3) -> void:
		if attacker == mine and target == client:
			sent.append(dv))
	Combat.eliminated.connect(func(victim: String, _attacker: String, _cause: StringName, _event: int) -> void: announced.append(victim))
	Builds.set_levels(mine, HITS_LEVELS)
	Markers.host_refill(mine)
	var friendly_before := int(Combat.stats.friendly_hits)
	var life := GameState.life_of(client)
	var config := PlayerConfig.load_default()
	var head := config.standing_height - config.stickman().head_radius
	var total := 0
	var ok := await _step("friendly: host and client are teammates", func() -> bool: return Groups.are_teammates(mine, client), 1)
	for phase: Array in FRIENDLY_PHASES:
		var base := Balance.active().safe_impact_delta_v(int(phase[5]), 0)
		var host_levels := HITS_LEVELS.duplicate()
		if int(phase[5]) > 0:
			host_levels[BalanceIds.Upgrade.KNOCKBACK] = int(phase[5])
		Builds.set_levels(mine, host_levels)
		for k in int(phase[2]):
			WorldSync.teleport_player(client, HITS_CLIENT_POS, PI / 2.0)
			WorldSync.teleport_player(mine, phase[1], -PI / 2.0)
			me.input.crouch = bool(phase[4])  # after the teleport, which releases a held crouch
			if not await _step("friendly %s %d: client at rest on the lane" % [phase[0], k + 1], func() -> bool:
					return proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.1 and proxy.velocity.length() < 0.05, 5): return false
			if total == 0:
				_mark("friendly_ready")
			await get_tree().create_timer(0.4 if bool(phase[4]) else 0.1).timeout
			var before := sent.size()
			var height: float = head if bool(phase[3]) else CHAINS_TORSO
			var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * height))
			if not await _step("friendly %s %d: the hit pushed the teammate" % [phase[0], k + 1], func() -> bool:
					return seq >= 0 and sent.size() > before and velocities.size() == sent.size(), 3): return false
			total += 1
			var dv: Vector3 = sent[-1]
			var expect: Vector3 = (velocities[-1] as Vector3).normalized() * base
			var kind_ok := int(kinds[-1]) == (ProjectileFlight.Kind.HEAD if bool(phase[3]) else ProjectileFlight.Kind.BODY)
			var direction_ok := (dv.y > 0.1 * base and dv.x > 0.0) if phase[0] == "boost" else (dv.x > 0.95 * base and absf(dv.z) < 0.05 * base)
			_log("friendly %s %d: %s, ball %s at the contact, pushed %s (%.3f m/s)" % [phase[0], k + 1,
				"head" if int(kinds[-1]) == ProjectileFlight.Kind.HEAD else "body", str(velocities[-1]), str(dv), dv.length()])
			ok = await _step("friendly %s %d: the shared formula (%.2f m/s) along the ball's incoming direction" % [phase[0], k + 1, base], func() -> bool:
					return dv.distance_to(expect) < 0.001 and absf(dv.length() - base) < 0.001 and kind_ok and direction_ok, 1) and ok
	me.input.crouch = false
	ok = await _step("friendly: every hit was a friendly hit; no chain, no elimination, the client keeps its life", func() -> bool:
			return (int(Combat.stats.friendly_hits) - friendly_before == total and Combat.chains.chain_of(mine).is_empty()
				and announced.is_empty() and int(Combat.stats.eliminations) == 0 and GameState.life_of(client) == life), 3) and ok
	_mark("friendly_done")
	var report := (await _mark_wait("friendly_applied", 20)).split("|")
	var applied := report[0].split(";", false)
	var applied_ok := applied.size() == sent.size()
	for i in mini(applied.size(), sent.size()):
		var parts := applied[i].split(",")
		applied_ok = applied_ok and parts.size() == 3 and Vector3(float(parts[0]), float(parts[1]), float(parts[2])).distance_to(sent[i]) < 0.001
	_log("friendly: client applied %s; host sent %s; client report %s; %s" % [str(applied), str(sent), report[1] if report.size() > 1 else "?", Combat.describe()])
	return ok and await _step("friendly: the client applied exactly the pushes the host sent and saw no elimination", func() -> bool:
			return applied_ok and sent.size() == total and total == 12 and report.size() > 1 and report[1] == "eliminations 0", 1)


func _client_friendly() -> bool:
	if not await _client_until_active(true): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var applied := PackedStringArray()
	var seen: Array = []
	me.impulsed.connect(func(dv: Vector3, _clamped: bool) -> void: applied.append("%.5f,%.5f,%.5f" % [dv.x, dv.y, dv.z]))
	Combat.eliminated.connect(func(victim: String, _attacker: String, _cause: StringName, _event: int) -> void: seen.append(victim))
	await _mark_wait("friendly_ready", 60)
	await _mark_wait("friendly_done", 90)
	await get_tree().create_timer(0.5).timeout
	_mark("friendly_applied", "%s|eliminations %d" % [";".join(applied), seen.size()])
	return true


# --- PBZ-048: self-hits (CMB-14) -------------------------------------------------------------------

## Where both stand while a ball is up: the shooter on the lane facing +x, the other player aside.
const SELF_SHOOTER_POS := Vector3(-5, 0, 36)
const SELF_ASIDE_POS := Vector3(-12, 0, 30)
const SELF_PITCH_DEG := 85.0


## Host: the feet position at which the descending ball `seq` of `user` passes through the head
## centre of a standing player (Vector3.INF when the flight is unknown).
func _self_landing(user: String, seq: int) -> Vector3:
	var config := PlayerConfig.load_default()
	for flight: ProjectileFlight in Projectiles._flights:
		if flight.user == user and flight.seq == seq:
			var rise := SELF_SHOOTER_POS.y + config.stickman().head_center_height(config.standing_height) - flight.origin.y
			var gy := -flight.gravity.y
			var t := (flight.velocity.y + sqrt(maxf(0.0, flight.velocity.y * flight.velocity.y - 2.0 * gy * rise))) / gy
			var at := flight.position_at(flight.stamp + t * 1000.0)
			return Vector3(at.x, SELF_SHOOTER_POS.y, at.z)
	return Vector3.INF


## PBZ-048 (GAME.md §4.3, CMB-14): first the host, then the client fires one ball at 85° from the
## lane; the host then moves the shooter under the ball's descent (its pose history restarts). The
## ball comes back on the shooter's head: one self-hit, pushing the shooter by exactly the shared
## formula (its own levels) along the ball's velocity at the contact (downwards); a SELF outcome:
## counted once, no elimination, the shooter keeps its life. Before it, the shooter hits the other
## player twice: the self-hit interrupts that chain. The client applies exactly the push sent to it.
func _host_self() -> bool:
	if not await _host_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var ends: Dictionary = {}  # user -> flight results on itself
	var pushes: Dictionary = {}  # user -> velocity changes sent to itself by its own ball
	Projectiles.flight_ended.connect(func(user: String, seq: int, result: Dictionary) -> void:
		_log("self: ball %d of %s ended %s at %s on '%s'" % [seq, _role_of(user, mine), ProjectileFlight.KIND_NAMES[int(result.kind)],
			str(result.get("point", Vector3.ZERO)), _role_of(str(result.get("target", "")), mine) if str(result.get("target", "")) != "" else ""])
		if str(result.get("target", "")) == user:
			ends[user] = ends.get(user, []) + [result])
	Combat.knocked.connect(func(attacker: String, target: String, dv: Vector3) -> void:
		if attacker == target:
			pushes[target] = pushes.get(target, []) + [dv])
	var announced: Array = []
	Combat.eliminated.connect(func(victim: String, _attacker: String, _cause: StringName, _event: int) -> void: announced.append(victim))
	var ok := true
	for shooter: String in [mine, client]:
		var other := client if shooter == mine else mine
		Builds.set_levels(shooter, HITS_LEVELS)
		Markers.host_refill(shooter)
		var life := GameState.life_of(shooter)
		var self_hits := int(Combat.stats.self_hits)
		# Two enemy hits first (without pushes, so the target stays put): the chain the self-hit must interrupt.
		Combat.knockback_enabled = false
		WorldSync.teleport_player(shooter, HITS_HOST_POS, -PI / 2.0)
		WorldSync.teleport_player(other, HITS_CLIENT_POS, PI / 2.0)
		var proxy := WorldSync.players[other] as PlayerCharacter
		if not await _step("self %s: both on the lane" % _role_of(shooter, mine), func() -> bool:
				return proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.1 and proxy.velocity.length() < 0.05, 5): return false
		if shooter == mine:
			for k in 2:
				await get_tree().create_timer(0.3).timeout
				await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO))
		else:
			_mark("self_chain")
			await _mark_wait("self_chained", 30)
		if not await _step("self %s: the shooter holds a chain of two hits" % _role_of(shooter, mine), func() -> bool:
				return int(Combat.chains.chain_of(shooter).get("hits", 0)) == 2, 5): return false
		Combat.knockback_enabled = true
		# The ball at 85°, then the shooter waits under its descent.
		var slow := HITS_LEVELS.duplicate()
		slow.erase(BalanceIds.Upgrade.BARREL_TIER)  # the starting barrel (24 m/s): back within the ball's lifetime
		Builds.set_levels(shooter, slow)
		Markers.host_refill(shooter)
		WorldSync.teleport_player(shooter, SELF_SHOOTER_POS, -PI / 2.0)
		WorldSync.teleport_player(other, SELF_ASIDE_POS, 0.0)
		await get_tree().create_timer(0.4).timeout
		var seq := -1
		if shooter == mine:
			seq = await _fire_once(me, func() -> void:
				me.rotation.y = -PI / 2.0
				me.pitch = deg_to_rad(SELF_PITCH_DEG))
		else:
			_mark("self_fire")
			seq = int(await _mark_wait("self_fired", 30))
		if not await _step("self %s: ball %d in flight" % [_role_of(shooter, mine), seq], func() -> bool:
				return seq >= 0 and _self_landing(shooter, seq).is_finite(), 3):
			_log("self: flights %s; %s; %s" % [str(Projectiles._flights.map(func(f: ProjectileFlight) -> String: return "%s/%d" % [_role_of(f.user, mine), f.seq])),
				Projectiles.describe(), Markers.describe()])
			return false
		var feet := _self_landing(shooter, seq)
		await get_tree().create_timer(0.3).timeout
		WorldSync.teleport_player(shooter, feet, 0.0)
		_log("self %s: ball %d fired up at %.0f°, the shooter waits at %s" % [_role_of(shooter, mine), seq, SELF_PITCH_DEG, str(feet)])
		if not await _step("self %s: the ball came back on its shooter" % _role_of(shooter, mine), func() -> bool:
				return ends.has(shooter) and pushes.has(shooter), 8): return false
		var hit: Dictionary = ends[shooter][-1]
		var dv: Vector3 = pushes[shooter][-1]
		var base := Balance.active().safe_impact_delta_v(0, 0)
		var expect: Vector3 = (hit.velocity as Vector3).normalized() * base
		_log("self %s: %s, ball %s at the contact, pushed %s (%.3f m/s); %s" % [_role_of(shooter, mine),
			ProjectileFlight.KIND_NAMES[int(hit.kind)], str(hit.velocity), str(dv), dv.length(), Combat.describe()])
		ok = await _step("self %s: one self-hit on the head, the shared formula along the falling ball" % _role_of(shooter, mine), func() -> bool:
				return (ends[shooter].size() == 1 and pushes[shooter].size() == 1 and int(hit.kind) == ProjectileFlight.Kind.HEAD
					and dv.distance_to(expect) < 0.001 and dv.y < -0.9 * base), 1) and ok
		ok = await _step("self %s: a SELF outcome: chain interrupted, no elimination, same life" % _role_of(shooter, mine), func() -> bool:
				return (int(Combat.stats.self_hits) == self_hits + 1 and Combat.chains.chain_of(shooter).is_empty()
					and announced.is_empty() and GameState.life_of(shooter) == life), 3) and ok
	_mark("self_done")
	var report := (await _mark_wait("self_applied", 20)).split(";", false)
	var applied_ok := report.size() == 1 and pushes.has(client)
	if applied_ok:
		var parts := report[0].split(",")
		applied_ok = parts.size() == 3 and Vector3(float(parts[0]), float(parts[1]), float(parts[2])).distance_to(pushes[client][0]) < 0.001
	_log("self: the client applied %s; sent %s" % [str(report), str(pushes.get(client, []))])
	return ok and await _step("self: the client applied exactly the push its own ball gave it", func() -> bool:
			return applied_ok and int(Combat.stats.self_knockbacks) == 2, 1)


func _role_of(user: String, host_user: String) -> String:
	return "host" if user == host_user else "client"


func _client_self() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var applied := PackedStringArray()
	me.impulsed.connect(func(dv: Vector3, _clamped: bool) -> void: applied.append("%.5f,%.5f,%.5f" % [dv.x, dv.y, dv.z]))
	var host := ""
	for user: String in WorldSync.players:
		if user != Session.local_user_id():
			host = user
	var proxy := WorldSync.players[host] as PlayerCharacter
	await _mark_wait("self_chain", 120)
	applied.clear()  # the host's two hits pushed this player; only its own ball counts below
	for k in 2:
		await get_tree().create_timer(0.3).timeout
		await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO))
	_mark("self_chained")
	await _mark_wait("self_fire", 30)
	var seq := await _fire_once(me, func() -> void:
		me.rotation.y = -PI / 2.0
		me.pitch = deg_to_rad(SELF_PITCH_DEG))
	_mark("self_fired", str(seq))
	await _mark_wait("self_done", 30)
	await get_tree().create_timer(0.5).timeout
	_mark("self_applied", ";".join(applied))
	return true


# --- PBZ-049: environmental attribution (CMB-15 to CMB-17) -----------------------------------------

## The graybox east perimeter wall (x 48..49, top 8 m): the client stands on it, the void beyond.
const FALLS_EDGE_POS := Vector3(48.7, 8, 0)
const FALLS_WALL_POS := Vector3(48.5, 8, 4)
const FALLS_OUT_POS := Vector3(53, 8, 4)
## [name, host position, host Knockback level, seconds on the wall after the hit before the host
## drops the client outside (-1: the push itself throws it off), credited]
const FALLS_PHASES := [["knocked off", Vector3(44, 9, 0), 4, -1.0, true], ["off within the window", Vector3(48.5, 8, -4), 0, 1.0, true],
	["recovered first", Vector3(48.5, 8, -4), 0, 4.0, false]]


## PBZ-049 (GAME.md §4.4, CMB-15 to CMB-17): the client stands on top of the east perimeter wall.
## (1) The host, in the air beside it, knocks it off into the void: credited to the host. (2) A hit
## pushes it along the wall top; one second later the host drops it outside: still credited (no
## short timeout). (3) The same, but it stands on the wall more than the 3 s recovery time first:
## its attribution clears and the death is uncredited. Every death is one void elimination of one
## life with its own event; the client receives the same three announcements.
func _host_falls() -> bool:
	if not await _host_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	var deaths: Array = []
	Combat.eliminated.connect(func(victim: String, attacker: String, cause: StringName, event: int) -> void:
		deaths.append([victim, attacker, String(cause), event]))
	var hits := [0]
	Combat.knocked.connect(func(attacker: String, target: String, _dv: Vector3) -> void:
		if attacker == mine and target == client:
			hits[0] += 1)
	Markers.host_refill(mine)
	var ok := true
	var expected: Array = []
	for phase: Array in FALLS_PHASES:
		var levels := HITS_LEVELS.duplicate()
		if int(phase[2]) > 0:
			levels[BalanceIds.Upgrade.KNOCKBACK] = int(phase[2])
		Builds.set_levels(mine, levels)
		var spot: Vector3 = FALLS_EDGE_POS if float(phase[3]) < 0.0 else FALLS_WALL_POS
		WorldSync.teleport_player(client, spot, PI / 2.0)
		if not await _step("falls %s: the client stands on the wall" % phase[0], func() -> bool:
				return proxy.global_position.distance_to(spot) < 0.1 and proxy.velocity.length() < 0.05 and proxy.grounded, 5): return false
		# Then the host: in the air beside the wall (it fires while falling) or on the wall top.
		WorldSync.teleport_player(mine, phase[1], -PI / 2.0 if float(phase[3]) < 0.0 else 0.0)
		if float(phase[3]) >= 0.0:
			await get_tree().create_timer(0.3).timeout
		if expected.is_empty():
			_mark("falls_ready")
		var life := GameState.life_of(client)
		var voids: int = WorldSync.stats.void_eliminations
		var before := int(hits[0])
		var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO))
		if not await _step("falls %s: the host's ball pushed the client" % phase[0], func() -> bool: return seq >= 0 and int(hits[0]) > before, 3): return false
		if float(phase[3]) >= 0.0:
			if not await _step("falls %s: the client is attributed to the host" % phase[0], func() -> bool:
					return Combat.attribution.attacker_of(client, life) == mine, 1): return false
			# Measured from the hit's authoritative host time: _step polls every 0.1 s, so a local
			# stamp taken after noticing the hit could make an exact 3 s clear look early (M03 checkpoint).
			var hit_at := float(Combat.attribution.entry_of(client).get("at", Session.host_msec()))
			if not bool(phase[4]):
				if not await _step("falls %s: attribution cleared on the wall after the recovery time" % phase[0], func() -> bool:
						return Combat.attribution.attacker_of(client, life) == "", 8): return false
				var held := (Session.host_msec() - hit_at) / 1000.0
				_log("falls %s: attribution cleared %.2f s after the hit (stable_ground_seconds %.1f)" % [phase[0], held, Balance.active().stable_ground_seconds])
				ok = await _step("falls %s: not before the recovery time" % phase[0], func() -> bool:
						return held >= Balance.active().stable_ground_seconds, 1) and ok
			else:
				await get_tree().create_timer(float(phase[3])).timeout
				ok = await _step("falls %s: still attributed %.1f s after the hit" % [phase[0], phase[3]], func() -> bool:
						return Combat.attribution.attacker_of(client, life) == mine and proxy.grounded, 1) and ok
			WorldSync.teleport_player(client, FALLS_OUT_POS, PI / 2.0)
		var credited: String = mine if bool(phase[4]) else ""
		if not await _step("falls %s: one void death" % phase[0], func() -> bool:
				return WorldSync.stats.void_eliminations == voids + 1 and deaths.size() == expected.size() + 1, 8): return false
		var death: Array = deaths[-1]
		_log("falls %s: %s; %s" % [phase[0], str(death), Combat.describe()])
		ok = await _step("falls %s: %s, a new life" % [phase[0], "credited to the host" if credited != "" else "uncredited"], func() -> bool:
				return (death[0] == client and death[1] == credited and death[2] == "void" and int(death[3]) > 0
					and GameState.life_of(client) == life + 1 and Combat.attribution.attacker_of(client, life + 1) == ""), 2) and ok
		expected.append("%s:%s" % ["host" if credited != "" else "", death[3]])
	await get_tree().create_timer(0.5).timeout
	_mark("falls_done")
	var seen := (await _mark_wait("falls_seen", 20)).strip_edges()
	_log("falls: the client saw %s; expected %s" % [seen, ",".join(expected)])
	return ok and await _step("falls: the client received the same three announcements", func() -> bool:
			return seen == ",".join(expected) and int(Combat.stats.environmental) == 3 and int(Combat.stats.environmental_credited) == 2, 1)


func _client_falls() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var seen := PackedStringArray()
	var host := ""
	for user: String in WorldSync.players:
		if user != Session.local_user_id():
			host = user
	Combat.eliminated.connect(func(victim: String, attacker: String, cause: StringName, event: int) -> void:
		if victim == Session.local_user_id() and cause == &"void":
			seen.append("%s:%d" % ["host" if attacker == host else attacker, event]))
	await _mark_wait("falls_ready", 60)
	await _mark_wait("falls_done", 90)
	_mark("falls_seen", ",".join(seen))
	return true


# --- PBZ-051: match phases (SES-01, SES-02) --------------------------------------------------------

## Short real phases for the duel (seconds) and two maps per cycle (developer test timings).
## The shop's 20 s are never reached: everyone readies (PBZ-067).
const PHASES_TIMINGS := {overview = 3.0, countdown = 1.0, round = 4.0, results = 1.5, shop = 20.0, maps = 2}
const PHASES_HOST_ORDER := "loading,overview,countdown,combat,results,shop,loading,overview,countdown,combat,results,cycle results"
## Without the loading entries: a client may report its second arena loaded before its phase
## state arrives (PBZ-179), so it may only see the overview.
const PHASES_SEEN_ORDER := "overview,countdown,combat,results,shop,overview,countdown,combat,results,cycle results"


## True once the match runs and players may move (PBZ-051: the live phase reached this peer).
func _match_live() -> bool:
	return Session.state == Session.State.ACTIVE and MatchPhases.controls_live()


## Seconds of scripted forward movement and fire; returns [distance moved, shots fired].
func _push_and_fire(me: PlayerCharacter, seconds: float) -> Array:
	var start := me.global_position
	var fired: int = Markers.local_fired
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		me.input.move = Vector2(0, 1)
		me.input.fire = true
		await get_tree().physics_frame
	me.input.move = Vector2.ZERO
	me.input.fire = false
	return [me.global_position.distance_to(start), Markers.local_fired - fired]


## PBZ-051 (GAME.md §3, BALANCE.md §2, SES-01, SES-02): a two-map cycle with short real phases.
## The match starts straight into the first round (no initial shop): loading, overview, countdown,
## combat, results, shop, then the second round and the cycle results, which wait. The host checks
## the order, the round and cycle ids, that every timed phase lasted exactly its length (chained
## deadlines) and was noticed within 0.1 s, that nobody moves or fires outside live play, that the
## client's forged shot before the start was refused (OUT_OF_ROUND) and its forged move corrected,
## and that the client saw the same phases with the same timers. Return to the lobby ends the match.
func _host_phases() -> bool:
	var seen: Array = []  # [phase, phase start (host ms), noticed (host ms), round in cycle, round serial, cycle]
	MatchPhases.phase_changed.connect(func(p: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void:
		seen.append([PhaseMachine.name_of(p), MatchPhases.machine.started_at, Session.host_msec(), GameState.ids.round_in_cycle,
			GameState.round_id(), GameState.ids.cycle]))
	var ended: Array = []
	MatchPhases.round_ended.connect(func(round_id: int) -> void: ended.append(round_id))
	# PBZ-059: each round's settlement at its authoritative end, with the result the tie rule expects
	# from the frozen scores.
	var settlements: Array = []  # [signature, result, expected result]
	MatchPhases.round_ended.connect(func(_round_id: int) -> void:
		settlements.append([_settlement_signature(), ScoreLedger.result, _expected_result()]))
	var settled_before: int = ScoreLedger.stats.settled
	var after_end_before: int = ScoreLedger.stats.after_end
	# PBZ-060: each round's rewards against BALANCE.md §10.1 applied to the frozen ledger.
	var expected_money := {}
	var reward_log: Array = []  # [round, mismatches, "user:participation/winner/fighter"...]
	Economy.rewards_paid.connect(func(round_id: int) -> void:
		var mismatches := 0
		var rows := PackedStringArray()
		for user: String in Session.roster:
			var expect := Economy.round_rewards(Balance.active(), ScoreLedger.round_winners().has(user),
				ScoreLedger.points(user) - ScoreLedger.stat(user, ScoreLedger.Stat.OBJECTIVE))
			mismatches += 0 if Economy.rewards.get(user, PackedInt32Array()) == expect else 1
			expected_money[user] = int(expected_money.get(user, 0)) + expect[0] + expect[1] + expect[2]
			rows.append("%s:%d/%d/%d" % [user, expect[0], expect[1], expect[2]])
		reward_log.append([round_id, mismatches, ",".join(rows)]))
	var refusals: Array = []
	Markers.shot_refused.connect(func(user: String, _seq: int, reason: int) -> void: refusals.append([user, reason]))
	var corrections: int = WorldSync.stats.corrections
	# PBZ-066: the client's purchases in the shop; the reward totals compare money plus spending.
	var spent := {}
	var shop_before: Dictionary = Shop.stats.duplicate()
	Shop.purchased.connect(func(user: String, _id: int, _level: int, price: int) -> void: spent[user] = int(spent.get(user, 0)) + price)
	var gross := func(user: String) -> int: return Economy.money(user) + int(spent.get(user, 0))
	# PBZ-052: upgrades granted in the lobby (a developer grant) never reach the first round.
	var granted := {}
	var grant := func() -> void:
		if Session.state == Session.State.LOBBY and Session.roster.size() == 2 and granted.is_empty():
			for user: String in Session.roster:
				granted[user] = Builds.set_levels(user, {BalanceIds.Upgrade.MARKER_TIER: 3, BalanceIds.Upgrade.JUMP_CHARGES: 1})
	Session.roster_changed.connect(grant)
	if not await _host_until_active(false, false): return false
	Session.roster_changed.disconnect(grant)
	var me := WorldSync.local_player()
	me.input.scripted = true
	var client := ""
	for user: String in Session.roster:
		if user != Session.local_user_id():
			client = user
	var ok := await _step("overview after the arena loaded (no initial shop)", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, 5)
	var start_loadout := Loadout.from_levels({})
	var equal := granted.size() == 2 and granted.values().all(func(v: Variant) -> bool: return bool(v))
	for user: String in Session.roster:
		var loadout := Builds.loadout(user)
		equal = equal and Builds.levels_of(user).is_empty() and loadout.describe() == start_loadout.describe() \
			and loadout.hopper_capacity() == start_loadout.hopper_capacity()
	_log("phases: builds granted in the lobby %s; at the first overview %s" % [str(granted), str(Builds.levels)])
	ok = await _step("phases: every player begins the first round with the starting build (no initial upgrades)", func() -> bool:
			return equal, 1) and ok
	ok = ok and not MatchPhases.controls_live() and not MatchPhases.fire_allowed(Session.host_msec())
	var held: Array = await _push_and_fire(me, 0.8)
	_log("phases: host during the overview moved %.3f m, fired %d" % held)
	ok = await _step("phases: the host cannot move or fire during the overview", func() -> bool:
			return float(held[0]) < 0.01 and int(held[1]) == 0, 1) and ok
	if not await _step("phases: combat", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.COMBAT, 10): return false
	var live: Array = await _push_and_fire(me, 1.0)
	_log("phases: host in combat moved %.2f m, fired %d" % live)
	ok = await _step("phases: the host moves and fires in combat", func() -> bool: return float(live[0]) > 1.0 and int(live[1]) > 0, 1) and ok
	# PBZ-059 (test fixture events through the ledger's host entry): a decisive score for the client
	# in round 1; in round 2 the same score for both, then one after the round's end.
	var injected := _inject_points(client, 50)
	# PBZ-067: the client's ready alone holds the shop; the host's, the last one, ends it at once,
	# long before its timer; the client's stale ready (an earlier phase) was refused.
	var shops_ended: int = MatchPhases.stats.shops_ended
	var ready_refused: int = Shop.stats.ready_refused
	if not await _step("phases: shop", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.SHOP, 10): return false
	var shop_serial := MatchPhases.machine.serial
	if not await _step("phases: the client is ready (PBZ-067)", func() -> bool: return Shop.ready_users.has(client), 12): return false
	await get_tree().create_timer(0.5).timeout
	var counts := Shop.ready_counts()
	var ready_line := Shop.ready_text()
	ok = await _step("phases: one player not ready holds the shop open", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.SHOP and MatchPhases.machine.serial == shop_serial and counts == Vector2i(1, 2)
				and not Shop.everyone_ready() and ready_line.contains("ready 1 of 2")), 1) and ok
	var shop_left := MatchPhases.left_ms()
	var host_ready := Shop.request_ready_state(true)
	ok = await _step("phases: the last player's ready ends the shop at once, once; the stale ready was refused (PBZ-067)", func() -> bool:
			return (host_ready == "" and MatchPhases.phase() != PhaseMachine.Phase.SHOP and int(MatchPhases.stats.shops_ended) - shops_ended == 1
				and shop_left > 10000.0 and int(Shop.stats.ready_refused) - ready_refused == 1 and Shop.ready_users.is_empty()), 1) and ok
	_log("phases: the shop ended with %.1f s left; %s" % [shop_left / 1000.0, Shop.describe()])
	if not await _step("phases: round 2 combat", func() -> bool:
			return GameState.ids.round_in_cycle == 1 and MatchPhases.phase() == PhaseMachine.Phase.COMBAT, 20): return false
	injected = _inject_points(Session.local_user_id(), 3) and _inject_points(client, 3) and injected
	if not await _step("phases: round 2 results", func() -> bool:
			return GameState.ids.round_in_cycle == 1 and MatchPhases.phase() == PhaseMachine.Phase.RESULTS, 10): return false
	var client_points := ScoreLedger.points(client)
	var late_refused := not _inject_points(client, 40) and ScoreLedger.points(client) == client_points
	if not await _step("phases: cycle results after two maps", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 40): return false
	var opponents := not Groups.config.teams_enabled or Groups.team_of(client) != Groups.team_of(Session.local_user_id())
	var cycle_lead := ScoreLedger.cycle_winners()
	var client_side: Variant = Groups.team_of(client) if Groups.config.teams_enabled else client
	_log("phases: settlements %s; opponents %s; late event refused %s; cycle leaders %s" % [str(settlements), str(opponents), str(late_refused),
		str(cycle_lead)])
	ok = await _step("phases: each round's scores froze at its end and were settled once by the tie rule", func() -> bool:
			return (injected and late_refused and settlements.size() == 2 and int(ScoreLedger.stats.settled) - settled_before == 2
				and int(ScoreLedger.stats.after_end) - after_end_before == 1
				and settlements.all(func(e: Array) -> bool: return int(e[1]) == int(e[2]))), 1) and ok
	var b := Balance.active()
	var me_user := Session.local_user_id()
	_log("phases: rewards %s; wallets %s; expected %s" % [str(reward_log), _wallet_signature(), str(expected_money)])
	ok = await _step("phases: each settled round paid participation to both, the winner bonus to the round's winners and the fighter reward, once (PBZ-060)", func() -> bool:
			return (reward_log.size() == 2 and reward_log.all(func(e: Array) -> bool: return int(e[1]) == 0)
				and gross.call(client) == int(expected_money.get(client, -1)) and gross.call(me_user) == int(expected_money.get(me_user, -1))
				and gross.call(client) >= 2 * b.participation_reward + b.winner_reward and gross.call(me_user) >= 2 * b.participation_reward
				and gross.call(client) > gross.call(me_user)), 1) and ok
	_log("phases: shop %s; client build %s; spent %s" % [Shop.describe(), str(Builds.levels_of(client)), str(spent)])
	ok = await _step("phases: the client's purchase in the shop was accepted once; its repeated message and a request during combat were refused (PBZ-066)", func() -> bool:
			return (Builds.level_of(client, BalanceIds.Upgrade.MARKER_TIER) == 1 and int(Shop.stats.accepted) - int(shop_before.accepted) == 1
				and int(Shop.stats.refused) - int(shop_before.refused) == 2 and spent.keys() == [client]
				and int(spent[client]) == b.next_price(BalanceIds.Upgrade.MARKER_TIER, 0)
				and Economy.purchases.get(client) == PackedInt32Array([BalanceIds.Upgrade.MARKER_TIER, 1]) and Economy.audit()), 1) and ok
	ok = await _step("phases: round 1 went to the client's side; round 2, an exact tie, was a draw; the cycle leader by map wins", func() -> bool:
			return (opponents and client in str(settlements[0][0]).get_slice(":", 2).split("+") and int(settlements[1][1]) == ScoreLedger.RESULT_DRAW
				and (cycle_lead.teams if Groups.config.teams_enabled else cycle_lead.users) == [client_side] and cycle_lead.by == "wins"), 1) and ok
	_log("phases: cycle results %s" % CycleResults.describe())
	ok = await _step("phases: the cycle was finalized once after its last map, its winner the ledger's leader, first by map wins (PBZ-068)", func() -> bool:
			return (CycleResults.finalized == 1 and CycleResults.is_current() and CycleResults.last_round == GameState.round_id()
				and CycleResults.winners == (cycle_lead.teams if Groups.config.teams_enabled else cycle_lead.users) and CycleResults.by == 0
				and (CycleResults.team_placement(int(client_side)) == 1 if Groups.config.teams_enabled else CycleResults.placement(client) == 1)
				and int(CycleResults.stats.duplicates) == 0), 1) and ok
	await get_tree().create_timer(2.0).timeout
	ok = await _step("phases: the cycle results wait for the host's choice", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS and seen.size() == 12, 1) and ok
	var names: Array = seen.map(func(e: Array) -> String: return e[0])
	_log("phases: host order %s" % ",".join(names))
	ok = await _step("phases: order loading, overview, countdown, combat, results, shop, ..., cycle results", func() -> bool:
			return ",".join(names) == PHASES_HOST_ORDER, 1) and ok
	var lengths := {overview = 3000.0, countdown = 1000.0, combat = 4000.0, results = 1500.0}  # the shop ended early (PBZ-067)
	var exact := true
	var lag := 0.0
	for i in seen.size() - 1:
		var entry: Array = seen[i]
		var span: float = float(seen[i + 1][1]) - float(entry[1])
		if lengths.has(entry[0]) and absf(span - float(lengths[entry[0]])) > 0.5:
			exact = false
			_log("phases: %s lasted %.1f ms" % [entry[0], span])
		lag = maxf(lag, float(entry[2]) - float(entry[1]))
	_log("phases: longest delay between a phase's start and its notice %.0f ms" % lag)
	ok = await _step("phases: every timed phase lasted exactly its length, noticed within 0.1 s", func() -> bool:
			return exact and lag < 100.0, 1) and ok
	var ids_ok := true
	for i in seen.size():
		var round_index := 0 if i < 6 else 1
		if int(seen[i][3]) != round_index or int(seen[i][4]) != round_index + 1 or int(seen[i][5]) != 0:
			ids_ok = false
	ok = await _step("phases: rounds 1 and 2 of cycle 0 (round serials 1, 2); two authoritative ends", func() -> bool:
			return ids_ok and ended == [1, 2], 1) and ok
	var client_report := (await _mark_wait("phases_seen", 30)).strip_edges().split("|")
	_log("phases: client reported %s" % str(client_report))
	var out_of_round := refusals.filter(func(r: Array) -> bool: return r[0] == client and r[1] == ShotClock.Refusal.OUT_OF_ROUND).size()
	var client_shots: int = Markers.shots.get(client, 0)
	_log("phases: client shots refused outside live play %d, accepted %d; hold corrections %d" % [out_of_round, client_shots,
		WorldSync.stats.corrections - corrections])
	ok = await _step("phases: the client saw the same phases and timers, was held, refused and corrected outside live play", func() -> bool:
			return (client_report.size() == 4 and client_report[0] == PHASES_SEEN_ORDER and client_report[1] == "ok"
				and out_of_round == 1 and client_shots > 0 and WorldSync.stats.corrections > corrections), 1) and ok
	var host_settlements := ";".join(PackedStringArray(settlements.map(func(e: Array) -> String: return str(e[0]))))
	ok = await _step("phases: the client received each settlement as the host made it (and showed the result)", func() -> bool:
			return client_report.size() == 4 and client_report[2] == host_settlements, 1) and ok
	ok = await _step("phases: the client's wallets equal the host's (PBZ-060)", func() -> bool:
			return client_report.size() == 4 and client_report[3] == _wallet_signature(), 1) and ok
	# PBZ-069 (SES-08): the host continues: a shop first (the client buys a jump charge, both ready),
	# then the next cycle: builds and wallets kept, the finalized first cycle preserved, the new
	# cycle's scores at 0; earning resumes (two more rounds paid) and the second cycle is finalized
	# on its own, the session totals adding both.
	var money_before := {me_user: Economy.money(me_user), client: Economy.money(client)}
	var host_build: Dictionary = Builds.levels_of(me_user).duplicate()
	var continued := MatchPhases.host_continue()
	ok = await _step("phases: the host continues: a shop follows the cycle results (PBZ-069)", func() -> bool:
			return continued == "" and MatchPhases.phase() == PhaseMachine.Phase.SHOP and MatchPhases.continues_cycle() and Shop.is_open(), 1) and ok
	if not await _shop_ready_all(client): return false
	if not await _step("phases: the next cycle's first map", func() -> bool:
			return GameState.ids.cycle == 1 and GameState.ids.round_in_cycle == 0 and MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, 15): return false
	var jump_price := b.next_price(BalanceIds.Upgrade.JUMP_CHARGES, 0)
	_log("phases: second cycle begins; wallets %s (before %s); client build %s" % [_wallet_signature(), str(money_before), str(Builds.levels_of(client))])
	ok = await _step("phases: the next cycle keeps builds and wallets, the finalized first cycle, and starts its scores at 0 (PBZ-069)", func() -> bool:
			return (Economy.money(me_user) == int(money_before[me_user]) and Economy.money(client) == int(money_before[client]) - jump_price
				and Builds.level_of(client, BalanceIds.Upgrade.MARKER_TIER) == 1 and Builds.level_of(client, BalanceIds.Upgrade.JUMP_CHARGES) == 1
				and Builds.levels_of(me_user) == host_build and CycleResults.finalized == 1 and CycleResults.cycle == 0 and not CycleResults.is_current()
				and ScoreLedger.points(client, true) == 0 and ScoreLedger.stat(client, ScoreLedger.Stat.MAP_WINS, true) == 0
				and ScoreLedger.stat(me_user, ScoreLedger.Stat.MAP_WINS, true) == 0 and Economy.audit()), 1) and ok
	for map_index in 2:
		if not await _step("phases: cycle 2, combat %d" % (map_index + 1), func() -> bool:
				return GameState.ids.cycle == 1 and GameState.ids.round_in_cycle == map_index and MatchPhases.phase() == PhaseMachine.Phase.COMBAT, 20): return false
		_inject_points(me_user, 7)
		if map_index == 0 and not await _shop_ready_all(client): return false
	if not await _step("phases: cycle 2 results", func() -> bool:
			return GameState.ids.cycle == 1 and MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 30): return false
	var host_side: Variant = Groups.team_of(me_user) if Groups.config.teams_enabled else me_user
	var client_totals: PackedInt32Array = CycleResults.totals.get(client, PackedInt32Array())
	var host_totals: PackedInt32Array = CycleResults.totals.get(me_user, PackedInt32Array())
	_log("phases: second cycle %s; totals %s; rewards %s" % [CycleResults.describe(), str(CycleResults.totals), str(reward_log)])
	ok = await _step("phases: the second cycle is finalized on its own, the session totals add both, earning resumed (PBZ-069)", func() -> bool:
			return (CycleResults.finalized == 2 and CycleResults.cycle == 1 and CycleResults.is_current() and CycleResults.winners == [host_side]
				and client_totals.size() == 4 and client_totals[0] == 2 and client_totals[1] == 1 and host_totals.size() == 4 and host_totals[1] == 1
				and reward_log.size() == 4 and reward_log.all(func(e: Array) -> bool: return int(e[1]) == 0)
				and gross.call(client) == int(expected_money.get(client, -1)) and gross.call(me_user) == int(expected_money.get(me_user, -1))
				and Economy.audit()), 1) and ok
	ok = ((await _mark_wait("phases_cycle2", 20)).strip_edges() == "ok") and ok
	# PBZ-070 (SES-09, ECO-12): the host chooses the endless arena: a new arena, then ENDLESS without
	# a timer; play goes on (movement, fire, informal score) while nothing is earned, spent, settled
	# or finalized and the builds stay.
	var frozen_money := _wallet_signature()
	var frozen_builds := str(Builds.levels)
	var finalized_before := CycleResults.describe()
	var settled_count: int = ScoreLedger.stats.settled
	var paid_count: int = reward_log.size()
	var endless := MatchPhases.host_endless()
	if not await _step("phases: the endless arena", func() -> bool:
			return endless == "" and MatchPhases.phase() == PhaseMachine.Phase.ENDLESS and WorldSync.local_player() != null, 15): return false
	var endless_me := WorldSync.local_player()
	endless_me.input.scripted = true
	var endless_play: Array = await _push_and_fire(endless_me, 1.0)
	var informal := _inject_points(me_user, 5)
	var credit_refused := not Economy.host_credit(me_user, 50)
	var claim_refused := not Economy.host_claim_loot(me_user, Economy.loot_arena, 0, 10)
	await get_tree().create_timer(1.5).timeout
	_log("phases: endless played %.2f m, %d shots; wallets %s; %s" % [float(endless_play[0]), int(endless_play[1]), _wallet_signature(), Economy.describe()])
	ok = await _step("phases: endless: no timer, play and informal scores go on; nothing earned, spent, settled or finalized (PBZ-070)", func() -> bool:
			return (is_inf(MatchPhases.left_ms()) and MatchPhases.controls_live() and float(endless_play[0]) > 1.0 and int(endless_play[1]) > 0
				and informal and ScoreLedger.points(me_user) >= 5 and credit_refused and claim_refused and Economy.frozen() and not Shop.is_open()
				and _wallet_signature() == frozen_money and str(Builds.levels) == frozen_builds and CycleResults.describe() == finalized_before
				and int(ScoreLedger.stats.settled) == settled_count and reward_log.size() == paid_count and Economy.audit()), 1) and ok
	ok = ((await _mark_wait("phases_endless", 20)).strip_edges() == "ok") and ok
	Session.return_to_lobby()
	ok = await _step("phases: return to the lobby ends the match", func() -> bool:
			return Session.state == Session.State.LOBBY and MatchPhases.phase() == PhaseMachine.Phase.NONE, 10) and ok
	ok = ((await _mark_wait("phases_lobby", 20)).strip_edges() == "none") and ok
	# PBZ-072 (SES-11, ECO-12): nothing of the match runs in the lobby; the next launch starts fresh:
	# no money, purchase, upgrade, score, result or aura, the first map of a new cycle.
	_log("phases: lobby after the match: %s; %s" % [MatchCleanup.describe(), Economy.describe()])
	ok = await _step("phases: the lobby keeps no live match state (PBZ-072)", func() -> bool: return MatchCleanup.lobby_residue().is_empty(), 3) and ok
	var cycle_before := GameState.ids.cycle
	Session.set_ready(true)
	if not await _step("phases: everyone ready again", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "": return false
	if not await _step("phases: a fresh match's overview", func() -> bool:
			return Session.state == Session.State.ACTIVE and MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, 30): return false
	_log("phases: fresh match: residue [%s], cycle %d -> %d; %s" % [", ".join(MatchCleanup.fresh_match_residue()), cycle_before,
		GameState.ids.cycle, Economy.describe()])
	ok = await _step("phases: a new match starts fresh: no money, upgrade, score, result or aura; a new cycle (PBZ-072)", func() -> bool:
			return MatchCleanup.fresh_match_residue().is_empty() and GameState.ids.cycle > cycle_before and Economy.audit(), 3) and ok
	ok = ((await _mark_wait("phases_fresh", 20)).strip_edges() == "ok") and ok
	Session.return_to_lobby()
	ok = await _step("phases: back in the lobby after the fresh match", func() -> bool:
			return Session.state == Session.State.LOBBY and MatchPhases.phase() == PhaseMachine.Phase.NONE, 10) and ok
	ok = ((await _mark_wait("phases_lobby2", 20)).strip_edges() == "none") and ok
	return ok


## Host, PBZ-067: in the next shop, waits for the client's ready, then readies the host: the shop
## ends at once.
func _shop_ready_all(client: String) -> bool:
	if not await _step("phases: shop", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.SHOP, 15): return false
	if not await _step("phases: the client is ready", func() -> bool: return Shop.ready_users.has(client), 12): return false
	Shop.request_ready_state(true)
	return await _step("phases: everyone ready ends the shop", func() -> bool: return MatchPhases.phase() != PhaseMachine.Phase.SHOP, 2)


func _client_phases() -> bool:
	var seen := PackedStringArray()
	var timers: Dictionary = {}  # phase name -> ms left when this client saw it begin (first time)
	MatchPhases.phase_changed.connect(func(p: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void:
		var phase_name := PhaseMachine.name_of(p)
		if phase_name != "loading":
			seen.append(phase_name)
		if not timers.has(phase_name):
			timers[phase_name] = MatchPhases.left_ms())
	var refused: Array = []
	Markers.local_refused.connect(func(seq: int, reason: int) -> void: refused.append([seq, reason]))
	var settled_seen: Array = []  # PBZ-059: each settlement as it reached this client
	ScoreLedger.state_changed.connect(_note_settlement.bind(settled_seen))
	var lobby_tier := [0]
	var watch := func(user: String) -> void:
		if user == Session.local_user_id() and Session.state == Session.State.LOBBY:
			lobby_tier[0] = maxi(int(lobby_tier[0]), Builds.loadout(user).marker_tier)
	Builds.changed.connect(watch)
	if not await _client_until_active(false, false): return false
	Builds.changed.disconnect(watch)
	var me := WorldSync.local_player()
	me.input.scripted = true
	var ok := await _step("phases: overview", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, 5)
	var fresh := (int(lobby_tier[0]) == 3 and Builds.levels_of(Session.local_user_id()).is_empty() and me.loadout.marker_tier == 0
		and (Markers.local_ammo == null or Markers.local_ammo.paint == me.loadout.hopper_capacity()))
	_log("phases: lobby marker tier %d; at the overview build %s, marker tier %d" % [int(lobby_tier[0]),
		str(Builds.levels_of(Session.local_user_id())), me.loadout.marker_tier])
	ok = await _step("phases: the first round begins with the starting build and a full hopper", func() -> bool: return fresh, 1) and ok
	await get_tree().create_timer(1.2).timeout  # past the host's grace second of the hold
	var held: Array = await _push_and_fire(me, 0.5)
	_log("phases: client during the overview moved %.3f m, fired %d" % held)
	ok = await _step("phases: the client cannot move or fire during the overview", func() -> bool:
			return float(held[0]) < 0.01 and int(held[1]) == 0, 1) and ok
	# A modified client: it moves itself during the hold; the host puts it back.
	var anchor := me.global_position
	for _i in 20:
		me.global_position += Vector3(0.05, 0, 0)
		await get_tree().physics_frame
	_log("phases: the forged move ended %s m from the anchor %s (teleport %d)" % [str(me.global_position - anchor), str(anchor), WorldSync._local_tp])
	ok = await _step("phases: a forged move during the hold is corrected", func() -> bool:
			return me.global_position.distance_to(anchor) < 0.3, 3) and ok
	_log("phases: after the correction %s m from the anchor (teleport %d)" % [str(me.global_position - anchor), WorldSync._local_tp])
	# A modified client fires during the countdown; the host refuses it.
	if not await _step("phases: countdown", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.COUNTDOWN, 5): return false
	Markers.fire_local(me, Session.host_msec())
	ok = await _step("phases: a forged shot before the start is refused", func() -> bool:
			return refused.size() == 1 and int(refused[0][1]) == ShotClock.Refusal.OUT_OF_ROUND, 3) and ok
	if not await _step("phases: combat", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.COMBAT, 5): return false
	var live: Array = await _push_and_fire(me, 1.0)
	_log("phases: client in combat moved %.2f m, fired %d" % live)
	ok = await _step("phases: the client moves and fires in combat", func() -> bool: return float(live[0]) > 1.0 and int(live[1]) > 0, 1) and ok
	if not await _step("phases: results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.RESULTS, 6): return false
	await get_tree().create_timer(0.3).timeout
	var after: Array = await _push_and_fire(me, 0.5)
	ok = await _step("phases: held again after the round's end", func() -> bool: return float(after[0]) < 0.01 and int(after[1]) == 0, 1) and ok
	var shown := ScoreLedger.hud_text()
	var money_line := Economy.hud_text()
	_log("phases: client HUD after round 1: %s; %s" % [shown.replace("\n", " / "), money_line])
	ok = await _step("phases: the round's rewards are shown with the money (PBZ-060)", func() -> bool:
			return Economy.paid_round == ScoreLedger.round_id and money_line == "Money %d (+%d)" % [Economy.money(Session.local_user_id()),
				Economy.reward(Session.local_user_id())] and Economy.reward(Session.local_user_id()) > 0, 1) and ok
	ok = await _step("phases: the round's result is shown (PBZ-059)", func() -> bool:
			return ScoreLedger.is_frozen() and ScoreLedger.result_text() != "" and shown.ends_with(ScoreLedger.result_text()), 1) and ok
	# PBZ-066: a purchase in the shop, the same message again, and a request during the next round.
	var answers: Array = []
	Shop.purchase_result.connect(func(id: int, from_level: int, code: int) -> void: answers.append([id, from_level, code]))
	if not await _step("phases: shop", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.SHOP, 5): return false
	var me_id := Session.local_user_id()
	var wallet := Economy.money(me_id)
	var price := Balance.active().next_price(BalanceIds.Upgrade.MARKER_TIER, 0)
	var sent := Shop.request_purchase(BalanceIds.Upgrade.MARKER_TIER)
	ok = await _step("phases: a purchase in the shop is accepted: the price leaves the wallet and the marker tier rises (PBZ-066)", func() -> bool:
			return (sent == "" and answers.size() == 1 and answers[0] == [BalanceIds.Upgrade.MARKER_TIER, 0, BalanceIds.Refusal.OK]
				and Economy.money(me_id) == wallet - price and Builds.level_of(me_id, BalanceIds.Upgrade.MARKER_TIER) == 1 and me.loadout.marker_tier == 1), 1.5) and ok
	Shop._rpc_buy.rpc_id(1, BalanceIds.Upgrade.MARKER_TIER, 0)  # the same message again (a retrying or modified client)
	ok = await _step("phases: the repeated purchase message is refused without charge", func() -> bool:
			return answers.size() == 2 and int(answers[1][2]) == BalanceIds.Refusal.NOT_NEXT_LEVEL and Economy.money(me_id) == wallet - price, 1.5) and ok
	_log("phases: purchase answers %s; wallet %d -> %d" % [str(answers), wallet, Economy.money(me_id)])
	# PBZ-067: a stale ready (an earlier phase) is refused; this player's ready reaches the host and shows here.
	Shop._rpc_ready.rpc_id(1, MatchPhases.machine.serial - 1, true)
	var ready_sent := Shop.request_ready_state(true)
	ok = await _step("phases: the client's ready reaches the host and shows here (PBZ-067)", func() -> bool:
			return ready_sent == "" and Shop.is_ready() and Shop.ready_text().contains("you are ready"), 3) and ok
	if not await _step("phases: round 2 combat", func() -> bool:
			return GameState.ids.round_in_cycle == 1 and MatchPhases.phase() == PhaseMachine.Phase.COMBAT, 10): return false
	Shop.request_purchase(BalanceIds.Upgrade.MARKER_TIER)
	ok = await _step("phases: no purchase during a round", func() -> bool:
			return answers.size() == 3 and int(answers[2][2]) == BalanceIds.Refusal.CLOSED and Builds.level_of(me_id, BalanceIds.Upgrade.MARKER_TIER) == 1, 2) and ok
	if not await _step("phases: cycle results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 30): return false
	ok = await _step("phases: the client shows the finalized cycle (PBZ-068)", func() -> bool:
			return (CycleResults.is_current() and CycleResults.finalized == 1 and CycleResults.result_text() != ""
				and CycleResults.hud_text().begins_with("Cycle 1 complete · " + CycleResults.result_text())), 3) and ok
	_log("phases: client cycle scoreboard: %s" % CycleResults.hud_text().replace("\n", " / "))
	_log("phases: client order %s; time left at each start %s" % [",".join(seen), str(timers)])
	var timers_ok: bool = absf(float(timers.get("combat", 0.0)) - 4000.0) < 300.0 and absf(float(timers.get("overview", 0.0)) - 3000.0) < 300.0 \
		and absf(float(timers.get("shop", 0.0)) - 20000.0) < 300.0 and timers.get("cycle results", 0.0) == INF
	ok = ok and timers_ok and GameState.ids.round_in_cycle == 1 and GameState.round_id() == 2 and GameState.ids.cycle == 0
	_log("phases: settlements received %s" % str(settled_seen))
	var wallet_deadline := Time.get_ticks_msec() + 3000
	while Economy.paid_round != ScoreLedger.round_id and Time.get_ticks_msec() < wallet_deadline:
		await get_tree().process_frame
	_mark("phases_seen", "%s|%s|%s|%s" % [",".join(seen), "ok" if ok else "fail", ";".join(PackedStringArray(settled_seen)), _wallet_signature()])
	# PBZ-069: the host continues; in the shop before the next cycle this client buys its first jump
	# charge and readies; it readies in the next cycle's shop too.
	if not await _step("phases: the continuation shop", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.SHOP and MatchPhases.continues_cycle(), 30): return false
	var jump_wallet := Economy.money(me_id)
	var jump_sent := Shop.request_purchase(BalanceIds.Upgrade.JUMP_CHARGES)
	ok = await _step("phases: a purchase in the continuation shop is accepted (PBZ-069)", func() -> bool:
			return (jump_sent == "" and Builds.level_of(me_id, BalanceIds.Upgrade.JUMP_CHARGES) == 1
				and Economy.money(me_id) == jump_wallet - Balance.active().next_price(BalanceIds.Upgrade.JUMP_CHARGES, 0)), 2) and ok
	Shop.request_ready_state(true)
	if not await _step("phases: the next cycle begins", func() -> bool:
			return GameState.ids.cycle == 1 and GameState.ids.round_in_cycle == 0 and MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, 15): return false
	ok = await _step("phases: the client keeps its build and the finalized first cycle; its new cycle starts at 0 (PBZ-069)", func() -> bool:
			return (Builds.level_of(me_id, BalanceIds.Upgrade.MARKER_TIER) == 1 and Builds.loadout(me_id).marker_tier == 1 and CycleResults.finalized == 1
				and CycleResults.cycle == 0 and not CycleResults.is_current() and ScoreLedger.points(me_id, true) == 0), 2) and ok
	if not await _step("phases: the next cycle's shop", func() -> bool:
			return GameState.ids.cycle == 1 and MatchPhases.phase() == PhaseMachine.Phase.SHOP, 20): return false
	Shop.request_ready_state(true)
	if not await _step("phases: the second cycle's results", func() -> bool:
			return GameState.ids.cycle == 1 and MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 40): return false
	ok = await _step("phases: the client shows the second cycle and the session totals (PBZ-069)", func() -> bool:
			return CycleResults.finalized == 2 and CycleResults.is_current() and CycleResults.hud_text().contains("Session (2 cycles)"), 3) and ok
	_log("phases: client second cycle scoreboard: %s" % CycleResults.hud_text().replace("\n", " / "))
	_mark("phases_cycle2", "ok" if ok else "fail")
	# PBZ-070: the endless arena: no timer; this client moves and fires; its purchase is refused and
	# its wallet stays.
	if not await _step("phases: the endless arena", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.ENDLESS and WorldSync.local_player() != null, 30): return false
	var endless_wallet := Economy.money(me_id)
	var endless_me := WorldSync.local_player()
	endless_me.input.scripted = true
	var endless_play: Array = await _push_and_fire(endless_me, 1.0)
	var answers_before := answers.size()
	Shop.request_purchase(BalanceIds.Upgrade.MOVE_SPEED)
	ok = await _step("phases: endless: no timer, play goes on, a purchase is refused, the wallet frozen (PBZ-070)", func() -> bool:
			return (is_inf(MatchPhases.left_ms()) and float(endless_play[0]) > 1.0 and int(endless_play[1]) > 0 and answers.size() == answers_before + 1
				and int(answers[-1][2]) == BalanceIds.Refusal.CLOSED and Economy.money(me_id) == endless_wallet and Economy.frozen()
				and MatchPhases.hud_text().begins_with("Endless arena") and Economy.hud_text().ends_with("(frozen)")), 3) and ok
	_log("phases: client endless played %.2f m, %d shots; %s" % [float(endless_play[0]), int(endless_play[1]), Economy.hud_text()])
	_mark("phases_endless", "ok" if ok else "fail")
	if not await _step("phases: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 30): return false
	await get_tree().create_timer(0.5).timeout
	_mark("phases_lobby", PhaseMachine.name_of(MatchPhases.phase()))
	# PBZ-072: this client keeps nothing of the match in the lobby; the next match starts fresh here too.
	_log("phases: client lobby after the match: %s" % MatchCleanup.describe())
	ok = await _step("phases: the lobby keeps no live match state (PBZ-072)", func() -> bool: return MatchCleanup.lobby_residue().is_empty(), 3) and ok
	Session.set_ready(true)
	if not await _step("phases: a fresh match's overview", func() -> bool:
			return Session.state == Session.State.ACTIVE and MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW and WorldSync.local_player() != null, 40): return false
	ok = await _step("phases: a new match starts fresh here: money 0, no upgrade, score, result or aura (PBZ-072)", func() -> bool:
			return (MatchCleanup.fresh_match_residue().is_empty() and Economy.money(me_id) == 0 and Builds.levels_of(me_id).is_empty()
				and Economy.hud_text() == "Money 0" and not CycleResults.has_result()), 5) and ok
	_log("phases: client fresh match: residue [%s]; %s" % [", ".join(MatchCleanup.fresh_match_residue()), Economy.hud_text()])
	_mark("phases_fresh", "ok" if ok else "fail")
	if not await _step("phases: back in the lobby after the fresh match", func() -> bool: return Session.state == Session.State.LOBBY, 30): return false
	await get_tree().create_timer(0.5).timeout
	_mark("phases_lobby2", PhaseMachine.name_of(MatchPhases.phase()))
	return ok


# --- PBZ-073: team switching in a running match (NET-08, NET-09, ECO-06) ------------------------------

## Host: the state a switch must leave alone for `user`: [money, build, aura units, life, position].
func _switch_kept(user: String) -> Array:
	var body := WorldSync.players.get(user) as PlayerCharacter
	return [Economy.money(user), str(Builds.levels_of(user)), Auras.units_of(user), GameState.life_of(user),
		body.global_position if body != null else Vector3.INF]


func _switch_same(a: Array, b: Array) -> bool:
	return a[0] == b[0] and a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and (a[4] as Vector3).distance_to(b[4]) < 0.05


## PBZ-073: opponents on the lane; the host builds a two-hit chain on the client; the client switches
## to the host's team through its own request: on both peers teammates at once, the client's colour
## the host's team colour, a chat line; on the host the chain on the new teammate ended, the client's
## wallet, build, aura, life and place unchanged, its old team keeps the points earned before and
## later points go to the new team; a host ball on the teammate is now a friendly hit; the client's
## immediate second request is refused. After the interval the host assigns the client back: opponents
## again, the next host hit starts a new chain at one.
func _host_teamswitch() -> bool:
	if not await _host_until_active(): return false
	Combat.knockback_enabled = false  # the client stays on the lane
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	var ok := await _step("switch: host and client are opponents", func() -> bool: return not Groups.are_teammates(mine, client), 2)
	var host_team := Groups.team_of(mine)
	var client_team := Groups.team_of(client)
	var spawn_index := WorldSync.world.assigned_spawn(client)  # PBZ-121: kept through every switch
	for u: String in [mine, client]:
		Builds.set_levels(u, HITS_LEVELS)
	Markers.host_refill(mine)
	WorldSync.teleport_player(mine, HITS_HOST_POS, -PI / 2.0)
	WorldSync.teleport_player(client, HITS_CLIENT_POS, PI / 2.0)
	if not await _step("switch: both placed on the lane", func() -> bool:
			return (me.global_position.distance_to(HITS_HOST_POS) < 0.3 and proxy.global_position.distance_to(HITS_CLIENT_POS) < 0.3
				and proxy.velocity.length() < 0.1), 5): return false
	await get_tree().create_timer(0.5).timeout
	for k in 2:
		var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO))
		if not await _step("switch: host hit %d on the opponent" % (k + 1), func() -> bool:
				return seq >= 0 and int(Combat.chains.chain_of(mine).get("hits", 0)) == k + 1, 4): return false
	var points_before := _inject_points(client, 6)
	var old_team_points := ScoreLedger.team_points(client_team)
	var new_team_points := ScoreLedger.team_points(host_team)
	var kept := _switch_kept(client)
	var invalidated: int = Combat.stats.chains_invalidated
	var switches: int = Groups.stats.match_switches
	var refused: int = Groups.stats.switch_refused
	var chat_before := Session.chat_history.size()
	_mark("switch_go", str(host_team))
	if not await _step("switch: the client's own request made them teammates", func() -> bool: return Groups.are_teammates(mine, client), 10): return false
	_log("switch: after the switch %s; teams %s; %s" % [str(_switch_kept(client)), str(Groups.teams), Combat.describe()])
	ok = await _step("switch: the chain on the new teammate ended; wallet, build, aura, life and place unchanged (NET-08)", func() -> bool:
			return (Combat.chains.chain_of(mine).is_empty() and int(Combat.stats.chains_invalidated) - invalidated == 1
				and _switch_same(_switch_kept(client), kept) and int(Groups.stats.match_switches) - switches == 1
				and Session.chat_history.slice(chat_before).any(func(e: Dictionary) -> bool: return str(e.get("text", "")).contains("switched to"))), 2) and ok
	var points_after := _inject_points(client, 5)
	ok = await _step("switch: the old team keeps its points; later points count for the new team (ECO-06)", func() -> bool:
			return (points_before and points_after and ScoreLedger.team_points(client_team) == old_team_points
				and ScoreLedger.team_points(host_team) == new_team_points + 5), 2) and ok
	ok = await _step("switch: the client's immediate second request is refused", func() -> bool:
			return int(Groups.stats.switch_refused) - refused >= 1 and Groups.team_of(client) == host_team, 6) and ok
	var friendly := int(Combat.stats.friendly_hits)
	var seq_f := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO))
	ok = await _step("switch: a host ball on the new teammate is a friendly hit, no chain (NET-09: relationship at impact)", func() -> bool:
			return seq_f >= 0 and int(Combat.stats.friendly_hits) == friendly + 1 and Combat.chains.chain_of(mine).is_empty(), 4) and ok
	await get_tree().create_timer(float(Groups.MATCH_SWITCH_INTERVAL_MS) / 1000.0).timeout
	var assigned := Groups.assign_team(client, client_team)
	ok = await _step("switch: the host assigns the client back; opponents again", func() -> bool:
			return assigned == "" and Groups.team_of(client) == client_team and not Groups.are_teammates(mine, client), 3) and ok
	var seq_e := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO))
	ok = await _step("switch: the next hit on the opponent starts a new chain at one", func() -> bool:
			return seq_e >= 0 and int(Combat.chains.chain_of(mine).get("hits", 0)) == 1, 4) and ok
	ok = await _switch_in_flight(me, proxy, mine, client, host_team, client_team) and ok
	# PBZ-121: the fixed spawn policy: switching never moves a player's assigned spawn; after four
	# switches the client's death still returns it to that spawn.
	var spawn_at := WorldSync.world.spawn_transform(spawn_index).origin
	WorldSync.eliminate(client, &"void")
	ok = await _step("switch: after four switches the client's death and respawn use its assigned spawn, unchanged", func() -> bool:
			return (WorldSync.world.assigned_spawn(client) == spawn_index and Respawns.alive(client)
				and proxy.global_position.distance_to(spawn_at) < 0.6), 8) and ok
	_log("switch: spawn %d at %s; the client respawned at %s" % [spawn_index, str(spawn_at), str(proxy.global_position)])
	_log("switch: host %s; groups switches %d, refused %d" % [Combat.describe(), int(Groups.stats.match_switches), int(Groups.stats.switch_refused)])
	ok = ((await _mark_wait("switch_seen", 20)).strip_edges() == "ok") and ok
	_mark("switch_done")  # the client stays until the host's last shot is resolved
	return ok


## PBZ-121 (NET-09, host): a ball in flight across a team switch is judged by the relationship at
## its impact (knockback) and its release (chain). Fired at the opponent, who becomes a teammate
## before it lands: a friendly hit (no chain, no hit points). Fired at the teammate, who becomes an
## opponent before it lands: a hit that starts a chain at one and scores for the shooter.
func _switch_in_flight(me: PlayerCharacter, proxy: PlayerCharacter, mine: String, client: String, host_team: int, client_team: int) -> bool:
	var aim := func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO)
	await get_tree().create_timer(float(Groups.MATCH_SWITCH_INTERVAL_MS) / 1000.0).timeout
	var hits := ScoreLedger.stat(mine, ScoreLedger.Stat.HITS)
	var friendly := int(Combat.stats.friendly_hits)
	var seq_m := await _fire_once(me, aim)
	var flying_m := Projectiles._flights.size()
	var to_mate := Groups.assign_team(client, host_team)
	var ok := await _step("switch (in flight): fired at an opponent who became a teammate before it landed: a friendly hit, no chain, no hit points", func() -> bool:
			return (seq_m >= 0 and flying_m > 0 and to_mate == "" and int(Combat.stats.friendly_hits) == friendly + 1
				and Combat.chains.chain_of(mine).is_empty() and ScoreLedger.stat(mine, ScoreLedger.Stat.HITS) == hits), 4)
	await get_tree().create_timer(float(Groups.MATCH_SWITCH_INTERVAL_MS) / 1000.0).timeout
	var enemy := int(Combat.stats.enemy_hits)
	var team_points := ScoreLedger.team_points(host_team)
	var seq_o := await _fire_once(me, aim)
	var flying_o := Projectiles._flights.size()
	var to_foe := Groups.assign_team(client, client_team)
	ok = await _step("switch (in flight): fired at a teammate who became an opponent before it landed: a hit, a chain at one, hit points for the shooter's team", func() -> bool:
			return (seq_o >= 0 and flying_o > 0 and to_foe == "" and int(Combat.stats.enemy_hits) == enemy + 1
				and int(Combat.chains.chain_of(mine).get("hits", 0)) == 1 and ScoreLedger.stat(mine, ScoreLedger.Stat.HITS) == hits + 1
				and ScoreLedger.team_points(host_team) > team_points), 4) and ok
	_log("switch (in flight): balls in the air at the switches %d and %d; refused %s %s; %s" % [flying_m, flying_o, to_mate, to_foe, Combat.describe()])
	return ok


func _client_teamswitch() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var host := ""
	for user: String in Session.roster:
		if user != mine:
			host = user
	var seen: Array = []
	Groups.team_switched.connect(func(user: String, previous: int, team: int) -> void: seen.append([user, previous, team]))
	var host_team := int((await _mark_wait("switch_go", 60)).strip_edges())
	var my_team := Groups.team_of(mine)
	var ammo := [Markers.local_ammo.paint, Markers.local_ammo.gas] if Markers.local_ammo != null else []
	var charges := [me.dodge_charges, me.air_jumps_left]
	var wallet := Economy.money(mine)
	var place := me.global_position
	var first := Groups.request_team(host_team)
	if not await _step("switch: teammates of the host after this client's request", func() -> bool:
			return first == "" and Groups.are_teammates(mine, host), 10): return false
	var second := Groups.request_team(my_team)  # at once: refused by the host's interval
	var ok := await _step("switch: here too: the host's team colour, a chat line; no refill, no teleport, wallet kept", func() -> bool:
			return (second == "" and Groups.team_of(mine) == host_team and Groups.skin_color(mine) == Groups.skin_color(host)
				and seen.size() >= 1 and seen[0] == [mine, my_team, host_team]
				and (ammo.is_empty() or [Markers.local_ammo.paint, Markers.local_ammo.gas] == ammo)
				and [me.dodge_charges, me.air_jumps_left] == charges and Economy.money(mine) == wallet and me.global_position.distance_to(place) < 0.05
				and Session.chat_history.any(func(e: Dictionary) -> bool: return str(e.get("text", "")).contains("switched to"))), 3)
	ok = await _step("switch: the host moved this client back; opponents again", func() -> bool:
			return Groups.team_of(mine) == my_team and not Groups.are_teammates(mine, host) and seen.size() >= 2 and seen[-1] == [mine, host_team, my_team], 20) and ok
	_log("switch: client saw %s; teams %s" % [str(seen), str(Groups.teams)])
	_mark("switch_seen", "ok" if ok else "fail")
	await _mark_wait("switch_done", 30)
	return ok


# --- PBZ-179: per-round arena lifecycle (SES-02, GEN-15, GEN-17, NET-06) ----------------------------

## Short real phases, three maps, a 2 s arena load timeout (developer test timings).
const ARENA_TIMINGS := {overview = 1.0, countdown = 0.5, round = 3.0, results = 0.5, shop = 0.5, maps = 3, arena = 2.0}
## The client loads arena 2 this much later than asked: beyond the timeout, so round 2 begins
## without it and it joins during the overview or countdown.
const ARENA_LATE_SECONDS := 3.0


## This peer now: [arena it holds, world instance, map identity, entities, own distance to its
## spawn, own life].
func _arena_sample() -> Array:
	var me := WorldSync.local_player()
	var world := WorldSync.world
	var spawn_distance := -1.0
	if me != null and world != null:
		spawn_distance = me.global_position.distance_to(world.spawn_transform(world.assigned_spawn(me.user_id)).origin)
	return [MatchArena.local_serial, world.get_instance_id() if world != null else 0, WorldSync.map_identity(),
		WorldSync.entities.size(), spawn_distance, GameState.life_of(Session.local_user_id())]


## "<arena>;<map identity>;<entities>" of samples, joined by commas (compared between peers).
func _arena_keys(samples: Array) -> String:
	return ",".join(samples.map(func(e: Array) -> String: return "%d;%s;%d" % [int(e[0]), str(e[2]), int(e[3])]))


## PBZ-179 (SES-02, GEN-15, GEN-17, NET-06): a three-map cycle in which every round replaces the
## arena. The host checks that each round's world is a new instance with its entities registered
## again, the host held at its spawn and the client given a new life; that round 2 waited only the
## 2 s timeout for the client (which loads 3 s late), began without it (not in play) and took it in
## once loaded (placed at its spawn), after which it moved normally; that round 3 waited for
## nobody; that both peers held the same arena identities; that nothing of an old arena moved
## anyone (no correction); and that the lobby ends the arenas.
func _host_arena() -> bool:
	var replaced: Array = []
	MatchArena.arena_replaced.connect(func(serial: int) -> void: replaced.append(serial))
	# Exact moments (this PC's clock) at which each arena was requested and its overview began.
	var requested_at := {}
	var overview_at := {}
	MatchArena.arena_requested.connect(func(arena: Dictionary) -> void:
			requested_at[int(arena.serial)] = Time.get_ticks_msec()
	)
	MatchPhases.phase_changed.connect(func(phase: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void:
			if phase == PhaseMachine.Phase.OVERVIEW:
				overview_at[MatchArena.serial] = Time.get_ticks_msec()
	)
	if not await _host_until_active(false, false): return false
	var client := ""
	for user: String in Session.roster:
		if user != Session.local_user_id():
			client = user
	var corrections: int = WorldSync.stats.corrections
	var samples: Array = [_arena_sample()]
	var lives: Array = [GameState.life_of(client)]
	var ok := await _step("arena: the match load is arena 1", func() -> bool:
			return MatchArena.serial == 1 and MatchArena.initial and MatchArena.local_serial == 1 and WorldSync.map_identity().ends_with("#a1"), 5)
	# Round 2: the client loads its arena 3 s late, beyond the 2 s timeout.
	if not await _step("arena: arena 2 requested", func() -> bool: return MatchArena.serial == 2, 30): return false
	if not await _step("arena: the host holds arena 2", func() -> bool: return MatchArena.local_serial == 2 and WorldSync.local_player() != null, 10): return false
	samples.append(_arena_sample())
	lives.append(GameState.life_of(client))
	if not await _step("arena: round 2 overview", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, 8): return false
	var waited := int(overview_at.get(2, 0)) - int(requested_at.get(2, 0))
	var late_at_start: Array = MatchArena.late.duplicate()
	var out_of_play := not MatchArena.in_play(client)
	_log("arena: round 2 began %d ms after its arena was requested; late %s; %s" % [waited, str(late_at_start), MatchArena.describe()])
	ok = await _step("arena: the 2 s timeout released round 2 without the late client", func() -> bool:
			return (late_at_start.size() == 1 and str(late_at_start[0]) == client and out_of_play and requested_at.has(2) and waited >= 1900
				and waited < 3000), 1) and ok
	if not await _step("arena: the late client loaded and joined round 2", func() -> bool:
			return MatchArena.in_play(client) and MatchArena.late.is_empty() and int(MatchArena.stats.late_loads) == 1, 6): return false
	var proxy := WorldSync.players.get(client) as PlayerCharacter
	var spawn := WorldSync.world.spawn_transform(WorldSync.world.assigned_spawn(client)).origin
	var at_join := proxy.global_position.distance_to(spawn) if proxy != null else -1.0
	_log("arena: the client joined %.2f m from its spawn, during the %s" % [at_join, PhaseMachine.name_of(MatchPhases.phase())])
	ok = await _step("arena: the late client was placed at its spawn", func() -> bool: return at_join >= 0.0 and at_join < 0.5, 1) and ok
	var moved_to := (await _mark_wait("arena_moved", 20)).strip_edges()
	await get_tree().create_timer(0.5).timeout
	var reported: Variant = str_to_var(moved_to)
	proxy = WorldSync.players.get(client) as PlayerCharacter
	var gap := proxy.global_position.distance_to(reported) if reported is Vector3 and proxy != null else -1.0
	_log("arena: the client moved to %s in round 2; the host's view is %.2f m from it" % [moved_to, gap])
	ok = await _step("arena: the late client moves normally once in play", func() -> bool:
			return reported is Vector3 and (reported as Vector3).distance_to(spawn) > 1.0 and gap >= 0.0 and gap < 0.5, 1) and ok
	# Round 3: everyone loads at once.
	if not await _step("arena: arena 3 requested", func() -> bool: return MatchArena.serial == 3, 20): return false
	if not await _step("arena: round 3 overview", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW, 8): return false
	var third_wait := int(overview_at.get(3, 0)) - int(requested_at.get(3, 0))
	samples.append(_arena_sample())
	lives.append(GameState.life_of(client))
	_log("arena: round 3 began %d ms after its arena was requested; %s" % [third_wait, MatchArena.describe()])
	ok = await _step("arena: round 3 waited for nobody's timeout", func() -> bool:
			return third_wait >= 0 and third_wait < 1500 and requested_at.has(3) and MatchArena.late.is_empty() and int(MatchArena.stats.timeouts) == 1, 1) and ok
	if not await _step("arena: cycle results after three maps", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 20): return false
	var worlds := {}
	for e: Array in samples:
		worlds[int(e[1])] = true
	var held_at_spawn := float(samples[1][4]) >= 0.0 and float(samples[1][4]) < 0.5 and float(samples[2][4]) >= 0.0 and float(samples[2][4]) < 0.5
	_log("arena: host %s; client lives %s; replaced %s; placed %d; corrections %d" % [_arena_keys(samples), str(lives), str(replaced),
		int(MatchArena.stats.placed), WorldSync.stats.corrections - corrections])
	ok = await _step("arena: three arenas, each a new world with its entities, the host at its spawn, the client a new life each", func() -> bool:
			return (_arena_keys(samples) == "1;%s#a1;%d,2;%s#a2;%d,3;%s#a3;%d" % [Session.world_scene(), int(samples[0][3]),
				Session.world_scene(), int(samples[0][3]), Session.world_scene(), int(samples[0][3])]
				and worlds.size() == 3 and held_at_spawn and lives[1] == lives[0] + 1 and lives[2] == lives[1] + 1
				and replaced == [2, 3] and int(MatchArena.stats.placed) == 2), 1) and ok
	ok = await _step("arena: nothing of an old arena moved anyone (no correction)", func() -> bool:
			return WorldSync.stats.corrections == corrections, 1) and ok
	var client_report := (await _mark_wait("arena_samples", 20)).strip_edges().split("|")
	_log("arena: client reported %s" % str(client_report))
	ok = await _step("arena: the client held the same arenas", func() -> bool:
			return client_report.size() == 2 and client_report[0] == _arena_keys(samples) and client_report[1] == "ok", 1) and ok
	Session.return_to_lobby()
	ok = await _step("arena: the lobby ends the arenas", func() -> bool:
			return Session.state == Session.State.LOBBY and WorldSync.arena_tag == "" and MatchArena.local_serial == 0, 10) and ok
	ok = ((await _mark_wait("arena_lobby", 20)).strip_edges() == "|0") and ok
	return ok


func _client_arena() -> bool:
	_arena_delays = {2: ARENA_LATE_SECONDS}
	if not await _client_until_active(false, false): return false
	var samples: Array = []
	var ok := await _step("arena: round 1 combat", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.COMBAT, 10)
	WorldSync.local_player().input.scripted = true
	var fired: Array = await _push_and_fire(WorldSync.local_player(), 1.0)
	var used := int(fired[1]) > 0 and Markers.local_ammo != null
	samples.append(_arena_sample())
	if not await _step("arena: arena 2 requested", func() -> bool: return MatchArena.serial == 2, 30): return false
	var refilled := Markers.local_ammo == null  # PBZ-179: the hopper and the tank are full again
	if not await _step("arena: this client holds arena 2 after its late load", func() -> bool:
			return MatchArena.local_serial == 2 and WorldSync.local_player() != null, 10): return false
	ok = await _step("arena: in play in round 2", func() -> bool: return MatchArena.in_play(Session.local_user_id()), 5) and ok
	samples.append(_arena_sample())
	if not await _step("arena: round 2 combat", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.COMBAT, 6): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var moved: Array = await _push_and_fire(me, 1.0)
	_log("arena: moved %.2f m in round 2 after the late load, fired %d" % moved)
	ok = ok and float(moved[0]) > 1.0
	await get_tree().create_timer(0.3).timeout
	_mark("arena_moved", var_to_str(me.global_position))
	if not await _step("arena: arena 3", func() -> bool: return MatchArena.local_serial == 3 and WorldSync.local_player() != null, 20): return false
	samples.append(_arena_sample())
	if not await _step("arena: cycle results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 20): return false
	var worlds := {}
	for e: Array in samples:
		worlds[int(e[1])] = true
	_log("arena: client %s; ammo used %s, full again %s; worlds %d; spawn distances %.2f, %.2f" % [_arena_keys(samples), str(used), str(refilled),
		worlds.size(), float(samples[1][4]), float(samples[2][4])])
	ok = ok and used and refilled and worlds.size() == 3 and float(samples[2][4]) >= 0.0 and float(samples[2][4]) < 0.5
	_mark("arena_samples", "%s|%s" % [_arena_keys(samples), "ok" if ok else "fail"])
	if not await _step("arena: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 30): return false
	await get_tree().create_timer(0.5).timeout
	_mark("arena_lobby", "%s|%d" % [WorldSync.arena_tag, MatchArena.local_serial])
	return ok


# --- PBZ-088: generated arenas, built and torn down every round (GEN-15) -------------------------------

const GEN_TIMINGS := {overview = 1.0, countdown = 0.5, round = 3.0, results = 0.5, shop = 0.5, maps = 3, arena = 30.0}
## The developer seed of the first arena (each later arena takes the next seed).
const GEN_SEED := 4100


## This peer now: [arena it holds, world instance, seed, signature hex, own distance to its spawn,
## refill station at the spawn, gravity].
func _gen_sample() -> Array:
	var me := WorldSync.local_player()
	var world := WorldSync.world as GeneratedArena
	if world == null or me == null:
		return [MatchArena.local_serial, 0, -1, "", -1.0, false, 0.0, -1.0, -2.0]
	var spawn := world.assigned_spawn(me.user_id)
	return [MatchArena.local_serial, world.get_instance_id(), world.descriptor.seed_value, world.descriptor.signature.hex_encode(),
		me.global_position.distance_to(world.spawn_transform(spawn).origin),
		world.in_refill_zone(spawn, MatchWorld.refill_point(me)), world.gravity_multiplier_value(), float(world.definition.get("gravity", 1.0)),
		me.stats.gravity_multiplier]


## PBZ-093: a round-start sample's gravity agrees: the world's, the arena definition's and the
## player's own movement gravity (paintballs read the world's).
static func _gravity_ok(s: Array) -> bool:
	return s.size() == 9 and float(s[7]) > 0.0 and is_equal_approx(float(s[6]), float(s[7])) and is_equal_approx(float(s[8]), float(s[7]))


## "<arena>;<seed>;<signature>" of samples, joined by commas (compared between peers).
func _gen_keys(samples: Array) -> String:
	return ",".join(samples.map(func(e: Array) -> String: return "%d;%d;%s" % [int(e[0]), int(e[2]), str(e[3])]))


## Rays straight down over `points` (the previous arena's spawns and corners): every collider they
## hit belongs to the current world or is a character (nothing of an old arena is left in physics).
func _stale_hits(points: PackedVector3Array) -> int:
	var world := WorldSync.world
	var space := get_viewport().world_3d.direct_space_state
	var stale := 0
	for p in points:
		var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 200.0, p + Vector3.DOWN * 200.0)
		query.collide_with_areas = true
		var exclude: Array[RID] = []
		for _i in 16:
			query.exclude = exclude
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				break
			var collider := hit.collider as Node
			if collider == null or (not (world != null and world.is_ancestor_of(collider)) and not (collider is PlayerCharacter)):
				stale += 1
			exclude.append(hit.rid)
	return stale


## Points to probe for an arena's leftovers: its spawns and its bounds corners at ground height.
func _gen_probe_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	var world := WorldSync.world as GeneratedArena
	if world == null:
		return out
	for marker in world.spawn_points:
		out.append(marker.global_position)
	var b := world.playable_bounds
	for corner in [Vector2(0.3, 0.3), Vector2(0.7, 0.3), Vector2(0.3, 0.7), Vector2(0.7, 0.7), Vector2(0.5, 0.5)]:
		out.append(Vector3(b.position.x + b.size.x * corner.x, 0.0, b.position.z + b.size.z * corner.y))
	return out


## PBZ-088 (GEN-15): a three-map cycle on generated arenas (developer seeds GEN_SEED, +1, +2). The
## host checks that every arena is a GeneratedArena built from the arena record's seed, a new
## world each round with the previous one freed and none of its collision left, every player at
## its generated spawn inside its refill station at the round start, and that the client built the
## same arenas (same seeds and signatures, generated independently on each PC). Back in the lobby
## nothing of the arenas remains.
func _host_gen() -> bool:
	var starts := {}
	MatchPhases.phase_changed.connect(func(phase: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void:
			if phase == PhaseMachine.Phase.OVERVIEW and not starts.has(MatchArena.local_serial):
				starts[MatchArena.local_serial] = _gen_sample()
	)
	if not await _host_until_active(false, false): return false
	var ok := await _step("gen: the match load is generated arena 1", func() -> bool:
			return (MatchArena.serial == 1 and WorldSync.world is GeneratedArena and not MatchArena.descriptor.is_empty()
				and (WorldSync.world as GeneratedArena).descriptor.seed_value == GEN_SEED), 10)
	var samples: Array = [_gen_sample()]
	var stale := 0
	for k in [2, 3]:
		var old := WorldSync.world.get_instance_id() if WorldSync.world != null else 0
		var probe := _gen_probe_points()
		if not await _step("gen: arena %d requested" % k, func() -> bool: return MatchArena.serial == k, 30): return false
		if not await _step("gen: the host holds generated arena %d" % k, func() -> bool:
				return (MatchArena.local_serial == k and WorldSync.world is GeneratedArena and WorldSync.local_player() != null), 20): return false
		await get_tree().physics_frame
		await get_tree().physics_frame
		var left := _stale_hits(probe)
		stale += left
		samples.append(_gen_sample())
		_log("gen: arena %d %s; the previous world freed %s; stale colliders %d" % [k, (WorldSync.world as GeneratedArena).describe(),
			str(not is_instance_id_valid(old)), left])
		ok = await _step("gen: arena %d replaced the previous world, which is gone" % k, func() -> bool:
				return old != 0 and not is_instance_id_valid(old) and left == 0, 2) and ok
	if not await _step("gen: cycle results after three maps", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 30): return false
	var seeds_ok := true
	for i in samples.size():
		seeds_ok = seeds_ok and int(samples[i][0]) == i + 1 and int(samples[i][2]) == GEN_SEED + i and str(samples[i][3]).length() == 32
	var at_spawn := true
	for k in [1, 2, 3]:
		var s: Array = starts.get(k, [])
		at_spawn = at_spawn and float(s[4]) >= 0.0 and float(s[4]) < 0.5 and bool(s[5]) and _gravity_ok(s)
	_log("gen: host %s; round starts %s" % [_gen_keys(samples), str(starts.values().map(func(s: Array) -> String: return "%.2f m %s gravity %.1f/%.1f/%.1f" % [float(s[4]), str(s[5]),
		float(s[6]), float(s[7]), float(s[8])] if s.size() == 9 else "?"))])
	ok = await _step("gen: three generated arenas from the developer seeds, the host at its spawn in its refill station at every round start", func() -> bool:
			return seeds_ok and at_spawn and starts.size() == 3 and stale == 0, 1) and ok
	var client_report := (await _mark_wait("gen_samples", 30)).strip_edges().split("|")
	_log("gen: client reported %s" % str(client_report))
	ok = await _step("gen: the client generated the same arenas (seeds and signatures)", func() -> bool:
			return client_report.size() == 2 and client_report[0] == _gen_keys(samples) and client_report[1] == "ok", 1) and ok
	var last := WorldSync.world.get_instance_id() if WorldSync.world != null else 0
	Session.return_to_lobby()
	ok = await _step("gen: the lobby frees the last arena", func() -> bool:
			return (Session.state == Session.State.LOBBY and WorldSync.world == null and last != 0 and not is_instance_id_valid(last) and _loader == null
				and MatchArena.local_serial == 0), 10) and ok
	ok = ((await _mark_wait("gen_lobby", 20)).strip_edges() == "freed") and ok
	return ok


func _client_gen() -> bool:
	var starts := {}
	MatchPhases.phase_changed.connect(func(phase: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void:
			if phase == PhaseMachine.Phase.OVERVIEW and not starts.has(MatchArena.local_serial):
				starts[MatchArena.local_serial] = _gen_sample()
	)
	if not await _client_until_active(false, false): return false
	var ok := await _step("gen: the match load is generated arena 1", func() -> bool:
			return MatchArena.serial == 1 and WorldSync.world is GeneratedArena, 10)
	var samples: Array = [_gen_sample()]
	for k in [2, 3]:
		var old := WorldSync.world.get_instance_id() if WorldSync.world != null else 0
		var probe := _gen_probe_points()
		if not await _step("gen: this client holds generated arena %d" % k, func() -> bool:
				return (MatchArena.local_serial == k and WorldSync.world is GeneratedArena and WorldSync.local_player() != null), 40): return false
		await get_tree().physics_frame
		await get_tree().physics_frame
		var left := _stale_hits(probe)
		samples.append(_gen_sample())
		ok = await _step("gen: arena %d replaced the previous world, which is gone" % k, func() -> bool:
				return old != 0 and not is_instance_id_valid(old) and left == 0, 2) and ok
	if not await _step("gen: cycle results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 30): return false
	var at_spawn := true
	for k in [1, 2, 3]:
		var s: Array = starts.get(k, [])
		at_spawn = at_spawn and float(s[4]) >= 0.0 and float(s[4]) < 0.5 and bool(s[5]) and _gravity_ok(s)
	_log("gen: client %s; round starts %s" % [_gen_keys(samples), str(starts.values().map(func(s: Array) -> String: return "%.2f m %s gravity %.1f/%.1f/%.1f" % [float(s[4]), str(s[5]),
		float(s[6]), float(s[7]), float(s[8])] if s.size() == 9 else "?"))])
	ok = ok and at_spawn and starts.size() == 3
	_mark("gen_samples", "%s|%s" % [_gen_keys(samples), "ok" if ok else "fail"])
	var last := WorldSync.world.get_instance_id() if WorldSync.world != null else 0
	if not await _step("gen: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 30): return false
	if not await _step("gen: the lobby freed the last arena", func() -> bool:
			return (WorldSync.world == null and last != 0 and not is_instance_id_valid(last) and _loader == null), 5): return false
	_mark("gen_lobby", "freed")
	return ok


# --- PBZ-089: descriptor replication, layout transfer and load failure (GEN-01, GEN-04, GEN-17) ---

## The arena this peer holds: [arena serial, seed, signature hex, built from the host's layout,
## gravity]. PBZ-093: the gravity is "×<multiplier>" when the world, the arena definition and the
## local player's movement (once it exists) agree, "×mismatch" otherwise.
func _gen_identity() -> Array:
	var world := WorldSync.world as GeneratedArena
	if world == null or world.descriptor == null:
		return [MatchArena.local_serial, -1, "", false, "×none"]
	var me := WorldSync.local_player()
	var g := world.gravity_multiplier_value()
	var agree := is_equal_approx(g, float(world.definition.get("gravity", -1.0))) and (me == null or is_equal_approx(me.stats.gravity_multiplier, g))
	return [MatchArena.local_serial, world.descriptor.seed_value, world.descriptor.signature.hex_encode(), world.from_layout,
		("×" + GenSelectionStage.gravity_text(g)) if agree else "×mismatch"]


## "<arena>;<seed>;<signature>;<gravity>" of identities, joined by commas (compared between peers).
func _identity_keys(rows: Array) -> String:
	return ",".join(rows.map(func(e: Array) -> String: return "%d;%d;%s;%s" % [int(e[0]), int(e[1]), str(e[2]), str(e[4]) if e.size() > 4 else "?"]))


## PBZ-089 (GEN-04, GEN-17): the host's first generation fails (simulated), so arena 1 gets a new
## random seed in place, announced to everyone, and is resolved; the client, made to mismatch on
## arenas 1 and 2, receives the host's layout of each (its stage shows as "receiving the layout"
## on the host) and builds them; arena 3 is its own generation. Same seeds and signatures on both.
func _host_mis_gen() -> bool:
	ArenaLoader.test_fail_generation = 1
	var transfers := {}
	MatchArena.arena_changed.connect(func() -> void:
			for user: String in MatchArena.progress:
				if user != Session.local_user_id() and int(MatchArena.progress[user]) == ArenaLoader.Stage.TRANSFERRING:
					transfers[MatchArena.serial] = true)
	if not await _host_until_active(false, false): return false
	var rows: Array = [_gen_identity()]
	var ok := await _step("mis: arena 1 got a new seed after the simulated failure and was resolved", func() -> bool:
			return (MatchArena.serial == 1 and MatchArena.regenerations == 1 and int(MatchArena.stats.regenerations) == 1
				and int(rows[0][1]) != GEN_SEED and int(rows[0][1]) >= 0 and not MatchArena.resolution(1).is_empty()
				and ArenaLoader.test_fail_generation == 0), 5)
	for k in [2, 3]:
		if not await _step("mis: the host holds arena %d" % k, func() -> bool:
				return MatchArena.local_serial == k and WorldSync.world is GeneratedArena and WorldSync.local_player() != null, 40): return false
		rows.append(_gen_identity())
	if not await _step("mis: cycle results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 40): return false
	_log("mis: host %s; layouts sent %d; transfer stages seen for arenas %s" % [_identity_keys(rows), int(MatchArena.stats.layouts_sent),
		str(transfers.keys())])
	ok = await _step("mis: two layouts sent (arenas 1 and 2) and the client's stage showed each transfer", func() -> bool:
			return (int(MatchArena.stats.layouts_sent) == 2 and int(MatchArena.stats.layouts_refused) == 0 and transfers.has(1) and transfers.has(2)
				and not transfers.has(3) and int(rows[1][1]) == GEN_SEED + 1 and int(rows[2][1]) == GEN_SEED + 2), 1) and ok
	var client_report := (await _mark_wait("mis_rows", 30)).strip_edges().split("|")
	_log("mis: client reported %s" % str(client_report))
	ok = await _step("mis: the client holds the same arenas (seeds and signatures), arenas 1 and 2 built from the host's layout", func() -> bool:
			return client_report.size() == 3 and client_report[0] == _identity_keys(rows) and client_report[1] == "layout:1,2" and client_report[2] == "ok", 1) and ok
	Session.return_to_lobby()
	ok = ((await _mark_wait("mis_lobby", 30)).strip_edges() == "ok") and ok
	return ok


func _client_mis_gen() -> bool:
	ArenaLoader.test_mismatch = [1, 2]
	var lines: Array = []
	Session.chat_received.connect(func(entry: Dictionary) -> void: lines.append("%s:%s" % [entry.get("kind", ""), entry.get("text", "")]))
	if not await _client_until_active(false, false): return false
	var rows: Array = [_gen_identity()]
	var ok := await _step("mis: arena 1 was built from the host's layout", func() -> bool:
			return MatchArena.local_serial == 1 and bool(rows[0][3]) and int(MatchArena.stats.layouts_received) >= 1, 5)
	for k in [2, 3]:
		if not await _step("mis: this client holds arena %d" % k, func() -> bool:
				return MatchArena.local_serial == k and WorldSync.world is GeneratedArena and WorldSync.local_player() != null, 40): return false
		rows.append(_gen_identity())
	var announced := lines.any(func(l: String) -> bool: return l.begins_with("system:") and l.contains("a new seed is used"))
	var from_layout := PackedStringArray()
	for row: Array in rows:
		if bool(row[3]):
			from_layout.append(str(row[0]))
	_log("mis: client %s; built from the layout: %s; new seed announced %s; layouts received %d, errors %d" % [_identity_keys(rows),
		",".join(from_layout), str(announced), int(MatchArena.stats.layouts_received), int(MatchArena.stats.layout_errors)])
	ok = ok and announced and ArenaLoader.test_mismatch.is_empty() and int(MatchArena.stats.layouts_received) == 2 and int(MatchArena.stats.layout_errors) == 0
	_mark("mis_rows", "%s|layout:%s|%s" % [_identity_keys(rows), ",".join(from_layout), "ok" if ok else "fail"])
	if not await _step("mis: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_mark("mis_lobby", "ok" if ok else "fail")
	return ok


# --- PBZ-092: rotations (GEN-03, GEN-15) -----------------------------------------------------------

## The rotation both peers expect: a saved arena (seed 4300 for 2 players, resolved here), a random
## map, a saved arena of another generator version (seed 4302). Built identically on each PC.
func _rot_slots() -> Array[PackedByteArray]:
	var saved := ArenaGenerator.standard().generate(GenDescriptor.create(4300, 2)).descriptor
	var older := GenDescriptor.create(4302, 2)
	older.version = GenDescriptor.CURRENT_VERSION + 1
	return [saved.to_bytes(), PackedByteArray(), older.to_bytes()] as Array[PackedByteArray]


## PBZ-092 (GEN-03, GEN-15): the host sets a mixed rotation in the lobby; the client sees it. Map 1
## is the saved arena reproduced exactly (its resolved descriptor, the same signature on both
## PCs), map 2 a random seed, map 3 the other version's seed as a new generation, announced to
## everyone as not a reproduction. Same arenas on both.
func _host_rot_gen() -> bool:
	var slots := _rot_slots()
	var expected_first := slots[0]
	Session.state_changed.connect(func(s: Session.State) -> void:
			if s == Session.State.LOBBY and Session.is_host and MatchSetup.options.rotation == MatchOptions.Rotation.RANDOM:
				var o := MatchSetup.options.duplicate_options()
				o.set_rotation(slots)
				_log("rot: options %s (%s)" % [o.describe(), MatchSetup.host_set_options(o)]))
	if not await _host_until_active(false, false): return false
	var rows: Array = [_gen_identity()]
	var ok := await _step("rot: map 1 is the saved arena, reproduced exactly", func() -> bool:
			return (MatchArena.serial == 1 and MatchArena.resolution(1) == expected_first and int(rows[0][1]) == 4300
				and MatchSetup.options.rotation_text() == "Mixed rotation (2 saved, 1 random)"), 5)
	for k in [2, 3]:
		if not await _step("rot: the host holds arena %d" % k, func() -> bool:
				return MatchArena.local_serial == k and WorldSync.world is GeneratedArena and WorldSync.local_player() != null, 40): return false
		rows.append(_gen_identity())
	if not await _step("rot: cycle results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 40): return false
	var third := WorldSync.world as GeneratedArena
	_log("rot: host %s; %s" % [_identity_keys(rows), MatchArena.describe()])
	ok = await _step("rot: map 2 a random seed, map 3 the other version's seed generated anew with this version", func() -> bool:
			return (int(rows[1][1]) == GEN_SEED + 1 and int(rows[2][1]) == 4302 and third != null and third.descriptor.version == GenDescriptor.CURRENT_VERSION
				and int(MatchArena.stats.rotation_saved) == 1 and int(MatchArena.stats.rotation_new) == 1), 1) and ok
	var client_report := (await _mark_wait("rot_rows", 30)).strip_edges().split("|")
	_log("rot: client reported %s" % str(client_report))
	ok = await _step("rot: the client saw the rotation and the announcement and holds the same arenas", func() -> bool:
			return client_report.size() == 2 and client_report[0] == _identity_keys(rows) and client_report[1] == "ok", 1) and ok
	Session.return_to_lobby()
	ok = ((await _mark_wait("rot_lobby", 30)).strip_edges() == "ok") and ok
	return ok


func _client_rot_gen() -> bool:
	var slots := _rot_slots()
	var lines: Array = []
	Session.chat_received.connect(func(entry: Dictionary) -> void: lines.append("%s:%s" % [entry.get("kind", ""), entry.get("text", "")]))
	if not await _client_until_active(false, false): return false
	var rotation_seen := MatchSetup.options.slots == slots and MatchSetup.options.rotation_text() == "Mixed rotation (2 saved, 1 random)"
	var rows: Array = [_gen_identity()]
	var ok := await _step("rot: map 1 is the saved arena (seed 4300, its saved signature)", func() -> bool:
			return MatchArena.local_serial == 1 and int(rows[0][1]) == 4300 and MatchArena.resolution(1) == slots[0], 5)
	for k in [2, 3]:
		if not await _step("rot: this client holds arena %d" % k, func() -> bool:
				return MatchArena.local_serial == k and WorldSync.world is GeneratedArena and WorldSync.local_player() != null, 40): return false
		rows.append(_gen_identity())
	var announced := lines.any(func(l: String) -> bool: return (l.begins_with("system:") and l.contains(GenDescriptor.seed_text(4302))
			and l.contains("not a reproduction")))
	_log("rot: client %s; rotation replicated %s; announced %s" % [_identity_keys(rows), str(rotation_seen), str(announced)])
	ok = ok and rotation_seen and announced
	_mark("rot_rows", "%s|%s" % [_identity_keys(rows), "ok" if ok else "fail"])
	if not await _step("rot: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_mark("rot_lobby", "ok" if ok else "fail")
	return ok


# --- PBZ-071: endless regeneration (SES-10) ---------------------------------------------------------

## Money and upgrade levels of every roster player: "user=money:levels;…" (compared before and after).
func _economy_key() -> String:
	var users: Array = Session.roster.keys()
	users.sort()
	return ";".join(users.map(func(u: String) -> String: return "%s=%d:%s" % [u, Economy.money(u), str(Builds.levels_of(u))]))


## PBZ-071 (SES-10): after a three-map cycle the host opens the endless arena (arena 4, random),
## then loads a new random arena (5) and a saved arena (6, seed 4400 resolved: its saved signature)
## while endless play runs. Each change is a new endless round on both PCs (old world freed, no
## stale collision), money and builds stay exactly as they were, the economy stays frozen, the
## client is told; the same arenas on both.
func _host_endless_gen() -> bool:
	var saved := ArenaGenerator.standard().generate(GenDescriptor.create(4400, 2)).descriptor
	if not await _host_until_active(false, false): return false
	if not await _step("endless: cycle results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 60): return false
	var ok := await _step("endless: the host opens the endless arena", func() -> bool: return MatchPhases.host_endless() == "", 1)
	if not await _step("endless: arena 4 is being played", func() -> bool:
			return MatchArena.local_serial == 4 and MatchPhases.phase() == PhaseMachine.Phase.ENDLESS and WorldSync.local_player() != null, 40): return false
	var economy := _economy_key()
	var rows: Array = [_gen_identity()]
	var stale := 0
	var choices: Array = [null, saved]
	for k in [5, 6]:
		ok = ((await _mark_wait("endless_at_%d" % (k - 1), 40)).strip_edges() == "ok") and ok  # the client plays the current arena
		var old := WorldSync.world.get_instance_id() if WorldSync.world != null else 0
		var probe := _gen_probe_points()
		var answer := MatchPhases.host_endless_arena(choices[k - 5])
		if not await _step("endless: arena %d loaded and played (%s)" % [k, answer], func() -> bool:
				return (answer == "" and MatchArena.local_serial == k and MatchPhases.phase() == PhaseMachine.Phase.ENDLESS
					and WorldSync.world is GeneratedArena and WorldSync.local_player() != null), 40): return false
		await get_tree().physics_frame
		await get_tree().physics_frame
		var left := _stale_hits(probe)
		stale += left
		rows.append(_gen_identity())
		ok = await _step("endless: arena %d replaced the previous world, which is gone" % k, func() -> bool:
				return old != 0 and not is_instance_id_valid(old) and left == 0, 2) and ok
	# PBZ-110 (BALANCE.md §10.1): no loot in the endless arena: none shown, standing on an item pays nothing.
	var endless_items := _loot_items()
	var endless_claims := int(LootPickups.stats.claims)
	if not endless_items.is_empty():
		WorldSync.teleport_player(Session.local_user_id(), (endless_items[0]["point"] as Vector3) + Vector3(0, 0.05, 0), 0.0)
		await get_tree().create_timer(0.6).timeout
	_log("endless: %d loot items, %d shown; %s" % [endless_items.size(), _loot_shown_count(), LootPickups.describe()])
	ok = await _step("endless: no loot shown and none collected", func() -> bool:
			return not LootPickups.can_collect() and int(LootPickups.stats.claims) == endless_claims and _loot_shown_count() == 0, 1) and ok
	_log("endless: host %s; economy %s -> %s; %s" % [_identity_keys(rows), economy, _economy_key(), MatchArena.describe()])
	ok = await _step("endless: arena 6 is the saved arena; money and builds unchanged, the economy frozen, still endless", func() -> bool:
			return (MatchArena.resolution(6) == saved.to_bytes() and int(rows[2][1]) == 4400 and _economy_key() == economy and Economy.frozen()
				and MatchPhases.machine.endless and int(MatchPhases.stats.endless_arenas) == 2 and stale == 0 and not economy.is_empty()), 1) and ok
	var client_report := (await _mark_wait("endless_rows", 40)).strip_edges().split("|")
	_log("endless: client reported %s" % str(client_report))
	ok = await _step("endless: the client holds the same arenas with the same money and builds and was told", func() -> bool:
			return client_report.size() == 3 and client_report[0] == _identity_keys(rows) and client_report[1] == economy and client_report[2] == "ok", 1) and ok
	Session.return_to_lobby()
	ok = ((await _mark_wait("endless_lobby", 30)).strip_edges() == "ok") and ok
	return ok


func _client_endless_gen() -> bool:
	var lines: Array = []
	Session.chat_received.connect(func(entry: Dictionary) -> void: lines.append("%s:%s" % [entry.get("kind", ""), entry.get("text", "")]))
	if not await _client_until_active(false, false): return false
	if not await _step("endless: arena 4 is being played", func() -> bool:
			return MatchArena.local_serial == 4 and MatchPhases.phase() == PhaseMachine.Phase.ENDLESS and WorldSync.local_player() != null, 90): return false
	var economy := _economy_key()
	var rows: Array = [_gen_identity()]
	var ok := true
	for k in [5, 6]:
		var old := WorldSync.world.get_instance_id() if WorldSync.world != null else 0
		var probe := _gen_probe_points()
		_mark("endless_at_%d" % (k - 1), "ok")
		if not await _step("endless: arena %d loaded and played" % k, func() -> bool:
				return (MatchArena.local_serial == k and MatchPhases.phase() == PhaseMachine.Phase.ENDLESS and WorldSync.world is GeneratedArena
					and WorldSync.local_player() != null), 40): return false
		await get_tree().physics_frame
		await get_tree().physics_frame
		var left := _stale_hits(probe)
		rows.append(_gen_identity())
		ok = await _step("endless: arena %d replaced the previous world, which is gone" % k, func() -> bool:
				return old != 0 and not is_instance_id_valid(old) and left == 0, 2) and ok
	var told := lines.filter(func(l: String) -> bool: return l.begins_with("system:") and l.contains("new endless arena")).size()
	_log("endless: client %s; economy %s -> %s; told %d times; %d loot items, %d shown" % [_identity_keys(rows), economy, _economy_key(), told,
		_loot_items().size(), _loot_shown_count()])
	ok = ok and told == 2 and _economy_key() == economy and Economy.frozen() and MatchPhases.machine.endless and _loot_shown_count() == 0  # PBZ-110
	_mark("endless_rows", "%s|%s|%s" % [_identity_keys(rows), economy, "ok" if ok else "fail"])
	if not await _step("endless: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	_mark("endless_lobby", "ok" if ok else "fail")
	return ok


## PBZ-089 (GEN-14, GEN-17): the host refuses layout transfers and the client is made to mismatch
## on arena 2: its load fails explicitly (a notice on the client, its "failed" stage on the host),
## it reconnects keeping its place (the same player, never a new join), reproduces the resolved
## arena 2 and plays on; arena 3 loads normally; the same arenas on both.
func _host_fail_gen() -> bool:
	MatchArena.test_refuse_layout = true
	MatchPhases.test_timings["round"] = 12.0
	var failed_seen := {}
	MatchArena.arena_changed.connect(func() -> void:
			for user: String in MatchArena.progress:
				if int(MatchArena.progress[user]) == ArenaLoader.Stage.FAILED:
					failed_seen[MatchArena.serial] = true)
	if not await _host_until_active(false, false): return false
	var client_user := _other_user()
	var rows: Array = [_gen_identity()]
	if not await _step("fail: the host holds arena 2", func() -> bool:
			return MatchArena.local_serial == 2 and WorldSync.world is GeneratedArena and WorldSync.local_player() != null, 40): return false
	rows.append(_gen_identity())
	var ok := await _step("fail: the client's failed load was reported, its layout request refused", func() -> bool:
			return failed_seen.has(2) and int(MatchArena.stats.layouts_refused) == 1, 30)
	ok = await _step("fail: the client came back (same player, place kept) and loaded arena 2", func() -> bool:
			return (MatchArena.serial == 2 and MatchArena.loaded.has(client_user) and not Session.is_away(client_user) and Session.roster.size() == 2
				and WorldSync.players.has(client_user)), 60) and ok
	if not await _step("fail: the host holds arena 3", func() -> bool:
			return MatchArena.local_serial == 3 and WorldSync.world is GeneratedArena and WorldSync.local_player() != null, 60): return false
	rows.append(_gen_identity())
	if not await _step("fail: cycle results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 60): return false
	_log("fail: host %s; layouts refused %d; failed stages seen for arenas %s" % [_identity_keys(rows), int(MatchArena.stats.layouts_refused),
		str(failed_seen.keys())])
	var client_report := (await _mark_wait("fail_rows", 30)).strip_edges().split("|")
	_log("fail: client reported %s" % str(client_report))
	ok = await _step("fail: the client holds the same arenas (seeds and signatures)", func() -> bool:
			return client_report.size() == 2 and client_report[0] == _identity_keys(rows) and client_report[1] == "ok", 1) and ok
	Session.return_to_lobby()
	ok = ((await _mark_wait("fail_lobby", 30)).strip_edges() == "ok") and ok
	return ok


func _client_fail_gen() -> bool:
	ArenaLoader.test_mismatch = [2]
	MatchPhases.test_timings["round"] = 12.0
	var lines: Array = []
	var states: Array = []
	Session.chat_received.connect(func(entry: Dictionary) -> void: lines.append("%s:%s" % [entry.get("kind", ""), entry.get("text", "")]))
	Session.state_changed.connect(func(s: Session.State) -> void: states.append(s))
	if not await _client_until_active(false, false): return false
	var rows: Array = [_gen_identity()]
	var ok := await _step("fail: the arena 2 load failed explicitly and this PC reconnects", func() -> bool:
			return int(MatchArena.stats.reconnects) == 1 and int(MatchArena.stats.layout_errors) == 1, 40)
	ok = await _step("fail: back in the match holding arena 2, reproduced from the resolved descriptor", func() -> bool:
			return (Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and MatchArena.local_serial == 2
				and WorldSync.world is GeneratedArena and WorldSync.local_player() != null), 60) and ok
	rows.append(_gen_identity())
	if not await _step("fail: this client holds arena 3", func() -> bool:
			return MatchArena.local_serial == 3 and WorldSync.world is GeneratedArena and WorldSync.local_player() != null, 60): return false
	rows.append(_gen_identity())
	var noticed := lines.any(func(l: String) -> bool: return l.begins_with("notice:") and l.contains("Reconnecting to the host"))
	_log("fail: client %s; notice %s; states %s; reconnects %d" % [_identity_keys(rows), str(noticed),
		str(states.map(func(s: Session.State) -> String: return Session.State.keys()[s])), int(MatchArena.stats.reconnects)])
	ok = ok and noticed and not states.has(Session.State.FAILED) and not bool(rows[1][3]) and ArenaLoader.test_mismatch.is_empty()
	_mark("fail_rows", "%s|%s" % [_identity_keys(rows), "ok" if ok else "fail"])
	if not await _step("fail: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	_mark("fail_lobby", "ok" if ok else "fail")
	return ok


# --- PBZ-053: death and respawn (SES-04) ---------------------------------------------------------------

## Instant play with the configured 3 s respawn countdown (developer test timings).
const RESPAWN_TIMINGS := {overview = 0.0, countdown = 0.0, round = 3600.0, respawn = 3.0, protection = 0.0}
const RESPAWN_HUD := "Respawning in 3,Respawning in 2,Respawning in 1,GO,"
## PBZ-054: the client's build to spend before its first death (two dodge and two jump charges, a
## 2 s reload, a larger gas tank).
const LIFE_LEVELS := {BalanceIds.Upgrade.DODGE_CHARGES: 1, BalanceIds.Upgrade.JUMP_CHARGES: 1, BalanceIds.Upgrade.HOPPER_CAPACITY: 2,
	BalanceIds.Upgrade.GAS_CAPACITY: 1}


## PBZ-053 (GAME.md §11, SES-04): the client dies twice: in the void (environmental), then by five
## hits of the host (direct). Each time the host checks that it waits at its fixed assigned spawn for
## exactly the countdown with the same life, blinking, as no target (two balls through it: no hit, no
## push) and no obstacle (the host stands inside it), that it cannot die again meanwhile, and that the
## next life begins at the respawn and can be hit again. The client checks it was held (no movement,
## no fire), that a forged shot was refused RESPAWNING, the HUD countdown 3, 2, 1, GO, and that it
## moves again after the respawn. PBZ-054 (EQ-10): before the first death the client spends hopper,
## gas and both dodge charges of a purchased build and starts a reload; the death refills hopper and
## gas (ending the reload) and resets the charges on both sides while the build stays, and right
## after the respawn the client dodges twice without a correction.
func _host_respawn() -> bool:
	if not await _host_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	var world := WorldSync.world
	var spawn := world.spawn_transform(world.assigned_spawn(client)).origin
	var started: Array = []
	var ended: Array = []
	Respawns.respawn_started.connect(func(user: String) -> void:
		if user == client:
			started.append(Time.get_ticks_msec())
	)
	Respawns.respawned.connect(func(user: String) -> void:
		if user == client:
			ended.append(Time.get_ticks_msec())
	)
	var deaths: Array = []
	Combat.eliminated.connect(func(victim: String, attacker: String, cause: StringName, _event: int) -> void:
		if victim == client:
			deaths.append([attacker, String(cause)])
	)
	var phase := ["countdown"]
	var on_client: Array = []  # [phase, result kind] of the host's balls on the client
	Projectiles.shot_resolved.connect(func(user: String, _seq: int, result: Dictionary) -> void:
		if user == mine and str(result.get("target", "")) == client:
			on_client.append([phase[0], int(result.get("kind", -1))])
	)
	var pushes := [0]
	Combat.knocked.connect(func(_attacker: String, target: String, _dv: Vector3) -> void:
		if target == client:
			pushes[0] += 1
	)
	Builds.set_levels(mine, HITS_LEVELS)
	Markers.host_refill(mine)
	Builds.set_levels(client, LIFE_LEVELS)  # PBZ-054: a build to spend
	Markers.host_refill(client)
	var flat := Vector3(-spawn.x, 0.0, -spawn.z).normalized()
	var spot := spawn + flat * 8.0
	WorldSync.teleport_player(mine, spot, atan2(flat.x, flat.z))
	# PBZ-054: the client spends outside its spawn's refill zone (which would top the tank up), facing
	# away from the host.
	WorldSync.teleport_player(client, spawn + flat * 4.0, atan2(flat.x, flat.z))
	await get_tree().create_timer(0.3).timeout
	_mark("respawn_ready")
	var life := GameState.life_of(client)
	var kept := func() -> bool:
		return LIFE_LEVELS.keys().all(func(id: Variant) -> bool: return Builds.level_of(client, id) == int(LIFE_LEVELS[id]))
	var mirror := func() -> int: return int(WorldSync.capture_player(client).get("dodge_charges", -1))
	# PBZ-054: the client spent hopper, gas and both dodge charges and reloads.
	await _mark_wait("respawn_spent", 30)
	var spent_check := func() -> bool:
		var a := Markers.ammo_of(client)
		return a.paint < a.capacity and a.gas < a.gas_capacity and a.reloading() and mirror.call() == 0
	var spent := await _step("respawn: the client spent hopper, gas and dodge charges and reloads", spent_check, 5)
	_log("respawn: before the death %s, %d dodge charge(s) in the host's mirror" % [Markers.ammo_of(client).describe(Session.host_msec()),
		mirror.call()])
	# (1) An environmental death: the client drops into the void.
	WorldSync.teleport_player(client, FALLS_OUT_POS, 0.0)
	if not await _step("respawn: the void death starts the countdown", func() -> bool:
			return Respawns.is_respawning(client) and started.size() == 1 and deaths.size() == 1, 8): return false
	await get_tree().physics_frame
	var at_spawn := proxy.global_position.distance_to(spawn)
	var held_life: bool = GameState.life_of(client) == life and Combat.is_dead(client, life)
	var refilled := Markers.ammo_of(client)
	var renewed: bool = (refilled.paint == refilled.capacity and refilled.gas == refilled.gas_capacity and not refilled.reloading()
		and mirror.call() == 2 and kept.call())
	_log("respawn: after the death %s, %d dodge charge(s) in the host's mirror, build kept %s" % [refilled.describe(Session.host_msec()),
		mirror.call(), str(kept.call())])
	var aim := func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO)
	var fired := 0
	for _i in 2:
		if await _fire_once(me, aim) >= 0:
			fired += 1
	await get_tree().create_timer(0.3).timeout
	var deaths_before := deaths.size()
	var refused: int = WorldSync.stats.respawning_deaths
	WorldSync.eliminate_void(client)  # a second death while respawning is refused
	var once: bool = deaths.size() == deaths_before and WorldSync.stats.respawning_deaths == refused + 1
	var toggles := 0
	var was := proxy.rig.visible
	var blink_until := Time.get_ticks_msec() + 600
	while Time.get_ticks_msec() < blink_until:
		await get_tree().process_frame
		if proxy.rig.visible != was:
			toggles += 1
			was = proxy.rig.visible
	WorldSync.teleport_player(mine, proxy.global_position, 0.0)  # the host stands inside it
	await get_tree().create_timer(0.3).timeout
	var inside := Vector2(me.global_position.x - proxy.global_position.x, me.global_position.z - proxy.global_position.z).length()
	var during: bool = Respawns.is_respawning(client) and proxy.respawning and proxy.collision_layer == 0
	_log("respawn: at the spawn %.2f m, same life %s, %d balls fired through it: results on it %s, pushes %d, second death refused %s, %d blinks, host inside it %.2f m, still respawning %s" % [
		at_spawn, str(held_life), fired, str(on_client), pushes[0], str(once), toggles, inside, str(during)])
	var ok := await _step("respawn: waiting at the fixed spawn with the same life, blinking, no target, no obstacle, no second death", func() -> bool:
			return (at_spawn < 0.5 and held_life and fired == 2 and on_client.is_empty() and pushes[0] == 0 and once and toggles >= 2
				and inside < 0.2 and during), 1)
	ok = await _step("respawn: the death refilled hopper and gas, ended the reload and reset the charges; the build stays", func() -> bool:
			return spent and renewed, 1) and ok
	WorldSync.teleport_player(mine, spot, atan2(flat.x, flat.z))
	if not await _step("respawn: respawned", func() -> bool: return ended.size() == 1, 5): return false
	var corrections: int = WorldSync.stats.corrections
	var waited: int = int(ended[0]) - int(started[0])
	_log("respawn: the void countdown lasted %d ms; life %d -> %d" % [waited, life, GameState.life_of(client)])
	ok = await _step("respawn: after exactly the countdown, a new life, collision and visibility back", func() -> bool:
			return (waited >= 2950 and waited < 3400 and GameState.life_of(client) == life + 1 and not proxy.respawning
				and proxy.collision_layer == PlayerCharacter.PLAYER_LAYER and proxy.rig.visible), 1) and ok
	# PBZ-054: the client dodges twice at once after its respawn: both paid by the host's mirror.
	var dodged := (await _mark_wait("respawn_dodged", 15)).strip_edges()
	await get_tree().create_timer(0.6).timeout
	var left_after: int = mirror.call()
	_log("respawn: the client dodged %s times right after its respawn; %d charge(s) left in the host's mirror, corrections %d -> %d, build kept %s" % [
		dodged, left_after, corrections, WorldSync.stats.corrections, str(kept.call())])
	ok = await _step("respawn: both dodges right after the respawn are paid (no correction), the build stays", func() -> bool:
			return dodged == "2" and left_after == 0 and WorldSync.stats.corrections == corrections and kept.call(), 1) and ok
	# (2) A direct elimination: the host hits it until five consecutive hits eliminate it.
	phase[0] = "live"
	await get_tree().create_timer(0.3).timeout
	Combat.knockback_enabled = false
	var shots := 0
	while deaths.size() < 2 and shots < 10:
		if await _fire_once(me, aim) >= 0:
			shots += 1
		await get_tree().create_timer(0.35).timeout
	Combat.knockback_enabled = true
	var hit_after := on_client.filter(func(e: Array) -> bool: return e[0] == "live").size()
	_log("respawn: %d shots after the respawn, %d on the client; deaths %s" % [shots, hit_after, str(deaths)])
	ok = await _step("respawn: the respawned client is a target again; five hits eliminate it", func() -> bool:
			return deaths.size() == 2 and deaths[1][0] == mine and deaths[1][1] == "hits" and hit_after >= 5, 3) and ok
	var second_life := GameState.life_of(client)
	if not await _step("respawn: the direct elimination starts the countdown", func() -> bool:
			return started.size() == 2 and Respawns.is_respawning(client), 3): return false
	await get_tree().physics_frame
	var at_spawn2 := proxy.global_position.distance_to(spawn)
	if not await _step("respawn: respawned again", func() -> bool: return ended.size() == 2, 5): return false
	var waited2: int = int(ended[1]) - int(started[1])
	_log("respawn: the direct countdown lasted %d ms at %.2f m from the spawn" % [waited2, at_spawn2])
	ok = await _step("respawn: the second countdown at the fixed spawn, then a new life", func() -> bool:
			return at_spawn2 < 0.5 and waited2 >= 2950 and waited2 < 3400 and GameState.life_of(client) == second_life + 1, 1) and ok
	_mark("respawn_done")
	var seen := (await _mark_wait("respawn_seen", 30)).strip_edges().split("|")
	_log("respawn: the client reported %s" % str(seen))
	return await _step("respawn: the client was held, its forged shot refused, the HUD counted down, it moves again, its resources renewed", func() -> bool:
			return (seen.size() == 5 and seen[0] == "held" and seen[1] == "refused" and seen[2] == RESPAWN_HUD and seen[3] == "moves"
				and seen[4] == "renewed"), 1) and ok


func _client_respawn() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var counts := [0, 0]
	Respawns.respawn_started.connect(func(user: String) -> void:
		if user == mine:
			counts[0] += 1
	)
	Respawns.respawned.connect(func(user: String) -> void:
		if user == mine:
			counts[1] += 1
	)
	var refused: Array = []
	Markers.local_refused.connect(func(_seq: int, reason: int) -> void: refused.append(reason))
	# PBZ-134: the first-person marker stays down while counting down and rises at the new life.
	var anim := {lowered = false, raised = 0}
	Respawns.respawned.connect(func(user: String) -> void:
		anim.raised += 1 if user == mine and (me.rig as ProceduralHumanoidRig)._raise_t == 0.0 else 0)
	var hud: Array = []
	var sample := func() -> void:
		if Respawns.is_respawning(mine) and (me.rig as ProceduralHumanoidRig)._lower_blend > 0.9:
			anim.lowered = true
		if int(counts[0]) < 1:
			return
		var text := Respawns.hud_text()
		if hud.is_empty():
			hud.append(text)
		elif str(hud[-1]) != text and not (int(counts[1]) >= 1 and str(hud[-1]) == ""):
			hud.append(text)
	get_tree().process_frame.connect(sample)
	await _mark_wait("respawn_ready", 60)
	# PBZ-054: spend hopper, gas and both dodge charges of the purchased build and start a reload.
	var capacity := Loadout.from_levels(LIFE_LEVELS, Balance.active()).hopper_capacity()
	var world := WorldSync.world
	if not await _step("respawn: the build to spend arrived, outside the refill zone", func() -> bool:
			return (me.stats.dodge_charges == 2 and me.dodge_charges == 2 and Markers.local_ammo != null
				and Markers.local_ammo.capacity == capacity and Markers.local_ammo.paint == capacity
				and not world.in_refill_zone(world.assigned_spawn(mine), MatchWorld.refill_point(me))), 10): return false
	me.input.fire = true
	await get_tree().create_timer(0.5).timeout
	me.input.fire = false
	await get_tree().create_timer(0.1).timeout
	me.input.press("reload")
	await get_tree().create_timer(0.1).timeout
	me.input.move = Vector2(1, 0)
	me.input.press("dodge")
	await get_tree().create_timer(0.2).timeout
	me.input.press("dodge")
	await _step("respawn: both dodge charges spent", func() -> bool: return me.dodge_charges == 0, 2)
	me.input.move = Vector2.ZERO
	var before := Markers.local_ammo
	var spent: bool = before.paint < before.capacity and before.gas < before.gas_capacity and before.reloading() and me.dodge_charges == 0
	_log("respawn: before the death %s, %d dodge charge(s), %d jump charge(s)" % [before.describe(Session.host_msec()), me.dodge_charges,
		me.jump_charges_left()])
	_mark("respawn_spent")
	if not await _step("respawn: counting down after the first death", func() -> bool: return counts[0] == 1, 10): return false
	# The countdown (reliable session message) may arrive before the teleport to the spawn (a gameplay
	# message, delayed by the impairment): measure from the spawn.
	var spawn := WorldSync.world.spawn_transform(WorldSync.world.assigned_spawn(mine)).origin
	if not await _step("respawn: at the spawn", func() -> bool: return me.global_position.distance_to(spawn) < 0.5, 3): return false
	# PBZ-054: the death refilled hopper and gas (ending the reload) and reset the charges; the build stays.
	var renewed_check := func() -> bool:
		var a := Markers.local_ammo
		return (a != null and a.capacity == capacity and a.paint == capacity and a.gas == a.gas_capacity and not a.reloading()
			and me.stats.dodge_charges == 2 and me.dodge_charges == 2 and me.stats.jump_charges == 2 and me.jump_charges_left() == 2)
	var renewed := await _step("respawn: full hopper, gas, dodge and jump charges at the spawn; the build kept", renewed_check, 2)
	_log("respawn: at the spawn %s, %d dodge charge(s), %d jump charge(s)" % [Markers.local_ammo.describe(Session.host_msec()),
		me.dodge_charges, me.jump_charges_left()])
	var tried: Array = await _push_and_fire(me, 0.6)
	var held: bool = float(tried[0]) < 0.05 and int(tried[1]) == 0 and me.respawning and me.collision_layer == 0
	Markers.fire_local(me, Session.host_msec())  # a modified client fires anyway
	var forged_refused := await _step("respawn: the forged shot is refused", func() -> bool:
			return refused.has(ShotClock.Refusal.RESPAWNING), 3)
	_log("respawn: while counting down moved %.3f m, fired %d; refusals %s" % [float(tried[0]), int(tried[1]), str(refused)])
	if not await _step("respawn: respawned", func() -> bool: return counts[1] == 1, 6): return false
	if not await _step("respawn: my first-person marker stayed down while counting down and rose at the new life", func() -> bool:
			return bool(anim.lowered) and int(anim.raised) == 1, 1): return false
	# PBZ-054: both dodge charges at once right after the respawn.
	var dodges_before := me.dodge_count
	me.input.move = Vector2(-1, 0)
	me.input.press("dodge")
	await get_tree().create_timer(0.2).timeout
	me.input.press("dodge")
	await get_tree().create_timer(0.2).timeout
	me.input.move = Vector2.ZERO
	var dodged := (me.dodge_count - dodges_before + 256) % 256
	_log("respawn: dodged %d times right after the respawn" % dodged)
	_mark("respawn_dodged", str(dodged))
	await get_tree().create_timer(1.0).timeout
	get_tree().process_frame.disconnect(sample)
	_log("respawn: HUD %s" % ",".join(hud))
	if not await _step("respawn: second countdown", func() -> bool: return counts[0] == 2, 40): return false
	if not await _step("respawn: respawned again", func() -> bool: return counts[1] == 2, 6): return false
	await get_tree().create_timer(0.3).timeout
	var live: Array = await _push_and_fire(me, 0.8)
	_log("respawn: after the respawn moved %.2f m" % float(live[0]))
	await _mark_wait("respawn_done", 30)
	var fresh: bool = spent and renewed and dodged == 2
	_mark("respawn_seen", "%s|%s|%s|%s|%s" % ["held" if held else "moved", "refused" if forged_refused else "accepted", ",".join(hud),
		"moves" if float(live[0]) > 1.0 else "stuck", "renewed" if fresh else "not renewed"])
	return held and forged_refused and ",".join(hud) == RESPAWN_HUD and float(live[0]) > 1.0 and fresh


## PBZ-055: the protection duel: a 1 s countdown (shortened) and the configured 3 s protection.
const PROTECT_TIMINGS := {overview = 0.0, countdown = 0.0, round = 3600.0, respawn = 1.0, protection = 3.0}
const PROTECT_HUD := "Protected 3,Protected 2,Protected 1,"


## PBZ-055 (GAME.md §11, SES-05, SES-06): the client dies in the void four times.
## (A) Protected after its respawn: five hits of the host neither count, push nor eliminate it; the
##     protection expires after exactly 3 s; then a hit lands (counted, pushes).
## (B) The death right after that hit is credited to the host. After the respawn the client fires at
##     once: the protection ends at the host's confirmation; a hit lands again.
## (C) Protected again, two blocked hits, then a void death during the protection: uncredited, and
##     the death ends the protection.
## The client checks its HUD line (3, 2, 1, hidden at its own shot) and that the blocked hits never
## moved it.
func _host_protect() -> bool:
	if not await _host_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	var world := WorldSync.world
	var spawn := world.spawn_transform(world.assigned_spawn(client)).origin
	var respawns: Array = []
	Respawns.respawned.connect(func(user: String) -> void:
		if user == client:
			respawns.append(Time.get_ticks_msec())
	)
	var ends: Array = []
	Respawns.protection_changed.connect(func(user: String, on: bool) -> void:
		if user == client and not on:
			ends.append(Time.get_ticks_msec())
	)
	var deaths: Array = []
	Combat.eliminated.connect(func(victim: String, attacker: String, cause: StringName, _event: int) -> void:
		if victim == client:
			deaths.append([attacker, String(cause)])
	)
	var landed: Array = [0]  # the host's balls resolved on the client
	Projectiles.shot_resolved.connect(func(user: String, _seq: int, result: Dictionary) -> void:
		if user == mine and str(result.get("target", "")) == client:
			landed[0] += 1
	)
	var pushes := [0]
	Combat.knocked.connect(func(_attacker: String, target: String, _dv: Vector3) -> void:
		if target == client:
			pushes[0] += 1
	)
	Builds.set_levels(mine, HITS_LEVELS)
	Markers.host_refill(mine)
	var flat := Vector3(-spawn.x, 0.0, -spawn.z).normalized()
	var spot := spawn + flat * 8.0
	WorldSync.teleport_player(mine, spot, atan2(flat.x, flat.z))
	await get_tree().create_timer(0.3).timeout
	_mark("protect_ready")
	var aim := func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO)
	# (A) Protected: blocked hits, then the expiry, then a hit lands.
	if not await _protect_void(client, deaths, 1) or not await _step("protect: respawn 1", func() -> bool: return respawns.size() >= 1, 8): return false
	var protected_at_respawn: bool = Respawns.is_protected(client)
	var c0: Dictionary = Combat.stats.duplicate()
	var landed0: int = landed[0]
	var fired := await _protect_fire(me, aim, 5)
	await get_tree().create_timer(0.4).timeout
	var blocked: int = Combat.stats.protected_hits - int(c0.protected_hits)
	var impacts: int = Combat.stats.protected_impacts - int(c0.protected_impacts)
	var still_protected: bool = Respawns.is_protected(client)
	var moved := Vector2(proxy.global_position.x - spawn.x, proxy.global_position.z - spawn.z).length()  # horizontal (the marker is 0.05 m up)
	_log("protect: protected at the respawn %s; %d shots fired, %d on the client, %d blocked hits, %d blocked impacts, pushes %d, enemy hits %d, chains %d, deaths %d, moved %.2f m, still protected %s" % [
		str(protected_at_respawn), fired, landed[0] - landed0, blocked, impacts, pushes[0], Combat.stats.enemy_hits - int(c0.enemy_hits),
		Combat.chains.size(), deaths.size(), moved, str(still_protected)])
	var ok := await _step("protect: five hits on the protected client neither count, push nor eliminate it", func() -> bool:
			return (protected_at_respawn and fired == 5 and landed[0] - landed0 == 5 and blocked == 5 and impacts == 5 and pushes[0] == 0
				and Combat.stats.enemy_hits == int(c0.enemy_hits) and Combat.chains.size() == 0 and deaths.size() == 1 and moved < 0.05
				and still_protected), 1)
	if not await _step("protect: expired", func() -> bool: return ends.size() >= 1, 4): return false
	var lasted: int = int(ends[0]) - int(respawns[0])
	_log("protect: the protection lasted %d ms (expired %d)" % [lasted, Respawns.stats.protection_expired])
	ok = await _step("protect: the protection expires after exactly 3 s", func() -> bool:
			return lasted >= 2950 and lasted < 3400 and int(Respawns.stats.protection_expired) == 1, 1) and ok
	var hits_before: int = Combat.stats.enemy_hits
	await _protect_fire(me, aim, 1)
	ok = await _step("protect: after the expiry a hit counts and pushes", func() -> bool:
			return Combat.stats.enemy_hits == hits_before + 1 and pushes[0] == 1, 3) and ok
	await get_tree().create_timer(0.5).timeout
	# (B) The death after that hit is credited; the client fires at once after its respawn.
	if not await _protect_void(client, deaths, 2): return false
	_log("protect: the second death %s" % str(deaths[1]))
	ok = await _step("protect: the death after a landed hit is credited to the host", func() -> bool: return deaths[1][0] == mine, 1) and ok
	if not await _step("protect: respawn 2", func() -> bool: return respawns.size() >= 2, 8): return false
	if not await _step("protect: the client's shot ends its protection", func() -> bool: return ends.size() >= 2, 4): return false
	var by_fire: int = int(ends[1]) - int(respawns[1])
	_log("protect: the protection ended %d ms after the respawn (ended by fire %d)" % [by_fire, Respawns.stats.protection_fired])
	ok = await _step("protect: the protection ended by the client's fire, early", func() -> bool:
			return by_fire < 1500 and int(Respawns.stats.protection_fired) == 1, 1) and ok
	hits_before = Combat.stats.enemy_hits
	await _protect_fire(me, aim, 1)
	ok = await _step("protect: once it fired, a hit counts and pushes", func() -> bool:
			return Combat.stats.enemy_hits == hits_before + 1 and pushes[0] == 2, 3) and ok
	await get_tree().create_timer(0.5).timeout
	# (C) An environmental death during the protection: uncredited; the death ends the protection.
	if not await _protect_void(client, deaths, 3) or not await _step("protect: respawn 3", func() -> bool: return respawns.size() >= 3, 8): return false
	var died_before: int = Respawns.stats.protection_died
	var blocked_before: int = Combat.stats.protected_hits
	await _protect_fire(me, aim, 2)
	await get_tree().create_timer(0.3).timeout
	var blocked_c: int = Combat.stats.protected_hits - blocked_before
	var protected_c: bool = Respawns.is_protected(client)
	if not await _protect_void(client, deaths, 4): return false
	_log("protect: %d blocked hits, protected %s, then the void: %s; ended by death %d" % [blocked_c, str(protected_c), str(deaths[3]),
		Respawns.stats.protection_died])
	ok = await _step("protect: a void death during the protection is uncredited and ends it", func() -> bool:
			return (blocked_c == 2 and protected_c and deaths[3][0] == "" and deaths[3][1] == "void"
				and int(Respawns.stats.protection_died) == died_before + 1 and not Respawns.is_protected(client)), 1) and ok
	if not await _step("protect: respawn 4", func() -> bool: return respawns.size() >= 4, 8): return false
	_mark("protect_done")
	var seen := (await _mark_wait("protect_seen", 30)).strip_edges().split("|")
	_log("protect: the client reported %s" % str(seen))
	return await _step("protect: the client's HUD counted 3, 2, 1, hid at its shot, and the blocked hits never moved it", func() -> bool:
			return seen.size() == 3 and seen[0] == PROTECT_HUD and seen[1] == "hidden" and seen[2] == "still", 1) and ok


## PBZ-055: the host drops the client into the void unless it is dead already (a landed push may have
## thrown it there); waits for death `count`.
func _protect_void(client: String, deaths: Array, count: int) -> bool:
	if deaths.size() < count and not Respawns.is_respawning(client):
		WorldSync.teleport_player(client, FALLS_OUT_POS, 0.0)
	return await _step("protect: death %d" % count, func() -> bool: return deaths.size() >= count, 8)


func _protect_fire(me: PlayerCharacter, aim: Callable, shots: int) -> int:
	var fired := 0
	for _i in shots:
		if await _fire_once(me, aim) >= 0:
			fired += 1
	return fired


func _client_protect() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var respawned := [0]
	Respawns.respawned.connect(func(user: String) -> void:
		if user == mine:
			respawned[0] += 1
	)
	var hud: Array = []
	var sample := func() -> void:
		if int(respawned[0]) != 1:
			return
		var text := Respawns.protection_text()
		if hud.is_empty() or str(hud[-1]) != text:
			hud.append(text)
	get_tree().process_frame.connect(sample)
	await _mark_wait("protect_ready", 60)
	var spawn := WorldSync.world.spawn_transform(WorldSync.world.assigned_spawn(mine)).origin
	# (A) Protected: the host's hits never move it; its line counts down.
	if not await _step("protect: first respawn", func() -> bool: return respawned[0] == 1, 15): return false
	if not await _step("protect: protected", func() -> bool: return Respawns.is_protected(mine), 3): return false
	var drift := 0.0
	while Respawns.is_protected(mine):
		# Horizontal: the spawn marker stands 0.05 m above the floor, onto which the character settles.
		drift = maxf(drift, Vector2(me.global_position.x - spawn.x, me.global_position.z - spawn.z).length())
		await get_tree().physics_frame
	_log("protect: drift from the spawn while protected %.3f m; HUD %s" % [drift, ",".join(hud)])
	# (B) Fires at once after its second respawn (away from the host): the line hides at once.
	if not await _step("protect: second respawn", func() -> bool: return respawned[0] == 2, 30): return false
	var away := me.rotation.y + PI
	var shot := await _fire_once(me, func() -> void:
		me.rotation.y = away
		me.pitch = 0.3
	)
	var hidden := shot >= 0 and Respawns.protection_text() == ""
	_log("protect: fired %d; line hidden at once %s (protected on the host still: %s)" % [shot, str(hidden), str(Respawns.is_protected(mine))])
	get_tree().process_frame.disconnect(sample)
	await _mark_wait("protect_done", 60)
	var hud_text := ",".join(hud)
	_mark("protect_seen", "%s|%s|%s" % [hud_text, "hidden" if hidden else "shown", "still" if drift < 0.05 else "moved %.2f" % drift])
	return hud_text == PROTECT_HUD and hidden and drift < 0.05


# --- PBZ-097: moving platforms across two peers (GEN-09, MOV-10) -----------------------------------

## One long round on an arena with a moving platform (platforms forced on, on both peers alike).
const PLAT_TIMINGS := {overview = 0.0, countdown = 0.0, round = 240.0, results = 0.5, shop = 0.5, maps = 1, arena = 30.0}
## A rider is carried one physics step behind its platform (the engine moves it by the platform's
## last motion), and the platform follows the real-time arena clock, so a frame hitch is one large
## step. During a move a rider's offset from the slab's top centre may drift by the largest step its
## peer saw, a proxy's by the largest steps of both peers (the owner's state, then the watcher's
## platform), plus this margin (m).
const PLAT_LAG_MARGIN := 0.08
## Largest drift once the platform rests again: its own character (nothing accumulates) and the
## other peer's proxy (m).
const PLAT_OWN_SETTLED := 0.03
const PLAT_PROXY_SETTLED := 0.1
## Physics frames after a move before the settled drift is measured (the proxy's interpolation).
const PLAT_SETTLE_FRAMES := 45


## The first developer seed from GEN_SEED whose two-player arena has a moving platform (platforms
## forced on): the same on every peer.
static func _platform_seed() -> int:
	for s in 40:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s, 2))
		if result.ok() and not FeatureKit.of_kind(result.definition["features"], "platform").is_empty():
			return GEN_SEED + s
	return GEN_SEED


## The first moving platform of the arena this peer holds, or null.
func _platform0() -> MovingPlatform:
	var world := WorldSync.world as GeneratedArena
	return world.moving_platform(0) if world != null else null


## The arena time (s) of the next beginning of `platform`'s rest at its first dock, at least
## `lead` seconds ahead.
static func _next_boarding(platform: MovingPlatform, lead: float) -> float:
	var now := MatchPhases.arena_ms() / 1000.0
	var period := FeatureKit.platform_period(platform.record)
	var wait := period - fposmod(now + float(platform.record["offset"]), period)
	return now + (wait if wait >= lead else wait + period)


## Follows `body` (a character standing on the resting `platform`) through the platform's next
## move: {drift: largest drift of its offset from the slab's top centre (m), off: frames off the
## slab, frames, step: largest platform step in one physics frame on this peer (m), settled: the
## drift PLAT_SETTLE_FRAMES frames after the move, within the rest (m)}.
func _follow_ride(body: PlayerCharacter, platform: MovingPlatform) -> Dictionary:
	var limit := Time.get_ticks_msec() + int(FeatureKit.platform_period(platform.record) * 1000.0) + 5000
	while platform.velocity_at(platform.last_t).length() < 0.001 and Time.get_ticks_msec() < limit:
		await get_tree().physics_frame
	var rel := body.global_position - platform.global_position
	var last := platform.global_position
	var drift := 0.0
	var step := 0.0
	var off := 0
	var frames := 0
	while platform.velocity_at(platform.last_t).length() >= 0.001 and Time.get_ticks_msec() < limit:
		await get_tree().physics_frame
		frames += 1
		step = maxf(step, platform.global_position.distance_to(last))
		last = platform.global_position
		drift = maxf(drift, (body.global_position - platform.global_position).distance_to(rel))
		if not platform.carries(platform.global_position, body.global_position, 0.3, 0.6):
			off += 1
	for _i in mini(PLAT_SETTLE_FRAMES, int(float(platform.record["dwell"]) * 60.0 * 0.8)):
		await get_tree().physics_frame
	var settled := (body.global_position - platform.global_position).distance_to(rel)
	return {drift = drift, off = off, frames = frames, step = step, settled = settled}


## A ride report as mark text.
static func _ride_text(r: Dictionary) -> String:
	return "%.3f;%d;%d;%.3f;%.3f" % [float(r.drift), int(r.off), int(r.frames), float(r.step), float(r.settled)]


## A ride report from mark text, or {} when malformed.
static func _ride_of(text: String) -> Dictionary:
	var f := text.strip_edges().split(";")
	if f.size() != 5:
		return {}
	return {drift = float(f[0]), off = int(f[1]), frames = int(f[2]), step = float(f[3]), settled = float(f[4])}


static func _ride_log(r: Dictionary) -> String:
	if r.is_empty():
		return "(no report)"
	return "drift %.3f m (largest platform step %.3f m), settled %.3f m, %d of %d frames off" % [float(r.drift), float(r.step),
		float(r.settled), int(r.off), int(r.frames)]


## A character's own ride: carried through a whole move, at most two frames off the slab, lagging
## at most its largest platform step, and nothing accumulated.
static func _own_ride_ok(r: Dictionary) -> bool:
	return (not r.is_empty() and int(r.frames) > 30 and int(r.off) <= 2 and float(r.drift) <= float(r.step) + PLAT_LAG_MARGIN
		and float(r.settled) <= PLAT_OWN_SETTLED)


## A proxy's ride `seen` by the other peer, whose rider reported its own ride `rider`: never off the
## slab, lagging at most both peers' largest steps, and settled on the slab where the rider stands.
static func _proxy_ride_ok(seen: Dictionary, rider: Dictionary) -> bool:
	return (not seen.is_empty() and not rider.is_empty() and int(seen.frames) > 30 and int(seen.off) == 0
		and float(seen.drift) <= float(rider.step) + float(seen.step) + PLAT_LAG_MARGIN and float(seen.settled) <= PLAT_PROXY_SETTLED)


## Host: a character of `user_id` back at its spawn.
func _plat_home(user_id: String) -> void:
	var world := WorldSync.world as GeneratedArena
	var at := world.spawn_transform(world.assigned_spawn(user_id))
	WorldSync.teleport_player(user_id, at.origin, at.basis.get_euler().y, "platform test")


## PBZ-097 (GEN-09, MOV-10): both peers build the same arena with a moving platform and agree on
## where it is (the arena clock). The host places the client on the resting platform: the client's
## own character is carried through the move (its report), the host accepts every state of the
## ride (no correction, no recovery) and shows the client's proxy riding with the platform; then
## the host rides and the client checks its proxy of the host the same way. Each rider stays on the
## platform until the other peer has measured the rest after the move.
func _host_plat_gen() -> bool:
	MatchArena.test_seed = _platform_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("plat: combat on a generated arena with a moving platform", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _platform0() != null and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var platform := _platform0()
	var client := _other_user()
	var proxy: PlayerCharacter = WorldSync.players.get(client)
	var me := WorldSync.local_player()
	var record := platform.record
	var from: Vector3 = record["from"]
	var to: Vector3 = record["to"]
	var along := Vector3(to.x - from.x, 0.0, to.z - from.z).normalized()
	var yaw := atan2(-along.x, -along.z)
	var period := FeatureKit.platform_period(record)
	_log("plat: seed %d, %s %.1f m from %s to %s, move %.2f s, dwell %.2f s, peak %.1f m/s, gravity ×%s" % [MatchArena.test_seed, str(record["id"]),
		from.distance_to(to), str(from), str(to), float(record["move"]), float(record["dwell"]), FeatureKit.platform_peak_speed(record),
		GenSelectionStage.gravity_text((WorldSync.world as GeneratedArena).gravity_multiplier_value())])
	# (A) The client rides.
	var board := _next_boarding(platform, 1.0)
	if not await _step("plat: the platform rests at its first dock", func() -> bool: return MatchPhases.arena_ms() / 1000.0 >= board + 0.1, period + 5.0): return false
	var corrections := int(WorldSync.stats.corrections)
	var recoveries := int(WorldSync.stats.recoveries)
	WorldSync.teleport_player(client, from + Vector3.UP * 0.05, yaw, "platform test")
	var watched: Dictionary = await _follow_ride(proxy, platform)
	var ride := _ride_of(await _mark_wait("plat_ride", 30))
	var corrected := int(WorldSync.stats.corrections) - corrections
	var recovered := int(WorldSync.stats.recoveries) - recoveries
	_plat_home(client)
	_log("plat: client ride: own %s; its proxy on the host %s; %d corrections, %d recoveries" % [_ride_log(ride), _ride_log(watched),
		corrected, recovered])
	var ok := await _step("plat: the client is carried; the host accepts the ride and shows its proxy riding the platform", func() -> bool:
			return _own_ride_ok(ride) and _proxy_ride_ok(watched, ride) and corrected == 0 and recovered == 0, 1)
	# (B) The host rides.
	var board2 := _next_boarding(platform, 1.0)
	if not await _step("plat: the platform rests at its first dock again", func() -> bool: return MatchPhases.arena_ms() / 1000.0 >= board2 + 0.1, period + 5.0): return false
	WorldSync.teleport_player(Session.local_user_id(), from + Vector3.UP * 0.05, yaw, "platform test")
	var own: Dictionary = await _follow_ride(me, platform)
	_mark("plat_host_ride", _ride_text(own))
	var watch := _ride_of(await _mark_wait("plat_watch", 30))
	_plat_home(Session.local_user_id())
	_log("plat: host ride: own %s; its proxy on the client %s" % [_ride_log(own), _ride_log(watch)])
	ok = await _step("plat: the host is carried and the client shows its proxy riding the platform", func() -> bool:
			return _own_ride_ok(own) and _proxy_ride_ok(watch, own), 1) and ok
	Session.return_to_lobby()
	ok = await _step("plat: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("plat_lobby", 20)).strip_edges() == "back") and ok
	return ok


func _client_plat_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("plat: combat on a generated arena with a moving platform", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _platform0() != null and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var platform := _platform0()
	var me := WorldSync.local_player()
	var host: PlayerCharacter = WorldSync.players.get(_other_user())
	var period := FeatureKit.platform_period(platform.record)
	# (A) Placed on the resting platform by the host, carried through its move.
	if not await _step("plat: placed on the platform by the host", func() -> bool: return me.on_platform == platform, period + 10.0): return false
	var own: Dictionary = await _follow_ride(me, platform)
	_mark("plat_ride", _ride_text(own))
	# (B) The host's proxy on the platform through its next move.
	if not await _step("plat: the host stands on the platform", func() -> bool:
			return platform.carries(platform.global_position, host.global_position, 0.3, 0.6), 2.0 * period + 10.0): return false
	var seen: Dictionary = await _follow_ride(host, platform)
	var rider := _ride_of(await _mark_wait("plat_host_ride", 30))
	_mark("plat_watch", _ride_text(seen))
	_log("plat: own ride %s; the host's proxy %s; the host's own ride %s" % [_ride_log(own), _ride_log(seen), _ride_log(rider)])
	if not await _step("plat: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("plat_lobby", "back")
	return _own_ride_ok(own) and _proxy_ride_ok(seen, rider)


# --- PBZ-098: breaking bridges across two peers (GEN-09) -----------------------------------------

## Largest difference between a tile change's arena time on a peer and the time the trigger and the
## record predict (s): the change happens on the first physics frame at or after it, and the
## client's arena clock follows the host's within its synchronization error.
const BRIDGE_TIME_MARGIN := 0.15


## The first developer seed from GEN_SEED whose two-player arena has a breaking bridge of at least
## three tiles (bridges forced on, all breaking, on every peer): the same on every peer.
static func _bridge_seed() -> int:
	for s in 40:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s, 2))
		if result.ok() and FeatureKit.of_kind(result.definition["features"], "collapse").any(
				func(f: Dictionary) -> bool: return f["trigger"] == "step" and int(f["tiles"]) >= 3):
			return GEN_SEED + s
	return GEN_SEED


## The first breaking bridge of the arena this peer holds, or null.
func _bridge0() -> CollapseBridge:
	var world := WorldSync.world as GeneratedArena
	if world == null:
		return null
	for bridge in world.collapse_bridges():
		if str(bridge.record["trigger"]) == "step":
			return bridge
	return null


## Records every change of `bridge`'s tile `tile` on this peer as [state, arena seconds] in `into`.
static func _watch_tile(bridge: CollapseBridge, tile: int, into: Array) -> void:
	bridge.tile_changed.connect(func(i: int, state: int, t: float) -> void:
		if i == tile:
			into.append([state, t]))


static func _changes_text(changes: Array) -> String:
	return ",".join(PackedStringArray(changes.map(func(c: Array) -> String: return "%d@%.3f" % [int(c[0]), float(c[1])])))


static func _changes_of(text: String) -> Array:
	var out: Array = []
	for part in text.strip_edges().split(",", false):
		var f := part.split("@")
		if f.size() == 2:
			out.append([int(f[0]), float(f[1])])
	return out


## A tile's changes on a peer after a trigger at `at` (s): warning, gone at `at + warning`, solid
## again at `at + warning + reset`, nothing else. The host's warning starts at the trigger; a
## client's when the trigger arrives (`strict_warning` false), before the tile gives way.
static func _tile_course_ok(changes: Array, at: float, warning: float, reset: float, strict_warning: bool) -> bool:
	if changes.size() != 3:
		return false
	var states: Array = changes.map(func(c: Array) -> int: return int(c[0]))
	if states != [FeatureKit.Collapse.WARNING, FeatureKit.Collapse.DOWN, FeatureKit.Collapse.INTACT]:
		return false
	var warned := float(changes[0][1])
	if (absf(warned - at) > BRIDGE_TIME_MARGIN) if strict_warning else (warned < at - BRIDGE_TIME_MARGIN or warned >= float(changes[1][1])):
		return false
	return absf(float(changes[1][1]) - (at + warning)) <= BRIDGE_TIME_MARGIN and absf(float(changes[2][1]) - (at + warning + reset)) <= BRIDGE_TIME_MARGIN


## PBZ-098 (GEN-09): both peers build the same arena with a breaking bridge. The host places the
## client on its middle tile: the host triggers that tile alone from the client's reported feet and
## replicates the trigger time; both peers shake the tile, let it give way at the trigger plus the
## warning (arena clock) and restore it after the reset; the client's own character falls through
## and the host accepts the fall (no correction, no recovery) and shows its proxy falling; the host
## forgets the trigger once the tile stands again, and the client receives that.
func _host_bridge_gen() -> bool:
	MatchArena.test_seed = _bridge_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("bridge: combat on a generated arena with a breaking bridge", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _bridge0() != null and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var bridge := _bridge0()
	var rec := bridge.record
	var k := int(rec["tiles"]) / 2
	var key := Collapses.key_of(bridge.index, k)
	var tile := FeatureKit.collapse_tile(rec, k)
	var from: Vector3 = rec["from"]
	var to: Vector3 = rec["to"]
	var along := Vector3(to.x - from.x, 0.0, to.z - from.z).normalized()
	var warning := float(rec["warning"])
	var reset := float(rec["reset"])
	var client := _other_user()
	var proxy: PlayerCharacter = WorldSync.players.get(client)
	_log("bridge: seed %d, %s %.1f m, %d tiles, warning %.1f s, reset %.1f s, gravity ×%s; the client goes on tile %d" % [MatchArena.test_seed,
		str(rec["id"]), from.distance_to(to), int(rec["tiles"]), warning, reset,
		GenSelectionStage.gravity_text((WorldSync.world as GeneratedArena).gravity_multiplier_value()), k])
	var changes: Array = []
	_watch_tile(bridge, k, changes)
	var corrections := int(WorldSync.stats.corrections)
	var recoveries := int(WorldSync.stats.recoveries)
	var triggered := int(Collapses.stats.triggered)
	if (await _mark_wait("bridge_ready", 30)).strip_edges() != "%d;%d" % [bridge.index, k]:
		_log("bridge: the client watches another bridge or tile")
		return false
	WorldSync.teleport_player(client, tile.origin + tile.basis.y * 0.05, atan2(-along.x, -along.z), "bridge test")
	if not await _step("bridge: the host triggers the tile under the client", func() -> bool: return Collapses.triggers.has(key), 10): return false
	var at_ms := int(Collapses.triggers[key])
	var at := float(at_ms) / 1000.0
	var top := tile.origin.y
	var proxy_fell := await _step("bridge: the host shows the client's proxy falling through the tile", func() -> bool:
			return is_instance_valid(proxy) and proxy.global_position.y < top - 1.0, warning + 5.0)
	var corrected := int(WorldSync.stats.corrections) - corrections
	var recovered := int(WorldSync.stats.recoveries) - recoveries
	if not await _step("bridge: the tile stands again and the host forgets its trigger", func() -> bool:
			return not Collapses.triggers.has(key) and MatchPhases.arena_ms() / 1000.0 >= at + warning + reset + 0.3, warning + reset + 10.0): return false
	var only := int(Collapses.stats.triggered) - triggered
	var seen := (await _mark_wait("bridge_seen", 30)).strip_edges().split(";")
	var client_ms := int(seen[0]) if seen.size() == 3 else -1
	var client_changes := _changes_of(seen[1]) if seen.size() == 3 else []
	var client_fell := seen.size() == 3 and seen[2] == "fell"
	_log("bridge: trigger at %d ms (%d tile(s) triggered); host %s; client %s (trigger %d ms, own character %s); proxy fell %s; %d corrections, %d recoveries" % [
		at_ms, only, _changes_text(changes), _changes_text(client_changes), client_ms, "fell" if client_fell else "did not fall", proxy_fell, corrected, recovered])
	var ok := await _step("bridge: one trigger, the same on both peers; the tile gives way and stands again at the same arena times; the client falls through, accepted by the host", func() -> bool:
			return (only == 1 and client_ms == at_ms and _tile_course_ok(changes, at, warning, reset, true)
				and _tile_course_ok(client_changes, at, warning, reset, false) and client_fell and proxy_fell and corrected == 0 and recovered == 0), 1)
	Session.return_to_lobby()
	ok = await _step("bridge: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("bridge_lobby", 20)).strip_edges() == "back") and ok
	return ok


func _client_bridge_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("bridge: combat on a generated arena with a breaking bridge", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _bridge0() != null and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var bridge := _bridge0()
	var k := int(bridge.record["tiles"]) / 2
	var key := Collapses.key_of(bridge.index, k)
	var top := FeatureKit.collapse_tile(bridge.record, k).origin.y
	var me := WorldSync.local_player()
	var changes: Array = []
	_watch_tile(bridge, k, changes)
	_mark("bridge_ready", "%d;%d" % [bridge.index, k])
	if not await _step("bridge: placed on the middle tile by the host", func() -> bool:
			return me.grounded and bridge.stands_on(k, me.global_position), 30): return false
	if not await _step("bridge: the host's trigger arrives", func() -> bool: return Collapses.triggers.has(key), 10): return false
	var at_ms := int(Collapses.triggers[key])
	var fell := await _step("bridge: the tile gives way under the client's own character", func() -> bool:
			return is_instance_valid(me) and me.global_position.y < top - 1.0, float(bridge.record["warning"]) + 5.0)
	if not await _step("bridge: the host's forgetting of the trigger arrives", func() -> bool:
			return not Collapses.triggers.has(key) and changes.size() >= 3, float(bridge.record["warning"]) + float(bridge.record["reset"]) + 10.0):
		pass
	_mark("bridge_seen", "%d;%s;%s" % [at_ms, _changes_text(changes), "fell" if fell else "stood"])
	_log("bridge: trigger at %d ms; tile %d %s; own character %s" % [at_ms, k, _changes_text(changes), "fell" if fell else "did not fall"])
	if not await _step("bridge: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("bridge_lobby", "back")
	return fell and not Collapses.triggers.has(key)


# --- PBZ-099: lethal hazards across two peers (CMB-15, GEN-08) ------------------------------------

## The lava duel's test timings: one long round, a 1 s respawn and no spawn protection (a protected
## player's death is uncredited, GAME.md §11).
const LAVA_TIMINGS := {overview = 0.0, countdown = 0.0, round = 240.0, results = 0.5, shop = 0.5, maps = 1, arena = 30.0,
	respawn = 1.0, protection = 0.0}
## Seconds between the host's hit and the client's walk into the lava (CMB-15: more than ten).
const LAVA_DELAY := 11.0
## Where players stand around a pool: this far beyond its largest radius, on the level ring its site
## keeps (2 m beyond the nominal radius, generation.md "Hazards and the void boundary").
const LAVA_RING := 1.2
const LAVA_MIN_RADIUS := 3.0
## PBZ-104: level ground the hit in (B) may push the client over, beyond its ring point (m).
const LAVA_PUSH_ROOM := 5.0


## The first developer seed from GEN_SEED whose two-player arena at gravity ×1 has a lava pool of at
## least LAVA_MIN_RADIUS (lava forced on every peer): the same on every peer.
static func _lava_seed() -> int:
	for s in 60:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s, 2))
		if result.ok() and is_equal_approx(float(result.definition["gravity"]), 1.0) and (result.definition["hazards"] as Array).any(
				func(h: Dictionary) -> bool: return HazardKit.radius(h) >= LAVA_MIN_RADIUS):
			return GEN_SEED + s
	return GEN_SEED


## The first pool of at least LAVA_MIN_RADIUS of the arena this peer holds, or {}.
func _lava_pool() -> Dictionary:
	var world := WorldSync.world as GeneratedArena
	if world == null:
		return {}
	for pool: Dictionary in world.hazards:
		if HazardKit.radius(pool) >= LAVA_MIN_RADIUS:
			return pool
	return {}


## A point of the level ring around `pool` in the direction `angle` (rad), at its surface height.
static func _ring_point(pool: Dictionary, angle: float) -> Vector3:
	var c: Vector3 = pool["center"]
	var d := HazardKit.radius(pool) + LAVA_RING
	return Vector3(c.x + cos(angle) * d, c.y, c.z + sin(angle) * d)


## PBZ-104: the client's ring angle for the hit in (B): the first of eight directions (from 0.5 π)
## whose ground continues level for LAVA_PUSH_ROOM beyond the client's ring point, away from every
## pool (the host's ball pushes it that way), with ground under the host's opposite ring point;
## else 0.5 π. A pool near the arena's edge otherwise pushes the client off into the void.
func _lava_push_angle(pool: Dictionary, bodies: Array) -> float:
	var world := WorldSync.world as GeneratedArena
	var space := world.get_world_3d().direct_space_state
	var level := (pool["center"] as Vector3).y
	var exclude: Array[RID] = []
	for body: PlayerCharacter in bodies:
		exclude.append(body.get_rid())
	var ground := func(p: Vector3) -> bool:
		for other: Dictionary in world.hazards:
			var oc: Vector3 = other["center"]
			if Vector2(p.x - oc.x, p.z - oc.z).length() < HazardKit.radius(other) + 0.5:
				return false
		var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 3.0)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		return not hit.is_empty() and absf((hit.position as Vector3).y - level) < 0.6
	for k in 8:
		var angle := 0.5 * PI + TAU * k / 8.0
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var fine: bool = ground.call(_ring_point(pool, angle + PI))
		var step := 1.0
		while fine and step <= LAVA_PUSH_ROOM:
			fine = ground.call(_ring_point(pool, angle) + out * step)
			step += 1.0
		if fine:
			return angle
	return 0.5 * PI


## The yaw facing the pool's centre from `at`.
static func _facing_pool(at: Vector3, pool: Dictionary) -> float:
	var c: Vector3 = pool["center"]
	var along := Vector3(c.x - at.x, 0.0, c.z - at.z).normalized()
	return atan2(-along.x, -along.z)


## Host: places `user` (body `body`) on the pool's ring at `angle`, facing the lava (no reason: a
## placement keeps the player's attribution), and waits until it stands there: for the client, by its
## own states after the teleport (the host's proxy jumps there at once, before the client knows).
func _lava_place(user: String, body: PlayerCharacter, pool: Dictionary, angle: float) -> bool:
	var spot := _ring_point(pool, angle)
	WorldSync.teleport_player(user, spot, _facing_pool(spot, pool))
	var own := user == Session.local_user_id()
	return await _step("lava: %s stands on the ring around the pool" % ("the host" if own else "the client"), func() -> bool:
			return ((own or bool(WorldSync._records.get(user, {}).get("has_seq", false))) and body.grounded
				and Vector2(body.global_position.x - spot.x, body.global_position.z - spot.z).length() < 0.3 and body.velocity.length() < 0.5), 5)


## A death as mark text: victim and attacker as "host", "client" or "", cause, event.
static func _lava_death_text(d: Array, host: String) -> String:
	var who := func(user: String) -> String: return "" if user == "" else ("host" if user == host else "client")
	return "%s:%s:%s:%d" % [who.call(d[0]), who.call(d[1]), d[2], int(d[3])]


## PBZ-099 (GAME.md §4.4 and §9.2, CMB-15, GEN-08): lava kills on both peers' terms, decided by the
## host. On a generated arena with lava (forced on both peers, gravity ×1): (A) the client walks into
## a pool alone: one uncredited lava death, nothing more while its body is still in the lava;
## (B) the host hits the client across the pool, the client keeps jumping for 11 s (never 3 s of
## stable ground) and then walks into the lava: one lava death credited to the host more than ten
## seconds after its hit, with one environmental elimination event; (C) the host walks into the lava
## itself: one uncredited death. The client receives the same three announcements.
func _host_lava_gen() -> bool:
	MatchArena.test_seed = _lava_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("lava: combat on a generated arena with lava", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not _lava_pool().is_empty() and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var pool := _lava_pool()
	var mine := Session.local_user_id()
	var client := _other_user()
	var me := WorldSync.local_player()
	me.input.scripted = true
	var proxy: PlayerCharacter = WorldSync.players.get(client)
	var deaths: Array = []
	Combat.eliminated.connect(func(victim: String, attacker: String, cause: StringName, event: int) -> void:
		deaths.append([victim, attacker, String(cause), event]))
	var scores: Array = []
	Combat.scored.connect(func(event: Dictionary) -> void:
		if int(event.kind) == BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION:
			scores.append(event))
	var hits := [0]
	Combat.knocked.connect(func(attacker: String, target: String, _dv: Vector3) -> void:
		if attacker == mine and target == client:
			hits[0] += 1)
	WorldSync.player_eliminated.connect(func(user: String, _cause: StringName) -> void:
		if user == mine:
			me.input.move = Vector2.ZERO)
	_log("lava: seed %d, %s radius %.1f m at %s (%d pools), gravity ×%s" % [MatchArena.test_seed, str(pool["id"]), HazardKit.radius(pool),
		str(pool["center"]), (WorldSync.world as GeneratedArena).hazards.size(),
		GenSelectionStage.gravity_text((WorldSync.world as GeneratedArena).gravity_multiplier_value())])
	if (await _mark_wait("lava_ready", 30)).strip_edges() != "1": return false
	var push_angle := _lava_push_angle(pool, [me, proxy])
	_log("lava: the client stands at %.2f rad for the hit, the host opposite" % push_angle)
	var lava_deaths := int(WorldSync.stats.hazard_eliminations)
	var ok := true
	# (A) The client walks into the lava alone.
	var life := GameState.life_of(client)
	if not await _lava_place(client, proxy, pool, 0.0): return false
	_mark("lava_go_a")
	if not await _step("lava (alone): the client walks into the lava", func() -> bool: return deaths.size() >= 1, 10): return false
	await get_tree().create_timer(1.5).timeout
	_log("lava (alone): %s" % str(deaths))
	ok = await _step("lava (alone): one uncredited lava death of the client, a new life, nothing more", func() -> bool:
			return (deaths.size() == 1 and deaths[0][0] == client and deaths[0][1] == "" and deaths[0][2] == "lava"
				and int(WorldSync.stats.hazard_eliminations) == lava_deaths + 1 and GameState.life_of(client) == life + 1 and scores.is_empty()), 1) and ok
	# (B) A hit across the pool, eleven seconds of hopping, then the walk in.
	if not await _step("lava: the client lives again", func() -> bool: return Respawns.alive(client) and not Respawns.is_respawning(client), 10): return false
	life = GameState.life_of(client)
	Builds.set_levels(mine, HITS_LEVELS)
	Markers.host_refill(mine)
	if not await _lava_place(client, proxy, pool, push_angle): return false
	if not await _lava_place(mine, me, pool, push_angle + PI): return false
	var before := int(hits[0])
	var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO))
	if not await _step("lava: the host's ball hits the client across the pool", func() -> bool: return seq >= 0 and int(hits[0]) > before, 3): return false
	if not await _step("lava: the client is attributed to the host", func() -> bool: return Combat.attribution.attacker_of(client, life) == mine, 1): return false
	var hit_at := float(Combat.attribution.entry_of(client).get("at", Session.host_msec()))
	_mark("lava_hop_b")
	await get_tree().create_timer(LAVA_DELAY).timeout
	ok = await _step("lava: still attributed %.0f s after the hit (the client kept jumping)" % LAVA_DELAY, func() -> bool:
			return Combat.attribution.attacker_of(client, life) == mine, 1) and ok
	_mark("lava_stop_b")
	await get_tree().create_timer(0.8).timeout
	if not await _lava_place(client, proxy, pool, push_angle): return false
	_mark("lava_go_b")
	if not await _step("lava (credited): the client walks into the lava", func() -> bool: return deaths.size() >= 2, 10): return false
	var after := (Session.host_msec() - hit_at) / 1000.0
	await get_tree().create_timer(1.5).timeout
	_log("lava (credited): %s %.1f s after the hit; score events %s" % [str(deaths[-1]), after, str(scores)])
	ok = await _step("lava (credited): one lava death credited to the host more than 10 s after its hit, one environmental elimination event, nothing more",
			func() -> bool:
				return (deaths.size() == 2 and deaths[1][0] == client and deaths[1][1] == mine and deaths[1][2] == "lava" and after >= 10.0
					and scores.size() == 1 and str(scores[0].actor) == mine and str(scores[0].victim) == client
					and int(WorldSync.stats.hazard_eliminations) == lava_deaths + 2), 1) and ok
	# (C) The host walks into the lava itself.
	if not await _step("lava: the client lives again", func() -> bool: return Respawns.alive(client) and not Respawns.is_respawning(client), 10): return false
	if not await _lava_place(mine, me, pool, PI): return false
	me.input.move = Vector2(0, 1)
	var walked := await _step("lava (host): the host walks into the lava", func() -> bool: return deaths.size() >= 3, 10)
	me.input.move = Vector2.ZERO
	if not walked: return false
	await get_tree().create_timer(1.5).timeout
	ok = await _step("lava (host): one uncredited lava death of the host, nothing more", func() -> bool:
			return (deaths.size() == 3 and deaths[2][0] == mine and deaths[2][1] == "" and deaths[2][2] == "lava"
				and int(WorldSync.stats.hazard_eliminations) == lava_deaths + 3 and scores.size() == 1), 1) and ok
	# PBZ-105 (OBJ-01): no objective generated; combat scoring still decides the round.
	var world := WorldSync.world as GeneratedArena
	var host_points := ScoreLedger.points(mine)
	var client_points := ScoreLedger.points(client)
	_log("lava (OBJ-01): objectives %s; round points host %d, client %d" % [str(world.objectives), host_points, client_points])
	ok = await _step("lava (OBJ-01): a combat-only arena (no zone, no marker); the host's hits and credited lava death scored, the round's leader", func() -> bool:
			return (str(world.objectives.get("mode")) == "none" and (world.objectives["zones"] as Array).is_empty()
				and world.get_node("Objectives").get_child_count() == 0 and host_points > client_points
				and ScoreLedger.leaders({mine: [host_points], client: [client_points]}) == [mine]), 1) and ok
	_mark("lava_done")
	var seen := (await _mark_wait("lava_seen", 20)).strip_edges()
	var expected := ",".join(PackedStringArray(deaths.map(func(d: Array) -> String: return _lava_death_text(d, mine))))
	_log("lava: the client saw %s; expected %s; %s" % [seen, expected, Combat.describe()])
	ok = await _step("lava: the client received the same three announcements", func() -> bool: return seen == expected, 1) and ok
	Session.return_to_lobby()
	ok = await _step("lava: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("lava_lobby", 20)).strip_edges() == "back") and ok
	return ok


func _client_lava_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("lava: combat on a generated arena with lava", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not _lava_pool().is_empty() and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var host := _other_user()
	var seen := PackedStringArray()
	Combat.eliminated.connect(func(victim: String, attacker: String, cause: StringName, event: int) -> void:
		seen.append(_lava_death_text([victim, attacker, String(cause), event], host)))
	WorldSync.player_eliminated.connect(func(user: String, _cause: StringName) -> void:
		if user == Session.local_user_id():
			me.input.move = Vector2.ZERO)
	_mark("lava_ready")
	# (A) Walk into the lava when placed.
	if (await _mark_wait("lava_go_a", 60)) == "null": return false
	me.input.move = Vector2(0, 1)
	# (B) Hop until told to stop, then walk in when placed again.
	if (await _mark_wait("lava_hop_b", 60)) == "null": return false
	var stop := _dir().path_join("mark_lava_stop_b.txt")
	var limit := Time.get_ticks_msec() + 30000
	var hops := 0
	while not FileAccess.file_exists(stop) and Time.get_ticks_msec() < limit:
		me.input.press("jump")
		hops += 1
		await get_tree().create_timer(0.7).timeout
	if (await _mark_wait("lava_go_b", 30)) == "null": return false
	me.input.move = Vector2(0, 1)
	if (await _mark_wait("lava_done", 60)) == "null": return false
	_mark("lava_seen", ",".join(seen))
	_log("lava: %d hops; saw %s" % [hops, ",".join(seen)])
	if not await _step("lava: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("lava_lobby", "back")
	return seen.size() == 3


# --- PBZ-106: objective zones across two peers (OBJ-02, OBJ-03) -----------------------------------

## The first developer seed from GEN_SEED whose two-player arena at gravity ×1 has one hill on
## ordinary ground (a single hill forced on every peer): the same on every peer.
static func _hill_seed() -> int:
	for s in 60:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s, 2))
		if result.ok() and is_equal_approx(float(result.definition["gravity"]), 1.0):
			var zones: Array = result.definition["objectives"]["zones"]
			if zones.size() == 1 and not bool(zones[0]["elevated"]):
				return GEN_SEED + s
	return GEN_SEED


## The single hill of the arena this peer holds, or {}.
func _hill() -> Dictionary:
	var world := WorldSync.world as GeneratedArena
	if world == null:
		return {}
	var zones: Array = world.objectives.get("zones", [])
	return zones[0] if zones.size() == 1 else {}


## Host: places `user` (body `body`) at `spot` facing `yaw` and waits until it stands there (the
## client by its own states after the teleport, as in the lava duel).
func _hill_place(user: String, body: PlayerCharacter, spot: Vector3, yaw: float) -> bool:
	WorldSync.teleport_player(user, spot, yaw)
	var own := user == Session.local_user_id()
	return await _step("hill: %s stands at %s" % ["the host" if own else "the client", str(spot)], func() -> bool:
			return ((own or bool(WorldSync._records.get(user, {}).get("has_seq", false))) and body.grounded
				and Vector2(body.global_position.x - spot.x, body.global_position.z - spot.z).length() < 0.3 and body.velocity.length() < 0.5), 5)


## PBZ-106 (GAME.md §10 and §17, OBJ-02, OBJ-03): King of the Hill on both peers' terms, decided by
## the host. On a generated arena with one hill on ordinary ground (a single hill forced on both
## peers, gravity ×1), host and client opponents (teams or free-for-all): (A) both stand outside at
## the spawns: the zone is empty, no objective point; (B) the host stands in it alone for 3 s: held
## by the host's side, about one OBJECTIVE_SECOND event per second for that zone to the host, its
## ledger objective points (and its team's score in team play) grow by exactly those points;
## (C) the client steps in too: contested, no objective point for 2.5 s; (D) the host leaves: held
## by the client's side, the client earns its own points. The client sees the host's hold, the
## contest and its own hold (replicated), its HUD line naming them from its side.
func _host_hill_gen() -> bool:
	MatchArena.test_seed = _hill_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("hill: combat on a generated arena with one hill", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not _hill().is_empty() and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var world := WorldSync.world as GeneratedArena
	var hill := _hill()
	var mine := Session.local_user_id()
	var client := _other_user()
	var me := WorldSync.local_player()
	me.input.scripted = true
	var proxy: PlayerCharacter = WorldSync.players.get(client)
	var events: Array = []
	Combat.scored.connect(func(event: Dictionary) -> void:
		if int(event.kind) == BalanceIds.ScoreEvent.OBJECTIVE_SECOND:
			events.append(event))
	var c: Vector3 = hill["center"]
	var outside: Array[Vector3] = [world.spawn_transform(0).origin, world.spawn_transform(1).origin]
	var h := 0 if me.global_position.distance_to(outside[0]) <= me.global_position.distance_to(outside[1]) else 1
	var rate := Balance.active().score_objective_second
	_log("hill: seed %d, %s radius %.1f m at %s (%s), the host's side %s, the client's %s; spawns %s" % [MatchArena.test_seed, str(hill["id"]),
		float(hill["radius"]), str(c), str(hill["tag"]), str(Objectives.side_of(mine)), str(Objectives.side_of(client)), str(outside)])
	if Objectives.side_of(mine) == Objectives.side_of(client) or ObjectiveKit.contains(hill, outside[0]) or ObjectiveKit.contains(hill, outside[1]):
		_log("hill: host and client must be opponents and both spawns outside the hill")
		return false
	if (await _mark_wait("hill_ready", 30)).strip_edges() != "1": return false
	var ok := true
	# (A) Both outside: empty, nothing scores.
	if not await _hill_place(mine, me, outside[h], 0.0): return false
	if not await _hill_place(client, proxy, outside[1 - h], 0.0): return false
	var count := events.size()
	await get_tree().create_timer(2.0).timeout
	ok = await _step("hill (empty): nobody inside, the zone is empty, no objective point", func() -> bool:
			return Objectives.status_of(0) == ZoneScoring.Status.EMPTY and events.size() == count, 1) and ok
	# (B) The host alone.
	if not await _hill_place(mine, me, c + Vector3(-0.8, 0.05, 0.0), 0.0): return false
	var host_before := ScoreLedger.stat(mine, ScoreLedger.Stat.OBJECTIVE)
	var team := Groups.team_of(mine)
	var team_before := ScoreLedger.team_points(team) if team >= 0 else 0
	count = events.size()
	var side: Variant = Objectives.side_of(mine)
	var held_before := Objectives.scoring.held_ms(0, side)
	var clock_before := MatchPhases.arena_ms()
	_mark("hill_b")
	await get_tree().create_timer(3.0).timeout
	var b_events := events.slice(count)
	var host_gain := ScoreLedger.stat(mine, ScoreLedger.Stat.OBJECTIVE) - host_before
	var team_gain := (ScoreLedger.team_points(team) - team_before) if team >= 0 else host_gain
	# Every held millisecond counted once: the awards' seconds plus the change of the held
	# remainder equal the arena clock's advance (within the physics steps between the reads).
	var counted := b_events.size() * ZoneScoring.POINT_MS + Objectives.scoring.held_ms(0, side) - held_before
	var elapsed := MatchPhases.arena_ms() - clock_before
	_log("hill (alone): %d events %s; host objective points +%d, team +%d; held time counted %d ms over %.0f ms of arena clock; %s" % [
		b_events.size(), str(b_events.map(func(e: Dictionary) -> String: return "%s@%s" % [str(e.get("zone")), str(e.id)])), host_gain, team_gain,
		counted, elapsed, Objectives.describe()])
	ok = await _step("hill (alone): held by the host's side, one objective point per held second to the host for that zone (every held ms counted once), ledger and team follow",
			func() -> bool:
				return (Objectives.status_of(0) == ZoneScoring.Status.HELD and Objectives.holder_of(0) == side
					and b_events.size() >= 2 and b_events.size() <= 4 and absf(counted - elapsed) <= 50.0
					and b_events.all(func(e: Dictionary) -> bool: return str(e.actor) == mine and str(e.get("zone")) == str(hill["id"]) and int(e.points) == rate)
					and host_gain == b_events.size() * rate and team_gain == host_gain), 1) and ok
	# (C) The client steps in: contested.
	if not await _hill_place(client, proxy, c + Vector3(0.8, 0.05, 0.0), PI): return false
	count = events.size()
	_mark("hill_c")
	await get_tree().create_timer(2.5).timeout
	_log("hill (contested): %s" % Objectives.describe())
	ok = await _step("hill (contested): the client in the hill too: contested, no objective point for 2.5 s", func() -> bool:
			return Objectives.status_of(0) == ZoneScoring.Status.CONTESTED and events.size() == count, 1) and ok
	# (D) The host leaves: the client holds it.
	if not await _hill_place(mine, me, outside[h], 0.0): return false
	var client_before := ScoreLedger.stat(client, ScoreLedger.Stat.OBJECTIVE)
	count = events.size()
	_mark("hill_d")
	await get_tree().create_timer(2.5).timeout
	var d_events := events.slice(count)
	var client_gain := ScoreLedger.stat(client, ScoreLedger.Stat.OBJECTIVE) - client_before
	_log("hill (taken): %d events; client objective points +%d; %s" % [d_events.size(), client_gain, Objectives.describe()])
	ok = await _step("hill (taken): held by the client's side, the client earns its own points", func() -> bool:
			return (Objectives.status_of(0) == ZoneScoring.Status.HELD and Objectives.holder_of(0) == Objectives.side_of(client)
				and d_events.size() >= 1 and d_events.size() <= 3 and d_events.all(func(e: Dictionary) -> bool: return str(e.actor) == client)
				and client_gain == d_events.size() * rate), 1) and ok
	# (E) PBZ-121 (NET-09): the host steps back in (contested); the client is moved to the host's team
	# while both stand in the hill: held by that team from the switch on, its awards for that team; the
	# client's old team keeps what it earned and gains nothing more.
	if not await _hill_place(mine, me, c + Vector3(-0.8, 0.05, 0.0), 0.0): return false
	ok = await _step("hill (switch): the host back in: contested", func() -> bool: return Objectives.status_of(0) == ZoneScoring.Status.CONTESTED, 3) and ok
	var old_team := Groups.team_of(client)
	var old_points := ScoreLedger.team_points(old_team)
	var team_points := ScoreLedger.team_points(team)
	count = events.size()
	var switched := Groups.assign_team(client, team)
	_mark("hill_e")
	await get_tree().create_timer(2.5).timeout
	var e_events := events.slice(count)
	_log("hill (switch): %s; %d events %s; old team %d points (was %d), host team %d (was %d); %s" % [switched if switched != "" else "switched",
		e_events.size(), str(e_events.map(func(e: Dictionary) -> String: return str(e.actor))), ScoreLedger.team_points(old_team), old_points,
		ScoreLedger.team_points(team), team_points, Objectives.describe()])
	ok = await _step("hill (switch): the client joined the host's team in the contested hill: held by that team, its awards to that team, none to the old team", func() -> bool:
			return (switched == "" and Groups.are_teammates(mine, client) and Objectives.side_of(client) == Objectives.side_of(mine)
				and Objectives.status_of(0) == ZoneScoring.Status.HELD and Objectives.holder_of(0) == Objectives.side_of(mine)
				and e_events.size() >= 1 and e_events.size() <= 3 and ScoreLedger.team_points(old_team) == old_points
				and ScoreLedger.team_points(team) == team_points + e_events.size() * rate), 1) and ok
	_mark("hill_done")
	var seen := (await _mark_wait("hill_seen", 20)).strip_edges()
	_log("hill: the client saw %s" % seen)
	ok = await _step("hill: the client saw the host's hold, the contest, its own hold and, after the switch, its new team's hold", func() -> bool:
			return seen == "held:other;contested;held:mine;held:team", 1) and ok
	Session.return_to_lobby()
	ok = await _step("hill: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("hill_lobby", 20)).strip_edges() == "back") and ok
	return ok


func _client_hill_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("hill: combat on a generated arena with one hill", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not _hill().is_empty() and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var host := _other_user()
	var mine := Session.local_user_id()
	var seen := PackedStringArray()
	var huds := PackedStringArray()
	_mark("hill_ready")
	if (await _mark_wait("hill_b", 60)) == "null": return false
	if await _step("hill: the host's hold reaches this peer, named as the other side", func() -> bool:
			var hud := Objectives.hud_text()
			return (Objectives.status_of(0) == ZoneScoring.Status.HELD and Objectives.holder_of(0) == Objectives.side_of(host)
				and hud.begins_with("Hill: ") and not hud.contains("you") and not hud.contains("empty")), 3):
		seen.append("held:other")
	huds.append(Objectives.hud_text())
	if (await _mark_wait("hill_c", 60)) == "null": return false
	if await _step("hill: the contest reaches this peer", func() -> bool:
			return Objectives.status_of(0) == ZoneScoring.Status.CONTESTED and Objectives.hud_text() == "Hill: contested", 3):
		seen.append("contested")
	huds.append(Objectives.hud_text())
	if (await _mark_wait("hill_d", 60)) == "null": return false
	if await _step("hill: this peer's own hold, named from its side", func() -> bool:
			var hud := Objectives.hud_text()
			return (Objectives.status_of(0) == ZoneScoring.Status.HELD and Objectives.holder_of(0) == Objectives.side_of(mine)
				and (hud == "Hill: you" or hud == "Hill: your team")), 3):
		seen.append("held:mine")
	huds.append(Objectives.hud_text())
	if (await _mark_wait("hill_e", 60)) == "null": return false
	if await _step("hill: after this peer's switch into the hill, its new team's hold (the host's side)", func() -> bool:
			var hud := Objectives.hud_text()
			return (Groups.are_teammates(mine, host) and Objectives.status_of(0) == ZoneScoring.Status.HELD
				and Objectives.holder_of(0) == Objectives.side_of(mine) and Objectives.holder_of(0) == Objectives.side_of(host)
				and (hud == "Hill: you" or hud == "Hill: your team")), 4):
		seen.append("held:team")
	huds.append(Objectives.hud_text())
	if (await _mark_wait("hill_done", 60)) == "null": return false
	_mark("hill_seen", ";".join(seen))
	_log("hill: saw %s; HUD %s" % [";".join(seen), " | ".join(huds)])
	if not await _step("hill: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("hill_lobby", "back")
	return seen.size() == 4


# --- PBZ-112: equipment, pending shots, life and movement through a reconnection, a host transfer
# and a host migration (NET-03, NET-06) ----------------------------------------------------------------
# Group host_liferec (H, dev1), client_succ_liferec (S, dev2), client_follow_liferec (F, dev3), free for
# all on the graybox arena, `--reservation-sec=30`:
#   (A) reconnection (NET-03): F (a build with two dodge charges) fires and spends both charges, drops
#       its connection and comes back: the host re-sends its ammunition on the new connection, the
#       prediction equals the host's, its life is the same, every dodge it believes it has is paid
#       without a correction and its next shots need none;
#   (B) host transfer during a respawn (NET-06): H fires (its own hopper and tank), drops F into the
#       void and hands the host role to S during F's countdown: F respawns exactly once (one new life,
#       one counted death, one protection that expires), H keeps its hopper and tank as a client;
#   (C) host migration during combat (NET-06): F fires, starts a 6 s reload and spends both charges;
#       S (host) drops H into the void, fires one ball at F and crashes with it in the air: H takes
#       over, H respawns exactly once, F's reload continues on the new host and completes (hopper full,
#       tank as it was: restored, not refilled), the ball in the air never resolves (no hit, death or
#       life change for F), F hears its ammunition on its new connection and its dodges are paid
#       without a correction.

const LIFEREC_TIMINGS := {overview = 0.0, countdown = 0.0, round = 3600.0, respawn = 3.0, protection = 3.0}
const LIFEREC_RELOAD_SECONDS := 6.0


## PBZ-112 (host): 4 m from `user`'s spawn toward the arena's centre (outside its refill zone), facing
## away from it: [position, yaw, spawn, direction toward the centre].
func _liferec_spot(user: String) -> Array:
	var world := WorldSync.world
	var spawn := world.spawn_transform(world.assigned_spawn(user)).origin
	var flat := Vector3(-spawn.x, 0.0, -spawn.z).normalized()
	return [spawn + flat * 4.0, atan2(flat.x, flat.z), spawn, flat]


## PBZ-112 (owner): fires for `seconds` (raised, facing away from everyone), optionally starts a
## reload, spends both dodge charges, then waits until the host acknowledged every event; returns
## "paint|gas|reloading" of its prediction (then equal to the host's).
func _liferec_spend(me: PlayerCharacter, seconds: float, reload: bool) -> String:
	_log("liferec: before spending: ammunition %s at host time %d (epoch %d, %d acknowledgements, applied %d/%d, clock ready %s)" % [
		str(Markers.local_ammo.to_wire()) if Markers.local_ammo != null else "none", roundi(Session.host_msec()), Session.epoch,
		Markers.local_acks, Markers._applied_epoch, Markers._applied_version, str(Markers.can_stamp())])
	me.pitch = 0.3
	me.input.fire = true
	await get_tree().create_timer(seconds).timeout
	me.input.fire = false
	await get_tree().create_timer(0.1).timeout
	if reload:
		me.input.press("reload")
		await get_tree().create_timer(0.1).timeout
	me.input.move = Vector2(1, 0)
	me.input.press("dodge")
	await get_tree().create_timer(0.2).timeout
	me.input.press("dodge")
	await get_tree().create_timer(0.1).timeout
	me.input.move = Vector2.ZERO
	await _step("liferec: every event acknowledged", func() -> bool: return Markers._pending.is_empty(), 5)
	var a := Markers.local_ammo
	_log("liferec: spent %s, %d dodge charge(s) left" % [a.describe(Session.host_msec()), me.dodge_charges])
	return "%d|%d|%d" % [a.paint, a.gas, 1 if a.reloading() else 0]


## PBZ-112 (owner): waits until its charges recharged (the host's mirror recharges in step), then
## dodges once per charge it believes it has, at once; returns [charges, dodges].
func _liferec_dodge_all(me: PlayerCharacter) -> Array:
	_log("liferec: %d of %d dodge charge(s) now" % [me.dodge_charges, me.stats.dodge_charges])
	await _step("liferec: dodge charges recharged", func() -> bool: return me.dodge_charges == me.stats.dodge_charges, 8)
	var charges := me.dodge_charges
	var before := me.dodge_count
	me.input.move = Vector2(-1, 0)
	for _i in charges:
		me.input.press("dodge")
		await get_tree().create_timer(0.15).timeout
	me.input.move = Vector2.ZERO
	await get_tree().create_timer(0.2).timeout
	return [charges, (me.dodge_count - before + 256) % 256]


## PBZ-112 (host): `user`'s ammunition now (a reload completes when its time has come: the stored
## state is advanced lazily, MarkerAmmo.advance).
func _liferec_ammo_now(user: String) -> MarkerAmmo:
	var a := Markers.ammo_of(user).copy()
	a.advance(Session.host_msec())
	return a


## PBZ-112 (host): the owner's dodges marked by `dodged_mark` ("charges|dodges") were all made and
## paid without a correction.
func _liferec_dodges_paid(label: String, go_mark: String, dodged_mark: String) -> bool:
	var corrections: int = WorldSync.stats.corrections
	_mark(go_mark)
	var dodged := (await _mark_wait(dodged_mark, 30)).strip_edges().split("|")
	await get_tree().create_timer(0.6).timeout
	_log("liferec %s: the follower dodged %s of %s charge(s); corrections %d -> %d" % [label, dodged[1] if dodged.size() > 1 else "?",
		dodged[0], corrections, WorldSync.stats.corrections])
	return await _step("liferec %s: every dodge the follower believed it had made and paid, no correction" % label, func() -> bool:
			return dodged.size() == 2 and int(dodged[0]) >= 1 and dodged[0] == dodged[1] and WorldSync.stats.corrections == corrections, 1)


func _host_liferec() -> bool:
	_clear_marks()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E life recovery", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var options := MatchOptions.new()
	options.mode = MatchOptions.Mode.FFA  # every player an enemy of every other
	if MatchSetup.host_set_options(options) != "": return false
	_mark("id_host", Session.local_user_id())
	_write_code()
	var succ := (await _mark_wait("id_client_succ_liferec", 90)).strip_edges()
	var follow := (await _mark_wait("id_client_follow_liferec", 90)).strip_edges()
	if not await _step("three players", func() -> bool: return Session.roster.has(succ) and Session.roster.has(follow), 60): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live() and WorldSync.players.size() == 3, 40): return false
	var mine := Session.local_user_id()
	var me := WorldSync.local_player()
	me.input.scripted = true
	var counts := {follow = 0, mine = 0, succ_results = 0}
	var counting_succ := [false]
	Respawns.respawned.connect(func(user: String) -> void:
		if user == follow:
			counts.follow += 1
		elif user == mine:
			counts.mine += 1)
	Projectiles.shot_result.connect(func(user: String, _seq: int, _result: Dictionary) -> void:
		if counting_succ[0] and user == succ:
			counts.succ_results += 1)
	Projectiles.shot_resolved.connect(func(user: String, _seq: int, _result: Dictionary) -> void:
		if counting_succ[0] and user == succ:
			counts.succ_results += 1)

	# (A) NET-03: the follower spends, drops its connection and comes back.
	Builds.set_levels(follow, LIFE_LEVELS)
	Markers.host_refill(follow)
	var spot: Array = _liferec_spot(follow)
	WorldSync.teleport_player(follow, spot[0], spot[1])
	await get_tree().create_timer(0.5).timeout
	_mark("lr_a")
	var spent := (await _mark_wait("lr_a_spent", 30)).strip_edges().split("|")
	var life := GameState.life_of(follow)
	var mirror := func() -> int: return int(WorldSync.capture_player(follow).get("dodge_charges", -1))
	_log("liferec (A): the follower spent %s; host: %s, %d dodge charge(s) in the host's mirror" % [str(spent),
		Markers.ammo_of(follow).describe(Session.host_msec()), mirror.call()])
	if not await _step("liferec (A): the host's ammunition of the follower equals its prediction", func() -> bool:
			var a := Markers.ammo_of(follow)
			return spent.size() == 3 and a.paint == int(spent[0]) and a.gas == int(spent[1]) and a.paint < a.capacity and a.gas < a.gas_capacity, 3): return false
	var seen := {away = false}
	Session.roster_changed.connect(func() -> void:
		if Session.is_away(follow) and Session.reservation_left(follow) > 0.0:
			seen.away = true)
	var old_peer := int(Session.roster[follow].peer_id)
	_mark("lr_a_drop")
	if not await _step("liferec (A): the follower's place reserved", func() -> bool: return seen.away, 20): return false
	if not await _step("liferec (A): the follower back and synchronized", func() -> bool: return Session.roster.has(follow) \
			and not Session.is_away(follow) and Session.roster[follow].loaded, 40): return false
	var back := (await _mark_wait("lr_a_back", 30)).strip_edges().split("|")
	_log("liferec (A): back on connection %d (was %d), its prediction %s; host: %s, life %d" % [int(Session.roster[follow].peer_id), old_peer,
		str(back), Markers.ammo_of(follow).describe(Session.host_msec()), GameState.life_of(follow)])
	if not await _step("liferec (A): the same ammunition and life after the reconnection, re-sent on the new connection", func() -> bool:
			var a := Markers.ammo_of(follow)
			var peer := int(Session.roster[follow].peer_id)
			return (back.size() == 3 and a.paint == int(spent[0]) and a.gas == int(spent[1]) and back[0] == spent[0] and back[1] == spent[1]
				and int(back[2]) == life and GameState.life_of(follow) == life and not Respawns.is_respawning(follow)
				and peer != old_peer and int(Markers._ack_peers.get(follow, 0)) == peer), 3): return false
	if not await _liferec_dodges_paid("(A)", "lr_a_dodge", "lr_a_dodged"): return false
	var fired := (await _mark_wait("lr_a_fired", 30)).strip_edges().split("|")
	_log("liferec (A): after more shots the follower predicts %s; host: %s" % [str(fired), Markers.ammo_of(follow).describe(Session.host_msec())])
	if not await _step("liferec (A): later shots need no correction", func() -> bool:
			var a := Markers.ammo_of(follow)
			return fired.size() == 3 and a.paint == int(fired[0]) and a.paint < int(spent[0]) and a.gas == int(fired[1]) and fired[2] == "0", 3): return false

	# (B) NET-06: this host fires, drops the follower into the void and hands the host role to the
	# successor during the follower's countdown.
	var my_spot: Array = _liferec_spot(mine)
	WorldSync.teleport_player(mine, my_spot[0], my_spot[1])
	await get_tree().create_timer(0.3).timeout
	me.pitch = 0.3
	me.input.fire = true
	await get_tree().create_timer(0.3).timeout
	me.input.fire = false
	await get_tree().create_timer(0.3).timeout
	var own := Markers.ammo_of(mine)
	var own_mark := [own.paint, own.gas]
	var deaths := ScoreLedger.stat(follow, ScoreLedger.Stat.DEATHS)
	var life_b := GameState.life_of(follow)
	_log("liferec (B): own ammunition %s; the follower's life %d, deaths %d" % [own.describe(Session.host_msec()), life_b, deaths])
	if own.paint >= own.capacity or own.gas >= own.gas_capacity:
		_log("liferec (B): this host fired nothing")
		return false
	WorldSync.teleport_player(follow, FALLS_OUT_POS, 0.0)
	if not await _step("liferec (B): the follower's void death starts its countdown", func() -> bool: return Respawns.is_respawning(follow), 8): return false
	_mark("lr_b", "%d|%d|%d|%d" % [life_b, deaths, own_mark[0], own_mark[1]])
	var offer := Session.recovery_node.offer_transfer(succ)
	if offer != "":
		_log("offer refused: %s" % offer)
		return false
	if not await _step("liferec (B): a regular player of the successor", func() -> bool: return not Session.is_host and Session.epoch == 1 \
			and Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
			and str(Session.host_entry().get("user_id", "")) == succ, 60): return false
	if not await _step("liferec (B): the follower respawned", func() -> bool:
			return not Respawns.is_respawning(follow) and GameState.life_of(follow) == life_b + 1, 15): return false
	await get_tree().create_timer(4.0).timeout  # the protection expires; no second respawn
	_log("liferec (B): the follower respawned %d time(s), life %d -> %d, deaths %d -> %d; own ammunition %s" % [counts.follow, life_b,
		GameState.life_of(follow), deaths, ScoreLedger.stat(follow, ScoreLedger.Stat.DEATHS),
		Markers.local_ammo.describe(Session.host_msec()) if Markers.local_ammo != null else "none"])
	if not await _step("liferec (B): the follower respawned once, one death counted; this player's hopper and tank kept as a client", func() -> bool:
			return (counts.follow == 1 and GameState.life_of(follow) == life_b + 1 and ScoreLedger.stat(follow, ScoreLedger.Stat.DEATHS) == deaths + 1
				and not Respawns.is_protected(follow) and Markers.local_ammo != null and Markers.local_ammo.paint == int(own_mark[0])
				and Markers.local_ammo.gas == int(own_mark[1])), 3): return false
	_mark("lr_b_done")

	# (C) NET-06: the successor drops this player into the void, fires at the follower and crashes.
	var my_life := GameState.life_of(mine)
	var my_deaths := ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS)
	await _mark_wait("lr_c_ready", 120)
	counting_succ[0] = true
	if not await _step("liferec (C): died in the void (the successor's host decision)", func() -> bool: return Respawns.is_respawning(mine), 10): return false
	var died_life := GameState.life_of(mine)
	if not await _step("liferec (C): took over after the successor was lost", func() -> bool: return Session.is_host and Session.epoch == 2 \
			and not Session.recovery.is_active(), 120): return false
	_log("successor rule: %s" % Session.recovery_node.last_choice)
	var c := (await _mark_wait("lr_c_spent", 5)).strip_edges().split("|")
	var at_takeover := Markers.ammo_of(follow)
	_log("liferec (C): the follower spent %s before the crash; restored: %s" % [str(c), at_takeover.describe(Session.host_msec())])
	if not await _step("liferec (C): the follower's reload continued on the new host and completed: hopper full, tank as it was", func() -> bool:
			var a := _liferec_ammo_now(follow)
			return c.size() == 3 and c[2] == "1" and not a.reloading() and a.paint == a.capacity and a.gas == int(c[1]) and a.gas < a.gas_capacity, 15): return false
	if not await _step("liferec (C): the follower back on the new host", func() -> bool: return Session.roster.has(follow) \
			and not Session.is_away(follow) and Session.roster[follow].loaded, 40): return false
	if not await _step("liferec (C): this player respawned", func() -> bool: return not Respawns.is_respawning(mine), 15): return false
	await get_tree().create_timer(1.0).timeout
	_log("liferec (C): own respawns %d, life %d -> %d (died in life %d), deaths %d -> %d; successor results after its shot %d; follower life %d, deaths %d" % [
		counts.mine, my_life, GameState.life_of(mine), died_life, my_deaths, ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS), counts.succ_results,
		GameState.life_of(follow), ScoreLedger.stat(follow, ScoreLedger.Stat.DEATHS)])
	if not await _step("liferec (C): this player respawned once (one death); the successor's ball in the air never resolved; the follower untouched", func() -> bool:
			return (counts.mine == 1 and died_life == my_life and GameState.life_of(mine) == my_life + 1
				and ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS) == my_deaths + 1 and counts.succ_results == 0
				and GameState.life_of(follow) == life_b + 1 and ScoreLedger.stat(follow, ScoreLedger.Stat.DEATHS) == deaths + 1), 3): return false
	var back_c := (await _mark_wait("lr_c_back", 30)).strip_edges().split("|")
	if not await _step("liferec (C): the follower's prediction equals the new host's, sent on its new connection", func() -> bool:
			var a := _liferec_ammo_now(follow)
			return (back_c.size() == 2 and a.paint == int(back_c[0]) and a.gas == int(back_c[1])
				and int(Markers._ack_peers.get(follow, 0)) == int(Session.roster[follow].peer_id)), 3): return false
	if not await _liferec_dodges_paid("(C)", "lr_c_dodge", "lr_c_dodged"): return false
	_mark("lr_end")
	await get_tree().create_timer(0.5).timeout
	if Session.end_session() != "": return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_succ_liferec() -> bool:
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _join_and_ready("id_client_succ_liferec"): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var original := (await _mark_wait("id_host", 5)).strip_edges()
	var follow := (await _mark_wait("id_client_follow_liferec", 30)).strip_edges()
	var counts := {respawned = 0, protected = 0, unprotected = 0}
	Respawns.respawned.connect(func(user: String) -> void:
		if user == follow:
			counts.respawned += 1)
	Respawns.protection_changed.connect(func(user: String, on: bool) -> void:
		if user == follow:
			counts["protected" if on else "unprotected"] += 1)
	var b := (await _mark_wait("lr_b", 150)).strip_edges().split("|")
	if not await _step("liferec (B): became host during the follower's countdown", func() -> bool: return Session.is_host and Session.epoch == 1 \
			and not Session.recovery.is_active(), 60): return false
	if not await _step("liferec (B): everyone back", func() -> bool: return Session.connected_count() == 3 \
			and Session.roster.values().all(func(e: Dictionary) -> bool: return e.loaded), 40): return false
	me = WorldSync.local_player()
	me.input.scripted = true
	var theirs := Markers.ammo_of(original)
	_log("liferec (B): acknowledgement connections %s; roster connections %s; peers %s" % [str(Markers._ack_peers),
		str(Session.roster.values().map(func(e: Dictionary) -> String: return "%s:%d:%s" % [str(e.user_id).substr(0, 6), int(e.peer_id), str(e.loaded)])),
		str(multiplayer.get_peers())])
	_log("liferec (B): the original host's ammunition carried over: %s (marked %s)" % [theirs.describe(Session.host_msec()), str(b)])
	if not await _step("liferec (B): the original host's hopper and tank carried over by the transfer", func() -> bool:
			return b.size() == 4 and Markers.ammo_of(original).paint == int(b[2]) and Markers.ammo_of(original).gas == int(b[3]), 3): return false
	if not await _step("liferec (B): the follower respawned", func() -> bool:
			return not Respawns.is_respawning(follow) and GameState.life_of(follow) == int(b[0]) + 1, 15): return false
	await get_tree().create_timer(4.0).timeout
	_log("liferec (B): on the new host the follower respawned %d time(s), protected %d, unprotected %d, life %d, deaths %d; %s" % [
		counts.respawned, counts.protected, counts.unprotected, GameState.life_of(follow), ScoreLedger.stat(follow, ScoreLedger.Stat.DEATHS),
		Respawns.describe()])
	if not await _step("liferec (B): one respawn, one protection that expired, one death", func() -> bool:
			return (counts.respawned == 1 and counts.protected == 1 and counts.unprotected == 1 and GameState.life_of(follow) == int(b[0]) + 1
				and ScoreLedger.stat(follow, ScoreLedger.Stat.DEATHS) == int(b[1]) + 1), 3): return false
	await _mark_wait("lr_b_done", 30)
	await _mark_wait("lr_b_follow_ok", 30)

	# (C) The follower spends and reloads; this host drops the original host into the void, fires at
	# the follower and crashes with the ball in the air.
	var spot: Array = _liferec_spot(follow)
	WorldSync.teleport_player(follow, spot[0], spot[1])
	WorldSync.teleport_player(Session.local_user_id(), (spot[0] as Vector3) + (spot[3] as Vector3) * 4.0, 0.0)  # the respawn duel's spot
	await get_tree().create_timer(0.5).timeout
	_mark("lr_c")
	var c := (await _mark_wait("lr_c_spent", 30)).strip_edges().split("|")
	var a := Markers.ammo_of(follow)
	_log("liferec (C): the follower spent %s; host: %s" % [str(c), a.describe(Session.host_msec())])
	if not await _step("liferec (C): the follower reloads; the host's ammunition equals its prediction", func() -> bool:
			return c.size() == 3 and a.reloading() and a.paint == int(c[0]) and a.gas == int(c[1]), 3): return false
	WorldSync.teleport_player(original, FALLS_OUT_POS, 0.0)
	if not await _step("liferec (C): the original host's void death starts its countdown", func() -> bool: return Respawns.is_respawning(original), 8): return false
	_mark("lr_c_ready")
	await get_tree().create_timer(1.3).timeout  # a session envelope (1 s heartbeat) carries the reload and the death
	var proxy := WorldSync.players[follow] as PlayerCharacter
	var aim := func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO)
	if await _fire_once(me, aim) < 0:
		_log("liferec (C): the shot at the follower was not fired")
		return false
	await get_tree().physics_frame
	var flying := Projectiles.flights_in_air()
	_log("liferec (C): %d ball(s) in the air; the follower %s" % [flying, Markers.ammo_of(follow).describe(Session.host_msec())])
	if flying < 1:
		return false
	_mark("lr_c_crash")
	_log("simulating new host crash (process kill)")
	# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
	_log("RESULT client_succ_liferec PASS (ends by a deliberate process kill)")
	OS.kill(OS.get_process_id())
	return true


func _client_follow_liferec() -> bool:
	if not await _join_and_ready("id_client_follow_liferec"): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var original := (await _mark_wait("id_host", 5)).strip_edges()
	var succ := (await _mark_wait("id_client_succ_liferec", 5)).strip_edges()
	var counts := {started = 0, respawned = 0, succ_results = 0}
	var counting_succ := [false]
	Respawns.respawn_started.connect(func(user: String) -> void:
		if user == mine:
			counts.started += 1)
	Respawns.respawned.connect(func(user: String) -> void:
		if user == mine:
			counts.respawned += 1)
	Projectiles.shot_result.connect(func(user: String, _seq: int, _result: Dictionary) -> void:
		if counting_succ[0] and user == succ:
			counts.succ_results += 1)

	# (A) Spend, drop the connection, come back.
	await _mark_wait("lr_a", 90)
	var capacity := Loadout.from_levels(LIFE_LEVELS, Balance.active()).hopper_capacity()
	if not await _step("liferec (A): the build arrived", func() -> bool: return me.stats.dodge_charges == 2 and me.dodge_charges == 2 \
			and Markers.local_ammo != null and Markers.local_ammo.capacity == capacity, 10): return false
	var spent := await _liferec_spend(me, 0.4, false)
	var life := GameState.life_of(mine)
	var corrections := Markers.local_corrections
	_mark("lr_a_spent", spent)
	await _mark_wait("lr_a_drop", 30)
	var acks := Markers.local_acks
	Session.recovery_node.dev_interrupt()
	if not await _step("liferec (A): recovering", func() -> bool: return Session.recovery.is_active(), 5): return false
	if not await _step("liferec (A): reconnected and synchronized", func() -> bool: return not Session.recovery.is_active() \
			and Session.state == Session.State.ACTIVE and Session.link_up() and WorldSync.local_player() != null, 40): return false
	me = WorldSync.local_player()
	me.input.scripted = true
	var parts := spent.split("|")
	if not await _step("liferec (A): the host re-sent the ammunition on the new connection; the prediction unchanged", func() -> bool:
			return (Markers.local_acks > acks and Markers.local_ammo != null and Markers.local_ammo.paint == int(parts[0])
				and Markers.local_ammo.gas == int(parts[1]) and Markers._pending.is_empty()), 5): return false
	_log("liferec (A): back with %s, %d dodge charge(s), life %d" % [Markers.local_ammo.describe(Session.host_msec()), me.dodge_charges,
		GameState.life_of(mine)])
	_mark("lr_a_back", "%d|%d|%d" % [Markers.local_ammo.paint, Markers.local_ammo.gas, GameState.life_of(mine)])
	await _mark_wait("lr_a_dodge", 30)
	var dodged_a: Array = await _liferec_dodge_all(me)
	_mark("lr_a_dodged", "%d|%d" % dodged_a)
	me.pitch = 0.3
	me.input.fire = true
	await get_tree().create_timer(0.2).timeout
	me.input.fire = false
	await _step("liferec (A): every later shot acknowledged", func() -> bool: return Markers._pending.is_empty(), 5)
	_mark("lr_a_fired", "%d|%d|%d" % [Markers.local_ammo.paint, Markers.local_ammo.gas, Markers.local_corrections - corrections])
	if GameState.life_of(mine) != life:
		_log("liferec (A): the life changed through the reconnection")
		return false

	# (B) A void death; the host role moves to the successor during the countdown.
	var b := (await _mark_wait("lr_b", 60)).strip_edges().split("|")
	if not await _step("liferec (B): following the successor", func() -> bool: return Session.epoch == 1 \
			and str(Session.host_entry().get("user_id", "")) == succ and not Session.recovery.is_active() and Session.link_up(), 60): return false
	me = WorldSync.local_player()
	me.input.scripted = true
	if not await _step("liferec (B): respawned", func() -> bool: return counts.respawned >= 1, 15): return false
	await get_tree().create_timer(4.0).timeout
	_log("liferec (B): countdowns %d, respawns %d, life %d (was %s), deaths %d; %s, %d dodge charge(s)" % [counts.started, counts.respawned,
		GameState.life_of(mine), b[0], ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS), Markers.local_ammo.describe(Session.host_msec()), me.dodge_charges])
	if not await _step("liferec (B): one countdown, one respawn, one new life and death; full hopper, tank and charges", func() -> bool:
			var a := Markers.local_ammo
			return (counts.started == 1 and counts.respawned == 1 and GameState.life_of(mine) == int(b[0]) + 1
				and ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS) == int(b[1]) + 1 and a != null and a.paint == a.capacity
				and a.gas == a.gas_capacity and me.dodge_charges == 2), 3): return false
	_mark("lr_b_follow_ok")

	# (C) Spend and reload; the successor crashes with a ball in the air toward this player.
	await _mark_wait("lr_c", 60)
	var spent_c := await _liferec_spend(me, 0.4, true)
	var life_c := GameState.life_of(mine)
	var deaths_c := ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS)
	_mark("lr_c_spent", spent_c)
	await _mark_wait("lr_c_ready", 30)
	counting_succ[0] = true
	if not await _step("liferec (C): with the original host after the crash", func() -> bool: return Session.epoch == 2 \
			and str(Session.host_entry().get("user_id", "")) == original and not Session.recovery.is_active() and Session.link_up(), 120): return false
	me = WorldSync.local_player()
	me.input.scripted = true
	var gas_c := int(spent_c.split("|")[1])
	# Until the new host's first acknowledgement the prediction still runs on the lost host's clock.
	if not await _step("liferec (C): the new host's ammunition and clock arrived on the new connection", func() -> bool:
			return Markers._applied_epoch == Session.epoch and Markers.can_stamp(), 10): return false
	_log("liferec (C): from the new host: %s" % Markers.local_now().describe(Session.host_msec()))
	if not await _step("liferec (C): the reload completed on the new host: hopper full, tank as it was", func() -> bool:
			var a := Markers.local_now()
			return a != null and not a.reloading() and a.paint == a.capacity and a.gas == gas_c, 15): return false
	await get_tree().create_timer(0.5).timeout
	_log("liferec (C): %s, %d dodge charge(s), life %d (was %d), deaths %d (was %d), the successor's results %d" % [
		Markers.local_now().describe(Session.host_msec()), me.dodge_charges, GameState.life_of(mine), life_c,
		ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS), deaths_c, counts.succ_results])
	if not await _step("liferec (C): the successor's ball in the air never resolved; same life, no death", func() -> bool:
			return counts.succ_results == 0 and GameState.life_of(mine) == life_c and ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS) == deaths_c, 3): return false
	_mark("lr_c_back", "%d|%d" % [Markers.local_now().paint, Markers.local_now().gas])
	await _mark_wait("lr_c_dodge", 30)
	var dodged_c: Array = await _liferec_dodge_all(me)
	_mark("lr_c_dodged", "%d|%d" % dodged_c)
	await _mark_wait("lr_end", 60)
	if not await _step("session ended by the host (no migration)", func() -> bool: return Session.state == Session.State.FAILED \
			and Session.last_error.contains("ended"), 60): return false
	Session.acknowledge_failure()
	return true


# --- PBZ-118: hostile client requests against the game systems ---

const GAMEAUTHZ_TIMINGS := {overview = 0.0, countdown = 0.0, round = 14.0, results = 3.0, shop = 40.0, maps = 2, respawn = 1.0,
	protection = 0.0}


## Counts GDScript runtime errors on this peer (as the unit suite does): a hostile value must be
## refused by a check, never by a failed conversion.
class ScriptErrorCount extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int,
			_script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1

	func _log_message(_message: String, _error: bool) -> void:
		pass


## Host: everything a client must not be able to change by itself (PBZ-118).
func _gameauthz_state(client: String) -> Dictionary:
	var mine := Session.local_user_id()
	var ammo := Markers.ammo_of(client)
	return {
		host = [Session.is_host, Session.epoch, Session.match_id, Session.state, Session.roster.size()],
		phase = [MatchPhases.phase(), MatchPhases.machine.serial, GameState.round_id(), MatchArena.serial],
		wallets = _wallet_signature(),
		economy = [Economy.paid_round, Economy.audit()],
		builds = [Builds.levels_of(mine).duplicate(), Builds.levels_of(client).duplicate()],
		scores = [ScoreLedger.points(mine), ScoreLedger.points(client), ScoreLedger.points(mine, true), ScoreLedger.points(client, true),
			int(ScoreLedger.stats.events), int(ScoreLedger.stats.deaths), ScoreLedger.settled_round],
		teams = Groups.teams.duplicate(),
		shots = [int(Markers.shots.get(mine, 0)), int(Markers.shots.get(client, 0))],
		ammo = [ammo.paint, ammo.capacity, ammo.gas, ammo.gas_capacity, ammo.reloads_done] if ammo != null else [],
		ready = Shop.ready_counts(),
		purchases = int(Shop.stats.accepted),
		vote = Admin.vote_active(),
	}


## Host: the keys whose values differ between two _gameauthz_state() captures.
func _gameauthz_diff(a: Dictionary, b: Dictionary) -> Array:
	return a.keys().filter(func(key: String) -> bool: return var_to_str(a[key]) != var_to_str(b[key]))


## PBZ-118 (NET-11; recovery.md "Client request validation"): two players on the test arena. During
## combat and again in the shop the client sends every game system's host-only messages (forged
## replications, builds, answers, eliminations, results, pickups, layouts) and the game requests
## with wrong types, out-of-range values, the wrong phase, another player's identity and floods,
## plus the inherited requests with values of the wrong type. The host must refuse all of them: no
## wallet, build, score, team, shot, ammunition, purchase, ready or phase changes; still the host,
## same epoch; refusal counters raised; and no script error (every hostile value is refused by a
## check, never by a failed conversion).
func _host_gameauthz() -> bool:
	_clear_marks()
	var errors := ScriptErrorCount.new()
	OS.add_logger(errors)
	if not await _host_until_active(): return false
	var client := _other_user()
	if not await _step("gameauthz: combat with time left", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.COMBAT and MatchPhases.left_ms() >= 9000.0, 20): return false
	var before := _gameauthz_state(client)
	var counters := [int(Shop.stats.dropped) + int(Shop.stats.refused) + int(Shop.stats.ready_refused), int(MatchArena.stats.layouts_refused),
		int(Groups.stats.switch_refused)]
	_mark("ga_a", var_to_str({arena = MatchArena.serial, phase = MatchPhases.machine.serial, host = Session.local_user_id()}))
	if (await _mark_wait("ga_a_sent", 30)) == "": return false
	await get_tree().create_timer(1.5).timeout
	var after := _gameauthz_state(client)
	var changed := _gameauthz_diff(before, after)
	var raised := [int(Shop.stats.dropped) + int(Shop.stats.refused) + int(Shop.stats.ready_refused) > int(counters[0]),
		int(MatchArena.stats.layouts_refused) > int(counters[1]), int(Groups.stats.switch_refused) > int(counters[2])]
	_log("gameauthz: combat: changed %s; refusals raised (shop, layouts, teams) %s; script errors %d; %s" % [str(changed), str(raised),
		errors.count, Shop.describe()])
	var combat_ok := changed.is_empty() and not raised.has(false) and errors.count == 0
	_mark("ga_a_ok", "1" if combat_ok else "0")
	if not await _step("gameauthz: combat: nothing changed, every hostile request refused, no script error", func() -> bool: return combat_ok, 1): return false
	if not await _step("gameauthz: the shop", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.SHOP and MatchPhases.left_ms() >= 20000.0, 30): return false
	before = _gameauthz_state(client)
	var shop_counters := [int(Shop.stats.dropped), int(Shop.stats.refused), int(Shop.stats.ready_refused)]
	_mark("ga_b", var_to_str({phase = MatchPhases.machine.serial, level = int(Builds.levels_of(client).get(BalanceIds.Upgrade.MARKER_TIER, 0))}))
	if (await _mark_wait("ga_b_sent", 30)) == "": return false
	await get_tree().create_timer(1.5).timeout
	after = _gameauthz_state(client)
	changed = _gameauthz_diff(before, after)
	raised = [int(Shop.stats.dropped) > int(shop_counters[0]), int(Shop.stats.refused) > int(shop_counters[1]),
		int(Shop.stats.ready_refused) > int(shop_counters[2])]
	_log("gameauthz: shop: changed %s; refusals raised (dropped, refused, ready) %s; script errors %d; %s" % [str(changed), str(raised),
		errors.count, Shop.describe()])
	var shop_ok := changed.is_empty() and not raised.has(false) and errors.count == 0
	_mark("ga_b_ok", "1" if shop_ok else "0")
	if not await _step("gameauthz: shop: no purchase, build, wallet or ready change, every hostile request refused, no script error", func() -> bool:
			return shop_ok, 1): return false
	OS.remove_logger(errors)
	if Session.end_session() != "": return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_gameauthz() -> bool:
	if not await _client_until_active(): return false
	var info: Dictionary = str_to_var(await _mark_wait("ga_a", 60))
	var me := Session.local_user_id()
	var host := str(info.host)
	var arena := int(info.arena)
	var recovery: Node = Session.recovery_node
	var nan := Vector3(NAN, 0.0, 0.0)
	# 1. Host-only messages of every game system: the engine refuses them from a client.
	var forged_wallets := {h = PackedInt64Array([1 << 30, 1, 1, 1]), w = {me: 999999}}
	Economy.rpc_id(1, "_replicate_state", forged_wallets)
	ScoreLedger.rpc_id(1, "_replicate_state", {h = PackedInt64Array([1 << 30]), r = {me: [999]}})
	MatchPhases.rpc_id(1, "_replicate_state", {p = PhaseMachine.Phase.SHOP, n = 1 << 30})
	Builds.rpc_id(1, "_rpc_build", me, PackedInt32Array([BalanceIds.Upgrade.MARKER_TIER, 9]))
	Shop.rpc_id(1, "_rpc_answer", BalanceIds.Upgrade.MARKER_TIER, 0, 0)
	Combat.rpc_id(1, "_rpc_eliminated", 1, host, me, "forged")
	CombatFeedback.rpc_id(1, "_rpc_feedback", {forged = true})
	Projectiles.rpc_id(1, "_rpc_shots", PackedByteArray([1, 2, 3]))
	Projectiles.rpc_id(1, "_rpc_results", PackedByteArray([1, 2, 3]))
	Markers.rpc_id(1, "_rpc_refused", 1, 0)
	Markers.rpc_id(1, "_rpc_ammo", 1, 1, {}, true)
	LootPickups.rpc_id(1, "_rpc_collected", arena, 0, me, 99999)
	MatchArena.rpc_id(1, "_rpc_layout_chunk", PackedByteArray([1, 2, 3]))
	MatchArena.rpc_id(1, "_rpc_layout_refused", arena, "forged")
	# 2. Game requests with wrong types, ranges, phase or identity, and floods.
	Markers.rpc_id(1, "_rpc_fire", [1], {}, "origin", nan)
	Markers.rpc_id(1, "_rpc_fire", 0, 0, Vector3.ZERO, Vector3.FORWARD)  # sequence 0 is out of range
	Markers.rpc_id(1, "_rpc_fire", 1, 0, Vector3(1.0e9, 0.0, 0.0), Vector3.FORWARD)  # beyond any arena
	Markers.rpc_id(1, "_rpc_fire", 1, 0, Vector3.ZERO, Vector3(5.0, 0.0, 0.0))  # not a direction
	Markers.rpc_id(1, "_rpc_fire", 1, 0, Vector3.ZERO, nan)
	for i in 100:
		Markers.rpc_id(1, "_rpc_fire", "x", i, Vector3.ZERO, Vector3.FORWARD)  # a flood of malformed shots
	Markers.rpc_id(1, "_rpc_reload", [], 1)
	Markers.rpc_id(1, "_rpc_reload", -1, 0)
	Markers.rpc_id(1, "_rpc_refill_gas", {}, "x")
	Shop.rpc_id(1, "_rpc_buy", BalanceIds.Upgrade.MARKER_TIER, 0)  # well-formed, but combat is not the shop
	Shop.rpc_id(1, "_rpc_buy", [], {})
	Shop.rpc_id(1, "_rpc_buy", -1, 0)
	Shop.rpc_id(1, "_rpc_buy", 0x10000, 0)
	Shop.rpc_id(1, "_rpc_ready", int(info.phase), "yes")
	Shop.rpc_id(1, "_rpc_ready", [], true)
	Shop.rpc_id(1, "_rpc_ready", int(info.phase), true)  # well-formed, but combat is not the shop
	MatchArena.rpc_id(1, "_rpc_loaded", [])
	MatchArena.rpc_id(1, "_rpc_loaded", arena + 5)
	MatchArena.rpc_id(1, "_rpc_progress", arena, 99)
	MatchArena.rpc_id(1, "_rpc_progress", {}, [])
	MatchArena.rpc_id(1, "_rpc_layout_request", "x")
	for i in 6:
		MatchArena.rpc_id(1, "_rpc_layout_request", arena)  # more than the layout budget
	Groups.rpc_id(1, "_rpc_request", Groups.Op.ASSIGN_TEAM, host, 0)  # only the host assigns
	Groups.rpc_id(1, "_rpc_request", [], 1, 2)
	Groups.rpc_id(1, "_rpc_request", Groups.Op.SET_TEAM, [], null)
	for i in 20:
		Groups.rpc_id(1, "_rpc_request", Groups.Op.SET_COLOR, 0, null)  # lobby only, and a flood
	# 3. Inherited requests with values of the wrong type (refused by checks, PBZ-118).
	Session.rpc_id(1, "_rpc_set_ready", [1])
	Session.rpc_id(1, "_rpc_loaded", {})
	Session.rpc_id(1, "_rpc_pong", [])
	Session.rpc_id(1, "_rpc_chat_request", [1], "global")
	Session.rpc_id(1, "_rpc_chat_request", "x", 5)
	Admin.rpc_id(1, "_rpc_vote_start", [])
	Admin.rpc_id(1, "_rpc_vote_cast", [], {})
	recovery.rpc_id(1, "_rpc_transfer_reply", [], 1)
	StateSync.rpc_id(1, "_rpc_ack", {}, [], 5)
	# 4. World requests with typed parameters: the engine refuses other types before any code runs.
	WorldSync.rpc_id(1, "_rpc_state", [1, 2])
	WorldSync.rpc_id(1, "_rpc_interact", [], {})
	WorldSync.rpc_id(1, "_rpc_entity_action", "x", 5)
	WorldSync.rpc_id(1, "_rpc_release", {}, "x", 1, 2)
	_mark("ga_a_sent")
	if (await _mark_wait("ga_a_ok", 30)).strip_edges() != "1": return false
	var shop: Dictionary = str_to_var(await _mark_wait("ga_b", 60))
	var level := int(shop.level)
	Shop.rpc_id(1, "_rpc_buy", BalanceIds.Upgrade.MARKER_TIER, level + 5)  # a level this player does not have
	Shop.rpc_id(1, "_rpc_buy", BalanceIds.Upgrade.MARKER_TIER, -1)
	Shop.rpc_id(1, "_rpc_buy", 0xFFFF, 0)  # no such upgrade
	for i in 30:
		Shop.rpc_id(1, "_rpc_buy", 0xFFFF, 0)  # a flood
	await get_tree().create_timer(1.2).timeout  # the ready budget is separate; the buy budget refills
	Shop.rpc_id(1, "_rpc_ready", int(shop.phase) - 1, true)  # an earlier phase
	Shop.rpc_id(1, "_rpc_ready", int(shop.phase), "yes")
	Builds.rpc_id(1, "_rpc_build", me, PackedInt32Array([BalanceIds.Upgrade.MARKER_TIER, level + 3]))
	Economy.rpc_id(1, "_replicate_state", forged_wallets)
	_mark("ga_b_sent")
	if (await _mark_wait("ga_b_ok", 30)).strip_edges() != "1": return false
	if not await _step("session ended by the host", func() -> bool: return Session.state == Session.State.FAILED \
			and Session.last_error.contains("ended"), 30): return false
	Session.acknowledge_failure()
	return true


# --- PBZ-117: one new authority, a woken former host's stale events discarded ---

const STALEHOST_TIMINGS := {overview = 0.0, countdown = 0.0, round = 40.0, results = 15.0, shop = 60.0, maps = 2, respawn = 1.0,
	protection = 0.0}
## The host's stall: 2 s past its round's end, and well after the client's takeover (it notices the
## silence within about 10 s and retries the host for 10 s).
const STALEHOST_STALL_MS := 24000
const STALEHOST_LEFT_MS := 22000.0


## PBZ-117 (NET-05, NET-07; recovery.md "One new authority, stale host events"): two players on the
## test arena. The host gives 3 and 2 points, then stalls its main thread (a frozen PC) with 22 s of
## combat left, for 24 s. The client notices, takes over and continues the round from its own
## estimate. Woken, this former host still believes it hosts: it runs one host step (as a woken host
## does in the frames before it notices), which ends the round, settles and pays it, all raising its
## serials above the new host's. It must then step down once, follow the new host and show the new
## host's state, not its own stale one: combat still running, the round neither settled nor paid; then
## the new host's settlement and payment, once, identical on both.
func _host_stalehost() -> bool:
	_clear_marks()
	_phaserec_watch()
	if not await _host_until_active(): return false
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	if not (_inject_points(mine, 3) and _inject_points(client, 2)): return false
	if not await _step("stalehost: combat with 22 s left", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.COMBAT and MatchPhases.left_ms() <= STALEHOST_LEFT_MS, 30): return false
	var round_1 := GameState.round_id()
	var serials := [MatchPhases.machine.serial, ScoreLedger.serial, Economy.serial]
	_mark("sh_stall", str(round_1))
	_log("stalehost: stalling %d ms with %.1f s of combat left (phase, ledger, economy serials %s)" % [STALEHOST_STALL_MS, MatchPhases.left_ms() / 1000.0, str(serials)])
	OS.delay_msec(STALEHOST_STALL_MS)
	# Woken: one host step before noticing anything (the round's deadline has passed).
	var still_host := Session.is_host
	MatchPhases._process(0.0)
	_forced_stale_serial = MatchPhases.machine.serial  # PBZ-167: this step's music is expected to be replaced
	var stale := [PhaseMachine.name_of(MatchPhases.phase()), ScoreLedger.settled_round == round_1, Economy.paid_round == round_1,
		MatchPhases.machine.serial, ScoreLedger.serial, Economy.serial]
	_log("stalehost: woken as host %s; one stale host step: phase %s, settled %s, paid %s, serials %s; wallets %s" % [still_host, stale[0], stale[1], stale[2],
		str(stale.slice(3)), _wallet_signature()])
	if not await _step("stalehost: the woken former host ran a stale host step (round ended, settled and paid here)", func() -> bool:
			return still_host and str(stale[0]) == "results" and bool(stale[1]) and bool(stale[2]) and int(stale[3]) > int(serials[0]), 1): return false
	if not await _step("stalehost: stepped down, following the new host", func() -> bool: return not Session.is_host and Session.epoch == 1 \
			and not Session.recovery.is_active() and Session.state == Session.State.ACTIVE and Session.link_up() \
			and str(Session.host_entry().get("user_id", "")) == client, 40): return false
	var follows := func() -> bool:
		return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and GameState.round_id() == round_1 and ScoreLedger.settled_round != round_1
			and Economy.paid_round != round_1 and Economy.money(mine) == 0 and Economy.money(client) == 0)
	var at_once: bool = follows.call()
	_log("stalehost: following the new host: phase %s #%d, settled %s, paid %s, wallets %s, serials %s" % [PhaseMachine.name_of(MatchPhases.phase()),
		MatchPhases.machine.serial, ScoreLedger.settled_round == round_1, Economy.paid_round == round_1, _wallet_signature(),
		str([MatchPhases.machine.serial, ScoreLedger.serial, Economy.serial])])
	if not await _step("stalehost: the new host's state, not this PC's stale one: combat running, the round neither settled nor paid", func() -> bool:
			return at_once and follows.call(), 1): return false
	_mark("sh_back")
	var paid := (await _mark_wait("sh_paid", 60)).strip_edges().split("|")
	if paid.size() != 2: return false
	if not await _step("stalehost: the new host's settlement and payment, once, as the new host has them", func() -> bool:
			return (ScoreLedger.settled_round == round_1 and Economy.paid_round == round_1 and _wallet_signature() == paid[0]
				and _settlement_signature() == paid[1] and Economy.audit() and Economy.money(mine) == Economy.reward(mine) and Economy.reward(mine) > 0), 10):
		_log("stalehost: wallets %s (new host %s); settlement %s (%s)" % [_wallet_signature(), paid[0], _settlement_signature(), paid[1]])
		return false
	_log("stalehost: hosted again: %s" % str(_pr.hosted))
	_mark("sh_back_ok")
	if (await _mark_wait("sh_end", 30)).strip_edges() == "fail": return false
	if not await _step("session ended by the new host", func() -> bool: return Session.state == Session.State.FAILED \
			and Session.last_error.contains("ended"), 60): return false
	Session.acknowledge_failure()
	return (_pr.hosted as Array).is_empty()


func _client_stalehost() -> bool:
	_phaserec_watch()
	if not await _client_until_active(): return false
	var round_1 := int((await _mark_wait("sh_stall", 60)).strip_edges())
	if not await _step("stalehost: took over after the host went silent", func() -> bool: return Session.is_host and Session.epoch == 1 \
			and not Session.recovery.is_active(), 60): return false
	_log("stalehost: took over: phase %s #%d, %.1f s left, round %d; successor rule: %s" % [PhaseMachine.name_of(MatchPhases.phase()),
		MatchPhases.machine.serial, MatchPhases.left_ms() / 1000.0, GameState.round_id(), Session.recovery_node.last_choice])
	if not await _step("stalehost: the round continues here", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.COMBAT and GameState.round_id() == round_1 and ScoreLedger.settled_round != round_1, 2): return false
	await _mark_wait("sh_back", 60)
	if not await _step("stalehost: round 1 ended, settled and paid here, once", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.RESULTS and ScoreLedger.settled_round == round_1 and Economy.paid_round == round_1, 40): return false
	_mark("sh_paid", "%s|%s" % [_wallet_signature(), _settlement_signature()])
	# The zero-length overview and countdown reach this client merged into combat; combat then results,
	# each once, and the round's timer ran its length here (the host's stall and the takeover included).
	var names: Array = (_pr.seen as Array).map(func(e: Array) -> String: return str(e[1])).filter(
		func(n: String) -> bool: return n in ["combat", "results"])
	var combat_serial := -1
	for entry: Array in _pr.seen:
		if str(entry[1]) == "combat":
			combat_serial = int(entry[0])
	var combat_ms := int(_pr.run.get(combat_serial, 0))
	var timed := absi(combat_ms - int(STALEHOST_TIMINGS.round * 1000.0)) <= PHASEREC_TOLERANCE_MS
	_log("stalehost: phases %s, combat ran %d ms; %s; takeovers here %s; %s" % [str(names), combat_ms, Economy.describe(), str(_pr.hosted),
		Session.recovery_node.diagnostics_text().split("\n")[0]])
	if not await _step("stalehost: one new authority; combat then results once each, the round its length; one settlement and one payment", func() -> bool:
			return ((_pr.hosted as Array) == ["1:combat"] and names == ["combat", "results"] and timed and int(ScoreLedger.stats.late_settlements) == 0
				and Economy.audit()), 1):
		_mark("sh_end", "fail")
		return false
	_mark("sh_end")
	await _mark_wait("sh_back_ok", 30)
	await get_tree().create_timer(0.5).timeout
	if Session.end_session() != "": return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


# --- PBZ-116: reservation expiry, the away body and kick exclusions ---

## PBZ-116: the client's state the host keeps while it is reserved ("money|levels|points").
func _reserve_state(user: String) -> String:
	return "%d|%s|%d" % [Economy.money(user), str(Builds.levels.get(user, {})), ScoreLedger.points(user)]


## PBZ-116, client: a silent connection (a stalled main thread, as a frozen PC or a lost network
## would be) until the host writes `wake`; at most `limit_sec`.
func _reserve_block(wake: String, limit_sec: float) -> void:
	var path := _dir().path_join("mark_%s.txt" % wake)
	var until := Time.get_ticks_msec() + int(limit_sec * 1000.0)
	while not FileAccess.file_exists(path) and Time.get_ticks_msec() < until:
		OS.delay_msec(100)


## PBZ-116 (NET-04; recovery.md "Reservation expiry, the away body and kick exclusions"): run with
## --reservation-sec=20, the test arena, playing at once.
## (A) The away body: the client goes silent; while it is reserved its character, where it froze, is
## hidden, no target (two of the host's balls fly through it: no result, push or chain) and no
## obstacle (the host stands inside it); its money, build and points are kept. Back, it is visible, an
## obstacle and hit again.
## (B) Expiry: the client goes silent past its reservation: the host releases its place and its
## character, wallet (the economy audit holds), build, score row, ammunition and poses; the client's
## later reconnection is refused (no late join) and it stays out.
## (C) Kick: the client joins the lobby again (allowed: an expired reservation is no exclusion), the
## next match starts; the client fires a high ball and the host kicks it while the ball is in the air:
## the ball ends without a result or push, the place and state go; the client's join by the same code
## is refused (excluded).
func _host_reserve() -> bool:
	_clear_marks()
	if not await _host_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var client := ""
	for user: String in Session.roster:
		if user != mine:
			client = user
	var proxy := WorldSync.players[client] as PlayerCharacter
	var world := WorldSync.world
	var spawn := world.spawn_transform(world.assigned_spawn(client)).origin
	var on_client: Array = []  # results of the host's balls on the client
	Projectiles.shot_resolved.connect(func(user: String, _seq: int, result: Dictionary) -> void:
		if user == mine and str(result.get("target", "")) == client:
			on_client.append(int(result.get("kind", -1))))
	var pushes := [0, 0]  # [pushes on the client, pushes by the client]
	Combat.knocked.connect(func(attacker: String, target: String, _dv: Vector3) -> void:
		if target == client:
			pushes[0] += 1
		if attacker == client:
			pushes[1] += 1)
	Builds.set_levels(mine, HITS_LEVELS)
	Markers.host_refill(mine)
	Builds.set_levels(client, LIFE_LEVELS)
	if not (Economy.host_credit(client, 700) and _inject_points(client, 5) and _inject_points(mine, 3)): return false
	var flat := Vector3(-spawn.x, 0.0, -spawn.z).normalized()
	var spot := spawn + flat * 8.0
	WorldSync.teleport_player(mine, spot, atan2(flat.x, flat.z))
	WorldSync.teleport_player(client, spawn + flat * 2.0, atan2(flat.x, flat.z))
	await get_tree().create_timer(0.5).timeout
	var kept := _reserve_state(client)
	var aim := func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO)

	# (A) The away body.
	_mark("rs_a_go")
	if not await _step("reserve (A): the client reserved", func() -> bool:
			return Session.is_away(client) and Session.reservation_left(client) > 0.0, 40): return false
	var frozen_at := proxy.global_position
	await get_tree().create_timer(0.3).timeout
	var body_out := not proxy.visible and proxy.collision_layer == 0 and not proxy.is_obstacle() and not Projectiles.histories.has(client) \
		and not Combat.target_present(client)
	var chain_before := int(Combat.stats.enemy_hits)
	var fired := 0
	for _i in 2:
		if await _fire_once(me, aim) >= 0:
			fired += 1
	await get_tree().create_timer(1.0).timeout
	WorldSync.teleport_player(mine, frozen_at, 0.0)  # the host stands inside it
	await get_tree().create_timer(0.4).timeout
	var inside := Vector2(me.global_position.x - frozen_at.x, me.global_position.z - frozen_at.z).length()
	_log("reserve (A): away %.1f s left; body hidden, no obstacle, no target %s; %d balls fired through it: results on it %s, pushes %d, enemy hits +%d; host inside it %.2f m; kept %s (was %s)" % [
		Session.reservation_left(client), str(body_out), fired, str(on_client), pushes[0], int(Combat.stats.enemy_hits) - chain_before, inside,
		_reserve_state(client), kept])
	if not await _step("reserve (A): the away body is hidden, no target, no obstacle; money, build and points kept", func() -> bool:
			return (body_out and fired == 2 and on_client.is_empty() and pushes[0] == 0 and int(Combat.stats.enemy_hits) == chain_before
				and inside < 0.2 and Session.is_away(client) and _reserve_state(client) == kept and proxy.global_position.distance_to(frozen_at) < 0.01), 1): return false
	WorldSync.teleport_player(mine, spot, atan2(flat.x, flat.z))
	await get_tree().create_timer(0.3).timeout
	_mark("rs_a_wake")
	if not await _step("reserve (A): the client back", func() -> bool:
			return Session.roster.has(client) and not Session.is_away(client) and bool(Session.roster[client].loaded), 60): return false
	if not await _step("reserve (A): its body visible and an obstacle again, its state kept", func() -> bool:
			return proxy.visible and proxy.is_obstacle() and proxy.collision_layer == PlayerCharacter.PLAYER_LAYER and _reserve_state(client) == kept, 5): return false
	await _mark_wait("rs_a_back", 20)
	var hits_before := on_client.size()
	var shots := 0
	while on_client.size() == hits_before and shots < 8:
		if await _fire_once(me, aim) >= 0:
			shots += 1
		await get_tree().create_timer(0.6).timeout
	if not await _step("reserve (A): the returned client is hit again", func() -> bool: return on_client.size() > hits_before, 3): return false

	# (B) The reservation expires.
	var removed_before := Economy.removed
	var money_out := Economy.money(client)
	_mark("rs_b_go")
	if not await _step("reserve (B): the client reserved", func() -> bool: return Session.is_away(client), 40): return false
	if not await _step("reserve (B): its reservation expired: place and character released", func() -> bool:
			return not Session.roster.has(client) and not WorldSync.players.has(client), 60): return false
	await get_tree().create_timer(0.3).timeout
	var gone := (not Economy.wallets.has(client) and Economy.removed == removed_before + money_out and Economy.audit() and not Builds.levels.has(client)
		and not ScoreLedger.rows.has(client) and not Markers._ammo.has(client) and not Projectiles.histories.has(client)
		and not Respawns.is_respawning(client) and not Session.excluded.has(client))
	_log("reserve (B): released; wallet, build, row, ammunition, poses gone %s (%d money removed); not excluded %s" % [str(gone), Economy.removed - removed_before,
		str(not Session.excluded.has(client))])
	if not await _step("reserve (B): every state of the expired player gone, the economy audit intact, no exclusion", func() -> bool: return gone, 1): return false
	_mark("rs_b_wake")
	var refused := (await _mark_wait("rs_b_refused", 90)).strip_edges()
	_log("reserve (B): the client's reconnection ended with '%s'" % refused)
	if not await _step("reserve (B): the expired player's reconnection refused, never readmitted", func() -> bool:
			return refused != "null" and not Session.roster.has(client) and Session.state == Session.State.ACTIVE, 2): return false

	# (C) Kick with a ball in the air.
	if Session.return_to_lobby() != "": return false
	if not await _step("reserve (C): back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 20): return false
	_mark("rs_c_lobby")
	if not await _step("reserve (C): the client joined the lobby again", func() -> bool:
			return Session.roster.has(client) and bool(Session.roster[client].ready), 60): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	if not await _step("reserve (C): the next match live", func() -> bool: return _match_live() and WorldSync.players.has(client), 40): return false
	_mark("rs_c_fire")
	if not await _step("reserve (C): the client's ball in the air", func() -> bool:
			return Projectiles._flights.any(func(f: ProjectileFlight) -> bool: return f.user == client), 20): return false
	var departed := int(Projectiles.stats.departed_flights)
	pushes[1] = 0
	if Session.remove_player(client) != "": return false
	await get_tree().create_timer(5.0).timeout  # longer than the ball's flight
	_log("reserve (C): kicked with a ball in the air: departed flights +%d, pushes by it %d, excluded %s" % [int(Projectiles.stats.departed_flights) - departed,
		pushes[1], str(Session.excluded.has(client))])
	if not await _step("reserve (C): the kicked player's ball ended without a result or push; place and state gone; excluded", func() -> bool:
			return (int(Projectiles.stats.departed_flights) == departed + 1 and pushes[1] == 0 and not Projectiles._flights.any(
				func(f: ProjectileFlight) -> bool: return f.user == client) and not Session.roster.has(client) and not WorldSync.players.has(client)
				and not Economy.wallets.has(client) and not Builds.levels.has(client) and not Markers._ammo.has(client) and Session.excluded.has(client)
				and Economy.audit()), 1): return false
	var retry := (await _mark_wait("rs_c_retry", 60)).strip_edges()
	if not await _step("reserve (C): the kicked player's join refused during the match", func() -> bool:
			return retry != "null" and not Session.roster.has(client), 2): return false
	# In the lobby no late-join rule applies: only the exclusion refuses it.
	if Session.return_to_lobby() != "": return false
	if not await _step("reserve (C): back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY, 20): return false
	_mark("rs_c_lobby2")
	var retry2 := (await _mark_wait("rs_c_retry2", 60)).strip_edges()
	_log("reserve (C): the kicked player's join in the lobby ended with '%s'" % retry2)
	if not await _step("reserve (C): the kicked player's join refused in the lobby by its exclusion", func() -> bool:
			return retry2.contains("removed") and not Session.roster.has(client) and Session.excluded.has(client), 2): return false
	if Session.end_session() != "": return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_reserve() -> bool:
	if not await _client_until_active(): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var code := await _read_code()
	# (A) Silent until the host has checked the away body.
	await _mark_wait("rs_a_go", 60)
	_reserve_block("rs_a_wake", 90)
	if not await _step("reserve (A): reconnected", func() -> bool: return Session.state == Session.State.ACTIVE and not Session.recovery.is_active() \
			and Session.link_up() and WorldSync.local_player() != null, 60): return false
	_mark("rs_a_back")
	# (B) Silent past the reservation.
	await _mark_wait("rs_b_go", 120)
	_reserve_block("rs_b_wake", 120)
	if not await _step("reserve (B): the reconnection refused", func() -> bool:
			return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU] and not Session.recovery.is_active(), 120): return false
	_log("reserve (B): %s: %s" % [Session.State.keys()[Session.state], Session.last_error])
	_mark("rs_b_refused", Session.last_error)
	Session.acknowledge_failure()
	# (C) Back in the host's lobby (an expired reservation is no exclusion), then kicked with a ball in the air.
	await _mark_wait("rs_c_lobby", 60)
	if not await _step("reserve (C): main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	if Session.join_by_code(code) != "": return false
	if not await _step("reserve (C): joined the lobby again", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	Session.set_ready(true)
	if not await _step("reserve (C): the next match", func() -> bool: return _match_live() and WorldSync.local_player() != null, 60): return false
	me = WorldSync.local_player()
	me.input.scripted = true
	await _mark_wait("rs_c_fire", 30)
	var seq := await _fire_once(me, func() -> void:
		me.pitch = deg_to_rad(SELF_PITCH_DEG))
	if seq < 0: return false
	if not await _step("reserve (C): kicked", func() -> bool: return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU], 30): return false
	_log("reserve (C): %s: %s" % [Session.State.keys()[Session.state], Session.last_error])
	Session.acknowledge_failure()
	if not await _step("reserve (C): main menu after the kick", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	var join := Session.join_by_code(code)
	var refused := join != "" or await _step("reserve (C): the join by the same code refused", func() -> bool:
			return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU] and Session.last_error != "", 60)
	_log("reserve (C): rejoin attempt: '%s' / %s: %s" % [join, Session.State.keys()[Session.state], Session.last_error])
	_mark("rs_c_retry", Session.last_error if join == "" else join)
	if not refused or Session.state in [Session.State.LOBBY, Session.State.ACTIVE]: return false
	Session.acknowledge_failure()
	# Again while the host waits in its lobby: refused by the host's exclusion.
	await _mark_wait("rs_c_lobby2", 60)
	if not await _step("reserve (C): main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20): return false
	join = Session.join_by_code(code)
	var refused2 := join != "" or await _step("reserve (C): the join in the lobby refused", func() -> bool:
			return Session.state in [Session.State.FAILED, Session.State.MAIN_MENU] and Session.last_error != "", 60)
	var why := Session.last_error if join == "" else join
	_log("reserve (C): join in the lobby: %s: %s" % [Session.State.keys()[Session.state], why])
	_mark("rs_c_retry2", why)
	if not refused2 or Session.state in [Session.State.LOBBY, Session.State.ACTIVE]: return false
	Session.acknowledge_failure()
	return true


# --- PBZ-115: phase timers, the shop ready state and round and cycle results through host changes ---

## PBZ-115 phase timings: two maps of short real phases, results long enough that a crash at the
## settlement is noticed before they end (ENet notices a killed host only after its peer timeout,
## about 10 s locally), and a long shop.
const PHASEREC_TIMINGS := {overview = 6.0, countdown = 3.0, round = 14.0, results = 22.0, shop = 40.0, maps = 2, arena = 30.0,
	respawn = 1.0, protection = 0.0}
## Phases that always run to their deadline in this test: each one's running time is compared with its
## length.
const PHASEREC_TIMED: Array[String] = ["overview", "countdown", "combat", "results"]
const PHASEREC_TOLERANCE_MS := 750
## The phases every peer enters, loading left out.
const PHASEREC_ORDER := "overview,countdown,combat,results,shop,overview,countdown,combat,results,cycle results,shop"

## PBZ-115, every peer: phases entered [serial, name, round id, cycle], and per phase serial its name,
## its length and the ms its timer ran on this peer (neither frozen nor paused); "epoch:phase" each
## time this peer became the host.
var _pr := {seen = [], names = {}, durations = {}, run = {}, hosted = [], crash = {}}


## PBZ-115: starts this peer's phase record.
func _phaserec_watch() -> void:
	MatchPhases.phase_changed.connect(func(p: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void:
		var serial := MatchPhases.machine.serial
		(_pr.seen as Array).append([serial, PhaseMachine.name_of(p), GameState.round_id(), GameState.ids.cycle])
		_pr.names[serial] = PhaseMachine.name_of(p)
		_pr.durations[serial] = MatchPhases.machine.duration_ms)
	Session.host_changed.connect(func(_user: String) -> void:
		if Session.is_host:
			(_pr.hosted as Array).append("%d:%s" % [Session.epoch, PhaseMachine.name_of(MatchPhases.phase())]))
	(func() -> void:
		var last := Time.get_ticks_msec()
		var was_frozen := false
		while is_inside_tree():
			await get_tree().process_frame
			var now := Time.get_ticks_msec()
			var serial := MatchPhases.machine.serial
			if Session.is_in_session() and not Session.is_frozen() and not MatchPhases.machine.is_paused():
				_pr.run[serial] = int(_pr.run.get(serial, 0)) + (now - last)
			if Session.is_frozen() != was_frozen:
				was_frozen = Session.is_frozen()
				_log("phaserec: %s during %s #%d after %d ms of it" % ["frozen" if was_frozen else "unfrozen",
					PhaseMachine.name_of(MatchPhases.phase()), serial, int(_pr.run.get(serial, 0))])
				# PBZ-118: a freeze from losing the host (not a deliberate transfer) starts when this
				# peer detects the loss; the detection time differs between peers (ENet's timeout is
				# about 5-10 s here). The peer that takes over publishes how long the phase had run
				# on it; a follower's own count then differs from the length by the detection gap.
				if was_frozen and Session.recovery.phase != RecoveryState.Phase.HOST_TRANSFER:
					_pr.crash[serial] = [int(_pr.run.get(serial, 0)), Session.epoch]
				elif not was_frozen and (_pr.crash as Dictionary).has(serial):
					if Session.is_host:
						_mark("pr_crashrun_%d" % serial, str(_pr.crash[serial][0]))
					if Session.is_host or Session.epoch == int(_pr.crash[serial][1]):
						(_pr.crash as Dictionary).erase(serial)  # the new host, or back to the same host
			last = now).call()


## PBZ-115: this peer's phase record: the phases it entered (loading left out) are the first entries
## of PHASEREC_ORDER, at least `count`, each once (rising serials); every timed phase that ended ran
## within PHASEREC_TOLERANCE_MS of its length; PBZ-118: a phase in which this peer followed a new
## host after a crash, within the tolerance of its length plus this peer's detection time minus the
## new host's (as the new host recorded it), the gap being reported. [ok, text].
func _phaserec_check(count: int) -> Array:
	var names := PackedStringArray()
	var rising := true
	var previous := -1
	for entry: Array in _pr.seen:
		rising = rising and int(entry[0]) > previous
		previous = int(entry[0])
		if str(entry[1]) != "loading":
			names.append(str(entry[1]))
	var expected := PHASEREC_ORDER.split(",")
	var order_ok := rising and names.size() >= count and names.size() <= expected.size() and names == expected.slice(0, names.size())
	var timers_ok := true
	var lines := PackedStringArray()
	for serial: int in _pr.names:
		if not str(_pr.names[serial]) in PHASEREC_TIMED or serial >= MatchPhases.machine.serial:
			continue
		var run := int(_pr.run.get(serial, 0))
		var length := int(_pr.durations[serial])
		var note := ""
		if (_pr.crash as Dictionary).has(serial):
			var record := _dir().path_join("mark_pr_crashrun_%d.txt" % serial)
			if FileAccess.file_exists(record):
				var gap := int(FileAccess.get_file_as_string(record).strip_edges()) - int(_pr.crash[serial][0])
				length -= gap
				note = " (crash: detected %+d ms from the new host)" % -gap
			else:
				note = " (crash: no record from the new host)"
				length = -1000000
		var good := absi(run - length) <= PHASEREC_TOLERANCE_MS
		timers_ok = timers_ok and good
		lines.append("%s#%d %d/%d%s%s" % [_pr.names[serial], serial, run, length, note, "" if good else " (!)"])
	return [order_ok and timers_ok and not lines.is_empty(), "order %s%s; timers %s" % [",".join(names), "" if order_ok else " (!)", " ".join(lines)]]


## PBZ-115: the last finalized cycle as this peer holds it (equal on every peer once replicated).
func _phaserec_cycle() -> String:
	var users: Array = CycleResults.rows.keys()
	users.sort()
	var rows := PackedStringArray()
	for user: Variant in users:
		rows.append("%s:%s" % [str(user), str(Array(CycleResults.rows[user] as PackedInt32Array))])
	return "%d|%d|%d|%d|%s|%s" % [CycleResults.finalized, CycleResults.cycle, CycleResults.last_round, CycleResults.by,
		",".join(PackedStringArray(CycleResults.winners.map(func(w: Variant) -> String: return str(w)))), ";".join(rows)]


## PBZ-115 (the original host and the successor, after the follower's crash at round 1's
## settlement): whichever takes over (X) and the other (Y). (C) The results continue; round 1 was
## settled and paid once: every wallet is exactly its round reward, as the follower paid it. (D) In
## the shop Y is ready; X hands the host role to Y: the same shop, Y still ready; X's ready ends it
## early (the reserved follower never holds it). (E) Round 2 on Y: settled and paid once more (the
## wallets are both rewards), the cycle finalized once; at the cycle results Y hands the host role
## back to X: the same finalized results, never finalized again; X continues: the shop of cycle 2,
## once. Both check their phase record (order and every timer).
func _phaserec_tail(follow: String) -> bool:
	var paid := (await _mark_wait("pr_c_paid", 90)).strip_edges().split("|")
	if paid.size() != 2: return false
	if not await _step("phaserec (C): a new host after the follower's crash", func() -> bool: return Session.epoch == 3 \
			and not Session.recovery.is_active() and Session.state == Session.State.ACTIVE and (Session.is_host or Session.link_up()), 120): return false
	var x := Session.is_host
	var me := Session.local_user_id()
	_log("phaserec (C): %s; successor rule: %s; hosted %s" % ["took over" if x else "following the new host", Session.recovery_node.last_choice,
		str(_pr.hosted)])
	if x and not (_pr.hosted as Array).has("3:results"):
		return false
	var round_1 := GameState.round_id()
	if not await _step("phaserec (C): round 1's results continue", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.RESULTS and ScoreLedger.round_id == round_1, 5): return false
	if not await _step("phaserec (C): round 1 settled once and paid once: every wallet is its round reward, as the follower paid it", func() -> bool:
			var each := Session.roster.keys().all(func(user: String) -> bool:
				return Economy.reward(user) > 0 and Economy.money(user) == Economy.reward(user))
			return (ScoreLedger.settled_round == round_1 and Economy.paid_round == round_1 and each and _wallet_signature() == paid[0]
				and _settlement_signature() == paid[1] and Economy.audit()), 10):
		_log("phaserec (C): wallets %s (the follower paid %s); settlement %s (%s); %s" % [_wallet_signature(), paid[0], _settlement_signature(), paid[1],
			Economy.describe()])
		return false
	var r1 := {}
	for user: String in Session.roster:
		r1[user] = Economy.money(user)
	_log("phaserec (C): %s; %s" % [_wallet_signature(), Economy.describe()])
	# (D) The shop.
	if not await _step("phaserec (D): the shop", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.SHOP, 20): return false
	var shop_serial := MatchPhases.machine.serial
	if x:
		var other := ""
		for user: String in Session.roster:
			if user != me and user != follow:
				other = user
		if not await _step("phaserec (D): the other player is ready", func() -> bool: return Shop.ready_users.has(other), 10): return false
		var left := MatchPhases.left_ms()
		var offer := Session.recovery_node.offer_transfer(other)
		if offer != "":
			_log("offer refused: %s" % offer)
			return false
		if not await _step("phaserec (D): a regular player of the other in the shop", func() -> bool: return not Session.is_host and Session.epoch == 4 \
				and Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
				and str(Session.host_entry().get("user_id", "")) == other, 60): return false
		if not await _step("phaserec (D): the same shop, the other still ready, its time not extended", func() -> bool:
				return (MatchPhases.machine.serial == shop_serial and MatchPhases.phase() == PhaseMachine.Phase.SHOP and Shop.ready_users.has(other)
					and not Shop.ready_users.has(me) and MatchPhases.left_ms() <= left + 200.0), 5): return false
		if (await _mark_wait("pr_d_y", 20)).strip_edges() != "ok": return false
		var before_ready := MatchPhases.left_ms()
		if Shop.request_ready_state(true) != "": return false
		if not await _step("phaserec (D): every eligible player ready: the shop ends early (the reserved follower never holds it)", func() -> bool:
				return MatchPhases.machine.serial > shop_serial, 10): return false
		_log("phaserec (D): the shop ended with %.1f s of %.1f s left when this player readied" % [before_ready / 1000.0, left / 1000.0])
	else:
		if Shop.request_ready_state(true) != "": return false
		if not await _step("phaserec (D): became host in the shop", func() -> bool: return Session.is_host and Session.epoch == 4 \
				and not Session.recovery.is_active() and (_pr.hosted as Array).has("4:shop"), 60): return false
		if not await _step("phaserec (D): the other player back", func() -> bool: return Session.connected_count() == 2 \
				and Session.roster.values().filter(func(e: Dictionary) -> bool: return not e.get("away", false)).all(
					func(e: Dictionary) -> bool: return e.loaded), 40): return false
		if not await _step("phaserec (D): the same shop, this player still ready", func() -> bool:
				return MatchPhases.machine.serial == shop_serial and MatchPhases.phase() == PhaseMachine.Phase.SHOP and Shop.ready_users.has(me), 5):
			_mark("pr_d_y", "fail")
			return false
		_mark("pr_d_y", "ok")
		if not await _step("phaserec (D): the other's ready ends the shop early", func() -> bool: return MatchPhases.machine.serial > shop_serial, 30): return false
	# (E) Round 2 and the cycle results.
	if not await _step("phaserec (E): round 2's combat", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.COMBAT and GameState.ids.round_in_cycle == 1, 40): return false
	if not x:
		for user: String in Session.roster:
			if not Session.is_away(user) and not _inject_points(user, 2 if user == me else 1):
				return false
	if not await _step("phaserec (E): the cycle results", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 70): return false
	if not await _step("phaserec (E): round 2 settled and paid once: every wallet is its two round rewards; the cycle finalized once", func() -> bool:
			var each := Session.roster.keys().all(func(user: String) -> bool:
				return r1.has(user) and Economy.reward(user) > 0 and Economy.money(user) == int(r1[user]) + Economy.reward(user))
			return (Economy.paid_round == GameState.round_id() and ScoreLedger.settled_round == GameState.round_id() and each and Economy.audit()
				and CycleResults.finalized == 1 and CycleResults.has_result()), 10):
		_log("phaserec (E): wallets %s (after round 1 %s); %s; cycle %s" % [_wallet_signature(), str(r1), Economy.describe(), _phaserec_cycle()])
		return false
	var phase_serial := MatchPhases.machine.serial
	if not x:  # Y hosts the cycle results (the roles are fixed: X may already be host again when it gets here)
		var cycle := _phaserec_cycle()
		var other := ""
		for user: String in Session.roster:
			if user != me and not Session.is_away(user):
				other = user
		_mark("pr_e", cycle)
		var offer := Session.recovery_node.offer_transfer(other)
		if offer != "":
			_log("offer refused: %s" % offer)
			return false
		# The new host may continue before this player's sync completes: the cycle results or the shop after them.
		if not await _step("phaserec (E): a regular player of the other; the same finalized results", func() -> bool:
				return (not Session.is_host and Session.epoch == 5 and not Session.recovery.is_active() and Session.link_up()
					and str(Session.host_entry().get("user_id", "")) == other
					and MatchPhases.machine.serial >= phase_serial and MatchPhases.machine.serial <= phase_serial + 1
					and _phaserec_cycle() == cycle), 60): return false
		if not await _step("phaserec (E): the new host continues: the continuation shop, the finalized results kept", func() -> bool:
				return (MatchPhases.phase() == PhaseMachine.Phase.SHOP and MatchPhases.continues_cycle() and GameState.ids.cycle == 0
					and _phaserec_cycle() == cycle
					and MatchPhases.machine.serial == phase_serial + 1), 30): return false
	else:
		var cycle := (await _mark_wait("pr_e", 60)).strip_edges()
		if not await _step("phaserec (E): became host at the cycle results", func() -> bool: return Session.is_host and Session.epoch == 5 \
				and not Session.recovery.is_active() and (_pr.hosted as Array).has("5:cycle results") \
				and MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS, 60): return false
		if not await _step("phaserec (E): the cycle finalized once, its results unchanged, never finalized here", func() -> bool:
				return (_phaserec_cycle() == cycle and int(CycleResults.stats.finalized) == 0 and int(CycleResults.stats.late) == 0
					and MatchPhases.machine.serial == phase_serial), 5): return false
		if MatchPhases.host_continue() != "": return false
		if not await _step("phaserec (E): the continuation shop, once", func() -> bool:
				return (MatchPhases.phase() == PhaseMachine.Phase.SHOP and MatchPhases.continues_cycle() and GameState.ids.cycle == 0
					and CycleResults.finalized == 1 and int(MatchPhases.stats.continuations) == 1
					and MatchPhases.machine.serial == phase_serial + 1), 10): return false
	var check := _phaserec_check(11)
	_log("phaserec: %s" % check[1])
	if not await _step("phaserec: every phase entered once, in order; every timed phase ran its length (host changes excluded)", func() -> bool:
			return check[0], 1): return false
	if Session.is_host:
		if (await _mark_wait("pr_timers_other", 30)).strip_edges() != "ok": return false
		if (await _mark_wait("pr_f", 5)).strip_edges() != "ok": return false
		_mark("pr_end")
		await get_tree().create_timer(0.5).timeout
		if Session.end_session() != "": return false
		return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)
	_mark("pr_timers_other", "ok")
	await _mark_wait("pr_end", 60)
	if not await _step("session ended by the host (no migration)", func() -> bool: return Session.state == Session.State.FAILED \
			and Session.last_error.contains("ended"), 60): return false
	Session.acknowledge_failure()
	return true


## PBZ-115 (NET-06, NET-07; recovery.md "Phase timers, shop ready state and results"): three
## players, free for all, the graybox arena, two maps of short real phases. (A) This host hands the
## host role to the successor during round 1's overview; (B) the successor gives scores and hands it
## to the follower during combat; (C) the follower settles and pays round 1 and crashes one frame
## later; (D), (E): _phaserec_tail. Every peer records the phases it enters and how long each
## phase's timer ran there: each phase once and in order, every timed phase its length.
func _host_phaserec() -> bool:
	_clear_marks()
	_phaserec_watch()
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E phase recovery", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var options := MatchOptions.new()
	options.mode = MatchOptions.Mode.FFA
	if MatchSetup.host_set_options(options) != "": return false
	_mark("id_host", Session.local_user_id())
	_write_code()
	var succ := (await _mark_wait("id_client_succ_phaserec", 90)).strip_edges()
	var follow := (await _mark_wait("id_client_follow_phaserec", 90)).strip_edges()
	if not await _step("three players", func() -> bool: return Session.roster.has(succ) and Session.roster.has(follow), 60): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	# (A) A transfer during the overview.
	if not await _step("phaserec (A): round 1's overview, 4 s left", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW and MatchPhases.left_ms() <= 4000.0, 40): return false
	var serial := MatchPhases.machine.serial
	var left := MatchPhases.left_ms()
	var offer := Session.recovery_node.offer_transfer(succ)
	if offer != "":
		_log("offer refused: %s" % offer)
		return false
	if not await _step("phaserec (A): a regular player of the successor", func() -> bool: return not Session.is_host and Session.epoch == 1 \
			and Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
			and str(Session.host_entry().get("user_id", "")) == succ, 60): return false
	if not await _step("phaserec (A): the same overview or its successors, never restarted", func() -> bool:
			return MatchPhases.machine.serial >= serial and (MatchPhases.machine.serial > serial or MatchPhases.left_ms() <= left + 200.0), 5): return false
	return await _phaserec_tail(follow)


func _client_succ_phaserec() -> bool:
	_phaserec_watch()
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _join_and_ready("id_client_succ_phaserec"): return false
	var follow := (await _mark_wait("id_client_follow_phaserec", 30)).strip_edges()
	var original := (await _mark_wait("id_host", 5)).strip_edges()
	if not await _step("phaserec (A): became host during the overview", func() -> bool: return Session.is_host and Session.epoch == 1 \
			and not Session.recovery.is_active() and (_pr.hosted as Array).has("1:overview"), 60): return false
	if not await _step("phaserec (A): everyone back", func() -> bool: return Session.connected_count() == 3 \
			and Session.roster.values().all(func(e: Dictionary) -> bool: return e.loaded), 40): return false
	# (B) Scores, then a transfer to the follower during combat.
	if not await _step("phaserec (B): combat, 10 s left", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.COMBAT and MatchPhases.left_ms() <= 10000.0, 30): return false
	if not (_inject_points(original, 3) and _inject_points(Session.local_user_id(), 2) and _inject_points(follow, 1)): return false
	if not await _step("phaserec (B): 7 s of combat left", func() -> bool: return MatchPhases.left_ms() <= 7000.0, 10): return false
	var offer := Session.recovery_node.offer_transfer(follow)
	if offer != "":
		_log("offer refused: %s" % offer)
		return false
	if not await _step("phaserec (B): a regular player of the follower", func() -> bool: return not Session.is_host and Session.epoch == 2 \
			and Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
			and str(Session.host_entry().get("user_id", "")) == follow, 60): return false
	return await _phaserec_tail(follow)


func _client_follow_phaserec() -> bool:
	_phaserec_watch()
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _join_and_ready("id_client_follow_phaserec"): return false
	if not await _step("phaserec (B): became host during combat", func() -> bool: return Session.is_host and Session.epoch == 2 \
			and not Session.recovery.is_active() and (_pr.hosted as Array).has("2:combat"), 90): return false
	if not await _step("phaserec (B): everyone back", func() -> bool: return Session.connected_count() == 3 \
			and Session.roster.values().all(func(e: Dictionary) -> bool: return e.loaded), 40): return false
	# (C) Settle and pay round 1, then crash one frame later.
	var round_1 := GameState.round_id()
	if not await _step("phaserec (C): round 1 settled and paid here", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.RESULTS and Economy.paid_round == round_1 and ScoreLedger.settled_round == round_1, 30): return false
	var check := _phaserec_check(4)
	_log("phaserec (C): %s" % check[1])
	_mark("pr_f", "ok" if check[0] else "fail")
	_mark("pr_c_paid", "%s|%s" % [_wallet_signature(), _settlement_signature()])
	_log("phaserec (C): paid %s (%s); crashing one frame later" % [_wallet_signature(), Economy.describe()])
	_log("simulating host crash at the round's settlement (process kill)")
	if not check[0]:
		return false
	# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
	_log("RESULT client_follow_phaserec PASS (ends by a deliberate process kill)")
	await get_tree().process_frame
	OS.kill(OS.get_process_id())
	return true


# --- PBZ-114: generated arena state through a host transfer and a host crash (GEN-14, NET-06) -------

## PBZ-114 phase timings: one long round spanning a transfer and a crash, then the next arena.
const GENREC_TIMINGS := {overview = 0.0, countdown = 0.0, round = 150.0, results = 1.0, shop = 1.0, maps = 2, arena = 45.0,
	respawn = 1.0, protection = 0.0}


## PBZ-114: the first developer seed from GEN_SEED whose three-player arena at gravity ×1 (every
## feature forced on every peer) holds every kind of feature, three walkable loot items and a step
## bridge of three tiles or more, and whose next arena generates: the same on every peer.
static func _genrec_seed() -> int:
	for s in 60:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s, 3))
		if not result.ok() or not is_equal_approx(float(result.definition["gravity"]), 1.0):
			continue
		var census := _full_census(result.definition)
		var bridges := FeatureKit.of_kind(result.definition["features"], "collapse").filter(
				func(f: Dictionary) -> bool: return str(f["trigger"]) == "step" and int(f["tiles"]) >= 3)
		if (_full_census_ok(census) and int(census.loot) >= 3 and not bridges.is_empty()
				and ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s + 1, 3)).ok()):
			return GEN_SEED + s
	return GEN_SEED


## PBZ-114: the generated arena's state as this peer holds it: arena serial, seed and signature;
## bridge triggers (arena ms); the loot arena and its claims; every zone's status, holder, turns and
## held times; every player's money, round points and occupancy points.
func _genrec_state() -> String:
	var identity := _gen_identity()
	var keys: Array = Collapses.triggers.keys()
	keys.sort()
	var triggers := PackedStringArray()
	for key: int in keys:
		triggers.append("%d@%d" % [key, int(Collapses.triggers[key])])
	var claims := PackedStringArray()
	for i in _loot_items().size():
		if Economy.is_claimed(i):
			claims.append(str(i))
	var zones := var_to_str(Objectives.encode(Objectives.arena, 0, Objectives.scoring)).replace("\n", "").replace(" ", "")
	var users: Array = Session.roster.keys()
	users.sort()
	var points := PackedStringArray()
	for user: String in users:
		points.append("%d/%d/%d" % [Economy.money(user), ScoreLedger.points(user), ScoreLedger.stat(user, ScoreLedger.Stat.OBJECTIVE)])
	return "a%d s%d %s | t %s | l%d %s | o%d %s | p %s" % [MatchArena.serial, int(identity[1]), str(identity[2]).substr(0, 16),
		",".join(triggers), Economy.loot_arena, ",".join(claims), Objectives.arena, zones, " ".join(points)]


## PBZ-114: the arena's step bridge, its tiles and walkable loot items this test uses: [bridge, tile
## for the original host, tile for the successor, item for the original host, for the successor,
## for the successor's crash].
func _genrec_plan() -> Array:
	var bridge := _bridge0()
	var picks := _loot_walk_picks(_loot_items(), 3)
	if bridge == null or int(bridge.record["tiles"]) < 3 or picks.size() < 3:
		return []
	var tiles := int(bridge.record["tiles"])
	return [bridge, 0, tiles - 1, picks[0], picks[1], picks[2]]


## PBZ-114 (host of the moment): `user` walks into the arena's first portal: this host places it in
## front, marks `go`, waits for the walker's mark `walked`. True when it passed exactly once and this
## host corrected and recovered nothing.
func _genrec_portal(user: String, go: String, walked: String, label: String) -> bool:
	var net := _portals()
	if net == null:
		return false
	var spot := net.frames[0] * Vector3(0.0, 0.05, 3.0)
	var proxy: PlayerCharacter = WorldSync.players.get(user)
	WorldSync.teleport_player(user, spot, float(net.records[0]["yaw"]))
	if not await _step("genrec %s: the follower stands in front of a portal" % label, func() -> bool:
			return (proxy != null and bool(WorldSync._records.get(user, {}).get("has_seq", false)) and proxy.global_position.distance_to(spot) < 0.3
				and proxy.velocity.length() < 0.5), 8): return false
	var corrections := int(WorldSync.stats.corrections)
	var recoveries := int(WorldSync.stats.recoveries)
	_mark(go)
	var result := _portal_result(await _mark_wait(walked, 15))
	var corrected := int(WorldSync.stats.corrections) - corrections
	var recovered := int(WorldSync.stats.recoveries) - recoveries
	_log("genrec %s: the follower passed %d portal(s); %d corrections, %d recoveries" % [label, int(result.hops), corrected, recovered])
	return await _step("genrec %s: the follower passes the portal once; this host accepts every state" % label, func() -> bool:
			return int(result.hops) == 1 and corrected == 0 and recovered == 0, 1)


## PBZ-114 (host of the moment): this player holds the hill alone until it earns two more occupancy
## points, then goes back to `home`.
func _genrec_hold(home: Vector3, label: String) -> bool:
	var mine := Session.local_user_id()
	var zone: Dictionary = ((WorldSync.world as GeneratedArena).objective_record()["zones"] as Array)[0]
	var held := ScoreLedger.stat(mine, ScoreLedger.Stat.OBJECTIVE)
	WorldSync.teleport_player(mine, (zone["center"] as Vector3) + Vector3(0, 0.05, 0), 0.0)
	var ok := await _step("genrec %s: this host holds the hill alone and scores" % label, func() -> bool:
			return ScoreLedger.stat(mine, ScoreLedger.Stat.OBJECTIVE) >= held + 2, 8)
	WorldSync.teleport_player(mine, home, 0.0)
	await get_tree().create_timer(0.4).timeout
	return ok


## PBZ-114 (host of the moment): this player collects loot item `item`, then steps on tile `tile` of
## `bridge` (its trigger recorded) and goes back to `home`.
func _genrec_collect_and_step(bridge: CollapseBridge, tile: int, item: int, home: Vector3, label: String) -> bool:
	var mine := Session.local_user_id()
	var items := _loot_items()
	WorldSync.teleport_player(mine, (items[item]["point"] as Vector3) + Vector3(0, 0.05, 0), 0.0)
	if not await _step("genrec %s: this host collects an item" % label, func() -> bool: return Economy.is_claimed(item), 3): return false
	var key := Collapses.key_of(bridge.index, tile)
	var frame := FeatureKit.collapse_tile(bridge.record, tile)
	WorldSync.teleport_player(mine, frame.origin + frame.basis.y * 0.05, 0.0)
	if not await _step("genrec %s: this host triggers a bridge tile" % label, func() -> bool: return Collapses.triggers.has(key), 5): return false
	WorldSync.teleport_player(mine, home, 0.0)
	await get_tree().create_timer(0.6).timeout
	return true


## PBZ-114 (GEN-14, NET-06; recovery.md "Generated arena state"): a three-player arena with every
## feature (forced on every peer), free for all, through a host transfer and a host crash in one
## round. (A) This host holds the hill, collects an item and triggers a bridge tile; everyone holds
## the same state. (B) It hands the host role to the successor: the successor keeps its world (no
## regeneration) and the same state, every peer keeps the arena and its platforms on the arena
## clock; the follower passes a portal on the new host without correction; the successor holds the
## hill, collects an item, triggers another tile: everyone agrees. (C) The successor collects a last
## item and crashes one frame later: this player takes over with its world and the state before or
## after that last claim (nothing else lost), platforms on the clock; the follower agrees and passes
## a portal without correction; the hill scores on top of the kept points. (D) When round 1 ends this
## player crashes one frame after the next arena begins (the follower still loading it): the
## follower takes over and resumes that same arena (serial and seed), fresh, the previous world
## freed, and round 2 starts.
func _host_genrec() -> bool:
	_clear_marks()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E generated recovery", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var options := MatchOptions.new()
	options.mode = MatchOptions.Mode.FFA
	if MatchSetup.host_set_options(options) != "": return false
	_mark("id_host", Session.local_user_id())
	_write_code()
	var succ := (await _mark_wait("id_client_succ_genrec", 90)).strip_edges()
	var follow := (await _mark_wait("id_client_follow_genrec", 90)).strip_edges()
	if not await _step("three players", func() -> bool: return Session.roster.has(succ) and Session.roster.has(follow), 60): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	if not await _step("genrec: combat on a generated arena with every feature, three players", func() -> bool:
			return (_match_live() and MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.world is GeneratedArena
				and WorldSync.players.size() == 3 and WorldSync.local_player() != null
				and _full_census_ok(_full_census((WorldSync.world as GeneratedArena).definition))), 60): return false
	var world := WorldSync.world as GeneratedArena
	var plan := _genrec_plan()
	if plan.is_empty():
		_log("genrec: seed %d lacks a three-tile step bridge or three walkable items" % MatchArena.test_seed)
		return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var home := me.global_position
	_log("genrec: seed %d, %s; bridge tiles %d, items %s; %s" % [MatchArena.test_seed, str(_full_census(world.definition)),
		int((plan[0] as CollapseBridge).record["tiles"]), str(plan.slice(3)), world.describe()])
	if (await _mark_wait("gr_ready_s", 60)).strip_edges() != "1" or (await _mark_wait("gr_ready_f", 60)).strip_edges() != "1": return false
	# (A) This host's own changes.
	if not await _genrec_hold(home, "(A)"): return false
	if not await _genrec_collect_and_step(plan[0], plan[1], plan[3], home, "(A)"): return false
	var state_a := _genrec_state()
	_log("genrec (A): %s" % state_a)
	_mark("gr_a", state_a)
	if (await _mark_wait("gr_a_s", 20)).strip_edges() != "ok" or (await _mark_wait("gr_a_f", 20)).strip_edges() != "ok": return false
	# (B) Transfer to the successor.
	var world_id := WorldSync.world.get_instance_id()
	var offer := Session.recovery_node.offer_transfer(succ)
	if offer != "":
		_log("offer refused: %s" % offer)
		return false
	if not await _step("genrec (B): a regular player of the successor", func() -> bool: return not Session.is_host and Session.epoch == 1 \
			and Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
			and str(Session.host_entry().get("user_id", "")) == succ, 60): return false
	if not await _step("genrec (B): the same arena and state as a client; platforms on the arena clock", func() -> bool:
			return _genrec_state() == state_a and _platforms_follow_clock(), 15): return false
	_log("genrec (B): world %s as a client" % ("kept" if is_instance_id_valid(world_id) and WorldSync.world.get_instance_id() == world_id else "rebuilt"))
	var state_b := (await _mark_wait("gr_b", 120)).strip_edges()
	if not await _step("genrec (B): the successor's changes here", func() -> bool: return _genrec_state() == state_b, 10):
		_log("genrec (B): here %s" % _genrec_state())
		_mark("gr_b_h", "fail")
		return false
	_mark("gr_b_h", "ok")
	# (C) The successor crashes; this player takes over.
	var c_before := (await _mark_wait("gr_c_before", 90)).strip_edges()
	world_id = WorldSync.world.get_instance_id()
	if not await _step("genrec (C): took over after the successor was lost", func() -> bool: return Session.is_host and Session.epoch == 2 \
			and not Session.recovery.is_active(), 120): return false
	_log("successor rule: %s" % Session.recovery_node.last_choice)
	var c_after := (await _mark_wait("gr_c_after", 5)).strip_edges()
	var now_c := _genrec_state()
	var kept := "after" if now_c == c_after else ("before" if now_c == c_before else "neither")
	_log("genrec (C): before the last claim %s; after it %s; now %s (%s); %s; %s" % [c_before, c_after, now_c, kept, Collapses.describe(),
		Economy.describe()])
	if not await _step("genrec (C): the world kept (no regeneration), the state before or after the successor's last claim, platforms on the arena clock", func() -> bool:
			return (is_instance_id_valid(world_id) and WorldSync.world.get_instance_id() == world_id and kept != "neither" and Economy.audit()
				and _platforms_follow_clock() and MatchPhases.phase() == PhaseMachine.Phase.COMBAT), 5): return false
	if not await _step("genrec (C): the follower back on the new host", func() -> bool: return Session.roster.has(follow) \
			and not Session.is_away(follow) and Session.roster[follow].loaded, 40): return false
	_mark("gr_c", now_c)
	if (await _mark_wait("gr_c_f", 30)).strip_edges() != "ok": return false
	if not await _genrec_portal(follow, "gr_portal_go_c", "gr_portal_walked_c", "(C)"): return false
	me = WorldSync.local_player()
	me.input.scripted = true
	var points := ScoreLedger.points(Session.local_user_id())
	if not await _genrec_hold(home, "(C)"): return false
	if not await _step("genrec (C): the hill scores on top of the kept points", func() -> bool:
			return ScoreLedger.points(Session.local_user_id()) >= points + 2, 1): return false
	# (D) This player crashes as the next arena begins.
	var serial := MatchArena.serial
	var seed_1 := int(_gen_identity()[1])
	_mark("gr_d_wait", "%d|%d" % [serial + 1, seed_1 + 1])
	if not await _step("genrec (D): the round ends", func() -> bool: return MatchPhases.phase() != PhaseMachine.Phase.COMBAT, 150): return false
	if not await _step("genrec (D): the next arena begins", func() -> bool: return MatchArena.serial == serial + 1, 30): return false
	_log("genrec (D): arena %d begun (%s); this PC loaded %d; crashing one frame later" % [MatchArena.serial, MatchArena.describe(),
		MatchArena.local_serial])
	_mark("gr_d", "%d|%d" % [MatchArena.serial, seed_1 + 1])
	_log("simulating host crash during the arena load (process kill)")
	# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
	_log("RESULT host_genrec PASS (ends by a deliberate process kill)")
	await get_tree().process_frame
	OS.kill(OS.get_process_id())
	return true


func _client_succ_genrec() -> bool:
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _join_and_ready("id_client_succ_genrec"): return false
	if not await _step("genrec: combat on a generated arena with every feature", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.world is GeneratedArena and WorldSync.players.size() == 3
				and WorldSync.local_player() != null and _full_census_ok(_full_census((WorldSync.world as GeneratedArena).definition))), 60): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var follow := (await _mark_wait("id_client_follow_genrec", 30)).strip_edges()
	_mark("gr_ready_s", "1")
	var state_a := (await _mark_wait("gr_a", 120)).strip_edges()
	var same_a := await _step("genrec (A): the host's state here; platforms on the arena clock", func() -> bool:
			return _genrec_state() == state_a and _platforms_follow_clock(), 10)
	if not same_a:
		_log("genrec (A): here %s" % _genrec_state())
	_mark("gr_a_s", "ok" if same_a else "fail")
	if not same_a: return false
	var world_id := WorldSync.world.get_instance_id()
	if not await _step("genrec (B): became host", func() -> bool: return Session.is_host and Session.epoch == 1 \
			and not Session.recovery.is_active(), 60): return false
	if not await _step("genrec (B): everyone back", func() -> bool: return Session.connected_count() == 3 \
			and Session.roster.values().all(func(e: Dictionary) -> bool: return e.loaded), 40): return false
	if not await _step("genrec (B): the world kept (no regeneration), the same state, platforms on the arena clock", func() -> bool:
			return (is_instance_id_valid(world_id) and WorldSync.world.get_instance_id() == world_id and _genrec_state() == state_a
				and _platforms_follow_clock()), 5):
		_log("genrec (B): here %s" % _genrec_state())
		return false
	if not await _genrec_portal(follow, "gr_portal_go_b", "gr_portal_walked_b", "(B)"): return false
	var plan := _genrec_plan()
	if plan.is_empty(): return false
	me = WorldSync.local_player()
	me.input.scripted = true
	var home := me.global_position
	if not await _genrec_hold(home, "(B)"): return false
	if not await _genrec_collect_and_step(plan[0], plan[2], plan[4], home, "(B)"): return false
	var state_b := _genrec_state()
	_log("genrec (B): %s" % state_b)
	_mark("gr_b", state_b)
	if (await _mark_wait("gr_b_h", 20)).strip_edges() != "ok" or (await _mark_wait("gr_b_f", 20)).strip_edges() != "ok": return false
	await get_tree().create_timer(2.5).timeout  # a session envelope (1 s heartbeat) carries every change so far
	# (C) A last claim, then a crash one frame later.
	var item: int = plan[5]
	var crash := {armed = true}
	Economy.state_changed.connect(func() -> void:
		if crash.armed and Economy.is_claimed(item):
			crash.armed = false
			_mark("gr_c_after", _genrec_state())
			_log("genrec (C): claimed item %d; crashing one frame later" % item)
			_log("simulating new host crash (process kill)")
			# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
			_log("RESULT client_succ_genrec PASS (ends by a deliberate process kill)")
			(func() -> void:
				await get_tree().process_frame
				OS.kill(OS.get_process_id())).call())
	_mark("gr_c_before", _genrec_state())
	WorldSync.teleport_player(Session.local_user_id(), (_loot_items()[item]["point"] as Vector3) + Vector3(0, 0.05, 0), 0.0)
	await get_tree().create_timer(30.0).timeout
	_log("genrec (C): the last item was never claimed")
	return false


func _client_follow_genrec() -> bool:
	if not await _join_and_ready("id_client_follow_genrec"): return false
	if not await _step("genrec: combat on a generated arena with every feature", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.world is GeneratedArena and WorldSync.players.size() == 3
				and WorldSync.local_player() != null and _full_census_ok(_full_census((WorldSync.world as GeneratedArena).definition))), 60): return false
	WorldSync.local_player().input.scripted = true
	var original := (await _mark_wait("id_host", 5)).strip_edges()
	var succ := (await _mark_wait("id_client_succ_genrec", 30)).strip_edges()
	_mark("gr_ready_f", "1")
	var state_a := (await _mark_wait("gr_a", 120)).strip_edges()
	var same_a := await _step("genrec (A): the host's state here; platforms on the arena clock", func() -> bool:
			return _genrec_state() == state_a and _platforms_follow_clock(), 10)
	if not same_a:
		_log("genrec (A): here %s" % _genrec_state())
	_mark("gr_a_f", "ok" if same_a else "fail")
	if not same_a: return false
	var world_id := WorldSync.world.get_instance_id()
	if not await _step("genrec (B): following the successor", func() -> bool: return Session.epoch == 1 \
			and str(Session.host_entry().get("user_id", "")) == succ and not Session.recovery.is_active() and Session.link_up(), 60): return false
	if not await _step("genrec (B): the same arena and state after the transfer; platforms on the arena clock", func() -> bool:
			return _genrec_state() == state_a and _platforms_follow_clock(), 15):
		_log("genrec (B): here %s" % _genrec_state())
		return false
	_log("genrec (B): world %s after the transfer" % ("kept" if is_instance_id_valid(world_id) and WorldSync.world.get_instance_id() == world_id else "rebuilt"))
	if (await _mark_wait("gr_portal_go_b", 60)) == "null": return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	_mark("gr_portal_walked_b", await _portal_walk(me))
	var state_b := (await _mark_wait("gr_b", 120)).strip_edges()
	var same_b := await _step("genrec (B): the successor's changes here", func() -> bool: return _genrec_state() == state_b, 10)
	if not same_b:
		_log("genrec (B): here %s" % _genrec_state())
	_mark("gr_b_f", "ok" if same_b else "fail")
	if not same_b: return false
	world_id = WorldSync.world.get_instance_id()
	if not await _step("genrec (C): with the original host after the crash", func() -> bool: return Session.epoch == 2 \
			and str(Session.host_entry().get("user_id", "")) == original and not Session.recovery.is_active() and Session.link_up(), 120): return false
	var state_c := (await _mark_wait("gr_c", 60)).strip_edges()
	var same_c := await _step("genrec (C): the new host's state here; platforms on the arena clock", func() -> bool:
			return _genrec_state() == state_c and _platforms_follow_clock(), 15)
	if not same_c:
		_log("genrec (C): here %s" % _genrec_state())
	_log("genrec (C): world %s after the migration" % ("kept" if is_instance_id_valid(world_id) and WorldSync.world.get_instance_id() == world_id else "rebuilt"))
	_mark("gr_c_f", "ok" if same_c else "fail")
	if not same_c: return false
	if (await _mark_wait("gr_portal_go_c", 60)) == "null": return false
	me = WorldSync.local_player()
	me.input.scripted = true
	_mark("gr_portal_walked_c", await _portal_walk(me))
	# (D) The original host crashes as the next arena begins; this player takes over during the load.
	world_id = WorldSync.world.get_instance_id()
	var probe := _gen_probe_points()
	var d := (await _mark_wait("gr_d", 240)).strip_edges().split("|")
	if d.size() != 2: return false
	_log("genrec (D): the original host crashed at the start of arena %s; here arena %d, loaded %d" % [d[0], MatchArena.serial, MatchArena.local_serial])
	if not await _step("genrec (D): took over during the arena load", func() -> bool: return Session.is_host and Session.epoch == 3 \
			and not Session.recovery.is_active(), 120): return false
	if not await _step("genrec (D): the same arena resumed (serial and seed) and played", func() -> bool:
			return (MatchArena.serial == int(d[0]) and MatchArena.local_serial == int(d[0]) and MatchPhases.phase() == PhaseMachine.Phase.COMBAT
				and WorldSync.world is GeneratedArena and int(_gen_identity()[1]) == int(d[1]) and WorldSync.local_player() != null), 90):
		_log("genrec (D): %s; phase %s; %s" % [MatchArena.describe(), MatchPhases.machine.describe(Session.host_msec()), str(_gen_identity())])
		return false
	await get_tree().physics_frame
	await get_tree().physics_frame
	var stale := _stale_hits(probe)
	_log("genrec (D): arena %d, seed %d, stale hits %d; %s; %s" % [MatchArena.serial, int(_gen_identity()[1]), stale, MatchArena.describe(),
		Collapses.describe()])
	if not await _step("genrec (D): the previous world freed, no stale collision; bridges, hill and loot fresh", func() -> bool:
			return (not is_instance_id_valid(world_id) and stale == 0 and Collapses.arena == MatchArena.serial and Collapses.triggers.is_empty()
				and Objectives.arena == MatchArena.serial and Economy.loot_arena == MatchArena.serial and _no_claims()), 5): return false
	await get_tree().create_timer(0.5).timeout
	if Session.end_session() != "": return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


# --- PBZ-113: wallets, purchases, team state and scoring ledgers through a reconnection, a host
# transfer and a host migration during the shop (NET-03, ECO-11) ----------------------------------------
# Group host_shoprec (H, dev1), client_succ_shoprec (S, dev2), client_follow_shoprec (F, dev3), team play
# with shared income on the graybox arena, `--reservation-sec=30`. H and F start as teammates, S
# opposes them. Round 1 (15 s): every player scores, then F switches to S's team and scores again,
# so both teams' rows hold points of F. The shop (90 s) follows the settlement; F gets a test credit.
#   (A) NET-03: F declares itself ready and drops its connection; back, every peer shows the same
#       wallets, levels, teams, cycle score rows, team wins and ready set as before;
#   (B) F buys a marker tier from H; H hands the host role to S: S holds exactly H's state, F buys the
#       next tier from S once;
#   (C) F buys Move Speed and S crashes one frame after accepting it: H takes over holding either the
#       state before that purchase or the state after it, never money without the upgrade or the
#       reverse (Economy.audit holds); F buys Move Speed again: charged once more for the next level.
#       Then H ends the shop by declaring itself ready (the reserved successor never holds it) and
#       the next round scores on top of the kept cycle rows.

const SHOPREC_TIMINGS := {overview = 0.0, countdown = 0.0, round = 15.0, results = 1.0, shop = 90.0, maps = 3, respawn = 0.0,
	protection = 0.0}
## F's test credit in the shop, enough for every purchase of the scenario.
const SHOPREC_CREDIT := 5000


## PBZ-113: every player's wallet, team, round and cycle points, cycle deaths, marker tier, Move Speed
## and Jump Height levels and ready flag, then both teams' round and cycle points and map wins, as this
## peer sees them.
func _shoprec_state() -> String:
	var users: Array = Session.roster.keys()
	users.sort()
	var parts := PackedStringArray()
	for user: String in users:
		parts.append("%s:m%d:t%d:p%d/%d:d%d:mt%d:ms%d:jh%d:r%d" % [user, Economy.money(user), Groups.team_of(user), ScoreLedger.points(user),
			ScoreLedger.points(user, true), ScoreLedger.stat(user, ScoreLedger.Stat.DEATHS, true),
			Builds.level_of(user, BalanceIds.Upgrade.MARKER_TIER), Builds.level_of(user, BalanceIds.Upgrade.MOVE_SPEED),
			Builds.level_of(user, BalanceIds.Upgrade.JUMP_HEIGHT), 1 if Shop.ready_users.has(user) else 0])
	for team in 2:
		parts.append("T%d:%d/%d:w%d" % [team, ScoreLedger.team_points(team), ScoreLedger.team_points(team, true), ScoreLedger.team_wins(team)])
	return ";".join(parts)


## PBZ-113 (client): joins, waits until the host placed the teams (a team change unreadies), readies.
func _shoprec_join(id_mark: String, teams_mark := "sr_teams") -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	_mark(id_mark, Session.local_user_id())
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	await _mark_wait(teams_mark, 90)
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return _match_live(), 60): return false
	return await _step("character spawned", func() -> bool: return WorldSync.local_player() != null, 10)


## PBZ-113 (requester): buys the next level of `id` and waits for the host's answer; returns the
## refusal code (-1 without an answer).
func _shoprec_buy(id: int, answers: Array, wait_sec := 5.0) -> int:
	var before := answers.size()
	if Shop.request_purchase(id) != "":
		return -2
	var until := Time.get_ticks_msec() + int(wait_sec * 1000.0)
	while answers.size() == before and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	return int(answers[before][2]) if answers.size() > before else -1


func _host_shoprec() -> bool:
	_clear_marks()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E shop recovery", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var options := MatchOptions.new()
	options.shared_income = true
	if MatchSetup.host_set_options(options) != "": return false
	_mark("id_host", Session.local_user_id())
	_write_code()
	var succ := (await _mark_wait("id_client_succ_shoprec", 90)).strip_edges()
	var follow := (await _mark_wait("id_client_follow_shoprec", 90)).strip_edges()
	if not await _step("three players", func() -> bool: return Session.roster.has(succ) and Session.roster.has(follow), 60): return false
	var mine := Session.local_user_id()
	var team_a := Groups.team_of(mine)
	var team_b := 1 - team_a
	var placed := [Groups.assign_team(follow, team_a), Groups.assign_team(succ, team_b)]
	if not await _step("shoprec: the follower on this host's team, the successor opposite", func() -> bool:
			return Groups.team_of(follow) == team_a and Groups.team_of(succ) == team_b, 10):
		_log("team assignment: %s" % str(placed))
		return false
	_mark("sr_teams")
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	if not await _step("match active", func() -> bool: return _match_live() and WorldSync.players.size() == 3, 40): return false

	# Round 1: everyone scores, the follower switches to the successor's team and scores again.
	var scored := _inject_points(mine, 6) and _inject_points(succ, 5) and _inject_points(follow, 3)
	await get_tree().create_timer(float(Groups.MATCH_SWITCH_INTERVAL_MS) / 1000.0 + 0.3).timeout
	var switched := Groups.assign_team(follow, team_b)
	scored = _inject_points(follow, 2) and scored
	if not await _step("shoprec: round 1 scored; the follower switched; its earlier points stay with this host's team", func() -> bool:
			return (scored and switched == "" and Groups.team_of(follow) == team_b and ScoreLedger.team_points(team_a) == 9
				and ScoreLedger.team_points(team_b) == 7 and ScoreLedger.points(follow) == 5), 3): return false
	if not await _step("shoprec: the shop after round 1", func() -> bool: return MatchPhases.phase() == PhaseMachine.Phase.SHOP, 40): return false
	if not Economy.host_credit(follow, SHOPREC_CREDIT): return false
	await get_tree().create_timer(0.5).timeout
	_log("shoprec: shop open; %s; %s" % [Economy.describe(), ScoreLedger.describe()])
	_mark("sr_shop", _shoprec_state())

	# (A) NET-03: the follower readies, drops its connection and comes back.
	await _mark_wait("sr_a_ready", 30)
	if not await _step("shoprec (A): the follower's ready reached the host", func() -> bool: return Shop.ready_users.has(follow), 5): return false
	var before_a := _shoprec_state()
	var seen := {away = false}
	Session.roster_changed.connect(func() -> void:
		if Session.is_away(follow) and Session.reservation_left(follow) > 0.0:
			seen.away = true)
	_mark("sr_a_drop", before_a)
	if not await _step("shoprec (A): the follower's place reserved", func() -> bool: return seen.away, 20): return false
	if not await _step("shoprec (A): the follower back and synchronized", func() -> bool: return Session.roster.has(follow) \
			and not Session.is_away(follow) and Session.roster[follow].loaded, 40): return false
	var back_a := (await _mark_wait("sr_a_back", 30)).strip_edges()
	_log("shoprec (A): before %s; after %s; the follower sees %s" % [before_a, _shoprec_state(), back_a])
	if not await _step("shoprec (A): wallets, levels, teams, score rows and the ready set kept through the reconnection; the same on the follower", func() -> bool:
			return _shoprec_state() == before_a and back_a == before_a and MatchPhases.phase() == PhaseMachine.Phase.SHOP, 3): return false

	# (B) A purchase on this host, then the host role moves to the successor.
	var price_mt0 := Balance.active().next_price(BalanceIds.Upgrade.MARKER_TIER, 0)
	var money_f := Economy.money(follow)
	_mark("sr_b_buy")
	if (await _mark_wait("sr_b_bought", 20)).strip_edges() != str(BalanceIds.Refusal.OK): return false
	if not await _step("shoprec (B): the follower's marker tier bought once", func() -> bool:
			return Builds.level_of(follow, BalanceIds.Upgrade.MARKER_TIER) == 1 and Economy.money(follow) == money_f - price_mt0 and Economy.audit(), 3): return false
	await get_tree().create_timer(0.3).timeout
	var before_b := _shoprec_state()
	_mark("sr_b", before_b)
	var offer := Session.recovery_node.offer_transfer(succ)
	if offer != "":
		_log("offer refused: %s" % offer)
		return false
	if not await _step("shoprec (B): a regular player of the successor", func() -> bool: return not Session.is_host and Session.epoch == 1 \
			and Session.state == Session.State.ACTIVE and not Session.recovery.is_active() and Session.link_up() \
			and str(Session.host_entry().get("user_id", "")) == succ, 60): return false

	# (C) The successor crashes one frame after accepting two purchases; this player takes over.
	var c_before := (await _mark_wait("sr_c_buy", 90)).strip_edges()
	if not await _step("shoprec (C): took over after the successor was lost", func() -> bool: return Session.is_host and Session.epoch == 2 \
			and not Session.recovery.is_active(), 120): return false
	_log("successor rule: %s" % Session.recovery_node.last_choice)
	var c_after := (await _mark_wait("sr_c_after", 5)).strip_edges()
	var now_c := _shoprec_state()
	var completed := "after" if now_c == c_after else ("before" if now_c == c_before else "neither")
	_log("shoprec (C): before the purchase %s; after it %s; now %s (%s); %s" % [c_before, c_after, now_c, completed, Economy.describe()])
	if not await _step("shoprec (C): the state of the crashed host before or after its last purchases, never money without the upgrade or the reverse", func() -> bool:
			return completed != "neither" and Economy.audit() and MatchPhases.phase() == PhaseMachine.Phase.SHOP, 3): return false
	if not await _step("shoprec (C): the follower back on the new host", func() -> bool: return Session.roster.has(follow) \
			and not Session.is_away(follow) and Session.roster[follow].loaded, 40): return false
	var level_ms := Builds.level_of(follow, BalanceIds.Upgrade.MOVE_SPEED)
	var price_ms := Balance.active().next_price(BalanceIds.Upgrade.MOVE_SPEED, level_ms)
	money_f = Economy.money(follow)
	_mark("sr_c_rebuy", "%d" % level_ms)
	if (await _mark_wait("sr_c_rebought", 20)).strip_edges() != str(BalanceIds.Refusal.OK): return false
	if not await _step("shoprec (C): the follower buys Move Speed's next level from the new host, charged once", func() -> bool:
			return Builds.level_of(follow, BalanceIds.Upgrade.MOVE_SPEED) == level_ms + 1 and Economy.money(follow) == money_f - price_ms and Economy.audit(), 3): return false
	var cycle := [ScoreLedger.points(mine, true), ScoreLedger.team_points(team_a, true), ScoreLedger.team_wins(team_a) + ScoreLedger.team_wins(team_b)]
	var ready_sent := Shop.request_ready_state(true)
	if not await _step("shoprec (C): this host's ready ends the shop (the reserved successor never holds it); round 2", func() -> bool:
			return ready_sent == "" and MatchPhases.phase() == PhaseMachine.Phase.COMBAT and GameState.ids.round_in_cycle == 1, 15): return false
	var round2 := _inject_points(mine, 1)
	if not await _step("shoprec (C): round 2 scores on top of the kept cycle rows", func() -> bool:
			return (round2 and ScoreLedger.points(mine) == 1 and ScoreLedger.points(mine, true) == int(cycle[0]) + 1
				and ScoreLedger.team_points(team_a, true) == int(cycle[1]) + 1 and int(cycle[2]) == 1), 3): return false
	_log("shoprec: round 2 %s" % ScoreLedger.describe())
	_mark("sr_end")
	await get_tree().create_timer(0.5).timeout
	if Session.end_session() != "": return false
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client_succ_shoprec() -> bool:
	Session.recovery_node.transfer_offered.connect(func(_n: String, _s: float) -> void: Session.recovery_node.answer_transfer(true))
	if not await _shoprec_join("id_client_succ_shoprec"): return false
	var follow := (await _mark_wait("id_client_follow_shoprec", 30)).strip_edges()
	var b := (await _mark_wait("sr_b", 150)).strip_edges()
	if not await _step("shoprec (B): became host in the shop", func() -> bool: return Session.is_host and Session.epoch == 1 \
			and not Session.recovery.is_active(), 60): return false
	if not await _step("shoprec (B): everyone back", func() -> bool: return Session.connected_count() == 3 \
			and Session.roster.values().all(func(e: Dictionary) -> bool: return e.loaded), 40): return false
	_log("shoprec (B): marked %s; here %s" % [b, _shoprec_state()])
	if not await _step("shoprec (B): wallets, levels, teams, score rows and the ready set carried over by the transfer", func() -> bool:
			return _shoprec_state() == b and Economy.audit() and MatchPhases.phase() == PhaseMachine.Phase.SHOP, 3): return false
	var price := Balance.active().next_price(BalanceIds.Upgrade.MARKER_TIER, 1)
	var money := Economy.money(follow)
	_mark("sr_b_buy2")
	if (await _mark_wait("sr_b_bought2", 20)).strip_edges() != str(BalanceIds.Refusal.OK): return false
	if not await _step("shoprec (B): the follower's next tier bought once from the new host", func() -> bool:
			return Builds.level_of(follow, BalanceIds.Upgrade.MARKER_TIER) == 2 and Economy.money(follow) == money - price and Economy.audit(), 3): return false
	await get_tree().create_timer(2.5).timeout  # a session envelope (1 s heartbeat) carries the purchase
	var crash := {armed = true}
	Builds.changed.connect(func(user: String) -> void:
		if crash.armed and user == follow and Builds.level_of(follow, BalanceIds.Upgrade.MOVE_SPEED) == 1:
			crash.armed = false
			_mark("sr_c_after", _shoprec_state())
			_log("shoprec (C): accepted the follower's Jump Height (level %d) and Move Speed (%s); crashing one frame later" % [
				Builds.level_of(follow, BalanceIds.Upgrade.JUMP_HEIGHT), Economy.describe()])
			_log("simulating new host crash (process kill)")
			# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
			_log("RESULT client_succ_shoprec PASS (ends by a deliberate process kill)")
			(func() -> void:
				await get_tree().process_frame
				OS.kill(OS.get_process_id())).call())
	_mark("sr_c_buy", _shoprec_state())
	await get_tree().create_timer(30.0).timeout
	_log("shoprec (C): the follower's purchase never arrived")
	return false


func _client_follow_shoprec() -> bool:
	if not await _shoprec_join("id_client_follow_shoprec"): return false
	var original := (await _mark_wait("id_host", 5)).strip_edges()
	var succ := (await _mark_wait("id_client_succ_shoprec", 5)).strip_edges()
	var answers: Array = []
	Shop.purchase_result.connect(func(id: int, from_level: int, code: int) -> void: answers.append([id, from_level, code]))
	var shop := (await _mark_wait("sr_shop", 60)).strip_edges()
	if not await _step("shoprec: the shop and the host's state here", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.SHOP and _shoprec_state() == shop, 5): return false
	# (A) Ready, then a dropped connection.
	if Shop.request_ready_state(true) != "": return false
	if not await _step("shoprec (A): ready", func() -> bool: return Shop.is_ready(), 5): return false
	_mark("sr_a_ready")
	var before_a := (await _mark_wait("sr_a_drop", 20)).strip_edges()
	Session.recovery_node.dev_interrupt()
	if not await _step("shoprec (A): recovering", func() -> bool: return Session.recovery.is_active(), 5): return false
	if not await _step("shoprec (A): reconnected and synchronized", func() -> bool: return not Session.recovery.is_active() \
			and Session.state == Session.State.ACTIVE and Session.link_up() and WorldSync.local_player() != null, 40): return false
	if not await _step("shoprec (A): the host's state again, still ready", func() -> bool: return _shoprec_state() == before_a and Shop.is_ready(), 5): return false
	_mark("sr_a_back", _shoprec_state())
	# (B) A purchase from each host.
	await _mark_wait("sr_b_buy", 30)
	_mark("sr_b_bought", str(await _shoprec_buy(BalanceIds.Upgrade.MARKER_TIER, answers)))
	if not await _step("shoprec (B): following the successor", func() -> bool: return Session.epoch == 1 \
			and str(Session.host_entry().get("user_id", "")) == succ and not Session.recovery.is_active() and Session.link_up(), 60): return false
	await _mark_wait("sr_b_buy2", 30)
	_mark("sr_b_bought2", str(await _shoprec_buy(BalanceIds.Upgrade.MARKER_TIER, answers)))
	# (C) Two purchases in one frame, which the successor accepts as it crashes (its last snapshot
	# older than both), then the same upgrade from the new host.
	await _mark_wait("sr_c_buy", 30)
	if Shop.request_purchase(BalanceIds.Upgrade.JUMP_HEIGHT) != "": return false
	var crash_answer := await _shoprec_buy(BalanceIds.Upgrade.MOVE_SPEED, answers, 3.0)
	_log("shoprec (C): the crashing host's answer: %d" % crash_answer)
	if not await _step("shoprec (C): with the original host after the crash", func() -> bool: return Session.epoch == 2 \
			and str(Session.host_entry().get("user_id", "")) == original and not Session.recovery.is_active() and Session.link_up(), 120): return false
	var level := int((await _mark_wait("sr_c_rebuy", 30)).strip_edges())
	if not await _step("shoprec (C): the new host's level of Move Speed here", func() -> bool:
			return Builds.level_of(Session.local_user_id(), BalanceIds.Upgrade.MOVE_SPEED) == level, 5): return false
	_mark("sr_c_rebought", str(await _shoprec_buy(BalanceIds.Upgrade.MOVE_SPEED, answers)))
	_log("shoprec: purchase answers %s; %s" % [str(answers), Economy.describe()])
	await _mark_wait("sr_end", 60)
	if not await _step("session ended by the host (no migration)", func() -> bool: return Session.state == Session.State.FAILED \
			and Session.last_error.contains("ended"), 60): return false
	Session.acknowledge_failure()
	return true


# --- PBZ-111: the full generated arena lifecycle across two peers (GEN-14, GEN-15) --------------------

## PBZ-111 phase timings: two rounds; the first long enough for its steps and a reconnection.
const FULL_TIMINGS := {overview = 0.0, countdown = 0.0, round = 75.0, results = 1.0, shop = 1.0, maps = 2, arena = 45.0,
	respawn = 1.0, protection = 0.0}


## PBZ-111: what definition `def` holds: lava pools, pads, moving platforms, step bridges, portals,
## objective zones and loot items on walking or baseline ground.
static func _full_census(def: Dictionary) -> Dictionary:
	var features: Array = def.get("features", [])
	var items: Array = (def.get("loot", LootKit.none()) as Dictionary)["items"]
	return {lava = (def.get("hazards", []) as Array).size(), pads = FeatureKit.of_kind(features, "pad").size(),
		platforms = FeatureKit.of_kind(features, "platform").size(),
		bridges = FeatureKit.of_kind(features, "collapse").filter(func(f: Dictionary) -> bool: return str(f["trigger"]) == "step").size(),
		portals = FeatureKit.of_kind(features, "portal").size(),
		zones = ((def.get("objectives", ObjectiveKit.none()) as Dictionary)["zones"] as Array).size(),
		loot = items.filter(func(i: Dictionary) -> bool: return str(i["tag"]) in ["walk", "baseline"]).size()}


## PBZ-111: true when `census` has at least one of everything.
static func _full_census_ok(census: Dictionary) -> bool:
	return census.values().all(func(n: int) -> bool: return n >= 1)


## PBZ-111: the first developer seed from GEN_SEED whose two-player arena at gravity ×1 (every
## feature forced on both peers) holds every kind of feature, and whose next arena generates: the
## same on every peer.
static func _full_seed() -> int:
	for s in 40:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s, 2))
		if (result.ok() and is_equal_approx(float(result.definition["gravity"]), 1.0) and _full_census_ok(_full_census(result.definition))
				and ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s + 1, 2)).ok()):
			return GEN_SEED + s
	return GEN_SEED


## PBZ-111: true when this peer's moving platforms stand where the arena clock puts them (within
## one physics frame of motion).
func _platforms_follow_clock() -> bool:
	var world := WorldSync.world as GeneratedArena
	if world == null or world.moving_platforms().is_empty():
		return false
	var t := MatchPhases.arena_ms() / 1000.0
	for platform in world.moving_platforms():
		var slack := FeatureKit.platform_peak_speed(platform.record) * 0.1 + 0.05
		if platform.global_position.distance_to(FeatureKit.platform_top(platform.record, t)) > slack:
			return false
	return true


## PBZ-111 (GEN-14, GEN-15; generation.md "Full arena lifecycle"): one generated arena with every
## feature (lava, a launch pad, a moving platform, a breaking bridge, portals, a hill, loot), forced
## on both peers, through a combat round, a reconnection and a round change. Round 1: (A) the host
## holds the hill alone and scores occupancy; (B) it collects an item; (C) the client dies in the
## lava (uncredited) and respawns; (D) the host steps on a bridge tile (the trigger kept 60 s);
## (E) the client's connection drops and comes back: the same arena (seed and signature, no other
## arena), the trigger at the same arena time, the claim, the scores and the death, its platforms
## where the arena clock puts them. Round 2: the previous world freed with no stale collision, the
## new arena's bridges, hill and loot fresh, the cycle's points kept. Back in the lobby: the world
## freed, no stale collision, no trigger left.
func _host_full_gen() -> bool:
	MatchArena.test_seed = _full_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("full: combat on a generated arena with every feature", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.world is GeneratedArena and WorldSync.players.size() == 2
				and WorldSync.local_player() != null and _full_census_ok(_full_census((WorldSync.world as GeneratedArena).definition))), 45): return false
	var world := WorldSync.world as GeneratedArena
	var census := _full_census(world.definition)
	var mine := Session.local_user_id()
	var client := _other_user()
	var me := WorldSync.local_player()
	me.input.scripted = true
	var home := me.global_position
	_log("full: seed %d, %s; %s" % [MatchArena.test_seed, str(census), world.describe()])
	if (await _mark_wait("fg_ready", 30)).strip_edges() != "1": return false
	var ok := true
	# (A) The host holds the hill alone.
	var zone: Dictionary = (world.objective_record()["zones"] as Array)[0]
	WorldSync.teleport_player(mine, (zone["center"] as Vector3) + Vector3(0, 0.05, 0), 0.0)
	ok = await _step("full (A): the host holds the hill alone and scores", func() -> bool:
			return ScoreLedger.stat(mine, ScoreLedger.Stat.OBJECTIVE) >= 2, 8) and ok
	# (B) Loot.
	var items := _loot_items()
	var picks := _loot_walk_picks(items, 1)
	if picks.is_empty():
		return false
	WorldSync.teleport_player(mine, (items[picks[0]]["point"] as Vector3) + Vector3(0, 0.05, 0), 0.0)
	ok = await _step("full (B): the host collects an item", func() -> bool: return Economy.is_claimed(picks[0]), 3) and ok
	# (C) The client dies in the lava (uncredited) and respawns.
	var pool: Dictionary = world.hazards[0]
	var client_deaths := ScoreLedger.stat(client, ScoreLedger.Stat.DEATHS)
	WorldSync.teleport_player(client, (pool["center"] as Vector3) + Vector3(0, 0.1, 0), 0.0)
	ok = await _step("full (C): the client dies in the lava", func() -> bool:
			return ScoreLedger.stat(client, ScoreLedger.Stat.DEATHS) == client_deaths + 1, 5) and ok
	ok = await _step("full (C): the client respawns", func() -> bool: return Respawns.alive(client) and not Respawns.is_respawning(client), 10) and ok
	# (D) A bridge tile.
	var bridge := _bridge0()
	var k := int(bridge.record["tiles"]) / 2
	var key := Collapses.key_of(bridge.index, k)
	var tile := FeatureKit.collapse_tile(bridge.record, k)
	WorldSync.teleport_player(mine, tile.origin + tile.basis.y * 0.05, 0.0)
	ok = await _step("full (D): the host triggers a bridge tile", func() -> bool: return Collapses.triggers.has(key), 5) and ok
	WorldSync.teleport_player(mine, home, 0.0)  # off the bridge before the tile gives way
	var trigger_ms := int(Collapses.triggers.get(key, -1))
	await get_tree().create_timer(0.5).timeout
	var points := ScoreLedger.points(mine)
	var held := ScoreLedger.stat(mine, ScoreLedger.Stat.OBJECTIVE)
	var deaths := ScoreLedger.stat(client, ScoreLedger.Stat.DEATHS)
	var identity := _gen_identity()
	_log("full: hill %d points (%d occupancy), item %d, client deaths %d, trigger %d at %d ms; %s" % [points, held, picks[0], deaths, key, trigger_ms,
		Collapses.describe()])
	# (E) The client's connection drops and comes back.
	var away_seen: Array = []
	Session.roster_changed.connect(func() -> void:
		if Session.is_away(client) and away_seen.is_empty():
			away_seen.append(true))
	_mark("fg_state", "%d|%s|%d|%d|%d|%d|%d|%d" % [int(identity[1]), str(identity[2]), key, trigger_ms, picks[0], points, held, deaths])
	ok = await _step("full (E): the client dropped", func() -> bool: return not away_seen.is_empty(), 40) and ok
	ok = await _step("full (E): the client back and synchronized", func() -> bool:
			return Session.roster.has(client) and not Session.is_away(client) and Session.roster[client].loaded, 60) and ok
	ok = ((await _mark_wait("fg_back", 60)).strip_edges() == "ok") and ok
	# Round 2: the previous arena freed, the new one fresh.
	var serial := MatchArena.serial
	var old := WorldSync.world.get_instance_id()
	var probe := _gen_probe_points()
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	ok = await _step("full: the round ends", func() -> bool: return MatchPhases.phase() != PhaseMachine.Phase.COMBAT, 90) and ok
	if not await _step("full: the next arena is played", func() -> bool:
			return (MatchArena.serial == serial + 1 and MatchArena.local_serial == serial + 1 and MatchPhases.phase() == PhaseMachine.Phase.COMBAT
				and WorldSync.world is GeneratedArena and WorldSync.local_player() != null), 45): return false
	await get_tree().physics_frame
	await get_tree().physics_frame
	var stale := _stale_hits(probe)
	var orphans2 := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_log("full: round 2 arena %d (seed %d); stale hits %d; orphan nodes %d -> %d; %s" % [MatchArena.serial, int(_gen_identity()[1]), stale, orphans,
		orphans2, Collapses.describe()])
	ok = await _step("full (F): the previous world freed, no stale collision, no more orphan nodes; the new arena's bridges, hill and loot fresh; the cycle's points kept", func() -> bool:
			return (not is_instance_id_valid(old) and stale == 0 and orphans2 <= orphans and Collapses.arena == MatchArena.serial and Collapses.triggers.is_empty()
				and Objectives.arena == MatchArena.serial and ScoreLedger.points(mine) == 0 and ScoreLedger.points(mine, true) >= points
				and Economy.loot_arena == MatchArena.serial and _no_claims() and _loot_shown_count() == _loot_items().size()), 5) and ok
	_mark("fg_round2", "%d|%d|%d" % [MatchArena.serial, int(_gen_identity()[1]), points])
	ok = ((await _mark_wait("fg_round2_seen", 30)).strip_edges() == "ok") and ok
	# Back in the lobby.
	var old2 := WorldSync.world.get_instance_id()
	var probe2 := _gen_probe_points()
	Session.return_to_lobby()
	ok = await _step("full (G): back in the lobby, the world freed, no stale collision, no more orphan nodes, no bridge trigger", func() -> bool:
			return (Session.state == Session.State.LOBBY and WorldSync.world == null and not is_instance_id_valid(old2) and _stale_hits(probe2) == 0
				and int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) <= orphans2 and Collapses.triggers.is_empty()), 10) and ok
	_log("full: in the lobby: %d nodes, %d orphan nodes" % [get_tree().get_node_count(), int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))])
	ok = ((await _mark_wait("fg_lobby", 30)).strip_edges() == "back") and ok
	return ok


func _client_full_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("full: combat on a generated arena with every feature", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.world is GeneratedArena and WorldSync.players.size() == 2
				and WorldSync.local_player() != null and _full_census_ok(_full_census((WorldSync.world as GeneratedArena).definition))), 60): return false
	WorldSync.local_player().input.scripted = true
	var mine := Session.local_user_id()
	var host := _other_user()
	_mark("fg_ready")
	var st := (await _mark_wait("fg_state", 90)).strip_edges().split("|")
	if st.size() != 8: return false
	var seed_value := int(st[0])
	var signature := st[1]
	var key := int(st[2])
	var trigger_ms := int(st[3])
	var item := int(st[4])
	var points := int(st[5])
	var held := int(st[6])
	var deaths := int(st[7])
	var state_ok := func() -> bool:
		var identity := _gen_identity()
		return (int(identity[1]) == seed_value and str(identity[2]) == signature and int(Collapses.triggers.get(key, -1)) == trigger_ms
			and Economy.is_claimed(item) and not _loot_shown(item) and ScoreLedger.points(host) == points
			and ScoreLedger.stat(host, ScoreLedger.Stat.OBJECTIVE) == held and ScoreLedger.stat(mine, ScoreLedger.Stat.DEATHS) == deaths
			and Objectives.arena == MatchArena.serial and _platforms_follow_clock())
	var ok := await _step("full: live, the same arena and state as the host", state_ok, 5)
	var world := WorldSync.world.get_instance_id()
	Session.recovery_node.dev_interrupt()
	if not await _step("full (E): recovering", func() -> bool: return Session.recovery.is_active(), 5): return false
	if not await _step("full (E): reconnected", func() -> bool:
			return (not Session.recovery.is_active() and Session.state == Session.State.ACTIVE and Session.link_up()
				and WorldSync.local_player() != null and WorldSync.world is GeneratedArena), 60): return false
	ok = await _step("full (E): after the reconnection the same arena (seed, signature), trigger, claim, scores and death; platforms on the arena clock", state_ok, 15) and ok
	_log("full (E): world %s after the reconnection; %s; %s" % ["kept" if is_instance_id_valid(world) and WorldSync.world.get_instance_id() == world else "rebuilt",
		Collapses.describe(), LootPickups.describe()])
	_mark("fg_back", "ok" if ok else "fail")
	var r2 := (await _mark_wait("fg_round2", 150)).strip_edges().split("|")
	if r2.size() != 3: return false
	var old := world if is_instance_id_valid(world) else 0
	ok = await _step("full (F): the next arena with its seed; bridges, hill and loot fresh; the cycle's points kept", func() -> bool:
			return (MatchArena.local_serial == int(r2[0]) and int(_gen_identity()[1]) == int(r2[1]) and Collapses.triggers.is_empty()
				and Objectives.arena == MatchArena.serial and Economy.loot_arena == MatchArena.serial and _no_claims()
				and _loot_shown_count() == _loot_items().size() and ScoreLedger.points(host, true) >= int(r2[2])
				and (old == 0 or not is_instance_id_valid(old))), 20) and ok
	_mark("fg_round2_seen", "ok" if ok else "fail")
	if not await _step("full: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	ok = await _step("full (G): no bridge trigger left", func() -> bool: return Collapses.triggers.is_empty(), 5) and ok
	_mark("fg_lobby", "back")
	return ok


# --- PBZ-110: once-per-round loot and once-only rewards across two peers (ECO-07, GEN-11) ----------

## PBZ-110 phase timings: two rounds long enough for their steps (the first spans a reconnection),
## short results and shop.
const LOOT_ROUND_TIMINGS := {overview = 0.0, countdown = 0.0, round = 90.0, results = 1.0, shop = 1.0, maps = 2, arena = 30.0,
	respawn = 1.0, protection = 0.0}


## PBZ-110: lobby options with shared team income on (team mode, the default).
static func _shared_options() -> MatchOptions:
	var options := MatchOptions.new()
	options.shared_income = true
	return options


## PBZ-110: the first `count` items of `items` on walking or baseline ground (record order).
static func _loot_walk_picks(items: Array, count: int) -> Array[int]:
	var picks: Array[int] = []
	for i in items.size():
		if str(items[i]["tag"]) in ["walk", "baseline"] and picks.size() < count:
			picks.append(i)
	return picks


## PBZ-110: whether loot item `index` of this peer's arena is shown.
func _loot_shown(index: int) -> bool:
	var holder := WorldSync.world.get_node_or_null("Loot") if WorldSync.world != null else null
	return holder != null and index >= 0 and index < holder.get_child_count() and (holder.get_child(index) as Node3D).visible


## PBZ-110: the loot items this peer shows.
func _loot_shown_count() -> int:
	var shown := 0
	for i in _loot_items().size():
		shown += 1 if _loot_shown(i) else 0
	return shown


## PBZ-110: true when no loot item of the current arena is claimed.
static func _no_claims() -> bool:
	for b in Economy.claimed:
		if b != 0:
			return false
	return true


## PBZ-110: true when the wallets of `users` (worth `before` each) grew by `value` together, divided
## equally (one unit apart at most, BALANCE.md §10.2).
static func _split_ok(before: Array, users: Array, value: int) -> bool:
	var d0 := Economy.money(users[0]) - int(before[0])
	var d1 := Economy.money(users[1]) - int(before[1])
	return d0 + d1 == value and absi(d0 - d1) <= 1 and mini(d0, d1) >= 0


## PBZ-110 (GAME.md §10, §13, BALANCE.md §10.1 and §10.2, ECO-07, GEN-11): loot is collected once
## per round and its money paid once, through a reconnection and across rounds. Host and client on
## one team with shared income, objectives off, on a generated arena with four items on walking
## ground (the next round's arena with one): (A) the host collects the first item: claimed once,
## its value divided between both wallets; (B) the client placed on the second collects it, divided
## again; (C) the client's connection drops: while away it may not collect; it reconnects with the
## same wallet and both items hidden; (D) placed on the third it collects it once (one notice, the
## money once); (E) standing on collected items again pays nothing; (F) after the round's end an
## uncollected item pays nothing; (G) the next round's new arena starts with every item uncollected
## and shown, the previous claims gone, and its first item on walking ground pays once. The
## economy's audit holds throughout.
func _host_loot_round() -> bool:
	MatchArena.test_seed = _loot_seed(4, 1)
	if not await _host_until_active(true, false, _shared_options()): return false
	if not await _step("loot round: combat on a generated arena with loot and shared income", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _loot_items().size() >= 4 and WorldSync.players.size() == 2
				and WorldSync.local_player() != null and Economy.loot_arena == MatchArena.serial and Economy.shared_income()), 40): return false
	var items := _loot_items()
	var picks := _loot_walk_picks(items, 4)
	var mine := Session.local_user_id()
	var client := _other_user()
	var both := [mine, client]
	WorldSync.local_player().input.scripted = true
	var events: Array = []
	LootPickups.collected.connect(func(arena: int, index: int, user: String, value: int) -> void: events.append([arena, index, user, value]))
	var away_eligible: Array = []
	Session.roster_changed.connect(func() -> void:
		if Session.is_away(client) and away_eligible.is_empty():
			away_eligible.append(LootPickups.eligible(client, WorldSync.players.get(client))))
	_log("loot round: seed %d, %d items %s worth %d of %d; picks %s" % [MatchArena.test_seed, items.size(), str(LootKit.counts(WorldSync.world.loot_record())),
		LootKit.total(WorldSync.world.loot_record()), int(WorldSync.world.loot_record()["budget"]), str(picks)])
	if picks.size() < 4:
		return false
	if (await _mark_wait("lr_ready", 30)).strip_edges() != "1": return false
	var value := func(i: int) -> int: return int(items[i]["value"])
	var spot := func(i: int) -> Vector3: return (items[i]["point"] as Vector3) + Vector3(0, 0.05, 0)
	var ok := true
	# (A) The host's pickup, divided with its teammate.
	var before := [Economy.money(mine), Economy.money(client)]
	WorldSync.teleport_player(mine, spot.call(picks[0]), 0.0)
	ok = await _step("loot round (A): the host's pickup claimed once, its value divided between the teammates", func() -> bool:
			return Economy.is_claimed(picks[0]) and events.size() == 1 and _split_ok(before, both, value.call(picks[0])) and Economy.audit(), 3) and ok
	# (B) The client's pickup.
	before = [Economy.money(mine), Economy.money(client)]
	WorldSync.teleport_player(client, spot.call(picks[1]), 0.0)
	ok = await _step("loot round (B): the client's pickup claimed once, divided", func() -> bool:
			return (Economy.is_claimed(picks[1]) and events.size() == 2 and str(events[1][2]) == client and _split_ok(before, both, value.call(picks[1]))
				and Economy.audit()), 3) and ok
	# (C) The client's connection drops and comes back.
	var wallets := [Economy.money(mine), Economy.money(client)]
	_mark("lr_b", "%d;%d;%d" % [picks[0], picks[1], Economy.money(client)])
	ok = await _step("loot round (C): the client dropped; away, it may not collect", func() -> bool:
			return not away_eligible.is_empty() and away_eligible[0] == false, 40) and ok
	ok = await _step("loot round (C): the client back, the wallets and claims unchanged", func() -> bool:
			return (Session.roster.has(client) and not Session.is_away(client) and Session.roster[client].loaded
				and [Economy.money(mine), Economy.money(client)] == wallets and Economy.is_claimed(picks[0]) and Economy.is_claimed(picks[1])
				and events.size() == 2 and Economy.audit()), 60) and ok
	ok = ((await _mark_wait("lr_back", 60)).strip_edges() == "ok") and ok
	# (D) The reconnected client collects once more.
	before = [Economy.money(mine), Economy.money(client)]
	WorldSync.teleport_player(client, spot.call(picks[2]), 0.0)
	ok = await _step("loot round (D): the reconnected client's pickup claimed once, divided", func() -> bool:
			return (Economy.is_claimed(picks[2]) and events.size() == 3 and str(events[2][2]) == client and _split_ok(before, both, value.call(picks[2]))
				and Economy.audit()), 3) and ok
	_mark("lr_c", "%d;%d" % [picks[2], Economy.money(client)])
	ok = ((await _mark_wait("lr_c_seen", 20)).strip_edges() == "ok") and ok
	# (E) Collected items pay nothing again.
	var after := [Economy.money(mine), Economy.money(client)]
	WorldSync.teleport_player(mine, spot.call(picks[0]), 0.0)
	WorldSync.teleport_player(client, spot.call(picks[2]), 0.0)
	await get_tree().create_timer(1.0).timeout
	ok = await _step("loot round (E): standing on collected items pays nothing", func() -> bool:
			return [Economy.money(mine), Economy.money(client)] == after and events.size() == 3 and Economy.audit(), 1) and ok
	# (F) After the round's end nothing is collected.
	var serial := MatchArena.serial
	var claims := int(LootPickups.stats.claims)
	ok = await _step("loot round (F): the round ends", func() -> bool: return MatchPhases.phase() != PhaseMachine.Phase.COMBAT, 100) and ok
	WorldSync.teleport_player(mine, spot.call(picks[3]), 0.0)
	await get_tree().create_timer(0.4).timeout
	_log("loot round (F): phase %s; %s" % [PhaseMachine.Phase.keys()[MatchPhases.phase()], LootPickups.describe()])
	ok = await _step("loot round (F): after the round's end an uncollected item pays nothing", func() -> bool:
			return int(LootPickups.stats.claims) == claims and events.size() == 3 and (MatchArena.serial != serial or not Economy.is_claimed(picks[3])), 1) and ok
	# (G) The next round's arena: fresh loot.
	ok = await _step("loot round (G): the next arena, every item uncollected and shown", func() -> bool:
			return (MatchArena.serial == serial + 1 and MatchArena.local_serial == serial + 1 and MatchPhases.phase() == PhaseMachine.Phase.COMBAT
				and WorldSync.world is GeneratedArena and Economy.loot_arena == MatchArena.serial and _loot_items().size() >= 1 and _no_claims()
				and _loot_shown_count() == _loot_items().size()), 40) and ok
	var items2 := _loot_items()
	var picks2 := _loot_walk_picks(items2, 1)
	if picks2.is_empty():
		return false
	before = [Economy.money(mine), Economy.money(client)]
	WorldSync.teleport_player(mine, (items2[picks2[0]]["point"] as Vector3) + Vector3(0, 0.05, 0), 0.0)
	ok = await _step("loot round (G): the new arena's item claimed once, divided", func() -> bool:
			return (Economy.is_claimed(picks2[0]) and events.size() == 4 and int(events[3][0]) == MatchArena.serial
				and _split_ok(before, both, int(items2[picks2[0]]["value"])) and Economy.audit()), 3) and ok
	_log("loot round: %s; %s" % [LootPickups.describe(), Economy.describe()])
	_mark("lr_round2", "%d;%d" % [MatchArena.serial, picks2[0]])
	ok = ((await _mark_wait("lr_round2_seen", 30)).strip_edges() == "ok") and ok
	Session.return_to_lobby()
	ok = await _step("loot round: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("lr_lobby", 30)).strip_edges() == "back") and ok
	return ok


func _client_loot_round() -> bool:
	if not await _client_until_active(true, false): return false
	if not await _step("loot round: combat on a generated arena with loot and shared income", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _loot_items().size() >= 4 and WorldSync.players.size() == 2
				and WorldSync.local_player() != null and Economy.shared_income()), 40): return false
	WorldSync.local_player().input.scripted = true
	var mine := Session.local_user_id()
	var mine_events: Array = []
	LootPickups.collected.connect(func(_arena: int, index: int, user: String, _value: int) -> void:
		if user == mine:
			mine_events.append(index))
	_mark("lr_ready")
	var b := (await _mark_wait("lr_b", 60)).strip_edges().split(";")
	if b.size() != 3: return false
	var first := int(b[0])
	var second := int(b[1])
	var ok := await _step("loot round (B): the client's own pickup: its notice, its share, both items gone", func() -> bool:
			return mine_events == [second] and Economy.money(mine) == int(b[2]) and not _loot_shown(first) and not _loot_shown(second), 5)
	var wallet := Economy.money(mine)
	Session.recovery_node.dev_interrupt()
	if not await _step("loot round (C): recovering", func() -> bool: return Session.recovery.is_active(), 5): return false
	if not await _step("loot round (C): reconnected", func() -> bool:
			return (not Session.recovery.is_active() and Session.state == Session.State.ACTIVE and Session.link_up()
				and WorldSync.local_player() != null), 60): return false
	ok = await _step("loot round (C): after the reconnection the same wallet, both items hidden, the audit holds", func() -> bool:
			return (Economy.money(mine) == wallet and Economy.is_claimed(first) and Economy.is_claimed(second) and not _loot_shown(first)
				and not _loot_shown(second) and Economy.audit()), 10) and ok
	_log("loot round (C): after the reconnection %s" % LootPickups.describe())
	_mark("lr_back", "ok" if ok else "fail")
	var c := (await _mark_wait("lr_c", 60)).strip_edges().split(";")
	if c.size() != 2: return false
	ok = await _step("loot round (D): one notice for the third item, its share, the item gone", func() -> bool:
			return mine_events == [second, int(c[0])] and Economy.money(mine) == int(c[1]) and not _loot_shown(int(c[0])), 5) and ok
	_mark("lr_c_seen", "ok" if ok else "fail")
	var r2 := (await _mark_wait("lr_round2", 150)).strip_edges().split(";")
	if r2.size() != 2: return false
	ok = await _step("loot round (G): the new arena shows every item but the host's pickup, only its claim set", func() -> bool:
			var k := int(r2[1])
			if MatchArena.local_serial != int(r2[0]) or Economy.loot_arena != int(r2[0]) or _loot_items().is_empty():
				return false
			for i in _loot_items().size():
				if _loot_shown(i) == (i == k) or Economy.is_claimed(i) != (i == k):
					return false
			return Economy.audit(), 10) and ok
	_log("loot round: own pickups %s; %s" % [str(mine_events), LootPickups.describe()])
	_mark("lr_round2_seen", "ok" if ok else "fail")
	if not await _step("loot round: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("lr_lobby", "back")
	return ok


# --- PBZ-109: loot pickups across two peers (GEN-11, ECO-02) -------------------------------------

## The first developer seed from GEN_SEED whose two-player arena at gravity ×1 (objectives forced
## off on both peers) has at least `need` loot items on walking or baseline ground, and (PBZ-110)
## whose next arena (the next seed: the second round) has `next_need`: the same on every peer.
static func _loot_seed(need := 3, next_need := 0) -> int:
	var walkable := func(seed_value: int, gravity_one: bool) -> int:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(seed_value, 2))
		if not result.ok() or (gravity_one and not is_equal_approx(float(result.definition["gravity"]), 1.0)):
			return -1
		var items: Array = (result.definition.get("loot", LootKit.none()) as Dictionary)["items"]
		return items.filter(func(i: Dictionary) -> bool: return str(i["tag"]) in ["walk", "baseline"]).size()
	for s in 60:
		if walkable.call(GEN_SEED + s, true) >= need and (next_need <= 0 or walkable.call(GEN_SEED + s + 1, false) >= next_need):
			return GEN_SEED + s
	return GEN_SEED


## The loot items of the arena this peer holds.
func _loot_items() -> Array:
	return WorldSync.world.loot_record().get("items", []) if WorldSync.world != null else []


## PBZ-109 (GAME.md §10, PROCEDURAL_GENERATION.md §11, GEN-11, ECO-02): walking over loot collects it
## once, decided by the host. On a generated arena with loot (objectives off on both peers, the
## lava duel's long round), on three items on walking ground: (A) the host steps onto the first:
## claimed for the host, its wallet grows by the item's value, `collected` names it; (B) the host
## places the client on the second: claimed for the client, the client's wallet grows (the client
## sees the money, the item gone and its own notice); (C) both stand on the third at once: claimed
## exactly once, by the first of them by stable id, one wallet grows by its value; (D) standing on collected items again gives
## nothing. The client shows the three collected items hidden and the others still there.
func _host_loot_gen() -> bool:
	MatchArena.test_seed = _loot_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("loot: combat on a generated arena with loot", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _loot_items().size() >= 3 and WorldSync.players.size() == 2
				and WorldSync.local_player() != null and Economy.loot_arena == MatchArena.serial), 40): return false
	var items := _loot_items()
	var picks: Array[int] = []
	for i in items.size():
		if str(items[i]["tag"]) in ["walk", "baseline"] and picks.size() < 3:
			picks.append(i)
	var mine := Session.local_user_id()
	var client := _other_user()
	var me := WorldSync.local_player()
	me.input.scripted = true
	var proxy: PlayerCharacter = WorldSync.players.get(client)
	var events: Array = []
	LootPickups.collected.connect(func(arena: int, index: int, user: String, value: int) -> void: events.append([arena, index, user, value]))
	_log("loot: seed %d, %d items %s worth %d of %d; picks %s" % [MatchArena.test_seed, items.size(), str(LootKit.counts(WorldSync.world.loot_record())),
		LootKit.total(WorldSync.world.loot_record()), int(WorldSync.world.loot_record()["budget"]), str(picks)])
	if picks.size() < 3:
		return false
	if (await _mark_wait("loot_ready", 30)).strip_edges() != "1": return false
	var value := func(i: int) -> int: return int(items[i]["value"])
	var spot := func(i: int) -> Vector3: return (items[i]["point"] as Vector3) + Vector3(0, 0.05, 0)
	var ok := true
	# (A) The host walks onto the first item.
	var host_before := Economy.money(mine)
	var client_before := Economy.money(client)
	WorldSync.teleport_player(mine, spot.call(picks[0]), 0.0)
	ok = await _step("loot (A): the host collected the first item, its wallet grew by its value", func() -> bool:
			return (Economy.is_claimed(picks[0]) and Economy.money(mine) == host_before + int(value.call(picks[0])) and events.size() == 1
				and events[0] == [MatchArena.serial, picks[0], mine, value.call(picks[0])]), 3) and ok
	# (B) The client is placed on the second item.
	WorldSync.teleport_player(client, spot.call(picks[1]), 0.0)
	ok = await _step("loot (B): the client collected the second item, its wallet grew by its value", func() -> bool:
			return (Economy.is_claimed(picks[1]) and Economy.money(client) == client_before + int(value.call(picks[1])) and events.size() == 2
				and events[1] == [MatchArena.serial, picks[1], client, value.call(picks[1])]), 3) and ok
	_mark("loot_b", "%d;%d" % [picks[1], Economy.money(client)])
	if (await _mark_wait("loot_b_seen", 20)) == "null": return false
	# (C) Both on the third item at once: one claim.
	var both_before := Economy.money(mine) + Economy.money(client)
	var claims_before := int(LootPickups.stats.claims)
	WorldSync.teleport_player(mine, spot.call(picks[2]), 0.0)
	WorldSync.teleport_player(client, spot.call(picks[2]) + Vector3(0.3, 0, 0), 0.0)
	ok = await _step("loot (C): the third item claimed once", func() -> bool: return Economy.is_claimed(picks[2]) and events.size() == 3, 3) and ok
	await get_tree().create_timer(1.0).timeout
	var winner := str(events[2][2]) if events.size() >= 3 else ""
	var mini_id := mine if mine < client else client  # simultaneous contact: the first player by stable id
	_log("loot (C): claimed by %s; wallets %d -> %d; claims %d -> %d, refused %d; %s" % ["the host" if winner == mine else "the client", both_before,
		Economy.money(mine) + Economy.money(client), claims_before, int(LootPickups.stats.claims), int(LootPickups.stats.refused), LootPickups.describe()])
	ok = await _step("loot (C): one wallet grew by the third item's value, one claim", func() -> bool:
			return (Economy.money(mine) + Economy.money(client) == both_before + int(value.call(picks[2])) and int(LootPickups.stats.claims) == claims_before + 1
				and events.size() == 3 and winner == mini_id), 1) and ok
	# (D) Collected items give nothing again.
	var after := [Economy.money(mine), Economy.money(client)]
	WorldSync.teleport_player(mine, spot.call(picks[0]), 0.0)
	WorldSync.teleport_player(client, spot.call(picks[1]), 0.0)
	await get_tree().create_timer(1.5).timeout
	ok = await _step("loot (D): standing on collected items gives nothing", func() -> bool:
			return [Economy.money(mine), Economy.money(client)] == after and events.size() == 3 and Economy.audit(), 1) and ok
	_mark("loot_done", ",".join(PackedStringArray(picks.map(func(i: int) -> String: return str(i)))))
	var seen := (await _mark_wait("loot_seen", 20)).strip_edges()
	_log("loot: the client saw %s" % seen)
	ok = await _step("loot: the client hid the collected items and showed the others", func() -> bool: return seen == "hidden", 1) and ok
	Session.return_to_lobby()
	ok = await _step("loot: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("loot_lobby", 20)).strip_edges() == "back") and ok
	return ok


func _client_loot_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("loot: combat on a generated arena with loot", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _loot_items().size() >= 3 and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var mine := Session.local_user_id()
	var mine_events: Array = []
	LootPickups.collected.connect(func(_arena: int, index: int, user: String, _value: int) -> void:
		if user == mine:
			mine_events.append(index))
	var holder := WorldSync.world.get_node("Loot")
	var shown := func(i: int) -> bool: return (holder.get_child(i) as Node3D).visible
	_mark("loot_ready")
	var b := (await _mark_wait("loot_b", 60)).strip_edges().split(";")
	if b.size() != 2: return false
	var ok := await _step("loot (B): the client's own pickup: its notice, its money, the item gone", func() -> bool:
			return mine_events.has(int(b[0])) and Economy.money(mine) == int(b[1]) and not shown.call(int(b[0])), 5)
	_mark("loot_b_seen")
	var picks := (await _mark_wait("loot_done", 60)).strip_edges().split(",")
	if picks.size() != 3: return false
	ok = await _step("loot: the collected items hidden, the others shown", func() -> bool:
			for i in holder.get_child_count():
				if shown.call(i) == (str(i) in picks):
					return false
			return true, 5) and ok
	_log("loot: own pickups %s; %s" % [str(mine_events), LootPickups.describe()])
	_mark("loot_seen", "hidden" if ok else "wrong")
	if not await _step("loot: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("loot_lobby", "back")
	return ok


# --- PBZ-108: objective removals across two peers (CMB-18) ------------------------------------------

## Host: whether the ground along `dir` from `center` (offsets `from` to `to` m) is level with the
## centre (within 0.3 m, world geometry only) and the line 1 m above it is clear: a lane to shoot on.
func _removal_lane(center: Vector3, dir: Vector3, from: float, to: float) -> bool:
	var space := (WorldSync.world as Node3D).get_world_3d().direct_space_state
	var at := from
	while at <= to:
		var p := center + dir * at
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 2.5, 0), p - Vector3(0, 2.5, 0), PlayerCharacter.WORLD_LAYER))
		if hit.is_empty() or absf((hit.position as Vector3).y - center.y) > 0.3:
			return false
		at += 0.5
	var low := center + Vector3.UP
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(low + dir * from, low + dir * to, PlayerCharacter.WORLD_LAYER)).is_empty()


## PBZ-108 (GAME.md §4.4, BALANCE.md §7.1, CMB-18): objective removals on both peers' terms, decided
## by the host. On a generated arena with one hill on ordinary ground (forced on both peers, the
## lava duel's long round), host and client opponents, on a level lane through the hill: (A) the
## client stands inside near the edge, the host behind it fires one shot (Knockback 2) that pushes
## it out, and it comes to rest outside, alive: exactly one OBJECTIVE_REMOVAL event to the host for
## that zone and the client's life, worth `score_objective_removal`, the host's ledger removals +1
## and its REMOVAL feedback naming the client; no second one while the client stays out; (B) the host outside fires inward (no level)
## and the client walks out within the window: a voluntary exit, no removal (the tracker counts it
## inward); (C) the client stands inside without being hit and walks out: an ordinary departure,
## no removal. The client's replicated ledger shows the host's one removal.
func _host_removal_gen() -> bool:
	MatchArena.test_seed = _hill_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("removal: combat on a generated arena with one hill", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not _hill().is_empty() and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var zone := _hill()
	var c: Vector3 = zone["center"]
	var r := float(zone["radius"])
	var mine := Session.local_user_id()
	var client := _other_user()
	var me := WorldSync.local_player()
	me.input.scripted = true
	var proxy: PlayerCharacter = WorldSync.players.get(client)
	var events: Array = []
	Combat.scored.connect(func(event: Dictionary) -> void:
		if int(event.kind) == BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL:
			events.append(event))
	var notes: Array = []
	CombatFeedback.feedback.connect(func(entry: Dictionary) -> void:
		if int(entry.type) == FeedbackCodec.Type.REMOVAL:
			notes.append(entry))
	var pushes: Array = []
	Combat.knocked.connect(func(attacker: String, target: String, dv: Vector3) -> void:
		if attacker == mine and target == client:
			pushes.append(dv))
	var lane := Vector3.ZERO
	for k in 16:
		var d := Vector3(cos(k * PI / 8.0), 0.0, sin(k * PI / 8.0))
		if _removal_lane(c, d, -1.5, r + 3.5):
			lane = d
			break
	_log("removal: seed %d, hill %s r%.1f, lane %s" % [MatchArena.test_seed, str(c), r, str(lane)])
	if lane == Vector3.ZERO:
		_log("removal: no level lane through the hill")
		return false
	if (await _mark_wait("removal_ready", 30)).strip_edges() != "1": return false
	var inside_spot := c + lane * (r - 0.7) + Vector3(0, 0.05, 0)
	var out_spot := c + lane * (r + 1.5)
	var torso := func() -> void: _aim_ballistic(me, proxy.global_position + Vector3.UP * CHAINS_TORSO)
	var in_zone := func() -> bool: return ObjectiveKit.contains(zone, proxy.global_position)
	var ok := true
	# (A) Knocked out by the host's shot from behind: one removal.
	Builds.set_levels(mine, HITS_LEVELS.merged({BalanceIds.Upgrade.KNOCKBACK: 2}, true))
	Markers.host_refill(mine)
	Combat.chains.interrupt(mine)
	if not await _hill_place(client, proxy, inside_spot, 0.0): return false
	if not await _hill_place(mine, me, c - lane * 1.0 + Vector3(0, 0.05, 0), 0.0): return false
	await get_tree().create_timer(0.8).timeout
	var removals_before := ScoreLedger.stat(mine, ScoreLedger.Stat.REMOVALS)
	var deaths_before := ScoreLedger.stat(client, ScoreLedger.Stat.DEATHS)
	var life := GameState.life_of(client)
	var seq := await _fire_once(me, torso)
	ok = await _step("removal (A): the shot pushed the client out of the hill, one removal for the host", func() -> bool:
			return seq >= 0 and pushes.size() == 1 and not in_zone.call() and events.size() == 1, 4) and ok
	ok = await _step("removal (A): the client comes to rest outside, alive", func() -> bool:
			return proxy.grounded and proxy.velocity.length() < 0.1 and not in_zone.call() and Respawns.alive(client), 4) and ok
	await get_tree().create_timer(2.0).timeout
	var gain := ScoreLedger.stat(mine, ScoreLedger.Stat.REMOVALS) - removals_before
	var first: Dictionary = events[0] if events.size() == 1 else {}
	_log("removal (A): pushed %s; client at %s (inside %s, alive %s); events %s; ledger removals +%d; feedback %s; %s" % [str(pushes),
		str(proxy.global_position), str(in_zone.call()), str(Respawns.alive(client)), str(events.map(func(e: Dictionary) -> String:
			return "%s>%s life %d %s +%d" % [str(e.actor), str(e.victim), int(e.life), str(e.get("zone")), int(e.points)])), gain, str(notes),
		Objectives.describe()])
	ok = await _step("removal (A): exactly one removal of the client's life in that zone, worth its points, in the ledger and the host's feedback", func() -> bool:
			return (events.size() == 1 and str(first.actor) == mine and str(first.victim) == client and int(first.life) == life
				and str(first.get("zone")) == str(zone["id"]) and int(first.points) == Balance.active().score_for(BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL)
				and gain == 1 and notes.size() == 1 and str(notes[0].other) == client and int(notes[0].count) == 1 and Respawns.alive(client)
				and ScoreLedger.stat(client, ScoreLedger.Stat.DEATHS) == deaths_before and GameState.life_of(client) == life
				and Objectives.removals.stats.removals == 1), 1) and ok
	# (B) Pushed inward from outside, the client walks out on its own: no removal.
	Builds.set_levels(mine, HITS_LEVELS)
	Combat.chains.interrupt(mine)
	var inward_before := int(Objectives.removals.stats.inward)
	if not await _hill_place(client, proxy, inside_spot, 0.0): return false
	if not await _hill_place(mine, me, c + lane * (r + 3.5) + Vector3(0, 0.05, 0), 0.0): return false
	await get_tree().create_timer(0.8).timeout
	seq = await _fire_once(me, torso)
	if not await _step("removal (B): the host's shot pushed the client inward", func() -> bool:
			return seq >= 0 and pushes.size() == 2 and (pushes[1] as Vector3).dot(lane) < 0.0, 4): return false
	_mark("removal_walk", "%f,%f,%f" % [out_spot.x, out_spot.y, out_spot.z])
	ok = await _step("removal (B): the client walked out on its own", func() -> bool: return not in_zone.call(), 6) and ok
	await get_tree().create_timer(1.0).timeout
	ok = await _step("removal (B): a voluntary exit after an inward push is no removal", func() -> bool:
			return events.size() == 1 and int(Objectives.removals.stats.inward) == inward_before + 1, 1) and ok
	if (await _mark_wait("removal_walk_done", 20)) == "null": return false
	# (C) An ordinary departure: no removal.
	var no_hit_before := int(Objectives.removals.stats.no_hit)
	if not await _hill_place(client, proxy, inside_spot, 0.0): return false
	await get_tree().create_timer(1.0).timeout
	_mark("removal_leave", "%f,%f,%f" % [out_spot.x, out_spot.y, out_spot.z])
	ok = await _step("removal (C): the client left", func() -> bool: return not in_zone.call(), 6) and ok
	await get_tree().create_timer(1.0).timeout
	_log("removal (B, C): events %d; %s" % [events.size(), Objectives.describe()])
	ok = await _step("removal (C): an ordinary departure is no removal", func() -> bool:
			return events.size() == 1 and int(Objectives.removals.stats.no_hit) == no_hit_before + 1, 1) and ok
	_mark("removal_done")
	var seen := (await _mark_wait("removal_seen", 20)).strip_edges()
	ok = await _step("removal: the client's ledger shows the host's one removal", func() -> bool: return seen == "1", 1) and ok
	Session.return_to_lobby()
	ok = await _step("removal: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("removal_lobby", 20)).strip_edges() == "back") and ok
	return ok


func _client_removal_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("removal: combat on a generated arena with one hill", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not _hill().is_empty() and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var host := _other_user()
	_mark("removal_ready")
	for phase: String in ["walk", "leave"]:
		var target := (await _mark_wait("removal_" + phase, 90)).strip_edges().split(",")
		if target.size() != 3: return false
		if not await _walk_to(me, Vector3(float(target[0]), float(target[1]), float(target[2])), 0.4): return false
		_mark("removal_%s_done" % phase)
	if (await _mark_wait("removal_done", 60)) == "null": return false
	var seen_ok := await _step("removal: the host's removal in the replicated ledger", func() -> bool:
			return ScoreLedger.stat(host, ScoreLedger.Stat.REMOVALS) == 1, 5)
	_mark("removal_seen", str(ScoreLedger.stat(host, ScoreLedger.Stat.REMOVALS)))
	if not await _step("removal: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("removal_lobby", "back")
	return seen_ok


# --- PBZ-107: a moving hill across two peers (OBJ-04) ---------------------------------------------

## The moving hill duel's locations last this long (s), their preview this long before a move.
const RELOCATE_PERIOD := 8.0
const RELOCATE_WARNING := 3.0


## The first developer seed from GEN_SEED whose two-player arena at gravity ×1 has a moving hill of
## at least two locations (forced on every peer): the same on every peer.
static func _relocate_seed() -> int:
	for s in 60:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s, 2))
		if result.ok() and is_equal_approx(float(result.definition["gravity"]), 1.0):
			var record: Dictionary = result.definition["objectives"]
			if str(record["mode"]) == "sequential" and (record["zones"] as Array).size() >= 2:
				return GEN_SEED + s
	return GEN_SEED


## The moving hill's record of the arena this peer holds, or {}.
func _moving_hill() -> Dictionary:
	var world := WorldSync.world as GeneratedArena
	if world == null or str(world.objectives.get("mode")) != "sequential":
		return {}
	return world.objectives


## PBZ-107 (GAME.md §10, PROCEDURAL_GENERATION.md §10, OBJ-04): a moving hill on both peers' terms,
## decided by the host. On a generated arena with a moving hill (forced on both peers, 8 s per
## location, 3 s preview, gravity ×1), the client waiting at its spawn: (A) just after a move the
## host stands at the active location: held by its side, the client shows that location only and
## its HUD counts down to the move; (pre) in the last seconds the client previews the next location;
## (B) past the move the host stays at the old location: inactive, no point, no stale occupant; the
## new location is empty and the client shows it (not the old one), its HUD names it, and its notice
## fired; (C) the host walks to the new location: held, and the awards' seconds plus the held
## remainder's change equal the time spent at the active location (old turn plus new one, within
## 150 ms): the hill's fraction followed it, nothing counted twice.
func _host_relocate_gen() -> bool:
	MatchArena.test_seed = _relocate_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("relocate: combat on a generated arena with a moving hill", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not _moving_hill().is_empty() and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var record := _moving_hill()
	var zones: Array = record["zones"]
	var mine := Session.local_user_id()
	var client := _other_user()
	var me := WorldSync.local_player()
	me.input.scripted = true
	var proxy: PlayerCharacter = WorldSync.players.get(client)
	var side: Variant = Objectives.side_of(mine)
	var period := ObjectiveKit.period_ms(record)
	var events: Array = []
	Combat.scored.connect(func(event: Dictionary) -> void:
		if int(event.kind) == BalanceIds.ScoreEvent.OBJECTIVE_SECOND:
			events.append(event))
	_log("relocate: seed %d, %d locations every %d ms: %s; the client at %s" % [MatchArena.test_seed, zones.size(), period,
		str(zones.map(func(z: Dictionary) -> String: return "%s@%s r%.1f" % [str(z["id"]), str(z["center"]), float(z["radius"])])), str(proxy.global_position)])
	if zones.any(func(z: Dictionary) -> bool: return ObjectiveKit.contains(z, proxy.global_position)) or period != roundi(RELOCATE_PERIOD * 1000.0):
		_log("relocate: the client must wait outside every location, the period must be the test's")
		return false
	if (await _mark_wait("relocate_ready", 30)).strip_edges() != "1": return false
	var ok := true
	# (A) Just after a move: the host at the active location.
	if not await _step("relocate: the arena clock just past a move", func() -> bool:
			var t := fmod(MatchPhases.arena_ms(), float(period))
			return t > 300.0 and t < 1500.0, RELOCATE_PERIOD + 2.0): return false
	var turn := ObjectiveKit.turn_at(record, MatchPhases.arena_ms())
	var a := ObjectiveKit.index_of_order(record, turn)
	var b := ObjectiveKit.index_of_order(record, (turn + 1) % zones.size())
	var boundary := ObjectiveKit.next_move_ms(record, MatchPhases.arena_ms())
	var count := events.size()
	var held_start := Objectives.scoring.held_ms(a, side)
	var t_a := MatchPhases.arena_ms()
	if not await _hill_place(mine, me, (zones[a]["center"] as Vector3) + Vector3(0, 0.05, 0), 0.0): return false
	_mark("relocate_a", "%d;%d" % [a, b])
	ok = await _step("relocate (A): the host holds the active location", func() -> bool:
			return Objectives.status_of(a) == ZoneScoring.Status.HELD and Objectives.holder_of(a) == side, 3) and ok
	# (pre) The next location's preview in the warning's last seconds.
	if not await _step("relocate: the move is near", func() -> bool: return MatchPhases.arena_ms() >= boundary - 2500.0, RELOCATE_PERIOD): return false
	_mark("relocate_pre")
	# (B) Past the move, the host still at the old location.
	if not await _step("relocate: the hill moved", func() -> bool: return MatchPhases.arena_ms() >= boundary + 200.0, RELOCATE_PERIOD): return false
	var at_move := events.size()
	await get_tree().create_timer(1.0).timeout
	_log("relocate (B): %s; %d events before the move, %d after" % [Objectives.describe(), at_move - count, events.size() - at_move])
	ok = await _step("relocate (B): the old location inactive, no point and no occupant there while the host stays; the new location empty", func() -> bool:
			return (Objectives.status_of(a) == ZoneScoring.Status.INACTIVE and Objectives.status_of(b) == ZoneScoring.Status.EMPTY
				and events.size() == at_move and (Objectives.scoring.occupants[a] as Array).is_empty()), 1) and ok
	_mark("relocate_b")
	if (await _mark_wait("relocate_b_seen", 5)) == "null": return false
	# (C) To the new location: the fraction follows, every held millisecond counted once.
	var t_b := MatchPhases.arena_ms()
	if not await _hill_place(mine, me, (zones[b]["center"] as Vector3) + Vector3(0, 0.05, 0), 0.0): return false
	await get_tree().create_timer(2.5).timeout
	var t_end := MatchPhases.arena_ms()
	var mine_events := events.slice(count)
	var counted := mine_events.size() * ZoneScoring.POINT_MS + Objectives.scoring.held_ms(b, side) - held_start
	var expected := (boundary - t_a) + (t_end - t_b)
	var zone_order := mine_events.map(func(e: Dictionary) -> String: return str(e.get("zone")))
	_log("relocate (C): events %s; held time counted %d ms, expected %.0f ms (%.0f at the old location, %.0f at the new one); %s" % [str(zone_order),
		counted, expected, boundary - t_a, t_end - t_b, Objectives.describe()])
	var a_id := str(zones[a]["id"])
	var b_id := str(zones[b]["id"])
	ok = await _step("relocate (C): held at the new location; awards only for time at the active location, each for the zone active then, nothing twice",
			func() -> bool:
				return (Objectives.status_of(b) == ZoneScoring.Status.HELD and Objectives.holder_of(b) == side and absf(counted - expected) <= 150.0
					and mine_events.all(func(e: Dictionary) -> bool: return str(e.actor) == mine)
					and zone_order.slice(0, at_move - count).all(func(z: String) -> bool: return z == a_id)
					and zone_order.slice(at_move - count).all(func(z: String) -> bool: return z == b_id) and zone_order.size() > at_move - count), 1) and ok
	_mark("relocate_done")
	var seen := (await _mark_wait("relocate_seen", 20)).strip_edges()
	_log("relocate: the client saw %s" % seen)
	ok = await _step("relocate: the client showed the active location, previewed the next one, followed the move with its notice and HUD", func() -> bool:
			return seen == "a;pre;b", 1) and ok
	Session.return_to_lobby()
	ok = await _step("relocate: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("relocate_lobby", 20)).strip_edges() == "back") and ok
	return ok


func _client_relocate_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("relocate: combat on a generated arena with a moving hill", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not _moving_hill().is_empty() and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var markers := (WorldSync.world as GeneratedArena).get_node("Objectives")
	var moved := [0]
	Objectives.relocated.connect(func(_index: int) -> void: moved[0] += 1)
	var seen := PackedStringArray()
	var huds := PackedStringArray()
	_mark("relocate_ready")
	var pair := (await _mark_wait("relocate_a", 60)).strip_edges().split(";")
	if pair.size() != 2: return false
	var a := int(pair[0])
	var b := int(pair[1])
	var alpha := func(index: int) -> float: return (markers.get_child(index).get_node("Ring") as Decal).modulate.a
	var shown := func(index: int) -> bool: return (markers.get_child(index) as Node3D).visible
	if await _step("relocate: only the active location shown, the HUD counting down to the move", func() -> bool:
			var others := range(markers.get_child_count()).filter(func(i: int) -> bool: return i != a)
			return shown.call(a) and others.all(func(i: int) -> bool: return not shown.call(i)) and Objectives.hud_text().contains("· moves in "), 3):
		seen.append("a")
	huds.append(Objectives.hud_text())
	if (await _mark_wait("relocate_pre", 60)) == "null": return false
	if await _step("relocate: the next location previewed faint before the move", func() -> bool:
			return (shown.call(a) and shown.call(b)
				and is_equal_approx(float(alpha.call(b)), GeneratedArena.ZONE_RING_COLOUR.a * GeneratedArena.ZONE_PREVIEW_ALPHA)), 2):
		seen.append("pre")
	huds.append(Objectives.hud_text())
	if (await _mark_wait("relocate_b", 60)) == "null": return false
	if await _step("relocate: after the move the new location shown whole, the old one gone, the notice fired, the HUD names the empty hill", func() -> bool:
			return (not shown.call(a) and shown.call(b) and is_equal_approx(float(alpha.call(b)), GeneratedArena.ZONE_RING_COLOUR.a)
				and moved[0] >= 1 and Objectives.hud_text().begins_with("Hill: empty · moves in ")), 2.5):
		seen.append("b")
	huds.append(Objectives.hud_text())
	_mark("relocate_b_seen")
	if (await _mark_wait("relocate_done", 60)) == "null": return false
	_mark("relocate_seen", ";".join(seen))
	_log("relocate: saw %s; %d moves; HUD %s" % [";".join(seen), moved[0], " | ".join(huds)])
	if not await _step("relocate: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("relocate_lobby", "back")
	return seen.size() == 3


# --- PBZ-101: portal traversal across two peers (GEN-10) ---------------------------------

## A proxy moving more than this in one physics frame jumped (m): a traversal shows exactly one such
## jump (the proxy steps across), a slide across the arena several.
const PORTAL_JUMP := 2.0
## Largest distance between where an owner stopped after its traversal and where the other peer's
## proxy shows it once settled (m).
const PORTAL_SETTLED := 0.3
## How long a walker keeps walking out of the exit (s): within the clear area in front of it.
const PORTAL_WALK_ON := 0.25


## The first developer seed from GEN_SEED whose two-player arena has portals (portals forced on, on
## every peer): the same on every peer.
static func _portal_seed() -> int:
	for s in 40:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(GEN_SEED + s, 2))
		if result.ok() and not FeatureKit.of_kind(result.definition["features"], "portal").is_empty():
			return GEN_SEED + s
	return GEN_SEED


## The portals of the arena this peer holds, or null without any.
static func _portals() -> PortalNetwork:
	var world := WorldSync.world as GeneratedArena
	return world.portal_network() if world != null and not world.portal_network().is_empty() else null


## Walks the local character `me` (placed in front of a portal, facing it) until it passes a portal,
## then PORTAL_WALK_ON seconds more, and lets it stop: "hops;x,y,z" (its portal counter's advance and
## where it stopped).
func _portal_walk(me: PlayerCharacter) -> String:
	var hops0 := me.portal_hops
	me.input.move = Vector2(0, 1)
	var limit := Time.get_ticks_msec() + 5000
	while me.portal_hops == hops0 and Time.get_ticks_msec() < limit:
		await get_tree().physics_frame
	await get_tree().create_timer(PORTAL_WALK_ON).timeout
	me.input.move = Vector2.ZERO
	await get_tree().create_timer(0.4).timeout
	var p := me.global_position
	return "%d;%f,%f,%f" % [(me.portal_hops - hops0) & 0xFF, p.x, p.y, p.z]


## {hops, pos} of a _portal_walk text ({hops = -1, pos = INF} when malformed).
static func _portal_result(text: String) -> Dictionary:
	var parts := text.strip_edges().split(";")
	var xyz := parts[1].split(",") if parts.size() == 2 else PackedStringArray()
	if xyz.size() != 3:
		return {hops = -1, pos = Vector3.INF}
	return {hops = int(parts[0]), pos = Vector3(float(xyz[0]), float(xyz[1]), float(xyz[2]))}


## Watches `body` (another peer's proxy) every physics frame until mark `mark_name` exists, then
## while its interpolation settles: {jumps (frames it moved more than PORTAL_JUMP), pos (where it
## settled), seen (the jumps as "from→to" text, for the log)}.
func _watch_proxy(body: PlayerCharacter, mark_name: String, timeout_sec: float) -> Dictionary:
	var path := _dir().path_join("mark_%s.txt" % mark_name)
	var last := body.global_position
	var jumps := 0
	var limit := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	var settle := 45
	var seen := PackedStringArray()
	while settle > 0 and Time.get_ticks_msec() < limit:
		await get_tree().physics_frame
		if FileAccess.file_exists(path):
			settle -= 1
		if body.global_position.distance_to(last) > PORTAL_JUMP:
			jumps += 1
			seen.append("%s→%s" % [str(last), str(body.global_position)])
		last = body.global_position
	return {jumps = jumps, pos = body.global_position, seen = " ".join(seen)}


## PBZ-101 (GEN-10): player portal traversal on both peers' terms. On a generated arena with
## portals (forced on both peers): (A) the client, placed in front of a portal, walks through it:
## it passes once and stops in front of the exit, the host accepts every state (no correction, no
## recovery), and its proxy on the host steps across once and settles where it stopped; (B) the
## host walks through it: the client's proxy of the host steps across once and settles where the
## host stopped; (C) PBZ-102 (CMB-14): the host, 6 m in front of the portal, shoots the client
## standing 4 m in front of its exit through the opening: the host's flight passes the portal and
## hits the client, pushing it away from the exit (along the ball's turned motion); PBZ-103: there
## the host's camera has a live view through the portal from its eye carried through the link. With
## --net-impair the same holds under latency, jitter and loss.
func _host_portal_gen() -> bool:
	MatchArena.test_seed = _portal_seed()
	if not await _host_until_active(false, false): return false
	if not await _step("portal: combat on a generated arena with portals", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _portals() != null and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var net := _portals()
	var mine := Session.local_user_id()
	var client := _other_user()
	var proxy: PlayerCharacter = WorldSync.players.get(client)
	var me := WorldSync.local_player()
	me.input.scripted = true
	var exit_frame := net.frames[net.exits[0]]
	var spot := net.frames[0] * Vector3(0.0, 0.05, 3.0)
	var yaw := float(net.records[0]["yaw"])
	_log("portal: seed %d, %d portals, %s at %s → %s at %s, gravity ×%s" % [MatchArena.test_seed, net.size(), str(net.records[0]["id"]),
		str(net.records[0]["center"]), str(net.records[net.exits[0]]["id"]), str(net.records[net.exits[0]]["center"]),
		GenSelectionStage.gravity_text((WorldSync.world as GeneratedArena).gravity_multiplier_value())])
	if (await _mark_wait("portal_ready", 30)).strip_edges() != "1": return false
	var ok := true
	# (A) The client walks through.
	var corrections := int(WorldSync.stats.corrections)
	var recoveries := int(WorldSync.stats.recoveries)
	WorldSync.teleport_player(client, spot, yaw)
	if not await _step("portal: the client stands in front of the portal", func() -> bool:
			return (bool(WorldSync._records.get(client, {}).get("has_seq", false)) and proxy.global_position.distance_to(spot) < 0.3
				and proxy.velocity.length() < 0.5), 5): return false
	_mark("portal_go_a")
	var watched: Dictionary = await _watch_proxy(proxy, "portal_walked_a", 15.0)
	var walked := _portal_result(await _mark_wait("portal_walked_a", 5))
	var corrected := int(WorldSync.stats.corrections) - corrections
	var recovered := int(WorldSync.stats.recoveries) - recoveries
	var out: Vector3 = exit_frame.affine_inverse() * (walked.pos as Vector3)
	_log("portal (client): %d hops, stopped %s in the exit's frame; the host's proxy jumped %d times (%s), settled %.3f m from it; %d corrections, %d recoveries" % [
		int(walked.hops), str(out), int(watched.jumps), watched.seen, (watched.pos as Vector3).distance_to(walked.pos), corrected, recovered])
	ok = await _step("portal (client): it passes once, the host accepts every state, its proxy steps across once and settles where it stopped", func() -> bool:
			return (int(walked.hops) == 1 and out.z > 0.0 and out.z < 6.0 and absf(out.x) < 1.5 and corrected == 0 and recovered == 0
				and int(watched.jumps) == 1 and (watched.pos as Vector3).distance_to(walked.pos) < PORTAL_SETTLED), 1) and ok
	# (B) The host walks through.
	WorldSync.teleport_player(mine, spot, yaw)
	if not await _step("portal: the host stands in front of the portal", func() -> bool:
			return me.grounded and me.global_position.distance_to(spot) < 0.3 and me.velocity.length() < 0.5, 5): return false
	_mark("portal_go_b")
	if (await _mark_wait("portal_watching_b", 20)) == "null": return false
	var own := await _portal_walk(me)
	_mark("portal_walked_b", own)
	var mine_walk := _portal_result(own)
	var seen := _portal_result(await _mark_wait("portal_seen_b", 20))
	var host_out: Vector3 = exit_frame.affine_inverse() * (mine_walk.pos as Vector3)
	_log("portal (host): %d hops, stopped %s in the exit's frame; the client's proxy jumped %d times, settled %.3f m from it" % [
		int(mine_walk.hops), str(host_out), int(seen.hops), (seen.pos as Vector3).distance_to(mine_walk.pos)])
	ok = await _step("portal (host): it passes once and the client's proxy steps across once and settles where it stopped", func() -> bool:
			return (int(mine_walk.hops) == 1 and host_out.z > 0.0 and host_out.z < 6.0 and int(seen.hops) == 1
				and (seen.pos as Vector3).distance_to(mine_walk.pos) < PORTAL_SETTLED), 1) and ok
	# (C) PBZ-102: a shot through the portal.
	var hits := [0, Vector3.ZERO]
	Combat.knocked.connect(func(attacker: String, target: String, dv: Vector3) -> void:
		if attacker == mine and target == client:
			hits[0] = int(hits[0]) + 1
			hits[1] = dv)
	Builds.set_levels(mine, HITS_LEVELS)
	Markers.host_refill(mine)
	var target_spot := exit_frame * Vector3(0.0, 0.05, 4.0)
	WorldSync.teleport_player(client, target_spot, float(net.records[net.exits[0]]["yaw"]))
	if not await _step("portal: the client stands in front of the exit", func() -> bool:
			return (bool(WorldSync._records.get(client, {}).get("has_seq", false)) and proxy.global_position.distance_to(target_spot) < 0.3
				and proxy.velocity.length() < 0.5), 5): return false
	WorldSync.teleport_player(mine, net.frames[0] * Vector3(0.0, 0.05, 6.0), yaw)
	if not await _step("portal: the host stands in front of the portal", func() -> bool:
			return me.grounded and me.velocity.length() < 0.5, 5): return false
	# PBZ-103: the host's own camera gets a live view through the portal from its eye carried through
	# the link; the camera skips the self layer and holds the live flag.
	var views := WorldSync.world.get_node("Portals") as PortalViews
	var cam := get_viewport().get_camera_3d()
	var viewed := await _step("portal (view): the host sees through the portal: a live view from its eye carried through the link", func() -> bool:
			var through := views.view_camera(0)
			var expected := PortalViews.window_view(net, 0, cam.get_camera_transform().origin, 1.0)
			return (views.is_live(0) and through != null and not expected.is_empty()
				and through.transform.origin.distance_to((expected.transform as Transform3D).origin) < 0.05
				and through.transform.basis.is_equal_approx((expected.transform as Transform3D).basis)
				and (cam.cull_mask & PlayerCamera.SELF_LAYER) == 0 and (cam.cull_mask & PortalViews.LIVE_LAYER) != 0), 3)
	_log("portal (view): %s" % views.describe())
	ok = viewed and ok
	# The client's torso as seen through the portal: its place carried back through the link.
	var unfolded := net.frames[0] * Vector3(0.0, CHAINS_TORSO + 0.15, -4.0)
	var shots_before := int(hits[0])
	var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, unfolded))
	var hit := await _step("portal (shot): the host's ball passes the portal and hits the client", func() -> bool:
			return seq >= 0 and int(hits[0]) > shots_before, 3)
	var push: Vector3 = hits[1]
	var along := Vector2(push.x, push.z).normalized().dot(Vector2(exit_frame.basis.z.x, exit_frame.basis.z.z))
	_log("portal (shot): seq %d, %d hits, push %s (horizontally along the exit's front %.3f)" % [seq, int(hits[0]) - shots_before, str(push), along])
	ok = hit and await _step("portal (shot): one hit, pushing the client away from the exit", func() -> bool:
			return int(hits[0]) == shots_before + 1 and along > 0.95, 1) and ok
	Session.return_to_lobby()
	ok = await _step("portal: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 10) and ok
	ok = ((await _mark_wait("portal_lobby", 20)).strip_edges() == "back") and ok
	return ok


func _client_portal_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("portal: combat on a generated arena with portals", func() -> bool:
			return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and _portals() != null and WorldSync.players.size() == 2
				and WorldSync.local_player() != null), 40): return false
	var me := WorldSync.local_player()
	me.input.scripted = true
	var host: PlayerCharacter = WorldSync.players.get(_other_user())
	_mark("portal_ready")
	# (A) Walk through when placed.
	if (await _mark_wait("portal_go_a", 60)) == "null": return false
	var own := await _portal_walk(me)
	_mark("portal_walked_a", own)
	# (B) Watch the host's proxy while the host walks through, once it shows the host placed in front
	# of the portal (the host's teleport reaches this peer a latency later).
	if (await _mark_wait("portal_go_b", 60)) == "null": return false
	var spot := _portals().frames[0] * Vector3(0.0, 0.05, 3.0)
	if not await _step("portal: the host's proxy stands in front of the portal", func() -> bool:
			return host.global_position.distance_to(spot) < 0.3 and host.velocity.length() < 0.5, 5): return false
	_mark("portal_watching_b")
	var seen: Dictionary = await _watch_proxy(host, "portal_walked_b", 15.0)
	var walked := _portal_result(await _mark_wait("portal_walked_b", 5))
	var p: Vector3 = seen.pos
	_mark("portal_seen_b", "%d;%f,%f,%f" % [int(seen.jumps), p.x, p.y, p.z])
	_log("portal: own walk %s; the host's proxy jumped %d times (%s), settled %.3f m from where the host stopped" % [own, int(seen.jumps),
		seen.seen, p.distance_to(walked.pos)])
	if not await _step("portal: back in the lobby", func() -> bool: return Session.state == Session.State.LOBBY and WorldSync.world == null, 60): return false
	_mark("portal_lobby", "back")
	return _portal_result(own).hops == 1 and int(seen.jumps) == 1 and p.distance_to(walked.pos) < PORTAL_SETTLED


# --- PBZ-120: settlement, loot and deaths across host crashes (ECO-11, CMB-19) ---------------------

## PBZ-120: one map (its round is the cycle's last), a 45 s round, short results, quick respawns.
const SETTLEREC_TIMINGS := {overview = 0.0, countdown = 0.0, round = 45.0, results = 4.0, shop = 30.0, maps = 1, respawn = 1.0,
	protection = 0.0}
## PBZ-120: the values of loot item 1 (claimed before the first crash) and item 2 (claimed in the
## crash's frame, then on the new host).
const SETTLEREC_LOOT := [41, 31]
## PBZ-120: points c's team scores in the last map's final frame: enough to win it.
const SETTLEREC_LAST_POINTS := 100
var _settlerec_seq := 0


## PBZ-120 (host, test fixture): a ball of `attacker` hits `victim`'s body now, resolved like a real
## one (Combat checks the victim's presence, life, protection and team).
func _settlerec_hit(attacker: String, victim: String) -> void:
	_settlerec_seq += 1
	Combat._on_shot_resolved(attacker, _settlerec_seq, {target = victim, kind = ProjectileFlight.Kind.BODY, fired = Session.host_msec()})


## PBZ-120: every player's wallet, team, life, alive flag, round points, hits, kills and deaths, loot
## items 1 and 2 and the shared-income cursors, as this peer sees them.
func _settlerec_state() -> String:
	var users: Array = Session.roster.keys()
	users.sort()
	var parts := PackedStringArray()
	for user: String in users:
		parts.append("%s:m%d:t%d:l%d:a%d:p%d:h%d:k%d:d%d" % [user, Economy.money(user), Groups.team_of(user), GameState.life_of(user),
			1 if Respawns.alive(user) else 0, ScoreLedger.points(user), ScoreLedger.stat(user, ScoreLedger.Stat.HITS),
			ScoreLedger.stat(user, ScoreLedger.Stat.KILLS), ScoreLedger.stat(user, ScoreLedger.Stat.DEATHS)])
	parts.append("loot:%d%d" % [1 if Economy.is_claimed(1) else 0, 1 if Economy.is_claimed(2) else 0])
	parts.append("cursors:" + _economy_mark().get_slice("|", 1))
	return ";".join(parts)


## PBZ-120: the round's settlement, every wallet and the cycle's finalization, as this peer sees them.
func _settlerec_final() -> String:
	var winners := PackedStringArray()
	for winner: Variant in CycleResults.winners:
		winners.append(str(winner))
	return "%s|%s|finalized %d, map %d, winners %s" % [_settlement_signature(), _wallet_signature(), CycleResults.finalized,
		CycleResults.last_round, "+".join(winners)]


## PBZ-120: every one of `users` connected (not away) and in the arena.
func _settlerec_back(users: Array) -> bool:
	return users.all(func(user: String) -> bool: return (Session.roster.has(user) and not Session.is_away(user)
		and bool(Session.roster[user].get("loaded", false))))


## PBZ-120 (ECO-11, CMB-19): four players, teams {this host, a} and {b, c}, shared income on, one map.
## (A) Published before the crash: this host and a each hit b four times, then in one frame this
## host's fifth ball eliminates b and a's finds b gone; a claims loot item 1 for its team. (B) In one
## frame a eliminates c, c claims loot item 2 for its team, and this host is killed before the frame
## ends, so none of it is ever sent. The clients check the recoveries (_client_settlerec).
func _host_settlerec() -> bool:
	_clear_marks()
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E settlement recovery", public = false, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var options := MatchOptions.new()
	options.shared_income = true
	if MatchSetup.host_set_options(options) != "": return false
	var mine := Session.local_user_id()
	_mark("id_host", mine)
	_write_code()
	var a := (await _mark_wait("id_client_a_settlerec", 90)).strip_edges()
	var b := (await _mark_wait("id_client_b_settlerec", 90)).strip_edges()
	var c := (await _mark_wait("id_client_c_settlerec", 90)).strip_edges()
	if not await _step("four players", func() -> bool: return Session.roster.has(a) and Session.roster.has(b) and Session.roster.has(c), 60): return false
	var team_a := Groups.team_of(mine)
	var team_b := 1 - team_a
	var placed := [Groups.assign_team(a, team_a), Groups.assign_team(b, team_b), Groups.assign_team(c, team_b)]
	if not await _step("settlerec: teams {this host, a} and {b, c}", func() -> bool:
			return Groups.team_of(a) == team_a and Groups.team_of(b) == team_b and Groups.team_of(c) == team_b, 10):
		_log("team assignment: %s" % str(placed))
		return false
	_mark("st_teams")
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 30): return false
	if Session.start_match() != "": return false
	if not await _step("settlerec: combat, everyone in play", func() -> bool:
			return _match_live() and WorldSync.players.size() == 4 and [mine, a, b, c].all(func(u: String) -> bool: return MatchArena.in_play(u)), 40):
		return false

	# (A) CMB-19: two attackers finish the same victim in one frame: one death, one credit.
	_settlerec_seq = 100
	for _i in 4:
		_settlerec_hit(mine, b)
		_settlerec_hit(a, b)
	var gone := int(Combat.stats.gone_hits)
	var dups := int(Combat.stats.duplicate_deaths)
	_settlerec_hit(mine, b)
	_settlerec_hit(a, b)
	var claimed := _claim_shared(a, 1, SETTLEREC_LOOT[0])
	if not await _step("settlerec (A): two attackers in one frame: b eliminated once, credited to this host; a's fifth ball found b gone; item 1 claimed", func() -> bool:
			return (claimed and ScoreLedger.stat(b, ScoreLedger.Stat.DEATHS) == 1 and ScoreLedger.stat(mine, ScoreLedger.Stat.KILLS) == 1
				and ScoreLedger.stat(a, ScoreLedger.Stat.KILLS) == 0 and ScoreLedger.stat(mine, ScoreLedger.Stat.HITS) == 5
				and ScoreLedger.stat(a, ScoreLedger.Stat.HITS) == 4 and int(Combat.stats.gone_hits) == gone + 1
				and int(Combat.stats.duplicate_deaths) == dups and Economy.is_claimed(1) and Economy.audit()), 2):
		_log("settlerec (A): %s; %s" % [_settlerec_state(), str(Combat.stats)])
		return false
	if not await _step("settlerec (A): b back in play", func() -> bool: return Respawns.alive(b), 10): return false
	await get_tree().create_timer(2.5).timeout  # the session envelope (1 s heartbeat) carries every change so far
	var before := _settlerec_state()
	_log("settlerec (A): %s" % before)
	_mark("st_before", before)
	for tag in ["a", "b", "c"]:
		if (await _mark_wait("st_a_" + tag, 20)).strip_edges() != "ok": return false

	# (B) One frame: c eliminated, item 2 claimed, this host killed before anything is published.
	_settlerec_seq = 150
	var life_c := GameState.life_of(c)
	for _i in 5:
		_settlerec_hit(a, c)
	var lost_claim := Economy.host_claim_loot(c, MatchArena.serial, 2, SETTLEREC_LOOT[1])
	_log("settlerec (B): here c eliminated (deaths %d, life %d), item 2 claimed %s; killing this host in the same frame" % [
		ScoreLedger.stat(c, ScoreLedger.Stat.DEATHS), life_c, lost_claim])
	_log("simulating host crash (process kill)")
	# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
	_log("RESULT host_settlerec PASS (ends by a deliberate process kill)")
	OS.kill(OS.get_process_id())
	return false


## PBZ-120 (client a, b or c): checks that nothing of the killed host's last frame survived; the
## peer the selector picks repeats those events once (_settlerec_new_host) and is killed in the frame
## it settles the last map; the last two check the late settlement, payment and finalization.
func _client_settlerec(tag: String) -> bool:
	var role := "client_%s_settlerec" % tag
	if not await _shoprec_join("id_" + role, "st_teams"): return false
	var host := (await _mark_wait("id_host", 5)).strip_edges()
	var a := (await _mark_wait("id_client_a_settlerec", 5)).strip_edges()
	var b := (await _mark_wait("id_client_b_settlerec", 5)).strip_edges()
	var c := (await _mark_wait("id_client_c_settlerec", 5)).strip_edges()
	var before := (await _mark_wait("st_before", 90)).strip_edges()
	if not await _step("settlerec (A): the host's state here", func() -> bool: return _settlerec_state() == before, 10):
		_log("settlerec (A): here %s" % _settlerec_state())
		return false
	var heard: Array = []
	Combat.eliminated.connect(func(victim: String, _attacker: String, _cause: StringName, _event: int) -> void: heard.append(victim))
	_mark("st_a_" + tag, "ok")

	# (C) The host was killed in the frame of c's elimination and item 2's claim.
	if not await _step("settlerec (C): a new host after the crash, everyone back", func() -> bool:
			return (Session.state == Session.State.ACTIVE and Session.epoch == 1 and not Session.recovery.is_active() and Session.link_up()
				and not str(Session.host_entry().get("user_id", "")) in ["", host] and _settlerec_back([a, b, c]) and _match_live()), 90):
		return false
	var x1 := str(Session.host_entry().get("user_id", ""))
	_log("settlerec (C): %s took over%s; announced here after the mark: %s; own teleport sequence %d; successor rule: %s" % [x1,
		" (this peer)" if Session.is_host else "", str(heard), WorldSync._local_tp, Session.recovery_node.last_choice])
	if not await _step("settlerec (C): nothing of the crash frame survived: c alive in the same life, item 2 unclaimed, wallets and cursors as before", func() -> bool:
			return _settlerec_state() == before, 10):
		_log("settlerec (C): here %s" % _settlerec_state())
		return false
	if Session.is_host:
		return await _settlerec_new_host(role, tag, a, b, c)
	_mark("st_cs_" + tag, "ok")
	var after_c := (await _mark_wait("st_c", 60)).strip_edges()
	if not await _step("settlerec (C): the new host's state here", func() -> bool: return _settlerec_state() == after_c, 10):
		_log("settlerec (C): here %s" % _settlerec_state())
		return false
	_mark("st_c_" + tag, "ok")
	# What this replica holds while the first successor hosts (logged when it is lost): which of the
	# killed host's last publications arrived decides which path the next host takes.
	var held := {text = ""}
	var watch := func() -> void:
		if Session.epoch == 1 and not Session.is_host:
			held.text = "%s, ledger %s (round %d), paid round %d, cycle finalized %d" % [PhaseMachine.name_of(MatchPhases.phase()),
				"settled" if ScoreLedger.is_frozen() else "open", ScoreLedger.round_id, Economy.paid_round, CycleResults.finalized]
	get_tree().process_frame.connect(watch)

	# (D) The new host was killed in the frame it settled, paid and finalized the last map.
	var settled := (await _mark_wait("st_settled", 90)).strip_edges()
	var survivors := [a, b, c].filter(func(u: String) -> bool: return u != x1)
	if not await _step("settlerec (D): another host after the second crash, both back", func() -> bool:
			return (Session.state == Session.State.ACTIVE and Session.epoch == 2 and not Session.recovery.is_active() and Session.link_up()
				and not str(Session.host_entry().get("user_id", "")) in ["", host, x1] and _settlerec_back(survivors)), 90): return false
	get_tree().process_frame.disconnect(watch)
	_log("settlerec (D): %s took over%s; this replica held when the first successor was lost: %s; successor rule: %s" % [
		str(Session.host_entry().get("user_id", "")), " (this peer)" if Session.is_host else "", held.text, Session.recovery_node.last_choice])
	if not await _step("settlerec (D): the last map settled, paid and finalized once, as the killed host had", func() -> bool:
			return ScoreLedger.is_frozen() and _settlerec_final() == settled and Economy.audit(), 40):
		_log("settlerec (D): here %s; the killed host had %s" % [_settlerec_final(), settled])
		return false
	if not await _step("settlerec (D): the cycle results", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS and _settlerec_final() == settled, 30): return false
	if Session.is_host:
		_log("settlerec (D): settled here %d (late %d), paid here: late %d, refused %d; cycle finalized here %d (late %d), repeat refused %d; %s" % [
			int(ScoreLedger.stats.settled), int(ScoreLedger.stats.late_settlements), int(Economy.stats.late), int(Economy.stats.duplicate),
			int(CycleResults.stats.finalized), int(CycleResults.stats.late), int(CycleResults.stats.duplicates), Economy.describe()])
		await get_tree().create_timer(1.0).timeout
		_mark("st_done", _settlerec_final() + "#" + _settlerec_state())
		return (await _mark_wait("st_done_ok", 30)).strip_edges() == "ok"
	var done := (await _mark_wait("st_done", 60)).strip_edges()
	var same := await _step("settlerec (D): the new host's results here", func() -> bool:
			return _settlerec_final() + "#" + _settlerec_state() == done, 10)
	_mark("st_done_ok", "ok" if same else "fail")
	return same


## PBZ-120 (the first crash's successor): the killed host's last frame happens once here: item 1 is
## not claimed twice, item 2 is claimed once (divided from the recovered cursor), c's life is
## eliminated once. Then this peer is killed in the frame it settles, pays and finalizes the last map.
func _settlerec_new_host(role: String, tag: String, a: String, b: String, c: String) -> bool:
	for other: String in ["a", "b", "c"]:
		if other != tag and (await _mark_wait("st_cs_" + other, 20)).strip_edges() != "ok": return false
	# ENet sends an RPC as soon as it is put, so the killed host's teleport of c (with a new teleport
	# sequence) and its elimination announcement reached the clients; its deferred state did not.
	# The new host's snapshot gave c this host's sequence back: c's movement is accepted here.
	var others := [a, b, c].filter(func(u: String) -> bool: return u != Session.local_user_id())
	var seqs := {}
	for user: String in others:
		seqs[user] = int(WorldSync._records.get(user, {}).get("seq", -1))
	if not await _step("settlerec (C): this new host accepts the other survivors' movement states", func() -> bool:
			return others.all(func(u: String) -> bool: return (bool(WorldSync._records.get(u, {}).get("has_seq", false))
				and int(WorldSync._records.get(u, {}).get("seq", -1)) != int(seqs[u]))), 5):
		_log("settlerec (C): records %s" % str(others.map(func(u: String) -> String: return "%s tp %d seq %s" % [u,
			int(WorldSync._records.get(u, {}).get("tp", -1)), str(WorldSync._records.get(u, {}).get("seq", "?"))])))
		return false
	var wallets := _economy_mark()
	var repeated := Economy.host_claim_loot(a, MatchArena.serial, 1, SETTLEREC_LOOT[0])
	var claimed := _claim_shared(c, 2, SETTLEREC_LOOT[1])
	var again := Economy.host_claim_loot(c, MatchArena.serial, 2, SETTLEREC_LOOT[1])
	if not await _step("settlerec (C): item 1 (sent before the crash) not claimed twice; item 2 (lost) claimed once, divided from the recovered cursor", func() -> bool:
			return not repeated and claimed and not again and Economy.is_claimed(1) and Economy.is_claimed(2) and Economy.audit(), 2):
		_log("settlerec (C): before %s; repeated %s, claimed %s, again %s; %s" % [wallets, repeated, claimed, again, Economy.describe()])
		return false
	_settlerec_seq = 200
	var life_c := GameState.life_of(c)
	var gone := int(Combat.stats.gone_hits)
	var dups := int(Combat.stats.duplicate_deaths)
	for _i in 6:
		_settlerec_hit(a, c)
	if not await _step("settlerec (C): c's life eliminated once now; the sixth ball finds c gone", func() -> bool:
			return (ScoreLedger.stat(c, ScoreLedger.Stat.DEATHS) == 1 and ScoreLedger.stat(a, ScoreLedger.Stat.KILLS) == 1
				and int(Combat.stats.gone_hits) == gone + 1 and int(Combat.stats.duplicate_deaths) == dups), 2):
		_log("settlerec (C): %s; %s" % [_settlerec_state(), str(Combat.stats)])
		return false
	if not await _step("settlerec (C): c back in play in its next life", func() -> bool: return Respawns.alive(c) and GameState.life_of(c) > life_c, 10):
		return false
	await get_tree().create_timer(1.5).timeout
	var after_c := _settlerec_state()
	_log("settlerec (C): %s" % after_c)
	_mark("st_c", after_c)
	for other: String in ["a", "b", "c"]:
		if other != tag and (await _mark_wait("st_c_" + other, 20)).strip_edges() != "ok": return false
	# (D) In the round's last frame (SceneTree.process_frame runs before MatchPhases' timer; under 25 ms left) c's team
	# scores enough to win the map: an event the ledger has not sent yet (it publishes at most every
	# 250 ms). The timer then ends the round in the same frame, and this host is killed once it has
	# settled, paid and finalized the cycle.
	var last := {done = false, ok = false, frame = -1}
	get_tree().process_frame.connect(func() -> void:
		if (not last.done and MatchPhases.phase() == PhaseMachine.Phase.COMBAT and not MatchPhases.machine.is_paused()
				and MatchPhases.left_ms() <= 25.0):
			last.done = true
			last.frame = Engine.get_process_frames()
			last.ok = _inject_points(c, SETTLEREC_LAST_POINTS)
			# The host clock counts whole milliseconds and a continued deadline is fractional: the
			# deadline is brought to now, so the timer ends the round in this very frame.
			MatchPhases.machine.ends_at = minf(MatchPhases.machine.ends_at, Session.host_msec()))
	ScoreLedger.round_settled.connect(func(_round_id: int) -> void:
		var settled := _settlerec_final()
		var same_frame: bool = last.ok and int(last.frame) == Engine.get_process_frames()
		_mark("st_settled", settled)
		_log("settlerec (D): c's team scored %d in the round's last frame (%s); settled, paid and finalized here: %s; killing this host in the same frame" % [
			SETTLEREC_LAST_POINTS, "yes" if same_frame else "NO: %s" % str(last), settled])
		_log("simulating new host crash (process kill)")
		# Every check of this role passed; the kill is the scenario (run_regression.sh reads this line).
		_log("RESULT %s %s (ends by a deliberate process kill)" % [role, "PASS" if same_frame else "FAIL"])
		OS.kill(OS.get_process_id()))
	await get_tree().create_timer(90.0).timeout
	_log("settlerec (D): the round never ended")
	return false


# --- PBZ-122: leaving, cancelling and retrying across menu transitions (NET-14, SES-11) -------------

## PBZ-122 (host): (A) a session in full swing on a generated arena with a hill (money, an upgrade,
## scores, a loot claim, this host counting down to a respawn); the client leaves mid-combat with a
## ball in the air, then this host abandons too: both out of the session with nothing of it left.
## (B) A new session of this host: the client joins and cancels while the match loads; the match runs
## on without it (no endless loading). (C) Back in the lobby, the client joins again: the next match
## starts fresh on both.
func _host_abandon_gen() -> bool:
	MatchPhases.test_timings["respawn"] = 30.0  # the host's countdown outlives its leave
	if not await _host_until_active(false, false): return false
	if not await _step("abandon: combat on a generated arena", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.world is GeneratedArena and WorldSync.players.size() == 2, 40):
		return false
	var mine := Session.local_user_id()
	var client := _other_user()
	if (await _mark_wait("ab_ready", 30)).strip_edges() != "1": return false
	var built := [Economy.host_credit(mine, 300), Economy.host_credit(client, 400), _inject_points(mine, 4), _inject_points(client, 6)]
	Builds.set_levels(client, HITS_LEVELS)
	var loot := Economy.host_claim_loot(client, MatchArena.serial, 0, 25)
	WorldSync.eliminate(mine, &"void")
	_log("abandon (A): credits and points %s, loot claim %s; %s; respawning %s" % [str(built), loot, Economy.describe(), str(Respawns.counting.keys())])
	if not built.all(func(b: bool) -> bool: return b): return false
	_mark("ab_state")
	var gone := await _step("abandon (A): the client left mid-combat: gone from the roster and the world, its ammunition, shot records and balls released here", func() -> bool:
			return (not Session.roster.has(client) and not WorldSync.players.has(client) and not Projectiles._ledgers.has(client)
				and not Markers._ammo.has(client) and Projectiles._flights.all(func(f: ProjectileFlight) -> bool: return f.user != client)), 30)
	var client_a := (await _mark_wait("ab_a_client", 30)).strip_edges()
	await Session.leave()
	if not await _step("abandon (A): this host abandoned the session: the main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20):
		return false
	await _step_quiet(func() -> bool: return MatchCleanup.session_residue().is_empty(), 5)  # the world frees at the end of a frame
	var residue := MatchCleanup.session_residue()
	_log("abandon (A): %s; the client left with: %s" % [MatchCleanup.describe(), client_a if client_a != "" else "nothing"])
	var ok := gone and residue.is_empty() and client_a == ""

	# (B) A new session; the client cancels while the match loads.
	DirAccess.remove_absolute(_dir().path_join("code.txt"))
	Session.host_lobby({name = "E2E abandon 2", public = false, capacity = 4, late_join = false})
	if not await _step("abandon (B): a new session's lobby, nothing of the last one", func() -> bool:
			return Session.state == Session.State.LOBBY and MatchCleanup.lobby_residue().is_empty(), 40): return false
	_write_code()
	_mark("ab_lobby2")
	if not await _step("abandon (B): the client in the new lobby", func() -> bool: return Session.roster.size() == 2, 60): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "": return false
	ok = await _step("abandon (B): the client cancelled while loading; the match runs on without it", func() -> bool:
			return not Session.roster.has(client) and _match_live() and WorldSync.players.size() == 1, 60) and ok
	var client_b := (await _mark_wait("ab_b_client", 30)).strip_edges()
	_log("abandon (B): %s; the client cancelled with: %s" % [MatchPhases.machine.describe(Session.host_msec()), client_b if client_b != "" else "nothing"])
	ok = ok and client_b == ""

	# (C) Back to the lobby; the client joins again; a fresh match.
	if Session.return_to_lobby() != "": return false
	ok = await _step("abandon (C): back in the lobby, nothing of the match left", func() -> bool:
			return Session.state == Session.State.LOBBY and MatchCleanup.lobby_residue().is_empty(), 10) and ok
	_mark("ab_lobby3")
	if not await _step("abandon (C): the client joined the lobby again", func() -> bool: return Session.roster.size() == 2, 60): return false
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "": return false
	ok = await _step("abandon (C): the next match starts fresh: no money, upgrade, cycle score, result, aura or endless flag", func() -> bool:
			return _match_live() and WorldSync.players.size() == 2 and MatchCleanup.fresh_match_residue().is_empty(), 60) and ok
	var client_c := (await _mark_wait("ab_c_client", 30)).strip_edges()
	_log("abandon (C): fresh here; the client's: %s" % (client_c if client_c != "" else "fresh"))
	ok = ok and client_c == ""
	Session.return_to_lobby()
	_mark("ab_done")
	return ok


## PBZ-122 (client): checks the host's session state, fires and leaves mid-combat; joins the host's
## next session and cancels while it loads; joins its lobby again for a fresh match.
func _client_abandon_gen() -> bool:
	if not await _client_until_active(false, false): return false
	if not await _step("abandon: combat on a generated arena", func() -> bool:
			return MatchPhases.phase() == PhaseMachine.Phase.COMBAT and WorldSync.world is GeneratedArena and WorldSync.local_player() != null, 40):
		return false
	var mine := Session.local_user_id()
	var host := _other_user()
	var me := WorldSync.local_player()
	me.input.scripted = true
	_mark("ab_ready", "1")
	if (await _mark_wait("ab_state", 60)) == "null": return false
	if not await _step("abandon (A): the session's state here: money, an upgrade, a score, the host's countdown", func() -> bool:
			return (Economy.money(mine) >= 400 and not Builds.levels_of(mine).is_empty() and ScoreLedger.points(mine) > 0
				and Respawns.is_respawning(host)), 10): return false
	var target: PlayerCharacter = WorldSync.players[host]
	var seq := await _fire_once(me, func() -> void: _aim_ballistic(me, target.global_position + Vector3.UP * CHAINS_TORSO))
	await Session.leave()
	if not await _step("abandon (A): left mid-combat (a ball in the air): the main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20):
		return false
	await _step_quiet(func() -> bool: return MatchCleanup.session_residue().is_empty(), 5)  # the world frees at the end of a frame
	var residue := MatchCleanup.session_residue()
	_log("abandon (A): fired %d, left; %s" % [seq, MatchCleanup.describe()])
	_mark("ab_a_client", ", ".join(residue))
	var ok := seq >= 0 and residue.is_empty()

	# (B) The host's new session: joined, then cancelled while the match loads.
	if (await _mark_wait("ab_lobby2", 90)) == "null": return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("abandon (B): joined the host's new session", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	Session.set_ready(true)
	if not await _step("abandon (B): the match is loading", func() -> bool:
			return Session.state == Session.State.STARTING or Session.state == Session.State.LOADING, 60): return false
	var during := str(Session.State.keys()[Session.state])
	await Session.leave()
	if not await _step("abandon (B): cancelled while loading: the main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20):
		return false
	await _step_quiet(func() -> bool: return MatchCleanup.session_residue().is_empty(), 5)
	residue = MatchCleanup.session_residue()
	_log("abandon (B): cancelled during %s; %s" % [during, MatchCleanup.describe()])
	_mark("ab_b_client", ", ".join(residue))
	ok = ok and residue.is_empty()

	# (C) The same lobby once the host is back in it: a fresh match.
	if (await _mark_wait("ab_lobby3", 90)) == "null": return false
	if Session.join_by_code(code) != "": return false
	if not await _step("abandon (C): joined the lobby again", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	Session.set_ready(true)
	if not await _step("abandon (C): the next match", func() -> bool: return _match_live() and WorldSync.local_player() != null, 60): return false
	var fresh := MatchCleanup.fresh_match_residue()
	_log("abandon (C): fresh match residue: %s; money %d, upgrades %d" % ["none" if fresh.is_empty() else ", ".join(fresh), Economy.money(mine),
		Builds.levels_of(mine).size()])
	_mark("ab_c_client", ", ".join(fresh))
	ok = ok and fresh.is_empty()
	if (await _mark_wait("ab_done", 60)) == "null": return false
	return ok
