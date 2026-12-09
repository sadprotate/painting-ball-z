#!/usr/bin/env python3
"""PBZ-146 onward: Painting Ball Z's original sound effects, synthesized from code (numpy, scipy).

Every sound is computed here from noise, sines, sweeps, resonances and envelopes: no samples,
recordings or third-party material (docs/features/audio.md "Generated assets", presentation.md
"Asset provenance"). Groups are added by the tasks that need them:
    marker       PBZ-146: marker fire (CO2, compressed air), dry fire, gas out, reload, refill.
    movement     PBZ-147: jumps, dodges, slides, landings per surface, ice and gravel steps, water;
                 PBZ-164: steps on stone, rock, grass, snow, alien ground, cloud and metal, and
                 landings on grass, snow, alien ground and cloud.
    environment  PBZ-147: launch pads, portals, wind, fans, moving platforms, collapsing tiles, lava
                 (the loops are seamless: SoundEmitter plays them from start to end).
    feedback     PBZ-148: the shooter's hit, headshot, elimination, ring-out and removal
                 confirmations, the victim's own elimination and ring-out stingers.
    impact       PBZ-148: paintballs bursting on scenery, characters and masks, the elimination
                 pop, the void ring-out star, the lava sizzle, the removal burst, loot pickups and
                 a hidden stash's faint twinkle (seamless loop).
    aura         PBZ-149: aura transformations (the own ordinary tier, the major tiers everyone
                 hears, another player's tier in the world).
    ui           PBZ-149: interface sounds (press, focus, confirm, back, notice, refusal) and the
                 shop's purchase; they replace tools/generate_audio.py's placeholders.
    match        PBZ-149: the countdown's ticks and GO, the round-end whistle, the respawn
                 countdown's ticks, the return with the shield forming, the shield's pop.
    (The announcer's voice lines: tools/audio/make_announcer.py.)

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


# PBZ-164: footsteps and landings for every surface a generated arena uses (biome ground, stone
# structures, metal pads, platforms and fans); before, everything but ice and crumbling stone fell
# back to the inherited template's concrete and metal steps.

def _heel(n, f0, f1, sec, gain):
    return sweep(f0, f1, n, 0.006) * decay(n, sec) * gain


def move_step_stone(variant):
    """A footstep on stone and paving (also the fallback surface): a firm heel tap and a dry click."""
    rng = np.random.default_rng(1640_0 + variant)
    n = samples(0.14)
    click = bandpass(rng.standard_normal(n), 1500, 5500) * decay(n, 0.01) * 0.55
    knock = resonance(880.0, n, 0.012, rng, 0.08) * 0.25
    return normalize(fades(_heel(n, 240.0, 120.0, 0.016, 0.55) + click + knock, 0.0005, 0.03))


def move_step_rock(variant):
    """A footstep on rocky ground: the stone tap with a little loose grit."""
    rng = np.random.default_rng(1641_0 + variant)
    n = samples(0.16)
    click = bandpass(rng.standard_normal(n), 1200, 5000) * decay(n, 0.012) * 0.45
    grit = scatter(rng, n, 5, 0.004, 0.05, tick(1200, 6000, 0.0015, (600.0, 1500.0), 0.005), (1.0, 3.0)) * 0.45
    return normalize(fades(_heel(n, 220.0, 110.0, 0.018, 0.55) + click + grit, 0.0005, 0.03))


def move_step_grass(variant):
    """A footstep on grass: a soft thud and the blades' swish."""
    rng = np.random.default_rng(1642_0 + variant)
    n = samples(0.2)
    t = times(n)
    swish = bandpass(rng.standard_normal(n), 1100, 5000) * (np.clip(t / 0.012, 0.0, 1.0) * np.exp(-t / 0.05)) * 0.4
    blades = scatter(rng, n, 9, 0.0, 0.08, tick(2000, 6500, 0.003)) * 0.2
    return normalize(fades(_heel(n, 150.0, 80.0, 0.022, 0.5) + swish + blades, 0.001, 0.04), PEAK * 0.85)


def move_step_snow(variant):
    """A footstep in snow: a muffled thump and the packing crunch."""
    rng = np.random.default_rng(1643_0 + variant)
    n = samples(0.2)
    thump = lowpass(rng.standard_normal(n), 500) * decay(n, 0.03) * 0.6
    crunch = scatter(rng, n, 26, 0.0, 0.1, tick(1200, 6000, 0.0015, (700.0, 1800.0), 0.004), (1.5, 2.5)) * 0.55
    return normalize(fades(thump + crunch + _heel(n, 120.0, 70.0, 0.02, 0.25), 0.001, 0.04))


def move_step_alien(variant):
    """A footstep on alien ground: a springy, slightly wet squelch with a soft bloop."""
    rng = np.random.default_rng(1644_0 + variant)
    n = samples(0.2)
    t = times(n)
    f0 = rng.uniform(420.0, 560.0)
    bloop = sweep(f0, f0 * 0.5, n, 0.03) * decay(n, 0.05) * 0.4
    squelch = bandpass(rng.standard_normal(n), 300, 1600) * decay(n, 0.04) * (0.6 + 0.4 * np.sin(2.0 * np.pi * 38.0 * t)) * 0.45
    return normalize(fades(_heel(n, 160.0, 90.0, 0.02, 0.4) + bloop + squelch, 0.001, 0.04))


def move_step_cloud(variant):
    """A footstep on cloud: a soft, airy puff."""
    rng = np.random.default_rng(1645_0 + variant)
    n = samples(0.22)
    t = times(n)
    puff = bandpass(rng.standard_normal(n), 200, 2400) * (np.clip(t / 0.015, 0.0, 1.0) * np.exp(-t / 0.07)) * 0.7
    return normalize(fades(puff + _heel(n, 110.0, 70.0, 0.025, 0.3), 0.002, 0.05), PEAK * 0.8)


