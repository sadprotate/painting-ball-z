extends SceneTree
## PBZ-124 (ART_DIRECTION.md §3, §7; UI-01): builds res://ui/theme/pbz_theme.tres, Painting Ball Z's
## shared interface theme, so every value has one reproducible source.
##   godot --headless --path . -s tools/art/build_theme.gd -- --profile=dev8 --provider=none
## Style: deep navy panels with chamfered corners (top-left and bottom-right, the PBZ Display
## signature) and a hard comic drop shadow; slanted buttons edged in gold that fill gold on hover
## and paint-orange when pressed; a thick cyan focus ring for keyboard and controller navigation;
## the display face for titles, headers, buttons and tabs, Godot's default font for body text.
## Type variations used by UIKit and the screens keep their names (TitleLabel, HeaderLabel,
## SectionLabel, DimLabel, FeedbackLabel, HudLabel).

const OUT := "res://ui/theme/pbz_theme.tres"
const DISPLAY_FONT := "res://ui/theme/fonts/pbz_display.ttf"

# Palette (presentation.md "Interface theme").
const INK := Color("0d0f26")          # outlines, shadows, text on gold
const NAVY_DEEP := Color("0a1030")    # fields, tracks, lists
const NAVY := Color("141d4a")         # panels
const NAVY_LIGHT := Color("23307a")   # buttons, unselected tabs
const BLUE_EDGE := Color("3a5bd9")    # panel and field borders
const GOLD := Color("ffc21a")         # primary accent
const GOLD_LIGHT := Color("ffe066")
const ORANGE := Color("ff5a1f")       # pressed, paint accent
const CYAN := Color("3fe0ff")         # focus
const TEXT := Color("f2f4ff")
const TEXT_DIM := Color("a3add9")
const DISABLED_BG := Color("262c52")
const DISABLED_TEXT := Color("7c84aa")

const BUTTON_SKEW := 0.16
const CHAMFER := 10
const PANEL_CHAMFER := 22


func _init() -> void:
	var display := load(DISPLAY_FONT) as FontFile
	if display == null:
		printerr("cannot load %s" % DISPLAY_FONT)
		quit(1)
		return
	var t := Theme.new()
	t.default_font_size = 18
	_labels(t, display)
	_buttons(t, display)
	_fields(t)
	_containers(t, display)
	_ranges(t)
	var error := ResourceSaver.save(t, OUT)
	print("theme %s: %s" % [OUT, error_string(error)])
	quit(0 if error == OK else 1)


