# Communication (text chat, voice, remote voice routing)

Global text chat, microphone capture, voice transmission, lobby and proximity voice, speaking
intensity, voice noise events, remote voice routing (intercoms, radios) and the solo recording
station. Acoustic propagation shared with world sounds: audio.md "Acoustics". Moderation (mutes,
kicks, votes): administration.md.

## Voice architecture (Batch 03 Task 03)

### Inspected
| Item | Finding |
| --- | --- |
| EOS integration | EOSG 2.3.1 (EOS C SDK 1.19.1.2), MIT; lobbies + `EOSGMultiplayerPeer` P2P (networking.md). Lobbies were created with `enable_rtc_room = false` until Batch 03 |
| EOS voice | Lobby RTC room (`enable_rtc_room`, `local_rtc_options`: `use_manual_audio_input`, `use_manual_audio_output`, flags); signal `lobby_interface_rtc_room_connection_changed_callback`; `EOS.Lobby.LobbyInterface.get_rtc_room_name` / `is_rtc_room_connected` / `hard_mute_member`; `RTCAudioInterface.send_audio` (int16 frames as `PackedInt32Array`, `sample_rate`, `channels`), `add_notify_audio_before_render` (`unmixed_audio` → one callback per participant, buffer = Array of int16 + sample rate + channels), `update_sending`, `update_receiving` (per participant), `update_participant_volume`, `add_notify_participant_updated` (speaking flag, audio status), audio input/output state; RTC Data channel also exists (unused) |
| EOSG callback dispatch | Source at tag 2.3.1 (`src/rtc_audio_interface.cpp`, `src/utils.h`): the callbacks call `emit_signal` directly from the EOS callback; EOS may run audio callbacks off the main thread, so MFT only queues them under a mutex. Upstream sample `sample/test_manual_audio_output.gd` uses the same manual input/output path |
| Client policy / permissions | Not visible from the repository; tested live instead (below) |
| Microphone capture | Godot `AudioStreamMicrophone` on a muted capture bus with `AudioEffectCapture` (needs project setting `audio/driver/enable_input`); the OS device opens only while a microphone stream plays |
| Devices | Godot `AudioServer.get_input_device_list()` / `input_device`, `get_output_device_list()` / `output_device` (WASAPI on Windows; "Default" follows the system default). EOS device enumeration is irrelevant with manual audio (reported 0 devices) |
| Noise suppression / echo cancellation | EOS applies platform AEC only to EOS-captured devices (`set_input_device_settings.platform_aec`); with manual input it does not apply, and Godot has neither → **not offered** (no non-functional setting) |
| Transport limits | EOS P2P packets ≤ 1170 bytes, no fragmentation (networking.md); voice audio does not use it (EOS RTC servers carry it); voice metadata packets are a few bytes |
| Godot audio | Buses Master, Music, UI, Effects, Ambience, Voice; `Audio.play_at` pooled 3D one-shots, `SoundEmitter`, head `AudioListener3D` (audio.md) |

Live probe (`tests/probes/eos_voice_probe.tscn`, real EOS, one identity, 2026-12-03): lobby with an RTC room created → room name available → **RTC room connected** → 200 manual 10 ms frames at 48 kHz accepted (`Success`), 44.1 kHz frames accepted → `update_sending` disabled/enabled `Success` (participant audio status 2/1) → `hard_mute_member` by the owner `Success` (status 3 = AdminDisabled) → lobby destroyed: **PASS**. So the owner's EOS product and client policy allow lobby voice. Receiving another participant's audio needs a second identity: HUMAN TEST REQUIRED.

