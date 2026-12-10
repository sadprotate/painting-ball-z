# Painting Ball Z — Run 01 human playtest checklist

**Build:** Painting Ball Z 0.0.1, private prerelease "Painting Ball Z — v0.0.1 Multiplayer Playtest": tag `PBZ-v0.0.1-run01-playtest`, package `PBZ-v0.0.1-Run01-Windows.zip`. The exact commit and SHA-256 are in `docs/run/STATUS.md` ("Delivery") and in the release notes.
**Purpose:** what only people can judge or reach: real EOS with two or more PCs, the feel of movement and aiming, balance, visuals, sound, controllers, performance on real hardware. Automated evidence is in `docs/run/STATUS.md`.

**What the automated run could not do:**
- Every automated run was headless on one PC, over the development-only local transport (ENet). That proves the game logic, not real EOS between PCs.
- No GPU frame was rendered and no sound was heard.
- Controllers were tested with simulated input only.

**Automated evidence at a glance** (details per task in `docs/run/STATUS.md`):
- Final regression (PBZ-165 to PBZ-169): 106 ENet entries and four real-EOS single-identity probes (sign-in, lobbies, peer-to-peer, lobby browser), each PASS on its last run; unit suite 223/223; 610 interface layouts without a fault.
- Eight players at the maximum fire rate on one PC: 2008 shots, each with exactly one result; the host kept 60 physics ticks per second. With another game using half the CPU the same test failed, so one PC cannot stand in for eight.
- Defects the final regression found and fixed: an occasional legitimate full-rate shot refused on a jittery connection; lobby music in the middle of a match after a client's recovery reload.

**Owner's initial validation (2026-12-10, exported build, owner's desktop):** PASS as reported by the owner for:
- the launch;
- the first visual presentation;
- working settings;
- settings persisting after closing and reopening;
- the game working on a first inspection.

That covers 1.1 and 1.2 as far as reported (controller navigation and each graphics preset were not reported). The owner accepted the build as the first playable baseline. Everything else below is still open, above all stages 2 to 4: real multiplayer.

## Setup

1. **Install:**
   - Unzip the whole package into a folder outside OneDrive, for example `C:\Games\PBZ`, and run `PBZ.exe`. Keep the folder together: the DLLs beside the executable are needed.
   - Not on a OneDrive-synced Desktop or Documents folder: on the development PC every program started from OneDrive made a Windows process (`RuntimeBroker.exe`) grow until the PC ran out of memory. For this build, measured: about 1 MB a second (3.5 GB an hour) started from OneDrive, none from another folder. This is a Windows/OneDrive behaviour, not the game.
   - Windows may warn about an unsigned program: choose More info → Run anyway.
   - When you host or join, Windows Defender Firewall may ask whether `PBZ.exe` may communicate: allow it on private networks; otherwise direct connections between PCs may have to go through Epic's relays or fail.
