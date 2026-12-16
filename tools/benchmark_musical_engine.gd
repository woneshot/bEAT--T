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
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")

const DIFFICULTIES := ["low", "mid", "high", "extra"]
const SEEDS := [101, 202, 303]
const BENCHMARK_SPEED := "mid"
const SYNTHETIC_DIR := "res://assets/audio/fixtures/intelligence/"
const FOCUS_ROLES := {
	"DRUMS": ["KICK", "SNARE", "HI_HAT", "CYMBAL", "DRUM", "PERCUSSION_ACCENT", "ENSEMBLE_ACCENT"],
	"BASS": ["BASS"],
	"MELODY": ["MELODY", "LEAD"],
	"LEAD": ["LEAD", "MELODY"],
	"VOCALS": ["VOCAL"],
	"HARMONY": ["HARMONY", "PAD"],
	"RIFF": ["RIFF", "BASS", "HARMONY"],
	"ENSEMBLE": ["ENSEMBLE_ACCENT"],
	"PULSE": ["MUSICAL_PULSE"],
	"AMBIENT": ["PAD", "HARMONY", "MELODY"],
	"HYBRID": ["KICK", "SNARE", "HI_HAT", "CYMBAL", "DRUM", "PERCUSSION_ACCENT", "ENSEMBLE_ACCENT", "BASS", "MELODY", "LEAD", "HARMONY", "PAD", "RIFF"],
}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var output_path := "res://docs/benchmarks/musical_engine_current.json"
	var label := "current"
	var include_snake := true
	var only_filter := ""
	for raw_arg: Variant in OS.get_cmdline_user_args():
		var arg := String(raw_arg)
		if arg.begins_with("--output="):
			output_path = arg.trim_prefix("--output=")
		elif arg.begins_with("--label="):
			label = arg.trim_prefix("--label=")
		elif arg == "--no-snake":
			include_snake = false
		elif arg.begins_with("--only="):
			only_filter = arg.trim_prefix("--only=")

	var tracks := _collect_tracks(include_snake)
	if not only_filter.is_empty():
		var filtered: Array[Dictionary] = []
		for track_entry in tracks:
			if String(track_entry.get("id", "")).contains(only_filter) or String(track_entry.get("title", "")).to_lower().contains(only_filter.to_lower()):
				filtered.append(track_entry)
		tracks = filtered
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
		var prepare_start := Time.get_ticks_usec()
		var prepared := Intelligence.prepare(analysis)
		var prepare_ms := float(Time.get_ticks_usec() - prepare_start) / 1000.0
		analysis_cache[path] = prepared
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
				var generated := Generator.generate(prepared, path, overrides)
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
				var metrics := _measure_chart(entry, chart, prepared, gen_ms)
				track_charts.append(metrics)
				results.append(metrics)

		var determinism_ok := false
		var expected_mid_hash := ""
		for chart_metric: Dictionary in track_charts:
			if (
				String(chart_metric.get("difficulty", "")) == "mid"
				and int(chart_metric.get("seed", 0)) == 101
				and not chart_metric.has("error")
			):
				expected_mid_hash = String(chart_metric.get("chart_hash", ""))
				break
		var repeat_result := Generator.generate(prepared, path, {
			"title": String(entry.get("title", path.get_file())),
			"artist": String(entry.get("artist", "Unknown")),
			"difficulty": "mid",
			"speed": BENCHMARK_SPEED,
			"seed": 101,
		})
		if bool(repeat_result.get("ok", false)) and not expected_mid_hash.is_empty():
			var repeat_notes: Array = repeat_result["chart"].get("notes", [])
			var repeat_payload: Array = []
			for note_v: Variant in repeat_notes:
				var note: Dictionary = note_v
				repeat_payload.append([
					snappedf(float(note["time_sec"]), 0.0001),
					int(note["lane"]),
					String(note["type"]),
					snappedf(float(note.get("duration_sec", 0.0)), 0.0001),
					String(note.get("pattern", "")),
				])
			determinism_ok = JSON.stringify(repeat_payload).sha256_text() == expected_mid_hash
		var summary := _summarize_track(entry, prepared, analysis_ms, prepare_ms, track_charts, determinism_ok)
		track_summaries.append(summary)
		print(
			"%-36s | conf %.2f | events %4d | notes %.1f | ghost %.1f%% | onset<50ms %.1f%% | analysis %.0f ms" % [
				String(entry.get("title", path)).substr(0, 36),
				float(analysis.get("tempo_confidence", 0.0)),
				(analysis.get("events", []) as Array).size(),
				float(summary.get("avg_note_count", 0.0)),
				100.0 * float(summary.get("avg_ghost_ratio", 0.0)),
				100.0 * float(summary.get("avg_onset_within_50ms", 0.0)),
				analysis_ms + prepare_ms,
			]
		)

	var seed_totals := {
		"avg_lane_diff": 0.0,
		"avg_timing_diff": 0.0,
		"avg_pattern_diff": 0.0,
		"avg_note_diff": 0.0,
		"avg_type_count_diff": 0.0,
		"avg_non_mirror_diff": 0.0,
	}
	var seed_tracks := 0
	var deterministic_tracks := 0
	for summary in track_summaries:
		if bool(summary.get("determinism_ok", false)):
			deterministic_tracks += 1
		if summary.has("seed_diversity"):
			var div: Dictionary = summary["seed_diversity"]
			for key_v: Variant in seed_totals.keys():
				seed_totals[key_v] = float(seed_totals[key_v]) + float(div.get(key_v, 0.0))
			seed_tracks += 1
	if seed_tracks > 0:
		for key_v: Variant in seed_totals.keys():
			seed_totals[key_v] = float(seed_totals[key_v]) / float(seed_tracks)
	var report := {
		"tool": "benchmark_musical_engine",
		"tool_version": 2,
		"label": label,
		"engine": "musical_intelligence_chart_v2",
		"speed": BENCHMARK_SPEED,
		"difficulties": DIFFICULTIES,
		"seeds": SEEDS,
		"track_count": track_summaries.size(),
		"chart_count": results.size(),
		"overall": _summarize_overall(results),
		"overall_seed_diversity": seed_totals,
		"deterministic_tracks": deterministic_tracks,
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
	var structural_metrics := _structural_metrics(notes, analysis, duration)
	var ergonomics := _ergonomics_metrics(notes, duration)
	var explained_notes := 0
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		if String(note.get("mapping_reason", "")).is_empty():
			continue
		if String(note.get("mapping_reason", "")) != "uncertain_event":
			explained_notes += 1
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
		"focus_consistency": float(structural_metrics["focus_consistency"]),
		"phrase_integrity": float(structural_metrics["phrase_integrity"]),
		"motif_consistency": float(structural_metrics["motif_consistency"]),
		"motif_repeat_coverage": float(structural_metrics["motif_repeat_coverage"]),
		"dynamic_correlation": float(structural_metrics["dynamic_correlation"]),
		"explained_note_ratio": float(explained_notes) / float(maxi(total, 1)),
		"timing_mode": String(generation.get("timing_mode", "grid")),
		"seed_profile": String(generation.get("seed_profile", "")),
		"chart_focus": String(generation.get("chart_focus", "AUTO")),
		"analyzer_backend": String(generation.get("analyzer_backend", "native_gdscript")),
		"ergonomics": ergonomics,
		"_signature": {"count": signature_items.size(), "items": signature_items},
	}


