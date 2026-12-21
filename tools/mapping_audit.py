"""Offline mapping benchmark. Run from the repository root. See docs/benchmarks/stage0.md."""
import argparse
import csv
import hashlib
import json
import os
import shutil
import subprocess
import wave
from pathlib import Path

import numpy as np

AUDIO = Path("assets/audio")
RATE = 44100
BPM = 127.37
PERIOD = 60 / BPM
FIRST = 1.237
BEATS = 384
LOCAL = {
    "B-Complex": "beautiful_lies", "beautiful_lies_vip": "beautiful_lies_vip",
    "CODE10": "juice", "Fem.love": "sunset", "Iowa": "iowa",
    "snake_eyes": "snake_eyes", "Vintazh": "eva",
}


def encode(src, dest, *flags):
    # A random Ogg stream serial changes the file SHA and chart_id on each run.
    muxer = ["-fflags", "+bitexact"] if dest.suffix == ".ogg" else []
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(src), "-map_metadata", "-1",
                    *flags, *muxer, str(dest)], check=True)
    return dest.as_posix()


def corpus(work):
    files = {}
    for folder in ("local", "library", "real_test", "fixtures", "placeholder"):
        for src in sorted((AUDIO / folder).rglob("*")):
            if src.suffix.lower() not in {".wav", ".mp3", ".ogg"}:
                continue
            label = src.stem
            if folder == "local":
                label = next((v for k, v in LOCAL.items() if label.startswith(k)),
                             "local_" + hashlib.sha256(src.read_bytes()).hexdigest()[:10])
            name = label + "_" + src.suffix[1:]
            if name in files:
                raise ValueError(f"Duplicate benchmark ID {name}")
            files[name] = "res://" + src.as_posix()
    for label in ("voxel_revolution", "snake_eyes", "hard_boiled"):
        if label + "_mp3" in files:
            src = files[label + "_mp3"].removeprefix("res://")
            files[label + "_ogg"] = encode(src, work / (label + ".ogg"), "-c:a", "libvorbis", "-q:a", "6")
    return files


