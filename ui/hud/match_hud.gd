class_name MatchHud
extends Control
## In-match HUD (docs/features/settings_ui.md "Match HUD"): crosshair, interaction prompt,
## short notices and the optional FPS/Ping indicators (Gameplay settings; hidden
## while the F3 overlay shows the same values). Bland grayscale, theme label styles.
## It never shows health, damage, ammunition, inventory, score, objectives or nameplates, and no
## automatic control tutorial (permanent template rule, round 3 UI-001: games add their own).
## Crosshair and prompt hide while a menu, dialog or text field owns the input.
## PBZ-036: a placeholder CO2 vapour obstruction (soft white cloud on the muzzle side, lower right)
## follows the local player's VaporCloud; the final cloud is PBZ-136. It never hides the crosshair
## and never affects aiming.
## PBZ-051: a placeholder phase line at the top centre (round, timer, countdown; MatchPhases.hud_text)
## until the arcade HUD (PBZ-148). PBZ-053: a placeholder respawn countdown above the centre
## ("Respawning in 3", 2, 1, "GO"; Respawns.hud_text). PBZ-056: a placeholder score line at the top right
## ("Score 12 · Team 30"; ScoreLedger.hud_text) until the arcade HUD. PBZ-057: placeholder hit feedback
## (HitFeedbackView: hitmarkers, chain counter, point pop-ups, announcements and their sounds).
## PBZ-058: the aura line under the score ("Fantastic!  14/22"; Auras.hud_text); tier announcements and
## the first-person edge glow are HitFeedbackView's.
## PBZ-060: the money line under it ("Money 320", "Money 320 (+200)" while the round's rewards show;
## Economy.hud_text).
## PBZ-106: the objective lines under it ("Hill: your team", "Hill 2: contested"; Objectives.hud_text)
## until the arcade HUD (PBZ-130); PBZ-107: "· moves in 12 s" for a moving hill and the notice "The
## hill moved!" when it moves.
## PBZ-109: the notice "Chest +40" when this player collects loot (LootPickups.collected).

const NOTICE_SECONDS := 4.0
## PBZ-109: the loot notice's name of each kind (LootKit.KINDS).
const LOOT_NAMES := {"loose": "Money", "chest": "Chest", "locker": "Locker", "stash": "Hidden stash", "treasure": "Treasure"}
const INDICATOR_REFRESH_SEC := 0.25

var _crosshair: _Crosshair
var _vapor: _Vapor
var _prompt: Label
var _notice: Label
var chat: ChatPanel
var _voice: Label
var _notice_left := 0.0
var _indicators: Label
var _indicator_timer := 0.0
var _phase: Label
var _respawn: Label
var _protection: Label
var _score: Label
var _aura: Label  # PBZ-058: the local player's aura line
var _money: Label  # PBZ-060: the local player's money line
var _objectives: Label  # PBZ-106: the active zones' status
## PBZ-057: hitmarkers, chain counter, point pop-ups and announcements.
var feedback: HitFeedbackView


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vapor = _Vapor.new()
	_vapor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vapor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vapor)
	_crosshair = _Crosshair.new()
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	add_child(_crosshair)
	feedback = HitFeedbackView.new()
	add_child(feedback)
	_indicators = UIKit.label("", &"HudLabel")
	_indicators.position = Vector2(16, 12)
	_indicators.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_indicators)

	_phase = UIKit.label("", &"HudLabel")
	_phase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_phase.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_phase.position.y = 12
	_phase.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_phase)
	_score = UIKit.label("", &"HudLabel")
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_score.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_score.position += Vector2(-16, 36)
	_score.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_score)
	_aura = UIKit.label("", &"HudLabel")
	_aura.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_aura.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_aura.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_aura.position += Vector2(-16, 60)
	_aura.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_aura)
	_money = UIKit.label("", &"HudLabel")
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_money.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_money.position += Vector2(-16, 84)
	_money.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_money)
	_objectives = UIKit.label("", &"HudLabel")
	_objectives.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_objectives.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_objectives.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_objectives.position += Vector2(-16, 108)
	_objectives.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_objectives)
	_respawn = _centered_label(&"TitleLabel", Vector2(0, -120))
	_protection = _centered_label(&"", Vector2(0, -80))
	_prompt = _centered_label(&"", Vector2(0, 26))
	_notice = _centered_label(&"", Vector2(0, 0))
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notice.position.y = 48
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH

	if Product.text_chat_enabled():
		chat = ChatPanel.new()
		add_child(chat)
	_voice = UIKit.label("", &"DimLabel")
	_voice.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_voice.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_voice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_voice.position += Vector2(-16, 12)
	add_child(_voice)
	var vote := VoteBanner.new()
	vote.compact = true
	vote.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	vote.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vote.position.y = 84
	add_child(vote)
	WorldSync.player_recovered.connect(_on_player_recovered)
	Combat.eliminated.connect(_on_combat_elimination)
	Objectives.relocated.connect(func(_index: int) -> void: show_notice("The hill moved!"))  # PBZ-107
	LootPickups.collected.connect(_on_loot_collected)  # PBZ-109


