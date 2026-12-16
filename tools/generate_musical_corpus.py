#!/usr/bin/env python3
"""Generate deterministic synthetic WAV fixtures for the V2 musical engine.

Run from the repository root:
    python tools/generate_musical_corpus.py

The fixtures cover musical cases that the bundled real tracks do not isolate:
drumless melody, rubato/expressive timing, swing/triplets, ambient pads,
polyrhythmic motifs, metal riffing and variable tempo.
"""

from __future__ import annotations

import math
import wave
from pathlib import Path

import numpy as np


ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "audio" / "fixtures" / "intelligence"
SAMPLE_RATE = 22050


def midi_hz(note: float) -> float:
    return 440.0 * (2.0 ** ((note - 69.0) / 12.0))


def add_signal(buffer: np.ndarray, start_sec: float, signal: np.ndarray) -> None:
    start = int(round(start_sec * SAMPLE_RATE))
    if start >= len(buffer):
        return
    end = min(len(buffer), start + len(signal))
    buffer[start:end] += signal[: end - start]


def envelope(length: int, attack_sec: float, decay: float = 4.0, release_sec: float = 0.05) -> np.ndarray:
    t = np.arange(length, dtype=np.float64) / SAMPLE_RATE
    attack = max(1, int(round(attack_sec * SAMPLE_RATE)))
    release = max(1, int(round(release_sec * SAMPLE_RATE)))
    env = np.exp(-decay * t)
    env[:attack] *= np.linspace(0.0, 1.0, attack, endpoint=False)
    env[-release:] *= np.linspace(1.0, 0.0, release)
    return env


def add_tone(
    buffer: np.ndarray,
    start_sec: float,
    duration_sec: float,
    freq: float,
    amp: float = 0.18,
    harmonics: tuple[float, ...] = (1.0, 0.35, 0.16, 0.08),
    decay: float = 3.2,
    vibrato: float = 0.0,
    vibrato_hz: float = 5.2,
    attack_sec: float = 0.012,
    detune: float = 0.0,
) -> None:
    length = max(8, int(round(duration_sec * SAMPLE_RATE)))
    t = np.arange(length, dtype=np.float64) / SAMPLE_RATE
    phase_mod = 2.0 * math.pi * vibrato_hz * t
    freq_curve = freq * (1.0 + vibrato * np.sin(phase_mod))
    if detune:
        freq_curve = freq_curve * (1.0 + detune * np.sin(2.0 * math.pi * 0.7 * t))
    phase = 2.0 * math.pi * np.cumsum(freq_curve) / SAMPLE_RATE
    tone = np.zeros(length, dtype=np.float64)
    for index, weight in enumerate(harmonics, start=1):
        if freq * index > SAMPLE_RATE * 0.45:
            break
        tone += weight * np.sin(phase * index + float(index) * 0.13)
    tone *= amp * envelope(length, attack_sec, decay=decay)
    add_signal(buffer, start_sec, tone)


def add_noise_hit(
    buffer: np.ndarray,
    start_sec: float,
    duration_sec: float,
    amp: float,
    rng: np.random.Generator,
    lowpass_hz: float | None = None,
    highpass_hz: float | None = None,
    decay: float = 20.0,
) -> None:
    length = max(8, int(round(duration_sec * SAMPLE_RATE)))
    noise = rng.normal(0.0, 1.0, length)
    if lowpass_hz is not None:
        spectrum = np.fft.rfft(noise)
        freq = np.fft.rfftfreq(length, 1.0 / SAMPLE_RATE)
        spectrum[freq > lowpass_hz] *= 0.05
        noise = np.fft.irfft(spectrum, n=length)
    if highpass_hz is not None:
        spectrum = np.fft.rfft(noise)
        freq = np.fft.rfftfreq(length, 1.0 / SAMPLE_RATE)
        spectrum[freq < highpass_hz] *= 0.05
        noise = np.fft.irfft(spectrum, n=length)
    env = envelope(length, 0.001, decay=decay, release_sec=min(0.03, duration_sec * 0.3))
    add_signal(buffer, start_sec, noise * env * amp)


def add_kick(buffer: np.ndarray, start_sec: float, amp: float = 0.55) -> None:
    length = int(0.18 * SAMPLE_RATE)
    t = np.arange(length, dtype=np.float64) / SAMPLE_RATE
    freq = 48.0 + 110.0 * np.exp(-38.0 * t)
    phase = 2.0 * math.pi * np.cumsum(freq) / SAMPLE_RATE
    tone = np.sin(phase) * np.exp(-16.0 * t)
    add_signal(buffer, start_sec, tone * amp)


