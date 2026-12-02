# Audio

## Buses
`default_bus_layout.tres` (loaded automatically by Godot): Master, Music, UI, Effects, Ambience, Voice — all send to Master. Gameplay sounds use Effects, environment emitters Ambience; Settings shows sliders for Master, Music, Interface, Effects and Ambience (`ui/settings_panel.gd` `SHOWN_BUSES`). Voice playback and microphone handling are Batch 03; nothing here pretends to provide them.

## Audio manager (`audio/audio_manager.gd`, autoload `Audio`)
- `get_volume(bus)`, `set_volume(bus, linear 0..1)`: applies `linear_to_db`, mutes at 0, persists to `Settings` `[audio] <bus>_volume` (per profile). Defaults in `DEFAULT_VOLUMES`.
- `play_ui(id)` (`click`, `select`, `confirm`, `back`, `notify`, `error`) on the UI bus; `play(id, bus)` for future library sounds. One player per sound id (polyphony 2); the same id never restarts within `MIN_REPEAT_MSEC` (60 ms), preventing duplicate playback.
- Automatic interface sounds: every `BaseButton` entering the tree gets "click" on press (override with meta `ui_sound` = `&"confirm"`, `&"back"`, `&"none"`; `UIKit.button(..., sound)` sets it) and "select" on mouse hover or keyboard focus (not on mouse-click focus).
- Music: `play_music(id = &"menu_music")` is a no-op if that id already plays, so navigating menus never restarts it; it loops by replaying on `finished` (works for any stream format). `stop_music(fade)` fades out; `App` stops music in ACTIVE matches and resumes it in menus.
- Other event sounds (App/screens): `error` on failures and invalid input, `notify` for chat from others and join/leave messages.

## Positional audio (Batch 02 Task 23)
- `Audio.play_at(id, position, volume_db = 0, pitch = 1, profile = &"effect")`: pooled `AudioStreamPlayer3D` one-shots (24 voices, free voice first, else round robin). Profiles (`Audio.SPATIAL_PROFILES`): `effect` (Effects, full volume within 4 m, silent beyond 40 m, distance low-pass 6 kHz), `footstep` (2.5 m / 28 m / 5 kHz), `quiet` (clicks: 1.5 m / 14 m), `ambience` (Ambience bus, 3 m / 30 m / 4 kHz). Inverse-distance attenuation. `Audio.apply_profile(player, profile)` applies one to any 3D player.
- Duplicate guard: the same id within 0.25 m plays once per 40 ms. The real rule is one trigger per sound (architecture.md decision 5): local actions play locally; host-confirmed changes play when the state arrives on each peer (doors, switches, pickups via `broadcast_entity` events); footsteps and landings are derived on every peer from each character's movement; prop impacts play on the host at detection and on clients when the impact counter changes, delayed by the interpolation delay.
- Listener: the local player's `AudioListener3D` on the head (`PlayerCharacter`), so first and third person hear from the same place (Batch 03 proximity voice will use it too).
- `SoundEmitter` (`game/audio/sound_emitter.gd`, extends `AudioStreamPlayer3D`): looping positional environment sound by library id (`emitter_hum`, Ambience profile); WAV streams are looped start-to-end automatically; local on every peer, no network state. Test map: `TestEmitter` in the sound area's emitter room (testing_diagnostics.md "Test map").
- Occlusion (walls, corners, doors) is Batch 03; `Door.get_obstruction()` is ready for it.

## Movement sounds (`game/player/player_sounds.gd`, `PlayerSounds`, Task 21)
Every character (local and remote) owns one. Footsteps: surface under the feet (ray 0.3 m up to 0.6 m down, world|prop) → `SurfaceDefinition.footstep_sound` at the feet, volume crouch −10 / walk −4 / sprint 0 dB + `footstep_volume_db`, footstep profile; jump: `jump` (quiet); landing (strength ≥ 0.1): `landing_sound`, −14..0 dB by strength.

