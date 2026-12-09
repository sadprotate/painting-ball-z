extends Control
## Lobby: name, code (masked until revealed, copyable: LobbyCodeField), roster table (player, team,
## colour name, party, ready/ping), team/colour/party controls (LobbyGroupsPanel, v1.1.0), text chat
## with its channel (global/team/party), Ready/Unready, host-only Start, Settings, Leave. PBZ-177:
## the match options row (Teams/Free-for-all, shared team income, map rotation; host-editable in
## the lobby, read-only for others; MatchSetup). PBZ-141: Seed Library beside them (everyone; the
## host builds the map rotation there).
## Permissions are enforced by Session and Groups on the host; hiding controls is cosmetic only.
## PBZ-126: Painting Ball Z panel with the lobby name as a painted title; the roster shows each
## player's character colour and team colour as chips beside their names (never colour alone) and
## the ready state in colour beside its word; Ready and Start Match are the accented actions.

const PANEL_SIZE := Vector2(1100, 600)
const ROSTER_WIDTH := 560
## Minimum widths of the roster columns; the Player column takes the rest.
const COLUMN_WIDTHS := {"Player": 150, "Team": 72, "Colour": 68, "Party": 92, "Status": 104}

var _count: Label
var _roster: Tree
var _groups: LobbyGroupsPanel
var _chat_log: RichTextLabel
var _chat_input: LineEdit
var _channel: OptionButton
var _channels: Array[String] = ["global"]
var _ready_button: Button
var _start_button: Button
var _start_hint: Label
var _connection: Label
var _voice: Label
var _voice_repair: Button
var _mode: OptionButton
var _shared: CheckBox
var _solo: CheckBox
var _match_info: Label
var _seeds: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := UIKit.centered_panel(self, PANEL_SIZE, 10)
	var header := UIKit.hbox(12)
	var title := UIKit.title_block(str(Session.lobby.get("name", "Lobby")), "%s lobby · %s" % [
		"Public" if Session.lobby.get("public", true) else "Private",
		"joining a match in progress allowed" if Session.lobby.get("late_join", false) else "no joining once the match starts"])
	(title.get_child(0) as Label).clip_text = true
	(title.get_child(0) as Label).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(UIKit.expand(title))
	var code_label := UIKit.label("Code")
	code_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	header.add_child(code_label)
	var code := LobbyCodeField.new()
	code.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	code.copied.connect(func() -> void: _start_hint.text = "Lobby code copied to the clipboard.")
	header.add_child(code)
	box.add_child(header)
	box.add_child(_build_match_options())
	var columns := UIKit.hbox(14)
	UIKit.expand(columns, true)
	box.add_child(columns)
	var left := UIKit.vbox()
	left.custom_minimum_size.x = ROSTER_WIDTH
	_count = UIKit.label("", &"SectionLabel")
	left.add_child(_count)
	_roster = Tree.new()
	_roster.focus_mode = Control.FOCUS_NONE
	_roster.hide_root = true
	_roster.select_mode = Tree.SELECT_ROW
	_roster.mouse_filter = Control.MOUSE_FILTER_PASS
	_roster.scroll_horizontal_enabled = false
	_roster.custom_minimum_size.y = 150
	left.add_child(UIKit.expand(_roster, true))
	var banner := VoteBanner.new()
	left.add_child(banner)
	_voice = UIKit.label("", &"DimLabel", true)
	_voice.visible = Product.voice_enabled()
	left.add_child(_voice)
	_voice_repair = UIKit.button("Enable Voice Chat", func() -> void: VoiceRepair.run(App.instance.dialog_layer(), self))
	_voice_repair.visible = false
	left.add_child(_voice_repair)
	columns.add_child(left)
	var right := UIKit.vbox()
	UIKit.expand(right, true)
	_groups = LobbyGroupsPanel.new()
	right.add_child(_groups)
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = false
	_chat_log.scroll_following = true
	_chat_log.selection_enabled = true
	right.add_child(UIKit.expand(_chat_log, true))
	var chat_row := UIKit.hbox()
	_channel = OptionButton.new()
	_channel.custom_minimum_size.x = 100
	_channel.item_selected.connect(func(_i: int) -> void:
		Audio.play_ui(&"select")
		_update_placeholder())
	chat_row.add_child(_channel)
	_chat_input = UIKit.line_edit("Type a message and press Enter", Product.chat_max_length())
	_chat_input.text_submitted.connect(func(_t: String) -> void: _send_chat())
	chat_row.add_child(_chat_input)
	chat_row.add_child(UIKit.button("Send", _send_chat))
	chat_row.visible = Product.text_chat_enabled()
	right.add_child(chat_row)
	columns.add_child(right)
	_connection = UIKit.label("", &"DimLabel")
	box.add_child(_connection)
	var row := UIKit.hbox()
	_start_hint = UIKit.expand(UIKit.label("", &"DimLabel", true))
	row.add_child(_start_hint)
	if Admin.player_management_enabled():
		row.add_child(UIKit.button("Players", func() -> void: App.instance.open_player_panel()))
	row.add_child(UIKit.button("Settings", func() -> void: App.instance.open_settings()))
	row.add_child(UIKit.button("Leave Lobby", _leave, &"back"))
	_ready_button = UIKit.accent(UIKit.button("Ready", func() -> void: Session.set_ready(not _local_ready()), &"confirm"))
	_ready_button.custom_minimum_size.x = 140
	row.add_child(_ready_button)
	_start_button = UIKit.accent(UIKit.button("Start Match", _start, &"confirm"))
	_start_button.visible = Session.is_host
	row.add_child(_start_button)
	box.add_child(row)
	Session.roster_changed.connect(_refresh)
	Session.chat_received.connect(_append_chat)
	Voice.speaking_changed.connect(func(_u: String, _on: bool) -> void: _refresh())
	Voice.changed.connect(_refresh)
	Groups.changed.connect(_refresh)
	MatchSetup.state_changed.connect(_refresh)
	for entry in Session.chat_history:
		_append_chat(entry, false)
	_refresh()
	_ready_button.grab_focus.call_deferred()
	UIKit.reveal(self, box.get_children())