2. **Data and logs:** `%APPDATA%\Sad Dev\PBZ\` holds:
   - `settings.cfg`;
   - the seed library;
   - `logs\godot.log` (the latest run) and older logs beside it.

   After a problem, send the log of that run. Logs contain no chat text and no credentials.
3. **Developer tools (stage 1 only):**
   - Start them from PowerShell in the game folder: `.\PBZ.exe -- --dev-tools`. This adds F4 (inspection) and F5 (developer menu).
   - To play alone, add `--solo-start`, or tick "Solo start (developer)" in the lobby.
   - Developer actions are announced to everyone, so keep them out of competitive sessions.
4. **Display trouble:** `.\PBZ.exe --windowed` starts in a window, whatever the saved settings say.
5. **Report each finding with:**
   - the build tag;
   - the machine (CPU, GPU, RAM, monitor resolution and refresh rate) and the input device;
   - the player count, mode (teams or free-for-all) and arena seed (shown on the overview card; Copy Seed after the round);
   - the steps, what was expected and what happened;
   - the F3 lines;
   - the time it happened, and the log.

   F3 lines to copy:
   - **Overview page:** `Performance` and `Rendering`.
   - **Systems page:** `Display` and `Graphics`.

**Default controls** (all rebindable in Settings):

| Action | Keyboard / mouse | Controller |
| --- | --- | --- |
| Move | W A S D | Left stick |
| Look | Mouse | Right stick |
| Jump | Space | A |
| Dodge | Shift | LB |
| Crouch / slide | Left Ctrl | B |
| Fire (hold) | Left mouse | RT |
| Reload | R | Y |
| Chat | Enter | D-pad Left |
| Scoreboard and players | Tab | View |
| Diagnostics pages | F3 | D-pad Down |
| Menu | Escape | Menu |

## Stage 1 — one desktop PC

| # | Do | Expect |
| --- | --- | --- |
| 1.1 | Launch. Watch the main menu for a minute; move through it with mouse, keyboard and a controller | Boot splash, logo, moving islands with stickmen trading paint, menu music. Buttons Host Game, Join Game, Settings, Seed Library, Exit Game. Focus always visible; nothing overlaps at your resolution |
| 1.2 | Settings: display mode and resolution (confirm within 15 s), each graphics preset Low → Ultra, render scale, volumes, mouse sensitivity and inversion, crouch hold/toggle; rebind a key and a controller button; quit and relaunch | Every change applies; a display change you don't confirm reverts; everything persists after relaunch; no voice or microphone options |
| 1.3 | Host Game → lobby → Solo start (with `--dev-tools`) → Start | Loading screen with your state; 20 s overview circling the arena with its name, facts and seed (Copy/Save Seed); 3-2-1-GO |
| 1.4 | Movement: walk, jump and air-jump, dodge (watch the charge pips refill), crouch while running to slide, bunny hop, steer in the air, fall from high up | Snappy arcade movement; charges and cooldowns as shown in the HUD; slides keep speed; no fall damage. **Feel: your judgement** |
| 1.5 | Arena features over several arenas (F5 → next arena seed or replay a round): launch pads, wind and fans, ice, water, moving platforms, collapsing bridges, portals, lava, the void | Pads land you on solid ground; platforms carry you; bridges crack then fall and come back; portals keep your momentum; lava and void kill, then 3 s respawn at your spawn with 3 s protection that ends when you fire |
| 1.6 | Marker: hold fire at near and far targets, reload (R) while firing, empty the gas, walk back to your spawn | Visible arcing paintballs, no spread; the pod pour hides part of the view while reloading; firing continues during reload; gas refills instantly at your own spawn; CO2 shows vapour, compressed air does not |
| 1.7 | F5 → test money and upgrades, then the shop between rounds (end the phase from F5): buy marker, hopper, tank, barrel, propellant and stat levels | Prices, previews and compatibility notes make sense; the first-person and world models change with the tier; nothing can be sold back |
| 1.8 | F5 → aura forcing through every stage; hitbox and shot-path overlay | The first-person edge effect grows with the tier; announcements for big tiers; the overlay matches where balls hit |
| 1.9 | Seed library (main menu and lobby): save, rename, favourite, copy, import a copied seed, build a rotation | Entries persist; an imported seed reproduces its arena; a mismatched seed says it is a new generation |
| 1.10 | Sound: walk on every biome (grass, snow, rock, alien, cloud), stone buildings and metal pads; shots, hits, eliminations, announcer, music in each phase; Mute When Unfocused | Each surface sounds different; nothing painfully loud or clipped; music changes with the phase. **Quality: your judgement** |
| 1.11 | Performance: in a busy moment (portals, auras, paint), read F3 Overview at 1920 × 1080 for Low, Medium, High | Record the frame times per preset. Target: 60 FPS at 1920 × 1080; never measured on a GPU by this run |

## Stage 2 — desktop and laptop, real EOS, same build

Copy the same ZIP to both PCs. Each PC signs in to EOS by itself; no credentials are typed.

| # | Do | Expect |
| --- | --- | --- |
| 2.1 | Desktop: Host Game (private) and share the code; laptop: Join Game with the code. Change teams and colours, chat, ready, start | Joining works; the code is masked until revealed; names, team colours and nameplates are right on both PCs; chat is text only |
| 2.2 | Duel: misses, five body hits, three headshots, a body hit between headshots, a friendly push (team mode), knock each other off the edge | The counter under the crosshair matches; five hits or three headshots eliminate once; a miss resets; friends push but never eliminate; ring-outs credit the last enemy who hit; knockback looks the same on both PCs |
| 2.3 | Rounds with hills and loot; shared income on and off; switch teams mid-round; shop and Ready | Contested hills stop scoring; loot pays once; wallets add up on both PCs; the shop ends when both are ready or at 90 s |
| 2.4 | During combat, end the laptop's `PBZ.exe` in Task Manager, start it again and press Rejoin within 3 minutes | The desktop shows "lost connection. Their place is kept for 3 minutes."; the laptop returns to the same match with its money, upgrades and score |
| 2.5 | During combat, end the desktop's (host's) `PBZ.exe` | The laptop becomes host after a short freeze; the clock and arena continue; the desktop can rejoin |
| 2.6 | Freeze the host instead of closing it: on the desktop, open Resource Monitor (`resmon`), CPU tab, right-click `PBZ.exe` → Suspend Process; after about 20 s (the clients wait 12 s) → Resume Process | The laptop takes over as host. When the desktop wakes, it may show its own outdated round end for under a second before following the new host; money, scores and the round must match the laptop's |
| 2.7 | F3 Network page on both PCs during play | Ping and packet loss shown; write them down for the report |

## Stage 3 — friends (after stage 2 passes; owner's decision)

| # | Do | Expect / collect |
| --- | --- | --- |
| 3.1 | 3–8 players, a full ten-map cycle in teams and in free-for-all | Three-minute rounds, overview and shop between them; the cycle winner is the most map wins; final results with awards |
| 3.2 | At the final results: Next Cycle, then later Endless Arena (random and saved seed), then Back to Lobby | Builds and money kept for the next cycle; endless: no timer, no earning, no shop; the earlier results unchanged; the lobby starts fresh |
| 3.3 | Ask everyone afterwards | Fun, fairness, movement mastery, automatic-fire difficulty, readability (players, auras, HUD), sound comfort, which builds people chose. Tuning ideas go to the owner: `docs/features/progression.md` "Balance evidence and tuning" lists the knobs |

## Stage 4 — coverage

- **Group sizes:** 2, 4 and 8 players.
- **Hardware:** a laptop starting at Low with render scale 0.75 and FPS limit 60, then raised one setting at a time.
- **Arenas:** portal-heavy, low and high gravity, huge and vertical seeds.
- **Recording:** note every combination you could not try.

## Known limitations of this build

- **EOS:**
  - Real EOS with two identities has not been tested.
  - Painting Ball Z shares MFT's EOS product (owner decision). One Windows user is one EOS identity, so two players need two PCs or two Windows accounts.
- **Performance:** GPU frame times and laptop performance are unmeasured.
- **Original assets, quality unproven:** music, sound effects and the announcer (a Windows built-in voice, processed) are generated by this project; nobody has judged them yet (the owner's first check covered the visuals and the settings).
- **Recovery:** every reconnection and host-migration result comes from the local transport. A host that freezes for many seconds may briefly show its own outdated round end before it learns of the new host (about a second over the local transport; unmeasured on EOS).
- **Load:** eight players were only simulated as eight processes on one PC.
- **Owner questions:** the main menu's Seed Library button; whether to list every earlier cycle's winner (`docs/run/STATUS.md`).