func _structural_metrics(notes: Array, analysis: Dictionary, duration: float) -> Dictionary:
	var phrase_plan_by_id: Dictionary = {}
	for plan_v: Variant in analysis.get("section_plan", {}).get("phrases", []):
		var plan: Dictionary = plan_v
		phrase_plan_by_id[int(plan.get("phrase_id", -1))] = plan
	var phrases: Array = analysis.get("intelligence", {}).get("phrases", [])
	var focus_ok := 0
	var phrase_ok := 0
	var mapped := 0
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		var focus := String(note.get("focus", ""))
		var role := String(note.get("role", "UNKNOWN"))
		if focus.is_empty():
			continue
		mapped += 1
		var allowed: Array = FOCUS_ROLES.get(focus, [])
		if role in allowed:
			focus_ok += 1
		var time_sec := float(note["time_sec"])
		var expected_phrase := -1
		for phrase_v: Variant in phrases:
			var phrase: Dictionary = phrase_v
			if time_sec >= float(phrase["start_sec"]) - 0.02 and time_sec <= float(phrase["end_sec"]) + 0.02:
				expected_phrase = int(phrase["phrase_id"])
				break
		var note_phrase := int(note.get("phrase_id", -1))
		if expected_phrase < 0 or note_phrase == expected_phrase:
			phrase_ok += 1

	# Motif consistency: repeated motifs should keep lanes/types for the same
	# relative bar positions. Compare every later bar to the first occurrence.
	var prepared_bars: Array = analysis.get("musical_structure", {}).get("bars", [])
	var bars_by_index: Dictionary = {}
	for bar_v: Variant in prepared_bars:
		var bar: Dictionary = bar_v
		bars_by_index[int(bar.get("bar_index", 0))] = bar
	var motif_bars: Dictionary = {}
	var mapped_to_motif := 0
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		var motif_id := int(note.get("motif_id", -1))
		if motif_id < 0:
			continue
		mapped_to_motif += 1
		var bar_index := int(note.get("bar_index", -1))
		if not bars_by_index.has(bar_index):
			for bar_v: Variant in prepared_bars:
				var bar: Dictionary = bar_v
				if float(note["time_sec"]) >= float(bar["start_sec"]) - 0.001 and float(note["time_sec"]) < float(bar["end_sec"]) + 0.001:
					bar_index = int(bar["bar_index"])
					break
		if not bars_by_index.has(bar_index):
			continue
		var bar: Dictionary = bars_by_index[bar_index]
		var span := maxf(float(bar["end_sec"]) - float(bar["start_sec"]), 0.01)
		var relative := clampf((float(note["time_sec"]) - float(bar["start_sec"])) / span, 0.0, 0.999)
		var slot := int(floor(relative * 24.0))
		if not motif_bars.has(motif_id):
			motif_bars[motif_id] = {}
		var by_bar: Dictionary = motif_bars[motif_id]
		if not by_bar.has(bar_index):
			by_bar[bar_index] = {}
		var slot_map: Dictionary = by_bar[bar_index]
		if not slot_map.has(slot):
			slot_map[slot] = {
				"lane": int(note["lane"]),
				"type": String(note["type"]) + ":" + String(note.get("pattern", "")),
			}
	var motif_matches := 0.0
	var motif_total := 0.0
	for motif_id_v: Variant in motif_bars.keys():
		var by_bar: Dictionary = motif_bars[motif_id_v]
		if by_bar.size() < 2:
			continue
		var bar_keys: Array = by_bar.keys()
		bar_keys.sort()
		var reference: Dictionary = by_bar[bar_keys[0]]
		for index in range(1, bar_keys.size()):
			var current: Dictionary = by_bar[bar_keys[index]]
			for slot_v: Variant in reference.keys():
				if not current.has(slot_v):
					continue
				var ref_entry: Dictionary = reference[slot_v]
				var cur_entry: Dictionary = current[slot_v]
				motif_total += 1.0
				if int(ref_entry["lane"]) == int(cur_entry["lane"]):
					motif_matches += 0.70
				if String(ref_entry["type"]) == String(cur_entry["type"]):
					motif_matches += 0.30
	var motif_consistency := -1.0
	if motif_total > 0.01:
		motif_consistency = motif_matches / motif_total

	# Dynamic correlation: note density per 4-second window vs track energy.
	var windows := maxi(1, int(ceil(duration / 4.0)))
	var densities: Array[float] = []
	var energies: Array[float] = []
	var group_times: Array[float] = []
	var i := 0
	while i < notes.size():
		var time_sec := float((notes[i] as Dictionary)["time_sec"])
		group_times.append(time_sec)
		while i < notes.size() and absf(float((notes[i] as Dictionary)["time_sec"]) - time_sec) < 0.0015:
			i += 1
	var energy_curve: PackedFloat32Array = analysis.get("energy_curve", PackedFloat32Array())
	var frame_rate := maxf(float(analysis.get("energy_frame_rate", 1.0)), 0.001)
	var time_offset := float(analysis.get("energy_time_offset_sec", 0.0))
	for window in windows:
		var start_sec := float(window) * 4.0
		var end_sec := minf(start_sec + 4.0, duration)
		var count := 0
		for time_sec in group_times:
			if time_sec >= start_sec and time_sec < end_sec:
				count += 1
		densities.append(float(count) / maxf(end_sec - start_sec, 0.1))
		if energy_curve.is_empty():
			energies.append(0.0)
		else:
			var f0 := clampi(int(floor((start_sec - time_offset) * frame_rate)), 0, energy_curve.size() - 1)
			var f1 := clampi(int(ceil((end_sec - time_offset) * frame_rate)), f0, energy_curve.size() - 1)
			var sum := 0.0
			for f in range(f0, f1 + 1):
				sum += energy_curve[f]
			energies.append(sum / float(maxi(f1 - f0 + 1, 1)))
	var dynamic_correlation := _pearson(densities, energies)
	return {
		"focus_consistency": float(focus_ok) / float(maxi(mapped, 1)),
		"phrase_integrity": float(phrase_ok) / float(maxi(mapped, 1)),
		"motif_consistency": motif_consistency,
		"motif_repeat_coverage": float(mapped_to_motif) / float(maxi(notes.size(), 1)),
		"dynamic_correlation": dynamic_correlation,
	}


