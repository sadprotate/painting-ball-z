class_name LobbyGroupsPanel
extends VBoxContainer
## Lobby controls for teams, skin colours and parties (docs/features/groups.md "Lobby interface").
## PBZ-126: team and colour choices show colour chips beside their names (team colours when they
## apply, the palette in the colour list); colour is never the only information (MFT's grayscale
## rule is archived template history). Every action is a request the host validates (Groups); a host
## refusal arrives as a chat notice, a local one is shown in the status line under the controls.
## Rows hide themselves when their system is disabled (teams/enabled, parties/enabled,
## appearance/color_mode), so the original team-free lobby stays available.

const OPTION_WIDTH := 165

var _choice_row: HBoxContainer
var _team_label: Label
var _team: OptionButton
var _color_label: Label
var _color: OptionButton
var _party_box: VBoxContainer
var _party_text: Label
var _create: Button
var _leave: Button
var _invite: MenuButton
var _remove: MenuButton
var _invites_box: VBoxContainer
var _invites_key := ""
var _host_row: HBoxContainer
var _assign: MenuButton
var _balance: Button
var _status: Label
var _team_offset := 0  # 1 while the team list starts with "Choose a team"
var _menu_users: Array = []  # user ids behind the items of the open Invite/Remove/Assign menu
var _status_left := 0.0


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_choice_row = UIKit.hbox(8)
	_team_label = UIKit.label("Team")
	_choice_row.add_child(_team_label)
	_team = _option(_on_team)
	_choice_row.add_child(_team)
	_color_label = UIKit.label("Colour")
	_choice_row.add_child(_color_label)
	_color = _option(_on_color)
	_choice_row.add_child(_color)
	add_child(_choice_row)
	_party_box = UIKit.vbox(4)
	_party_text = UIKit.label("", &"DimLabel")
	_party_text.clip_text = true
	_party_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_party_box.add_child(_party_text)
	var party_row := UIKit.hbox(8)
	_party_box.add_child(party_row)
	_create = UIKit.button("Create Party", func() -> void: _report(Groups.create_party()))
	_leave = UIKit.button("Leave Party", func() -> void: _report(Groups.leave_party()), &"back")
	_invite = _menu("Invite…", _fill_invite, func(i: int) -> void: _report(Groups.invite(_menu_users[i])))
	_remove = _menu("Remove…", _fill_remove, func(i: int) -> void: _report(Groups.remove_from_party(_menu_users[i])))
	for control: Control in [_create, _leave, _invite, _remove]:
		party_row.add_child(control)
	add_child(_party_box)
	_invites_box = UIKit.vbox(4)
	add_child(_invites_box)
	_host_row = UIKit.hbox(8)
	_host_row.add_child(UIKit.label("Host", &"DimLabel"))
	_assign = _menu("Assign Teams…", _fill_assign, func(_i: int) -> void: pass)
	_host_row.add_child(_assign)
	_balance = UIKit.button("Balance Teams", func() -> void: _report(Groups.balance_teams()))
	_host_row.add_child(_balance)
	add_child(_host_row)
	_status = UIKit.label("", &"DimLabel", true)
	_status.visible = false
	add_child(_status)
	Groups.changed.connect(refresh)
	Session.roster_changed.connect(refresh)
	refresh()


func _process(delta: float) -> void:
	if _status_left > 0.0:
		_status_left -= delta
		if _status_left <= 0.0:
			_status.visible = false


func _option(on_selected: Callable) -> OptionButton:
	var option := OptionButton.new()
	option.custom_minimum_size.x = OPTION_WIDTH
	option.clip_text = true
	option.fit_to_longest_item = false
	option.item_selected.connect(func(index: int) -> void:
		Audio.play_ui(&"select")
		on_selected.call(index))
	return option


## A button that opens a list; `fill` builds the list when it opens, `chosen(index)` runs on a pick.
func _menu(text: String, fill: Callable, chosen: Callable) -> MenuButton:
	var menu := MenuButton.new()
	menu.text = text
	menu.flat = false
	menu.focus_mode = Control.FOCUS_ALL
	menu.switch_on_hover = false
	var popup := menu.get_popup()
	popup.about_to_popup.connect(func() -> void: fill.call(popup))
	popup.index_pressed.connect(func(index: int) -> void:
		if index >= 0 and index < _menu_users.size():
			Audio.play_ui(&"click")
			chosen.call(index))
	return menu


