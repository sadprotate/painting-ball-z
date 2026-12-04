# Batch 06 — human validation checklist (validation build 0.0.6)

Targeted list for the owner's own testing: what Batch 06 changed, what automation cannot establish, and the checks carried from Batches 03–05. Nothing here has been human-tested yet; every result starts as NOT RUN. Technical completion (STATUS.md) and human acceptance are separate.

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

## Results
| # | Result | Notes |
| --- | --- | --- |
| A1–A6 | NOT RUN | |
| B1–B9 | NOT RUN | |
| C1–C6 | NOT RUN | |
