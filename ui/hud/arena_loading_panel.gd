class_name ArenaLoadingPanel
extends Control
## PBZ-138 (GAME.md §3 step 4, PROCEDURAL_GENERATION.md pre-round loading policy, GEN-17): the
## loading screen between rounds, part of the match HUD. It covers the view while this round's
## arena loads (the old world is gone) and while this PC still loads an arena the round already
## plays in (a late loader, match.md "Arena lifecycle"):
##   - the round ("ROUND 3/10" or "ENDLESS") and "PREPARING THE ARENA" over a sweeping paint stroke;
##   - the seed once the host has chosen it (copy and save come with the cinematic);
##   - every player's row (LoadingRoster: colour, name, ready or loading stage, away, late);
##   - the wait: how long until the round starts without the players still loading (the host's
##     timeout, MatchArena.timeout_ms, counted on the host clock), or that it started without them.
## Reads replicated state only (MatchPhases, MatchArena, Session): nothing of its own to recover.
## No buttons: the chat and the menus stay usable above it.

const REFRESH_SEC := 0.2

var _round: Label
var _title: Label
var _seed: Label
var _roster: LoadingRoster
var _count: Label
var _wait: Label
var _refresh_left := 0.0


## True while this PC should show the loading screen: the match is live and a round's arena loads,
## or this PC's world does not hold the round's current arena yet.
static func wanted() -> bool:
	if Session.state != Session.State.ACTIVE:
		return false
	var phase := MatchPhases.phase()
	if phase == PhaseMachine.Phase.LOADING:
		return true
	return MatchArena.serial > 0 and MatchArena.local_serial != MatchArena.serial and phase in [PhaseMachine.Phase.OVERVIEW,
		PhaseMachine.Phase.COUNTDOWN, PhaseMachine.Phase.COMBAT, PhaseMachine.Phase.ENDLESS]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(MenuBackdrop.new())
	var box := UIKit.centered_panel(self, Vector2(560, 0), 10)
	_round = UIKit.label("", &"SectionLabel")
	box.add_child(_round)
	_title = UIKit.label("PREPARING THE ARENA", &"TitleLabel")
	box.add_child(_title)
	var busy := PaintStripe.new()
	busy.loop = true
	box.add_child(busy)
	_seed = UIKit.label("", &"HudCaption")
	box.add_child(_seed)
	_count = UIKit.label("", &"DimLabel")
	box.add_child(_count)
	_roster = LoadingRoster.new()
	box.add_child(_roster)
	_wait = UIKit.label("", &"DimLabel", true)
	_wait.custom_minimum_size.x = 520
	box.add_child(_wait)
	refresh()


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = REFRESH_SEC
		refresh()


func refresh() -> void:
	_round.text = HudStatus.round_text()
	var late_here := MatchPhases.phase() != PhaseMachine.Phase.LOADING
	_title.text = "LOADING THE ARENA" if late_here else "PREPARING THE ARENA"
	var arena_seed := seed_text()
	_seed.text = "SEED %s" % arena_seed if arena_seed != "" else ""
	_seed.visible = arena_seed != ""
	var list := LoadingRoster.rows()
	_roster.show_rows(list)
	_count.text = "PLAYERS READY %s" % LoadingRoster.count_text(list)
	_wait.text = wait_text()


## The seed of the arena being loaded ("0000-0007-BF6HA"), "" for a hand-made scene or none yet.
static func seed_text() -> String:
	if MatchArena.serial == 0 or MatchArena.descriptor.is_empty():
		return ""
	var d := GenDescriptor.from_bytes(MatchArena.descriptor)
	return GenDescriptor.seed_text(d.seed_value) if d != null else ""


## What the wait depends on: "Waiting for Bob. The round starts without anyone still loading in
## 32 s; they join as soon as their arena is ready." / "The round started without you: it joins as
## soon as your arena is ready." / "Everyone is ready." ("" when there is nothing to wait for).
static func wait_text() -> String:
	var me := Session.local_user_id()
	if MatchPhases.phase() != PhaseMachine.Phase.LOADING:
		return "The round has started: you join it as soon as your arena is ready, in your own place."
	var waiting := MatchArena.waiting_text()
	if MatchArena.released:
		return "The round starts without the players still loading; they join as soon as their arena is ready."
	if waiting == "":
		return "Everyone is ready." if MatchArena.loaded.has(me) or MatchArena.initial else ""
	var elapsed := MatchPhases.elapsed_ms()
	var left := int(ceilf(maxf(0.0, float(MatchArena.timeout_ms()) - elapsed) / 1000.0)) if is_finite(elapsed) else -1
	var limit := " The round starts without anyone still loading in %d s; they join as soon as their arena is ready." % left if left >= 0 else ""
	return "Waiting for %s.%s" % [waiting, limit]
