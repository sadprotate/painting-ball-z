class_name DiagnosticsOverlay
extends PanelContainer
## Toggleable network diagnostics (action toggle_diagnostics, default F3). Shows only values
## that are actually measured; everything else is reported as unavailable.

const MAX_WIDTH := 1100.0

var _label: Label
var _timer := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(12, 12)
	modulate.a = 0.92
	_label = Label.new()
	_label.theme_type_variation = &"DimLabel"
	_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # long voice lines wrap inside the window
	add_child(_label)
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_diagnostics"):
		visible = not visible
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.25
	_label.custom_minimum_size.x = clampf(get_viewport_rect().size.x - 48.0, 200.0, MAX_WIDTH)
	var provider := Online.provider
	var host := Session.host_entry()
	var lines := PackedStringArray([
		"%s · F3 to hide" % Product.build_info(),
		"FPS: %d" % Engine.get_frames_per_second(),
		"Provider: %s (%s)" % [provider.get_provider_name(), provider.status_message],
		"EOS library: %s" % ("loaded" if Online.is_eos_library_loaded() else "NOT LOADED"),
		"Profile: %s" % Profile.display_name(),
		"Session state: %s%s" % [Session.State.keys()[Session.state], " (host)" if Session.is_host else ""],
		"Connection: %s" % Session.connection_status_text(),
		"Transport link: %s" % (provider.transport_links() if provider.transport_links() != "" else "-"),
		"Lobby code: %s" % lobby_code_text(),
		"Players: %s" % (("%d/%d" % [Session.roster.size(), int(Session.lobby.get("capacity", 0))]) if Session.is_in_session() else "-"),
		"Local player ID: %s" % (provider.local_user_id if provider.local_user_id != "" else "not signed in"),
		"Local name: %s" % Settings.get_player_name(),
		"Local peer ID: %s" % (str(Session.local_peer_id()) if Session.local_peer_id() != 0 else "-"),
		"Host: %s" % ("%s (%s)" % [host.name, host.user_id] if not host.is_empty() else "-"),
		"Ping: %s" % _ping_text(),
		"Packet loss: not measured",
	])
	if Product.voice_enabled():
		lines.append(Voice.diagnostics_text())
	lines.append(Acoustics.diagnostics_text())
	lines.append(Admin.diagnostics_text())
	_label.text = "\n".join(lines)


## Never the real code, even after Show Code (streamer safety, playtest R02): diagnostics are
## often on screen while streaming. Reveal or copy it in the lobby or the Escape menu.
static func lobby_code_text() -> String:
	var code := Session.lobby_code()
	return LobbyCodeField.mask(code) + " (hidden; Show/Copy Code in the lobby or Escape menu)" if code != "" else "-"


func _ping_text() -> String:
	if not Session.is_in_session():
		return "-"
	if Session.is_host:
		if Session.pings.is_empty():
			return "no clients measured yet"
		var parts := PackedStringArray()
		for entry in Session.roster_list():
			if Session.pings.has(entry.user_id):
				parts.append("%s %d ms" % [entry.name, int(Session.pings[entry.user_id])])
		return ", ".join(parts)
	var own: Variant = Session.pings.get(Session.local_user_id())
	return "%d ms to host (measured by host)" % int(own) if own != null else "not measured yet"
