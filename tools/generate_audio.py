"""Generate MFT's original placeholder sounds and menu music (Python 3 standard library only).

Usage (from the project root):  python tools/generate_audio.py
Output: assets/audio/ui/*.wav and assets/audio/music/menu_loop.wav (16-bit mono PCM).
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


if __name__ == "__main__":
    ui_sounds()
    menu_music()
