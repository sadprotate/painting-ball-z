#!/usr/bin/env python3
"""PBZ-144, PBZ-145: Painting Ball Z's original music, synthesized from code, encoded with FFmpeg.

Every sound is computed here (numpy, scipy): drums from noise and pitch sweeps, distorted
power-chord "guitars" from detuned saw stacks through a waveshaper and a cabinet filter, bass,
lead, pluck and pad synthesizers, a generated reverb. No samples, recordings, vocals or
third-party material; the melodies and progressions were written for this game (docs/features/
audio.md "Music", presentation.md "Asset provenance").

Each track is a seamless loop: notes and reverb ringing past the end are folded onto the start,
and the master compressor runs over two copies so its state at the loop point matches.

Usage:
    python tools/audio/make_music.py [--only <id> ...] [--wav-dir <dir>]
Writes assets/audio/music/<id>.ogg (OGG Vorbis, 44.1 kHz stereo, quality 5) and prints each
track's length, level, band balance and the SHA-256 of its PCM. Deterministic: fixed seeds, so the
same code renders the same PCM. Then: godot --headless --path . --import, and
godot --headless --path . -s res://tools/build_audio_library.gd -- --provider=none.
"""
import argparse
import hashlib
import os
import shutil
import subprocess
import sys

import numpy as np
from scipy import signal

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, "assets", "audio", "music")
OGG_QUALITY = "5"


# --- Building blocks ------------------------------------------------------------------------------

def hz(note):
    """MIDI note number to frequency."""
    return 440.0 * 2.0 ** ((note - 69) / 12.0)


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


def saw(freq, n, phase=0.0):
    return 2.0 * ((freq * times(n) + phase) % 1.0) - 1.0


def square(freq, n, phase=0.0):
    return np.where(((freq * times(n) + phase) % 1.0) < 0.5, 1.0, -1.0)


def sine(freq, n, phase=0.0):
    return np.sin(2.0 * np.pi * (freq * times(n) + phase))


def decay(n, seconds):
    return np.exp(-times(n) / seconds)


def gate(n, attack, release):
    """Linear fade in over `attack` and out over the last `release` seconds."""
    env = np.ones(n)
    a = min(n, samples(attack))
    r = min(n, samples(release))
    env[:a] *= np.linspace(0.0, 1.0, a)
    env[n - r:] *= np.linspace(1.0, 0.0, r)
    return env


def drive(x, amount):
    return np.tanh(x * amount) / np.tanh(amount)


# --- Drums ------------------------------------------------------------------------------------------

class Kit:
    def __init__(self, rng):
        self.kick = self._kick(rng)
        self.snare = self._snare(rng)
        self.hat = self._hat(rng, False)
        self.open_hat = self._hat(rng, True)
        self.crash = self._crash(rng)
        self.clap = self._clap(rng)
        self.toms = [self._tom(f) for f in (196.0, 147.0, 110.0)]

    @staticmethod
    def _kick(rng):
        n = samples(0.5)
        freq = 48.0 + 120.0 * np.exp(-times(n) / 0.03)
        body = np.sin(2.0 * np.pi * np.cumsum(freq) / SR) * decay(n, 0.11)
        click = highpass(rng.standard_normal(n), 2500) * decay(n, 0.004) * 0.7
        return np.tanh((body + click) * 1.8) * 0.9

    @staticmethod
    def _snare(rng):
        n = samples(0.35)
        t = times(n)
        rattle = bandpass(rng.standard_normal(n), 1500, 8000) * decay(n, 0.11)
        tone = np.sin(2.0 * np.pi * 190.0 * t) * decay(n, 0.06) + 0.5 * np.sin(2.0 * np.pi * 340.0 * t) * decay(n, 0.035)
        return np.tanh((0.8 * rattle + 0.9 * tone) * 1.6) * 0.75

    @staticmethod
    def _hat(rng, opened):
        n = samples(0.4 if opened else 0.07)
        noise = highpass(rng.standard_normal(n), 7500, 4)
        metal = sum(square(f, n) for f in (3150.0, 4270.0, 5470.0, 6830.0)) * 0.1
        return highpass(noise + metal, 6000) * decay(n, 0.13 if opened else 0.02) * 0.35

    @staticmethod
    def _crash(rng):
        n = samples(2.2)
        noise = highpass(rng.standard_normal(n), 3000)
        ring = sum(sine(f, n) for f in (2210.0, 3170.0, 4430.0, 5890.0)) * 0.08
        return (noise * 0.6 + ring) * decay(n, 0.75) * gate(n, 0.002, 0.3) * 0.45

    @staticmethod
    def _clap(rng):
        n = samples(0.3)
        x = bandpass(rng.standard_normal(n), 900, 5000)
        env = np.zeros(n)
        for k, offset in enumerate((0.0, 0.011, 0.022)):
            start = int(offset * SR)
            env[start:] += decay(n - start, 0.006 if k < 2 else 0.08)
        return x * env * 0.6

    @staticmethod
    def _tom(freq):
        n = samples(0.5)
        f = freq * (1.0 + 0.5 * np.exp(-times(n) / 0.02))
        return np.tanh(np.sin(2.0 * np.pi * np.cumsum(f) / SR) * decay(n, 0.22) * 1.4) * 0.7


# --- Pitched instruments (mono; `beats` long at `beat` seconds per beat) ----------------------------

def bass(note, beats, beat, drive_amount=2.5, cutoff=700.0, pluck_sec=0.12):
    n = samples(beats * beat + 0.05)
    f = hz(note)
    x = 0.75 * saw(f, n) + 0.25 * sine(f, n)
    env = decay(n, pluck_sec)
    x = lowpass(x, cutoff * 3.0) * env + lowpass(x, cutoff * 1.4) * (1.0 - env)
    return highpass(drive(x, drive_amount), 38) * gate(n, 0.004, 0.05) * 0.5


def wobble_bass(note, beats, beat, rate_beats=0.5, cutoff=420.0):
    """Bass whose filter opens and closes every `rate_beats` (electro sections)."""
    n = samples(beats * beat + 0.05)
    f = hz(note)
    x = 0.7 * saw(f, n) + 0.5 * square(f * 0.5, n) * 0.5 + 0.4 * sine(f, n)
    lfo = 0.5 - 0.5 * np.cos(2.0 * np.pi * times(n) / (rate_beats * beat))
    x = lowpass(x, cutoff * 6.0) * lfo + lowpass(x, cutoff) * (1.0 - lfo)
    return drive(x, 2.2) * gate(n, 0.004, 0.05) * 0.5


def guitar(note, beats, beat, rng, palm=False, fifth=True, gain=9.0):
    """Distorted guitar: a power chord (root, fifth, octave) or an octave pair, each voice three
    detuned saws, through a waveshaper and a cabinet-like low-pass. Palm-muted notes are short and
    darker."""
    n = samples(beats * beat + (0.04 if palm else 0.12))
    voices = [note, note + 7, note + 12] if fifth else [note, note + 12]
    x = np.zeros(n)
    for v in voices:
        for cents in (-7.0, 0.0, 6.0):
            x += saw(hz(v) * 2.0 ** (cents / 1200.0), n, rng.random())
    x = highpass(x / (len(voices) * 3.0), 110)
    x = lowpass(np.tanh(x * gain), 3400 if palm else 6200, 4)
    x = highpass(x, 140)
    if palm:
        env = decay(n, 0.08) * gate(n, 0.002, 0.03)
    else:
        env = (0.8 + 0.2 * decay(n, 0.25)) * gate(n, 0.003, 0.1)
    return x * env * 0.5


def lead(note, beats, beat, rng, cutoff=5200.0, square_mix=0.35, drive_amount=1.6):
    """Singing synth lead with delayed vibrato."""
    n = samples(beats * beat + 0.08)
    t = times(n)
    depth = np.clip((t - 0.15) / 0.25, 0.0, 1.0) * 0.007
    f = hz(note) * (1.0 + depth * np.sin(2.0 * np.pi * 5.6 * t))
    phase = np.cumsum(f) / SR + rng.random()
    x = (1.0 - square_mix) * (2.0 * (phase % 1.0) - 1.0) + square_mix * np.where(((phase * 1.004) % 1.0) < 0.5, 1.0, -1.0)
    x = drive(lowpass(x, cutoff), drive_amount)
    return x * gate(n, 0.008, 0.07) * (0.85 + 0.15 * decay(n, 0.3)) * 0.4


