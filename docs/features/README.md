# Feature documentation index

Read only the categories relevant to the current task (CLAUDE.md §3).

| File | Purpose |
| --- | --- |
| [architecture.md](architecture.md) | Module layout, autoloads, product configuration (name/version), instance profiles, local settings |
| [player.md](player.md) | Player character scene, movement, stamina, rig/animation replacement, first-person body, cameras, flashlight, player state sync and validation, spawns, out-of-bounds recovery |
| [interactions.md](interactions.md) | Interaction system, networked entities, prop ownership and beach ball, doors, light switches/fixtures, interior darkness zones, surfaces, shadows, readable signs |
| [controls.md](controls.md) | Input actions, input gating for menus/text, look sensitivity and inversion |
| [networking.md](networking.md) | EOS integration (EOSG), credentials, initialization, authentication/identity, provider abstraction, P2P transport |
| [communication.md](communication.md) | Text chat, voice architecture (EOS RTC manual audio), microphone, transmission modes, lobby/proximity voice, speaking intensity, remote voice routing, devices, recorder |
| [administration.md](administration.md) | Player Stats & Management (Tab), per-player volume/mute UI, host global mute, kick and session exclusion, vote kick, restart match, return to lobby, end session |
| [sessions.md](sessions.md) | Session states, host authority, join handshake, roster, ready/start, chat, ping, leave/failure handling |
| [recovery.md](recovery.md) | Batch 04: recovery architecture, state registry and snapshots, late joining, reservations and reconnection, host transfer and migration, freeze, recovery UI and limits |
| [audio.md](audio.md) | Audio buses, volumes, audio manager, sound library, positional audio, movement sounds, gameplay noise, generated placeholder assets and replacement |
| [settings_ui.md](settings_ui.md) | Theme, screens and navigation, dialogs, escape menu, settings panel, input rules, exit |
| [testing_diagnostics.md](testing_diagnostics.md) | Diagnostics overlay, logging, multi-instance testing, automated test commands and results, test map layout |