func _process(delta: float) -> void:
	var player := WorldSync.local_player()
	_vapor.set_intensity(player.vapor_intensity() if player != null else 0.0)
	var input_active := App.instance != null and App.instance.gameplay_input_allowed()
	_crosshair.visible = input_active and player != null and bool(Settings.get_setting("gameplay/show_crosshair"))
	_indicator_timer -= delta
	if _indicator_timer <= 0.0:
		_indicator_timer = INDICATOR_REFRESH_SEC
		_indicators.text = indicator_text()
	_indicators.visible = _indicators.text != "" and not DiagnosticsOverlay.shown
	var prompt := player.interaction_prompt if player and input_active else ""
	_crosshair.active = prompt != ""
	_crosshair.queue_redraw()
	_prompt.text = "[%s]  %s" % [PlayerInput.action_label(&"interact"), prompt] if prompt != "" else ""
	_voice.text = _voice_text()
	_phase.text = MatchPhases.hud_text() + Shop.ready_text()
	_respawn.text = Respawns.hud_text()
	_protection.text = Respawns.protection_text()
	var cycle_text := CycleResults.hud_text()  # PBZ-068: the cycle scoreboard during the cycle results
	_score.text = cycle_text if cycle_text != "" else ScoreLedger.hud_text()
	_aura.text = Auras.hud_text()
	_money.text = Economy.hud_text()
	_objectives.text = Objectives.hud_text()
	if _notice_left > 0.0:
		_notice_left -= delta
		_notice.modulate.a = clampf(_notice_left / 0.6, 0.0, 1.0)


## "FPS: 144" / "Ping: 33 ms" lines per the Gameplay settings ("" = nothing enabled). An unmeasured
## ping is never shown as a number: "Ping: n/a" alone in the session, "Ping: measuring..." before
## the first measurement.
static func indicator_text() -> String:
	var lines := PackedStringArray()
	if Settings.get_setting("gameplay/show_fps"):
		lines.append("FPS: %d" % Engine.get_frames_per_second())
	if Settings.get_setting("gameplay/show_ping"):
		var ping := DiagnosticsOverlay.ping_ms()
		if ping >= 0:
			lines.append("Ping: %d ms" % ping)
		else:
			var alone := Session.roster_list().all(func(e: Dictionary) -> bool: return e.user_id == Session.local_user_id())
			lines.append("Ping: n/a" if alone or not Session.is_in_session() else "Ping: measuring...")
	return "
".join(lines)


