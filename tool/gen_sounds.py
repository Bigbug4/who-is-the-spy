#!/usr/bin/env python3
"""Synthesize the built-in UI sound effects (PCM 16-bit mono WAV, no external deps)."""
import math, random, struct, wave, os

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'sounds')

def write(name, samples):
    peak = max(1e-9, max(abs(s) for s in samples))
    data = b''.join(struct.pack('<h', int(max(-1, min(1, s / peak * 0.85)) * 32767)) for s in samples)
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(data)

def env(i, n, attack=0.004, power=3.0):
    t = i / n
    a = min(1.0, i / max(1, attack * SR))
    return a * (1 - t) ** power

def tone(freq_start, freq_end, dur, power=3.0, harmonics=(1.0,)):
    n = int(SR * dur)
    out = []
    phase = 0.0
    for i in range(n):
        f = freq_start + (freq_end - freq_start) * (i / n)
        phase += 2 * math.pi * f / SR
        v = sum(h * math.sin(phase * k) for k, h in enumerate(harmonics, 1))
        out.append(v * env(i, n, power=power))
    return out

def mix(*parts):
    n = max(len(p) for p in parts)
    out = [0.0] * n
    for p in parts:
        for i, v in enumerate(p):
            out[i] += v
    return out

def silence(dur):
    return [0.0] * int(SR * dur)

def seq(*parts):
    out = []
    for p in parts:
        out.extend(p)
    return out

def noise(dur, decay=2.0, lowpass=0.25):
    n = int(SR * dur)
    rnd = random.Random(7)
    out, prev = [], 0.0
    for i in range(n):
        prev += lowpass * (rnd.uniform(-1, 1) - prev)
        out.append(prev * (1 - i / n) ** decay)
    return out

os.makedirs(OUT, exist_ok=True)
# tap: soft wooden click
write('tap.wav', mix(tone(1180, 760, 0.05, power=5, harmonics=(1.0, 0.25)), [0.35 * x for x in noise(0.02, 6, 0.6)]))
# flip: card whoosh + bright ping
write('flip.wav', mix([0.55 * x for x in noise(0.16, 1.6, 0.18)], tone(520, 1040, 0.16, power=2.2, harmonics=(0.8, 0.2)), tone(1320, 1320, 0.09, power=4, harmonics=(0.35,))))
# next: two-step rising blip
write('next.wav', seq(tone(620, 660, 0.07, power=3), silence(0.02), tone(880, 940, 0.10, power=3)))
# confirm: warm chord
write('confirm.wav', mix(tone(660, 660, 0.28, power=3.2, harmonics=(1.0, 0.3)), tone(990, 990, 0.28, power=3.4, harmonics=(0.7,)), tone(1320, 1320, 0.22, power=4, harmonics=(0.35,))))
# eliminate: descending thud
write('eliminate.wav', mix(tone(420, 150, 0.34, power=1.8, harmonics=(1.0, 0.45, 0.2)), [0.4 * x for x in noise(0.05, 4, 0.4)]))
# tie: knocking double-beep
write('tie.wav', seq(tone(520, 512, 0.10, power=2.5, harmonics=(1.0, 0.3)), silence(0.07), tone(430, 420, 0.14, power=2.2, harmonics=(1.0, 0.3))))
# win: bright arpeggio
win_notes = [(523.25, 0.10), (659.25, 0.10), (783.99, 0.10), (1046.5, 0.34)]
write('win.wav', seq(*[tone(f, f, d, power=2.6, harmonics=(1.0, 0.4, 0.18)) for f, d in win_notes]))
# lose: low descending two notes
write('lose.wav', seq(tone(392, 370, 0.16, power=2.2, harmonics=(1.0, 0.5, 0.2)), silence(0.04), tone(293.66, 246.94, 0.38, power=1.9, harmonics=(1.0, 0.5, 0.25))))
# tick: clock tick
write('tick.wav', mix(tone(1400, 900, 0.03, power=6, harmonics=(1.0, 0.2)), [0.2 * x for x in noise(0.012, 8, 0.7)]))
# shuffle: card riffle
rnd = random.Random(3)
parts = []
for k in range(7):
    parts.append([rnd.uniform(0.4, 0.9) * x for x in noise(0.028, 4, 0.55)])
    parts.append(silence(0.012))
write('shuffle.wav', seq(*parts))
print('generated:', sorted(os.listdir(OUT)))
