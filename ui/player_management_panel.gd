class_name PlayerManagementPanel
extends Control
## Player Stats & Management (docs/features/administration.md): connected/maximum players,
## names with you/host marks, ping to the host (measured by the host; "—" when unknown),
## speaking and microphone state, your volume and mute per player, vote kick and, for the host,
## global mute, kick and match controls. PBZ-073: with teams, a Team column: your own row switches
## your team (also during a match), the host's menu on another row moves that player (groups.md
## "Team switching in a match").
## PBZ-128 (GAME.md §14, UI-01, NET-08): during a match it is the Tab scoreboard: the phase line
## as its subtitle, one strip per team (round points, map wins, cycle points), and per player the
## round's score, kills, ring-outs, headshots and objective removals and the cycle's map wins
## (ScoreLedger; cycle totals in the tooltips), rows ordered by team then score, the local row
## highlighted, character and team colour chips beside the names. Outside a match (lobby
## "Players" button) it keeps the plain player list. Every management control stays.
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

const NAME_WIDTH := 180
const PING_WIDTH := 70
const TEAM_WIDTH := 128
const VOICE_WIDTH := 170
const VOLUME_WIDTH := 120
## PBZ-128: scoreboard columns: heading, ScoreLedger stat, width, whole cycle.
const STAT_COLUMNS: Array[Array] = [
	["Score", ScoreLedger.Stat.POINTS, 62, false],
	["Kills", ScoreLedger.Stat.KILLS, 52, false],
	["Ring-outs", ScoreLedger.Stat.RING_OUTS, 74, false],
	["Headshots", ScoreLedger.Stat.HEADSHOTS, 80, false],
	["Removals", ScoreLedger.Stat.REMOVALS, 72, false],
	["Map wins", ScoreLedger.Stat.MAP_WINS, 70, true],
]
const PLAYERS_WIDTH := 900.0
const SCOREBOARD_WIDTH := 1090.0

var _rows_box: VBoxContainer
var _headings: HBoxContainer
var _teams_box: HBoxContainer
var _team_strips: Dictionary = {}  # team -> Label
var _title: Label
var _subtitle: Label
var _window: PanelContainer
var _scoreboard := false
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
	UIKit.scrim(self, UIKit.SCRIM_MENU)
	var box := UIKit.centered_panel(self, Vector2(PLAYERS_WIDTH, 0), 10)
	_window = box.get_parent() as PanelContainer
	var header := UIKit.hbox(12)
	var title := UIKit.title_block("Players", " ")
	_title = title.get_child(0) as Label
	_subtitle = title.get_child(2) as Label
	header.add_child(UIKit.expand(title))
	_count = UIKit.label("")
	_count.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	header.add_child(_count)
	_close_button = UIKit.button("Close", close, &"back")
	_close_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	header.add_child(_close_button)
	box.add_child(header)
	_teams_box = UIKit.hbox(10)
	box.add_child(_teams_box)
	var voice_on := Product.voice_enabled()  # Painting Ball Z: off (PBZ-009), no voice columns
	box.add_child(UIKit.label("Ping: round trip to the host, measured by the host." + (" Volume and mute apply only to what you hear." if voice_on else ""), &"DimLabel", true))
	_headings = UIKit.hbox(8)
	box.add_child(_headings)
	_rows_box = UIKit.vbox(4)
	box.add_child(_rows_box)
	var banner := VoteBanner.new()
	box.add_child(banner)
	_host_box = UIKit.vbox(6)
	_host_box.add_child(UIKit.label("Host controls", &"SectionLabel"))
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
	UIKit.reveal(self, box.get_children(), 0.03)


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

## PBZ-128: the scoreboard columns appear while a match runs (any phase after the match started).
static func scoreboard_active() -> bool:
	return Session.state == Session.State.ACTIVE and MatchPhases.phase() != PhaseMachine.Phase.NONE


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var focus := get_viewport().gui_get_focus_owner()
	var focus_in_rows := focus != null and _rows_box.is_ancestor_of(focus)
	for child in _rows_box.get_children():
		child.queue_free()
	_rows.clear()
	_scoreboard = scoreboard_active()
	_title.text = "Scoreboard" if _scoreboard else "Players"
	_window.custom_minimum_size.x = SCOREBOARD_WIDTH if _scoreboard else PLAYERS_WIDTH
	_build_headings()
	_build_team_strips()
	var me := Session.local_user_id()
	for entry in Session.roster_list():
		var user_id: String = entry.user_id
		var row := UIKit.hbox(8)
		var name_label := UIKit.label("%s%s%s" % [entry.name, " (you)" if user_id == me else "", " (host)" if entry.host else ""])
		name_label.custom_minimum_size.x = NAME_WIDTH
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var name_cell := UIKit.hbox(6)
		var chip := TextureRect.new()
		chip.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		chip.custom_minimum_size = Vector2(UIKit.SWATCH_SIZE, UIKit.SWATCH_SIZE)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_cell.add_child(chip)
		name_label.custom_minimum_size.x = NAME_WIDTH - UIKit.SWATCH_SIZE - 6
		name_cell.add_child(name_label)
		row.add_child(name_cell)
		var widgets := {chip = chip}
		if _scoreboard:
			var stats: Array[Label] = []
			for column: Array in STAT_COLUMNS:
				var value := UIKit.label("0")
				value.custom_minimum_size.x = column[2]
				value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				value.mouse_filter = Control.MOUSE_FILTER_PASS  # cycle totals in the tooltip
				row.add_child(value)
				stats.append(value)
			widgets.stats = stats
		var ping := UIKit.label("", &"DimLabel")
		ping.custom_minimum_size.x = PING_WIDTH
		row.add_child(ping)
		widgets.ping = ping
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
		var row_panel := PanelContainer.new()
		row_panel.theme_type_variation = &"RowPanelSelf" if user_id == me else &"RowPanel"
		row_panel.add_child(row)
		_rows_box.add_child(row_panel)
		widgets.panel = row_panel
		_rows[user_id] = widgets
	_update()
	if focus_in_rows:
		_close_button.grab_focus.call_deferred()  # its control was freed: keyboard and controller focus returns to Close


