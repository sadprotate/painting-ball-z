# Feature documentation index (Painting Ball Z)

Actual implementation knowledge: what exists in this repository, how it works and how it was tested. Intended behaviour is in the root `GAME.md`; planned work in `ROADMAP.md`; run progress in `docs/run/STATUS.md`. Read only the categories relevant to the current task (CLAUDE.md §3). Most categories are inherited from MFT v1.1.0 and describe MFT behaviour that Painting Ball Z has not changed yet; each one names the roadmap tasks that will change it. MFT's original versions are archived in `docs/archive/mft-1.1.0/features/`.

| File | Purpose |
| --- | --- |
| [architecture.md](architecture.md) | Start here. Painting Ball Z status (inherited / needs adaptation / planned / to verify), how new systems integrate, module layout, responsibilities, maps and demonstration content to remove, product configuration (identity, app ID, data folder, version and protocol policy), instance profiles, Windows export |
| [networking.md](networking.md) | Painting Ball Z network summary, temporary shared EOS configuration and application isolation, no late join, voice removal plan, planned network extensions; inherited EOS integration (EOSG), credentials, initialization, identity, lobbies, P2P transport |
| [template_guide.md](template_guide.md) | How MFT is meant to be extended (extension points, configuration recipes); Painting Ball Z's own creation steps and their status |
| [player.md](player.md) | Player character scene, movement, rig/animation replacement, skin colours, nameplates, first-person body, cameras, flashlight, player state sync and validation, spawns, out-of-bounds recovery |
| [interactions.md](interactions.md) | Interaction system, networked entities, prop ownership and beach ball, doors, light switches/fixtures, interior darkness zones, surfaces, shadows, readable signs |
| [controls.md](controls.md) | Action registry, default keyboard/controller bindings, rebinding and conflicts, prompts, controllers, Hold/Toggle, input gating, sensitivity and inversion |
| [communication.md](communication.md) | Text chat (global, team and party channels), voice architecture (to be removed from the game by PBZ-009), microphone, voice routing, devices, recorder |
| [administration.md](administration.md) | Player Stats & Management (Tab), host global mute, kick and session exclusion, vote kick, restart match, return to lobby, end session |
| [groups.md](groups.md) | Parties, teams and player skin colours (configuration, rules, sync, recovery, lobby interface, queries for games) |
| [sessions.md](sessions.md) | Session states, host authority, join handshake, roster, ready/start, chat, ping, leave/failure handling |
| [recovery.md](recovery.md) | Recovery architecture, state registry and snapshots, late joining, reservations and reconnection, host transfer and migration, freeze, recovery UI and limits |
| [audio.md](audio.md) | Audio buses, volumes, audio manager, sound library, positional audio, movement sounds, gameplay noise, generated placeholder assets and replacement |
| [settings_ui.md](settings_ui.md) | Theme and components, screens and navigation, lobby, dialogs, escape menu, settings window and registry, identity and developer defaults, input rules, exit |
| [progression.md](progression.md) | Central balance configuration (BalanceConfig: values, stable ids, price formula, purchase check, safety envelope, validation, fingerprint); per-player builds (`Builds`: upgrade levels, sanitizing, replication, recovery); wallets, shared income and shop as M04 adds them |
| [generation.md](generation.md) | Static graybox development arena (layout, spawn slots, refill zones, feature metadata, arena probe, development scene override); seeds and generated arenas as M05 adds them |
| [movement.md](movement.md) | Painting Ball Z movement: balance-driven `MovementStats` (speeds, accelerations, gravity, jump), analog/diagonal input, host check limits; dodges, charges, sliding, bunny hopping, arena gravity and environment effects (ice, water, wind/fans, launch pads) as M02 adds them |
| [match.md](match.md) | Lobby match configuration (Team/FFA, shared income, rotation, 2–8 capacity, two-player start minimum and development-only solo start); match phases, rounds and cycles as M04 adds them |
| [combat.md](combat.md) | Combat: stickman hit volumes (proportions, head/body classification, swept analytic test, visible shape = hit volumes); ballistic flight (closed form, per-tier launch speed); networked projectile model (host authority, shot broadcast, lag-compensation history, bandwidth budget); projectile simulation (host flights against world and arena bounds, visible paintballs along the crosshair); hits, accuracy counters, attribution and scoring as M03 adds them |
| [equipment.md](equipment.md) | Equipment: the starting loadout and `Loadout` derived from upgrade levels (marker, hopper, feed, gas, propellant, barrel, reload; effective rate); automatic fire with host-validated cadence (trigger, shot stamps in host time, `ShotClock`, `Markers`); hopper and gas tank capacities and accounting (host authority, owner prediction and acknowledgements); reload with unlimited reserve; atomic accounting of concurrent fire, reload and refills (one accounting function, refill cut); spawn gas refill zone; CO2 vapour and compressed air; barrel launch speed and effective range |
| [testing_diagnostics.md](testing_diagnostics.md) | Diagnostics overlay (F3), development tools (F7–F9), logging, multi-instance testing, automated clients and test targets (PBZ-013), automated test commands and results, test map layout |

Painting Ball Z categories are added when their systems are implemented, not as empty placeholders (CLAUDE.md §3): `objectives.md`, `presentation.md`.

Inherited records in these files that cite MFT batches and tasks ("Batch 04 Task 39", "B06-E05") refer to `docs/archive/mft-1.1.0/`; they are history, not Painting Ball Z task IDs (`PBZ-NNN`).
