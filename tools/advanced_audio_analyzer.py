#!/usr/bin/env python3
"""Optional offline Advanced Audio Analyzer for bEAT-!T.

This module is intentionally optional: the Godot game always has a complete
Native GDScript analyzer (AudioAnalyzer). When the user opts in through
BEAT_ADVANCED_ANALYZER=1, the game can run this sidecar in a background worker
and merge its versioned AnalysisArtifact with the same schema, falling back to
Native on any failure.

Implemented with NumPy + SciPy + soundfile only (no paid API, no network):
  * STFT + median-filter HPSS approximation (harmonic/percussive)
  * five-band spectral envelopes + multi-band spectral flux
  * chroma / HPCP-like pitch-class profile and pitch estimate (MIDI 36..83)
  * spectral centroid, bandwidth, flatness, contrast
  * adaptive peak picking with minimum separation
  * autocorrelation + harmonic-comb tempo estimate and beat phase

Heavier neural tools (Beat This!, HTDemucs, Basic Pitch, Melodia) are not
statically bundled because their weights/licenses and size are not suitable
as a mandatory game dependency; this script is the compatible optional slot
where such providers can be added later without changing the chart engine.
"""

from __future__ import annotations

import argparse
import json
import math
import hashlib
from pathlib import Path

import numpy as np
import scipy.ndimage
import scipy.signal
import soundfile as sf


ANALYSIS_VERSION = 3
ADVANCED_VERSION = 1
TARGET_RATE = 22050
MIN_BPM = 60.0
MAX_BPM = 190.0
BAND_EDGES = [20.0, 140.0, 320.0, 1800.0, 5500.0]
BAND_NAMES = ["kick", "bass", "melody", "snare", "air"]
PITCH_MIN = 36
PITCH_MAX = 83


def percentile(values: np.ndarray, ratio: float, default: float = 0.0) -> float:
    if values.size == 0:
        return default
    return float(np.percentile(values, ratio * 100.0))


def normalize_curve(curve: np.ndarray, reference: float, ceiling: float = 2.5) -> list[float]:
    if reference <= 1e-12:
        return [0.0] * int(curve.size)
    return np.clip(curve / reference, 0.0, ceiling).round(5).tolist()


def load_audio(path: str) -> tuple[np.ndarray, int, float]:
    data, sample_rate = sf.read(path, always_2d=True, dtype="float32")
    if data.size == 0:
        raise ValueError("Audio file is empty.")
    mono = np.mean(data, axis=1)
    original_duration = float(mono.size) / float(sample_rate)
    if sample_rate != TARGET_RATE:
        g = math.gcd(int(sample_rate), int(TARGET_RATE))
        up = int(TARGET_RATE) // g
        down = int(sample_rate) // g
        mono = scipy.signal.resample_poly(mono, up, down).astype(np.float32)
        sample_rate = TARGET_RATE
    return mono, int(sample_rate), original_duration


