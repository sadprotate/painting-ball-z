class_name PlayerManagementPanel
extends Control
## Player Stats & Management (docs/features/administration.md): connected/maximum players,
## names with you/host marks, ping to the host (measured by the host; "—" when unknown),
## speaking and microphone state, your volume and mute per player, vote kick and, for the host,
## global mute, kick and match controls. PBZ-073: with teams, a Team column: your own row switches
## your team (also during a match), the host's menu on another row moves that player (groups.md
## "Team switching in a match"). Not yet the scoreboard (PBZ-139): no scores, kills or ranks.
## Opened with Tab in a match (Escape menu: "Players"), from the lobby with the Players button;
## Tab or Escape closes it. The cursor is released and gameplay input is blocked while it is
## open (App); the world keeps running. Every action is validated again by the host.
##
## Disable: project setting administration/player_management_enabled = false. Extend: append to
## row_extensions (func(row: HBoxContainer, entry: Dictionary)) or section_extensions
## (func(box: VBoxContainer)); they run whenever the panel builds.

signal closed

static var row_extensions: Array[Callable] = []
static var section_extensions: Array[Callable] = []

enum HostAction { GLOBAL_MUTE, MAKE_HOST, KICK }

const NAME_WIDTH := 210
const PING_WIDTH := 100
const TEAM_WIDTH := 150
const VOICE_WIDTH := 170
const VOLUME_WIDTH := 120

var _rows_box: VBoxContainer
var _count: Label
var _status: Label
var _host_box: VBoxContainer
var _restart: Button
var _next_cycle: Button
var _endless: Button
var _endless_new: Button
var _to_lobby: Button
var _close_button: Button
var _rows: Dictionary = {}  # user_id -> {ping, team, voice, mute, vote, host_menu}
var _update_left := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := UIKit.centered_panel(self, Vector2(900, 0), 10)
	var header := UIKit.hbox(12)
	header.add_child(UIKit.expand(UIKit.label("Players", &"HeaderLabel")))
	_count = UIKit.label("")
	header.add_child(_count)
	_close_button = UIKit.button("Close", close, &"back")
	header.add_child(_close_button)
	box.add_child(header)
	var voice_on := Product.voice_enabled()  # Painting Ball Z: off (PBZ-009), no voice columns
	box.add_child(UIKit.label("Ping: round trip to the host, measured by the host." + (" Volume and mute apply only to what you hear." if voice_on else ""), &"DimLabel", true))
	var columns := UIKit.hbox(8)
	var headings: Array = [["Player", NAME_WIDTH], ["Ping", PING_WIDTH]]
	if Groups.config.teams_enabled:
		headings.append(["Team", TEAM_WIDTH])
	if voice_on:
		headings.append_array([["Voice", VOICE_WIDTH], ["Your volume", VOLUME_WIDTH + 52]])
	for column: Array in headings:
		var l := UIKit.label(column[0], &"DimLabel")
		l.custom_minimum_size.x = column[1]
		columns.add_child(l)
	box.add_child(columns)
	_rows_box = UIKit.vbox(6)
	box.add_child(_rows_box)
	var banner := VoteBanner.new()
	box.add_child(banner)
	_host_box = UIKit.vbox(6)
	_host_box.add_child(UIKit.label("Host controls", &"HeaderLabel"))
	var host_row := UIKit.hbox()
	_restart = UIKit.button("Restart Match", _restart_match)
	_next_cycle = UIKit.button("Next Cycle", _continue_cycle)  # PBZ-069: at the cycle results
	_endless = UIKit.button("Endless Arena", _start_endless)  # PBZ-070: at the cycle results
	_endless_new = UIKit.button("New Endless Arena", _new_endless_arena)  # PBZ-071: during endless play
	_to_lobby = UIKit.button("Return Everyone to Lobby", _return_to_lobby)
	host_row.add_child(_restart)
	host_row.add_child(_next_cycle)
	host_row.add_child(_endless)
	host_row.add_child(_endless_new)
	host_row.add_child(_to_lobby)
	host_row.add_child(UIKit.button("End Session", _end_session, &"back"))
	_host_box.add_child(host_row)
	box.add_child(_host_box)
	for extension in section_extensions:
		extension.call(box)
	_status = UIKit.label("", &"DimLabel", true)
	box.add_child(_status)
	Session.roster_changed.connect(_rebuild)
	Voice.changed.connect(_update)
	Voice.speaking_changed.connect(func(_u: String, _on: bool) -> void: _update())
	Admin.vote_changed.connect(_update)
	_rebuild()
	_close_button.grab_focus.call_deferred()


