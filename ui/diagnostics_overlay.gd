class_name DiagnosticsOverlay
extends PanelContainer
## F3 diagnostics (action toggle_diagnostics). Shows only values that are actually measured;
## everything else says why it is unavailable. Never a secret: no credential value, and the lobby
## code always masked (lobby_code_text), since diagnostics are often on screen while streaming.
##
## PBZ-152 (DEV-01): pages, cycled by the same key (no new key): Overview -> Match -> Network ->
## Systems -> hidden.
##   - Overview: performance (frame times over the last PERF_WINDOW_MS, process and physics time,
##     rendering, nodes, memory), the gameplay load (balls drawn, paint splats against their budget,
##     positional sound voices), the arena's seed, generator version and signature, authority (who
##     hosts, this PC's role, the authority epoch, the recovery phase), the session and the phase;
##   - Match: every match system's describe() line;
##   - Network: provider, session, connection, masked lobby code, players, identities, pings,
##     recovery and state sync;
##   - Systems: display, development tools, voice (when enabled), acoustics, administration.
## Every page shows the version line and "FPS | Ping | Packet loss" (metrics_line) above its lines.
## The lines are measured and packed into as many columns as the window holds (MIN_COLUMN_WIDTH,
## up to MAX_COLUMNS); a page still taller than the window continues on further parts ("Match 1/2"),
## which the key also steps through, so the panel always fits (ui_layout_probe, every aspect).

const PAGES: PackedStringArray = ["Overview", "Match", "Network", "Systems"]
const MAX_WIDTH := 1600.0
const MIN_COLUMN_WIDTH := 340.0
const MAX_COLUMNS := 3
const METRICS_FONT_SIZE := 22
const DETAIL_FONT_SIZE := 13
const COLUMN_GAP := 20.0
const SCREEN_MARGIN := 24.0
## Share of the measured room the lines may take (rounding of wrapped rows, label padding).
const FIT_SHARE := 0.94
## Frame times are summarized over this window (ms).
const PERF_WINDOW_MS := 2000
const REFRESH_SEC := 0.25

## True while the overlay is visible (the HUD's FPS/Ping indicators hide meanwhile).
static var shown := false

## The page shown (index into PAGES) and its part (a page too tall for the window continues).
var page := 0
var part := 0
## Parts the current page needs at the current window size.
var parts := 1
var _version: Label
var _metrics: Label
var _columns: HBoxContainer
var _column_labels: Array[Label] = []
var _timer := 0.0
## This PC's recent frames: [ms at, frame time ms] (only while visible).
var _frames: Array[Vector2] = []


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
	box.add_child(_version)
	box.add_child(_metrics)
	_columns = HBoxContainer.new()
	_columns.add_theme_constant_override("separation", int(COLUMN_GAP))
	for i in MAX_COLUMNS:
		var label := _make_label(Color(0.9, 0.9, 0.9))
		label.add_theme_font_size_override("font_size", DETAIL_FONT_SIZE)
		label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_columns.add_child(label)
		_column_labels.append(label)
	box.add_child(_columns)
	visible = false


func _make_label(color: Color) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"DimLabel"
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # long lines wrap inside their column
	return label


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_diagnostics"):
		advance()
		get_viewport().set_input_as_handled()


## PBZ-152: the key's step: show the first page, then the next part or page, then hide.
func advance() -> void:
	if not visible:
		visible = true
		page = 0
		part = 0
		_frames.clear()
	elif part + 1 < parts:
		part += 1
	elif page + 1 < PAGES.size():
		page += 1
		part = 0
	else:
		visible = false
	shown = visible
	_timer = 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	var now := Time.get_ticks_msec()
	_frames.append(Vector2(now, delta * 1000.0))
	while not _frames.is_empty() and now - _frames[0].x > PERF_WINDOW_MS:
		_frames.pop_front()
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = REFRESH_SEC
	refresh()


