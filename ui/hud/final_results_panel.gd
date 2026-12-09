class_name FinalResultsPanel
extends Control
## PBZ-140 (GAME.md §3 steps 9-10, §15 "Final scoreboard", §17 "Final awards", SES-07, UI-11): the
## final scoreboard after the cycle's last map, opened by the match HUD during the cycle results
## (CycleResults.is_current) and closed when the host's choice ends them:
##   - "CYCLE 1 COMPLETE" and the result (CycleResults.result_text: most map wins, then cumulative
##     points, an exact tie shared);
##   - in team play the teams' map wins and points; every player's placement (shared on an exact
##     tie), map wins, points, kills, headshots and ring-outs, the winners in gold;
##   - after more than one cycle the session's totals, separately (cycles won, map wins, points);
##   - the awards (FinalAwards: computed from the finalized record, ties shared, none for 0);
##   - the host's choice: Next Cycle (MatchPhases.host_continue, PBZ-069), Endless Arena (the
##     endless configuration, PBZ-141: EndlessConfigPanel) or Back to Lobby (Admin.return_to_lobby,
##     confirmed); the
##     other players see that the host chooses. Only the host has the buttons, and the host
##     validates the choice itself. A host change moves the buttons to the new host.
## While open the cursor is free (App.push_modal_panel) for the buttons and the scrolling body; a
## controller starts on Next Cycle; Tab opens the scoreboard over it; PBZ-142: up/down scroll the
## standings and awards (UIKit.scroll_at_edge), for the host and for the players who wait. Reads replicated state only
## (CycleResults, Groups, Session): nothing new is sent or recovered.

const WIDTH := 1080.0
const AWARD_WIDTH := 196.0
const PLAYER_COLUMNS: PackedStringArray = ["MAP WINS", "POINTS", "KILLS", "HEADSHOTS", "RING-OUTS"]
const TEAM_COLUMNS: PackedStringArray = ["MAP WINS", "POINTS"]
const TOTAL_COLUMNS: PackedStringArray = ["CYCLES WON", "MAP WINS", "POINTS"]
## Height kept for the header, footer and margins when sizing the scrolling body.
const CHROME_HEIGHT := 290.0
const MIN_BODY := 160.0
const REFRESH_SEC := 0.5

static var _current: FinalResultsPanel

var _cycle: Label
var _result: Label
var _body: ScrollContainer
var _teams: GridContainer
var _players: GridContainer
var _session_title: Label
var _totals: GridContainer
var _team_totals: GridContainer
var _awards: GridContainer
var _no_awards: Label
var _host_box: HBoxContainer
var _next_cycle: Button
var _endless: Button
var _lobby: Button
var _waiting: Label
var _status: Label
var _refresh_left := 0.0
var _shown := ""
var _holds_input := false


## True while the current cycle's final results show.
static func wanted() -> bool:
	return Session.state == Session.State.ACTIVE and MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS and CycleResults.is_current()


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


static func current() -> FinalResultsPanel:
	return _current if is_open() else null


## Opens the final results under any menu already open when wanted, closes them when not.
static func sync() -> void:
	if is_open():
		if not wanted():
			_current.close()
		return
	if App.instance == null or not wanted():
		return
	var panel := FinalResultsPanel.new()
	var layer := App.instance.overlay_layer()
	layer.add_child(panel)
	layer.move_child(panel, 0)
	_current = panel


func _enter_tree() -> void:
	if App.instance and not _holds_input:
		_holds_input = true
		App.instance.push_modal_panel()


func _exit_tree() -> void:
	_release_input()
	if _current == self:
		_current = null