def add_snare(buffer: np.ndarray, start_sec: float, amp: float, rng: np.random.Generator) -> None:
    add_noise_hit(buffer, start_sec, 0.16, amp, rng, highpass_hz=1100.0, decay=24.0)
    add_tone(buffer, start_sec, 0.11, 185.0, amp * 0.35, (1.0, 0.2), decay=28.0, attack_sec=0.002)


def add_hat(buffer: np.ndarray, start_sec: float, amp: float, rng: np.random.Generator) -> None:
    add_noise_hit(buffer, start_sec, 0.04, amp, rng, highpass_hz=5500.0, decay=70.0)


def add_pad(buffer: np.ndarray, start_sec: float, duration_sec: float, notes: list[int], amp: float) -> None:
    for note in notes:
        add_tone(
            buffer,
            start_sec,
            duration_sec,
            midi_hz(note),
            amp,
            (1.0, 0.25, 0.1, 0.04),
            decay=0.35,
            detune=0.0025,
            attack_sec=0.25,
        )


def normalize(buffer: np.ndarray, peak: float = 0.88) -> np.ndarray:
    maximum = float(np.max(np.abs(buffer)))
    if maximum > 1e-9:
        buffer = buffer * (peak / maximum)
    return np.clip(buffer, -1.0, 1.0)


def write_wav(name: str, buffer: np.ndarray) -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    path = OUT_DIR / name
    data = normalize(buffer)
    pcm = np.int16(np.round(data * 32767.0))
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SAMPLE_RATE)
        handle.writeframes(pcm.tobytes())
    print(f"{name}: {len(buffer) / SAMPLE_RATE:.2f}s, {path.stat().st_size / 1024:.0f} KiB")


def make_drumless_melody() -> None:
    duration = 14.0
    buffer = np.zeros(int(duration * SAMPLE_RATE))
    beat = 0.6  # 100 BPM
    motif = [60, 64, 67, 64]
    variation = [62, 65, 69, 65]
    melody = motif + motif + variation + motif + motif
    for bar in range(5):
        bar_start = 0.5 + bar * 4 * beat
        add_pad(buffer, bar_start, 4 * beat * 0.95, [48, 55, 60] if bar % 2 == 0 else [50, 57, 62], 0.035)
    for index, note in enumerate(melody[:24]):
        t = 0.5 + index * beat * 0.5
        add_tone(buffer, t, beat * 0.46, midi_hz(note), 0.22, (1.0, 0.45, 0.18, 0.07), decay=4.0)
    write_wav("drumless_melody.wav", buffer)


def make_rubato_expressivo() -> None:
    duration = 16.0
    buffer = np.zeros(int(duration * SAMPLE_RATE))
    phrase = [57, 60, 64, 67, 69, 67, 64, 60, 62, 65, 69, 72, 69, 65, 62, 57]
    t = 0.4
    for index, note in enumerate(phrase):
        progress = index / max(len(phrase) - 1, 1)
        step = 0.42 + 0.28 * math.sin(progress * math.pi * 1.4) + 0.10 * math.sin(progress * math.pi * 4.0)
        add_tone(buffer, t, step * 1.7, midi_hz(note), 0.20, (1.0, 0.42, 0.16, 0.06), decay=2.4, vibrato=0.004)
        if index % 4 == 0:
            add_pad(buffer, t, step * 3.8, [note - 12, note - 5], 0.025)
        t += step
    write_wav("rubato_expressivo.wav", buffer)


def make_swing_triplets() -> None:
    duration = 12.0
    buffer = np.zeros(int(duration * SAMPLE_RATE))
    rng = np.random.default_rng(104)
    beat = 0.5  # 120 BPM
    for bar in range(6):
        bar_start = 0.2 + bar * 4 * beat
        for beat_index in range(4):
            t = bar_start + beat_index * beat
            add_tone(buffer, t, beat * 0.8, midi_hz([36, 40, 43, 40][beat_index]), 0.24, (1.0, 0.4, 0.12), decay=4.5)
            if beat_index in (1, 3):
                add_snare(buffer, t, 0.18, rng)
            # Swung 8ths: 2/3 beat + 1/3 beat (triplet feel).
            add_hat(buffer, t, 0.08, rng)
            add_hat(buffer, t + beat * 2.0 / 3.0, 0.065, rng)
        for arp_index, note in enumerate([60, 64, 67, 69, 67, 64]):
            t = bar_start + arp_index * beat * 2.0 / 3.0
            add_tone(buffer, t, 0.16, midi_hz(note), 0.13, (1.0, 0.3, 0.1), decay=8.0)
    write_wav("swing_triplets.wav", buffer)