## Rebuilds the shown page for the current window.
func refresh() -> void:
	var view := get_viewport_rect().size
	var padding := get_theme_stylebox("panel").get_minimum_size() if has_theme_stylebox("panel") else Vector2.ZERO
	var width := clampf(view.x - 2.0 * SCREEN_MARGIN - padding.x - position.x, 300.0, MAX_WIDTH)
	# Autowrapped labels wrap at their current width: give them the final width before the
	# panel takes its size, or a label never laid out wraps every word (a panel 10x too tall).
	for label: Label in [_version, _metrics]:
		label.custom_minimum_size.x = width
		label.size.x = width
	_metrics.text = metrics_line()
	var columns := clampi(int((width + COLUMN_GAP) / (MIN_COLUMN_WIDTH + COLUMN_GAP)), 1, MAX_COLUMNS)
	var column_width := (width - COLUMN_GAP * (columns - 1)) / columns
	var lines := page_lines(page)
	var font := _column_labels[0].get_theme_font("font")
	var spacing := float(_column_labels[0].get_theme_constant("line_spacing"))
	var heights := PackedFloat32Array()
	for line in lines:
		heights.append(text_height(line, column_width, font, DETAIL_FONT_SIZE, spacing))
	# The header goes first: its two lines' height out of the room.
	var title := "%s · %s · %s: %s" % [Product.build_info(), _page_title(1), PlayerInput.action_label(&"toggle_diagnostics"), "next"]
	var header := text_height(title, width, _version.get_theme_font("font"), _version.get_theme_font_size("font_size"), spacing) \
		+ text_height(_metrics.text, width, _metrics.get_theme_font("font"), METRICS_FONT_SIZE, spacing) + 12.0
	var room := maxf(80.0, (view.y - 2.0 * SCREEN_MARGIN - position.y - padding.y - header) * FIT_SHARE)
	var packed := pack(heights, room, columns)
	parts = packed.size()
	part = mini(part, parts - 1)
	_version.text = "%s · %s · %s: %s" % [Product.build_info(), _page_title(parts), PlayerInput.action_label(&"toggle_diagnostics"), _next_text()]
	var shown_columns: Array = packed[part]
	for i in MAX_COLUMNS:
		var label := _column_labels[i]
		label.visible = i < shown_columns.size()
		label.custom_minimum_size.x = column_width
		label.size.x = column_width
		if label.visible:
			var texts := PackedStringArray()
			for index: int in shown_columns[i]:
				texts.append(lines[index])
			label.text = "\n".join(texts)
	for label: Label in [_version, _metrics] + _column_labels:
		label.update_minimum_size()
	reset_size()


func _page_title(count: int) -> String:
	return "%s (page %d of %d%s)" % [PAGES[page], page + 1, PAGES.size(), ", part %d/%d" % [part + 1, count] if count > 1 else ""]


func _next_text() -> String:
	if part + 1 < parts:
		return "%s part %d" % [PAGES[page], part + 2]
	return PAGES[page + 1] if page + 1 < PAGES.size() else "hide"


## PBZ-152: the height a line takes wrapped to `width` (rows of the font's height plus the label's
## line spacing).
static func text_height(text: String, width: float, font: Font, font_size: int, spacing: float) -> float:
	if font == null:
		return 20.0
	var row := font.get_height(font_size)
	var wrapped := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, -1,
		TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE)
	var rows := maxi(1, ceili(wrapped.y / row - 0.01))
	return rows * (row + spacing)


## PBZ-152: lines (their heights, in order) packed into parts of at most `columns` columns no taller
## than `room` each: [part: [column: [line indices]]]. A line taller than `room` takes a column of
## its own. Never empty: no lines give one empty part.
static func pack(heights: PackedFloat32Array, room: float, columns: int) -> Array:
	var result: Array = []
	var current: Array = []
	var column: Array[int] = []
	var used := 0.0
	for i in heights.size():
		if not column.is_empty() and used + heights[i] > room:
			current.append(column)
			column = []
			used = 0.0
			if current.size() >= maxi(columns, 1):
				result.append(current)
				current = []
		column.append(i)
		used += heights[i]
	if not column.is_empty():
		current.append(column)
	if not current.is_empty() or result.is_empty():
		result.append(current)
	return result


