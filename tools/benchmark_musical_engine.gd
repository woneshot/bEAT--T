extends SceneTree

# Reproducible musical/generation benchmark.
# Usage:
#   godot --headless --path . --script res://tools/benchmark_musical_engine.gd -- \
#       --output=res://docs/benchmarks/baseline_v7.json --label=baseline_v7
#
# The benchmark intentionally evaluates *musical* properties, not only chart
# validity: onset proximity, ghost-note ratio, mapped musical roles, lane
# balance, ergonomics and seed diversity.

const Library = preload("res://scripts/audio/track_library.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")

const DIFFICULTIES := ["low", "mid", "high", "extra"]
const SEEDS := [101, 202, 303]
const BENCHMARK_SPEED := "mid"
const SYNTHETIC_DIR := "res://assets/audio/fixtures/intelligence/"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var output_path := "res://docs/benchmarks/musical_engine_current.json"
	var label := "current"
	var include_snake := true
	for raw_arg: Variant in OS.get_cmdline_user_args():
		var arg := String(raw_arg)
		if arg.begins_with("--output="):
			output_path = arg.trim_prefix("--output=")
		elif arg.begins_with("--label="):
			label = arg.trim_prefix("--label=")
		elif arg == "--no-snake":
			include_snake = false

	var tracks := _collect_tracks(include_snake)
	var results: Array[Dictionary] = []
	var analysis_cache: Dictionary = {}
	var track_summaries: Array[Dictionary] = []

	for track_v: Variant in tracks:
		var entry: Dictionary = track_v
		var path := String(entry["path"])
		if not FileAccess.file_exists(path):
			continue
		var analysis_start := Time.get_ticks_usec()
		var analysis := Analyzer.analyze_file(path)
		var analysis_ms := float(Time.get_ticks_usec() - analysis_start) / 1000.0
		if not bool(analysis.get("ok", false)):
			track_summaries.append({
				"title": String(entry.get("title", path)),
				"path": path,
				"error": String(analysis.get("error", "analysis failed")),
			})
			continue
		analysis_cache[path] = analysis
		var track_charts: Array[Dictionary] = []
		for difficulty: String in DIFFICULTIES:
			if not Settings.is_speed_allowed(difficulty, BENCHMARK_SPEED):
				continue
			for seed: int in SEEDS:
				var overrides := {
					"title": String(entry.get("title", path.get_file())),
					"artist": String(entry.get("artist", "Unknown")),
					"difficulty": difficulty,
					"speed": BENCHMARK_SPEED,
					"seed": seed,
				}
				var gen_start := Time.get_ticks_usec()
				var generated := Generator.generate(analysis, path, overrides)
				var gen_ms := float(Time.get_ticks_usec() - gen_start) / 1000.0
				if not bool(generated.get("ok", false)):
					track_charts.append({
						"title": String(entry.get("title", path)),
						"difficulty": difficulty,
						"seed": seed,
						"error": String(generated.get("error", "generation failed")),
					})
					continue
				var chart: Dictionary = generated["chart"]
				var metrics := _measure_chart(entry, chart, analysis, gen_ms)
				track_charts.append(metrics)
				results.append(metrics)

		var summary := _summarize_track(entry, analysis, analysis_ms, track_charts)
		track_summaries.append(summary)
		print(
			"%-36s | conf %.2f | events %4d | notes %.1f | ghost %.1f%% | onset<50ms %.1f%% | analysis %.0f ms" % [
				String(entry.get("title", path)).substr(0, 36),
				float(analysis.get("tempo_confidence", 0.0)),
				(analysis.get("events", []) as Array).size(),
				float(summary.get("avg_note_count", 0.0)),
				100.0 * float(summary.get("avg_ghost_ratio", 0.0)),
				100.0 * float(summary.get("avg_onset_within_50ms", 0.0)),
				analysis_ms,
			]
		)

	var report := {
		"tool": "benchmark_musical_engine",
		"tool_version": 1,
		"label": label,
		"engine": String(Settings.PATTERN_OPTIONS.get("engine", "")) if Settings.PATTERN_OPTIONS.has("engine") else "generator_default",
		"speed": BENCHMARK_SPEED,
		"difficulties": DIFFICULTIES,
		"seeds": SEEDS,
		"track_count": track_summaries.size(),
		"chart_count": results.size(),
		"overall": _summarize_overall(results),
		"tracks": track_summaries,
		"charts": _strip_internal_signatures(results),
	}
	_write_json_report(output_path, report)
	print("BENCHMARK SAVED: %s (%d charts, %d tracks)" % [output_path, results.size(), track_summaries.size()])
	quit(0)