func _release_input() -> void:
	if _holds_input and App.instance:
		App.instance.pop_modal_panel()
	_holds_input = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.scrim(self)
	var box := UIKit.centered_panel(self, Vector2(WIDTH, 0), 8)
	_cycle = UIKit.label("", &"SectionLabel")
	_cycle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_cycle)
	_result = UIKit.label("", &"HeaderLabel", true)
	_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result.custom_minimum_size.x = WIDTH - 20.0
	_result.add_theme_color_override(&"font_color", UIPalette.GOLD)
	box.add_child(_result)
	box.add_child(PaintStripe.new())
	_body = ScrollContainer.new()
	_body.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.follow_focus = true
	box.add_child(_body)
	var columns := UIKit.hbox(24)
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(columns)
	var left := UIKit.vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(left)
	_teams = ResultsKit.table("TEAM", TEAM_COLUMNS)
	left.add_child(_teams)
	_players = ResultsKit.table("PLAYER", PLAYER_COLUMNS)
	left.add_child(_players)
	_session_title = UIKit.label("", &"SectionLabel")
	left.add_child(_session_title)
	_team_totals = ResultsKit.table("TEAM", TOTAL_COLUMNS)
	left.add_child(_team_totals)
	_totals = ResultsKit.table("PLAYER", TOTAL_COLUMNS)
	left.add_child(_totals)
	var right := UIKit.vbox(8)
	columns.add_child(right)
	right.add_child(UIKit.label("AWARDS", &"SectionLabel"))
	_awards = GridContainer.new()
	_awards.columns = 2
	_awards.add_theme_constant_override(&"h_separation", 8)
	_awards.add_theme_constant_override(&"v_separation", 8)
	right.add_child(_awards)
	_no_awards = UIKit.label("No awards this cycle.", &"DimLabel")
	right.add_child(_no_awards)
	# The host's choice, or what the others wait for.
	var footer := UIKit.vbox(4)
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(footer)
	_host_box = UIKit.hbox(12)
	_host_box.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_child(_host_box)
	_next_cycle = UIKit.accent(UIKit.button("Next Cycle", _continue_cycle, &"confirm"))
	_next_cycle.tooltip_text = "Another %d maps with the same players, upgrades and money; a shop comes first." % MatchPhases.maps_per_cycle()
	_host_box.add_child(_next_cycle)
	_endless = UIKit.button("Endless Arena", _start_endless)
	_endless.tooltip_text = "An arena without a timer: upgrades and money freeze, results stay. Return to the lobby to end it."
	_host_box.add_child(_endless)
	_lobby = UIKit.button("Back to Lobby", _return_to_lobby)
	_host_box.add_child(_lobby)
	for button: Button in [_next_cycle, _endless, _lobby]:
		button.custom_minimum_size.x = 190
	_waiting = UIKit.label("The host chooses what follows: another cycle, the endless arena or the lobby.", &"DimLabel")
	_waiting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(_waiting)
	_status = UIKit.label("", &"FeedbackLabel")
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.visible = false
	footer.add_child(_status)
	refresh()
	if Session.is_host:
		_next_cycle.grab_focus.call_deferred()
	UIKit.reveal(self, box.get_children(), 0.05)


func _process(delta: float) -> void:
	if not wanted():
		close()
		return
	_body.custom_minimum_size.y = clampf(get_viewport_rect().size.y - CHROME_HEIGHT, MIN_BODY, 600.0)
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = REFRESH_SEC
		refresh()


func _input(event: InputEvent) -> void:
	if not _on_top():
		return
	if UIKit.menu_key(event, &"player_management"):
		get_viewport().set_input_as_handled()
		App.instance.open_player_panel()
	elif UIKit.scroll_at_edge(event, _body):  # PBZ-142: the standings and awards scroll with the D-pad
		get_viewport().set_input_as_handled()


## True while no menu, settings window or dialog lies over the results.
func _on_top() -> bool:
	if App.instance == null or App.instance.dialog_layer().get_child_count() > 0:
		return false
	return get_parent() != null and get_index() == get_parent().get_child_count() - 1


## Fills the panel from the finalized cycle (rebuilt only when it or the roster changed).
func refresh() -> void:
	var host := Session.is_host
	_host_box.visible = host
	_waiting.visible = not host
	var key := "%d|%d|%s|%s" % [CycleResults.serial, CycleResults.finalized, Session.roster.keys(), host]
	if key == _shown:
		return
	_shown = key
	_cycle.text = "CYCLE %d COMPLETE" % (CycleResults.cycle + 1)
	_result.text = CycleResults.result_text().to_upper()
	_fill_standings()
	_fill_totals()
	_fill_awards()


func _fill_standings() -> void:
	ResultsKit.clear(_teams)
	_teams.visible = CycleResults.team_play and not CycleResults.teams.is_empty()
	for team in CycleResults.team_order():
		var row: PackedInt32Array = CycleResults.teams[team]
		ResultsKit.add_row(_teams, CycleResults.team_placement(team), UIKit.team_chip(team), Groups.team_name(team),
			PackedStringArray([str(row[0]), str(row[1])]), CycleResults.winners.has(team))
	ResultsKit.clear(_players)
	for user in CycleResults.order():
		var figures := PackedStringArray()
		for which: ScoreLedger.Stat in [ScoreLedger.Stat.MAP_WINS, ScoreLedger.Stat.POINTS, ScoreLedger.Stat.KILLS, ScoreLedger.Stat.HEADSHOTS,
				ScoreLedger.Stat.RING_OUTS]:
			figures.append(str(CycleResults.value(user, which)))
		var chip := UIKit.team_chip(CycleResults.team_at_end(user)) if CycleResults.team_play else ResultsKit.player_chip(user)
		ResultsKit.add_row(_players, CycleResults.placement(user), chip, CycleResults.name_of(user), figures, CycleResults.is_winner(user))