def move_step_metal(variant):
    """A footstep on a metal plate: a heel clank with a short ring."""
    rng = np.random.default_rng(1646_0 + variant)
    n = samples(0.26)
    ring = sum(resonance(f, n, sec, rng, 0.03) * g for f, sec, g in ((760.0, 0.08, 0.25), (1720.0, 0.05, 0.18), (3100.0, 0.03, 0.12)))
    click = bandpass(rng.standard_normal(n), 2000, 7000) * decay(n, 0.008) * 0.4
    return normalize(fades(_heel(n, 300.0, 150.0, 0.012, 0.5) + ring + click, 0.0005, 0.05))


def move_land_grass():
    """Landing on grass: the thump with a swish of blades."""
    rng = np.random.default_rng(1647_0)
    n = samples(0.34)
    t = times(n)
    swish = bandpass(rng.standard_normal(n), 900, 4500) * (np.clip(t / 0.01, 0.0, 1.0) * np.exp(-t / 0.07)) * 0.45
    return _land(rng, n, 55.0, 0.06, swish)


def move_land_snow():
    """Landing in snow: a muffled thump and a long crunch."""
    rng = np.random.default_rng(1647_1)
    n = samples(0.4)
    crunch = scatter(rng, n, 40, 0.0, 0.18, tick(1000, 5500, 0.0018, (600.0, 1600.0), 0.005), (1.2, 3.0)) * 0.6
    return _land(rng, n, 50.0, 0.05, crunch)


def move_land_alien():
    """Landing on alien ground: the thump bounces with a springy bloop."""
    rng = np.random.default_rng(1647_2)
    n = samples(0.4)
    bloop = sweep(380.0, 160.0, n, 0.05) * decay(n, 0.09) * 0.5
    return _land(rng, n, 58.0, 0.06, bloop)


def move_land_cloud():
    """Landing on cloud: a soft thump in a big airy puff."""
    rng = np.random.default_rng(1647_3)
    n = samples(0.45)
    t = times(n)
    puff = bandpass(rng.standard_normal(n), 150, 1800) * (np.clip(t / 0.02, 0.0, 1.0) * np.exp(-t / 0.13)) * 0.9
    return _land(rng, n, 48.0, 0.05, puff)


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


# --- Feedback (PBZ-148): the shooter's confirmations and the victim's own stingers (2D) --------

def _bell(freq, n, seconds, partials=((1.0, 1.0), (2.76, 0.45), (5.4, 0.2)), rng=None):
    """A small metal bell or coin: inharmonic partials decaying faster the higher they are."""
    t = times(n)
    out = np.zeros(n)
    for ratio, level in partials:
        phase = rng.random() * 2.0 * np.pi if rng is not None else 0.0
        out += np.sin(2.0 * np.pi * freq * ratio * t + phase) * level * np.exp(-t * ratio / seconds)
    return out


def _clink():
    """A factory of coin clinks: a short metallic tick and a bright inharmonic ring."""
    def make(rng, level):
        m = samples(0.16)
        hit = bandpass(rng.standard_normal(m), 3000, 9000) * decay(m, 0.0015) * 0.6
        ring = _bell(rng.uniform(2200.0, 3900.0), m, rng.uniform(0.04, 0.09), rng=rng) * 0.5
        return (hit + ring) * level
    return make


def _tone(freq, n, attack, seconds, bright=0.4):
    """A plucked synth note: a sine with a little second and third harmonic, a short attack and an
    exponential decay."""
    t = times(n)
    x = np.sin(2.0 * np.pi * freq * t) + bright * np.sin(4.0 * np.pi * freq * t) * 0.5 + bright * np.sin(6.0 * np.pi * freq * t) * 0.25
    return x * np.clip(t / max(attack, 1e-4), 0.0, 1.0) * np.exp(-t / seconds)


def hit_body():
    """A body hit confirmed (up to 20 a second): a crisp tick with a small wet 'pap' and a short
    pitched ping, over in 70 ms so rapid hits stay separate."""
    rng = np.random.default_rng(1481_0)
    n = samples(0.09)
    click = bandpass(rng.standard_normal(n), 2000, 7500) * decay(n, 0.003) * 1.2
    pap = bandpass(rng.standard_normal(n), 600, 2600) * decay(n, 0.012) * 0.7
    ping = np.sin(2.0 * np.pi * 1900.0 * times(n)) * decay(n, 0.02) * 0.45
    return normalize(fades(click + pap + ping, 0.0003, 0.015))


def hit_head():
    """A headshot confirmed: a bright metallic 'tink' with a little upward chirp over the tick."""
    rng = np.random.default_rng(1481_1)
    n = samples(0.38)
    tick_part = bandpass(rng.standard_normal(n), 2000, 7500) * decay(n, 0.003) * 0.8
    ding = _bell(2637.0, n, 0.16, ((1.0, 1.0), (1.5, 0.35), (2.76, 0.3), (4.2, 0.12)))
    chirp = sweep(1800.0, 3600.0, n, 0.02) * decay(n, 0.03) * 0.3
    return normalize(fades(tick_part + ding * 0.8 + chirp, 0.0003, 0.05))


