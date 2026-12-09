extends SceneTree
## Registers the generated gameplay sounds in audio/audio_library.tres (AudioLibrary.extra) and
## builds AudioStreamRandomizer resources for sounds with variations (audio/streams/<id>.tres).
## Run after `python tools/generate_audio.py` (template sounds), `python tools/audio/make_sfx.py`
## (game sounds, PBZ-146 on), `python tools/audio/make_announcer.py` (announcer, PBZ-149),
## `python tools/audio/make_music.py` (music, PBZ-144) and an import:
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
	# PBZ-057: hit feedback (HitFeedbackView); PBZ-148: final sounds (tools/audio/make_sfx.py, group
	# "feedback"), plus the victim's own stingers (ImpactEffects).
	&"death_self": "feedback/death_self.wav",
	&"ringout_self": "feedback/ringout_self.wav",
	# PBZ-148: impacts, eliminations, removals and loot in the world (group "impact"; ImpactEffects,
	# ArenaSounds' stash hint).
	&"elim_pop": "impact/elim_pop.wav",
	&"ringout_star": "impact/ringout_star.wav",
	&"lava_sizzle": "impact/lava_sizzle.wav",
	&"removal_burst": "impact/removal_burst.wav",
	&"loot_coins": "impact/loot_coins.wav",
	&"loot_chest": "impact/loot_chest.wav",
	&"loot_treasure": "impact/loot_treasure.wav",
	&"loot_stash_hint": "impact/loot_stash_hint.wav",
	&"hit_body": "feedback/hit_body.wav",
	&"hit_head": "feedback/hit_head.wav",
	&"hit_kill": "feedback/hit_kill.wav",
	&"hit_ringout": "feedback/hit_ringout.wav",
	&"hit_removal": "feedback/hit_removal.wav",
	# PBZ-058, PBZ-149: aura transformations (tools/audio/make_sfx.py, group "aura").
	&"aura_up": "aura/aura_up.wav",
	&"aura_major": "aura/aura_major.wav",
	&"aura_transform": "aura/aura_transform.wav",
	# PBZ-149: the shop's purchase (Audio.play_ui), the countdown and the round end (group "ui", "match").
	&"ui_purchase": "ui/purchase.wav",
	&"countdown_tick": "match/countdown_tick.wav",
	&"countdown_go": "match/countdown_go.wav",
	&"round_end": "match/round_end.wav",
	# PBZ-149: the respawn countdown, the return under protection and the shield's end (RespawnCues, player.gd).
	&"respawn_tick": "match/respawn_tick.wav",
	&"respawn_go": "match/respawn_go.wav",
	&"shield_pop": "match/shield_pop.wav",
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
	&"move_land_grass": "movement/move_land_grass.wav",  # PBZ-164
	&"move_land_snow": "movement/move_land_snow.wav",  # PBZ-164
	&"move_land_alien": "movement/move_land_alien.wav",  # PBZ-164
	&"move_land_cloud": "movement/move_land_cloud.wav",  # PBZ-164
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
## PBZ-149: the announcer's lines (tools/audio/make_announcer.py): id `call_<name>` from
## announcer/call_<name>.wav; the kill's three takes are `call_kill` in VARIED.
const ANNOUNCER: Array[String] = ["headshot", "double_headshot", "double_hit", "triple_hit", "headshot_kill", "double_kill",
	"triple_kill", "ring_out", "shutdown", "revenge", "removal", "double_removal", "triple_removal", "impressive", "fantastic",
	"majestic", "unstoppable", "super_strong_man", "super_strong_man_3", "super_god_man", "count_3", "count_2", "count_1", "go",
	"round_1", "round_2", "round_3", "round_4", "round_5", "round_6", "round_7", "round_8", "round_9", "round_next",
	"final_round", "endless", "round_over", "upgrade_time", "victory", "good_game"]
## Varied ids played as recorded: no random pitch or level (voices).
const STEADY: Array[StringName] = [&"call_kill"]

