class_name SettingsPanel
extends Control
## The one settings interface (Batch 05; docs/features/settings_ui.md "Settings window"), opened by
## App.open_settings() from the main menu, the lobby and the in-game menu. Categories come from
## Settings.categories (Gameplay, Camera, Video, Graphics, Audio, Voice, Controls, Keybinds,
## Controller) in a sidebar; each page lists the category's visible registered settings as generic
## rows (check box, option list or slider with its value), grouped under section headings, plus
## custom sections (Voice tools, binding lists, controller detection). One window size for every
## page; pages scroll. Footer: Reset All Settings (confirmation) · feedback · Reset Defaults (this
## category) · Save Settings · Back. Every change applies at once and is saved automatically a
## moment later; Save Settings writes and validates now and reports the real result.
## LB/RB (ui_category_prev/next) switch categories; Escape/B or Back closes. Opening settings never
## pauses the game or the multiplayer session.
## PBZ-127: painted title, SideTab category buttons (the open one gold), Save Settings accented, the
## page's rows fading in when a category opens; dim layer from UIKit.scrim.

signal closed

## Window size for every category, reduced to fit the screen (SCREEN_MARGIN on each side).
const WINDOW_SIZE := Vector2(1000, 620)
const SCREEN_MARGIN := 24.0
const SIDEBAR_WIDTH := 170.0
const SAVED_TEXT := "Settings saved successfully."
const SAVE_FAILED_TEXT := "Settings could not be saved. Your changes stay active until you exit."
const IDLE_TEXT := "Changes are saved automatically."
const FEEDBACK_SECONDS := 4.0
const METER_MIN_DB := -70.0

## Custom page sections: category id -> Callable(panel: SettingsPanel, page: VBoxContainer). MFT
## fills Voice, Keybinds and Controller; a game may add or replace one. A builder may call
## add_setting_row() for specific ids; remaining visible ids are added after it.
static var custom_sections: Dictionary = {}

var current_category := ""
## True while a bindings page waits for an input: the panel ignores Escape/B and LB/RB.
var capturing := false
var _window: Control
var _sidebar: VBoxContainer
var _tabs: Dictionary = {}  # category id -> Button
var _scroll: ScrollContainer
var _page: VBoxContainer
var _title: Label
var _feedback: Label
var _monitor_check := 0.0
var _monitors := ""  # VideoSettings.monitors_signature() last seen on the Video page
var _feedback_left := 0.0
var _feedback_error := false
var _rows: Dictionary = {}  # setting id -> {row, control, value_label, help}
var _test_banner: Label
var _page_tween: Tween
# Voice page (only while it is shown)
var _meter: ProgressBar
var _meter_label: Label
var _status_label: Label
var _tx_label: Label
var _calibration_label: Label
var _test_button: Button
var _loopback: CheckBox
var _mode_select: OptionButton
var _ptt_label: Label
var _controller_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.scrim(self)
	var box := UIKit.centered_panel(self, Vector2.ZERO, UIKit.SPACING)
	_window = box.get_parent()
	_fit_window()
	get_viewport().size_changed.connect(_fit_window)
	var title_row := UIKit.hbox(UIKit.SPACING)
	title_row.add_child(UIKit.expand(UIKit.title_block("Settings")))
	var hint := UIKit.nav_hint("category")  # PBZ-142: the controller's menu buttons, controller only
	hint.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	title_row.add_child(hint)
	box.add_child(title_row)
	var body := UIKit.hbox(UIKit.SPACING * 2)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(body)
	_sidebar = UIKit.vbox(6)
	_sidebar.custom_minimum_size.x = SIDEBAR_WIDTH
	body.add_child(_sidebar)
	var content := UIKit.vbox(UIKit.SPACING)
	UIKit.expand(content, true)
	body.add_child(content)
	_title = UIKit.label("", &"SectionLabel")
	content.add_child(_title)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE  # same width with or without a scrollbar
	_scroll.follow_focus = true  # keyboard/controller focus scrolls the page
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_scroll)
	_page = UIKit.vbox(UIKit.PAGE_SPACING)
	UIKit.expand(_page)
	_scroll.add_child(_page)
	_test_banner = UIKit.label("", &"", true)
	_test_banner.visible = false
	box.add_child(_test_banner)
	var footer := UIKit.hbox(UIKit.SPACING)
	footer.add_child(UIKit.button("Reset All Settings", _confirm_reset_all, &"click"))
	_feedback = UIKit.label("", &"DimLabel")
	_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_feedback.clip_text = true
	UIKit.expand(_feedback)
	footer.add_child(_feedback)
	footer.add_child(UIKit.button("Reset Defaults", _reset_category, &"click"))
	footer.add_child(UIKit.accent(UIKit.button("Save Settings", _save, &"none")))
	footer.add_child(UIKit.button("Back", _close, &"back"))
	box.add_child(footer)
	_build_sidebar()
	show_feedback("", false)
	Settings.saved.connect(_on_saved)
	Settings.setting_changed.connect(_on_setting_changed)
	Settings.visibility_changed.connect(_on_visibility_changed)
	Voice.changed.connect(_refresh_voice)
	Voice.calibration_finished.connect(func(_ok: bool, message: String) -> void:
		if _calibration_label:
			_calibration_label.text = message)
	InputDevices.controllers_changed.connect(_refresh_controller_label)
	var first: Dictionary = Settings.visible_categories()[0]
	show_category(first.id)
	(_tabs[first.id] as Button).grab_focus.call_deferred()


