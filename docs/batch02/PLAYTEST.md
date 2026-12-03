# Batch 02 — Human playtest checklist

Build: GitHub prerelease `v0.0.2-batch02-playtest` → `MFT-v0.0.2-Batch02-Windows.zip`. Version 0.0.2, network protocol 2: it cannot join Batch 01 builds (expected), so both PCs need this ZIP.

Two PCs: **Desktop (D)** and **Laptop (L)**. Part A needs one PC (run it on both, the laptop for performance); Part B needs both. Record each item as PASS / FAIL / NOT RUN in the table at the end.

## Setup
1. On each PC download the ZIP from the release page (sign in to GitHub; the repository is private) and extract the **whole** folder into a new folder. Nothing else is needed (no Godot, EOS SDK, Visual C++ installer, credentials file or Epic account).
2. First launch: if SmartScreen says "Windows protected your PC" (unsigned exe), click *More info → Run anyway*. Allow firewall access on private networks if asked.
3. If the window stays black on the laptop, start `MFT.exe --rendering-method gl_compatibility` from a terminal in that folder and note it.
4. Both PCs need internet access; same network not required.

## Diagnostics to collect when something fails
- Press **F3** and screenshot the overlay on **both** PCs (FPS, ping, provider, players, IDs).
- Log file: Win+R → `%APPDATA%\Godot\app_userdata\MFT\logs` → newest `godot*.log` (no credentials or chat text inside). Useful lines: `[sync]` (corrections, recoveries), `[interact] Refused …` (why the host refused an interaction), `[world]`, `[session]`, `[online]`.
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
| A10 | West building: switch the ceiling lamp off and on; switch the spotlight on and look at the pillar's shadow; go through the back door into the dark room; toggle the flashlight with **F**. | *Lamp off → hall dark; spotlight casts a clear pillar shadow; dark room is black; flashlight lights it with shadows, no shadow wedge from your own hand.* |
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

## Known limits for this batch
- No voice chat, proximity voice or sound occlusion yet (Batch 03): sounds pass through walls and only fade with distance.
- No late join, reconnection or host migration (Batch 04): host loss returns everyone to the menu.
- Graphics/shadow quality, key rebinding and FOV menus are Batch 05.
- Several instances under one Windows account share one EOS identity; use two PCs (or a second Windows account).
- After a throw the thrower sees a short pause before the ball flies (no client prediction of thrown objects).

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