def hit_kill():
    """An elimination confirmed: a deep punch, a crunchy splat and a bright major stab with a
    rising sparkle."""
    rng = np.random.default_rng(1481_2)
    n = samples(0.65)
    punch = sweep(170.0, 52.0, n, 0.03) * decay(n, 0.11)
    crunch = bandpass(rng.standard_normal(n), 500, 6000) * decay(n, 0.035) * 0.8
    stab = np.zeros(n)
    for f in (1046.5, 1318.5, 1568.0, 2093.0):
        stab += _tone(f * (1.0 + rng.uniform(-0.003, 0.003)), n, 0.004, 0.22, 0.5)
    sparkle = sweep(2000.0, 5200.0, n, 0.12) * np.clip(times(n) / 0.05, 0.0, 1.0) * decay(n, 0.15) * 0.15
    return normalize(fades(np.tanh(punch * 1.4) * 0.5 + crunch + stab * 0.5 + sparkle, 0.0005, 0.08))


def hit_ringout():
    """A ring-out confirmed: a falling cartoon whistle, a distant poof and a small star twinkle."""
    rng = np.random.default_rng(1481_3)
    n = samples(0.85)
    t = times(n)
    f = 1650.0 * np.exp(-t / 0.28) + 230.0
    whistle = np.sin(2.0 * np.pi * np.cumsum(f * (1.0 + 0.012 * np.sin(2.0 * np.pi * 9.0 * t))) / SR) * np.exp(-t / 0.4) * 0.6
    poof = np.zeros(n)
    place(poof, lowpass(rng.standard_normal(samples(0.3)), 900) * decay(samples(0.3), 0.06) * 0.8, 0.42)
    twinkle = np.zeros(n)
    place(twinkle, _bell(3136.0, samples(0.3), 0.08) * 0.35, 0.5)
    return normalize(fades(whistle + poof + twinkle, 0.002, 0.08))


def hit_removal():
    """An objective removal confirmed: a rising zap with a buzzy edge and a cool shimmer after it."""
    rng = np.random.default_rng(1481_4)
    n = samples(0.48)
    t = times(n)
    f = 480.0 + 2400.0 * (1.0 - np.exp(-t / 0.05))
    zap = np.tanh(np.sin(2.0 * np.pi * np.cumsum(f) / SR) * 2.5) * np.exp(-t / 0.07) * 0.6
    chime = (_bell(1318.5, n, 0.12) + np.roll(_bell(1975.5, n, 0.14), samples(0.06))) * 0.35
    shimmer = highpass(rng.standard_normal(n), 5000) * np.clip((t - 0.05) / 0.05, 0.0, 1.0) * np.exp(-np.maximum(t - 0.05, 0.0) / 0.12) * 0.12
    return normalize(fades(zap + chime + shimmer, 0.0005, 0.06))


def death_self():
    """The victim's own elimination: a heavy wet splat, then a sagging two-note 'wah-wah'."""
    rng = np.random.default_rng(1481_5)
    n = samples(1.0)
    t = times(n)
    splat = bandpass(rng.standard_normal(n), 300, 3200) * decay(n, 0.05) + sweep(150.0, 60.0, n, 0.03) * decay(n, 0.08) * 0.8
    wah = np.zeros(n)
    for at, f0, f1, length in ((0.16, 392.0, 370.0, 0.3), (0.5, 293.7, 262.0, 0.48)):
        m = samples(length)
        tt = times(m)
        freq = f0 + (f1 - f0) * (tt / length) ** 2
        saw = np.zeros(m)
        phase = np.cumsum(freq) / SR
        for k in range(1, 7):
            saw += np.sin(2.0 * np.pi * k * phase) / k
        env = np.clip(tt / 0.03, 0.0, 1.0) * np.clip((length - tt) / 0.08, 0.0, 1.0)
        mouth = 0.6 + 0.4 * np.sin(2.0 * np.pi * 2.5 * tt / length)  # the 'wa' opening
        place(wah, lowpass(saw * env * mouth, 1500) * 0.5, at)
    return normalize(fades(splat * 0.9 + wah, 0.0005, 0.08))


def ringout_self():
    """The victim falling out of the arena: a long falling whistle with a wobble and a far poof."""
    rng = np.random.default_rng(1481_6)
    n = samples(1.15)
    t = times(n)
    f = 1800.0 * np.exp(-t / 0.5) + 180.0
    whistle = np.sin(2.0 * np.pi * np.cumsum(f * (1.0 + 0.02 * np.sin(2.0 * np.pi * 6.0 * t))) / SR) * np.clip(t / 0.02, 0.0, 1.0) * np.exp(-t / 0.7) * 0.55
    air = whoosh(rng, n, 2400.0, 500.0, 0.05, 0.6) * 0.5
    poof = np.zeros(n)
    place(poof, lowpass(rng.standard_normal(samples(0.35)), 700) * decay(samples(0.35), 0.08) * 0.6, 0.85)
    return normalize(fades(whistle + air + poof, 0.002, 0.1))


# --- Impacts, eliminations and loot in the world (PBZ-148) ------------------------------------------

def _droplets(rng, n, count, start, end):
    return scatter(rng, n, count, start, end, tick(1500, 6000, 0.0012, (900.0, 2400.0), 0.005), (1.0, 2.5))


def paint_splat(variant):
    """A paintball bursting on a surface: a sharp crack, a wet 'splut' and a few droplets."""
    rng = np.random.default_rng(1482_0 + variant)
    n = samples(0.2)
    crack = bandpass(rng.standard_normal(n), 1200, 6500) * decay(n, 0.002) * 1.1
    wet = whoosh(rng, n, 3200.0 * rng.uniform(0.9, 1.1), 700.0, 0.002, 0.025, 1.2) * 1.4
    return normalize(fades(crack + wet + _droplets(rng, n, 7, 0.01, 0.12) * 0.5, 0.0003, 0.03))