func _fit_window() -> void:
	var screen := get_viewport_rect().size
	_window.custom_minimum_size = Vector2(minf(WINDOW_SIZE.x, screen.x - 2.0 * SCREEN_MARGIN),
			minf(WINDOW_SIZE.y, screen.y - 2.0 * SCREEN_MARGIN))


func _build_sidebar() -> void:
	for child in _sidebar.get_children():
		child.queue_free()
	_tabs.clear()
	var group := ButtonGroup.new()
	for c in Settings.visible_categories():
		var tab := UIKit.button(c.label, show_category.bind(c.id), &"select")
		tab.theme_type_variation = &"SideTab"
		tab.toggle_mode = true
		tab.button_group = group
		tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_sidebar.add_child(tab)
		_tabs[c.id] = tab


## Shows one category (sidebar, LB/RB, tests). Rebuilds its page from the current values.
func show_category(id: String) -> void:
	current_category = id
	for key: String in _tabs:
		(_tabs[key] as Button).set_pressed_no_signal(key == id)
	for c in Settings.categories:
		if c.id == id:
			_title.text = c.label
	for child in _page.get_children():
		_page.remove_child(child)
		child.queue_free()
	_page.remove_meta(&"group")  # B06-U13: a rebuilt page starts its section headings again
	_rows.clear()
	_meter = null
	_tx_label = null
	_ptt_label = null
	_controller_label = null
	_calibration_label = null
	_mode_select = null
	var builder: Callable = custom_sections.get(id, _builtin_section(id))
	if builder.is_valid():
		builder.call(self, _page)
	for setting_id in Settings.ids_in(id):
		if not _rows.has(setting_id):
			add_setting_row(_page, setting_id)
	_update_dynamic()
	_refresh_voice()
	_scroll.scroll_vertical = 0
	if _page_tween:
		_page_tween.kill()
	_page_tween = UIKit.reveal(self, _page.get_children(), 0.015)


func _builtin_section(id: String) -> Callable:
	match id:
		"voice": return _build_voice
		"keybinds": return func(_panel: SettingsPanel, page: VBoxContainer) -> void: page.add_child(BindingsPage.new(self, false))
		"controller": return _build_controller
	return Callable()


func _switch_category(step: int) -> void:
	var visible := Settings.visible_categories()
	var index := 0
	for i in visible.size():
		if visible[i].id == current_category:
			index = i
	var next: Dictionary = visible[wrapi(index + step, 0, visible.size())]
	show_category(next.id)
	(_tabs[next.id] as Button).grab_focus()
	Audio.play_ui(&"select")


# --- Generic rows -------------------------------------------------------------------------------