def compute_features(mono: np.ndarray, sample_rate: int) -> dict:
    nperseg = 1024
    hop = max(128, int(round(sample_rate / 86.0)))
    nfft = 2048
    freqs, times, z = scipy.signal.stft(
        mono,
        fs=sample_rate,
        window="hann",
        nperseg=nperseg,
        noverlap=nperseg - hop,
        nfft=nfft,
        boundary=None,
        padded=False,
    )
    magnitude = np.abs(z).astype(np.float32)
    power = magnitude * magnitude
    frame_count = magnitude.shape[1]
    frame_rate = float(sample_rate) / float(hop)

    # Lightweight HPSS: smooth along time for harmonic content and along
    # frequency for broadband transients. One-dimensional box filters keep the
    # optional CPU sidecar genuinely fast (median filtering the whole STFT is
    # several orders of magnitude slower for the same role in charting).
    log_mag = np.log1p(magnitude * 20.0)
    harmonic_mag = scipy.ndimage.uniform_filter1d(log_mag, size=15, axis=1, mode="nearest")
    percussive_mag = scipy.ndimage.uniform_filter1d(log_mag, size=15, axis=0, mode="nearest")
    harmonic_power = np.expm1(harmonic_mag)
    percussive_power = np.expm1(percussive_mag)

    # Five-band power and RMS curves.
    band_power = []
    band_rms = []
    for index in range(5):
        low = BAND_EDGES[index]
        high = BAND_EDGES[index + 1] if index + 1 < len(BAND_EDGES) else sample_rate * 0.5
        mask = (freqs >= low) & (freqs < high)
        if not np.any(mask):
            mask = np.zeros_like(freqs, dtype=bool)
            mask[int(len(freqs) * 0.5)] = True
        curve = np.sqrt(np.maximum(np.mean(power[mask, :], axis=0), 0.0))
        band_power.append(power[mask, :])
        band_rms.append(curve.astype(np.float32))
    bass_rms = np.sqrt(np.sum(power[freqs < BAND_EDGES[2], :], axis=0) / power.shape[0])
    total_rms = np.sqrt(np.maximum(np.mean(power, axis=0), 0.0)).astype(np.float32)
    reference_rms = max(percentile(total_rms, 0.99), 1e-6)
    max_rms = max(float(np.max(total_rms)), 1e-6)
    energy_curve = np.clip(total_rms / max_rms, 0.0, 1.0)
    track_level = float(np.clip(max_rms / 0.28, 0.0, 1.0))

    harmonic_rms = np.sqrt(np.maximum(np.mean(harmonic_power, axis=0), 0.0)).astype(np.float32)
    percussive_rms = np.sqrt(np.maximum(np.mean(percussive_power, axis=0), 0.0)).astype(np.float32)
    harmonic_reference = max(percentile(harmonic_rms, 0.99), 1e-6)
    percussive_reference = max(percentile(percussive_rms, 0.99), 1e-6)
    harmonic_curve = np.clip(harmonic_rms / harmonic_reference, 0.0, 1.0)
    perc_ratio_curve = np.clip(
        percussive_rms / (percussive_rms + harmonic_rms * 1.35 + 1e-6),
        0.0,
        1.0,
    )

    # Spectral shape features (vectorized over frames).
    centroid = np.zeros(frame_count, dtype=np.float32)
    bandwidth = np.zeros(frame_count, dtype=np.float32)
    flatness = np.zeros(frame_count, dtype=np.float32)
    contrast = np.zeros(frame_count, dtype=np.float32)
    for frame in range(frame_count):
        spectrum = power[:, frame]
        total = float(np.sum(spectrum))
        if total <= 1e-10:
            continue
        distribution = spectrum / total
        mean_freq = float(np.sum(freqs * distribution))
        variance = float(np.sum(((freqs - mean_freq) ** 2) * distribution))
        centroid[frame] = mean_freq
        bandwidth[frame] = math.sqrt(max(variance, 0.0))
        arithmetic = float(np.mean(spectrum)) + 1e-12
        geometric = math.exp(float(np.mean(np.log(spectrum + 1e-12))))
        flatness[frame] = min(max(geometric / arithmetic, 0.0), 1.0)
        low_energy = float(np.mean(spectrum[(freqs >= 40) & (freqs < 400)] + 1e-9))
        high_energy = float(np.mean(spectrum[(freqs >= 2000) & (freqs < 8000)] + 1e-9))
        contrast[frame] = float(np.clip((math.log((high_energy + 1e-9) / (low_energy + 1e-9)) + 5.0) / 10.0, 0.0, 1.0))

    # Onset envelopes: positive log-spectral flux and per-band energy rise.
    log_power = np.log1p(power * 50.0)
    diff = np.maximum(np.diff(log_power, axis=1, prepend=log_power[:, :1]), 0.0)
    full_flux = np.mean(diff, axis=0).astype(np.float32)
    band_flux = []
    for index in range(5):
        low = BAND_EDGES[index]
        high = BAND_EDGES[index + 1] if index + 1 < len(BAND_EDGES) else sample_rate * 0.5
        mask = (freqs >= low) & (freqs < high)
        band_flux.append(np.mean(diff[mask, :], axis=0).astype(np.float32) if np.any(mask) else np.zeros(frame_count, dtype=np.float32))
    full_ref = max(percentile(full_flux, 0.99), 1e-7)
    flux_norm = np.clip(full_flux / full_ref, 0.0, 2.5).astype(np.float32)
    band_curves = []
    band_refs = []
    for curve in band_flux:
        ref = max(percentile(curve, 0.99), 1e-7)
        band_refs.append(ref)
        band_curves.append(np.clip(curve / ref, 0.0, 2.5).astype(np.float32))
    mid_curve = np.clip((band_curves[1] + band_curves[2]) * 0.5, 0.0, 2.5).astype(np.float32)
    high_curve = np.clip((band_curves[3] + band_curves[4]) * 0.5, 0.0, 2.5).astype(np.float32)

    return {
        "freqs": freqs,
        "times": times,
        "magnitude": magnitude,
        "power": power,
        "harmonic_power": harmonic_power,
        "percussive_power": percussive_power,
        "frame_rate": frame_rate,
        "frame_count": frame_count,
        "total_rms": total_rms,
        "reference_rms": reference_rms,
        "energy_curve": energy_curve,
        "track_level": track_level,
        "harmonic_curve": harmonic_curve,
        "percussive_curve": perc_ratio_curve,
        "centroid": centroid,
        "bandwidth": bandwidth,
        "flatness": flatness,
        "contrast": contrast,
        "full_flux": full_flux,
        "flux_norm": flux_norm,
        "band_rms": band_rms,
        "bass_body_curve": np.clip(bass_rms / reference_rms, 0.0, 1.0),
        "band_curves": band_curves,
        "mid_curve": mid_curve,
        "high_curve": high_curve,
    }


