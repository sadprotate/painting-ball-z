## Interface layout across window shapes (v1.1.0 Task 13). Runs the real app and, for each window
## size, opens every screen and checks that every visible control
## lies inside the window (controls inside scroll or clipping containers are checked through that
## container) and that buttons, lists and fields are not squeezed below their minimum size.
## The interface stretches with canvas_items/expand from 1152 × 648, so the layout depends only on
## the window's aspect ratio: 1280 × 720 stands for 1920 × 1080, 2560 × 1440, 3840 × 2160 and
## 7680 × 4320; 1680 × 720 for 2560 × 1080, 3440 × 1440, 3840 × 1600 and 5120 × 2160; 1792 × 504
## for 3840 × 1080, 5120 × 1440 and 7680 × 2160.
## Run: godot [--headless] --path . res://tests/probes/ui_layout_probe.tscn -- --profile=dev8 --provider=enet [--shots=<dir>]
## PBZ-126: also runs headless (no window opens): the root viewport takes each size and the layout
## is computed the same way, since it depends only on the stretched viewport; only the screenshots
## need a window. --shots saves one PNG of the lobby and of the match HUD per size (windowed only).
## Exit 0 = all checks passed.
extends Node

const SIZES := {
	"16:9": Vector2i(1280, 720), "16:10": Vector2i(1280, 800), "4:3": Vector2i(1024, 768), "5:4": Vector2i(1000, 800),
	"21:9": Vector2i(1680, 720), "32:9": Vector2i(1792, 504), "16:9 minimum": Vector2i(640, 360),
}

var _failures := PackedStringArray()
var _checked := 0
var _shots := ""


func _ready() -> void:
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 3600.0}  # PBZ-051: play at once (developer test timings)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.get_slice("=", 1)
	add_child(load("res://ui/app.tscn").instantiate())
	await _wait(2.0)
	var window := get_window()
	if DisplayServer.get_name() == "headless":
		_shots = ""  # nothing is rendered headless
	else:
		window.mode = Window.MODE_WINDOWED
	for label: String in SIZES:
		window.size = SIZES[label]
		await _wait(0.4)
		await _screens(label)
	_finish()


