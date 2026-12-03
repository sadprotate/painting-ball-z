# Batch 03 — Human playtest checklist

Build (round 2): `v0.0.3-batch03-playtest2` → `MFT-v0.0.3-Batch03-Windows-r2.zip` (replaces round 1 `v0.0.3-batch03-playtest`; same version 0.0.3 and network protocol 3, but **use r2 on both PCs**). It cannot join Batch 01/02 builds.

**Desktop (D)** and **Laptop (L)**. Part A needs one PC (run it on both if time allows; the laptop for performance). Part B needs both. Part C (three or more players) is **deferred to Batch 06** (owner decision, 2026-12-03). Record each item as PASS / FAIL / NOT RUN in the table at the end; for FAIL, add what you saw.

## Round 2 — rechecks first (one PC, about 10 minutes)
The owner's solo playtest (round 1) passed most of Part A (see "Results"). Round 2 fixes the four solo findings; recheck these first, then go on with Part B.

| # | Steps | Expected |
| --- | --- | --- |
| R1 | **In-game chat (C01):** in a match press **Enter**, type a message, press Enter. Wait ~15 s. Press Enter again, then **Escape**. | *Bottom-left, above the key hints: a dark chat box with an input line appears; your typed text is visible; after Enter your message appears in the box; ~10 s later the history fades out; Enter shows the history again; Escape closes chat without the escape menu. W/A/S/D/Space/T/E/V do nothing in the game while typing.* |
| R2 | **Push-to-talk indicators (C02):** Lobby → Settings → Voice → *Transmission*: **Push-to-talk**. Speak without holding T: look at *Microphone input* and *Outgoing voice*. Close Settings; in the lobby look at the *Voice:* line under the roster; hold **T** and speak, release. Start a match; hold T (top right). Click into the lobby chat box (or open in-match chat) and press T. | *Settings: the input meter moves (the microphone is heard locally) but "Outgoing voice" says **Not transmitting (push-to-talk paused: settings open)**. Lobby line: "Push-to-talk · Not transmitting (hold T to talk)", "Transmitting to the session" and your `>>` marker only while T is held. Match: "Transmitting" top right only while T is held. With a text field focused the line says "push-to-talk paused: typing in a text field" and nothing is sent. The microphone test and the recording station still work without T (local only, never sent).* |
| R3 | **Settings window (C03):** Settings → switch Audio ↔ Voice several times; scroll the Voice tab to the bottom; click *Push-to-talk key* (then Escape). | *The window keeps exactly the same size and position on both tabs; everything is readable; the Voice tab scrolls; Close is always visible.* |
| R4 | **Save feedback (C04):** change any slider or option. Start the *Microphone test*, then Stop; run *Calibrate (3 s)*. | *The footer explains that changes apply immediately and are saved automatically; after each change it shows "Saved. The change is already active." for ~3 s. During the test/calibration a banner says it is local only and nothing is sent; it disappears when they end.* |

