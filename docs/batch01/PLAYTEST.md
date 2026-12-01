# Batch 01 — Human playtest checklist

Build: `build\windows\` on the desktop (exported from `MFT-01-PG` with the real EOS credentials). Two PCs: **Desktop (D)** and **Laptop (L)**. Record each item as PASS / FAIL / NOT RUN in the table at the end.

## Setup
1. Copy the **whole** `build\windows` folder (MFT.exe, MFT.pck and the DLLs) to the laptop, e.g. by USB stick. Nothing else is needed: no Godot, EOS SDK, credentials file or Epic account.
2. First launch on each PC: if Windows SmartScreen says "Windows protected your PC" (the exe is unsigned), click *More info → Run anyway*. If the firewall asks, allow access on private networks.
3. If the window stays black on the laptop, close it and start `MFT.exe --rendering-method gl_compatibility` from a terminal in that folder, then note it in the results.
4. Both PCs need internet access. They do not need to be on the same network.

## Diagnostics to collect when something fails
- Press **F3** and screenshot the overlay on **both** PCs.
- Log file: `%APPDATA%\Godot\app_userdata\MFT\logs\godot.log` (the newest file in that folder). It contains no credentials or chat text.
- Note the time, the lobby code, which PC was host, and the exact message shown.

## Tests (expected results in italics)
| # | Steps | Expected |
| --- | --- | --- |
| 1 | Launch MFT on D and L. | *Main menu shows "MFT", "Version 0.0.1 · network protocol 1"; status line turns to "Online (EOS) · Player ID …" within ~10 s; Host/Join become enabled.* |
| 2 | Press F3 on both; compare "Local player ID". Close and relaunch D; compare again. | *IDs differ between D and L. D's ID is the same after relaunch.* |
| 3 | Set names "Desk" on D and "Lap" on L (type, press Save). Try a 1-letter name. Relaunch D. | *"Saved as …"; 1 letter → error message + error sound, name unchanged. Name kept after relaunch.* |
| 4 | Listen in the main menu; hover and click buttons; open Settings. | *Quiet looping menu music; soft hover tick; click sound; no doubled sounds; music does not restart when changing screens.* |
| 5 | Settings: Music 0%, Interface 30%; close; relaunch. | *Music silent immediately; click sounds quieter; values kept after relaunch.* (Restore afterwards.) |
| 6 | D: Host Game → Public, capacity 4 → Create. L: Join Game (Refresh after ~10 s if empty). | *D shows the lobby screen with a 6-character code. L's list shows the lobby: host "Desk", 1/4, Waiting, Compatible, Ping "n/a".* |
| 7 | D: leave; Host Game → Private → Create. | *Lobby says "Private lobby".* |
| 8 | L: Refresh the browser a few times over ~20 s. | *The private lobby never appears.* |
| 9 | L: type D's private code (any case, dashes/spaces allowed) → Join by Code. | *L enters the lobby; both rosters show Desk (host) and Lap.* |
| 10 | D: Copy Code; paste it into Notepad. In the lobby, select the code text with the mouse. | *Pasted text equals the code; the field is selectable but not editable.* |
| 11 | Send messages both ways; send 7 messages very fast from L. | *Messages appear on both with sender names; join message shown; notification sound for others' messages; L gets "sending messages too quickly".* |
| 12 | Toggle Ready/Unready on each side. | *Both rosters update within a second. D's Start is enabled only when both are ready. L has no Start button.* |
| 13 | Both ready → D: Start Match. | *Both show "Loading match" with per-player status, then the gray room. Music stops.* |
| 14 | In the room: move the mouse on L; watch L's avatar from D (and vice versa). Check F3 ping. | *The other player's avatar (capsule with visor) turns as they look around — that is live peer-to-peer data. F3 shows a ping in ms. No name tags above heads.* |
| 15 | D: Escape → Copy the lobby code; paste in Notepad. | *Cursor appears; code copied.* |
| 16 | While D's Escape menu is open, L keeps looking around. | *D still sees L's avatar turning (the game does not pause).* |
| 17 | Return to lobby: (a) new private lobby with both players, L: Leave Lobby → confirm. | *L returns to the main menu; D sees "Lap left." and 1 player.* |
| 18 | Start a match again with both; L: Escape → Leave Match → confirm. | *L to main menu; D stays in the room (roster now 1).* |
| 19 | L: Join by code with an unused code, press Cancel during "Joining lobby". Also join, then press Cancel during "Loading match" (D starts while L cancels). | *Cancel returns to the main menu at once, no error dialog afterwards; L can host or join again.* |
| 20 | L: Join by Code with `ABC` and with `ZZZZZZ`. | *`ABC`: inline "Lobby codes have 6 characters." `ZZZZZZ`: error dialog "That lobby no longer exists or the code is wrong." (or a timeout message), back to main menu.* |
| 21 | (a) In a lobby with both, D: Leave Lobby. (b) In a match, close D's window via Task Manager (End task). (c) On L before launching: disconnect the internet, launch, then reconnect and press Retry. | *(a) L: "The host closed the session." (b) L within ~15 s: "Connection to the host was lost." (c) Status shows a connection error with Retry; Retry signs in once online.* |
| 22 | After each failure above, press OK. | *Main menu, Host/Join usable, no stuck screen.* |
| 23 | During a lobby and a match, review F3 on both PCs. | *FPS, provider EOS, state, connection, lobby code, players, local ID, peer ID (host 1, client a large number), host name + ID, ping; packet loss "not measured".* |

Optional (more players): repeat 6, 9, 12, 13 with 3–4 PCs. Each PC gets its own identity automatically.

## Known limits for this batch
- Several instances on the **same** Windows user share one EOS identity (Windows Credential Manager), so local multi-instance EOS tests need a second Windows account or PC.
- Late joining, reconnection and host migration are later batches: joining a running match is refused, and host loss returns everyone to the menu.
- Only Master/Music/Interface volume exist; graphics and controls settings arrive in Batch 05.

## Results
| # | Result | Notes |
| --- | --- | --- |
| 1–23 | HUMAN TEST REQUIRED | |
