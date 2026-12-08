class_name DiagnosticsOverlay
extends PanelContainer
## Toggleable network diagnostics (action toggle_diagnostics, default F3). Shows only values
## that are actually measured; everything else is reported as unavailable. Round 6: the version
## line, then "FPS: … | Ping: … | Packet loss: …" (metrics_line) in a larger, brighter font, then
## the technical lines in two columns (v1.1.0: session and connection on the left, systems on the
## right). When the panel would still be taller than the window (wide or small windows, many
## players), the technical text gets smaller, down to DETAIL_FONT_MIN (ui_layout_probe).

const MAX_WIDTH := 1100.0
const METRICS_FONT_SIZE := 24
const DETAIL_FONT_MAX := 15
const DETAIL_FONT_MIN := 11
const COLUMN_GAP := 20.0
const SCREEN_MARGIN := 24.0

## True while the overlay is visible (the HUD's FPS/Ping indicators hide meanwhile).
static var shown := false

var _version: Label
var _metrics: Label
var _label: Label  # session and connection lines
var _systems: Label  # display, recovery, snapshots, voice, acoustics, administration
var _detail_font := DETAIL_FONT_MAX
var _timer := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(12, 12)
	modulate.a = 0.92
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	_version = _make_label(Color(0.9, 0.9, 0.9))
	_metrics = _make_label(Color.WHITE)
	_metrics.add_theme_font_size_override("font_size", METRICS_FONT_SIZE)
	_label = _make_label(Color(0.9, 0.9, 0.9))
	_systems = _make_label(Color(0.9, 0.9, 0.9))
	for label in [_version, _metrics]:
		box.add_child(label)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", int(COLUMN_GAP))
	for label in [_label, _systems]:
		label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		columns.add_child(label)
	box.add_child(columns)
	visible = false


func _make_label(color: Color) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"DimLabel"
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # long voice lines wrap inside the window
	return label


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_diagnostics"):
		visible = not visible
		shown = visible
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.25
	_fit()
	var width := clampf(get_viewport_rect().size.x - 2.0 * SCREEN_MARGIN, 200.0, MAX_WIDTH)
	for label in [_version, _metrics]:
		label.custom_minimum_size.x = width
	for label in [_label, _systems]:
		label.custom_minimum_size.x = (width - COLUMN_GAP) * 0.5
	_version.text = "%s · %s to hide" % [Product.build_info(), PlayerInput.action_label(&"toggle_diagnostics")]
	_metrics.text = metrics_line()
	var provider := Online.provider
	var host := Session.host_entry()
	var lines := PackedStringArray([
		"Provider: %s (%s)" % [provider.get_provider_name(), provider.status_message],
		"EOS library: %s" % ("loaded" if Online.is_eos_library_loaded() else "NOT LOADED"),
		"Profile: %s" % Profile.display_name(),
		"Balance: %s" % Balance.describe(),
		"Game ids: %s" % GameState.describe(),
		"Firing: %s" % Markers.describe(),
		"Shots: %s" % Projectiles.describe(),
		"Combat: %s" % Combat.describe(),
		"Match options: %s%s" % [MatchSetup.describe(), " (solo start allowed)" if MatchSetup.solo_allowed() else ""],
		"Match phase: %s" % MatchPhases.describe(),
		"Arena: %s · map %s" % [MatchArena.describe(), WorldSync.map_identity().get_file()],
		"Portals: %s" % PortalViews.describe_current(),
		"Respawns: %s" % Respawns.describe(),
		"Collapses: %s" % Collapses.describe(),
		"Objectives: %s" % Objectives.describe(),
		"Loot: %s" % LootPickups.describe(),
		"Score: %s" % ScoreLedger.describe(),
		"Cycle results: %s" % CycleResults.describe(),
		"Match cleanup: %s" % (MatchCleanup.describe() if Session.state == Session.State.LOBBY else "in a match"),
		"Team switches (host): %d, refused %d · chains ended by a switch %d" % [Groups.stats.match_switches, Groups.stats.switch_refused,
			Combat.stats.chains_invalidated],
		"Feedback: %s" % CombatFeedback.describe(),
		"Auras: %s" % Auras.describe(),
		"Economy: %s" % Economy.describe(),
		"Shop: %s" % Shop.describe(),
		"Session state: %s%s" % [Session.State.keys()[Session.state], " (host)" if Session.is_host else ""],
		"Connection: %s" % Session.connection_status_text(),
		"Transport link: %s" % (provider.transport_links() if provider.transport_links() != "" else "-"),
		"Lobby code: %s" % lobby_code_text(),
		"Players: %s" % (("%d/%d connected%s" % [Session.connected_count(), int(Session.lobby.get("capacity", 0)), _reserved_text()]) if Session.is_in_session() else "-"),
		"Local player ID: %s" % (provider.local_user_id if provider.local_user_id != "" else "not signed in"),
		"Local name: %s" % Settings.get_player_name(),
		"Local peer ID: %s" % (str(Session.local_peer_id()) if Session.local_peer_id() != 0 else "-"),
		"Host: %s" % ("%s (%s)" % [host.name, host.user_id] if not host.is_empty() else "-"),
		"Ping and packet loss per player: %s" % _ping_text(),
	])
	var systems := PackedStringArray([VideoSettings.diagnostics_text()])
	if Session.is_in_session() or Session.recovery.phase != RecoveryState.Phase.NONE:
		systems.append(Session.recovery_node.diagnostics_text())
		systems.append(StateSync.diagnostics_text())
	if DevTools.requested():
		systems.append(DevTools.diagnostics_text())
	if Product.voice_enabled():
		systems.append(Voice.diagnostics_text())
	systems.append(Acoustics.diagnostics_text())
	systems.append(Admin.diagnostics_text())
	_label.text = "\n".join(lines)
	_systems.text = "\n".join(systems)
	reset_size()