## A flat box with chamfered top-left and bottom-right corners (corner_detail 1 cuts straight).
func box(bg: Color, border: Color = Color.TRANSPARENT, width := 0, chamfer := CHAMFER, margin := Vector4(14, 6, 14, 6)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.corner_radius_top_left = chamfer
	s.corner_radius_bottom_right = chamfer
	s.corner_detail = 1
	s.anti_aliasing = true
	s.content_margin_left = margin.x
	s.content_margin_top = margin.y
	s.content_margin_right = margin.z
	s.content_margin_bottom = margin.w
	return s


func shadowed(s: StyleBoxFlat, offset: Vector2, alpha := 0.55) -> StyleBoxFlat:
	s.shadow_color = Color(INK, alpha)
	s.shadow_size = 1
	s.shadow_offset = offset
	return s


func focus_ring(chamfer := CHAMFER, skew := 0.0) -> StyleBoxFlat:
	var s := box(Color.TRANSPARENT, CYAN, 3, chamfer + 2)
	s.draw_center = false
	s.set_expand_margin_all(3)
	s.skew = Vector2(skew, 0)
	return s


func _labels(t: Theme, display: Font) -> void:
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", INK)
	var variations := {
		TitleLabel = [display, 56, GOLD, 12, Vector2(4, 5)],
		HeaderLabel = [display, 30, GOLD, 8, Vector2(3, 3)],
		SectionLabel = [display, 22, CYAN, 6, Vector2.ZERO],
	}
	for name: String in variations:
		var v: Array = variations[name]
		t.set_type_variation(name, "Label")
		t.set_font("font", name, v[0])
		t.set_font_size("font_size", name, v[1])
		t.set_color("font_color", name, v[2])
		t.set_color("font_outline_color", name, INK)
		t.set_constant("outline_size", name, v[3])
		if v[4] != Vector2.ZERO:
			t.set_color("font_shadow_color", name, Color(INK, 0.8))
			t.set_constant("shadow_offset_x", name, int(v[4].x))
			t.set_constant("shadow_offset_y", name, int(v[4].y))
			t.set_constant("shadow_outline_size", name, v[3])
	t.set_type_variation("DimLabel", "Label")
	t.set_color("font_color", "DimLabel", TEXT_DIM)
	t.set_font_size("font_size", "DimLabel", 15)
	t.set_type_variation("FeedbackLabel", "Label")
	t.set_color("font_color", "FeedbackLabel", TEXT)
	t.set_font_size("font_size", "FeedbackLabel", 16)
	t.set_type_variation("HudLabel", "Label")
	t.set_color("font_color", "HudLabel", TEXT)
	t.set_color("font_outline_color", "HudLabel", Color(INK, 0.9))
	t.set_constant("outline_size", "HudLabel", 5)
	t.set_font_size("font_size", "HudLabel", 16)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("normal", "RichTextLabel", box(NAVY_DEEP, BLUE_EDGE, 2, 8, Vector4(10, 8, 10, 8)))
	t.set_stylebox("focus", "RichTextLabel", focus_ring(8))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("panel", "TooltipPanel", box(NAVY, GOLD, 2, 8, Vector4(10, 6, 10, 6)))


func _button_styles(t: Theme, type: String, skew: float) -> void:
	var normal := shadowed(box(NAVY_LIGHT, GOLD, 2), Vector2(3, 3))
	var hover := shadowed(box(GOLD, INK, 2), Vector2(4, 4))
	var pressed := box(ORANGE, INK, 2)
	var disabled := box(DISABLED_BG, Color(DISABLED_TEXT, 0.5), 2)
	for s: StyleBoxFlat in [normal, hover, pressed, disabled]:
		s.skew = Vector2(skew, 0)
		s.content_margin_left = 18
		s.content_margin_right = 18
		s.content_margin_top = 7
		s.content_margin_bottom = 7
	pressed.shadow_offset = Vector2(1, 1)
	t.set_stylebox("normal", type, normal)
	t.set_stylebox("hover", type, hover)
	t.set_stylebox("pressed", type, pressed)
	t.set_stylebox("hover_pressed", type, pressed)
	t.set_stylebox("disabled", type, disabled)
	t.set_stylebox("focus", type, focus_ring(CHAMFER, skew))
	t.set_color("font_color", type, TEXT)
	t.set_color("font_hover_color", type, INK)
	t.set_color("font_focus_color", type, TEXT)
	t.set_color("font_hover_pressed_color", type, Color.WHITE)
	t.set_color("font_pressed_color", type, Color.WHITE)
	t.set_color("font_disabled_color", type, DISABLED_TEXT)
	t.set_color("icon_normal_color", type, TEXT)
	t.set_color("icon_hover_color", type, INK)
	t.set_color("icon_focus_color", type, TEXT)


func _buttons(t: Theme, display: Font) -> void:
	_button_styles(t, "Button", BUTTON_SKEW)
	t.set_font("font", "Button", display)
	t.set_font_size("font_size", "Button", 19)
	# Values (resolutions, devices, names) keep the body font: it has every symbol.
	_button_styles(t, "OptionButton", 0.0)
	t.set_color("font_hover_color", "OptionButton", INK)
	var empty := StyleBoxEmpty.new()
	for type: String in ["CheckBox", "CheckButton"]:
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			t.set_stylebox(state, type, empty)
		t.set_stylebox("focus", type, focus_ring(6))
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, GOLD_LIGHT)
		t.set_color("font_pressed_color", type, TEXT)
		t.set_color("font_focus_color", type, TEXT)
		t.set_color("font_disabled_color", type, DISABLED_TEXT)
	t.set_stylebox("panel", "PopupMenu", shadowed(box(NAVY, GOLD, 2, 8, Vector4(6, 6, 6, 6)), Vector2(5, 5)))
	t.set_stylebox("hover", "PopupMenu", box(GOLD, Color.TRANSPARENT, 0, 6, Vector4(8, 4, 8, 4)))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_color("font_disabled_color", "PopupMenu", DISABLED_TEXT)
	t.set_color("font_separator_color", "PopupMenu", TEXT_DIM)
	var line := StyleBoxLine.new()
	line.color = BLUE_EDGE
	line.thickness = 2
	t.set_stylebox("separator", "PopupMenu", line)


