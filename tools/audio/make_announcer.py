#!/usr/bin/env python3
"""PBZ-149: Painting Ball Z's announcer lines: a built-in Windows speech voice, stylized.

Each line is spoken offline by the Windows built-in voice "Microsoft David Desktop" through
System.Speech (tools/audio/speak.ps1: SSML with faster, higher, louder prosody), then turned into an
energetic arcade announcer here (numpy, scipy): trimmed, equalized (low cut, chest and presence),
compressed, saturated in parallel, doubled like a stadium PA and given an echo and a generated
reverb; the aura's major calls layer a copy spoken a fifth lower under the voice and ring out
longer. No samples, recordings or third-party material besides the voice itself.

Licence note (ART_DIRECTION.md §15.4, docs/features/presentation.md "Asset provenance"): the
terms for redistributing speech generated with the Windows voices have not been verified; these
lines are for the private playtest builds only and are replaceable through the audio library (the
owner may forbid them or supply recordings).

Usage (Windows, the voice installed):
    python tools/audio/make_announcer.py [--only <id> ...]
Writes assets/audio/announcer/call_<id>.wav (16-bit mono PCM, 44.1 kHz) and prints each line's
length, peak, RMS and the SHA-256 of its PCM; deterministic for the same voice and Windows build.
Then: godot --headless --path . --import, and
godot --headless --path . -s res://tools/build_audio_library.gd -- --provider=none.
    python tools/audio/make_announcer.py --check
writes nothing: the offline Windows speech recognizer must pick each finished line's own phrase
among all calls (tools/audio/check_announcer.ps1), an intelligibility proxy, not a listening test.
"""
import argparse
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_sfx import SR, ROOT, highpass, lowpass, pcm16, samples, write_wav  # noqa: E402

VOICE = "Microsoft David Desktop"
OUT_DIR = os.path.join(ROOT, "assets", "audio", "announcer")
SPEAK = os.path.join(ROOT, "tools", "audio", "speak.ps1")
CHECK = os.path.join(ROOT, "tools", "audio", "check_announcer.ps1")
PEAK = 0.89  # about -1 dBFS
COMPRESSION = (-18.0, 2.5)  # threshold dB, ratio
GRIT = 0.12  # parallel saturation share
DUCK = 0.8  # how far the echo and reverb dip while the voice speaks

# Prosody per style: (rate, pitch); every line is spoken at volume x-loud.
PROSODY = {
    "call": ("+12%", "+14%"),     # combat calls: quick and bright
    "big": ("+4%", "+16%"),       # multi-kills, shutdown: a touch slower, higher
    "aura": ("-6%", "+14%"),      # ordinary aura tiers: drawn out, excited
    "major": ("-12%", "+10%"),    # Super Strong Man and above: slow and huge
    "count": ("+5%", "+6%"),      # countdown: short and on the beat (single words stay clear)
    "phase": ("+2%", "+12%"),     # round calls, results
}
# Echo taps (seconds, level), reverb (seconds, level) and the tail kept after the voice. The echo and
# reverb are ducked under the dry voice (DUCK), so they bloom between words and after the line
# instead of smearing the words (measured with --check: undocked they cost a third of the lines).
SPACE = {
    "call": (((0.085, 0.2), (0.17, 0.09)), (0.55, 0.1), 0.32),
    "big": (((0.11, 0.26), (0.22, 0.14), (0.33, 0.07)), (0.8, 0.13), 0.5),
    "aura": (((0.12, 0.26), (0.24, 0.14), (0.36, 0.07)), (0.9, 0.14), 0.55),
    "major": (((0.14, 0.34), (0.28, 0.22), (0.42, 0.13), (0.56, 0.07)), (1.5, 0.2), 1.0),
    "count": (((0.07, 0.14),), (0.35, 0.08), 0.22),
    "phase": (((0.11, 0.22), (0.22, 0.11)), (0.8, 0.12), 0.45),
}

