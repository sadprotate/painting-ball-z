class_name MusicDirector
extends RefCounted
## PBZ-144, PBZ-145 (GAME.md §15 "distinct tracks or variations for menu, lobby, cinematic, combat,
## shopping, victory/results and endless", ART_DIRECTION.md §11, UI-09): which music plays.
## track_for() is a pure choice from the session state and the match phase; App applies it every
## frame (update) through Audio.play_music, crossfading between tracks. Local presentation: nothing
## is sent, and every peer follows the replicated phase, so all players hear the same part of the
## match.
## Tracks (AudioLibrary ids, made by tools/audio/make_music.py; audio.md "Music"):
##   menu_music          "Paint the Sky": the main menu and the screens around it;
##   lobby_music         "Warm-Up Lap": the lobby and the match start;
##   cinematic_music     "Showdown Horizon": each round's load, map overview and countdown;
##   combat_music_a, _b  "Splat Rush", "Z Burst": combat, alternating by round;
##   round_results_music "Score Check": the round results (a variation of the victory theme);
##   shop_music          "Upgrade Bounce": the shop between rounds;
##   victory_music       "Champion Splash": the cycle's final results and the host's choice;
##   endless_music       "Infinite Splatter": endless play.

const MENU := &"menu_music"
const LOBBY := &"lobby_music"
const CINEMATIC := &"cinematic_music"
const COMBAT: Array[StringName] = [&"combat_music_a", &"combat_music_b"]
const ROUND_RESULTS := &"round_results_music"
const SHOP := &"shop_music"
const VICTORY := &"victory_music"
const ENDLESS := &"endless_music"
const CROSSFADE_SEC := 1.5
## Results start on their first beat: a short crossfade instead of the usual one.
const FADE_SEC := {&"round_results_music": 0.35, &"victory_music": 0.35}
## Relative levels: combat and endless music sit a little under the gunfire, hits and announcer;
## the shop's music under the reading.
const VOLUME_DB := {&"combat_music_a": -3.0, &"combat_music_b": -3.0, &"endless_music": -3.0, &"shop_music": -2.0}


## The track for a session state (Session.State) and match phase (PhaseMachine.Phase) in round
## `round_id`; &"" for silence (no state or phase is silent at present).
static func track_for(state: int, phase: int, round_id: int) -> StringName:
	match state:
		Session.State.LOBBY, Session.State.STARTING, Session.State.LOADING:
			return LOBBY
		Session.State.ACTIVE:
			match phase:
				PhaseMachine.Phase.COMBAT:
					return COMBAT[posmod(round_id, COMBAT.size())]
				PhaseMachine.Phase.ENDLESS:
					return ENDLESS
				PhaseMachine.Phase.RESULTS:
					return ROUND_RESULTS
				PhaseMachine.Phase.SHOP:
					return SHOP
				PhaseMachine.Phase.CYCLE_RESULTS:
					return VICTORY
				_:
					return CINEMATIC  # NONE (the match is starting), LOADING, OVERVIEW, COUNTDOWN
		_:
			return MENU


## PBZ-166 (NET-06): `track_for`, except while the match reloads during a recovery (`frozen`: a
## client that could not build an arena reconnects and loads the match again, recovery.md): the
## match music already `playing` goes on instead of about a second of lobby music between two
## match tracks. A first match load (lobby music playing, nothing frozen) is unchanged.
static func choose(state: int, phase: int, round_id: int, frozen: bool, playing: StringName) -> StringName:
	var id := track_for(state, phase, round_id)
	if id == LOBBY and state == Session.State.LOADING and frozen and not (playing in [&"", MENU, LOBBY]):
		return playing
	return id


static func wanted() -> StringName:
	return choose(Session.state, MatchPhases.machine.phase, MatchPhases.machine.round_id, Session.is_frozen(), Audio.current_music())


## Starts, crossfades to or fades out the wanted track when it differs from the one playing.
static func update() -> void:
	var id := wanted()
	if id == Audio.current_music():
		return
	var fade := float(FADE_SEC.get(id, CROSSFADE_SEC))
	if id == &"":
		Audio.stop_music(fade)
	else:
		Audio.play_music(id, fade, float(VOLUME_DB.get(id, 0.0)))
