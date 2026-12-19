"""Offline transient evidence for the chart generator. Times are in seconds."""
import json
import math
import sys
from pathlib import Path

import numpy as np
from scipy import fft, ndimage, signal
import soundfile as sf

RATE = 22050
HOP = 110  # just under 5 ms


def spectral_attacks(samples, window, edges):
    """Positive log-spectral change, suppressing small pitch slides and vibrato."""
    audio = np.pad(samples, (window // 2, window // 2))
    frames = np.lib.stride_tricks.sliding_window_view(audio, window)[::HOP]
    bins = np.searchsorted(fft.rfftfreq(window, 1 / RATE), edges)
    taper = np.hanning(window).astype(np.float32)
    attacks = np.zeros((len(frames), len(edges) - 1), dtype=np.float32)
    # Overlap chunks by two hops so flux is continuous across block boundaries.
    for start in range(2, len(frames), 1024):
        block = frames[start - 2:start + 1024]
        mag = np.abs(fft.rfft(block * taper)) / window
        spectrum = np.log1p(600 * mag)
        floor = ndimage.maximum_filter1d(spectrum[:-2], 3, axis=1)
        flux = np.maximum(0, spectrum[2:] - floor)
        for j, (lo, hi) in enumerate(zip(bins, bins[1:])):
            attacks[start:start + len(flux), j] = flux[:, lo:hi].mean(axis=1)
    # Two-hop difference peaks roughly one hop after the attack.
    return np.roll(attacks, -1, axis=0)


def detect(samples):
    if len(samples) < RATE // 4:
        return []
    # Slow windows resolve kick/bass, short windows retain precise snare and hat attacks.
    flux = np.column_stack((
        spectral_attacks(samples, 1024, [25, 130, 360]),
        spectral_attacks(samples, 256, [360, 1800, 5300, 10500]),
    ))
    local = ndimage.uniform_filter1d(flux ** 2, 401, axis=0)
    floor = np.maximum(np.percentile(flux, 95, axis=0) * 0.24, 0.012)
    salience = np.maximum(flux / np.maximum(np.sqrt(np.maximum(local, 0)), floor) - 1, 0)
    envelope = 0.52 * salience.max(axis=1) + 0.48 * salience.mean(axis=1)
    peaks, _ = signal.find_peaks(envelope, distance=11, prominence=0.7, height=1.05)
    result = []
    for i in peaks:
        # Reward simultaneous attacks in distinct frequency ranges.
        bands = salience[i - 2:i + 3].max(axis=0) if i >= 2 else salience[i]
        votes = int((bands >= 1.0).sum())
        confidence = min(1.0, float(envelope[i]) / 5 + 0.085 * votes)
        result.append([round(i * HOP / RATE, 5), round(confidence, 4), int(bands.argmax()), votes])
    return result


def analyze(path):
    audio, rate = sf.read(path, dtype="float32", always_2d=True)
    mono = audio.mean(axis=1)
    if rate != RATE:
        div = math.gcd(rate, RATE)
        mono = signal.resample_poly(mono, RATE // div, rate // div)
    return detect(mono)


if __name__ == "__main__":
    Path(sys.argv[2]).write_text(json.dumps(analyze(sys.argv[1])), encoding="utf-8")
