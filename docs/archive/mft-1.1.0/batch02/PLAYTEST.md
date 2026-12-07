# Batch 02 — Human playtest checklist

Builds: round 1 `v0.0.2-batch02-playtest`, round 2 (corrections C01–C06) `v0.0.2-batch02-playtest2`, round 3 (final refinements R01–R04, final Batch 02 build) `v0.0.2-batch02-playtest3` → `MFT-v0.0.2-Batch02-Windows-r3.zip`. Version 0.0.2, network protocol 2: it cannot join Batch 01 builds.

**Batch 02 is completed and human-approved (2026-12-03).** The results of all three rounds are at the end.

Two PCs: **Desktop (D)** and **Laptop (L)**. Part A needs one PC (run it on both, the laptop for performance); Part B needs both. Record each item as PASS / FAIL / NOT RUN in the table at the end.

## Setup
1. On each PC download the ZIP from the release page (sign in to GitHub; the repository is private) and extract the **whole** folder into a new folder. Nothing else is needed (no Godot, EOS SDK, Visual C++ installer, credentials file or Epic account).
2. First launch: if SmartScreen says "Windows protected your PC" (unsigned exe), click *More info → Run anyway*. A new folder counts as a new program for Windows Firewall: if it asks whether MFT may use the network, allow it on private networks. **The prompt can open behind the game window** (check the taskbar after hosting or joining for the first time), and note on which PC it appeared.
3. If the window stays black on the laptop, start `MFT.exe --rendering-method gl_compatibility` from a terminal in that folder and note it.
4. Both PCs need internet access; same network not required.

