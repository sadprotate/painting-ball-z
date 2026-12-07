class_name VideoSettings
extends RefCounted
## Video settings (docs/features/settings_ui.md "Video"): display mode, monitor, window size,
## fullscreen resolution, V-Sync, FPS limit, render scale (brightness is applied with the
## environment by GraphicsSettings).
##
## Display modes: Windowed (resizable window of the chosen size, centred on the monitor; dragging
## its edges stores a custom size), Borderless (Window.MODE_FULLSCREEN: a borderless window covering
## the monitor) and Fullscreen (Window.MODE_EXCLUSIVE_FULLSCREEN). Godot never changes the
## monitor's own display mode: both fullscreen modes show the monitor's desktop resolution (set in
## Windows). Their Resolution setting (video/fullscreen_resolution) is the 3D render resolution:
## "native" = the desktop resolution, a smaller size renders the 3D view at that size (menus and
## text stay at the desktop resolution). Resolutions involved (F3 "Display"):
##   desktop  = the monitor's current Windows resolution (DisplayServer.screen_get_size; MFT cannot
##              read a panel's maximum physical resolution if Windows runs it lower)
##   window   = the game window's client area (windowed: video/resolution; fullscreen: the desktop)
##   3D view  = window × fullscreen resolution factor × render scale (Viewport.scaling_3d_scale)
## Sizes offered are generated per monitor (resolution_choices_for, fullscreen_choices_for): a
## catalogue of common sizes for every practical aspect ratio up to 7680 × 4320, the monitor's
## desktop size and fractions of it (its own aspect ratio, for unusual monitors), the default and
## the saved size; only sizes that fit the monitor's desktop resolution are listed.
##
## Safety: display mode, monitor and window size changes are applied as pending values
## (Settings.set_pending) with a 15 s "Keep these display settings?" confirmation (DisplayConfirm);
## nothing is saved until Keep, and Revert or the timeout restores the previous configuration. The
## fullscreen resolution changes only the 3D render size (no confirmation needed). At launch a
## missing monitor falls back to the primary one, a window larger than the monitor to the largest
## size that fits, a fullscreen resolution larger than the monitor to native. Command-line display
## options (--windowed, --fullscreen, --resolution, --position, --screen, -w, -f, -m) take
## precedence over the saved settings, which is also the recovery path: start with --windowed.

const CONFIRM_SECONDS := 15.0
## Common sizes by aspect ratio (a catalogue, not the only sizes: see resolution_choices_for).
const CATALOGUE: Array[Vector2i] = [
	# 4:3, 5:4, 3:2
	Vector2i(1024, 768), Vector2i(1280, 960), Vector2i(1280, 1024), Vector2i(1400, 1050), Vector2i(1600, 1200),
	Vector2i(1920, 1440), Vector2i(2048, 1536), Vector2i(2160, 1440), Vector2i(3000, 2000),
	# 16:10
	Vector2i(1280, 800), Vector2i(1440, 900), Vector2i(1680, 1050), Vector2i(1920, 1200), Vector2i(2560, 1600),
	Vector2i(2880, 1800), Vector2i(3840, 2400),
	# 16:9
	Vector2i(1152, 648), Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3200, 1800), Vector2i(3840, 2160), Vector2i(5120, 2880), Vector2i(7680, 4320),
	# 21:9 ultrawide
	Vector2i(2560, 1080), Vector2i(3440, 1440), Vector2i(3840, 1600), Vector2i(5120, 2160),
	# 32:9 super ultrawide
	Vector2i(3840, 1080), Vector2i(5120, 1440), Vector2i(7680, 2160),
]
## Fractions of the desktop size offered in its own aspect ratio.
const DESKTOP_FRACTIONS: Array[float] = [0.5, 2.0 / 3.0, 0.75, 5.0 / 6.0]
const MIN_SIZE := Vector2i(640, 360)
const MAX_SIZE := Vector2i(16384, 16384)
## Named aspect ratios for labels (width / height; matched within 3 %).
const ASPECTS := {"4:3": 4.0 / 3.0, "5:4": 1.25, "3:2": 1.5, "16:10": 1.6, "16:9": 16.0 / 9.0, "21:9": 64.0 / 27.0, "32:10": 3.2, "32:9": 32.0 / 9.0}
## Lowest 3D render factor from a fullscreen resolution (before render scale).
const MIN_FULLSCREEN_FACTOR := 0.25
const COMMAND_LINE_FLAGS: PackedStringArray = ["--windowed", "--fullscreen", "--maximized", "--resolution", "--position", "--screen", "-w", "-f", "-m"]
## Title bar and borders when the real decoration size is unknown.
const WINDOW_FRAME := Vector2i(16, 48)
## Seconds a drag-resized window must stay unchanged before its size is stored.
const RESIZE_SETTLE_SEC := 0.6

