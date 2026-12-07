# Batch 03 — Human playtest checklist

Build (round 6, final): `v0.0.3-batch03-playtest6` → `MFT-v0.0.3-Batch03-Windows-r6.zip` (replaces rounds 1–5; same version 0.0.3 and network protocol 3, but **use r6 on both PCs**). It cannot join Batch 01/02 builds.

**Batch 03 is completed and human-approved (owner, 2026-12-03)** on the round 5 two-PC results ("Results" below). No further Batch 03 playtest is required. The open human checks are carried into Batch 04 and Batch 06 (sections below).

**Desktop (D)** and **Laptop (L)**. Part A needs one PC. Part B needs both. Part C (three or more players) is **deferred to Batch 06**. Record each item as PASS / FAIL / NOT RUN; for FAIL, add what you saw.

## Round 6 — final corrections (optional look, not required)
The round 6 build only changes two things; neither has been human-tested:
- **F3:** the line under the version now reads `FPS: … | Ping: … ms | Packet loss: …%` in a larger font. On the host it shows the highest client's values; "measuring…" for the first few seconds.
- **Voice chat setup:** the certificate repair now appears as a short **Voice chat setup** dialog (Enable Voice Chat / Not Now), then **Voice chat ready** (Restart Game) or, if Windows cannot fetch the certificate, Retry / Details / Continue Without Voice. It only appears on a PC that lacks the certificate: the laptop has it now, so it will normally not be seen again.

## Carried into Batch 04 (owner decision, 2026-12-03)
Two PCs over EOS (D host, L client). Automated tests already cover the logic; these are the missing human observations.

| # | Steps | Expected |
| --- | --- | --- |
| H1 | **Radios (B12):** start a match. **South radio:** go to the far south of the map, to the start of the voice range lane (a straight line of floor marks); the radio is a floor-standing pedestal with a small light, and the **Radio demonstration** sign is beside it (west). **North radio:** north side of the arena, about 8 m east of the north door and its lamp switch, on the arena side of that wall. D at one radio, L at the other: aim at it, **hold E** and talk; release. Both directions. Then L walks away from the north radio while D talks. | *Each hears the other with a band-limited "radio" sound from the radio's position, at any distance between the radios; releasing E stops it at once; walking away from the radio makes it quieter.* |
| H2 | **Host global mute (B8):** D: Tab → L's row → **Mute for All** (confirm). L talks. Then **Unmute for All**. | *L gets "The host muted your voice for everyone." and the HUD shows "Muted by the host"; D hears nothing from L; after unmute L is heard again and gets a notice.* |
| H3 | **Admin mute through devices:** while L is muted for all, L holds E at an intercom (or radio) and talks; D listens at the paired one. Then unmute and repeat. | *Nothing from L through the device while muted; heard through it after unmute.* |
| H4 | **Kicked-player exclusion (B16):** in the **lobby** (late joining in a running match is a Batch 04 feature): D: the lobby's **Players** button → L's row → **Kick** (confirm). L tries to rejoin the same lobby with the code and from the browser. Then D hosts a new lobby and L joins it. | *L's rejoin is refused: "You were removed from this session and cannot rejoin it." L can join the new lobby (no permanent ban).* |
| H5 | **End Session (B18):** in a match D: Tab → **End Session** (confirm). | *L: "Session ended — The host ended the session." and the main menu; D on the main menu; both can host/join again; the microphone is released.* |

### Owner results reported in the Batch 04 brief (2026-12-04)
Human PASS (owner, desktop + laptop over EOS, Batch 03 build): **H1** North and South radios; **H2** host global mute and unmute; remote voice routing; individual voice volume; local mute; host kick (the kick itself; the rejoin attempt is H4); Restart Match; Return Everyone to Lobby.
Still outstanding, moved to the Batch 04 playtest (`docs/batch04/PLAYTEST.md`): **H3** administrative global mute through intercoms and through radios (two separate checks); **H4** kicked-player session exclusion, now in an otherwise joinable **active match** (late joining exists since Batch 04); **H5** the explicit End Session action; visual check of the simplified **Voice Chat Setup / Voice chat ready** dialogs; visual check of the improved **F3** overlay. Not claimed as passed.

