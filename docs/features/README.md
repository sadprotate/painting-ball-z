# Feature documentation index

Read only the categories relevant to the current task (CLAUDE.md §3).

| File | Purpose |
| --- | --- |
| [template_guide.md](template_guide.md) | Start here for a new game: getting MFT 1.1.0 (tag `v1.1.0`), quick start, what to keep, how to extend each system, group configuration recipes, MFT versions and maintenance |
| [architecture.md](architecture.md) | Module layout and asset locations, responsibilities, maps and demonstration content, product configuration (identity, app ID, data folder, versioning), template maintenance principles, instance profiles, Windows export |
| [player.md](player.md) | Player character scene, movement, stamina, rig/animation replacement, skin colours on the model, nameplates (v1.1.0), first-person body, cameras, flashlight, player state sync and validation, spawns, out-of-bounds recovery |
| [interactions.md](interactions.md) | Interaction system, networked entities, prop ownership and beach ball, doors, light switches/fixtures, interior darkness zones, surfaces, shadows, readable signs |
| [controls.md](controls.md) | Action registry, default keyboard/controller bindings, rebinding and conflicts, prompts, controllers (analog, deadzones, hot-plug), Hold/Toggle, input gating, sensitivity and inversion |
| [networking.md](networking.md) | EOS integration (EOSG), credentials, configuring another game's EOS project, initialization, authentication/identity, provider abstraction, P2P transport |
| [communication.md](communication.md) | Text chat (global, team and party channels since v1.1.0), voice architecture (EOS RTC manual audio), microphone, transmission modes, lobby/proximity voice, speaking intensity, remote voice routing, devices, recorder |
| [administration.md](administration.md) | Player Stats & Management (Tab), per-player volume/mute UI, host global mute, kick and session exclusion, vote kick, restart match, return to lobby, end session |
| [groups.md](groups.md) | v1.1.0: parties, teams and player skin colours (configuration, rules, sync, recovery, lobby interface, queries for games) |
| [sessions.md](sessions.md) | Session states, host authority, join handshake, roster, ready/start, chat, ping, leave/failure handling |
| [recovery.md](recovery.md) | Batch 04: recovery architecture, state registry and snapshots, late joining, reservations and reconnection, host transfer and migration, freeze, recovery UI and limits |
| [audio.md](audio.md) | Audio buses, volumes, audio manager, sound library, positional audio, movement sounds, gameplay noise, generated placeholder assets and replacement |
| [settings_ui.md](settings_ui.md) | Theme and components, screens and navigation, lobby, dialogs, escape menu, settings window and registry (categories, video and resolutions, graphics), identity and developer defaults, input rules, exit |
| [testing_diagnostics.md](testing_diagnostics.md) | Diagnostics overlay, logging, multi-instance testing, automated test commands and results, test map layout |