Use **headphones** for every voice test (MFT has no echo cancellation; speakers feed the other player's voice back into your microphone).

## Setup
1. On each PC download the ZIP from the release page (sign in to GitHub; the repository is private) and extract the **whole** folder into a new folder. Nothing else is needed (no Godot, EOS SDK, Visual C++ installer, credentials file or Epic account).
2. First launch: SmartScreen "Windows protected your PC" (unsigned exe) → *More info → Run anyway*. If Windows Firewall asks whether MFT may use the network, allow it on private networks (the prompt can open behind the game window).
3. Microphone: Windows Settings → Privacy → Microphone → "Allow desktop apps to access your microphone" must be **on**. If it is off, MFT shows "Microphone problem" (that is the expected failure message: test it once if you like, then switch it back on).
4. Both PCs need internet access; the same network is not required.

## Diagnostics to collect when something fails
- Press **F3** on **both** PCs and screenshot the overlay. New lines: `Voice:` (voice channel, microphone status, device, input level, mode, intensity and hearing range while talking), `Voice playback:` (speakers, routes, who is speaking), `Voice error:` / `Voice problem:` (only when something is wrong), `Acoustics:` (your acoustic zone, active sound sources), `Admin:` (host or player, muted players, running vote). The lobby code is always masked there.
- Log files: Win+R → `%APPDATA%\Godot\app_userdata\MFT\logs` → newest `godot*.log` (copy right after a failure; Godot keeps five). Useful lines: `[voice]` (channel state, microphone start/stop/device/problems, mute changes), `[eos]` (lobby, RTC voice room, kicks), `[session]` (joins, leaves, removals, restart, return to lobby, end), `[online]`. Logs never contain audio, chat text or credentials; they contain IDs and the lobby code, so share them privately.
- Note the time, who was host, where on the map (nearest sign) and the exact message shown.

## Part A — one PC (solo)
Host Game → Private → Create. On the first lobby a **"Voice chat"** notice appears: choose **Enable microphone** (Part A10 tests the other choice).

| # | Steps | Expected |
| --- | --- | --- |
| A1 | Main menu after launch. | *"Version 0.0.3 · network protocol 3"; status "Online (EOS) · Player ID …" within ~10 s.* |
| A2 | Lobby → Settings → **Voice**. Pick your microphone in *Microphone*; speak normally and watch the *Microphone input* meter. Change *Microphone gain*; set *Activation threshold* so speech counts but breathing/keyboard does not. | *The list shows your devices; the meter moves with your voice and says when it counts as speech; gain raises/lowers the level; the status line shows no problem.* |
| A3 | Voice page: *Microphone test* → Start with *Hear myself*, speak, Stop. Then *Calibrate (3 s)* while speaking normally. | *You hear yourself with a short delay only while the test runs (nothing is sent to others); calibration ends after 3 s (Reset undoes it).* |
| A4 | Settings → Audio: *Incoming voice* slider and *Output device* (if listed). Close Settings, quit MFT, start it again, open Settings. | *All voice and audio settings kept (mode, device, gain, threshold, push-to-talk key, volumes).* |
| A5 | Ready → Start Match. Read the start sign and the two signs west of it (**Voice and text chat**, **Players and moderation**). | *Signs explain chat, voice activation, push-to-talk, microphone settings, ranges, Player Management, vote kick and host controls with your current keys.* |
| A6 | Press **Enter**, type a message containing W, A, S, D, Space, T, E and V, press Enter. Open chat again, type, press **Escape**. | *The chat box and your typed text are visible bottom-left; the character does not move, jump, interact, switch view or transmit while typing; Enter sends (your message appears in the box and fades after ~10 s); Escape cancels without opening the escape menu. (Round 1: FAIL, invisible chat → fixed, recheck R1.)* |
| A7 | Press **Escape** (menu) while walking, then **Tab** (Player Stats & Management) and close it with Tab. | *Cursor released, the character stops, the world keeps running (nothing pauses); the panel lists you as "(you) (host)"; closing returns mouse look.* |
| A8 | Recording station (south-west studio; sign beside its door): **E** at the station → **Record**, speak 5–10 s → **Stop** → **Play** → tick **Loop** → **Play** → close the panel. | *Recording stops at Stop (or at 30 s); Play repeats your voice from the station; with Loop it keeps repeating; the duration and meter update; nothing is transmitted while recording.* |
| A9 | With the loop playing walk to the floor marks: **1** (near), **2** (outside, straight through the north door: open, then close the door), **3** (round the corner west of the door), **4** (behind the south wall), **5** (the room next door, connecting door open and closed). Then **E** → **Clear**. | *1 clear; farther = quieter (distance); 2 open door = clear but quieter, closed door = strongly muffled and quiet; 3 = quieter, duller, comes from the doorway direction; 4 = almost silent, only a faint muffled remainder; 5 = muffled through the closed door, clearer when open; door changes fade smoothly (no clicks). Clear removes the recording (nothing left to play).* |
| A10 | Lighting building: open the dark-room door and listen to the machine hum in its far corner; close the door; go outside and close the entrance door. South sound area: the hum room (doors open/closed, from behind its walls, from the room next door). | *Hum clear with the door open, strongly muffled when closed, nearly gone with both doors closed; through walls it is blocked, around open doors it comes from the doorway; no doubled or jumping sound.* |
| A11 | Walk, sprint and crouch on concrete and on the metal plate (arena south-west); land a jump; open/close a door; click a switch; toggle the flashlight (F). | *Footsteps differ by surface and are quieter crouched; landing thud; door, switch and flashlight sounds once each (Batch 02 behaviour unchanged).* |
| A12 | Escape → Settings → Voice → *Transmission*: **Push-to-talk**; hold **T** and speak; release. Then **Microphone off**; then **Voice activation** again. Change the *Push-to-talk key* to another key or mouse button 4/5 and use it. | *Top right shows "Transmitting" only while the key is held (push-to-talk) or while you speak (voice activation), never with Microphone off; the new key works and T no longer does. (Round 1: unclear whether push-to-talk gated sending → indicators added, recheck R2; real gating is confirmed by L in B6.)* |
| A13 | Settings → Voice → *Transmission*: **Microphone off**; look at the Windows microphone indicator (taskbar) and F3 `Voice:`. Switch back to Voice activation. | *With Microphone off the microphone is closed (indicator gone, F3 "mic off") and nothing is sent; it reopens with Voice activation. (Choosing "Keep microphone off" on the first notice behaves the same until you pick a transmitting mode.)* |
| A14 | **Laptop:** F3 → note FPS in the arena, in the sound area next to the hum room and in the studio with the loop playing. | *Record the numbers; the `Acoustics:` line shows your zone and a few sources.* |

## Part B — desktop + laptop (EOS)
D hosts unless a step says otherwise. Both accept the microphone notice (voice activation).

| # | Steps | Expected |
| --- | --- | --- |
| B1 | D: Host Game → Public → Create. L: Join Game (browser or code). | *L joins within seconds; both rosters show both names; F3 `Voice:` shows the voice channel connected on both.* |
| B2 | **Lobby voice:** both talk normally. L: lobby *Players* → D's row → *Your volume* lower, then higher. | *Both hear each other clearly and equally loud anywhere (global lobby voice); the `>>` marker appears next to whoever speaks; volume changes only on L.* |
| B3 | **Lobby chat:** type in the lobby chat; then both Ready, D starts the match; in the match press **Enter** and chat. | *Messages appear on both PCs in the lobby and in the match (global); lobby messages remain in the match history.* |
| B4 | **Proximity:** stand 2 m apart and talk; L walks away in a straight line (open ground, e.g. the voice range lane far south) while D talks normally; L stops when D fades out. Repeat whispering and shouting. Use the lane's marks (whisper 5 m, normal 15 m, shout 30 m, limit 35 m). | *Clear up close, fades with distance; whisper fades out near 5 m, normal near 15 m, a shout reaches about 30 m (never beyond 35 m). F3 on D shows intensity and range while talking.* |
| B5 | **Direction and movement:** L walks in a circle around D while talking, then D turns around; both keep moving while talking. | *L's voice comes from L's side and moves with L; no gaps, clicks or doubled voice while moving.* |
| B6 | **Push-to-talk (main round 2 check):** D switches to Push-to-talk (Settings → Voice), closes Settings and talks for 10 s **without** the key, then holds the key while talking, releases mid-sentence. While holding the key: press Escape (menu), and separately Alt+Tab away. Change D's key and repeat. Then D: **Microphone off** and talk. Back to Voice activation. Swap roles (L uses push-to-talk). | *L hears nothing from D without the key (even though D's meter moves), hears D only while the key is held and stops at the release; the menu or Alt+Tab stops D's transmission and it does not restart until D presses the key again; D's "Transmitting" (top right), lobby `>>` and L's Player Management "Speaking" match what L hears; with Microphone off L hears nothing; the new key works.* |
| B7 | **Local mute / volume:** L presses **Tab** → D's row: *Mute*, then *Unmute*; move *Your volume* to 50 % and 200 %. | *While muted L hears nothing from D (D still hears L; nobody else is affected); volume changes only what L hears.* |
| B8 | **Host global mute:** D (host) presses Tab → L's row: **Mute for All** (confirm). L talks. Then **Unmute for All**. | *L gets "The host muted your voice for everyone."; L's HUD shows "Muted by the host"; D hears nothing from L (also not through an intercom/radio); after unmute L is heard again and gets a notice. Chat shows the mute messages.* |
| B9 | **Doors and corners:** D stands in the hum room (south sound area) and talks; L listens outside with the door open, then closed; then D stands at one end of the L-shaped corridor, L at the other (around the bend), doors open and closed. Also try the walls of the intercom rooms. | *Open door: clear, from the doorway direction; closed door: strongly muffled; around the corridor bend: audible but quieter/duller; behind a solid wall without an opening nearby: blocked.* |
| B10 | **Environmental sound:** L stands near the hum room with D; open/close its door while both listen. | *Both hear the hum change the same way (each PC computes it locally).* |
| B11 | **Intercoms:** D enters Intercom room A, L room B (south-east, sign in front). D aims at the intercom and **holds E** while talking, then releases; then L does the same. | *While D holds E, D's intercom light is white and L's is gray; L hears D through the intercom (band-limited "intercom" sound) from room B's intercom; releasing E stops it at once. Works in both directions. Only one person can hold one intercom at a time.* |
| B12 | **Radios:** D at the south radio (far south, next to the voice range lane), L at the north radio (north of the arena, east of the door). Hold E and talk, both directions. Then L walks away from the north radio. | *Each hears the other with a "radio" sound from the radio's position, at any distance between the radios; walking away from the radio makes it quieter (it is a speaker in the world).* |
| B13 | **Player Stats & Management:** Tab on both. Hover the disabled buttons. | *Rows with name, "(you)"/"(host)", ping (or "—"), voice state (Speaking/Silent/Muted…), your volume, Mute; D also sees Mute for All and Kick; no scores, kills or rankings. With two players Vote Kick is disabled with the reason "needs at least 3 connected players".* |
| B14 | **Restart:** while L holds the ball and a door is open and lamps are off, D: Tab → **Restart Match** (confirm). | *Both reload the map: positions, ball, doors, lights and stamina reset; chat says "The host restarted the match."; voice keeps working without reconnecting; L stays in the session.* |
| B15 | **Return to lobby:** D: Tab → **Return Everyone to Lobby** (confirm). Then both Ready and D starts another match. | *Both are back in the same lobby (same code, hidden again), ready flags cleared, lobby voice global again; the new match starts normally with the same group.* |
| B16 | **Kick:** in a match D: Tab → L's row **Kick** (confirm). L then tries to rejoin with the code (or browser). | *L at once: "Removed from session — You were removed from the session by the host." and the main menu; D sees L's character disappear (held ball dropped) and a chat line; L's rejoin is refused: "You were removed from this session and cannot rejoin it."* |
| B17 | **New session after a kick:** D: Escape → Leave/End, host a new lobby; L joins it. | *L can join the new session (no permanent ban).* |
| B18 | **End session:** in a match D: Tab → **End Session** (confirm). | *L: "Session ended — The host ended the session." and the main menu; D on the main menu; both can host/join again; the microphone is released (Windows microphone indicator off).* |
| B19 | **Performance and quality:** both talking while walking through the map for a few minutes; laptop F3. | *Note FPS and ping on the laptop, any crackling, delay (normal: a fraction of a second), dropouts, or echo.* |

