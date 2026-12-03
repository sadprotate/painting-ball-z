class_name SettingsPanel
extends Control
## Settings available in this version (docs/features/settings_ui.md): Audio (bus volumes, output
## device) and Voice (communication.md "Voice settings": microphone, transmission mode, push-to-
## talk key, gain, activation threshold with a live level meter, local microphone test,
## speaking-level calibration). Only working options are shown. Every change applies and saves per
## profile at once (no Save button; the footer confirms each save, round 2 correction 04); a
## banner marks the local microphone test and calibration, which never change the saved settings.
## Opening settings never pauses the game or the multiplayer session.

signal closed

const SHOWN_BUSES := {Master = "Master volume", Music = "Music", UI = "Interface sounds", Effects = "Effects", Ambience = "Ambience", Voice = "Incoming voice"}
const LABEL_WIDTH := 200  # widest row name ("Activation threshold") fits: every control starts at the same x
const METER_MIN_DB := -70.0
## One window for every tab (round 2, correction 03): this size, reduced to fit the screen; pages
## scroll vertically and never widen it (option buttons do not size to their longest item).
const WINDOW_SIZE := Vector2(720, 620)
const SCREEN_MARGIN := 24.0
const AUTO_SAVE_TEXT := "Changes apply immediately and are saved automatically for this profile. There is no Save button."
const SAVED_NOTE_SECONDS := 3.0

var _pages: Dictionary = {}  # name -> Control
var _tabs: Dictionary = {}  # name -> tab Button
var _first: Control
var _binding := false
var _ptt_button: Button
var _meter: ProgressBar
var _meter_label: Label
var _status_label: Label
var _tx_label: Label
var _calibration_label: Label
var _test_button: Button
var _loopback: CheckBox
var _mode_select: OptionButton
var _window: Control  # the settings window (PanelContainer)
var _scroll: ScrollContainer
var _save_label: Label
var _test_banner: Label
var _saved_left := 0.0
var _save_failed := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := UIKit.centered_panel(self, Vector2.ZERO, 12)
	_window = box.get_parent()
	_fit_window()
	get_viewport().size_changed.connect(_fit_window)
	box.add_child(UIKit.label("Settings", &"HeaderLabel"))
	var tabs := UIKit.hbox()
	box.add_child(tabs)
	var group := ButtonGroup.new()
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE  # same content width with or without a scrollbar
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_scroll)
	var pages := UIKit.vbox(0)
	UIKit.expand(pages)
	_scroll.add_child(pages)
	for page_name: String in ["Audio", "Voice"]:
		var tab := UIKit.button(page_name, _show_page.bind(page_name), &"select")
		tab.toggle_mode = true
		tab.button_group = group
		tabs.add_child(tab)
		_tabs[page_name] = tab
		var page := UIKit.vbox(10)
		UIKit.expand(page)
		pages.add_child(page)
		_pages[page_name] = page
		if page_name == "Audio":
			tab.button_pressed = true
	_build_audio(_pages.Audio)
	_build_voice(_pages.Voice)
	_show_page("Audio")
	_test_banner = UIKit.label("", &"", true)
	_test_banner.visible = false
	box.add_child(_test_banner)
	var row := UIKit.hbox(12)
	_save_label = UIKit.label("", &"DimLabel", true)
	UIKit.expand(_save_label)
	row.add_child(_save_label)
	var close := UIKit.button("Close", _close, &"back")
	close.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(close)
	box.add_child(row)
	_update_save_label()
	Settings.saved.connect(_on_saved)
	Voice.changed.connect(_refresh_voice)
	Voice.calibration_finished.connect(func(_ok: bool, message: String) -> void: _calibration_label.text = message)
	_refresh_voice()
	_first.grab_focus.call_deferred()


func _show_page(page_name: String) -> void:
	for key: String in _pages:
		(_pages[key] as Control).visible = key == page_name
		(_tabs[key] as Button).set_pressed_no_signal(key == page_name)
	_scroll.scroll_vertical = 0


func _fit_window() -> void:
	var screen := get_viewport_rect().size
	_window.custom_minimum_size = Vector2(minf(WINDOW_SIZE.x, screen.x - 2.0 * SCREEN_MARGIN),
			minf(WINDOW_SIZE.y, screen.y - 2.0 * SCREEN_MARGIN))


# --- Audio ------------------------------------------------------------------------------------