def pluck(note, beats, beat, rng, length=0.22):
    n = samples(min(beats * beat, 0.6) + 0.1)
    x = saw(hz(note), n, rng.random()) + 0.6 * saw(hz(note) * 1.006, n, rng.random())
    env = decay(n, length * 0.5)
    x = lowpass(x, 5500) * env + lowpass(x, 900) * (1.0 - env)
    return x * decay(n, length) * gate(n, 0.002, 0.03) * 0.3


def pad(notes, beats, beat, rng, cutoff=1600.0):
    n = samples(beats * beat + 0.6)
    x = np.zeros(n)
    for v in notes:
        for cents in (-9.0, -3.0, 4.0, 10.0):
            x += saw(hz(v) * 2.0 ** (cents / 1200.0), n, rng.random())
    x = lowpass(x / (len(notes) * 4.0), cutoff)
    return x * gate(n, 0.35, 0.6) * 0.35


def riser(seconds, rng):
    """Noise swelling upward over `seconds` (intros, builds)."""
    n = samples(seconds)
    ramp = np.linspace(0.0, 1.0, n)
    x = highpass(rng.standard_normal(n), 500) * ramp ** 2
    sweep = np.sin(2.0 * np.pi * np.cumsum(200.0 + 1800.0 * ramp ** 2) / SR) * ramp ** 3 * 0.25
    return (x * 0.25 + sweep) * gate(n, 0.01, 0.02)


def ensemble(notes, beats, beat, rng, attack=0.02, release=0.08, cutoff=2400.0, staccato=False):
    """String-section-like ensemble (PBZ-145): four detuned saws per note, low-passed; staccato
    notes die away quickly."""
    n = samples(beats * beat + release)
    x = np.zeros(n)
    for v in notes:
        for cents in (-11.0, -4.0, 3.0, 9.0):
            x += saw(hz(v) * 2.0 ** (cents / 1200.0), n, rng.random())
    x = lowpass(x / (len(notes) * 4.0), cutoff)
    env = gate(n, attack, release)
    if staccato:
        env = env * decay(n, 0.09)
    return x * env * 0.5


def brass(note, beats, beat, rng, bright=2600.0):
    """Brass-like section note (PBZ-145): detuned saws and a sub-octave square whose filter opens
    as the note speaks."""
    n = samples(beats * beat + 0.1)
    f = hz(note)
    x = saw(f, n, rng.random()) + saw(f * 1.004, n, rng.random()) + 0.4 * square(f * 0.5, n)
    opening = 1.0 - np.exp(-times(n) / 0.07)
    x = lowpass(x, 700.0) * (1.0 - opening) + lowpass(x, bright) * opening
    return drive(x * 0.5, 1.8) * gate(n, 0.03, 0.09) * 0.4


def epiano(notes, beats, beat, rng, length=0.9):
    """Electric-piano-like chord (PBZ-145): frequency-modulated sines whose bell partial decays."""
    held = min(beats * beat, 1.6)
    n = samples(held + 0.15)
    t = times(n)
    index = 0.3 + 2.2 * np.exp(-t / 0.08)
    x = np.zeros(n)
    for v in notes:
        f = hz(v) * (1.0 + rng.uniform(-0.0008, 0.0008))
        x += np.sin(2.0 * np.pi * f * t + index * np.sin(2.0 * np.pi * f * t))
    env = decay(n, length) * gate(n, 0.003, 0.08)
    cut = samples(held)
    env[cut:] *= np.exp(-times(n - cut) / 0.05)
    return x / len(notes) * env * 0.45


def reese(note, beats, beat, rng, cutoff=520.0):
    """Drum-and-bass "reese" bass (PBZ-145): two saws beating against each other over a sine sub."""
    n = samples(beats * beat + 0.05)
    f = hz(note)
    x = saw(f * 2.0 ** (-14.0 / 1200.0), n, rng.random()) + saw(f * 2.0 ** (14.0 / 1200.0), n, rng.random())
    x = lowpass(drive(lowpass(x * 0.5, cutoff * 2.5), 2.0), cutoff * 2.0) * 0.6 + 0.4 * sine(f, n)
    return highpass(x, 32) * gate(n, 0.006, 0.05) * 0.45


def taiko(rng, freq=72.0, length=0.6):
    """Big low drum (PBZ-145): a falling sine body with a short skin slap."""
    n = samples(length)
    f = freq * (1.0 + 0.6 * np.exp(-times(n) / 0.015))
    body = np.sin(2.0 * np.pi * np.cumsum(f) / SR) * decay(n, 0.28)
    skin = bandpass(rng.standard_normal(n), 200, 2500) * decay(n, 0.03) * 0.5
    return np.tanh((body + skin) * 1.6) * 0.85


MAJOR = (0, 2, 4, 5, 7, 9, 11)


def diatonic(note, steps, tonic):
    """`note` moved `steps` degrees along the major scale of `tonic` (a third below: -2)."""
    octave, pc = divmod(note - tonic, 12)
    degree = max(i for i, step in enumerate(MAJOR) if step <= pc) + steps
    o, d = divmod(degree, len(MAJOR))
    return tonic + 12 * (octave + o) + MAJOR[d]


# --- Song: buses, timing, mixing, mastering ---------------------------------------------------------