## Part C — three or more players (deferred to Batch 06)
**Deferred:** all human tests with three or more players, including real multiplayer vote kick, move to Batch 06 (owner decision, 2026-12-03). The automated three-instance vote-kick group and the unit vote rules stay in the regression suite. The steps below are kept for Batch 06.

**Needs a third player.** Two instances on the same Windows account share one EOS identity and cannot both join. Options: a third PC, or a second Windows account on one PC (`runas /user:<OtherAccount> "<folder>\MFT.exe"`; that account needs a password and its own microphone permission). Full eight-player validation is scheduled for Batch 06.

Defaults: required Yes = half of the players connected at the start, rounded up (3 → 2, 4 → 2, 5 → 3, 6 → 3, 7 → 4, 8 → 4); ties pass; 30 s to vote; 60 s cooldown; at least 3 players; the starter votes Yes automatically; the target can only vote No; the host can never be a target.

| # | Steps | Expected |
| --- | --- | --- |
| C1 | Three players (host H, players P2, P3) in a match. P2: Tab → H's row. | *Vote Kick is not available against the host ("The host cannot be vote-kicked.").* |
| C2 | P2: Tab → P3's row → **Vote Kick** (confirm). | *Everyone sees the vote (chat line "P2 started a vote to remove P3: 2 of 3 players must vote Yes within 30 s.", a line at the top of the HUD, the banner in Tab/lobby). P2's Yes is already counted.* |
| C3 | P3 opens Tab: tries Vote Yes, then votes **No**. H votes **No**. | *P3 cannot vote Yes; the vote fails as soon as 2 Yes is out of reach ("Vote failed (…)"); P3 stays.* |
| C4 | P2 immediately starts another vote against P3. | *Refused with the remaining cooldown ("You can start another vote in … s." / "A vote about this player ended recently…").* |
| C5 | After 60 s, H starts a vote against P3 while another player tries to start a second vote. | *Only one vote at a time ("Another vote is already running.").* |
| C6 | Vote running against P3; P3 leaves the session. | *"Vote cancelled: …"; P3 can rejoin (not excluded).* |
| C7 | Vote against P3: H and P2 vote Yes (2 of 3). | *Passes at once: P3 gets "Removed from session — … by a player vote."; P3's rejoin is refused for this session.* |
| C8 | (Four players) vote with 2 Yes and 2 No. | *Tie passes (2 of 4 required).* |
| C9 | Let a vote run without enough votes. | *Fails after 30 s ("Vote failed …").* |
| C10 | P2 locally mutes P3 (Tab → Mute) while P3 talks. | *Only P2 stops hearing P3; H still hears P3.* |
| C11 | Three players talking at once in the arena, then in different rooms; one uses an intercom. | *Each voice from its own direction/room; the intercom user heard through the paired intercom; no doubled voices.* |

