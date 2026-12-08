"""Generate MFT's original placeholder sounds and menu music (Python 3 standard library only).

Usage (from the project root):  python tools/generate_audio.py
Output: assets/audio/ui/*.wav, assets/audio/music/menu_loop.wav, assets/audio/player/*.wav,
assets/audio/interactions/*.wav, assets/audio/environment/*.wav, assets/audio/feedback/*.wav
(16-bit mono PCM; `python tools/generate_audio.py feedback` writes only the PBZ-057 hit feedback set).
Then run tools/build_audio_library.gd (Godot) to register new ids in audio/audio_library.tres.
Deterministic: running it again reproduces identical files. Replace any file at the same
path (or re-point audio/audio_library.tres) to swap in real assets.
"""
import math
import os
import random
import struct
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UI_RATE = 22050
MUSIC_RATE = 16000


def write_wav(rel_path, samples, rate):
    path = os.path.join(ROOT, rel_path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = min(1.0, 0.98 / peak)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s * scale)) * 32767)) for s in samples))
    print("wrote %s (%d bytes)" % (rel_path, os.path.getsize(path)))


def tone(freqs, duration, rate, volume, attack=0.004, decay=None, wave_shape="sine"):
    """Sum of partials with a short attack and exponential (or linear) release."""
    n = int(duration * rate)
    out = []
    for i in range(n):
        t = i / rate
        env = min(1.0, t / attack) if attack > 0 else 1.0
        env *= math.exp(-t / decay) if decay else max(0.0, 1.0 - t / duration)
        s = 0.0
        for f, a in freqs:
            phase = 2 * math.pi * f * t
            s += a * (math.sin(phase) if wave_shape == "sine" else (1.0 if math.sin(phase) >= 0 else -1.0) * 0.35)
        out.append(s * env * volume)
    return out


def sweep(f0, f1, duration, rate, volume):
    n = int(duration * rate)
    out, phase = [], 0.0
    for i in range(n):
        t = i / rate
        f = f0 + (f1 - f0) * (t / duration)
        phase += 2 * math.pi * f / rate
        env = min(1.0, t / 0.005) * max(0.0, 1.0 - t / duration) ** 1.5
        out.append(math.sin(phase) * env * volume)
    return out


def ui_sounds():
    write_wav("assets/audio/ui/click.wav", tone([(1100, 1.0), (2200, 0.25)], 0.045, UI_RATE, 0.45, decay=0.012), UI_RATE)
    write_wav("assets/audio/ui/select.wav", tone([(1500, 1.0)], 0.03, UI_RATE, 0.18, decay=0.008), UI_RATE)
    confirm = tone([(660, 1.0), (1320, 0.2)], 0.07, UI_RATE, 0.4, decay=0.05) + tone([(990, 1.0), (1980, 0.2)], 0.12, UI_RATE, 0.4, decay=0.06)
    write_wav("assets/audio/ui/confirm.wav", confirm, UI_RATE)
    write_wav("assets/audio/ui/back.wav", sweep(700, 420, 0.12, UI_RATE, 0.4), UI_RATE)
    write_wav("assets/audio/ui/notify.wav", tone([(880, 1.0), (1320, 0.5), (1760, 0.2)], 0.35, UI_RATE, 0.35, decay=0.12), UI_RATE)
    write_wav("assets/audio/ui/error.wav", tone([(196, 1.0), (207.65, 0.9), (392, 0.3)], 0.32, UI_RATE, 0.4, decay=0.15), UI_RATE)


def menu_music():
    """16 s seamless loop: four soft sine-pad chords, circular overlap-add crossfades."""
    rate, seconds = MUSIC_RATE, 16.0
    n = int(rate * seconds)
    chords = [  # Cmaj7, Am7, Fmaj7, Gsus2 (Hz), mid register, neutral
        [130.81, 196.00, 246.94, 329.63],
        [110.00, 164.81, 196.00, 261.63],
        [87.31, 130.81, 174.61, 220.00],
        [98.00, 146.83, 196.00, 220.00],
    ]
    seg = n // len(chords)
    out = [0.0] * n
    rng = random.Random(1234)
    for ci, chord in enumerate(chords):
        center = ci * seg + seg // 2
        detune = [rng.uniform(-0.4, 0.4) for _ in chord]
        for k in range(-seg, seg):
            idx = (center + k) % n  # wrap around: the loop point is seamless
            w = 0.5 + 0.5 * math.cos(math.pi * k / seg)  # raised cosine, sums to 1 with neighbours
            t = idx / rate
            s = 0.0
            for f, d in zip(chord, detune):
                s += math.sin(2 * math.pi * (f + d) * t) + 0.25 * math.sin(2 * math.pi * 2 * (f + d) * t)
            tremolo = 0.85 + 0.15 * math.sin(2 * math.pi * 0.25 * t)
            out[idx] += s * w * tremolo
    write_wav("assets/audio/music/menu_loop.wav", [s * 0.12 for s in out], rate)