const VARIED := {
	&"step_concrete": ["player/step_concrete_1.wav", "player/step_concrete_2.wav", "player/step_concrete_3.wav", "player/step_concrete_4.wav"],
	&"step_metal": ["player/step_metal_1.wav", "player/step_metal_2.wav", "player/step_metal_3.wav", "player/step_metal_4.wav"],
	# PBZ-148: paintballs bursting on scenery, characters and masks.
	&"paint_splat": ["impact/paint_splat_1.wav", "impact/paint_splat_2.wav", "impact/paint_splat_3.wav"],
	&"paint_hit": ["impact/paint_hit_1.wav", "impact/paint_hit_2.wav", "impact/paint_hit_3.wav"],
	&"paint_headshot": ["impact/paint_headshot_1.wav", "impact/paint_headshot_2.wav"],
	# PBZ-147: dodges and the steps on ice and crumbling stone.
	&"move_dodge": ["movement/move_dodge_1.wav", "movement/move_dodge_2.wav", "movement/move_dodge_3.wav"],
	&"move_step_ice": ["movement/move_step_ice_1.wav", "movement/move_step_ice_2.wav", "movement/move_step_ice_3.wav", "movement/move_step_ice_4.wav"],
	&"move_step_crumble": ["movement/move_step_crumble_1.wav", "movement/move_step_crumble_2.wav", "movement/move_step_crumble_3.wav", "movement/move_step_crumble_4.wav"],
	# PBZ-164: the steps on every other surface of a generated arena.
	&"move_step_stone": ["movement/move_step_stone_1.wav", "movement/move_step_stone_2.wav", "movement/move_step_stone_3.wav", "movement/move_step_stone_4.wav"],
	&"move_step_rock": ["movement/move_step_rock_1.wav", "movement/move_step_rock_2.wav", "movement/move_step_rock_3.wav", "movement/move_step_rock_4.wav"],
	&"move_step_grass": ["movement/move_step_grass_1.wav", "movement/move_step_grass_2.wav", "movement/move_step_grass_3.wav", "movement/move_step_grass_4.wav"],
	&"move_step_snow": ["movement/move_step_snow_1.wav", "movement/move_step_snow_2.wav", "movement/move_step_snow_3.wav", "movement/move_step_snow_4.wav"],
	&"move_step_alien": ["movement/move_step_alien_1.wav", "movement/move_step_alien_2.wav", "movement/move_step_alien_3.wav", "movement/move_step_alien_4.wav"],
	&"move_step_cloud": ["movement/move_step_cloud_1.wav", "movement/move_step_cloud_2.wav", "movement/move_step_cloud_3.wav", "movement/move_step_cloud_4.wav"],
	&"move_step_metal": ["movement/move_step_metal_1.wav", "movement/move_step_metal_2.wav", "movement/move_step_metal_3.wav", "movement/move_step_metal_4.wav"],
	# PBZ-146: marker shots, three variations per propellant.
	&"marker_fire_co2": ["marker/marker_fire_co2_1.wav", "marker/marker_fire_co2_2.wav", "marker/marker_fire_co2_3.wav"],
	&"marker_fire_air": ["marker/marker_fire_air_1.wav", "marker/marker_fire_air_2.wav", "marker/marker_fire_air_3.wav"],
	# PBZ-149: the announcer's kill call, three takes ("Splat!", "Painted!", "Eliminated!").
	&"call_kill": ["announcer/call_kill_1.wav", "announcer/call_kill_2.wav", "announcer/call_kill_3.wav"],
}


func _initialize() -> void:
	var library := load("res://audio/audio_library.tres") as AudioLibrary
	for id: StringName in SINGLE:
		var stream := load("res://assets/audio/" + SINGLE[id]) as AudioStream
		if stream == null:
			push_error("Missing %s (run the generator and an import first)." % SINGLE[id])
			continue
		library.extra[id] = stream
	for line: String in ANNOUNCER:
		var voice := load("res://assets/audio/announcer/call_%s.wav" % line) as AudioStream
		if voice == null:
			push_error("Missing announcer/call_%s.wav (run tools/audio/make_announcer.py and an import first)." % line)
			continue
		library.extra[StringName("call_" + line)] = voice
	for id: StringName in VARIED:
		var randomizer := AudioStreamRandomizer.new()
		randomizer.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
		randomizer.random_pitch = 1.0 if id in STEADY else 1.08
		randomizer.random_volume_offset_db = 0.0 if id in STEADY else 1.5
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