static var _resize_serial := 0
static var _watching := false


static func default_resolution() -> String:
	return "%dx%d" % [int(ProjectSettings.get_setting("display/window/size/viewport_width", 1152)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 648))]


static func parse_resolution(text: String) -> Vector2i:
	var parts := text.to_lower().split("x")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i.ZERO
	var size := Vector2i(parts[0].to_int(), parts[1].to_int())
	return size if size.x >= MIN_SIZE.x and size.y >= MIN_SIZE.y and size.x <= MAX_SIZE.x and size.y <= MAX_SIZE.y else Vector2i.ZERO


static func size_text(size: Vector2i) -> String:
	return "%dx%d" % [size.x, size.y]


## True when the display is managed elsewhere: no display server (headless) or display options on
## the command line (tests, recovery with --windowed).
static func display_locked() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	for arg in OS.get_cmdline_args():
		for flag in COMMAND_LINE_FLAGS:
			if arg == flag or arg.begins_with(flag + "="):
				return true
	return false


## The saved monitor, or the primary one when it is no longer connected (B06-U15: used to clamp to
## the last monitor, unlike the documented fallback).
static func screen_index() -> int:
	var index := int(Settings.get_setting("video/monitor"))
	if index >= 0 and index < DisplayServer.get_screen_count():
		return index
	return clampi(DisplayServer.get_primary_screen(), 0, maxi(0, DisplayServer.get_screen_count() - 1))


## Desktop resolution of a monitor (the selected one by default); ZERO when unknown (headless).
static func desktop_size(index := -1) -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return Vector2i.ZERO
	return DisplayServer.screen_get_size(screen_index() if index < 0 else index)


## Changes when a monitor is connected, removed or changes its desktop resolution (the settings
## page refreshes its lists then).
static func monitors_signature() -> String:
	var parts := PackedStringArray([str(DisplayServer.get_screen_count())])
	for i in DisplayServer.get_screen_count():
		parts.append(size_text(DisplayServer.screen_get_size(i)))
	return ",".join(parts)


static func monitor_choices() -> Array:
	return range(maxi(1, DisplayServer.get_screen_count()))


static func monitor_label(index: int) -> String:
	if index >= DisplayServer.get_screen_count():
		return "Monitor %d (not connected)" % (index + 1)
	var size := DisplayServer.screen_get_size(index)
	return "Monitor %d (%d × %d%s)" % [index + 1, size.x, size.y, ", main" if index == DisplayServer.get_primary_screen() else ""]


## "16:9", "21:9" …, or "" for other shapes.
static func aspect_name(size: Vector2i) -> String:
	if size.y <= 0:
		return ""
	var ratio := float(size.x) / float(size.y)
	for name: String in ASPECTS:
		if absf(ratio / float(ASPECTS[name]) - 1.0) <= 0.03:
			return name
	return ""


static func same_aspect(a: Vector2i, b: Vector2i) -> bool:
	return a.y > 0 and b.y > 0 and absf(float(a.x) * b.y / (float(a.y) * b.x) - 1.0) <= 0.01