## PBZ-152: the lines of page `index` (PAGES), each one line of text.
func page_lines(index: int) -> PackedStringArray:
	var texts: PackedStringArray
	match index:
		0:
			texts = overview_lines()
		1:
			texts = match_lines()
		2:
			texts = network_lines()
		_:
			texts = systems_lines()
	var lines := PackedStringArray()
	for text in texts:
		for line in text.split("\n", false):
			lines.append(line)
	return lines


## Every page's text (tests: nothing secret on any page).
func all_text() -> String:
	var texts := PackedStringArray()
	for i in PAGES.size():
		texts.append("\n".join(page_lines(i)))
	return "\n".join(texts)


func overview_lines() -> PackedStringArray:
	return PackedStringArray([
		"Performance: %s" % performance_text(),
		"Rendering: %s" % rendering_text(),
		"Engine: %s" % engine_text(),
		"Load: %s" % load_text(),
		"Arena: %s" % arena_text(),
		"Authority: %s" % authority_text(),
		"Session: %s · %s" % [Session.State.keys()[Session.state], ("%d/%d connected%s" % [Session.connected_count(), int(Session.lobby.get("capacity", 0)),
			_reserved_text()]) if Session.is_in_session() else "not in a session"],
		"Match phase: %s" % MatchPhases.describe(),
		"Pages: %s steps through %s, then hides" % [PlayerInput.action_label(&"toggle_diagnostics"), ", ".join(PAGES)],
	])


func match_lines() -> PackedStringArray:
	return PackedStringArray([
		"Balance: %s" % Balance.describe(),
		"Game ids: %s" % GameState.describe(),
		"Match options: %s%s" % [MatchSetup.describe(), " (solo start allowed)" if MatchSetup.solo_allowed() else ""],
		"Match phase: %s" % MatchPhases.describe(),
		"Arena: %s · map %s" % [MatchArena.describe(), WorldSync.map_identity().get_file()],
		"Firing: %s" % Markers.describe(),
		"Shots: %s" % Projectiles.describe(),
		"Combat: %s" % Combat.describe(),
		"Feedback: %s" % CombatFeedback.describe(),
		"Respawns: %s" % Respawns.describe(),
		"Auras: %s" % Auras.describe(),
		"Portals: %s" % PortalViews.describe_current(),
		"Collapses: %s" % Collapses.describe(),
		"Objectives: %s" % Objectives.describe(),
		"Loot: %s" % LootPickups.describe(),
		"Score: %s" % ScoreLedger.describe(),
		"Cycle results: %s" % CycleResults.describe(),
		"Economy: %s" % Economy.describe(),
		"Shop: %s" % Shop.describe(),
		"Team switches (host): %d, refused %d · chains ended by a switch %d" % [Groups.stats.match_switches, Groups.stats.switch_refused,
			Combat.stats.chains_invalidated],
		"Match cleanup: %s" % MatchCleanup.describe(),
		"Sound voices: %s" % voices_text(),
	])


func network_lines() -> PackedStringArray:
	var provider := Online.provider
	var host := Session.host_entry()
	var lines := PackedStringArray([
		"Provider: %s (%s)" % [provider.get_provider_name(), provider.status_message],
		"EOS library: %s" % ("loaded" if Online.is_eos_library_loaded() else "NOT LOADED"),
		"Profile: %s" % Profile.display_name(),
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
	if Session.is_in_session() or Session.recovery.phase != RecoveryState.Phase.NONE:
		lines.append(Session.recovery_node.diagnostics_text())
		lines.append(StateSync.diagnostics_text())
	return lines


func systems_lines() -> PackedStringArray:
	var lines := PackedStringArray([VideoSettings.diagnostics_text(), GraphicsSettings.diagnostics_text()])  # PBZ-163: adapter and settings
	if DevTools.enabled():
		lines.append(DevTools.diagnostics_text())
	if Product.voice_enabled():
		lines.append(Voice.diagnostics_text())
	lines.append(Acoustics.diagnostics_text())
	lines.append(Admin.diagnostics_text())
	return lines


## PBZ-152: "frame 6.9 ms average, 12.3 ms worst over 2 s (144 FPS) · process 2.1 ms · physics 0.8 ms".
func performance_text() -> String:
	var frame := "frame time measuring…"
	if not _frames.is_empty():
		var total := 0.0
		var worst := 0.0
		for f in _frames:
			total += f.y
			worst = maxf(worst, f.y)
		frame = "frame %.1f ms average, %.1f ms worst over %d s" % [total / _frames.size(), worst, PERF_WINDOW_MS / 1000]
	return "%s (%d FPS) · process %.1f ms · physics %.1f ms" % [frame, Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0]


## PBZ-152: "1021 nodes (0 orphan) · static memory 172.3 MiB". No physics body count: Jolt does not
## implement the engine's active-object monitor (it reads 0), and release builds do not track
## static memory (also 0), which then says so instead of showing a figure.
static func engine_text() -> String:
	var memory := int(Performance.get_monitor(Performance.MEMORY_STATIC))
	return "%d nodes (%d orphan) · static memory %s" % [Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), String.humanize_size(memory) if memory > 0 else "not tracked in this build"]


## PBZ-152: this frame's draw calls, objects, primitives and video memory (none without a renderer).
static func rendering_text() -> String:
	if DisplayServer.get_name() == "headless":
		return "none (headless: nothing is drawn)"
	return "%d draw calls · %d objects · %d primitives · video memory %s" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		String.humanize_size(int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)))]