# id, style, text: an SSML body, or a tuple of words spoken one at a time and joined PART_GAP apart
# (an exclamation mark inside one rendering would add a sentence pause of about 0.7 s).
LINES = [
    # Combat (the shooter's own feedback, local)
    ("headshot", "call", "Headshot!"),
    ("double_headshot", "big", "Double headshot!"),
    ("double_hit", "call", "Double hit!"),
    ("triple_hit", "call", "Triple hit!"),
    ("kill_1", "call", "Splat!"),
    ("kill_2", "call", "Painted!"),
    ("kill_3", "call", "Eliminated!"),
    ("headshot_kill", "big", "Headshot kill!"),
    ("double_kill", "big", "Double kill!"),
    ("triple_kill", "big", "Triple kill!"),
    ("ring_out", "big", "Ring out!"),
    ("shutdown", "big", "Shutdown!"),
    ("revenge", "call", "Revenge!"),
    ("removal", "call", "Removal!"),
    ("double_removal", "big", "Double removal!"),
    ("triple_removal", "big", "Triple removal!"),
    # Aura tiers (ordinary: own only; major: everyone)
    ("impressive", "aura", "Impressive!"),
    ("fantastic", "aura", "Fantastic!"),
    ("majestic", "aura", "Majestic!"),
    ("unstoppable", "aura", "Unstoppable!"),
    ("super_strong_man", "major", ("Super!", "Strong!", "Man!")),
    ("super_strong_man_3", "major", ("Super!", "Strong!", "Man!", "Three!")),
    ("super_god_man", "major", ("Super!", "God!", "Man!")),
    # Match phases (every peer)
    ("count_3", "count", "Three!"),
    ("count_2", "count", "Two!"),
    ("count_1", "count", "One!"),
    ("go", "count", "Go!"),
    ("round_1", "phase", "Round one!"),
    ("round_2", "phase", "Round two!"),
    ("round_3", "phase", "Round three!"),
    ("round_4", "phase", "Round four!"),
    ("round_5", "phase", "Round five!"),
    ("round_6", "phase", "Round six!"),
    ("round_7", "phase", "Round seven!"),
    ("round_8", "phase", "Round eight!"),
    ("round_9", "phase", "Round nine!"),
    ("round_next", "phase", "Next round!"),
    ("final_round", "big", "Final round!"),
    ("endless", "big", "Endless mode!"),
    ("round_over", "phase", "Round over!"),
    ("upgrade_time", "phase", "Upgrade time!"),
    ("victory", "big", "Victory!"),
    ("good_game", "phase", "Good game!"),
]
# Major calls get a second rendering a fifth lower (pitch shift only; SAPI keeps the timing).
LOW_PITCH = "-33%"
PART_GAP = 0.08
MARGIN = (samples(0.03), samples(0.05))  # kept before and after the spoken part
CHECK_RMS_DB = -26.0


def ssml(body, rate, pitch):
    return ('<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="en-US">'
            '<voice name="%s"><prosody rate="%s" pitch="%s" volume="x-loud">%s</prosody></voice></speak>'
            % (VOICE, rate, pitch, body))


def render(lines, work):
    """Speaks every (key, ssml) into work/<key>.wav through speak.ps1; returns key -> samples."""
    listing = os.path.join(work, "lines.json")
    with open(listing, "w", encoding="utf-8") as f:
        json.dump([{"id": key, "ssml": text} for key, text in lines], f)
    subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", SPEAK, "-Lines", listing,
                    "-Out", work], check=True)
    out = {}
    for key, _ in lines:
        with wave.open(os.path.join(work, key + ".wav")) as w:
            assert w.getframerate() == SR and w.getnchannels() == 1 and w.getsampwidth() == 2
            out[key] = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float64) / 32768.0
    return out


def voiced_span(x, threshold=0.003):
    """First and last sample above `threshold` of the peak (the spoken part, -50 dB: a tighter cut
    clipped soft first consonants such as the 'th' of "Three" and the 'h' of "Headshot")."""
    loud = np.nonzero(np.abs(x) > threshold * np.max(np.abs(x)))[0]
    return int(loud[0]), int(loud[-1])