func _build_audio(page: VBoxContainer) -> void:
	for bus: String in SHOWN_BUSES:
		var slider := _slider_row(page, SHOWN_BUSES[bus], 0, 100, 1, round(Audio.get_volume(bus) * 100.0), "%d%%",
			func(v: float) -> void: Audio.set_volume(bus, v / 100.0))
		if _first == null:
			_first = slider
	var outputs := MicCapture.output_devices()
	if outputs.size() > 1:
		_option_row(page, "Output device", outputs, Audio.output_device(), func(device: String) -> void:
			Audio.set_output_device(device))
	page.add_child(UIKit.label("Graphics and control settings arrive in a later version.", &"DimLabel", true))


# --- Voice ------------------------------------------------------------------------------------

func _build_voice(page: VBoxContainer) -> void:
	if not Product.voice_enabled():
		page.add_child(UIKit.label("Voice chat is disabled in this build.", &"DimLabel", true))
		return
	page.add_child(UIKit.label("Voice chat sends your microphone to the players in your session only while you transmit. Nothing is recorded, stored or analysed; your microphone is open only in a session or during a test.", &"DimLabel", true))
	_mode_select = _option_row(page, "Transmission", Voice.MODE_LABELS, Voice.MODE_LABELS[Voice.effective_mode()], func(label: String) -> void:
		Voice.set_mode(Voice.MODE_LABELS.find(label) as Voice.Mode))
	var ptt_row := _row(page, "Push-to-talk key")
	_ptt_button = UIKit.button("", _begin_binding, &"click")
	_ptt_button.clip_text = true
	UIKit.expand(_ptt_button)
	ptt_row.add_child(_ptt_button)
	_tx_label = UIKit.label("", &"", true)
	UIKit.expand(_tx_label)
	_row(page, "Outgoing voice").add_child(_tx_label)
	_option_row(page, "Microphone", MicCapture.input_devices(), Voice.mic.current_input_device(), func(device: String) -> void:
		Voice.set_input_device(device))
	_slider_row(page, "Microphone gain", Voice.config.gain_min_db, Voice.config.gain_max_db, 1, Voice.gain_db(), "%+d dB",
		func(v: float) -> void: Voice.set_gain_db(v))
	_slider_row(page, "Activation threshold", Voice.config.threshold_min_db, Voice.config.threshold_max_db, 1, Voice.threshold_db(), "%d dB",
		func(v: float) -> void: Voice.set_threshold_db(v))
	# Microphone input (any mode, tests included) and outgoing transmission are shown apart
	# (round 2, correction 02): sound reaching the meter is not proof that anything is sent.
	var meter_row := _row(page, "Microphone input")
	_meter = ProgressBar.new()
	_meter.min_value = METER_MIN_DB
	_meter.max_value = 0.0
	_meter.show_percentage = false
	_meter.custom_minimum_size.y = 18
	UIKit.expand(_meter)
	meter_row.add_child(_meter)
	_meter_label = UIKit.label("", &"DimLabel")
	_meter_label.custom_minimum_size.x = 150
	meter_row.add_child(_meter_label)
	var test_row := _row(page, "Microphone test")
	_test_button = UIKit.button("Start test", _toggle_test, &"click")
	test_row.add_child(_test_button)
	_loopback = CheckBox.new()
	_loopback.text = "Hear myself"
	_loopback.toggled.connect(func(on: bool) -> void:
		if Voice.mic_test:
			Voice.set_mic_test(true, on))
	test_row.add_child(_loopback)
	var cal_row := _row(page, "Speaking level")
	cal_row.add_child(UIKit.button("Calibrate (3 s)", func() -> void:
		_calibration_label.text = "Speak normally for 3 seconds..."
		Voice.start_calibration(), &"click"))
	cal_row.add_child(UIKit.button("Reset", func() -> void:
		Voice.reset_calibration()
		_calibration_label.text = "Calibration reset.", &"click"))
	_calibration_label = UIKit.label("Calibration offset %+.0f dB." % Voice.intensity.calibration_db, &"DimLabel", true)
	page.add_child(_calibration_label)
	_status_label = UIKit.label("", &"DimLabel", true)
	page.add_child(_status_label)
	page.add_child(UIKit.label("The test and calibration are local: nothing is sent while they run. Noise suppression and echo cancellation are not available with this voice system; use headphones to avoid echo. Per-player volume and mute are in Player Management (Tab).", &"DimLabel", true))


# --- Save feedback and test state (round 2, correction 04) --------------------------------------

func _on_saved(ok: bool) -> void:
	_save_failed = not ok
	_saved_left = SAVED_NOTE_SECONDS if ok else 0.0
	_update_save_label()