var _refresh_timer := 0.0


func _process(delta: float) -> void:
	_connection.text = "%s · %s" % [Online.provider.get_provider_name(), Session.connection_status_text()]
	_refresh_timer += delta
	if _refresh_timer >= 1.0:  # pings change without roster events
		_refresh_timer = 0.0
		_refresh()


func _local_ready() -> bool:
	return bool(Session.roster.get(Session.local_user_id(), {}).get("ready", false))


func _refresh() -> void:
	if not is_inside_tree():
		return
	var list := Session.roster_list()
	_count.text = "Players %d/%d" % [list.size(), int(Session.lobby.get("capacity", 0))]
	_fill_roster(list)
	_refresh_channels()
	_ready_button.text = "Unready" if _local_ready() else "Ready"
	# Once ready, the accent moves to Start Match (host) or nothing: Unready is an ordinary button.
	_ready_button.theme_type_variation = &"Button" if _local_ready() else &"AccentButton"
	var ready_problem := Groups.ready_problem(Session.local_user_id())
	_ready_button.disabled = ready_problem != "" and not _local_ready()
	if _voice.visible:
		_voice.text = "Voice: %s · %s · %s" % [Voice.MODE_LABELS[Voice.effective_mode()], Voice.transmission_status(), Voice.channel_status()]
		if Voice.transport != null and Voice.transport.state == VoiceTransport.State.FAILED:
			_voice.text += "
" + Voice.transport.status_message
		var repair := Voice.transport.repair_action() if Voice.transport != null and Voice.transport.state != VoiceTransport.State.CONNECTED else ""
		_voice_repair.visible = repair != ""
		_voice_repair.text = repair + "…"
		# Round 6: the "Voice chat setup" dialog appears by itself once per game run (not during the
		# voice self-test, whose result dialog offers it).
		if repair != "" and Voice.transport.state == VoiceTransport.State.FAILED and not VoiceSelfTest.requested():
			VoiceRepair.offer(App.instance.dialog_layer(), self)
	_refresh_match_options()
	_start_button.disabled = not Session.can_start()
	if ready_problem != "" and not _local_ready():
		_start_hint.text = ready_problem
	elif Session.is_host:
		var start_problem := Groups.start_problem()
		if start_problem == "":
			start_problem = Session.game_start_problem()
		_start_hint.text = "Start when everyone, including you, is ready." if not Session.all_ready() \
			else (start_problem if start_problem != "" else "Everyone is ready.")
	else:
		_start_hint.text = "Waiting for the host to start the match."