def paint_hit(variant):
    """A paintball bursting on a character: the splat with a muffled body thud and a cloth slap."""
    rng = np.random.default_rng(1482_10 + variant)
    n = samples(0.26)
    crack = bandpass(rng.standard_normal(n), 1200, 6000) * decay(n, 0.002) * 0.9
    wet = whoosh(rng, n, 2600.0 * rng.uniform(0.9, 1.1), 600.0, 0.002, 0.03, 1.2) * 1.3
    thud = sweep(150.0, 70.0, n, 0.02) * decay(n, 0.045) * 0.4
    slap = bandpass(rng.standard_normal(n), 300, 1800) * decay(n, 0.018) * 0.8
    return normalize(fades(crack + wet + thud + slap + _droplets(rng, n, 5, 0.01, 0.14) * 0.4, 0.0003, 0.04))


def paint_headshot(variant):
    """A paintball bursting on a mask: the splat, a hollow plastic 'bonk' and a tiny star 'ting'."""
    rng = np.random.default_rng(1482_20 + variant)
    n = samples(0.38)
    crack = bandpass(rng.standard_normal(n), 1200, 6500) * decay(n, 0.002) * 0.9
    wet = whoosh(rng, n, 3000.0, 700.0, 0.002, 0.025, 1.2) * 1.1
    bonk = (sweep(700.0, 560.0, n, 0.03) * decay(n, 0.06) + sweep(1450.0, 1250.0, n, 0.03) * decay(n, 0.04) * 0.5) * 0.9
    ting = np.zeros(n)
    place(ting, _bell(3520.0 * rng.uniform(0.98, 1.02), samples(0.3), 0.1) * 0.3, 0.03)
    return normalize(fades(crack + wet + bonk + ting, 0.0003, 0.05))


def elim_pop():
    """A stickman popping out of the match: a big pop, a rising cartoon 'fwoo-ip' and sparkles."""
    rng = np.random.default_rng(1482_30)
    n = samples(1.0)
    t = times(n)
    pop = sweep(950.0, 110.0, n, 0.012) * decay(n, 0.05) + bandpass(rng.standard_normal(n), 300, 5000) * decay(n, 0.012) * 0.8
    f = 380.0 + 1700.0 * np.clip((t - 0.06) / 0.5, 0.0, 1.0) ** 1.6
    rise = np.sin(2.0 * np.pi * np.cumsum(f) / SR) * np.clip((t - 0.06) / 0.04, 0.0, 1.0) * np.clip((0.62 - t) / 0.08, 0.0, 1.0) * 0.32

    def sparkle(rng, level):
        return _bell(rng.uniform(2600.0, 5200.0), samples(0.2), 0.06) * level * 0.35
    twinkles = scatter(rng, n, 6, 0.55, 0.92, sparkle, (1.0, 1.4))
    return normalize(fades(np.tanh(pop * 1.3) + rise + twinkles, 0.0003, 0.06))


def ringout_star():
    """A player knocked into the void, seen from the arena: a soft whoosh down and a shimmering
    star twinkle where it vanishes."""
    rng = np.random.default_rng(1482_31)
    n = samples(0.85)
    t = times(n)
    air = whoosh(rng, n, 1800.0, 600.0, 0.03, 0.2) * 0.5
    star = np.zeros(n)
    for f, at in ((2093.0, 0.12), (2637.0, 0.16), (3136.0, 0.2), (4186.0, 0.24)):
        place(star, _bell(f, samples(0.5), 0.16) * 0.32, at)
    tremolo = 1.0 - 0.35 * (0.5 + 0.5 * np.sin(2.0 * np.pi * 14.0 * t))
    return normalize(fades(air + star * tremolo, 0.002, 0.08))


def lava_sizzle():
    """A player falling into lava: a low splash, a crackling sizzle and steam rushing up."""
    rng = np.random.default_rng(1482_32)
    n = samples(1.25)
    t = times(n)
    plunge = (sweep(130.0, 50.0, n, 0.04) * decay(n, 0.1) + lowpass(rng.standard_normal(n), 600) * decay(n, 0.05) * 0.6) * 0.6
    crackle = (rng.random(n) < 0.012) * rng.uniform(-1.0, 1.0, n)
    sizzle = (highpass(rng.standard_normal(n), 2500) * 0.6 + highpass(crackle, 1500) * 2.5) * np.clip(t / 0.03, 0.0, 1.0) * np.exp(-t / 0.5)
    steam = whoosh(rng, n, 900.0, 5200.0, 0.15, 0.45, 0.8) * 0.6
    return normalize(fades(plunge + sizzle * 0.7 + steam + _bubbles(rng, n, 8, 0.05, 0.9, 120.0, 380.0) * 0.6, 0.001, 0.1))


def removal_burst():
    """An enemy knocked out of an objective zone (the remover hears it at the victim): a cool
    rising 'shwing' and a two-tone chime."""
    rng = np.random.default_rng(1482_33)
    n = samples(0.62)
    rush = whoosh(rng, n, 900.0, 6000.0, 0.06, 0.14, 0.5) * 0.9
    chime = np.zeros(n)
    place(chime, _bell(1318.5, samples(0.5), 0.18) * 0.45, 0.06)
    place(chime, _bell(1975.5, samples(0.45), 0.16) * 0.4, 0.12)
    ring_sweep = sweep(600.0, 2400.0, n, 0.08) * np.clip(times(n) / 0.02, 0.0, 1.0) * decay(n, 0.1) * 0.25
    return normalize(fades(rush + chime + ring_sweep, 0.001, 0.08))


def loot_coins():
    """Coins collected: a quick jingle and a cheerful two-note chime."""
    rng = np.random.default_rng(1482_40)
    n = samples(0.72)
    jingle = scatter(rng, n, 9, 0.0, 0.32, _clink(), (1.0, 2.2))
    chime = np.zeros(n)
    place(chime, _tone(1046.5, samples(0.4), 0.003, 0.12, 0.6) * 0.4, 0.05)
    place(chime, _tone(1568.0, samples(0.5), 0.003, 0.18, 0.6) * 0.45, 0.13)
    return normalize(fades(jingle + chime, 0.0005, 0.08))


