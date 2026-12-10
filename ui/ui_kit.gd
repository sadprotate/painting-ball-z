class_name UIKit
extends RefCounted
## Small helpers for building interface layouts in code. All styling comes from the project theme
## (gui/theme/custom = res://ui/theme/pbz_theme.tres, built by tools/art/build_theme.gd) and the
## palette (UIPalette); nothing here invents colours.
## Theme type variations: TitleLabel, HeaderLabel, SectionLabel (settings sections), DimLabel
## (notes), FeedbackLabel (save confirmations), HudLabel (outlined gameplay text), MainMenuButton,
## AccentButton, StripPanel. Spacing and widths below are the shared layout values
## (docs/features/settings_ui.md "Theme and components"); the Painting Ball Z components (title
## block, menu and accent buttons, strips, colour swatches, entrance animation) are described in
## presentation.md "Menu screens".

const SPACING := 12  ## between controls of a row, and around sections
const PAGE_SPACING := 10  ## between rows of a page
const ROW_LABEL_WIDTH := 240  ## every settings control starts at the same x
const CONTROL_MIN_WIDTH := 220
const CHECK_MIN_WIDTH := 90
const FOCUS_MARK := "› "  ## shown before a row's name while its control has keyboard/controller focus
const SWATCH_SIZE := 16  ## colour chips in lists and option buttons
const REVEAL_STEP := 0.045  ## seconds between controls fading in when a screen opens
const REVEAL_SEC := 0.22
## Dim layer strengths behind overlays (UIKit.scrim): the in-match menu lets the match show
## through, settings and dialogs dim more.
const SCRIM_MENU := 0.5
const SCRIM_WINDOW := 0.62
## PBZ-129: a short bright pulse confirming a change (shop purchases): modulate, back to white.
const FLASH_TINT := Color(1.8, 1.8, 1.5)
const FLASH_SEC := 0.45


## PBZ-142 (UI-03, MOV-14): keeps `target`'s text, built by `build` (a Callable returning the text,
## usually with PlayerInput.action_label), current when the bindings or the active device change
## (InputDevices.prompts_changed) for as long as `target` is in the tree. With `hide_empty` the
## control hides while the text is empty.
static func live_text(target: Control, build: Callable, hide_empty := false) -> void:
	var apply := func() -> void:
		if is_instance_valid(target):
			var text := str(build.call())
			target.set(&"text", text)
			if hide_empty:
				target.visible = text != ""
	apply.call()
	InputDevices.prompts_changed.connect(apply)
	target.tree_exited.connect(func() -> void:
		if InputDevices.prompts_changed.is_connected(apply):
			InputDevices.prompts_changed.disconnect(apply), CONNECT_ONE_SHOT)


## PBZ-142: a line naming a menu's controller buttons, shown only while a controller is the active
## device: "LB/RB: pages · A: select · B: back" (`pages` names what LB/RB switch; "" for none).
static func nav_hint(pages := "") -> Label:
	var hint := label("", &"DimLabel")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	live_text(hint, nav_hint_text.bind(pages), true)
	return hint


static func nav_hint_text(pages := "") -> String:
	if InputDevices == null or not InputDevices.using_controller:
		return ""
	var parts := PackedStringArray()
	if pages != "":
		parts.append("%s/%s: %s" % [PlayerInput.action_label(&"ui_category_prev"), PlayerInput.action_label(&"ui_category_next"), pages])
	parts.append("%s: select" % PlayerInput.action_label(&"ui_accept"))
	parts.append("%s: back" % PlayerInput.action_label(&"ui_cancel"))
	return " \u00b7 ".join(parts)


## PBZ-142 (UI-03): the first control under `root` that keyboard and controller focus can enter
## (shown, FOCUS_ALL, not a disabled button), in tree order; null if none.
static func first_focus(root: Node) -> Control:
	for child in root.get_children():
		var control := child as Control
		if control != null:
			if not control.visible:
				continue
			if control.focus_mode == Control.FOCUS_ALL and not (control is BaseButton and (control as BaseButton).disabled):
				return control
		var found := first_focus(child)
		if found != null:
			return found
	return null


## PBZ-142 (UI-03): down from every tab enters `page` (a text box taking focus by click only, or a
## list beside it, could otherwise be the nearer neighbour), and up from the page's first control
## returns to `selected`. Call when the page shown changes.
static func link_tabs(tabs: Array[Button], selected: Button, page: Control) -> void:
	var first := first_focus(page)
	for tab in tabs:
		tab.focus_neighbor_bottom = tab.get_path_to(first) if first != null else NodePath()
	if first != null and selected != null:
		first.focus_neighbor_top = first.get_path_to(selected)