## Gameplay noise (`game/noise/game_noise.gd`, autoload `GameNoise`, Task 24)
- Infrastructure for future listeners; MFT has no consumer and no AI. Host only (clients and menus emit nothing), during ACTIVE; independent of volume, mute and occlusion.
- `emit_noise(position, source_id, category, intensity, surface = &"", surface_multiplier = 1)` → signal `noise_emitted(event)` and `recent` (last 32). Event: `position`, `source_id` (user_id or object net_id), `category` (`footstep`, `landing`, `impact`, `interaction`), `intensity` (0..1 loudness × surface multiplier), `radius` (= intensity × `full_radius`), `time_ms` (host clock), `surface`. `audible_at(point, since_ms)` helper.
- `NoiseConfig` (`game/noise/default_noise_config.tres`, project setting `game/noise_config`): `full_radius` 24 m, `crouch_step` 0.2, `walk_step` 0.5, `sprint_step` 1.0, `landing` 0.8 (× 0.5..1 by landing strength), `impact_scale` 1.0 (× impact strength), `interaction` 0.35 (doors; switches × 0.3; pickups × 0.5). Surface `noise_multiplier`: concrete 1.0, metal 1.25.
- Sources: `PlayerSounds` (footsteps, landings of every player as the host sees them), `NetProp` impacts and pickups, `Door`, `LightSwitch`.

## Library and replacement (`audio/audio_library.gd` → `audio/audio_library.tres`)
`AudioLibrary` resource with `ui_click`, `ui_select`, `ui_confirm`, `ui_back`, `ui_notify`, `ui_error`, `menu_music`, plus `extra: Dictionary[StringName, AudioStream]` for future sounds. **To replace a sound:** overwrite the file at the same path, or open `audio_library.tres` in the inspector and assign any AudioStream (WAV/OGG/MP3). Folders: `assets/audio/{music,ui,player,interactions,environment}/`. Gameplay ids live in `extra` (registered by `tools/build_audio_library.gd`): `step_concrete`, `step_metal` (`AudioStreamRandomizer`s in `audio/streams/`, 4 variations each, random pitch ×1.08, ±1.5 dB, no immediate repeats), `land_concrete`, `land_metal`, `jump`, `ball_pickup`, `ball_throw`, `ball_drop`, `ball_impact_concrete`, `ball_impact_metal`, `impact_concrete`, `impact_metal`, `door_open`, `door_close`, `switch_click`, `flashlight_click`, `emitter_hum`. Surfaces reference their sounds by id (interactions.md "Surfaces").

## Generated assets
`python tools/generate_audio.py` (standard library only, deterministic) writes `assets/audio/ui/{click,select,confirm,back,notify,error}.wav` (22.05 kHz), `assets/audio/music/menu_loop.wav` (16 s seamless loop of four soft sine-pad chords, 16 kHz, ~0.5 MB) and, since Batch 02, synthesized 22.05 kHz gameplay sounds: footsteps (filtered noise heel/toe + low thump for concrete; noise + decaying metallic partials for metal, 4 variations each), landings, jump whoosh, ball pickup/throw/drop, hollow ball bounces (concrete, metal ring), generic impacts, door creak/latch, switch and flashlight clicks, and a 4 s seamless 60 Hz machine hum. All original, no downloaded audio. After generating: `godot --headless --path . --import`, then `godot --headless --path . -s res://tools/build_audio_library.gd -- --provider=none`.

## Tests
- `tests/probes/settings_probe.tscn -- --profile=dev6 --set` then `--check`: Music 0.30 (−10.46 dB), UI muted, sanitized name persisted, 6 buses → PASS (Batch 01).
- Generator determinism: two runs give identical `click.wav` SHA-256 → PASS.
- Batch 02 unit: `test_sound_library` (every surface and object sound id resolves, footsteps randomized, emitter loops on Ambience), `test_gameplay_noise` (20/50/100/80 %, host-only, event fields, radius, `audible_at`). ENet pairs: host receives the client's footstep noise at 50 % while walking; impacts on both peers (interactions.md). PASS.
- Headless runs may print "ObjectDB instances leaked / resources still in use" for audio playbacks at exit: the dummy audio driver never mixes, so stopped playbacks are not released. Windowed runs (input gate probe) report none; `App.quit_app()` stops all audio before quitting.
- Audible check (music, click/hover sounds, footsteps on both surfaces, landings, ball, door, switch, flashlight, emitter attenuation, no doubled playback): HUMAN TEST REQUIRED.