func _collect_tracks(include_snake: bool) -> Array[Dictionary]:
	var tracks: Array[Dictionary] = []
	for entry: Dictionary in Library.load_bundled_tracks():
		tracks.append(entry.duplicate(true))
	if include_snake and FileAccess.file_exists(Settings.LOCAL_SNAKE_EYES_AUDIO):
		tracks.append({
			"id": "local_snake_eyes",
			"path": Settings.LOCAL_SNAKE_EYES_AUDIO,
			"title": Settings.SNAKE_EYES_TITLE,
			"artist": Settings.SNAKE_EYES_ARTIST,
			"genre": "Drum & Bass",
		})
	var dir := DirAccess.open(SYNTHETIC_DIR)
	if dir != null:
		var names: Array[String] = []
		for file_name in dir.get_files():
			if file_name.get_extension().to_lower() == "wav":
				names.append(file_name)
		names.sort()
		for file_name in names:
			tracks.append({
				"id": "synthetic_" + file_name.get_basename(),
				"path": SYNTHETIC_DIR + file_name,
				"title": "SYNTH " + file_name.get_basename().replace("_", " ").to_upper(),
				"artist": "bEAT-!T synthetic corpus",
				"genre": "Synthetic",
			})
	return tracks


func _measure_chart(
	entry: Dictionary,
	chart: Dictionary,
	analysis: Dictionary,
	generation_ms: float
) -> Dictionary:
	var notes: Array = chart.get("notes", [])
	var events: Array = analysis.get("events", [])
	var event_times: PackedFloat32Array = PackedFloat32Array()
	event_times.resize(events.size())
	for i in events.size():
		event_times[i] = float((events[i] as Dictionary)["time_sec"])

	var deltas: Array[float] = []
	var mapped_sounds: Dictionary = {}
	var mapped_bands: Dictionary = {}
	var within_25 := 0
	var within_50 := 0
	var within_90 := 0
	var within_140 := 0
	var unmatched := 0
	var lane_counts := [0, 0]
	var type_counts := {"tap": 0, "hold": 0, "roll": 0, "transfer": 0, "independent": 0}
	var lane_times: Array = [[], []]
	var hold_fractions: Array[float] = []
	var passes: Array = chart.get("scan", {}).get("passes", [])

	for note_v: Variant in notes:
		var note: Dictionary = note_v
		var time_sec := float(note["time_sec"])
		var lane := int(note["lane"])
		lane_counts[lane] += 1
		(lane_times[lane] as Array).append(time_sec)
		var note_type := String(note["type"])
		type_counts[note_type] = int(type_counts.get(note_type, 0)) + 1
		var pattern := String(note.get("pattern", ""))
		if pattern in ["roll", "transfer", "independent"]:
			type_counts[pattern] = int(type_counts.get(pattern, 0)) + 1
		if note_type == "hold":
			var pass_index := _pass_index_for_time(passes, time_sec)
			if pass_index >= 0:
				var pass_len := float(passes[pass_index]["end_sec"]) - float(passes[pass_index]["start_sec"])
				if pass_len > 0.001:
					hold_fractions.append(float(note["duration_sec"]) / pass_len)
		var nearest_index := _nearest_event_index(event_times, time_sec)
		if nearest_index < 0:
			unmatched += 1
			continue
		var event: Dictionary = events[nearest_index]
		var delta := absf(float(event["time_sec"]) - time_sec)
		deltas.append(delta)
		if delta <= 0.025:
			within_25 += 1
		if delta <= 0.050:
			within_50 += 1
		if delta <= 0.090:
			within_90 += 1
			var sound := String(event.get("sound_type", "unknown"))
			mapped_sounds[sound] = int(mapped_sounds.get(sound, 0)) + 1
			var band := String(event.get("dominant_band", "unknown"))
			mapped_bands[band] = int(mapped_bands.get(band, 0)) + 1
		if delta <= 0.140:
			within_140 += 1

	var total := notes.size()
	var ghost_ratio := 0.0
	if total > 0:
		ghost_ratio = 1.0 - float(within_90) / float(total)
	var onset_median_ms := _median(deltas) * 1000.0
	var same_lane_intervals: Array[float] = []
	for lane in 2:
		var times: Array = lane_times[lane]
		for i in range(1, times.size()):
			same_lane_intervals.append(float(times[i]) - float(times[i - 1]))
	var min_same_lane_ms := 0.0
	if not same_lane_intervals.is_empty():
		min_same_lane_ms = float(same_lane_intervals.min()) * 1000.0

	var duration := maxf(float(chart.get("duration_sec", 1.0)), 1.0)
	var sequence_tokens: Array[String] = []
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		var suffix := String(note.get("pattern", ""))
		if suffix.is_empty() and String(note["type"]) == "hold":
			suffix = "hold"
		if suffix.is_empty():
			suffix = "tap"
		sequence_tokens.append("%d:%s" % [int(note["lane"]), suffix])
	var pattern_entropy := _sequence_entropy_4grams(sequence_tokens)
	var note_payload: Array = []
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		note_payload.append([
			snappedf(float(note["time_sec"]), 0.0001),
			int(note["lane"]),
			String(note["type"]),
			snappedf(float(note.get("duration_sec", 0.0)), 0.0001),
			String(note.get("pattern", "")),
		])
	var chart_hash := JSON.stringify(note_payload).sha256_text()
	var signature_items: Array[Dictionary] = []
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		var token := String(note["type"])
		var pattern := String(note.get("pattern", ""))
		if not pattern.is_empty():
			token += ":" + pattern
		signature_items.append({
			"bucket": int(round(float(note["time_sec"]) / 0.020)),
			"lane": int(note["lane"]),
			"token": token + ":" + str(int(round(float(note.get("duration_sec", 0.0)) * 100.0))),
		})
	signature_items.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		if int(left["bucket"]) != int(right["bucket"]):
			return int(left["bucket"]) < int(right["bucket"])
		if String(left["token"]) != String(right["token"]):
			return String(left["token"]) < String(right["token"])
		return int(left["lane"]) < int(right["lane"])
	)
	var generation: Dictionary = chart.get("generation", {})
	return {
		"id": String(entry.get("id", "")),
		"title": String(entry.get("title", "")),
		"genre": String(entry.get("genre", "")),
		"difficulty": String(generation.get("difficulty", "")),
		"seed": int(generation.get("seed", 0)),
		"speed": String(generation.get("speed", "")),
		"note_count": total,
		"notes_per_second": float(total) / duration,
		"chord_count": int(chart.get("stats", {}).get("chord_count", 0)),
		"hold_count": int(chart.get("stats", {}).get("hold_count", 0)),
		"roll_note_count": int(generation.get("roll_note_count", 0)),
		"roll_run_count": int(generation.get("roll_run_count", 0)),
		"transfer_pair_count": int(generation.get("transfer_pair_count", 0)),
		"independent_hold_count": int(generation.get("independent_hold_count", 0)),
		"pass_count": int(chart.get("stats", {}).get("pass_count", 0)),
		"lane_balance": float(lane_counts[0]) / float(maxi(total, 1)),
		"lanes": lane_counts,
		"type_counts": type_counts,
		"onset_within_25ms": float(within_25) / float(maxi(total, 1)),
		"onset_within_50ms": float(within_50) / float(maxi(total, 1)),
		"onset_within_90ms": float(within_90) / float(maxi(total, 1)),
		"onset_within_140ms": float(within_140) / float(maxi(total, 1)),
		"ghost_ratio": ghost_ratio,
		"onset_median_ms": onset_median_ms,
		"unmatched_notes": unmatched,
		"mapped_sounds": mapped_sounds,
		"mapped_bands": mapped_bands,
		"min_same_lane_interval_ms": min_same_lane_ms,
		"pattern_entropy_4grams": pattern_entropy,
		"hold_screen_fractions": hold_fractions,
		"chart_hash": chart_hash,
		"generation_ms": generation_ms,
		"tempo_confidence": float(analysis.get("tempo_confidence", 0.0)),
		"analysis_event_count": events.size(),
		"_signature": {"count": signature_items.size(), "items": signature_items},
	}


