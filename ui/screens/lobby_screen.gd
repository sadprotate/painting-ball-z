extends Control
## Lobby: name, code (masked until revealed, copyable: LobbyCodeField), roster with host and ready states, text chat,
## Ready/Unready, host-only Start, Settings, Leave. Permissions are enforced by Session (host);
## hiding the Start button for clients is cosmetic only.

var _count: Label
var _roster: ItemList
var _chat_log: RichTextLabel
var _chat_input: LineEdit
var _ready_button: Button
var _start_button: Button
var _start_hint: Label
var _connection: Label
var _voice: Label
var _voice_repair: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := UIKit.centered_panel(self, Vector2(1000, 600), 10)
	var header := UIKit.hbox(12)
	header.add_child(UIKit.expand(UIKit.label(str(Session.lobby.get("name", "Lobby")), &"HeaderLabel")))
	header.add_child(UIKit.label("Code"))
	var code := LobbyCodeField.new()
	code.copied.connect(func() -> void: _start_hint.text = "Lobby code copied to the clipboard.")
	header.add_child(code)
	box.add_child(header)
	box.add_child(UIKit.label("%s lobby · %s" % ["Public" if Session.lobby.get("public", true) else "Private",
		"joining a match in progress allowed" if Session.lobby.get("late_join", false) else "no joining once the match starts"], &"DimLabel"))
	var columns := UIKit.hbox(14)
	UIKit.expand(columns, true)
	box.add_child(columns)
	var left := UIKit.vbox()
	left.custom_minimum_size.x = 360
	_count = UIKit.label("")
	left.add_child(_count)
	_roster = ItemList.new()
	_roster.focus_mode = Control.FOCUS_NONE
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
	right.add_child(UIKit.label("Chat"))
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = false
	_chat_log.scroll_following = true
	_chat_log.selection_enabled = true
	right.add_child(UIKit.expand(_chat_log, true))
	var chat_row := UIKit.hbox()
	_chat_input = UIKit.line_edit("Type a message and press Enter", int(Product.online("chat_max_length", 200)))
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
	_ready_button = UIKit.button("Ready", func() -> void: Session.set_ready(not _local_ready()), &"confirm")
	_ready_button.custom_minimum_size.x = 140
	row.add_child(_ready_button)
	_start_button = UIKit.button("Start Match", _start, &"confirm")
	_start_button.visible = Session.is_host
	row.add_child(_start_button)
	box.add_child(row)
	Session.roster_changed.connect(_refresh)
	Session.chat_received.connect(_append_chat)
	Voice.speaking_changed.connect(func(_u: String, _on: bool) -> void: _refresh())
	Voice.changed.connect(_refresh)
	for entry in Session.chat_history:
		_append_chat(entry, false)
	_refresh()
	_ready_button.grab_focus.call_deferred()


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
	_roster.clear()
	for entry in list:
		var ping := ""
		if Session.pings.has(entry.user_id):
			ping = " · %d ms" % int(Session.pings[entry.user_id])
		var line := "%s %s%s   %s%s%s%s" % [
			_voice_mark(entry.user_id), entry.name, " (host)" if entry.host else "", "READY" if entry.ready else "not ready", ping,
			_voice_note(entry.user_id), "   (you)" if entry.user_id == Session.local_user_id() else ""]
		_roster.add_item(line)
	_ready_button.text = "Unready" if _local_ready() else "Ready"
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
	_start_button.disabled = not Session.can_start()
	if Session.is_host:
		_start_hint.text = "Start when everyone, including you, is ready." if not Session.all_ready() else "Everyone is ready."
	else:
		_start_hint.text = "Waiting for the host to start the match."


func _append_chat(entry: Dictionary, with_sound: bool = true) -> void:
	if not is_inside_tree():
		return
	match entry.kind:
		"player":
			_chat_log.add_text("%s: %s\n" % [entry.name, entry.text])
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
	Session.send_chat(text)
	_chat_input.clear()


func _start() -> void:
	var error := Session.start_match()
	if error != "":
		_start_hint.text = error
		Audio.play_ui(&"error")


func _leave() -> void:
	var choice := await ModalDialog.ask(App.instance.dialog_layer(), "Leave lobby",
		"Leave this lobby and return to the main menu?" + ("\nAs the host, this closes the lobby for everyone." if Session.is_host else ""),
		["Leave", "Stay"])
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

