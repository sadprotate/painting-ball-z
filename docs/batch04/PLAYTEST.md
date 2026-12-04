# Batch 04 — Human playtest checklist

Build: `v0.0.4-batch04-playtest` → `MFT-v0.0.4-Batch04-Windows.zip` (version 0.0.4, network protocol 4: it cannot join older builds). Use the same ZIP on both PCs.

**Desktop (D)** and **Laptop (L)**. Part A needs one PC, Part B both, Part C (three or more players) is **deferred to Batch 06**. Record each item as PASS / FAIL / NOT RUN; for a FAIL write what you saw and keep the logs (below).

## Setup
- Unzip on both PCs; run `MFT.exe`. Wait for "Online (EOS)" on the main menu.
- **Test options** (no Windows setting is changed): open PowerShell in the game folder and start the game with options after `--`:
  - `.\MFT.exe -- --dev-tools` enables developer keys: **F7** preview the voice chat setup dialogs, **F8** (client) simulate a network drop, **F9** (host) simulate a host crash. They appear only with this option.
  - `.\MFT.exe -- --dev-tools --reservation-sec=30` also shortens the reserved-place time from 3 minutes to 30 s (use it on the **host**; the host's value counts).
- Other safe ways to cause problems: turn the laptop's Wi-Fi off for ~10 s and back on (network drop); Task Manager → MFT.exe → End task (crash). Nothing else needs to change.
- F3 shows the technical details (recovery phase, epoch, reserved places, snapshots).

## Logs to collect when something fails
`%APPDATA%\Godot\app_userdata\MFT\logs\` → the newest `godot*.log` from **both** PCs, plus the time of the problem and who was host. Useful F3 lines: `Recovery:`, `Snapshots:`, `Players:`, `Host:`. Logs never contain voice, passwords or the lobby code on screen.

## Part A — one PC (about 10 minutes)
| # | Steps | Expected |
| --- | --- | --- |
| A1 | Host Game screen. | "Allow joining a match in progress" checkbox (on by default); no extra text. Lobby line under the name says whether joining a match in progress is allowed. |
| A2 | Join Game screen with a public lobby running on the other PC (or skip). | Players column, Status "Waiting" / "In progress" / "In progress (joinable)". Refresh and the automatic refresh still work. |
| A3 | Host a lobby, start a match alone, press Tab. | Players panel: your row, a **Host** menu on other players only (none alone), host controls. Nothing overflows the window. |
| A4 | F3 in a match. | Top line `FPS | Ping | Packet loss`, then the details incl. `Recovery: NONE · epoch 0 …` and `Snapshots: …`. Lobby code masked. *(Also the carried Batch 03 visual check of the improved F3.)* |
| A5 | Start with `-- --dev-tools`, press **F7** twice (main menu is fine). | First: "Voice chat setup" → Enable Voice Chat → short wait → "Voice chat ready" (choose **Later**; Restart Game really restarts). Second: the failure dialog with Retry / Details / Continue Without Voice. Nothing is installed (preview only). *(Carried Batch 03 visual check of the setup dialogs.)* |
| A6 | Exit Game from the main menu and from a match. | Closes within a few seconds; no error. |

## Part B — desktop + laptop over EOS (about 40 minutes)
D hosts unless a step says otherwise. Start both with `-- --dev-tools`; start D with `--reservation-sec=30` too.

| # | Steps | Expected |
| --- | --- | --- |
| B1 | D hosts a **public** lobby (late joining on). L joins from the browser. Leave, then repeat with a **private** lobby and the code. | Both work as in Batch 03. |
| B2 | **Late join:** D starts a match alone, opens the arena door, switches a light, throws the ball somewhere and picks it up again (keep holding). L joins by code. | L sees "Joining match…" / "Synchronizing game state…" briefly, then plays: door open, light state, ball in D's hands, D where D stands; L spawns at a free spawn point. D's game was never paused. |
| B3 | **Late join disabled:** D creates a lobby with the checkbox off and starts the match; L tries to join. | L: "This match is in progress and does not allow late joining." and the main menu. |
| B4 | **Client drop + reconnect:** in a match, L holds the ball, walks somewhere, then presses **F8** (or Wi-Fi off ~10 s, then on). | L sees "Reconnecting…" (frozen, can Leave) and continues where L stood within seconds; D sees "L lost connection. Their place is kept for …", L's character stays still, the ball drops; then L is back. Voice works again both ways. |
| B5 | **Reconnect with late joining off:** repeat B4 in a lobby/match created with the checkbox off. | L returns to the reserved place anyway. |
| B6 | **Reservation expiry:** L: Task Manager → End task. Wait 30 s (the shortened time). | D: L's row shows "Reconnecting", then "L did not return; their place was released."; L's character disappears; L can join again as a new player (late join on). |
| B7 | **Restart reconnect:** L ends the task and restarts MFT within 30 s. | Main menu shows **Rejoin <lobby>**; it returns L to the same place. |
| B8 | **Voluntary host transfer:** in a match, D: Tab → L's **Host** menu → **Make Host** → Offer. L: Accept. | Short "Transferring host…" freeze on both, then L is host (host controls, "(host)" marker), D is a regular player at the same place; door/light/ball unchanged; voice works; chat shows "L is now the host." |
| B9 | **Admin after migration:** D (now a player) opens Tab. L uses Mute for All on D, then unmutes. | D has no host controls; L's mute works (D's voice silent for L); unmute works. |
| B10 | **Graceful host departure:** L (host) → Escape → **Leave Match**. | D becomes host automatically after a short "Recovering session…"; the match continues with the same state; the lobby keeps its code. L can rejoin as a regular player. |
| B11 | **Host crash:** D (host) presses **F9** (or End task on D). | L: "Reconnecting…" then "Recovering session…" (can take ~10–25 s), then L is host with the world as it was (small rollback of the last moment possible). **Report the time it took.** D restarts and rejoins as a regular player (Rejoin button or code). |
| B12 | **Voice after recovery:** after B8, B10 and B11, talk both ways in proximity and at an intercom. | Voice heard each time; no permanent silence. |
| B13 | **Admin mute through devices (carried H3):** host mutes the other player for all; the muted player holds E at an **intercom**, then at a **radio**, and talks; the host listens at the paired device. Unmute and repeat. | Nothing through either device while muted; heard after unmute. |
| B14 | **Kick in a joinable match (carried H4):** late joining on, match running: host kicks the other player; that player tries to rejoin by code and from the browser. | "You were removed from this session and cannot rejoin it." A new lobby admits them. |
| B15 | **End Session (carried H5):** host: Tab → End Session. | Both on the main menu ("Session ended" for the other); nobody becomes host; both can host/join again. |
| B16 | **Application closure:** in a match, the client closes the window (X). Then the host closes the window. | The client's place is released at once ("… exited the game."); the host's close hands the session over if someone is left, otherwise just closes. |
| B17 | **Performance:** during the above, glance at F3. | FPS like Batch 03; ping stable after recovery; no long stutters. |
| B18 | **Laptop sign-in:** note whether the laptop shows "attempt 2 of 3" or needs Retry at start. | Signs in by itself; if not, send the laptop log. |

## Part C — three or more players (deferred to Batch 06)
To be played with friends before MFT 1.0 acceptance. **Not human-tested; do not mark as passed.** Automated/simulated coverage exists only on one PC (local ENet groups and unit tests: recovery.md "Tests").
- Several host candidates; which replacement host is chosen (join order rule, F3 "Successor rule"); migration while several players interact; several remaining participants after the host leaves or crashes; multiple consecutive host migrations; reconnection while a migration is running.
- Late joining an active multi-player match; simultaneous late joins; several disconnected players and reserved places at once.
- Group voice and administrative state after recovery (mutes, exclusions, cooldowns); vote kick, the 50 % threshold and ties (Batch 03 Part C).
- Eight-player capacity, networking and voice performance; network stress and repeated recovery under bad conditions.

## Automated coverage (reference, not a substitute)
STATUS.md "Check". Local ENet tests prove session logic only; real EOS was tested with one identity (sign-in, lobbies, epoch socket, attributes). Two-identity EOS behaviour — lobby promotion after a crash, P2P on the new host socket, voice continuity — is exactly what Part B checks.

## Results — owner, 2026-12-04 (desktop + laptop, real EOS, two identities)
**Batch 04 approved.** No confirmed gameplay bugs. The owner's first observations about the beach ball interaction and the microphone recording were rechecked later in the same playtest: both behaved correctly. Human results only; automated and simulated results are in STATUS.md "Check".

| # | Result | Owner's observation |
| --- | --- | --- |
| A1 | Not reported separately | The late-join checkbox was used for B2/B3. |
| A2 | PASS (automatic refresh) | Automatic lobby browser refresh. Players/Status columns not reported separately. |
| A3 | Not reported | — |
| A4 | Not reported | Carried F3 visual check → Batch 06. |
| A5 | NOT RUN | Developer keys were not activated (see "F8 developer key"). Visual check of the voice chat setup (certificate repair) dialogs → Batch 06. |
| A6 | Not reported | — |
| B1 | Not reported separately | Joining worked throughout B2–B15. |
| B2 | PASS | Joined an active match; existing world state, beach ball position, door and light states synchronized; two-way voice after the late join. |
| B3 | PASS | Refused when late joining was disabled. |
| B4 | NOT RUN | F8 could not be activated. Automatic reconnection after a temporary interruption **without restarting** is not human-tested → Batch 06. |
| B5 | NOT RUN | Reserved-player reconnection with late joining disabled → Batch 06. |
| B6 | PASS | The three-minute reservation expired; the place became available; the player joined normally and spawned at the normal starting position. |
| B7 | PASS | Rejoin offered after restarting the application; original character position restored. |
| B8 | PASS | Host transfer request and acceptance; administrative authority moved to the new host; match restart under the new host; voice after the restart. |
| B9 | PASS | The replacement host keeps administrative authority. |
| B10 | PASS | Automatic host migration when the host left on purpose; the original host reconnected as a regular player. |
| B11 | PASS | Host process ended in Task Manager (F9 not used): gameplay froze during recovery and resumed; recovery took **about 10 s**; beach ball interactions worked after the migration; the original host reconnected as a regular player. |
| B12 | PASS | Voice after host migration and reconnection. |
| B13 | PASS | Host global mute works and blocks intercom and radio transmission and the local recording station. |
| B14 | PASS | A kicked player could not rejoin the otherwise joinable active match, including repeated attempts. |
| B15 | PASS | End Session returned both computers to the main menu. |
| B16 | Not reported | — |
| B17 | Not reported | — |
| B18 | Not reported | No laptop sign-in observation or log; the sign-in timeout question stays open (networking.md). |

### F8 developer key (closure investigation)
No reproducible defect. F8 is handled by `DevTools` (`ui/dev_tools.gd`), which exists only when the game starts with `-- --dev-tools` (the flag after `--`), and acts only on a **client** in a session that is not already recovering (on the host it shows "DEV: interruption needs a client in a session."). Automated checks (2026-12-04): new ENet pair `devkeys` (`host_devkeys` + `client_devkeys`, full app + `--dev-tools`) presses the real keys through `Input.parse_input_event`: client F8 → reconnecting → reconnected; host F8 → refused with the notice; host F9 → simulated crash, rejoin record kept, the client takes over at epoch 1: PASS. `session_ui` and `session_private` now also check that no developer keys exist without `--dev-tools`: PASS. Exported v0.0.4 exe started from Windows PowerShell 5.1 with `.\MFT.exe -- --dev-tools`: log "Development test tools enabled" (PowerShell passes `--` through unchanged); with the flag before `--` (`MFT.exe --dev-tools`) or from a double-click/shortcut the tools stay off. Likely causes (unconfirmed; the playtest setup is not observable here): the game was started without `-- --dev-tools`, F8 was pressed on the host, or the laptop's F8 is a hardware key (Fn+F8). How to confirm next time: F3 shows a `Dev tools: ON` line and the log contains `[dev] Development test tools enabled`.

### Carried to Batch 06 (not human-tested; do not mark as passed)
- B4: automatic reconnection after a temporary interruption without restarting the application (client: `.\MFT.exe -- --dev-tools`, then F8 on the **client** — Fn+F8 on laptops where F8 is a hardware key — or Wi-Fi off ~10 s and on).
- B5: reserved-player reconnection when ordinary late joining is disabled.
- A5: visual check of the voice chat setup (certificate repair) dialogs (F7 preview); A4: F3 visual check.
- Part C: group recovery and every test with three or more players, plus validating connection-quality-based host selection (recovery.md "Host selection").
- Not reported above (A1, A3, A6, B1, B16–B18): recheck when convenient; not marked passed.
