class_name MatchHud
extends Control
## In-match HUD (docs/features/settings_ui.md "Match HUD", presentation.md "Match HUD"): crosshair,
## interaction prompt, short notices and the optional FPS/Ping indicators (Gameplay settings; hidden
## while the F3 overlay shows the same values), theme label styles.
## MFT's rule against ammunition, score and objectives on the HUD is template history: Painting Ball
## Z's arcade HUD shows them (GAME.md §14); there is still no health or stamina bar and no automatic
## control tutorial. Crosshair and prompt hide while a menu, dialog or text field owns the input.
## PBZ-036/PBZ-136: the CO2 vapour obstruction (VaporOverlay, on the muzzle side, lower right)
## follows the local player's VaporCloud. It never hides the crosshair and never affects aiming.
## PBZ-053: the respawn countdown above the centre. PBZ-139: RespawnCues: the view at the player's
## fixed spawn with its own character blinking (RespawnCamera), a draining ring around "3", "2", "1",
## "GO!", then the spawn protection badge and the screen's cyan edges; crosshair and aiming aids hide
## while the respawn view shows.
## PBZ-057: hit feedback (HitFeedbackView: hitmarkers, chain counter, point pop-ups, announcements,
## their sounds, tier announcements and the first-person aura edge glow).
## PBZ-107: the notice "The hill moved!" when a moving hill moves.
## PBZ-109: the notice "Chest +40" when this player collects loot (LootPickups.collected).
## PBZ-130: the arcade HUD's status plates (HudStatus) replace the placeholder phase (PBZ-051), score
## (PBZ-056), aura (PBZ-058), money (PBZ-060) and objective (PBZ-106) lines: round and clock with the
## scores (top centre), score, aura, money and objectives (top right), hopper, gas, reload and fire
## rate (bottom right), jump and dodge charges (bottom left, under the chat) and the ammunition
## warning under the crosshair. Notices and the vote banner sit under the clock plate.
## PBZ-138: the loading screen between rounds (ArenaLoadingPanel: per-player status, the wait), the
## round's overview (CinematicPanel, opened from here when the overview begins) and the start
## countdown in the centre ("3", "2", "1", then "GO!" as the round begins; countdown_text). The
## status plates hide under the loading screen and the overview; the chat stays above both.
## PBZ-140: the round results (RoundResultsPanel, during the results phase once the settlement has
## arrived) and the final results with the awards and the host's choice (FinalResultsPanel, during
## the cycle results), opened from here like the overview; the status plates hide under both.
## PBZ-149: the match's sound cues and announcer calls on every peer: a tick and "Three!", "Two!",
## "One!" with the countdown, a GO hit and "Go!" (urgent: on the beat), "Round three!" / "Final
## round!" / "Endless mode!" as the overview begins, the round-end whistle and "Round over!" when
## the round's time is up, "Upgrade time!" as the shop opens, and "Victory!" for the cycle's winners
## or "Good game!" for the others once the final results arrive (phase_cue, once per phase entry).

const NOTICE_SECONDS := 4.0
## PBZ-109: the loot notice's name of each kind (LootKit.KINDS).
const LOOT_NAMES := {"loose": "Money", "chest": "Chest", "locker": "Locker", "stash": "Hidden stash", "treasure": "Treasure"}
const INDICATOR_REFRESH_SEC := 0.25
## PBZ-130: notices below the clock plate (its height with the phase line).
const NOTICE_TOP := 112
## PBZ-138: how long "GO!" shows after live play begins.
const GO_MS := 900.0
## PBZ-138: the countdown number's pop when it changes.
const COUNTDOWN_POP := 1.4
## PBZ-149: the announcer's priority for match phase calls (above combat and aura calls).
const PHASE_CALL_PRIORITY := 30
## PBZ-149: how long the final results may take to arrive and still get their call.
const CYCLE_CALL_WAIT_MS := 5000
## PBZ-151: a phase's call only while its entry is live: within this time of the phase's start by
## its replicated timer (a peer learning the phase later, rejoining or catching up, stays silent).
const PHASE_CALL_WINDOW_MS := 2000.0
const PHASE_CALL_LOG := 64