## Adds the row of a registered setting (if visible and not already shown); returns it or null.
## Group changes insert a section heading with a divider.
func add_setting_row(page: VBoxContainer, id: String) -> HBoxContainer:
	var def := Settings.definition(id)
	if def.is_empty() or _rows.has(id) or not Settings.is_visible(id) or def.get("widget", "auto") == "none":
		return null
	var group := str(def.get("group", ""))
	if group != "" and page.get_meta(&"group", "") != group:
		page.set_meta(&"group", group)
		page.add_child(UIKit.section_header(group))
	var row := UIKit.setting_row(str(def.label))
	page.add_child(row)
	var value: Variant = Settings.get_setting(id)
	var entry := {row = row, control = null, value_label = null, help = null}
	if int(def.type) == TYPE_BOOL:
		var box := UIKit.check(bool(value))
		box.toggled.connect(func(on: bool) -> void: _edit(id, on))
		entry.control = box
	elif def.has("options") or def.has("choices"):
		var option := UIKit.option_button(PackedStringArray(), -1)
		_fill_options(id, option)
		option.item_selected.connect(func(index: int) -> void:
			Audio.play_ui(&"select")
			_edit(id, option.get_item_metadata(index)))
		entry.control = option
	elif def.has("min") and def.has("max"):
		var scale := float(def.get("display_scale", 1.0))
		var slider := UIKit.slider(float(def.min) * scale, float(def.max) * scale, float(def.get("step", 0.01)) * scale, float(value) * scale)
		var value_label := UIKit.label(_format(def, value))
		value_label.custom_minimum_size.x = 96
		slider.value_changed.connect(func(v: float) -> void:
			var stored: Variant = _edit(id, v / scale)
			value_label.text = _format(def, stored if stored != null else v / scale))
		slider.drag_ended.connect(func(_changed: bool) -> void: Audio.play_ui(&"select"))
		entry.control = slider
		entry.value_label = value_label
	else:
		row.add_child(UIKit.label(str(value), &"DimLabel"))
		_rows[id] = entry
		return row
	row.add_child(entry.control)
	if entry.value_label:
		row.add_child(entry.value_label)
	UIKit.mark_focus(row, entry.control)
	if def.has("help") or def.has("help_dynamic"):
		var help := UIKit.label(str(def.get("help", "")), &"DimLabel", true)
		help.visible = help.text != ""
		page.add_child(help)
		entry.help = help
	_rows[id] = entry
	return row


func _fill_options(id: String, option: OptionButton) -> void:
	var def := Settings.definition(id)
	var items: Array = def.choices.call() if def.has("choices") else Settings.options_of(id)
	var current: Variant = Settings.get_setting(id)
	if not items.has(current):
		items = items.duplicate()
		items.append(current)  # e.g. a saved monitor that is not connected now
	option.clear()
	for i in items.size():
		option.add_item(Settings.option_label(id, items[i]))
		option.set_item_metadata(i, items[i])
	option.select(items.find(current))


func _format(def: Dictionary, value: Variant) -> String:
	var shown := float(value) * float(def.get("display_scale", 1.0))
	var format := str(def.get("format", "%.2f"))
	return format % (roundi(shown) if format.contains("%d") or format.contains("%+d") else shown)


## A row was edited: through the setting's edit callable (display changes with confirmation) or
## stored directly. Returns the stored value when known.
func _edit(id: String, value: Variant) -> Variant:
	var def := Settings.definition(id)
	if def.has("edit"):
		def.edit.call(value)
		return Settings.get_setting(id)
	return Settings.set_setting(id, value)


func _on_setting_changed(id: String, value: Variant) -> void:
	if _rows.has(id):
		var entry: Dictionary = _rows[id]
		var def := Settings.definition(id)
		if entry.control is CheckBox:
			(entry.control as CheckBox).set_pressed_no_signal(bool(value))
			(entry.control as CheckBox).text = "On" if value else "Off"
		elif entry.control is OptionButton:
			_fill_options(id, entry.control)
		elif entry.control is HSlider:
			(entry.control as HSlider).set_value_no_signal(float(value) * float(def.get("display_scale", 1.0)))
			(entry.value_label as Label).text = _format(def, value)
	if id.begins_with("video/"):
		_refill_video(id)
	_update_dynamic()