### Selected: EOS lobby RTC voice with manual audio input and output
- **Transport:** the lobby's EOS RTC voice room (Epic voice servers; encoding, jitter buffering and relaying by the SDK). It lives exactly as long as the lobby, so the same room carries lobby voice and match voice (no channel reconnect at match start, restart or return to lobby).
- **Manual input:** MFT captures the microphone itself (Godot), applies gain, voice activation / push-to-talk / device hold, measures speaking intensity, and calls `send_audio` with 10 ms int16 frames only while transmitting. Nothing reaches EOS otherwise.
- **Manual output:** EOS does not play anything; MFT receives each participant's decoded PCM (`audio_before_render`, unmixed) and renders it through Godot players: 2D in the lobby, 3D (acoustics, distance, direction) in a match, and at remote device speakers (intercom/radio). This is what makes per-speaker volume, spatial playback, obstruction, routing and profiles possible with EOS voice.
- **Metadata** (speaking intensity, device routes) goes over the existing host-authoritative P2P session (small packets), validated and bounded by the host.
- **Moderation:** local mute = stop rendering + `update_receiving(participant, false)` (no download); host global mute = EOS `hard_mute_member` (EOS stops distributing that participant's audio) + session state that legitimate clients enforce on send and receive.
- **Replaceable:** `VoiceTransport` contract (`net/voice/voice_transport.gd`); provider returns its implementation (`NetworkProvider.create_voice_transport()`). The development ENet provider uses a PCM-over-P2P transport for local multi-instance tests (not EOS evidence). A Steam provider would implement the same contract.

Reasons: reuses the validated EOS lobby and its free voice service (no new account, credential, paid service or native dependency); the SDK handles Opus encoding, packet loss and relays; manual audio keeps every audio decision inside MFT. Rejected: EOS automatic audio output (no positional playback, per-route filtering or recorder reuse); custom voice over EOS P2P (no Opus encoder in Godot; raw PCM ≈ 700 kbps per speaker through the host, and the 1170-byte packet limit); third-party Opus GDExtensions (new native dependency and licences for no gain over EOS).

### Dependencies and licensing
No new dependencies. EOS SDK voice is part of the already-shipped `EOSSDK-Win64-Shipping.dll` (EOS SDK licence; free voice service). EOSG is MIT. Opus is inside the EOS SDK.

### Performance (measured with a GDScript micro-benchmark, desktop)
- Receive: int16 Array → stereo float buffer ≈ 21 µs per 10 ms frame per speaker (≈ 2 ms CPU per second per active speaker).
- Send: capture → gain → int16 + RMS ≈ 34 µs per 10 ms frame (≈ 3.4 ms per second while transmitting).
- Bandwidth: decided by EOS voice (Opus); MFT metadata ≤ 10 packets/s of a few bytes per transmitting speaker.
- Lower-spec laptop: expected 2–3× these numbers, well below a frame budget. HUMAN TEST REQUIRED for real load.

### Security and privacy
- No audio leaves the PC unless the player accepted the microphone notice and the mode/key/device hold says transmit; the microphone is opened only while transmission or a local test/recording is enabled.
- Microphone tests and recordings are local only, kept in memory, never sent, saved or logged; cleared on leaving the session and on exit.
- No transcription, voice profiling or analytics. Logs contain states and errors only, never audio.
- Speaking intensity from other players is clamped by the host and receivers; ranges are capped by configuration, never by the sender.
- Global mute is enforced by EOS (hard mute) and by every legitimate client; a modified client could still render audio EOS delivers to it — acceptable for a template (documented in administration.md).

## Text chat (Batch 03 Tasks 05–06)
- Global only, in the lobby and during matches: every connected player receives every valid message regardless of position. No proximity text, private messages, teams or parties.
- Server side is the Batch 01 `Session` chat (sessions.md "Chat"): host sanitizes (`TextRules.sanitize_chat`: control/format characters removed, whitespace collapsed), truncates to `online/chat_max_length`, rate-limits (`online/chat_burst_count` per `online/chat_burst_window_sec`, private notice when exceeded) and broadcasts; receivers sanitize again and render plain text (no BBCode). System messages (lobby created, joins, leaves, moderation) never contain the lobby code.
- In-match HUD: `ui/hud/chat_panel.gd` (`ChatPanel`, reusable `Control`; `MatchHud.chat`). Bottom-left; shows the session history (lobby messages included); messages stay visible 10 s after the last activity, then fade over 2 s. `chat_open` (Enter) opens the input and a background and makes the history scrollable (mouse wheel); Enter sends (empty = just close); Escape cancels without opening the escape menu; losing focus closes it. A notify sound plays for other players' messages, the error sound for private notices.
- Focus (Task 06): while the field has focus `App.gameplay_input_allowed()` is false (controls.md "Input handling"): no movement, jump, sprint, crouch, flashlight, interaction, throw/drop, view toggle or camera; push-to-talk ignores keys while `App.text_input_focused()`. The world keeps running (nothing pauses).
- Disable: project setting `communication/text_chat_enabled = false` → no HUD chat, the lobby hides its input row, `Session.send_chat` and the host ignore messages (system messages still appear in the lobby log).
- Test: `input_gate_probe` chat checks (see controls.md) → PASS.