## Even-sized fractions of the desktop size, in its aspect ratio.
static func desktop_fractions(desktop: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for f in DESKTOP_FRACTIONS:
		var size := Vector2i(roundi(desktop.x * f / 2.0) * 2, roundi(desktop.y * f / 2.0) * 2)
		if size.x >= MIN_SIZE.x and size.y >= MIN_SIZE.y:
			out.append(size)
	return out


## Window sizes for a monitor with this desktop size (ZERO = unknown: no limit): the catalogue,
## the desktop size and its fractions, the default and `extra` (saved or current) sizes that fit,
## smallest first.
static func resolution_choices_for(desktop: Vector2i, extra: Array = []) -> Array:
	var limit := desktop if desktop != Vector2i.ZERO else MAX_SIZE
	var candidates: Array[Vector2i] = CATALOGUE.duplicate()
	if desktop != Vector2i.ZERO:
		candidates.append(desktop)
		candidates.append_array(desktop_fractions(desktop))
	candidates.append(parse_resolution(default_resolution()))
	for text in extra:
		candidates.append(parse_resolution(str(text)))
	var sizes: Array[Vector2i] = []
	for size in candidates:
		if size != Vector2i.ZERO and size.x <= limit.x and size.y <= limit.y and not sizes.has(size):
			sizes.append(size)
	if sizes.is_empty():
		sizes.append(Vector2i(maxi(MIN_SIZE.x, limit.x), maxi(MIN_SIZE.y, limit.y)))
	sizes.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x * a.y < b.x * b.y or (a.x * a.y == b.x * b.y and a.x < b.x))
	return sizes.map(size_text)


## Fullscreen resolutions for a monitor: "native" first, then smaller sizes in the monitor's own
## aspect ratio (catalogue and fractions) and a valid saved size smaller than the desktop, largest
## first.
static func fullscreen_choices_for(desktop: Vector2i, saved := "") -> Array:
	var out: Array = ["native"]
	if desktop == Vector2i.ZERO:
		return out
	var candidates: Array[Vector2i] = CATALOGUE.duplicate()
	candidates.append_array(desktop_fractions(desktop))
	var sizes: Array[Vector2i] = []
	for size in candidates:
		if size.x < desktop.x and size.y < desktop.y and same_aspect(size, desktop) and not sizes.has(size):
			sizes.append(size)
	var kept := parse_resolution(saved)
	if kept != Vector2i.ZERO and kept.x <= desktop.x and kept.y <= desktop.y and kept != desktop and not sizes.has(kept):
		sizes.append(kept)
	sizes.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x * a.y > b.x * b.y)
	out.append_array(sizes.map(size_text))
	return out


static func resolution_choices() -> Array:
	return resolution_choices_for(desktop_size(), [str(Settings.get_setting("video/resolution"))])


static func fullscreen_choices() -> Array:
	return fullscreen_choices_for(desktop_size(), str(Settings.get_setting("video/fullscreen_resolution")))


## "1920 × 1080 (16:9)", "2560 × 1440 (16:9, monitor size)", "1500 × 900 (custom)".
static func resolution_label(text: String) -> String:
	var size := parse_resolution(text)
	if size == Vector2i.ZERO:
		return text
	var notes := PackedStringArray()
	var aspect := aspect_name(size)
	if aspect != "":
		notes.append(aspect)
	var desktop := desktop_size()
	if size == desktop:
		notes.append("monitor size")
	elif not CATALOGUE.has(size) and not desktop_fractions(desktop).has(size) and size != parse_resolution(default_resolution()):
		notes.append("custom")
	return "%d × %d%s" % [size.x, size.y, " (%s)" % ", ".join(notes) if not notes.is_empty() else ""]


## "Native (2560 × 1440)" or "1920 × 1080".
static func fullscreen_label(text: String) -> String:
	if text == "native":
		var desktop := desktop_size()
		return "Native (%d × %d)" % [desktop.x, desktop.y] if desktop != Vector2i.ZERO else "Native"
	var size := parse_resolution(text)
	return "%d × %d" % [size.x, size.y] if size != Vector2i.ZERO else text


static func windowed() -> bool:
	return Settings.get_setting("video/display_mode") == "windowed"


static func window_note() -> String:
	return "You can also drag the window edges to any size."