func _summarize_track(
	entry: Dictionary,
	analysis: Dictionary,
	analysis_ms: float,
	charts: Array[Dictionary]
) -> Dictionary:
	var valid: Array[Dictionary] = []
	for chart_v: Variant in charts:
		var chart: Dictionary = chart_v
		if not chart.has("error"):
			valid.append(chart)
	var summary := {
		"id": String(entry.get("id", "")),
		"title": String(entry.get("title", "")),
		"genre": String(entry.get("genre", "")),
		"bpm": float(analysis.get("bpm", 0.0)),
		"tempo_confidence": float(analysis.get("tempo_confidence", 0.0)),
		"beat_zero_sec": float(analysis.get("beat_zero_sec", 0.0)),
		"analysis_ms": analysis_ms,
		"event_count": (analysis.get("events", []) as Array).size(),
		"chart_count": valid.size(),
		"avg_note_count": 0.0,
		"avg_ghost_ratio": 0.0,
		"avg_onset_within_50ms": 0.0,
		"avg_onset_median_ms": 0.0,
		"avg_generation_ms": 0.0,
		"by_difficulty": {},
		"seed_diversity": _seed_diversity(valid),
	}
	if valid.is_empty():
		return summary
	var ghost_sum := 0.0
	var onset50_sum := 0.0
	var onset_med_sum := 0.0
	var note_sum := 0.0
	var gen_sum := 0.0
	var by_difficulty: Dictionary = {}
	for chart: Dictionary in valid:
		ghost_sum += float(chart["ghost_ratio"])
		onset50_sum += float(chart["onset_within_50ms"])
		onset_med_sum += float(chart["onset_median_ms"])
		note_sum += float(chart["note_count"])
		gen_sum += float(chart["generation_ms"])
		var diff := String(chart["difficulty"])
		if not by_difficulty.has(diff):
			by_difficulty[diff] = {"charts": 0, "avg_notes": 0.0, "avg_ghost": 0.0, "avg_onset50": 0.0}
		var bucket: Dictionary = by_difficulty[diff]
		bucket["charts"] = int(bucket["charts"]) + 1
		bucket["avg_notes"] = float(bucket["avg_notes"]) + float(chart["note_count"])
		bucket["avg_ghost"] = float(bucket["avg_ghost"]) + float(chart["ghost_ratio"])
		bucket["avg_onset50"] = float(bucket["avg_onset50"]) + float(chart["onset_within_50ms"])
	for diff_v: Variant in by_difficulty.keys():
		var bucket: Dictionary = by_difficulty[diff_v]
		var n := float(maxi(int(bucket["charts"]), 1))
		bucket["avg_notes"] = float(bucket["avg_notes"]) / n
		bucket["avg_ghost"] = float(bucket["avg_ghost"]) / n
		bucket["avg_onset50"] = float(bucket["avg_onset50"]) / n
	summary["by_difficulty"] = by_difficulty
	var count := float(valid.size())
	summary["avg_note_count"] = note_sum / count
	summary["avg_ghost_ratio"] = ghost_sum / count
	summary["avg_onset_within_50ms"] = onset50_sum / count
	summary["avg_onset_median_ms"] = onset_med_sum / count
	summary["avg_generation_ms"] = gen_sum / count
	return summary


