class_name App
extends Node
## Main scene. Owns the UI layers, switches screens from Session state, loads the match world,
## manages cursor capture, settings/escape overlays, dialogs and graceful exit.
## Screens never pause the tree: the multiplayer session keeps running behind every menu.

static var instance: App

const MainMenuScreen := preload("res://ui/screens/main_menu.gd")
const HostScreen := preload("res://ui/screens/host_screen.gd")
const JoinScreen := preload("res://ui/screens/join_screen.gd")
const LobbyScreen := preload("res://ui/screens/lobby_screen.gd")
const ProgressScreen := preload("res://ui/screens/progress_screen.gd")
## Exiting waits for leaving the session; a host first hands the session over (recovery.md).
const EXIT_LEAVE_LIMIT_MSEC := 9000

var _world_root: Node3D
var _background: ColorRect
var _screen_holder: Control
var _overlay: Control
var _dialogs: Control
var _screen: Control
var _screen_kind := ""
var _world: Node
var _loader: ArenaLoader  # PBZ-088: the world being built (null = none)
var _awaiting_arena := false  # PBZ-088: a generated match load waits for its arena record
var _arena_serial := 0  # PBZ-179: the arena the world being loaded is for (0: the match load)
var _escape_menu: EscapeMenu
var _settings: SettingsPanel
var _player_panel: PlayerManagementPanel
var _consent_open := false
var _exiting := false
var _modal_panels := 0
var _recovery: RecoveryOverlay
var _focus_key := ""  # PBZ-142: the layers and top-most menu the focus containment was set for


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	get_tree().auto_accept_quit = false
	AppLog.info("app", "Starting %s · balance %s." % [Product.build_info(), Balance.describe()])
	var title := Product.title()
	if Profile.is_dev_profile():
		title += " [%s]" % Profile.display_name()
	get_window().title = title
	VideoSettings.apply_all()
	GraphicsSettings.apply_all()
	_world_root = Node3D.new()
	_world_root.name = "World"
	add_child(_world_root)
	var ui_layer := _layer(1)
	_background = ColorRect.new()
	_background.color = Product.menu_background_color()
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_layer.add_child(_background)
	var picture := Product.menu_background()
	if picture:
		var rect := TextureRect.new()
		rect.texture = picture
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_background.add_child(rect)
	else:
		_background.add_child(MenuBackdrop.new())  # PBZ-126: drawn sky backdrop (presentation.md "Menu screens")
		_background.add_child(MenuScene.new())  # PBZ-125: the live islands scene over it (presentation.md "Main-menu scene")
	_screen_holder = _full_rect_holder(ui_layer)
	_overlay = _full_rect_holder(_layer(5))
	_recovery = RecoveryOverlay.new()
	_layer(7).add_child(_recovery)
	_dialogs = _full_rect_holder(_layer(10))
	_layer(20).add_child(DiagnosticsOverlay.new())
	if DevTools.enabled():  # PBZ-153: developer mode (editor/debug runs, or `-- --dev-tools`)
		add_child(DevTools.new())
	Session.recovery_node.transfer_offered.connect(_on_transfer_offered)
	Session.recovery_node.transfer_finished.connect(func(_ok: bool, text: String) -> void: Session.local_notice(text))
	Session.state_changed.connect(_on_session_state)
	Session.state_changed.connect(func(_s: Session.State) -> void: ShopPanel.sync())
	MatchPhases.phase_changed.connect(func(_p: PhaseMachine.Phase, _q: PhaseMachine.Phase) -> void: ShopPanel.sync())  # PBZ-129
	MatchArena.arena_requested.connect(_on_arena_requested)
	MatchArena.arena_changed.connect(_on_arena_known)
	_on_session_state(Session.state)
	if Profile.startup_error != "":
		ModalDialog.ask(_dialogs, "Profile", Profile.startup_error, ["OK"])
	if Product.voice_enabled() and VoiceSelfTest.requested():  # PBZ-009: no microphone use without voice
		# Diagnostic (communication.md "Voice self-test"): EOS voice round trip on this PC.
		var test := VoiceSelfTest.new()
		test.finished.connect(func(passed: bool, summary: String) -> void:
			var repair := "" if passed or Voice.transport == null else Voice.transport.repair_action()
			var choice: String = await ModalDialog.ask(_dialogs, "Voice self-test: %s" % ("PASS" if passed else "FAIL"), summary,
				["OK"] if repair == "" else [repair, "OK"])
			if repair != "" and choice == repair:
				VoiceRepair.run(_dialogs))
		add_child(test)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--smoke-exit="):
			# Test aid: start normally, then leave through the regular exit path after N seconds.
			get_tree().create_timer(arg.get_slice("=", 1).to_float()).timeout.connect(quit_app)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_app()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_update_mouse()