def loot_chest():
    """A chest or locker opened: a wooden creak and thunk, a cascade of coins and a short
    sparkle arpeggio."""
    rng = np.random.default_rng(1482_41)
    n = samples(1.05)
    t = times(n)
    creak_f = 95.0 + 60.0 * np.sin(2.0 * np.pi * 3.0 * t)
    creak = bandpass(np.sign(np.sin(2.0 * np.pi * np.cumsum(creak_f) / SR)) * (rng.random(n) < 0.25), 600, 2600) * np.clip((0.2 - t) / 0.05, 0.0, 1.0) * 0.5
    thunk = np.zeros(n)
    place(thunk, (resonance(185.0, samples(0.2), 0.05, rng) + bandpass(rng.standard_normal(samples(0.2)), 200, 1200) * decay(samples(0.2), 0.012) * 0.6), 0.18)
    coins = scatter(rng, n, 13, 0.22, 0.7, _clink(), (1.2, 2.2))
    arp = np.zeros(n)
    for i, f in enumerate((1046.5, 1318.5, 1568.0)):
        place(arp, _tone(f, samples(0.4), 0.003, 0.14, 0.6) * 0.32, 0.3 + i * 0.07)
    return normalize(fades(creak + thunk + coins + arp, 0.001, 0.1))


def loot_treasure():
    """The parkour treasure: a deep shimmering swell, a shower of coins and a triumphant
    bell arpeggio."""
    rng = np.random.default_rng(1482_42)
    n = samples(1.55)
    t = times(n)
    swell = (np.sin(2.0 * np.pi * 130.8 * t) + np.sin(2.0 * np.pi * 196.0 * t) * 0.6) * np.clip(t / 0.25, 0.0, 1.0) * np.exp(-t / 0.6) * 0.35
    shimmer = highpass(rng.standard_normal(n), 6000) * np.clip(t / 0.3, 0.0, 1.0) * np.exp(-t / 0.5) * 0.1
    coins = scatter(rng, n, 22, 0.05, 0.95, _clink(), (1.2, 2.0))
    arp = np.zeros(n)
    for i, f in enumerate((1046.5, 1318.5, 1568.0, 2093.0)):
        place(arp, _bell(f, samples(0.8), 0.3, ((1.0, 1.0), (2.0, 0.3), (3.0, 0.12))) * 0.35, 0.18 + i * 0.1)
    return normalize(fades(swell + shimmer + coins + arp, 0.002, 0.15))


def loot_stash_hint():
    """A hidden stash's faint clue (a 3 s seamless loop): a few soft bell twinkles and a breath of
    air; it is played quietly and heard only close by."""
    rng = np.random.default_rng(1482_43)
    n = samples(3.0)
    tail = samples(0.8)
    out = np.zeros(n + tail)
    notes = (2093.0, 2349.3, 2637.0, 3136.0, 3520.0)
    for at in (0.2, 0.95, 1.6, 2.4):
        f = notes[rng.integers(len(notes))]
        place(out, _bell(f, samples(0.8), 0.22) * rng.uniform(0.5, 1.0), at + rng.uniform(-0.08, 0.08))
    out[:tail] += out[n:]  # twinkles ringing past the end continue at the start
    air = seamless(bandpass(rng.standard_normal(samples(3.5)), 3000, 9000), 3.0) * 0.04
    return normalize(out[:n] + air, 0.5)


# --- Aura transformations (PBZ-149) -----------------------------------------------------------------

def _crackle(rng, n, count, start, end):
    """Electric crackles: tiny high-passed noise snaps scattered between `start` and `end` s."""
    def make(r, level):
        m = samples(0.012)
        return highpass(r.standard_normal(m), 3500) * decay(m, 0.002) * level
    return scatter(rng, n, count, start, end, make, (1.4, 1.4))


def _saw_chord(freqs, n, rng, cutoff, detune=0.004):
    """A bright held chord: three slightly detuned saws per note through a low-pass."""
    t = times(n)
    out = np.zeros(n)
    for f in freqs:
        for d in (-detune, 0.0, detune):
            ff = f * (1.0 + d)
            out += 2.0 * ((t * ff + rng.random()) % 1.0) - 1.0
    return lowpass(out / (3.0 * len(freqs)), cutoff, 2)


def aura_up():
    """The local player's aura reaches an ordinary tier: an energy charge rising (a noise sweep and
    a gliding tone with vibrato), then a bright major stab with sparkles."""
    rng = np.random.default_rng(1491_0)
    n = samples(1.25)
    t = times(n)
    rise = whoosh(rng, n, 400.0, 6500.0, 0.45, 0.08) * 0.8
    glide_f = 220.0 * 2.0 ** (np.clip(t / 0.48, 0.0, 1.0) * 2.0) * (1.0 + 0.012 * np.sin(2.0 * np.pi * 7.0 * t))
    glide = np.sin(2.0 * np.pi * np.cumsum(glide_f) / SR) * np.clip(t / 0.05, 0.0, 1.0) * np.clip((0.55 - t) / 0.06, 0.0, 1.0) * 0.35
    stab = np.zeros(n)
    m = samples(0.75)
    chord = np.zeros(m)
    for f in (523.3, 659.3, 784.0, 1046.5):
        chord += _tone(f * (1.0 + rng.uniform(-0.003, 0.003)), m, 0.004, 0.3, 0.6)
    place(stab, chord * 0.32, 0.48)
    sparkle = np.zeros(n)
    for i in range(7):
        place(sparkle, _bell(rng.uniform(2600.0, 5200.0), samples(0.3), 0.08, rng=rng) * 0.18, 0.5 + i * 0.07 + rng.uniform(0.0, 0.03))
    return normalize(fades(rise + glide + stab + sparkle, 0.002, 0.12))