func _report(problem: String) -> void:
	if problem == "":
		_status.visible = false
	else:
		_status.text = problem
		_status.visible = true
		visible = true
		_status_left = 6.0
		Audio.play_ui(&"error")
	refresh.call_deferred()


# --- Refresh ------------------------------------------------------------------------------------

func refresh() -> void:
	if not is_inside_tree():
		return
	var me := Session.local_user_id()
	var cfg := Groups.config
	var lobby := Session.state == Session.State.LOBBY
	# Team
	var teams_on := cfg.teams_enabled
	_team_label.visible = teams_on
	_team.visible = teams_on
	if teams_on:
		var current := Groups.team_of(me)
		var items: Array[String] = []
		var disabled: Array[int] = []
		_team_offset = 1 if current < 0 else 0
		if current < 0:
			items.append("Choose a team")
			disabled.append(0)
		for t in cfg.team_count:
			items.append("%s (%d/%d)" % [Groups.team_name(t), Groups.team_members(t).size(), Groups.team_capacity(t)])
			if t != current and Groups.team_problem_for(me, t) != "":
				disabled.append(t + _team_offset)
		_set_items(_team, items, current + _team_offset if current >= 0 else 0, disabled)
		if cfg.team_colors_apply():
			for t in mini(cfg.team_count, cfg.team_colors.size()):
				if Groups.palette().is_valid_index(cfg.team_colors[t]) and t + _team_offset < _team.item_count:
					_team.set_item_icon(t + _team_offset, UIKit.swatch(Groups.palette().color_at(cfg.team_colors[t])))
		_team.disabled = not lobby or not cfg.manual_selection
		_team.tooltip_text = "" if cfg.manual_selection else "Teams are assigned for you."
	# Colour
	var by_team := cfg.team_colors_apply() and Groups.team_of(me) >= 0
	var colors_on := cfg.individual_colors() or cfg.team_colors_apply()
	_color_label.visible = colors_on
	_color.visible = colors_on
	_choice_row.visible = teams_on or colors_on
	if colors_on:
		var items: Array[String] = []
		var disabled: Array[int] = []
		var selected := -1
		var icons: Array[Variant] = []
		if by_team or not cfg.individual_colors():
			items.append(Groups.color_label(me) if Groups.color_label(me) != "" else "Neutral")
			icons.append(Groups.skin_color(me))
			selected = 0
		else:
			var palette := Groups.palette()
			for i in palette.size():
				var taken := Groups.color_problem_for(me, i) != ""
				items.append(palette.color_name(i) + (" (taken)" if taken else ""))
				icons.append(palette.color_at(i))
				if taken:
					disabled.append(i)
			selected = Groups.color_of(me)
		_set_items(_color, items, selected, disabled)
		for i in mini(icons.size(), _color.item_count):
			_color.set_item_icon(i, UIKit.swatch(icons[i]) if icons[i] is Color else null)
		_color.disabled = not lobby or by_team or not cfg.colors_selectable()
	# Party
	_party_box.visible = cfg.parties_enabled
	if cfg.parties_enabled:
		var party := Groups.party_of(me)
		var leader := Groups.is_party_leader(me)
		_party_text.text = party_text(party)
		_party_text.tooltip_text = _party_text.text
		_create.visible = party == 0
		_leave.visible = party > 0
		_invite.visible = party == 0 or leader
		_remove.visible = leader and Groups.party_members(party).size() > 1
		for control: BaseButton in [_create, _leave, _invite, _remove]:
			control.disabled = not lobby
	_refresh_invites(me, lobby and cfg.parties_enabled)
	# Host
	_host_row.visible = Session.is_host and cfg.teams_enabled and (cfg.host_assignment or cfg.auto_balance)
	_assign.visible = cfg.host_assignment
	_assign.disabled = not lobby
	_balance.disabled = not lobby
	# Empty rows take no room; with every group system off the panel disappears (original lobby).
	visible = _choice_row.visible or _party_box.visible or _invites_box.visible or _host_row.visible or _status.visible


## "No party" or "Party: Ann (leader), Bo, Cy (away)".
static func party_text(party: int) -> String:
	if party == 0:
		return "No party"
	var names: Array[String] = []
	for user_id: String in Groups.party_members(party):
		var name := Groups.display_name(user_id)
		if user_id == Groups.party_leader(party):
			name += " (leader)"
		if Session.is_away(user_id):
			name += " (away)"
		names.append(name)
	return "Party: " + ", ".join(names)