func _unhandled_input(event: InputEvent) -> void:
	if Session.state != Session.State.ACTIVE:
		return
	# Escape / Menu toggles the in-game menu; B (ui_cancel) also closes it.
	if event.is_action_pressed("pause_menu") or (_escape_menu and event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		if _escape_menu:
			_close_escape_menu()
		else:
			_open_escape_menu()
	elif event.is_action_pressed("player_management") and gameplay_input_allowed():
		get_viewport().set_input_as_handled()
		open_player_panel()
	elif event is InputEventMouseButton and event.pressed:
		_update_mouse()


# --- Navigation -----------------------------------------------------------------------------

func show_main_menu() -> void:
	_show(MainMenuScreen, "main")


func show_host_screen() -> void:
	if Session.state == Session.State.MAIN_MENU:
		_show(HostScreen, "host")


func dialog_layer() -> Control:
	return _dialogs


## The in-match HUD, or null outside a match.
func hud() -> MatchHud:
	return _screen as MatchHud if _screen_kind == "match" and is_instance_valid(_screen) else null


## Layer for in-match overlay panels (e.g. readable signs); see push_modal_panel().
func overlay_layer() -> Control:
	return _overlay


func open_settings() -> void:
	if _settings:
		return
	_settings = SettingsPanel.new()
	# B06-U05: the Escape menu behind Settings is hidden meanwhile, so controller and keyboard
	# focus cannot move into it (e.g. onto Show Code).
	if is_instance_valid(_escape_menu):
		_escape_menu.visible = false
	_settings.closed.connect(func() -> void:
		_settings = null
		if is_instance_valid(_escape_menu):
			_escape_menu.visible = true
		_update_mouse())
	_overlay.add_child(_settings)
	_update_mouse()


## PBZ-141: the seed library (main menu, lobby, in-game menu); one at a time, over the screen and
## the match (the in-game menu closes first, as for the player panel).
func open_seed_library() -> void:
	if SeedLibraryPanel.is_open():
		return
	_close_escape_menu()
	_overlay.add_child(SeedLibraryPanel.new())
	_update_mouse()


## PBZ-141: the host's endless arena configuration (the final results' and the player panel's
## Endless Arena and New Endless Arena) while it applies (EndlessConfigPanel.wanted).
func open_endless_config() -> void:
	if EndlessConfigPanel.is_open() or not EndlessConfigPanel.wanted():
		return
	_close_escape_menu()
	_close_player_panel()
	_overlay.add_child(EndlessConfigPanel.new())
	_update_mouse()


func confirm_exit() -> void:
	var in_session := Session.state != Session.State.MAIN_MENU and Session.state != Session.State.FAILED
	var choice := await ModalDialog.ask(_dialogs, "Exit game", "Exit %s?%s" % [Product.game_name(),
		"\nYou will leave the current session." if in_session else ""], ["Exit", "Cancel"])
	if choice == "Exit":
		quit_app()


## Leaves any session (bounded wait), then quits. Online shuts the provider down on exit.
func quit_app() -> void:
	if _exiting:
		return
	_exiting = true
	Session.exiting = true
	AppLog.info("app", "Exiting.")
	if not (Session.state in [Session.State.MAIN_MENU, Session.State.DISCOVERY, Session.State.FAILED]):
		var done := [false]
		var leave := func() -> void:
			await Session.leave()
			done[0] = true
		leave.call()
		var started := Time.get_ticks_msec()
		while not done[0] and Time.get_ticks_msec() - started < EXIT_LEAVE_LIMIT_MSEC:
			await get_tree().process_frame
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit()


func _on_session_state(state: Session.State) -> void:
	_close_player_panel()
	if state != Session.State.ACTIVE:
		_close_escape_menu()
	match state:
		Session.State.MAIN_MENU:
			show_main_menu()
		Session.State.DISCOVERY:
			_show(JoinScreen, "join")
		Session.State.CREATING:
			_show_progress("Creating lobby", "Cancel", "Creating the lobby with %s." % Online.provider.get_provider_name())
		Session.State.JOINING:
			_show_progress("Joining lobby", "Cancel", "Finding the lobby and connecting to the host (peer-to-peer).")
		Session.State.LOBBY:
			_unload_world()
			_show(LobbyScreen, "lobby")
			_ask_voice_consent.call_deferred()
		Session.State.STARTING, Session.State.LOADING:
			_close_player_panel()
			_show_progress("Loading match", "Cancel", "", true)
			if is_instance_valid(_world) and _loader == null:
				_unload_world()  # host restart: drop the old match, load a fresh one
			_load_world()
		Session.State.ACTIVE:
			_show_match_hud()
			_ask_voice_consent.call_deferred()  # players who joined the match in progress
		Session.State.LEAVING:
			_show_progress("Leaving", "", "Closing connections.")
		Session.State.FAILED:
			show_main_menu()
			_show_failure()
	if state in [Session.State.MAIN_MENU, Session.State.FAILED, Session.State.LEAVING, Session.State.DISCOVERY]:
		_unload_world()
	_background.visible = state != Session.State.ACTIVE
	_update_mouse()


## First lobby with voice available: the microphone notice (communication.md "Microphone
## notice"). Nothing is captured or sent before "Enable microphone"; Escape keeps it off. The
## choice is saved per profile and can be changed in Settings > Voice.
func _ask_voice_consent() -> void:
	if not Voice.available() or Voice.consent() != "" or _consent_open \
			or not (Session.state in [Session.State.LOBBY, Session.State.ACTIVE]):
		return
	_consent_open = true
	var choice := await ModalDialog.ask(_dialogs, "Voice chat",
		"This session has voice chat. With the microphone enabled, %s transmits your voice to the players in your session while you speak (voice activation; push-to-talk is available in Settings > Voice). Voice is never recorded or stored." % Product.game_name(),
		["Enable microphone", "Keep microphone off"])
	_consent_open = false
	Voice.set_consent(choice == "Enable microphone")


## The host asks this player to become host (Player Stats & Management "Make Host").
func _on_transfer_offered(host_name: String, _timeout_sec: float) -> void:
	var dialog := ModalDialog.open(_dialogs, "Become host",
		"%s asks you to take over as host. You would get the host controls; the session continues." % host_name,
		["Accept", "Decline"], "Decline", null, "Decline")
	var close := func() -> void:
		if is_instance_valid(dialog) and not dialog.is_queued_for_deletion():
			dialog.queue_free()
	Session.recovery_node.transfer_offer_closed.connect(close, CONNECT_ONE_SHOT)
	dialog.closed.connect(func(choice: String) -> void:
		if Session.recovery_node.transfer_offer_closed.is_connected(close):
			Session.recovery_node.transfer_offer_closed.disconnect(close)
		Session.recovery_node.answer_transfer(choice == "Accept"))
	_update_mouse()


func _show(script: GDScript, kind: String, configure: Callable = Callable()) -> void:
	if _screen_kind == kind and is_instance_valid(_screen):
		return
	if is_instance_valid(_screen):
		_screen.queue_free()
	var screen: Control = script.new()
	if configure.is_valid():
		configure.call(screen)
	_screen = screen
	_screen_kind = kind
	_screen_holder.add_child(screen)


func _show_progress(title: String, cancel_text: String, detail: String, loading_roster: bool = false) -> void:
	_show(ProgressScreen, "progress:" + title, func(screen: Control) -> void:
		screen.title = title
		screen.cancel_text = cancel_text
		screen.show_loading_roster = loading_roster)
	if detail != "":
		_screen.set_detail.call_deferred(detail)


func _show_match_hud() -> void:
	if is_instance_valid(_screen):
		_screen.queue_free()
	var hud := MatchHud.new()
	_screen = hud
	_screen_kind = "match"
	_screen_holder.add_child(hud)


func _show_failure() -> void:
	Audio.play_ui(&"error")
	var choices: PackedStringArray = ["Retry", "OK"] if Session.has_retry() else ["OK"]
	var choice := await ModalDialog.ask(_dialogs, Session.last_error_title, Session.last_error, choices, "OK")
	if Session.state != Session.State.FAILED:
		return
	if choice == "Retry":
		Session.retry()
	else:
		Session.acknowledge_failure()


func _open_escape_menu() -> void:
	_escape_menu = EscapeMenu.new()
	_escape_menu.resumed.connect(_close_escape_menu)
	_overlay.add_child(_escape_menu)
	_update_mouse()


## Player Stats & Management (administration.md): Tab in a match, the Escape menu, the lobby.
func open_player_panel() -> void:
	if _player_panel or not Session.is_in_session() or not Admin.player_management_enabled():
		return
	_close_escape_menu()
	_player_panel = PlayerManagementPanel.new()
	_player_panel.closed.connect(func() -> void:
		_player_panel = null
		_update_mouse())
	_overlay.add_child(_player_panel)
	_update_mouse()


func _close_player_panel() -> void:
	if is_instance_valid(_player_panel):
		_player_panel.close()
	_player_panel = null


func _close_escape_menu() -> void:
	if is_instance_valid(_escape_menu):
		_escape_menu.queue_free()
	_escape_menu = null
	_update_mouse()


## True while the match owns keyboard and mouse: ACTIVE, not frozen by a recovery, no menu,
## settings, dialog or overlay panel open, and no focused text field (Batch 03 chat).
## PlayerInput reads nothing otherwise.
func gameplay_input_allowed() -> bool:
	if Session.state != Session.State.ACTIVE or _escape_menu != null or _settings != null or _player_panel != null \
			or _dialogs.get_child_count() > 0 or _exiting or _modal_panels > 0 or Session.is_frozen():
		return false
	return not text_input_focused()


## True while a text field (chat) has keyboard focus: push-to-talk and shortcuts stay idle.
func text_input_focused() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return (focus is LineEdit and (focus as LineEdit).editable) or focus is TextEdit  # B06-U09: not the read-only code field


## Push-to-talk (and other voice keys) listen in the lobby and match unless a text field,
## dialog, settings or escape menu has the input or the window lost focus.
func voice_keys_allowed() -> bool:
	return voice_keys_block_reason() == ""


## Test hook (input_gate_probe only): a probe window the OS started behind another application
## has no focus; the probe checks the focus gate first, then sets this to test the rest.
var assume_window_focus := false


## Why voice keys are ignored right now ("" = they listen); shown in the outgoing voice status.
func voice_keys_block_reason() -> String:
	if _settings != null:
		return "settings open"
	if _escape_menu != null or _dialogs.get_child_count() > 0 or _exiting:
		return "menu open"
	if not window_focused():
		return "game window not focused"
	if text_input_focused():
		return "typing in a text field"
	return ""


## True while the game window has the OS focus (always in headless runs; see assume_window_focus).
## Controllers are read by Godot even in the background, so an unfocused instance ignores them.
func window_focused() -> bool:
	return assume_window_focus or DisplayServer.get_name() == "headless" or get_window().has_focus()


## Controller/keyboard navigation with nothing focused (InputDevices): focuses the first control
## of the top-most menu (top_menu: dialog, settings, player panel, escape menu, recovery notice,
## overlay panel, screen; never the match HUD). Does nothing while the match owns the input.
func focus_default() -> void:
	if gameplay_input_allowed():
		return
	var top := top_menu()
	if top == null or (top == _screen and _screen_kind == "match"):
		return
	var control := _first_focusable(top)
	if control:
		control.grab_focus()


## PBZ-142 (UI-03): the menu that owns keyboard and controller focus: the newest dialog, then the
## settings window, the player panel, the Match Menu, the recovery notice, the newest visible
## overlay panel (shop, results, seed library, signs…), else the screen (the match HUD included).
func top_menu() -> Control:
	if _dialogs.get_child_count() > 0:
		return _dialogs.get_child(_dialogs.get_child_count() - 1) as Control
	for node: Control in [_settings, _player_panel, _escape_menu, _recovery]:
		if is_instance_valid(node) and node.visible and not node.is_queued_for_deletion():
			return node
	for i in range(_overlay.get_child_count() - 1, -1, -1):
		var panel := _overlay.get_child(i) as Control
		if panel != null and panel.visible and not panel.is_queued_for_deletion():
			return panel
	return _screen if is_instance_valid(_screen) else null


## The menus and screens focus can live in (the candidates of top_menu).
func _focus_layers() -> Array[Control]:
	var out: Array[Control] = []
	for parent: Control in [_dialogs, _overlay]:
		for child in parent.get_children():
			if child is Control:
				out.append(child as Control)
	if is_instance_valid(_recovery):
		out.append(_recovery)
	if is_instance_valid(_screen):
		out.append(_screen)
	return out


func _process(_delta: float) -> void:
	_contain_focus()
	MusicDirector.update()  # PBZ-144: the track for the current screen and phase


## PBZ-142 (UI-03): keyboard and controller navigation stays inside the top-most menu. Godot looks
## for a focus neighbour across the whole window, so without this the D-pad could walk from a panel
## into the screen or panel behind it (a hidden lobby, a covered shop). Every other layer has its
## focus disabled (focus_behavior_recursive) until it is on top again; the mouse is unaffected. A
## text field being typed in keeps its layer until the typing ends (chat under a panel that opened
## by itself), so no keystroke is lost.
func _contain_focus() -> void:
	var top := top_menu()
	var layers := _focus_layers()
	var key := "%d" % (top.get_instance_id() if top != null else 0)
	for layer in layers:
		key += ",%d" % layer.get_instance_id()
	if key == _focus_key:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if text_input_focused() and top != null and focus != null and not top.is_ancestor_of(focus):
		return
	_focus_key = key
	for layer in layers:
		layer.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_ENABLED if layer == top else Control.FOCUS_BEHAVIOR_DISABLED


static func _first_focusable(node: Node) -> Control:
	var control := node as Control
	if control and not control.is_visible_in_tree():
		return null
	if control and control.focus_mode == Control.FOCUS_ALL and not (control is BaseButton and (control as BaseButton).disabled) \
			and not (control is LineEdit) and not control.has_meta(&"no_default_focus"):
		return control
	for child in node.get_children():
		var found := _first_focusable(child)
		if found:
			return found
	return null


## Re-evaluates cursor capture after an overlay (chat, panels) opened or closed.
func refresh_input() -> void:
	_update_mouse()


## Overlay panels that need the cursor (e.g. a readable sign) register while open.
func push_modal_panel() -> void:
	_modal_panels += 1
	_update_mouse()


func pop_modal_panel() -> void:
	_modal_panels = maxi(0, _modal_panels - 1)
	_update_mouse()


func _update_mouse() -> void:
	var capture := gameplay_input_allowed()
	var mode := Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != mode:
		Input.mouse_mode = mode


# --- Match world ----------------------------------------------------------------------------

## The match load (Session LOADING): the match scene, reported to Session. PBZ-179: a new round's
## arena (`arena_serial` > 0): its scene, reported to MatchArena.
## Builds the match world (ArenaLoader, PBZ-088). `arena`: the record of a round change
## (MatchArena.current_arena()); empty for the match load, which builds the current match's arena
## record when there is one, waits for it when the match scene is generated, or else loads the
## project's match scene (game/match_scene). `arena_serial` > 0 reports a round change's arena.
func _load_world(arena := {}, arena_serial := 0) -> void:
	if _world != null or _loader != null:
		return
	var record := arena
	if record.is_empty():
		record = MatchArena.match_arena()
		if record.is_empty():
			if ArenaLoader.is_generated(Session.world_scene()):
				_awaiting_arena = true  # the host's arena record follows (_on_arena_known)
				return
			record = {scene = Session.world_scene()}
	_awaiting_arena = false
	_arena_serial = arena_serial
	AppLog.info("app", "Loading the match world: %s%s." % [str(record.get("scene", "")) if (record.get("descriptor", PackedByteArray()) as PackedByteArray).is_empty()
		else "generated arena " + MatchArena.arena_name(), (" (arena %d)" % arena_serial) if arena_serial > 0 else ""])
	_loader = ArenaLoader.new()
	_loader.finished.connect(_on_world_built)
	add_child(_loader)
	_loader.start(record)


## PBZ-088: the current match's arena record arrived while its match load waited for it.
func _on_arena_known() -> void:
	if _awaiting_arena and Session.state in [Session.State.STARTING, Session.State.LOADING] and not MatchArena.match_arena().is_empty():
		_awaiting_arena = false
		_load_world()


## PBZ-179: a new round's arena replaces the match world while the match continues.
func _on_arena_requested(arena: Dictionary) -> void:
	_unload_world()
	_load_world(arena, int(arena.get("serial", 0)))


func _on_world_built(world: MatchWorld, error: String) -> void:
	var loader := _loader
	_loader = null
	if error != "" or world == null:
		AppLog.error("app", "The match world could not be built: %s" % error)
		if loader != null and loader.arbiter != null:
			return  # PBZ-089: an arena of the session: MatchArena.load_failed reports it and reconnects or leaves
		Session.leave(error if error != "" else "The match scene could not be loaded.")
		return
	if world is GeneratedArena:
		var arena := world as GeneratedArena
		AppLog.info("app", "Arena built: %s · generation %.0f ms (worker)%s · nodes %.0f ms." % [arena.generation_summary,
			loader.generate_ms if loader else 0.0, (" · layout %.0f ms" % loader.transfer_ms) if loader and loader.from_layout else "",
			loader.build_ms if loader else 0.0])
		if arena.descriptor.fallback:
			AppLog.warn("app", GenResult.FALLBACK_NOTICE)
	_world = world
	_world_root.add_child(_world)
	if _arena_serial > 0:
		MatchArena.report_loaded(_arena_serial)
	else:
		Session.report_loaded()


func _unload_world() -> void:
	_awaiting_arena = false
	if _loader != null:
		_loader.cancel()  # its generation finishes in the background and is discarded
		_loader = null
	if is_instance_valid(_world):
		_world.queue_free()
	_world = null


func _layer(index: int) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = index
	add_child(layer)
	return layer


func _full_rect_holder(parent: Node) -> Control:
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(holder)
	return holder