## Diagnostics to collect when something fails
- Press **F3** and screenshot the overlay on **both** PCs (FPS, ping, provider, players, IDs).
- Log file: Win+R → `%APPDATA%\Godot\app_userdata\MFT\logs` → newest `godot*.log` (no credentials or chat text inside; it does contain lobby codes and IDs for diagnosis, so share it privately). Godot keeps only the last five logs: copy them right after a failure. Useful lines: `[sync]` (corrections, recoveries), `[interact] Refused …` (why the host refused an interaction), `[world]`, `[session]`, `[online]`, and for connections `[eos] Lobby member …`, `[eos] P2P connection request from …` (host: the joining PC's request arrived), `[eos] P2P connected with … (direct|relayed)`, `… interrupted`, `… closed (<reason>)`.
- Note the time, which PC was host, where on the map (the nearest sign) and the exact message shown.

## Part A — one PC (solo host)
| # | Steps | Expected |
| --- | --- | --- |
| A1 | Launch MFT. | *Main menu "Version 0.0.2 · network protocol 2"; status "Online (EOS) · Player ID …" within ~10 s.* |
| A2 | Host Game → Private → Create → Ready → Start Match. | *Loading, then the gray test map at the arena with the beach ball in the middle; menu music stops; a two-line controls hint bottom-left fades after ~20 s; small dot crosshair.* |
| A3 | Look straight down, then press **V** twice. | *Own hands, legs and feet visible, a full-body shadow on the floor. V switches to a third-person view of the whole character and back.* |
| A4 | Walk (WASD), sprint (Shift) until it stops, wait, crouch (hold Ctrl), jump (Space). | *Smooth movement; stamina bar appears while sprinting, empties after ~7 s, then walking only; refills after ~1 s rest. Crouch is slower and lower. No floating name above anyone.* |
| A5 | Read the start sign (look at it, **E**); close with E; open again and close with Escape. | *Prompt "[E] Read sign"; a panel with controls and the map overview; cursor appears; character does not move while reading; both keys close it without opening the escape menu.* |
| A6 | East movement course: walk onto the 0.3 m block, jump onto the 0.6 m block, climb to the 1.5 m block; stairs to the platform and down the slope; walk into the steep slope; go through the low tunnel crouched and try to stand up inside. | *0.3 m: walks up. 0.6 m: needs a jump. Stairs feel smooth (no sticking). Steep slope cannot be climbed. Tunnel: blocked standing, passable crouched, cannot stand up under the roof.* |
| A7 | Walk off the end of the east pier (striped edge). | *Falls, then returns to a spawn point with a notice "Returned to a spawn point"; no damage, no death screen.* |
| A8 | Beach ball: **E** pick up, look around, **left mouse** throw, pick up again, **G** drop, throw it onto the metal plate (south-west of the arena centre) and onto concrete. | *Both hands hold the ball; throw arcs naturally; hollow bounce sounds, a ringing one on metal; the ball rolls and stays where it stops (no reset).* |
| A9 | North: open and close the door with **E** from both sides; stand in the doorway and try to close it (third person helps). Use the switch beside it. | *Opens away from you; refuses to close on you; lamp above the door turns on/off with a click.* |
| A10 | West building: switch the two ceiling lamps (two switches beside the entrance) off and on; switch the spotlight on and look at the pillar's shadow; go through the back door into the dark room; toggle the flashlight with **F**. | *Both lamps off with the doors closed → hall completely dark; spotlight casts a clear pillar shadow; dark room is black; flashlight lights it with shadows, no shadow wedge from your own hand.* |
| A11 | Listen: walk on concrete vs the metal plate, sprint, crouch-walk, land a jump; go to the south sound area and walk from the emitter room (hum) to the room next door, the corridor and away. Then Escape → Settings: move Effects and Ambience. | *Footsteps differ by surface, quieter crouched; landing thud; door/switch/flashlight clicks. The hum gets quieter with distance (it still passes through walls — occlusion is Batch 03). Effects changes gameplay sounds, Ambience the hum; no doubled sounds.* |
| A12 | Throw the ball, press Escape while it rolls, wait, Resume. | *Cursor released, the ball keeps rolling (the world does not pause), Resume captures the mouse again; no stuck movement.* |
| A13 | **Laptop:** F3 → note FPS standing in the arena, in the lit hall, in the dark room with the flashlight, and looking across the whole map. | *Record the numbers (no target set yet; low-spec presets are Batch 05).* |

## Part B — desktop + laptop (EOS)
| # | Steps | Expected |
| --- | --- | --- |
| B1 | D: Host Game → Public → Create. L: Join Game (browser or code). Both Ready; D: Start Match. | *Both load the map and spawn at different spawn points facing the centre; each sees the other's full-body character (gray shades differ), no nameplate.* |
| B2 | L walks, sprints, crouches, jumps around D, close and far; then swap roles. | *Smooth movement and matching animations (legs, crouch, jump, landing) on the other PC; footsteps come from the other player's position. Ping on F3.* |
| B3 | L: third person and flashlight on; look up and down. D watches. | *D sees L's beam follow L's look direction.* |
| B4 | Both look at the ball and press **E** at the same moment. | *Only one gets it; the other sees it in the holder's hands; the loser's prompt disappears while it is held.* |
| B5 | Holder throws; both watch where it lands. | *Same trajectory and the same resting spot on both PCs. Known: the thrower sees a short pause (about ping + 0.1 s) before the ball leaves the hands.* |
| B6 | L opens the north door; D stands in the doorway; L tries to close it. D walks away; L closes it. | *D sees it open; it will not close on D; then it closes on both PCs.* |
| B7 | L toggles both lamp switches and the spotlight in the west building while D watches from inside. | *Same light state and shadows on both PCs, each change with one click sound.* |
| B8 | L walks off the pier. | *D sees L reappear at a spawn point; no sliding or duplicate character.* |
| B9 | L picks up the ball, then Escape → Leave Match. | *The ball drops where L was on D's screen; D can pick it up; L's character disappears.* |
| B10 | L: Join Game with D's lobby code while D's match is still running. Then D leaves, hosts again, and both start a new match. | *Join refused: "…already in progress. Joining a running match is not supported in this version." (late join is Batch 04). The new match starts normally with the ball back at the centre.* |

Optional (3–4 PCs): B1, B4 (three players at once), B5, and everyone walking together near the arena; note FPS and ping.

## Round 2 — focused retest (corrections C01–C06)
| # | PCs | Steps | Expected |
| --- | --- | --- | --- |
| R1 | one | East movement course: walk, then sprint, down the stairs from the platform (C01). Then walk off the platform's side. | *Smooth descent that follows each step: no bouncing, no landing sounds per step, no airborne pauses. Walking off a real edge still falls and lands.* |
| R2 | one, then both | West building (C02): with both doors closed, switch the north and south ceiling lamps on and off one at a time, then both off; flashlight (**F**) on and off; look around the hall and into the dark room. With two PCs: L turns its flashlight on in the dark hall, D watches. | *Both on: evenly lit hall. One on: that half lit. Both off, doors closed, no flashlight: completely black (only the HUD stays readable). Flashlight: only the beam lights the room. Dark room black without a flashlight. D sees L's beam in the dark.* |
| R3 | one | Third person (**V**, C03): turn the camera all around with the right shoulder against a wall, then the left; in a room corner (inside and outside corner); back and right shoulder to a closed door; crouched inside the low tunnel. | *The camera moves closer instead of showing the other side of a wall, door or ceiling, on both sides; in the open it returns to full distance.* |
| R4 | both | Private lobby by code (C04): L: Host Game → **Private** → Create. L: Copy Code, then get it to D (Show Code and read it out, or paste it into a message). D: Join Game → paste or type the code (masked; Show Code to check it) → Join by Code. Both F3. Then swap roles (D hosts private, L joins). | *D joins within a few seconds; both F3 overlays show "Transport link: direct" or "relayed". Same in the other direction.* **If it fails:** note the exact message, whether a Windows network prompt appeared (and on which PC), and copy both PCs' logs immediately (the host's log shows whether "P2P connection request from …" arrived). |
| R5 | both | Retries (C04): D joins L's private lobby with a wrong code, then with the right one. D leaves and joins again with the same code. L leaves, hosts a new private lobby without restarting the game, D joins with the new code. | *Wrong code: "That lobby no longer exists or the code is wrong." (no code shown). Every later join works without restarting either game.* |
| R6 | both | Browser refresh (C05): D opens Join Game and leaves it open without pressing Refresh. Then L hosts a **Public** lobby. Note the seconds until it appears on D. | *L's lobby appears on its own within about 15 s; the status line's "Updated" time changes every ~5 s.* |
| R7 | one | Code privacy (C06): host a lobby; read the chat line; press Show Code, Hide Code, Copy Code and paste into Notepad; F3; start the match, Escape; leave, host again. On the Join screen type a code. | *Code shown as "••••••" by default (lobby, Escape menu, F3 "•••••• (hidden)"); chat says "Private lobby created." (or Public) without the code; Show/Hide toggles it everywhere in that session; Copy pastes the real code while the screen stays masked and the confirmation contains no code; a new lobby starts hidden again; the Join field is masked while typing, its Show Code reveals it.* |
| R8 | both | Short public match: movement, ball throw, door, light switch. | *Still synchronized as in round 1 (regression check).* |