var _crosshair: _Crosshair
var _cued_serial := -1  # PBZ-149: the newest phase entry seen for a cue (PBZ-151: only grows)
## PBZ-151: phase entries that came too late or during a recovery for their call (tests, F3).
var cues_skipped := 0
## PBZ-151: the phase calls said in this process, newest last, at most PHASE_CALL_LOG:
## {id, round (the machine's round id), serial} (diagnostics; the e2e presentation audit).
static var phase_call_log: Array[Dictionary] = []
var _cycle_call_since := -1  # PBZ-149: ms since the final results' call waits for them (-1: none)
var _vapor: VaporOverlay
var _prompt: Label
var _notice: Label
var chat: ChatPanel
var _voice: Label
var _notice_left := 0.0
var _indicators: Label
var _indicator_timer := 0.0
## PBZ-139: the respawn countdown and protection cues (and the respawn view).
var respawn: RespawnCues
## PBZ-130: the status plates (round, clock, scores, aura, money, objectives, ammunition, charges).
var status: HudStatus
## PBZ-057: hitmarkers, chain counter, point pop-ups and announcements.
var feedback: HitFeedbackView
## PBZ-148: every elimination of the match, top left.
var kill_feed: KillFeed
## PBZ-138: the loading screen between rounds and the start countdown.
var loading: ArenaLoadingPanel
var _countdown: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vapor = VaporOverlay.new()  # PBZ-136
	_vapor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vapor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vapor)
	respawn = RespawnCues.new()  # PBZ-139: under the plates (its edge bands never cover them)
	add_child(respawn)
	_crosshair = _Crosshair.new()
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	add_child(_crosshair)
	feedback = HitFeedbackView.new()
	add_child(feedback)
	_indicators = UIKit.label("", &"HudLabel")
	_indicators.position = Vector2(16, 12)
	_indicators.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_indicators)

	status = HudStatus.new()
	add_child(status)
	kill_feed = KillFeed.new()
	kill_feed.clock_plate = status._clock_plate
	add_child(kill_feed)
	loading = ArenaLoadingPanel.new()
	loading.visible = false
	add_child(loading)
	_countdown = _centered_label(&"Announce", Vector2(0, -60))
	_prompt = _centered_label(&"", Vector2(0, 26))
	_notice = _centered_label(&"", Vector2(0, 0))
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notice.position.y = NOTICE_TOP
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
	vote.position.y = NOTICE_TOP + 36
	add_child(vote)
	WorldSync.player_recovered.connect(_on_player_recovered)
	Combat.eliminated.connect(_on_combat_elimination)
	Objectives.relocated.connect(func(_index: int) -> void: show_notice("The hill moved!"))  # PBZ-107
	LootPickups.collected.connect(_on_loot_collected)  # PBZ-109
	# PBZ-138: the loading screen and the overview switch the moment the phase or arena changes, not
	# a frame later.
	MatchPhases.phase_changed.connect(func(_p: PhaseMachine.Phase, _q: PhaseMachine.Phase) -> void: _sync_intro())
	MatchPhases.phase_changed.connect(phase_cue)  # PBZ-149
	MatchArena.arena_changed.connect(_sync_intro)
	_sync_intro()
	# PBZ-151: an entry that began just before this HUD (the phase may arrive before the session is
	# active) still gets its call; an older one does not.
	phase_cue(MatchPhases.phase(), PhaseMachine.Phase.NONE)


func _process(delta: float) -> void:
	_sync_intro()
	_update_countdown()
	_cycle_call()
	var player := WorldSync.local_player()
	_vapor.set_intensity(player.vapor_intensity() if player != null else 0.0)
	var input_active := App.instance != null and App.instance.gameplay_input_allowed()
	var aiming := input_active and respawn.camera == null  # PBZ-139: not while the respawn view shows
	_crosshair.visible = aiming and player != null and bool(Settings.get_setting("gameplay/show_crosshair"))
	status.set_aim_aids(aiming)  # PBZ-131: the warning and chain under the crosshair hide with it
	feedback.set_aim_aids(aiming)
	_indicator_timer -= delta
	if _indicator_timer <= 0.0:
		_indicator_timer = INDICATOR_REFRESH_SEC
		_indicators.text = indicator_text()
	_indicators.visible = _indicators.text != "" and not DiagnosticsOverlay.shown
	# PBZ-148: the kill feed under the FPS and ping lines, hidden with them under F3.
	kill_feed.position.y = _indicators.position.y + _indicators.size.y + 4.0 if _indicators.visible else float(KillFeed.TOP)
	kill_feed.covered = DiagnosticsOverlay.shown
	var prompt := player.interaction_prompt if player and aiming else ""
	_crosshair.active = prompt != ""
	_crosshair.queue_redraw()
	_prompt.text = "[%s]  %s" % [PlayerInput.action_label(&"interact"), prompt] if prompt != "" else ""
	_voice.text = _voice_text()
	if _notice_left > 0.0:
		_notice_left -= delta
		_notice.modulate.a = clampf(_notice_left / 0.6, 0.0, 1.0)


