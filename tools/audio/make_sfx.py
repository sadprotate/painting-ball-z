#!/usr/bin/env python3
"""PBZ-146 onward: Painting Ball Z's original sound effects, synthesized from code (numpy, scipy).

Every sound is computed here from noise, sines, sweeps, resonances and envelopes: no samples,
recordings or third-party material (docs/features/audio.md "Sound effects", presentation.md
"Asset provenance"). Groups are added by the tasks that need them:
    marker  PBZ-146: marker fire (CO2, compressed air), dry fire, gas out, reload, refill.

Usage:
    python tools/audio/make_sfx.py [--group <name> ...]
Writes assets/audio/<group>/<id>.wav (16-bit mono PCM, 44.1 kHz) and prints each sound's length,
peak and the SHA-256 of its PCM. Deterministic: fixed seeds, so the same code writes the same
files. Then: godot --headless --path . --import, and
godot --headless --path . -s res://tools/build_audio_library.gd -- --provider=none.
"""
import argparse
import hashlib
import os
import wave

import numpy as np
from scipy import signal

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_ROOT = os.path.join(ROOT, "assets", "audio")
PEAK = 0.89  # about -1 dBFS


# --- Building blocks ------------------------------------------------------------------------------

def samples(seconds):
    return max(1, int(round(seconds * SR)))


def times(n):
    return np.arange(n) / SR


def _filter(kind, x, cutoff, order=2):
    nyquist = SR / 2.0
    if isinstance(cutoff, (list, tuple)):
        wn = [min(c, SR * 0.45) / nyquist for c in cutoff]
    else:
        wn = min(cutoff, SR * 0.45) / nyquist
    return signal.sosfilt(signal.butter(order, wn, btype=kind, output="sos"), x)


def lowpass(x, cutoff, order=2):
    return _filter("lowpass", x, cutoff, order)


def highpass(x, cutoff, order=2):
    return _filter("highpass", x, cutoff, order)


def bandpass(x, low, high, order=2):
    return _filter("bandpass", x, [low, high], order)


def decay(n, seconds):
    return np.exp(-times(n) / seconds)


def fades(x, attack=0.001, release=0.01):
    """Short fade in and out so no sound starts or ends with a step."""
    n = len(x)
    a = min(n, samples(attack))
    r = min(n, samples(release))
    x = x.copy()
    x[:a] *= np.linspace(0.0, 1.0, a)
    x[n - r:] *= np.linspace(1.0, 0.0, r)
    return x


def sweep(f0, f1, n, curve=0.03):
    """Sine whose frequency glides from f0 to f1 (exponential, time constant `curve` s)."""
    f = f1 + (f0 - f1) * np.exp(-times(n) / curve)
    return np.sin(2.0 * np.pi * np.cumsum(f) / SR)


def resonance(freq, n, seconds, rng, detune=0.0):
    """A struck resonance: a decaying sine at `freq` (slightly detuned per variant)."""
    f = freq * (1.0 + rng.uniform(-detune, detune))
    return np.sin(2.0 * np.pi * f * times(n) + rng.random() * 2.0 * np.pi) * decay(n, seconds)


def place(out, x, at):
    start = samples(at) if at > 0 else 0
    n = min(len(x), len(out) - start)
    if n > 0:
        out[start:start + n] += x[:n]
    return out


def normalize(x, peak=PEAK):
    return x * (peak / max(1e-9, np.max(np.abs(x))))


# --- Marker (PBZ-146) -------------------------------------------------------------------------------

