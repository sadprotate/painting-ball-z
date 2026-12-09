#!/usr/bin/env python3
"""PBZ-146 onward: Painting Ball Z's original sound effects, synthesized from code (numpy, scipy).

Every sound is computed here from noise, sines, sweeps, resonances and envelopes: no samples,
recordings or third-party material (docs/features/audio.md "Generated assets", presentation.md
"Asset provenance"). Groups are added by the tasks that need them:
    marker       PBZ-146: marker fire (CO2, compressed air), dry fire, gas out, reload, refill.
    movement     PBZ-147: jumps, dodges, slides, landings per surface, ice and gravel steps, water.
    environment  PBZ-147: launch pads, portals, wind, fans, moving platforms, collapsing tiles, lava
                 (the loops are seamless: SoundEmitter plays them from start to end).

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


def seamless(x, length):
    """A loop of `length` seconds from `x` (longer): its tail is crossfaded into its head with
    equal power, so the last sample leads into the first without a step."""
    n = samples(length)
    overlap = len(x) - n
    assert overlap > 0
    out = x[:n].copy()
    ramp = np.linspace(0.0, 1.0, overlap)
    out[:overlap] = x[:overlap] * np.sqrt(ramp) + x[n:n + overlap] * np.sqrt(1.0 - ramp)
    return out


def scatter(rng, n, count, start, end, make, shape=(2.0, 2.0)):
    """`count` small sounds from `make(rng, level)` placed at random between `start` and `end`
    seconds (beta-distributed: densest in the middle by default)."""
    out = np.zeros(n)
    for _ in range(count):
        at = start + (end - start) * rng.beta(*shape)
        place(out, make(rng, rng.uniform(0.3, 1.0)), at)
    return out


def tick(low, high, length=0.004, body=None, body_sec=0.01):
    """A factory of short ticks (gravel, ice, rubble): a band-passed transient with an optional
    resonant body between `body` Hz bounds."""
    def make(rng, level):
        n = samples(length * 6 + body_sec * 4)
        x = bandpass(rng.standard_normal(n), low, high) * decay(n, length)
        if body:
            x += resonance(rng.uniform(*body), n, body_sec, rng) * 0.4
        return x * level
    return make


def whoosh(rng, n, f_from, f_to, attack, release, width=0.6):
    """Air rushing by: noise through a band-pass whose centre glides from `f_from` to `f_to`
    (processed in short blocks), shaped by a rise of `attack` and a fall of `release` seconds."""
    noise = rng.standard_normal(n)
    out = np.zeros(n)
    block = samples(0.01)
    centres = np.geomspace(f_from, f_to, max(1, n // block + 1))
    for i in range(0, n, block):
        c = centres[i // block]
        seg = noise[max(0, i - block):i + block]
        filtered = bandpass(seg, c * (1.0 - width / 2.0), c * (1.0 + width / 2.0))
        out[i:i + block] = filtered[-min(block, n - i):] if i > 0 else filtered[:min(block, n)]
    t = times(n)
    env = np.clip(t / max(attack, 1e-4), 0.0, 1.0) * np.exp(-np.maximum(t - attack, 0.0) / release)
    return out * env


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


# --- Movement (PBZ-147) ---------------------------------------------------------------------------

def move_jump():
    """A ground jump: the sole pushes off (a soft thump) and the air rises past (an upward whoosh)."""
    rng = np.random.default_rng(1470_0)
    n = samples(0.32)
    push = sweep(150.0, 70.0, n, 0.015) * decay(n, 0.04) * 0.6
    scuff = bandpass(rng.standard_normal(n), 500, 3000) * decay(n, 0.012) * 0.35
    air = whoosh(rng, n, 500.0, 2400.0, 0.06, 0.09) * 1.4
    return normalize(fades(push + scuff + air, 0.001, 0.04))


def move_air_jump():
    """A jump in mid-air (a purchased charge): a brighter burst of air and a small rising sparkle."""
    rng = np.random.default_rng(1470_1)
    n = samples(0.38)
    air = whoosh(rng, n, 900.0, 4500.0, 0.03, 0.1) * 1.3
    pop = sweep(320.0, 160.0, n, 0.01) * decay(n, 0.03) * 0.4
    sparkle = np.zeros(n)
    for f, at in ((1760.0, 0.02), (2637.0, 0.07)):
        m = samples(0.12)
        place(sparkle, np.sin(2.0 * np.pi * f * times(m)) * decay(m, 0.035) * 0.3, at)
    return normalize(fades(air + pop + sparkle, 0.001, 0.05))


def move_dodge(variant):
    """A dodge: a fast whoosh passing by (its pitch falls as it passes) with a cloth flutter."""
    rng = np.random.default_rng(1471_0 + variant)
    n = samples(0.3)
    air = whoosh(rng, n, 2600.0 * rng.uniform(0.9, 1.1), 550.0, 0.018, 0.08, 0.8) * 1.5
    t = times(n)
    flutter = bandpass(rng.standard_normal(n), 700, 2200) * (0.5 + 0.5 * np.sin(2.0 * np.pi * rng.uniform(30.0, 40.0) * t)) * decay(n, 0.06) * 0.35
    return normalize(fades(air + flutter, 0.001, 0.05))


def _scrape(rng, n, low=260.0, high=3600.0):
    """Shoes or knees scraping along the floor: grainy band-passed noise whose roughness wanders."""
    grain = bandpass(rng.standard_normal(n), low, high)
    rough = lowpass(np.abs(rng.standard_normal(n)), 40.0)
    rough = 0.55 + 0.45 * rough / max(1e-9, np.max(rough))
    return grain * rough


def move_slide_start():
    """A slide begins: a short whoosh and the scrape biting in."""
    rng = np.random.default_rng(1472_0)
    n = samples(0.45)
    t = times(n)
    env = np.clip(t / 0.012, 0.0, 1.0) * np.where(t < 0.25, 1.0, np.exp(-(t - 0.25) / 0.07))
    x = _scrape(rng, n) * env + whoosh(rng, n, 1800.0, 700.0, 0.01, 0.08) * 0.8
    return normalize(fades(x, 0.001, 0.05))


def move_slide_loop():
    """The slide continuing (a 1.2 s seamless loop; its level follows the speed in game)."""
    rng = np.random.default_rng(1472_1)
    x = _scrape(rng, samples(1.5))
    return normalize(seamless(x, 1.2), 0.7)


def _land(rng, n, thump_hz, thump_sec, extra):
    """A landing: a low thump with an audible knock above it (small speakers hear the knock), the
    sole's scuff and the surface's own `extra`."""
    thump = sweep(thump_hz * 2.2, thump_hz, n, 0.012) * decay(n, thump_sec) * 0.45
    thump += resonance(thump_hz * 3.4, n, 0.035, rng, 0.05) * 0.4
    scuff = bandpass(rng.standard_normal(n), 400, 3000) * decay(n, 0.025) * 0.7
    return normalize(fades(np.tanh((thump + scuff + extra) * 1.2), 0.0005, 0.05))


def move_land_concrete():
    """Landing on stone: a firm thump and a gritty scuff."""
    rng = np.random.default_rng(1473_0)
    n = samples(0.3)
    grit = bandpass(rng.standard_normal(n), 1500, 6000) * decay(n, 0.035) * 0.45
    return _land(rng, n, 60.0, 0.06, grit)


def move_land_metal():
    """Landing on metal: the thump rings the plate."""
    rng = np.random.default_rng(1473_1)
    n = samples(0.55)
    ring = sum(resonance(f, n, sec, rng, 0.02) * g for f, sec, g in ((420.0, 0.22, 0.3), (1130.0, 0.16, 0.22), (2210.0, 0.1, 0.15)))
    return _land(rng, n, 70.0, 0.05, ring)


def move_land_ice():
    """Landing on ice: a lighter thump, a glassy crunch of tiny cracks and a short skid."""
    rng = np.random.default_rng(1473_2)
    n = samples(0.42)
    crunch = scatter(rng, n, 18, 0.0, 0.09, tick(3000, 9000, 0.0015, (2500.0, 4200.0), 0.006), (1.2, 3.0)) * 0.5
    skid = bandpass(rng.standard_normal(n), 2500, 8000) * np.exp(-times(n) / 0.09) * 0.12
    return _land(rng, n, 75.0, 0.04, crunch + skid)


def move_land_crumble():
    """Landing on crumbling stone: the thump and a spray of pebbles."""
    rng = np.random.default_rng(1473_3)
    n = samples(0.48)
    gravel = scatter(rng, n, 34, 0.0, 0.32, tick(900, 5000, 0.002, (500.0, 1400.0), 0.008), (1.0, 3.5)) * 0.55
    return _land(rng, n, 58.0, 0.06, gravel)


def move_land_heavy():
    """A hard landing from high up (layered over the surface's own): a deep boom and an air whump."""
    rng = np.random.default_rng(1473_4)
    n = samples(0.5)
    boom = sweep(110.0, 42.0, n, 0.03) * decay(n, 0.12)
    whump = bandpass(rng.standard_normal(n), 150, 900) * decay(n, 0.06) * 1.2
    return normalize(fades(np.tanh((boom + whump) * 1.5), 0.0005, 0.08))


def move_step_ice(variant):
    """A footstep on ice: a crisp tick with a little crunch."""
    rng = np.random.default_rng(1474_0 + variant)
    n = samples(0.14)
    heel = sweep(220.0, 110.0, n, 0.006) * decay(n, 0.018) * 0.5
    crunch = scatter(rng, n, 6, 0.0, 0.03, tick(3500, 9500, 0.0012, (2800.0, 4600.0), 0.004)) * 0.6
    return normalize(fades(heel + crunch, 0.0005, 0.03))


def move_step_crumble(variant):
    """A footstep on crumbling stone: a gritty crunch."""
    rng = np.random.default_rng(1475_0 + variant)
    n = samples(0.18)
    heel = sweep(180.0, 90.0, n, 0.006) * decay(n, 0.02) * 0.5
    grit = scatter(rng, n, 12, 0.0, 0.07, tick(800, 4500, 0.0018, (450.0, 1200.0), 0.006), (1.0, 3.0)) * 0.6
    return normalize(fades(heel + grit, 0.0005, 0.03))


def _bubbles(rng, n, count, start, end, low=280.0, high=900.0):
    def bubble(rng, level):
        m = samples(0.05)
        f0 = rng.uniform(low, high)
        return sweep(f0 * 0.7, f0 * 1.5, m, -0.02) * np.sin(np.pi * np.linspace(0.0, 1.0, m)) * level * 0.5
    return scatter(rng, n, count, start, end, bubble, (1.2, 2.5))


def move_water_enter():
    """Jumping or falling into water: a splash and bubbles."""
    rng = np.random.default_rng(1476_0)
    n = samples(0.7)
    splash = lowpass(highpass(rng.standard_normal(n), 300), 6000) * (np.clip(times(n) / 0.008, 0.0, 1.0) * np.exp(-times(n) / 0.12))
    plunge = sweep(180.0, 80.0, n, 0.03) * decay(n, 0.06) * 0.5
    return normalize(fades(splash + plunge + _bubbles(rng, n, 22, 0.05, 0.55), 0.001, 0.08))


def move_water_exit():
    """Climbing out of water: a smaller splash and dripping."""
    rng = np.random.default_rng(1476_1)
    n = samples(0.5)
    splash = bandpass(rng.standard_normal(n), 500, 5000) * (np.clip(times(n) / 0.02, 0.0, 1.0) * np.exp(-times(n) / 0.07)) * 0.7

    def drip(rng, level):
        m = samples(0.03)
        return sweep(1400.0, 2400.0, m, -0.01) * decay(m, 0.008) * level * 0.4
    return normalize(fades(splash + scatter(rng, n, 9, 0.1, 0.48, drip, (1.0, 1.5)), 0.001, 0.06))


# --- Environment (PBZ-147) --------------------------------------------------------------------------

def env_launch_pad():
    """A launch pad fires: an air whoomp, a rising spring and a rush of air."""
    rng = np.random.default_rng(1477_0)
    n = samples(0.75)
    t = times(n)
    whoomp = sweep(190.0, 60.0, n, 0.025) * decay(n, 0.08) + lowpass(rng.standard_normal(n), 500) * decay(n, 0.04) * 0.5
    f = 220.0 + 680.0 * (1.0 - np.exp(-t / 0.12))
    spring = np.sin(2.0 * np.pi * np.cumsum(f * (1.0 + 0.04 * np.sin(2.0 * np.pi * 18.0 * t))) / SR) * decay(n, 0.22) * 0.35
    rush = whoosh(rng, n, 700.0, 3800.0, 0.05, 0.2) * 0.9
    return normalize(fades(np.tanh((whoomp + spring + rush) * 1.2), 0.0005, 0.08))


def env_portal_whoosh():
    """Passing through a portal: air drawn in, a bright zap and the rush falling away."""
    rng = np.random.default_rng(1477_1)
    n = samples(0.75)
    t = times(n)
    suck = whoosh(rng, n, 400.0, 3200.0, 0.22, 0.04) * 1.2
    zap = np.zeros(n)
    m = samples(0.35)
    f = 1800.0 * np.exp(-times(m) / 0.09) + 300.0
    place(zap, np.sin(2.0 * np.pi * np.cumsum(f) / SR) * decay(m, 0.12) * 0.5, 0.2)
    fall = place(np.zeros(n), whoosh(rng, samples(0.5), 2500.0, 300.0, 0.01, 0.14), 0.22)
    return normalize(fades(suck + zap + fall, 0.002, 0.08))


def _loop_tones(n, freqs, levels):
    t = times(n)
    return sum(np.sin(2.0 * np.pi * f * t) * g for f, g in zip(freqs, levels))


def env_portal_hum():
    """A portal's ambience (2 s seamless loop): a slowly beating chord and a shimmer of air. Every
    tone completes whole cycles in the loop."""
    rng = np.random.default_rng(1477_2)
    n = samples(2.0)
    t = times(n)
    tones = _loop_tones(n, (110.0, 110.5, 165.0, 220.0, 220.5, 330.0), (0.5, 0.5, 0.35, 0.3, 0.3, 0.12))
    shimmer = seamless(bandpass(rng.standard_normal(samples(2.4)), 3000, 9000), 2.0) * (0.6 + 0.4 * np.sin(2.0 * np.pi * 1.5 * t)) * 0.18
    return normalize(tones / 2.0 + shimmer, 0.6)


def env_wind_loop():
    """Wind (3 s seamless loop): low rushing air in gusts."""
    rng = np.random.default_rng(1477_3)
    n = samples(3.0)
    t = times(n)
    air = seamless(lowpass(highpass(rng.standard_normal(samples(3.6)), 150), 1800), 3.0)
    gust = 0.55 + 0.3 * np.sin(2.0 * np.pi * t / 3.0) + 0.15 * np.sin(2.0 * np.pi * 2.0 * t / 3.0 + 1.0)
    whistle = _loop_tones(n, (620.0, 931.0), (0.04, 0.025)) * gust
    return normalize(air * gust + whistle, 0.65)


def env_fan_loop():
    """A fan (2 s seamless loop): a motor's hum and the blades chopping the air."""
    rng = np.random.default_rng(1477_4)
    n = samples(2.0)
    t = times(n)
    motor = _loop_tones(n, (60.0, 120.0, 180.0), (0.25, 0.18, 0.08))
    air = seamless(bandpass(rng.standard_normal(samples(2.4)), 300, 2500), 2.0)
    blades = air * (0.6 + 0.4 * np.sin(2.0 * np.pi * 24.0 * t))
    return normalize(motor + blades * 0.6, 0.6)


def env_platform_hum():
    """A moving platform (2 s seamless loop): a low mechanical hum and a soft servo whine."""
    n = samples(2.0)
    t = times(n)
    hum = _loop_tones(n, (55.0, 110.0, 165.0, 220.0, 330.0, 440.0), (0.12, 0.28, 0.24, 0.16, 0.09, 0.05))
    whine = np.sin(2.0 * np.pi * 880.0 * t + 3.0 * np.sin(2.0 * np.pi * 0.5 * t)) * 0.07
    return normalize(hum + whine, 0.55)


def env_tile_crack():
    """A collapsing tile's warning: stone creaks and cracks."""
    rng = np.random.default_rng(1477_5)
    n = samples(0.65)
    t = times(n)
    groan = np.sin(2.0 * np.pi * np.cumsum(90.0 - 20.0 * t / 0.65) / SR) * (0.5 + 0.5 * np.sin(2.0 * np.pi * 11.0 * t)) * decay(n, 0.3) * 0.5
    cracks = scatter(rng, n, 14, 0.0, 0.55, tick(1000, 6500, 0.0015, (700.0, 1800.0), 0.01), (1.0, 2.0))
    return normalize(fades(groan + cracks, 0.002, 0.08))


def env_tile_fall():
    """A tile drops: a heavy thud, tumbling rubble and a hiss of dust."""
    rng = np.random.default_rng(1477_6)
    n = samples(1.0)
    thud = sweep(110.0, 45.0, n, 0.03) * decay(n, 0.1)
    rubble = scatter(rng, n, 50, 0.02, 0.85, tick(500, 4000, 0.003, (180.0, 700.0), 0.02), (1.0, 2.5)) * 0.6
    dust = bandpass(rng.standard_normal(n), 2000, 8000) * np.exp(-times(n) / 0.3) * 0.1
    return normalize(fades(np.tanh((thud + rubble + dust) * 1.2), 0.0005, 0.1))


def env_lava_loop():
    """A lava pool (3 s seamless loop): a deep rumble and thick bubbles popping."""
    rng = np.random.default_rng(1477_7)
    n = samples(3.0)
    rumble = seamless(lowpass(rng.standard_normal(samples(3.6)), 180, 4), 3.0) * 0.9
    pops = np.zeros(n + samples(0.2))
    for _ in range(11):
        at = rng.uniform(0.0, 3.0)
        m = samples(0.12)
        f0 = rng.uniform(140.0, 320.0)
        pop = sweep(f0 * 0.6, f0 * 1.8, m, -0.03) * np.sin(np.pi * np.linspace(0.0, 1.0, m)) ** 2 * rng.uniform(0.4, 1.0)
        place(pops, pop, at)
    pops[:samples(0.2)] += pops[n:]  # pops ringing past the end continue at the start
    return normalize(rumble + pops[:n] * 0.8, 0.65)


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
    "movement": [
        ("move_jump", move_jump),
        ("move_air_jump", move_air_jump),
        ("move_dodge_1", lambda: move_dodge(1)),
        ("move_dodge_2", lambda: move_dodge(2)),
        ("move_dodge_3", lambda: move_dodge(3)),
        ("move_slide_start", move_slide_start),
        ("move_slide_loop", move_slide_loop),
        ("move_land_concrete", move_land_concrete),
        ("move_land_metal", move_land_metal),
        ("move_land_ice", move_land_ice),
        ("move_land_crumble", move_land_crumble),
        ("move_land_heavy", move_land_heavy),
        ("move_step_ice_1", lambda: move_step_ice(1)),
        ("move_step_ice_2", lambda: move_step_ice(2)),
        ("move_step_ice_3", lambda: move_step_ice(3)),
        ("move_step_ice_4", lambda: move_step_ice(4)),
        ("move_step_crumble_1", lambda: move_step_crumble(1)),
        ("move_step_crumble_2", lambda: move_step_crumble(2)),
        ("move_step_crumble_3", lambda: move_step_crumble(3)),
        ("move_step_crumble_4", lambda: move_step_crumble(4)),
        ("move_water_enter", move_water_enter),
        ("move_water_exit", move_water_exit),
    ],
    "environment": [
        ("env_launch_pad", env_launch_pad),
        ("env_portal_whoosh", env_portal_whoosh),
        ("env_portal_hum", env_portal_hum),
        ("env_wind_loop", env_wind_loop),
        ("env_fan_loop", env_fan_loop),
        ("env_platform_hum", env_platform_hum),
        ("env_tile_crack", env_tile_crack),
        ("env_tile_fall", env_tile_fall),
        ("env_lava_loop", env_lava_loop),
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