## PBZ-138: the overview opens when wanted (it closes itself), the loading screen shows while an
## arena loads, the status plates hide under both. PBZ-140: likewise the round and final results.
func _sync_intro() -> void:
	CinematicPanel.sync()
	RoundResultsPanel.sync()
	FinalResultsPanel.sync()
	loading.visible = ArenaLoadingPanel.wanted()
	var covered := loading.visible or CinematicPanel.is_open() or RoundResultsPanel.is_open() or FinalResultsPanel.is_open()
	if covered != status.covered:
		status.covered = covered
		if not covered:
			status.refresh()


## PBZ-138: the start countdown: "3", "2", "1" in the countdown phase, "GO!" for GO_MS once live play
## begins (a round or the endless arena; not after a host change or a return mid-round), else "".
static func countdown_text() -> String:
	if Session.state != Session.State.ACTIVE:
		return ""
	match MatchPhases.phase():
		PhaseMachine.Phase.COUNTDOWN:
			var left := MatchPhases.left_ms()
			return str(maxi(1, int(ceilf(left / 1000.0)))) if is_finite(left) else ""
		PhaseMachine.Phase.COMBAT, PhaseMachine.Phase.ENDLESS:
			var elapsed := MatchPhases.elapsed_ms()
			return "GO!" if is_finite(elapsed) and elapsed < GO_MS else ""
	return ""


func _update_countdown() -> void:
	var text := countdown_text() if not loading.visible else ""
	if text == _countdown.text:
		return
	_countdown.text = text
	if text == "":
		return
	countdown_cue(text)
	_countdown.pivot_offset = _countdown.get_combined_minimum_size() * 0.5
	_countdown.scale = Vector2.ONE * COUNTDOWN_POP
	var tween := _countdown.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_countdown, "scale", Vector2.ONE, 0.25)


## PBZ-149: the countdown's sound and call for a new countdown text ("3", "2", "1", "GO!").
## PBZ-151: none while this peer recovers (a restored countdown is shown, not counted aloud).
func countdown_cue(text: String) -> void:
	if Session.is_frozen():
		return
	if text == "GO!":
		Audio.play(&"countdown_go", "Effects")
		feedback.voice.say(&"call_go", AnnouncerVoice.URGENT)
	elif text != "":
		Audio.play(&"countdown_tick", "Effects")
		if text in ["1", "2", "3"]:
			feedback.voice.say(StringName("call_count_" + text), AnnouncerVoice.URGENT)


## PBZ-149: a phase's cue, once per phase entry. PBZ-151: entries go by the machine's serial, which
## only grows during a match, so a host change or a restore reporting the same entry again, or an
## older one (a new host whose replica lagged) and then that entry anew, says nothing; and only a
## live entry is called (live_entry: not reported during this peer's recovery, and within
## PHASE_CALL_WINDOW_MS of the phase's start).
func phase_cue(phase: PhaseMachine.Phase, previous: PhaseMachine.Phase) -> void:
	var serial := MatchPhases.machine.serial
	if serial <= _cued_serial:
		return
	_cued_serial = serial
	_cycle_call_since = -1
	if not live_entry(MatchPhases.elapsed_ms(), Session.is_frozen()):
		if phase in [PhaseMachine.Phase.OVERVIEW, PhaseMachine.Phase.RESULTS, PhaseMachine.Phase.SHOP, PhaseMachine.Phase.CYCLE_RESULTS]:
			cues_skipped += 1
		return
	match phase:
		PhaseMachine.Phase.OVERVIEW:
			_phase_call(round_call())
		PhaseMachine.Phase.RESULTS:
			if previous == PhaseMachine.Phase.COMBAT:  # the time ran out now, not a return into the results
				Audio.play(&"round_end", "Effects")
				_phase_call(&"call_round_over")
		PhaseMachine.Phase.SHOP:
			_phase_call(&"call_upgrade_time")
		PhaseMachine.Phase.CYCLE_RESULTS:
			_cycle_call_since = Time.get_ticks_msec()


