class_name SettingsSchema
extends RefCounted
## Every MFT player setting, in menu order: the central place for player-facing defaults, ranges,
## labels and categories (docs/features/settings_ui.md "Settings architecture"). Where a gameplay
## resource already owns a default (CameraConfig, PlayerConfig, VoiceConfig, Audio.DEFAULT_VOLUMES,
## GraphicsSettings.PRESETS, project.godot [input] for bindings), the schema reads it from there,
## so each default exists exactly once. Edit a default here (or in that resource); no UI script
## repeats it. Games register their own settings with Settings.define() (same keys as below).
##
## Each runtime effect lives in `apply` (called on change, reset and confirmation); the owning
## systems read their values at startup through Settings.get_setting().


static func register_all(s: Node) -> void:
	_gameplay(s)
	_camera(s)
	_video(s)
	_graphics(s)
	_audio(s)
	_voice(s)
	_controls(s)
	_controller(s)


static func _percent(def: Dictionary) -> Dictionary:
	def.merge({min = 0.0, max = 1.0, step = 0.05, display_scale = 100.0, format = "%d%%"})
	return def


static func _gameplay(s: Node) -> void:
	var c := "gameplay"
	s.define({id = "gameplay/show_fps", category = c, group = "Interface", label = "Show FPS", default = false})
	s.define({id = "gameplay/show_ping", category = c, group = "Interface", label = "Show Ping", default = false})
	s.define({id = "gameplay/show_crosshair", category = c, group = "Interface", label = "Show Crosshair", default = true})
	# PBZ-028 (GAME.md §17 "Nameplates"): each player chooses whose names are shown; the project
	# setting nameplates/visibility is the default. Hidden when the game has nameplates off.
	s.define({id = "gameplay/nameplates", category = c, group = "Interface", label = "Nameplates",
		default = NameplateConfig.project_visibility(), options = NameplateConfig.MODES,
		option_labels = ["All Players", "Teammates", "Opponents", "Off"],
		help = "Whose names appear above other players (never through walls).",
		visible = func() -> bool: return bool(ProjectSettings.get_setting("nameplates/enabled", true)),
		apply = func(v: String) -> void: NameplateConfig.current().visibility = v})
	# PBZ-143 (GAME.md §13): the thin glow in each player's colour around other players (PlayerOutline).
	s.define({id = "gameplay/player_outlines", category = c, group = "Interface", label = "Player Outlines", default = true,
		help = "A thin glow in each player's colour around other players. Never shown through walls."})
	s.define(_percent({id = "gameplay/screen_shake", category = c, group = "Comfort", label = "Screen Shake Intensity",
		default = 1.0, help = "Camera jolts such as landing. 0% turns them off."}))
	s.define(_percent({id = "gameplay/head_bob", category = c, group = "Comfort", label = "Head Bob Intensity",
		default = 1.0, help = "View movement while walking and breathing. 0% turns it off."}))
	# Hidden until a game provides an effect (PlayerCamera.motion_blur_provider): Godot 4.7 Forward+
	# has no built-in motion blur (Batch 05 Task 11).
	s.define({id = "gameplay/motion_blur", category = c, group = "Comfort", label = "Motion Blur", default = false,
		visible = func() -> bool: return PlayerCamera.motion_blur_provider.is_valid(),
		apply = func(_v: bool) -> void: PlayerCamera.refresh_motion_blur()})
	s.define({id = "gameplay/crouch_mode", category = c, group = "Movement", label = "Crouch Behavior", default = "hold",
		options = ["hold", "toggle"], option_labels = ["Hold", "Toggle"],
		apply = func(_v: String) -> void: PlayerInput.reset_toggles()})


static func _camera(s: Node) -> void:
	var c := "camera"
	var cam := CameraConfig.load_default()
	s.define({id = "camera/fov", category = c, group = "First Person", label = "Field of View", type = TYPE_INT,
		default = clampi(roundi(cam.fov), 55, 95), min = 55, max = 95, step = 1, format = "%d° vertical"})