## Short message at the top of the screen (e.g. out-of-bounds recovery).
## PBZ-109: this player's own pickups.
func _on_loot_collected(arena: int, index: int, user: String, value: int) -> void:
	var mine := Session.local_user_id()
	var shared := Economy.shared_income() and Groups.are_teammates(mine, user)  # PBZ-110: the team's money too
	if (user != mine and not shared) or arena != MatchArena.serial or WorldSync.world == null:
		return
	var items: Array = WorldSync.world.loot_record().get("items", [])
	var kind := str((items[index] as Dictionary).get("kind", "loose")) if index < items.size() else "loose"
	var text := "%s +%d" % [LOOT_NAMES.get(kind, "Loot"), value]
	if shared:
		text = ("%s (shared)" if user == mine else "Teammate: %s (shared)") % text
	show_notice(text)


func show_notice(text: String) -> void:
	_notice.text = text
	_notice.modulate.a = 1.0
	_notice_left = NOTICE_SECONDS


func _on_player_recovered(user_id: String, reason: String) -> void:
	if user_id == Session.local_user_id():
		show_notice("Returned to a spawn point (%s)." % reason)


## PBZ-099: the place named in an environmental death's notice, per Combat.ENVIRONMENTAL_CAUSES.
const HAZARD_PLACES := {&"void": "the void", &"lava": "the lava"}


## PBZ-041/049: gameplay eliminations of the local player (placeholder text until the kill feed and
## announcer, PBZ-148); environmental deaths name the credited opponent, if any, and (PBZ-099) the
## hazard.
func _on_combat_elimination(victim: String, attacker: String, cause: StringName, _event: int) -> void:
	var me := Session.local_user_id()
	var environmental := cause in Combat.ENVIRONMENTAL_CAUSES
	if victim == me:
		if attacker == "":
			show_notice("You fell into %s." % HAZARD_PLACES.get(cause, "a hazard") if environmental else "You were eliminated.")
		elif environmental:
			show_notice("%s knocked you into %s." % [_player_name(attacker), HAZARD_PLACES.get(cause, "a hazard")])
		else:
			show_notice("Eliminated by %s." % _player_name(attacker))
	# PBZ-057: the local player's own eliminations are announced by HitFeedbackView ("KILL", "RING OUT").


func _player_name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", "a player"))


func _centered_label(variation: StringName, offset: Vector2) -> Label:
	var label := UIKit.label("", variation)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.position += offset
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label


## Dot; ring when an interactable is targeted. Dark outline keeps it visible on bright walls.
class _Crosshair extends Control:
	var active := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if active:
			draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 24, Color(0, 0, 0, 0.5), 4.0, true)
			draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 24, Color(0.95, 0.95, 0.95, 0.9), 2.0, true)
		else:
			draw_circle(Vector2.ZERO, 3.0, Color(0, 0, 0, 0.5))
			draw_circle(Vector2.ZERO, 2.0, Color(0.95, 0.95, 0.95, 0.9))


## Local voice state (top right): shown only while transmitting or when something blocks voice.
func _voice_text() -> String:
	if not Voice.available():
		return ""
	if Voice.transmitting:
		return "Transmitting%s" % (" (device)" if Voice.tx_route != "" else "")
	var status := Voice.local_status()
	return status if status in ["Muted by the host", "Microphone problem"] else ""


## PBZ-036: placeholder first-person CO2 vapour: overlapping translucent discs on the muzzle side,
## opacity following the pooled intensity (drawn only while above zero).
class _Vapor:
	extends Control

	const MAX_ALPHA := 0.85
	var intensity := 0.0

	func set_intensity(value: float) -> void:
		if not is_equal_approx(value, intensity):
			intensity = value
			queue_redraw()

	func _draw() -> void:
		if intensity <= 0.001:
			return
		var view := size
		var centre := Vector2(view.x * 0.76, view.y * 0.8)
		var radius := view.y * 0.34
		for ring in 6:
			var t := float(ring) / 6.0
			var alpha := intensity * MAX_ALPHA * (1.0 - t) * 0.32
			draw_circle(centre + Vector2(-radius * 0.35 * t, -radius * 0.2 * t), radius * (1.0 - t * 0.55), Color(0.94, 0.96, 1.0, alpha))