## PBZ-152: the bounded gameplay load: balls drawn, paint splats against the budget, sound voices.
static func load_text() -> String:
	var marks := Projectiles.marks()
	var paint := "%d/%d paint splats" % [marks.active(), marks.budget] if marks != null else "no paint yet"
	return "%d balls drawn · %s · %d/%d sound voices busy" % [Projectiles.visual_count(), paint, Audio.voices_busy(), AudioManager.POOL_SIZE]


## PBZ-152: positional sound voices per category: "shot 4 (dropped 12) · impact 8 …" (Audio.voice_stats).
static func voices_text() -> String:
	if Audio.voice_stats.is_empty():
		return "none played yet"
	var parts := PackedStringArray()
	for category: StringName in Audio.voice_stats:
		var stats: Dictionary = Audio.voice_stats[category]
		parts.append("%s %d busy, %d played, %d replaced, %d stolen, %d dropped" % [category, Audio.voices_busy(category), int(stats.played),
			int(stats.replaced), int(stats.stolen), int(stats.dropped)])
	return " · ".join(parts)


## PBZ-152: "seed 0000-0000-0001R · v1 · 4 players · standard · candidate 2 · 1a2b3c4d… · arena 3, this PC
## ready" (the generated arena's identity; a fixed map's file otherwise).
static func arena_text() -> String:
	if MatchArena.serial == 0:
		return "none"
	var ready := "this PC ready" if MatchArena.local_serial == MatchArena.serial else "this PC loading"
	if MatchArena.descriptor.is_empty():
		return "fixed map %s · arena %d, %s" % [WorldSync.map_identity().get_file(), MatchArena.serial, ready]
	var d := GenDescriptor.from_bytes(MatchArena.descriptor)
	return "%s · arena %d, %s" % [d.describe() if d != null else "unreadable descriptor", MatchArena.serial, ready]


## PBZ-152: "host Ann (this PC) · epoch 2 · recovery none" / "host Ann · this PC a client (peer 5) ·
## epoch 2 · recovery Reconnecting... (attempt 2)".
static func authority_text() -> String:
	if not Session.is_in_session():
		return "not in a session"
	var host := Session.host_entry()
	var who := "host %s%s" % [host.get("name", "?") if not host.is_empty() else "unknown", " (this PC)" if Session.is_host else ""]
	var role := "" if Session.is_host else " · this PC a client (peer %d)" % Session.local_peer_id()
	var recovery := "none"
	if Session.recovery.phase != RecoveryState.Phase.NONE:
		recovery = str(RecoveryState.MESSAGES.get(Session.recovery.phase, RecoveryState.Phase.keys()[Session.recovery.phase]))
		if Session.recovery.attempts > 0:
			recovery += " (attempt %d)" % Session.recovery.attempts
	return "%s%s · epoch %d · recovery %s%s" % [who, role, Session.epoch, recovery, " (gameplay frozen)" if Session.is_frozen() else ""]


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