func _fields(t: Theme) -> void:
	var field := box(NAVY_DEEP, BLUE_EDGE, 2, 8, Vector4(10, 6, 10, 6))
	var readonly := box(Color(NAVY_DEEP, 0.7), Color(BLUE_EDGE, 0.5), 2, 8, Vector4(10, 6, 10, 6))
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("read_only", "LineEdit", readonly)
	t.set_stylebox("focus", "LineEdit", focus_ring(8))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(TEXT_DIM, 0.7))
	t.set_color("font_uneditable_color", "LineEdit", TEXT_DIM)
	t.set_color("caret_color", "LineEdit", GOLD)
	t.set_color("selection_color", "LineEdit", Color(BLUE_EDGE, 0.8))
	t.set_color("font_color", "SpinBox", TEXT)
	var selected := box(GOLD, Color.TRANSPARENT, 0, 6, Vector4(8, 4, 8, 4))
	var hovered := box(NAVY_LIGHT, Color.TRANSPARENT, 0, 6, Vector4(8, 4, 8, 4))
	for type: String in ["ItemList", "Tree"]:
		t.set_stylebox("panel", type, field)
		t.set_stylebox("focus", type, focus_ring(8))
		t.set_stylebox("selected", type, selected)
		t.set_stylebox("selected_focus", type, selected)
		t.set_stylebox("hovered", type, hovered)
		t.set_color("font_color", type, TEXT)
		t.set_color("font_selected_color", type, INK)
		t.set_color("font_hovered_color", type, TEXT)
	t.set_color("title_button_color", "Tree", TEXT_DIM)
	t.set_stylebox("title_button_normal", "Tree", box(NAVY_LIGHT, GOLD, 1, 6))
	t.set_stylebox("title_button_hover", "Tree", box(GOLD, INK, 1, 6))
	t.set_stylebox("title_button_pressed", "Tree", box(ORANGE, INK, 1, 6))


func _containers(t: Theme, display: Font) -> void:
	var panel := shadowed(box(Color(NAVY, 0.96), BLUE_EDGE, 3, PANEL_CHAMFER, Vector4(22, 18, 22, 18)), Vector2(8, 8))
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PanelContainer", panel)
	var line := StyleBoxLine.new()
	line.color = Color(BLUE_EDGE, 0.9)
	line.thickness = 2
	t.set_stylebox("separator", "HSeparator", line)
	t.set_constant("separation", "HSeparator", 10)
	var vline := StyleBoxLine.new()
	vline.color = Color(BLUE_EDGE, 0.9)
	vline.thickness = 2
	vline.vertical = true
	t.set_stylebox("separator", "VSeparator", vline)
	# Tabs (settings window): the selected tab gold.
	var tab_margin := Vector4(16, 6, 16, 6)
	var tab_selected := box(GOLD, INK, 2, 8, tab_margin)
	var tab_unselected := box(NAVY_LIGHT, BLUE_EDGE, 2, 8, tab_margin)
	var tab_hovered := box(BLUE_EDGE, GOLD, 2, 8, tab_margin)
	var tab_disabled := box(DISABLED_BG, Color.TRANSPARENT, 0, 8, tab_margin)
	for type: String in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", type, tab_selected)
		t.set_stylebox("tab_unselected", type, tab_unselected)
		t.set_stylebox("tab_hovered", type, tab_hovered)
		t.set_stylebox("tab_disabled", type, tab_disabled)
		t.set_stylebox("tab_focus", type, focus_ring(8))
		t.set_font("font", type, display)
		t.set_font_size("font_size", type, 17)
		t.set_color("font_selected_color", type, INK)
		t.set_color("font_unselected_color", type, TEXT)
		t.set_color("font_hovered_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, DISABLED_TEXT)
	t.set_stylebox("panel", "TabContainer", box(Color(NAVY, 0.96), BLUE_EDGE, 2, 12, Vector4(16, 14, 16, 14)))
	# Scroll bars.
	var track := box(Color(NAVY_DEEP, 0.8), Color.TRANSPARENT, 0, 4, Vector4(3, 3, 3, 3))
	var grabber := box(BLUE_EDGE, Color.TRANSPARENT, 0, 4)
	var grabber_hot := box(GOLD, Color.TRANSPARENT, 0, 4)
	var grabber_pressed := box(ORANGE, Color.TRANSPARENT, 0, 4)
	for type: String in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("scroll_focus", type, track)
		t.set_stylebox("grabber", type, grabber)
		t.set_stylebox("grabber_highlight", type, grabber_hot)
		t.set_stylebox("grabber_pressed", type, grabber_pressed)


func _ranges(t: Theme) -> void:
	var track := box(NAVY_DEEP, BLUE_EDGE, 2, 4, Vector4(0, 4, 0, 4))
	var fill := box(GOLD, Color.TRANSPARENT, 0, 4, Vector4(0, 4, 0, 4))
	var fill_hot := box(GOLD_LIGHT, Color.TRANSPARENT, 0, 4, Vector4(0, 4, 0, 4))
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_hot)
	t.set_stylebox("focus", "HSlider", focus_ring(4))
	t.set_stylebox("background", "ProgressBar", box(NAVY_DEEP, BLUE_EDGE, 2, 6, Vector4(2, 2, 2, 2)))
	t.set_stylebox("fill", "ProgressBar", box(GOLD, Color.TRANSPARENT, 0, 6))
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_color("font_outline_color", "ProgressBar", INK)
	t.set_constant("outline_size", "ProgressBar", 4)