func _seed_diversity(charts: Array[Dictionary]) -> Dictionary:
	# Pair charts of the same track+difficulty across seeds and measure whether
	# they differ in timing, lanes, types and patterns (not just F<->J mirror).
	var buckets: Dictionary = {}
	for chart: Dictionary in charts:
		var key := String(chart["difficulty"])
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append(chart)
	var lane_diffs: Array[float] = []
	var timing_diffs: Array[float] = []
	var pattern_diffs: Array[float] = []
	var mirror_ratios: Array[float] = []
	for key_v: Variant in buckets.keys():
		var items: Array = buckets[key_v]
		for i in items.size():
			for j in range(i + 1, items.size()):
				var cmp := _compare_two_charts(items[i] as Dictionary, items[j] as Dictionary)
				lane_diffs.append(float(cmp["lane_diff_ratio"]))
				timing_diffs.append(float(cmp["timing_diff_ratio"]))
				pattern_diffs.append(float(cmp["pattern_diff_ratio"]))
				mirror_ratios.append(float(cmp["mirror_ratio_of_lane_diffs"]))
	return {
		"pairs": lane_diffs.size(),
		"avg_lane_diff": _average(lane_diffs),
		"avg_timing_diff": _average(timing_diffs),
		"avg_pattern_diff": _average(pattern_diffs),
		"avg_mirror_ratio_of_lane_diffs": _average(mirror_ratios),
	}


