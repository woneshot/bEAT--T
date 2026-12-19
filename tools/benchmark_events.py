"""Annotated transient fixtures. Run from the checkout using a fresh external work directory."""
import argparse
import csv
import json
import wave
from pathlib import Path

import numpy as np

from mapping_audit import RATE, encode, launch


def corpus(work):
    files, labels = {}, {}
    rng = np.random.default_rng(164)
    grid = np.arange(0.8, 8.8, .25)
    for name in ("steady", "level_change", "masked_hat", "flams", "layered", "burst",
                 "vibrato", "crescendo", "noise", "silence", "opposite", "gaps", "dc"):
        x = np.zeros(10 * RATE)
        targets = []
        if name == "noise":
            x[:] = rng.normal(0, .002, len(x))
        elif name in ("vibrato", "crescendo"):
            t = np.arange(8 * RATE) / RATE
            phase = 440*t + 0.48 * np.sin(2*np.pi*5*t) if name == "vibrato" else 330*t
            level = .34 if name == "vibrato" else .025 + t*.07
            x[RATE:-RATE] = level * np.sin(2*np.pi*phase)
            targets = [1.]
        elif name != "silence":
            if name == "masked_hat":
                t = np.arange(len(x)) / RATE
                x += .39 * np.sin(2*np.pi*83*t)
            if name == "dc":
                x += .12
            for i, start in enumerate(grid):
                if name == "gaps" and 8 <= i < 24:
                    continue
                hits = [(0, 660, .68)]
                if name == "level_change":
                    hits = [(0, 660, .038 if 8 <= i < 24 else .78)]
                if name == "masked_hat":
                    hits = [(0, 7350, .085)]
                if name == "flams":
                    hits = [(0, 1250, .55), (.044, 1250, .44)]
                if name == "layered":
                    hits = [(0, 90, .48), (.009, 2450, .38), (.015, 7400, .22)]
                if name == "burst":
                    hits = [(j*.0625, 980, .52) for j in range(4)]
                for offset, freq, level in hits:
                    k = round((start + offset) * RATE)
                    t = np.arange(round(.035*RATE)) / RATE
                    x[k:k+len(t)] += level * np.cos(2*np.pi*freq*t) * np.exp(-110*t)
                    if not offset or name != "layered":
                        targets.append(k / RATE)
        if name == "opposite":
            x = np.column_stack((x, -x))
        path = work / (name + ".wav")
        with wave.open(str(path), "wb") as out:
            out.setparams((x.ndim, 2, RATE, 0, "NONE", ""))
            out.writeframes(np.round(32767 * x).astype("<i2").tobytes())
        files[name] = path.as_posix()
        labels[name] = targets
        if name in ("level_change", "flams", "opposite", "masked_hat", "layered"):
            for fmt, codec in (("mp3", "libmp3lame"), ("ogg", "libvorbis")):
                key = name + "_" + fmt
                files[key] = encode(path, work / (name + "." + fmt), "-c:a", codec, "-q:a", "4")
                labels[key] = targets
    # Separate stress set. Different rate, non-grid timing, soft and sharp
    # envelopes, gain changes and a stochastic background, fixed per case.
    rate = 48000
    for name in ("single", "offgrid", "soft_mix", "stuttering", "off_noise"):
        samples = np.zeros(11 * rate)
        if name in ("soft_mix", "off_noise"):
            samples += rng.normal(0, .012, len(samples))
        times = []
        cursor = 1.146
        while cursor < 10 and name != "off_noise":
            k = round(cursor * rate)
            times.append(k/rate)
            t = np.arange(round(.075*rate)) / rate
            freq = rng.choice([103, 316, 565, 1890, 5230])
            envelope = np.minimum(t / (.020 if name == "soft_mix" else .0007), 1)
            samples[k:k+len(t)] += rng.uniform(.09, .75)*np.sin(2*np.pi*freq*t)*np.exp(-45*t)*envelope
            if name == "single":
                break
            cursor += rng.uniform(.038, .13) if name == "stuttering" else rng.uniform(.134, .471)
        path = work / (name + ".wav")
        with wave.open(str(path), "wb") as out:
            out.setparams((1, 2, rate, 0, "NONE", ""))
            out.writeframes(np.round(32767*samples).astype("<i2").tobytes())
        files[name] = path.as_posix()
        labels[name] = times
    return files, labels


def score(expected, actual, tolerance):
    # Ordered one-to-one matching. The tightest pairs are unambiguous for
    # tolerances below half the minimum annotated separation (44 ms).
    i = j = 0
    distances = []
    while i < len(expected) and j < len(actual):
        delta = (actual[j] - expected[i]) * 1000
        if abs(delta) <= tolerance:
            distances.append(abs(delta))
            i += 1
            j += 1
        elif delta < 0:
            j += 1
        else:
            i += 1
    tp = len(distances)
    return dict(tp=tp, fp=len(actual) - tp, fn=len(expected) - tp,
                precision=round(tp / len(actual), 4) if actual else "",
                recall=round(tp / len(expected), 4) if expected else "",
                median=round(float(np.median(distances)), 3) if tp else "",
                p95=round(float(np.percentile(distances, 95)), 3) if tp else "")


def report(work):
    found = json.loads((work / "detected.json").read_text())
    labels = json.loads((work / "labels.json").read_text())
    rows = []
    for key, expected in labels.items():
        data = found[key]
        for clock in ("times", "edges"):
            for tol in (5, 10, 20):
                row = dict(case=key, clock=clock, tolerance_ms=tol,
                           ok=int(data["ok"]), analysis_ms=round(data["ms"], 2),
                           **score(expected, data[clock], tol))
                rows.append(row)
                if tol == 20 and clock == "times":
                    print(f"{key:20s} {row['tp']:3d}  +{row['fp']:2d} -{row['fn']:3d}  {row['median']}")
    with (work / "events.csv").open("w", newline="", encoding="utf8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    args = parser.parse_args()
    folder = args.work.resolve()
    if folder.is_relative_to(Path.cwd()):
        parser.error("Choose an external directory")
    folder.mkdir(parents=True, exist_ok=False)
    sources, truth = corpus(folder)
    (folder / "labels.json").write_text(json.dumps(truth))
    launch(folder, "input", sources, "event_probe")
    report(folder)
