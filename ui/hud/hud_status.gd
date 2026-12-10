class_name HudStatus
extends Control
## PBZ-130 (GAME.md §14, UI-04, BALANCE.md §11): the arcade HUD's status plates at the screen's
## edges, leaving the centre to the crosshair and hit feedback:
##   - top centre: the round ("ROUND 3/10", "ENDLESS"), the clock (overview, countdown, combat,
##     shop) and the scores either side: each team's round points with its colour chip and name
##     ("YOU" for your team), or in free-for-all your points and the best opponent's; outside
##     combat the phase line under it (results, shop ready count, cycle end, loading).
##   - top right: your round score (cycle total under it), the power streak (PBZ-131: the aura tier,
##     a bar toward the next tier and "14/22 TO MAJESTIC!"), money (the round's
##     reward while it shows, "frozen" in endless play), the objective lines and, at the cycle's
##     end, the cycle standings.
##   - bottom right: hopper paint and gas as numbers and bars with the propellant, the running
##     reload with its progress, the effective fire rate ("hopper-limited" when the hopper holds
##     the marker back). PBZ-136: a gas refill at the spawn's zone (Markers.local_gas_refill) flashes
##     the gas row ("REFILLED", the bar brightened) for REFILL_FLASH_SEC.
##   - bottom left (under the chat): jump and dodge charges as pips (ChargePips), the next dodge
##     charge filling with its recovery and the seconds left.
##   - under the crosshair: one warning at a time: out of gas, empty hopper (with the reload key),
##     low gas, low paint.
## No health or stamina bar exists. Everything is read from replicated or locally predicted state
## (MatchPhases, ScoreLedger, Auras, Economy, Objectives, CycleResults, Respawns, Markers.local_now,
## the local player); the HUD sends nothing and needs no recovery. PBZ-131: the warning hides with
## the crosshair while a menu, dialog or the chat owns the input (set_aim_aids, MatchHud). Words, numbers and shapes carry
## every state; colours only reinforce them. Hidden outside a match.

const REFRESH_SEC := 0.05
const EDGE := 12.0
## Share of a capacity below which paint or gas counts as low.
const LOW_SHARE := 0.2
const WARNING_OFFSET := 92.0
## PBZ-136: how long the gas row shows a refill (s) and how much brighter its bar (the theme's own
## colour, no hue of its own) is at the flash's start.
const REFILL_FLASH_SEC := 1.0
const REFILL_BRIGHTNESS := 1.8

## PBZ-138: hidden under the loading screen and the round's overview (MatchHud sets it).
var covered := false:
	set(value):
		covered = value
		if value:
			visible = false
var _clock_plate: PanelContainer
var _round: Label
var _clock: Label
var _left_scores: HBoxContainer
var _right_scores: HBoxContainer
var _phase_line: Label
var _score_plate: PanelContainer
var _score: Label
var _cycle: Label
var _aura: Label
var _aura_bar: ProgressBar
var _aura_next: Label
var _money: Label
var _reward: Label
var _objectives: Label
var _standings: Label
var _gear_plate: PanelContainer
var _paint: Label
var _paint_bar: ProgressBar
var _reload_row: Control
var _reload: Label
var _reload_bar: ProgressBar
var _gas_caption: Label
var _gas: Label
var _gas_bar: ProgressBar
var _rate: Label
var _move_plate: PanelContainer
var _jumps: ChargePips
var _dodges: ChargePips
var _dodge_time: Label
var warning: Label
var _refresh_left := 0.0
var refill_flash := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_clock()
	_build_score()
	_build_gear()
	_build_move()
	warning = UIKit.label("", &"HudWarning")
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warning.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	warning.grow_horizontal = Control.GROW_DIRECTION_BOTH
	warning.position.y += WARNING_OFFSET
	warning.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(warning)
	Markers.local_gas_refill.connect(_on_gas_refill)
	refresh()


func _on_gas_refill(_seq: int) -> void:
	refill_flash = REFILL_FLASH_SEC


func _process(delta: float) -> void:
	_refresh_left -= delta
	refill_flash = maxf(0.0, refill_flash - delta)
	if _refresh_left <= 0.0:
		_refresh_left = REFRESH_SEC
		refresh()