# --- Batch 02: movement, interaction and environment sounds -------------------------------
FX_RATE = 22050


def noise(n, seed):
    rng = random.Random(seed)
    return [rng.uniform(-1.0, 1.0) for _ in range(n)]


def lowpass(samples, cutoff, rate=FX_RATE):
    a = 1.0 - math.exp(-2.0 * math.pi * cutoff / rate)
    out, y = [], 0.0
    for x in samples:
        y += a * (x - y)
        out.append(y)
    return out


def highpass(samples, cutoff, rate=FX_RATE):
    low = lowpass(samples, cutoff, rate)
    return [x - l for x, l in zip(samples, low)]


def envelope(n, attack, decay, rate=FX_RATE):
    return [(min(1.0, (i / rate) / attack) if attack > 0 else 1.0) * math.exp(-(i / rate) / decay) for i in range(n)]


def ring(partials, duration, rate=FX_RATE):
    """Decaying sine partials [(freq, amp, decay)] (metal resonance, hollow ball body)."""
    n = int(duration * rate)
    return [sum(a * math.sin(2 * math.pi * f * (i / rate)) * math.exp(-(i / rate) / d) for f, a, d in partials) for i in range(n)]


def mix(*tracks):
    n = max(len(t) for t in tracks)
    return [sum(t[i] for t in tracks if i < len(t)) for i in range(n)]


def scale(samples, gain):
    return [x * gain for x in samples]


def delay(samples, seconds, rate=FX_RATE):
    return [0.0] * int(seconds * rate) + samples


def burst(duration, seed, low, high, attack, decay, gain):
    n = int(duration * FX_RATE)
    shaped = lowpass(highpass(noise(n, seed), low), high)
    return [x * e * gain for x, e in zip(shaped, envelope(n, attack, decay))]


def thump(freq_start, freq_end, duration, decay, gain):
    n = int(duration * FX_RATE)
    out, phase = [], 0.0
    for i in range(n):
        t = i / FX_RATE
        f = freq_end + (freq_start - freq_end) * math.exp(-t / 0.03)
        phase += 2 * math.pi * f / FX_RATE
        out.append(math.sin(phase) * math.exp(-t / decay) * min(1.0, t / 0.002) * gain)
    return out


def movement_sounds():
    for v in range(4):
        seed = 100 + v
        heel = burst(0.09, seed, 120 + v * 15, 1400 + v * 120, 0.002, 0.018, 1.0)
        toe = burst(0.07, seed + 50, 300, 2600, 0.002, 0.012, 0.55)
        grit = burst(0.12, seed + 90, 2500, 7000, 0.004, 0.03, 0.12)
        step = mix(heel, delay(toe, 0.035 + v * 0.004), grit, thump(140, 70, 0.08, 0.02, 0.35))
        write_wav("assets/audio/player/step_concrete_%d.wav" % (v + 1), step, FX_RATE)
        clank = ring([(480 + v * 37, 0.5, 0.05), (1210 + v * 53, 0.35, 0.035), (2390 + v * 71, 0.25, 0.022), (3710, 0.12, 0.015)], 0.22)
        metal = mix(burst(0.08, seed + 200, 200, 3000, 0.001, 0.012, 0.8), scale(clank, 0.6), delay(scale(clank, 0.25), 0.03))
        write_wav("assets/audio/player/step_metal_%d.wav" % (v + 1), metal, FX_RATE)
    write_wav("assets/audio/player/land_concrete.wav", mix(thump(120, 55, 0.25, 0.07, 1.0), burst(0.2, 300, 80, 1200, 0.002, 0.04, 0.8), burst(0.15, 301, 2000, 6000, 0.005, 0.04, 0.1)), FX_RATE)
    write_wav("assets/audio/player/land_metal.wav", mix(thump(120, 55, 0.25, 0.07, 0.8), burst(0.2, 310, 150, 2500, 0.001, 0.03, 0.7),
        scale(ring([(310, 0.6, 0.16), (870, 0.45, 0.11), (1690, 0.3, 0.08), (2950, 0.15, 0.05)], 0.6), 0.7)), FX_RATE)
    whoosh = burst(0.22, 320, 300, 1800, 0.06, 0.06, 0.6)
    write_wav("assets/audio/player/jump.wav", mix(whoosh, scale(burst(0.05, 321, 150, 900, 0.002, 0.012, 1.0), 0.5)), FX_RATE)