func _ergonomics_metrics(notes: Array, duration: float) -> Dictionary:
	var group_times: Array[float] = []
	var group_lanes: Array[int] = []
	var group_types: Array[String] = []
	var i := 0
	while i < notes.size():
		var note: Dictionary = notes[i]
		var time_sec := float(note["time_sec"])
		var lanes: Array[int] = []
		var type_token := ""
		while i < notes.size() and absf(float((notes[i] as Dictionary)["time_sec"]) - time_sec) < 0.0015:
			var current: Dictionary = notes[i]
			lanes.append(int(current["lane"]))
			if type_token.is_empty():
				type_token = String(current.get("pattern", ""))
				if type_token.is_empty():
					type_token = String(current["type"])
			i += 1
		group_times.append(time_sec)
		group_lanes.append(lanes[0] if lanes.size() == 1 else -1)
		group_types.append("chord" if lanes.size() > 1 else type_token)
	var intervals: Array[float] = []
	for index in range(1, group_times.size()):
		intervals.append((group_times[index] - group_times[index - 1]) * 1000.0)
	var sorted_intervals := intervals.duplicate()
	sorted_intervals.sort()
	var p95 := 0.0
	if not sorted_intervals.is_empty():
		p95 = float(sorted_intervals[clampi(int(floor(float(sorted_intervals.size() - 1) * 0.95)), 0, sorted_intervals.size() - 1)])
	var same_lane_repeats := 0
	var last_lane := -1
	for lane in group_lanes:
		if lane >= 0 and lane == last_lane:
			same_lane_repeats += 1
		last_lane = lane
	var longest_fast_run_ms := 0.0
	var fast_start := 0
	for index in range(1, group_times.size()):
		if (group_times[index] - group_times[index - 1]) > 0.17:
			fast_start = index
		longest_fast_run_ms = maxf(longest_fast_run_ms, (group_times[index] - group_times[fast_start]) * 1000.0)
	var chord_groups := 0
	var hold_groups := 0
	var roll_groups := 0
	for token in group_types:
		if token == "chord":
			chord_groups += 1
		elif token == "hold":
			hold_groups += 1
		elif token == "roll":
			roll_groups += 1
	return {
		"group_count": group_times.size(),
		"min_interval_ms": float(sorted_intervals[0]) if not sorted_intervals.is_empty() else 0.0,
		"p95_interval_ms": p95,
		"same_lane_repeat_ratio": float(same_lane_repeats) / float(maxi(group_times.size() - 1, 1)),
		"longest_fast_run_ms": longest_fast_run_ms,
		"pause_ratio": 1.0 - float(group_times.size()) / float(maxi(int(duration), 1)) if duration > 0.0 else 0.0,
		"chord_ratio": float(chord_groups) / float(maxi(group_times.size(), 1)),
		"hold_ratio": float(hold_groups) / float(maxi(group_times.size(), 1)),
		"roll_ratio": float(roll_groups) / float(maxi(group_times.size(), 1)),
	}