## Columns: player (speaking mark, host, you), then team, colour and party when those systems are
## on, then ready state and ping. Long names are cut with "…"; the tooltip shows the whole row.
## PBZ-126: the player's character colour as a chip before the name, the team's colour as a chip
## before the team name (team colours on), the colour's chip beside its name, and the status word
## in colour (Ready green, Away amber).
func _fill_roster(list: Array[Dictionary]) -> void:
	var cfg := Groups.config
	var columns: Array[String] = ["Player"]
	if cfg.teams_enabled:
		columns.append("Team")
	if cfg.individual_colors() or cfg.team_colors_apply():
		columns.append("Colour")
	if cfg.parties_enabled:
		columns.append("Party")
	columns.append("Status")
	if _roster.columns != columns.size() or _roster.get_meta(&"columns", []) != columns:
		_roster.columns = columns.size()
		_roster.column_titles_visible = true
		for i in columns.size():
			_roster.set_column_title(i, columns[i])
			_roster.set_column_title_alignment(i, HORIZONTAL_ALIGNMENT_LEFT)
			_roster.set_column_expand(i, i == 0)
			_roster.set_column_clip_content(i, true)
			_roster.set_column_custom_minimum_width(i, COLUMN_WIDTHS[columns[i]])
		_roster.set_meta(&"columns", columns)
	_roster.clear()
	var root := _roster.create_item()
	for entry in list:
		var user_id: String = entry.user_id
		var cells: Array[String] = ["%s %s%s%s" % [_voice_mark(user_id), entry.name, " (host)" if entry.host else "",
			" (you)" if user_id == Session.local_user_id() else ""]]
		if cfg.teams_enabled:
			cells.append(Groups.team_name(Groups.team_of(user_id)) if Groups.team_of(user_id) >= 0 else "—")
		if cfg.individual_colors() or cfg.team_colors_apply():
			var index := Groups.skin_color_index(user_id)
			cells.append(Groups.palette().color_name(index) if Groups.palette().is_valid_index(index) else "—")
		if cfg.parties_enabled:
			var party := Groups.party_of(user_id)
			cells.append("" if party == 0 else "%d%s" % [party, " (leader)" if Groups.party_leader(party) == user_id else ""])
		var ping := " · %d ms" % int(Session.pings[user_id]) if Session.pings.has(user_id) else ""
		cells.append(("Away" if entry.get("away", false) else ("Ready" if entry.ready else "Not ready")) + ping + _voice_note(user_id))
		var item := _roster.create_item(root)
		for i in cells.size():
			item.set_text(i, cells[i])
			item.set_text_overrun_behavior(i, TextServer.OVERRUN_TRIM_ELLIPSIS)
			item.set_tooltip_text(i, " · ".join(cells).strip_edges())
			item.set_selectable(i, false)
		var skin: Variant = Groups.skin_color(user_id)
		if skin is Color:
			item.set_icon(0, UIKit.swatch(skin))
			if columns.has("Colour"):
				item.set_icon(columns.find("Colour"), UIKit.swatch(skin))
		var team := Groups.team_of(user_id)
		if cfg.teams_enabled and team >= 0 and cfg.team_colors_apply() and team < cfg.team_colors.size() \
				and Groups.palette().is_valid_index(cfg.team_colors[team]):
			item.set_icon(columns.find("Team"), UIKit.swatch(Groups.palette().color_at(cfg.team_colors[team])))
		var status := columns.size() - 1
		if entry.get("away", false):
			item.set_custom_color(status, UIPalette.AWAY)
		elif entry.ready:
			item.set_custom_color(status, UIPalette.READY)


## Channels the local player can write to now (Groups.chat_channels); the selector hides when
## only global chat exists.
func _refresh_channels() -> void:
	var available := Groups.chat_channels(Session.local_user_id())
	if available != _channels:
		var current := _current_channel()
		_channels = available
		_channel.clear()
		for channel in _channels:
			_channel.add_item(CHANNEL_LABELS[channel])
		_channel.select(maxi(0, _channels.find(current)))
	_channel.visible = _channels.size() > 1
	_update_placeholder()


const CHANNEL_LABELS := {"global": "Global", "team": "Team", "party": "Party"}


func _current_channel() -> String:
	return _channels[_channel.selected] if _channel.selected >= 0 and _channel.selected < _channels.size() else "global"


func _update_placeholder() -> void:
	_chat_input.placeholder_text = ChatPanel.channel_hint(_current_channel())


func _append_chat(entry: Dictionary, with_sound: bool = true) -> void:
	if not is_inside_tree():
		return
	match entry.kind:
		"player":
			_chat_log.add_text("%s%s: %s\n" % [ChatPanel.channel_prefix(entry), entry.name, entry.text])
			if with_sound and entry.user_id != Session.local_user_id():
				Audio.play_ui(&"notify")
		"notice":
			_chat_log.add_text("! %s\n" % entry.text)
			if with_sound:
				Audio.play_ui(&"error")
		_:
			_chat_log.add_text("* %s\n" % entry.text)
			if with_sound:
				Audio.play_ui(&"notify")