## PBZ-142 (UI-03): up/down (D-pad, arrows) scroll `scroll` when focus cannot move further that
## way, so text below or above the last focusable control (awards, warnings) stays readable with a
## controller. Lists and text boxes keep their own up/down. True when it scrolled (the menu then
## marks the event handled).
static func scroll_at_edge(event: InputEvent, scroll: ScrollContainer, step := 80) -> bool:
	var down := event.is_action_pressed(&"ui_down", true)
	if not (down or event.is_action_pressed(&"ui_up", true)) or scroll == null or not scroll.is_visible_in_tree():
		return false
	var focus := scroll.get_viewport().gui_get_focus_owner()
	if focus is ItemList or focus is TextEdit or focus is Tree:
		return false
	if focus != null and focus.find_valid_focus_neighbor(SIDE_BOTTOM if down else SIDE_TOP) != null:
		return false
	var before := scroll.scroll_vertical
	scroll.scroll_vertical += step if down else -step
	return scroll.scroll_vertical != before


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


# --- Painting Ball Z components (PBZ-126) ------------------------------------------------------

## A screen's title: the display-face header over a paint stroke that paints itself in, and an
## optional dim subtitle. The header label is the block's first child.
static func title_block(title: String, subtitle: String = "") -> VBoxContainer:
	var block := vbox(2)
	block.add_child(label(title, &"HeaderLabel"))
	block.add_child(PaintStripe.new())
	if subtitle != "":
		block.add_child(label(subtitle, &"DimLabel", true))
	return block


## Large left-aligned main-menu button (MainMenuButton: display face, gold bar on the leading edge).
static func menu_button(text: String, on_pressed: Callable = Callable(), sound: StringName = &"click") -> Button:
	var b := button(text, on_pressed, sound)
	b.theme_type_variation = &"MainMenuButton"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


## Marks a screen's primary action (AccentButton: paint-orange with dark text).
static func accent(b: Button) -> Button:
	b.theme_type_variation = &"AccentButton"
	return b


## Small dark strip for status lines and footers laid directly over the menu backdrop.
static func strip_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"StripPanel"
	return panel


static var _swatches := {}


## Colour chip for lists and option buttons, cached per colour. Always placed beside the colour's
## name: colour is never the only information.
static func swatch(color: Color) -> Texture2D:
	var key := Color(color, 1.0).to_html(false)
	if not _swatches.has(key):
		var image := Image.create(SWATCH_SIZE, SWATCH_SIZE, false, Image.FORMAT_RGBA8)
		image.fill(UIPalette.INK)
		image.fill_rect(Rect2i(2, 2, SWATCH_SIZE - 4, SWATCH_SIZE - 4), Color(color, 1.0))
		_swatches[key] = ImageTexture.create_from_image(image)
	return _swatches[key]


## Entrance animation: the controls fade in one after another, `step` seconds apart. The tween
## belongs to `host`, so it ends with the screen.
static func reveal(host: Node, controls: Array, step: float = REVEAL_STEP) -> Tween:
	var items: Array[CanvasItem] = []
	for c: Variant in controls:
		if c is CanvasItem and is_instance_valid(c):
			items.append(c)
	if items.is_empty():
		return null
	var tween := host.create_tween().set_parallel(true)
	for i in items.size():
		items[i].modulate.a = 0.0
		tween.tween_property(items[i], "modulate:a", 1.0, REVEAL_SEC).set_delay(i * step)
	return tween


## The colour chip of `team` when team colours apply (GroupConfig.team_colors_apply), else null
## (PBZ-128 scoreboard, PBZ-130 HUD).
static func team_chip(team: int) -> Texture2D:
	var cfg := Groups.config
	if not cfg.team_colors_apply() or team < 0 or team >= cfg.team_colors.size() or not Groups.palette().is_valid_index(cfg.team_colors[team]):
		return null
	return swatch(Groups.palette().color_at(cfg.team_colors[team]))


## A short bright pulse of `control` (PBZ-129: purchase feedback); the returned tween runs on `control`.
static func flash(control: CanvasItem) -> Tween:
	control.modulate = FLASH_TINT
	var tween := control.create_tween()
	tween.tween_property(control, "modulate", Color.WHITE, FLASH_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return tween


## Full-screen dim layer behind an overlay (PBZ-127), in the palette's ink at `strength`.
static func scrim(parent: Control, strength: float = SCRIM_WINDOW) -> ColorRect:
	var dim := ColorRect.new()
	dim.color = Color(UIPalette.SCRIM, strength)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(dim)
	return dim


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