## The session's totals, shown separately once more than one cycle was finalized.
func _fill_totals() -> void:
	ResultsKit.clear(_totals)
	ResultsKit.clear(_team_totals)
	var shown := CycleResults.finalized > 1
	_session_title.visible = shown
	_totals.visible = shown
	_team_totals.visible = shown and CycleResults.team_play and not CycleResults.team_totals.is_empty()
	if not shown:
		return
	_session_title.text = "SESSION · %d CYCLES" % CycleResults.finalized
	var teams: Array = CycleResults.team_totals.keys()
	teams.sort_custom(func(a: int, b: int) -> bool:
		return _ahead(CycleResults.team_totals[a], CycleResults.team_totals[b], 0, a < b))
	for team: int in teams:
		var t: PackedInt32Array = CycleResults.team_totals[team]
		ResultsKit.add_row(_team_totals, 0, UIKit.team_chip(team), Groups.team_name(team), PackedStringArray([str(t[0]), str(t[1]), str(t[2])]), false)
	var users: Array = CycleResults.totals.keys()
	users.sort_custom(func(a: String, b: String) -> bool:
		return _ahead(CycleResults.totals[a], CycleResults.totals[b], 1, CycleResults.name_of(a) < CycleResults.name_of(b)))
	for user: String in users:
		var t: PackedInt32Array = CycleResults.totals[user]
		ResultsKit.add_row(_totals, 0, ResultsKit.player_chip(user), CycleResults.name_of(user), PackedStringArray([str(t[1]), str(t[2]), str(t[3])]), false)


## Totals order: more cycles won, then more map wins, then more points (`first`: the cycles-won
## index of the row); `tie` decides an exact tie.
static func _ahead(a: PackedInt32Array, b: PackedInt32Array, first: int, tie: bool) -> bool:
	for i in range(first, first + 3):
		if a[i] != b[i]:
			return a[i] > b[i]
	return tie


func _fill_awards() -> void:
	for child in _awards.get_children():
		_awards.remove_child(child)
		child.queue_free()
	var awards := FinalAwards.current()
	_no_awards.visible = awards.is_empty()
	for award in awards:
		_awards.add_child(_award_card(award))


static func _award_card(award: Dictionary) -> PanelContainer:
	var card := UIKit.strip_panel()
	card.custom_minimum_size.x = AWARD_WIDTH
	card.tooltip_text = str(award.what)
	var box := UIKit.vbox(1)
	card.add_child(box)
	var title := UIKit.label(str(award.title).to_upper(), &"HudValue")
	title.add_theme_font_size_override(&"font_size", 16)
	title.add_theme_color_override(&"font_color", UIPalette.GOLD)
	box.add_child(title)
	var who := UIKit.label(FinalAwards.winners_text(award), &"")
	who.custom_minimum_size.x = AWARD_WIDTH - 24.0
	who.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(who)
	var value := UIKit.label("%s · %s" % [award.what, FinalAwards.value_text(award)], &"HudCaption")
	value.custom_minimum_size.x = AWARD_WIDTH - 24.0
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(value)
	return card


# --- The host's choice ---------------------------------------------------------------------------

func _continue_cycle() -> void:
	_report(MatchPhases.host_continue(), "Starting the next cycle.")


## PBZ-141: the endless configuration chooses the arena and starts it (EndlessConfigPanel).
func _start_endless() -> void:
	if App.instance != null:
		App.instance.open_endless_config()


func _return_to_lobby() -> void:
	if await _confirm("Return to lobby", "End the match and bring everyone back to the lobby?", "Return to Lobby"):
		_report(Admin.return_to_lobby(), "Returning to the lobby.")


func _confirm(title: String, message: String, action: String) -> bool:
	if App.instance == null:
		return true
	return await ModalDialog.ask(App.instance.dialog_layer(), title, message, [action, "Cancel"], "Cancel", self) == action


func _report(error: String, success: String) -> void:
	if not is_inside_tree():
		return
	_status.text = error if error != "" else success
	_status.visible = true
	Audio.play_ui(&"error" if error != "" else &"confirm")


# --- Tests ---------------------------------------------------------------------------------------

func award_count() -> int:
	return _awards.get_child_count()


func player_rows() -> int:
	return _players.get_child_count() / _players.columns - 1


func close() -> void:
	_release_input()
	if not is_queued_for_deletion():
		queue_free()
