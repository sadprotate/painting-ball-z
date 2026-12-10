class_name RoundResultsPanel
extends Control
## PBZ-140 (GAME.md §3 step 7 and §15 "Post-round screen", SES-03, SES-07, UI-11): the round's results
## during the results phase, opened by the match HUD once the host's settlement has arrived
## (ScoreLedger.is_frozen) and closed when the phase ends:
##   - the round ("ROUND 3/10") and the outcome: "BLUE TEAM WINS THE MAP", "ANN WINS THE MAP" or
##     "DRAW" (ScoreLedger.result: the highest frozen round score, exact ties a draw, PBZ-059);
##   - in team play one line with every team's round points, best first (the winner in gold);
##   - every player's placement (equal round points share it), round points, kills, headshots,
##     ring-outs, objective removals and the round's reward (Economy.reward once paid, PBZ-060), the
##     winners in gold;
##   - this player's reward in parts (participation, winner, fighter) and the loot it collected;
##   - what follows and when: "SHOP OPENS IN 6", or "FINAL RESULTS IN 6" after the cycle's last map.
## Reads replicated state only (ScoreLedger, Economy, MatchPhases, Groups): nothing sent or
## recovered; a host change shows the same results.
## PBZ-141 (GAME.md §9.4: seeds can be copied and saved after the round): the arena's name and seed
## with Copy Seed and Save Seed (ArenaSeedStrip, answering in its own line). The cursor is free
## while the results show (App.push_modal_panel; movement and fire are locked in this phase
## anyway); Tab opens the scoreboard over them.

const WIDTH := 780.0
const REFRESH_SEC := 0.25
const COLUMNS: PackedStringArray = ["POINTS", "KILLS", "HEADSHOTS", "RING-OUTS", "REMOVALS", "REWARD"]

static var _current: RoundResultsPanel

var _round: Label
var _outcome: Label
var _teams: HFlowContainer
var _players: GridContainer
var _mine: Label
var _next: Label
var strip: ArenaSeedStrip
var _refresh_left := 0.0
var _shown := ""
var _holds_input := false


## True while the results of a settled round show (never in endless play).
static func wanted() -> bool:
	return Session.state == Session.State.ACTIVE and MatchPhases.phase() == PhaseMachine.Phase.RESULTS and not MatchPhases.machine.endless \
		and ScoreLedger.is_frozen()


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


static func current() -> RoundResultsPanel:
	return _current if is_open() else null


## Opens the results under any menu already open when wanted, closes them when not.
static func sync() -> void:
	if is_open():
		if not wanted():
			_current.close()
		return
	if App.instance == null or not wanted():
		return
	var panel := RoundResultsPanel.new()
	var layer := App.instance.overlay_layer()
	layer.add_child(panel)
	layer.move_child(panel, 0)
	_current = panel


## "BLUE TEAM WINS THE MAP", "ANN WINS THE MAP", "DRAW", "" before the settlement.
static func outcome_text() -> String:
	if not ScoreLedger.is_frozen():
		return ""
	if ScoreLedger.result == ScoreLedger.RESULT_DRAW:
		return "DRAW"
	return ScoreLedger.result_text().to_upper()


## The outcome's colour: the winning team's, gold for a player, light text for a draw.
static func outcome_color() -> Color:
	if ScoreLedger.result >= 0:
		var color: Variant = ResultsKit.team_color(ScoreLedger.result)
		return color if color is Color else UIPalette.GOLD
	return UIPalette.TEXT if ScoreLedger.result == ScoreLedger.RESULT_DRAW else UIPalette.GOLD


## "SHOP OPENS IN 6", "FINAL RESULTS IN 6" (after the cycle's last map).
static func next_text() -> String:
	var left := MatchPhases.left_ms()
	var seconds := maxi(1, ceili(left / 1000.0)) if is_finite(left) else 0
	var what := "FINAL RESULTS" if CycleResults.is_last_map() else "SHOP OPENS"
	return "%s IN %d" % [what, seconds] if seconds > 0 else what


## The players shown: everyone with a ledger row or in the roster, best round score first (equal
## scores by name).
static func players() -> Array[String]:
	var users: Array[String] = []
	for user: String in ScoreLedger.rows:
		users.append(user)
	for user: String in Session.roster:
		if not users.has(user):
			users.append(user)
	users.sort_custom(func(a: String, b: String) -> bool:
		var pa := ScoreLedger.points(a)
		var pb := ScoreLedger.points(b)
		return pa > pb or (pa == pb and player_name(a) < player_name(b))
	)
	return users


static func player_name(user: String) -> String:
	return str(Session.roster[user].get("name", user)) if Session.roster.has(user) else CycleResults.DEPARTED


## "Reward $200: participation $120 · winner $80 · fighter $0 · loot collected $40" for this player
## ("Reward on its way…" before the payment arrives), "" when it has no line.
static func mine_text() -> String:
	var me := Session.local_user_id()
	if me == "":
		return ""
	var loot := ScoreLedger.stat(me, ScoreLedger.Stat.LOOT)
	var loot_text := " · loot collected %s" % ShopOffers.money_text(loot) if loot > 0 else ""
	if Economy.paid_round != ScoreLedger.round_id:
		return "Your reward is on its way…" + loot_text
	var parts := PackedStringArray()
	for i in Economy.PARTS:
		parts.append("%s %s" % [Economy.PART_NAMES[i], ShopOffers.money_text(Economy.reward(me, i))])
	return "Your reward %s: %s%s" % [ShopOffers.money_text(Economy.reward(me)), " · ".join(parts), loot_text]