# --- Layout ---------------------------------------------------------------------------------------

static func _plate() -> PanelContainer:
	var plate := PanelContainer.new()
	plate.theme_type_variation = &"HudPlate"
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return plate


static func _text(variation: StringName, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := UIKit.label("", variation)
	label.horizontal_alignment = align
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


static func _bar(variation: StringName) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.theme_type_variation = variation
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 8)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


func _build_clock() -> void:
	_clock_plate = _plate()
	_clock_plate.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_clock_plate.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_clock_plate.offset_top = 8
	var column := UIKit.vbox(2)
	var row := UIKit.hbox(18)
	_left_scores = UIKit.hbox(14)
	_left_scores.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(_left_scores)
	var centre := UIKit.vbox(0)
	_round = _text(&"HudCaption", HORIZONTAL_ALIGNMENT_CENTER)
	_clock = _text(&"HudTimer", HORIZONTAL_ALIGNMENT_CENTER)
	_clock.custom_minimum_size.x = 96
	centre.add_child(_round)
	centre.add_child(_clock)
	row.add_child(centre)
	_right_scores = UIKit.hbox(14)
	row.add_child(_right_scores)
	column.add_child(row)
	_phase_line = _text(&"HudLabel", HORIZONTAL_ALIGNMENT_CENTER)
	column.add_child(_phase_line)
	_clock_plate.add_child(column)
	add_child(_clock_plate)


func _build_score() -> void:
	_score_plate = _plate()
	_score_plate.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_score_plate.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_score_plate.offset_right = -EDGE
	_score_plate.offset_left = -EDGE
	_score_plate.offset_top = 8
	var column := UIKit.vbox(2)
	column.custom_minimum_size.x = 190
	var score_row := UIKit.hbox(10)
	var caption := _text(&"HudCaption")
	caption.text = "SCORE"
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_row.add_child(caption)
	_score = _text(&"HudValue", HORIZONTAL_ALIGNMENT_RIGHT)
	score_row.add_child(_score)
	column.add_child(score_row)
	_cycle = _text(&"HudCaption", HORIZONTAL_ALIGNMENT_RIGHT)
	column.add_child(_cycle)
	var streak_row := UIKit.hbox(10)
	var streak_caption := _text(&"HudCaption")
	streak_caption.text = "STREAK"
	streak_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	streak_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	streak_row.add_child(streak_caption)
	_aura = _text(&"HudStreak", HORIZONTAL_ALIGNMENT_RIGHT)
	streak_row.add_child(_aura)
	column.add_child(streak_row)
	_aura_bar = _bar(&"HudBarAura")
	column.add_child(_aura_bar)
	_aura_next = _text(&"HudCaption", HORIZONTAL_ALIGNMENT_RIGHT)
	column.add_child(_aura_next)
	var money_row := UIKit.hbox(10)
	var money_caption := _text(&"HudCaption")
	money_caption.text = "MONEY"
	money_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	money_row.add_child(money_caption)
	_reward = _text(&"HudLabel", HORIZONTAL_ALIGNMENT_RIGHT)
	money_row.add_child(_reward)
	_money = _text(&"HudMoney", HORIZONTAL_ALIGNMENT_RIGHT)
	money_row.add_child(_money)
	column.add_child(money_row)
	_objectives = _text(&"HudLabel", HORIZONTAL_ALIGNMENT_RIGHT)
	column.add_child(_objectives)
	_standings = _text(&"HudLabel", HORIZONTAL_ALIGNMENT_RIGHT)
	column.add_child(_standings)
	_score_plate.add_child(column)
	add_child(_score_plate)


