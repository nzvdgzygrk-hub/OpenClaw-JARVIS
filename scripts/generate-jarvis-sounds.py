#!/usr/bin/env python3
import math
import random
import struct
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'apps/ios/Resources/JarvisSounds'
OUT.mkdir(parents=True, exist_ok=True)
TAU = 2 * math.pi


def write_wave(name, frames, rate):
    with wave.open(str(OUT / name), 'wb') as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(rate)
        audio.writeframes(frames)


def analysis_c():
    rate, duration = 22050, 6.0
    rng = random.Random(506)
    frames = bytearray()
    smooth = smooth2 = 0.0
    def envelope(t, center, width):
        return math.exp(-((t - center) / width) ** 2)
    def chirp(t, f0, f1, start, end):
        u = max(0, min(1, (t - start) / (end - start)))
        return math.sin(TAU * (f0 * (t - start) + .5 * (f1 - f0) * (end - start) * u * u))
    for i in range(round(duration * rate)):
        t = i / rate
        white = rng.uniform(-1, 1)
        smooth += .035 * (white - smooth)
        smooth2 += .003 * (white - smooth2)
        airy = smooth - smooth2
        fade = min(1, t / .07, (duration - t) / .18)
        bed = .048 * math.sin(TAU * 82.4 * t) + .024 * math.sin(TAU * 123.5 * t)
        scan = .7 * airy * envelope(t, .9, .72)
        downward = .11 * chirp(t, 780, 340, .45, 1.65) * envelope(t, 1.15, .42)
        chord = (.12 * math.sin(TAU * 110 * t) + .075 * math.sin(TAU * 165 * t) + .04 * math.sin(TAU * 330 * t)) * envelope(t, 2.0, 1.3)
        light = .08 * math.sin(TAU * (520 * t + 50 * math.sin(TAU * .4 * t))) * envelope(t, 1.55, .55)
        value = max(-1, min(1, (scan + downward + chord + light + 1.1 * bed) * fade))
        frames += struct.pack('<h', int(value * 32767))
    write_wave('jarvis-analysis-c.wav', frames, rate)


def digital_g_h():
    rate = 24000
    rng = random.Random(3107)
    def event(buffer, start, length, f0, f1, amp):
        n = int(length * rate)
        phase = smooth = 0.0
        for i in range(n):
            u = i / max(1, n - 1)
            phase += TAU * (f0 + (f1 - f0) * u) / rate
            smooth += .16 * (rng.uniform(-1, 1) - smooth)
            mod = (2.7 * (1 - u)) * math.sin(phase * 1.73)
            carrier = .6 * math.sin(phase + mod) + .22 * math.sin(phase * 2.013) + .18 * smooth
            envelope = math.sin(math.pi * u) ** 1.4
            k = int(start * rate) + i
            if 0 <= k < len(buffer):
                buffer[k] += amp * carrier * envelope
    def export(name, buffer):
        dry = buffer[:]
        for delay, gain in [(.037, .13), (.083, .075)]:
            d = int(delay * rate)
            for i in range(d, len(buffer)):
                buffer[i] += gain * dry[i - d]
        peak = max(abs(x) for x in buffer) or 1
        scale = min(1., .55 / peak)
        frames = bytearray()
        for i, x in enumerate(buffer):
            fade = min(1, i / (.015 * rate), (len(buffer) - 1 - i) / (.08 * rate))
            frames += struct.pack('<h', int(max(-1, min(1, x * scale * fade)) * 32767))
        write_wave(name, frames, rate)
    start = [0.] * (rate * 3)
    event(start, .06, .24, 310, 650, .23)
    event(start, .21, .53, 470, 1400, .14)
    event(start, .43, .38, 1200, 820, .10)
    event(start, .78, .85, 570, 570, .15)
    event(start, .84, .83, 850, 850, .065)
    export('jarvis-start-g.wav', start)
    work = [0.] * (rate * 9)
    for cluster in [.15, 1.05, 2.4, 3.55, 4.2, 5.25, 6.6, 7.7]:
        t = cluster
        for _ in range(rng.randint(3, 6)):
            length = rng.uniform(.022, .095)
            f0 = rng.uniform(410, 1250)
            event(work, t, length, f0, f0 * rng.uniform(.72, 1.3), rng.uniform(.055, .105))
            t += length + rng.uniform(.018, .10)
    for t in [.35, 2.15, 4.0, 6.05, 7.5]:
        event(work, t, rng.uniform(.40, .75), rng.uniform(300, 650), rng.uniform(760, 1250), .075)
    export('jarvis-work-h.wav', work)


analysis_c()
digital_g_h()
for path in sorted(OUT.glob('*.wav')):
    with wave.open(str(path), 'rb') as audio:
        assert audio.getnchannels() == 1 and audio.getsampwidth() == 2
        assert audio.getnframes() > 0
        print(f'{path.name}: {audio.getnframes() / audio.getframerate():.1f}s')
