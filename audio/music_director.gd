class_name MusicDirector
extends RefCounted
## PBZ-144 (GAME.md §15 "distinct tracks or variations for menu, lobby, cinematic, combat, shopping,
## victory/results and endless", ART_DIRECTION.md §11, UI-09): which music plays. track_for() is a
## pure choice from the session state and the match phase; App applies it every frame (update)
## through Audio.play_music, crossfading between tracks. Local presentation: nothing is sent, and
## every peer follows the replicated phase, so all players hear the same part of the match.
## Tracks (AudioLibrary ids, made by tools/audio/make_music.py; audio.md "Music"):
##   menu_music     "Paint the Sky": the main menu and the screens around it (host, join, failures);
##   lobby_music    "Warm-Up Lap": the lobby and the match load;
##   combat_music_a "Splat Rush" and combat_music_b "Z Burst": combat, alternating by round, and
##                  endless play.
## The match's other phases (loading, overview, countdown, results, shop, cycle results) have no
## track yet and are silent; PBZ-145 gives them their own music.

const MENU := &"menu_music"
const LOBBY := &"lobby_music"
const COMBAT: Array[StringName] = [&"combat_music_a", &"combat_music_b"]
const CROSSFADE_SEC := 1.5
## Relative levels: combat music sits a little under the gunfire, hits and announcer.
const VOLUME_DB := {&"combat_music_a": -3.0, &"combat_music_b": -3.0}


## The track for a session state (Session.State) and match phase (PhaseMachine.Phase) in round
## `round_id`; &"" for silence.
static func track_for(state: int, phase: int, round_id: int) -> StringName:
	match state:
		Session.State.LOBBY, Session.State.STARTING, Session.State.LOADING:
			return LOBBY
		Session.State.ACTIVE:
			if phase == PhaseMachine.Phase.COMBAT or phase == PhaseMachine.Phase.ENDLESS:
				return COMBAT[posmod(round_id, COMBAT.size())]
			return &""
		_:
			return MENU


static func wanted() -> StringName:
	return track_for(Session.state, MatchPhases.machine.phase, MatchPhases.machine.round_id)


## Starts, crossfades to or fades out the wanted track when it differs from the one playing.
static func update() -> void:
	var id := wanted()
	if id == Audio.current_music():
		return
	if id == &"":
		Audio.stop_music(CROSSFADE_SEC)
	else:
		Audio.play_music(id, CROSSFADE_SEC, float(VOLUME_DB.get(id, 0.0)))