func _build_gear() -> void:
	_gear_plate = _plate()
	_gear_plate.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_gear_plate.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_gear_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_gear_plate.offset_right = -EDGE
	_gear_plate.offset_left = -EDGE
	_gear_plate.offset_bottom = -EDGE
	_gear_plate.offset_top = -EDGE
	var column := UIKit.vbox(3)
	column.custom_minimum_size.x = 230
	_paint = _value_row(column, "HOPPER")
	_paint_bar = _bar(&"HudBar")
	column.add_child(_paint_bar)
	var reload_box := UIKit.vbox(2)
	_reload = _value_row(reload_box, "RELOADING", &"HudLabel")
	_reload_bar = _bar(&"HudBarReload")
	reload_box.add_child(_reload_bar)
	column.add_child(reload_box)
	_reload_row = reload_box
	_gas = _value_row(column, "GAS")
	_gas_caption = (_gas.get_parent() as Control).get_child(0) as Label
	_gas_bar = _bar(&"HudBarGas")
	column.add_child(_gas_bar)
	_rate = _text(&"HudCaption", HORIZONTAL_ALIGNMENT_RIGHT)
	column.add_child(_rate)
	_gear_plate.add_child(column)
	add_child(_gear_plate)


static func _value_row(parent: Control, caption_text: String, variation: StringName = &"HudValue") -> Label:
	var row := UIKit.hbox(10)
	var caption := _text(&"HudCaption")
	caption.text = caption_text
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(caption)
	var value := _text(variation, HORIZONTAL_ALIGNMENT_RIGHT)
	row.add_child(value)
	parent.add_child(row)
	return value


func _build_move() -> void:
	_move_plate = _plate()
	_move_plate.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_move_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_move_plate.offset_left = EDGE
	_move_plate.offset_right = EDGE
	_move_plate.offset_bottom = -EDGE
	_move_plate.offset_top = -EDGE
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 2)
	for caption_text in ["JUMPS", "DODGES"]:
		var caption := _text(&"HudCaption")
		caption.text = caption_text
		caption.custom_minimum_size.x = 58
		grid.add_child(caption)
		var pips := ChargePips.new()
		grid.add_child(pips)
		var detail := _text(&"HudCaption")
		detail.custom_minimum_size.x = 40
		grid.add_child(detail)
		if caption_text == "JUMPS":
			_jumps = pips
		else:
			pips.color = UIPalette.CYAN
			_dodges = pips
			_dodge_time = detail
	_move_plate.add_child(grid)
	add_child(_move_plate)


# --- State ----------------------------------------------------------------------------------------

func refresh() -> void:
	var in_match := MatchPhases.phase() != PhaseMachine.Phase.NONE and Session.state == Session.State.ACTIVE
	visible = in_match and not covered
	if not visible:
		return
	var me := Session.local_user_id()
	_round.text = round_text()
	_clock.text = clock_text()
	_clock.visible = _clock.text != ""
	var entries := score_entries(me)
	_fill_scores(entries)
	_phase_line.text = phase_line()
	_phase_line.visible = _phase_line.text != ""
	_score.text = str(ScoreLedger.points(me))
	_cycle.text = "CYCLE %d" % ScoreLedger.points(me, true)
	var streak := streak_view(me)
	_aura.text = streak.name
	_aura_bar.max_value = 1.0
	_aura_bar.value = streak.fraction
	_aura_next.text = streak_text(streak)
	_money.text = ShopOffers.money_text(Economy.money(me))
	_reward.text = reward_text(me)
	_reward.visible = _reward.text != ""
	_objectives.text = Objectives.hud_text()
	_objectives.visible = _objectives.text != ""
	_standings.text = CycleResults.hud_text()
	_standings.visible = _standings.text != ""
	var player := WorldSync.local_player()
	_gear_plate.visible = player != null
	_move_plate.visible = player != null
	if player == null:
		warning.text = ""
		return
	var loadout := Builds.loadout(me)
	var ammo := ammo_view(me)
	var now := Session.host_msec()
	_paint.text = "%d/%d" % [ammo.paint, ammo.capacity]
	_paint_bar.max_value = maxi(1, ammo.capacity)
	_paint_bar.value = ammo.paint
	_reload_row.visible = ammo.reloading()
	if ammo.reloading():
		var total := maxf(0.001, Markers.reload_msec(loadout) * 0.001)
		var left := ammo.reload_left(now)
		_reload.text = "%.1f s" % left
		_reload_bar.max_value = 1.0
		_reload_bar.value = clampf(1.0 - left / total, 0.0, 1.0)
	_gas_caption.text = gas_caption(loadout.propellant_name(), refill_flash > 0.0)
	_gas_bar.self_modulate = Color.WHITE * lerpf(1.0, REFILL_BRIGHTNESS, refill_flash / REFILL_FLASH_SEC)
	_gas_bar.self_modulate.a = 1.0
	_gas.text = "%d/%d" % [ammo.gas, ammo.gas_capacity]
	_gas_bar.max_value = maxi(1, ammo.gas_capacity)
	_gas_bar.value = ammo.gas
	_rate.text = "FIRES %s/S%s" % [ShopOffers.number(loadout.fire_rate(), 1), " · HOPPER-LIMITED" if loadout.feed_limited() else ""]
	_jumps.set_state(player.stats.jump_charges, player.jump_charges_left(), 0.0)
	_dodges.set_state(player.stats.dodge_charges, player.dodge_charges, player.dodge_recharge_fraction())
	var recovering := player.dodge_charges < player.stats.dodge_charges
	_dodge_time.text = "%.1f S" % maxf(0.0, player.stats.dodge_cooldown - player.dodge_recharge) if recovering else ""
	var alive := Respawns.hud_text() == "" and MatchPhases.controls_live()
	warning.text = warning_text(ammo) if alive else ""