class Song:
    def __init__(self, track_id, bpm, bars, seed):
        self.track_id = track_id
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.bars = bars
        self.length = samples(bars * 4.0 * self.beat)
        self.tail = samples(3.0)
        self.buses = {}
        self.kicks = []
        self.rng = np.random.default_rng(seed)
        self.kit = Kit(np.random.default_rng(seed + 1000))

    def at(self, bar, beat=0.0, humanize=0.0):
        seconds = (bar * 4.0 + beat) * self.beat
        if humanize:
            seconds += self.rng.uniform(-humanize, humanize)
        return max(0, int(round(seconds * SR)))

    def add(self, bus, start, mono, pan=0.0, gain=1.0):
        buf = self.buses.setdefault(bus, np.zeros((2, self.length + self.tail)))
        if start >= self.length:
            return
        n = min(len(mono), buf.shape[1] - start)
        angle = (pan + 1.0) * np.pi / 4.0
        buf[0, start:start + n] += mono[:n] * gain * np.cos(angle) * np.sqrt(2.0)
        buf[1, start:start + n] += mono[:n] * gain * np.sin(angle) * np.sqrt(2.0)

    def hit(self, sound, bar, beat, gain=1.0, pan=0.0):
        start = self.at(bar, beat, 0.002)
        if sound is self.kit.kick:
            self.kicks.append(start)
        self.add("drums", start, sound, pan, gain * self.rng.uniform(0.9, 1.05))

    def play(self, bus, mono, bar, beat, pan=0.0, gain=1.0):
        self.add(bus, self.at(bar, beat, 0.003), mono, pan, gain)

    def melody(self, bus, notes, bar, make, pan=0.0, gain=1.0):
        """`notes`: (beat from `bar`, MIDI note, length in beats)."""
        for offset, note, length in notes:
            self.play(bus, make(note, length), bar, offset, pan, gain)

    def drums(self, bars, kick=(), snare=(), hat=(), open_hat=(), clap=(), gains=None):
        g = {"kick": 1.0, "snare": 0.9, "hat": 0.5, "open_hat": 0.45, "clap": 0.7}
        g.update(gains or {})
        for bar in bars:
            for beat in kick:
                self.hit(self.kit.kick, bar, beat, g["kick"])
            for beat in snare:
                self.hit(self.kit.snare, bar, beat, g["snare"], 0.05)
            for beat in hat:
                self.hit(self.kit.hat, bar, beat, g["hat"] * (1.0 if beat % 1.0 == 0.0 else 0.75), 0.35)
            for beat in open_hat:
                self.hit(self.kit.open_hat, bar, beat, g["open_hat"], 0.3)
            for beat in clap:
                self.hit(self.kit.clap, bar, beat, g["clap"], -0.05)

    def fill(self, bar, beat_from=3.0, step=0.25):
        """Toms down from high to low over the rest of the bar, then nothing (the next bar crashes)."""
        count = int(round((4.0 - beat_from) / step))
        for i in range(count):
            tom = self.kit.toms[min(len(self.kit.toms) - 1, i * len(self.kit.toms) // max(1, count))]
            self.hit(tom, bar, beat_from + i * step, 0.8, -0.4 + 0.8 * i / max(1, count - 1))

    def sidechain(self, depth=0.5, release=0.14):
        env = np.ones(self.length + self.tail)
        curve = 1.0 - depth * np.exp(-times(samples(release * 4.0)) / release)
        for start in self.kicks:
            end = min(len(env), start + len(curve))
            env[start:end] = np.minimum(env[start:end], curve[:end - start])
        return env

    def render(self, levels, sends, ducked=(), duck_depth=0.5):
        width = self.length + self.tail
        total = np.zeros((2, width))
        send = np.zeros(width)
        duck = self.sidechain(duck_depth) if ducked else None
        for name in sorted(self.buses):
            buf = self.buses[name] * levels.get(name, 1.0)
            if duck is not None and name in ducked:
                buf = buf * duck
            total += buf
            send += (buf[0] + buf[1]) * 0.5 * sends.get(name, 0.0)
        ir = reverb_ir(np.random.default_rng(7))
        for c in range(2):
            total[c] += signal.fftconvolve(send, ir[c])[:width]
        return master(total, self.length, self.tail)


def reverb_ir(rng, seconds=1.6, decay_sec=0.42):
    n = samples(seconds)
    ir = rng.standard_normal((2, n)) * np.exp(-times(n) / decay_sec)
    for c in range(2):
        ir[c] = lowpass(ir[c], 6000)
    ramp = samples(0.012)
    ir[:, :ramp] *= np.linspace(0.0, 1.0, ramp)
    return ir / np.sqrt(np.sum(ir ** 2, axis=1, keepdims=True))


def master(mix, length, tail):
    """Folds the tail onto the start (seamless loop), then compresses, soft-clips and normalizes
    two copies back to back and keeps the second, so the loop point carries no gain jump."""
    out = mix[:, :length].copy()
    out[:, :tail] += mix[:, length:length + tail]
    two = np.concatenate([out, out], axis=1)
    for c in range(2):
        x = highpass(two[c], 35)
        x = x - 0.35 * lowpass(x, 140)  # low shelf, about -3.7 dB below 140 Hz
        two[c] = x + 0.3 * highpass(x, 2500)  # presence lift, about +2.3 dB above 2.5 kHz
    level = np.max(np.abs(two), axis=0)
    alpha = 1.0 - np.exp(-1.0 / (0.06 * SR))
    env = np.sqrt(signal.lfilter([alpha], [1.0, alpha - 1.0], level ** 2)) + 1e-9
    two /= np.percentile(env, 95) / 0.35
    env /= np.percentile(env, 95) / 0.35
    threshold, ratio = 0.25, 3.0
    gain = np.where(env > threshold, (env / threshold) ** (1.0 / ratio - 1.0), 1.0)
    two *= gain
    two = np.tanh(two * 1.3) / np.tanh(1.3)
    two *= 0.92 / np.max(np.abs(two))
    return two[:, length:]


# --- Tracks -------------------------------------------------------------------------------------------

def menu_theme():
    """"Paint the Sky": anime-opening rock, 150 BPM, E minor (i-VI-III-VII). Intro riff, palm-muted
    verse with a pluck arpeggio, a rising build, a full chorus with the hook twice."""
    s = Song("menu_theme", 150, 32, seed=144)
    b = s.beat
    rng = s.rng
    chords = {
        "Em": (40, 28, [52, 55, 59, 64], [64, 67, 71, 76]),
        "C": (48, 36, [52, 55, 60, 64], [60, 64, 67, 72]),
        "G": (43, 31, [50, 55, 59, 62], [62, 67, 71, 74]),
        "D": (50, 38, [50, 54, 57, 62], [62, 66, 69, 74]),
    }
    prog = ["Em", "Em", "C", "C", "G", "G", "D", "D"]
    intro = ["Em", "C", "G", "D"]
    build = ["C", "D", "Em", "Em"]

    def chord(bar):
        if bar < 4:
            return chords[intro[bar]]
        if 12 <= bar < 16:
            return chords[build[bar - 12]]
        return chords[prog[(bar - (4 if bar < 12 else 16)) % 8]]

    def gtr(bar, beat, beats, palm=False):
        root = chord(bar)[0]
        for pan in (-0.8, 0.8):
            s.play("guitar", guitar(root, beats, b, rng, palm), bar, beat, pan)

    for bar in range(32):
        root, bass_note, pad_notes, arp = chord(bar)
        if bar < 4:
            gtr(bar, 0, 4)
            s.play("bass", bass(bass_note, 4, b), bar, 0)
        elif bar < 12:
            for i in range(8):
                gtr(bar, i * 0.5, 0.5, palm=not (i == 7 and bar % 2 == 1))
                s.play("bass", bass(bass_note, 0.5, b), bar, i * 0.5)
            for i in range(16):
                step = [0, 1, 2, 3, 2, 1, 2, 3][i % 8]
                s.play("pluck", pluck(arp[step], 0.25, b, rng), bar, i * 0.25, 0.3 if i % 2 else -0.3, 0.8)
        elif bar < 16:
            for i in range(4):
                gtr(bar, i, 1 if bar < 15 else (4 if i == 0 else 0))
                if bar == 15 and i > 0:
                    continue
                s.play("bass", bass(bass_note, 1 if bar < 15 else 4, b), bar, i)
        else:
            for beat, beats, palm in ((0, 1.5, False), (1.5, 0.5, True), (2, 0.5, True), (2.5, 1.5, False)):
                gtr(bar, beat, beats, palm)
            for i in range(8):
                s.play("bass", bass(bass_note + (12 if i == 7 else 0), 0.5, b), bar, i * 0.5)
            if bar % 2 == 0:
                s.play("pad", pad(pad_notes, 8, b, rng), bar, 0)

    # Drums.
    s.hit(s.kit.crash, 0, 0, 0.9)
    s.drums(range(0, 3), kick=(0, 2), snare=(1, 3), hat=(0, 1, 2, 3))
    s.drums([3], kick=(0, 2), snare=(1,), hat=(0, 1))
    for i in range(8):
        s.hit(s.kit.snare, 3, 2 + i * 0.25, 0.4 + 0.07 * i)
    s.hit(s.kit.crash, 4, 0, 0.9)
    s.drums(range(4, 12), kick=(0, 1.5, 2), snare=(1, 3), hat=[i * 0.5 for i in range(8)])
    s.hit(s.kit.crash, 12, 0, 0.8)
    s.drums(range(12, 14), kick=(0, 1, 2, 3), snare=(1, 3), hat=[i * 0.5 for i in range(8)])
    s.drums([14], kick=(0, 1, 2, 3), snare=[i * 0.5 for i in range(8)], gains={"snare": 0.6})
    s.drums([15], kick=(0, 1, 2, 3))
    for i in range(16):
        s.hit(s.kit.snare, 15, i * 0.25, 0.35 + 0.04 * i)
    s.play("fx", riser(4 * b, rng), 15, 0, 0.0, 0.6)
    for bar in range(16, 32):
        if bar % 4 == 0:
            s.hit(s.kit.crash, bar, 0, 0.85, -0.3 if bar % 8 == 0 else 0.3)
        s.drums([bar], kick=(0, 1.5, 2.5), snare=(1, 3), open_hat=(0.5, 1.5, 2.5, 3.5),
                hat=(0, 1, 2) if bar in (23, 31) else (0, 1, 2, 3))
    s.fill(23)
    s.fill(31, 2.0)

    # Lead.
    def ld(note, beats):
        return lead(note, beats, b, rng)

    riff = [(0, 76, .5), (0.5, 71, .5), (1, 74, .5), (1.5, 76, .5), (2, 79, 1), (3, 78, .5), (3.5, 76, .5),
            (4, 76, .5), (4.5, 72, .5), (5, 74, .5), (5.5, 76, .5), (6, 79, 1), (7, 76, 1),
            (8, 74, .5), (8.5, 71, .5), (9, 74, .5), (9.5, 79, .5), (10, 79, 1), (11, 74, 1),
            (12, 78, .5), (12.5, 76, .5), (13, 74, .5), (13.5, 69, .5), (14, 74, 1), (15, 78, 1)]
    s.melody("lead", riff, 0, ld, 0.1)
    rising = [60, 64, 67, 64, 60, 64, 67, 69, 62, 66, 69, 66, 62, 66, 69, 71, 64, 67, 71, 67, 64, 67, 71, 74]
    s.melody("lead", [(i * 0.5, n, 0.5) for i, n in enumerate(rising)] + [(12, 76, 4)], 12, ld, 0.1, 0.85)
    hook = [(0, 71, 1.5), (1.5, 69, .5), (2, 67, 1), (3, 69, 1), (4, 71, 1.5), (5.5, 74, .5), (6, 76, 2),
            (8, 76, 1), (9, 74, 1), (10, 72, 1), (11, 71, 1), (12, 72, 1.5), (13.5, 71, .5), (14, 67, 2),
            (16, 74, 1), (17, 71, 1), (18, 67, 1), (19, 71, 1), (20, 74, 1.5), (21.5, 76, .5), (22, 74, 2),
            (24, 78, 1), (25, 76, 1), (26, 74, 1), (27, 69, 1), (28, 71, 3)]
    hook_end = hook[:-5] + [(24, 78, 1), (25, 79, 1), (26, 81, 1), (27, 78, 1), (28, 76, 4)]
    s.melody("lead", hook, 16, ld, 0.1)
    s.melody("lead", hook_end, 24, ld, 0.1)
    return s.render(
        levels={"drums": 0.9, "bass": 0.7, "guitar": 0.75, "lead": 0.75, "pluck": 0.55, "pad": 0.45, "fx": 0.5},
        sends={"drums": 0.06, "guitar": 0.05, "lead": 0.25, "pluck": 0.3, "pad": 0.4, "fx": 0.3})


def lobby_theme():
    """"Warm-Up Lap": bright electronic groove, 124 BPM, A major (IV-I-V-vi). Four-on-the-floor,
    off-beat bass and hats, a pluck arpeggio and a pad ducking under the kick, a light lead hook."""
    s = Song("lobby_theme", 124, 24, seed=244)
    b = s.beat
    rng = s.rng
    chords = {
        "D": (38, [54, 57, 62, 66], [62, 66, 69, 74]),
        "A": (33, [57, 61, 64, 69], [64, 69, 73, 76]),
        "E": (40, [56, 59, 64, 68], [64, 68, 71, 76]),
        "F#m": (42, [57, 61, 66, 69], [66, 69, 73, 78]),
    }
    prog = ["D", "D", "A", "A", "E", "E", "F#m", "F#m"]
    for bar in range(24):
        bass_note, pad_notes, arp = chords[prog[bar % 8]]
        if bar % 2 == 0:
            s.play("pad", pad(pad_notes, 8, b, rng, 2200), bar, 0)
        for i in range(16):
            step = [0, 2, 1, 3, 2, 1, 3, 2][i % 8] if bar >= 4 else [0, 1, 2, 3][i % 4]
            s.play("pluck", pluck(arp[step] + (12 if bar >= 12 and i % 8 == 6 else 0), 0.25, b, rng, 0.18),
                   bar, i * 0.25, 0.4 if i % 2 else -0.4, 0.7)
        if bar >= 2:
            for i in range(4):
                s.play("bass", bass(bass_note + (12 if i == 3 else 0), 0.5, b, cutoff=900.0, pluck_sec=0.08), bar, i + 0.5)
    s.drums(range(2, 4), kick=(0, 1, 2, 3))
    s.hit(s.kit.crash, 4, 0, 0.6)
    s.drums(range(4, 24), kick=(0, 1, 2, 3), clap=(1, 3), open_hat=(0.5, 1.5, 2.5, 3.5))
    s.drums(range(8, 24), hat=[i * 0.25 for i in range(16)], gains={"hat": 0.25})
    s.hit(s.kit.crash, 12, 0, 0.7)
    s.play("fx", riser(2 * 4 * b, rng), 10, 0, 0.0, 0.4)

    def ld(note, beats):
        return lead(note, beats, b, rng, cutoff=3200.0, square_mix=0.55, drive_amount=1.2)

    hook = [(0, 78, 1), (1, 76, .5), (1.5, 74, .5), (2, 76, 1), (3, 69, 1), (4, 78, 1), (5, 81, 1), (6, 76, 2),
            (8, 76, 1), (9, 73, .5), (9.5, 69, .5), (10, 73, 1), (11, 76, 1), (12, 81, 1.5), (13.5, 80, .5), (14, 76, 2),
            (16, 71, 1), (17, 76, 1), (18, 80, 1), (19, 76, 1), (20, 78, 1), (21, 76, 1), (22, 71, 2),
            (24, 73, 1), (25, 78, 1), (26, 81, 1), (27, 78, 1), (28, 80, 2), (30, 76, 2)]
    hook_end = hook[:-2] + [(28, 80, 1), (29, 81, 3)]
    s.melody("lead", hook, 12, ld, -0.1)
    s.melody("lead", hook_end, 20, ld, -0.1)
    return s.render(
        levels={"drums": 0.9, "bass": 0.6, "pluck": 0.7, "pad": 0.55, "lead": 0.7, "fx": 0.5},
        sends={"drums": 0.05, "pluck": 0.35, "pad": 0.45, "lead": 0.3, "fx": 0.3},
        ducked=("pad", "bass", "pluck"), duck_depth=0.45)


def combat_a():
    """"Splat Rush": fast rock, 172 BPM, D minor (i-VI-VII-V). A unison riff, galloping verse with a
    lead line, a chorus hook with double-kick drive, the riff again as a turnaround."""
    s = Song("combat_a", 172, 40, seed=344)
    b = s.beat
    rng = s.rng
    chords = {
        "Dm": (38, [50, 53, 57, 62], [62, 65, 69, 74]),
        "Bb": (46, [50, 53, 58, 62], [58, 62, 65, 70]),
        "C": (48, [52, 55, 60, 64], [60, 64, 67, 72]),
        "A": (45, [49, 52, 57, 61], [57, 61, 64, 69]),
    }
    prog = ["Dm", "Dm", "Bb", "Bb", "C", "C", "A", "A"]
    riff_bar = [38, 38, 41, 38, 43, 38, 44, 45]
    riff_last = [38, 38, 41, 38, 48, 47, 46, 45]

    def riff(bar, last):
        for i, note in enumerate(riff_last if last else riff_bar):
            for pan in (-0.75, 0.75):
                s.play("guitar", guitar(note, 0.45, b, rng, palm=(note == 38), fifth=False), bar, i * 0.5, pan)
            s.play("bass", bass(note, 0.45, b), bar, i * 0.5)

    for bar in list(range(0, 4)) + list(range(36, 40)):
        riff(bar, bar % 4 == 3)
    for bar in range(4, 36):
        root, pad_notes, arp = chords[prog[(bar - 4) % 8]]
        if bar < 20:
            for beat in range(4):
                for offset, length in ((0, 0.5), (0.5, 0.25), (0.75, 0.25)):
                    for pan in (-0.8, 0.8):
                        s.play("guitar", guitar(root, length, b, rng, palm=True), bar, beat + offset, pan)
            for i in range(8):
                s.play("bass", bass(root, 0.5, b), bar, i * 0.5)
        else:
            for beat, length, palm in ((0, 1, False), (1, 0.5, True), (1.5, 0.5, True), (2, 1, False), (3, 0.5, True), (3.5, 0.5, False)):
                for pan in (-0.8, 0.8):
                    s.play("guitar", guitar(root, length, b, rng, palm), bar, beat, pan)
            for i in range(8):
                s.play("bass", bass(root + (12 if i % 4 == 3 else 0), 0.5, b), bar, i * 0.5)
            if bar % 2 == 0:
                s.play("pad", pad(pad_notes, 8, b, rng, 2000), bar, 0)

    s.hit(s.kit.crash, 0, 0, 0.9)
    s.drums(range(0, 4), kick=(0, 0.5, 2, 2.5), snare=(1, 3), hat=[i * 0.5 for i in range(8)])
    s.fill(3, 2.0)
    s.hit(s.kit.crash, 4, 0, 0.9)
    s.drums(range(4, 20), kick=(0, 0.5, 2, 2.5), snare=(1, 3), hat=[i * 0.5 for i in range(8)])
    s.fill(11)
    s.fill(19, 2.5)
    for bar in range(20, 36):
        if bar % 4 == 0:
            s.hit(s.kit.crash, bar, 0, 0.85, -0.3 if bar % 8 == 0 else 0.3)
        s.drums([bar], kick=(0, 0.5, 1.5, 2, 2.5, 3.5), snare=(1, 3), open_hat=(0, 1, 2, 3), gains={"open_hat": 0.35})
    s.fill(27)
    s.fill(35, 2.0)
    s.hit(s.kit.crash, 36, 0, 0.9)
    s.drums(range(36, 40), kick=(0, 0.5, 2, 2.5), snare=(1, 3), hat=[i * 0.5 for i in range(8)])
    s.fill(39, 2.0)

    def ld(note, beats):
        return lead(note, beats, b, rng, cutoff=6000.0, square_mix=0.3, drive_amount=2.0)

    line = [(0, 74, .5), (0.5, 77, .5), (1, 81, 1), (2, 79, .5), (2.5, 77, .5), (3, 76, .5), (3.5, 77, .5), (4, 74, 2), (6, 69, 2),
            (8, 70, .5), (8.5, 74, .5), (9, 77, 1), (10, 74, 1), (11, 70, 1), (12, 72, 2), (14, 74, 2),
            (16, 72, .5), (16.5, 76, .5), (17, 79, 1), (18, 76, 1), (19, 72, 1), (20, 74, 2), (22, 76, 2),
            (24, 73, 1), (25, 76, 1), (26, 79, 1), (27, 76, 1), (28, 73, 2), (30, 69, 2)]
    s.melody("lead", line, 12, ld, 0.1, 0.8)
    hook = [(0, 69, .5), (0.5, 74, .5), (1, 77, .5), (1.5, 81, .5), (2, 79, 1), (3, 77, 1), (4, 76, .5), (4.5, 77, .5), (5, 76, .5), (5.5, 74, .5), (6, 69, 2),
            (8, 70, .5), (8.5, 74, .5), (9, 77, .5), (9.5, 82, .5), (10, 81, 1), (11, 79, 1), (12, 77, 1), (13, 79, .5), (13.5, 81, .5), (14, 77, 2),
            (16, 79, .5), (16.5, 76, .5), (17, 72, .5), (17.5, 76, .5), (18, 79, 1), (19, 84, 1), (20, 82, 1), (21, 81, 1), (22, 79, 2),
            (24, 81, 1), (25, 79, .5), (25.5, 77, .5), (26, 76, 1), (27, 73, 1), (28, 76, 1), (29, 79, 1), (30, 81, 2)]
    hook_end = hook[:-3] + [(28, 81, 1), (29, 85, 1), (30, 86, 2)]
    s.melody("lead", hook, 20, ld, 0.1)
    s.melody("lead", hook_end, 28, ld, 0.1)
    return s.render(
        levels={"drums": 0.95, "bass": 0.6, "guitar": 0.75, "lead": 0.8, "pad": 0.4},
        sends={"drums": 0.05, "guitar": 0.04, "lead": 0.22, "pad": 0.4})


def combat_b():
    """"Z Burst": electro-rock, 160 BPM, G minor (i-VI-VII-V). A wobbling synth-bass intro, a
    half-time verse with off-beat guitar stabs, a straight chorus with the hook twice."""
    s = Song("combat_b", 160, 36, seed=444)
    b = s.beat
    rng = s.rng
    chords = {
        "Gm": (43, [55, 58, 62, 67], [67, 70, 74, 79]),
        "Eb": (39, [55, 58, 63, 67], [63, 67, 70, 75]),
        "F": (41, [53, 57, 60, 65], [65, 69, 72, 77]),
        "D": (38, [54, 57, 62, 66], [62, 66, 69, 74]),
    }
    prog = ["Gm", "Gm", "Eb", "Eb", "F", "F", "D", "D"]
    for bar in range(4):
        s.play("bass", wobble_bass(43, 4, b, 0.5 if bar < 2 else 0.25), bar, 0)
    s.play("fx", riser(4 * 4 * b, rng), 0, 0, 0.0, 0.5)
    for bar in range(4, 36):
        root, pad_notes, arp = chords[prog[(bar - 4) % 8]]
        if bar < 20:
            s.play("bass", wobble_bass(root, 4, b, 0.5), bar, 0)
            for beat in (0.5, 1.5, 2.5, 3.5):
                for pan in (-0.8, 0.8):
                    s.play("guitar", guitar(root, 0.3, b, rng), bar, beat, pan, 0.9)
            for i in range(8):
                s.play("pluck", pluck(arp[[0, 1, 2, 3, 2, 1, 0, 1][i]], 0.5, b, rng, 0.2), bar, i * 0.5, 0.35 if i % 2 else -0.35, 0.6)
        else:
            for beat, length, palm in ((0, 1.5, False), (1.5, 0.5, True), (2, 0.5, True), (2.5, 0.5, True), (3, 1, False)):
                for pan in (-0.8, 0.8):
                    s.play("guitar", guitar(root, length, b, rng, palm), bar, beat, pan)
            s.play("bass", wobble_bass(root, 4, b, 0.25), bar, 0)
            if bar % 2 == 0:
                s.play("pad", pad(pad_notes, 8, b, rng, 2200), bar, 0)

    s.drums(range(0, 4), kick=(0, 1, 2, 3), hat=[i * 0.5 for i in range(8)], gains={"kick": 0.85})
    s.drums([3], snare=[2 + i * 0.25 for i in range(8)], gains={"snare": 0.5})
    s.hit(s.kit.crash, 4, 0, 0.9)
    s.drums(range(4, 20), kick=(0, 2.5), snare=(2,), hat=[i * 0.5 for i in range(8)], open_hat=(3.5,))
    s.fill(11, 3.0)
    s.fill(19, 2.0)
    for bar in range(20, 36):
        if bar % 4 == 0:
            s.hit(s.kit.crash, bar, 0, 0.85, -0.3 if bar % 8 == 0 else 0.3)
        s.drums([bar], kick=(0, 1, 2, 3), snare=(1, 3), clap=(1, 3), open_hat=(0.5, 1.5, 2.5, 3.5), gains={"clap": 0.4})
    s.fill(27, 3.0)
    s.fill(35, 2.0)

    def ld(note, beats):
        return lead(note, beats, b, rng, cutoff=5600.0, square_mix=0.45, drive_amount=1.8)

    hook = [(0, 74, 1), (1, 70, .5), (1.5, 72, .5), (2, 74, 1), (3, 79, 1), (4, 77, .5), (4.5, 79, .5), (5, 77, .5), (5.5, 74, .5), (6, 70, 2),
            (8, 75, 1), (9, 79, 1), (10, 82, 1), (11, 79, 1), (12, 77, 1), (13, 75, .5), (13.5, 74, .5), (14, 72, 2),
            (16, 72, 1), (17, 77, 1), (18, 81, 1), (19, 77, 1), (20, 79, 1), (21, 77, .5), (21.5, 75, .5), (22, 74, 2),
            (24, 78, 1), (25, 81, 1), (26, 86, 1), (27, 84, 1), (28, 82, 1), (29, 81, 1), (30, 78, 2)]
    hook_end = hook[:-3] + [(28, 81, 1), (29, 78, 1), (30, 79, 2)]
    s.melody("lead", hook, 20, ld, -0.1)
    s.melody("lead", hook_end, 28, ld, -0.1)
    return s.render(
        levels={"drums": 0.95, "bass": 0.55, "guitar": 0.7, "lead": 0.8, "pluck": 0.6, "pad": 0.4, "fx": 0.5},
        sends={"drums": 0.05, "guitar": 0.04, "lead": 0.22, "pluck": 0.3, "pad": 0.4, "fx": 0.3},
        ducked=("bass",), duck_depth=0.35)


def cinematic():
    """"Showdown Horizon" (PBZ-145): the round's load, map overview and countdown. 140 BPM, D minor
    (i-VI-iv-V). Taiko and a low string ostinato, a heroic brass call, then the full band climbing
    to a held high A over a snare roll and a riser that hands over to the next loop or to combat."""
    s = Song("cinematic", 140, 16, seed=545)
    b = s.beat
    rng = s.rng
    chords = {  # bass, guitar, ostinato, pad
        "Dm": (38, 50, 50, [50, 53, 57, 62]),
        "Bb": (34, 46, 46, [46, 50, 53, 58]),
        "Gm": (43, 43, 55, [50, 55, 58, 62]),
        "A": (45, 45, 57, [49, 52, 57, 61]),
        "C": (36, 48, 48, [48, 52, 55, 60]),
    }
    prog = ["Dm", "Dm", "Bb", "Bb", "Gm", "Gm", "A", "A", "Dm", "Bb", "Gm", "A", "Bb", "C", "A", "A"]
    big = taiko(np.random.default_rng(546)) * 0.55
    low = highpass(taiko(np.random.default_rng(547), 62.0, 0.8), 45) * 0.55
    for bar in range(16):
        bass_note, gtr_root, ost, pad_notes = chords[prog[bar]]
        if bar < 8:
            for i, rel in enumerate((0, 0, 12, 0, 0, 12, 7, 12)):
                s.play("strings", ensemble([ost + rel], 0.5, b, rng, 0.005, 0.05, 3600.0, True), bar, i * 0.5, -0.3 if i % 2 else 0.3)
            s.play("bass", bass(bass_note, 4, b, drive_amount=1.8, cutoff=380.0, pluck_sec=0.3), bar, 0)
        else:
            for i in range(16):
                rel = (0, 0, 12, 0, 7, 0, 12, 0)[i % 8]
                s.play("strings", ensemble([ost + rel], 0.25, b, rng, 0.004, 0.04, 3800.0, True), bar, i * 0.25, -0.3 if i % 2 else 0.3)
            for i in range(8):
                s.play("bass", bass(bass_note, 0.5, b), bar, i * 0.5)
            if bar < 14:
                for pan in (-0.8, 0.8):
                    s.play("guitar", guitar(gtr_root, 4, b, rng), bar, 0, pan, 0.8)
            else:
                for i in range(8 if bar == 14 else 4):
                    for pan in (-0.8, 0.8):
                        s.play("guitar", guitar(gtr_root, 0.5, b, rng, palm=True), bar, i * 0.5, pan, 0.8)
                if bar == 15:
                    for pan in (-0.8, 0.8):
                        s.play("guitar", guitar(gtr_root, 2, b, rng), bar, 2, pan, 0.9)
        s.play("pad", ensemble(pad_notes, 4, b, rng, 0.25, 0.4, 1900.0), bar, 0)

    def br(note, beats):
        return brass(note, beats, b, rng)

    call = [(0, 62, 1.5), (1.5, 65, .5), (2, 67, 2), (4, 70, 1.5), (5.5, 69, .5), (6, 67, 2),
            (8, 69, 3), (11, 64, 1), (12, 61, 4)]
    anthem = [(0, 74, 2), (2, 72, 1), (3, 69, 1), (4, 70, 2), (6, 74, 1), (7, 77, 1), (8, 79, 3), (11, 77, 1),
              (12, 76, 2), (14, 73, 2), (16, 74, 2), (18, 77, 2), (20, 79, 2), (22, 76, 2), (24, 81, 8)]
    s.melody("brass", call, 4, br, 0.15)
    s.melody("brass", [(o, n - 12, l) for o, n, l in call], 4, br, -0.15, 0.6)
    s.melody("brass", anthem, 8, br, 0.15)
    s.melody("brass", [(o, n - 12, l) for o, n, l in anthem], 8, br, -0.15, 0.6)

    s.hit(s.kit.crash, 0, 0, 0.8)
    for bar in range(0, 4):
        s.hit(low, bar, 0, 1.0)
        s.hit(big, bar, 1.5, 0.7, -0.2)
        s.hit(big, bar, 3, 0.8, 0.2)
    s.fill(3, 3.0)
    for bar in range(4, 8):
        for beat, sound, gain in ((0, low, 1.0), (0.75, big, 0.6), (1.5, big, 0.7), (2.5, low, 0.9), (3, big, 0.75), (3.5, big, 0.8)):
            s.hit(sound, bar, beat, gain, 0.2 if beat % 1.0 else -0.2)
        s.hit(s.kit.clap, bar, 2, 0.4)
        s.drums([bar], hat=(0.5, 1.5, 2.5, 3.5), gains={"hat": 0.35})
    s.fill(7, 2.0)
    s.hit(s.kit.crash, 8, 0, 0.9)
    s.hit(s.kit.crash, 12, 0, 0.8, 0.3)
    s.drums(range(8, 14), kick=(0, 1.5), snare=(2,), hat=[i * 0.5 for i in range(8)])
    for bar in range(8, 14):
        s.hit(low, bar, 0, 0.8)
    s.drums([14], kick=(0, 1, 2, 3), snare=[i * 0.25 for i in range(16)], gains={"snare": 0.45})
    s.drums([15], kick=(0, 2))
    for i in range(16):
        s.hit(s.kit.snare, 15, i * 0.25, 0.4 + 0.035 * i)
    s.hit(low, 15, 0, 1.0)
    s.hit(low, 15, 2, 1.0)
    s.play("fx", riser(8 * b, rng), 14, 0, 0.0, 0.6)
    return s.render(
        levels={"drums": 0.85, "bass": 0.45, "strings": 1.3, "pad": 0.9, "brass": 0.8, "guitar": 0.6, "fx": 0.5},
        sends={"drums": 0.1, "strings": 0.25, "pad": 0.45, "brass": 0.3, "guitar": 0.04, "fx": 0.3})


def shop_theme():
    """"Upgrade Bounce" (PBZ-145): between-round shopping, 112 BPM with swung sixteenths, F major
    (Imaj7-vi7-ii7-V7, a IVmaj7-iii7 bridge). Electric-piano stabs, a busy funk bass, a bouncy
    square lead and coin-like sparkles in the bridge: relaxed but awake for up to 90 s of browsing."""
    s = Song("shop_theme", 112, 24, seed=645)
    b = s.beat
    rng = s.rng

    def sw(beat):
        return beat + (0.06 if round(beat * 4) % 2 == 1 else 0.0)

    chords = {
        "F": (41, [57, 60, 64, 67]),
        "Dm": (38, [57, 60, 62, 65]),
        "Gm": (43, [58, 62, 65, 69]),
        "C": (36, [58, 60, 64, 67]),
        "Csus": (36, [58, 60, 65, 67]),
        "Bb": (34, [57, 62, 65, 70]),
        "Am": (45, [55, 60, 64, 69]),
    }
    bridge = ["Bb", "Am", "Gm", "Csus", "Bb", "Am", "Gm", "C"]
    for bar in range(24):
        name = bridge[bar - 12] if 12 <= bar < 20 else ["F", "Dm", "Gm", "C"][bar % 4]
        root, keys = chords[name]
        for beat, length, gain in ((0, 0.5, 1.0), (1.5, 0.5, 0.8), (2.75, 0.25, 0.7), (3.5, 0.5, 0.75)):
            s.play("keys", epiano(keys, length, b, rng), bar, sw(beat), -0.15, gain)
        for beat, rel, length in ((0, 0, .5), (0.75, 0, .25), (1.5, 12, .25), (2, 7, .5), (2.75, 7, .25), (3, 12, .25), (3.5, 9, .25)):
            s.play("bass", bass(root + rel, length, b, drive_amount=1.8, cutoff=1000.0, pluck_sec=0.06), bar, sw(beat))
        if 12 <= bar < 20:
            for i in range(8):
                s.play("pluck", pluck(keys[(0, 1, 2, 3, 2, 3, 1, 2)[i]] + 12, 0.5, b, rng, 0.12), bar, sw(i * 0.5), 0.45 if i % 2 else -0.45, 0.6)

    s.drums(range(0, 4), kick=(0, 2.5), clap=(1, 3), hat=[i * 0.5 for i in range(8)], gains={"clap": 0.35, "hat": 0.4})
    sixteenths = [sw(i * 0.25) for i in range(16)]
    s.drums(list(range(4, 12)) + list(range(20, 24)), kick=(0, 0.75, 2.5), snare=(1, 3), hat=sixteenths, open_hat=(3.5,), gains={"hat": 0.35})
    s.drums(range(12, 20), kick=(0, 1.75, 2.5), snare=(1, 3), clap=(1, 3), hat=sixteenths, open_hat=(1.5, 3.5), gains={"hat": 0.35, "clap": 0.4})
    for bar in (11, 19, 23):
        for i in range(4):
            s.hit(s.kit.snare, bar, 3 + i * 0.25, 0.3 + 0.1 * i)
    s.hit(s.kit.crash, 4, 0, 0.5)
    s.hit(s.kit.crash, 12, 0, 0.5, 0.3)

    def ld(note, beats):
        return lead(note, beats, b, rng, cutoff=3000.0, square_mix=0.7, drive_amount=1.3)

    first = [(0, 72, .5), (0.5, 74, .5), (1, 77, .75), (1.75, 76, .25), (2, 77, 1), (3.5, 72, .5),
             (4, 74, .5), (4.5, 72, .5), (5, 69, 1), (6, 72, 1.5),
             (8, 70, .5), (8.5, 72, .5), (9, 74, .75), (9.75, 77, .25), (10, 74, 1), (11, 70, 1)]
    phrase1 = first + [(12, 72, .5), (12.5, 76, .5), (13, 79, 1), (14, 76, 1), (15, 72, 1)]
    phrase2 = first + [(12, 76, .5), (12.5, 79, .5), (13, 81, 1.5), (14.5, 79, .5), (15, 77, 1)]
    answer = [(0, 81, 2), (2, 77, 2), (4, 79, 2), (6, 76, 2), (8, 77, 1), (9, 74, 1), (10, 70, 2)]
    answer1 = answer + [(12, 72, 1), (13, 76, 1), (14, 79, 2)]
    answer2 = answer + [(12, 76, 1), (13, 79, .5), (13.5, 81, .5), (14, 82, 2)]
    for bar, phrase in ((4, phrase1), (8, phrase2), (12, answer1), (16, answer2), (20, phrase2)):
        s.melody("lead", [(sw(o), n, l) for o, n, l in phrase], bar, ld, 0.15)
    return s.render(
        levels={"drums": 0.85, "bass": 0.65, "keys": 2.0, "lead": 0.5, "pluck": 1.2},
        sends={"drums": 0.05, "keys": 0.25, "lead": 0.25, "pluck": 0.4})


VICTORY_CHORDS = {  # guitar root, bass, pad (C major)
    "C": (48, 36, [55, 60, 64, 67]),
    "F": (41, 29, [53, 57, 60, 64]),
    "G": (43, 31, [55, 59, 62, 67]),
    "Em": (40, 28, [52, 55, 59, 64]),
    "Am": (45, 33, [57, 60, 64, 69]),
}
VICTORY_FANFARE = [(0, 72, .75), (0.75, 74, .25), (1, 76, 1), (2, 79, 2), (4, 77, .75), (4.75, 76, .25), (5, 74, 1),
                   (6, 81, 2), (8, 79, 1), (9, 83, 1), (10, 86, 2), (12, 84, 2), (14, 83, 2)]
VICTORY_HOOK = [(0, 76, 1), (1, 77, .5), (1.5, 79, 1.5), (3, 81, 1), (4, 79, 1.5), (5.5, 77, .5), (6, 76, 1), (7, 74, 1),
                (8, 76, 1), (9, 79, 1), (10, 83, 1), (11, 81, .5), (11.5, 79, .5), (12, 81, 3), (15, 76, 1),
                (16, 77, 1), (17, 81, 1), (18, 84, 1.5), (19.5, 83, .5), (20, 83, 1), (21, 81, 1), (22, 79, 2),
                (24, 84, 3), (27, 79, 1), (28, 76, 1), (29, 79, 1), (30, 84, 2)]


def victory():
    """"Champion Splash" (PBZ-145): the final results of a cycle. Triumphant anime rock, 138 BPM,
    C major: a fanfare (I-IV-V), then the hook over IV-V-iii-vi twice (the second time with a
    harmony a third below), and a tag that lands on a held high C before the fanfare returns."""
    s = Song("victory", 138, 24, seed=745)
    b = s.beat
    rng = s.rng
    prog = ["C", "F", "G", "G"] + ["F", "G", "Em", "Am", "F", "G", "C", "C"] * 2 + ["F", "G", "C", "C"]
    for bar in range(24):
        gtr_root, bass_note, pad_notes = VICTORY_CHORDS[prog[bar]]
        if bar < 4:
            for pan in (-0.8, 0.8):
                s.play("guitar", guitar(gtr_root, 2, b, rng), bar, 0, pan)
                for beat in (2.5, 3, 3.5):
                    s.play("guitar", guitar(gtr_root, 0.5, b, rng, palm=True), bar, beat, pan, 0.8)
            s.play("bass", bass(bass_note, 2, b), bar, 0)
            for beat in (2.5, 3, 3.5):
                s.play("bass", bass(bass_note, 0.5, b), bar, beat)
        else:
            for i in range(8):
                palm = bar < 12 and i % 4 != 0
                for pan in (-0.8, 0.8):
                    s.play("guitar", guitar(gtr_root, 0.5 if palm else 1.0, b, rng, palm), bar, i * 0.5, pan, 0.85)
                s.play("bass", bass(bass_note + (12 if i == 7 else 0), 0.5, b), bar, i * 0.5)
            if bar < 12:
                for i in range(8):
                    s.play("pluck", pluck(pad_notes[(0, 1, 2, 3, 2, 1, 2, 3)[i]] + 12, 0.5, b, rng), bar, i * 0.5, 0.35 if i % 2 else -0.35, 0.7)
        s.play("pad", pad(pad_notes, 4, b, rng, 2000.0), bar, 0)

    for bar in range(3):
        s.hit(s.kit.crash, bar, 0, 0.85, (-0.3, 0.3, 0.0)[bar])
    s.drums(range(0, 3), kick=(0, 2.5, 3), snare=(1, 3.5), hat=(1.5, 2))
    s.drums([3], kick=(0,))
    for i in range(12):
        s.hit(s.kit.snare, 3, 1 + i * 0.25, 0.35 + 0.05 * i)
    for bar in range(4, 20):
        if bar % 4 == 0:
            s.hit(s.kit.crash, bar, 0, 0.85, -0.3 if bar % 8 == 0 else 0.3)
        s.drums([bar], kick=(0, 1.5, 2.5), snare=(1, 3), hat=[i * 0.5 for i in range(8)] if bar < 12 else (),
                open_hat=(0.5, 1.5, 2.5, 3.5) if bar >= 12 else ())
    s.fill(11, 3.0)
    s.fill(19, 2.0)
    s.hit(s.kit.crash, 20, 0, 0.9)
    s.drums(range(20, 23), kick=(0, 2), snare=(1, 3), open_hat=(0.5, 1.5, 2.5, 3.5))
    s.hit(s.kit.crash, 22, 0, 0.7, 0.3)
    s.drums([23], kick=(0,))
    s.fill(23, 1.0)

    def ld(note, beats):
        return lead(note, beats, b, rng, cutoff=5600.0, square_mix=0.3, drive_amount=1.7)

    def br(note, beats):
        return brass(note, beats, b, rng, 3200.0)

    s.melody("brass", VICTORY_FANFARE, 0, br, 0.15)
    s.melody("brass", [(o, n - 12, l) for o, n, l in VICTORY_FANFARE], 0, br, -0.15, 0.6)
    s.melody("lead", VICTORY_HOOK, 4, ld, 0.1)
    s.melody("lead", VICTORY_HOOK, 12, ld, 0.1)
    s.melody("lead", [(o, diatonic(n, -2, 60), l) for o, n, l in VICTORY_HOOK], 12, ld, -0.3, 0.6)
    s.melody("lead", [(0, 81, 2), (2, 79, 2), (4, 83, 2), (6, 86, 2), (8, 84, 8)], 20, ld, 0.1)
    s.melody("brass", [(8, 72, 8), (8, 76, 8)], 20, br, -0.2, 0.5)
    return s.render(
        levels={"drums": 0.9, "bass": 0.65, "guitar": 0.7, "lead": 0.75, "brass": 0.7, "pluck": 0.8, "pad": 0.5},
        sends={"drums": 0.06, "guitar": 0.05, "lead": 0.25, "brass": 0.3, "pluck": 0.3, "pad": 0.4})


def round_results():
    """"Score Check" (PBZ-145): the round results, a short variation of "Champion Splash" in the
    same key. 138 BPM, C major: the fanfare on a lighter band, then the hook's cadence (IV-V-I)."""
    s = Song("round_results", 138, 8, seed=845)
    b = s.beat
    rng = s.rng
    prog = ["C", "F", "G", "G", "F", "G", "C", "C"]
    for bar in range(8):
        gtr_root, bass_note, pad_notes = VICTORY_CHORDS[prog[bar]]
        for i in range(8):
            for pan in (-0.8, 0.8):
                s.play("guitar", guitar(gtr_root, 0.5, b, rng, palm=True), bar, i * 0.5, pan, 0.6 if bar < 4 else 0.8)
            s.play("bass", bass(bass_note, 0.5, b), bar, i * 0.5)
            s.play("pluck", pluck(pad_notes[(0, 1, 2, 3, 2, 1, 2, 3)[i]] + 12, 0.5, b, rng), bar, i * 0.5, 0.35 if i % 2 else -0.35, 0.7)
        s.play("pad", pad(pad_notes, 4, b, rng, 2000.0), bar, 0)
    s.hit(s.kit.crash, 0, 0, 0.7)
    s.drums(range(0, 4), kick=(0, 2), clap=(1, 3), hat=[i * 0.5 for i in range(8)], gains={"clap": 0.5})
    s.hit(s.kit.crash, 4, 0, 0.8)
    s.drums(range(4, 8), kick=(0, 1.5, 2.5), snare=(1, 3), open_hat=(0.5, 1.5, 2.5, 3.5))
    s.fill(7, 2.0)

    def ld(note, beats):
        return lead(note, beats, b, rng, cutoff=4200.0, square_mix=0.45, drive_amount=1.4)

    s.melody("lead", VICTORY_FANFARE, 0, ld, 0.1, 0.9)
    s.melody("lead", [(o - 16, n, l) for o, n, l in VICTORY_HOOK if o >= 16], 4, ld, 0.1)
    return s.render(
        levels={"drums": 0.85, "bass": 0.6, "guitar": 0.6, "lead": 0.75, "pluck": 0.9, "pad": 0.6},
        sends={"drums": 0.06, "guitar": 0.05, "lead": 0.25, "pluck": 0.3, "pad": 0.4})


def endless():
    """"Infinite Splatter" (PBZ-145): endless play. Drum-and-bass electro-rock, 180 BPM, A minor
    (i-VI-VII and iv-V of the harmonic minor). A breakbeat and reese-bass intro, a verse with
    syncopated guitar chugs and an arpeggio, a chorus with the hook twice."""
    s = Song("endless", 180, 40, seed=945)
    b = s.beat
    rng = s.rng
    chords = {  # guitar, bass, pad, arpeggio
        "Am": (45, 33, [57, 60, 64, 69], [69, 72, 76, 81]),
        "F": (41, 29, [53, 57, 60, 65], [65, 69, 72, 77]),
        "G": (43, 31, [55, 59, 62, 67], [67, 71, 74, 79]),
        "Dm": (50, 38, [57, 62, 65, 69], [62, 65, 69, 74]),
        "E": (40, 28, [56, 59, 64, 68], [64, 68, 71, 76]),
    }
    prog = ["Am", "Am", "F", "G", "Am", "Am", "Dm", "E"]
    for bar in range(40):
        gtr_root, bass_note, pad_notes, arp = chords[prog[bar % 8]]
        s.play("bass", reese(bass_note, 2.5, b, rng), bar, 0)
        s.play("bass", reese(bass_note + (12 if bar >= 24 else 0), 1.5, b, rng), bar, 2.5)
        if bar < 8:
            s.play("pad", pad(pad_notes, 4, b, rng, 900.0), bar, 0)
        elif bar < 24:
            for beat, length in ((0, 0.5), (0.75, 0.5), (1.5, 0.5), (3, 0.5)):
                for pan in (-0.8, 0.8):
                    s.play("guitar", guitar(gtr_root, length, b, rng, palm=True), bar, beat, pan, 0.9)
            for i in range(8):
                s.play("pluck", pluck(arp[(0, 1, 2, 3, 2, 1, 2, 3)[i]], 0.5, b, rng, 0.16), bar, i * 0.5, 0.35 if i % 2 else -0.35, 0.6)
        else:
            for beat, length, palm in ((0, 2, False), (2, 0.5, True), (2.5, 0.5, True), (3, 1, False)):
                for pan in (-0.8, 0.8):
                    s.play("guitar", guitar(gtr_root, length, b, rng, palm), bar, beat, pan)
            s.play("pad", pad(pad_notes, 4, b, rng, 2200.0), bar, 0)
    s.play("fx", riser(8 * b, rng), 6, 0, 0.0, 0.5)

    s.drums(range(0, 4), kick=(0,), hat=[i * 0.5 for i in range(8)], gains={"hat": 0.4})
    s.drums(range(4, 24), kick=(0, 2.5), snare=(1, 3), hat=[i * 0.5 for i in range(8)], open_hat=(3.5,))
    for bar in range(4, 24):
        s.hit(s.kit.snare, bar, 3.75, 0.3)
    s.hit(s.kit.crash, 8, 0, 0.8)
    for bar in range(24, 40):
        if bar % 4 == 0:
            s.hit(s.kit.crash, bar, 0, 0.85, -0.3 if bar % 8 == 0 else 0.3)
        s.drums([bar], kick=(0, 0.5, 2.5), snare=(1, 3), hat=[i * 0.5 for i in range(8)], open_hat=(0.5, 1.5, 2.5, 3.5),
                gains={"open_hat": 0.3})
    for bar, start in ((7, 3.0), (15, 3.0), (23, 2.0), (31, 3.0), (39, 2.0)):
        s.fill(bar, start)

    def ld(note, beats):
        return lead(note, beats, b, rng, cutoff=5600.0, square_mix=0.4, drive_amount=1.8)

    verse = [(0, 69, 2), (2, 72, 2), (4, 76, 4), (8, 77, 2), (10, 76, 2), (12, 74, 4),
             (16, 72, 2), (18, 76, 2), (20, 81, 4), (24, 77, 2), (26, 74, 2), (28, 71, 2), (30, 68, 2)]
    hook = [(0, 76, 1), (1, 72, .5), (1.5, 74, .5), (2, 76, 1), (3, 81, 1), (4, 79, 1), (5, 76, 1), (6, 74, 1), (7, 72, 1),
            (8, 72, 1.5), (9.5, 74, .5), (10, 77, 1), (11, 81, 1), (12, 79, 2), (14, 83, 1), (15, 79, 1),
            (16, 81, 1), (17, 84, 1), (18, 83, .5), (18.5, 81, .5), (19, 79, 1), (20, 76, 2), (22, 72, 2),
            (24, 74, 1), (25, 77, 1), (26, 81, 1), (27, 77, 1), (28, 80, 2), (30, 76, 2)]
    hook_end = hook[:-2] + [(28, 80, 1), (29, 83, 1), (30, 88, 2)]
    s.melody("lead", verse, 16, ld, -0.1, 0.8)
    s.melody("lead", hook, 24, ld, -0.1)
    s.melody("lead", hook_end, 32, ld, -0.1)
    return s.render(
        levels={"drums": 0.95, "bass": 0.6, "guitar": 0.65, "lead": 0.8, "pluck": 0.5, "pad": 0.4, "fx": 0.5},
        sends={"drums": 0.05, "guitar": 0.04, "lead": 0.22, "pluck": 0.3, "pad": 0.4, "fx": 0.3},
        ducked=("bass", "pad"), duck_depth=0.35)


TRACKS = {
    "menu_theme": menu_theme,
    "lobby_theme": lobby_theme,
    "combat_a": combat_a,
    "combat_b": combat_b,
    "cinematic": cinematic,
    "shop_theme": shop_theme,
    "round_results": round_results,
    "victory": victory,
    "endless": endless,
}


# --- Output ------------------------------------------------------------------------------------------

def pcm16(stereo):
    return (np.clip(stereo.T, -1.0, 1.0) * 32767.0).round().astype("<i2").tobytes()


def report(track_id, stereo, pcm):
    mono = stereo.mean(axis=0)
    spectrum = np.abs(np.fft.rfft(mono)) ** 2
    freqs = np.fft.rfftfreq(len(mono), 1.0 / SR)
    total = spectrum.sum()
    bands = [(0, 80), (80, 300), (300, 3000), (3000, SR / 2)]
    shares = " ".join("%d-%d Hz %.0f%%" % (lo, hi, 100.0 * spectrum[(freqs >= lo) & (freqs < hi)].sum() / total) for lo, hi in bands)
    rms = 20.0 * np.log10(np.sqrt(np.mean(stereo ** 2)) + 1e-12)
    # The step from the last sample back to the first, against the 99.9th percentile of all steps:
    # a seamless loop's step is an ordinary one (ratio well under 1).
    steps = np.abs(np.diff(stereo, axis=1)).max(axis=0)
    seam = np.max(np.abs(stereo[:, 0] - stereo[:, -1])) / np.percentile(steps, 99.9)
    print("%s: %.1f s, peak %.2f, RMS %.1f dBFS, loop seam %.2f, %s, PCM SHA-256 %s"
          % (track_id, stereo.shape[1] / SR, np.max(np.abs(stereo)), rms, seam, shares, hashlib.sha256(pcm).hexdigest()))


def encode(pcm, path):
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg is None:
        sys.exit("FFmpeg is required (ART_DIRECTION.md §14).")
    command = [ffmpeg, "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(SR), "-ac", "2", "-i", "-",
               "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
               "-c:a", "libvorbis", "-q:a", OGG_QUALITY, path]
    subprocess.run(command, input=pcm, check=True)


def write_wav(pcm, path):
    import wave
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--only", nargs="*", default=None, help="track ids to render")
    parser.add_argument("--wav-dir", default=None, help="also write WAV copies here (review)")
    parser.add_argument("--no-encode", action="store_true", help="render and report only")
    args = parser.parse_args()
    os.makedirs(OUT_DIR, exist_ok=True)
    for track_id, make in TRACKS.items():
        if args.only and track_id not in args.only:
            continue
        stereo = make()
        pcm = pcm16(stereo)
        report(track_id, stereo, pcm)
        if args.wav_dir:
            os.makedirs(args.wav_dir, exist_ok=True)
            write_wav(pcm, os.path.join(args.wav_dir, track_id + ".wav"))
        if not args.no_encode:
            encode(pcm, os.path.join(OUT_DIR, track_id + ".ogg"))


if __name__ == "__main__":
    main()
