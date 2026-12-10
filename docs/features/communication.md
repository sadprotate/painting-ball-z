# Communication (text chat, voice, remote voice routing)

## Painting Ball Z: voice retired, text chat kept (PBZ-009)

Painting Ball Z has no voice (CLAUDE.md §4.3, GAME.md). Text chat (global, team, party), its rate limits and its moderation are unchanged. Actual behaviour since PBZ-009:

| Area | Behaviour | Where |
| --- | --- | --- |
| Switch | `communication/voice_enabled=false` in project.godot (`Product.voice_enabled()`): no EOS RTC room (`enable_rtc_room` false), no voice transport (`Voice.transport == null`, `Voice.available()` false), so the session microphone is never requested and the microphone notice is never asked | `project.godot`, `audio/voice/voice.gd` `_ready`/`_update_capture`, `ui/app.gd` `_ask_voice_consent` |
| Push-to-talk | The `push_to_talk` input action no longer exists (removed from `[input]` and from the `InputActions` registry), so it has no keybind row, no controller binding (LB is free) and no prompt; `Voice._input`, `_ptt_held` and `set_ptt_event` return early without it | `core/input_actions.gd`, `project.godot`, `audio/voice/voice.gd` |
| Settings | The Voice category is hidden (`[settings_ui] hidden=["voice"]`); the settings window has 8 tabs and controller page switching skips it. The `voice/*` values stay registered internally (one source of truth; nothing player-facing reads them) | `ui/settings_panel.gd`, settings_ui.md |
| Player management (Tab) | Voice level, per-player volume and mute and the host's "Mute for All" are shown only with voice enabled; kick, vote kick and the host menu (restart, return to lobby, end session) stay | `ui/player_management_panel.gd`, administration.md |
| Lobby | The speaking marker and voice status are hidden (inherited `voice_enabled` checks) | `ui/screens/lobby_screen.gd` |
| Developer tools | F7 (voice setup preview) is ignored and not listed while voice is disabled; F8/F9 unchanged until PBZ-153 consolidates them into F5. `--voice-selftest` is ignored (no microphone use) | `ui/dev_tools.gd`, `ui/app.gd` |
| Kept internally | The `Voice`/`Acoustics` autoloads, `MicCapture` (never opened), the Voice audio bus (bus layout unchanged) and the transport code stay as reusable internals; the demo recorder station is test-map content isolated by PBZ-010 | `audio/voice/`, `net/voice/` |

Host-side moderation does not depend on voice: kick, vote kick, restart, return to lobby and End Session are validated on the host as before. `Admin.set_global_mute` (a voice-only flag) is no longer offered in any player-facing UI.