## PBZ-131: the warning under the crosshair shows only while gameplay owns the input.
func set_aim_aids(on: bool) -> void:
	warning.visible = on


## Team play: each team's round points (chip, "YOU" for your team, else its name); free-for-all:
## yours and the best opponent's. [{caption, value, chip (Texture2D or null), own}].
static func score_entries(me: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if Groups.config.teams_enabled:
		var mine := Groups.team_of(me)
		for team in Groups.config.team_count:
			out.append({caption = "YOU" if team == mine else Groups.team_name(team).to_upper(), value = ScoreLedger.team_points(team),
				chip = UIKit.team_chip(team), own = team == mine})
		return out
	out.append({caption = "YOU", value = ScoreLedger.points(me), chip = null, own = true})
	var best := ""
	for user: String in ScoreLedger.standings():
		if user != me and Session.roster.has(user):
			best = user
			break
	if best != "":
		var name := str(Session.roster[best].get("name", "")).to_upper()
		out.append({caption = name.left(14), value = ScoreLedger.points(best), chip = null, own = false})
	return out


func _fill_scores(entries: Array[Dictionary]) -> void:
	var half := ceili(entries.size() / 2.0)
	var sides := [_left_scores, _right_scores]
	var wanted := [half, entries.size() - half]
	for s in 2:
		var side: HBoxContainer = sides[s]
		while side.get_child_count() < wanted[s]:
			side.add_child(_score_cell())
		while side.get_child_count() > wanted[s]:
			var extra := side.get_child(side.get_child_count() - 1)
			side.remove_child(extra)
			extra.queue_free()
	for i in entries.size():
		var cell: VBoxContainer = _left_scores.get_child(i) if i < half else _right_scores.get_child(i - half)
		var e: Dictionary = entries[i]
		(cell.get_child(0) as Label).text = e.caption
		var line := cell.get_child(1) as HBoxContainer
		var chip := line.get_child(0) as TextureRect
		chip.texture = e.chip
		chip.visible = e.chip != null
		(line.get_child(1) as Label).text = str(e.value)


static func _score_cell() -> VBoxContainer:
	var cell := UIKit.vbox(0)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(_text(&"HudCaption", HORIZONTAL_ALIGNMENT_CENTER))
	var line := UIKit.hbox(6)
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	var chip := TextureRect.new()
	chip.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(chip)
	line.add_child(_text(&"HudValue", HORIZONTAL_ALIGNMENT_CENTER))
	cell.add_child(line)
	return cell


## "ROUND 3/10", "ENDLESS"; "" outside a match.
static func round_text() -> String:
	if MatchPhases.phase() == PhaseMachine.Phase.NONE:
		return ""
	if MatchPhases.machine.endless or MatchPhases.phase() == PhaseMachine.Phase.ENDLESS:
		return "ENDLESS"
	return "ROUND %d/%d" % [GameState.ids.round_in_cycle + 1, MatchPhases.machine.maps]


## "2:41" while a timed phase runs (overview, countdown, combat, shop), else "".
static func clock_text() -> String:
	var phase := MatchPhases.phase()
	if not phase in [PhaseMachine.Phase.OVERVIEW, PhaseMachine.Phase.COUNTDOWN, PhaseMachine.Phase.COMBAT, PhaseMachine.Phase.SHOP]:
		return ""
	var left := MatchPhases.left_ms()
	if not is_finite(left):
		return ""
	var seconds := int(ceilf(maxf(0.0, left) / 1000.0))
	return "%d:%02d" % [seconds / 60, seconds % 60]


## The phase line under the clock outside combat ("" in combat and endless play: the clock says it).
static func phase_line() -> String:
	if MatchPhases.phase() in [PhaseMachine.Phase.COMBAT, PhaseMachine.Phase.ENDLESS, PhaseMachine.Phase.NONE]:
		return ""
	return MatchPhases.hud_text() + Shop.ready_text()


## PBZ-131: the power streak of `me` (GAME.md §5): {tier, name ("FANTASTIC!"), units, next (the next
## tier's threshold, -1 at the top), next_name, fraction (0–1 of the way from this tier to the next)}.
static func streak_view(me: String) -> Dictionary:
	var b := Balance.active()
	var units := Auras.units_of(me)
	var tier := Auras.tier_of(me)
	var view := {tier = tier, name = b.aura_tier_name(tier).to_upper(), units = units, next = -1, next_name = "", fraction = 1.0}
	if tier + 1 < b.aura_thresholds.size():
		var low := int(b.aura_thresholds[tier])
		var high := int(b.aura_thresholds[tier + 1])
		view.next = high
		view.next_name = b.aura_tier_name(tier + 1).to_upper()
		view.fraction = clampf(float(units - low) / float(maxi(1, high - low)), 0.0, 1.0)
	return view


## "14/22 TO MAJESTIC!", "120 · TOP TIER".
static func streak_text(view: Dictionary) -> String:
	if int(view.next) < 0:
		return "%d · TOP TIER" % int(view.units)
	return "%d/%d TO %s" % [int(view.units), int(view.next), view.next_name]


## "+$200" while the paid round's reward shows, "FROZEN" in endless play, else "".
static func reward_text(me: String) -> String:
	if Economy.frozen():
		return "FROZEN"
	if ScoreLedger.is_frozen() and Economy.paid_round == ScoreLedger.round_id and Economy.reward(me) > 0:
		return "+" + ShopOffers.money_text(Economy.reward(me))
	return ""


## The local player's ammunition as it stands now (predicted), or a full set for the build before
## the first shot of the match.
static func ammo_view(me: String) -> MarkerAmmo:
	var ammo := Markers.local_now()
	return ammo if ammo != null else MarkerAmmo.full(Builds.loadout(me))


## The gas row's caption: the propellant, and "REFILLED" just after a refill (PBZ-136).
static func gas_caption(propellant: String, refilled: bool) -> String:
	return "GAS · %s%s" % [propellant.to_upper(), " · REFILLED" if refilled else ""]


## The most urgent ammunition warning ("" when none): out of gas, empty hopper (with the reload key
## or "reloading"), low gas, low paint.
static func warning_text(ammo: MarkerAmmo) -> String:
	if ammo.gas_capacity > 0 and ammo.gas <= 0:
		return "OUT OF GAS · REFILL AT YOUR SPAWN"
	if ammo.capacity > 0 and ammo.paint <= 0:
		return "HOPPER EMPTY · RELOADING" if ammo.reloading() else "HOPPER EMPTY · %s TO RELOAD" % PlayerInput.action_label(&"reload").to_upper()
	if ammo.gas_capacity > 0 and float(ammo.gas) <= float(ammo.gas_capacity) * LOW_SHARE:
		return "LOW GAS"
	if ammo.capacity > 0 and float(ammo.paint) <= float(ammo.capacity) * LOW_SHARE and not ammo.reloading():
		return "LOW PAINT · %s TO RELOAD" % PlayerInput.action_label(&"reload").to_upper()
	return ""