def _shot(rng, hiss_level, hiss_sec, tok_hz, body_hz, crack_band):
    """One marker shot: a broadband crack, a hollow 'tok' of the ball leaving the barrel, a short
    low body thump, a small barrel ring and the propellant's hiss."""
    n = samples(0.26)
    noise = rng.standard_normal(n)
    crack = bandpass(noise, *crack_band) * decay(n, 0.003) * 2.2
    tok = resonance(tok_hz, n, 0.022, rng, 0.05) * 0.9 + resonance(tok_hz * 1.62, n, 0.012, rng, 0.05) * 0.35
    body = sweep(body_hz * 2.4, body_hz, n, 0.012) * decay(n, 0.03) * 0.35
    ring = resonance(2400.0, n, 0.03, rng, 0.08) * 0.12
    hiss = lowpass(highpass(rng.standard_normal(n), 1800, 4), 8000) * decay(n, hiss_sec) * hiss_level
    hiss = place(np.zeros(n), hiss, 0.004)
    x = np.tanh((crack + tok + body + ring + hiss) * 1.3)
    return normalize(fades(x, 0.0005, 0.03))


def marker_fire_co2(variant):
    """CO2: a fuller pop with a breathy vapour hiss after it."""
    rng = np.random.default_rng(1460 + variant)
    return _shot(rng, 0.34, 0.085, 760.0, 88.0, (600, 6500))


def marker_fire_air(variant):
    """Compressed air: a tighter, brighter 'tack' with only a whisper of air."""
    rng = np.random.default_rng(1470 + variant)
    return _shot(rng, 0.07, 0.025, 1350.0, 125.0, (1500, 11000))


def _click(rng, n, at, level=1.0):
    """A small mechanical click (bolt, latch): a filtered transient with a metallic ping."""
    x = bandpass(rng.standard_normal(n), 2000, 7000) * decay(n, 0.0018) * 1.2
    x += resonance(3300.0, n, 0.012, rng, 0.04) * 0.35 + resonance(4900.0, n, 0.008, rng, 0.04) * 0.2
    return place(np.zeros(n), x * level, at)


def marker_dry():
    """Empty hopper: the bolt cycles on nothing (two clicks) with a thin puff of air."""
    rng = np.random.default_rng(1480)
    n = samples(0.18)
    x = _click(rng, n, 0.0) + _click(rng, n, 0.028, 0.7)
    puff = bandpass(rng.standard_normal(n), 1500, 6000) * decay(n, 0.03) * 0.18
    return normalize(fades(x + place(np.zeros(n), puff, 0.004)))


def marker_gas_out():
    """No gas: the bolt clicks and the valve gives a weak, sputtering 'pfft' that falls away."""
    rng = np.random.default_rng(1481)
    n = samples(0.32)
    x = _click(rng, n, 0.0, 0.8)
    t = times(n)
    sputter = (0.6 + 0.4 * np.sign(np.sin(2.0 * np.pi * 26.0 * t))) * np.exp(-t / 0.09)
    hiss = lowpass(highpass(rng.standard_normal(n), 600), 3500) * sputter * 0.45
    thump = sweep(160.0, 70.0, n, 0.02) * decay(n, 0.03) * 0.25
    return normalize(fades(x + place(np.zeros(n), hiss + thump, 0.006), 0.0005, 0.06))


def _ball_click(rng, n, at, level):
    """One paintball landing on others in the hopper: a plastic tick with a hollow body."""
    x = bandpass(rng.standard_normal(n), 1200, 5200) * decay(n, 0.0015) * 0.9
    x += resonance(rng.uniform(560.0, 900.0), n, 0.01, rng) * 0.5
    return place(np.zeros(n), x * level, at)


def marker_reload_pour():
    """The pod opens (a plop) and paintballs pour into the hopper: a cascade of small ticks over a
    soft rolling rumble, densest in the middle."""
    rng = np.random.default_rng(1482)
    n = samples(1.0)
    out = np.zeros(n)
    pop = sweep(520.0, 210.0, n, 0.012) * decay(n, 0.03) * 0.7 + bandpass(rng.standard_normal(n), 800, 4000) * decay(n, 0.004) * 0.6
    out += pop
    count = 46
    for k in range(count):
        at = 0.12 + 0.75 * rng.beta(2.0, 2.2)
        level = rng.uniform(0.25, 0.75) * (1.0 - 0.4 * k / count)
        out += _ball_click(rng, n, at, level)
    t = times(n)
    envelope = np.clip((t - 0.1) / 0.15, 0.0, 1.0) * np.clip((0.95 - t) / 0.3, 0.0, 1.0)
    rumble = bandpass(rng.standard_normal(n), 300, 1400) * envelope * 0.12
    return normalize(fades(out + rumble, 0.0005, 0.05))


