extends SceneTree
## PBZ-124 (ART_DIRECTION.md §3, §7; UI-01): builds res://ui/theme/pbz_theme.tres, Painting Ball Z's
## shared interface theme, so every value has one reproducible source.
##   godot --headless --path . -s tools/art/build_theme.gd -- --profile=dev8 --provider=none
## Style: deep navy panels with chamfered corners (top-left and bottom-right, the PBZ Display
## signature) and a hard comic drop shadow; slanted buttons edged in gold that fill gold on hover
## and paint-orange when pressed; a thick cyan focus ring for keyboard and controller navigation;
## the display face for titles, headers, buttons and tabs, Godot's default font for body text.
## Type variations used by UIKit and the screens keep their names (TitleLabel, HeaderLabel,
## SectionLabel, DimLabel, FeedbackLabel, HudLabel); PBZ-126 adds MainMenuButton (large main-menu
## buttons with a gold edge bar), AccentButton (a screen's primary action, paint-orange) and
## StripPanel (small dark strips over the menu backdrop); PBZ-127 adds SideTab (the settings
## categories: the selected one gold, like the tabs); PBZ-128 adds RowPanel and RowPanelSelf (the
## scoreboard's rows; the local player's edged in gold); PBZ-129 adds ShopRow (the shop's upgrade
## rows: navy, the selected one gold-edged, readable under light and gold text), PriceLabel (gold
## prices) and MoneyLabel (the shop's wallet and timer figures); PBZ-130 adds the arcade HUD's
## HudPlate (translucent dark plates at the screen edges), HudCaption, HudValue, HudTimer,
## HudMoney, HudWarning and the HudBar, HudBarGas and HudBarReload progress bars; PBZ-131 the combat
## announcements (Announce, AnnounceHead, AnnounceKill, AnnounceRingOut, AnnounceRemoval,
## AnnounceAura), PointsLabel, HudStreak and HudBarAura; PBZ-148: the kill feed (FeedName, FeedYou,
## FeedKill, FeedHead, FeedRingOut).

const OUT := "res://ui/theme/pbz_theme.tres"
## PBZ-130: opacity of the HUD plates (TEXT_DIM captions keep 4.5:1 even over a white sky).
const HUD_PLATE_ALPHA := 0.82
const DISPLAY_FONT := "res://ui/theme/fonts/pbz_display.ttf"

