class_name UIKit
extends RefCounted
## Small helpers for building neutral interface layouts in code. All styling comes from the
## project theme (gui/theme/custom = res://ui/theme/mft_theme.tres); nothing here sets colors.
## Theme type variations: TitleLabel, HeaderLabel, DimLabel.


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