def marker_reload_done():
    """The hopper lid snaps shut: a plastic snap, a low thunk and a tiny tick after it."""
    rng = np.random.default_rng(1483)
    n = samples(0.16)
    snap = bandpass(rng.standard_normal(n), 1000, 4500) * decay(n, 0.003) * 1.1
    thunk = sweep(260.0, 140.0, n, 0.01) * decay(n, 0.028) * 0.7
    x = snap + thunk + _click(rng, n, 0.022, 0.35)
    return normalize(fades(x, 0.0005, 0.03))


def marker_gas_refill():
    """The tank refills at the spawn: a pressurized hiss that rises and settles, then a bright
    two-note valve chime (a fifth) that says 'full'."""
    rng = np.random.default_rng(1484)
    n = samples(0.75)
    t = times(n)
    noise = rng.standard_normal(n)
    hiss = 0.6 * bandpass(noise, 2500, 9000) + 0.4 * bandpass(noise, 900, 2500)
    envelope = np.clip(t / 0.05, 0.0, 1.0) * np.exp(-np.maximum(t - 0.05, 0.0) / 0.16)
    out = hiss * envelope * 0.55
    chime = np.zeros(n)
    for f, start, level in ((1318.5, 0.24, 0.5), (1975.5, 0.31, 0.45)):
        m = n - samples(start)
        tone = np.sin(2.0 * np.pi * f * times(m)) + 0.25 * np.sin(2.0 * np.pi * 2.0 * f * times(m))
        place(chime, tone * decay(m, 0.16) * level, start)
    return normalize(fades(out + chime, 0.002, 0.05))


# --- Registry ------------------------------------------------------------------------------------------

GROUPS = {
    "marker": [
        ("marker_fire_co2_1", lambda: marker_fire_co2(1)),
        ("marker_fire_co2_2", lambda: marker_fire_co2(2)),
        ("marker_fire_co2_3", lambda: marker_fire_co2(3)),
        ("marker_fire_air_1", lambda: marker_fire_air(1)),
        ("marker_fire_air_2", lambda: marker_fire_air(2)),
        ("marker_fire_air_3", lambda: marker_fire_air(3)),
        ("marker_dry", marker_dry),
        ("marker_gas_out", marker_gas_out),
        ("marker_reload_pour", marker_reload_pour),
        ("marker_reload_done", marker_reload_done),
        ("marker_gas_refill", marker_gas_refill),
    ],
}


def pcm16(mono):
    return (np.clip(mono, -1.0, 1.0) * 32767.0).round().astype("<i2").tobytes()


def write_wav(pcm, path):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--group", nargs="*", default=None, help="groups to write (default: all)")
    args = parser.parse_args()
    for group, sounds in GROUPS.items():
        if args.group and group not in args.group:
            continue
        out_dir = os.path.join(OUT_ROOT, group)
        os.makedirs(out_dir, exist_ok=True)
        for sound_id, make in sounds:
            mono = make()
            pcm = pcm16(mono)
            write_wav(pcm, os.path.join(out_dir, sound_id + ".wav"))
            print("%s/%s: %.3f s, peak %.2f, PCM SHA-256 %s" % (group, sound_id, len(mono) / SR, np.max(np.abs(mono)),
                                                             hashlib.sha256(pcm).hexdigest()[:16]))


if __name__ == "__main__":
    main()
