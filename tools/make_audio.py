#!/usr/bin/env python3
"""Synthesise every game sound into audio/<name>.wav (numpy only, deterministic).

Loops are built circularly: events wrap around the buffer and all filters and
reverbs are applied in the FFT domain, so the wrap point is seamless.
Usage: python3 tools/make_audio.py [name ...]
"""
import os
import sys
import wave
import zlib

import numpy as np

SR = 22050
MSR = 32000  # music loops
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio")
PEAK = 10 ** (-3.0 / 20.0)
TAU = 2 * np.pi

ONE_SHOTS = {}
LOOPS = {}
rng = np.random.default_rng(0)


def shot(fn):
    ONE_SHOTS[fn.__name__] = fn
    return fn


def loop(sr=SR):
    def deco(fn):
        LOOPS[fn.__name__] = (fn, sr)
        return fn
    return deco


# ---------------------------------------------------------------- primitives

def T(dur, sr=SR):
    return np.arange(int(round(dur * sr))) / sr


def noise(n):
    return rng.standard_normal(int(n)) * 0.33


def env(dur, attack=0.003, decay=0.1, sr=SR):
    t = T(dur, sr)
    e = np.minimum(t / max(attack, 1e-4), 1.0) * np.exp(-np.maximum(t - attack, 0) / decay)
    fade = min(len(t), int(0.008 * sr))
    e[-fade:] *= np.linspace(1, 0, fade)
    return e


def gate(dur, attack=0.01, release=0.05, sr=SR):
    t = T(dur, sr)
    return np.clip(t / attack, 0, 1) * np.clip((dur - t) / release, 0, 1)