def interaction_sounds():
    write_wav("assets/audio/interactions/ball_pickup.wav", mix(burst(0.08, 400, 200, 2200, 0.002, 0.02, 0.8), thump(260, 180, 0.1, 0.03, 0.4)), FX_RATE)
    write_wav("assets/audio/interactions/ball_throw.wav", burst(0.3, 401, 250, 2500, 0.08, 0.07, 0.8), FX_RATE)
    write_wav("assets/audio/interactions/ball_drop.wav", burst(0.12, 402, 200, 1500, 0.03, 0.04, 0.5), FX_RATE)
    body = ring([(170, 0.9, 0.06), (395, 0.35, 0.04), (640, 0.15, 0.025)], 0.25)
    pop = burst(0.05, 403, 300, 3500, 0.001, 0.008, 0.9)
    write_wav("assets/audio/interactions/ball_impact_concrete.wav", mix(body, pop, thump(210, 150, 0.15, 0.04, 0.5)), FX_RATE)
    metal_ring = ring([(820, 0.4, 0.12), (1930, 0.3, 0.08), (3260, 0.15, 0.05)], 0.4)
    write_wav("assets/audio/interactions/ball_impact_metal.wav", mix(body, pop, scale(metal_ring, 0.5)), FX_RATE)
    write_wav("assets/audio/interactions/impact_concrete.wav", mix(thump(150, 60, 0.3, 0.06, 1.0), burst(0.25, 410, 100, 1800, 0.001, 0.035, 0.8)), FX_RATE)
    write_wav("assets/audio/interactions/impact_metal.wav", mix(burst(0.1, 411, 200, 4000, 0.001, 0.012, 0.7),
        ring([(410, 0.5, 0.2), (1130, 0.4, 0.14), (2240, 0.3, 0.1), (3670, 0.15, 0.06)], 0.7)), FX_RATE)
    # Door: hinge creak (vibrato sweep) then a soft swing; close: thud, latch click, small ring.
    n = int(0.5 * FX_RATE)
    creak, phase = [], 0.0
    for i in range(n):
        t = i / FX_RATE
        f = 420 + 140 * t + 25 * math.sin(2 * math.pi * 23 * t)
        phase += 2 * math.pi * f / FX_RATE
        creak.append((math.sin(phase) + 0.3 * math.sin(2 * phase)) * min(1.0, t / 0.05) * max(0.0, 1.0 - t / 0.5) * 0.25)
    write_wav("assets/audio/interactions/door_open.wav", mix(burst(0.04, 420, 400, 4000, 0.001, 0.006, 0.6), lowpass(creak, 2500), delay(burst(0.35, 421, 150, 900, 0.1, 0.1, 0.3), 0.1)), FX_RATE)
    latch = mix(burst(0.03, 430, 800, 6000, 0.001, 0.004, 0.8), delay(burst(0.03, 431, 800, 6000, 0.001, 0.004, 0.6), 0.025))
    write_wav("assets/audio/interactions/door_close.wav", mix(thump(110, 60, 0.3, 0.06, 0.9), burst(0.2, 432, 80, 1200, 0.002, 0.03, 0.6), delay(latch, 0.02),
        scale(ring([(640, 0.3, 0.08), (1530, 0.2, 0.05)], 0.3), 0.5)), FX_RATE)
    click = burst(0.02, 440, 1500, 8000, 0.0005, 0.003, 1.0)
    write_wav("assets/audio/interactions/switch_click.wav", mix(click, delay(scale(click, 0.5), 0.018), scale(ring([(2100, 0.3, 0.01)], 0.05), 0.5)), FX_RATE)
    write_wav("assets/audio/interactions/flashlight_click.wav", mix(burst(0.02, 450, 2000, 9000, 0.0005, 0.002, 0.8), scale(ring([(3100, 0.3, 0.006)], 0.03), 0.4)), FX_RATE)


