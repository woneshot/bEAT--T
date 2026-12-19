"""Known beat positions for tempo, octave, subdivision and drift regressions."""
import argparse
import csv
import json
from pathlib import Path

import numpy as np

from mapping_audit import RATE, launch, nearest, write_pcm


def synth(folder):
    files, truth = {}, {}
    for key in [60, 75, 90, 100, 120, 128, 140, 150, 160, 174, 180, 200, 220, 240,
                "step", "rising", "falling", "swing", "compound", "waltz", "rest", "pickup", "triplet"]:
        base = float(key) if isinstance(key, int) else 123.45
        ts, levels = [], []
        start = .913
        cursor = start
        length = 48 if key in ("step", "rising", "falling") else 32
        for i in range(length):
            bpm = base
            if key == "step":
                bpm = 102.5 if i < 24 else 151.75
            if key in ("rising", "falling"):
                bpm = 95 + 55 * (i if key == "rising" else length - 1 - i) / (length - 1)
            ts.append(round(cursor * RATE) / RATE)
            levels.append(bpm)
            cursor += 60 / bpm
        audio = np.zeros(round((cursor + .5) * RATE))

        def hit(at, freq, level):
            pos = round(at * RATE)
            t = np.arange(round(.044 * RATE)) / RATE
            audio[pos:pos + len(t)] += level * np.cos(2*np.pi*freq*t)*np.exp(-74*t)
        if key == "pickup":
            hit(start - 30/base, 1920, .23)
        for i, t in enumerate(ts):
            if key == "rest" and 8 <= i < 16:
                continue
            meter = 3 if key == "waltz" else 4
            hit(t, 86, .89 if i % meter == 0 else .48)
            if key == "triplet":
                hit(t + 20/levels[i], 5020, .18)
                hit(t + 40/levels[i], 5020, .18)
            elif key in ("swing", "compound"):
                hit(t + (0.615 if key == "swing" else 2/3) * 60/levels[i], 4680, .21)
            elif key in ("pickup", "waltz", "step", "rest"):
                hit(t + 30/levels[i], 6120, .23)
        name = str(key)
        files[name] = write_pcm(folder / (name + ".wav"), np.round(audio * 32767))
        truth[name] = {"times": ts, "bpm": levels}
    return files, truth


def report(folder):
    truth = json.loads((folder / "truth.json").read_text())
    data = json.loads((folder / "pulse.json").read_text())
    rows = []
    for name, ref in truth.items():
        row = data[name]
        t = np.array(ref["times"])
        delta = nearest(row["passes"], t) * 1000
        actual = np.array(row["passes"])
        actual = actual[(actual >= t[0] - .03) & (actual <= t[-1] + .03)]
        hits = abs(delta) < 30
        rows.append(dict(name=name, ok=int(row["ok"]), bpm=round(row["bpm"], 5), target=ref["bpm"][0],
                         variable=int(row["variable"]), meter=row["meter"], grid=row["grid"],
                         swing=round(row["swing"], 4), source=row["source"], beats=len(t),
                         within30=int(hits.sum()), extra=len(actual) - int(hits.sum()),
                         median_ms=round(float(np.median(abs(delta))), 3) if row["passes"] else "",
                         p95_ms=round(float(np.percentile(abs(delta), 95)), 3) if row["passes"] else ""))
    with (folder / "rhythm.csv").open("w", newline="", encoding="utf8") as out:
        writer = csv.DictWriter(out, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(sum(r["within30"] for r in rows), "/", sum(r["beats"] for r in rows), "beats within 30 ms")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    folder = parser.parse_args().work.resolve()
    if folder.is_relative_to(Path.cwd()):
        parser.error("Choose an external directory")
    folder.mkdir(parents=True, exist_ok=False)
    files, truth = synth(folder)
    (folder / "truth.json").write_text(json.dumps(truth))
    launch(folder, "sources", files, "rhythm_probe")
    report(folder)