static func _video(s: Node) -> void:
	var c := "video"
	var display_edit := func(id: String) -> Callable:
		return func(v: Variant) -> void: VideoSettings.request_display_change(id, v)
	var apply_display := func(_v: Variant) -> void: VideoSettings.apply_display()
	s.define({id = "video/display_mode", category = c, label = "Display Mode", default = "windowed",
		options = ["windowed", "borderless", "fullscreen"], option_labels = ["Windowed", "Borderless", "Fullscreen"],
		edit = display_edit.call("video/display_mode"), apply = apply_display})
	s.define({id = "video/monitor", category = c, label = "Monitor", type = TYPE_INT, default = 0, min = 0, max = 15,
		choices = func() -> Array: return VideoSettings.monitor_choices(),
		option_labels = func(v: int) -> String: return VideoSettings.monitor_label(v),
		shown = func() -> bool: return DisplayServer.get_screen_count() > 1,
		edit = display_edit.call("video/monitor"), apply = apply_display})
	# Window size (Windowed) and fullscreen resolution (Borderless/Fullscreen) are separate settings
	# with one "Resolution" row each; only the row of the current mode is shown (settings_ui.md "Video").
	s.define({id = "video/resolution", category = c, label = "Resolution", default = VideoSettings.default_resolution(),
		validate = func(v: String) -> Variant: return v if VideoSettings.parse_resolution(v) != Vector2i.ZERO else null,
		choices = func() -> Array: return VideoSettings.resolution_choices(),
		option_labels = func(v: String) -> String: return VideoSettings.resolution_label(v),
		shown = func() -> bool: return VideoSettings.windowed(),
		help_dynamic = func() -> String: return VideoSettings.window_note(),
		edit = display_edit.call("video/resolution"), apply = apply_display})
	s.define({id = "video/fullscreen_resolution", category = c, label = "Resolution", default = "native",
		validate = func(v: String) -> Variant: return v if v == "native" or VideoSettings.parse_resolution(v) != Vector2i.ZERO else null,
		choices = func() -> Array: return VideoSettings.fullscreen_choices(),
		option_labels = func(v: String) -> String: return VideoSettings.fullscreen_label(v),
		shown = func() -> bool: return not VideoSettings.windowed(),
		help_dynamic = func() -> String: return VideoSettings.fullscreen_note(),
		apply = func(_v: String) -> void: VideoSettings.apply_render_scale()})
	s.define({id = "video/vsync", category = c, label = "V-Sync", default = true,
		apply = func(_v: bool) -> void: VideoSettings.apply_vsync()})
	s.define({id = "video/fps_limit", category = c, label = "FPS Limit", type = TYPE_INT, default = 0,
		options = [30, 60, 120, 144, 165, 240, 0], option_labels = ["30 FPS", "60 FPS", "120 FPS", "144 FPS", "165 FPS", "240 FPS", "Unlimited"],
		help_dynamic = func() -> String: return VideoSettings.fps_note(),
		apply = func(_v: int) -> void: VideoSettings.apply_fps_limit()})
	s.define({id = "video/render_scale", category = c, label = "Render Scale", default = 1.0, min = 0.5, max = 1.0, step = 0.05,
		display_scale = 100.0, format = "%d%%", help = "Lower values render the 3D view at a lower resolution for speed. Menus and text stay sharp.",
		apply = func(_v: float) -> void: VideoSettings.apply_render_scale()})
	s.define({id = "video/brightness", category = c, label = "Brightness", default = 1.0, min = 0.8, max = 1.2, step = 0.05,
		display_scale = 100.0, format = "%d%%", help = "Game picture only; unlit areas stay dark.",
		apply = func(_v: float) -> void: GraphicsSettings.apply_environment()})