# Palette: ui/theme/ui_palette.gd (UIPalette), shared with the screens.
const P := preload("res://ui/theme/ui_palette.gd")
const INK := P.INK
const NAVY_DEEP := P.NAVY_DEEP
const NAVY := P.NAVY
const NAVY_LIGHT := P.NAVY_LIGHT
const BLUE_EDGE := P.BLUE_EDGE
const GOLD := P.GOLD
const GOLD_LIGHT := P.GOLD_LIGHT
const ORANGE := P.ORANGE
const CYAN := P.CYAN
const TEXT := P.TEXT
const TEXT_DIM := P.TEXT_DIM
const DISABLED_BG := P.DISABLED_BG
const DISABLED_TEXT := P.DISABLED_TEXT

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
		MoneyLabel = [display, 30, GOLD, 6, Vector2(2, 2)],  # PBZ-129: the shop's wallet and timer
		# PBZ-130: the arcade HUD (outlined: readable over any part of the arena).
		HudCaption = [display, 13, TEXT_DIM, 4, Vector2.ZERO],
		HudValue = [display, 22, TEXT, 6, Vector2(2, 2)],
		HudTimer = [display, 32, GOLD, 8, Vector2(2, 2)],
		HudMoney = [display, 22, GOLD, 6, Vector2(2, 2)],
		HudWarning = [display, 22, ORANGE, 7, Vector2(2, 2)],
		HudStreak = [display, 18, GOLD_LIGHT, 5, Vector2(2, 2)],  # PBZ-131: the aura tier
		# PBZ-131: combat announcements (one per kind; shapes and words differ too) and points.
		Announce = [display, 46, P.HIT_BODY, 12, Vector2(3, 4)],
		AnnounceHead = [display, 46, P.HIT_HEAD, 12, Vector2(3, 4)],
		AnnounceKill = [display, 46, P.HIT_KILL, 12, Vector2(3, 4)],
		AnnounceRingOut = [display, 46, P.HIT_RING_OUT, 12, Vector2(3, 4)],
		AnnounceRemoval = [display, 46, P.HIT_REMOVAL, 12, Vector2(3, 4)],
		AnnounceAura = [display, 46, GOLD_LIGHT, 12, Vector2(3, 4)],
		PointsLabel = [display, 26, GOLD, 7, Vector2(2, 2)],
		# PBZ-148: the kill feed (names, the local player, and its tag per cause; words differ too).
		FeedName = [display, 15, TEXT, 4, Vector2(1, 1)],
		FeedYou = [display, 15, GOLD, 4, Vector2(1, 1)],
		FeedKill = [display, 15, P.HIT_KILL, 4, Vector2(1, 1)],
		FeedHead = [display, 15, P.HIT_HEAD, 4, Vector2(1, 1)],
		FeedRingOut = [display, 15, P.HIT_RING_OUT, 4, Vector2(1, 1)],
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
	t.set_type_variation("PriceLabel", "Label")  # PBZ-129: affordable prices
	t.set_color("font_color", "PriceLabel", GOLD)
	t.set_font_size("font_size", "PriceLabel", 18)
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
	# PBZ-126: main-menu buttons, large with a thick gold bar on the leading edge.
	t.set_type_variation("MainMenuButton", "Button")
	_button_styles(t, "MainMenuButton", BUTTON_SKEW)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var s := t.get_stylebox(state, "MainMenuButton") as StyleBoxFlat
		s.border_width_left = 9
		s.content_margin_left = 30
		s.content_margin_right = 26
		s.content_margin_top = 9
		s.content_margin_bottom = 9
	(t.get_stylebox("hover", "MainMenuButton") as StyleBoxFlat).border_color = ORANGE
	t.set_font_size("font_size", "MainMenuButton", 28)
	# PBZ-126: a screen's primary action (Create Lobby, Join, Ready, Start Match): paint-orange.
	t.set_type_variation("AccentButton", "Button")
	_button_styles(t, "AccentButton", BUTTON_SKEW)
	var accent := t.get_stylebox("normal", "AccentButton") as StyleBoxFlat
	accent.bg_color = ORANGE
	accent.border_color = INK
	var accent_pressed := t.get_stylebox("pressed", "AccentButton").duplicate() as StyleBoxFlat
	accent_pressed.bg_color = GOLD_LIGHT
	t.set_stylebox("pressed", "AccentButton", accent_pressed)
	t.set_stylebox("hover_pressed", "AccentButton", accent_pressed)
	for color: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color",
			"icon_normal_color", "icon_hover_color", "icon_focus_color"]:
		t.set_color(color, "AccentButton", INK)
	# PBZ-127: settings category buttons (toggle buttons in a group): the selected one gold.
	t.set_type_variation("SideTab", "Button")
	_button_styles(t, "SideTab", BUTTON_SKEW)
	var side_normal := t.get_stylebox("normal", "SideTab") as StyleBoxFlat
	side_normal.border_color = BLUE_EDGE
	var side_hover := t.get_stylebox("hover", "SideTab") as StyleBoxFlat
	side_hover.bg_color = BLUE_EDGE
	side_hover.border_color = GOLD
	var side_selected := (t.get_stylebox("hover", "Button") as StyleBoxFlat).duplicate() as StyleBoxFlat
	t.set_stylebox("pressed", "SideTab", side_selected)
	t.set_stylebox("hover_pressed", "SideTab", side_selected)
	t.set_color("font_hover_color", "SideTab", TEXT)
	for color: String in ["font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(color, "SideTab", INK)
	# PBZ-129: shop upgrade rows (toggle buttons in a group whose labels are child Labels, so every
	# state keeps a navy background): the selected row gold-edged, hover lighter.
	t.set_type_variation("ShopRow", "Button")
	var row_normal := box(NAVY_DEEP, BLUE_EDGE, 1, 8, Vector4(14, 4, 14, 4))
	var row_hover := box(NAVY_LIGHT, GOLD_LIGHT, 2, 8, Vector4(14, 4, 14, 4))
	var row_selected := box(NAVY_LIGHT, GOLD, 3, 8, Vector4(14, 4, 14, 4))
	t.set_stylebox("normal", "ShopRow", row_normal)
	t.set_stylebox("hover", "ShopRow", row_hover)
	t.set_stylebox("pressed", "ShopRow", row_selected)
	t.set_stylebox("hover_pressed", "ShopRow", row_selected)
	t.set_stylebox("disabled", "ShopRow", row_normal)
	t.set_stylebox("focus", "ShopRow", focus_ring(8))
	for color: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(color, "ShopRow", TEXT)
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
	# PBZ-126: small dark strips (status lines, footers) over the menu backdrop.
	t.set_type_variation("StripPanel", "PanelContainer")
	t.set_stylebox("panel", "StripPanel", box(Color(NAVY_DEEP, 0.88), Color(BLUE_EDGE, 0.7), 2, 12, Vector4(14, 7, 14, 7)))
	# PBZ-128: scoreboard rows; the local player's row lighter and edged in gold.
	t.set_type_variation("RowPanel", "PanelContainer")
	t.set_stylebox("panel", "RowPanel", box(Color(NAVY_DEEP, 0.75), Color.TRANSPARENT, 0, 8, Vector4(8, 3, 8, 3)))
	t.set_type_variation("RowPanelSelf", "PanelContainer")
	t.set_stylebox("panel", "RowPanelSelf", box(NAVY_LIGHT, GOLD, 2, 8, Vector4(8, 3, 8, 3)))
	# PBZ-130: the HUD's plates (dark enough for dim captions over a bright sky) and bars.
	t.set_type_variation("HudPlate", "PanelContainer")
	t.set_stylebox("panel", "HudPlate", box(Color(NAVY_DEEP, HUD_PLATE_ALPHA), Color(BLUE_EDGE, 0.85), 2, 10, Vector4(12, 6, 12, 6)))
	for bar: Array in [["HudBar", GOLD], ["HudBarGas", CYAN], ["HudBarReload", ORANGE], ["HudBarAura", GOLD_LIGHT]]:
		t.set_type_variation(bar[0], "ProgressBar")
		t.set_stylebox("background", bar[0], box(Color(INK, 0.85), Color(BLUE_EDGE, 0.6), 1, 3, Vector4.ZERO))
		t.set_stylebox("fill", bar[0], box(bar[1], Color.TRANSPARENT, 0, 3, Vector4.ZERO))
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