## Monitor and resolution lists depend on the monitor, the display mode and the connected
## monitors (VideoSettings); refilled after a video change or a monitor change.
func _refill_video(except_id := "") -> void:
	for other in ["video/resolution", "video/fullscreen_resolution", "video/monitor"]:
		if other != except_id and _rows.has(other):
			_fill_options(other, _rows[other].control)


## Enabled states, rows shown only in some cases (definition key "shown", e.g. the Resolution row
## of the current display mode) and notes that depend on other values.
func _update_dynamic() -> void:
	for id: String in _rows:
		var def := Settings.definition(id)
		var entry: Dictionary = _rows[id]
		var shown := bool(def.shown.call()) if def.has("shown") else true
		if def.has("shown"):
			(entry.row as Control).visible = shown
		if def.has("enabled") and entry.control is BaseButton:
			(entry.control as BaseButton).disabled = not bool(def.enabled.call())
		if def.has("help_dynamic") and entry.help:
			var text := str(def.help_dynamic.call())
			(entry.help as Label).text = text if text != "" else str(def.get("help", ""))
		if entry.help:
			(entry.help as Label).visible = shown and (entry.help as Label).text != ""


func _on_visibility_changed() -> void:
	_build_sidebar()
	var still := Settings.category_visible(current_category)
	show_category(current_category if still else Settings.visible_categories()[0].id)


# --- Footer -------------------------------------------------------------------------------------

func _save() -> void:
	var ok := Settings.save_now()
	Audio.play_ui(&"confirm" if ok else &"error")


func _on_saved(ok: bool, explicit: bool) -> void:
	if not ok:
		show_feedback(SAVE_FAILED_TEXT, true)
	elif explicit:
		show_feedback(SAVED_TEXT, false)
	elif _feedback_error:
		show_feedback("", false)  # a later automatic save worked again


## Inline feedback next to the footer buttons (never a popup). Empty = the idle note.
func show_feedback(text: String, error: bool) -> void:
	_feedback_error = error
	_feedback_left = FEEDBACK_SECONDS if text != "" and not error else 0.0
	_feedback.text = text if text != "" else IDLE_TEXT
	_feedback.theme_type_variation = &"FeedbackLabel" if text != "" else &"DimLabel"


func feedback_text() -> String:
	return _feedback.text


func _reset_category() -> void:
	Settings.reset_category(current_category)
	show_category(current_category)
	var label := _title.text
	show_feedback("%s settings reset to defaults." % label, false)


func _confirm_reset_all() -> void:
	var choice := await ModalDialog.ask(App.instance.dialog_layer() if App.instance else self, "Reset all settings",
		"Reset every setting in every category, including key and controller bindings, to its default?",
		["Reset All", "Cancel"], "Cancel", self, "Cancel")
	if choice == "Reset All" and is_inside_tree():
		Settings.reset_all()
		show_category(current_category)
		show_feedback("All settings reset to defaults.", false)


# --- Voice page (Batch 03 tools, unchanged behaviour) -----------------------------------------