static func _graphics(s: Node) -> void:
	var c := "graphics"
	var sync := func(_v: Variant) -> void: GraphicsSettings.on_option_changed()
	var preset_default := func(id: String) -> Callable:
		return func() -> Variant: return GraphicsSettings.preset_value(GraphicsSettings.DEFAULT_PRESET, id)
	s.define({id = "graphics/preset", category = c, label = "Quality Preset", default = GraphicsSettings.DEFAULT_PRESET,
		options = ["low", "medium", "high", "ultra", "custom"], option_labels = ["Low", "Medium", "High", "Ultra", "Custom"],
		help = "Low suits low-spec PCs. Changing an option below switches to Custom.",
		apply = func(v: String) -> void: GraphicsSettings.select_preset(v)})
	s.define({id = "graphics/shadow_quality", category = c, label = "Shadow Quality", default = preset_default.call("graphics/shadow_quality"),
		options = ["low", "medium", "high", "ultra"], option_labels = ["Low", "Medium", "High", "Ultra"], apply = sync})
	s.define({id = "graphics/anti_aliasing", category = c, label = "Anti-Aliasing", default = preset_default.call("graphics/anti_aliasing"),
		options = ["off", "fxaa", "smaa", "msaa2", "msaa4", "taa"],
		option_labels = ["Off", "FXAA", "SMAA", "MSAA 2×", "MSAA 4×", "TAA"], apply = sync})
	s.define({id = "graphics/ambient_occlusion", category = c, label = "Ambient Occlusion", default = preset_default.call("graphics/ambient_occlusion"),
		options = ["off", "low", "medium", "high"], option_labels = ["Off", "Low", "Medium", "High"], apply = sync})
	s.define({id = "graphics/bloom", category = c, label = "Bloom", default = preset_default.call("graphics/bloom"), apply = sync})
	# PBZ-083: the stylized outline pass (OutlinePass applies the level itself).
	s.define({id = "graphics/outlines", category = c, label = "Outlines", default = preset_default.call("graphics/outlines"),
		options = ["off", "low", "high"], option_labels = ["Off", "Low", "High"],
		help = "Stylized outlines around the world and players. Low costs less.", apply = sync})
	# PBZ-103: live views through portals (PortalViews follows the level itself).
	s.define({id = "graphics/portal_views", category = c, label = "Portal Views", default = preset_default.call("graphics/portal_views"),
		options = ["off", "low", "medium", "high"], option_labels = ["Off", "Low", "Medium", "High"],
		help = "How many portals show the view through them at once, and how sharp. Off shows coloured surfaces only.", apply = sync})
	# PBZ-132: particle budgets of auras and effects (GraphicsSettings.effects()).
	s.define({id = "graphics/effects", category = c, label = "Effects", default = preset_default.call("graphics/effects"),
		options = ["low", "medium", "high"], option_labels = ["Low", "Medium", "High"],
		help = "Particles of auras, movement and impacts, speed lines, paint splats kept, and arena scatter props (from the next arena). Low costs less.", apply = sync})
	# Extension points, hidden in MFT (no textured content; materials use no anisotropic filter):
	# a game with textures shows them with Settings.set_hidden(id, false) (Batch 05 Task 21).
	s.define({id = "graphics/texture_quality", category = c, label = "Texture Quality", default = "high",
		options = ["low", "medium", "high"], option_labels = ["Low", "Medium", "High"], visible = false, apply = sync})
	s.define({id = "graphics/anisotropic_filtering", category = c, label = "Anisotropic Filtering", type = TYPE_INT, default = 4,
		options = [0, 2, 4, 8, 16], option_labels = ["Off", "2×", "4×", "8×", "16×"], visible = false, apply = sync})


static func _audio(s: Node) -> void:
	var c := "audio"
	s.define({id = "audio/output_device", category = c, label = "Output Device", default = AudioManager.OUTPUT_DEFAULT,
		choices = func() -> Array: return Array(AudioServer.get_output_device_list()),
		visible = func() -> bool: return AudioServer.get_output_device_list().size() > 1,
		help = "Voices play on this device too." if Product.voice_enabled() else "",  # PBZ-127: no voice in Painting Ball Z
		apply = func(v: String) -> void: Audio.apply_output_device(v)})
	for entry: Dictionary in AudioManager.VOLUME_SETTINGS:
		AudioManager.define_volume(s, entry.bus, entry.label, entry.category)
	s.define({id = "audio/mute_unfocused", category = c, label = "Mute When Unfocused", default = false,
		help = "Silences all game sound, voices included, while another window is active. Your microphone is not affected." \
			if Product.voice_enabled() else "Silences all game sound while another window is active.",  # PBZ-127
		apply = func(_v: bool) -> void: Audio.refresh_focus_mute()})