func _enter_tree() -> void:
	if App.instance and not _holds_input:
		_holds_input = true
		App.instance.push_modal_panel()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.scrim(self)
	var box := UIKit.centered_panel(self, Vector2(WIDTH, 0), 8)
	_round = UIKit.label("", &"SectionLabel")
	_round.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_round)
	_outcome = UIKit.label("", &"TitleLabel")
	_outcome.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outcome.custom_minimum_size.x = WIDTH - 20.0
	_outcome.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_outcome)
	box.add_child(PaintStripe.new())
	_teams = HFlowContainer.new()
	_teams.alignment = FlowContainer.ALIGNMENT_CENTER
	_teams.add_theme_constant_override(&"h_separation", 22)
	_teams.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_teams)
	_players = ResultsKit.table("PLAYER", COLUMNS)
	_players.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(_players)
	_mine = UIKit.label("", &"DimLabel", true)
	_mine.custom_minimum_size.x = WIDTH - 20.0
	_mine.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_mine)
	strip = ArenaSeedStrip.new()
	strip.inline = true
	box.add_child(strip)
	_next = UIKit.label("", &"HudValue")
	_next.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_next)
	refresh()
	UIKit.reveal(self, box.get_children(), 0.05)


func _process(delta: float) -> void:
	if not wanted():
		close()
		return
	_next.text = next_text()
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = REFRESH_SEC
		refresh()


## Fills the panel from the replicated state (rebuilds the tables only when something changed).
func refresh() -> void:
	_round.text = "%s · RESULTS" % HudStatus.round_text()
	_outcome.text = outcome_text()
	_outcome.add_theme_color_override(&"font_color", outcome_color())
	_next.text = next_text()
	_mine.text = mine_text()
	var users := players()
	var paid := Economy.paid_round == ScoreLedger.round_id
	var key := "%s|%s|%d|%s" % [users, ScoreLedger.serial, ScoreLedger.result, paid]
	if key == _shown:
		return
	_shown = key
	_fill_teams()
	ResultsKit.clear(_players)
	var scores := {}
	for user in users:
		scores[user] = ScoreLedger.points(user)
	var places := ResultsKit.placements(scores)
	var winners := ScoreLedger.round_winners()
	for user in users:
		var figures := PackedStringArray([str(ScoreLedger.points(user)), str(ScoreLedger.stat(user, ScoreLedger.Stat.KILLS)),
			str(ScoreLedger.stat(user, ScoreLedger.Stat.HEADSHOTS)), str(ScoreLedger.stat(user, ScoreLedger.Stat.RING_OUTS)),
			str(ScoreLedger.stat(user, ScoreLedger.Stat.REMOVALS)),
			ShopOffers.money_text(Economy.reward(user)) if paid else "…"])
		ResultsKit.add_row(_players, int(places[user]), ResultsKit.player_chip(user), player_name(user), figures, winners.has(user))


func _fill_teams() -> void:
	for child in _teams.get_children():
		_teams.remove_child(child)
		child.queue_free()
	_teams.visible = Groups.config.teams_enabled
	if not _teams.visible:
		return
	var scores := team_scores()
	var order: Array = scores.keys()
	order.sort_custom(func(a: int, b: int) -> bool: return scores[a] > scores[b] or (scores[a] == scores[b] and a < b))
	for team: int in order:
		var pill := UIKit.hbox(8)
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var chip := TextureRect.new()
		chip.custom_minimum_size = Vector2(ResultsKit.CHIP, ResultsKit.CHIP)
		chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		chip.stretch_mode = TextureRect.STRETCH_SCALE
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.texture = UIKit.team_chip(team)
		pill.add_child(chip)
		var label := UIKit.label("%s %d" % [Groups.team_name(team).to_upper(), int(scores[team])], &"HudValue")
		if ScoreLedger.result == team:
			label.add_theme_color_override(&"font_color", UIPalette.GOLD)
		pill.add_child(label)
		_teams.add_child(pill)
	_teams.visible = not order.is_empty()


## Team play: every team with round points or members -> its round points.
static func team_scores() -> Dictionary:
	var scores := {}
	for team: int in ScoreLedger.teams:
		scores[team] = ScoreLedger.team_points(team)
	for user: String in Session.roster:
		var team := Groups.team_of(user)
		if team >= 0 and not scores.has(team):
			scores[team] = 0
	return scores


## The number of player rows shown (tests).
func row_count() -> int:
	return _players.get_child_count() / _players.columns - 1


func _input(event: InputEvent) -> void:
	if App.instance == null or App.instance.dialog_layer().get_child_count() > 0:
		return
	if get_parent() != null and get_index() == get_parent().get_child_count() - 1 and UIKit.menu_key(event, &"player_management"):
		get_viewport().set_input_as_handled()
		App.instance.open_player_panel()


func close() -> void:
	if not is_queued_for_deletion():
		queue_free()


func _exit_tree() -> void:
	if _holds_input and App.instance:
		App.instance.pop_modal_panel()
	_holds_input = false
	if _current == self:
		_current = null