## Round 3 — final refinements R01–R04
Build `v0.0.2-batch02-playtest3`. Not required before the merge of PR #3; the owner ran it afterwards on desktop + laptop (results at the end).

| # | PCs | Steps | Expected |
| --- | --- | --- | --- |
| F1 | one | Crosshair (R01): in first and then third person (**V**), put the crosshair exactly on the centre of the beach ball, the hall light switches, a door and a sign, from close and from about 2 m. Then aim just above each. | *The prompt appears with the crosshair on the object's centre (no need to aim above it) and **E** acts on that object; just above the object, no prompt. Third person: the prompt names what the crosshair covers, never something hidden from the character.* |
| F2 | one | F3 privacy (R02): host a lobby, press Show Code, then F3; start the match, Escape → Show Code, F3. | *F3 always shows "•••••• (hidden; …)", even while the lobby or Escape menu shows the code. Copy Code still copies the real code.* |
| F3 | both | Flashlight glare (R03): in the dark hall, L turns the flashlight on and aims it at D's face from about 3 m, then 8 m; L aims slightly beside D; D looks away; L steps behind a wall or closes a door between them; L toggles the flashlight quickly. Then both aim at each other. | *D sees a bright lens and a soft glare that is stronger close up and when looked at directly, fades when the beam or D's view turns away, disappears behind walls and closed doors, rises and fades smoothly (no flashing, even with quick toggling) and never whites out the screen.* |
| F4 | one, then both | Daylight (R04): west hall, both ceiling lamps off, flashlight off, doors closed: look around. Open the entrance door from inside, look at the floor and walls; close it; open it halfway (interrupt by stepping back); stand in the doorway. With two PCs: one opens the door while the other watches from inside. | *Closed: completely dark, no light line around the door. Open: daylight enters through the doorway and lights part of the floor, ceiling and far wall; a person in the doorway casts a shadow inside. Closing restores complete darkness. Lamps and flashlights still work as before; both PCs see the same light. From outside, the closed door looks like the other doors.* |