Tests (PBZ-009): unit 53/53 PASS (`test_settings_registry` 7 visible categories, `test_settings_window` 8 tabs and LB/RB paging without Voice); compile 147 files PASS; settings probe set/check PASS (with voice disabled it checks that `push_to_talk` does not exist); ENet pairs/groups PASS: `admin` (voice-mute steps run only with voice enabled; client checks no transport and no microphone request), `gameplay_ui`, `devkeys`, `vote`, `recovery` (ported to the no-late-join rule, see recovery.md). The inherited voice regression entries (`voice_setup`, `voice_solo`, `voice_solo_eos`, voice pair) are no longer run (`tests/run_regression.sh`). Real EOS: no RTC room is created (inherited switch, code path `eos_provider.gd`); not separately re-run with a second identity (HUMAN TEST REQUIRED is not needed for an absent feature; NET-13's "no microphone prompts" is checked by the e2e client).

Verification (PBZ-123, NET-13, 2026-12-09), on the run branch with every Painting Ball Z system in place:
- Inherited ENet suites PASS: `session_ui` (the lobby's creation message never carries the code, chat both ways, the burst limit), `session_private`, `admin` (client host-actions refused, restart, return to lobby, kick with exclusion, End Session; no voice transport or microphone request on the client), `vote` (three players: every vote-kick rule), `groups` (team and party chat only to members, refusals, private lines kept out of the joiner history).
- Lobby code: the inherited unit check (masked by default, Show/Hide Code for every field, the F3 line masked even when revealed, a new session starts hidden) PASS; no Painting Ball Z code reads or logs it (audit of every `Session.lobby_code()` reader: the masked `LobbyCodeField`, F3's always-masked line, recovery's lobby lookup, the inherited masked log tag).
- Unit `test_management_controller`: no voice transport (so App's microphone prompt cannot appear), no voice column, volume, mute or Mute for All; the host menu offers Make Host and Kick; both Team menus, Vote Kick, the Host menu, Restart Match, Return Everyone to Lobby and Close are in the focus chain keyboard and controller navigation follow.
- Chat and the Painting Ball Z actions: fire, reload and dodge read `PlayerInput`, whose gate (`gameplay_allowed()`, false while the chat field has focus) clears held fire and drops dodge and reload presses; a fire key held through chat waits for its release. `input_gate_probe` gained these checks (shots, dodges and reloads while typing; after chat). The probe is windowed: NOT RUN in this session (the owner's PC is in use; headless only); it runs in the final regression or the owner's playtest.
- Real EOS chat, kick and vote kick with Painting Ball Z builds; physical controller navigation of the Tab panel: HUMAN TEST REQUIRED.

Everything below documents the inherited MFT voice machinery, kept internally and disabled; it is not Painting Ball Z behaviour.

Text chat (global, team and party channels), microphone capture, voice transmission, lobby and proximity voice, speaking
intensity, voice noise events, remote voice routing (intercoms, radios) and the solo recording
station. Acoustic propagation shared with world sounds: audio.md "Acoustics". Moderation (mutes,
kicks, votes): administration.md.

## Voice architecture (Batch 03 Task 03)

### Inspected
| Item | Finding |
| --- | --- |
| EOS integration | EOSG 2.3.1 (EOS C SDK 1.19.1.2), MIT; lobbies + `EOSGMultiplayerPeer` P2P (networking.md). Lobbies were created with `enable_rtc_room = false` until Batch 03 |
| EOS voice | Lobby RTC room (`enable_rtc_room`, `local_rtc_options`: `use_manual_audio_input`, `use_manual_audio_output`, flags); signal `lobby_interface_rtc_room_connection_changed_callback`; `EOS.Lobby.LobbyInterface.get_rtc_room_name` / `is_rtc_room_connected` / `hard_mute_member`; `RTCAudioInterface.send_audio` (int16 frames as `PackedInt32Array`, `sample_rate`, `channels`), `add_notify_audio_before_render` (`unmixed_audio` → one callback per participant, buffer = Array of int16 + sample rate + channels), `update_sending`, `update_receiving` (per participant), `update_participant_volume`, `add_notify_participant_updated` (speaking flag, audio status), audio input/output state; RTC Data channel also exists (unused) |
| EOSG callback dispatch | Source at tag 2.3.1 (`src/rtc_audio_interface.cpp`, `src/utils.h`): the callbacks call `emit_signal` directly from the EOS callback; audio callbacks run on an EOS worker thread (verified round 3, `eos_voice_probe -- --echo`), so MFT only counts and queues them under a mutex. Upstream sample `sample/test_manual_audio_output.gd` uses the same manual input/output path |
| Client policy / permissions | Not visible from the repository; tested live instead (below) |
| Microphone capture | Since round 4: Godot's direct input API `AudioServer.set_input_device_active` / `get_input_frames` (Godot 4.5+, needs project setting `audio/driver/enable_input`, false in Painting Ball Z since PBZ-164 (the engine default: the Godot editor omits it from `project.godot` when it saves the file, PBZ-167; `test_exclusions` reads it): voice is retired, so the engine never opens a microphone); until round 3 an `AudioStreamMicrophone` on a muted capture bus with `AudioEffectCapture` (replaced: "Microphone lifecycle (round 4)") |
| Devices | Godot `AudioServer.get_input_device_list()` / `input_device`, `get_output_device_list()` / `output_device` (WASAPI on Windows; "Default" follows the system default). EOS device enumeration is irrelevant with manual audio (reported 0 devices) |
| Noise suppression / echo cancellation | EOS applies platform AEC only to EOS-captured devices (`set_input_device_settings.platform_aec`); with manual input it does not apply, and Godot has neither → **not offered** (no non-functional setting) |
| Transport limits | EOS P2P packets ≤ 1170 bytes, no fragmentation (networking.md); voice audio does not use it (EOS RTC servers carry it); voice metadata packets are a few bytes |
| Godot audio | Buses Master, Music, UI, Effects, Ambience, Voice; `Audio.play_at` pooled 3D one-shots, `SoundEmitter`, head `AudioListener3D` (audio.md) |

Live probe (`tests/probes/eos_voice_probe.tscn`, real EOS, one identity, 2026-12-03): lobby with an RTC room created → room name available → **RTC room connected** → 200 manual 10 ms frames at 48 kHz accepted (`Success`), 44.1 kHz frames accepted → `update_sending` disabled/enabled `Success` (participant audio status 2/1) → `hard_mute_member` by the owner `Success` (status 3 = AdminDisabled) → lobby destroyed: **PASS**. So the owner's EOS product and client policy allow lobby voice. Receiving another participant's audio needs a second identity: HUMAN TEST REQUIRED.

### Selected: EOS lobby RTC voice with manual audio input and output
- **Transport:** the lobby's EOS RTC voice room (Epic voice servers; encoding, jitter buffering and relaying by the SDK). It lives exactly as long as the lobby, so the same room carries lobby voice and match voice (no channel reconnect at match start, restart or return to lobby).
- **Manual input:** MFT captures the microphone itself (Godot), applies gain, voice activation / push-to-talk / device hold, measures speaking intensity, and calls `send_audio` with 10 ms int16 frames only while transmitting. Nothing reaches EOS otherwise.
- **Manual output:** EOS does not play anything; MFT receives each participant's decoded PCM (`audio_before_render`, unmixed; the SDK thread copies the room, local user and echo flag under `_mutex` before using them, B06-V09) and renders it through Godot players: 2D in the lobby, 3D (acoustics, distance, direction) in a match, and at remote device speakers (intercom/radio). This is what makes per-speaker volume, spatial playback, obstruction, routing and profiles possible with EOS voice.
- **Metadata** (speaking intensity, device routes) goes over the existing host-authoritative P2P session (small packets), validated and bounded by the host.
- **Moderation:** local mute = stop rendering + `update_receiving(participant, false)` (no download); host global mute = EOS `hard_mute_member` (EOS stops distributing that participant's audio) + session state that legitimate clients enforce on send and receive.
- **Replaceable:** `VoiceTransport` contract (`net/voice/voice_transport.gd`); provider returns its implementation (`NetworkProvider.create_voice_transport()`). The development ENet provider uses a PCM-over-P2P transport for local multi-instance tests (not EOS evidence). A Steam provider would implement the same contract.

Reasons: reuses the validated EOS lobby and its free voice service (no new account, credential, paid service or native dependency); the SDK handles Opus encoding, packet loss and relays; manual audio keeps every audio decision inside MFT. Rejected: EOS automatic audio output (no positional playback, per-route filtering or recorder reuse); custom voice over EOS P2P (no Opus encoder in Godot; raw PCM ≈ 700 kbps per speaker through the host, and the 1170-byte packet limit); third-party Opus GDExtensions (new native dependency and licences for no gain over EOS).

### Dependencies and licensing
No new dependencies. EOS SDK voice is part of the already-shipped `EOSSDK-Win64-Shipping.dll` (EOS SDK licence; free voice service). EOSG is MIT. Opus is inside the EOS SDK.

### Performance (measured with a GDScript micro-benchmark, desktop)
- Receive: int16 Array → stereo float buffer ≈ 21 µs per 10 ms frame per speaker (≈ 2 ms CPU per second per active speaker).
- Send: capture → gain → int16 + RMS ≈ 34 µs per 10 ms frame (≈ 3.4 ms per second while transmitting).
- Bandwidth: decided by EOS voice (Opus, SDK-managed; not measurable from GDScript); MFT metadata ≤ 10 packets/s of a few bytes per transmitting speaker (client → host 2 values; host → all 4 bytes per speaker). Development ENet transport: uncompressed int16, 968-byte packets per 10 ms (≈ 0.77 Mbit/s per talker, local tests only; Task 38 halved it from int32 and brought it under the 1392-byte ENet MTU).
- Lower-spec laptop: expected 2–3× these numbers, well below a frame budget. HUMAN TEST REQUIRED for real load.

### Performance and robustness review (Batch 03 Task 38)
| Area | Technique | Evidence |
| --- | --- | --- |
| Acoustic paths | per-key cache (`update_interval_sec` 0.1 s / `update_distance` 0.5 m), precomputed zone chains, staggered continuous sources (budget ≈ sources × frame time / interval per frame), one ray per evaluation | acoustics probe: 58–84 µs per evaluation (desktop, varies per run); 19 continuous sources with a walking listener ≈ 105 µs per frame (≈ 0.6 % of a 60 fps frame) |
| Distance culling | voices: no evaluation when the straight distance ≥ hearing range (every route is at least that long) or the listener's volume for that player is 0; continuous sources and one-shots: nothing beyond the player/profile `max_distance` (no ray, no pooled voice) | probe: far sources culled (`Acoustics.stats.culled`); voice pair unchanged (normal at 25 m gain 0, shout 0.06) |
| Buffers and players | one reusable stereo buffer per speaker; taps stop their generator when inaudible; source buses pooled (`Audio.acquire_bus`/`release_bus`); 24 pooled one-shot players with a 40 ms duplicate guard; no per-frame list copies or key strings in voice playback | code review; unit `voice_recorder`, `sound_library` |
| Packets | chat (widest 200 × 4-byte characters) 932 bytes, roster, vote state, voice metadata (32 bytes for 8 speakers), device state all under the 1170-byte EOS limit; reliable for chat, administration, roster and device holds; unreliable for voice metadata and movement | unit `comm_packet_sizes`, `roster_fits_eos_packet`, `vote_kick_rules` |
| Interference | voice audio never uses the P2P session (EOS RTC); metadata is 10 Hz and tiny; the dev transport uses its own channel (2) | — |
| Authorisation | audio is sent only while the local player transmits; the RTC room contains lobby members only; local mute stops reception (`update_receiving`); host mute = EOS hard mute; removal = lobby kick | admin pair, voice pair (local transport) |
| Failures | transport FAILED / microphone NO_SIGNAL or SILENT are reported (Settings, HUD, F3) and never block the lobby or match; transmission watchdog (300 ms) | voice solo probes |
| Cleanup | speakers removed with their roster entry, taps forget their acoustic cache keys, sources unregister on tree exit; a source registered and freed within one frame no longer crashes the engine at exit (Task 38 fix in `Acoustics._attach_anchor`) | acoustics probe load step (exit code 0) |

### Security and privacy
- No audio leaves the PC unless the player accepted the microphone notice and the mode/key/device hold says transmit; the microphone is opened only while transmission or a local test/recording is enabled.
- Microphone tests and recordings are local only, kept in memory, never sent, saved or logged; cleared on leaving the session and on exit.
- No transcription, voice profiling or analytics. Logs contain states and errors only, never audio.
- Speaking intensity from other players is clamped by the host and receivers; ranges are capped by configuration, never by the sender.
- Global mute is enforced by EOS (hard mute) and by every legitimate client; a modified client could still render audio EOS delivers to it — acceptable for a template (documented in administration.md).
- Diagnostics (F3) and logs show states, counts and names only: never audio, chat text, credentials, tokens or the lobby code (always masked). Moderation is keyed by stable identity for the current session only (no permanent bans, nothing stored after the session).
- Clients can only request; every voice route, vote, mute, kick and match control is validated on the host (sender derived from the transport peer, `server_relay` off).

## Voice (Batch 03 Tasks 04, 07–13, 19–24)

### Components (Task 04 separation)
| Concern | Code |
| --- | --- |
| Orchestration, modes, notice, metadata, playback routing, noise events | `audio/voice/voice.gd` (autoload `Voice`) |
| Microphone capture, devices, gain, level, availability | `audio/voice/mic_capture.gd` (`MicCapture`, child `Voice/Mic`) |
| Voice activation | `audio/voice/voice_activity.gd` (`VoiceActivity`, pure logic) |
| Speaking intensity, hearing range, distance curve, calibration | `audio/voice/speaking_intensity.gd` (`SpeakingIntensity`, pure logic) |
| Transport contract | `net/voice/voice_transport.gd` (`VoiceTransport`); provider factory `NetworkProvider.create_voice_transport()` |
| EOS transport | `net/eos/eos_voice_transport.gd` (`EOSVoiceTransport`, the only voice code calling EOS) |
| Development transport | `net/local/peer_voice_transport.gd` (`PeerVoiceTransport`, `--provider=enet` only) |
| Per-speaker playback | `audio/voice/voice_speaker.gd` (`VoiceSpeaker`), `audio/voice/voice_tap.gd` (`VoiceTap`: GLOBAL / DIRECT / DEVICE routes) |
| Audio profiles | `audio/voice/voice_profile.gd` (`VoiceProfile`), `audio/voice/profiles/*.tres` |
| Acoustics | autoload `Acoustics` (audio.md "Acoustics") |
| Configuration | `audio/voice/voice_config.gd` (`VoiceConfig`), `audio/voice/default_voice_config.tres`, project setting `communication/voice_config` |
| Settings UI | Voice category of the settings window (`SettingsPanel._build_voice`, settings_ui.md); values are registered settings `voice/*` (`SettingsSchema._voice`) |
| Moderation | administration.md |

Channels: **global** (lobby and any non-match state), **proximity** (direct 3D route in a match) and **explicit routes** (device net_id carried in the metadata; intercoms/radios, "Remote voice routing"). Voice has no team, party or private channels (permanent rule since v1.1.0): team and party membership (groups.md) never changes voice routing, playback or occlusion. Identity is always the stable `user_id` (EOS PUID), never the peer ID. Disable voice with `communication/voice_enabled = false` (no RTC room, no transport, no capture, settings show "disabled"; text chat unaffected).

### Microphone and devices (Task 07)
- `MicCapture` opens the OS device only while a user requests it: `&"session"` (in LOBBY/STARTING/LOADING/ACTIVE with the notice accepted and a transmitting mode), `&"test"` (settings test), `&"calibration"`, `&"recorder"`. Users share one open device; it closes when the last one releases it (no continuous capture). MicCapture is the only code that opens the input.
- Chunks: 10 ms at the mix rate (`AudioServer.get_mix_rate()`, 44.1 or 48 kHz; EOS accepts both), mono = (L+R)/2 × gain, int16; level = RMS dBFS after gain. The device's own rate (`MicCapture.input_rate()`) is resampled linearly when it differs (`MicCapture._feed`).
- Devices: input list/selection `Settings [voice] input_device` (`Default` = system default); output list/selection `Settings [audio] output_device` (`Audio.set_output_device`). A disappearing input device falls back to the default (polled every 2 s); a saved device that is not connected at startup uses the default (logged).
- Availability (round 4): status OFF / STARTING (opening, or open and no sound yet) / OK (a real signal arrived since opening; later pauses stay OK) / NO_SIGNAL (Windows delivers no audio data, see the lifecycle below) / SILENT (only digital silence for 4 s since opening: muted, switched off or blocked). The HUD says "Microphone problem" for NO_SIGNAL and "Microphone silent (muted?)" for SILENT. Messages are shown in Settings > Voice and logged once; device names are never logged ("selected device (2 of 3)"), F3 shows them. Failures never block lobby or gameplay.
- **Device selection (round 3, BUG-002):** selecting a device (`MicCapture.set_input_device`) restarts a running capture so the new device is checked from the start. An explicitly selected device that delivers **no audio data at all** within 1.5 s of opening is treated as "could not be opened": capture switches to the system default and the status says "The selected microphone (<name>) could not be opened, so the system default microphone is used instead…" (`MicCapture.failed_device`, cleared when the player selects a device again; the saved choice is kept). A selected device that delivers **only digital silence** is never replaced: it may be muted on purpose, and another microphone must not open behind the player's back (it could pick up the room and transmit it); the status says it "delivers only silence. Unmute it, or choose "Default"…". `MicCapture.input_rate()` (= `AudioServer.get_input_mix_rate()`, the device's own rate; Godot resamples it to the mix rate) is logged at start and shown in F3.
- *Round 3 text, superseded by "Microphone lifecycle (round 4)" below:* BUG-002 findings (laptop: a named microphone gave no usable capture, "Default" worked): **cause not confirmed** (no laptop logs; this desktop's two devices both delivered only silence during the test, so a working named device could not be checked here). Godot reports chunks of digital silence even for a device that delivers nothing, so the laptop case most likely surfaced as SILENT. Possible explanations, none verified: the named entry was not the microphone actually in use (Windows lists array, headset and virtual inputs), the device was muted, or Godot's WASAPI input could not use that device's format while the "Default" endpoint worked. `mic_device_probe` (below) exercises the selection, silence report and fallback paths on the real Windows driver.

### Microphone lifecycle (round 4, BUG-002)
**Evidence (round 3 playtest logs, both PCs):** each "Microphone device: …" change during a session was followed in the same second by capture start/stop/start lines and, about 4 s later, by "delivers only silence", which never cleared; the desktop then showed −96 dB (digital silence) while the owner spoke, with capture chunks still counting. The capture-start line named the *previous* device category.

**Root causes (confirmed on the desktop with the real WASAPI driver and the PRO X Wireless microphone, `tests/probes/mic_device_probe` and a scratch reproduction of the round 3 code):**
1. **Restart race.** Round 3 restarted its `AudioStreamMicrophone` player within one frame on every device change (and when the last user left and a new one arrived in the same frame). Godot 4.7.2 does not stop an active microphone playback in `stop_playback_stream`; the old playback is freed later and its `stop()` calls `AudioServer.set_input_device_active(false)`, a single shared flag. The new playback had already "started" (the flag was still on), so Windows capture was switched off while MFT kept receiving chunks of digital silence. Reproduced: after a same-frame restart and after a same-frame stop+start, the driver stopped delivering data (DEAD) while chunks kept counting at −96 dB; a stop, 1 s pause, start was ALIVE. Every later device change repeated the race, so switching devices never recovered.
2. **False silence warnings.** Round 3 reported "delivers only silence" after any 4 s below −90 dB, also after speech. Headsets and laptop microphones with noise gates or Windows noise suppression deliver exact zeros between words, so a natural pause produced the warning (the laptop log shows it repeatedly while capture was healthy), which led to the device changes in cause 1.
3. **Stale device labels.** Godot's WASAPI driver applies a newly selected input device only while the input is open (`AudioDriverWASAPI` thread), and `AudioServer.input_device` reports the device actually open. Round 3 logged and showed that value right after selecting, so it named the previous device; the Settings dropdown also showed it instead of the saved choice. When capture started after a selection made while closed, Windows briefly opened the previous device and the driver switched a moment later.
- Output device switches were **not** a cause: with the round 3 code the driver kept delivering data through switches to all six outputs (scratch reproduction, desktop). Godot does reset the input buffer position on every output (re)initialisation (`init_output_device`), which the new code detects.
- Unexplained: on the desktop, sending stopped about 10 s before the first device change (19:28:42); with the round 3 warning logic this matches a pause in speech (the warning appeared 4 s later), but the logs cannot prove it.

**Implementation (`audio/voice/mic_capture.gd`):**
- Capture reads the device directly (`AudioServer.set_input_device_active`, `get_input_frames_available`, `get_input_frames`): open and close are synchronous, no playback object, bus or effect, nothing freed later. Every open and close holds `AudioServer.lock()`: Godot's WASAPI input start/stop are not synchronised with the audio thread's own device switch, and an unlocked reopen during a switch crashed the engine (segfault in the round 4 probe before the lock was added).
- Device selection: `set_input_device` stores the preference (`preferred_device()`), uses it (`current_input_device()`, or the default after a fallback) and, while open, reopens once with the new device. Capture resumes only when the driver confirms the device (`driver_device()`; log "Microphone in use: … (confirmed by the audio driver)"); audio still coming from the previous device is discarded. Settings shows the saved preference.
- A read position that no longer matches Godot's buffer (more than half the 4 s ring available: the driver re-created its buffer, e.g. after an output device switch) is realigned by a reopen ("audio driver buffer reset").
- No audio data for 1.5 s (stall; a quiet microphone still delivers zeros, so silence never stalls): reopen once; if a selected device stalls again, fall back to the system default with a message (`failed_device`, preference kept, cleared by selecting again); if no device delivers data, NO_SIGNAL and a quiet reopen every 5 s. The recovery stage resets after 5 s of steady data. A disconnected selected device falls back to the default and is used again when it reappears.
- Counters: `chunks`, `chunks_with_sound` (int16 peak > 100), `frames_read`, `opens`, `recoveries`, `last_open_error`; `diagnostics_line()` for F3.

### Microphone notice and modes (Task 08)
- First lobby with voice available: App shows the notice (`App._ask_voice_consent`): "Enable microphone" → `Settings [voice] consent = "granted"`; "Keep microphone off"/Escape → `"declined"`. Nothing is captured or sent before "granted". Choosing a transmitting mode in Settings also accepts the notice.
- Modes (`Settings [voice] mode`): `VOICE_ACTIVATION` (default), `PUSH_TO_TALK`, `OFF`. `Voice.effective_mode()` is OFF until the notice is accepted.
- Voice activation (`VoiceActivity`): effective threshold = max(player threshold, noise floor + `noise_floor_margin_db`); the floor follows the minimum level (drops at once, rises `noise_floor_rise_db_per_sec`, also while open) so steady fan/hum noise closes the gate within seconds; opens after `activation_frames` frames above it (single clicks ignored), stays open `hangover_ms` after speech (no flicker, no clipped endings); `preroll_ms` of audio before activation is sent when it opens (no clipped starts).
- Push-to-talk: action `push_to_talk` (default T, physical key; controller LB). Batch 05: rebound in Settings > Keybinds / Controller like every action (`[keybinds] push_to_talk`, controls.md; the Batch 03 `[controls] push_to_talk` value is migrated); Settings > Voice shows the current key. `Voice.set_ptt_event()` remains as an API. Armed only by a key press while `App.voice_keys_allowed()` (no text field, dialog, settings or escape menu, window focused); any of those releases it (no stuck transmission); leaving the session releases it.
- Watchdog: a transmission stops if no microphone chunk arrived for 300 ms (device lost).
- Suppression: the settings mic test, calibration and the recorder block all transmission (`Voice.set_suppressed`); host global mute blocks capture and sending.
- Microphone disabled: no capture, no sending; incoming voice is unaffected.
- **Input vs transmission (round 2, C02):** the microphone input level, the settings test (with "Hear myself"), calibration and the recording station read the microphone in every mode, push-to-talk included, and block sending while they run. Only `_on_chunk` → `transport.send_frames` sends audio, and only when the mode's condition holds (voice activation: VAD; push-to-talk: `_ptt_held()`; device hold) and `_can_send()` (channel connected, in a session, not Off, not host-muted, no suppression, session capture requested). `Voice.transmission_status()` says what leaves for the network ("Transmitting to the session" / "Transmitting through a device" / "Not transmitting (reason)": not in a session, muted by the host, microphone off, test or calibration running, recording, channel not connected, push-to-talk paused (settings open, menu open, game window not focused, typing in a text field: `App.voice_keys_block_reason()`), hold <key> to talk, speak above the activation threshold). Shown in Settings > Voice "Outgoing voice", the lobby voice line, the local row in Player Management and F3; the HUD shows "Transmitting" only while frames are sent.

### Lobby and proximity voice (Tasks 10–11)
- The transport starts when the session enters LOBBY (EOS: the lobby's RTC room, joined with the lobby; `EOSVoiceTransport.start()` resolves the room, registers the room notifications when it connects and after every reconnect; after 20 s FAILED with a message, still checking every 1 s, although only EOS itself can retry the room; round 3 and round 4, "Network voice failure") and stops on MAIN_MENU/FAILED/LEAVING. The same room carries lobby and match voice (no reconnect at match start).
- Playback: one `VoiceSpeaker` per remote user_id, created on its first audio, removed when it leaves the roster or the session ends (no stale participants). Lobby (and any state without a local character): one GLOBAL 2D tap on the `Voice` bus, no distance or obstruction. ACTIVE match: the DIRECT 3D tap at the speaker's head (`PlayerCharacter.head`), `ATTENUATION_DISABLED` + gain computed by Voice = player volume × `Acoustics.evaluate()` gain × `SpeakingIntensity.distance_gain(distance, range)`; direction from the 3D panning with the head `AudioListener3D`; gain smoothed over `gain_smoothing_sec`. Taps push audio only while audible; buffered audio beyond `playback_max_latency_ms` is dropped.
- Speaking indicators: `Voice.is_speaking(user_id)` (local: transmitting; remote: recent metadata or audio) → lobby roster `>>` marker, Player Management (Tab), `speaking_changed` signal. HUD top right shows "Transmitting" (only while frames are sent) or a blocking problem (muted by the host, microphone problem). Lobby voice line: mode · `transmission_status()` · channel.
- Per-player volume (0–200 %) and local mute: `Voice.player_prefs()` saved in `Settings [voice_players]` by stable id (UI: Player Management, administration.md); applied to every route of that player (direct and devices); incoming master = `Voice` bus volume (Settings > Audio "Incoming voice").
- Host global mute (administration.md): roster `muted` → the player stops capture/sending, the host rejects its metadata, clients drop its audio, EOS hard mute.

### Speaking intensity (Task 12)
- Loudness only (no emotion or state inference). `SpeakingIntensity.level_to_intensity`: ≤ `whisper_level_db` → 0, `normal_level_db` → 0.5, ≥ `shout_level_db` → 1 (piecewise linear in dB), after the player's calibration offset (bounded by `calibration_limit_db`; Settings > Voice "Calibrate (3 s)" measures ordinary speech, median above the VAD threshold).
- Smoothing: attack `intensity_attack_sec`, release `intensity_release_sec`; noise floor via VAD (intensity only rises while speech is detected).
- Hearing range: whisper `whisper_range` (5 m) → normal `normal_range` (15 m) → shout `shout_range` (30 m), clamped to [`min_range`, `max_range`] for any input or config; propagation curve `rolloff_curve` (optional Curve) or `(1 − t)^rolloff_exponent` beyond `full_volume_distance`.
- Gain is applied before intensity is measured; the gain range is bounded (`gain_min_db`..`gain_max_db`), and the range cap makes sensitive microphones unable to exceed `max_range`. No SDK AGC/processing is in the path (EOS manual input), so the measured level is the real (gain-adjusted) level. Accuracy limit: different microphones and distances to the mouth differ by ±10 dB; calibration reduces this; HUMAN TEST REQUIRED for real voices.
- Listener volume, local mute and per-player volume never change intensity, range or noise events.

### Voice metadata protocol
- Client → host `Voice._rpc_meta(intensity_u8, route_u16)` unreliable at `metadata_rate_hz` (10 Hz) while transmitting; `_rpc_meta_end()` reliable when it stops. Host validates: sender's user_id from the peer, in the roster, not globally muted; intensity clamped 0..1; route index → device entity that `is_held_by(user_id)` or "" (direct).
- Host → clients `_rpc_metas(packet)` unreliable at 10 Hz: 4 bytes per transmitting speaker `[roster order u8, intensity u8, route u16]` (8 players = 32 bytes, far under the 1170-byte EOS limit); `_rpc_meta_ended(order)` reliable. Speakers time out after `speaker_timeout_ms`.
- Limitation: EOS RTC audio does not pass through the host, so the host cannot verify that metadata matches real audio; a modified client could fake bounded speaking metadata (intensity ≤ 1, its own position only).

### Voice noise events (Task 13)
Host-only, from validated metadata, at most one per speaker per 250 ms (`Voice.NOISE_INTERVAL_MS`), only in ACTIVE: `GameNoise.emit_event(head position, user_id, &"voice", intensity 0..1, radius = hearing range, {channel = &"proximity" | &"device", device})`, plus `&"voice_device"` events at each receiving device speaker for routed voice. Never contain audio or speech content. Globally muted players produce none (metadata rejected).

### Configuration (`VoiceConfig`, `audio/voice/default_voice_config.tres`)
Capture gain range/default; VAD threshold range/default, activation frames, hangover, pre-roll, noise margin/rise; intensity levels, ranges, min/max, attack/release, calibration limit; proximity full-volume distance, rolloff exponent/curve, gain smoothing; metadata rate, speaker timeout, playback latency; profiles natural/intercom/radio; recorder max seconds. Replace the resource or point `communication/voice_config` at another one.

### Settings integration (Batch 05 Tasks 26–27)
The Voice category of the unified settings window shows the Batch 03 voice tools unchanged in behaviour: privacy note, Transmission (effective mode; choosing a transmitting mode accepts the notice), push-to-talk key (read-only here, changed in Keybinds), Outgoing voice, Microphone device, gain and threshold sliders (ranges from `VoiceConfig`), input meter, test with "Hear myself", calibration, status, Incoming Voice Volume. Values are registered settings (`voice/mode`, `input_device`, `gain_db`, `threshold_db`, `calibration_db`, `consent`), applied through `Voice.apply_mode_setting()` / `apply_input_device()` and the capture objects; Reset Defaults on Voice resets them except the notice answer (`voice/consent`, never reset). Local settings never override a host's global mute (Admin state; `_can_send()` still refuses, status "muted by the host"). Unit test `test_voice_capture_and_modes` unchanged → PASS. Human (Batch 05, 2026-12-04, desktop + laptop over EOS): two-way voice worked and stayed functional after settings changes during gameplay. Push-to-talk rebinding, controller LB push-to-talk and host Mute for All with a rebound key: HUMAN TEST REQUIRED (Batch 06).

### Tests (Batch 03)
| Test | Command | Result |
| --- | --- | --- |
| Unit: VAD, intensity/ranges/calibration, capture conversion + modes/notice | `godot --headless --path . res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none --only=voice_activity` (also `speaking_intensity`, `voice_capture_and_modes`) | PASS |
| Voice pair (local ENet transport, synthetic microphone) | `bash tests/e2e/run_pair.sh <godot> <dir> host_voice:client_voice --provider=enet` | PASS: lobby voice global, match voice spatial (normal at 4 m gain 0.75, at 25 m 0; shout at 25 m audible), intensity 0.51/0.96, voice noise events with radius = range, hostile metadata clamped, local mute stops reception, speaker removed on leave, channel and microphone released |
| Real EOS, one identity | `godot --headless --path . res://tests/probes/voice_solo_probe.tscn -- --profile=dev1` | PASS: lobby RTC room connected via Session, 119 frames accepted (0 errors), transmission ends, room and microphone released |
| Push-to-talk gating (windowed) | `input_gate_probe` (controls.md) | PASS |
| Outgoing voice path per mode (windowed, round 2) | `input_gate_probe` `_outgoing_voice_checks`: real microphone paused, loud synthetic chunks through the real capture signal, Voice gate and development transport, counting `transport.stats.frames_sent` | PASS: push-to-talk without the key 0 frames (level −13 dB on the meter, status "hold T to talk", HUD never "Transmitting"); key held 20/20 frames and "Transmitting"; release 0; menu while held 0, still 0 after closing until a new press; mode change while held releases at once; Off 0 frames even with the key held; voice activation sends above the threshold and stops after the hangover; mic test meter works and 0 frames. Two-PC EOS push-to-talk: HUMAN TEST REQUIRED (Part B) |
| Voice pair step 6: intercom routing (local transport) | same voice pair | PASS: client holds Intercom A → host grants the hold, voice plays only from Intercom B's speaker (device gain 0.97, direct 0.00, intercom profile bus with 4 effects), 3 `voice_device` noise events, hold released by the host after the client lets go |
| Microphone lifecycle (windowed, real WASAPI driver, round 4) | `godot --path . res://tests/probes/mic_device_probe.tscn -- --profile=dev7 --provider=none` | PASS 18/18 (desktop, 2026-12-03, Default + PRO X Wireless microphone, 6 outputs). Judged by the audio data Windows delivers, not by speech: both devices open, deliver 250 chunks in 2.5 s and are confirmed by the driver; capture stays alive through Default→named→Default→named→Default changes while capturing, a stop+start in the same frame, test/calibration/recorder users joining and leaving (no reopen), switches to all 6 output devices; a capture closed behind MicCapture's back is reopened once; a selected device that keeps failing falls back to the default with the message, preference kept, and selecting it again retries it; digital silence (−80 dB gain) is reported as SILENT without a reopen; released when the last user leaves. The named device picked up room sound (peaks −22 dB) but a person speaking into it and hearing it remotely: HUMAN TEST REQUIRED |
| Resampling (unit, round 4) | `unit_tests.tscn -- --only=test_mic_resample` | PASS: 48 kHz cut into 480-frame chunks; 44.1 kHz in uneven blocks resampled to 48 kHz chunks with a continuous tone (max error < 0.01) |
| Unit: recording station | `... unit_tests.tscn -- --profile=dev7 --provider=none --only=voice_recorder` | PASS: refused with the microphone off, explicit start, transmission blocked and microphone requested while recording, stops at the maximum, released after, looping 16-bit stream, playback through a registered acoustics source, loop limit, clear |
| Map probe: devices | `map_probe` | PASS: 4 devices each paired with another, recorder present; crosshair selects an intercom, a radio and the recorder in first and third person, not from above or out of reach |
| Real EOS echo round trip (round 3) | `godot --headless --path . res://tests/probes/eos_voice_probe.tscn -- --profile=dev1 --echo` (also `--early`, `--rate=44100`) | PASS (desktop, 2026-12-03): frames sent and returned by the Epic voice server, callbacks on a worker thread |
| MFT voice path with EOS echo (round 3) | `voice_solo_probe.tscn -- --profile=dev3 --voice-echo` (headless and windowed) | PASS: echo frames played through the speaker taps; windowed Voice bus peak −24.6 dB |
| Voice self-test (round 3) | `godot --path . -- --profile=dev8 --voice-selftest` | PASS (desktop, windowed): 150/150 accepted, stream delivered (292 frames), 105 frames with sound returned, played, Voice bus peak −17 dB. Laptop: HUMAN TEST REQUIRED |
| Two EOS identities hearing each other, real microphones, devices, Windows privacy denial | — | FAIL in the round 2–4 two-PC tests (BUG-001); after the round 5 certificate repair: PASS, human (owner, desktop + laptop, 2026-12-03; docs/archive/mft-1.1.0/batch03/STATUS.md). Three or more players: Batch 06 human tests |

**Diagnostics (Task 37, extended round 3):** F3 voice lines ("Reading the F3 voice lines" below); while transmitting the `Voice:` line adds intensity, hearing range and device. Never audio content (testing_diagnostics.md).

## Network voice failure (round 3, BUG-001)
**Report (owner, 2026-12-03, round 2 build, desktop + laptop, real EOS):** both PCs joined the same session; both microphones captured and played back locally (recording station); the transmission indicator followed push-to-talk; neither player heard the other (voice activation and push-to-talk). Round 2 F3 showed no network voice counters and the round 2 desktop logs were rotated away by later probe runs before they were read (now 20 files are kept), so the failing stage was not recorded.

**Investigation (2026-12-03, desktop, real EOS, one identity):**
| Stage | How checked | Result |
| --- | --- | --- |
| Sign-in, lobby RTC room, client policy | `eos_voice_probe`, `voice_solo_probe` | PASS: room connected, `send_audio` `Success` |
| Send → Epic voice server → receive | EOS echo mode (`EOS.RTC.JoinRoomFlags.EnableEcho` in `local_rtc_options.flags`: the voice server returns this participant's own audio), `eos_voice_probe -- --echo` | PASS: the sent frames come back through `audio_before_render` |
| Callback thread | thread id compared in the probe | audio callbacks arrive on an EOS worker thread, not the main thread: MFT's mutex queue is required and correct |
| Registration order | `--early`: receive notification registered before the room connected (the round 2 order) | PASS: audio still delivered on the host side |
| Format / rate | 10 ms int16 mono frames at 48 kHz and 44.1 kHz | PASS both |
| MFT receive → speaker → Voice bus → WASAPI | `voice_solo_probe -- --voice-echo` windowed; self-test windowed | PASS: Voice bus peak −24.6 dB and −17 dB; self-test 150/150 frames accepted, 105 returned frames with sound, played, audible |
| Receive stream | echo self-test counters | EOS delivers about 100 frames/s for every participant in the room, also while they are silent (292 callbacks in the 3 s window for a 1.5 s tone, 105 of them with sound): a received-frame count alone does not prove speech arrived, so Voice now counts frames with sound (peak above about −50 dBFS) |
| Participant id mapping | source review: lobby members, roster `user_id`, `participant_id` in callbacks all `ProductUserId` strings | consistent; a mismatch now shows as "unknown senders" in F3 |
| Transmission gating | `input_gate_probe` (round 2) | PASS: frames reach the transport only while the mode allows |
| Volume, mutes, lobby/match routing, acoustics | code review, ENet voice pair | lobby: GLOBAL 2D tap without acoustics; silenced only by an explicit volume 0, local mute or host mute (all shown in F3 now) |
| A second participant's audio | needs a second EOS identity | NOT RUN: one Windows account has one Device ID identity (Credential Manager `eos-sdk:<ProductId>:1`, networking.md); HUMAN TEST REQUIRED |

**Root cause: not identified.** Every stage one identity can exercise works on the desktop against the real EOS service, including the voice-server round trip and audible playback. Untested: the joiner's room membership, EOS delivering another participant's audio, and the laptop's connection to the voice servers. Unconfirmed candidates, decided by the round 3 test (docs/archive/mft-1.1.0/batch03/PLAYTEST.md "Round 3"):
1. The laptop or its network cannot exchange audio with the EOS voice servers (voice uses separate UDP connections from lobbies and P2P) → the self-test on the laptop fails at "tone returned".
2. The joiner's voice room was not ready when the session reached LOBBY: round 2 resolved the room name once and failed permanently ("This lobby has no voice room" or the 20 s timeout) → now retried; F3 shows the room state.
3. Both are in the room but EOS delivers no audio, or only silence, from the other participant → F3 "others in room 1", that player's "rx 0" or "with sound 0" while they talk.
4. Audio with sound arrives but is not audible (volume, mute, output device) → F3 "with sound" rising with playback counters and output peak.

**Changes (round 3):**
- `EOSVoiceTransport`: room name resolved repeatedly while connecting; after the 20 s timeout the state is FAILED ("…; still retrying.") and the room is checked every 1 s, so a late connection recovers voice by itself; receive, participant-status and participant-audio notifications are registered when the room connects and again after every reconnect (the old registration removed first: no duplicate audio); a refused receive notification is logged and shown; raw callback counters (all, own, other room, invalid, overflow) and per-participant state (in room, audio status, speaking, frames, last frame) from `participant_status_changed` / `participant_updated`; `last_error` for refusals and disconnects.
- Echo mode: user args `--voice-echo` or `--voice-selftest` add `EnableEcho` (`EOSProvider.rtc_options()`, `voice_echo_requested()`); Voice then plays your own returned audio like a remote player's. Testing only; never set otherwise.
- `VoiceTransport` contract: `echo_enabled()`, `participant_count()`, `diagnostics_lines()`, `participant_summary(user_id)`; stats `echo_frames`, `frames_not_connected`, `registrations`. The development transport reports its own per-player receive count.
- `Voice`: counts received frames with sound per player (`SOUND_PEAK`, `frames_with_sound(user_id)`) and audio from senders not in the roster; F3 lines below; one `Voice stats:` log line every 10 s while counters change (counts and states only). `VoiceTap`: `pushed`, `refused`, `resets` counters.
- Logging: `[debug] file_logging/max_log_files = 20` (Godot default 5).

## Network voice failure (round 4, BUG-001 continued)
**Round 3 two-PC logs (owner, 2026-12-03; same session, the laptop clock reads exactly 3 h earlier):** the desktop hosted; its voice room connected within 1 s, notifications registered, it sent 5,289 frames (0 refused) and received 0, never saw a second participant. The laptop found and joined the lobby, P2P connected, the match ran, but its voice channel stayed "connecting" (receive notification never registered, "others in room ?"), then FAILED at 20 s and never recovered (about 4 min); no room connection or disconnection event and no EOS error were logged; it sent and received nothing. The F3 "(the lobby has no voice room)" text was absent, so a room name was returned (round 3 accepted any non-empty name, even on a failed query).

**Established:** the failure is the laptop (the joiner) never being connected to the lobby's voice room by EOS; everything after that (sending, the server round trip, receiving, playback) cannot have worked and was never reached. MFT's join options for the joiner match the host's (`EOSProvider.rtc_options()` in both `JoinLobbyOptions` and `JoinLobbyByIdOptions`, verified by source review), and the same build connected the host. MFT cannot make EOS retry (networking.md "Lobby voice room"). **Not established:** why EOS did not connect the laptop. Round 3 discarded the EOS SDK log, so EOS's own reason was never recorded. Unconfirmed candidates, each separated by the round 4 logs:
1. EOS never attempted to join (no "EOS is joining a voice room" line on the laptop) → a lobby join/RTC option or EOS lobby problem.
2. EOS attempted but signaling or media failed (`RTCRoom JoinRoom` followed by an `eos-sdk` warning/error, or `Conference End` with a result) → the laptop's network path to Epic's voice servers (`signaling-service-prod.…rtcp.on.epicgames.com`, then UDP media), firewall or security software.
3. EOS connected and the event was missed: now impossible to miss (the provider logs every room event, the transport queries with result codes).
4. The laptop clock: measured now ("Clock check" line). A real clock error of hours can break TLS and token checks; a time zone difference does not. Not assumed to be the cause.

**Changes (round 4):** EOS SDK log in MFT's log, always-on room event logging, before-join notification, room queries with result codes (name accepted only with `Success`), clock check and network status, timeout line with the last EOS voice/lobby warning, honest FAILED text ("Still waiting for Epic's voice service"), F3 room line (networking.md "Lobby voice room and EOS SDK log"). Desktop self-test with the new logging: PASS (2026-12-03, dev1). The joiner path needs a second identity: HUMAN TEST REQUIRED (docs/archive/mft-1.1.0/batch03/PLAYTEST.md "Round 4").

## Voice certificate failure (round 5, BUG-001 cause)
**Laptop evidence (round 4 build, voice self-test, owner 2026-12-03; log preserved outside the repository):** sign-in, the private lobby and the room join start work; every EOS attempt to reach the voice signaling server (`signaling-service-prod.use1.live.rtcp.on.epicgames.com`, at 0, 2, 5 and 20 s) ends with `LogWebSockets Warning: Lws(Error): SSL error: unable to get local issuer certificate (preverify_ok=0;err=20;depth=2)` → `[MediaService] Connection error … WebSocketConnectionError … "client connect failed"` → `Conference End. ResultCode=[EOS_NoConnection] Details=[Failed to initialize a websocket connection]`. Clock within 5 s of Epic (the 3 h difference was the UTC−08:00 time zone). The desktop passes the same test. Round 4's timeout line showed a later SDK timing warning (`TickTracker`) instead of this error (fixed: see below).

**Mechanism (confirmed by analysis and reproduction on the desktop, 2026-12-03):**
- `EOSSDK-Win64-Shipping.dll` is 1.19.1.2-53289219. Its voice signaling uses libwebsockets 3.0 with OpenSSL 1.1.1n, whose trusted roots are copied from the Windows `ROOT` store (`CertOpenSystemStoreW`/`CertEnumCertificatesInStore` imports, then `X509_STORE_add_cert`). Its HTTP uses libcurl with Windows' Schannel instead, so sign-in uses Windows' own verification. Evidence: DLL imports and strings, plus Epic's lobby websocket and voice behaving differently on the laptop.
- Epic's voice server sends `use1.live.rtcp.on.epicgames.com` → `Amazon RSA 2048 M01` → `Amazon Root CA 1` **cross-signed by `Starfield Services Root Certificate Authority - G2`** (depth 2).
  - OpenSSL accepts it only if the store holds `Amazon Root CA 1` (self-signed) or `Starfield Services Root CA G2`.
  - The lobby websocket (`api.epicgames.dev`) chains to `GTS Root R4` cross-signed by `GlobalSign Root CA`, which is long present in Windows. That is why lobbies work and voice does not.
- Desktop store (the same enumeration as the SDK, read-only): `Starfield Services Root CA G2` present, in `LocalMachine\AuthRoot`, the store where Windows' automatic root certificate update puts roots it fetches on demand; `Amazon Root CA 1` absent.
- Reproduction with this store minus those two roots:
  - OpenSSL fails with exactly `depth=2 … Amazon Root CA 1 … verify error:num=20:unable to get local issuer certificate`.
  - Godot's mbedTLS fails with `-0x2700` (certificate verification failed) (`voice_cert_probe`).
  - With the full store, both verify.
- Windows downloads missing roots from Microsoft's trusted root program only when a Windows TLS client (Schannel/CryptoAPI) meets them; the SDK's OpenSSL never triggers that. A PC that has never used a Windows TLS client on an Amazon-chained site therefore lacks both roots.

**Not confirmed:**
- The laptop's actual store contents (read-only check: PLAYTEST.md "Round 5" R1).
- Why Windows has not fetched the root there: no Windows TLS client met it yet, automatic root updates turned off by policy, or Microsoft's update servers unreachable.
- Whether the SDK reads the store once per process or per connection, so the repair tells the player to restart.

**External reports (read 2026-12-03):**
- Unreal forum "EOS SDK missing certificate for voice" (2026-04): the same error, fixed by installing `Starfield Services Root CA G2`. SDKs 1.17.0 to 1.19.0.3 did not help, and shipping a `cacert.pem` through Unreal's `[Http]DefaultCACertFile` had no effect.
- Unreal forum "Rare certificates issues on EOS 1.17.1.3" (2025-11 to 2026-01): the same SSL text on the lobby websocket. That variant has other causes (DNS, antivirus, firewall; Epic staff) and remains unresolved.
- Epic knowledge base article (SebBergy, updated 2026-11-18): "AWS transitioning to a different root certificate". Its remedies, in order:
  1. Use SDK 1.17.1.3 or later. MFT has 1.19.1.2 and still fails.
  2. Run Windows Update.
  3. Pull the certificate with `curl https://account-public-service-prod03.ol.epicgames.com/account/`. That service has the same Amazon chain (verified); Windows' `curl.exe` uses Schannel, so Windows fetches the root.
- EOS SDK release notes up to 1.20.1.2 (2026-12-01) list no certificate change. EOSG 3.0.0 (SDK 1.20.1.2, released 2026-12-03) is a major plugin update with regenerated bindings and no documented fix: not adopted in Batch 03.
- Amazon Trust Services repository: subject public key hashes `Amazon Root CA 1` `fbe30180…` and `Starfield Services Root CA G2` `2b071c59…` (`EOSCertificates.VOICE_ROOTS`). They are verified against Epic's chain and the desktop store. Mozilla plans to remove Starfield G2 in April 2027, and Google removed it in 2023; Microsoft trusts both.

**What MFT does now (`net/eos/eos_certificates.gd` `EOSCertificates`, child of `EOSProvider`):**
- **Read-only root check** (`check_store`, at sign-in and after a rejected certificate). It reads the same Windows store as the SDK (`OS.get_system_ca_certificates()`, unexpired roots only), hashes each root's subject public key (`spki_sha256`, a small DER reader) and logs "Windows root certificates for Epic's voice service …: Amazon Root CA 1 present/missing, Starfield Services Root CA G2 present/missing (N roots in the store)". It warns when both are missing.
- **Failure classification** (`EOSSdkLog.classify`/`_track_voice`):
  - SSL/TLS certificate lines from RTC, WebSockets or Lobby categories → `certificate`.
  - Websocket connection failures without one → `connection`.
  - SDK timing warnings are ignored.
  - The most important problem of the lobby is kept (`voice_problem`): certificate > connection > error > warning; a later, lesser line never replaces it. It is reset on leaving.
  - `voice_failure_detected` reaches `EOSProvider._on_voice_failure` (`rtc.failure`, F3 "failure: certificate"). The voice server host comes from the SDK's join line.
- **Immediate, specific failure:** on `certificate` the voice channel fails at once with `EOSVoiceTransport.CERTIFICATE_MESSAGE` (round 6: "Voice chat setup needed: a Windows security certificate is missing."), shown in the lobby. The 20 s timeout names the likely cause:
  - offline network;
  - certificate;
  - voice server unreachable (firewall, proxy, security program);
  - no voice room;
  - EOS never started joining (room membership);
  - otherwise still waiting.
  
  Microphone problems stay separate (`Microphone:` line). A late room connection still recovers the channel.
- **Voice server check** (`verify_server`, once per host after a certificate failure). It opens a TCP connection and a TLS handshake that verifies the chain and the name against the current Windows roots, then closes; no data is sent. Results: trusted / untrusted (missing root, or a program intercepting secure connections) / unreachable (firewall, proxy, network) / no address / timeout.
- **Repair ("Voice chat setup"), started by the player only.** The mechanism is unchanged since round 5; round 6 reworded the dialogs (owner brief "Batch 03 Final Corrections" 03):
  - Where: the lobby offers the dialog **by itself once per game run** when voice fails and `repair_action()` is available (`VoiceRepair.offer`; not during `--voice-selftest`), and keeps an **Enable Voice Chat…** button while voice is not connected. A failed voice self-test offers it in its result dialog. Code: `VoiceTransport.repair_action`/`repair_explanation`/`run_repair`, `ui/voice_repair.gd` `VoiceRepair` (one flow at a time).
  - Consent: **Voice chat setup** — "Voice chat requires a Windows security certificate that is currently missing. Allow Windows to retrieve the required certificate from Microsoft's trusted certificate service." → **Enable Voice Chat** / **Not Now**. Not Now has the focus and is the Escape choice, so Enter while typing in chat cannot consent; nothing runs without Enable Voice Chat.
  - It then runs `%SystemRoot%\System32\curl.exe` (absolute path, fixed arguments, no `--ssl-no-revoke`) on Epic's documented URL in a thread (≤ 30 s; notice "Windows is retrieving the certificate…") and reads the store again (`EOSCertificates.repair`, unchanged).
  - Success: **Voice chat ready** — "The required security certificate is now available. Restart the game to enable voice communication." → **Restart Game** (same command line) / **Later** (Escape).
  - Failure: **Voice chat setup** — "Voice chat setup could not be completed. Check the internet connection or run Windows Update, then try again. You can keep playing without voice chat." → **Retry** / **Details** / **Continue Without Voice** (Escape). Details shows the technical result (`EOSVoiceTransport.repair_result` keeps `EOSCertificates.repair`'s message: exit code, curl output, policy/Windows Update hint) and returns.
  - Player-facing texts contain no SSL/TLS/RTC/EOS/root wording (unit check); the technical detail stays in F3 (`Voice certificates:`, `failure: certificate`, the SDK's most important problem), the log and Details. The procedure is never described as approving a game-specific certificate.
  - MFT installs no certificate, never disables, bypasses or ignores certificate verification, changes no Windows or firewall setting and sends no player data. Players can always continue without voice.
  - A Windows without `curl.exe` (before Windows 10 1803) gets the failure dialog; Details says to run Windows Update.
- Self-test: `PASS/FAIL Windows root certificates for Epic's voice service (…)` before the room join (not fatal). On FAIL the result dialog offers the repair.

**Rejected:**
- Disabling or relaxing verification: forbidden, and not possible in the SDK anyway.
- An application-local CA bundle: the SDK has no option for it (`EOS_Platform_Options` has none), the forum report shows Unreal's setting does not reach the SDK, and OpenSSL's `SSL_CERT_FILE` would be an undocumented, unverified side channel.
- Installing certificates from the game.
- Running the repair automatically or silently.
- Spawning PowerShell, or `certutil -urlfetch`: commonly flagged by security software.
- Upgrading to EOSG 3.0.0 in this batch.

**Distribution strategy (for MFT-based games):**
1. Ship the detection, checks and the player-started repair (this round).
2. Document a pre-flight for players and testers: R1/R2 in PLAYTEST.md "Round 5". A store page or installer FAQ can say "if voice chat asks for setup, choose Enable Voice Chat or run Windows Update".
3. An installer, if a future game has one, may run the same Windows TLS request with the player's consent. It must never import certificates itself.
4. Re-check Epic's chain and the SDK release notes when updating the EOS SDK (Batch 06 release check), and update `VOICE_ROOTS` if Epic's voice service changes CA.

Tests (2026-12-03, desktop, which has the root):
- unit `voice_certificates` and `voice_failure_classification` (lines from the laptop log): PASS.
- `voice_cert_probe` 12/12 PASS: store; voice server trusted; laptop condition reproduced by removing the two roots; unreachable; no address; runner and exit codes; missing `curl.exe`.
- `voice_cert_flow_probe` 14/14 PASS with real EOS (dev1): the laptop's SSL line injected, the channel fails with the message, lobby button and text, F3 lines, server check, real connection recovers, leave forgets, confirmation gate.

The real repair was not run here (it can add a root to this PC's store).

**Human result (round 5 playtest, owner, 2026-12-03): PASS on the laptop.** It detected the problem by itself, offered the repair, asked for consent, and the repair restored voice; no manual certificate installation, PowerShell/CMD or firewall change was needed. Desktop and laptop then talked through EOS voice in both directions.

Round 6 tests (2026-12-03, desktop): unit `voice_certificates` (+ `repair_result` wording, non-technical texts) PASS; `voice_setup_dialog_probe` 15/15 PASS (scripted transport: consent with Not Now focused, Escape = Not Now, one flow at a time, success → Restart Game / Later without restarting, failure → Details and back, Retry, Escape = Continue Without Voice, offered once per run); `voice_cert_flow_probe` 19/19 PASS with real EOS (lobby text and Enable Voice Chat button, dialog offered by itself, Escape runs nothing, not offered twice, plus the round 5 checks); `voice_cert_probe` 12/12 PASS (mechanism unchanged). The round 6 dialogs are **not** human-tested (the laptop now has the root; this desktop's store was not changed to reproduce the condition).

### Voice self-test
`PBZ.exe -- --voice-selftest` (source: `godot --path . -- --voice-selftest`): `VoiceSelfTest` (`audio/voice/voice_self_test.gd`, added by `App._ready`) waits for sign-in, hosts a private one-player lobby in echo mode, sends 1.5 s of a quiet 330 Hz tone (never the microphone) straight to the transport and checks: frames accepted, the server delivers this player's stream, the tone came back (frames with sound ≥ half of the sent frames), played through a voice speaker, Voice bus peak above −60 dB (windowed only). It logs `[voice-test]` lines with the transport diagnostics, leaves the lobby and shows a PASS/FAIL dialog; the player hears a short tone. It proves sign-in, room connection, sending, the server round trip, receiving and playback on that PC and network; it cannot prove that two players hear each other. `PBZ.exe -- --voice-echo` starts the normal game in echo mode: host a lobby and speak to hear your real microphone back through EOS.

### Reading the F3 voice lines
- `Voice:` channel · mode · gate open/closed/off · outgoing state (round 4).
- `Microphone:` status · selected (preference) · in use · driver (what Windows opened) · data flowing / no data N s · rates · level · chunks (with sound) · opens, recoveries, last open error (round 4, `MicCapture.diagnostics_line()`; device names shown only on screen, never logged).
- `Audio output: selected … · in use …` (`Audio.output_device()` vs `active_output_device()`).
- `Voice network (EOS): sent N frames (with sound S, refused R, channel down C) · received N frames (with sound M) · echo N · metadata tx/rx`: "sent" rises only while transmitting, "with sound" only for frames whose chunk had sound; "refused" = `send_audio` errors; "channel down" = frames dropped because the room was not connected; "received" rises about 100/s per other participant in the room even in silence, its "with sound" (all senders, echo included) only while someone's audio has sound.
- `EOS voice room: connected · receive registered · others in room N · audio callbacks N (own, other room, invalid, overflow)`.
- `EOS room #xxxxxxxx · name <result> · connected query <result> · EOS join notifications N · room events N, connected/disconnected x s ago (reason) · failure: certificate|connection · network online · clock within 5 s of Epic` (round 4/5): the fingerprint must be equal on both PCs; "EOS join notifications 0" means EOS never tried to join the room; "failure" appears when the SDK log classified one (round 5).
- `Voice certificates: Amazon Root CA 1 present/missing, Starfield Services Root CA G2 present/missing (N roots in the store) · voice server check trusted|untrusted|unreachable (<host>) · repair …` (round 5): at least one root must be present; "untrusted" = this PC's roots do not verify Epic's voice server.
- `EOS SDK (most important voice/lobby problem): …` (round 5; round 4 showed the last one, which a later timing warning could replace).
- One line per other player: `Name …abcd: EOS: in room, audio enabled, speaking, rx N (x s ago) · with sound N (x s ago) · playback: <tap> playing gain G, N pushed · volume V %, muted by you / by the host`.
- `Voice output: Voice bus V %, peak P dB · speakers, audible routes · speaking · unknown senders`.
- `EOS voice error:` (refusals, disconnects), `Voice error:` (channel failed), `Voice problem:` (microphone). Player ids are shortened to their last 4 characters; lobby codes stay masked.

## Remote voice routing (Batch 03 Tasks 19, 21–22)
- Reusable endpoint: `game/objects/voice_device.gd` (`VoiceDevice`, `net_entity` + `interactable`). Exports `channel` (devices with the same channel are paired), `profile_id`, `display_name`, `volume`, `range_override`, `pedestal` (floor station instead of a wall panel). Any future speaker type only has to provide the contract Voice uses: `receives_from(route_key)`, `speaker_position()`, `voice_profile()`, `hearing_range(voice_range)`, `is_held_by(user_id)`, plus `volume`.
- Talking: hold E while aiming at the device (`interact_locally` → `begin_local_hold()`: `Voice.begin_device_hold(self)` sets `Voice.tx_route` = the device `net_id`, and `WorldSync.request_interact` asks the host). The hold is the transmission: it ignores push-to-talk and voice activation, but respects "Microphone off", the notice, host mute and suppressions. Release E, leave reach (interact distance + tolerance), open a menu/text field or leave the match → `end_local_hold()` (`WorldSync.request_entity_action(self, &"release")`). Scripted test characters release explicitly.
- Authority: the host owns `holder` (one talker per device; a second player sees no prompt), validates reach every frame (`_host_hold_valid`, +0.5 m slack), releases when the talker leaves, walks away or the match ends, and replicates `holder` (`get_state`/`apply_state`, so late join in Batch 04 restores it). Voice metadata carries the route index; the host accepts it only while `is_held_by(sender)` (`Voice._host_validate_route`), otherwise the voice is plain proximity. A player muted by the host cannot take a device, and a holder who gets muted is released by the host and ends their local hold (B06-V10), so a muted player can neither talk through nor block an intercom.
- Playback: each listener plays a routed voice from every receiving device's speaker (`VoiceTap.Kind.DEVICE`, profile bus) through `Acoustics` and the device's hearing range, and from the talker's head (DIRECT). Only the loudest of those taps gets gain, so a listener near both hears it once (no duplicate, no echo). Devices never re-transmit what they play (no feedback loop); the talking device does not receive itself; the talker never hears their own voice.
- Indicator light: white while held, light gray while a paired device is transmitting, dark when idle.
- `WorldSync.request_entity_action(entity, action)` / `_rpc_entity_action` (new, generic): client → host action on an entity's `host_action(player, action)`; the host derives the player from the sender.
- Test map (comms area): Intercom rooms A (x 14..20) and B (x 22..28), z 20..26, north doors, wall intercoms on channel `intercom_demo` (profile `intercom`); radios `RadioSouth` (−14, 0, 40; far south at the start of the voice range lane, "Radio demonstration" sign beside it) and `RadioNorth` (8, 0, −20; north side of the arena, about 8 m east of the north door and its lamp switch) on channel `radio_demo` (profile `radio`, pedestals). Human status: intercoms PASS (Batch 03 round 5, owner); radios not yet human-tested (the owner did not find them) → Batch 04. A device is a fixed test object, not an inventory item: no batteries, frequencies or progression. Signs: `IntercomSign` (21, 18.6), `RadioSign` beside the south radio.
- **Adding a device:** place a `Node3D` with `game/objects/voice_device.gd` (or call the generator's `_voice_device()`), give paired devices the same `channel`, pick a `profile_id` (or add a `VoiceProfile` to `VoiceConfig.profiles`), set `display_name`, optional `volume`/`range_override`/`pedestal`. It must be a world entity (`net_entity` group; `WorldSync` assigns `net_index`) so holds replicate. A different speaker type (e.g. a speaker without a talk button) implements the routing contract above and joins `net_entity`; Voice finds receivers through `receives_from()`.

## Audio profiles (Batch 03 Task 20)
`audio/voice/voice_profile.gd` (`VoiceProfile`) resources in `audio/voice/profiles/`, listed in `VoiceConfig.profiles`: `natural` (unprocessed), `intercom` (+2 dB, 300 Hz–4 kHz band, light atan distortion, 12 m speaker range), `radio` (+1 dB, 500 Hz–3 kHz, lo-fi crunch, 6 m speaker range). Fields: `volume_db`, `highpass_hz`, `lowpass_hz`, `distortion`, `distortion_mode`, `hearing_range`. Each tap's bus has the acoustic low-pass as effect 0 (`Audio.acquire_bus`), followed by fresh profile effect instances (filters, then distortion). Only band limiting and mild distortion: no pitch, formant or voice transformation. Replace or edit the .tres files; a profile with all zeros plays the voice unprocessed.

## Recording station (Batch 03 Tasks 23–24)
- `game/objects/recorder_station.gd` (`RecorderStation`, interactable, local only) + `audio/voice/voice_recorder.gd` (`VoiceRecorder`) + panel `ui/recorder_panel.gd` (`RecorderPanel`: Record, Stop, Play, Clear, Loop checkbox, duration, input meter, status; modal: cursor released, movement blocked; Escape/E or leaving the match closes it).
- Records only the local microphone, only after Record, up to `VoiceConfig.recorder_max_seconds` (30 s), in memory as 16-bit PCM: never sent, saved, logged or analysed. Refused while the notice is not accepted or the mode is "Microphone off". While recording, all voice transmission is blocked (suppression `&"recording"`) and the microphone is requested as `&"recorder"`.
- Playback through the station's own `AudioStreamPlayer3D` (bus Voice) registered with `Acoustics` like any positional source, so walking away, through doors, around corners and behind walls changes it. Looped playback stops after `max_loop_seconds` (300 s). Only the local player hears it.
- Cleared when the player presses Clear, when the match ends or the player leaves (station leaves the tree), and when the game closes. Records only your own microphone: never other players.
- It validates capture, playback and the acoustic model, not network voice transmission.
- Test map: recording block west of the sound area: Studio (x −24..−16) and Neighbour (x −32..−24), z 22..30, `StudioNorthDoor` and `StudioConnectingDoor`, zones `studio`/`neighbour` + portals; station at (−20, 0, 28.6) against the south wall. Five numbered floor marks (near; through the north door; round the corner west of the door; behind the south wall; neighbour room) and the wall-mounted `RecordingSign` beside the door guide a solo test of distance, door muffling, open doors, corners and walls (testing_diagnostics.md "Test map").

## Disable, replace or extend (Batch 03 Task 39)
| System | Disable | Replace / extend |
| --- | --- | --- |
| Voice (all) | `communication/voice_enabled = false` (no RTC room, transport, capture or voice settings) | transport: implement `VoiceTransport` and return it from `NetworkProvider.create_voice_transport()` (Steam later); playback/routing stays in `Voice` |
| Text chat | `communication/text_chat_enabled = false` | `ChatPanel` is a reusable Control; server rules in `Session` (sessions.md "Chat") |
| Voice tuning | — | `VoiceConfig` resource (`communication/voice_config`): ranges, VAD, gain, curve, rates, recorder length |
| Audio profiles | profile with all zeros = unprocessed | edit/add `VoiceProfile` .tres files in `VoiceConfig.profiles` |
| Acoustics | `AcousticConfig.enabled = false` (distance only) | `AcousticConfig` (`audio/acoustic_config`), materials, zones, portals (audio.md "Acoustics") |
| Devices, recorder | leave them out of the map (they are map objects) | `VoiceDevice` contract; `RecorderStation` is self-contained (station + `VoiceRecorder` + `RecorderPanel`) |
| Player management, vote kick | `administration/player_management_enabled`, `administration/vote_kick_enabled` | panel extension hooks, `administration/*` thresholds (administration.md) |
| Sounds | — | audio library ids (audio.md "Library and replacement"); emitters via `SoundEmitter.sound_id` |

## Known limitations (Batch 03)
- **Resolved: network voice between two PCs failed in the round 2–4 playtests (BUG-001).** Cause (round 5): the laptop's EOS SDK rejected Epic's voice server certificate because its Windows root store lacked both voice roots ("Voice certificate failure"). The player-started repair fixed it; two-PC EOS voice confirmed by the owner (round 6, 2026-12-03). Two EOS identities hearing each other, real microphones, devices, Windows microphone privacy denial and three or more players: not verified by automation (HUMAN TEST REQUIRED, docs/archive/mft-1.1.0/batch03/PLAYTEST.md). Local multi-instance tests use the development ENet transport, not EOS; the EOS echo test proves one participant's server round trip only.
- No echo cancellation or noise suppression (manual EOS audio; Godot has none): use headphones; voice activation plus the noise floor handles steady noise only.
- Speaking intensity depends on the microphone and its distance to the mouth (±10 dB); calibration narrows it. Metadata is not verifiable against EOS audio (bounded by the host).
- Acoustics is a box-zone/portal approximation: no reflections or reverb, constant diffraction factor, open-top rooms count as roofed, low walls attenuate instead of routing over.
- Global mute over EOS relies on the hard mute plus legitimate clients; the development transport has no transport-level enforcement.
- Since Batch 04, exclusions, admin mutes and vote cooldowns migrate with the host; a running vote is cancelled by a host change (administration.md "Recovery and host changes"). Exclusion lasts for the current session only (no permanent bans).
- The recorder plays only to the local player and does not test network transmission.

## Recovery (Batch 04 Tasks 34–36)
- The voice transport runs in every session state, recovery included. EOS: the RTC room belongs to the
  lobby, so members who stay in the lobby keep talking while gameplay authority moves; route and
  intensity metadata need the host link and pause. A client that lost and rejoined the EOS lobby
  restarts its transport (`Voice.restart_transport`). ENet dev voice (`PeerVoiceTransport`) needs the
  host link (`Session.link_up()`) and resumes when it is back. Certificate repair and validation are
  unchanged.
- A recovery phase that freezes the game ends device holds (intercoms, radios); device state migrates
  as an entity; admin mutes are reapplied by the new host and keep applying through devices.
- `Voice` does not check reservations: audio that arrives is played. With local ENet a reserved (away)
  player's connection is gone, so nothing arrives; with EOS, voice follows lobby membership, so a
  reserved player who is still in the EOS lobby stays audible (Batch 06 O-07 correction). Local preferences
  (mute, volume, microphone mode/device) are never part of snapshots and survive recovery.
- Text chat: a client without a host link gets "Not connected to the host; the message was not sent.";
  a returning client keeps its chat history (no duplicate history is sent).
- Limit (EOSG): no `JoinRTCRoom`/`LeaveRTCRoom` bindings, so voice can only follow lobby membership.

Human (owner, real EOS, desktop + laptop, Batch 04 closure): two-way voice after a late join, after a match restart under a new host and after host migration and reconnection; host global mute also blocks intercoms, radios and the local recording station: PASS. Not human-tested: voice after an F8/Wi-Fi interruption without restarting (Batch 06).

Human (Batch 06 final validation, owner, real EOS, desktop + laptop, 2026-12-05): two-way lobby and gameplay voice, push-to-talk, voice activation, intercom, host global mute (the muted player cannot override it; the local recorder stays restricted while muted), unmute, two-way voice after host migration and after a reconnection: PASS. Not repeated in that test: radios and distance/wall/door attenuation (validated in Batches 03–04). Deferred after MFT 1.0.0: several simultaneous speakers, group intercom/radio routing, voice after an F8/Wi-Fi interruption (docs/archive/mft-1.1.0/batch06/PLAYTEST.md). An unexpected transmission seen during that test came from Voice Activation being the chosen mode (owner: settings misunderstanding, not a defect).

## Text chat (Batch 03 Tasks 05–06)
- Channels (v1.1.0): global (every connected player receives every valid message regardless of position), team and party (text only; see "Text chat channels" below). No proximity text or private messages.
- Server side is the Batch 01 `Session` chat (sessions.md "Chat"): host sanitizes (`TextRules.sanitize_chat`: control/format characters removed, whitespace collapsed), truncates to `online/chat_max_length`, rate-limits (`online/chat_burst_count` per `online/chat_burst_window_sec`, private notice when exceeded) and broadcasts; receivers sanitize again and render plain text (no BBCode). System messages (lobby created, joins, leaves, moderation) never contain the lobby code.
- In-match HUD: `ui/hud/chat_panel.gd` (`ChatPanel`, reusable `Control`; `MatchHud.chat`). Bottom-left, 520 × 240 px, anchored with offsets (`PANEL_SIZE`, `MARGIN`: 16 px from the left, 80 px above the bottom; the controls hint it used to clear was removed in round 3, the position was kept); never assign `position` after an anchor preset (round 2 C01: that put the panel above the top of the screen, so chat worked but was invisible). Shows the session history (lobby messages included); messages stay visible 10 s after the last activity, then fade over 2 s. `chat_open` (Enter) opens the input and a background and makes the history scrollable (mouse wheel); Enter sends (empty = just close); Escape cancels without opening the escape menu; losing focus closes it. A notify sound plays for other players' messages, the error sound for private notices.
- Focus (Task 06): while the field has focus `App.gameplay_input_allowed()` is false (controls.md "Input handling"): no movement, jump, crouch, interaction or camera; push-to-talk ignores keys while `App.text_input_focused()`. The world keeps running (nothing pauses).
- Disable: project setting `communication/text_chat_enabled = false` → no HUD chat, the lobby hides its input row, `Session.send_chat` and the host ignore messages (system messages still appear in the lobby log).
- Test: `input_gate_probe` chat checks (see controls.md), including on-screen checks since round 2 (open input and history inside the window, real key events typed into the visible field, sent message in the visible history, fade-out, history on reopen) → PASS; `screenshot_probe --shot-match --shot-chat` (open chat with typed text, a sent and a sample received message) for a visual check.

### Text chat channels (v1.1.0 Task 10)
- Channels: `global`, `team`, `party` (`Session.CHAT_CHANNELS`). `Session.send_chat(text, channel = "global")`; clients send `_rpc_chat_request(text, channel)` (two arguments since protocol 5). The host (`_host_chat`) refuses unknown channels silently, applies the rate limit (refused channels count too, PR #9 review), and refuses a channel the sender may not use with a private notice (`Groups.chat_problem`: "Team chat is not available.", "You are not on a team.", "Party chat is not available.", "You are not in a party."), applies the same sanitizing, then delivers a team or party line only to the connected current members, sender included (`Groups.chat_recipients`, evaluated at send time: someone who changed team no longer receives the old team's lines). Global lines are broadcast as before.
- Entries carry `channel` (`global`, `team`, `party`, or `direct` for private information lines from `Session.info`, such as party invitations). Receivers keep unknown values as `global`. A joining peer receives only the recent `global` non-notice lines (`_send_chat_history`): team, party and private lines never reach anyone else later.
- Interface: team and party lines start with "[Team] "/"[Party] " (`ChatPanel.channel_prefix`; plain text in the theme's colour). Lobby: a channel selector beside the input (hidden when only global is available; `Groups.chat_channels`). In-match HUD: Tab cycles the channel while typing (instead of moving the focus); the placeholder names the channel. In both, a leading `/g`, `/t` or `/p` picks the channel for one message (`ChatPanel.parse_command`).
- Configuration: `teams/text_chat`, `parties/text_chat` (groups.md); `communication/text_chat_enabled = false` still disables every channel.
- Voice is unaffected (no team, party or private voice).
- Tests: unit `test_group_chat` (team delivery, refusals, unknown channels, private lines kept out of the joiner history, commands, prefixes) and `test_comm_packet_sizes` (widest line with channel 964 B; request with channel within 1170 B): PASS. Multi-instance delivery: e2e `groups` (v1.1.0 Task 14).

## Batch 06 corrections (docs/archive/mft-1.1.0/batch06/BUG_REGISTER.md)
- Recording station (V01): refused while the host has muted the player; a running recording stops when the mute arrives (as the Batch 04 human result already described).
- Transmission (V04/V05/V06): sent frames clear the pre-roll and blocked frames are never kept, so a voice-activation start never sends test, recording or muted audio, nor repeats sent audio; the chunk watchdog stops the current transmission only (a frame hitch no longer drops a held push-to-talk); the EOS self-test suppresses microphone sending (`selftest`).
- Playback (V03): metadata older than `speaker_timeout_ms × META_PLAYBACK_TIMEOUT_FACTOR` (3) is ignored (no stale route or intensity after a host loss).
- ENet development transport (V07): only 8–96 kHz, non-empty, even-sized frames are relayed. Metadata order bytes are unique per session (V08). An intercom/radio held by someone else ends the local hold (W07).