func _process(delta: float) -> void:
	_update_left -= delta
	if _update_left <= 0.0:
		_update_left = 0.25
		_update()


func close() -> void:
	if is_queued_for_deletion():
		return
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if App.instance and App.instance.dialog_layer().get_child_count() > 0:
		return  # a confirmation dialog owns the keys
	if UIKit.menu_key(event, &"player_management") or UIKit.menu_key(event, &"pause_menu") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		close()


# --- Rows ---------------------------------------------------------------------------------------

func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child in _rows_box.get_children():
		child.queue_free()
	_rows.clear()
	var me := Session.local_user_id()
	for entry in Session.roster_list():
		var user_id: String = entry.user_id
		var row := UIKit.hbox(8)
		var name_label := UIKit.label("%s%s%s" % [entry.name, " (you)" if user_id == me else "", " (host)" if entry.host else ""])
		name_label.custom_minimum_size.x = NAME_WIDTH
		name_label.clip_text = true
		row.add_child(name_label)
		var ping := UIKit.label("", &"DimLabel")
		ping.custom_minimum_size.x = PING_WIDTH
		row.add_child(ping)
		var widgets := {ping = ping}
		if Groups.config.teams_enabled:
			# PBZ-073: the player's team; a menu to switch (own row) or assign (host).
			var team := MenuButton.new()
			team.flat = false
			team.focus_mode = Control.FOCUS_ALL
			team.custom_minimum_size.x = TEAM_WIDTH
			team.clip_text = true
			team.get_popup().about_to_popup.connect(_fill_teams.bind(team, user_id))
			team.get_popup().id_pressed.connect(_switch_team.bind(user_id))
			row.add_child(team)
			widgets.team = team
		if Product.voice_enabled():
			var voice := UIKit.label("", &"DimLabel")
			voice.custom_minimum_size.x = VOICE_WIDTH
			voice.clip_text = true
			row.add_child(voice)
			widgets.voice = voice
		if user_id != me and Product.voice_enabled():
			var prefs := Voice.player_prefs(user_id)
			var slider := HSlider.new()
			slider.min_value = 0
			slider.max_value = 200
			slider.step = 5
			slider.value = roundi(float(prefs.volume) * 100.0)
			slider.custom_minimum_size.x = VOLUME_WIDTH
			slider.focus_mode = Control.FOCUS_ALL  # B06-U07: reachable by keyboard and controller
			var value := UIKit.label("%d%%" % slider.value, &"DimLabel")
			value.custom_minimum_size.x = 44
			slider.value_changed.connect(func(v: float) -> void:
				Voice.set_player_volume(user_id, v / 100.0)
				value.text = "%d%%" % v)
			row.add_child(slider)
			row.add_child(value)
			var mute := UIKit.button("", func() -> void: Voice.set_player_muted(user_id, not Voice.player_prefs(user_id).muted))
			row.add_child(mute)
			widgets.mute = mute
		if user_id != me:
			if not entry.host and Admin.vote_kick_enabled():
				var vote := UIKit.button("Vote Kick", _vote_kick.bind(user_id))
				row.add_child(vote)
				widgets.vote = vote
			if Session.is_host and not entry.host:
				# Host-only actions share one menu so a row stays readable at 1152 px (Batch 04).
				var host_menu := MenuButton.new()
				host_menu.text = "Host"
				host_menu.flat = false
				host_menu.focus_mode = Control.FOCUS_ALL  # B06-U07
				var popup := host_menu.get_popup()
				if Product.voice_enabled():
					popup.add_item("Mute for All", HostAction.GLOBAL_MUTE)
				popup.add_item("Make Host", HostAction.MAKE_HOST)
				popup.add_separator()
				popup.add_item("Kick", HostAction.KICK)
				popup.id_pressed.connect(_host_action.bind(user_id))
				row.add_child(host_menu)
				widgets.host_menu = host_menu
		elif Product.voice_enabled():
			var none := UIKit.label("—", &"DimLabel")
			none.custom_minimum_size.x = VOLUME_WIDTH + 52
			row.add_child(none)
		for extension in row_extensions:
			extension.call(row, entry)
		_rows_box.add_child(row)
		_rows[user_id] = widgets
	_update()