func _build_voice(_panel: SettingsPanel, page: VBoxContainer) -> void:
	if not Product.voice_enabled():
		page.add_child(UIKit.label("Voice chat is disabled in this build.", &"DimLabel", true))
		return
	page.add_child(UIKit.label("Voice chat sends your microphone to the players in your session only while you transmit. Nothing is recorded, stored or analysed; your microphone is open only in a session or during a test.", &"DimLabel", true))
	var mode_row := UIKit.setting_row("Transmission")
	_mode_select = UIKit.option_button(Voice.MODE_LABELS, Voice.effective_mode())
	_mode_select.item_selected.connect(func(index: int) -> void:
		Audio.play_ui(&"select")
		Voice.set_mode(index as Voice.Mode))
	mode_row.add_child(_mode_select)
	page.add_child(mode_row)
	var ptt_row := UIKit.setting_row("Push-to-talk key")
	_ptt_label = UIKit.label("", &"", true)
	UIKit.expand(_ptt_label)
	ptt_row.add_child(_ptt_label)
	page.add_child(ptt_row)
	var tx_row := UIKit.setting_row("Outgoing voice")
	_tx_label = UIKit.label("", &"", true)
	UIKit.expand(_tx_label)
	tx_row.add_child(_tx_label)
	page.add_child(tx_row)
	var mic_row := UIKit.setting_row("Microphone")
	var devices := MicCapture.input_devices()
	var mic_select := UIKit.option_button(devices, devices.find(Voice.mic.preferred_device()))
	mic_select.item_selected.connect(func(index: int) -> void:
		Audio.play_ui(&"select")
		Voice.set_input_device(mic_select.get_item_text(index)))
	mic_row.add_child(mic_select)
	page.add_child(mic_row)
	_rows.erase("voice/gain_db")
	_add_voice_slider(page, "voice/gain_db")
	_add_voice_slider(page, "voice/threshold_db")
	# Microphone input (any mode, tests included) and outgoing transmission are shown apart
	# (Batch 03 round 2, correction 02): sound reaching the meter is not proof that anything is sent.
	var meter_row := UIKit.setting_row("Microphone input")
	_meter = ProgressBar.new()
	_meter.min_value = METER_MIN_DB
	_meter.max_value = 0.0
	_meter.show_percentage = false
	_meter.custom_minimum_size.y = 18
	_meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.expand(_meter)
	meter_row.add_child(_meter)
	_meter_label = UIKit.label("", &"DimLabel")
	_meter_label.custom_minimum_size.x = 150
	meter_row.add_child(_meter_label)
	page.add_child(meter_row)
	var test_row := UIKit.setting_row("Microphone test")
	_test_button = UIKit.button("Start test", func() -> void: Voice.set_mic_test(not Voice.mic_test, _loopback.button_pressed), &"click")
	test_row.add_child(_test_button)
	_loopback = CheckBox.new()
	_loopback.text = "Hear myself"
	_loopback.toggled.connect(func(on: bool) -> void:
		if Voice.mic_test:
			Voice.set_mic_test(true, on))
	test_row.add_child(_loopback)
	page.add_child(test_row)
	var cal_row := UIKit.setting_row("Speaking level")
	cal_row.add_child(UIKit.button("Calibrate (3 s)", func() -> void:
		_calibration_label.text = "Speak normally for 3 seconds..."
		Voice.start_calibration(), &"click"))
	cal_row.add_child(UIKit.button("Reset", func() -> void:
		Voice.reset_calibration()
		_calibration_label.text = "Calibration reset.", &"click"))
	page.add_child(cal_row)
	_calibration_label = UIKit.label("Calibration offset %+.0f dB." % Voice.intensity.calibration_db, &"DimLabel", true)
	page.add_child(_calibration_label)
	_status_label = UIKit.label("", &"DimLabel", true)
	page.add_child(_status_label)
	add_setting_row(page, "audio/voice_volume")
	page.add_child(UIKit.label("The test and calibration are local: nothing is sent while they run. Noise suppression and echo cancellation are not available with this voice system; use headphones to avoid echo. Voices play on the Audio output device. Per-player volume and mute are in Player Stats & Management.", &"DimLabel", true))


## Voice sliders use the generic row (range from VoiceConfig) although the setting has no generic
## widget: their rows sit between the custom voice rows.
func _add_voice_slider(page: VBoxContainer, id: String) -> void:
	var def := Settings.definition(id)
	def.erase("widget")
	add_setting_row(page, id)
	def.widget = "none"


func _refresh_voice() -> void:
	_refresh_test_banner()
	if _mode_select == null or not is_instance_valid(_mode_select):
		return
	_mode_select.select(Voice.effective_mode())
	_ptt_label.text = "%s (change it in Keybinds)" % Voice.ptt_key_text()
	_test_button.text = "Stop test" if Voice.mic_test else "Start test"
	var lines := PackedStringArray()
	if Voice.mic.status != MicCapture.Status.OFF:
		lines.append(Voice.mic.status_message)
	if not Voice.available():
		lines.append("No voice channel with the current network provider.")
	_status_label.text = "\n".join(lines)