def aura_major():
    """Anyone reaches Super Strong Man or above (heard by everyone): a deep boom, a distorted roar
    rising with electric crackles, then a huge held chord over a sub swell."""
    rng = np.random.default_rng(1491_1)
    n = samples(2.4)
    t = times(n)
    boom = sweep(90.0, 45.0, n, 0.25) * decay(n, 0.4) * 0.3
    roar_f = 70.0 * 2.0 ** (np.clip(t / 0.85, 0.0, 1.0) * 2.0)
    phase = np.cumsum(roar_f) / SR
    saw = 2.0 * (phase % 1.0) - 1.0
    env = np.clip(t / 0.7, 0.0, 1.0) ** 2 * np.clip((0.95 - t) / 0.12, 0.0, 1.0)
    roar = highpass(lowpass(np.tanh(saw * 3.0) + bandpass(rng.standard_normal(n), 200, 1800) * 0.5, 2400), 160) * env * 0.6
    rise = whoosh(rng, n, 300.0, 5000.0, 0.85, 0.06) * 0.45
    crackle = _crackle(rng, n, 28, 0.15, 1.6) * 0.5
    hit = np.zeros(n)
    m = samples(1.5)
    chord = _saw_chord((130.8, 196.0, 261.6, 329.6, 392.0), m, rng, 3200.0) * np.clip(times(m) / 0.01, 0.0, 1.0) * decay(m, 0.6)
    place(hit, chord * 1.5, 0.88)
    place(hit, sweep(110.0, 50.0, samples(0.8), 0.2) * decay(samples(0.8), 0.3) * 0.3, 0.88)
    place(hit, highpass(rng.standard_normal(samples(1.2)), 5000) * decay(samples(1.2), 0.35) * 0.18, 0.88)
    out = np.tanh((boom + roar + rise + crackle + hit) * 1.3)
    return normalize(fades(out, 0.002, 0.3))


def aura_transform():
    """Another player's aura reaches a new ordinary tier, heard where they are: a short upward
    flare of air with a small bright chime."""
    rng = np.random.default_rng(1491_2)
    n = samples(0.75)
    flare = whoosh(rng, n, 600.0, 5200.0, 0.28, 0.1) * 0.9
    chime = np.zeros(n)
    place(chime, _tone(1046.5, samples(0.45), 0.003, 0.16, 0.6) * 0.3, 0.26)
    place(chime, _tone(1568.0, samples(0.45), 0.003, 0.18, 0.6) * 0.3, 0.3)
    crackle = _crackle(rng, n, 6, 0.15, 0.4) * 0.25
    return normalize(fades(flare + chime + crackle, 0.002, 0.1))


# --- Interface and purchases (PBZ-149) --------------------------------------------------------------

def ui_click():
    """A button pressed: a crisp plastic 'tock' with a short pitched body."""
    rng = np.random.default_rng(1492_0)
    n = samples(0.07)
    hit = bandpass(rng.standard_normal(n), 1500, 7000) * decay(n, 0.0025)
    body = np.sin(2.0 * np.pi * 1250.0 * times(n)) * decay(n, 0.012) * 0.6
    return normalize(fades(hit + body, 0.0002, 0.01), 0.7)


def ui_select():
    """Focus or hover moves (often, so quiet and short): a light high tick."""
    rng = np.random.default_rng(1492_1)
    n = samples(0.05)
    blip = np.sin(2.0 * np.pi * 2400.0 * times(n)) * decay(n, 0.009)
    air = highpass(rng.standard_normal(n), 4000) * decay(n, 0.002) * 0.3
    return normalize(fades(blip + air, 0.0003, 0.008), 0.45)


def ui_confirm():
    """A choice confirmed: two quick rising plucked notes (E6, B6)."""
    n = samples(0.36)
    out = np.zeros(n)
    place(out, _tone(1318.5, samples(0.3), 0.002, 0.07, 0.5) * 0.8, 0.0)
    place(out, _tone(1975.5, samples(0.3), 0.002, 0.1, 0.5), 0.07)
    return normalize(fades(out, 0.0005, 0.05), 0.75)


def ui_back():
    """Back or cancel: two soft falling notes (G5, D5) with a breath of air down."""
    rng = np.random.default_rng(1492_3)
    n = samples(0.26)
    out = np.zeros(n)
    place(out, _tone(784.0, samples(0.2), 0.002, 0.05, 0.3) * 0.8, 0.0)
    place(out, _tone(587.3, samples(0.22), 0.002, 0.07, 0.3) * 0.8, 0.06)
    air = whoosh(rng, n, 2500.0, 700.0, 0.02, 0.08) * 0.25
    return normalize(fades(out + air, 0.0005, 0.04), 0.65)


def ui_notify():
    """Something happened worth a look: a clear bell 'ding' with a small sparkle."""
    rng = np.random.default_rng(1492_4)
    n = samples(0.6)
    ding = _bell(1568.0, n, 0.35, ((1.0, 1.0), (2.0, 0.25), (3.0, 0.1)))
    second = np.zeros(n)
    place(second, _bell(2093.0, samples(0.5), 0.28, ((1.0, 1.0), (2.0, 0.2))) * 0.6, 0.08)
    sparkle = highpass(rng.standard_normal(n), 6000) * decay(n, 0.05) * 0.06
    return normalize(fades(ding * 0.7 + second + sparkle, 0.0005, 0.08), 0.75)