def peaking(x, freq, gain_db, q):
    """RBJ peaking equalizer."""
    a = 10.0 ** (gain_db / 40.0)
    w0 = 2.0 * np.pi * freq / SR
    alpha = np.sin(w0) / (2.0 * q)
    b = np.array([1.0 + alpha * a, -2.0 * np.cos(w0), 1.0 - alpha * a])
    den = np.array([1.0 + alpha / a, -2.0 * np.cos(w0), 1.0 - alpha / a])
    return signal.lfilter(b / den[0], den / den[0], x)


def compress(x, threshold_db=-22.0, ratio=4.0, attack=0.003, release=0.07):
    """Feed-forward compressor on a smoothed level (peak follower), then makeup to the input peak."""
    level = np.abs(x)
    env = np.zeros_like(x)
    a_att = np.exp(-1.0 / (attack * SR))
    a_rel = np.exp(-1.0 / (release * SR))
    e = 0.0
    for i, v in enumerate(level):
        e = a_att * e + (1.0 - a_att) * v if v > e else a_rel * e + (1.0 - a_rel) * v
        env[i] = e
    env_db = 20.0 * np.log10(np.maximum(env, 1e-6))
    over = np.maximum(env_db - threshold_db, 0.0)
    gain = 10.0 ** (-over * (1.0 - 1.0 / ratio) / 20.0)
    y = x * gain
    return y * (np.max(np.abs(x)) / max(np.max(np.abs(y)), 1e-9))


def doubled(x, rng):
    """Two copies with slowly wandering short delays (11 and 17 ms): a thicker PA voice."""
    n = len(x)
    t = np.arange(n) / SR
    out = x.copy()
    for base, depth, rate, level in ((0.011, 0.0006, 0.7, 0.2), (0.017, 0.0008, 1.1, 0.14)):
        phase = rng.random() * 2.0 * np.pi
        delay = (base + depth * np.sin(2.0 * np.pi * rate * t + phase)) * SR
        out += np.interp(np.arange(n) - delay, np.arange(n), x, left=0.0, right=0.0) * level
    return out


def space(x, style, rng):
    """The arena: echo taps and a generated reverb, ducked under the dry voice."""
    taps, (rev_sec, rev_level), _ = SPACE[style]
    wet = np.zeros_like(x)
    for at, level in taps:
        d = samples(at)
        wet[d:] += lowpass(x, 3200.0)[:len(x) - d] * level
    m = samples(rev_sec)
    tail = np.exp(-np.arange(m) / SR / (rev_sec / 6.9))  # -60 dB at rev_sec
    ir = lowpass(rng.standard_normal(m), 4500.0) * tail
    ir /= np.sqrt(np.sum(ir ** 2))
    wet += signal.fftconvolve(highpass(x, 250.0), ir)[:len(x)] * rev_level
    env = signal.lfilter([1.0 - np.exp(-1.0 / (0.03 * SR))], [1.0, -np.exp(-1.0 / (0.03 * SR))], np.abs(x))
    env = np.minimum(env / max(np.max(env), 1e-9) * 3.0, 1.0)  # any speech ducks fully
    return x + wet * (1.0 - DUCK * env)


def joined(raw, line_id, parts, layered):
    """The line's words (and their low layer), each cut to its spoken part, PART_GAP apart."""
    voices, lows = [], []
    gap = np.zeros(samples(PART_GAP))
    for j in range(parts):
        voice = raw["%s__%d" % (line_id, j)]
        low = raw.get("%s__%d_low" % (line_id, j)) if layered else None
        size = min(len(voice), len(low)) if low is not None else len(voice)
        start, end = voiced_span(voice[:size] + (low[:size] if low is not None else 0.0))
        for out, x in ((voices, voice), (lows, low)):
            if x is not None:
                out.extend(([gap] if out else []) + [x[max(0, start - MARGIN[0]):end + MARGIN[1]]])
    return np.concatenate(voices), (np.concatenate(lows) if layered else None)


