"""Regenerate the entire matrix on frozen native analysis without re-decoding music."""
import argparse
import csv
import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

from mapping_audit import launch, nearest, report


def replay(source, work, workers):
    source = source.resolve()
    work = work.resolve()
    if work.is_relative_to(Path.cwd()) or work == source:
        raise ValueError("Choose a fresh working directory outside the checkout")
    work.mkdir(parents=True, exist_ok=False)
    # A replay only compares chart stages. Do not claim a fresh clock probe.
    labels = [*json.loads((source / "real.json").read_text()),
              *json.loads((source / "timing.json").read_text())]
    files = {name: (source / (name + ".bin")).as_posix() for name in labels}
    if not all(Path(src).is_file() for src in files.values()):
        raise ValueError("Missing analysis snapshot. Run mapping_audit with BEAT_AUDIT_SNAPSHOT=1 first.")
    os.environ.pop("BEAT_AUDIT_SNAPSHOT", None)
    (work / "real.json").write_text(json.dumps(files))
    for key in ("timing", "playback"):
        (work / (key + ".json")).write_text("{}")

    def part(i):
        folder = work / f"part{i}"
        folder.mkdir()
        group = dict(list(files.items())[i::workers])
        launch(folder, "manifest", group)
        for name in group:
            path = folder / (name + ".json")
            path.rename(work / path.name)

    with ThreadPoolExecutor(workers) as pool:
        list(pool.map(part, range(workers)))
    report(work, work / "results")
    summarize(work, source)


def summarize(work, source):
    rows = list(csv.DictReader((work / "results/charts.csv").open()))
    reference = json.loads((source / "results/tracks.json").read_text())["tracks"]
    summary = []
    for name in sorted({r["track"] for r in rows}):
        data = json.loads((work / (name + ".json")).read_text())
        if reference[name]["sha256"] != data["sha256"]:
            raise ValueError(f"Changed audio: {name}")
        group = [r for r in rows if r["track"] == name]
        extra = data["charts"]["extra/extra/101"]["notes"]
        heads = [n[0] for n in extra]
        attacks = [p[0] for p in data["attacks"] if p[1] >= .8]
        metric = {"track": name, "bpm": round(data["bpm"], 5), "mode": data["mode"],
                  "tempo_source": data.get("tempo_source"), "restored": data.get("restored_onsets"),
                  "attacks": len(attacks),
                  "matched": int(sum(abs(nearest(heads, attacks)) <= .05)),
                  "notes": sum(int(r["notes"]) for r in group),
                  "holds": sum(int(r["holds"]) for r in group),
                  "pairs": sum(int(r["chords"]) for r in group),
                  "anchors": len(data["anchors"]) * len(group),
                  "missed": sum(int(r["missed_tier0"]) for r in group),
                  "outside50": sum(int(r["outside50"]) for r in group),
                  "speed_changes": sum(r["same_times_mid"] == "0" for r in group),
                  "runs": sum(int(r["regular4"]) for r in group),
                  "spread10": sum(int(r["spread10"]) for r in group),
                  "prepare_ms": round(data["prepare_ms"], 2),
                  "generate_ms": round(float(np.median([float(r["ms"]) for r in group])), 2)}
        extra_chart = data["charts"]["extra/extra/101"]
        if "readability" in extra_chart:
            for key in ("max_visible", "max_half", "close", "overlaps", "near_rows", "jumps", "asymmetric"):
                reducer = max if key.startswith("max_") else sum
                metric[key] = reducer(c["readability"][key] for c in data["charts"].values())
            for difficulty in ("low", "high", "extra") if data.get("grammar", 0) >= 21 else ("low", "mid", "high", "extra"):
                metric["level_" + difficulty] = data["charts"][difficulty + "/extra/101"]["rating"]["level"]
            metric["extra_transfers"] = extra_chart["transfers"]
        if "quality" in extra_chart:
            charts = list(data["charts"].values())
            for key in ("groups", "supported", "silent", "stream_deviations"):
                metric["final_" + key] = sum(c["quality"]["info"][key] for c in charts)
            metric["repaired_heads"] = sum(c["rhythm"]["repair"]["restored"] for c in charts)
            metric["weak_attacks"] = sum(c["quality"]["counts"].get("weak_attack_support", 0) for c in charts)
        summary.append(metric)
    with (work / "results/summary.csv").open("w", newline="", encoding="utf8") as out:
        writer = csv.DictWriter(out, fieldnames=list(summary[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(summary)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("work", type=Path)
    parser.add_argument("--workers", default=3, type=int, choices=range(1, 9))
    args = parser.parse_args()
    replay(args.source, args.work, args.workers)