def ui_error():
    """Refused: two short buzzy low 'bonks' (a filtered square at 220 Hz; its harmonics carry it on
    small speakers)."""
    n = samples(0.32)
    out = np.zeros(n)
    m = samples(0.11)
    t = times(m)
    square = np.sign(np.sin(2.0 * np.pi * 220.0 * t)) * 0.6 + np.sin(2.0 * np.pi * 110.0 * t) * 0.12
    bonk = lowpass(square, 2400) * np.clip(t / 0.003, 0.0, 1.0) * np.exp(-t / 0.05)
    place(out, bonk, 0.0)
    place(out, bonk * 0.85, 0.13)
    return normalize(fades(out, 0.0005, 0.03), 0.75)


def ui_purchase():
    """An upgrade bought: a register's mechanical clack and drawer 'ka-', coins, and a rising
    'ching' arpeggio ending on a bright bell."""
    rng = np.random.default_rng(1492_6)
    n = samples(0.95)
    clack = np.zeros(n)
    for at, level in ((0.0, 1.0), (0.045, 0.7)):
        m = samples(0.06)
        place(clack, (bandpass(rng.standard_normal(m), 900, 6000) * decay(m, 0.004) + resonance(420.0, m, 0.02, rng) * 0.5) * level, at)
    coins = scatter(rng, n, 7, 0.06, 0.32, _clink(), (1.0, 2.0)) * 0.7
    arp = np.zeros(n)
    for i, f in enumerate((1046.5, 1318.5, 1568.0)):
        place(arp, _tone(f, samples(0.3), 0.002, 0.1, 0.6) * 0.32, 0.1 + i * 0.055)
    place(arp, _bell(2093.0, samples(0.7), 0.35, ((1.0, 1.0), (2.0, 0.3), (3.0, 0.1))) * 0.5, 0.27)
    return normalize(fades(clack + coins + arp, 0.0005, 0.12), 0.85)


# --- Match cues (PBZ-149): countdown and round end ---------------------------------------------------

def _beep(freq, n, seconds):
    """A punchy synth beep: a square with its fifth an octave up, softened by a low-pass."""
    t = times(n)
    x = np.sign(np.sin(2.0 * np.pi * freq * t)) * 0.6 + np.sin(2.0 * np.pi * freq * 1.5 * t) * 0.25
    return lowpass(x, freq * 5.0) * np.clip(t / 0.003, 0.0, 1.0) * np.exp(-t / seconds)


def countdown_tick():
    """3, 2, 1: a punchy beep on A5 over a short drum hit."""
    rng = np.random.default_rng(1493_0)
    n = samples(0.4)
    beep = _beep(880.0, n, 0.12) * 0.75
    kick = sweep(150.0, 60.0, n, 0.03) * decay(n, 0.06) * 0.4
    snap = bandpass(rng.standard_normal(n), 1500, 7000) * decay(n, 0.006) * 0.4
    return normalize(fades(beep + kick + snap, 0.0005, 0.05))


def countdown_go():
    """GO: the beep an octave up and held, a crash, a deep hit and a rising whoosh."""
    rng = np.random.default_rng(1493_1)
    n = samples(1.1)
    beep = _beep(1760.0, n, 0.35) * 0.4 + _beep(1318.5, n, 0.3) * 0.25
    hit = sweep(170.0, 55.0, n, 0.05) * decay(n, 0.15) * 0.4
    crash = highpass(rng.standard_normal(n), 3000) * decay(n, 0.35) * 0.35
    rise = whoosh(rng, n, 500.0, 6000.0, 0.25, 0.25) * 0.35
    return normalize(fades(np.tanh((beep + hit + crash + rise) * 1.2), 0.0005, 0.15))


def round_end():
    """The round's time is up: a referee's trilled whistle blast over a short brass-like stab."""
    rng = np.random.default_rng(1493_2)
    n = samples(1.3)
    t = times(n)
    m = samples(0.85)
    tw = times(m)
    trill = 1.0 + 0.06 * np.sign(np.sin(2.0 * np.pi * 32.0 * tw))  # the pea rattling in the whistle
    f = 2900.0 * trill
    whistle = np.sin(2.0 * np.pi * np.cumsum(f) / SR) + 0.3 * np.sin(4.0 * np.pi * np.cumsum(f) / SR)
    whistle = whistle * (1.0 + 0.35 * bandpass(rng.standard_normal(m), 20, 60) * 4.0)  # breath
    whistle *= np.clip(tw / 0.02, 0.0, 1.0) * np.clip((0.85 - tw) / 0.08, 0.0, 1.0)
    whistle += bandpass(rng.standard_normal(m), 2500, 6000) * 0.12 * np.clip((0.85 - tw) / 0.08, 0.0, 1.0)
    out = np.zeros(n)
    place(out, whistle * 0.42, 0.0)
    stab = _saw_chord((146.8, 220.0, 293.7, 440.0), n, rng, 1800.0) * np.clip(t / 0.015, 0.0, 1.0) * np.exp(-t / 0.4)
    out += stab * 0.7
    out += sweep(110.0, 45.0, n, 0.08) * decay(n, 0.2) * 0.5
    return normalize(fades(out, 0.001, 0.15))


def respawn_tick():
    """The respawn countdown's 3, 2, 1: a soft wooden tick over a short low tone (calmer than the
    round's countdown)."""
    rng = np.random.default_rng(1493_3)
    n = samples(0.24)
    t = times(n)
    knock = bandpass(rng.standard_normal(n), 800, 4000) * decay(n, 0.004) * 0.6
    body = np.sin(2.0 * np.pi * 620.0 * t) * decay(n, 0.04) * 0.5 + np.sin(2.0 * np.pi * 310.0 * t) * decay(n, 0.06) * 0.3
    return normalize(fades(knock + body, 0.0003, 0.04), 0.6)


