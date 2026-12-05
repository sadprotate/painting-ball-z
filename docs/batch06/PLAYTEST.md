# Batch 06 — human validation checklist (validation build 0.0.6)

Targeted list for the owner's own testing: what Batch 06 changed, what automation cannot establish, and the checks carried from Batches 03–05. The owner's final two-PC validation and approval (2026-12-05) are under "Results"; checks the owner did not report stay NOT RUN and are listed under "Deferred after MFT 1.0.0". Technical completion (STATUS.md) and human acceptance are separate.

**Build:** `MFT-v0.0.6-Batch06-Windows.zip` from the GitHub prerelease [`v0.0.6-batch06-playtest`](https://github.com/sadprotate/MFT/releases/tag/v0.0.6-batch06-playtest) (SHA-256 in the release notes and STATUS.md "Releases"). Unzip the whole folder on each PC and run `MFT.exe`. Settings, player name and EOS identity from 0.0.5 are kept (same data folder). If Windows asks whether MFT may use the network, allow it (the prompt can hide behind the game window).

**Roles:** D = desktop, L = laptop, H = host, P2…P8 = other players. Two instances under one Windows account share one EOS identity, so each extra player needs another PC or Windows account.

**Logs to collect on any failure:** close MFT, Win+R → `%APPDATA%\Godot\app_userdata\MFT\logs`, send the newest `godot*.log` of **every** PC involved, plus an F3 screenshot taken at the moment of the problem. Logs never contain voice, credentials or lobby codes.

## Part A — one PC (about 15 minutes)
| # | Steps | Expected | Why |
| --- | --- | --- | --- |
| A1 | Start MFT. Look at the window title and main menu, then press F3. | "MFT 0.0.6"; main menu "Version 0.0.6 · network protocol 4"; F3 first line "MFT 0.0.6 · protocol 4 · Godot 4.7.2-stable (official)". Your player name and settings are as you left them in 0.0.5. | Identity and version changes (Tasks 47–49) |
| A2 | Open a dialog (e.g. Exit) and close it with Escape. Without touching the mouse, press the arrow keys, then Enter on a menu entry; walk through Settings with the keyboard only. | A button gets focus on the first arrow key; every screen and settings page is reachable and closable with the keyboard. | B06-U16, carried A17 |
| A3 | Settings → Video: change the resolution, drag the window to another place while the confirmation is shown, press **Keep Changes**. Repeat and let the 15 s confirmation run out. | Keep: the window stays where you moved it. Timeout: the previous display mode comes back by itself. | B06-U17, carried A8 |
| A4 | Start `MFT.exe -- --dev-tools`; press F7 twice (voice chat setup preview: success, then failure). Look at F3 in the main menu, a lobby and a match. | Dialogs readable, no cut-off text, Close works; F3 lines readable, lobby code shown masked. | Carried visual checks (Batch 04 A4/A5) |
| A5 | Settings, one by one: Borderless and (if available) a second monitor; V-Sync, FPS limit, render scale, brightness; each graphics option and preset; each audio slider; Show FPS, Show Crosshair, Screen Shake, Head Bob; third-person height/angle/distance at their limits; Reset All Settings. | Each setting has a visible effect, is saved after a restart, and Reset All restores the defaults after its confirmation. | Carried Batch 05 A3–A12 |
| A6 | Keybinds: rebind a few keys (including a conflict); Controller (if you have one): rebind, sensitivity, deadzones, LB push-to-talk, switch between mouse and controller, a second controller, input while the window is unfocused. | Conflicts are reported; prompts show the new bindings for the active device; nothing reacts while the window is unfocused. | Carried Batch 05 A13–A14, B2–B8 |

## Part B — desktop + laptop over EOS (about 25 minutes)
| # | Steps | Expected | Why |
| --- | --- | --- | --- |
| B1 | D hosts a **public** lobby; L joins from the browser. Leave. L hosts a **private** lobby; D joins with Copy Code / paste. | Both work; the browser lists the lobby; codes stay masked until Show Code. | Application ID now separate from the name (Task 48; same value "MFT") |
| B2 | Match: walk, pick up and throw the beach ball, open doors, use light switches, both players. | Same positions and states on both PCs. | Regression check after refactoring |
| B3 | Voice in the lobby and in the match (proximity, walls, doors, intercom, radios). Then L holds an intercom while D (host) uses **Mute for All** on L. | Voice as in Batch 05. Muted while holding: L's intercom becomes free for others at once. | B06-V10 |
| B4 | During a match, L (started with `MFT.exe -- --dev-tools`) presses **F8** (Fn+F8 on laptops), or turns Wi-Fi off for about 10 s and on. | L reconnects by itself without restarting; position, ball, doors and lights as before. | Carried Batch 04 B4 |
| B5 | D hosts with **late joining off**; start a match; L's connection drops (F8 or Wi-Fi). L returns within 3 minutes. | L gets back into its reserved place although late joining is off. | Carried Batch 04 B5 |
| B6 | L's connection drops (F8); while L is reconnecting, D chooses **End Session**. | Both end up in the main menu; L does not keep a session running alone. | B06-S12 (EOS behaviour) |
| B7 | In a match, Make Host to L, then back to D. Then D's game is closed with Task Manager while L stays. L tries to join a new lobby while the takeover is still running (O-13). | Transfers within seconds; after the crash L continues as host (about 10–20 s). A join attempt during the takeover may fail with "try again"; a retry afterwards works. | Recovery after refactoring; O-13 timing |
| B8 | Both: Show Ping on. L rebinds Push-to-Talk and uses it; D mutes L for all. After a host transfer or reconnection, compare both players' settings. | Real ping values in ms (never 0 when not measured); push-to-talk works with the new key; host mute still blocks L; each player keeps their own settings. | Carried Batch 05 C2–C4 |
| B9 | Note any EOS sign-in that needs more than one attempt on the laptop (status "Signing in … attempt N"). | Sign-in succeeds; repeated retries are reported with the log. | Open uncertainty (laptop sign-in timeouts) |

## Part C — three or more players (group test)
Carried from Batch 03 Part C and Batch 04 Part C; the detailed vote-kick steps are in `docs/batch03/PLAYTEST.md` Part C (C1–C11) and still apply.
| # | Steps | Expected |
| --- | --- | --- |
| C1 | Vote kick with 3 and 4 players: start, vote, pass, fail, timeout, tie (2 of 4), cooldown, one vote at a time, host never a target, the target cannot vote Yes. | As in Batch 03 C1–C9; the removed player cannot rejoin this session. |
| C2 | Several players talk at once in the arena, in different rooms and through intercoms/radios; one player mutes another locally. | Each voice from its own direction/room; no doubled voices; local mute affects only that listener. |
| C3 | Host leaves, then later crashes, with three or more players; also a player reconnecting during a migration and several reserved places at once. | One host at a time, chosen by join order (F3 "Successor rule"); everyone else continues; mutes, exclusions and cooldowns kept. |
| C4 | Late joins into a running match, including two at the same time. | Each joiner sees the current world. |
| C5 | Up to eight players for 15–30 minutes: walking, objects, voice. Note FPS (F3) on the weakest PC. | Stable session, no growing delay, no disconnects. |
| C6 | Host selection: compare who becomes host after a crash with the players' pings. | Join-order selection is deterministic; connection-quality selection is not implemented (recovery.md "Batch 06 Task 13 review"); report whether join order gave a poor host in practice. |

## Results (owner, desktop + laptop over real EOS; Batch 06 approved 2026-12-05)
Final essential two-computer validation by the owner with build 0.0.6 (`v0.0.6-batch06-playtest`). **No new confirmed defect.** A row is PASS only for what the owner reported; everything else stays NOT RUN and is deferred (below).

| # | Result | Notes |
| --- | --- | --- |
| A1 | PASS (launch) | MFT launched on both PCs; the normal Windows security prompts were accepted. The version text was not reported separately. |
| A2 | NOT RUN | Deferred (keyboard-only navigation, B06-U16). |
| A3 | NOT RUN | Deferred (Keep Changes and automatic rollback, B06-U17). |
| A4 | NOT RUN | F3 was used during the test without a reported problem; the F7 dialogs and an F3 visual review were not reported. |
| A5 | PASS (part) | Settings opened during gameplay; desktop FOV change, reset of FOV to its default and Save Settings worked. Other settings were not retested individually in Batch 06; the Batch 05 human settings validation stays accepted. |
| A6 | NOT RUN | The Batch 05 physical-controller validation stays accepted; the rebinding and remaining controller checks are deferred. |
| B1 | PASS (public) | The desktop hosted a public lobby and the laptop found and joined it; then the laptop hosted and the desktop joined. The browser refreshed by itself in both arrangements. Two-way lobby voice, text chat, ready-up and match start worked. Private-code join was not repeated in Batch 06. |
| B2 | PASS | Movement fluid and synchronized; sprint, stamina use and regeneration; beach ball pickup and throw on both PCs, satisfactory physics and bouncing; doors and light switches synchronized, also with repeated switching; flashlight and glare. No significant visual synchronization defect. |
| B3 | PASS (part) | Two-way lobby and gameplay voice, push-to-talk, voice activation, intercom. Host global mute: the muted player could not override it, the local recorder stayed restricted while muted, unmute restored communication. Radios and distance/wall/door attenuation were not explicitly repeated; the muted-while-holding-an-intercom case (B06-V10) was not reported separately. |
| B4 | NOT RUN | Deferred: automatic reconnection after an interruption without restarting (F8/Wi-Fi). |
| B5 | NOT RUN | Deferred: reserved reconnection with late joining off. |
| B6 | NOT RUN | Deferred: End Session during a reconnection (B06-S12). An ordinary End Session passed (session management row). |
| B7 | PASS | The laptop hosted, the desktop joined, both played. Make Host from the laptop to the desktop, accepted: play resumed after about 1–2 s (owner's observation). The desktop, now host, was ended in Task Manager: the laptop showed the recovery screen, became host and play resumed after about 10 s. The desktop restarted MFT, the main menu offered the reserved session, and it rejoined within the 3 minutes as a regular player while the laptop stayed host; beach ball state preserved, doors, lights and two-way voice working. O-13 (joining during a takeover) was not tested. |
| B8 | PASS (part) | Ping about 40–60 ms; push-to-talk worked; host mute (B3); desktop FOV changes did not affect the laptop and the laptop's settings stayed its own. Push-to-talk rebinding was not reported. |
| B9 | PASS (sign-in) | EOS sign-in succeeded on both PCs; attempt counts were not reported. The cause of the earlier laptop timeouts stays unconfirmed (not claimed fixed). |
| Session management | PASS | Restart Match (world reset), Return Everyone to Lobby, another match from the lobby, End Session (both PCs back to the main menu); both applications exited without reported errors. |
| Performance (observed) | Accepted by the owner | Desktop about 60 FPS throughout, stable during repeated light switching. Laptop (low-performance hardware) about 60 FPS, occasionally about 50 FPS during repeated light switching. No significant synchronization problem or unacceptable lag. Two players on 60 Hz displays only: no higher-refresh-rate (e.g. 144 Hz) test and no conclusion about eight players. |
| C1–C6 | NOT RUN | Deferred (three or more players). |

Owner note (not a defect, not registered): microphone transmission heard while using the F3 overlay came from Voice Activation, the selected transmission mode; switching to Push-to-Talk gave the intended behaviour. A settings misunderstanding, confirmed by the owner.

Owner assessment: template successful; no visual bugs worth mentioning, no interface changes wanted; ball physics, doors, lighting, gameplay, synchronization and template cleanliness satisfactory. Batch 06 approved; merge and the official MFT 1.0.0 release authorized.

## Deferred after MFT 1.0.0 (owner-accepted, 2026-12-05)
These checks do not block the owner-approved template release and are **not passed**. Consolidated from this file, `docs/batch03–05/PLAYTEST.md`, STATUS.md "Baseline: known limitations and outstanding checks (Task 05)" and BUG_REGISTER.md.

**Deferred real-player testing (HUMAN TEST REQUIRED):**
- Real EOS sessions with three to eight actual players, and real maximum-capacity (eight-player) performance and stability.
- Several simultaneous human speakers; group intercom and radio communication (Part C2).
- Group vote kick and group moderation (Part C1; `docs/batch03/PLAYTEST.md` Part C).
- Group host migration: three or more players, consecutive migrations, reconnecting during a migration, several reserved places, simultaneous late joins (Parts C3–C4).
- Simultaneous interactions by several actual players.
- Whether join-order host selection gives a poor host in practice (Part C6).

**Deferred individual checks:**
- Controlled packet-loss and latency simulation: not run (no supported facility in Godot/ENet; Windows network settings must not be changed). Only in-process stalls were simulated (Task 28).
- Higher-refresh-rate performance (e.g. 144 Hz): no such monitor was available.
- Settings not individually human-verified: automatic display rollback after the timeout and Keep Changes (A3), Borderless, multiple monitors, V-Sync, FPS limit, render scale, brightness, graphics presets and options, individual audio settings, Show FPS, crosshair, screen shake, head bob, third-person ranges, Reset All Settings, keyboard-only navigation (A2), keyboard/mouse custom rebinding and conflicts, push-to-talk rebinding with host mute (A5, A6, B8).
- Controller checks not individually verified: custom rebinding, camera sensitivity, deadzones, LB push-to-talk, prompt switching between devices, two controllers, input while unfocused, additional controller models (only the Batch 05 controller was tested).
- Radio and distance/wall/door voice attenuation: validated in Batches 03–04, not explicitly repeated in the final playtest.
- Recovery and session items: automatic reconnection without restarting (B4), reserved reconnection with late joining off (B5), End Session during a reconnection (B6), voice after an F8/Wi-Fi interruption, joining during an active takeover (O-13), private-code join (not repeated in Batch 06).
- Visual checks of the F7 voice chat setup dialogs and the F3 overlay (A4).
- Items never reported in Batch 04 (not failed, not passed): A1, A3, A6, B1, B16 application closure, B17 performance glance, B18 laptop sign-in (`docs/batch04/PLAYTEST.md`).

**Accepted limitations (preserved):**
- Successor chosen by deterministic join order (EOS lobby owner); connection-quality selection is not implemented because client-to-client latency is not measurable in the current EOS setup (Decision D-13; owner decision Batch 04).
- Joining or rejoining while a host takeover is still running can fail once with "try again"; a retry afterwards works (O-13).
- EOS recovery behaviour as documented in recovery.md: about 10 s after a host crash (owner's measurements in Batches 04 and 06), about 20 s accepted; a possible small rollback to the latest snapshot after an unexpected host loss.
- Peer-hosted trust: the host runs and validates the session, so a modified host controls its own session; climb rate is not limited (O-08); an `override.cfg` beside an exported exe changes that player's own copy (O-14).
- Non-blocking exit messages: the EOSG release message when quitting during sign-in (O-12) and Godot's ReflectionProbe "7 RIDs of type Texture" warning (O-15). The microphone stays open while a failed voice channel retries (O-05).
- Chat typing needs a keyboard; controllers are validated only on the tested hardware; no refresh-rate setting; Motion Blur, Texture Quality, Anisotropic Filtering and Vibration hidden; one audio output device for all game audio; one Windows account = one EOS identity.

**Unconfirmed observations (cause not established):** intermittent laptop EOS sign-in timeouts (mitigated by automatic retries; not reported in the final playtest; not claimed fixed); ENet packet-loss spikes right after match start (development transport only); F8 not activated on the owner's PCs in Batch 04 (not retested).

**Kinds of validation (kept separate):**
- *Previously validated by humans:* Batches 01–05 (their PLAYTEST.md "Results").
- *Final Batch 06 human validation:* "Results" above.
- *Automated:* ENet regression 30/30, unit 43, compile 139 files, windowed input 63/63 and display probes, real EOS single-identity probes (STATUS.md Tasks 61–62).
- *Simulated:* ENet cycles, 30-minute endurance, eight simulated players, in-process stalls (Tasks 25–28).
- *Accepted limitations and unconfirmed observations:* above and BUG_REGISTER.md.