func _compare_two_charts(a: Dictionary, b: Dictionary) -> Dictionary:
	# Compare compact note signatures (time quantized to 20 ms + type/pattern).
	var sig_a := _chart_signature(a)
	var sig_b := _chart_signature(b)
	var count_a := int(sig_a["count"])
	var count_b := int(sig_b["count"])
	var matched := 0
	var lane_diff := 0
	var pattern_diff := 0
	var mirror_matches := 0
	var i := 0
	var j := 0
	var lanes_a: Array = sig_a["items"]
	var lanes_b: Array = sig_b["items"]
	while i < count_a and j < count_b:
		var a_item: Dictionary = lanes_a[i]
		var b_item: Dictionary = lanes_b[j]
		var ta := int(a_item["bucket"])
		var tb := int(b_item["bucket"])
		if ta < tb:
			i += 1
		elif tb < ta:
			j += 1
		else:
			matched += 1
			if int(a_item["lane"]) != int(b_item["lane"]):
				lane_diff += 1
				if int(a_item["lane"]) == 1 - int(b_item["lane"]):
					mirror_matches += 1
			if String(a_item["token"]) != String(b_item["token"]):
				pattern_diff += 1
			i += 1
			j += 1
	var denom := float(maxi(maxi(count_a, count_b), 1))
	return {
		"matched_ratio": float(matched) / denom,
		"lane_diff_ratio": float(lane_diff) / float(maxi(matched, 1)),
		"pattern_diff_ratio": float(pattern_diff) / float(maxi(matched, 1)),
		"timing_diff_ratio": 1.0 - float(matched) / denom,
		"mirror_ratio_of_lane_diffs": float(mirror_matches) / float(maxi(lane_diff, 1)),
	}


func _chart_signature(chart: Dictionary) -> Dictionary:
	# Note: chart is the benchmark metrics record; payload is reconstructed from
	# chart_hash? No: benchmark stores raw payload separately only internally.
	if chart.has("_signature"):
		return chart["_signature"]
	return {"count": 0, "items": []}