func _update() -> void:
	if not is_inside_tree():
		return
	var reserved := Session.reserved_count()
	_count.text = "%d / %d connected%s" % [Session.connected_count(), int(Session.lobby.get("capacity", Product.max_players())),
		(" · %d reconnecting" % reserved) if reserved > 0 else ""]
	for user_id: String in _rows:
		var entry: Dictionary = Session.roster.get(user_id, {})
		if entry.is_empty():
			continue
		var widgets: Dictionary = _rows[user_id]
		(widgets.ping as Label).text = _ping_text(entry)
		if widgets.has("team"):
			var team_button := widgets.team as MenuButton
			var team := Groups.team_of(user_id)
			team_button.text = Groups.team_name(team) if team >= 0 else "—"
			var problem := _team_problem(user_id)
			team_button.disabled = problem != ""
			team_button.tooltip_text = problem if problem != "" else ("Switch your team" if user_id == Session.local_user_id() else "Move this player to another team")
		if widgets.has("voice"):
			(widgets.voice as Label).text = _voice_text(user_id)
		if widgets.has("mute"):
			(widgets.mute as Button).text = "Unmute" if Voice.player_prefs(user_id).muted else "Mute"
		if widgets.has("host_menu"):
			var popup := (widgets.host_menu as MenuButton).get_popup()
			if popup.get_item_index(HostAction.GLOBAL_MUTE) >= 0:
				popup.set_item_text(popup.get_item_index(HostAction.GLOBAL_MUTE), "Unmute for All" if entry.get("muted", false) else "Mute for All")
			var unavailable: bool = Session.is_away(user_id) or Session.recovery.is_active() \
					or Session.recovery_node.pending_offer_to() != "" \
					or (Session.state == Session.State.ACTIVE and not entry.get("loaded", false))
			popup.set_item_disabled(popup.get_item_index(HostAction.MAKE_HOST), unavailable)
		if widgets.has("vote"):
			var problem := Admin.vote_kick_problem(user_id)
			(widgets.vote as Button).disabled = problem != ""
			(widgets.vote as Button).tooltip_text = problem
	_host_box.visible = Session.is_host
	var running := Session.state == Session.State.ACTIVE
	_restart.disabled = not running
	_next_cycle.disabled = not (running and MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS)
	_next_cycle.tooltip_text = "Another %d maps with the same players, upgrades and money; a shop comes first." % MatchPhases.maps_per_cycle()
	_endless.disabled = _next_cycle.disabled
	_endless.tooltip_text = "An arena without a timer: upgrades and money freeze, results stay. Return to the lobby to end it."
	_endless_new.visible = running and MatchPhases.machine.endless
	_endless_new.disabled = not (running and MatchPhases.phase() == PhaseMachine.Phase.ENDLESS)
	_endless_new.tooltip_text = "Load a new endless arena from a random seed for everyone; upgrades and money stay as they are."
	_to_lobby.disabled = not (Session.state in [Session.State.STARTING, Session.State.LOADING, Session.State.ACTIVE])


static func _ping_text(entry: Dictionary) -> String:
	if entry.get("away", false):
		return "Reconnecting"
	if entry.host:
		return "host"
	if Session.pings.has(entry.user_id):
		return "%d ms" % int(Session.pings[entry.user_id])
	return "—"


static func _voice_text(user_id: String) -> String:
	if not Product.voice_enabled():
		return "—"
	if user_id == Session.local_user_id():
		return Voice.transmission_status()
	if Session.is_away(user_id):
		return "—"
	if Voice.is_admin_muted(user_id):
		return "Muted by the host"
	var speaking := Voice.is_speaking(user_id)
	if Voice.player_prefs(user_id).muted:
		return "Muted by you%s" % (" (speaking)" if speaking else "")
	return "Speaking" if speaking else "Silent"


# --- Teams (PBZ-073) -----------------------------------------------------------------------------

## Why the team of `user_id` cannot be changed from here ("" = it can; the host decides again).
static func _team_problem(user_id: String) -> String:
	if not (Session.state in [Session.State.LOBBY, Session.State.ACTIVE]):
		return Groups.SWITCH_NOT_NOW
	if user_id == Session.local_user_id():
		return "" if Groups.config.manual_selection else "Teams are assigned for you."
	if Session.is_host and Groups.config.host_assignment:
		return ""
	return "Only this player or the host can change this team."