func _refresh_test_banner() -> void:
	_test_banner.visible = Voice.mic_test or Voice.calibrating
	if Voice.calibrating:
		_test_banner.text = "CALIBRATING (local only): speak normally for 3 seconds. Nothing is sent meanwhile; the result is saved when it ends."
	elif Voice.mic_test:
		_test_banner.text = "MICROPHONE TEST RUNNING (local only%s): nothing is sent to other players. Stop the test to talk again." % (
			", you hear yourself" if Voice.test_monitor else "")


# --- Controller page ----------------------------------------------------------------------------

func _build_controller(_panel: SettingsPanel, page: VBoxContainer) -> void:
	page.add_child(UIKit.section_header("General"))
	page.set_meta(&"group", "General")
	var row := UIKit.setting_row("Controller")
	_controller_label = UIKit.label("", &"", true)
	UIKit.expand(_controller_label)
	row.add_child(_controller_label)
	page.add_child(row)
	_refresh_controller_label()
	for id in Settings.ids_in("controller"):
		add_setting_row(page, id)
	page.add_child(UIKit.section_header("Controller Bindings"))
	page.add_child(BindingsPage.new(self, true))


func _refresh_controller_label() -> void:
	if _controller_label == null or not is_instance_valid(_controller_label):
		return
	var pads := InputDevices.controllers()
	if pads.is_empty():
		_controller_label.text = "No controller detected. Xbox-compatible and PlayStation controllers can be connected at any time."
		return
	var active := pads.filter(func(p: Dictionary) -> bool: return p.active)
	var name: String = active[0].name if not active.is_empty() else pads[0].name
	_controller_label.text = "Using %s." % name
	if pads.size() > 1:
		_controller_label.text += " %d controllers connected: the last one whose button was pressed controls the game." % pads.size()


# --- Frame, input, closing ----------------------------------------------------------------------

func _process(delta: float) -> void:
	if _feedback_left > 0.0:
		_feedback_left -= delta
		if _feedback_left <= 0.0:
			show_feedback("", false)
	if _rows.has("video/monitor") or _rows.has("video/resolution"):
		_monitor_check -= delta
		if _monitor_check <= 0.0:
			_monitor_check = 2.0
			var signature := VideoSettings.monitors_signature()
			if signature != _monitors:
				if _monitors != "":
					_refill_video()
					_update_dynamic()
				_monitors = signature
	if _meter == null or not is_instance_valid(_meter):
		return
	_tx_label.text = Voice.transmission_status()
	if Voice.mic.is_running():
		var level := Voice.mic.meter_db
		_meter.value = clampf(level, METER_MIN_DB, 0.0)
		var heard := Voice.activity.effective_threshold()
		var note := ""
		if Voice.effective_mode() == Voice.Mode.VOICE_ACTIVATION:
			note = " · above threshold" if level >= heard else " · below %d" % roundi(heard)
		_meter_label.text = "%d dB%s" % [roundi(level), note]
	else:
		_meter.value = METER_MIN_DB
		_meter_label.text = "closed (start the test)"


func _input(event: InputEvent) -> void:
	if capturing:
		return
	if event.is_action_pressed("ui_category_next"):
		get_viewport().set_input_as_handled()
		_switch_category(1)
	elif event.is_action_pressed("ui_category_prev"):
		get_viewport().set_input_as_handled()
		_switch_category(-1)
	elif UIKit.menu_key(event, &"pause_menu") or event.is_action_pressed("ui_cancel"):
		# An open option list closes first (Godot handles its own Escape/B).
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		_close()


func _close() -> void:
	if is_queued_for_deletion():
		return
	if Voice.mic_test:
		Voice.set_mic_test(false)
	Settings.flush()
	closed.emit()
	queue_free()


func _exit_tree() -> void:
	if Voice.mic_test:
		Voice.set_mic_test(false)
