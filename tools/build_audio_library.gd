extends SceneTree
## Registers the generated gameplay sounds in audio/audio_library.tres (AudioLibrary.extra) and
## builds AudioStreamRandomizer resources for sounds with variations (audio/streams/<id>.tres).
## Run after `python tools/generate_audio.py` (sounds), `python tools/audio/make_music.py` (music,
## PBZ-144) and an import:
##   godot --headless --path . --import
##   godot --headless --path . -s res://tools/build_audio_library.gd -- --provider=none
## To replace a sound, overwrite the WAV at the same path (or assign another stream to the id in
## the library inspector); rerunning this script keeps ids and paths stable.

const SINGLE := {
	&"land_concrete": "player/land_concrete.wav",
	&"land_metal": "player/land_metal.wav",
	&"jump": "player/jump.wav",
	&"ball_pickup": "interactions/ball_pickup.wav",
	&"ball_throw": "interactions/ball_throw.wav",
	&"ball_drop": "interactions/ball_drop.wav",
	&"ball_impact_concrete": "interactions/ball_impact_concrete.wav",
	&"ball_impact_metal": "interactions/ball_impact_metal.wav",
	&"impact_concrete": "interactions/impact_concrete.wav",
	&"impact_metal": "interactions/impact_metal.wav",
	&"door_open": "interactions/door_open.wav",
	&"door_close": "interactions/door_close.wav",
	&"switch_click": "interactions/switch_click.wav",
	&"flashlight_click": "interactions/flashlight_click.wav",
	&"emitter_hum": "environment/emitter_hum_loop.wav",
	# PBZ-057: hit feedback (HitFeedbackView).
	&"hit_body": "feedback/hit_body.wav",
	&"hit_head": "feedback/hit_head.wav",
	&"hit_kill": "feedback/hit_kill.wav",
	&"hit_ringout": "feedback/hit_ringout.wav",
	&"hit_removal": "feedback/hit_removal.wav",
	# PBZ-058: aura tiers.
	&"aura_up": "feedback/aura_up.wav",
	&"aura_major": "feedback/aura_major.wav",
	# PBZ-144: music (tools/audio/make_music.py; MusicDirector). The menu theme is `menu_music`.
	&"lobby_music": "music/lobby_theme.ogg",
	&"combat_music_a": "music/combat_a.ogg",
	&"combat_music_b": "music/combat_b.ogg",
	# PBZ-146: marker sounds (tools/audio/make_sfx.py, group "marker"; MarkerSounds).
	&"marker_dry": "marker/marker_dry.wav",
	&"marker_gas_out": "marker/marker_gas_out.wav",
	&"marker_reload_pour": "marker/marker_reload_pour.wav",
	&"marker_reload_done": "marker/marker_reload_done.wav",
	&"marker_gas_refill": "marker/marker_gas_refill.wav",
	# PBZ-147: movement and environment sounds (tools/audio/make_sfx.py; PlayerSounds, ArenaSounds,
	# game/surfaces/*.tres).
	&"move_jump": "movement/move_jump.wav",
	&"move_air_jump": "movement/move_air_jump.wav",
	&"move_slide_start": "movement/move_slide_start.wav",
	&"move_slide_loop": "movement/move_slide_loop.wav",
	&"move_land_concrete": "movement/move_land_concrete.wav",
	&"move_land_metal": "movement/move_land_metal.wav",
	&"move_land_ice": "movement/move_land_ice.wav",
	&"move_land_crumble": "movement/move_land_crumble.wav",
	&"move_land_heavy": "movement/move_land_heavy.wav",
	&"move_water_enter": "movement/move_water_enter.wav",
	&"move_water_exit": "movement/move_water_exit.wav",
	&"env_launch_pad": "environment/env_launch_pad.wav",
	&"env_portal_whoosh": "environment/env_portal_whoosh.wav",
	&"env_portal_hum": "environment/env_portal_hum.wav",
	&"env_wind_loop": "environment/env_wind_loop.wav",
	&"env_fan_loop": "environment/env_fan_loop.wav",
	&"env_platform_hum": "environment/env_platform_hum.wav",
	&"env_tile_crack": "environment/env_tile_crack.wav",
	&"env_tile_fall": "environment/env_tile_fall.wav",
	&"env_lava_loop": "environment/env_lava_loop.wav",
	# PBZ-145: phase music.
	&"cinematic_music": "music/cinematic.ogg",
	&"round_results_music": "music/round_results.ogg",
	&"shop_music": "music/shop_theme.ogg",
	&"victory_music": "music/victory.ogg",
	&"endless_music": "music/endless.ogg",
}
const MENU_MUSIC := "music/menu_theme.ogg"

const VARIED := {
	&"step_concrete": ["player/step_concrete_1.wav", "player/step_concrete_2.wav", "player/step_concrete_3.wav", "player/step_concrete_4.wav"],
	&"step_metal": ["player/step_metal_1.wav", "player/step_metal_2.wav", "player/step_metal_3.wav", "player/step_metal_4.wav"],
	# PBZ-147: dodges and the steps on ice and crumbling stone.
	&"move_dodge": ["movement/move_dodge_1.wav", "movement/move_dodge_2.wav", "movement/move_dodge_3.wav"],
	&"move_step_ice": ["movement/move_step_ice_1.wav", "movement/move_step_ice_2.wav", "movement/move_step_ice_3.wav", "movement/move_step_ice_4.wav"],
	&"move_step_crumble": ["movement/move_step_crumble_1.wav", "movement/move_step_crumble_2.wav", "movement/move_step_crumble_3.wav", "movement/move_step_crumble_4.wav"],
	# PBZ-146: marker shots, three variations per propellant.
	&"marker_fire_co2": ["marker/marker_fire_co2_1.wav", "marker/marker_fire_co2_2.wav", "marker/marker_fire_co2_3.wav"],
	&"marker_fire_air": ["marker/marker_fire_air_1.wav", "marker/marker_fire_air_2.wav", "marker/marker_fire_air_3.wav"],
}


func _initialize() -> void:
	var library := load("res://audio/audio_library.tres") as AudioLibrary
	for id: StringName in SINGLE:
		var stream := load("res://assets/audio/" + SINGLE[id]) as AudioStream
		if stream == null:
			push_error("Missing %s (run the generator and an import first)." % SINGLE[id])
			continue
		library.extra[id] = stream
	for id: StringName in VARIED:
		var randomizer := AudioStreamRandomizer.new()
		randomizer.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
		randomizer.random_pitch = 1.08
		randomizer.random_volume_offset_db = 1.5
		for file: String in VARIED[id]:
			randomizer.add_stream(-1, load("res://assets/audio/" + file) as AudioStream)
		var path := "res://audio/streams/%s.tres" % id
		ResourceSaver.save(randomizer, path)
		library.extra[id] = load(path)
	library.menu_music = load("res://assets/audio/" + MENU_MUSIC) as AudioStream
	if library.menu_music == null:
		push_error("Missing %s (run tools/audio/make_music.py and an import first)." % MENU_MUSIC)
	var err := ResourceSaver.save(library, "res://audio/audio_library.tres")
	print("Audio library updated (%d extra sounds), error %d." % [library.extra.size(), err])
	quit()
