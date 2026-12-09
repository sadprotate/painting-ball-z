class_name UIKit
extends RefCounted
## Small helpers for building neutral interface layouts in code. All styling comes from the
## project theme (gui/theme/custom = res://ui/theme/pbz_theme.tres, built by tools/art/build_theme.gd); nothing here sets colors.
## Theme type variations: TitleLabel, HeaderLabel, SectionLabel (settings sections), DimLabel
## (notes), FeedbackLabel (save confirmations), HudLabel (outlined gameplay text). Spacing and
## widths below are the shared layout values (docs/features/settings_ui.md "Theme and components").

const SPACING := 12  ## between controls of a row, and around sections
const PAGE_SPACING := 10  ## between rows of a page
const ROW_LABEL_WIDTH := 240  ## every settings control starts at the same x
const CONTROL_MIN_WIDTH := 220
const CHECK_MIN_WIDTH := 90
const FOCUS_MARK := "› "  ## shown before a row's name while its control has keyboard/controller focus


## A rebindable action that closes a menu (pause_menu, interact, player_management). Menus read it
## in _input, before their buttons: a mouse button or the accept input bound to it would cancel
## every click or A press (B06-U03), so those always belong to the control instead.
static func menu_key(event: InputEvent, action: StringName) -> bool:
	if event is InputEventMouseButton or event.is_action_pressed(&"ui_accept"):
		return false
	return event.is_action_pressed(action)


## Full-screen container that centers a panel of at least min_size; returns the panel's VBox.
static func centered_panel(parent: Control, min_size: Vector2, separation: int = 12) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = min_size
	center.add_child(panel)
	var box := vbox(separation)
	panel.add_child(box)
	return box


static func vbox(separation: int = 8) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	return box


static func hbox(separation: int = 8) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	return box


static func label(text: String, variation: StringName = &"", wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 200
	return l


## Button with optional callback and interface sound (&"click", &"confirm", &"back", &"none").
static func button(text: String, on_pressed: Callable = Callable(), sound: StringName = &"click") -> Button:
	var b := Button.new()
	b.text = text
	b.set_meta("ui_sound", sound)
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	return b


static func line_edit(placeholder: String, max_length: int = 0) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.max_length = max_length
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return e


## Read-only, selectable text field (for codes and identifiers).
static func readonly_field(text: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.editable = false
	e.selecting_enabled = true
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return e


static func expand(control: Control, vertical: bool = false) -> Control:
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if vertical:
		control.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return control


static func spacer(height: int = 8) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = height
	return c


# --- Settings rows (Batch 05) --------------------------------------------------------------------

## Row with a fixed-width name; add the control(s) after it. The name shows FOCUS_MARK while a
## control registered with mark_focus() has focus (sliders and check boxes have no frame of their
## own that a controller user could see).
static func setting_row(text: String) -> HBoxContainer:
	var row := hbox(SPACING)
	var name_label := label(text)
	name_label.custom_minimum_size.x = ROW_LABEL_WIDTH
	name_label.clip_text = true
	row.add_child(name_label)
	return row


static func mark_focus(row: HBoxContainer, control: Control) -> void:
	var name_label := row.get_child(0) as Label
	var plain := name_label.text
	control.focus_entered.connect(func() -> void: name_label.text = FOCUS_MARK + plain)
	control.focus_exited.connect(func() -> void: name_label.text = plain)


## Section heading with a divider (e.g. "First Person" / "Third Person").
static func section_header(text: String) -> VBoxContainer:
	var box := vbox(4)
	box.add_child(spacer(4))
	box.add_child(label(text, &"SectionLabel"))
	box.add_child(HSeparator.new())
	return box


static func slider(min_value: float, max_value: float, step: float, value: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = min_value
	s.max_value = max_value
	s.step = step
	s.value = value
	s.custom_minimum_size.x = CONTROL_MIN_WIDTH
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	expand(s)
	return s


## Option list that never widens its container (long device names are clipped).
static func option_button(items: PackedStringArray, selected: int) -> OptionButton:
	var option := OptionButton.new()
	option.clip_text = true
	option.fit_to_longest_item = false
	option.custom_minimum_size.x = CONTROL_MIN_WIDTH
	expand(option)
	for item in items:
		option.add_item(item)
	option.select(clampi(selected, -1, items.size() - 1))
	return option


static func check(pressed: bool) -> CheckBox:
	var box := CheckBox.new()
	box.button_pressed = pressed
	box.text = "On" if pressed else "Off"
	# The engine's minimum width leaves no room for the spacing after the check icon ("O" shown).
	box.custom_minimum_size.x = CHECK_MIN_WIDTH
	box.toggled.connect(func(on: bool) -> void: box.text = "On" if on else "Off")
	return box