func _update_save_label() -> void:
	if _save_failed:
		_save_label.text = "Could not save the settings (see the log). Changes stay active until you exit."
	elif _saved_left > 0.0:
		_save_label.text = "Saved. The change is already active."
	else:
		_save_label.text = AUTO_SAVE_TEXT
	_save_label.theme_type_variation = &"DimLabel" if not _save_failed and _saved_left <= 0.0 else &""


func _refresh_test_banner() -> void:
	_test_banner.visible = Voice.mic_test or Voice.calibrating
	if Voice.calibrating:
		_test_banner.text = "CALIBRATING (local only): speak normally for 3 seconds. Nothing is sent meanwhile; the result is saved when it ends."
	elif Voice.mic_test:
		_test_banner.text = "MICROPHONE TEST RUNNING (local only%s): nothing is sent to other players. Your settings are already active and saved; stop the test to talk again." % (
			", you hear yourself" if Voice.test_monitor else "")


func _refresh_voice() -> void:
	_refresh_test_banner()
	if _ptt_button == null:
		return
	if not _binding:
		_ptt_button.text = Voice.ptt_key_text()
	if _mode_select:
		_mode_select.select(Voice.effective_mode())
	_test_button.text = "Stop test" if Voice.mic_test else "Start test"
	var lines := PackedStringArray()
	if Voice.mic.status != MicCapture.Status.OFF:
		lines.append(Voice.mic.status_message)
	if not Voice.available():
		lines.append("No voice channel with the current network provider.")
	_status_label.text = "\n".join(lines)


func _process(delta: float) -> void:
	if _saved_left > 0.0:
		_saved_left -= delta
		if _saved_left <= 0.0:
			_update_save_label()
	if _meter == null:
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


func _toggle_test() -> void:
	Voice.set_mic_test(not Voice.mic_test, _loopback.button_pressed)


func _begin_binding() -> void:
	_binding = true
	_ptt_button.text = "Press a key or mouse button (Escape cancels)"


# --- Rows -------------------------------------------------------------------------------------

func _row(page: VBoxContainer, text: String) -> HBoxContainer:
	var row := UIKit.hbox(12)
	var name_label := UIKit.label(text)
	name_label.custom_minimum_size.x = LABEL_WIDTH
	row.add_child(name_label)
	page.add_child(row)
	return row


func _slider_row(page: VBoxContainer, text: String, min_value: float, max_value: float, step: float, value: float,
		format: String, on_change: Callable) -> HSlider:
	var row := _row(page, text)
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.value = value
	slider.custom_minimum_size.x = 220
	UIKit.expand(slider)
	var value_label := UIKit.label(format % slider.value)
	value_label.custom_minimum_size.x = 64
	slider.value_changed.connect(func(v: float) -> void:
		on_change.call(v)
		value_label.text = format % v)
	slider.drag_ended.connect(func(_changed: bool) -> void: Audio.play_ui(&"select"))
	row.add_child(slider)
	row.add_child(value_label)
	return slider


func _option_row(page: VBoxContainer, text: String, items: PackedStringArray, current: String, on_select: Callable) -> OptionButton:
	var row := _row(page, text)
	var option := OptionButton.new()
	option.clip_text = true
	option.fit_to_longest_item = false  # long device names must not widen the window
	option.custom_minimum_size.x = 220
	UIKit.expand(option)
	for item in items:
		option.add_item(item)
	option.select(maxi(0, items.find(current)))
	option.item_selected.connect(func(index: int) -> void:
		Audio.play_ui(&"select")
		on_select.call(option.get_item_text(index)))
	row.add_child(option)
	return option


# --- Input ------------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _binding:
		var key := event as InputEventKey
		var mouse := event as InputEventMouseButton
		if key and key.pressed and not key.echo:
			get_viewport().set_input_as_handled()
			_binding = false
			if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
				pass
			elif InputMap.event_is_action(key, &"chat_open") or InputMap.event_is_action(key, &"pause_menu"):
				Audio.play_ui(&"error")  # Enter/Escape stay reserved for chat and menus
			else:
				Voice.set_ptt_event(key)
				Audio.play_ui(&"confirm")
			_refresh_voice()
		elif mouse and mouse.pressed and mouse.button_index >= MOUSE_BUTTON_MIDDLE and mouse.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			get_viewport().set_input_as_handled()
			_binding = false
			Voice.set_ptt_event(mouse)
			Audio.play_ui(&"confirm")
			_refresh_voice()
		return
	if event.is_action_pressed("pause_menu"):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		_close()


func _close() -> void:
	if is_queued_for_deletion():
		return
	if Voice.mic_test:
		Voice.set_mic_test(false)
	closed.emit()
	queue_free()


func _exit_tree() -> void:
	if Voice.mic_test:
		Voice.set_mic_test(false)
