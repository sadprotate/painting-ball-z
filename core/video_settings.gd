class_name VideoSettings
extends RefCounted
## Video settings (docs/features/settings_ui.md "Video"): display mode, monitor, resolution, V-Sync,
## FPS limit, render scale (brightness is applied with the environment by GraphicsSettings).
##
## Display modes: Windowed (resizable window of the chosen resolution, centred on the monitor),
## Borderless (Window.MODE_FULLSCREEN: a borderless window covering the monitor) and Fullscreen
## (Window.MODE_EXCLUSIVE_FULLSCREEN). Godot never changes the monitor's own display mode, so both
## fullscreen modes run at the desktop resolution and refresh rate: Resolution applies to Windowed
## only (use Render Scale for a lower 3D resolution) and no Refresh Rate setting exists.
##
## Safety: display mode, monitor and resolution changes are applied as pending values
## (Settings.set_pending) with a 15 s "Keep these display settings?" confirmation (DisplayConfirm);
## nothing is saved until Keep, and Revert or the timeout restores the previous configuration. At
## launch a missing monitor falls back to the primary one and a resolution larger than the monitor to
## the largest that fits. Command-line display options (--windowed, --fullscreen, --resolution,
## --position, --screen, -w, -f, -m) take precedence over the saved settings, which is also the
## recovery path: start the game with --windowed.

const CONFIRM_SECONDS := 15.0
const COMMON_SIZES: Array[Vector2i] = [Vector2i(1024, 768), Vector2i(1152, 648), Vector2i(1280, 720), Vector2i(1280, 800),
	Vector2i(1280, 1024), Vector2i(1366, 768), Vector2i(1440, 900), Vector2i(1600, 900), Vector2i(1680, 1050),
	Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2560, 1080), Vector2i(2560, 1440), Vector2i(2560, 1600),
	Vector2i(3440, 1440), Vector2i(3840, 2160)]
const COMMAND_LINE_FLAGS: PackedStringArray = ["--windowed", "--fullscreen", "--maximized", "--resolution", "--position", "--screen", "-w", "-f", "-m"]
## Space for the title bar and borders when a window must fit the monitor's usable area.
const WINDOW_FRAME := Vector2i(16, 48)


static func default_resolution() -> String:
	return "%dx%d" % [int(ProjectSettings.get_setting("display/window/size/viewport_width", 1152)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 648))]


static func parse_resolution(text: String) -> Vector2i:
	var parts := text.to_lower().split("x")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i.ZERO
	var size := Vector2i(parts[0].to_int(), parts[1].to_int())
	return size if size.x >= 640 and size.y >= 360 and size.x <= 16384 and size.y <= 16384 else Vector2i.ZERO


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


static func monitor_choices() -> Array:
	return range(maxi(1, DisplayServer.get_screen_count()))


static func monitor_label(index: int) -> String:
	if index >= DisplayServer.get_screen_count():
		return "Monitor %d (not connected)" % (index + 1)
	var size := DisplayServer.screen_get_size(index)
	return "Monitor %d (%d × %d)" % [index + 1, size.x, size.y]


## Largest window size that fits the usable area of the selected monitor.
static func max_window_size() -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return Vector2i(16384, 16384)
	return DisplayServer.screen_get_usable_rect(screen_index()).size - WINDOW_FRAME


## Window sizes offered for the selected monitor: common sizes that fit, the default and the saved
## size (when it fits), smallest first.
static func resolution_choices() -> Array:
	var limit := max_window_size()
	var sizes: Array[Vector2i] = []
	for size in COMMON_SIZES:
		if size.x <= limit.x and size.y <= limit.y:
			sizes.append(size)
	for text in [default_resolution(), str(Settings.get_setting("video/resolution"))]:
		var size := parse_resolution(text)
		if size != Vector2i.ZERO and size.x <= limit.x and size.y <= limit.y and not sizes.has(size):
			sizes.append(size)
	if sizes.is_empty():
		sizes.append(Vector2i(mini(limit.x, 1152), mini(limit.y, 648)))
	sizes.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x * a.y < b.x * b.y)
	return sizes.map(func(size: Vector2i) -> String: return "%dx%d" % [size.x, size.y])


static func resolution_label(text: String) -> String:
	var size := parse_resolution(text)
	return "%d × %d" % [size.x, size.y] if size != Vector2i.ZERO else text


static func resolution_note() -> String:
	if Settings.get_setting("video/display_mode") == "windowed":
		return ""
	var size := DisplayServer.screen_get_size(screen_index()) if DisplayServer.get_name() != "headless" else Vector2i.ZERO
	return "Fullscreen modes use the monitor's resolution (%d × %d). Use Render Scale to lower the 3D resolution." % [size.x, size.y]


## The saved window size, reduced to fit the monitor when it no longer does (another monitor, a
## lower desktop resolution).
static func window_size() -> Vector2i:
	var size := parse_resolution(str(Settings.get_setting("video/resolution")))
	var limit := max_window_size()
	if size == Vector2i.ZERO:
		size = parse_resolution(default_resolution())
	if size.x > limit.x or size.y > limit.y:
		var fits := resolution_choices()
		size = parse_resolution(fits[fits.size() - 1])
	return size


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
	var mode := str(Settings.get_setting("video/display_mode"))
	var screen := screen_index()
	if window.mode != Window.MODE_WINDOWED and (mode == "windowed" or window.current_screen != screen):
		window.mode = Window.MODE_WINDOWED
	if window.current_screen != screen:
		window.current_screen = screen
	match mode:
		"borderless":
			window.mode = Window.MODE_FULLSCREEN
		"fullscreen":
			window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		_:
			var size := window_size()
			window.size = size
			var usable := DisplayServer.screen_get_usable_rect(screen)
			window.position = usable.position + (usable.size - size) / 2
	AppLog.info("video", "Display: %s, monitor %d%s." % [mode, screen + 1, ", %s" % resolution_label("%dx%d" % [window.size.x, window.size.y]) if mode == "windowed" else ""])


static func apply_vsync() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if Settings.get_setting("video/vsync") else DisplayServer.VSYNC_DISABLED)


static func apply_fps_limit() -> void:
	Engine.max_fps = int(Settings.get_setting("video/fps_limit"))


## 3D render scale on the main viewport (bilinear; menus and text are 2D and stay at full
## resolution). FSR is deliberately not used (Batch 05 brief).
static func apply_render_scale() -> void:
	var viewport := _window()
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = float(Settings.get_setting("video/render_scale"))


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
	var hz := refresh_rate()
	var hz_text := "%d Hz" % hz if hz > 0 else "its refresh rate"
	if limit == 0 or limit >= hz:
		return "V-Sync is on: the frame rate stays at or below your monitor's %s." % hz_text
	return "V-Sync is on and the limit is below your monitor's %s." % hz_text


# --- Confirmation -------------------------------------------------------------------------------

## Display mode, monitor or resolution chosen in the menu: applied now as a pending value; a
## 15 s confirmation keeps or reverts it (DisplayConfirm, in the dialog layer).
static func request_display_change(id: String, value: Variant) -> void:
	if Settings.get_setting(id) == value:
		return
	Settings.set_pending(id, value)
	if id == "video/monitor" and Settings.get_setting("video/display_mode") == "windowed":
		pass  # the window size is re-fitted to the new monitor by apply_display()
	DisplayConfirm.open_or_restart()