static func fullscreen_note() -> String:
	var desktop := desktop_size()
	var shown := "%d × %d" % [desktop.x, desktop.y] if desktop != Vector2i.ZERO else "its desktop resolution"
	return "The monitor stays at %s (set in Windows). A lower resolution renders the game at that size; menus and text stay sharp." % shown


## The saved window size, reduced to fit the monitor when it no longer does (another monitor, a
## lower desktop resolution): the largest offered size of the same shape, else the largest.
static func window_size() -> Vector2i:
	var size := parse_resolution(str(Settings.get_setting("video/resolution")))
	if size == Vector2i.ZERO:
		size = parse_resolution(default_resolution())
	return fit_window_size(size, desktop_size())


static func fit_window_size(size: Vector2i, desktop: Vector2i) -> Vector2i:
	if desktop == Vector2i.ZERO or (size.x <= desktop.x and size.y <= desktop.y):
		return size
	var fits := resolution_choices_for(desktop)
	for i in range(fits.size() - 1, -1, -1):
		if same_aspect(parse_resolution(fits[i]), size):
			return parse_resolution(fits[i])
	return parse_resolution(fits[fits.size() - 1])


## 3D render factor of the fullscreen resolution in a fullscreen mode (1.0 in windowed mode, for
## "native", or when the saved size does not fit the monitor).
static func fullscreen_factor() -> float:
	if windowed():
		return 1.0
	return fullscreen_factor_for(str(Settings.get_setting("video/fullscreen_resolution")), desktop_size())


static func fullscreen_factor_for(text: String, desktop: Vector2i) -> float:
	var size := parse_resolution(text)
	if text == "native" or size == Vector2i.ZERO or desktop == Vector2i.ZERO or size.x > desktop.x or size.y > desktop.y:
		return 1.0
	return clampf(minf(float(size.x) / desktop.x, float(size.y) / desktop.y), MIN_FULLSCREEN_FACTOR, 1.0)


## F3 line: "Display: windowed on monitor 1 · desktop 2560×1440 · window 1920×1080 · 3D 1920×1080".
static func diagnostics_text() -> String:
	if DisplayServer.get_name() == "headless":
		return "Display: headless"
	var window := _window()
	var desktop := desktop_size(window.current_screen)
	var size := window.size
	var scale := window.scaling_3d_scale
	return "Display: %s on monitor %d%s · desktop %s · window %s · 3D %s (%d%%)" % [Settings.get_setting("video/display_mode"),
		window.current_screen + 1, " (locked by command line)" if display_locked() else "", size_text(desktop), size_text(size),
		size_text(Vector2i(roundi(size.x * scale), roundi(size.y * scale))), roundi(scale * 100.0)]


static func _window() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


# --- Apply --------------------------------------------------------------------------------------

## Every video setting (startup).
static func apply_all() -> void:
	apply_display()
	apply_vsync()
	apply_fps_limit()
	apply_render_scale()


static func apply_display() -> void:
	if display_locked():
		return
	var window := _window()
	_watch_window(window)
	window.min_size = MIN_SIZE
	var mode := str(Settings.get_setting("video/display_mode"))
	var screen := screen_index()
	if window.mode != Window.MODE_WINDOWED and (mode == "windowed" or window.current_screen != screen):
		window.mode = Window.MODE_WINDOWED
	var moved := window.current_screen != screen
	if moved:
		window.current_screen = screen
	match mode:
		"borderless":
			window.mode = Window.MODE_FULLSCREEN
		"fullscreen":
			window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		_:
			var size := window_size()
			if moved or window.size != size:  # a size the player dragged stays where it is
				window.size = size
				window.position = window_position(size, window)
	apply_render_scale()
	AppLog.info("video", "Display: %s, monitor %d%s." % [mode, screen + 1, ", %s" % resolution_label(size_text(window.size)) if mode == "windowed" else
		", %s" % fullscreen_label(str(Settings.get_setting("video/fullscreen_resolution")))])