## Known limits for this batch
- No voice chat, proximity voice or sound occlusion yet (Batch 03): sounds pass through walls and only fade with distance.
- No late join, reconnection or host migration (Batch 04): host loss returns everyone to the menu.
- Graphics/shadow quality, key rebinding and FOV menus are Batch 05.
- Several instances under one Windows account share one EOS identity; use two PCs (or a second Windows account).
- After a throw the thrower sees a short pause before the ball flies (no client prediction of thrown objects).
- Daylight through an open door is one shadowed light at the doorway, not global illumination: it does not bounce off the lit floor into the rest of the room.
- Flashlight glare is a screen effect drawn from the source's position; it is not a lens simulation and does not affect gameplay.
- The laptop's EOS sign-in intermittently timed out after about 15 s in round 3 and succeeded after retrying; cause unconfirmed, investigation planned in Batch 04 (networking.md "Intermittent sign-in timeouts").

## Results
| # | Result | Notes |
| --- | --- | --- |
Round 1 (build `v0.0.2-batch02-playtest`, 2026-12-03, desktop + laptop, owner report). Only explicitly confirmed items are PASS.

| # | Result | Notes |
| --- | --- | --- |
| A1 | PASS | Standalone build works on both PCs; names persist. Version text not explicitly confirmed |
| A2 | PASS | Matches hosted (public) on both PCs |
| A3 | PASS | Hands and legs acceptable; first/third-person switching on both PCs |
| A4 | PASS | Walk, sprint, jump, crouch; stamina depletion and regeneration |
| A5 | PASS | Readable signs work (close keys not separately confirmed) |
| A6 | FAIL (partial) | Stairs up and crouch tunnel PASS; **stair descent bounces step by step (C01)**; jump blocks and steep slope not confirmed |
| A7 | PASS | Out-of-bounds recovery works |
| A8 | PASS | Pickup, carry, drop, throw, bounce; ball impact on metal not confirmed |
| A9 | PASS | Door operation; refuses to close on a player; switch works |
| A10 | FAIL (partial) | Shadows and flashlights PASS; **room too visible with both lamps off (C02)** |
| A11 | PASS (partial) | Surface footsteps, crouch/walk/sprint loudness, distance attenuation PASS; Effects/Ambience sliders not confirmed; no occlusion (expected, Batch 03) |
| A12 | PASS | World keeps running behind the Escape menu |
| A13 | PASS | Desktop 144 FPS / ~50 ms; laptop 60 FPS / ~39 ms; acceptable |
| — | FAIL | **Third-person camera sees through a wall at some angles with the right shoulder against it (C03)** |
| B1 | PASS (public) | Both PCs host public matches and join each other's. **Private lobby by code failed: P2P connection not established, host timed out, retry did not help (C04).** **Public lobby appeared only after Refresh (C05)** |
| B2 | PASS | Movement synchronization |
| B3 | PASS (partial) | Flashlights work on both PCs; remote beam direction not explicitly confirmed |
| B4 | PASS | Simultaneous pickup twice: one owner each time |
| B5 | PASS (partial) | Throwing responsive; identical resting spot not explicitly confirmed |
| B6 | PASS | Door sync; refuses to close on the other player |
| B7 | PASS | Light switch sync, dynamic shadows |
| B8 | PASS (partial) | Recovery works; remote view not explicitly confirmed |
| B9 | PASS | Non-host leaving with the ball drops it |
| B10 | NOT RUN | Late-join refusal not reported |
| — | Noted | Lobby codes visible on screen and in chat (C06, streamer safety) |