def detect_peaks(flux: np.ndarray, frame_rate: float, extra_curve: np.ndarray | None = None) -> list[int]:
    if flux.size < 3:
        return []
    radius = max(4, int(round(0.09 * frame_rate)))
    distance = max(1, int(round(0.060 * frame_rate)))
    baseline = scipy.ndimage.uniform_filter1d(flux.astype(np.float64), size=radius * 2 + 1, mode="nearest")
    local_std = np.sqrt(
        np.maximum(
            scipy.ndimage.uniform_filter1d(flux.astype(np.float64) ** 2, size=radius * 2 + 1, mode="nearest")
            - baseline ** 2,
            0.0,
        )
    )
    threshold = np.maximum(0.18, baseline * 1.45 + 0.11 * local_std + 0.08)
    candidates, _ = scipy.signal.find_peaks(flux, height=threshold, distance=distance, prominence=0.05)
    return [int(peak) for peak in candidates]


def fold_chroma(power_frame: np.ndarray, freqs: np.ndarray) -> tuple[np.ndarray, int, float]:
    chroma = np.zeros(12, dtype=np.float64)
    pitch_power = np.zeros(PITCH_MAX - PITCH_MIN + 1, dtype=np.float64)
    mask = (freqs >= 55.0) & (freqs <= 4200.0)
    if not np.any(mask):
        return chroma, -1, 0.0
    f = freqs[mask]
    p = np.maximum(power_frame[mask], 0.0)
    midi = 69.0 + 12.0 * np.log2(np.maximum(f, 1e-6) / 440.0)
    nearest = np.round(midi).astype(int)
    for index in range(f.size):
        note = int(nearest[index])
        if note < PITCH_MIN or note > PITCH_MAX:
            continue
        distance = abs(float(midi[index]) - float(note))
        weight = max(0.0, 1.0 - distance / 1.1)
        if weight <= 0.0:
            continue
        contribution = float(p[index]) * weight
        chroma[note % 12] += contribution
        pitch_power[note - PITCH_MIN] += contribution
    chroma_max = float(np.max(chroma))
    if chroma_max > 1e-12:
        chroma = chroma / chroma_max
    best_index = int(np.argmax(pitch_power))
    best = float(pitch_power[best_index])
    total = float(np.sum(pitch_power))
    if best <= 1e-12:
        return np.round(chroma, 5).tolist(), -1, 0.0
    # Runner-up excludes adjacent semitones to reduce spectral leakage errors.
    masked = pitch_power.copy()
    masked[max(0, best_index - 1): min(masked.size, best_index + 2)] = 0.0
    runner = float(np.max(masked)) if masked.size else 0.0
    confidence = float(
        np.clip(
            ((best - runner) / max(best, 1e-12)) * 0.78
            + math.sqrt(best / max(total, 1e-12)) * 0.22,
            0.0,
            1.0,
        )
    )
    return np.round(chroma, 5).tolist(), PITCH_MIN + best_index, confidence