## Column headings of the current mode (the scoreboard's statistics only during a match).
func _build_headings() -> void:
	for child in _headings.get_children():
		child.queue_free()
	var headings: Array = [["Player", NAME_WIDTH, ""]]
	if _scoreboard:
		for column: Array in STAT_COLUMNS:
			headings.append([column[0], column[2], "This map's %s; the tooltip of a value shows the cycle's." % str(column[0]).to_lower()
				if not column[3] else "Maps won in this cycle."])
	headings.append(["Ping", PING_WIDTH, ""])
	if Groups.config.teams_enabled:
		headings.append(["Team", TEAM_WIDTH, ""])
	if Product.voice_enabled():
		headings.append_array([["Voice", VOICE_WIDTH, ""], ["Your volume", VOLUME_WIDTH + 52, ""]])
	_headings.add_theme_constant_override("separation", 8)
	_headings.add_child(Control.new())  # zero width + the separation = the rows' panel margin (8)
	for column: Array in headings:
		var l := UIKit.label(column[0], &"DimLabel")
		l.custom_minimum_size.x = column[1]
		l.tooltip_text = column[2]
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		if _scoreboard and column[0] != "Player" and column[0] != "Team" and column[0] != "Ping":
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_headings.add_child(l)


## Team play during a match: one strip per team with its chip, name, round points, map wins and
## cycle points.
func _build_team_strips() -> void:
	for child in _teams_box.get_children():
		child.queue_free()
	_team_strips.clear()
	_teams_box.visible = _scoreboard and Groups.config.teams_enabled
	if not _teams_box.visible:
		return
	for team in Groups.config.team_count:
		var strip := UIKit.strip_panel()
		var cell := UIKit.hbox(8)
		var chip := _team_chip(team)
		if chip != null:
			var rect := TextureRect.new()
			rect.texture = chip
			rect.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cell.add_child(rect)
		var label := UIKit.label("")
		cell.add_child(label)
		strip.add_child(cell)
		_teams_box.add_child(strip)
		_team_strips[team] = label


## The team's colour chip when team colours apply (GroupConfig.team_colors_apply), else null.
static func _team_chip(team: int) -> Texture2D:
	var cfg := Groups.config
	if not cfg.team_colors_apply() or team < 0 or team >= cfg.team_colors.size() or not Groups.palette().is_valid_index(cfg.team_colors[team]):
		return null
	return UIKit.swatch(Groups.palette().color_at(cfg.team_colors[team]))


## Scoreboard order: team play by team (no team last), then by score; free-for-all by score;
## equal scores by name. The local player is never moved out of their place.
func sorted_users() -> Array[String]:
	var users: Array[String] = []
	users.assign(_rows.keys())
	var teams_on := Groups.config.teams_enabled
	users.sort_custom(func(a: String, b: String) -> bool:
		if teams_on:
			var ta := Groups.team_of(a) if Groups.team_of(a) >= 0 else 99
			var tb := Groups.team_of(b) if Groups.team_of(b) >= 0 else 99
			if ta != tb:
				return ta < tb
		var pa := ScoreLedger.points(a)
		var pb := ScoreLedger.points(b)
		if pa != pb:
			return pa > pb
		return str(Session.roster.get(a, {}).get("name", a)).naturalnocasecmp_to(str(Session.roster.get(b, {}).get("name", b))) < 0)
	return users


func _update() -> void:
	if not is_inside_tree():
		return
	if scoreboard_active() != _scoreboard:
		_rebuild()  # the match started or ended while the panel was open
		return
	var reserved := Session.reserved_count()
	_count.text = "%d / %d connected%s" % [Session.connected_count(), int(Session.lobby.get("capacity", Product.max_players())),
		(" · %d reconnecting" % reserved) if reserved > 0 else ""]
	_subtitle.text = MatchPhases.hud_text() if _scoreboard else "Everyone in this lobby."
	for team: int in _team_strips:
		(_team_strips[team] as Label).text = "%s   %d pts · %s · cycle %d pts" % [Groups.team_name(team), ScoreLedger.team_points(team),
			CycleResults.map_wins_text(ScoreLedger.team_wins(team)), ScoreLedger.team_points(team, true)]
	if _scoreboard:
		var order := sorted_users()
		for i in order.size():
			_rows_box.move_child(_rows[order[i]].panel, i)
	for user_id: String in _rows:
		var entry: Dictionary = Session.roster.get(user_id, {})
		if entry.is_empty():
			continue
		var widgets: Dictionary = _rows[user_id]
		(widgets.ping as Label).text = _ping_text(entry)
		var skin: Variant = Groups.skin_color(user_id)
		(widgets.chip as TextureRect).texture = UIKit.swatch(skin) if skin is Color else null
		if widgets.has("stats"):
			var labels: Array[Label] = widgets.stats
			for i in STAT_COLUMNS.size():
				var column: Array = STAT_COLUMNS[i]
				labels[i].text = str(ScoreLedger.stat(user_id, column[1], column[3]))
				labels[i].tooltip_text = "" if column[3] else "Cycle: %d" % ScoreLedger.stat(user_id, column[1], true)
		if widgets.has("team"):
			var team_button := widgets.team as MenuButton
			var team := Groups.team_of(user_id)
			team_button.text = Groups.team_name(team) if team >= 0 else "—"
			team_button.icon = _team_chip(team)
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
