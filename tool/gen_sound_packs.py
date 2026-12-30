#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成「谁是卧底助手」的三套内置搞笑音效包（经典整活 / 街机 8-bit / 戏精大片）。

- 纯 Python 标准库合成（math / wave / random），不依赖 numpy、ffmpeg 或任何素材站点；
- 全部为程序合成的原创音色，等效 CC0（无版权、无署名要求、不联网）；
- 输出目录：assets/sounds/packs/<pack>/<cue>.wav，16-bit PCM 单声道 22.05kHz；
- 约束：单个音效目标 0.1–2.9 秒，峰值归一化到 0.89，首尾 4ms 淡入淡出防爆音。

用法：python tool/gen_sound_packs.py
"""
from __future__ import annotations

import math
import os
import random
import struct
import wave

SR = 22050
TWO_PI = 2.0 * math.pi
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "sounds", "packs")

# ---------------------------------------------------------------------------
# 基础工具
# ---------------------------------------------------------------------------


def midi_freq(m: float) -> float:
    return 440.0 * (2.0 ** ((m - 69.0) / 12.0))


_PITCH = {
    "C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6,
    "Gb": 6, "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11,
}


def nf(name: str) -> float:
    """音名转频率，如 nf('C4')、nf('F#3')、nf('Bb2')。"""
    if name[1] in "#b" and len(name) > 2 and not name[1:2].isdigit():
        pitch, octave = name[:2], int(name[2:])
    else:
        pitch, octave = name[0], int(name[1:])
    return midi_freq(12 * (octave + 1) + _PITCH[pitch])


def smooth(x: float) -> float:
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


# ---------------------------------------------------------------------------
# 合成核心
# ---------------------------------------------------------------------------


def synth(
    dur,
    freq,
    *,
    partials=((1, 1.0),),
    amp=1.0,
    attack=0.004,
    release=0.02,
    sustain=0.85,
    decay=None,
    pluck=None,
    vib=None,
    pitch_fn=None,
    noise=0.0,
    noise_hp=False,
    noise_lp=None,
    swell=False,
    rng_seed=7,
    tremolo=None,
    seed=None,
):
    """加法合成单音。

    dur: 秒；freq: 固定频率或 f(t)->Hz；
    partials: ((倍频, 幅度), ...)；
    pluck: 指数衰减速率（打击/拨弦）；decay: 衰减到 sustain 的时间常数；
    vib: (速率Hz, 深度比例, 延迟秒, 渐入秒)；pitch_fn(t, dur)->倍率；
    noise: 叠加噪声比例；tremolo: (速率Hz, 深度)。
    """
    if seed is not None:
        rng_seed = seed
    n = max(1, int(round(dur * SR)))
    out = [0.0] * n
    phase = 0.0
    rng = random.Random(rng_seed)
    prev_w = 0.0
    lp_state = 0.0
    lp_a = 1.0 - math.exp(-TWO_PI * (noise_lp or 4000) / SR)
    for i in range(n):
        t = i / SR
        f = freq(t) if callable(freq) else freq
        if vib is not None:
            rate, depth, vdelay, vramp = vib
            if t > vdelay:
                f *= 1.0 + depth * min(1.0, (t - vdelay) / max(1e-4, vramp)) * math.sin(TWO_PI * rate * (t - vdelay))
        if pitch_fn is not None:
            f *= pitch_fn(t, dur)
        phase += TWO_PI * max(1.0, f) / SR
        v = 0.0
        for k, ak in partials:
            v += ak * math.sin(k * phase)
        if noise > 0.0:
            w = rng.uniform(-1.0, 1.0)
            if noise_hp:
                hp = w - prev_w
                prev_w = w
                w = hp * 0.6
            elif noise_lp:
                lp_state += lp_a * (w - lp_state)
                w = lp_state
            v += noise * w
        if pluck is not None:
            e = math.exp(-pluck * t)
        elif decay is not None:
            if t < attack:
                e = t / attack
            else:
                e = sustain + (1.0 - sustain) * math.exp(-(t - attack) / decay)
        else:
            if t < attack:
                e = t / attack
            else:
                span = max(1e-4, dur - attack)
                e = 1.0 - (1.0 - sustain) * min(1.0, (t - attack) / span)
        if pluck is not None and attack > 0 and t < attack:
            e *= t / attack
        if swell:
            e *= math.sin(math.pi * min(1.0, max(0.0, t / dur))) ** 0.75
        if tremolo is not None:
            tr, td = tremolo
            e *= 1.0 - td * (0.5 + 0.5 * math.sin(TWO_PI * tr * t))
        if release > 0 and t > dur - release:
            e *= max(0.0, (dur - t) / release)
        out[i] = v * e * amp
    return out


def biquad(buf, kind, freq, q=0.707):
    """RBJ biquad 滤波器：lowpass / highpass / bandpass。"""
    w0 = TWO_PI * min(freq, SR * 0.45) / SR
    cos_w0, sin_w0 = math.cos(w0), math.sin(w0)
    alpha = sin_w0 / (2.0 * q)
    if kind == "lowpass":
        b0 = (1 - cos_w0) / 2
        b1 = 1 - cos_w0
        b2 = (1 - cos_w0) / 2
    elif kind == "highpass":
        b0 = (1 + cos_w0) / 2
        b1 = -(1 + cos_w0)
        b2 = (1 + cos_w0) / 2
    else:  # bandpass (constant 0 dB peak gain)
        b0 = alpha
        b1 = 0.0
        b2 = -alpha
    a0 = 1 + alpha
    a1 = -2 * cos_w0
    a2 = 1 - alpha
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    out = [0.0] * len(buf)
    x1 = x2 = y1 = y2 = 0.0
    for i, x in enumerate(buf):
        y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, x
        y2, y1 = y1, y
        out[i] = y
    return out


def noise_burst(dur, *, amp=0.5, decay=12.0, kind="hp", freq=3000.0, attack=0.001, seed=3, sweep=None):
    """噪声类打击音：kind = 'hp' | 'lp' | 'bp' | 'raw'。sweep=(f0,f1) 用于滤波器扫频。"""
    n = max(1, int(round(dur * SR)))
    rng = random.Random(seed)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    filt = raw
    kinds = kind if isinstance(kind, (tuple, list)) else [kind]
    for k in kinds:
        if sweep:
            # 简化处理：用两段串联近似扫频（前半用 f0，后半用 f1），保证零依赖与可控
            mid = n // 2
            a = biquad(raw[:mid], k, sweep[0], 0.9)
            b = biquad(raw[mid:], k, sweep[1], 0.9)
            filt = a + b
        else:
            filt = biquad(filt, k, freq, 0.9)
    out = [0.0] * n
    for i in range(n):
        t = i / SR
        e = math.exp(-decay * t)
        if attack > 0 and t < attack:
            e *= t / attack
        if t > dur - 0.003:
            e *= max(0.0, (dur - t) / 0.003)
        out[i] = filt[i] * e * amp
    return out


def add(buf, start, samples, gain=1.0):
    s = int(round(start * SR))
    need = s + len(samples)
    if need > len(buf):
        buf.extend([0.0] * (need - len(buf)))
    for i, v in enumerate(samples):
        buf[s + i] += v * gain
    return buf


def pad(buf, dur):
    n = int(round(dur * SR))
    if len(buf) < n:
        buf.extend([0.0] * (n - len(buf)))
    return buf[:n] if len(buf) > n else buf


def finish(buf, dur, peak=0.89, drive=1.0, fade_ms=4.0):
    """裁切到目标时长 → 软限幅 → 归一化 → 首尾淡入淡出。"""
    buf = pad(list(buf), dur)
    if drive != 1.0:
        buf = [math.tanh(v * drive) / math.tanh(drive) for v in buf]
    mx = max(1e-9, max(abs(v) for v in buf))
    g = peak / mx
    buf = [v * g for v in buf]
    fn = max(1, int(SR * fade_ms / 1000.0))
    for i in range(fn):
        w = i / fn
        buf[i] *= w
        buf[-1 - i] *= w
    return buf


def write_wav(path, buf):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    frames = b"".join(struct.pack("<h", max(-32767, min(32767, int(round(v * 32767))))) for v in buf)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(frames)


# ---------------------------------------------------------------------------
# 乐器 / 音色
# ---------------------------------------------------------------------------

BRASS = ((1, 1.0), (2, 0.72), (3, 0.55), (4, 0.36), (5, 0.26), (6, 0.16), (7, 0.10), (8, 0.06))
HORN = ((1, 1.0), (2, 0.5), (3, 0.34), (4, 0.2), (5, 0.12), (6, 0.07))
CLAR = tuple((k, (1.0 / k) if k % 2 == 1 else 0.12 / k) for k in range(1, 12))
SQR = ((1, 1.0), (3, 0.3), (5, 0.16), (7, 0.09), (9, 0.05))
SQR_BASS = ((1, 1.0), (3, 0.22), (5, 0.1))
TRI = ((1, 1.0), (3, 0.11), (5, 0.03))
SAW = tuple((k, 1.0 / k) for k in range(1, 13))
PIZZ = ((1, 1.0), (2, 0.55), (3, 0.38), (4, 0.22), (5, 0.13), (6, 0.08))
BELL = ((1, 1.0), (2.76, 0.45), (5.4, 0.25), (8.9, 0.1))
MARIMBA = ((1, 1.0), (4, 0.32), (10, 0.07))
KICK_SINE = ((1, 1.0), (2, 0.2))


def brass(dur, f, amp=0.5, *, vib=None, attack=0.03, release=0.05, droop=None, seed=5, sustain=0.92):
    pf = None
    if droop is not None:
        droop_start, droop_amt = droop

        def pf(t, d):
            return 1.0 - droop_amt * smooth((t - droop_start) / max(1e-4, d - droop_start))

    return synth(
        dur, f, partials=BRASS, amp=amp, attack=attack, release=release, sustain=sustain,
        decay=0.6, vib=vib, pitch_fn=pf, rng_seed=seed,
    )


def low_brass(dur, f, amp=0.6, *, vib=None, droop=None, seed=6):
    """低沉铜管/大号，用于“DUN DUN DUNNNN”和反派得逞。"""
    pf = None
    if droop is not None:
        droop_start, droop_amt = droop

        def pf(t, d):
            return 1.0 - droop_amt * smooth((t - droop_start) / max(1e-4, d - droop_start))

    return synth(
        dur, f, partials=((1, 1.0), (2, 0.82), (3, 0.66), (4, 0.42), (5, 0.3), (6, 0.2), (7, 0.12)),
        amp=amp, attack=0.022, release=0.07, sustain=0.95, decay=0.5, vib=vib, pitch_fn=pf,
        rng_seed=seed, noise=0.02, noise_lp=900,
    )


def kazoo(dur, f, amp=0.5, *, vib=None, seed=4):
    """卡祖笛：锯波偏多 + 鼻音带通（~1300Hz）模拟嗡嗡的滑稽感。"""
    dry = synth(dur, f, partials=SAW, amp=amp, attack=0.018, release=0.03, sustain=0.9,
                decay=0.5, vib=vib, rng_seed=seed, noise=0.045, noise_lp=2200)
    return biquad(dry, "bandpass", 1350.0, 0.85)


def ring_bell(dur, f, amp=0.5, *, pluck=9.0, seed=11, fallback=None):
    """铃铛/叮：非谐泛音。"""
    n = max(1, int(round(dur * SR)))
    rng = random.Random(seed)
    parts = [(k, a) for k, a in BELL if f * k < SR * 0.45]
    return synth(dur, f, partials=tuple(parts), amp=amp, pluck=pluck, attack=0.002,
                 release=0.02, rng_seed=seed)


def slide_whistle(dur, f0, f1, amp=0.5, *, curve=1.0, vib=None, seed=2):
    def pf(t, d):
        x = min(1.0, max(0.0, t / d)) ** curve
        return (f1 / f0 - 1.0) * x + 1.0

    return synth(dur, f0, partials=((1, 1.0), (2, 0.12), (3, 0.05)), amp=amp, attack=0.012,
                 release=0.03, sustain=0.92, pitch_fn=pf, vib=vib, rng_seed=seed,
                 noise=0.10, noise_lp=5200)


def boing(dur, center, amp=0.6, *, depth=0.38, wob_rate=9.0, wob_decay=5.0, up=0.0, seed=8):
    """弹簧/橡皮筋“boing”：音高围绕中心做衰减的弹性抖动。"""

    def pf(t, d):
        env = math.exp(-wob_decay * t)
        wob = depth * env * math.sin(TWO_PI * wob_rate * t * (1.0 + 0.4 * math.exp(-3.0 * t)))
        return (1.0 + up * (t / d)) * (1.0 + wob)

    return synth(dur, center, partials=((1, 1.0), (2, 0.45), (3, 0.22), (5, 0.1)), amp=amp,
                 attack=0.004, release=0.04, pluck=6.5, pitch_fn=pf, rng_seed=seed)


def pizz(dur, f, amp=0.6, *, pluck=13.0, seed=13):
    return synth(dur, f, partials=PIZZ, amp=amp, pluck=pluck, attack=0.002, release=0.02, rng_seed=seed)


def timpani(dur, f, amp=0.7, *, seed=17):
    def pf(t, d):
        return 1.0 + 0.22 * math.exp(-30.0 * t)

    body = synth(dur, f, partials=((1, 1.0), (1.5, 0.32), (2.0, 0.3), (2.5, 0.12)), amp=amp,
                 attack=0.003, pluck=5.5, pitch_fn=pf, rng_seed=seed)
    thump = noise_burst(0.06, amp=amp * 0.5, decay=55.0, kind="lp", freq=420.0, seed=seed + 1)
    add(body, 0.0, thump)
    return body


def crash(dur, amp=0.45, *, decay=4.2, seed=23):
    return noise_burst(dur, amp=amp, decay=decay, kind="hp", freq=3200.0, attack=0.002, seed=seed)


def woodblock(f=1050.0, dur=0.085, amp=0.6, seed=29):
    body = synth(dur, f, partials=KICK_SINE, amp=amp, pluck=70.0, attack=0.001, release=0.008, rng_seed=seed)
    click = noise_burst(0.012, amp=amp * 0.6, decay=120.0, kind="hp", freq=2600.0, seed=seed + 1)
    add(body, 0.0, click)
    return body


def thud(f=160.0, dur=0.35, amp=0.6, seed=31):
    def pf(t, d):
        return 1.0 - 0.45 * smooth(t / d) * 0.6
    return synth(dur, f, partials=((1, 1.0), (2, 0.3)), amp=amp, pluck=11.0, attack=0.002,
                 release=0.03, pitch_fn=pf, rng_seed=seed)


def snare_roll(dur, hits, start=0.0, amp=0.22, seed=37, gain_curve=None):
    """军鼓滚奏（等间距短噪声击打）。"""
    buf = [0.0] * int(round(dur * SR))
    step = dur / max(1, hits)
    for i in range(hits):
        g = 1.0 if gain_curve is None else gain_curve(i / max(1, hits - 1))
        hit = noise_burst(0.045, amp=amp * g, decay=40.0, kind=("hp", "lp"), freq=2400.0, seed=seed + i)
        add(buf, i * step, hit)
    out = [0.0] * int(round(dur * SR))
    add(out, start, buf)
    return out


# ---------------------------------------------------------------------------
# 经典整活包（classic）
# ---------------------------------------------------------------------------


def compose_classic():
    c = {}

    # tap：短促“啵”弹舌感
    b = []
    add(b, 0.0, synth(0.10, 980.0, partials=((1, 1.0), (2, 0.25)), amp=0.8, pluck=42.0,
                      pitch_fn=lambda t, d: 1.0 - 0.5 * smooth(t / d), rng_seed=101))
    add(b, 0.0, noise_burst(0.010, amp=0.3, decay=140.0, kind="hp", freq=3000.0, seed=102))
    c["tap"] = finish(b, 0.12)

    # flip：“咻～叮”揭晓
    b = []
    add(b, 0.0, slide_whistle(0.17, 520.0, 1650.0, amp=0.5, curve=1.4, seed=111))
    add(b, 0.135, ring_bell(0.34, nf("G6"), amp=0.55, pluck=10.0, seed=112))
    c["flip"] = finish(b, 0.48)

    # next：马林巴两连音 E5 → G5
    b = []
    add(b, 0.0, synth(0.16, nf("E5"), partials=MARIMBA, amp=0.62, pluck=17.0, attack=0.002, rng_seed=121))
    add(b, 0.08, synth(0.19, nf("G5"), partials=MARIMBA, amp=0.62, pluck=15.0, attack=0.002, rng_seed=122))
    c["next"] = finish(b, 0.30)

    # confirm：卡祖笛“嘀嘟”C5 → E5
    b = []
    add(b, 0.0, kazoo(0.17, nf("C5"), amp=0.55, seed=131))
    add(b, 0.16, kazoo(0.30, nf("E5"), amp=0.55, vib=(7.0, 0.012, 0.1, 0.08), seed=132))
    c["confirm"] = finish(b, 0.50)

    # shuffle：快速洗牌“唰唰唰”
    b = []
    for i in range(9):
        t = i * 0.052
        g = 0.35 + 0.5 * (i / 8.0)
        add(b, t, noise_burst(0.045, amp=0.5 * g, decay=38.0, kind=("bp",), freq=2600.0 + i * 140, seed=140 + i))
    add(b, 0.50, noise_burst(0.16, amp=0.5, decay=14.0, kind="hp", freq=2200.0, sweep=(5200.0, 2600.0), seed=150))
    c["shuffle"] = finish(b, 0.70)

    # tick：木鱼“哒”
    c["tick"] = finish(woodblock(1100.0, 0.075, 0.72, seed=161), 0.09)

    # timerEnd：空气喇叭“叭————”
    b = []

    def droop(t, d):
        return 1.0 - 0.045 * smooth((t - d * 0.62) / (d * 0.38))

    for f, amp, sd in ((311.1, 0.42, 171), (329.6, 0.40, 172), (466.2, 0.30, 173)):
        dry = synth(1.12, f, partials=BRASS, amp=amp, attack=0.02, release=0.06, sustain=0.96,
                    decay=0.7, pitch_fn=droop, tremolo=(9.0, 0.14), rng_seed=sd, noise=0.02, noise_lp=1800)
        add(b, 0.0, biquad(dry, "bandpass", 900.0, 0.55))
    c["timerEnd"] = finish(b, 1.2, drive=1.6)

    # eliminateCivilian：沧桑长号“哇～哇～哇～哇啊——”（Bb-A-Ab-G 半音下行）
    b = []
    seq = [(0.00, 0.30, "Bb3", 0.58, None), (0.33, 0.30, "A3", 0.58, None),
           (0.66, 0.30, "Ab3", 0.58, None)]
    for st, d, nm, amp, vib in seq:
        note = brass(d, nf(nm), amp=amp, attack=0.035, release=0.055, vib=vib, seed=181)
        add(b, st, biquad(note, "lowpass", 1700.0, 0.7))
    last = brass(1.50, nf("G3"), amp=0.62, attack=0.05, release=0.16,
                 vib=(5.2, 0.032, 0.28, 0.35), droop=(0.72, 0.065), seed=185)
    add(b, 0.99, biquad(last, "lowpass", 1500.0, 0.7))
    # 尾音的“哇哇”闭音效果
    b = [v * (1.0 - 0.18 * (0.5 + 0.5 * math.sin(TWO_PI * 5.2 * i / SR)) * (1.0 if i / SR > 1.0 else 0.0))
         for i, v in enumerate(b)]
    c["eliminateCivilian"] = finish(b, 2.6, drive=1.25)

    # eliminateUndercover：抓到了！“哒哒哒—当！”+ 弹簧 boing
    b = []
    for st, nm, d, amp in ((0.00, "C5", 0.11, 0.48), (0.115, "E5", 0.11, 0.48), (0.23, "G5", 0.12, 0.5)):
        add(b, st, brass(d, nf(nm), amp=amp, attack=0.012, release=0.03, seed=191))
    add(b, 0.36, brass(0.36, nf("C6"), amp=0.5, attack=0.012, release=0.07,
                       vib=(6.5, 0.02, 0.06, 0.12), seed=195))
    add(b, 0.36, brass(0.36, nf("G5"), amp=0.36, attack=0.012, release=0.07, seed=196))
    add(b, 0.36, crash(0.4, amp=0.22, decay=8.0, seed=197))
    add(b, 0.74, boing(0.58, 300.0, amp=0.5, depth=0.42, wob_rate=11.0, wob_decay=3.6, up=0.55, seed=198))
    c["eliminateUndercover"] = finish(b, 1.34)

    # eliminateBlank：白板出局“啊哦？……噗——”（疑惑 + 泄气）
    b = []
    add(b, 0.0, kazoo(0.15, nf("G4"), amp=0.5, seed=201))
    add(b, 0.17, kazoo(0.17, nf("F4"), amp=0.5, vib=(6.0, 0.025, 0.02, 0.1), seed=202))

    def deflate(t, d):
        return 1.0 - 0.62 * smooth(t / d) ** 0.85

    add(b, 0.42, synth(0.72, nf("G4"), partials=((1, 1.0), (2, 0.18), (3, 0.06)), amp=0.44, attack=0.01,
                       release=0.08, sustain=0.9, pitch_fn=deflate, vib=(7.5, 0.03, 0.0, 0.05),
                       rng_seed=203, noise=0.05, noise_lp=2600))
    add(b, 0.42, thud(170.0, 0.5, amp=0.35, seed=204))
    c["eliminateBlank"] = finish(b, 1.24)

    # tie：平票“吱—duang—duang”（两张弹簧床）
    b = []
    add(b, 0.0, noise_burst(0.10, amp=0.45, decay=30.0, kind="hp", freq=2800.0, sweep=(5600.0, 1400.0), seed=211))
    add(b, 0.07, boing(0.44, 255.0, amp=0.62, depth=0.36, wob_rate=10.0, wob_decay=4.6, up=0.12, seed=212))
    add(b, 0.56, boing(0.5, 320.0, amp=0.58, depth=0.34, wob_rate=9.0, wob_decay=4.2, up=0.16, seed=213))
    c["tie"] = finish(b, 1.12)

    # winCivilian：笨拙欢庆——卡祖笛号角跑调 + 军鼓滚奏 + 镲片 + 派对喇叭
    b = []
    add(b, 0.0, snare_roll(0.34, 9, amp=0.26, seed=231,
                          gain_curve=lambda x: 0.35 + 0.65 * x))
    for st, nm, d, amp, sd in ((0.00, "C5", 0.10, 0.44, 241), (0.11, "C5", 0.10, 0.44, 242),
                               (0.22, "E5", 0.11, 0.46, 243)):
        add(b, st, kazoo(d, nf(nm), amp=amp, seed=sd))
    # 主和弦：卡祖笛齐奏，其中一支故意低 22 音分跑调
    add(b, 0.34, kazoo(0.56, nf("G5"), amp=0.5, vib=(6.8, 0.018, 0.12, 0.15), seed=244))
    add(b, 0.34, kazoo(0.56, nf("G5") * (2 ** (-22 / 1200.0)), amp=0.32, seed=245))
    add(b, 0.34, kazoo(0.56, nf("E5"), amp=0.36, seed=246))
    add(b, 0.34, crash(0.7, amp=0.3, decay=5.0, seed=247))
    add(b, 0.92, brass(0.42, nf("C5"), amp=0.42, attack=0.02, release=0.06, seed=248))
    add(b, 0.92, brass(0.42, nf("E5"), amp=0.4, attack=0.02, release=0.06, seed=249))
    add(b, 0.92, brass(0.42, nf("G5") * (2 ** (-16 / 1200.0)), amp=0.44, attack=0.02, release=0.06, seed=250))
    add(b, 0.92, timpani(0.5, nf("C3"), amp=0.55, seed=251))
    # 收尾的派对喇叭：从 F5 往上飙到 A5，还破音
    add(b, 1.42, slide_whistle(0.62, nf("F5"), nf("A5") * 1.02, amp=0.42, curve=0.8,
                              vib=(7.5, 0.018, 0.15, 0.2), seed=252))
    add(b, 2.02, kazoo(0.34, nf("G5"), amp=0.42, vib=(7.0, 0.03, 0.03, 0.1), seed=253))
    add(b, 2.02, kazoo(0.34, nf("C5"), amp=0.36, seed=254))
    add(b, 2.02, synth(0.34, nf("C5"), partials=((1, 1.0), (2, 0.5)), amp=0.28, attack=0.01,
                       release=0.1, sustain=0.9, rng_seed=255))
    c["winCivilian"] = finish(b, 2.8, drive=1.3)

    # winUndercover：鬼鬼祟祟的拨弦潜行 → 夸张的 DUN DUN DUNNNN
    b = []
    sneaky = [("E3", 0.00), ("G3", 0.16), ("F#3", 0.32), ("E3", 0.48), ("C3", 0.64),
              ("D#3", 0.80), ("E3", 0.96), ("B2", 1.12)]
    for i, (nm, st) in enumerate(sneaky):
        d = 0.30 if i == len(sneaky) - 1 else 0.16
        add(b, st, pizz(d, nf(nm), amp=0.6 if i % 2 == 0 else 0.48, pluck=12.0, seed=260 + i))
        if i % 2 == 1:
            add(b, st, woodblock(1500.0, 0.05, amp=0.16, seed=280 + i))
    # 留白一拍
    add(b, 1.46, timpani(0.24, nf("E2"), amp=0.55, seed=291))
    add(b, 1.70, timpani(0.24, nf("E2"), amp=0.6, seed=292))
    # 终章大招
    finale = [("E2", 0.5, 0.62), ("Bb2", 0.42, 0.52), ("E3", 0.46, 0.56), ("G3", 0.38, 0.48), ("Bb3", 0.34, 0.18)]
    for nm, amp, _ in finale:
        add(b, 1.95, low_brass(0.92, nf(nm), amp=amp, vib=(5.0, 0.03, 0.3, 0.35),
                               droop=(0.55, 0.07), seed=300 + int(amp * 100)))
    add(b, 1.95, timpani(0.7, nf("E2"), amp=0.75, seed=310))
    add(b, 1.95, crash(0.8, amp=0.3, decay=4.6, seed=311))
    # 最后欠揍地补一个拨弦“啧”
    add(b, 2.72, pizz(0.2, nf("E3"), amp=0.4, pluck=16.0, seed=312))
    c["winUndercover"] = finish(b, 2.9, drive=1.45)

    return c


# ---------------------------------------------------------------------------
# 街机 8-bit 包（retro）
# ---------------------------------------------------------------------------


def compose_retro():
    c = {}

    def sq(dur, f, amp=0.5, *, duty=SQR, pluck=None, vib=None, seed=7, attack=0.003, release=0.012, pitch_fn=None):
        return synth(dur, f, partials=duty, amp=amp, attack=attack, release=release, sustain=0.92,
                     decay=0.5, pluck=pluck, vib=vib, rng_seed=seed, pitch_fn=pitch_fn)

    c["tap"] = finish([v * 1.0 for v in sq(0.075, nf("D6"), 0.5, pluck=38.0, seed=401)], 0.09)

    b = []
    add(b, 0.0, sq(0.07, nf("B5"), 0.46, pluck=30.0, seed=411))
    add(b, 0.06, sq(0.34, nf("E6"), 0.46, pluck=9.0, seed=412))
    c["flip"] = finish(b, 0.44)

    b = []
    add(b, 0.0, sq(0.08, nf("C5"), 0.46, pluck=30.0, seed=421))
    add(b, 0.07, sq(0.12, nf("E5"), 0.46, pluck=24.0, seed=422))
    c["next"] = finish(b, 0.22)

    b = []
    for i, nm in enumerate(("E5", "G5", "C6")):
        add(b, i * 0.085, sq(0.10, nf(nm), 0.46, pluck=16.0, seed=431 + i))
    c["confirm"] = finish(b, 0.44)

    b = []
    for i in range(10):
        t = i * 0.05
        add(b, t, noise_burst(0.035, amp=0.42, decay=45.0, kind="hp", freq=3600.0, seed=440 + i))
        if i % 2 == 0:
            add(b, t, sq(0.02, 1800.0 + i * 120, 0.2, seed=450 + i))
    c["shuffle"] = finish(b, 0.62)

    c["tick"] = finish(synth(0.065, 1250.0, partials=TRI, amp=0.6, pluck=60.0, attack=0.001,
                             release=0.01, rng_seed=461), 0.075)

    b = []
    for i in range(6):
        f = 988.0 if i % 2 == 0 else 784.0
        add(b, i * 0.115, sq(0.10, f, 0.44, attack=0.002, release=0.02, seed=470 + i))
    add(b, 0.70, sq(0.34, 988.0, 0.46, seed=478))
    c["timerEnd"] = finish(b, 1.08)

    # 消除平民：game over 下行琶音 + 拖尾滑音
    b = []
    for i, nm in enumerate(("C5", "G4", "E4", "C4")):
        add(b, i * 0.21, sq(0.20, nf(nm), 0.46, seed=480 + i))

    def droop(t, d):
        return 1.0 - 0.42 * smooth(t / d) ** 0.9

    add(b, 0.86, sq(0.62, nf("A3"), 0.46, vib=(6.5, 0.03, 0.05, 0.15), pitch_fn=droop, seed=489))
    c["eliminateCivilian"] = finish(b, 1.52)

    # 抓到卧底：道具获得小号角
    b = []
    for i, nm in enumerate(("C5", "E5", "G5", "C6")):
        add(b, i * 0.072, sq(0.07, nf(nm), 0.44, seed=491 + i))
    add(b, 0.31, sq(0.14, nf("G5"), 0.44, seed=495))
    add(b, 0.45, sq(0.14, nf("C6"), 0.44, vib=(9.0, 0.02, 0.02, 0.06), seed=496))
    add(b, 0.60, sq(0.22, nf("E6"), 0.44, vib=(10.0, 0.025, 0.02, 0.08), seed=497))
    c["eliminateUndercover"] = finish(b, 0.88)

    # 白板出局：疑惑两连音 + 下滑问号
    b = []
    add(b, 0.0, sq(0.13, nf("E5"), 0.44, seed=501))
    add(b, 0.16, sq(0.13, nf("B4"), 0.44, seed=502))

    def sag(t, d):
        return 1.0 - 0.28 * smooth(t / d)

    add(b, 0.34, sq(0.55, nf("E4"), 0.44, vib=(7.0, 0.035, 0.05, 0.1), pitch_fn=sag, seed=503))
    c["eliminateBlank"] = finish(b, 0.95)

    # 平票：街机弹跳 boing（方波）
    b = []
    for st, c0, sd in ((0.0, nf("G4"), 511), (0.42, nf("C5"), 512)):
        def bounce(t, d, c0=c0):
            env = math.exp(-5.5 * t)
            return (1.0 + 0.42 * env * math.sin(TWO_PI * 12.0 * t)) * (1.0 + 0.15 * t / d)

        add(b, st, sq(0.40, c0, 0.46, pitch_fn=bounce, seed=sd))
    add(b, 0.0, noise_burst(0.09, amp=0.3, decay=34.0, kind="hp", freq=3000.0, seed=513))
    c["tie"] = finish(b, 1.0)

    # 平民胜利：8-bit 胜利小调（经典上行跳进 + 三角波贝斯 + 噪声踩镲）
    b = []
    melody = [("G4", 0.00, 0.11), ("G4", 0.12, 0.11), ("G4", 0.24, 0.11), ("C5", 0.36, 0.24),
              ("E5", 0.64, 0.11), ("E5", 0.76, 0.11), ("D5", 0.88, 0.11), ("C5", 1.00, 0.44)]
    for i, (nm, st, d) in enumerate(melody):
        add(b, st, sq(d + 0.03, nf(nm), 0.44, vib=(8.0, 0.014, 0.05, 0.1) if d > 0.2 else None, seed=520 + i))
    for i in range(14):
        t = i * 0.115
        bass_f = nf("C3") if (i // 4) % 2 == 0 else nf("G2")
        add(b, t, synth(0.10, bass_f, partials=TRI, amp=0.48, pluck=14.0, attack=0.002, rng_seed=540 + i))
        add(b, t, noise_burst(0.02, amp=0.16 if i % 2 else 0.1, decay=90.0, kind="hp", freq=5000.0, seed=560 + i))
    add(b, 1.46, sq(0.5, nf("C6"), 0.36, vib=(8.5, 0.02, 0.05, 0.1), seed=581))
    add(b, 1.46, synth(0.55, nf("C3"), partials=TRI, amp=0.5, pluck=4.5, attack=0.003, rng_seed=582))
    c["winCivilian"] = finish(b, 2.05, drive=1.15)

    # 卧底胜利：鬼祟低音贝斯线 + 不协和“得逞”和弦
    b = []
    line = ["E3", "G3", "F#3", "E3", "C3", "D#3", "E3", "B2", "E3", "G3", "F#3", "E3"]
    for i, nm in enumerate(line):
        st = i * 0.115
        add(b, st, synth(0.11, nf(nm), partials=SQR_BASS, amp=0.46, pluck=16.0, attack=0.002, rng_seed=600 + i))
        if i % 2 == 0:
            add(b, st, sq(0.07, nf(nm) * 2.0, 0.2, seed=620 + i))
    add(b, 1.42, sq(0.55, nf("E3"), 0.42, pitch_fn=lambda t, d: 1.0 - 0.1 * smooth(t / d), seed=641))
    add(b, 1.42, sq(0.55, nf("Bb2"), 0.38, seed=642))
    add(b, 1.42, sq(0.55, nf("E2"), 0.4, seed=643))
    add(b, 1.42, noise_burst(0.4, amp=0.22, decay=9.0, kind="hp", freq=2400.0, seed=644))
    c["winUndercover"] = finish(b, 2.0, drive=1.2)

    return c


# ---------------------------------------------------------------------------
# 戏精大片包（drama）
# ---------------------------------------------------------------------------


def compose_drama():
    c = {}

    c["tap"] = finish(synth(0.10, nf("E5"), partials=MARIMBA, amp=0.66, pluck=26.0, attack=0.002, rng_seed=701), 0.11)

    # flip：竖琴刮奏 + 三角铁
    b = []
    for i, nm in enumerate(("C5", "E5", "G5", "C6", "E6")):
        add(b, i * 0.042, pizz(0.3, nf(nm), amp=0.42, pluck=15.0, seed=710 + i))
    add(b, 0.20, ring_bell(0.4, nf("C7"), amp=0.32, pluck=11.0, seed=716))
    add(b, 0.20, crash(0.3, amp=0.12, decay=10.0, seed=717))
    c["flip"] = finish(b, 0.56)

    # next：单簧管两音 E4 → G4
    b = []
    add(b, 0.0, synth(0.13, nf("E4"), partials=CLAR, amp=0.5, attack=0.012, release=0.03, sustain=0.9,
                      decay=0.5, seed=721))
    add(b, 0.125, synth(0.16, nf("G4"), partials=CLAR, amp=0.5, attack=0.012, release=0.04, sustain=0.9,
                        decay=0.5, vib=(5.5, 0.012, 0.03, 0.08), seed=722))
    c["next"] = finish(b, 0.30)

    # confirm：圆号五度 + 轻镲
    b = []
    add(b, 0.0, synth(0.44, nf("C4"), partials=HORN, amp=0.5, attack=0.05, release=0.1, sustain=0.92,
                      decay=0.5, swell=True, seed=731))
    add(b, 0.02, synth(0.42, nf("G4"), partials=HORN, amp=0.42, attack=0.05, release=0.1, sustain=0.92,
                       decay=0.5, swell=True, seed=732))
    add(b, 0.0, crash(0.4, amp=0.08, decay=12.0, seed=733))
    c["confirm"] = finish(b, 0.48)

    # shuffle：定音鼓滚奏 + 沙锤
    b = []
    for i in range(15):
        t = i * 0.038
        add(b, t, timpani(0.16, nf("D2"), amp=0.22 + 0.35 * (i / 14.0), seed=740 + i))
    add(b, 0.0, noise_burst(0.62, amp=0.16, decay=2.0, kind="hp", freq=4200.0, seed=760))
    c["shuffle"] = finish(b, 0.68)

    c["tick"] = finish(woodblock(880.0, 0.07, 0.68, seed=771), 0.08)

    # timerEnd：铜锣“咣——”
    b = []
    def gong_pf(t, d):
        return 1.0 + 0.02 * math.sin(TWO_PI * 4.0 * t)
    parts = ((1, 1.0), (1.48, 0.55), (2.1, 0.42), (2.7, 0.32), (3.6, 0.22), (4.5, 0.14))
    add(b, 0.0, synth(1.18, nf("G2") * 1.5, partials=parts, amp=0.55, pluck=2.6, attack=0.004,
                      release=0.25, pitch_fn=gong_pf, rng_seed=781))
    add(b, 0.0, noise_burst(0.25, amp=0.22, decay=14.0, kind="bp", freq=1800.0, seed=782))
    c["timerEnd"] = finish(b, 1.2)

    # eliminateCivilian：悲情歌剧“噢～～”下行滑音 + 弦乐收尾
    b = []

    def sob_pf(t, d):
        return 1.0 - 0.34 * smooth(t / d) ** 0.9

    sob = synth(1.5, nf("E4"), partials=BRASS, amp=0.6, attack=0.09, release=0.2, sustain=0.95,
                decay=0.9, vib=(5.8, 0.032, 0.12, 0.3), pitch_fn=sob_pf, rng_seed=791, noise=0.02, noise_lp=1200)
    form1 = biquad(sob, "bandpass", 620.0, 1.3)
    form2 = biquad(sob, "bandpass", 1150.0, 2.2)
    add(b, 0.0, form1, gain=1.6)
    add(b, 0.0, form2, gain=1.1)
    # 弦乐低音长音 A2 + E3
    for nm, amp, sd in (("A2", 0.42, 795), ("E3", 0.32, 796), ("C4", 0.24, 797)):
        add(b, 1.48, synth(0.95, nf(nm), partials=SAW, amp=amp, attack=0.12, release=0.4, sustain=0.95,
                           decay=0.8, vib=(5.2, 0.02, 0.1, 0.3), rng_seed=sd))
    add(b, 1.48, timpani(0.6, nf("A1"), amp=0.4, seed=798))
    c["eliminateCivilian"] = finish(b, 2.5, drive=1.2)

    # eliminateUndercover：英雄铜管“哒哒—当！”+ 镲
    b = []
    add(b, 0.0, brass(0.10, nf("G4"), amp=0.48, attack=0.015, release=0.03, seed=801))
    add(b, 0.11, brass(0.10, nf("C5"), amp=0.48, attack=0.015, release=0.03, seed=802))
    for nm, amp, sd in (("C5", 0.46, 803), ("E5", 0.42, 804), ("G5", 0.44, 805), ("C4", 0.4, 806)):
        add(b, 0.22, brass(0.66, nf(nm), amp=amp, attack=0.018, release=0.14,
                           vib=(5.6, 0.02, 0.12, 0.2), seed=sd))
    add(b, 0.22, crash(0.8, amp=0.32, decay=5.2, seed=807))
    add(b, 0.22, timpani(0.6, nf("C3"), amp=0.55, seed=808))
    c["eliminateUndercover"] = finish(b, 1.05, drive=1.2)

    # eliminateBlank：巴松“bwomp bwomp”
    b = []
    add(b, 0.0, synth(0.22, nf("F3"), partials=CLAR, amp=0.56, attack=0.02, release=0.06, sustain=0.9,
                      decay=0.4, seed=811))
    add(b, 0.26, synth(0.30, nf("Db3"), partials=CLAR, amp=0.56, attack=0.02, release=0.1, sustain=0.9,
                       decay=0.4, vib=(5.0, 0.02, 0.05, 0.1), seed=812))
    add(b, 0.26, timpani(0.4, nf("Db2"), amp=0.3, seed=813))
    c["eliminateBlank"] = finish(b, 0.9)

    # tie：定音鼓“咚—咚—”+ 镲片闷击
    b = []
    add(b, 0.0, timpani(0.4, nf("D2"), amp=0.62, seed=821))
    add(b, 0.34, timpani(0.5, nf("D2"), amp=0.66, seed=822))
    add(b, 0.0, crash(0.12, amp=0.3, decay=26.0, seed=823))
    add(b, 0.34, crash(0.5, amp=0.26, decay=7.0, seed=824))
    c["tie"] = finish(b, 1.02, drive=1.15)

    # winCivilian：皇家号角（略跑调的铜管和弦 + 定音鼓 + 镲）
    b = []
    add(b, 0.0, snare_roll(0.38, 10, amp=0.2, seed=831, gain_curve=lambda x: 0.3 + 0.7 * x))
    for st, nm, d, amp, sd in ((0.00, "G4", 0.12, 0.46, 841), (0.14, "C5", 0.12, 0.46, 842),
                               (0.28, "E5", 0.14, 0.48, 843), (0.44, "G5", 0.5, 0.48, 844)):
        add(b, st, brass(d, nf(nm), amp=amp, attack=0.018, release=0.07, seed=sd))
    chord = (("C5", 0.42, 851), ("E5", 0.36, 852), ("G5", 0.4, 853), ("C6", 0.42, 854), ("C4", 0.42, 855))
    for nm, amp, sd in chord:
        detune = 2 ** (-20 / 1200.0) if sd == 853 else 1.0  # 第二小号故意偏低，制造笨拙感
        add(b, 0.98, brass(1.05, nf(nm) * detune, amp=amp, attack=0.022, release=0.2,
                           vib=(5.6, 0.022, 0.2, 0.3), seed=sd))
    add(b, 0.98, timpani(0.8, nf("C3"), amp=0.6, seed=856))
    add(b, 0.98, crash(0.95, amp=0.32, decay=4.8, seed=857))
    add(b, 2.02, brass(0.42, nf("G5"), amp=0.44, attack=0.02, release=0.1, vib=(6.0, 0.025, 0.03, 0.12), seed=858))
    c["winCivilian"] = finish(b, 2.62, drive=1.3)

    # winUndercover：弦乐颤音半音爬升（潜伏逼近）+ 惊天动地的小调“DUN DUN DUNNNN”
    b = []
    climb = [("A2", 0.00), ("Bb2", 0.22), ("B2", 0.44), ("C3", 0.66), ("C#3", 0.88)]
    for i, (nm, st) in enumerate(climb):
        trem = synth(0.26, nf(nm), partials=SAW, amp=0.34 + i * 0.04, attack=0.04, release=0.08, sustain=0.7,
                     decay=0.3, vib=None, rng_seed=860 + i, tremolo=(19.0, 0.45))
        add(b, st, biquad(trem, "lowpass", 1400.0, 0.8))
        trem_hi = synth(0.26, nf(nm) * 2.0, partials=SAW, amp=0.2 + i * 0.03, attack=0.04, release=0.08,
                        sustain=0.7, decay=0.3, rng_seed=870 + i, tremolo=(21.0, 0.5))
        add(b, st, biquad(trem_hi, "lowpass", 2000.0, 0.8))
    # 宣告
    add(b, 1.26, timpani(0.24, nf("A1"), amp=0.62, seed=881))
    add(b, 1.48, timpani(0.24, nf("A1"), amp=0.66, seed=882))
    for nm, amp, sd in (("A1", 0.66, 883), ("A2", 0.48, 884), ("C3", 0.44, 885), ("Eb3", 0.4, 886), ("E3", 0.34, 887)):
        add(b, 1.70, low_brass(1.12, nf(nm), amp=amp, vib=(5.4, 0.03, 0.42, 0.35),
                               droop=(0.62, 0.085), seed=sd))
    add(b, 1.70, timpani(0.95, nf("A1"), amp=0.78, seed=888))
    add(b, 1.70, crash(0.95, amp=0.34, decay=4.4, seed=889))
    add(b, 2.74, woodblock(1300.0, 0.06, amp=0.24, seed=890))
    c["winUndercover"] = finish(b, 2.9, drive=1.55)

    return c


# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------

CUES = ["tap", "flip", "next", "confirm", "shuffle", "tick", "timerEnd",
        "eliminateCivilian", "eliminateUndercover", "eliminateBlank", "tie",
        "winCivilian", "winUndercover"]

PACKS = {"classic": compose_classic, "retro": compose_retro, "drama": compose_drama}


def main():
    total_bytes = 0
    failures = []
    for pack, fn in PACKS.items():
        clips = fn()
        missing = [cue for cue in CUES if cue not in clips]
        extra = [cue for cue in clips if cue not in CUES]
        if missing or extra:
            failures.append((pack, missing, extra))
        for cue in CUES:
            buf = clips[cue]
            dur = len(buf) / SR
            peak = max(abs(v) for v in buf)
            rms = math.sqrt(sum(v * v for v in buf) / max(1, len(buf)))
            path = os.path.join(OUT_DIR, pack, cue + ".wav")
            write_wav(path, buf)
            size = os.path.getsize(path)
            total_bytes += size
            flag = ""
            if dur > 3.05 or peak > 0.95:
                flag = "  <-- CHECK"
            print("%-8s %-22s %5.2fs  peak=%.2f rms=%.3f  %6.1f KB%s" % (pack, cue, dur, peak, rms, size / 1024.0, flag))
    print("TOTAL: %d files, %.2f MB" % (len(PACKS) * len(CUES), total_bytes / 1048576.0))
    if failures:
        raise SystemExit("cues mismatch: %r" % (failures,))


if __name__ == "__main__":
    main()