def _apply(x, response, sr, circular):
    n = len(x)
    m = n if circular else 1 << int(np.ceil(np.log2(n + sr // 2)))
    f = np.fft.rfftfreq(m, 1.0 / sr)
    return np.fft.irfft(np.fft.rfft(x, m) * response(f), m)[:n]


def _butter(s, order):
    h = np.ones_like(s)
    for k in range(order):
        h /= s - np.exp(1j * np.pi * (2 * k + order + 1) / (2 * order))
    return h


def lp(x, fc, order=2, sr=SR, circ=False):
    return _apply(x, lambda f: _butter(1j * f / fc, order), sr, circ)


def hp(x, fc, order=2, sr=SR, circ=False):
    return _apply(x, lambda f: _butter(fc / (1j * np.maximum(f, 1e-3)), order), sr, circ)


def bp(x, lo, hi, order=2, sr=SR, circ=False):
    return hp(lp(x, hi, order, sr, circ), lo, order, sr, circ)


def reso(x, f0, q, sr=SR, circ=False):
    def h(f):
        r = f / f0
        return (1j * r / q) / (1 - r * r + 1j * r / q)
    return _apply(x, h, sr, circ)


def reverb(x, decay=0.3, wet=0.2, sr=SR, circ=False, tone=4000.0):
    ir_t = T(min(decay * 4, 2.0), sr)
    ir = noise(len(ir_t)) * np.exp(-ir_t / decay)
    ir = lp(ir, tone, 2, sr)
    ir[: int(0.012 * sr)] = 0
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    n = len(x) if circ else len(x) + len(ir)
    dry = np.zeros(n)
    dry[: len(x)] = x
    irr = np.zeros(n)
    np.add.at(irr, np.arange(len(ir)) % n, ir)
    w = np.fft.irfft(np.fft.rfft(dry) * np.fft.rfft(irr), n)
    out = dry + w * wet
    if not circ:
        fade = int(0.05 * sr)
        out[-fade:] *= np.linspace(1, 0, fade)
    return out


def phase(freq, sr=SR):
    return TAU * np.cumsum(freq) / sr


def osc(freq, dur, kind="sine", sr=SR, harm=24):
    """Band-limited oscillator; freq may be a scalar or a per-sample array."""
    n = int(round(dur * sr))
    f = np.broadcast_to(np.asarray(freq, float), (n,))
    ph = phase(f, sr)
    if kind == "sine":
        return np.sin(ph)
    out = np.zeros(n)
    top = f.max()
    for k in range(1, harm + 1):
        if k * top > sr * 0.45:
            break
        if kind == "square" and k % 2 == 0:
            continue
        out += np.sin(k * ph) / k
    return out * 0.7


def mix(*parts):
    """Mix (signal, start_seconds) pairs into one buffer."""
    parts = [(s, int(round(at * SR))) for s, at in parts]
    out = np.zeros(max(a + len(s) for s, a in parts))
    for s, a in parts:
        out[a: a + len(s)] += s
    return out


def put(buf, sig, start, gain=1.0):
    """Circular add."""
    np.add.at(buf, (int(start) + np.arange(len(sig))) % len(buf), sig * gain)


def modal(freqs, amps, decays, dur, sr=SR):
    t = T(dur, sr)
    out = sum(a * np.sin(TAU * f * t + rng.uniform(0, TAU)) * np.exp(-t / d)
              for f, a, d in zip(freqs, amps, decays) if f < sr * 0.45)
    out[: 20] *= np.linspace(0, 1, 20)
    return out


def formant_voice(f0, f1, f2, f3, amp, sr=SR, breath=0.05, top=3800.0):
    """Additive vocal synth; all arguments are per-sample curves."""
    n = len(amp)
    f0 = np.broadcast_to(f0, (n,))
    ph = phase(f0, sr)
    out = np.zeros(n)
    for k in range(1, int(top / f0.min()) + 1):
        fk = k * f0
        g = (1.0 / (1 + ((fk - f1) / 90.0) ** 2) + 0.6 / (1 + ((fk - f2) / 120.0) ** 2)
             + 0.25 / (1 + ((fk - f3) / 180.0) ** 2) + 0.02)
        out += g * np.sin(k * ph) / k ** 0.3
    return (out + noise(n) * breath) * amp


VOWELS = [(730, 1090, 2440), (570, 840, 2410), (530, 1840, 2480), (270, 2290, 3010), (440, 1020, 2240), (660, 1720, 2410)]


def chatter(n, sr, count, circ=True, top=2400.0):
    buf = np.zeros(n)
    for _ in range(count):
        dur = rng.uniform(0.08, 0.28)
        t = T(dur, sr)
        f0 = rng.uniform(95, 250)
        v = VOWELS[rng.integers(len(VOWELS))]
        curve = f0 * (1 + rng.uniform(-0.15, 0.15) * t / dur)
        sig = formant_voice(curve, v[0], v[1], v[2], np.sin(np.pi * t / dur) ** 2, sr, 0.3, top)
        put(buf, sig, rng.integers(n), rng.uniform(0.2, 1.0))
    buf = lp(buf, 2000, 2, sr, circ)
    return buf / (np.abs(buf).max() + 1e-9)


# ---------------------------------------------------------------- one-shots

@shot
def footstep():
    d = 0.16
    thud = osc(90 * np.exp(-T(d) * 9) + 40, d) * env(d, 0.002, 0.03)
    scuff = bp(noise(len(T(d))), 300, 3200) * env(d, 0.004, 0.035)
    heel = bp(noise(len(T(d))), 1500, 6000) * env(d, 0.001, 0.008)
    return reverb(thud + scuff * 1.4 + heel * 0.7, 0.06, 0.12)


@shot
def punch():
    d = 0.28
    body = osc(160 * np.exp(-T(d) * 18) + 48, d) * env(d, 0.001, 0.07)
    smack = bp(noise(len(T(d))), 700, 4500) * env(d, 0.001, 0.022)
    whoosh = bp(noise(len(T(d))), 200, 900) * env(d, 0.001, 0.05)
    return reverb(np.tanh((body + smack * 1.8 + whoosh) * 1.6), 0.07, 0.15)


@shot
def hit():
    d = 0.3
    body = osc(120 * np.exp(-T(d) * 12) + 55, d) * env(d, 0.001, 0.08)
    crack = bp(noise(len(T(d))), 1200, 6000) * env(d, 0.001, 0.012)
    wet = reso(noise(len(T(d))), 520, 3) * env(d, 0.004, 0.05)
    return reverb(np.tanh((body * 1.2 + crack * 1.5 + wet * 1.5) * 1.4), 0.08, 0.15)


@shot
def hurt():
    d = 0.42
    t = T(d)
    f0 = 210 - 90 * t / d + 6 * np.sin(TAU * 27 * t)
    v = formant_voice(f0, 680 - 200 * t / d, 1150, 2500, env(d, 0.015, 0.16), breath=0.25)
    return reverb(np.tanh(v * 1.5), 0.1, 0.12)


@shot
def coin():
    def ting(a):
        return modal([2093 * a, 3136 * a, 4699 * a, 6645 * a], [1, 0.7, 0.4, 0.25], [0.16, 0.1, 0.07, 0.04], 0.4)
    click = hp(noise(400), 3000) * np.exp(-np.arange(400) / 60)
    return reverb(mix((ting(1.0), 0), (ting(1.26) * 0.8, 0.07), (click, 0), (click * 0.6, 0.07)), 0.12, 0.12, tone=8000)


@shot
def pickup():
    d = 0.22
    t = T(d)
    up = osc(420 + 900 * (t / d) ** 0.7, d) + 0.35 * osc(840 + 1800 * (t / d) ** 0.7, d)
    rustle = bp(noise(len(t)), 2000, 7000) * env(d, 0.01, 0.03)
    return reverb(up * gate(d, 0.01, 0.1) * 0.7 + rustle, 0.12, 0.18)


def clunk(f, d=0.3, ring=0.06):
    m = modal([f, f * 2.31, f * 3.87, f * 6.1], [1, 0.6, 0.35, 0.2], [ring, ring * 0.7, ring * 0.5, ring * 0.3], d)
    return m + bp(noise(len(m)), 500, 4000) * env(d, 0.001, 0.015) * 1.5


@shot
def door():
    d = 0.55
    t = T(d)
    creak_f = 190 + 90 * np.sin(TAU * 2.2 * t) + 25 * np.sin(TAU * 31 * t)
    creak = reso(osc(creak_f, d, "saw"), 1100, 4) * np.sin(np.pi * t / d) ** 2
    return reverb(mix((clunk(420, 0.12, 0.02) * 0.6, 0), (creak * 0.8, 0.06), (clunk(110), 0.55)), 0.15, 0.2)


@shot
def door_locked():
    parts = [(clunk(f, 0.14, 0.025) * g, at) for f, g, at in
             [(330, 1.0, 0), (360, 0.8, 0.09), (300, 0.9, 0.2), (340, 0.7, 0.28)]]
    return reverb(mix(*parts), 0.1, 0.18)


@shot
def glass():
    d = 1.1
    crash_n = hp(noise(len(T(d))), 2500) * env(d, 0.001, 0.09)
    out = [(crash_n * 1.6, 0.0)]
    for _ in range(45):
        f = rng.uniform(2200, 8500)
        at = rng.uniform(0, 0.1) if rng.random() < 0.5 else rng.uniform(0.1, 0.75) ** 1.3
        out.append((modal([f, f * 1.47], [1, 0.5], [rng.uniform(0.015, 0.09), 0.02], 0.25)
                    * rng.uniform(0.1, 0.5) * np.exp(-at * 2.2), at))
    return reverb(mix(*out), 0.18, 0.18, tone=9000)


def horn_tone(freqs, d, cutoff):
    t = T(d)
    sig = 0
    for f in freqs:
        sig = sig + osc(f * (1 + 0.002 * np.sin(TAU * 5 * t)), d, "saw", harm=30) + osc(f * 1.006, d, "square")
    sig = np.tanh(sig * 1.2)
    return (lp(sig, cutoff) + reso(sig, cutoff * 0.7, 3) * 0.6) * gate(d, 0.015, 0.06)


@shot
def horn():
    return reverb(horn_tone([415, 523], 0.7, 3200), 0.12, 0.1)


@shot
def horn_bus():
    a = horn_tone([155, 196], 0.45, 1600)
    b = horn_tone([155, 196], 0.85, 1600)
    return reverb(mix((a, 0), (b, 0.55)), 0.2, 0.14)


@shot
def crash():
    d = 1.6
    n = len(T(d))
    boom = osc(95 * np.exp(-T(d) * 4) + 30, d) * env(d, 0.002, 0.3)
    crunch = lp(noise(n), 3500) * env(d, 0.001, 0.16)
    metal = modal([173, 291, 433, 689, 977, 1511, 2203], [1, .9, .8, .6, .5, .35, .2],
                  [.5, .35, .3, .22, .18, .12, .1], d)
    out = [(np.tanh((boom * 1.5 + crunch * 2.5) * 1.5), 0.0), (metal * 0.5, 0.005)]
    for _ in range(25):
        f = rng.uniform(1500, 6500)
        at = rng.uniform(0.05, 0.9)
        out.append((modal([f, f * 1.6], [1, .5], [0.03, 0.015], 0.15) * rng.uniform(.1, .35) * (1 - at), at))
    out.append((clunk(240) * 0.5, 0.16))
    out.append((clunk(380) * 0.3, 0.37))
    return reverb(mix(*out), 0.3, 0.2)


@shot
def vomit():
    d = 1.5
    t = T(d)
    heave = np.zeros(len(t))
    for start, length, g in [(0.0, 0.32, 0.55), (0.42, 0.75, 1.0)]:
        m = (t >= start) & (t < start + length)
        heave[m] = np.sin(np.pi * (t[m] - start) / length) ** 0.8 * g
    f0 = 120 - 30 * t / d + 14 * lp(noise(len(t)), 30) * 8
    f0 = np.clip(f0, 70, 180)
    gargle = 0.6 + 0.4 * np.sin(phase(22 + 8 * np.sin(TAU * 3 * t)))
    voice = formant_voice(f0, 520 + 150 * np.sin(TAU * 4 * t), 900, 2300, heave * gargle, breath=0.6)
    splat = bp(noise(len(t)), 250, 2600) * gate(d, 0.01, 0.2) * np.clip((t - 0.65) * 8, 0, 1) * np.exp(-np.maximum(t - 0.9, 0) / 0.2)
    drops = [(np.tanh(voice * 1.5) + splat * 2.0 * gargle, 0.0)]
    for _ in range(30):
        f = rng.uniform(250, 1200)
        drops.append((osc(f * (1 + 4 * T(0.04)), 0.04) * env(0.04, 0.002, 0.012) * rng.uniform(.1, .4),
                      rng.uniform(0.75, 1.45)))
    return reverb(mix(*drops), 0.12, 0.15)


def bubble(f, d=0.09):
    return osc(f * (1 + 1.3 * T(d) / d), d) * np.sin(np.pi * T(d) / d) ** 2


@shot
def drink():
    parts = []
    for i in range(3):
        at = i * 0.27
        parts.append((bubble(230 + 25 * i, 0.11), at))
        parts.append((reso(noise(len(T(0.1))), 700, 4) * env(0.1, 0.01, 0.03) * 2, at + 0.03))
        parts.append((bubble(480 + 40 * i, 0.05) * 0.4, at + 0.11))
    ahh = bp(noise(len(T(0.4))), 700, 2400) * np.sin(np.pi * T(0.4) / 0.4) ** 2
    parts.append((ahh, 0.85))
    return reverb(mix(*parts), 0.08, 0.15)


@shot
def eat():
    parts = []
    for i, at in enumerate([0.0, 0.26, 0.5, 0.76]):
        for _ in range(14):
            g = bp(noise(len(T(0.02))), 900, rng.uniform(3000, 8000)) * env(0.02, 0.001, 0.004)
            parts.append((g * rng.uniform(.3, 1.2) * (1 - i * .15), at + rng.uniform(0, 0.09)))
        parts.append((lp(noise(len(T(0.14))), 500) * env(0.14, 0.02, 0.04), at + 0.02))
    return reverb(mix(*parts), 0.05, 0.12)


@shot
def ui_click():
    d = 0.07
    return modal([1350, 2710], [1, 0.4], [0.012, 0.006], d) + hp(noise(len(T(d))), 3000) * env(d, 0.001, 0.003)


@shot
def ui_hover():
    d = 0.05
    return osc(880, d) * env(d, 0.006, 0.012) + 0.3 * osc(1760, d) * env(d, 0.006, 0.008)


def bell(f, d, decay):
    return modal([f, f * 2.0, f * 3.01, f * 4.17], [1, 0.45, 0.2, 0.12], [decay, decay * .6, decay * .4, decay * .25], d)


@shot
def success():
    parts = [(bell(f, 0.7 if i == 3 else 0.3, 0.25 if i == 3 else 0.12), i * 0.09)
             for i, f in enumerate([523.25, 659.25, 783.99, 1046.5])]
    return reverb(mix(*parts), 0.25, 0.22, tone=7000)


@shot
def fail():
    parts = []
    for i, f in enumerate([311.1, 293.7, 277.2, 233.1]):
        d = 0.8 if i == 3 else 0.24
        t = T(d)
        vib = 1 + (0.025 * np.sin(TAU * 6 * t) if i == 3 else 0)
        s = lp(osc(f * vib, d, "saw") + osc(f * 1.007 * vib, d, "saw"), 1500) * gate(d, 0.025, 0.12)
        parts.append((s, i * 0.26))
    return reverb(mix(*parts), 0.2, 0.18)


@shot
def busted():
    hit_n = lp(noise(len(T(0.4))), 1200) * env(0.4, 0.001, 0.08)
    parts = [(hit_n * 2 + osc(70 * np.exp(-T(0.4) * 3) + 30, 0.4) * env(0.4, 0.002, 0.15), 0.0)]
    for at, f, d in [(0.05, 196.0, 0.28), (0.38, 155.6, 0.28), (0.71, 130.8, 0.9)]:
        s = sum(osc(f * m, d, "saw") for m in (1.0, 1.006, 0.5, 1.4983))
        parts.append((np.tanh(lp(s, 1400) * 1.4) * gate(d, 0.01, 0.2) * 0.8, at))
    parts.append((horn_tone([880, 1174], 0.18, 3500) * 0.15, 0.05))
    return reverb(mix(*parts), 0.3, 0.2)


@shot
def whistle():
    d = 0.75
    t = T(d)
    pea = np.sin(TAU * 34 * t)
    f = 2750 + 130 * pea
    tone = osc(f, d) + 0.5 * osc(f * 1.07, d) + 0.2 * osc(f * 2, d)
    e = gate(d, 0.02, 0.06) * (1 - 0.95 * ((t > 0.2) & (t < 0.28)))
    e = lp(e, 60)
    return reverb((tone * (0.75 + 0.25 * pea) + reso(noise(len(t)), 2800, 6) * 1.5) * e, 0.15, 0.15, tone=7000)


@shot
def bark():
    def woof(p):
        d = 0.2
        t = T(d)
        f0 = p * (260 + 220 * np.sin(np.pi * np.clip(t / 0.14, 0, 1)) - 500 * t)
        v = formant_voice(f0, 650 + 250 * np.sin(np.pi * t / d), 1300, 2600, env(d, 0.012, 0.07), breath=0.8)
        return np.tanh(v * 2)
    return reverb(mix((woof(1.0), 0), (woof(1.08) * 0.85, 0.27)), 0.12, 0.18)


@shot
def shout():
    d = 0.55
    t = T(d)
    u = np.clip((t - 0.08) / 0.32, 0, 1)
    u = u * u * (3 - 2 * u)  # "o" -> "i"
    f0 = 185 + 75 * np.sin(np.pi * np.clip(t / 0.4, 0, 1)) - 60 * np.clip((t - 0.35) / 0.2, 0, 1) + 3 * np.sin(TAU * 33 * t)
    amp = np.clip(t / 0.025, 0, 1) * np.clip((d - t) / 0.16, 0, 1)
    v = formant_voice(f0, 570 - 270 * u, 840 + 1450 * u, 2500 + 500 * u, amp, breath=0.15)
    v /= np.abs(v).max()
    return reverb(np.tanh(v * 2.5), 0.18, 0.18)


@shot
def bus_doors():
    d = 1.3
    t = T(d)
    n = noise(len(t))
    hiss = bp(n, 1800, 9000) * np.clip(t / 0.02, 0, 1) * np.exp(-t / 0.35)
    body = reso(noise(len(t)), 3400, 2) * np.exp(-t / 0.45) * np.clip(t / 0.05, 0, 1)
    motor = lp(osc(95 + 50 * t / d, d, "saw"), 700) * gate(d, 0.1, 0.2) * 0.12
    s = (hiss * 1.3 + body + motor) * gate(d, 0.005, 0.15)
    return reverb(mix((s, 0.0), (clunk(150) * 0.7, 1.08)), 0.1, 0.12, tone=7000)


@shot
def train_chime():
    return reverb(mix((bell(987.8, 0.9, 0.4), 0.0), (bell(783.99, 1.2, 0.55), 0.38)), 0.35, 0.22, tone=6000)


@shot
def engine_start():
    d = 1.7
    t = T(d)
    crank_env = gate(d, 0.02, 0.05) * (t < 0.75) * (0.4 + 0.6 * np.abs(np.sin(TAU * 5.5 * t)) ** 2)
    crank = (lp(osc(62 + 15 * np.abs(np.sin(TAU * 5.5 * t)), d, "saw"), 900) + bp(noise(len(t)), 300, 2000) * 0.8) * crank_env
    rt = np.maximum(t - 0.75, 0)
    rpm = 34 + 75 * np.exp(-((rt - 0.22) / 0.18) ** 2) + 12 * np.clip(rt * 3, 0, 1)
    run = osc(rpm, d, "saw") + osc(rpm * 0.5, d, "square") * 0.7 + bp(noise(len(t)), 100, 900) * (0.6 + 0.4 * np.sin(phase(rpm)))
    run = lp(np.tanh(run * 1.5), 1300) * np.clip((t - 0.7) * 12, 0, 1) * np.clip((d - t) / 0.4, 0, 1)
    return reverb(crank * 0.8 + run, 0.1, 0.1)


@shot
def car_door():
    thunk = osc(110 * np.exp(-T(0.3) * 10) + 55, 0.3) * env(0.3, 0.001, 0.06) * 1.4
    slap = bp(noise(len(T(0.3))), 200, 2200) * env(0.3, 0.001, 0.035) * 2
    return reverb(mix((thunk + slap, 0.0), (clunk(620, 0.15, 0.015) * 0.35, 0.02)), 0.07, 0.18)


@shot
def ticket():
    parts = [(modal([1760, 3520], [1, 0.2], [0.3, 0.1], 0.12) * gate(0.12, 0.004, 0.02), 0.0)]
    for i in range(14):
        g = bp(noise(len(T(0.022))), 900, 4500) * env(0.022, 0.001, 0.007)
        parts.append((g * 1.6 + osc(190, 0.022, "square") * env(0.022, 0.002, 0.01) * 0.3, 0.17 + i * 0.03))
    parts.append((bp(noise(len(T(0.12))), 2500, 8000) * env(0.12, 0.01, 0.03), 0.62))
    return reverb(mix(*parts), 0.06, 0.1)


# ---------------------------------------------------------------- ambient loops

def cyc(f, dur):
    """Nearest frequency that completes a whole number of cycles in dur."""
    return max(1, round(f * dur)) / dur


def slow(n, sr, rate):
    """Periodic smooth random curve in -1..1."""
    spec = np.zeros(n // 2 + 1, complex)
    k = max(2, int(rate * n / sr))
    spec[1:k] = rng.standard_normal(k - 1) + 1j * rng.standard_normal(k - 1)
    x = np.fft.irfft(spec, n)
    return x / (np.abs(x).max() + 1e-12)


@loop()
def engine():
    d = 2.0
    n = int(d * SR)
    t = T(d)
    out = np.zeros(n)
    jitter = slow(n, SR, 12) * 0.25
    for k in range(1, 41):
        f = 60.0 * k
        g = 1.0 / k ** 0.85 * (1.6 if k in (2, 4) else 1.0)
        p = rng.uniform(0, TAU)
        out += g * np.sin(TAU * f * t + p + jitter * min(k, 8) * 0.3)
        out += g * 0.3 * np.sin(TAU * cyc(f + 1.0, d) * t + p * 2)
        out += g * 0.35 * np.sin(TAU * (f - 30.0) * t + p * 3)
    out /= np.abs(out).max()
    pulse = (0.5 + 0.5 * np.cos(TAU * 60 * t)) ** 4
    grit = bp(noise(n), 200, 2600, circ=True) * pulse
    return np.tanh(out * 2.0 + grit * 0.9)


@loop()
def bus_engine():
    d = 3.0
    n = int(d * SR)
    t = T(d)
    out = np.zeros(n)
    for k in range(1, 30):
        out += np.sin(TAU * 40 * k * t + rng.uniform(0, TAU)) / k ** 0.8
        out += 0.4 * np.sin(TAU * (40 * k - 20) * t + rng.uniform(0, TAU)) / k
    out /= np.abs(out).max()
    clatter = bp(noise(n), 800, 3000, circ=True) * (0.5 + 0.5 * np.cos(TAU * 20 * t)) ** 8
    rumble = lp(noise(n), 150, circ=True)
    whine = np.sin(TAU * cyc(620, d) * t + 2 * np.sin(TAU * 1 * t)) * 0.06
    return np.tanh(out * 1.7 + clatter * 1.3 + rumble * 1.5 + whine) * (1 + 0.08 * slow(n, SR, 5))


@loop()
def siren():
    d = 4.0
    n = int(d * SR)
    t = T(d)
    f = 1050 - 400 * np.cos(TAU * t / 2.0)
    f *= cyc(f.mean(), d) / f.mean()
    ph = phase(f)
    s = np.sin(ph) + 0.5 * np.sin(2 * ph) + 0.33 * np.sin(3 * ph) + 0.18 * np.sin(5 * ph)
    s = np.tanh(s * 1.4)
    s = s + reso(s, 1600, 2, circ=True) * 0.4
    assert len(s) == n
    return reverb(s, 0.1, 0.1, circ=True)


@loop()
def alarm():
    d = 3.0
    t = T(d)
    half = int(t.size / 2)
    f = np.empty(t.size)
    # warble section then two-note pulses, like a cheap car alarm
    f[:half] = 900 + 700 * ((t[:half] * 4) % 1.0)
    f[half:] = np.where((t[half:] * 4) % 1.0 < 0.5, 1300, 980)
    f *= cyc(f.mean(), d) / f.mean()
    ph = phase(f)
    s = np.sin(ph) + 0.4 * np.sin(3 * ph) + 0.2 * np.sin(5 * ph)
    return reverb(np.tanh(s * 1.5), 0.08, 0.1, circ=True)


@loop()
def rain():
    d = 6.0
    n = int(d * SR)
    wash = bp(noise(n), 500, 7500, 1, circ=True) * (1 + 0.15 * slow(n, SR, 1.5))
    low = lp(noise(n), 350, circ=True) * 0.6
    drops = np.zeros(n)
    for _ in range(900):
        f = rng.uniform(900, 4500)
        put(drops, osc(f * (1 + T(0.012) * 30), 0.012) * env(0.012, 0.001, 0.003), rng.integers(n),
            rng.uniform(0.05, 1.0) ** 3)
    return reverb(wash + low + drops * 0.8, 0.1, 0.12, circ=True)


@loop()
def city():
    d = 20.0
    n = int(d * SR)
    t = T(d)
    rumble = lp(noise(n), 180, circ=True) * (1 + 0.35 * slow(n, SR, 0.4)) * 2.2
    road = bp(noise(n), 200, 900, circ=True) * (0.5 + 0.3 * slow(n, SR, 0.3))
    wind = (reso(noise(n), 450, 2.5, circ=True) * np.clip(slow(n, SR, 0.35), 0, 1)
            + reso(noise(n), 780, 4, circ=True) * np.clip(slow(n, SR, 0.3), 0, 1)) * 0.8
    cars = np.zeros(n)
    for i in range(5):
        cd = rng.uniform(2.5, 4.5)
        e = np.sin(np.pi * T(cd) / cd) ** 4
        put(cars, bp(noise(len(e)), 150, rng.uniform(700, 1500)) * e, (i + rng.uniform(0, .6)) / 5 * n, rng.uniform(.4, .9))
    sf = 950 - 250 * np.cos(TAU * cyc(0.3, d) * t)
    sf *= cyc(sf.mean(), d) / sf.mean()
    sir = lp(np.sin(phase(sf)) + 0.3 * np.sin(2 * phase(sf)), 1500, circ=True)
    sir *= np.clip(np.sin(TAU * (t / d - 0.3)), 0, 1) ** 2 * 0.07
    honk = np.zeros(n)
    put(honk, lp(horn_tone([370, 466], 0.25, 1200), 900), 0.71 * n, 0.04)
    far = reverb(sir + honk, 0.7, 0.8, circ=True, tone=2000)
    return rumble + road + wind + cars + far


@loop()
def train_run():
    d = 4.8
    n = int(d * SR)
    t = T(d)
    rumble = lp(noise(n), 220, circ=True) * 2.5 * (1 + 0.15 * slow(n, SR, 3))
    rails = bp(noise(n), 1200, 5000, circ=True) * 0.25
    clack = np.zeros(n)
    for j in range(4):
        for off, g in [(0.0, 1.0), (0.13, 0.85), (0.55, 0.6), (0.68, 0.5)]:
            c = modal([140, 330, 870, 1900], [1, .7, .4, .2], [.04, .025, .015, .008], 0.15)
            c += bp(noise(len(c)), 300, 3000) * env(0.15, 0.001, 0.012) * 2
            put(clack, c, (j * 1.2 + off) * SR, g)
    whine = (np.sin(TAU * cyc(340, d) * t) + 0.5 * np.sin(TAU * cyc(683, d) * t)) * 0.07
    return reverb(rumble + rails + clack * 0.9 + whine, 0.12, 0.15, circ=True)


@loop()
def skid():
    d = 2.0
    n = int(d * SR)
    t = T(d)
    squeal = 0
    for f, g in [(1150, 1.0), (1420, 0.6), (2310, 0.45), (880, 0.35)]:
        fc = cyc(f, d)
        wob = 14 * slow(n, SR, 9) + 3 * slow(n, SR, 40)
        squeal = squeal + g * np.sin(TAU * fc * t + wob)
    hiss = bp(noise(n), 700, 4500, circ=True)
    rub = lp(noise(n), 500, circ=True)
    return np.tanh(squeal * 0.55 * (1 + 0.3 * slow(n, SR, 14)) + hiss * 1.1 + rub * 0.8)


# ---------------------------------------------------------------- music

def midi(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


class Song:
    def __init__(self, bpm, bars):
        self.beat = 60.0 / bpm
        self.beats = bars * 4
        self.n = int(round(self.beats * self.beat * MSR))

    def buf(self):
        return np.zeros(self.n)

    def at(self, beat):
        return int(round(beat / self.beats * self.n))

    def duck(self, depth, release=0.22):
        """Side-chain pumping on every beat."""
        t = np.arange(self.n) / MSR
        since = (t % (self.n / MSR / self.beats))
        return 1 - depth * np.exp(-since / (release * 0.5)) * np.clip(since / 0.004, 0, 1)


def kick(f_hi=150, f_lo=46, decay=0.18):
    d = 0.4
    t = T(d, MSR)
    body = osc(f_lo + (f_hi - f_lo) * np.exp(-t / 0.028), d, sr=MSR) * env(d, 0.002, decay, MSR)
    click = hp(noise(len(t)), 1500, sr=MSR) * env(d, 0.001, 0.003, MSR)
    return np.tanh(body * 1.8 + click * 0.6)


def hat(decay, d=None):
    d = d or decay * 5
    n = len(T(d, MSR))
    return hp(noise(n), 7500, 3, MSR) * env(d, 0.001, decay, MSR) * 1.8


def clap():
    d = 0.3
    t = T(d, MSR)
    e = sum(np.where(t >= a, np.exp(-np.maximum(t - a, 0) / 0.006), 0) for a in (0.0, 0.011, 0.022))
    e = e + np.where(t >= 0.03, np.exp(-np.maximum(t - 0.03, 0) / 0.07), 0)
    return bp(noise(len(t)), 900, 3800, sr=MSR) * e * gate(d, 0.001, 0.05, MSR) * 1.6


def synth(note, dur, cutoff, attack=0.005, decay=1.0, detune=0.006, kind="saw"):
    f = midi(note)
    s = sum(osc(f * (1 + detune * i), dur, kind, MSR, 30) for i in (-1, 0, 1)) / 2.0
    return lp(s, cutoff, 2, MSR) * env(dur, attack, decay, MSR) * gate(dur, attack, 0.02, MSR)


def epiano(note, dur):
    f = midi(note)
    t = T(dur, MSR)
    index = 1.6 * np.exp(-t / 0.35) + 0.25
    s = np.sin(TAU * f * t + index * np.sin(TAU * f * t))
    s += 0.35 * np.sin(TAU * f * 1.003 * t + 0.5 * np.sin(TAU * f * 2 * t))
    s += 0.12 * np.sin(TAU * f * 4 * t) * np.exp(-t / 0.08)
    return s * env(dur, 0.012, dur * 0.55, MSR) * gate(dur, 0.012, 0.15, MSR)


@loop(MSR)
def club():
    s = Song(126, 8)
    b = s.beat
    drums, hats, claps, bass, stabs, pad = (s.buf() for _ in range(6))
    k, ch, oh, cp = kick(), hat(0.018), hat(0.09, 0.22), clap()
    for i in range(32):
        put(drums, k, s.at(i))
        put(hats, oh, s.at(i + 0.5), 0.7)
        for q in (0.0, 0.25, 0.75):
            put(hats, ch, s.at(i + q), 0.45 if q else 0.25)
        if i % 2 == 1:
            put(claps, cp, s.at(i), 0.9)
    for q in range(8):  # fill at the end of the phrase
        put(claps, cp, s.at(30 + q * 0.25), 0.15 + q * 0.06)
    roots = [33, 33, 33, 33, 29, 29, 31, 31]  # A1 F1 G1
    line = [(0.5, 0), (0.75, 0), (1.5, 12), (1.75, 0), (2.5, 0), (3.25, 12), (3.5, 10), (3.75, 7)]
    for bar in range(8):
        for pos, iv in line:
            note = roots[bar] + iv
            tone = synth(note, b * 0.23, 650 + 90 * bar, 0.004, 0.12) + 0.8 * osc(midi(note), b * 0.23, sr=MSR) * gate(b * 0.23, 0.004, 0.02, MSR)
            put(bass, tone, s.at(bar * 4 + pos), 0.9)
        chord = {33: (57, 60, 64, 67), 29: (57, 60, 64, 65), 31: (55, 59, 62, 67)}[roots[bar]]
        for pos in (0.75, 2.25) if bar % 2 == 0 else (0.75, 2.25, 3.5):
            for note in chord:
                put(stabs, synth(note + 12, b * 0.3, 1200 + 350 * bar, 0.003, 0.09), s.at(bar * 4 + pos), 0.22)
        for note in chord:
            put(pad, synth(note, b * 4.2, 900, 0.3, 8.0, 0.009), s.at(bar * 4), 0.05)
    riser = bp(noise(s.n), 2000, 9000, sr=MSR, circ=True) * np.clip((np.arange(s.n) / s.n - 0.75) * 4, 0, 1) ** 2 * 0.12
    stabs = reverb(stabs, 0.3, 0.6, MSR, True, 5000)
    claps = reverb(claps, 0.2, 0.3, MSR, True, 6000)
    mixv = drums * 0.95 + hats * 0.55 + claps * 0.6 + (bass * 0.6 + stabs * 0.8 + pad + riser) * s.duck(0.7)
    return np.tanh(mixv * 1.3)


@loop(MSR)
def party():
    s = Song(122, 8)
    b = s.beat
    drums, perc, bass, keys, lead = (s.buf() for _ in range(5))
    k, ch, oh, cp = kick(135, 52, 0.14), hat(0.015), hat(0.07, 0.18), clap()
    for i in range(32):
        put(drums, k, s.at(i))
        put(perc, oh, s.at(i + 0.5), 0.6)
        put(perc, ch, s.at(i + 0.25), 0.35)
        put(perc, ch, s.at(i + 0.78), 0.3)
        if i % 2 == 1:
            put(drums, cp, s.at(i), 0.6)
    chords = [(63, 67, 70, 74), (60, 63, 67, 70), (65, 68, 72, 75), (62, 65, 68, 70)]  # Eb: I vi ii V
    roots = [39, 36, 41, 34]
    for bar in range(8):
        c, r = chords[bar % 4], roots[bar % 4]
        for pos, iv in [(0.0, 0), (0.5, 12), (1.25, 0), (1.5, 12), (2.0, 0), (2.5, 12), (3.25, 7), (3.5, 10)]:
            d = b * 0.22
            tone = synth(r + iv, d, 900, 0.004, 0.1, 0.004, "square") + osc(midi(r + iv), d, sr=MSR) * gate(d, 0.004, 0.02, MSR)
            put(bass, tone, s.at(bar * 4 + pos), 0.7)
        for pos in (0.5, 1.5, 2.25, 3.5):
            for note in c:
                d = b * 0.34
                organ = sum(g * osc(midi(note) * h, d, sr=MSR) for h, g in [(1, 1), (2, .6), (3, .3), (4, .25)])
                put(keys, organ * env(d, 0.004, 0.14, MSR), s.at(bar * 4 + pos), 0.11)
        if bar >= 4:
            for pos, iv in [(0.0, 2), (0.75, 1), (1.5, 2), (2.5, 3), (3.0, 1), (3.5, 0)]:
                put(lead, synth(c[iv] + 12, b * 0.4, 3000, 0.008, 0.15), s.at(bar * 4 + pos), 0.2)
    keys = reverb(keys, 0.25, 0.4, MSR, True, 5000)
    lead = reverb(lead, 0.3, 0.45, MSR, True, 5000)
    talk = chatter(s.n, MSR, 260)
    mixv = drums * 0.85 + perc * 0.5 + (bass * 0.55 + keys + lead) * s.duck(0.6) + talk * 0.22
    return np.tanh(mixv * 1.25)


@loop(MSR)
def bar():
    s = Song(78, 8)
    b = s.beat
    keys, bass, drums = (s.buf() for _ in range(3))
    chords = [(53, 57, 60, 64), (53, 57, 59, 64), (52, 55, 59, 62), (49, 55, 58, 64),
              (53, 57, 60, 64), (53, 56, 59, 62), (52, 55, 59, 62), (55, 58, 61, 64)]
    roots = [38, 43, 36, 45, 38, 43, 36, 45]
    for i in range(8):
        for j, note in enumerate(chords[i]):
            put(keys, epiano(note, b * 2.6), s.at(i * 4 + j * 0.03), 0.22)
            put(keys, epiano(note, b * 1.3), s.at(i * 4 + 2.66 + j * 0.02), 0.13)
        put(keys, epiano(chords[i][rng.integers(1, 4)] + 12, b * 0.9), s.at(i * 4 + 1.66), 0.14)
        walk = [roots[i], roots[i] + 7, roots[i] + 12, roots[(i + 1) % 8] + 1]
        for pos, note in enumerate(walk):
            t = T(b * 0.9, MSR)
            tone = (np.sin(TAU * midi(note) * t) + 0.35 * np.sin(TAU * 2 * midi(note) * t) + 0.1 * np.sin(TAU * 3 * midi(note) * t))
            put(bass, tone * env(b * 0.9, 0.012, 0.35, MSR), s.at(i * 4 + pos), 0.35)
    soft_kick = lp(kick(100, 45, 0.12), 400, 2, MSR)
    snare = bp(noise(len(T(0.25, MSR))), 600, 4000, sr=MSR) * env(0.25, 0.008, 0.06, MSR)
    ride = hp(noise(len(T(0.18, MSR))), 6000, sr=MSR) * env(0.18, 0.004, 0.04, MSR)
    for i in range(32):
        if i % 2 == 0:
            put(drums, soft_kick, s.at(i), 0.7)
        else:
            put(drums, snare, s.at(i), 0.5)
        put(drums, ride, s.at(i), 0.25)
        put(drums, ride, s.at(i + 0.66), 0.18)
    wobble = 1 + 0.07 * np.sin(TAU * cyc(4.5, s.n / MSR) * np.arange(s.n) / MSR)
    keys = reverb(lp(keys, 2800, 2, MSR, True) * wobble, 0.35, 0.4, MSR, True, 3500)
    crackle = np.zeros(s.n)
    idx = rng.integers(0, s.n, 500)
    crackle[idx] = rng.uniform(-1, 1, 500) * rng.uniform(0, 1, 500) ** 3
    crackle = bp(crackle, 800, 7000, 1, MSR, True) * 0.35 + bp(noise(s.n), 2000, 6000, sr=MSR, circ=True) * 0.008
    murmur = reverb(chatter(s.n, MSR, 420, top=1800.0), 0.3, 0.6, MSR, True, 2000)
    clinks = s.buf()
    for _ in range(7):
        f = rng.uniform(2500, 4500)
        put(clinks, modal([f, f * 1.53], [1, .4], [.09, .04], 0.3, MSR), rng.integers(s.n), rng.uniform(.03, .08))
    return np.tanh((keys + bass * 0.75 + drums * 0.55 + crackle + murmur * 0.2 + clinks) * 1.2)


# ---------------------------------------------------------------- output

def loudness(x, sr):
    """RMS of the loud parts (50 ms windows within 20 dB of the loudest)."""
    w = max(1, int(0.05 * sr))
    if len(x) < w:
        return np.sqrt(np.mean(x ** 2))
    p = np.mean(x[: len(x) // w * w].reshape(-1, w) ** 2, axis=1)
    return np.sqrt(np.mean(p[p > p.max() * 0.01]))


def master(x, sr, target_db=-15.0):
    """Peak at -3 dBFS and similar loudness, using a soft limiter where needed."""
    x = x / (np.abs(x).max() + 1e-12)
    target = 10 ** (target_db / 20.0) / PEAK
    lo, hi = 0.3, 4.0
    for _ in range(14):
        drive = np.sqrt(lo * hi)
        y = np.tanh(x * drive)
        y /= np.abs(y).max()
        if loudness(y, sr) < target:
            lo = drive
        else:
            hi = drive
    y = np.tanh(x * lo)
    return y / np.abs(y).max() * PEAK


def write(name, x, sr):
    data = np.round(x * 32767.0).astype("<i2")
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(data.tobytes())


def build(name):
    global rng
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    if name in LOOPS:
        fn, sr = LOOPS[name]
        x = fn()
        x = hp(x, 28, 2, sr, True)
        x = master(x, sr)
        # rotate so the file starts at a quiet, flat spot (music keeps its downbeat)
        if name not in ("club", "party", "bar"):
            step = np.abs(x - np.roll(x, 1)) + np.abs(x)
            x = np.roll(x, -int(np.argmin(step)))
    else:
        sr = SR
        x = hp(ONE_SHOTS[name](), 30)
        x = master(x, sr)
        n = len(x)
        audible = np.nonzero(np.abs(x) > 0.002)[0]
        n = min(n, audible[-1] + int(0.02 * sr))
        x = x[:n]
        x[:22] *= np.linspace(0, 1, 22)
        fade = int(0.012 * sr)
        x[-fade:] *= np.linspace(1, 0, fade)
    assert np.all(np.isfinite(x)), name
    write(name, x, sr)


def main():
    os.makedirs(OUT, exist_ok=True)
    for name in sys.argv[1:] or list(ONE_SHOTS) + list(LOOPS):
        build(name)


if __name__ == "__main__":
    main()
