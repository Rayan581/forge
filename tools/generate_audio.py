"""Generates every sound effect and music track used by FORGE (godot_prototype/assets/audio/).

All audio in the game is original and made by this script: no samples, no downloaded packs, no AI
generators. That keeps licensing simple for the FYP (the output is ours, released CC0 alongside the
project) and lets the music be written as stems that stay sample-locked, which the adaptive music
needs (the calm, tension and combat layers of a floor are cross-faded live by AudioManager.gd).

Style brief, taken from the game itself: 16x16 pixel-art crypt (skeletons, pyromancers, priests),
night-blue stone with ember-gold accents, combat-first dungeon crawler. So: dark 16-bit palette
(pulse, triangle, noise and a little FM) with real room reverb, D minor throughout, one leitmotif
shared by the menu, the floors and the boss.

Usage (from the repository root):
    python tools/generate_audio.py            # everything
    python tools/generate_audio.py --only sfx # or: music, ambience
    python tools/generate_audio.py --only sfx --names room_clear portal_open   # just some sounds
Needs numpy and scipy, and ffmpeg on PATH for the .ogg music (SFX are plain .wav).
Deterministic: a fixed seed per sound, so re-running reproduces the same files.
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np
from scipy import signal

SR = 44100
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "godot_prototype" / "assets" / "audio"

# ----------------------------------------------------------------------------------------------
# Small synth toolkit
# ----------------------------------------------------------------------------------------------

def secs(n: float) -> int:
    return int(round(n * SR))


def t_axis(dur: float) -> np.ndarray:
    return np.arange(secs(dur)) / SR


def note_hz(name: str) -> float:
    """'D4' / 'C#3' / 'Bb2' -> Hz (A4 = 440)."""
    names = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
    n = names[name[0]]
    i = 1
    while i < len(name) and name[i] in "#b":
        n += 1 if name[i] == "#" else -1
        i += 1
    octave = int(name[i:])
    midi = 12 * (octave + 1) + n
    return 440.0 * 2 ** ((midi - 69) / 12)


def phase_from(freq) -> np.ndarray:
    """Phase in cycles (0..1) from a constant or per-sample frequency array."""
    f = np.asarray(freq, dtype=np.float64)
    return np.mod(np.cumsum(f / SR), 1.0)


def _blep(t: np.ndarray, dt: np.ndarray) -> np.ndarray:
    out = np.zeros_like(t)
    a = t < dt
    x = t[a] / dt[a]
    out[a] = x + x - x * x - 1.0
    b = t > 1.0 - dt
    x = (t[b] - 1.0) / dt[b]
    out[b] = x * x + x + x + 1.0
    return out


def saw(freq, n: int) -> np.ndarray:
    f = np.broadcast_to(np.asarray(freq, dtype=np.float64), (n,))
    dt = np.clip(f / SR, 1e-6, 0.5)
    t = phase_from(f)
    return 2.0 * t - 1.0 - _blep(t, dt)


def pulse(freq, n: int, duty: float = 0.5) -> np.ndarray:
    """Band-limited pulse (two offset saws). duty 0.125 / 0.25 / 0.5 = the classic console widths."""
    f = np.broadcast_to(np.asarray(freq, dtype=np.float64), (n,))
    dt = np.clip(f / SR, 1e-6, 0.5)
    t1 = phase_from(f)
    t2 = np.mod(t1 + duty, 1.0)
    s1 = 2.0 * t1 - 1.0 - _blep(t1, dt)
    s2 = 2.0 * t2 - 1.0 - _blep(t2, dt)
    return (s1 - s2) * 0.5


def tri(freq, n: int) -> np.ndarray:
    f = np.broadcast_to(np.asarray(freq, dtype=np.float64), (n,))
    t = phase_from(f)
    return 4.0 * np.abs(t - 0.5) - 1.0


def sine(freq, n: int, phase0: float = 0.0) -> np.ndarray:
    f = np.broadcast_to(np.asarray(freq, dtype=np.float64), (n,))
    return np.sin(2 * np.pi * (np.cumsum(f / SR) + phase0))


def noise(n: int, rng: np.random.Generator) -> np.ndarray:
    return rng.uniform(-1.0, 1.0, n)


def crunchy_noise(n: int, rate_hz: float, rng: np.random.Generator) -> np.ndarray:
    """Sample-and-hold noise (the console 'noise channel' grit)."""
    hold = max(1, int(SR / rate_hz))
    vals = rng.uniform(-1.0, 1.0, n // hold + 2)
    return np.repeat(vals, hold)[:n]


def glide(a: float, b: float, n: int, curve: float = 1.0) -> np.ndarray:
    """Exponential-ish glide from a to b over n samples (curve > 1 = fast start)."""
    x = np.linspace(0.0, 1.0, n) ** (1.0 / curve)
    return a * (b / a) ** x if a > 0 and b > 0 else a + (b - a) * x


def env_adsr(n: int, a: float, d: float, s: float, r: float, hold: float | None = None) -> np.ndarray:
    """ADSR over n samples. a/d/r in seconds, s = sustain level; release ends the buffer."""
    e = np.zeros(n)
    na, nd, nr = secs(a), secs(d), secs(r)
    nh = n - na - nd - nr if hold is None else secs(hold)
    nh = max(nh, 0)
    idx = 0
    seg = [np.linspace(0, 1, max(na, 1), endpoint=False), np.linspace(1, s, max(nd, 1), endpoint=False),
           np.full(nh, s), np.linspace(s, 0, max(nr, 1))]
    for part in seg:
        k = min(len(part), n - idx)
        if k <= 0:
            break
        e[idx:idx + k] = part[:k]
        idx += k
    return e


def env_perc(n: int, attack: float, decay: float, curve: float = 4.0) -> np.ndarray:
    """Fast attack, exponential decay (decay = time to ~-60 dB)."""
    t = np.arange(n) / SR
    e = np.exp(-t * (6.9 / max(decay, 1e-4)) * (curve / 4.0))
    na = secs(attack)
    if na > 0:
        e[:na] *= np.linspace(0, 1, na)
    return e


def lp(x: np.ndarray, cutoff: float, order: int = 2) -> np.ndarray:
    sos = signal.butter(order, min(cutoff, SR * 0.45), "low", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def hp(x: np.ndarray, cutoff: float, order: int = 2) -> np.ndarray:
    sos = signal.butter(order, cutoff, "high", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def bp(x: np.ndarray, lo: float, hi: float, order: int = 2) -> np.ndarray:
    sos = signal.butter(order, [lo, min(hi, SR * 0.45)], "band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def sweep_filter(x: np.ndarray, cutoffs: np.ndarray, kind: str = "low", q: float = 0.9,
                 block: int = 128) -> np.ndarray:
    """Time-varying state-variable filter (cutoff per sample). kind: low | band | high."""
    y = np.zeros_like(x)
    low = band = 0.0
    damp = 1.0 / q
    for start in range(0, len(x), block):
        fc = float(cutoffs[min(start, len(cutoffs) - 1)])
        f = 2.0 * np.sin(np.pi * min(fc, SR * 0.2) / SR)
        seg = x[start:start + block]
        out = np.empty_like(seg)
        for i, v in enumerate(seg):
            low += f * band
            high = v - low - damp * band
            band += f * high
            out[i] = low if kind == "low" else band if kind == "band" else high
        y[start:start + block] = out
    return y


def fm(carrier_hz, ratio: float, index, n: int) -> np.ndarray:
    """2-operator FM (bells, gongs, metallic hits)."""
    c = np.broadcast_to(np.asarray(carrier_hz, dtype=np.float64), (n,))
    mod = np.sin(2 * np.pi * np.cumsum(c * ratio / SR)) * np.broadcast_to(np.asarray(index, dtype=np.float64), (n,))
    return np.sin(2 * np.pi * np.cumsum(c / SR) + mod)


def bell(freq: float, dur: float, partials=((1.0, 1.0), (2.0, 0.5), (2.76, 0.35), (5.4, 0.18), (8.93, 0.08)),
         decay_scale: float = 1.0) -> np.ndarray:
    n = secs(dur)
    out = np.zeros(n)
    for ratio, amp in partials:
        out += sine(freq * ratio, n) * amp * env_perc(n, 0.002, dur * decay_scale / (0.6 + ratio * 0.25))
    return out


def ir_room(length: float, brightness: float, seed: int, stereo: bool = True, predelay: float = 0.012):
    """Synthetic stone-hall impulse response: decaying filtered noise + a few early reflections."""
    rng = np.random.default_rng(seed)
    n = secs(length)
    chans = []
    for c in range(2 if stereo else 1):
        t = np.arange(n) / SR
        tail = rng.normal(0, 1, n) * np.exp(-t * 6.9 / length)
        tail = lp(tail, brightness * (1.0 - 0.15 * c))
        tail = hp(tail, 120)
        early = np.zeros(n)
        for k in range(7):
            pos = secs(predelay + rng.uniform(0.004, 0.06))
            if pos < n:
                early[pos] += rng.uniform(0.3, 0.7) * (0.75 ** k)
        ir = tail * 0.6 + early
        pd = secs(predelay)
        ir = np.concatenate([np.zeros(pd), ir])[:n]
        chans.append(ir / np.sqrt(np.sum(ir ** 2)))
    return np.stack(chans) if stereo else chans[0]


def reverb(x: np.ndarray, wet: float, length: float = 1.6, brightness: float = 4500.0, seed: int = 7,
           tail_pad: float | None = None) -> np.ndarray:
    """Mono in -> mono out (adds a tail of `tail_pad` seconds, default = reverb length)."""
    pad = length if tail_pad is None else tail_pad
    x = np.concatenate([x, np.zeros(secs(pad))])
    ir = ir_room(length, brightness, seed, stereo=False)
    w = signal.fftconvolve(x, ir)[: len(x)]
    return x * (1 - wet * 0.5) + w * wet


def echo(x: np.ndarray, delay: float, feedback: float, mix: float, damp: float = 3500.0) -> np.ndarray:
    d = secs(delay)
    out = x.copy()
    tap = x.copy()
    for _ in range(8):
        tap = lp(np.concatenate([np.zeros(d), tap])[: len(x)], damp, 1) * feedback
        out += tap * mix
        if np.max(np.abs(tap)) < 1e-3:
            break
    return out


def soft_clip(x: np.ndarray, drive: float = 1.0) -> np.ndarray:
    return np.tanh(x * drive) / np.tanh(drive)


def fade(x: np.ndarray, fin: float = 0.002, fout: float = 0.01) -> np.ndarray:
    x = x.copy()
    a, b = secs(fin), secs(fout)
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def normalize(x: np.ndarray, peak_db: float = -1.0) -> np.ndarray:
    m = np.max(np.abs(x))
    return x if m == 0 else x / m * 10 ** (peak_db / 20)


def trim_tail(x: np.ndarray, thresh_db: float = -60.0) -> np.ndarray:
    a = np.abs(x)
    th = np.max(a) * 10 ** (thresh_db / 20)
    idx = np.nonzero(a > th)[0]
    end = idx[-1] + secs(0.01) if len(idx) else len(x)
    return fade(x[: min(end, len(x))], 0.0, 0.01)


def place(buf: np.ndarray, x: np.ndarray, at: float) -> None:
    i = secs(at)
    if i >= len(buf):
        return
    k = min(len(x), len(buf) - i)
    buf[i:i + k] += x[:k]


def write_wav(path: Path, x: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    data = np.clip(x, -1.0, 1.0)
    if data.ndim == 1:
        frames = (data * 32767).astype("<i2").tobytes()
        ch = 1
    else:
        frames = (data.T * 32767).astype("<i2").tobytes()
        ch = data.shape[0]
    with wave.open(str(path), "wb") as w:
        w.setnchannels(ch)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(frames)


def write_ogg(path: Path, stereo: np.ndarray, quality: int = 5) -> None:
    if shutil.which("ffmpeg") is None:
        sys.exit("ffmpeg is needed to encode the .ogg music (or install it and re-run)")
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td) / "x.wav"
        write_wav(tmp, stereo)
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(tmp), "-c:a", "libvorbis",
                        "-q:a", str(quality), str(path)], check=True)


# ----------------------------------------------------------------------------------------------
# Sound effects. Each returns a mono float array; the writer normalises and trims it.
# ----------------------------------------------------------------------------------------------

def sfx_swing(v: int) -> np.ndarray:
    """Sword swing: a fast air whoosh that peaks where the sprite's slash arc lands."""
    rng = np.random.default_rng(100 + v)
    dur = 0.2 + 0.02 * v
    n = secs(dur)
    peak = [1500, 1900, 1250][v]
    x = noise(n, rng)
    cut = np.concatenate([glide(500, peak, n // 2, 1.5), glide(peak, 700, n - n // 2)])
    w = sweep_filter(x, cut, "band", q=2.2)
    e = env_adsr(n, 0.035, 0.05, 0.55, dur - 0.09)
    blade = sine(glide(2600 + 150 * v, 1900, n), n) * env_perc(n, 0.03, 0.12) * 0.06
    return (w * e + blade) * 1.0


def sfx_hit(v: int) -> np.ndarray:
    """Blade connects with bone: low thump, crack transient, short rattle."""
    rng = np.random.default_rng(200 + v)
    n = secs(0.22)
    thump = sine(glide(180 - 15 * v, 55, n, 3.0), n) * env_perc(n, 0.001, 0.12)
    crack = bp(noise(n, rng), 1800, 5200) * env_perc(n, 0.0005, 0.035) * 1.4
    body = lp(crunchy_noise(n, 6000 + 1500 * v, rng), 2400) * env_perc(n, 0.001, 0.08) * 0.7
    out = thump * 1.1 + crack + body
    for k in range(2):  # two bony clicks right after the impact
        c = bp(noise(secs(0.012), rng), 2500, 6000) * np.hanning(secs(0.012))
        place(out, c * 0.5, 0.03 + 0.022 * k + 0.004 * v)
    return soft_clip(out, 1.6)


def sfx_enemy_hurt(v: int) -> np.ndarray:
    """Skeletal grunt: a short falling square chirp with a dry rattle."""
    rng = np.random.default_rng(300 + v)
    n = secs(0.18)
    f0 = [520, 460, 600][v]
    chirp = pulse(glide(f0, f0 * 0.55, n), n, 0.25) * env_perc(n, 0.002, 0.14) * 0.8
    chirp = lp(chirp, 2500)
    rattle = np.zeros(n)
    for k in range(4):
        c = bp(noise(secs(0.01), rng), 2800, 7000) * np.hanning(secs(0.01))
        place(rattle, c * (0.6 - 0.1 * k), 0.012 + k * 0.026 + rng.uniform(0, 0.008))
    return chirp + rattle


def sfx_enemy_death(v: int) -> np.ndarray:
    """Bones collapsing: downward wail, thud, scattered rattle."""
    rng = np.random.default_rng(400 + v)
    n = secs(0.75)
    wail = pulse(glide(420 + 40 * v, 70, secs(0.38), 1.6), secs(0.38), 0.25)
    wail = lp(wail, 1800) * env_adsr(secs(0.38), 0.005, 0.1, 0.6, 0.25) * 0.3
    out = np.zeros(n)
    place(out, wail, 0.0)
    thud = sine(glide(110, 45, secs(0.25), 2.0), secs(0.25)) * env_perc(secs(0.25), 0.002, 0.2)
    place(out, thud * 0.9, 0.05)
    t = 0.09
    for k in range(11):
        c = bp(noise(secs(0.014), rng), 1800 + rng.uniform(0, 2500), 7500) * np.hanning(secs(0.014))
        place(out, c * (0.75 * 0.84 ** k), t)
        t += rng.uniform(0.018, 0.05)
    return out


def sfx_brute_death() -> np.ndarray:
    """Heavy brute falls: long low groan, ground impact, rubble."""
    rng = np.random.default_rng(450)
    n = secs(1.3)
    groan_n = secs(0.7)
    groan = saw(glide(140, 45, groan_n, 1.4) * (1 + 0.03 * np.sin(np.arange(groan_n) / SR * 2 * np.pi * 9)), groan_n)
    groan = sweep_filter(groan, glide(1400, 300, groan_n), "low", 1.4) * env_adsr(groan_n, 0.01, 0.15, 0.7, 0.4) * 0.5
    out = np.zeros(n)
    place(out, groan, 0.0)
    boom_n = secs(0.8)
    boom = sine(glide(80, 28, boom_n, 2.5), boom_n) * env_perc(boom_n, 0.002, 0.7)
    boom += lp(noise(boom_n, rng), 500) * env_perc(boom_n, 0.001, 0.35) * 0.8
    place(out, soft_clip(boom * 1.3, 1.5), 0.32)
    t = 0.36
    for k in range(14):
        c = bp(noise(secs(0.02), rng), 900 + rng.uniform(0, 1800), 5000) * np.hanning(secs(0.02))
        place(out, c * 0.5 * 0.88 ** k, t)
        t += rng.uniform(0.02, 0.06)
    return out


def sfx_swarm_death() -> np.ndarray:
    """Small swarmer pops: tiny squeak + crunch."""
    rng = np.random.default_rng(470)
    n = secs(0.25)
    sq = pulse(glide(1300, 500, n, 2.0), n, 0.125) * env_perc(n, 0.001, 0.12) * 0.3
    cr = bp(noise(n, rng), 1500, 6000) * env_perc(n, 0.001, 0.06)
    return lp(sq, 4000) + cr


def sfx_claw() -> np.ndarray:
    """Crawler melee swipe: short scratchy rake."""
    rng = np.random.default_rng(500)
    n = secs(0.16)
    x = noise(n, rng)
    w = sweep_filter(x, glide(2800, 1200, n), "band", 3.0)
    e = env_adsr(n, 0.01, 0.03, 0.5, 0.1)
    rake = np.zeros(n)
    for k in range(3):
        c = bp(noise(secs(0.02), rng), 3000, 8000) * np.hanning(secs(0.02))
        place(rake, c * 0.35, 0.01 + 0.03 * k)
    return w * e + rake


def sfx_player_hurt(v: int) -> np.ndarray:
    """The hero takes a hit: heavy body thump, crunch and a short 'oof' formant."""
    rng = np.random.default_rng(600 + v)
    n = secs(0.32)
    thump = sine(glide(150, 48, n, 3.0), n) * env_perc(n, 0.001, 0.2) * 1.2
    crunch = lp(crunchy_noise(n, 9000, rng), 2600) * env_perc(n, 0.001, 0.09)
    on = secs(0.2)
    oof = pulse(glide(300 - 25 * v, 170, on, 1.3), on, 0.5)
    oof = bp(oof, 350, 1300) * env_adsr(on, 0.005, 0.05, 0.6, 0.12) * 0.45
    out = thump + crunch
    place(out, oof, 0.012)
    return soft_clip(out, 1.8)


def bone_clack(f: float, decay: float, rng, bright: float = 1.0) -> np.ndarray:
    """One hollow bone knock: a tiny noise tick exciting two damped resonances (body + a hollow
    inharmonic overtone), like a dry bone hitting stone."""
    n = secs(decay * 1.6 + 0.01)
    t = np.arange(n) / SR
    body = np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t * 6.9 / decay)
    hollow = np.sin(2 * np.pi * f * rng.uniform(2.2, 2.9) * t) * np.exp(-t * 6.9 / (decay * 0.5)) * 0.45
    tick = bp(noise(secs(0.004), rng), 2500, 9000) * np.hanning(secs(0.004)) * 0.8 * bright
    out = body + hollow
    out[: len(tick)] += tick
    return out


def _bouncing_bone(out: np.ndarray, at: float, rng, f: float, amp: float) -> None:
    """A single bone dropped on stone: bounces whose gaps and loudness shrink geometrically, then a
    short skitter of tiny clicks as it rolls to a stop."""
    gap = rng.uniform(0.09, 0.16)
    t = at
    a = amp
    for _ in range(rng.integers(4, 8)):
        if t > len(out) / SR - 0.05:
            return
        place(out, bone_clack(f * rng.uniform(0.94, 1.06), rng.uniform(0.012, 0.03), rng) * a, t)
        t += gap
        gap *= rng.uniform(0.55, 0.72)
        a *= rng.uniform(0.5, 0.68)
    for _ in range(rng.integers(3, 7)):  # skitter
        if t > len(out) / SR - 0.05:
            return
        place(out, bone_clack(f * rng.uniform(1.1, 1.5), 0.008, rng, 0.6) * a * 0.6, t)
        t += rng.uniform(0.012, 0.03)
        a *= 0.8


def sfx_player_death() -> np.ndarray:
    """The skeleton hero collapses: a dry crack as it breaks, then its bones clatter down and bounce,
    skitter across the stone and settle (~1.6 s). A faint low thud underneath gives it weight."""
    rng = np.random.default_rng(650)
    n = secs(1.9)
    out = np.zeros(n)
    sn = secs(0.05)  # the snap
    snap = bp(noise(sn, rng), 1800, 9000) * env_perc(sn, 0.0003, 0.02) * 1.1
    place(out, snap, 0.0)
    for k in range(4):  # cracking cluster right on the snap
        place(out, bone_clack(rng.uniform(1300, 2300), rng.uniform(0.01, 0.02), rng) * (0.7 - 0.12 * k),
              0.004 + k * rng.uniform(0.006, 0.014))
    tn = secs(0.4)
    place(out, sine(glide(95, 40, tn, 2.5), tn) * env_perc(tn, 0.003, 0.32) * 0.35, 0.09)  # faint body weight
    # The skeleton comes apart: bones hit the floor densely at first, then fewer and quieter
    t = 0.07
    k = 0
    while t < 0.85:
        f = rng.choice([rng.uniform(650, 1000), rng.uniform(1000, 1600), rng.uniform(1600, 2600)], p=[0.35, 0.4, 0.25])
        _bouncing_bone(out, t, rng, f, 0.6 * np.exp(-t * 1.6) * rng.uniform(0.7, 1.0))
        t += rng.uniform(0.02, 0.05) * (1.0 + k * 0.35)
        k += 1
    # The skull lands last: a lower, rounder knock that rolls a little
    _bouncing_bone(out, 0.55, rng, 520.0, 0.45)
    return reverb(out, 0.22, 0.9, 5000, seed=14, tail_pad=0.3)


def sfx_bone_rattle(v: int) -> np.ndarray:
    """A short dry rattle of loose bones (flavour for the skeleton hero getting hit)."""
    rng = np.random.default_rng(660 + v)
    n = secs(0.3)
    out = np.zeros(n)
    t = 0.0
    for k in range(6 + 2 * v):
        place(out, bone_clack(rng.uniform(900, 2400), rng.uniform(0.008, 0.02), rng) * 0.6 * 0.84 ** k, t)
        t += rng.uniform(0.012, 0.035)
    return out


def sfx_dash() -> np.ndarray:
    """Dodge roll: airy rising zip."""
    rng = np.random.default_rng(700)
    n = secs(0.26)
    x = hp(noise(n, rng), 600)
    w = sweep_filter(x, glide(1200, 4200, n, 0.7), "band", 1.6) * env_adsr(n, 0.015, 0.05, 0.6, 0.18)
    zip_ = sine(glide(380, 980, n), n) * env_perc(n, 0.01, 0.18) * 0.12
    return w + zip_


def sfx_fireball_charge() -> np.ndarray:
    """Pyromancer casting (0.5 s, the length of the yellow telegraph)."""
    rng = np.random.default_rng(800)
    n = secs(0.55)
    crackle = sweep_filter(noise(n, rng), glide(400, 2000, n, 0.8), "band", 2.5)
    trem = 0.6 + 0.4 * np.sin(np.arange(n) / SR * 2 * np.pi * glide(14, 34, n))
    rise = sine(glide(190, 560, n, 0.8), n) * 0.25 + tri(glide(380, 1120, n, 0.8), n) * 0.08
    e = np.linspace(0.15, 1.0, n) ** 1.5
    e[-secs(0.02):] *= np.linspace(1, 0, secs(0.02))
    return (crackle * trem * 0.8 + rise) * e


def sfx_fireball_shoot() -> np.ndarray:
    """Fireball leaves the staff: whooshing roar."""
    rng = np.random.default_rng(810)
    n = secs(0.42)
    roar = sweep_filter(noise(n, rng), glide(2400, 500, n, 1.6), "low", 1.5) * env_adsr(n, 0.008, 0.08, 0.5, 0.3)
    low = sine(glide(140, 70, n), n) * env_perc(n, 0.005, 0.3) * 0.6
    sizzle = hp(crunchy_noise(n, 12000, rng), 3500) * env_perc(n, 0.003, 0.25) * 0.25
    return roar + low + sizzle


def sfx_fireball_impact() -> np.ndarray:
    """Fireball splashes against a wall: small burst and embers."""
    rng = np.random.default_rng(820)
    n = secs(0.45)
    burst = lp(noise(n, rng), 1800) * env_perc(n, 0.001, 0.18)
    boom = sine(glide(120, 50, n, 2.0), n) * env_perc(n, 0.001, 0.15) * 0.6
    embers = np.zeros(n)
    t = 0.05
    for k in range(8):
        c = bp(noise(secs(0.006), rng), 2500, 7000) * np.hanning(secs(0.006))
        place(embers, c * 0.15 * 0.85 ** k, t)
        t += rng.uniform(0.02, 0.05)
    return burst + boom + embers


def sfx_slam_windup() -> np.ndarray:
    """Brute raises its weapon (0.7 s windup): growing ground rumble with a rising groan."""
    rng = np.random.default_rng(900)
    n = secs(0.72)
    rumble = lp(crunchy_noise(n, 900, rng), 260) * 1.5
    groan = saw(glide(45, 75, n, 0.8), n)
    groan = lp(groan, 600) * 0.5
    e = np.linspace(0.1, 1.0, n) ** 2
    e[-secs(0.015):] *= np.linspace(1, 0, secs(0.015))
    return (rumble + groan) * e


def sfx_slam_impact(heavy: bool = False) -> np.ndarray:
    """Ground slam: deep boom, stone crack, debris."""
    rng = np.random.default_rng(910 + int(heavy))
    dur = 1.1 if heavy else 0.8
    n = secs(dur)
    boom = sine(glide(85 if not heavy else 70, 26, n, 3.0), n) * env_perc(n, 0.001, dur * 0.8) * 1.4
    crack = bp(noise(n, rng), 600, 4000) * env_perc(n, 0.0005, 0.08) * 1.2
    body = lp(noise(n, rng), 700) * env_perc(n, 0.002, 0.35) * 0.9
    out = soft_clip(boom + crack + body, 2.2)
    t = 0.08
    for k in range(10 if heavy else 7):
        c = bp(noise(secs(0.02), rng), 1200 + rng.uniform(0, 2000), 6000) * np.hanning(secs(0.02))
        place(out, c * 0.4 * 0.85 ** k, t)
        t += rng.uniform(0.03, 0.08)
    return out


def sfx_lunge_tell() -> np.ndarray:
    """Skirmisher's 0.2 s tell before the lunge: a blade 'shing'."""
    rng = np.random.default_rng(1000)
    n = secs(0.32)
    ring = (sine(2150, n) * 0.5 + sine(3420, n) * 0.35 + sine(5230, n) * 0.2) * env_perc(n, 0.004, 0.26)
    scrape = sweep_filter(noise(n, rng), glide(3000, 7000, n), "band", 4.0) * env_perc(n, 0.002, 0.12) * 0.8
    return ring * 0.5 + scrape


def sfx_bite() -> np.ndarray:
    """Swarmer bite: two snapping clicks."""
    rng = np.random.default_rng(1100)
    n = secs(0.12)
    out = np.zeros(n)
    for k, at in enumerate((0.0, 0.045)):
        c = bp(noise(secs(0.018), rng), 1500, 6500) * env_perc(secs(0.018), 0.0003, 0.015)
        sq = pulse(900 - 150 * k, secs(0.03), 0.125) * env_perc(secs(0.03), 0.0005, 0.025) * 0.25
        place(out, c, at)
        place(out, lp(sq, 3500), at)
    return out


def sfx_spike() -> np.ndarray:
    """Floor spikes stab: metallic shink with a thud."""
    rng = np.random.default_rng(1200)
    n = secs(0.35)
    metal = fm(1650, 1.37, glide(4.0, 0.5, n), n) * env_perc(n, 0.0005, 0.22) * 0.5
    tr = hp(noise(n, rng), 2500) * env_perc(n, 0.0005, 0.03)
    thud = sine(glide(140, 60, n), n) * env_perc(n, 0.001, 0.08) * 0.7
    return metal + tr + thud


def sfx_pickup_heal() -> np.ndarray:
    """Health potion: three bubbling gulps, then an ember-gold sparkle."""
    rng = np.random.default_rng(1300)
    n = secs(0.9)
    out = np.zeros(n)
    for k, f in enumerate((260, 340, 450)):
        bn = secs(0.07)
        b = sine(glide(f, f * 1.8, bn, 0.6), bn) * env_perc(bn, 0.003, 0.06)
        place(out, b * 0.6, 0.0 + k * 0.065)
    notes = ["D6", "F#6", "A6", "D7"]
    for k, nm in enumerate(notes):
        sn = secs(0.45)
        s = (tri(note_hz(nm), sn) * 0.5 + sine(note_hz(nm) * 2, sn) * 0.15) * env_perc(sn, 0.002, 0.4)
        place(out, s * 0.35, 0.2 + k * 0.055)
    out += hp(noise(n, rng), 6000) * env_perc(n, 0.2, 0.6) * 0.03
    return reverb(out, 0.35, 0.9, 6000, seed=3, tail_pad=0.4)


def _pluck(f: float, dur: float) -> np.ndarray:
    """Short bright pulse/triangle pluck for stings (no sweep filter, so it is cheap)."""
    n = secs(dur)
    x = pulse(f, n, 0.25) * 0.5 + tri(f, n) * 0.5
    return lp(x, 4200) * env_perc(n, 0.002, dur * 0.9)


def sfx_room_clear() -> np.ndarray:
    """Last enemy of a room falls: a latch 'unlocks' (thump + click), a quick rising D-minor-to-major
    pluck run (D5 F5 A5 -> D6) and one bright bell that rings out. Short and resolved."""
    rng = np.random.default_rng(1350)
    n = secs(1.5)
    out = np.zeros(n)
    tn = secs(0.25)
    place(out, sine(glide(110, 48, tn, 2.5), tn) * env_perc(tn, 0.001, 0.2) * 0.7, 0.0)
    click = fm(2400, 1.41, 2.5, secs(0.05)) * env_perc(secs(0.05), 0.0005, 0.04) * 0.25
    click += bp(noise(secs(0.05), rng), 2500, 7000) * env_perc(secs(0.05), 0.0003, 0.015) * 0.4
    place(out, click, 0.0)
    for k, nm in enumerate(["D5", "F5", "A5"]):
        place(out, _pluck(note_hz(nm), 0.35) * 0.38, 0.05 + k * 0.055)
    place(out, bell(note_hz("D6"), 1.2) * 0.45, 0.05 + 3 * 0.055)
    place(out, _pluck(note_hz("F#5"), 0.6) * 0.18, 0.05 + 3 * 0.055)  # the major third: the room is safe
    place(out, sine(note_hz("D3"), secs(0.9)) * env_perc(secs(0.9), 0.01, 0.8) * 0.22, 0.05)
    out += hp(noise(n, rng), 7000) * env_perc(n, 0.15, 0.5) * 0.02
    return reverb(out, 0.35, 1.3, 5000, seed=4, tail_pad=0.4)


def sfx_portal_open() -> np.ndarray:
    """Exit portal opens: stone grinds aside, a sub 'whomp', then the shimmering D-major swell
    (the way out is the only major chord on a floor) with a sparkle on top."""
    rng = np.random.default_rng(1400)
    n = secs(2.8)
    t = np.arange(n) / SR
    out = np.zeros(n)
    gn = secs(0.9)
    grind = lp(crunchy_noise(gn, 700, rng), 520) * (0.6 + 0.4 * np.sin(2 * np.pi * 11 * np.arange(gn) / SR))
    grind += bp(noise(gn, rng), 300, 1400) * 0.35
    place(out, grind * env_adsr(gn, 0.08, 0.2, 0.7, 0.4) * 0.55, 0.0)
    wn = secs(0.9)
    place(out, sine(glide(70, 32, wn, 2.0), wn) * env_perc(wn, 0.01, 0.8) * 0.7, 0.55)
    swell = np.zeros(n)
    for k, nm in enumerate(["D4", "A4", "D5", "F#5", "A5", "D6"]):
        f = note_hz(nm)
        trem = 0.75 + 0.25 * np.sin(2 * np.pi * (5.5 + k * 0.7) * t + k)
        swell += (sine(f, n) * 0.6 + tri(f * 1.003, n) * 0.25) * trem * (0.9 ** k)
    e = np.zeros(n)
    s0 = secs(0.45)
    e[s0:s0 + secs(0.7)] = np.linspace(0, 1, secs(0.7)) ** 2
    e[s0 + secs(0.7):] = np.exp(-np.arange(n - s0 - secs(0.7)) / SR * 2.4)
    out += swell * e * 0.22
    whoosh = sweep_filter(noise(n, rng), glide(300, 5000, n, 0.6), "band", 1.2) * e * 0.3
    out += whoosh
    for k, nm in enumerate(["A6", "D7", "F#7"]):
        place(out, bell(note_hz(nm), 0.7) * 0.07, 1.05 + k * 0.07)
    return reverb(out, 0.5, 2.2, 5000, seed=5, tail_pad=0.4)


def sfx_portal_enter() -> np.ndarray:
    """Stepping through the portal: the floor drops away. Rushing air and a warped tone fall in
    pitch together, then land in a soft low boom (floor_start picks up from there)."""
    rng = np.random.default_rng(1500)
    n = secs(1.25)
    out = np.zeros(n)
    dn = secs(1.0)
    f = glide(1500, 70, dn, 1.4)
    tone = pulse(f, dn, 0.25) * 0.22 + pulse(f * 0.5, dn, 0.125) * 0.12
    tone = lp(tone, 3000)
    trem = 0.65 + 0.35 * np.sin(np.arange(dn) / SR * 2 * np.pi * glide(36, 7, dn))
    air = sweep_filter(noise(dn, rng), glide(7000, 260, dn, 1.3), "band", 1.3) * 0.55
    e = env_adsr(dn, 0.06, 0.25, 0.85, 0.35)
    place(out, (tone * trem + air) * e, 0.0)
    bn = secs(0.6)
    boom = sine(glide(75, 30, bn, 2.5), bn) * env_perc(bn, 0.004, 0.55) * 0.8
    boom += lp(noise(bn, rng), 400) * env_perc(bn, 0.002, 0.25) * 0.35
    place(out, boom, 0.78)
    return reverb(out, 0.4, 1.6, 4500, seed=6, tail_pad=0.6)


def sfx_floor_start() -> np.ndarray:
    """New floor: arrival after the portal fall. A reversed air swell lands on a deep crypt bell (D2)
    with a ghostly fifth above, and a little dust and grit settles."""
    rng = np.random.default_rng(1550)
    n = secs(4.6)
    out = np.zeros(n)
    sn = secs(0.4)
    swell = lp(noise(sn, rng), 1800) * np.linspace(0, 1, sn) ** 3 * 0.35
    place(out, swell, 0.0)
    at = 0.4
    b = bell(note_hz("D2"), 4.0, partials=((1.0, 1.0), (2.0, 0.6), (2.4, 0.4), (3.0, 0.3), (4.2, 0.2), (5.4, 0.12)),
             decay_scale=1.4) * 0.8
    b += bell(note_hz("A3"), 4.0, decay_scale=0.8) * 0.18
    b += sine(note_hz("D1"), secs(4.0)) * env_perc(secs(4.0), 0.01, 3.2) * 0.35
    place(out, b, at)
    ln = secs(0.5)
    place(out, sine(glide(80, 35, ln, 2.5), ln) * env_perc(ln, 0.002, 0.4) * 0.5, at)
    t = at + 0.25
    for k in range(9):  # dust and grit settling
        c = bp(noise(secs(0.012), rng), 1500 + rng.uniform(0, 2500), 6500) * np.hanning(secs(0.012))
        place(out, c * 0.12 * 0.85 ** k, t)
        t += rng.uniform(0.05, 0.16)
    return reverb(out, 0.55, 3.2, 3000, seed=8, tail_pad=0.5)


def sfx_boss_roar() -> np.ndarray:
    """Apex / Final Boss phase change: guttural roar."""
    rng = np.random.default_rng(1600)
    n = secs(1.5)
    t = np.arange(n) / SR
    f = glide(95, 62, n, 0.8) * (1 + 0.04 * np.sin(2 * np.pi * 6 * t))
    src = saw(f, n) * (0.7 + 0.3 * np.sin(2 * np.pi * 27 * t)) + lp(noise(n, rng), 1500) * 0.6
    voice = bp(src, 380, 700) * 1.3 + bp(src, 950, 1500) * 0.8 + lp(src, 250) * 0.8
    e = env_adsr(n, 0.08, 0.2, 0.75, 0.8)
    return reverb(soft_clip(voice * e * 1.4, 2.0), 0.4, 2.0, 3000, seed=9, tail_pad=0.4)


def sfx_ui_hover() -> np.ndarray:
    n = secs(0.035)
    return tri(2200, n) * env_perc(n, 0.001, 0.03) * 0.5


def sfx_ui_click() -> np.ndarray:
    rng = np.random.default_rng(1700)
    n = secs(0.09)
    tone = pulse(glide(990, 740, n, 2.0), n, 0.25) * env_perc(n, 0.001, 0.07) * 0.4
    tick = hp(noise(secs(0.006), rng), 3000) * np.hanning(secs(0.006))
    out = lp(tone, 5000)
    place(out, tick * 0.5, 0.0)
    return out


def sfx_ui_confirm() -> np.ndarray:
    n = secs(0.5)
    out = np.zeros(n)
    for k, nm in enumerate(["A5", "D6"]):
        sn = secs(0.3)
        s = pulse(note_hz(nm), sn, 0.125) * env_perc(sn, 0.002, 0.25)
        place(out, lp(s, 6000) * 0.35, k * 0.07)
    return reverb(out, 0.25, 0.8, 6000, seed=10, tail_pad=0.2)


def sfx_ui_back() -> np.ndarray:
    n = secs(0.4)
    out = np.zeros(n)
    for k, nm in enumerate(["D6", "A5"]):
        sn = secs(0.25)
        s = pulse(note_hz(nm), sn, 0.125) * env_perc(sn, 0.002, 0.2)
        place(out, lp(s, 5000) * 0.3, k * 0.06)
    return out


def sfx_rating_prompt() -> np.ndarray:
    """Post-floor rating card opens: two soft, questioning bell notes (F5 -> E5)."""
    n = secs(1.6)
    out = np.zeros(n)
    place(out, bell(note_hz("F5"), 1.2) * 0.4, 0.0)
    place(out, bell(note_hz("E5"), 1.4) * 0.4, 0.16)
    return reverb(out, 0.35, 1.4, 5000, seed=11, tail_pad=0.3)


def sfx_pause() -> np.ndarray:
    n = secs(0.35)
    s = tri(glide(note_hz("A4"), note_hz("D4"), n, 2.0), n) * env_perc(n, 0.004, 0.3)
    return reverb(s * 0.5, 0.3, 0.7, 4000, seed=12, tail_pad=0.2)


# ---- Per-archetype enemy voices (the crawler keeps enemy_hurt / enemy_death / crawler_claw) ----

def _rattle(n: int, rng, count: int, start: float, gap: tuple, lo: float = 2800, amp: float = 0.5) -> np.ndarray:
    out = np.zeros(n)
    t = start
    for k in range(count):
        c = bp(noise(secs(0.01), rng), lo + rng.uniform(0, 1500), 7500) * np.hanning(secs(0.01))
        place(out, c * amp * 0.85 ** k, t)
        t += rng.uniform(*gap)
    return out


def sfx_hurt_pyro(v: int) -> np.ndarray:
    """Pyromancer hit: a nasal 12.5 % chirp, a burst of fire crackle and a short hiss (robes, embers)."""
    rng = np.random.default_rng(320 + v)
    n = secs(0.24)
    f0 = [760, 690][v]
    f = np.concatenate([glide(f0, f0 * 1.15, n // 4), glide(f0 * 1.15, f0 * 0.6, n - n // 4)])
    chirp = lp(pulse(f, n, 0.125), 3200)
    chirp = chirp * env_perc(n, 0.002, 0.16) * 0.55
    crackle = np.zeros(n)
    for k in range(6):
        c = hp(crunchy_noise(secs(0.008), 14000, rng), 2500) * np.hanning(secs(0.008))
        place(crackle, c * 0.5 * 0.85 ** k, 0.01 + k * rng.uniform(0.015, 0.03))
    hiss = bp(noise(n, rng), 3000, 9000) * env_adsr(n, 0.01, 0.05, 0.4, 0.15) * 0.18
    return chirp + crackle + hiss


def sfx_hurt_brute(v: int) -> np.ndarray:
    """Heavy brute hit: a low guttural grunt and a dull body thud (armour, bulk)."""
    rng = np.random.default_rng(340 + v)
    n = secs(0.34)
    t = np.arange(n) / SR
    f = glide([130, 115][v], 72, n, 1.3) * (1 + 0.03 * np.sin(2 * np.pi * 23 * t))
    src = saw(f, n) + lp(noise(n, rng), 900) * 0.3
    grunt = (bp(src, 280, 650) * 1.2 + bp(src, 800, 1300) * 0.5) * env_adsr(n, 0.008, 0.06, 0.6, 0.2) * 0.8
    thud = sine(glide(95, 40, n, 3.0), n) * env_perc(n, 0.001, 0.16)
    plate = fm(820, 1.37, glide(3.0, 0.4, n), n) * env_perc(n, 0.0005, 0.1) * 0.12
    return soft_clip(grunt + thud + plate, 1.5)


def sfx_hurt_skirm(v: int) -> np.ndarray:
    """Agile skirmisher hit: a sharp, high yelp with a light blade clink (it is fast and thin)."""
    rng = np.random.default_rng(360 + v)
    n = secs(0.16)
    f0 = [980, 1080][v]
    yelp = lp(pulse(glide(f0, f0 * 0.62, n, 2.0), n, 0.25), 3800) * env_perc(n, 0.001, 0.11) * 0.6
    clink = fm(2900 + 200 * v, 1.41, 2.2, n) * env_perc(n, 0.0005, 0.07) * 0.2
    snap = bp(noise(secs(0.012), rng), 3000, 8000) * np.hanning(secs(0.012))
    out = yelp + clink
    place(out, snap * 0.6, 0.0)
    return out + _rattle(n, rng, 2, 0.03, (0.02, 0.03), 3500, 0.35)


def sfx_hurt_swarmer(v: int) -> np.ndarray:
    """Swarmer hit: a tiny squeak and a chitter."""
    rng = np.random.default_rng(380 + v)
    n = secs(0.1)
    f0 = [1500, 1700][v]
    sq = lp(pulse(glide(f0, f0 * 0.7, n, 1.5), n, 0.125), 5000) * env_perc(n, 0.001, 0.07) * 0.5
    return sq + _rattle(n, rng, 3, 0.01, (0.012, 0.02), 3500, 0.35)


def sfx_hurt_boss(v: int) -> np.ndarray:
    """Apex / Final Boss hit: a short, deep growl over a heavy thud."""
    rng = np.random.default_rng(390 + v)
    n = secs(0.45)
    t = np.arange(n) / SR
    f = glide([78, 70][v], 55, n, 0.9) * (1 + 0.04 * np.sin(2 * np.pi * 6 * t))
    src = saw(f, n) * (0.7 + 0.3 * np.sin(2 * np.pi * 29 * t)) + lp(noise(n, rng), 1300) * 0.5
    growl = (bp(src, 330, 700) * 1.2 + lp(src, 230) * 0.9) * env_adsr(n, 0.02, 0.08, 0.7, 0.25)
    thud = sine(glide(80, 30, n, 3.0), n) * env_perc(n, 0.001, 0.25) * 1.1
    return soft_clip(growl + thud, 2.0)


def sfx_death_pyro() -> np.ndarray:
    """Pyromancer dies: its fire gutters out (a falling roar and fizz), then the bones drop."""
    rng = np.random.default_rng(480)
    n = secs(0.95)
    out = np.zeros(n)
    rn = secs(0.6)
    roar = sweep_filter(noise(rn, rng), glide(3500, 220, rn, 1.4), "low", 1.6) * env_adsr(rn, 0.005, 0.1, 0.6, 0.4) * 0.8
    place(out, roar, 0.0)
    wn = secs(0.4)
    wail = lp(pulse(glide(640, 110, wn, 1.5), wn, 0.125), 2200) * env_adsr(wn, 0.005, 0.1, 0.55, 0.25) * 0.28
    place(out, wail, 0.0)
    fizz = hp(crunchy_noise(n, 11000, rng), 4000) * env_perc(n, 0.05, 0.7) * 0.12
    out += fizz
    place(out, sine(glide(110, 45, secs(0.25), 2.0), secs(0.25)) * env_perc(secs(0.25), 0.002, 0.2) * 0.8, 0.28)
    out += _rattle(n, rng, 9, 0.3, (0.02, 0.05), 1800, 0.6)
    return out


def sfx_death_skirm() -> np.ndarray:
    """Skirmisher dies: a thin, high wail and its twin blades clattering on stone."""
    rng = np.random.default_rng(490)
    n = secs(0.9)
    out = np.zeros(n)
    wn = secs(0.32)
    wail = lp(pulse(glide(820, 150, wn, 1.6), wn, 0.25), 2600) * env_adsr(wn, 0.004, 0.08, 0.55, 0.2) * 0.3
    place(out, wail, 0.0)
    t = 0.18
    for k in range(5):  # two blades bouncing
        c = fm(2300 + rng.uniform(-200, 600), 1.41, 3.5, secs(0.09)) * env_perc(secs(0.09), 0.0005, 0.08)
        place(out, c * 0.28 * 0.78 ** k, t)
        t += rng.uniform(0.05, 0.11)
    place(out, sine(glide(120, 50, secs(0.2), 2.0), secs(0.2)) * env_perc(secs(0.2), 0.002, 0.15) * 0.6, 0.08)
    out += _rattle(n, rng, 7, 0.12, (0.02, 0.05), 2000, 0.45)
    return out


def sfx_death_boss() -> np.ndarray:
    """Apex champion / Final Boss falls: a dying roar that sinks, a huge impact, and a rubble slide."""
    rng = np.random.default_rng(495)
    n = secs(2.4)
    out = np.zeros(n)
    rn = secs(1.1)
    tt = np.arange(rn) / SR
    f = glide(92, 38, rn, 1.0) * (1 + 0.05 * np.sin(2 * np.pi * 5 * tt))
    src = saw(f, rn) * (0.7 + 0.3 * np.sin(2 * np.pi * 24 * tt)) + lp(noise(rn, rng), 1400) * 0.6
    roar = (bp(src, 360, 720) * 1.2 + bp(src, 900, 1500) * 0.6 + lp(src, 240) * 0.8) * env_adsr(rn, 0.05, 0.2, 0.75, 0.6)
    place(out, soft_clip(roar * 1.3, 2.0) * 0.8, 0.0)
    bn = secs(1.3)
    boom = sine(glide(70, 24, bn, 2.5), bn) * env_perc(bn, 0.002, 1.1) * 1.4
    boom += lp(noise(bn, rng), 600) * env_perc(bn, 0.001, 0.5) * 0.9
    place(out, soft_clip(boom, 1.8), 0.75)
    t = 0.8
    for k in range(22):
        c = bp(noise(secs(0.022), rng), 700 + rng.uniform(0, 2000), 5500) * np.hanning(secs(0.022))
        place(out, c * 0.45 * 0.9 ** k, t)
        t += rng.uniform(0.025, 0.07)
    return reverb(out, 0.4, 2.4, 3000, seed=13, tail_pad=0.6)


def sfx_skirm_slash(v: int) -> np.ndarray:
    """Skirmisher lunge strike: a fast high swish with a scraping blade edge (not the crawler's rake)."""
    rng = np.random.default_rng(520 + v)
    n = secs(0.2)
    sw = sweep_filter(noise(n, rng), glide(1800, 6500 - 600 * v, n, 0.8), "band", 2.6)
    sw = sw * env_adsr(n, 0.012, 0.04, 0.5, 0.13)
    edge = (sine(glide(3600, 2900, n), n) * 0.5 + sine(glide(5100, 4300, n), n) * 0.3) * env_perc(n, 0.01, 0.12) * 0.12
    return sw + edge


# ---- Player weapon and hurt variants ----

def sfx_player_kill(v: int) -> np.ndarray:
    """Killing blow: the normal blade impact, plus a deep boom, a bone burst and a short ring."""
    rng = np.random.default_rng(250 + v)
    n = secs(0.5)
    out = np.zeros(n)
    place(out, sfx_hit(v) * 0.9, 0.0)
    boom = sine(glide(120 - 10 * v, 34, n, 3.0), n) * env_perc(n, 0.001, 0.3) * 1.2
    crunch = lp(crunchy_noise(n, 5000, rng), 2000) * env_perc(n, 0.001, 0.12) * 0.7
    ring = fm(1250 + 120 * v, 1.41, glide(3.0, 0.3, n), n) * env_perc(n, 0.002, 0.3) * 0.12
    out += boom + crunch + ring
    out += _rattle(n, rng, 6, 0.04, (0.015, 0.035), 2200, 0.5)
    return soft_clip(out, 1.7)


def _oof(v: int, base: float) -> np.ndarray:
    on = secs(0.2)
    o = pulse(glide(base - 25 * v, base * 0.57, on, 1.3), on, 0.5)
    return bp(o, 350, 1300) * env_adsr(on, 0.005, 0.05, 0.6, 0.12) * 0.45


def sfx_player_hurt_fire() -> np.ndarray:
    """The hero is hit by a fireball: a fiery burst and sizzle over the body thump."""
    rng = np.random.default_rng(610)
    n = secs(0.5)
    out = sine(glide(150, 50, n, 3.0), n) * env_perc(n, 0.001, 0.18)
    out += lp(noise(n, rng), 2200) * env_perc(n, 0.001, 0.16) * 0.8
    out += hp(crunchy_noise(n, 12000, rng), 3500) * env_perc(n, 0.01, 0.4) * 0.22
    place(out, _oof(0, 300), 0.015)
    return soft_clip(out, 1.8)


def sfx_player_hurt_slam() -> np.ndarray:
    """The hero is caught by a ground slam: a heavier, lower impact and a deeper grunt."""
    rng = np.random.default_rng(620)
    n = secs(0.5)
    out = sine(glide(110, 32, n, 3.0), n) * env_perc(n, 0.001, 0.3) * 1.4
    out += lp(crunchy_noise(n, 5000, rng), 1500) * env_perc(n, 0.001, 0.14)
    out += bp(noise(n, rng), 500, 3000) * env_perc(n, 0.0005, 0.05) * 0.7
    place(out, _oof(1, 260), 0.02)
    return soft_clip(out, 2.0)


def sfx_player_hurt_bite() -> np.ndarray:
    """The hero is bitten by a swarmer: two sharp snaps and a lighter thump."""
    rng = np.random.default_rng(630)
    n = secs(0.3)
    out = sine(glide(170, 60, n, 3.0), n) * env_perc(n, 0.001, 0.12) * 0.9
    for at in (0.0, 0.035):
        c = bp(noise(secs(0.015), rng), 1800, 7000) * env_perc(secs(0.015), 0.0003, 0.012)
        place(out, c * 0.9, at)
    place(out, _oof(0, 330) * 0.8, 0.01)
    return soft_clip(out, 1.6)


# ---- Footsteps and ambience ----

def sfx_footstep(v: int) -> np.ndarray:
    """Soft boot on crypt stone: a dull heel tap, a short gritty scuff. Kept subtle."""
    rng = np.random.default_rng(1800 + v)
    n = secs(0.12)
    tap = sine(glide([180, 165, 195, 172][v], 70, n, 3.0), n) * env_perc(n, 0.001, 0.05)
    scuff = bp(noise(n, rng), [600, 700, 520, 650][v], 2800) * env_perc(n, 0.002, 0.06) * 0.6
    grit = np.zeros(n)
    for k in range(2):
        c = bp(noise(secs(0.006), rng), 2500, 6000) * np.hanning(secs(0.006))
        place(grit, c * 0.18, 0.012 + 0.018 * k + 0.004 * v)
    return lp(tap * 0.9 + scuff + grit, 5000)


def sfx_amb_drip(v: int) -> np.ndarray:
    """A single water drip somewhere in the crypt, in a big stone room."""
    rng = np.random.default_rng(1900 + v)
    f = [1150, 1400, 980][v]
    n = secs(0.2)
    x = sine(glide(f * 1.9, f, n, 4.0), n) * env_perc(n, 0.001, 0.1)
    x += bp(noise(n, rng), 2000, 6000) * env_perc(n, 0.0005, 0.006) * 0.15
    return reverb(x * 0.6, 0.6, 2.2, 3500, seed=20 + v, tail_pad=1.4)


def sfx_amb_chain(v: int) -> np.ndarray:
    """Distant chains settling: a few muffled metallic clinks with a long tail."""
    rng = np.random.default_rng(1950 + v)
    n = secs(0.9)
    out = np.zeros(n)
    t = 0.0
    for k in range(5 + v):
        c = fm(1500 + rng.uniform(-250, 450), 1.41, 2.5, secs(0.12)) * env_perc(secs(0.12), 0.001, 0.1)
        place(out, c * (0.5 * 0.82 ** k), t)
        t += rng.uniform(0.06, 0.15)
    return reverb(lp(out, 2600), 0.6, 2.4, 2500, seed=30 + v, tail_pad=1.2)


AMBIENCE_LEN = 24.0  # seconds; every modulation below has a whole number of cycles in it


def build_ambience() -> None:
    """ambience_crypt.wav: a quiet, seamlessly looping crypt bed (low wind, distant rumble, rare drips).

    Seamless by construction: every noise source is one loop-length buffer tiled three times,
    every LFO completes whole cycles per loop, and the drips are placed in all three copies, so
    after filtering and reverb the middle copy is exactly periodic (no crossfade needed)."""
    rng = np.random.default_rng(2000)
    n = secs(AMBIENCE_LEN)
    t3 = np.arange(3 * n) / SR
    ph = 2 * np.pi * t3 / AMBIENCE_LEN

    def tiled_noise() -> np.ndarray:
        return np.tile(rng.normal(0, 1, n), 3)

    wind = bp(tiled_noise(), 160, 750) * (0.55 + 0.3 * np.sin(2 * ph + 0.4) + 0.15 * np.sin(5 * ph + 1.7))
    whistle = bp(tiled_noise(), 900, 1500, order=3) * (0.5 + 0.5 * np.sin(3 * ph + 2.2)) ** 3 * 0.25
    rumble = lp(tiled_noise(), 70, order=3) * (0.6 + 0.4 * np.sin(ph + 0.9)) * 3.0
    bed = wind * 0.55 + whistle + rumble
    drips = np.zeros(3 * n)
    for at, f, amp in ((2.3, 1200, 0.5), (7.9, 1450, 0.35), (13.1, 1050, 0.45), (18.6, 1320, 0.3), (21.2, 1180, 0.25)):
        dn = secs(0.2)
        d = sine(glide(f * 1.9, f, dn, 4.0), dn) * env_perc(dn, 0.001, 0.1) * amp
        for rep in range(3):
            place(drips, d, at + rep * AMBIENCE_LEN)
    x = bed * 0.06 + drips * 0.12
    ir = ir_room(2.6, 3000, 41, stereo=False)
    x = x * 0.75 + signal.fftconvolve(x, ir)[: 3 * n] * 0.5
    x = hp(x, 28.0)
    loop = x[n:2 * n]
    loop = normalize(loop, -6.0)
    write_wav(OUT / "music" / "ambience_crypt.wav", loop)
    print(f"  music/ambience_crypt.wav  {len(loop) / SR:.1f}s loop  (seam jump {abs(loop[0] - loop[-1]):.4f})")


SFX = {
    # name: (builder, variants)
    "player_swing": (sfx_swing, 3),
    "player_hit": (sfx_hit, 3),
    "enemy_hurt": (sfx_enemy_hurt, 3),
    "enemy_death": (sfx_enemy_death, 3),
    "enemy_death_brute": (lambda v: sfx_brute_death(), 1),
    "enemy_death_swarmer": (lambda v: sfx_swarm_death(), 1),
    "crawler_claw": (lambda v: sfx_claw(), 1),
    "player_hurt": (sfx_player_hurt, 2),
    "player_death": (lambda v: sfx_player_death(), 1),
    "bone_rattle": (sfx_bone_rattle, 2),
    "player_dash": (lambda v: sfx_dash(), 1),
    "fireball_charge": (lambda v: sfx_fireball_charge(), 1),
    "fireball_shoot": (lambda v: sfx_fireball_shoot(), 1),
    "fireball_impact": (lambda v: sfx_fireball_impact(), 1),
    "slam_windup": (lambda v: sfx_slam_windup(), 1),
    "slam_impact": (lambda v: sfx_slam_impact(False), 1),
    "slam_impact_boss": (lambda v: sfx_slam_impact(True), 1),
    "lunge_tell": (lambda v: sfx_lunge_tell(), 1),
    "swarm_bite": (lambda v: sfx_bite(), 1),
    "spike_stab": (lambda v: sfx_spike(), 1),
    "pickup_heal": (lambda v: sfx_pickup_heal(), 1),
    "room_clear": (lambda v: sfx_room_clear(), 1),
    "portal_open": (lambda v: sfx_portal_open(), 1),
    "portal_enter": (lambda v: sfx_portal_enter(), 1),
    "floor_start": (lambda v: sfx_floor_start(), 1),
    "boss_roar": (lambda v: sfx_boss_roar(), 1),
    "ui_hover": (lambda v: sfx_ui_hover(), 1),
    "ui_click": (lambda v: sfx_ui_click(), 1),
    "ui_confirm": (lambda v: sfx_ui_confirm(), 1),
    "ui_back": (lambda v: sfx_ui_back(), 1),
    "ui_pause": (lambda v: sfx_pause(), 1),
    "rating_prompt": (lambda v: sfx_rating_prompt(), 1),
    # Per-archetype voices (crawler = enemy_hurt / enemy_death / crawler_claw above)
    "enemy_hurt_pyro": (sfx_hurt_pyro, 2),
    "enemy_hurt_brute": (sfx_hurt_brute, 2),
    "enemy_hurt_skirm": (sfx_hurt_skirm, 2),
    "enemy_hurt_swarmer": (sfx_hurt_swarmer, 2),
    "enemy_hurt_boss": (sfx_hurt_boss, 2),
    "enemy_death_pyro": (lambda v: sfx_death_pyro(), 1),
    "enemy_death_skirm": (lambda v: sfx_death_skirm(), 1),
    "enemy_death_boss": (lambda v: sfx_death_boss(), 1),
    "skirm_slash": (sfx_skirm_slash, 2),
    # Player weapon / hurt by source
    "player_kill": (sfx_player_kill, 2),
    "player_hurt_fire": (lambda v: sfx_player_hurt_fire(), 1),
    "player_hurt_slam": (lambda v: sfx_player_hurt_slam(), 1),
    "player_hurt_bite": (lambda v: sfx_player_hurt_bite(), 1),
    # Footsteps and ambience one-shots
    "footstep": (sfx_footstep, 4),
    "amb_drip": (sfx_amb_drip, 3),
    "amb_chain": (sfx_amb_chain, 2),
}


def build_sfx(names: set | None = None) -> None:
    for name, (fn, variants) in SFX.items():
        if names and name not in names:
            continue
        for v in range(variants):
            x = hp(fn(v), 28.0)  # no DC / sub-sonic rumble
            x = normalize(trim_tail(fade(x, 0.0015, 0.008)), -1.0)
            suffix = f"_{v + 1}" if variants > 1 else ""
            write_wav(OUT / "sfx" / f"{name}{suffix}.wav", x)
            print(f"  sfx/{name}{suffix}.wav  {len(x) / SR:.2f}s")


# ----------------------------------------------------------------------------------------------
# Music. A tiny sequencer: events (beat, length_beats, note, instrument, velocity, pan) rendered
# into a stereo stem. Loops are rendered three times and the middle copy is kept, so reverb and
# echo tails wrap around the loop point and the file loops seamlessly.
# ----------------------------------------------------------------------------------------------

class Song:
    def __init__(self, bpm: float, bars: int, beats_per_bar: int = 4):
        self.bpm = bpm
        self.bars = bars
        self.bpb = beats_per_bar
        self.spb = 60.0 / bpm
        self.length = bars * beats_per_bar * self.spb

    def beat_t(self, beat: float) -> float:
        return beat * self.spb


def inst_pluck(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Harp-like 25 % pulse pluck with a closing filter."""
    n = secs(dur + 0.6)
    x = pulse(f, n, 0.25) * 0.6 + tri(f, n) * 0.4
    x = sweep_filter(x, glide(5200, 700, n, 2.5), "low", 1.0, block=256)
    return x * env_perc(n, 0.003, 0.9 + dur * 0.4) * vel


def inst_musicbox(f: float, dur: float, vel: float, rng) -> np.ndarray:
    n = secs(dur + 1.2)
    x = sine(f, n) * 0.7 + sine(f * 3.0, n) * 0.12 + sine(f * 4.16, n) * 0.06
    return x * env_perc(n, 0.002, 1.6) * vel


def inst_pad(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Dark choir-ish pad: three detuned saws, low-passed, slow swell."""
    n = secs(dur + 1.0)
    x = sum(saw(f * d, n) for d in (0.996, 1.0, 1.004)) / 3
    x = lp(x, 1100, 2)
    x = lp(x, 1400, 1)
    e = env_adsr(n, min(0.9, dur * 0.4), 0.3, 0.85, 1.0)
    return x * e * vel


def inst_choir(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """'Aah' pad: saws through two vowel formants (for the boss)."""
    n = secs(dur + 1.0)
    t = np.arange(n) / SR
    vib = 1 + 0.006 * np.sin(2 * np.pi * 5.2 * t)
    x = sum(saw(f * d * vib, n) for d in (0.995, 1.0, 1.006)) / 3
    v = bp(x, 600, 950) * 1.2 + bp(x, 1050, 1350) * 0.7 + lp(x, 400) * 0.5
    return v * env_adsr(n, min(0.5, dur * 0.3), 0.2, 0.9, 0.9) * vel


def inst_organ(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Crypt organ: drawbar sines (16', 8', 4', 2 2/3')."""
    n = secs(dur + 0.4)
    x = sine(f * 0.5, n) * 0.5 + sine(f, n) * 0.8 + sine(f * 2, n) * 0.4 + sine(f * 3, n) * 0.25 + sine(f * 4, n) * 0.12
    return x * env_adsr(n, 0.02, 0.1, 0.9, 0.35) * vel


def inst_bass(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Round triangle sub bass."""
    n = secs(dur + 0.2)
    x = tri(f, n) * 0.85 + sine(f, n) * 0.3
    return x * env_adsr(n, 0.01, 0.1, 0.85, 0.18) * vel


def inst_saw_bass(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Driving combat bass: saw with a snappy filter."""
    n = secs(dur + 0.08)
    x = saw(f, n) * 0.6 + pulse(f * 0.5, n, 0.5) * 0.4
    x = sweep_filter(x, glide(2400, 380, n, 3.0), "low", 1.6, block=256)
    return soft_clip(x * 1.4, 1.5) * env_adsr(n, 0.004, 0.06, 0.7, 0.06) * vel


def inst_lead(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Soft triangle/flute lead with delayed vibrato."""
    n = secs(dur + 0.3)
    t = np.arange(n) / SR
    vib = 1 + 0.008 * np.sin(2 * np.pi * 5.0 * t) * np.clip((t - 0.25) / 0.3, 0, 1)
    x = tri(f * vib, n) * 0.8 + sine(f * 2 * vib, n) * 0.12
    x += lp(noise(n, rng), 3000) * 0.025  # breath
    return x * env_adsr(n, 0.04, 0.12, 0.8, 0.25) * vel


def inst_pulse_lead(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Combat/boss lead: 12.5 % pulse with vibrato."""
    n = secs(dur + 0.15)
    t = np.arange(n) / SR
    vib = 1 + 0.01 * np.sin(2 * np.pi * 6.0 * t) * np.clip((t - 0.12) / 0.2, 0, 1)
    x = pulse(f * vib, n, 0.125) * 0.6 + pulse(f * vib * 1.004, n, 0.25) * 0.4
    return lp(x, 4200) * env_adsr(n, 0.006, 0.08, 0.75, 0.12) * vel


def inst_tremolo(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Tension stem: bowed tremolo (saw with 12 Hz amplitude flutter)."""
    n = secs(dur + 0.4)
    t = np.arange(n) / SR
    x = (saw(f, n) + saw(f * 1.005, n)) * 0.5
    x = lp(x, 2200)
    trem = 0.55 + 0.45 * np.abs(np.sin(2 * np.pi * 6.0 * t))
    return x * trem * env_adsr(n, 0.12, 0.2, 0.85, 0.35) * vel


def inst_kick(f: float, dur: float, vel: float, rng) -> np.ndarray:
    n = secs(0.4)
    x = sine(glide(150, 42, n, 4.0), n) * env_perc(n, 0.001, 0.32)
    x += lp(noise(n, rng), 1500) * env_perc(n, 0.0005, 0.012) * 0.4
    return soft_clip(x * 1.2, 1.3) * vel


def inst_snare(f: float, dur: float, vel: float, rng) -> np.ndarray:
    n = secs(0.3)
    body = tri(glide(230, 160, n), n) * env_perc(n, 0.001, 0.08) * 0.5
    sn = bp(crunchy_noise(n, 14000, rng), 1200, 9000) * env_perc(n, 0.001, 0.2)
    return (body + sn) * vel


def inst_hat(f: float, dur: float, vel: float, rng) -> np.ndarray:
    n = secs(0.08)
    return hp(noise(n, rng), 7000) * env_perc(n, 0.0005, 0.05) * vel


def inst_tom(f: float, dur: float, vel: float, rng) -> np.ndarray:
    n = secs(0.6)
    x = sine(glide(f * 1.6, f, n, 3.0), n) * env_perc(n, 0.001, 0.45)
    x += lp(noise(n, rng), 900) * env_perc(n, 0.001, 0.05) * 0.3
    return x * vel


def inst_heartbeat(f: float, dur: float, vel: float, rng) -> np.ndarray:
    n = secs(0.35)
    x = sine(glide(70, 40, n, 2.0), n) * env_perc(n, 0.004, 0.25)
    return lp(x, 300) * vel


def inst_drip(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Water drip in the crypt (pitched sine blip)."""
    n = secs(0.2)
    x = sine(glide(f * 1.9, f, n, 4.0), n) * env_perc(n, 0.001, 0.12)
    return x * vel


def inst_gong(f: float, dur: float, vel: float, rng) -> np.ndarray:
    n = secs(4.0)
    x = fm(f, 1.4, glide(3.5, 0.3, n), n) * env_perc(n, 0.002, 3.8)
    x += sine(f * 0.5, n) * env_perc(n, 0.01, 3.0) * 0.5
    return x * vel


def inst_brass(f: float, dur: float, vel: float, rng) -> np.ndarray:
    """Low brass stab for stings: saws with a filter that opens on attack."""
    n = secs(dur + 0.4)
    x = (saw(f, n) + saw(f * 1.003, n) + saw(f * 0.997, n)) / 3
    x = sweep_filter(x, np.concatenate([glide(400, 2600, secs(0.08)), glide(2600, 900, n - secs(0.08), 2.0)]), "low", 1.1,
                     block=256)
    return x * env_adsr(n, 0.02, 0.2, 0.75, 0.4) * vel


INSTRUMENTS = {
    "pluck": inst_pluck, "musicbox": inst_musicbox, "pad": inst_pad, "choir": inst_choir, "organ": inst_organ,
    "bass": inst_bass, "sawbass": inst_saw_bass, "lead": inst_lead, "plead": inst_pulse_lead,
    "trem": inst_tremolo, "kick": inst_kick, "snare": inst_snare, "hat": inst_hat, "tom": inst_tom,
    "heart": inst_heartbeat, "drip": inst_drip, "gong": inst_gong, "brass": inst_brass,
}


def render_events(song: Song, events: list, seed: int, loop: bool) -> np.ndarray:
    """events: (beat, length_beats, note|Hz, instrument, velocity, pan[-1..1]). Returns stereo (2, n)."""
    rng = np.random.default_rng(seed)
    reps = 3 if loop else 1
    n = secs(song.length * reps + (0 if loop else 6.0))
    out = np.zeros((2, n))
    cache: dict = {}
    for rep in range(reps):
        for beat, length, note, inst, vel, pan in events:
            f = note_hz(note) if isinstance(note, str) else float(note)
            dur = length * song.spb
            key = (inst, round(f, 3), round(dur, 4), round(vel, 3))
            if key not in cache or inst in ("snare", "hat", "kick", "drip"):
                cache[key] = INSTRUMENTS[inst](f, dur, vel, rng)
            x = cache[key]
            t0 = song.beat_t(beat) + rep * song.length
            gl, gr = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
            i = secs(t0)
            k = min(len(x), n - i)
            if k > 0:
                out[0, i:i + k] += x[:k] * gl
                out[1, i:i + k] += x[:k] * gr
    return out


def stereo_reverb(x: np.ndarray, wet: float, length: float, brightness: float, seed: int) -> np.ndarray:
    ir = ir_room(length, brightness, seed, stereo=True)
    mono_send = (x[0] + x[1]) * 0.5
    wl = signal.fftconvolve(mono_send, ir[0])[: x.shape[1]]
    wr = signal.fftconvolve(mono_send, ir[1])[: x.shape[1]]
    return x + np.stack([wl, wr]) * wet


def stereo_echo(x: np.ndarray, song: Song, beats: float, fb: float, mix: float) -> np.ndarray:
    """Ping-pong echo synced to the tempo."""
    d = secs(song.beat_t(beats))
    out = x.copy()
    tap_l, tap_r = x[0].copy(), x[1].copy()
    for k in range(6):
        tap_l, tap_r = (lp(np.concatenate([np.zeros(d), tap_r])[: x.shape[1]], 3000, 1) * fb,
                        lp(np.concatenate([np.zeros(d), tap_l])[: x.shape[1]], 3000, 1) * fb)
        out[0] += tap_l * mix
        out[1] += tap_r * mix
    return out


def finish_loop(song: Song, x: np.ndarray) -> np.ndarray:
    """Keep the middle repetition (tails of the previous pass wrap into the start)."""
    n = secs(song.length)
    return x[:, n:2 * n]


def master(x: np.ndarray, peak_db: float) -> np.ndarray:
    x = soft_clip(x * 1.05, 1.1)
    m = np.max(np.abs(x))
    return x / m * 10 ** (peak_db / 20)


# ---- Shared harmony -----------------------------------------------------------------------------
# Leitmotif "Forge" in D minor:  D5 . F5 E5 | D5 . C#5 . | D5 . A4 . | Bb4 A4 G4 A4
# Floor progression (16 bars, two per chord):
#   Dm  Dm  Bb  Bb  Gm  Gm  A   A   | Dm  Dm  F   F   Gm  Bb  A(sus4)  A
CHORDS = {
    "Dm": ["D", "F", "A"], "Bb": ["Bb", "D", "F"], "Gm": ["G", "Bb", "D"], "A": ["A", "C#", "E"],
    "F": ["F", "A", "C"], "Asus": ["A", "D", "E"], "C": ["C", "E", "G"], "Eb": ["Eb", "G", "Bb"],
    "Dsus": ["D", "G", "A"], "D": ["D", "F#", "A"], "Gm/D": ["D", "G", "Bb"], "Bbmaj7": ["Bb", "D", "A"],
}
FLOOR_PROG = ["Dm", "Dm", "Bb", "Bb", "Gm", "Gm", "A", "A", "Dm", "Dm", "F", "F", "Gm", "Bb", "Asus", "A"]
BASS_ROOT = {"Dm": "D", "Bb": "Bb", "Gm": "G", "A": "A", "F": "F", "Asus": "A", "C": "C", "Eb": "Eb",
             "Dsus": "D", "D": "D", "Gm/D": "D", "Bbmaj7": "Bb"}


def chord_notes(ch: str, octave: int) -> list[str]:
    names = CHORDS[ch]
    out = []
    last = -1
    semis = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6, "G": 7,
             "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}
    o = octave
    for nm in names:
        s = semis[nm]
        if s <= last:
            o += 1
        last = s
        out.append(f"{nm}{o}")
    return out


# ---- Floor music: three sample-locked stems at 100 BPM, 16 bars (38.4 s) -------------------------

def floor_song() -> Song:
    return Song(100, 16)


def floor_base_events(song: Song) -> list:
    ev = []
    rng = np.random.default_rng(21)
    arp_shape = [0, 1, 2, 1, 2, 0, 1, 2]  # eighth-note broken chord
    for bar, ch in enumerate(FLOOR_PROG):
        b0 = bar * 4
        # sub bass: whole-bar roots, low and soft
        ev.append((b0, 4, BASS_ROOT[ch] + "2", "bass", 0.42, 0.0))
        # pad: chord in octave 3, two bars sustained (re-struck each bar for the move to new chords)
        if bar % 2 == 0 or FLOOR_PROG[bar] != FLOOR_PROG[bar - 1]:
            span = 8 if (bar + 1 < 16 and FLOOR_PROG[bar + 1] == ch) else 4
            for k, nt in enumerate(chord_notes(ch, 3)):
                ev.append((b0, span, nt, "pad", 0.13, -0.4 + 0.4 * k))
        # harp arpeggio, sparse in the first half, full in the second
        notes = chord_notes(ch, 4)
        for i, idx in enumerate(arp_shape):
            if bar < 8 and i % 2 == 1:
                continue
            vel = 0.2 if i % 2 == 0 else 0.13
            ev.append((b0 + i * 0.5, 0.5, notes[idx], "pluck", vel, 0.35 if i % 2 else -0.15))
        # drips: a few random water drops
        if rng.random() < 0.45:
            ev.append((b0 + rng.integers(0, 8) * 0.5 + 0.25, 0.1, float(rng.choice([1180, 1320, 1480, 1580])),
                       "drip", 0.1, float(rng.uniform(-0.8, 0.8))))
    # leitmotif on the flute in bars 9-16 (beats 32..63)
    motif = [("D5", 1.5), ("F5", 0.5), ("E5", 2.0), ("D5", 1.5), ("C#5", 0.5), ("D5", 2.0),
             ("A4", 2.0), ("F4", 1.0), ("G4", 1.0), ("A4", 4.0),
             ("D5", 1.5), ("F5", 0.5), ("G5", 2.0), ("F5", 1.0), ("E5", 1.0), ("D5", 2.0),
             ("Bb4", 1.0), ("A4", 1.0), ("G4", 1.0), ("E4", 1.0), ("A4", 4.0)]
    beat = 32.0
    for nt, ln in motif:
        ev.append((beat, ln * 0.95, nt, "lead", 0.3, 0.1))
        beat += ln
    return ev


def floor_tension_events(song: Song) -> list:
    """Layer faded in by the Judge's predicted difficulty: bowed tremolo, heartbeat, high pulse."""
    ev = []
    for bar, ch in enumerate(FLOOR_PROG):
        b0 = bar * 4
        root = BASS_ROOT[ch]
        # low tremolo strings on root + fifth/semitone clash
        ev.append((b0, 4, root + "3", "trem", 0.2, -0.5))
        clash = {"Dm": "Eb4", "Bb": "A3", "Gm": "Ab3", "A": "Bb3", "F": "E4", "Asus": "Bb3"}[ch]
        if bar % 2 == 1:
            ev.append((b0, 4, clash, "trem", 0.1, 0.5))
        # heartbeat: lub-dub on beat 1
        ev.append((b0, 0.25, 60, "heart", 0.55, 0.0))
        ev.append((b0 + 0.4, 0.25, 55, "heart", 0.38, 0.0))
        # ticking 8th-note pulse on the fifth, high and dry
        fifth = {"Dm": "A5", "Bb": "F5", "Gm": "D5", "A": "E5", "F": "C6", "Asus": "E5"}[ch]
        for i in range(8):
            ev.append((b0 + i * 0.5, 0.18, fifth, "plead", 0.06 if i % 2 else 0.09, 0.45 if i % 2 else -0.45))
    return ev


def floor_combat_events(song: Song) -> list:
    """Combat layer: drums, driving saw bass and stabs; cross-faded in while enemies are aggroed."""
    ev = []
    for bar, ch in enumerate(FLOOR_PROG):
        b0 = bar * 4
        root = BASS_ROOT[ch]
        # drums
        for b in (0, 1.5, 2.5) if bar % 2 else (0, 2, 2.75):
            ev.append((b0 + b, 0.25, 0, "kick", 0.9, 0.0))
        for b in (1, 3):
            ev.append((b0 + b, 0.25, 0, "snare", 0.55, 0.05))
        for i in range(8):
            ev.append((b0 + i * 0.5, 0.1, 0, "hat", 0.22 if i % 2 else 0.32, 0.3))
        if bar % 4 == 3:  # tom fill into the next phrase
            for k, b in enumerate((3.0, 3.25, 3.5, 3.75)):
                ev.append((b0 + b, 0.25, [140, 120, 100, 82][k], "tom", 0.6, -0.4 + 0.25 * k))
        # galloping saw bass: 8th + two 16ths
        for beat in range(4):
            for off, ln in ((0.0, 0.5), (0.5, 0.25), (0.75, 0.25)):
                nt = root + ("2" if root not in ("A", "Bb") else "1")
                if off == 0.75 and beat == 3:
                    nt = root + "3" if root in ("D", "F") else nt
                ev.append((b0 + beat + off, ln * 0.9, nt, "sawbass", 0.42, 0.0))
        # stabs on the off-beat
        notes = chord_notes(ch, 4)
        for b in (0.5, 2.5) if bar % 2 == 0 else (0.5, 1.5, 3.5):
            for k, nt in enumerate(notes):
                ev.append((b0 + b, 0.3, nt, "plead", 0.09, -0.3 + 0.3 * k))
    # urgent counter-line on the last 4 bars (answers the leitmotif an octave up)
    line = ["A5", "G5", "F5", "E5", "F5", "E5", "D5", "C#5", "D5", "E5", "F5", "G5", "A5", "Bb5", "A5", "E5"]
    for i, nt in enumerate(line):
        ev.append((48 + i, 0.9, nt, "plead", 0.16, 0.2))
    return ev


# ---- Boss music: 132 BPM, 16 bars, D phrygian (Eb) -----------------------------------------------

BOSS_PROG = ["Dm", "Dm", "Eb", "Eb", "Dm", "Dm", "C", "Bb", "Dm", "Dm", "Eb", "Eb", "Bb", "C", "A", "A"]


def boss_events(song: Song) -> list:
    ev = []
    for bar, ch in enumerate(BOSS_PROG):
        b0 = bar * 4
        root = BASS_ROOT[ch]
        # organ chords (whole bar) + choir every other bar
        for k, nt in enumerate(chord_notes(ch, 3)):
            ev.append((b0, 3.9, nt, "organ", 0.13, -0.3 + 0.3 * k))
        if bar % 2 == 0:
            for k, nt in enumerate(chord_notes(ch, 4)):
                ev.append((b0, 7.8, nt, "choir", 0.13, -0.5 + 0.5 * k))
        # pounding drums: kick on every beat, snare on 2 & 4, 16th hats
        for b in range(4):
            ev.append((b0 + b, 0.25, 0, "kick", 0.95, 0.0))
        ev.append((b0 + 2.5, 0.25, 0, "kick", 0.7, 0.0))
        for b in (1, 3):
            ev.append((b0 + b, 0.25, 0, "snare", 0.7, 0.0))
        for i in range(16):
            ev.append((b0 + i * 0.25, 0.05, 0, "hat", 0.25 if i % 4 == 0 else 0.13, 0.35))
        if bar % 4 == 3:
            for k in range(8):
                ev.append((b0 + 2 + k * 0.25, 0.25, [150, 140, 125, 115, 100, 92, 82, 75][k], "tom", 0.6, -0.5 + k * 0.14))
        # bass: driving 8ths
        oct_ = "1" if root in ("A", "Bb", "C") else "2"
        for i in range(8):
            ev.append((b0 + i * 0.5, 0.45, root + oct_, "sawbass", 0.5, 0.0))
        if bar in (0, 8):
            ev.append((b0, 1, 73.4, "gong", 0.55, 0.0))
    # the leitmotif, now on a screaming pulse lead (bars 5-8 and 13-16)
    motif = [("D5", 1.5), ("F5", 0.5), ("Eb5", 2.0), ("D5", 1.5), ("C#5", 0.5), ("D5", 2.0),
             ("A5", 1.0), ("G5", 1.0), ("F5", 1.0), ("Eb5", 1.0), ("D5", 4.0)]
    for start in (16.0, 48.0):
        beat = start
        for nt, ln in motif:
            ev.append((beat, ln * 0.92, nt, "plead", 0.27, 0.1))
            ev.append((beat, ln * 0.92, nt.replace("5", "4"), "plead", 0.12, -0.1))
            beat += ln
    return ev


# ---- Menu music: 72 BPM, 16 bars (53.3 s), music box + pad + flute -------------------------------

MENU_PROG = ["Dm", "Dm", "Bbmaj7", "Bbmaj7", "Gm", "Gm", "Asus", "A", "Dm", "Dm", "F", "F", "Gm", "Bb", "Asus", "Dm"]


def menu_events(song: Song) -> list:
    ev = []
    arp = [0, 1, 2, 1]
    for bar, ch in enumerate(MENU_PROG):
        b0 = bar * 4
        ev.append((b0, 4, BASS_ROOT[ch] + "2", "bass", 0.33, 0.0))
        for k, nt in enumerate(chord_notes(ch, 3)):
            ev.append((b0, 4, nt, "pad", 0.12, -0.45 + 0.45 * k))
        notes = chord_notes(ch, 5)
        for i in range(8):
            ev.append((b0 + i * 0.5, 0.5, notes[arp[i % 4]], "musicbox", 0.12 if i % 2 else 0.17, 0.35 if i % 2 else -0.35))
    motif = [("D5", 1.5), ("F5", 0.5), ("E5", 2.0), ("D5", 1.5), ("C#5", 0.5), ("D5", 2.0),
             ("A4", 2.0), ("F4", 1.0), ("G4", 1.0), ("A4", 4.0),
             ("D5", 1.5), ("F5", 0.5), ("G5", 2.0), ("F5", 1.0), ("E5", 1.0), ("D5", 2.0),
             ("Bb4", 1.0), ("A4", 1.0), ("G4", 1.0), ("E4", 1.0), ("D4", 4.0)]
    for start in (16.0,):
        beat = start
        for nt, ln in motif:
            ev.append((beat, ln * 0.95, nt, "lead", 0.26, 0.0))
            beat += ln
    return ev


# ---- Stings (one-shot, music bus) ---------------------------------------------------------------

def sting_victory() -> np.ndarray:
    """Run complete: the leitmotif resolved into D major, brass and bells."""
    song = Song(96, 4)
    ev = []
    line = [("D4", 0.5), ("F#4", 0.5), ("A4", 0.5), ("D5", 1.5), ("C#5", 0.5), ("D5", 0.5), ("E5", 0.5), ("F#5", 3.0)]
    beat = 0.0
    for nt, ln in line:
        ev.append((beat, ln * 0.95, nt, "brass", 0.35, 0.0))
        ev.append((beat, ln * 0.95, nt, "plead", 0.12, 0.2))
        beat += ln
    for k, nt in enumerate(chord_notes("D", 3) + ["D5"]):
        ev.append((4.0, 6.0, nt, "pad", 0.16, -0.5 + k * 0.33))
        ev.append((4.0, 4.0, nt, "brass", 0.14, 0.4 - k * 0.25))
    ev.append((4.0, 4, "D2", "bass", 0.5, 0.0))
    ev.append((4.0, 1, 73.4, "gong", 0.4, 0.0))
    for k, nt in enumerate(["D6", "F#6", "A6", "D7"]):
        ev.append((4.0 + k * 0.25, 1.5, nt, "musicbox", 0.18, -0.3 + k * 0.2))
    x = render_events(song, ev, 31, loop=False)
    return stereo_reverb(x, 0.35, 2.6, 4200, 31)


def sting_defeat() -> np.ndarray:
    """Hero falls: low brass descent and a tolling bell."""
    song = Song(70, 3)
    ev = [(0.0, 1.0, "A3", "brass", 0.3, 0.0), (1.0, 1.0, "F3", "brass", 0.3, 0.0),
          (2.0, 3.0, "D3", "brass", 0.32, 0.0), (2.0, 3.0, "D2", "bass", 0.5, 0.0),
          (2.0, 1.0, 73.4, "gong", 0.45, 0.0)]
    for k, nt in enumerate(chord_notes("Dm", 3)):
        ev.append((2.0, 3.5, nt, "pad", 0.12, -0.4 + 0.4 * k))
    x = render_events(song, ev, 32, loop=False)
    return stereo_reverb(x, 0.4, 2.8, 3000, 32)


def sting_ppo() -> np.ndarray:
    """Calibration done, the adaptive AI takes over: a rising 'forging' arpeggio with a digital shimmer."""
    song = Song(120, 4)
    ev = []
    notes = ["D4", "A4", "D5", "F5", "A5", "D6", "E6", "A6"]
    for i, nt in enumerate(notes):
        ev.append((i * 0.25, 0.4, nt, "plead", 0.18, -0.6 + i * 0.17))
        ev.append((i * 0.25, 1.2, nt, "musicbox", 0.12, 0.6 - i * 0.17))
    for k, nt in enumerate(chord_notes("Dsus", 3)):
        ev.append((2.0, 4.0, nt, "pad", 0.17, -0.4 + 0.4 * k))
    ev.append((2.0, 4.0, "D2", "bass", 0.45, 0.0))
    ev.append((2.0, 1.0, 146.8, "gong", 0.3, 0.0))
    x = render_events(song, ev, 33, loop=False)
    x = stereo_echo(x, song, 0.75, 0.4, 0.5)
    return stereo_reverb(x, 0.35, 2.2, 5000, 33)


def sting_boss() -> np.ndarray:
    """Final Boss floor banner: gong, low brass cluster, choir swell."""
    song = Song(60, 4)
    ev = [(0.0, 1.0, 55.0, "gong", 0.6, 0.0), (0.0, 3.0, "D2", "brass", 0.35, -0.2), (0.0, 3.0, "A2", "brass", 0.3, 0.2),
          (0.0, 3.0, "Eb3", "brass", 0.22, 0.0), (0.0, 4.0, "D1", "bass", 0.55, 0.0)]
    for k, nt in enumerate(["D4", "Eb4", "A4"]):
        ev.append((0.5, 3.5, nt, "choir", 0.16, -0.5 + 0.5 * k))
    x = render_events(song, ev, 34, loop=False)
    return stereo_reverb(x, 0.45, 3.2, 3000, 34)


def build_music() -> None:
    song = floor_song()
    stems = {
        "floor_calm": (floor_base_events(song), 0.45, 2.4, 4200, -3.0),
        "floor_tension": (floor_tension_events(song), 0.35, 2.4, 3800, -1.0),
        "floor_combat": (floor_combat_events(song), 0.2, 1.6, 5000, -2.5),
    }
    # Stems share one gain stage so their relative balance survives (they play together).
    rendered = {}
    for name, (ev, wet, ln, br, _) in stems.items():
        x = render_events(song, ev, {"floor_calm": 1, "floor_tension": 2, "floor_combat": 3}[name], loop=True)
        if name == "floor_calm":
            x = stereo_echo(x, song, 0.75, 0.35, 0.3)
        x = stereo_reverb(x, wet, ln, br, 40)
        rendered[name] = finish_loop(song, x)
    peak = max(np.max(np.abs(r)) for r in rendered.values())
    for name, x in rendered.items():
        x = soft_clip(x / peak * 0.9, 1.05) * 10 ** (stems[name][4] / 20) / 0.9
        write_ogg(OUT / "music" / f"{name}.ogg", x)
        print(f"  music/{name}.ogg  {x.shape[1] / SR:.1f}s loop")

    boss = Song(132, 16)
    x = render_events(boss, boss_events(boss), 50, loop=True)
    x = finish_loop(boss, stereo_reverb(x, 0.3, 2.6, 4200, 50))
    write_ogg(OUT / "music" / "boss.ogg", master(x, -1.5))
    print(f"  music/boss.ogg  {x.shape[1] / SR:.1f}s loop")

    menu = Song(72, 16)
    x = render_events(menu, menu_events(menu), 60, loop=True)
    x = stereo_echo(x, menu, 0.75, 0.35, 0.25)
    x = finish_loop(menu, stereo_reverb(x, 0.5, 3.0, 4000, 60))
    write_ogg(OUT / "music" / "menu.ogg", master(x, -2.0))
    print(f"  music/menu.ogg  {x.shape[1] / SR:.1f}s loop")

    for name, fn in (("sting_victory", sting_victory), ("sting_defeat", sting_defeat),
                     ("sting_ppo", sting_ppo), ("sting_boss", sting_boss)):
        x = fn()
        a = np.max(np.abs(x), axis=0)
        idx = np.nonzero(a > np.max(a) * 10 ** (-62 / 20))[0]
        x = x[:, : idx[-1] + secs(0.05)]
        x[:, -secs(0.05):] *= np.linspace(1, 0, secs(0.05))
        write_ogg(OUT / "music" / f"{name}.ogg", master(x, -1.5))
        print(f"  music/{name}.ogg  {x.shape[1] / SR:.1f}s")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--only", choices=["sfx", "music", "ambience"])
    ap.add_argument("--names", nargs="*", help="with --only sfx: just these sounds")
    args = ap.parse_args()
    if args.only in (None, "sfx"):
        print("Sound effects:")
        build_sfx(set(args.names) if args.names else None)
    if args.only in (None, "ambience"):
        print("Ambience:")
        build_ambience()  # plain .wav, no ffmpeg needed
    if args.only in (None, "music"):
        print("Music:")
        build_music()


if __name__ == "__main__":
    main()