Round 2 (build `v0.0.2-batch02-playtest2`, 2026-12-03, desktop + laptop, owner report). Only explicitly confirmed items are PASS.

| # | Result | Notes |
| --- | --- | --- |
| R1 | PASS | Walking and sprinting down stairs smooth; ascent, ramps, jump and landing fine. Walking off an edge not explicitly reported |
| R2 | PASS | Completely dark with both lamps off, partial with one, appropriate with both; shadows; flashlight; lighting synchronized. Remote beam in the dark and dark room not explicitly reported. **New: no outside light through an open door (final refinement R04)** |
| R3 | PASS | No clipping on either side, no view through closed doors, back to first person. Corners and tunnel not explicitly reported |
| R4 | PASS | Private lobby by code in both directions; ready, start, movement, interaction. Transport link line not reported |
| R5 | PASS | Wrong code → appropriate error; right code works without restart; additional lobbies work |
| R6 | PASS | Public lobby appeared without Refresh within about 15 s |
| R7 | FAIL (partial) | Hidden by default in the lobby, Join field masked, Copy Code copies the real code while hidden. **Code still visible in F3 (final refinement R02)**. Escape menu and Show/Hide not explicitly reported |
| R8 | PASS | Both PCs moved and interacted in matches |
| — | Noted | Interaction needs aiming slightly above the ball and light switches (R01); a flashlight aimed at the other player's view is not perceived as bright (R03) |

Round 3 (build `v0.0.2-batch02-playtest3`, 2026-12-03, desktop + laptop over real EOS, owner report, after the merge of PR #3). Only explicitly confirmed items are PASS. The owner approved all four refinements and accepted Batch 02.

| # | Result | Notes |
| --- | --- | --- |
| F1 | PASS | Crosshair interaction clearly better for the beach ball, doors, switches and signs, including third person. "Just above → no prompt" and the 2 m distance not explicitly reported |
| F2 | PASS | F3 no longer shows the lobby code; Show Code and Copy Code work. Hide Code and the Escape-menu display not reported separately |
| F3 | PASS | Glare works in real two-PC EOS play; both players' flashlights on at the same time. Distance, beam/view angle, wall/door blocking and fast toggling not reported individually |
| F4 | PASS | Outside light enters the dark room through the open doorway; closing restores complete darkness; dynamic shadows still work; lighting synchronized on both PCs. Half-open door, a player's shadow in the doorway and the outside view of the closed door not reported |
| — | PASS | Also confirmed: automatic lobby browser refresh; desktop hosts, laptop joins; ready-up and match transitions |
| — | Noted | Laptop EOS sign-in intermittently timed out after about 15 s and succeeded after several retries; multiplayer then worked. Cause unconfirmed; Batch 04 investigation |

Automated results for R01–R04 (before round 3): map probe crosshair checks, unit `test_lobby_code_privacy` and `test_flashlight_glare`, and luminance measurements (door closed 0.0 %, open 61.7 % visible) all PASS (STATUS.md).