func _summarize_overall(charts: Array[Dictionary]) -> Dictionary:
	if charts.is_empty():
		return {}
	var ghost := 0.0
	var onset50 := 0.0
	var notes := 0.0
	var gen_ms := 0.0
	var by_genre: Dictionary = {}
	for chart: Dictionary in charts:
		ghost += float(chart["ghost_ratio"])
		onset50 += float(chart["onset_within_50ms"])
		notes += float(chart["note_count"])
		gen_ms += float(chart["generation_ms"])
		var genre := String(chart.get("genre", "Unknown"))
		if not by_genre.has(genre):
			by_genre[genre] = {"charts": 0, "avg_ghost": 0.0, "avg_onset50": 0.0, "avg_notes": 0.0}
		var b: Dictionary = by_genre[genre]
		b["charts"] = int(b["charts"]) + 1
		b["avg_ghost"] = float(b["avg_ghost"]) + float(chart["ghost_ratio"])
		b["avg_onset50"] = float(b["avg_onset50"]) + float(chart["onset_within_50ms"])
		b["avg_notes"] = float(b["avg_notes"]) + float(chart["note_count"])
	for genre_v: Variant in by_genre.keys():
		var b: Dictionary = by_genre[genre_v]
		var n := float(maxi(int(b["charts"]), 1))
		b["avg_ghost"] = float(b["avg_ghost"]) / n
		b["avg_onset50"] = float(b["avg_onset50"]) / n
		b["avg_notes"] = float(b["avg_notes"]) / n
	var count := float(charts.size())
	return {
		"charts": charts.size(),
		"avg_notes": notes / count,
		"avg_ghost_ratio": ghost / count,
		"avg_onset_within_50ms": onset50 / count,
		"avg_generation_ms": gen_ms / count,
		"by_genre": by_genre,
	}


func _nearest_event_index(times: PackedFloat32Array, time_sec: float) -> int:
	if times.is_empty():
		return -1
	var low := 0
	var high := times.size()
	while low < high:
		var mid := (low + high) >> 1
		if times[mid] < time_sec:
			low = mid + 1
		else:
			high = mid
	if low <= 0:
		return 0
	if low >= times.size():
		return times.size() - 1
	var before := low - 1
	var after := low
	if absf(times[before] - time_sec) <= absf(times[after] - time_sec):
		return before
	return after


func _pass_index_for_time(passes: Array, time_sec: float) -> int:
	for i in range(passes.size() - 1):
		if time_sec < float(passes[i]["end_sec"]) - 0.0005:
			return i
	return passes.size() - 1 if not passes.is_empty() else -1


func _sequence_entropy_4grams(tokens: Array[String]) -> float:
	if tokens.size() < 4:
		return 0.0
	var counts: Dictionary = {}
	for i in range(0, tokens.size() - 3):
		var key := "|".join(tokens.slice(i, i + 4))
		counts[key] = int(counts.get(key, 0)) + 1
	var total := float(tokens.size() - 3)
	var entropy := 0.0
	for key_v: Variant in counts.keys():
		var p := float(counts[key_v]) / total
		if p > 0.0:
			entropy -= p * log(p) / log(2.0)
	return entropy


func _median(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return float(sorted[sorted.size() / 2])


func _average(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for v in values:
		total += v
	return total / float(values.size())


func _write_json_report(path: String, report: Dictionary) -> void:
	var global_path := ProjectSettings.globalize_path(path)
	var dir := global_path.get_base_dir()
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(global_path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write benchmark report: %s" % global_path)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()


func _strip_internal_signatures(charts: Array[Dictionary]) -> Array[Dictionary]:
	var clean: Array[Dictionary] = []
	for chart_v: Variant in charts:
		var chart: Dictionary = (chart_v as Dictionary).duplicate(true)
		chart.erase("_signature")
		clean.append(chart)
	return clean