## Smaller technical text while the panel is taller than the window; larger again when there is
## clearly room (hysteresis: no size flicker).
func _fit() -> void:
	var room := get_viewport_rect().size.y - 2.0 * SCREEN_MARGIN
	var font := _detail_font
	if size.y > room and font > DETAIL_FONT_MIN:
		font -= 1
	elif size.y < room - 90.0 and font < DETAIL_FONT_MAX:
		font += 1
	if font != _detail_font:
		_detail_font = font
		for label in [_label, _systems]:
			label.add_theme_font_size_override("font_size", font)


## ", 1 reserved: Ann 2:41 left" (reservation times: the host's clock; clients from the last session state).
static func _reserved_text() -> String:
	var parts := PackedStringArray()
	for entry in Session.roster_list():
		if entry.get("away", false):
			var left := Session.reservation_left(entry.user_id)
			parts.append("%s %s" % [entry.name, "%d:%02d left" % [int(left) / 60, int(left) % 60] if left >= 0.0 else "reconnecting"])
	return ", %d reserved: %s" % [parts.size(), ", ".join(parts)] if not parts.is_empty() else ""


## Never the real code, even after Show Code (streamer safety, playtest R02): diagnostics are
## often on screen while streaming. Reveal or copy it in the lobby or the Escape menu.
static func lobby_code_text() -> String:
	var code := Session.lobby_code()
	return LobbyCodeField.mask(code) + " (hidden; Show/Copy Code in the lobby or Escape menu)" if code != "" else "-"


## "FPS: 144 | Ping: 33 ms | Packet loss: 0%". Ping: the latest round trip measured by the host
## (a client: its own; the host: the highest of its clients). Packet loss: lost heartbeat probes
## over about 30 s (Session.packet_loss; a client: host → this PC; the host: round trip, highest of
## its clients). Unmeasured values say why.
## Measured round trip in ms, -1 when unknown (no session, no other players, still measuring).
## A client shows its own ping to the host; the host shows the highest ping of its clients.
static func ping_ms() -> int:
	if not Session.is_in_session():
		return -1
	if not Session.is_host:
		return int(Session.pings.get(Session.local_user_id(), -1))
	var ping := -1
	for entry: Dictionary in Session.roster_list():
		if entry.user_id != Session.local_user_id() and Session.pings.has(entry.user_id):
			ping = maxi(ping, int(Session.pings[entry.user_id]))
	return ping


static func metrics_line() -> String:
	var text := "FPS: %d" % Engine.get_frames_per_second()
	if not Session.is_in_session():
		return text + " | Ping: not in a session | Packet loss: not in a session"
	var others := Session.roster_list().filter(func(e: Dictionary) -> bool: return e.user_id != Session.local_user_id())
	if others.is_empty():
		return text + " | Ping: no other players | Packet loss: no other players"
	var ping := ping_ms()
	var loss := -1.0
	if Session.is_host:
		for entry: Dictionary in others:
			loss = maxf(loss, Session.packet_loss(entry.user_id))
	else:
		loss = Session.packet_loss()
	text += " | Ping: %s | Packet loss: %s" % ["%d ms" % ping if ping >= 0 else "measuring…", "%d%%" % roundi(loss * 100.0) if loss >= 0.0 else "measuring…"]
	if Session.is_host and others.size() > 1:
		text += " (highest of %d players)" % others.size()
	return text


func _ping_text() -> String:
	if not Session.is_in_session():
		return "-"
	if Session.is_host:
		if Session.pings.is_empty():
			return "no clients measured yet"
		var parts := PackedStringArray()
		for entry in Session.roster_list():
			if Session.pings.has(entry.user_id):
				var loss := Session.packet_loss(entry.user_id)
				parts.append("%s %d ms, loss %s (round trip)" % [entry.name, int(Session.pings[entry.user_id]),
					"%d%%" % roundi(loss * 100.0) if loss >= 0.0 else "measuring"])
		return ", ".join(parts)
	var own: Variant = Session.pings.get(Session.local_user_id())
	var own_loss := Session.packet_loss()
	return "%s; loss %s (host → this PC)" % ["%d ms to host (measured by host)" % int(own) if own != null else "not measured yet",
		"%d%%" % roundi(own_loss * 100.0) if own_loss >= 0.0 else "measuring"]
