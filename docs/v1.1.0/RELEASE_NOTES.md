# MFT 1.1.0 — Parties, Teams, Colours, Nameplates and Display

**MFT 1.1.0 is a backward-compatible template improvement** of MFT 1.0.0 (CLAUDE.md §11). Every new system is reusable, configurable in Project Settings and can be switched off; the original 1.0.0 behaviour stays available. MFT is still a template, not a game: what teams mean in play (scoring, friendly fire, objectives, victory) stays in each game.

**Version:** 1.1.0 · **network protocol 5** (1.0.x builds use protocol 4: the two cannot see or join each other's lobbies). Godot 4.7.2 (GDScript, Forward+ D3D12, Jolt) · EOSG 2.3.1 · EOS SDK 1.19.1.2. The `v1.0.0` tag and release are unchanged.

## New
- **Parties (lobby):** create, invite, accept or decline (invitations expire), leave, leader removes members; leadership passes to the earliest connected member when the leader leaves or disconnects; configurable size (`parties/*`). Limited to the current session (no friends list or cross-lobby matchmaking).
- **Teams (lobby):** up to ten teams with configurable names, capacities and colours; manual selection, automatic assignment that keeps parties together, optional balancing, host assignment; ready needs a team (`teams/*`). Kept through match loading, return to lobby, late joining, reconnection and host transfer or migration.
- **Player skin colours:** ten default colours (replaceable `SkinPalette`), optional duplicate prevention, optional team colour override, automatic, original neutral shades or one uniform neutral look (`appearance/*`). Applied only to each character model's own material instances; the interface stays grayscale and shows colour names as text.
- **Team and party text chat:** channels next to global chat (lobby selector; in game Tab or `/g`, `/t`, `/p`). The host checks every line and delivers team and party lines only to current members. **Voice is unchanged:** lobby voice stays global, in-game voice stays proximity; no team, party or private voice.
- **Player nameplates** (on by default): the synchronized player name above other characters; grayscale, camera-facing, follow crouching, hidden behind walls and closed doors, beyond a maximum distance and for away players; visibility mode all / teammates / opponents / disabled; distance, offset, size, scaling, fading, occlusion and the own plate in third person are configurable (`nameplates/*`). Names only: never health, ranks or other combat data. Computed locally, no extra network traffic. **The earlier template rule that prohibited nameplates was removed in 1.1.0.**
- **Display settings:**
  - every practical window size for 4:3, 5:4, 3:2, 16:10, 16:9 (up to 7680 × 4320), 21:9 (up to 5120 × 2160) and 32:9 (up to 7680 × 2160), plus the monitor's own size, limited to the selected monitor;
  - native (desktop) resolution detection per monitor, monitor selection, monitor changes noticed while the Video page is open;
  - Windowed, Borderless and Fullscreen; a resized window keeps its custom size;
  - a Fullscreen Resolution choice that renders the 3D view at a lower size on large monitors;
  - fallbacks for missing monitors, oversized or invalid saved values; the 15-second confirmation with automatic rollback;
  - F3 shows the desktop, window and 3D render sizes.
- **Interface:** every screen checked at 16:9, 16:10, 4:3, 5:4, 21:9, 32:9 and 640 × 360; the F3 overlay uses two columns and shrinks its text to fit.
- **Developer recipes** for co-operative, free-for-all, team-based, no party/team, anonymous and original 1.0.0 setups: `docs/features/template_guide.md` "Group configuration recipes".

## Compatibility
- Protocol 5: new RPCs (groups state and requests, chat channels) and a changed chat request. Mixed 1.0.x and 1.1.0 sessions are refused at the browser, at the join handshake and for snapshots.
- Settings files from 1.0.0 load unchanged; the new `video/fullscreen_resolution` defaults to native and the saved skin colour is added on first use.
- Games made from 1.0.0 are not affected; they may port 1.1.0 systems by hand (and must then take the protocol change with them).

## Validation (automated, one PC)
- **Regression:** full ENet regression 31/31 PASS (adds a three-instance groups session), 50 unit tests, every script compiles (147 files); windowed input-gating (63), display (44 checks, with a real second monitor) and interface-layout checks (140 screens and window shapes) PASS; real EOS sign-in, lobbies, P2P, browser and voice probes PASS.
- **Groups:** three game instances over local ENet: automatic teams and distinct colours on every peer, capacity and colour refusals by the host, party invitation and team move, member-only team and party chat, everything kept into the match and shown on every character model, leadership after the leader's crash, everything kept through a host transfer. Unit tests cover every party, team, balancing, colour, chat and packet rule.
- **Nameplates:** names, position above the head while crouching, sprinting and jumping, camera-facing grayscale text, wall and door occlusion, distance limits, scaling and fading, every visibility mode, away players, long names; after late join, reconnection, kick, host transfer and crash migration, and none left after leaving.
- **Eight simulated players** (one PC, local ENet) with teams, colours and nameplates on: PASS, with network and frame costs comparable to 1.0.0; seven visible nameplates cost about 0.15 ms per frame.
- **Visual checks:** the lobby with teams, colours and a party, a nameplate, the Video page and the F3 overlay were inspected in screenshots; the other screens and window shapes were checked automatically, not by eye.
- Details: `docs/v1.1.0/TESTING.md`. Bugs found during development were fixed (TESTING.md "Failures found and fixed"); no release-blocking defect is known.

## Not tested (deferred to the next game's development)
Manual testing was not required for this release (owner's brief). Not performed:
- real EOS sessions between computers with parties, teams, colours, team/party chat and nameplates; three to eight real players and eight-player performance on real hardware;
- physical 1440p, 4K, 8K, ultrawide and super-ultrawide monitors (the list logic is tested for them; this PC has two 1920 × 1080 monitors), DPI scaling above 100 %, mixed-DPI monitors, plugging a monitor in while the game runs;
- people judging nameplate readability on large and small monitors;
- everything still deferred from 1.0.0 (`docs/batch06/PLAYTEST.md` "Deferred after MFT 1.0.0").

## Known limitations
- The fullscreen modes never change the Windows display mode: Fullscreen Resolution lowers only the 3D render size; the interface is always drawn at the monitor's size. "Native" is the monitor's current Windows resolution (a panel's maximum cannot be read when Windows runs it lower). No refresh-rate setting.
- In a window, Windows shows frames at the fastest connected monitor's rate when V-Sync is on (seen with a 60 Hz and a 240 Hz monitor).
- Parties and teams change only in the lobby; party membership lasts only for the session.
- Nameplate occlusion checks two lines of sight (the head and the plate position) against world geometry ten times per second: a player visible only below the head loses the plate; props that are not world geometry (the ball, players) do not hide it.
- Everything accepted for 1.0.0 still applies (join-order host selection, recovery timing, peer-hosted trust; `docs/batch06/PLAYTEST.md`).

## Files (`MFT-v1.1.0-Windows.zip`)
Top-level folder `MFT-v1.1.0-Windows/` with: `MFT.exe`, `MFT.pck`, `EOSSDK-Win64-Shipping.dll`, `libeosg.windows.template_release.x86_64.dll`, `xaudio2_9redist.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`, `msvcp140.dll`.
Exported from the merged `main` commit tagged `v1.1.0`; its size and SHA-256 are given on the GitHub release page (also attached as `.sha256`). Every DLL dependency is available on clean Windows 10/11 x64.

## Install and run
1. Extract the whole folder; don't run it from inside the ZIP.
2. Run `MFT.exe`. SmartScreen (unsigned exe): More info → Run anyway. Allow network access if Windows Firewall asks.
3. Microphone: Windows Settings → Privacy → Microphone → "Allow desktop apps to access your microphone".
4. Settings, player name and EOS identity are shared with earlier builds (`%APPDATA%\Godot\app_userdata\MFT`).
5. Logs: `%APPDATA%\Godot\app_userdata\MFT\logs` (no credentials, voice or lobby codes; they do contain player names and EOS user IDs).

## Credentials
The build contains only MFT's restricted EOS game-client configuration, packed inside `MFT.pck`. The ZIP has no standalone credentials or key file. A game made from MFT must use its own EOS project.

## Getting started
`git clone --branch v1.1.0 <MFT repository URL> <GameFolder>`, then `docs/features/template_guide.md`. Records: `docs/v1.1.0/` (brief, status, testing record, these notes).