func _pearson(a: Array[float], b: Array[float]) -> float:
	var n := mini(a.size(), b.size())
	if n < 3:
		return 0.0
	var mean_a := 0.0
	var mean_b := 0.0
	for i in n:
		mean_a += a[i]
		mean_b += b[i]
	mean_a /= float(n)
	mean_b /= float(n)
	var numerator := 0.0
	var var_a := 0.0
	var var_b := 0.0
	for i in n:
		var da := a[i] - mean_a
		var db := b[i] - mean_b
		numerator += da * db
		var_a += da * da
		var_b += db * db
	if var_a <= 1e-12 or var_b <= 1e-12:
		return 0.0
	return clampf(numerator / sqrt(var_a * var_b), -1.0, 1.0)


func _summarize_track(
	entry: Dictionary,
	analysis: Dictionary,
	analysis_ms: float,
	prepare_ms: float,
	charts: Array[Dictionary],
	determinism_ok: bool = false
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
		"prepare_ms": prepare_ms,
		"event_count": (analysis.get("events", []) as Array).size(),
		"chart_count": valid.size(),
		"avg_note_count": 0.0,
		"avg_ghost_ratio": 0.0,
		"avg_onset_within_50ms": 0.0,
		"avg_onset_median_ms": 0.0,
		"avg_generation_ms": 0.0,
		"by_difficulty": {},
		"seed_diversity": _seed_diversity(valid),
		"determinism_ok": determinism_ok,
	}
	if valid.is_empty():
		return summary
	var ghost_sum := 0.0
	var onset50_sum := 0.0
	var onset_med_sum := 0.0
	var note_sum := 0.0
	var gen_sum := 0.0
	var focus_sum := 0.0
	var phrase_sum := 0.0
	var dynamic_sum := 0.0
	var explained_sum := 0.0
	var motif_sum := 0.0
	var motif_count := 0
	var by_difficulty: Dictionary = {}
	for chart: Dictionary in valid:
		ghost_sum += float(chart["ghost_ratio"])
		onset50_sum += float(chart["onset_within_50ms"])
		onset_med_sum += float(chart["onset_median_ms"])
		note_sum += float(chart["note_count"])
		gen_sum += float(chart["generation_ms"])
		focus_sum += float(chart.get("focus_consistency", 0.0))
		phrase_sum += float(chart.get("phrase_integrity", 0.0))
		dynamic_sum += float(chart.get("dynamic_correlation", 0.0))
		explained_sum += float(chart.get("explained_note_ratio", 0.0))
		if float(chart.get("motif_consistency", -1.0)) >= 0.0:
			motif_sum += float(chart["motif_consistency"])
			motif_count += 1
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
	summary["avg_focus_consistency"] = focus_sum / count
	summary["avg_phrase_integrity"] = phrase_sum / count
	summary["avg_dynamic_correlation"] = dynamic_sum / count
	summary["avg_explained_note_ratio"] = explained_sum / count
	summary["avg_motif_consistency"] = motif_sum / float(motif_count) if motif_count > 0 else -1.0
	summary["difficulty_progression"] = _difficulty_progression(valid)
	summary["seed_difficulty_parity"] = _seed_difficulty_parity(valid)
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
	var note_diffs: Array[float] = []
	var type_diffs: Array[float] = []
	var non_mirror_diffs: Array[float] = []
	for key_v: Variant in buckets.keys():
		var items: Array = buckets[key_v]
		for i in items.size():
			for j in range(i + 1, items.size()):
				var ca: Dictionary = items[i]
				var cb: Dictionary = items[j]
				var cmp := _compare_two_charts(ca, cb)
				lane_diffs.append(float(cmp["lane_diff_ratio"]))
				timing_diffs.append(float(cmp["timing_diff_ratio"]))
				pattern_diffs.append(float(cmp["pattern_diff_ratio"]))
				mirror_ratios.append(float(cmp["mirror_ratio_of_lane_diffs"]))
				note_diffs.append(
					absf(float(ca["note_count"]) - float(cb["note_count"]))
					/ float(maxi(maxi(int(ca["note_count"]), int(cb["note_count"])), 1))
				)
				var type_delta := (
					absf(float(ca["chord_count"]) - float(cb["chord_count"]))
					+ absf(float(ca["hold_count"]) - float(cb["hold_count"]))
					+ absf(float(ca["roll_note_count"]) - float(cb["roll_note_count"]))
				) / float(maxi(maxi(int(ca["note_count"]), int(cb["note_count"])), 1))
				type_diffs.append(type_delta)
				non_mirror_diffs.append(float(cmp["timing_diff_ratio"]) + float(cmp["pattern_diff_ratio"]))
	return {
		"pairs": lane_diffs.size(),
		"avg_lane_diff": _average(lane_diffs),
		"avg_timing_diff": _average(timing_diffs),
		"avg_pattern_diff": _average(pattern_diffs),
		"avg_note_diff": _average(note_diffs),
		"avg_type_count_diff": _average(type_diffs),
		"avg_non_mirror_diff": _average(non_mirror_diffs),
		"avg_mirror_ratio_of_lane_diffs": _average(mirror_ratios),
	}