def environment_sounds():
    """4 s seamless machine hum for the positional test emitter (whole cycles per loop)."""
    n = int(4.0 * FX_RATE)
    rng = random.Random(500)
    hiss = lowpass(highpass([rng.uniform(-1, 1) for _ in range(n)], 400), 3000)
    fade = int(0.25 * FX_RATE)
    for i in range(fade):  # crossfade the end of the hiss into its start: seamless loop
        w = i / fade
        hiss[n - fade + i] = hiss[n - fade + i] * (1 - w) + hiss[i] * w
    out = []
    for i in range(n):
        t = i / FX_RATE
        s = 0.5 * math.sin(2 * math.pi * 60 * t) + 0.3 * math.sin(2 * math.pi * 120 * t)
        s += 0.12 * math.sin(2 * math.pi * 180 * t) + 0.06 * math.sin(2 * math.pi * 241 * t)
        s *= 0.85 + 0.15 * math.sin(2 * math.pi * 0.5 * t)
        out.append(s + 0.05 * hiss[i])
    write_wav("assets/audio/environment/emitter_hum_loop.wav", [x * 0.5 for x in out], FX_RATE)


def feedback_sounds():
    """Painting Ball Z hit feedback (PBZ-057): distinct placeholder cues for a body hit, a headshot,
    a kill, a ring-out and an objective removal (replaced by the audio production tasks)."""
    tick = mix(burst(0.035, 600, 1500, 6500, 0.0005, 0.006, 0.9), ring([(1850, 0.45, 0.018), (3100, 0.2, 0.012)], 0.08))
    write_wav("assets/audio/feedback/hit_body.wav", tick, FX_RATE)
    ding = ring([(2350, 0.6, 0.09), (3520, 0.4, 0.07), (4700, 0.2, 0.05)], 0.3)
    write_wav("assets/audio/feedback/hit_head.wav", mix(scale(tick, 0.6), ding), FX_RATE)
    chord = ring([(523, 0.5, 0.16), (659, 0.45, 0.15), (784, 0.4, 0.14), (1047, 0.25, 0.1)], 0.5)
    write_wav("assets/audio/feedback/hit_kill.wav", mix(thump(190, 70, 0.35, 0.08, 1.0), burst(0.08, 610, 300, 5000, 0.001, 0.02, 0.6),
        delay(scale(chord, 0.7), 0.02)), FX_RATE)
    fall = sweep(950, 180, 0.42, FX_RATE, 0.7)
    write_wav("assets/audio/feedback/hit_ringout.wav", mix(fall, burst(0.4, 620, 250, 2200, 0.05, 0.12, 0.35),
        delay(thump(150, 55, 0.3, 0.07, 0.8), 0.3)), FX_RATE)
    blip = tone([(1100, 0.6), (2200, 0.15)], 0.07, FX_RATE, 0.8, decay=0.03)
    blip2 = tone([(1650, 0.6), (3300, 0.15)], 0.1, FX_RATE, 0.8, decay=0.04)
    write_wav("assets/audio/feedback/hit_removal.wav", mix(blip, delay(blip2, 0.065)), FX_RATE)
    # PBZ-058: aura tiers: a rising shimmer (own tier) and a bigger rising chord with a low swell (major tier, heard by everyone).
    shimmer = mix(sweep(600, 1500, 0.5, FX_RATE, 0.5), delay(sweep(900, 2200, 0.45, FX_RATE, 0.35), 0.05),
        delay(ring([(1760, 0.3, 0.15), (2640, 0.2, 0.1)], 0.4), 0.3))
    write_wav("assets/audio/feedback/aura_up.wav", shimmer, FX_RATE)
    swell = [x * min(1.0, i / (0.4 * FX_RATE)) for i, x in enumerate(tone([(110, 0.6), (165, 0.3), (220, 0.2)], 0.9, FX_RATE, 0.8))]
    rise = mix(sweep(300, 1200, 0.6, FX_RATE, 0.45), delay(sweep(450, 1800, 0.55, FX_RATE, 0.35), 0.04))
    major = ring([(523, 0.45, 0.35), (659, 0.4, 0.33), (784, 0.4, 0.3), (1047, 0.3, 0.25), (1568, 0.15, 0.2)], 1.0)
    write_wav("assets/audio/feedback/aura_major.wav", mix(swell, rise, delay(scale(major, 0.8), 0.5),
        delay(burst(0.5, 630, 2000, 8000, 0.02, 0.15, 0.15), 0.5)), FX_RATE)



if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["feedback"]:  # only the Painting Ball Z hit feedback set
        feedback_sounds()
        sys.exit(0)
    ui_sounds()
    menu_music()
    movement_sounds()
    interaction_sounds()
    environment_sounds()
    feedback_sounds()