## Automated coverage (for reference, not a substitute)
Ran on one PC: vote rules for 3–8 players, ties, early failure, deadline, frozen requirement, target-Yes refusal, host protection (unit `vote_kick_rules`); three local instances over the development ENet transport: vote against the host refused, failed vote, cooldown, cancel on target leave, passed vote with removal and rejoin refusal; admin pair: global mute, restart, return to lobby, kick with exclusion, end session; voice pair with a **synthetic** microphone: global lobby voice, distance/intensity ranges, closed/open door, intercom routing. One real EOS identity: RTC voice room, frames accepted, release. These do **not** prove two-PC EOS voice, real microphones or how anything sounds: that is this checklist.

## Results
Round 1 solo playtest (owner, one PC, 2026-12-03, build `v0.0.3-batch03-playtest`):

| # | Result | Notes |
| --- | --- | --- |
| A1 | not reported | |
| A2 | PASS | Microphone detection, input level, gain |
| A3 | PASS | Local microphone test, calibration |
| A4 | PASS | Voice settings kept after restart |
| A5 | not reported | |
| A6 | FAIL → fixed (C01) | Chat input and messages invisible in the match; messages reached the lobby history. Recheck R1 |
| A7 | PASS (Tab) | Player Stats & Management interface |
| A8 | PASS | Recording and playback, good quality, 30 s limit, loop |
| A9 | PASS | Distance attenuation, closed-door muffling, open doors and corners, obstruction |
| A10 | PASS | Environmental sound obstruction |
| A11 | PASS | Metal/concrete footsteps, interaction sounds |
| A12 | UNCLEAR → indicators added (C02) | Meter, mic test and recorder react without T (by design, local only); network gating to be confirmed in B6. Recheck R2 |
| A13 | PASS | Microphone Off mode |
| A14 | not reported | |
| B14 / B15 (solo) | PASS | Restart and return to lobby with one player; two-PC versions still to test |

Round 2 (build `v0.0.3-batch03-playtest2`):

| # | D | L | Notes |
| --- | --- | --- | --- |
| R1–R4 | | | |
| A1, A5, A14 | | | |
| B1–B19 | | | |
| C1–C11 | deferred | deferred | Batch 06 |