## Deferred to Batch 06 (three or more players)
Part C below (C1–C11: vote-kick initiation and resolution, the 50 % approval threshold, tied votes, cooldowns, group moderation, local mute with three players), plus multiple simultaneous speakers, multi-player voice routing (several talkers, intercoms with more than two players) and eight-player performance and stability. None of these has been human-tested.

## Round 5 — voice certificate on the laptop, then two-PC voice (about 20 minutes) — done, PASS (results below)
Round 4 result: the desktop's voice self-test passed; the **laptop's failed** because its copy of Epic's software rejected the security certificate of Epic's voice server ("unable to get local issuer certificate"). Epic's voice servers use Amazon certificates, which a Windows PC trusts through one of two root certificates: **Amazon Root CA 1** or **Starfield Services Root Certificate Authority - G2**. Windows adds them by itself only when a Windows program meets them, and the voice part of Epic's software cannot make Windows do that. The laptop most likely has neither. **R1 checks that without changing anything.** This build:
- names the cause in the lobby, the self-test and F3;
- checks which root certificates Windows has;
- offers **Repair voice certificate**, which asks Windows to fetch the missing root through its own update mechanism. This is Epic's documented fix. MFT installs nothing itself.

Do the steps in order and **keep the laptop unchanged until R1 is noted**.

| # | Steps | Expected |
| --- | --- | --- |
| R1 | **Laptop, read-only check (nothing changes):** Start menu → type `PowerShell` → open *Windows PowerShell* (not as administrator). Paste this line and press Enter: `Get-ChildItem Cert:\LocalMachine\Root, Cert:\LocalMachine\AuthRoot, Cert:\CurrentUser\Root \| Where-Object { $_.Subject -match 'CN=Amazon Root CA 1,\|CN=Starfield Services Root Certificate Authority - G2' } \| Format-Table PSParentPath, Subject, Thumbprint -AutoSize`. Then paste `Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\SystemCertificates\AuthRoot' -ErrorAction SilentlyContinue \| Select-Object DisableRootAutoUpdate` and press Enter. Copy both outputs (a screenshot is fine). Run the first command on the desktop too, for comparison. | *Laptop: probably **no rows** (neither root present). Desktop: a `Starfield Services Root Certificate Authority - G2` row in `AuthRoot`. Second command: **no output** means Windows may fetch roots by itself; `1` means a policy has turned that off (R3 c).* |
| R2 | **Laptop, self-test:** extract the r5 ZIP, run `MFT.exe -- --voice-selftest`, wait about 20 s. | *Expected on the laptop: **FAIL**, with `FAIL Windows root certificates for Epic's voice service (Amazon Root CA 1 missing, Starfield Services Root CA G2 missing …)` and `FAIL voice room connected (Voice can't connect: Windows on this PC is missing the root certificate …)`. The dialog offers **Repair voice certificate**. If the self-test **passes**, the laptop already has a root now: go to R4.* |
| R3 | **Laptop, repair:** in the FAIL dialog choose **Repair voice certificate**, read the explanation, choose **Repair**, and wait up to 30 s. | *"Windows now has a root certificate that Epic's voice service uses (…). Restart MFT to connect voice." Then choose **Restart MFT**: the self-test runs again and shows **PASS** (beep). Run R1's first command again: a row should appear now.* If the repair says **"Windows did not add the missing root certificate (…)"**, note the text in brackets, then: **(a)** Windows Settings → Update & Security → Windows Update → *Check for updates*; install everything, restart, run R2 again. **(b)** If R1's second command showed `1` (a policy turned off root updates; usually set by a company or by a "privacy/tweak" tool), stop and tell Claude: changing that is a Windows security setting and the owner's decision. **(c)** Last resort, only with the owner's decision (administrator rights, changes which certificates the whole PC trusts): see "Manual root certificate installation" below. |
| R4 | **Two-PC voice:** run `MFT.exe -- --eos-log=verbose` on **both** PCs. D: Host Game → **Public** → Create. L: Join Game → pick the lobby in the browser. Wait 30 s; press **F3** on both; screenshot. D counts aloud 1–20 while L is silent, then L counts. | *F3 on both: `EOS voice room: connected`, the same `EOS room #xxxxxxxx`, `others in room 1`; `Voice certificates:` shows at least one root **present** on both. Each hears the other.* |
| R5 | **Then round 4's W5–W8** below (nearby in a match, push-to-talk, microphone after device changes, quick regressions). | *As written there.* |

