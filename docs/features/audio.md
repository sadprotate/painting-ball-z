# Audio

## Buses
`default_bus_layout.tres` (loaded automatically by Godot): Master, Music, UI, Effects, Ambience, Voice — all send to Master. Effects/Ambience/Voice exist for Batches 02–03 but carry no sound yet, so Settings shows sliders only for Master, Music and UI (`ui/settings_panel.gd` `SHOWN_BUSES`). Voice playback and microphone handling are Batch 03; nothing here pretends to provide them.

## Audio manager (`audio/audio_manager.gd`, autoload `Audio`)
- `get_volume(bus)`, `set_volume(bus, linear 0..1)`: applies `linear_to_db`, mutes at 0, persists to `Settings` `[audio] <bus>_volume` (per profile). Defaults in `DEFAULT_VOLUMES`.
- `play_ui(id)` (`click`, `select`, `confirm`, `back`, `notify`, `error`) on the UI bus; `play(id, bus)` for future library sounds. One player per sound id (polyphony 2); the same id never restarts within `MIN_REPEAT_MSEC` (60 ms), preventing duplicate playback.
- Automatic interface sounds: every `BaseButton` entering the tree gets "click" on press (override with meta `ui_sound` = `&"confirm"`, `&"back"`, `&"none"`; `UIKit.button(..., sound)` sets it) and "select" on mouse hover or keyboard focus (not on mouse-click focus).
- Music: `play_music(id = &"menu_music")` is a no-op if that id already plays, so navigating menus never restarts it; it loops by replaying on `finished` (works for any stream format). `stop_music(fade)` fades out; `App` stops music in ACTIVE matches and resumes it in menus.
- Other event sounds (App/screens): `error` on failures and invalid input, `notify` for chat from others and join/leave messages.

## Library and replacement (`audio/audio_library.gd` → `audio/audio_library.tres`)
`AudioLibrary` resource with `ui_click`, `ui_select`, `ui_confirm`, `ui_back`, `ui_notify`, `ui_error`, `menu_music`, plus `extra: Dictionary[StringName, AudioStream]` for future sounds. **To replace a sound:** overwrite the file at the same path, or open `audio_library.tres` in the inspector and assign any AudioStream (WAV/OGG/MP3). Folders: `assets/audio/{music,ui,player,interactions,environment}/` (player/interactions/environment are empty until Batch 02–03).

## Generated assets
`python tools/generate_audio.py` (standard library only, deterministic) writes `assets/audio/ui/{click,select,confirm,back,notify,error}.wav` (22.05 kHz) and `assets/audio/music/menu_loop.wav` (16 s seamless loop of four soft sine-pad chords, 16 kHz, ~0.5 MB). All original, no downloaded audio.

## Tests
- `tests/probes/settings_probe.tscn -- --profile=dev6 --set` then `--check`: Music 0.30 (−10.46 dB), UI muted, sanitized name persisted, 6 buses → PASS (Batch 01).
- Generator determinism: two runs give identical `click.wav` SHA-256 → PASS.
- Audible check (music, click/hover sounds, no doubled playback): HUMAN TEST REQUIRED.
