"""Generates the original Archer FM battle music loop (no external samples).

Output: assets/audio/music/battle_loop.wav, 22.05 kHz mono 16-bit, seamless loop.
Run: python3 tools/audio/generate_music.py
"""
import pathlib
import wave

import numpy as np

SR = 22050
BPM = 112
BEAT = 60.0 / BPM
BARS = 8
LENGTH = int(SR * BEAT * 4 * BARS)

A = 440.0


def hz(semitones_from_a4):
    return A * 2 ** (semitones_from_a4 / 12.0)


def env(n, attack=0.01, release=0.25):
    t = np.arange(n) / SR
    a = np.clip(t / attack, 0, 1)
    r = np.clip((n / SR - t) / release, 0, 1)
    return a * r


def tone(freq, dur, kind="saw", vol=0.2, release=0.25):
    n = int(SR * dur)
    t = np.arange(n) / SR
    if kind == "saw":
        w = 2 * (t * freq % 1) - 1
        w = np.convolve(w, np.ones(6) / 6, mode="same")  # soften
    elif kind == "square":
        w = np.sign(np.sin(2 * np.pi * freq * t)) * 0.6
    else:
        w = np.sin(2 * np.pi * freq * t)
    return w * env(n, release=release) * vol


def place(buf, sig, start):
    s = int(start * SR) % LENGTH
    end = s + len(sig)
    if end <= LENGTH:
        buf[s:end] += sig
    else:  # wrap so the loop stays seamless
        cut = LENGTH - s
        buf[s:] += sig[:cut]
        buf[: len(sig) - cut] += sig[cut:]


buf = np.zeros(LENGTH)

# Am - F - C - G progression, two bars each chord over 8 bars.
chords = [(-12, -9, -5), (-16, -12, -9), (-21, -17, -14), (-14, -10, -7)]
for bar in range(BARS):
    root = chords[(bar // 2) % 4]
    for beat in range(4):
        start = (bar * 4 + beat) * BEAT
        for note in root:  # pad
            place(buf, tone(hz(note), BEAT * 0.95, "saw", 0.045, 0.2), start)
        # bass on beats 1 and 3, octave pulse
        bass = hz(root[0] - 12)
        place(buf, tone(bass, BEAT * 0.45, "square", 0.10, 0.1), start)
        place(buf, tone(bass * 2, BEAT * 0.25, "square", 0.04, 0.08), start + BEAT / 2)
        # drums: kick on 1/3, snare-ish noise on 2/4, hats on eighths
        if beat in (0, 2):
            n = int(SR * 0.18)
            t = np.arange(n) / SR
            kick = np.sin(2 * np.pi * (110 * np.exp(-t * 25) + 45) * t) * np.exp(-t * 18)
            place(buf, kick * 0.45, start)
        else:
            n = int(SR * 0.12)
            snare = np.random.default_rng(bar * 4 + beat).uniform(-1, 1, n) * np.exp(-np.arange(n) / SR * 30)
            place(buf, snare * 0.12, start)
        for h in range(2):
            n = int(SR * 0.03)
            hat = np.random.default_rng(1000 + bar * 8 + beat * 2 + h).uniform(-1, 1, n) * np.exp(-np.arange(n) / SR * 120)
            place(buf, hat * 0.05, start + h * BEAT / 2)

# Lead melody (A natural minor), one note per beat with rests.
melody = [0, 3, 7, 5, 3, None, 2, 0, -2, 0, 3, None, 5, 3, 2, -2,
          0, 3, 7, 10, 8, 7, 5, None, 3, 5, 7, 5, 3, 2, 0, None]
for i, step in enumerate(melody):
    if step is None:
        continue
    place(buf, tone(hz(step), BEAT * 0.8, "sine", 0.16, 0.3), i * BEAT)

buf /= max(1e-6, np.max(np.abs(buf))) / 0.85
out = pathlib.Path(__file__).resolve().parents[2] / "assets/audio/music/battle_loop.wav"
with wave.open(str(out), "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes((buf * 32767).astype("<i2").tobytes())
print(out, f"{LENGTH / SR:.1f}s")