## Updates an option list only when its items changed (an open list is not rebuilt needlessly).
func _set_items(option: OptionButton, items: Array[String], selected: int, disabled: Array[int]) -> void:
	var key := str(items) + str(disabled)
	if option.get_meta(&"items_key", "") != key:
		option.clear()
		for i in items.size():
			option.add_item(items[i])
			option.set_item_disabled(i, disabled.has(i))
		option.set_meta(&"items_key", key)
	if option.selected != selected:
		option.select(selected)


func _refresh_invites(me: String, enabled: bool) -> void:
	var list: Array[Dictionary] = []
	if enabled:
		list = Groups.invites_for(me)
	var key := ""
	for inv: Dictionary in list:
		key += "%d:%s;" % [int(inv.party), str(inv.from)]
	if key != _invites_key:
		_invites_key = key
		for child in _invites_box.get_children():
			child.queue_free()
		for inv: Dictionary in list:
			var row := UIKit.hbox(8)
			var text := UIKit.label("", &"DimLabel")
			text.clip_text = true
			text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(UIKit.expand(text))
			var party := int(inv.party)
			row.add_child(UIKit.button("Accept", func() -> void: _report(Groups.respond_invite(party, true)), &"confirm"))
			row.add_child(UIKit.button("Decline", func() -> void: _report(Groups.respond_invite(party, false)), &"back"))
			row.set_meta(&"from", str(inv.from))
			_invites_box.add_child(row)
		if not list.is_empty():
			Audio.play_ui(&"notify")
	_invites_box.visible = not list.is_empty()
	var rows := _invites_box.get_children()
	for i in mini(rows.size(), list.size()):
		var label := (rows[i] as HBoxContainer).get_child(0) as Label
		label.text = "%s invited you to a party (%d s)" % [Groups.display_name(str(list[i].from)), ceili(float(list[i].remaining_sec))]
		label.tooltip_text = label.text


# --- Actions ------------------------------------------------------------------------------------

func _on_team(index: int) -> void:
	var team := index - _team_offset
	if team >= 0 and team != Groups.team_of(Session.local_user_id()):
		_report(Groups.request_team(team))
	else:
		refresh.call_deferred()


func _on_color(index: int) -> void:
	if Groups.palette().is_valid_index(index) and index != Groups.color_of(Session.local_user_id()):
		_report(Groups.request_color(index))
	else:
		refresh.call_deferred()


func _fill_invite(popup: PopupMenu) -> void:
	popup.clear()
	_menu_users.clear()
	var me := Session.local_user_id()
	var party := Groups.party_of(me)
	for user_id: String in Groups.players():
		if user_id == me or not Groups.connected(user_id) or (party > 0 and Groups.party_of(user_id) == party):
			continue
		_menu_users.append(user_id)
		var invited := party > 0 and Groups.invited_to(party).has(user_id)
		popup.add_item(Groups.display_name(user_id) + (" (invited)" if invited else ""))
		popup.set_item_disabled(popup.item_count - 1, invited)
	if _menu_users.is_empty():
		popup.add_item("Nobody to invite")
		popup.set_item_disabled(0, true)


func _fill_remove(popup: PopupMenu) -> void:
	popup.clear()
	_menu_users.clear()
	var me := Session.local_user_id()
	for user_id: String in Groups.party_members(Groups.party_of(me)):
		if user_id != me:
			_menu_users.append(user_id)
			popup.add_item(Groups.display_name(user_id))


## Host: one submenu per player with every team ("(full)" teams are disabled).
func _fill_assign(popup: PopupMenu) -> void:
	for child in popup.get_children():
		if child is PopupMenu:
			popup.remove_child(child)
			child.queue_free()
	popup.clear()
	_menu_users.clear()
	for user_id: String in Groups.players():
		var sub := PopupMenu.new()
		sub.name = "Assign_%d" % _menu_users.size()
		for t in Groups.config.team_count:
			var full := t != Groups.team_of(user_id) and not GroupRules.team_has_space(Groups.config, Groups.teams, Groups.players(), t, Groups.lobby_capacity(), user_id)
			sub.add_item("%s%s%s" % [Groups.team_name(t), " (current)" if t == Groups.team_of(user_id) else "", " (full)" if full else ""])
			sub.set_item_disabled(t, full or t == Groups.team_of(user_id))
		var target := user_id
		sub.index_pressed.connect(func(t: int) -> void:
			Audio.play_ui(&"click")
			_report(Groups.assign_team(target, t)))
		_menu_users.append(user_id)
		popup.add_submenu_node_item("%s · %s" % [Groups.display_name(user_id), Groups.team_name(Groups.team_of(user_id))], sub)