func _screens(size_label: String) -> void:
	var app := App.instance
	app.show_main_menu()
	await _wait(0.3)
	_check_all(size_label, "main menu")
	app.open_settings()
	await _wait(0.3)
	var settings: SettingsPanel = app._settings
	for c in Settings.visible_categories():
		settings.show_category(c.id)
		await _wait(0.15)
		_check_all(size_label, "settings: %s" % c.label)
	settings.queue_free()
	app._settings = null
	app.confirm_exit()
	await _wait(0.2)
	_check_all(size_label, "exit dialog")
	_clear_dialogs()
	app.show_host_screen()
	await _wait(0.3)
	_check_all(size_label, "host game")
	Session.open_browser()
	await _wait(0.5)
	_check_all(size_label, "join game")
	Session.close_browser()
	await _wait(0.3)
	app._show_progress("Loading match", "Cancel", "Loading the match world.", true)
	await _wait(0.2)
	_check_all(size_label, "loading")
	app.show_main_menu()
	Session.host_lobby({name = "Layout lobby with a long name", public = true, capacity = 8, late_join = true})
	await _until(func() -> bool: return Session.state == Session.State.LOBBY, 10.0)
	await _wait(0.5)
	_sample_groups()
	await _wait(0.4)
	_check_all(size_label, "lobby (groups, invitation, host controls)")
	_shot(size_label, "lobby")
	app.open_player_panel()
	await _wait(0.3)
	_check_all(size_label, "player management (lobby)")
	app._close_player_panel()
	for user_id in Session.roster.keys():
		if str(user_id).begins_with("layout-"):
			Session.roster.erase(user_id)
	Groups._host_reconcile()
	Session.set_ready(true)
	await _wait(0.2)
	MatchSetup.solo_cli = true  # PBZ-177: this probe starts alone (development-only solo start)
	Session.start_match()
	await _until(func() -> bool: return Session.state == Session.State.ACTIVE, 30.0)
	await _wait(1.0)
	var hud := app.hud()
	if hud:
		hud.chat.open()
		await _wait(0.2)
		_check_all(size_label, "match HUD with chat open")
		await _check_hud_overlap(size_label, hud)
		hud.chat.close()
		await _check_respawn_cues(size_label, hud)
	var overlay := _find(app, "DiagnosticsOverlay") as DiagnosticsOverlay
	if overlay:
		# PBZ-152: every page and part the key steps through fits the window.
		overlay.advance()
		await _wait(0.4)
		var steps := 0
		while overlay.visible and steps < 24:
			overlay.refresh()
			await _wait(0.1)
			_check_all(size_label, "F3 diagnostics: %s %d/%d" % [DiagnosticsOverlay.PAGES[overlay.page], overlay.part + 1, overlay.parts])
			if steps == 0:
				_shot(size_label, "match")
				if size_label == "16:9":
					print("  F3 overview in a match:\n    " + "\n    ".join(overlay.page_lines(0)))
			overlay.advance()
			steps += 1
		if overlay.visible:
			_fail("%s · F3 diagnostics" % size_label, "still shown after %d presses" % steps)
			overlay.advance()
	# PBZ-153: the F5 developer menu (with its D-pad focus) and the F4 inspection panel fit the window.
	# PBZ-154: with the arena report in its output and a typed seed in its field.
	var tools := DevTools.instance()
	if tools:
		tools.toggle_menu()
		await _wait(0.4)
		if DevMenu.is_open():
			DevMenu.current().set_input("seed_test", "a long seed phrase typed by a developer")
			DevMenu.current().activate("arena_report")
			await _wait(0.2)
			if size_label == "16:9":
				print("  F5 arena report:
    " + "
    ".join(tools.output))
		_check_all(size_label, "F5 developer menu")
		if DevMenu.is_open():
			DevMenu.current().close()
		await _wait(0.2)
		tools.toggle_inspector()
		await _wait(0.5)
		_check_all(size_label, "F4 inspection")
		if size_label == "16:9" and is_instance_valid(tools.inspector):
			print("  F4 inspection in a match:\n    " + "\n    ".join(tools.inspector.lines()))
		tools.toggle_inspector()
	app._open_escape_menu()
	await _wait(0.3)
	_check_all(size_label, "escape menu")
	app._close_escape_menu()
	app.open_player_panel()
	await _wait(0.3)
	_check_all(size_label, "player management (match)")
	app._close_player_panel()
	# PBZ-129: the shop panel. The probe's round lasts an hour, so the phase is set to the shop for
	# this check only (the panel reads it; nothing else runs in that time) and put back.
	var phase := MatchPhases.machine.phase
	MatchPhases.machine.phase = PhaseMachine.Phase.SHOP
	ShopPanel.open()
	await _wait(0.5)
	_check_all(size_label, "shop")
	app.open_player_panel()
	await _wait(0.3)
	_check_all(size_label, "scoreboard over the shop")
	app._close_player_panel()
	if ShopPanel.is_open():
		ShopPanel.current().close()
	await _wait(0.1)
	# PBZ-138: the round's overview over the generated arena (the phase set by hand for this check
	# only, like the shop; the HUD opens the panel), its card, clock and hint apart from the chat;
	# then the loading screen between rounds, shown on its own over the match.
	MatchPhases.machine.phase = PhaseMachine.Phase.OVERVIEW
	await _wait(0.6)
	_check_all(size_label, "round overview")
	var intro := CinematicPanel.current()
	if intro != null and hud != null:
		var apart := _apart({card = intro._card, clock = intro._clock, hint = intro._hint, chat = hud.chat})
		hud.chat.open()
		await _wait(0.2)
		apart.append_array(_apart({card = intro._card, clock = intro._clock, hint = intro._hint, chat = hud.chat}))
		apart.append_array(_apart({card = intro._card, top_bar = intro._top}))
		apart.append_array(_apart({card = intro._card, bottom_bar = intro._bottom}))
		# The longest card: a long name, the fallback note (PBZ-164), every hazard and movement feature,
		# loot and the feedback line.
		var longest: Array[Dictionary] = [{label = "NOTE", value = GenResult.FALLBACK_NOTICE}, {label = "BIOME", value = "Grassland"}, {label = "LAYOUT", value = "Rolling hills"},
			{label = "SIZE", value = "Medium · 120 m"}, {label = "GRAVITY", value = "High · ×1.5"}, {label = "OBJECTIVE", value = "3 hills · hold them to score"},
			{label = "HAZARDS", value = "Lava ×4 · Collapsing bridges ×3 · Wind ×2 · Fans ×2 · Ice ×2 · Water ×2"},
			{label = "MOVEMENT", value = "Launch pads ×3 · Moving platforms ×3 · Portals ×2"},
			{label = "LOOT", value = "Money ×12 · Chests ×4 · Hidden loot to find"}]
		intro.show_facts("Wildflower Archipelago", longest)
		intro.show_feedback("Seed copied. Paste it in the seed library to play this arena again.")
		await _wait(0.2)
		for part: Dictionary in [{card = intro._card, top_bar = intro._top}, {card = intro._card, bottom_bar = intro._bottom},
				{card = intro._card, clock = intro._clock, hint = intro._hint, chat = hud.chat}]:
			for problem in _apart(part):
				apart.append("longest card: " + problem)
		hud.chat.close()
		_checked += 1
		if apart.is_empty():
			print("PASS %s · overview card between the bars, apart from the chat, clock and hint, also at its longest" % size_label)
		else:
			_fail("%s · overview" % size_label, "; ".join(apart))
		_shot(size_label, "overview")
	else:
		_fail("%s · overview" % size_label, "the overview did not open")
	MatchPhases.machine.phase = phase
	await _wait(0.2)
	var loading_screen := ArenaLoadingPanel.new()
	app.overlay_layer().add_child(loading_screen)
	await _wait(0.3)
	_check_all(size_label, "loading between rounds")
	# Its longest case: eight players with long names and the longest states, the longest wait.
	loading_screen.set_process(false)
	var states := ["READY", "RECEIVING THE LAYOUT", "LATE · JOINS WHEN LOADED", "AWAY · PLACE KEPT", "GENERATING", "CHECKING", "FAILED", "LOADING"]
	var many: Array[Dictionary] = []
	for i in 8:
		many.append({user = "x%d" % i, name = "Maximilian Longname %d" % i, color = Color.from_hsv(i / 8.0, 0.7, 0.9), state = "loading", text = states[i]})
	loading_screen._roster.show_rows(many)
	loading_screen._seed.text = "SEED WWWW-WWWW-WWWWW"
	loading_screen._wait.text = "Waiting for Maximilian Longname 1 (receiving the layout), Maximilian Longname 2 (generating). The round starts without anyone still loading in 45 s; they join as soon as their arena is ready."
	await _wait(0.2)
	_check_all(size_label, "loading between rounds (eight long names)")
	loading_screen.queue_free()
	await _wait(0.1)
	await _check_results(size_label)
	await _check_seed_screens(size_label)
	Session.leave()
	await _until(func() -> bool: return Session.state == Session.State.MAIN_MENU, 15.0)
	await _wait(0.3)


## Fake players (no connection) filling the lobby's groups controls: teams, colours, a party, an
## invitation from another party and host controls.
func _sample_groups() -> void:
	var me := Session.local_user_id()
	var names := ["Sample Player Name", "Ann", "Bo", "Cyrus Longname", "Dee"]
	for i in names.size():
		Session._add_roster_entry("layout-%d" % i, 20 + i, names[i], false)
	Groups._host_reconcile()
	Groups._host_request(me, Groups.Op.CREATE_PARTY, null, null)
	Groups._host_request(me, Groups.Op.INVITE, "layout-1", null)
	Groups._host_request("layout-1", Groups.Op.RESPOND, Groups.party_of(me), true)
	Groups._host_request("layout-2", Groups.Op.INVITE, me, null)
	Groups._host_request("layout-3", Groups.Op.INVITE, me, null)
	Session.send_chat("A team message to check the layout.", "team")


# --- Checks -------------------------------------------------------------------------------------

func _check_all(size_label: String, screen: String) -> void:
	var view := get_viewport().get_visible_rect().grow(1.0)
	var bad := PackedStringArray()
	for node in get_tree().root.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.is_visible_in_tree() or _clipped_inside(control) or control is Container and control.get_child_count() == 0:
			continue
		if not (control is BaseButton or control is LineEdit or control is Label or control is Range or control is ItemList
				or control is Tree or control is RichTextLabel or control is ScrollContainer or control is PanelContainer):
			continue
		if control.size.x <= 0.0 and control.size.y <= 0.0:
			continue
		var rect := control.get_global_rect()
		if not view.encloses(rect):
			bad.append("%s outside the window (%s)" % [_describe(control), rect])
		elif (control is BaseButton or control is LineEdit or control is Range) and \
				(control.size.x + 0.5 < control.get_combined_minimum_size().x or control.size.y + 0.5 < control.get_combined_minimum_size().y):
			bad.append("%s squeezed (%s < %s)" % [_describe(control), control.size, control.get_combined_minimum_size()])
	_checked += 1
	if bad.is_empty():
		print("PASS %s · %s" % [size_label, screen])
	else:
		_fail("%s · %s" % [size_label, screen], "; ".join(bad.slice(0, 4)) + (" (+%d more)" % (bad.size() - 4) if bad.size() > 4 else ""))
	_check_focus(size_label, screen)


## PBZ-142 (UI-03): in the top-most menu (App.top_menu; not the match HUD), every visible, enabled
## control that takes keyboard or controller focus can be reached from the menu's first one with the
## four directions alone (the D-pad and arrow keys), and no direction leads out of the menu into a
## screen or panel behind it (App focus containment).
func _check_focus(size_label: String, screen: String) -> void:
	var top := App.instance.top_menu()
	if top == null or top == App.instance.hud():
		return
	var found := _focus_problems(top)
	if int(found.count) == 0:
		return
	var missing: PackedStringArray = found.missing
	var leaks: PackedStringArray = found.leaks
	_checked += 1
	var what := "%s · focus (%s)" % [size_label, screen]
	if leaks.is_empty() and missing.is_empty():
		print("PASS %s: %d controls reachable with the D-pad, none outside" % [what, int(found.count)])
	else:
		var problems := PackedStringArray()
		if not missing.is_empty():
			problems.append("unreachable: " + ", ".join(missing.slice(0, 4)) + (" (+%d)" % (missing.size() - 4) if missing.size() > 4 else ""))
		if not leaks.is_empty():
			problems.append("leaves the menu: " + ", ".join(leaks.slice(0, 3)))
		_fail(what, "; ".join(problems))


## {count, missing, leaks}: the menu's focusable controls, those the four directions never reach from
## the first one, and the moves that leave the menu.
func _focus_problems(top: Control) -> Dictionary:
	var focusable: Array[Control] = []
	_collect_focusable(top, focusable)
	var missing := PackedStringArray()
	var leaks := PackedStringArray()
	if focusable.is_empty():
		return {count = 0, missing = missing, leaks = leaks}
	var seen := {focusable[0]: true}
	var queue: Array[Control] = [focusable[0]]
	while not queue.is_empty():
		var control: Control = queue.pop_front()
		for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			var next := control.find_valid_focus_neighbor(side)
			if next == null:
				continue
			if next != top and not top.is_ancestor_of(next):
				leaks.append("%s -> %s" % [_describe(control), _describe(next)])
				continue
			if not seen.has(next):
				seen[next] = true
				queue.append(next)
	for control in focusable:
		if not seen.has(control):
			missing.append(_describe(control))
	if not missing.is_empty() and OS.get_environment("PBZ_FOCUS_DEBUG") == "1":
		for control: Control in seen:
			var sides := PackedStringArray()
			for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
				var next := control.find_valid_focus_neighbor(side)
				sides.append(_describe(next) if next != null else "-")
			print("FOCUSDBG %s @%s: %s" % [_describe(control), control.get_global_rect(), " | ".join(sides)])
		for control in focusable:
			if not seen.has(control):
				print("FOCUSDBG missing %s @%s" % [_describe(control), control.get_global_rect()])
	return {count = focusable.size(), missing = missing, leaks = leaks}


func _collect_focusable(node: Node, out: Array[Control]) -> void:
	var control := node as Control
	if control != null:
		if not control.is_visible_in_tree():
			return
		if control.get_focus_mode_with_override() == Control.FOCUS_ALL and not (control is BaseButton and (control as BaseButton).disabled):
			out.append(control)
	for child in node.get_children():
		_collect_focusable(child, out)


## PBZ-130: the HUD's plates, the open chat and the warning line never cover each other; PBZ-131:
## nor do the longest announcement banner (with a name) and the chain meter; PBZ-148: nor does a full
## kill feed with long names (or it hides when the window is too narrow). With the chat open the
## aiming aids under the crosshair (warning, chain) hide; with it closed they show apart from the rest.
func _check_hud_overlap(size_label: String, hud: MatchHud) -> void:
	var st := hud.status
	var fb := hud.feedback
	st.set_process(false)
	fb.set_process(false)
	st.warning.text = "HOPPER EMPTY · R TO RELOAD"
	fb.announcer.reset()
	fb.announcer.push_line("TRIPLE KILL + RING OUT + SHUTDOWN + REVENGE", "Maximilian Longname", 9, Time.get_ticks_msec(), &"ring_out")
	fb.announcer.chain_hits = 4
	fb.announcer.chain_heads = 2
	fb._show_banner()
	fb._show_chain()
	var me := Session.local_user_id()
	var roster_saved := Session.roster.duplicate(true)
	Session.roster["probe-long"] = {user_id = "probe-long", name = "Maximilian Longname", order = 90}
	hud.kill_feed.clear()
	for i in KillFeed.MAX_LINES:
		hud.kill_feed.add(me if i % 2 == 0 else "probe-long", "probe-long" if i % 2 == 0 else me, [&"hits", &"headshots", &"void", &"lava"][i])
	await get_tree().create_timer(HitFeedbackView.PUNCH_SEC + 0.1).timeout
	var parts := {clock = st._clock_plate, score = st._score_plate, gear = st._gear_plate, move = st._move_plate, chat = hud.chat,
		banner = fb._banner}
	_with_feed(parts, hud.kill_feed)
	var bad := _apart(parts)
	bad.append_array(_feed_problems(hud.kill_feed))
	if st.warning.is_visible_in_tree() or fb._chain_box.is_visible_in_tree():
		bad.append("warning or chain shown while the chat is open")
	hud.chat.close()
	await get_tree().process_frame
	await get_tree().process_frame
	fb._show_chain()  # laid out as in play (this view's own processing is paused here; PBZ-148: the feed is top left)
	var closed := {clock = st._clock_plate, score = st._score_plate, gear = st._gear_plate, move = st._move_plate,
		warning = st.warning, banner = fb._banner, chain = fb._chain_box}
	_with_feed(closed, hud.kill_feed)
	bad.append_array(_apart(closed))
	hud.kill_feed.clear()
	Session.roster = roster_saved
	hud.chat.open()
	fb.announcer.reset()
	fb._show_banner()
	fb._show_chain()
	st.warning.text = ""
	st.set_process(true)
	fb.set_process(true)
	_checked += 1
	if bad.is_empty():
		print("PASS %s · HUD plates apart" % size_label)
	else:
		_fail("%s · HUD plates apart" % size_label, ", ".join(bad))


## PBZ-139: the respawn countdown (ring, number, caption) and then the protection badge stay apart
## from the status plates and a long death notice; the crosshair hides while the respawn view shows
## and the player's camera is back after it.
func _check_respawn_cues(size_label: String, hud: MatchHud) -> void:
	var me := Session.local_user_id()
	var st := hud.status
	var cues := hud.respawn
	hud.show_notice("Maximilian Longname knocked you into the lava.")
	Respawns._start_local(me, Time.get_ticks_msec() + 60000)
	await _wait(0.3)
	var bad := _apart({clock = st._clock_plate, score = st._score_plate, gear = st._gear_plate, move = st._move_plate, notice = hud._notice,
		number = cues._number, caption = cues._caption})
	for part: Control in [st._clock_plate, st._score_plate, hud._notice, cues._caption]:
		if part.is_visible_in_tree() and part.get_global_rect().intersects(cues.ring_rect()):
			bad.append("ring overlaps %s" % part.name)
	if hud._crosshair.visible or cues.camera == null or get_viewport().get_camera_3d() != cues.camera:
		bad.append("crosshair shown or respawn view missing")
	_shot(size_label, "respawn")
	Respawns._end_local(me, false)
	Respawns._protect_local(me, Time.get_ticks_msec() + 60000)
	await _wait(0.3)
	bad.append_array(_apart({clock = st._clock_plate, score = st._score_plate, gear = st._gear_plate, move = st._move_plate, notice = hud._notice,
		badge = cues._badge}))
	if cues.camera != null or get_viewport().get_camera_3d() != RespawnCues.player_camera():
		bad.append("the player's camera is not back")
	Respawns._unprotect_local(me)
	await _wait(0.1)
	_checked += 1
	if bad.is_empty():
		print("PASS %s · respawn countdown and protection badge apart from the plates and notice" % size_label)
	else:
		_fail("%s · respawn cues" % size_label, ", ".join(bad))


## PBZ-140: the round results and the final results at their fullest, in free-for-all and in team
## play with four teams: eight players with long names, every award (one shared by all eight), the
## session totals after two cycles. The probe's round is settled by hand: its session ends right after.
func _check_results(size_label: String) -> void:
	var added: Array[String] = []
	for i in 7:
		var id := "layout-r%d" % i
		Session._add_roster_entry(id, 40 + i, "Maximilian Longname %d" % i, false)
		added.append(id)
	var users: Array[String] = []
	users.assign(Session.roster.keys())
	for i in users.size():
		var row := ScoreLedger._row(users[i])
		for stat in ScoreLedger.STATS:
			row[stat] = 100 + i
			row[ScoreLedger.STATS + stat] = 10000 + i * 7
		row[ScoreLedger.STATS + ScoreLedger.Stat.KILLS] = 999  # one award shared by all eight
		row[ScoreLedger.STATS + ScoreLedger.Stat.BEST_AURA] = BalanceIds.AuraTier.SUPER_GOD_MAN
		ScoreLedger.rows[users[i]] = row
	var phase := MatchPhases.machine.phase
	var teams_were := Groups.config.teams_enabled
	var saved_teams := Groups.teams.duplicate()
	ScoreLedger.host_settle_round(GameState.round_id())
	CycleResults.host_finalize()
	CycleResults.host_finalize()  # two cycles: the session totals show
	for team_play: bool in [false, true]:
		Groups.config.teams_enabled = team_play
		if team_play:
			for i in users.size():
				Groups.teams[users[i]] = i % 4
			ScoreLedger.teams.clear()
			for team in 4:
				ScoreLedger.teams[team] = PackedInt32Array([1000 + team, 20000 + team, 3])
			CycleResults.host_finalize()
		var mode := "team play" if team_play else "free-for-all"
		MatchPhases.machine.phase = PhaseMachine.Phase.RESULTS
		await _wait(0.6)
		if RoundResultsPanel.current() == null or RoundResultsPanel.current().row_count() != 8:
			_fail("%s · round results (%s)" % [size_label, mode], "not shown with eight players")
		else:
			_check_all(size_label, "round results, eight long names (%s)" % mode)
			_shot(size_label, "round_results_" + mode.replace(" ", "_"))
		MatchPhases.machine.phase = PhaseMachine.Phase.CYCLE_RESULTS
		await _wait(0.8)
		var panel := FinalResultsPanel.current()
		if panel == null or panel.award_count() != FinalAwards.AWARDS.size() or panel.player_rows() != 8 or not panel._session_title.visible:
			_fail("%s · final results (%s)" % [size_label, mode], "not shown with eight players, every award and the session totals")
		else:
			_check_all(size_label, "final results, eight long names, every award, session totals (%s)" % mode)
			_shot(size_label, "final_results_" + mode.replace(" ", "_"))
	MatchPhases.machine.phase = phase
	Groups.config.teams_enabled = teams_were
	Groups.teams = saved_teams
	for id in added:
		Session.roster.erase(id)
	await _wait(0.3)


## PBZ-141: the seed library at its fullest (40 entries with 40-character names, the in-match strip,
## an import result with errors, the host's rotation of 10 maps each with a warning) and the endless
## configuration's three pages at the cycle results. The rotation page is shown with the lobby
## state set by hand for the check only.
func _check_seed_screens(size_label: String) -> void:
	await _check_seed_screens_once(size_label, false)
	# PBZ-142: the same screens and the settings window with a controller active (its button hints).
	InputDevices.using_controller = true
	InputDevices.prompts_changed.emit()
	await _check_seed_screens_once(size_label, true)
	App.instance.open_settings()
	await _wait(0.5)
	_check_all(size_label, "settings with a controller (button hints)")
	var settings := App.instance.top_menu() as SettingsPanel
	if settings != null:
		settings._close()
	InputDevices.using_controller = false
	InputDevices.prompts_changed.emit()
	await _wait(0.3)


func _check_seed_screens_once(size_label: String, controller: bool) -> void:
	var mode := " (controller)" if controller else ""
	var file := Profile.data_dir.path_join("layout_seed_library.json")
	DirAccess.remove_absolute(file)
	var lib := SeedLibrary.new(file)
	lib.load_file()
	var older_slots: Array[PackedByteArray] = []
	for i in 40:
		var d := GenDescriptor.create(880000 + i, 2 + i % 7)
		if i < 10:
			d.version = GenDescriptor.CURRENT_VERSION + 1
			older_slots.append(d.to_bytes())
		lib.add(SeedLibrary.new_entry(d, "Maximilian's Wonderful Floating Arena %02d" % i,
			{biome = "grassland", family = "islands", size = 99999, gravity = 0.1, spawns = 8}))
	lib.save_file()
	var panel := SeedLibraryPanel.new()
	panel.library = lib
	App.instance.overlay_layer().add_child(panel)
	await _wait(0.6)
	panel.select(lib.ordered_ids()[0])
	_check_all(size_label, "seed library, 40 long names, arena page" + mode)
	if not controller:
		_shot(size_label, "seed_library")
	panel.show_page(SeedLibraryPanel.Page.IMPORT)
	panel._import_text.text = "PBZ-BAD1\nPBZ-BAD2\nnot a token\nPBZ-BAD3"
	panel.import_pasted()
	await _wait(0.2)
	_check_all(size_label, "seed library, import page with errors" + mode)
	var state := Session.state
	Session.state = Session.State.LOBBY
	panel._slots = older_slots
	panel.show_page(SeedLibraryPanel.Page.ROTATION)
	await _wait(0.2)
	if panel.page != SeedLibraryPanel.Page.ROTATION or panel._slot_list.item_count != 10 or not panel._warnings.visible:
		_fail("%s · seed library rotation" % size_label, "not shown with 10 maps and their warnings")
	else:
		_check_all(size_label, "seed library, rotation page with 10 warned maps" + mode)
	Session.state = state
	panel.close()
	await _wait(0.2)
	# The endless configuration at the cycle results (finalized by _check_results).
	var phase := MatchPhases.machine.phase
	MatchPhases.machine.phase = PhaseMachine.Phase.CYCLE_RESULTS
	App.instance.open_endless_config()
	await _wait(0.6)
	var config := EndlessConfigPanel.current()
	if config == null:
		_fail("%s · endless configuration" % size_label, "not opened at the cycle results")
	else:
		config.library = lib
		config._fill_library()
		for source in EndlessConfigPanel.SOURCE_NAMES.size():
			config.choose(source)
			if source == EndlessConfigPanel.Source.ENTERED:
				config._seed_edit.text = lib.entries[0].token
				config._refresh()
			await _wait(0.2)
			_check_all(size_label, "endless configuration, %s%s" % [EndlessConfigPanel.SOURCE_NAMES[source].to_lower(), mode])
		if not controller:
			_shot(size_label, "endless_config")
		# PBZ-142: a negative control of the focus check and of the App's containment: with the final
		# results behind it focusable again, the D-pad leaves the configuration for their buttons.
		var behind := FinalResultsPanel.current()
		if behind != null and size_label == "16:9" and not controller:
			behind.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_ENABLED
			var leaked := _focus_problems(config)
			behind.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
			var contained := _focus_problems(config)
			_checked += 1
			if (leaked.leaks as PackedStringArray).is_empty() or not (contained.leaks as PackedStringArray).is_empty():
				_fail("focus containment", "expected leaks without containment (%d) and none with it (%d)" % [(leaked.leaks as PackedStringArray).size(), (contained.leaks as PackedStringArray).size()])
			else:
				print("PASS focus containment: without it the D-pad leaves for the panel behind (%d moves, e.g. %s); with it none" % [(leaked.leaks as PackedStringArray).size(), (leaked.leaks as PackedStringArray)[0]])
		config.close()
	MatchPhases.machine.phase = phase
	await _wait(0.3)
	DirAccess.remove_absolute(file)


## The names of the parts in `parts` that are hidden or cover another part.
## PBZ-148: the kill feed joins `parts` while it shows (it hides itself only when the window leaves
## it too little room, _feed_problems).
static func _with_feed(parts: Dictionary, feed: KillFeed) -> void:
	if feed.visible:
		parts["feed"] = feed


static func _feed_problems(feed: KillFeed) -> PackedStringArray:
	var bad := PackedStringArray()
	if not feed.visible and feed.room() >= KillFeed.MIN_WIDTH:
		bad.append("kill feed hidden with %.0f px of room" % feed.room())
	elif feed.visible and feed.get_global_rect().end.x > feed.get_viewport_rect().size.x:
		bad.append("kill feed beyond the window")
	return bad


func _apart(parts: Dictionary) -> PackedStringArray:
	var names := parts.keys()
	var bad := PackedStringArray()
	for i in names.size():
		var a := parts[names[i]] as Control
		if a == null or not a.is_visible_in_tree():
			bad.append("%s not shown" % names[i])
			continue
		for j in range(i + 1, names.size()):
			var b := parts[names[j]] as Control
			if b != null and b.is_visible_in_tree() and a.get_global_rect().intersects(b.get_global_rect()):
				bad.append("%s overlaps %s" % [names[i], names[j]])
	return bad


## Inside a scroll container or a clipping parent: that ancestor is checked instead.
static func _clipped_inside(control: Control) -> bool:
	var parent := control.get_parent()
	while parent is Control:
		if parent is ScrollContainer or (parent as Control).clip_contents:
			return true
		parent = parent.get_parent()
	return false


static func _describe(control: Control) -> String:
	var text := ""
	if control is Button:
		text = (control as Button).text
	elif control is Label:
		text = (control as Label).text.left(30)
	return "%s%s" % [control.get_class(), " \"%s\"" % text if text != "" else " %s" % control.name]


func _clear_dialogs() -> void:
	for child in App.instance.dialog_layer().get_children():
		child.queue_free()


func _find(root: Node, cls: String) -> Node:
	for node in root.find_children("*", "", true, false):
		if node.get_script() and (node.get_script() as Script).get_global_name() == cls:
			return node
	return null


func _shot(size_label: String, what: String) -> void:
	if _shots == "":
		return
	var image := get_viewport().get_texture().get_image()
	var path := _shots.path_join("%s_%s.png" % [what, size_label.replace(":", "x").replace(" ", "_")])
	image.save_png(path)


func _fail(what: String, detail: String) -> void:
	_failures.append(what)
	print("FAIL %s: %s" % [what, detail])


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _until(condition: Callable, timeout: float) -> void:
	var start := Time.get_ticks_msec()
	while not condition.call() and Time.get_ticks_msec() - start < timeout * 1000.0:
		await get_tree().process_frame


func _finish() -> void:
	print("UI_LAYOUT %d screens checked, %d failures %s" % [_checked, _failures.size(), _failures])
	get_tree().quit(0 if _failures.is_empty() else 1)