func _phase_call(id: StringName) -> void:
	feedback.voice.say(id, PHASE_CALL_PRIORITY)
	phase_call_log.append({id = id, round = MatchPhases.machine.round_id, serial = MatchPhases.machine.serial})
	if phase_call_log.size() > PHASE_CALL_LOG:
		phase_call_log.pop_front()


## PBZ-151: whether a phase entry `elapsed` ms old (NAN: not known yet, a live transition whose
## timer is still on its way) is live for its call on a peer that is `frozen` or not.
static func live_entry(elapsed: float, frozen: bool) -> bool:
	return not frozen and (is_nan(elapsed) or elapsed < PHASE_CALL_WINDOW_MS)


## PBZ-149: the overview's call: "Endless mode!", "Final round!" for the cycle's last map, "Round
## one!" to "Round nine!", "Next round!" beyond.
static func round_call() -> StringName:
	if MatchPhases.machine.endless:
		return &"call_endless"
	var number := GameState.ids.round_in_cycle + 1
	var maps := MatchPhases.machine.maps
	if maps > 1 and number >= maps:
		return &"call_final_round"
	return StringName("call_round_%d" % number) if number >= 1 and number <= 9 else &"call_round_next"


## PBZ-149: "Victory!" or "Good game!" once the cycle's results have arrived (they follow the phase).
func _cycle_call() -> void:
	if _cycle_call_since < 0:
		return
	if MatchPhases.phase() != PhaseMachine.Phase.CYCLE_RESULTS or Time.get_ticks_msec() - _cycle_call_since > CYCLE_CALL_WAIT_MS:
		_cycle_call_since = -1
		return
	if not (CycleResults.has_result() and CycleResults.is_current()):
		return
	_cycle_call_since = -1
	_phase_call(&"call_victory" if CycleResults.is_winner(Session.local_user_id()) else &"call_good_game")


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


## PBZ-041/049: gameplay eliminations of the local player as a notice; environmental deaths name the
## credited opponent, if any, and (PBZ-099) the hazard. PBZ-148: every elimination also enters the
## kill feed.
func _on_combat_elimination(victim: String, attacker: String, cause: StringName, _event: int) -> void:
	kill_feed.add(victim, attacker, cause)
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


## PBZ-164 (GAME.md §14, ART_DIRECTION.md HUD): the arcade crosshair: a centre dot and four short
## gold strokes in a "+" (the hitmarkers draw an "×" around it, HitFeedbackView), each with an ink
## outline so it reads on bright skies, snow and paint; a cyan ring when an interactable is targeted.
## Small and open in the middle: the paintball leaves exactly from the dot's line of sight.
class _Crosshair extends Control:
	const GAP := 5.0
	const LENGTH := 6.0
	const STROKE := 2.0
	const OUTLINE := 1.5
	var active := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var ink := Color(UIPalette.INK, 0.75)
		if active:
			draw_arc(Vector2.ZERO, 9.0, 0.0, TAU, 28, ink, STROKE + OUTLINE * 2.0, true)
			draw_arc(Vector2.ZERO, 9.0, 0.0, TAU, 28, Color(UIPalette.CYAN, 0.95), STROKE, true)
		for i in 4:
			var d := Vector2.from_angle(i * TAU / 4.0)
			draw_line(d * (GAP - OUTLINE), d * (GAP + LENGTH + OUTLINE), ink, STROKE + OUTLINE * 2.0, true)
		for i in 4:
			var d := Vector2.from_angle(i * TAU / 4.0)
			draw_line(d * GAP, d * (GAP + LENGTH), Color(UIPalette.GOLD, 0.95), STROKE, true)
		draw_circle(Vector2.ZERO, 2.0 + OUTLINE, ink)
		draw_circle(Vector2.ZERO, 2.0, Color(UIPalette.TEXT, 0.95))


## Local voice state (top right): shown only while transmitting or when something blocks voice.
func _voice_text() -> String:
	if not Voice.available():
		return ""
	if Voice.transmitting:
		return "Transmitting%s" % (" (device)" if Voice.tx_route != "" else "")
	var status := Voice.local_status()
	return status if status in ["Muted by the host", "Microphone problem"] else ""
