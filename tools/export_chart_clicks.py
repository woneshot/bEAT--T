#!/usr/bin/env python3
"""Export a bEAT-!T chart with audible F/J click markers for QA listening.

Usage:
    python tools/export_chart_clicks.py chart.json out.wav
    python tools/export_chart_clicks.py chart.json out.wav --clicks-only
    python tools/export_chart_clicks.py chart.json out.wav --gain 0.8

The F click is a short high sine ping around 1320 Hz; the J click uses 1760 Hz
with a slightly different envelope, making left/right note origins clearly
distinguishable against the music. Hold tails receive a quiet release tick.
"""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

import numpy as np
import soundfile as sf
import scipy.signal


def project_path(path_text: str) -> Path:
    if path_text.startswith("res://"):
        return Path(__file__).resolve().parent.parent / path_text[len("res://"):]
    return Path(path_text)


def make_click(sample_rate: int, frequency: float, decay: float, duration: float = 0.055) -> np.ndarray:
    count = max(1, int(round(duration * sample_rate)))
    t = np.arange(count, dtype=np.float64) / float(sample_rate)
    envelope = np.exp(-decay * t)
    attack = max(1, int(0.0015 * sample_rate))
    envelope[:attack] *= np.linspace(0.0, 1.0, attack, endpoint=False)
    tone = (
        np.sin(2.0 * math.pi * frequency * t)
        + 0.35 * np.sin(2.0 * math.pi * frequency * 2.01 * t)
    )
    return (tone * envelope).astype(np.float32)


def add_click(buffer: np.ndarray, click: np.ndarray, time_sec: float, sample_rate: int, gain: float) -> None:
    start = int(round(time_sec * sample_rate))
    if start >= buffer.shape[0] or start + click.size <= 0:
        return
    source_start = max(0, -start)
    start = max(0, start)
    end = min(buffer.shape[0], start + click.size - source_start)
    if end <= start:
        return
    segment = click[source_start: source_start + (end - start)] * gain
    buffer[start:end] += segment[:, None] if buffer.ndim == 2 else segment


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("chart")
    parser.add_argument("output")
    parser.add_argument("--clicks-only", action="store_true")
    parser.add_argument("--gain", type=float, default=0.55)
    parser.add_argument("--start", type=float, default=0.0)
    parser.add_argument("--end", type=float, default=-1.0)
    args = parser.parse_args()

    chart_path = Path(args.chart)
    chart = json.loads(chart_path.read_text(encoding="utf-8"))
    audio_path = project_path(str(chart.get("audio", "")))
    if not audio_path.exists():
        raise SystemExit(f"Audio not found: {audio_path}")
    data, sample_rate = sf.read(str(audio_path), always_2d=True, dtype="float32")
    if data.shape[1] == 1 and not args.clicks_only:
        data = np.repeat(data, 2, axis=1)
    if args.clicks_only:
        duration = float(chart.get("duration_sec", len(data) / sample_rate))
        data = np.zeros((int(round(duration * sample_rate)), 2), dtype=np.float32)
    start_sample = max(0, int(round(args.start * sample_rate)))
    end_sample = data.shape[0] if args.end < 0 else min(data.shape[0], int(round(args.end * sample_rate)))
    data = data[start_sample:end_sample].copy()
    data *= 1.0 if args.clicks_only else 0.82
    click_f = make_click(sample_rate, 1320.0, 72.0)
    click_j = make_click(sample_rate, 1760.0, 64.0)
    release_click = make_click(sample_rate, 990.0, 90.0, 0.035)
    for note in chart.get("notes", []):
        note_time = float(note.get("time_sec", 0.0)) - args.start
        if note_time < 0.0:
            continue
        lane = int(note.get("lane", 0))
        click = click_f if lane == 0 else click_j
        add_click(data, click, note_time, sample_rate, args.gain)
        if str(note.get("type", "tap")) == "hold":
            release_time = note_time + float(note.get("duration_sec", 0.0))
            add_click(data, release_click, release_time, sample_rate, args.gain * 0.55)
    peak = float(np.max(np.abs(data))) if data.size else 0.0
    if peak > 0.98:
        data *= 0.98 / peak
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    sf.write(str(output), data, sample_rate, subtype="PCM_16")
    print(
        f"CLICK MIX SAVED: {output} | {len(chart.get('notes', []))} notes | "
        f"{data.shape[0] / sample_rate:.2f}s | sr {sample_rate}"
    )


if __name__ == "__main__":
    main()