func _difficulty_progression(charts: Array[Dictionary]) -> Dictionary:
	var order := ["low", "mid", "high", "extra"]
	var by_diff := {}
	for diff in order:
		var nps_sum := 0.0
		var ghost_sum := 0.0
		var count := 0
		for chart: Dictionary in charts:
			if String(chart["difficulty"]) == diff:
				nps_sum += float(chart["notes_per_second"])
				ghost_sum += float(chart["ghost_ratio"])
				count += 1
		by_diff[diff] = {
			"nps": nps_sum / float(maxi(count, 1)),
			"ghost": ghost_sum / float(maxi(count, 1)),
		}
	var monotonic := 0
	var pairs := 0
	for index in range(1, order.size()):
		var previous: Dictionary = by_diff[order[index - 1]]
		var current: Dictionary = by_diff[order[index]]
		pairs += 1
		if float(current["nps"]) >= float(previous["nps"]) - 0.03:
			monotonic += 1
	var low_nps := float((by_diff["low"] as Dictionary)["nps"])
	var extra_nps := float((by_diff["extra"] as Dictionary)["nps"])
	return {
		"nps_by_difficulty": {
			"low": low_nps,
			"mid": float((by_diff["mid"] as Dictionary)["nps"]),
			"high": float((by_diff["high"] as Dictionary)["nps"]),
			"extra": extra_nps,
		},
		"monotonic_pair_ratio": float(monotonic) / float(maxi(pairs, 1)),
		"extra_to_low_nps_ratio": extra_nps / maxf(low_nps, 0.01),
	}