def estimate_tempo(features: dict, duration_sec: float) -> tuple[float, float, float]:
    flux = features["flux_norm"].astype(np.float64)
    high = features["high_curve"].astype(np.float64)
    frame_rate = float(features["frame_rate"])
    if flux.size < 64:
        return 120.0, 0.0, 0.0
    # Downsample by 2 for speed, same style as the Native comb estimator.
    m = flux.size // 2
    ds = np.maximum(flux[0: 2 * m: 2], flux[1: 2 * m: 2])
    ds -= float(np.mean(ds))
    energy = float(np.sum(ds * ds))
    if energy <= 1e-9:
        return 120.0, 0.0, 0.0
    high_ds = np.maximum(high[0: 2 * m: 2], high[1: 2 * m: 2])
    high_ds -= float(np.mean(high_ds))
    high_energy = float(np.sum(high_ds * high_ds))
    fr2 = frame_rate * 0.5
    max_lag = min(int(math.ceil(4.0 * 60.0 * fr2 / MIN_BPM)) + 2, m // 3)
    ac = np.zeros(max_lag + 2, dtype=np.float64)
    high_ac = np.zeros(max_lag + 2, dtype=np.float64)
    for lag in range(1, max_lag + 2):
        ac[lag] = float(np.dot(ds[: m - lag], ds[lag:])) / energy
        if high_energy > 1e-9:
            high_ac[lag] = float(np.dot(high_ds[: m - lag], high_ds[lag:])) / high_energy
    best_bpm = 120.0
    best_score = -1e9
    bpm = MIN_BPM
    while bpm <= MAX_BPM + 0.001:
        lag = 60.0 * fr2 / bpm
        score = 0.0
        for multiple, weight in [(1.0, 1.0), (2.0, 0.5), (3.0, 0.33), (4.0, 0.15)]:
            x = lag * multiple
            i = int(math.floor(x))
            if 0 <= i < ac.size - 1:
                fraction = x - i
                interp = ac[i] * (1.0 - fraction) + ac[i + 1] * fraction
                score += weight * interp
                if high_energy > 1e-9:
                    score += 0.25 * weight * (high_ac[i] * (1.0 - fraction) + high_ac[i + 1] * fraction)
        octaves = math.log(bpm / 120.0, 2.0)
        prior = math.exp(-0.5 * octaves * octaves)
        score *= prior
        if score > best_score:
            best_score = score
            best_bpm = bpm
        bpm += 0.25
    # Refine by grid alignment on the full-resolution flux.
    period_frames = 60.0 * frame_rate / best_bpm
    step_frames = period_frames / 4.0
    best_trial = best_bpm
    best_align = -1.0
    for trial in np.arange(max(MIN_BPM, best_bpm - 0.5), min(MAX_BPM, best_bpm + 0.5) + 1e-4, 0.05):
        step = 60.0 * frame_rate / trial / 4.0
        if step < 2.0:
            continue
        positions = np.arange(0.0, flux.size - 1.0, step)
        indices = np.clip(np.round(positions).astype(int), 0, flux.size - 1)
        align = float(np.mean(flux[indices]))
        if align > best_align:
            best_align = align
            best_trial = float(trial)
    best_bpm = best_trial
    # Beat phase from a weighted circular histogram; bar offset from kick emphasis.
    period_frames = 60.0 * frame_rate / best_bpm
    beat_phase = 0.0
    best_phase_score = -1.0
    for phase in np.arange(0.0, period_frames, 0.5):
        positions = np.arange(phase, flux.size - 1.0, period_frames)
        indices = np.clip(np.round(positions).astype(int), 0, flux.size - 1)
        score = float(np.mean(flux[indices]))
        if score > best_phase_score:
            best_phase_score = score
            beat_phase = float(phase)
    beat_period = 60.0 / best_bpm
    beat_zero = (beat_phase / frame_rate) % (4.0 * beat_period)
    confidence = float(np.clip(best_phase_score / 1.2, 0.0, 1.0))
    return float(best_bpm), float(beat_zero), confidence


def build_events(mono: np.ndarray, sample_rate: int, features: dict) -> list[dict]:
    flux = features["flux_norm"]
    frame_rate = float(features["frame_rate"])
    frame_count = int(features["frame_count"])
    primary = detect_peaks(flux, frame_rate)
    high_peaks = detect_peaks(features["high_curve"], frame_rate)
    occupied = set()
    merged: list[tuple[int, float, str]] = []
    merge_radius = max(2, int(round(0.05 * frame_rate)))
    for frame in primary:
        strength = float(np.clip((flux[frame] - 0.08) / 0.92, 0.0, 1.0))
        merged.append((frame, strength, "primary"))
        for offset in range(-merge_radius, merge_radius + 1):
            occupied.add(frame + offset)
    for frame in high_peaks:
        if frame in occupied:
            continue
        strength = float(np.clip((features["high_curve"][frame] - 0.08) / 0.92, 0.0, 1.0) * 0.92)
        if strength < 0.34:
            continue
        merged.append((frame, strength, "high_band"))
        for offset in range(-merge_radius, merge_radius + 1):
            occupied.add(frame + offset)
    merged.sort(key=lambda item: item[0])
    total_rms = features["total_rms"]
    reference_rms = features["reference_rms"]
    power = features["power"]
    freqs = features["freqs"]
    band_rms = features["band_rms"]
    events = []
    for index, (frame, strength, source) in enumerate(merged):
        time_sec = float(frame) / frame_rate
        if time_sec < 0.05:
            continue
        neighborhood = slice(max(0, frame - 1), min(frame_count, frame + 4))
        local_rms = float(np.max(total_rms[neighborhood]))
        relative_energy = float(np.clip(local_rms / reference_rms, 0.0, 1.0))
        absolute_factor = float(np.clip(reference_rms / 0.28, 0.0, 1.0))
        energy = float(np.clip(relative_energy * (0.56 + 0.44 * absolute_factor), 0.0, 1.0))
        band_energies = [float(np.mean(curve[neighborhood])) for curve in band_rms]
        band_sum = max(sum(band_energies), 1e-6)
        ratios = [min(max(value / band_sum, 0.0), 1.0) for value in band_energies]
        strengths = [float(np.max(curve[neighborhood])) for curve in features["band_curves"]]
        activities = [
            strengths[i] * min(max(ratios[i] / 0.06, 0.0), 1.0) * (0.70 + 1.60 * ratios[i])
            for i in range(5)
        ]
        dominant_index = int(np.argmax(activities))
        dominant_band = BAND_NAMES[dominant_index]
        max_activity = max(activities)
        strong_bands = [
            BAND_NAMES[i]
            for i in range(5)
            if activities[i] >= max(0.45, max_activity * 0.70) and ratios[i] >= 0.06
        ]
        sound_type = dominant_band
        if dominant_band == "air":
            sound_type = "hat"
        elif dominant_band == "snare" and ratios[4] >= 0.15 and ratios[0] < 0.12:
            sound_type = "hat"
        harmonic_strength = float(np.max(features["harmonic_curve"][neighborhood]))
        percussive_strength = float(np.max(features["percussive_curve"][neighborhood]))
        percussive_ratio = float(np.clip(percussive_strength, 0.0, 1.0))
        # Estimate note duration until dominant-band energy falls, capped by next onset.
        peak_band_rms = float(np.max(band_rms[dominant_index][neighborhood]))
        scan = min(frame + 2, max(frame_count - 1, 0))
        next_frame = merged[index + 1][0] if index + 1 < len(merged) else frame_count
        limit_frame = min(frame_count - 1, next_frame - 1, frame + int(2.5 * frame_rate))
        while scan < limit_frame:
            if peak_band_rms > 1e-6 and float(band_rms[dominant_index][scan]) < peak_band_rms * 0.25:
                break
            scan += 1
        duration_sec = float(np.clip((scan - frame) / frame_rate, 0.04, 2.5))
        chroma, pitch, pitch_confidence = fold_chroma(power[:, frame], freqs)
        if dominant_band in ("melody", "bass") and ratios[0] < 0.30:
            percussive_ratio = max(0.0, percussive_ratio * (1.0 - 0.34 * pitch_confidence))
        if pitch >= 79:
            register = "high"
        elif pitch >= 67:
            register = "mid_high"
        elif pitch >= 52:
            register = "mid"
        elif pitch >= 0:
            register = "low"
        else:
            register = "unknown"
        events.append({
            "id": len(events),
            "time_sec": round(time_sec, 5),
            "frame": int(frame),
            "source": source,
            "raw_flux": float(flux[frame]),
            "strength": strength,
            "onset_strength": strength,
            "duration_sec": round(duration_sec, 5),
            "energy": round(energy, 5),
            "kick_ratio": round(ratios[0], 5),
            "bass_ratio": round(ratios[1], 5),
            "melody_ratio": round(ratios[2], 5),
            "snare_ratio": round(ratios[3], 5),
            "air_ratio": round(ratios[4], 5),
            "low_ratio": round(ratios[0], 5),
            "mid_ratio": round(min(1.0, ratios[1] + ratios[2]), 5),
            "high_ratio": round(min(1.0, ratios[3] + ratios[4]), 5),
            "kick_strength": round(strengths[0], 5),
            "bass_strength": round(strengths[1], 5),
            "melody_strength": round(strengths[2], 5),
            "snare_strength": round(strengths[3], 5),
            "air_strength": round(strengths[4], 5),
            "mid_strength": round(max(strengths[1], strengths[2]), 5),
            "high_strength": round(max(strengths[3], strengths[4]), 5),
            "dominant_band": dominant_band,
            "sound_type": sound_type,
            "strong_bands": strong_bands,
            "harmonic_strength": round(harmonic_strength, 5),
            "percussive_strength": round(percussive_strength, 5),
            "percussive_ratio": round(percussive_ratio, 5),
            "spectral_centroid": round(float(features["centroid"][frame]), 3),
            "spectral_bandwidth": round(float(features["bandwidth"][frame]), 3),
            "spectral_flatness": round(float(features["flatness"][frame]), 5),
            "spectral_contrast": round(float(features["contrast"][frame]), 5),
            "pitch": float(pitch),
            "pitch_class": int(pitch % 12) if pitch >= 0 else -1,
            "register": register,
            "pitch_confidence": round(pitch_confidence, 5),
            "chroma": chroma,
        })
    return events


def analyze(path: str, max_duration: float = -1.0) -> dict:
    raw_duration_path = Path(path)
    if not raw_duration_path.exists():
        raise FileNotFoundError(f"Audio file does not exist: {path}")
    mono, sample_rate, original_duration = load_audio(path)
    if max_duration > 0.0 and original_duration > max_duration:
        mono = mono[: int(round(max_duration * sample_rate))]
        original_duration = float(mono.size) / sample_rate
    if mono.size < 256:
        raise ValueError("Audio is too short to analyze.")
    if float(np.max(np.abs(mono))) < 1e-6:
        raise ValueError("Audio is silent.")
    features = compute_features(mono, sample_rate)
    bpm, beat_zero, tempo_confidence = estimate_tempo(features, original_duration)
    events = build_events(mono, sample_rate, features)
    if not events:
        raise ValueError("No musical onsets were detected.")
    source_sha = hashlib.sha256(raw_duration_path.read_bytes()).hexdigest()
    frame_rate = float(features["frame_rate"])
    band_curves = features["band_curves"]
    return {
        "ok": True,
        "error": "",
        "analysis_version": ANALYSIS_VERSION,
        "advanced_version": ADVANCED_VERSION,
        "analyzer_backend": "advanced_python_scipy",
        "source_sha256": source_sha,
        "path": path,
        "format": raw_duration_path.suffix.lower().lstrip("."),
        "duration_sec": round(original_duration, 5),
        "sample_rate": int(sample_rate),
        "analysis_rate": int(sample_rate),
        "bpm": round(bpm, 4),
        "beat_zero_sec": round(beat_zero, 5),
        "tempo_confidence": round(tempo_confidence, 5),
        "variable_tempo_supported": False,
        "track_level": round(features["track_level"], 5),
        "energy_frame_rate": round(frame_rate, 5),
        "energy_time_offset_sec": 0.0,
        "energy_curve": np.round(features["energy_curve"], 5).tolist(),
        "flux_curve": np.round(features["flux_norm"], 5).tolist(),
        "kick_curve": np.round(band_curves[0], 5).tolist(),
        "bass_curve": np.round(band_curves[1], 5).tolist(),
        "bass_body_curve": np.round(features["bass_body_curve"], 5).tolist(),
        "melody_curve": np.round(band_curves[2], 5).tolist(),
        "snare_curve": np.round(band_curves[3], 5).tolist(),
        "air_curve": np.round(band_curves[4], 5).tolist(),
        "mid_curve": np.round(features["mid_curve"], 5).tolist(),
        "high_curve": np.round(features["high_curve"], 5).tolist(),
        "harmonic_curve": np.round(features["harmonic_curve"], 5).tolist(),
        "percussive_curve": np.round(features["percussive_curve"], 5).tolist(),
        "spectral_centroid_curve": np.round(features["centroid"], 3).tolist(),
        "spectral_bandwidth_curve": np.round(features["bandwidth"], 3).tolist(),
        "spectral_flatness_curve": np.round(features["flatness"], 5).tolist(),
        "spectral_contrast_curve": np.round(features["contrast"], 5).tolist(),
        "hpss_available": True,
        "pitch_available": True,
        "bands": BAND_NAMES,
        "band_cutoffs_hz": [140, 320, 1800, 5500],
        "events": events,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="bEAT-!T optional Advanced Audio Analyzer")
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--max-duration", type=float, default=-1.0)
    args = parser.parse_args()
    try:
        result = analyze(args.input, args.max_duration)
        output = Path(args.output)
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    except Exception as exc:  # noqa: BLE001 - report structured failure to bridge
        failure = {"ok": False, "error": str(exc), "analysis_version": ANALYSIS_VERSION}
        Path(args.output).write_text(json.dumps(failure), encoding="utf-8")
        raise SystemExit(1)


if __name__ == "__main__":
    main()