def write_pcm(path, samples):
    with wave.open(str(path), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", ""))
        out.writeframes(np.asarray(samples, dtype="<i2").tobytes())
    return path.as_posix()


def phrase_files(work):
    # Two identical 8 s phrases separated by digital silence. Known 1.2 s tone.
    phrase = np.zeros(8 * RATE)
    for i in range(32):
        start = i * RATE // 4
        t = np.arange(round(.04 * RATE)) / RATE
        phrase[start:start + len(t)] = 18000 * np.cos(2 * np.pi * (220 if i % 4 == 0 else 1720) * t) * np.exp(-110 * t)
    t = np.arange(round(1.2 * RATE)) / RATE
    phrase[4 * RATE:4 * RATE + len(t)] += 9000 * np.sin(2 * np.pi * 440 * t)
    gap = np.zeros(4 * RATE)
    return {"repeat_wav": write_pcm(work / "repeat.wav", np.concatenate([gap, phrase, gap, phrase, gap]))}


def timing_files(work):
    pcm = np.zeros(round((FIRST + BEATS * PERIOD + .75) * RATE))
    t = np.arange(round(.045 * RATE)) / RATE
    pulse = np.cos(2 * np.pi * 1550 * t) * np.exp(-t * 130)
    for i in [-.5, *range(BEATS)]:
        start = round((FIRST + i * PERIOD) * RATE)
        pcm[start:start + len(t)] = pulse * (26000 if i % 4 == 0 else 16000)
    wav = write_pcm(work / "pulse.wav", pcm)
    files = {"pulse_wav": wav, "pulse_ogg": encode(wav, work / "pulse.ogg", "-c:a", "libvorbis", "-q:a", "6")}
    for mode, flags in (("cbr", ["-b:a", "192k"]), ("vbr", ["-q:a", "3"])):
        for tag in (0, 1):
            label = f"pulse_{mode}_{tag}"
            files[label] = encode(wav, work / (label + ".mp3"), "-c:a", "libmp3lame", *flags,
                                  "-write_xing", str(tag), "-id3v2_version", "3" if tag else "0")
    return files


def launch(work, name, files, script="mapping_audit", wasapi=False):
    manifest = work / (name + ".json")
    manifest.write_text(json.dumps(files), encoding="utf8")
    driver = ["--display-driver", "headless", "--audio-driver", "WASAPI"] if wasapi else ["--headless"]
    env = dict(os.environ, APPDATA=str(work), XDG_DATA_HOME=str(work))
    subprocess.run([shutil.which("godot") or "godot", *driver, "--path", ".", "--script",
                    f"res://tools/{script}.gd", "--", manifest.as_posix()], check=True, env=env)


def nearest(reference, values):
    """Signed nearest distance, with no substitution for absent observations."""
    ref = np.sort(reference)
    values = np.asarray(values)
    if not len(ref):
        return np.full(len(values), np.inf)
    i = np.searchsorted(ref, values)
    lo = values - ref[np.maximum(i - 1, 0)]
    hi = values - ref[np.minimum(i, len(ref) - 1)]
    return np.where(abs(lo) <= abs(hi), lo, hi)


def fit(indices, error):
    slope, offset = np.polyfit(indices, error * 1000, 1)
    residual = error * 1000 - (offset + slope * indices)
    return dict(offset_ms=round(float(offset), 4), period_error_ms=round(float(slope), 6),
                drift_ms=round(float(slope * (BEATS - 1)), 4),
                residual_p95_ms=round(float(np.percentile(abs(residual), 95)), 4))


def timing_summary(raw, probe):
    beats = np.arange(BEATS)
    expected = FIRST + beats * PERIOD
    # timing_files writes one deliberate half-beat pickup before the 384
    # regular beats. Match it against decoded PCM separately; a half-step
    # is exactly on the unstable boundary of nearest-neighbor assignment.
    pickup = probe["decoded"][0]
    heads = sorted({n[0] for n in raw["charts"]["extra/extra/101"]["notes"]})
    pickup_error = (heads[0] - pickup) * 1000
    out = {"pickup_error_ms": round(pickup_error, 3)}
    for name, times in (("pcm", probe["decoded"]), ("events", raw["events"]),
                        ("attack_map", [a[0] for a in raw["attacks"]]),
                        ("chart", heads)):
        if times and abs(times[0] - pickup) <= .012:
            times = times[1:]
        if name == "attack_map" and not times:
            out[name] = None
            continue
        error = -nearest(times, expected)
        valid = abs(error) < PERIOD / 2
        if valid.sum() < 3:
            raise ValueError(f"Too few matches for {name}")
        out[name] = fit(beats[valid], error[valid])
        out[name].update(matches=int(valid.sum()), total=len(times),
                         samples_ms=[round(float(error[i] * 1000), 3) if valid[i] else None
                                     for i in (6, BEATS // 2, BEATS - 1)])
    # Unwrap the global grid ONCE. Nearest-beat matching would hide cumulative drift.
    step = 60 / raw["bpm"]
    zero = raw["zero"] + round((FIRST - raw["zero"]) / step) * step
    out["grid"] = fit(beats, zero + beats * step - expected)
    out["bpm"] = round(raw["bpm"], 6)
    out["injected"] = {}
    for name, case in raw["injected"].items():
        starts = np.asarray(case["passes"])
        first = int(abs(starts - FIRST).argmin())
        stats = fit(beats, starts[first:first + BEATS] - expected)
        notes = sorted({n[0] for n in case["notes"]})
        stats.update(mode=case["mode"], groups=len(notes),
                     within50=int((abs(nearest(expected, notes)) <= .05).sum()))
        out["injected"][name] = stats
    out["pickup"] = probe["decoded"][0]
    out["playback"] = {k: v for k, v in probe.items() if k != "decoded"}
    if len(probe["windows"]) != 4:
        raise ValueError("Missing start, seek or restart")
    for window in [*probe["windows"], probe["resume"]]:
        actual = window["crossings"]
        if (len(actual) < 2 or window["discarded"] or window["backwards"]
                or window["end"] - window["start"] < .85 - 1e-6 or probe["pause_delta"] != 0):
            raise ValueError(f"Playback failed: {window}")
        window["vs_pcm_ms"] = (nearest(probe["decoded"], actual) * 1000).round(3).tolist()
    return out


def pulse_errors(timing):
    # Only for timing_files() with known sample positions. Encoder padding is
    # part of the decoded timeline. Compare to PCM, never to a fixed MP3 delay.
    errors = []
    pcm = timing["pcm"]
    if pcm["matches"] != BEATS or abs(pcm["drift_ms"]) > 1:
        errors.append("decoded pulse")
    for name in ("grid", "chart"):
        stats = timing[name]
        if abs(stats["offset_ms"] - pcm["offset_ms"]) > 1:
            errors.append(name + " phase vs PCM")
        if abs(stats["drift_ms"] - pcm["drift_ms"]) > 1:
            errors.append(name + " drift vs PCM")
    chart = timing["chart"]
    if "pickup_error_ms" in timing and abs(timing["pickup_error_ms"]) > 12:
        errors.append("missing or shifted pickup")
    # Preserve the minimum coverage gate for the regular pulse independently.
    if chart["matches"] < BEATS - 6 or chart["total"] != chart["matches"] or chart["residual_p95_ms"] > 1:
        errors.append("pulse chart coverage or jitter")
    return errors


def groups(notes):
    result = []
    for n in notes:
        if not result or n[0] - result[-1][0][0] >= .001:
            result.append([])
        result[-1].append(n)
    return result


def regular_windows(c):
    # Pair by group ordinal only when event identity and order are unchanged.
    restored = set(c.get("restored", []))
    if len(restored) != c.get("rhythm", {}).get("repair", {}).get("restored", 0):
        raise ValueError("Inconsistent repair accounting")
    times = [c["notes"][i][0] for i in restored]
    before = groups(c["control"])
    after = groups(n for i, n in enumerate(c["notes"]) if i not in restored)
    if len(before) != len(after):
        raise ValueError("Unmatched rhythmic groups")
    for i in range(len(before) - 3):
        a, b = before[i:i+4], after[i:i+4]
        if any(b[0][0][0] < t < b[-1][0][0] for t in times):
            continue  # No longer a continuous stream in the final chart.
        if any(len(g) != 1 or g[0][2] or g[0][3] for g in a + b):
            continue
        if any(x[0][4] != y[0][4] for x, y in zip(a, b)):
            continue
        t = np.array([g[0][0] for g in a])
        intervals = np.diff(t) * 1000
        if intervals.max() > 500 or np.ptp(intervals) > .2:
            continue
        final = np.array([g[0][0] for g in b])
        yield (float(np.ptp(np.diff(final)) * 1000), t, final,
               ''.join("FJ"[g[0][1]] for g in a), ''.join("FJ"[g[0][1]] for g in b))


def signature(notes):
    return {(round(t * 10000), lane, round(length * 10000), pattern)
            for t, lane, length, pattern, *_ in notes}


def chart_metrics(c, mid, raw):
    notes = c["notes"]
    times = np.array([n[0] for n in notes])
    ends = [-1., -1.]
    overlaps = 0
    gaps = []
    for t, lane, length, *_ in notes:
        if not np.isfinite(t + length) or t < 0 or length < 0 or t + length > raw["duration"] + .001:
            raise ValueError("Invalid note time")
        if ends[lane] >= 0:
            gaps.append(t - ends[lane])
            overlaps += int(t < ends[lane] - .000001)
        ends[lane] = t + length
    delta = abs(nearest(raw["events"], times))
    windows = list(regular_windows(c)) if "control" in c else []
    times_by_group = [g[0][0] for g in groups(notes)]
    mid_times = [g[0][0] for g in groups(mid.get("notes", []))]
    same_within20 = len(times_by_group) == len(mid_times) and all(
        abs(t - other) <= .020 for t, other in zip(times_by_group, mid_times))
    return dict(notes=len(notes), groups=len(times_by_group), holds=sum(n[2] > 0 for n in notes),
                locks=sum(n[3] == "lock" for n in notes), chords=len(notes) - len(times_by_group),
                no_id=sum(n[4] < 0 for n in notes), outside50=int((delta > .05).sum()),
                outside90=int((delta > .09).sum()),
                missed_tier0=int((abs(nearest(times, raw["anchors"])) > .05).sum()),
                overlaps=overlaps, min_free_ms=round(min(gaps) * 1000, 3) if gaps else None,
                common_mid=len(signature(notes) & signature(mid["notes"])) if "notes" in mid else None,
                same_times_mid=int(same_within20),
                regular4=len(windows), spread10=sum(win[0] > 10 for win in windows),
                max_spread_ms=round(max((win[0] for win in windows), default=0), 3),
                aligned=c["rhythm"].get("aligned", 0), pairs=c["rhythm"].get("pairs", 0),
                protected=c["rhythm"].get("protected", 0),
                voiced=c["rhythm"].get("phrases", 0), repeat=int(c["repeat"]),
                autoplay=c.get("autoplay"), ms=round(c["ms"], 2), chart_id=c["id"], chart_hash=c["hash"])



def rate_comparison(work, output):
    rows = []
    for name in json.loads((work / "live/live.json").read_text(encoding="utf-8-sig")):
        a, b = [json.loads((folder / (name + ".json")).read_text(encoding="utf8"))
                for folder in (work, work / "live")]
        if a["sha256"] != b["sha256"] or a["backend"] != b["backend"] or a["grammar"] != b["grammar"]:
            raise ValueError("Source or analyzer changed between drivers")
        for key, c in b["charts"].items():
            ref = a["charts"][key]
            if not c["repeat"]:
                raise ValueError(f"Live chart was not reproducible: {name} {key}")
            rows.append(dict(track=name, options=key, reference_rate=a["mix_rate"], live_rate=b["mix_rate"],
                             live_bpm=round(b["bpm"], 6), live_events=len(b["events"]),
                             reference_notes=len(ref["notes"]), live_notes=len(c["notes"]),
                             identical=int(c["hash"] == ref["hash"]), repeat=int(c["repeat"]),
                             live_hash=c["hash"]))
    if rows:
        with (output / "rates.csv").open("w", newline="", encoding="utf8") as f:
            writer = csv.DictWriter(f, fieldnames=list(rows[0]), lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
    return rows


def report(work, output):
    def read(label):
        return json.loads((work / (label + ".json")).read_text(encoding="utf8"))

    output.mkdir(parents=True, exist_ok=True)
    rows = []
    summary = {}
    failures = []
    if (work / "live/live.json").exists():
        for pair in rate_comparison(work, output):
            if not pair["identical"]:
                failures.append((pair["track"], pair["options"], "chart differs between drivers"))
    probes = read("playback")
    if probes.keys() != read("timing").keys():
        raise ValueError("Incomplete playback matrix")
    for label in sorted({**read("real"), **read("timing")}):
        raw = read(label)
        track = {k: v for k, v in raw.items() if not isinstance(v, (list, dict))}
        track.update(events=len(raw["events"]), anchors=len(raw["anchors"]), attacks=len(raw["attacks"]))
        if raw.get("pulse_fit"):
            track["pulse_fit"] = raw["pulse_fit"]
        if raw.get("detection"):
            track["detection"] = raw["detection"]
        summary[label] = track
        if label in probes:
            track["timing"] = timing_summary(raw, probes[label])
            failures.extend((label, error) for error in pulse_errors(track["timing"]))
            if (work / "wasapi/playback.json").exists():
                hardware = timing_summary(raw, read("wasapi/playback")[label])
                track["wasapi"] = {k: hardware[k] for k in ("pcm", "playback")}
        levels = ("low", "high", "extra") if raw.get("grammar", 0) >= 21 else ("low", "mid", "high", "extra")
        if set(raw["charts"]) != {f"{level}/{speed}/101" for level in levels
                                      for speed in ("mid", "fast", "extra")}:
            failures.append((label, "incomplete matrix"))
        for key, c in raw["charts"].items():
            if "error" in c:
                failures.append((label, key, c["error"]))
                continue
            dif, speed, seed = key.split("/")
            mid = raw["charts"][f"{dif}/mid/{seed}"]
            m = chart_metrics(c, mid, raw)
            rows.append(dict(track=label, difficulty=dif, speed=speed, seed=seed, **m))
            if not m["repeat"] or m["overlaps"] or m["autoplay"] not in (None, 1000000):
                failures.append((label, key, "repeat, overlap or autoplay"))
            if m["spread10"]:
                failures.append((label, key, "regular tap intervals distorted"))
            if key == "extra/extra/101" and m["regular4"]:
                spread, before, after, original, final = max(regular_windows(c), key=lambda x: x[0])
                track["example"] = dict(control_s=before.round(6).tolist(), active_s=after.round(6).tolist(),
                                        hands=[original, final], spread_ms=round(spread, 3))
    with (output / "charts.csv").open("w", newline="", encoding="utf8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    sources = [*Path("scripts").rglob("*.gd"), Path("tools/attack_map.py"),
               Path("tools/advanced_audio_analyzer.py"), Path("project.godot")]
    fingerprints = {src.as_posix(): hashlib.sha256(src.read_bytes()).hexdigest()
                    for src in sorted(sources) if src.exists()}
    detail = dict(files=fingerprints, tracks=summary, failures=failures)
    (output / "tracks.json").write_text(json.dumps(detail, indent=2) + "\n", encoding="utf8", newline="\n")
    print(f"{len(rows)} charts, {len(failures)} failures")
    if failures:
        raise SystemExit(failures)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wasapi", action="store_true", help="Also capture muted Windows playback")
    parser.add_argument("work", type=Path, help="New directory outside project for temporary audio and raw data")
    args = parser.parse_args()
    work = args.work.resolve()
    if work.is_relative_to(Path.cwd()):
        parser.error("Choose a temporary directory outside res://")
    work.mkdir(parents=True, exist_ok=False)
    inputs = {**corpus(work), **phrase_files(work)}
    launch(work, "real", inputs)
    timing = timing_files(work)
    launch(work, "timing", timing)
    launch(work, "clock", timing, "mapping_clock")
    if args.wasapi:
        (work / "wasapi").mkdir()
        launch(work / "wasapi", "clock", timing, "mapping_clock", wasapi=True)
        (work / "live").mkdir()
        selected = {k: v for k, v in inputs.items() if k.startswith(("snake_eyes_", "voxel_revolution_"))}
        launch(work / "live", "live", selected, wasapi=True)
    report(work, work / "results")