def stylize(voice, low, style, seed):
    """One announcer line from the raw rendering(s)."""
    rng = np.random.default_rng(seed)
    start, end = voiced_span(voice if low is None else voice + low)
    pre = MARGIN[0]
    _, _, tail_sec = SPACE[style]
    x = voice[max(0, start - pre):end + MARGIN[1]].copy()
    if low is not None:
        x += low[max(0, start - pre):end + MARGIN[1]][:len(x)] * 0.55
    x = np.concatenate([x, np.zeros(samples(tail_sec))])
    x = highpass(x, 110.0, 2)
    x = peaking(x, 200.0, 2.5, 0.8)    # chest
    x = peaking(x, 2900.0, 4.5, 0.9)   # presence: words cut through gunfire and music
    x = peaking(x, 7000.0, 2.0, 0.7)   # air
    x = compress(x, *COMPRESSION)
    drive = 3.0
    x = x * (1.0 - GRIT) + np.tanh(x * drive / np.max(np.abs(x))) * np.max(np.abs(x)) * GRIT  # parallel grit
    x = doubled(x, rng)
    x = space(x, style, rng)
    fade = samples(0.06)
    x[-fade:] *= np.linspace(1.0, 0.0, fade)
    x[:samples(0.003)] *= np.linspace(0.0, 1.0, samples(0.003))
    return x / np.max(np.abs(x)) * PEAK  # the compressor already holds the level: no limiter's distortion


def phrase(body):
    """The words of a line without punctuation ("Super Strong Man Three")."""
    words = " ".join(body) if isinstance(body, tuple) else body
    return " ".join(w.strip("!,.") for w in words.split())


def check(lines):
    with tempfile.TemporaryDirectory(prefix="pbz_announcer_check_") as work:
        listing = os.path.join(work, "check.json")
        items = []
        for line_id, _, body in lines:
            # The recognizer expects a microphone: an utterance between silences at a speech level
            # (it rejects game-loud input outright), so the copy it hears gets 0.5 s of silence on
            # each side and CHECK_RMS_DB, the same for every line.
            with wave.open(os.path.join(OUT_DIR, "call_%s.wav" % line_id)) as w:
                x = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float64) / 32768.0
            x = x * min(10.0 ** (CHECK_RMS_DB / 20.0) / np.sqrt(np.mean(x ** 2)), PEAK / np.max(np.abs(x)))
            silence = np.zeros(samples(0.5))
            padded = os.path.join(work, line_id + ".wav")
            write_wav(pcm16(np.concatenate([silence, x, silence])), padded)
            items.append({"id": line_id, "phrase": phrase(body), "wav": padded})
        with open(listing, "w", encoding="utf-8") as f:
            json.dump(items, f)
        return subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", CHECK, "-Lines",
                               listing]).returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--only", nargs="*", default=None, help="line ids to write (default: all)")
    parser.add_argument("--check", action="store_true", help="recognize the written lines instead of writing them")
    args = parser.parse_args()
    if args.check:
        sys.exit(check([line for line in LINES if not args.only or line[0] in args.only]))
    chosen = [line for line in LINES if not args.only or line[0] in args.only]
    jobs = []
    for line_id, style, body in chosen:
        rate, pitch = PROSODY[style]
        for j, part in enumerate(body if isinstance(body, tuple) else (body,)):
            jobs.append(("%s__%d" % (line_id, j), ssml(part, rate, pitch)))
            if style == "major":
                jobs.append(("%s__%d_low" % (line_id, j), ssml(part, rate, LOW_PITCH)))
    os.makedirs(OUT_DIR, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="pbz_announcer_") as work:
        raw = render(jobs, work)
    for line_id, style, body in chosen:
        voice, low = joined(raw, line_id, len(body) if isinstance(body, tuple) else 1, style == "major")
        mono = stylize(voice, low, style, 1490_000 + [line[0] for line in LINES].index(line_id))
        pcm = pcm16(mono)
        write_wav(pcm, os.path.join(OUT_DIR, "call_%s.wav" % line_id))
        rms = 20.0 * np.log10(np.sqrt(np.mean(mono ** 2)))
        print("announcer/call_%s: %.3f s, peak %.2f, RMS %.1f dBFS, PCM SHA-256 %s" % (
            line_id, len(mono) / SR, np.max(np.abs(mono)), rms, hashlib.sha256(pcm).hexdigest()[:16]))


if __name__ == "__main__":
    main()