static func _voice(s: Node) -> void:
	var c := "voice"
	var vc := VoiceConfig.load_default()
	# Edited by the custom rows of the Voice page (ui/settings_panel.gd): widget "none".
	s.define({id = "voice/mode", category = c, label = "Transmission", type = TYPE_INT, default = 0,  # Voice.Mode.VOICE_ACTIVATION
		options = [0, 1, 2], widget = "none", apply = func(_v: int) -> void: Voice.apply_mode_setting()})
	s.define({id = "voice/input_device", category = c, label = "Microphone", default = MicCapture.DEFAULT_DEVICE, widget = "none",
		apply = func(v: String) -> void: Voice.apply_input_device(v)})
	s.define({id = "voice/gain_db", category = c, label = "Microphone Gain", default = vc.default_gain_db,
		min = vc.gain_min_db, max = vc.gain_max_db, step = 1.0, format = "%+d dB", widget = "none",
		apply = func(v: float) -> void: Voice.mic.gain_db = v})
	s.define({id = "voice/threshold_db", category = c, label = "Activation Threshold", default = vc.default_threshold_db,
		min = vc.threshold_min_db, max = vc.threshold_max_db, step = 1.0, format = "%d dB", widget = "none",
		apply = func(v: float) -> void: Voice.activity.threshold_db = v})
	s.define({id = "voice/calibration_db", category = c, label = "Speaking level calibration", default = 0.0,
		min = -vc.calibration_limit_db, max = vc.calibration_limit_db, widget = "none",
		apply = func(v: float) -> void: Voice.intensity.calibration_db = v})
	# Acknowledgement of the microphone notice, not a preference: kept by Reset Defaults.
	s.define({id = "voice/consent", category = c, label = "Microphone notice", default = "", options = ["", "granted", "declined"],
		widget = "none", resettable = false})


static func _controls(s: Node) -> void:
	var c := "controls"
	s.define({id = "controls/mouse_sensitivity_x", category = c, group = "Mouse Sensitivity", label = "Horizontal Sensitivity",
		default = 1.0, min = 0.1, max = 5.0, step = 0.05, format = "%.2f"})
	s.define({id = "controls/mouse_sensitivity_y", category = c, group = "Mouse Sensitivity", label = "Vertical Sensitivity",
		default = 1.0, min = 0.1, max = 5.0, step = 0.05, format = "%.2f"})
	s.define({id = "controls/invert_x", category = c, group = "Camera Input", label = "Invert X-axis", default = false,
		help = "Mouse and controller."})
	s.define({id = "controls/invert_y", category = c, group = "Camera Input", label = "Invert Y-axis", default = false})


static func _controller(s: Node) -> void:
	var c := "controller"
	# Hook only: nothing in MFT vibrates, so the row stays hidden (InputDevices.vibrate()).
	s.define({id = "controller/vibration", category = c, group = "General", label = "Vibration", default = true,
		visible = func() -> bool: return InputDevices.vibration_used})
	s.define({id = "controller/look_sensitivity_x", category = c, group = "Camera Sensitivity", label = "Horizontal Sensitivity",
		default = 1.0, min = 0.1, max = 3.0, step = 0.05, format = "%.2f"})
	s.define({id = "controller/look_sensitivity_y", category = c, group = "Camera Sensitivity", label = "Vertical Sensitivity",
		default = 1.0, min = 0.1, max = 3.0, step = 0.05, format = "%.2f"})
	s.define({id = "controller/left_deadzone", category = c, group = "Analog Deadzones", label = "Left Stick Deadzone",
		default = 0.2, min = 0.05, max = 0.5, step = 0.01, display_scale = 100.0, format = "%d%%",
		apply = func(_v: float) -> void: InputActions.apply_deadzones()})
	s.define({id = "controller/right_deadzone", category = c, group = "Analog Deadzones", label = "Right Stick Deadzone",
		default = 0.15, min = 0.05, max = 0.5, step = 0.01, display_scale = 100.0, format = "%d%%",
		apply = func(_v: float) -> void: InputActions.apply_deadzones()})
	if not Product.controller_enabled():
		s.set_hidden("controller", true)