def respawn_go():
    """Back in the arena: air rushing up and a glassy shimmer as the protection shield forms."""
    rng = np.random.default_rng(1493_4)
    n = samples(0.85)
    t = times(n)
    rise = whoosh(rng, n, 500.0, 5000.0, 0.18, 0.12) * 0.6
    glass = np.zeros(n)
    for i, f in enumerate((1568.0, 2093.0, 2637.0)):
        place(glass, _bell(f, samples(0.6), 0.25, ((1.0, 1.0), (2.32, 0.3), (4.1, 0.12))) * 0.3, 0.12 + i * 0.045)
    hum = np.sin(2.0 * np.pi * 523.3 * t) * (0.75 + 0.25 * np.sin(2.0 * np.pi * 12.0 * t)) * np.clip((t - 0.1) / 0.15, 0.0, 1.0) * np.exp(-np.maximum(t - 0.25, 0.0) / 0.25) * 0.2
    return normalize(fades(rise + glass + hum, 0.001, 0.1), 0.8)


def shield_pop():
    """A protection shield ending (by time or a shot): a soft bubble pop and a few glassy tinkles."""
    rng = np.random.default_rng(1493_5)
    n = samples(0.55)
    pop = sweep(1100.0, 280.0, n, 0.02) * decay(n, 0.03) * 0.8
    puff = bandpass(rng.standard_normal(n), 1500, 6000) * decay(n, 0.01) * 0.4

    def tinkle(r, level):
        m = samples(0.25)
        return _bell(r.uniform(2500.0, 4500.0), m, r.uniform(0.04, 0.08), rng=r) * level * 0.5
    tinkles = scatter(rng, n, 5, 0.02, 0.25, tinkle, (1.0, 2.0))
    return normalize(fades(pop + puff + tinkles, 0.0005, 0.08), 0.8)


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
        ("move_step_stone_1", lambda: move_step_stone(1)),
        ("move_step_stone_2", lambda: move_step_stone(2)),
        ("move_step_stone_3", lambda: move_step_stone(3)),
        ("move_step_stone_4", lambda: move_step_stone(4)),
        ("move_step_rock_1", lambda: move_step_rock(1)),
        ("move_step_rock_2", lambda: move_step_rock(2)),
        ("move_step_rock_3", lambda: move_step_rock(3)),
        ("move_step_rock_4", lambda: move_step_rock(4)),
        ("move_step_grass_1", lambda: move_step_grass(1)),
        ("move_step_grass_2", lambda: move_step_grass(2)),
        ("move_step_grass_3", lambda: move_step_grass(3)),
        ("move_step_grass_4", lambda: move_step_grass(4)),
        ("move_step_snow_1", lambda: move_step_snow(1)),
        ("move_step_snow_2", lambda: move_step_snow(2)),
        ("move_step_snow_3", lambda: move_step_snow(3)),
        ("move_step_snow_4", lambda: move_step_snow(4)),
        ("move_step_alien_1", lambda: move_step_alien(1)),
        ("move_step_alien_2", lambda: move_step_alien(2)),
        ("move_step_alien_3", lambda: move_step_alien(3)),
        ("move_step_alien_4", lambda: move_step_alien(4)),
        ("move_step_cloud_1", lambda: move_step_cloud(1)),
        ("move_step_cloud_2", lambda: move_step_cloud(2)),
        ("move_step_cloud_3", lambda: move_step_cloud(3)),
        ("move_step_cloud_4", lambda: move_step_cloud(4)),
        ("move_step_metal_1", lambda: move_step_metal(1)),
        ("move_step_metal_2", lambda: move_step_metal(2)),
        ("move_step_metal_3", lambda: move_step_metal(3)),
        ("move_step_metal_4", lambda: move_step_metal(4)),
        ("move_land_grass", move_land_grass),
        ("move_land_snow", move_land_snow),
        ("move_land_alien", move_land_alien),
        ("move_land_cloud", move_land_cloud),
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
    "feedback": [
        ("hit_body", hit_body),
        ("hit_head", hit_head),
        ("hit_kill", hit_kill),
        ("hit_ringout", hit_ringout),
        ("hit_removal", hit_removal),
        ("death_self", death_self),
        ("ringout_self", ringout_self),
    ],
    "impact": [
        ("paint_splat_1", lambda: paint_splat(1)),
        ("paint_splat_2", lambda: paint_splat(2)),
        ("paint_splat_3", lambda: paint_splat(3)),
        ("paint_hit_1", lambda: paint_hit(1)),
        ("paint_hit_2", lambda: paint_hit(2)),
        ("paint_hit_3", lambda: paint_hit(3)),
        ("paint_headshot_1", lambda: paint_headshot(1)),
        ("paint_headshot_2", lambda: paint_headshot(2)),
        ("elim_pop", elim_pop),
        ("ringout_star", ringout_star),
        ("lava_sizzle", lava_sizzle),
        ("removal_burst", removal_burst),
        ("loot_coins", loot_coins),
        ("loot_chest", loot_chest),
        ("loot_treasure", loot_treasure),
        ("loot_stash_hint", loot_stash_hint),
    ],
    "aura": [
        ("aura_up", aura_up),
        ("aura_major", aura_major),
        ("aura_transform", aura_transform),
    ],
    "ui": [
        ("click", ui_click),
        ("select", ui_select),
        ("confirm", ui_confirm),
        ("back", ui_back),
        ("notify", ui_notify),
        ("error", ui_error),
        ("purchase", ui_purchase),
    ],
    "match": [
        ("countdown_tick", countdown_tick),
        ("countdown_go", countdown_go),
        ("round_end", round_end),
        ("respawn_tick", respawn_tick),
        ("respawn_go", respawn_go),
        ("shield_pop", shield_pop),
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