func _fill_teams(button: MenuButton, user_id: String) -> void:
	var popup := button.get_popup()
	popup.clear()
	for t in Groups.config.team_count:
		var current := t == Groups.team_of(user_id)
		var full := not current and not GroupRules.team_has_space(Groups.config, Groups.teams, Groups.players(), t, Groups.lobby_capacity(), user_id)
		popup.add_item("%s%s%s" % [Groups.team_name(t), " (current)" if current else "", " (full)" if full else ""], t)
		popup.set_item_disabled(popup.get_item_index(t), current or full)


func _switch_team(team: int, user_id: String) -> void:
	Audio.play_ui(&"click")
	if user_id == Session.local_user_id():
		_report(Groups.request_team(team), "Switching to %s." % Groups.team_name(team))
	else:
		_report(Groups.assign_team(user_id, team), "Moving %s to %s." % [_player_name(user_id), Groups.team_name(team)])


# --- Actions ------------------------------------------------------------------------------------

func _confirm(title: String, message: String, action: String) -> bool:
	if App.instance == null:
		return true
	return await ModalDialog.ask(App.instance.dialog_layer(), title, message, [action, "Cancel"], "Cancel", self) == action


func _report(error: String, success: String) -> void:
	if not is_inside_tree():
		return
	_status.text = error if error != "" else success
	Audio.play_ui(&"error" if error != "" else &"confirm")


func _player_name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", "that player"))


func _vote_kick(user_id: String) -> void:
	var player_name := _player_name(user_id)
	if await _confirm("Vote kick", "Start a vote to remove %s from the session?\nIt passes with %d Yes votes of the %d connected players (ties pass) within %d s." % [
			player_name, VoteKick.required_yes(Session.connected_count(), Admin.vote_threshold()), Session.connected_count(), roundi(Admin.vote_duration_sec())], "Start Vote"):
		_report(Admin.start_vote_kick(user_id), "Vote started.")


func _global_mute(user_id: String) -> void:
	var muted := bool(Session.roster.get(user_id, {}).get("muted", false))
	_report(Admin.set_global_mute(user_id, not muted), "%s is %s for everyone." % [_player_name(user_id), "unmuted" if muted else "muted"])


func _kick(user_id: String) -> void:
	var player_name := _player_name(user_id)
	if await _confirm("Kick player", "Remove %s from the session now?\nThey cannot rejoin this session (they can join others)." % player_name, "Kick"):
		_report(Admin.kick(user_id), "%s was removed." % player_name)


func _host_action(id: int, user_id: String) -> void:
	match id:
		HostAction.GLOBAL_MUTE: _global_mute(user_id)
		HostAction.MAKE_HOST: _make_host(user_id)
		HostAction.KICK: _kick(user_id)


func _make_host(user_id: String) -> void:
	var player_name := _player_name(user_id)
	if await _confirm("Make host", "Offer the host role to %s?
If they accept, the game pauses briefly while the session moves to their PC; you stay as a regular player." % player_name, "Offer"):
		_report(Session.recovery_node.offer_transfer(user_id), "Waiting for %s to accept." % player_name)


func _restart_match() -> void:
	if await _confirm("Restart match", "Restart the match for everyone?\nEveryone returns to a spawn point and all objects, doors, lights and devices reset.", "Restart"):
		_report(Admin.restart_match(), "Restarting the match.")


func _continue_cycle() -> void:
	_report(MatchPhases.host_continue(), "Starting the next cycle.")


func _start_endless() -> void:
	if await _confirm("Endless arena", "Start the endless arena for everyone?\nUpgrades and money freeze and no more cycles are scored in this match; return to the lobby to end it.", "Start"):
		_report(MatchPhases.host_endless(), "Starting the endless arena.")


func _new_endless_arena() -> void:
	if await _confirm("New endless arena", "Load a new endless arena from a random seed for everyone?\nUpgrades and money stay as they are.", "New Arena"):
		_report(MatchPhases.host_endless_arena(), "Loading a new endless arena.")


func _return_to_lobby() -> void:
	if await _confirm("Return to lobby", "End the match and bring everyone back to the lobby?", "Return to Lobby"):
		_report(Admin.return_to_lobby(), "Returning to the lobby.")


func _end_session() -> void:
	if await _confirm("End session", "End the session for everyone?\nAll players return to the main menu and the lobby closes.", "End Session"):
		_report(Admin.end_session(), "Ending the session.")