## Client-area position of a window of `size` centred in the monitor's usable area with its
## title bar and borders; a window taller or wider than that area starts at its top-left corner
## (title bar visible).
static func window_position(size: Vector2i, window: Window) -> Vector2i:
	var usable := DisplayServer.screen_get_usable_rect(screen_index())
	var frame := window.get_size_with_decorations() - window.size
	if frame.x < 0 or frame.y < 0 or frame.x > 64 or frame.y > 96:
		frame = WINDOW_FRAME
	var border := frame.x / 2
	var outer := size + frame
	var corner := usable.position + Vector2i(maxi(0, (usable.size.x - outer.x) / 2), maxi(0, (usable.size.y - outer.y) / 2))
	return corner + Vector2i(border, frame.y - border)


## Drag-resizing the window stores its size as a custom window size once it settles (windowed mode,
## not maximized, no display change waiting for confirmation). Not a display-mode change, so it is
## saved without the confirmation.
static func _watch_window(window: Window) -> void:
	if _watching:
		return
	_watching = true
	window.size_changed.connect(func() -> void:
		_resize_serial += 1
		var serial := _resize_serial
		window.get_tree().create_timer(RESIZE_SETTLE_SEC).timeout.connect(func() -> void: VideoSettings.adopt_window_size(serial)))


static func adopt_window_size(serial := -1) -> void:
	if serial >= 0 and serial != _resize_serial:
		return
	var window := _window()
	if display_locked() or window.mode != Window.MODE_WINDOWED or not windowed() or Settings.has_pending() or DisplayConfirm.is_open():
		return
	var text := size_text(window.size)
	if parse_resolution(text) != Vector2i.ZERO and text != str(Settings.get_setting("video/resolution")):
		Settings.set_setting("video/resolution", text)
		AppLog.info("video", "Window resized to %s; stored as the window size." % resolution_label(text))


static func apply_vsync() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if Settings.get_setting("video/vsync") else DisplayServer.VSYNC_DISABLED)


static func apply_fps_limit() -> void:
	Engine.max_fps = int(Settings.get_setting("video/fps_limit"))


## 3D render scale on the main viewport: render scale × fullscreen resolution factor (bilinear;
## menus and text are 2D and stay at full resolution). FSR is deliberately not used (Batch 05 brief).
static func apply_render_scale() -> void:
	var viewport := _window()
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = float(Settings.get_setting("video/render_scale")) * fullscreen_factor()


## Monitor refresh rate in Hz (0 when unknown).
static func refresh_rate() -> int:
	if DisplayServer.get_name() == "headless":
		return 0
	return roundi(DisplayServer.screen_get_refresh_rate(screen_index()))


## Short note under FPS Limit about V-Sync (the limit is a maximum, never a promise).
static func fps_note() -> String:
	var limit := int(Settings.get_setting("video/fps_limit"))
	if not Settings.get_setting("video/vsync"):
		return "The limit is a maximum; the actual frame rate depends on your PC." if limit > 0 else ""
	var hz := presented_refresh_rate()
	var hz_text := "%d Hz" % hz if hz > 0 else "its refresh rate"
	if limit == 0 or limit >= hz:
		return "V-Sync is on: the frame rate stays at or below your monitor's %s." % hz_text
	return "V-Sync is on and the limit is below your monitor's %s." % hz_text


## Rate V-Sync follows: the selected monitor in the fullscreen modes; in a window the Windows
## compositor's, which runs at the fastest connected monitor's rate when they differ (measured in
## v1.1.0: 180 FPS in a window on a 60 Hz monitor beside a 240 Hz one).
static func presented_refresh_rate() -> int:
	var hz := refresh_rate()
	if windowed() and DisplayServer.get_name() != "headless":
		for i in DisplayServer.get_screen_count():
			hz = maxi(hz, roundi(DisplayServer.screen_get_refresh_rate(i)))
	return hz


# --- Confirmation -------------------------------------------------------------------------------

## Display mode, monitor or window size chosen in the menu: applied now as a pending value; a
## 15 s confirmation keeps or reverts it (DisplayConfirm, in the dialog layer). A window that no
## longer fits a newly chosen monitor is re-fitted by apply_display().
static func request_display_change(id: String, value: Variant) -> void:
	if Settings.get_setting(id) == value:
		return
	Settings.set_pending(id, value)
	DisplayConfirm.open_or_restart()