def make_ambient_pad() -> None:
    duration = 16.0
    buffer = np.zeros(int(duration * SAMPLE_RATE))
    add_pad(buffer, 0.2, 7.5, [45, 52, 57, 64], 0.06)
    add_pad(buffer, 7.2, 7.8, [43, 50, 55, 62], 0.06)
    for t, note in [(2.5, 76), (5.8, 79), (9.2, 74), (12.4, 71)]:
        add_tone(buffer, t, 1.8, midi_hz(note), 0.10, (1.0, 0.15, 0.05), decay=1.2, attack_sec=0.06)
    write_wav("ambient_pad.wav", buffer)


def make_polyrhythm_motif() -> None:
    duration = 12.0
    buffer = np.zeros(int(duration * SAMPLE_RATE))
    rng = np.random.default_rng(105)
    beat = 0.5
    for bar in range(6):
        bar_start = 0.2 + bar * 4 * beat
        for i in range(4):
            add_kick(buffer, bar_start + i * beat, 0.32)
            add_hat(buffer, bar_start + i * beat + beat * 0.5, 0.055, rng)
        for i in range(6):
            note = [72, 76, 79, 76, 74, 71][i]
            add_tone(buffer, bar_start + i * beat * 2.0 / 3.0, 0.17, midi_hz(note), 0.16, (1.0, 0.3), decay=8.0)
        for i in range(3):
            add_noise_hit(buffer, bar_start + i * beat * 4.0 / 3.0, 0.12, 0.18, rng, highpass_hz=900.0, decay=26.0)
    write_wav("polyrhythm_motif.wav", buffer)


def make_metal_riff() -> None:
    duration = 12.0
    buffer = np.zeros(int(duration * SAMPLE_RATE))
    rng = np.random.default_rng(106)
    beat = 0.375  # 160 BPM
    riff = [40, 40, 43, 40, 45, 43, 40, 38]
    for bar in range(7):
        bar_start = 0.15 + bar * 4 * beat
        for i in range(4):
            t = bar_start + i * beat
            add_kick(buffer, t, 0.34)
            if i in (1, 3):
                add_snare(buffer, t, 0.22, rng)
            add_hat(buffer, t + beat * 0.5, 0.07, rng)
        for i in range(8):
            t = bar_start + i * beat * 0.5
            note = riff[(i + bar) % len(riff)]
            add_tone(buffer, t, beat * 0.42, midi_hz(note), 0.16, (1.0, 0.7, 0.45, 0.25, 0.15), decay=13.0)
        if bar in (0, 4):
            add_noise_hit(buffer, bar_start, 0.7, 0.12, rng, highpass_hz=3000.0, decay=8.0)
    write_wav("metal_riff.wav", buffer)


def make_variable_tempo() -> None:
    duration = 16.0
    buffer = np.zeros(int(duration * SAMPLE_RATE))
    rng = np.random.default_rng(107)
    t = 0.25
    index = 0
    notes = [60, 62, 64, 67, 69, 67, 64, 62]
    while t < duration - 0.4:
        progress = t / duration
        # 96 -> 136 -> 104 BPM smooth curve
        bpm = 96.0 + 40.0 * math.sin(progress * math.pi)
        beat = 60.0 / bpm
        add_kick(buffer, t, 0.26)
        add_hat(buffer, t + beat * 0.5, 0.07, rng)
        add_tone(buffer, t, beat * 0.8, midi_hz(notes[index % len(notes)]), 0.16, (1.0, 0.35, 0.12), decay=5.0)
        t += beat
        index += 1
    write_wav("variable_tempo_study.wav", buffer)


def main() -> None:
    make_drumless_melody()
    make_rubato_expressivo()
    make_swing_triplets()
    make_ambient_pad()
    make_polyrhythm_motif()
    make_metal_riff()
    make_variable_tempo()


if __name__ == "__main__":
    main()