func _seed_difficulty_parity(charts: Array[Dictionary]) -> Dictionary:
	var by_diff := {}
	for chart: Dictionary in charts:
		var diff := String(chart["difficulty"])
		if not by_diff.has(diff):
			by_diff[diff] = {}
		var by_seed: Dictionary = by_diff[diff]
		var seed_key := int(chart["seed"])
		if not by_seed.has(seed_key):
			by_seed[seed_key] = []
		(by_seed[seed_key] as Array).append(float(chart["notes_per_second"]))
	var spreads: Array[float] = []
	var per_diff := {}
	for diff_v: Variant in by_diff.keys():
		var by_seed: Dictionary = by_diff[diff_v]
		var means: Array[float] = []
		for seed_v: Variant in by_seed.keys():
			means.append(_average(by_seed[seed_v]))
		if means.is_empty():
			continue
		var mean_all := _average(means)
		var minimum := float(means.min())
		var maximum := float(means.max())
		var spread := (maximum - minimum) / maxf(mean_all, 0.01)
		spreads.append(spread)
		per_diff[String(diff_v)] = spread
	return {
		"avg_nps_spread_ratio": _average(spreads),
		"by_difficulty": per_diff,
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
	var focus := 0.0
	var phrase := 0.0
	var motif := 0.0
	var motif_charts := 0
	var dynamic := 0.0
	var explained := 0.0
	var fast_run := 0.0
	var min_interval := 0.0
	var min_interval_count := 0
	var by_genre: Dictionary = {}
	for chart: Dictionary in charts:
		ghost += float(chart["ghost_ratio"])
		onset50 += float(chart["onset_within_50ms"])
		notes += float(chart["note_count"])
		gen_ms += float(chart["generation_ms"])
		focus += float(chart.get("focus_consistency", 0.0))
		phrase += float(chart.get("phrase_integrity", 0.0))
		dynamic += float(chart.get("dynamic_correlation", 0.0))
		explained += float(chart.get("explained_note_ratio", 0.0))
		if float(chart.get("motif_consistency", -1.0)) >= 0.0:
			motif += float(chart["motif_consistency"])
			motif_charts += 1
		var ergo: Dictionary = chart.get("ergonomics", {})
		fast_run += float(ergo.get("longest_fast_run_ms", 0.0))
		if float(ergo.get("min_interval_ms", 0.0)) > 0.0:
			min_interval += float(ergo.get("min_interval_ms", 0.0))
			min_interval_count += 1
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
		"avg_focus_consistency": focus / count,
		"avg_phrase_integrity": phrase / count,
		"avg_motif_consistency": motif / float(motif_charts) if motif_charts > 0 else -1.0,
		"avg_dynamic_correlation": dynamic / count,
		"avg_explained_note_ratio": explained / count,
		"avg_longest_fast_run_ms": fast_run / count,
		"avg_min_group_interval_ms": min_interval / float(maxi(min_interval_count, 1)),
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


func _average(values: Array) -> float:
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