func _send_chat() -> void:
	var text := _chat_input.text.strip_edges()
	if text == "":
		return
	var parsed := ChatPanel.parse_command(text, _current_channel())
	if parsed.text != "":
		Session.send_chat(parsed.text, parsed.channel)
	_chat_input.clear()


## PBZ-177: Teams/Free-for-all, shared team income (team play only), rotation and the developer
## solo start. Only the current host sees the controls (they follow a host transfer); everyone
## sees the summary.
func _build_match_options() -> Control:
	var row := UIKit.hbox(12)
	row.add_child(UIKit.label("Match"))
	_mode = OptionButton.new()
	for m: int in MatchOptions.Mode.values():
		_mode.add_item(MatchOptions.MODE_LABELS[m], m)
	_mode.tooltip_text = "Team play or every player for themselves."
	_mode.item_selected.connect(func(_i: int) -> void: _apply_match_options())
	row.add_child(_mode)
	_shared = CheckBox.new()
	_shared.text = "Shared team income"
	_shared.tooltip_text = "Loot and fighter income are split among current teammates; every wallet stays personal."
	_shared.toggled.connect(func(_on: bool) -> void: _apply_match_options())
	row.add_child(_shared)
	if MatchSetup.developer_mode():
		_solo = CheckBox.new()
		_solo.text = "Solo start (developer)"
		_solo.tooltip_text = "Development only: start with fewer than %d players." % MatchSetup.min_players()
		_solo.toggled.connect(func(_on: bool) -> void: _apply_match_options())
		row.add_child(_solo)
	_match_info = UIKit.expand(UIKit.label("", &"DimLabel")) as Label
	_match_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_match_info)
	_seeds = UIKit.button("Seed Library", func() -> void: App.instance.open_seed_library())
	row.add_child(_seeds)
	return row


func _apply_match_options() -> void:
	if not Session.is_host:
		return
	var o := MatchSetup.options.duplicate_options()
	o.mode = _mode.get_selected_id() as MatchOptions.Mode
	o.shared_income = _shared.button_pressed
	if _solo != null:
		o.dev_solo = _solo.button_pressed
	var error := MatchSetup.host_set_options(o)
	if error != "":
		_start_hint.text = error
		Audio.play_ui(&"error")
	else:
		Audio.play_ui(&"select")
	_refresh()


func _refresh_match_options() -> void:
	var o := MatchSetup.options
	for control: Control in [_mode, _shared, _solo]:
		if control != null:
			control.visible = Session.is_host
	_start_button.visible = Session.is_host
	_seeds.tooltip_text = "Your saved arenas; as the host, build the map rotation there." if Session.is_host else "Your saved arenas."
	if Session.is_host:
		_mode.select(_mode.get_item_index(int(o.mode)))
		_mode.disabled = MatchSetup.locked()
		_shared.set_pressed_no_signal(o.shared_income)
		_shared.disabled = MatchSetup.locked() or not o.teams()
		if _solo != null:
			_solo.set_pressed_no_signal(o.dev_solo)
			_solo.disabled = MatchSetup.locked()
		_match_info.text = "Map rotation: %s" % o.rotation_text()
	else:
		_match_info.text = MatchSetup.describe()
	_match_info.tooltip_text = MatchSetup.describe()


func _start() -> void:
	var error := Session.start_match()
	if error != "":
		_start_hint.text = error
		Audio.play_ui(&"error")


func _leave() -> void:
	var choice := await ModalDialog.ask(App.instance.dialog_layer(), "Leave lobby",
		"Leave this lobby and return to the main menu?" + Session.host_leave_note(),
		["Leave", "Stay"], "", self)  # B06-U08: closes with the lobby screen
	if choice == "Leave":
		Session.leave()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu") or event.is_action_pressed("ui_cancel"):  # Escape or B
		get_viewport().set_input_as_handled()
		_leave()


## Speaking indicator in front of a roster name (">>" while speaking).
static func _voice_mark(user_id: String) -> String:
	return ">>" if Product.voice_enabled() and Voice.is_speaking(user_id) else "  "


static func _voice_note(user_id: String) -> String:
	if not Product.voice_enabled():
		return ""
	if Voice.is_admin_muted(user_id):
		return " · muted by host"
	if user_id != Session.local_user_id() and Voice.player_prefs(user_id).muted:
		return " · muted by you"
	return ""