**Reading a voice failure (lobby text, self-test or F3, round 5):**
| Shows | Meaning and next step |
| --- | --- |
| "Voice can't connect: Windows on this PC is missing the root certificate …" | The certificate problem: R3. |
| `Voice certificates:` at least one root **present**, but the certificate message stays | Restart MFT (Epic's software may have read Windows' list before the repair). If it stays after a restart: send the logs. |
| `voice server check untrusted` while a root is present | Something on this PC intercepts secure connections (for example an antivirus "HTTPS/web scanning" feature or a company proxy). Note the security program's name and tell Claude. **Do not turn the protection off.** |
| "Epic's voice server could not be reached (a firewall, proxy, security program or network …)" | A network or firewall problem, not a certificate: try another network (for example a phone hotspot) and note the result. |
| "EOS has not started joining the lobby's voice room" / "EOS gives no voice room" | A lobby or room membership problem: leave the lobby and join again; send both logs. |
| "this PC is offline for Epic's services" | The internet connection. |
| `Microphone:` line or HUD "Microphone problem / silent" | A microphone problem (separate from the network): see W7. |

**Manual root certificate installation (owner's decision only; not done by MFT or Claude):** use this only if the repair and Windows Update fail.
- **Official source:** Amazon Trust Services, https://www.amazontrust.com/repository/ (table "Root CAs"). Take the **DER** file of *Starfield Services Root Certificate Authority - G2*, or of *Amazon Root CA 1*. Microsoft's root program trusts both.
- **Verify before installing:** double-click the file → *Details* → *Thumbprint*. For Starfield Services G2 it must be `925a8f8d2c6d04e0665f596aff22d863e8256f3f` (verified on the desktop's store, whose key matches Amazon's published key hash). After installing, MFT's F3 `Voice certificates:` line confirms the key: it shows "present" only for the genuine root.
- **Install:** *Install Certificate* → *Local Machine* (administrator) → *Place all certificates in the following store* → *Trusted Root Certification Authorities*.
- **Implications:** every program on the PC will trust certificates issued under that root. It is a public root that Windows already trusts by default on PCs that have fetched it.
- **Undo:** run `certlm.msc` → Trusted Root Certification Authorities → Certificates → delete it.

**Evidence to send:**
- R1 outputs (laptop and desktop);
- the self-test text before and after the repair;
- the repair message;
- F3 screenshots from R4;
- the newest `godot*.log` from **both** PCs, right after the test (Win+R → `%APPDATA%\Godot\app_userdata\MFT\logs`).

The log has `[eos] Windows root certificates for Epic's voice service …`, `Voice server certificate check …` and `Voice certificate repair …` lines. It never contains credentials, tokens, chat text, device names or audio. MFT's own lines contain lobby codes, so share it privately.

## Round 4 — voice room and microphone retest (desktop + laptop, about 25 minutes) — superseded by round 5 (W5–W8 still apply)
Round 3 result: the laptop (joining player) was **never connected to the lobby's voice room** by Epic's voice service, so nobody could hear anybody; and both microphones went silent after device changes. **The microphone problem is found and fixed** (STATUS.md "Round 4"). **The voice room cause is not confirmed yet:** round 3 threw away Epic's own log messages, which explain why a voice room does not connect. Round 4 writes them into MFT's log (`[eos-sdk]` lines) together with a clock check, so this test either works or shows the reason. Use **headphones**. Do the steps in order; the rest of Part B stays suspended until W3 works.

Starting MFT with an option: open the extracted folder in Explorer, click the address bar, type `cmd` and press Enter; in the black window type the command (for example `MFT.exe -- --eos-log=verbose`) and press Enter.

| # | Steps | Expected |
| --- | --- | --- |
| W0 | **Clocks, both PCs (do not change anything yet):** compare the Windows clock (bottom right) with a phone. Open Windows Settings → Time & Language → Date & time and note whether "Set time automatically" and "Set time zone automatically" are on and which time zone is shown. | *Write down both PCs' clock, time zone and the two switches. The laptop showed a time 3 h earlier than the desktop in round 3; leaving it as it is for W1–W3 shows whether it matters.* |
| W1 | **Self-test, each PC:** `MFT.exe -- --voice-selftest`, wait about 20 s. | *A short beep and **Voice self-test: PASS**.* If FAIL on one PC: note the first failed check; continue. |
| W2 | **Lobby voice room:** start `MFT.exe -- --eos-log=verbose` on **both** PCs. D: Host Game → **Public** → Create (the round 3 path). L: Join Game → pick the lobby in the browser. Both accept the microphone notice (voice activation). Wait 30 s, press **F3** on both and **screenshot F3 on both**. | *F3 on both: `Voice: connected`; `EOS voice room: connected · receive registered · others in room 1`; the line `EOS room #xxxxxxxx · … · EOS join notifications 1 · room events 1, connected … · network online · clock within 5 s of Epic` shows the **same #xxxxxxxx on both PCs**.* |
| W3 | **Hearing in the lobby:** D counts aloud 1–20 while L is silent, then L counts while D is silent. | *Each hears the other. On the talker's F3 "sent" and its "with sound" rise while talking; on the listener's F3 that player's line shows rx rising and **"with sound" rising while they talk**.* |
| W4 | **If W2/W3 failed on L (voice room not connected):** (a) screenshot F3 on L. (b) On L: Leave the lobby and join again (Epic tries the voice room again only on a new join); wait 30 s; F3 again. (c) Only if the `clock …` part of F3 on L (or the log's "Clock check" line) says **more than 2 min ahead/behind**: turn on "Set time automatically" and press *Sync now*, restart MFT on L with `-- --eos-log=verbose`, join again, F3 again. (d) *(optional)* Connect L to a phone hotspot, restart MFT, join again. (e) **Collect the logs of both PCs** (below) and stop here. | *Note which of (b)–(d) made voice work, if any.* |
| W5 | **Nearby in a match:** D starts the match. Stand face to face and talk; walk about 30 m apart; then one goes behind a closed door. | *Clear voice nearby, quieter with distance, muffled behind the closed door, coming from the talker's direction.* |
| W6 | **Push-to-talk:** both: Escape → Settings → Voice → *Transmission*: Push-to-talk. Talk without T (not heard), hold **T** and talk (heard), release. Then back to Voice activation. | *Heard only while T is held; "Transmitting" top right only then.* |
| W7 | **Microphone after device changes (each PC, the other player listens):** Settings → Voice → *Microphone*: choose your microphone **by name**, talk; choose **Default**, talk; choose the named one again, talk. Then Settings → Audio → *Output device*: choose another device and back to your headphones; talk again. Pause 10 s without talking, then talk. | *After every change the Microphone input meter moves when you talk and the other player hears you within about 1 s. No "silent" message while you talk or during the 10 s pause. "Microphone silent (muted?)" appears only if the microphone really is muted (e.g. the headset's mute switch).* |
| W8 | **Quick regressions (one PC):** Microphone Off mode (nothing sent, HUD says so); Microphone test and Calibrate (meter moves, nothing sent); recording station (record, play, loop, 30 s limit); in-match chat (Enter); Tab Player Stats. | *As in round 2/3; nothing changed there.* |

**Reading a voice room failure (W2), on the PC that is not connected (usually L):**
| F3 or log shows | Meaning |
| --- | --- |
| `EOS join notifications 0` and no "EOS is joining a voice room" log line | Epic never tried to put this PC into the voice room: send both logs |
| "EOS is joining a voice room", then `[eos-sdk] … Warning` / `Error` lines or `Conference End. ResultCode=[…]` | Epic tried and failed: the `[eos-sdk]` lines say why (signaling, media or network) |
| different `#xxxxxxxx` on the two PCs | the two PCs are in different voice rooms |
| `clock … ahead/behind Epic` by more than 2 min | this PC's clock is wrong: W4 (c) |
| `network offline` / `disabled` | EOS thinks this PC is offline |
| connected on both, `others in room 1`, still silent | use the round 3 table below |

**Evidence if voice still fails:** the newest `godot*.log` of **both** PCs right after the test (they now include `[eos-sdk]` lines: Epic's own messages without tokens, addresses or the lobby code), the F3 screenshots of both PCs, the W0 notes, and which W4 step changed anything.

*Optional, for later rounds:* a second local Windows account on the desktop (Settings → Accounts → Family & other users → Add someone else) would let Claude run a second Epic identity on one PC for a lobby voice test without the laptop; it needs you to create the account and type its password when asked. Not needed for this round.

## Round 3 — network voice retest first (desktop + laptop, about 20 minutes) — superseded by round 4
In the round 2 two-PC test nobody heard the other player (BUG-001). **The root cause is not identified yet**: every part that one PC can test works on the desktop (STATUS.md "Round 3"). Round 3 adds a one-PC network voice self-test and detailed F3 voice counters so this test shows exactly where the voice stops. **Run V1–V3 before anything else; the rest of Part B stays suspended until two-PC voice works.** Use headphones.

Starting MFT with an option: open the extracted folder in Explorer, click the address bar, type `cmd` and press Enter; in the black window type the command shown (for example `MFT.exe -- --voice-selftest`) and press Enter. Close MFT before the next step.

| # | Steps | Expected |
| --- | --- | --- |
| V1 | **Self-test, on each PC (D and L):** `MFT.exe -- --voice-selftest`. Wait about 20 s. Do not touch anything. | *MFT signs in, creates a private test lobby, you hear a short beep, and a dialog says **Voice self-test: PASS** with a list of checks (signed in, voice room connected, tone sent, stream delivered, tone returned with sound, played, Voice bus produced sound). It then returns to the main menu. The microphone is not used.* If FAIL: screenshot the dialog and send the log; continue with V3 anyway. |
| V2 | *(optional)* **Echo with your real microphone, on each PC:** `MFT.exe -- --voice-echo` → Host Game → Private → Create → accept the microphone notice (voice activation) → talk. Press F3. | *You hear yourself about a quarter of a second late (the EOS voice server sends your own voice back). F3 shows `ECHO TEST`, "sent" rising while you talk and "with sound" rising on the "you (echo)" line.* |
| V3 | **Two-PC lobby voice:** start MFT normally (no option) on both. D: Host Game → Private → Create. L: join with the code. Both accept the notice (voice activation). Wait 10 s, then press **F3** on both. D counts aloud from 1 to 20 while L stays silent; then L counts while D stays silent. **Screenshot F3 on both PCs while the other one is counting.** | *Both hear each other. F3 on both: `Voice: connected`; `EOS voice room: connected · receive registered · others in room 1`; the other player's line `EOS: in room, audio enabled, rx …` with rx rising (about 100 per second, also in silence: normal) and **"with sound" rising while that player talks**, `playback: global playing`; `Voice output: … peak` moves; on the talker's PC "sent" rises while talking.* |
| V4 | If V3 passes: push-to-talk (B6), then Part B from B2. If V3 fails: stop, collect the F3 screenshots and the newest log of **both** PCs (below). | |
| V5 | **Named microphone (BUG-002), laptop:** Settings → Voice → *Microphone*: choose the laptop's microphone **by name** (not "Default"); talk and watch *Microphone input*; then choose each other listed device once and finally the one you use. | *A working named microphone moves the meter like "Default" does. A device that cannot be opened switches back to the system default within about 2 s with a message naming it ("could not be opened, so the system default microphone is used instead"); a device that only delivers silence stays selected with a message suggesting "Default". Nothing crashes or hangs.* Note the exact message and device type (USB, headset, built-in). |

**Reading a V3 failure** (look at the listener's PC unless stated):
| F3 shows | Meaning |
| --- | --- |
| `Voice error:` or `EOS voice error:`, room not "connected", or "receive REFUSED" | the voice room failed on that PC (note the message) |
| V1 failed on one PC at "stream delivered" or "tone returned" | that PC or its network cannot exchange audio with the EOS voice servers (firewall, VPN, security software or a network that blocks voice traffic) |
| talker's "sent" stays 0 while talking | nothing leaves the talker's PC: read the talker's `Voice:` line (mode, outgoing state, microphone) |
| "others in room 0" on either PC | the two players are not in the same voice room |
| others in room 1, the talker's "rx 0" | EOS delivers nothing from that player |
| rx rising, "with sound 0" while the other player talks | EOS delivers only silence from that player |
| "with sound" rising but playback "stopped", gain 0.00, "muted by you/by the host", or Voice bus 0 % | playback on the listener's PC (volume, mute) |
| "with sound" rising, playback playing, Voice output peak moving, still silent | Windows output device or headphones (Settings > Audio output device) |

## Round 2 — rechecks (one PC, about 10 minutes)
The owner's solo playtest (round 1) passed most of Part A (see "Results"). Round 2 fixed the four solo findings; recheck these when convenient (they do not need voice). Round 3 also removed the key hints at the bottom of the match screen (UI-001): check that no W/A/S/D or sprint hint appears, while interaction prompts, signs, chat, stamina and the crosshair still do.

| # | Steps | Expected |
| --- | --- | --- |
| R1 | **In-game chat (C01):** in a match press **Enter**, type a message, press Enter. Wait ~15 s. Press Enter again, then **Escape**. | *Bottom-left: a dark chat box with an input line appears; your typed text is visible; after Enter your message appears in the box; ~10 s later the history fades out; Enter shows the history again; Escape closes chat without the escape menu. W/A/S/D/Space/T/E/V do nothing in the game while typing.* |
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
- Press **F3** on **both** PCs and screenshot the overlay. Round 4 adds `Microphone:` (selected, in use, data flowing, level, chunks with sound), `Audio output:` and `EOS room #… · EOS join notifications · room events · network · clock` lines. Voice lines (round 3): `Voice:` (voice channel, microphone status, device, input level, mode, outgoing state), `Voice network` (frames sent, received, with sound), `EOS voice room` (connected, other participants), one line per other player (in the room, frames received and with sound, playback), `Voice output` (volume and measured output), `Voice error:` / `EOS voice error:` / `Voice problem:` (only when something is wrong), `Acoustics:` (your acoustic zone, active sound sources), `Admin:` (host or player, muted players, running vote). The lobby code is always masked there.
- Log files: Win+R → `%APPDATA%\Godot\app_userdata\MFT\logs` → newest `godot*.log` (copy right after a failure; Godot keeps the 20 newest, so do not run other test builds first). Useful lines: `[eos-sdk]` (round 4: Epic's own messages, e.g. `LogEOSRTC` voice room join and its result), `[voice]` (channel state, microphone start/stop/device/problems, mute changes, room notifications, a `Voice stats:` counter line every 10 s), `[voice-test]` (self-test), `[eos]` (lobby, RTC voice room, kicks), `[session]` (joins, leaves, removals, restart, return to lobby, end), `[online]`. Logs never contain audio, chat text or credentials; they contain IDs and the lobby code, so share them privately.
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

Round 2 (owner, desktop + laptop, 2026-12-03, build `v0.0.3-batch03-playtest2`):

| # | Result | Notes |
| --- | --- | --- |
| B1 | PASS (connection) | Both PCs joined the session |
| B2 / B6 voice | **FAIL (BUG-001)** | Nobody heard the other player (voice activation tried); both microphones work locally (recording station); laptop microphone only with the Default device (BUG-002); remaining Part B suspended |
| R1–R4 | not reported | |

Round 3 (owner, desktop + laptop, 2026-12-03, build `v0.0.3-batch03-playtest3`; from the two session logs):

| # | D | L | Notes |
| --- | --- | --- | --- |
| V3 two-PC voice | **FAIL** | **FAIL** | Same lobby and match; the laptop never joined the voice room (FAILED after 20 s, never recovered); the desktop was alone in the room, sent 5,289 frames, received 0 |
| BUG-002 microphone | **FAIL** | **FAIL** | Desktop PRO X Wireless read −96 dB while speaking after device changes; silence warnings during pauses; fixed in round 4 |
| Others | not reported | not reported | |

Round 4 (owner, 2026-12-03, build `v0.0.3-batch03-playtest4`):

| # | D | L | Notes |
| --- | --- | --- | --- |
| W1 self-test | **PASS** | **FAIL** | Desktop: room connected, 150/150 accepted, audio returned and audible. Laptop: sign-in and lobby OK; every voice signaling attempt failed with "SSL error: unable to get local issuer certificate (depth=2)" → `EOS_NoConnection`; clock within 5 s of Epic (UTC−08:00 zone). Cause analysed in round 5 |
| W2–W8 | not run | not run | Blocked by the laptop's voice failure |

Round 5 (owner, desktop + laptop, 2026-12-03, build `v0.0.3-batch03-playtest5`; as reported by the owner in the final brief, PROMPT.md "Batch 03 Final Corrections"). Only what the owner explicitly confirmed is marked PASS; everything else is "not reported" or deferred.

| # | D | L | Notes |
| --- | --- | --- | --- |
| R1 store check | not run | not run | Not needed: no PowerShell or CMD commands were required |
| R2 detection | — | **PASS** | The laptop detected the certificate problem automatically and the game offered the repair |
| R3 repair | — | **PASS** | The repair asked for the player's consent and restored voice. No manual certificate installation, no PowerShell/CMD, no manual Windows Firewall configuration |
| R4 two-PC voice | **PASS** | **PASS** | Both PCs communicated through EOS voice (real microphones) |
| W5 nearby in a match | **PASS** | **PASS** | Proximity voice both directions; distance attenuation works well; closed doors strongly muffle |
| W6 push-to-talk | **PASS** | **PASS** | Push-to-talk works; holding T transmits; switching voice activation ↔ push-to-talk works. Key change, menu/Alt+Tab not reported |
| W7 microphone changes | **PASS** | **PASS** | Switching microphone devices and Default microphone selection work on both PCs (BUG-002 confirmed fixed). Output device change not reported |
| W8 quick regressions | not reported | not reported | (solo items already passed in round 1) |
| B1 host/join | **PASS** | **PASS** | D hosted, L joined; L hosted, D joined |
| B2 lobby voice | **PASS** | **PASS** | Global lobby voice both directions; voice activation on both PCs |
| B3 chat | **PASS** | **PASS** | Global in-game text chat (lobby chat not reported separately) |
| B4 proximity ranges | **PASS** | **PASS** | Whispering reduces and shouting increases the hearing distance |
| B5 direction and movement | not reported | not reported | |
| B6 push-to-talk | **PASS** | **PASS** | See W6 |
| B7 local mute and volume | **PASS** | **PASS** | Individual incoming voice volume; local mute and unmute in both directions |
| B8 host global mute | not run | not run | **Carried into Batch 04** |
| B9 doors and corners | **PASS** | **PASS** | Closed doors strongly muffle; sound travels around corners |
| B10 environmental sound | not reported | not reported | (solo A10 passed in round 1) |
| B11 intercoms | **PASS** | **PASS** | Intercom communication works (remote voice routing validated) |
| B12 radios | not run | not run | The owner did not find the radios. **Carried into Batch 04** ("Radio demonstration" below) |
| B13 Player Stats & Management | not reported | not reported | Used for volume, mute and kick; not checked item by item |
| B14 restart | **PASS** | **PASS** | Host restart works on both PCs; voice keeps working after the restart |
| B15 return to lobby | **PASS** | **PASS** | Return Everyone to Lobby; global lobby voice resumes; another match starts |
| B16 kick | **PASS** (kick) | **PASS** (kick) | The immediate host kick works. The rejoin attempt was **inconclusive**: the match was running and late joining does not exist yet. Session exclusion **carried into Batch 04** |
| B17 new session after a kick | not reported | not reported | |
| B18 end session | not run | not run | Explicit host End Session **carried into Batch 04** (closing the application works) |
| B19 performance and quality | **PASS** | **PASS** | About 144 FPS and 60 FPS on the two PCs (which PC had which was not reported); ping 33 ms; voice quality and perceived latency acceptable |
| Roles reversed | **PASS** | **PASS** | Voice works after swapping host and client |
| Closing MFT | **PASS** | **PASS** | Application closure works |

The owner approved Batch 03 on these results (2026-12-03) without another comprehensive playtest. The round 6 interface corrections were **not** human-tested.

Round 4 table as prepared (superseded):

| # | D | L | Notes |
| --- | --- | --- | --- |
| W0 clocks | | | clock, time zone, the two switches |
| W1 self-test | | | |
| W2 same voice room | | | F3 screenshots; same `#xxxxxxxx`? |
| W3 lobby hearing | | | |
| W4 recovery steps | | | which step helped |
| W5 nearby in a match | | | |
| W6 push-to-talk | | | |
| W7 microphone after device changes | | | |
| W8 quick regressions | | | |
| R1–R4, A1, A5, A14 | | | |
| B1–B19 | | | after W3 passes |
| C1–C11 | deferred | deferred | Batch 06 |
